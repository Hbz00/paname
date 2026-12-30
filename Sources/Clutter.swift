import Foundation
import simd

/// What a thing that gives way is like: its outline where a bumper meets it, the points it can come to rest on, where its weight is and how easily it turns
struct Loose {
    var low: [V2] = [], knobs: [V3] = [], mid = V3(0, 0, 0), k2: Float = 0.1, r: Float = 0.3, thin: Float = 0.1
    static var all: [Int: Loose] = [:]
    /// table, chair, bin, parasol, plant, planter, crates, boxes, bin with bag, cone: weight in tonnes
    static let mass: [Float] = [0.014, 0.005, 0.012, 0.025, 0.015, 0.060, 0.015, 0.008, 0.015, 0.003]
    static func of(_ k: Int, _ n: Node) -> Loose {
        if let q = all[k] { return q }
        var s = Loose()
        guard let g = n.geometry else { return s }
        let q = g.corners.map { V3($0.px, $0.py, $0.pz) * n.simdScale }
        var lo = q[0], hi = q[0]
        for p in q {
            lo = simd_min(lo, p)
            hi = simd_max(hi, p)
        }
        var l = q.filter { $0.y < 1.1 }.map { V2($0.x, $0.z) }
        g.triangles { a, b, c, _ in
            for (p, q) in [(a, b), (b, c), (c, a)] where (p.y > 0.5) != (q.y > 0.5) {
                let e = p + (q - p) * ((0.5 - p.y) / (q.y - p.y))
                l.append(V2(e.x, e.z))
            }
        }
        if l.count < 3 { l = q.map { V2($0.x, $0.z) } }
        s.low = Chassis.Outline(l, most: 10).p
        s.mid = (lo + hi) / 2
        s.mid.y = mix(lo.y, hi.y, k == 3 ? 0.25 : 0.42)
        for x in -1...1 {
            for y in -1...1 {
                for z in -1...1 where x != 0 || y != 0 || z != 0 {
                    let d = V3(Float(x), Float(y), Float(z)), p = q.max { simd_dot($0, d) < simd_dot($1, d) }!
                    if !s.knobs.contains(where: { simd_distance($0, p) < 0.02 }) { s.knobs.append(p) }
                }
            }
        }
        s.k2 = s.knobs.reduce(0) { $0 + simd_distance_squared($1, s.mid) } / Float(s.knobs.count) * 0.4
        s.r = q.map { simd_length($0) }.max()!
        s.thin = min(hi.x - lo.x, hi.y - lo.y, hi.z - lo.z) / 2
        all[k] = s
        return s
    }
}

extension PropObj {
    static let f = -perp(V2(1, 0)), r = perp(PropObj.f)
    var shapeKey: Int { single ? (node.simdScale.y < 1 ? 11 : 10) : prop.kind }
    var kind: Loose { Loose.of(shapeKey, node) }
    var centre: V3 {
        get { v3(p, y) + rot.act(kind.mid) }
        set {
            let q = newValue - rot.act(kind.mid)
            p = V2(q.x, q.z)
            y = q.y
        }
    }
    func show() {
        node.simdPosition = v3(p, y)
        node.simdOrientation = rot
    }
    /// its outline between two heights in the world, as seen from p
    func outline(_ lo: Float, _ hi: Float) -> Chassis.Outline? {
        if let q = shape, !loose { return q }
        let s = kind
        var l: [V2]
        if loose {
            let a = s.knobs.map { rot.act($0) }, t = a.filter { $0.y + y < hi }
            if t.count < 3 || a.map(\.y).max()! + y < lo { return nil }
            l = t.map { V2($0.x, $0.z) }
            if t.count < a.count {
                for q in a where q.y + y >= hi {
                    for p in t {
                        let e = p + (q - p) * ((hi - y - p.y) / (q.y - p.y))
                        l.append(V2(e.x, e.z))
                    }
                }
            }
        } else {
            l = s.low.map {
                let a = rot.act(V3($0.x, 0, $0.y))
                return V2(a.x, a.z)
            }
        }
        let o = Chassis.Outline(l.map { V2(simd_dot($0, PropObj.r), simd_dot($0, PropObj.f)) }, most: 10)
        if !loose { shape = o }
        return o.p.count > 2 ? o : nil
    }
    /// a push at a place `a` from the middle of its weight
    func push(_ a: V3, _ j: V3) {
        v += V2(j.x, j.z)
        vy += j.y
        w += simd_cross(a, j) / kind.k2
        let l = simd_length(w)
        if l > 16 { w *= 16 / l }
    }
    /// falls, tumbles and comes to rest on its own corners
    func tumble(_ dt: Float, _ city: City) {
        let s = kind, h = dt
        var c = centre
        do {
            vy -= 9.81 * h
            c += V3(v.x, vy, v.y) * h
            let l = simd_length(w)
            if l > 0.01 { rot = simd_normalize(simd_quatf(angle: l * h, axis: w / l) * rot) }
            w *= 1 - 0.5 * h
            var on: [V3] = [], deep: Float = 0
            for k in s.knobs {
                let a = rot.act(k - s.mid), u = city.under(V2(c.x + a.x, c.z + a.z), 0), d = u.h + (u.kerb <= 0 ? u.up : 0) - c.y - a.y
                if d > 0 {
                    on.append(a)
                    deep = max(deep, d)
                }
            }
            c.y += min(deep, 0.03)
            for _ in 0..<3 {
                for a in on {
                    let u = V3(v.x, vy, v.y) + simd_cross(w, a)
                    if u.y >= 0 { continue }
                    let n = V3(0, 1, 0), t = V3(u.x, 0, u.z), lt = simd_length(t), an = simd_cross(a, n),
                        j = -(u.y < -1 ? 1.25 : 1) * u.y / (1 + simd_length_squared(an) / s.k2)
                    push(a, n * j)
                    if lt > 0.01 {
                        let e = t / lt, at = simd_cross(a, e)
                        push(a, e * -min(0.55 * j, lt / (1 + simd_length_squared(at) / s.k2)))
                    }
                }
            }
            if !on.isEmpty && len(v) + abs(vy) < 0.15 && simd_length(w) < 0.3 { still += h } else { still = 0 }
        }
        if let q = city.resolve(V2(c.x, c.z), min(0.2, s.thin)) {
            c.x = q.0.x
            c.z = q.0.y
            let e = simd_dot(v, q.1)
            if e < 0 { v -= q.1 * e * 1.3 }
        }
        centre = c
    }
}

extension Game {
    // The same three placements as the intact pile. Only the original street prop is marked broken.
    private func unpack(_ o: PropObj, _ id: Int) {
        guard let m = Scans.shared?.model("box") else { return }
        let f = norm(o.v), kick = min(2.4, len(o.v) * 0.22 + 0.5), side = perp(f),
            across = simd_dot(v3(side, 0), o.rot.act(V3(1, 0, 0))) < 0 ? -side : side
        o.node.removeFromParentNode()
        var key = -1
        for (j, at) in [V3.zero, V3(0.02, 0.335, -0.02), V3(0.46, 0, 0.03)].enumerated() {
            let n = Node(geometry: m.lods[0])
            n.lods = Array(zip(m.dist, m.lods.dropFirst()))
            if j == 1 { n.simdScale = V3(0.85, 0.8, 0.85) }
            let b = PropObj(o.prop, n, city), p = v3(o.p, o.y) + o.rot.act(at)
            b.single = true
            b.loose = true
            b.p = V2(p.x, p.z)
            b.y = p.y
            b.rot = o.rot * simd_quatf(angle: [0, 0.35, 1.4][j], axis: V3(0, 1, 0))
            let s = Float(j - 1)
            b.v = o.v + (across * s + f * (j == 1 ? -0.5 : 0.25)) * kick
            b.vy = o.vy + (j == 1 ? kick : 0)
            b.w = o.w + V3(s, 1 - abs(s), -s) * kick
            b.last = 0
            while props[key] != nil { key -= 1 }
            props[j == 0 ? id : key] = b
            scene.rootNode.addChildNode(n)
            b.show()
        }
    }
    /// Chairs, tables, bins, plants, crates and cones against vehicles, once for each step of the driving: pushed slowly they slide along, hit harder they are sent tumbling, and with a wall behind them they stop who pushes. Only what is near a vehicle that moves or is itself still falling costs anything
    func clutter(_ dt: Float, _ moving: [Vehicle]) {
        if props.isEmpty { return }
        let c = player.pos,
            near = moving.compactMap { v -> (Vehicle, Float)? in
                if dist(v.pos, c) >= 90 { return nil }
                return (v, Chassis.Outline.reach(v.c))
            }
        for (id, o) in props {
            if o.loose && o.still < 0.4 && o.t < 12 {
                o.t += dt
                let down = -o.vy
                o.tumble(dt, city)
                if down > 1.2 && o.vy >= 0 { audio.scene?.land(o.prop.kind, at: o.p, down) }
            }
            // A fallen parasol reaches much further from its foot than a standing one.
            let reach = o.loose ? max(2, o.kind.r) : 2
            for (v, r) in near {
                if simd_distance_squared(v.pos, o.p) > (r + reach) * (r + reach) || abs(v.y - o.y) > reach { continue }
                let s = o.kind, up = v.y
                guard let a = o.outline(up + 0.12, up + 1.12) else { continue }
                var q: [Chassis.Hit] = []
                city.solids.touch(
                    Chassis.Outline.now(v.c), v.pos, v.fwd, a, o.p, PropObj.f, o.loose ? 0.02 : 0.004, (v.vel - o.v) * dt * 1.5, &q)
                guard let e = q.max(by: { $0.deep < $1.deep }) else { continue }
                let n = e.n, m = Loose.mass[min(o.prop.kind, 9)] / (v.spec.mass * (o.single ? 3 : 1)), ra = e.at - v.pos,
                    mine = v.vel + V2(ra.y, -ra.x) * v.yaw
                let into = -simd_dot(mine - o.v, n)
                var c = o.centre
                let was = c, far = min(e.deep, 0.3)
                c.x -= n.x * far
                c.z -= n.y * far
                // no room behind it: it holds up who pushes
                var held: Float = 0
                if let b = city.resolve(V2(c.x, c.z), min(0.2, s.thin)) {
                    held = simd_dot(b.0 - V2(c.x, c.z), n)
                    c.x = b.0.x
                    c.z = b.0.y
                }
                o.node.unpark()
                if o.loose || into > 1.2 {
                    if !o.loose {
                        o.loose = true
                        broken.insert(o.prop.id)
                    }
                    o.still = 0
                    o.t = min(o.t, 6)
                    if into > 1.2 && o.t - o.last > 0.25 {
                        o.last = o.t
                        audio.scene?.knock(o.prop.kind, at: o.p, into)
                    }
                    if into > 0 && held < 0.002 {
                        var lo = Float.infinity, hi = -lo
                        for p in s.knobs {
                            let h = o.rot.act(p).y + o.y
                            lo = min(lo, h)
                            hi = max(hi, h)
                        }
                        let at = V3(e.at.x, clampf(up + 0.5, lo + 0.03, max(lo + 0.03, hi - 0.03)), e.at.y) - was,
                            d = simd_normalize(V3(-n.x, into > 4 ? 0.22 : 0.05, -n.y)),
                            j = 1.1 * into / (1 + simd_length_squared(simd_cross(at, d)) / s.k2)
                        o.push(at, d * j)
                        v.vel += n * j * m
                    }
                } else {
                    broken.insert(o.prop.id)
                    v.vel += n * max(0, into) * m
                }
                // only what goes into it is stopped: along it the way is free
                if held > 0.002 && o.prop.kind != 7 {
                    let go = simd_dot(v.pos - v.old.pos, n)
                    if go < 0 { v.pos -= n * go }
                    if simd_dot(V2(ra.y, -ra.x) * wrapPi(v.heading - v.old.heading), n) < 0 {
                        v.heading = v.old.heading
                        v.yaw *= 0.5
                    }
                    if held - max(0, into) * dt > 0.01 {
                        var c = v.c
                        c.pos += n * 0.003
                        if !city.hits(c).contains(where: { $0.deep > 0.006 }) { v.pos = c.pos }
                    }
                    let x = simd_dot(v.vel, n)
                    if x < 0 {
                        v.vel -= n * x
                        if -x >= Blow.threshold {
                            v.c.near.blow = Blow(e.at, n, -x, simd_dot(mine - o.v, perp(n)), e.at - ra, v.fwd)
                            dent(v, nil)
                        }
                        if x < -3.5 { crash(v, -x, nil) }
                    }
                    o.v *= 0.5
                    o.w *= 0.5
                }
                o.centre = c
                if !o.loose {
                    let u = city.under(o.p, 0)
                    o.y = u.h + (u.kerb <= 0 ? u.up : 0)
                    o.show()
                }
            }
            if o.prop.kind == 7 && o.loose && !o.single { unpack(o, id) }
        }
    }
}

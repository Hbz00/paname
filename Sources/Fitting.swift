import simd
import Foundation

/// Checks on people that need no picture: do their feet slide, do legs come through what they wear, does anything stick out below a hem. Everything is worked out on the processor.
enum Fitting {
    struct Skin { var p: [V3], n: [V3], kind: [UInt8], sub: [UInt8], idx: [UInt32] }
    /// a body as it stands at this moment, in its own space
    static func skin(_ node: Node, lod: Int = 0) -> Skin? {
        guard let g = lod == 0 ? node.geometry : node.lods[lod - 1].1, let rig = node.rig, let sk = g.skin else { return nil }
        let v = (g.vb.contents() + g.vo).bindMemory(to: PV.self, capacity: g.vn),
            b = (sk.0.contents() + sk.1).bindMemory(to: UInt8.self, capacity: g.vn * 8)
        var o = Skin(p: [], n: [], kind: [], sub: [], idx: [])
        o.p.reserveCapacity(g.vn)
        for i in 0..<g.vn {
            let q = v[i]
            var m = simd_float4x4(0)
            for j in 0..<4 {
                let w = Float(b[i * 8 + 4 + j]) / 255
                if w > 0 { m += w * rig.palette[Int(b[i * 8 + j])] }
            }
            let p = m * V4(q.px, q.py, q.pz, 1), n = m * V4(Geo.normal(q.n), 0)
            o.p.append(V3(p.x, p.y, p.z))
            o.n.append(simd_normalize(V3(n.x, n.y, n.z)))
            o.kind.append(UInt8(q.aux >> 28))
            o.sub.append(UInt8(q.aux >> 24 & 15))
        }
        o.idx = g.order(g.opaque)
        return o
    }
    /// walks somebody for a while over the ground there is, `each` after every sixtieth of a second. As in the game, the body goes up and down with what it stands on
    static func walk(_ b: Body, _ base: Node, _ secs: Float, _ speed: (Float) -> Float, turn: Float = 0, _ each: (Int, Float) -> Void) {
        var ph: Float = 0
        for i in 0..<Int(secs * 60) {
            let t = Float(i) / 60, v = speed(t)
            base.simdPosition += base.simdOrientation.act(V3(0, 0, 1)) * (v / 60)
            let h = Floor.high(V2(base.simdPosition.x, base.simdPosition.z))
            base.simdPosition.y = i == 0 ? h : damp(base.simdPosition.y, h, 10, 1 / 60)
            if turn != 0 { base.simdOrientation = simd_quatf(angle: turn / 60, axis: V3(0, 1, 0)) * base.simdOrientation }
            ph += Pose.cadence(v) / 60
            Visage.eye = base.simdPosition + V3(0, 1.5, 3)
            let p: Pose = v > 0.2 ? .move(ph, 0, Pose.amp(v)) : .idle(t)
            b.apply(p, p, speed: v, scene: nil, 1 / 60, 13, gaze: nil, at: base)
            each(i, v)
        }
    }
    /// the underside of both shoes: up to fourteen points each, the lowest in seven strips from heel to tip, inside and outside; and how high each lies above the ground when the shoe stands flat
    static func tread(_ n: Node, _ gap: Float) -> [[(Lab.Sole, Float)]] {
        guard let g = n.geometry, let rig = n.rig, let sk = g.skin else { return [[], []] }
        let v = (g.vb.contents() + g.vo).assumingMemoryBound(to: PV.self),
            b = (sk.0.contents() + sk.1).bindMemory(to: UInt8.self, capacity: g.vn * 8)
        return ["L", "R"].map { side in
            let f = Set(["Foot", "Toe0", "Toe0Nub"].compactMap { rig.index("Bip01 \(side) \($0)") })
            var c: [Lab.Sole] = []
            for i in 0..<g.vn where v[i].py < gap + 0.03 {
                let j = SIMD4(Int(b[i * 8]), Int(b[i * 8 + 1]), Int(b[i * 8 + 2]), Int(b[i * 8 + 3])),
                    k = V4(Float(b[i * 8 + 4]), Float(b[i * 8 + 5]), Float(b[i * 8 + 6]), Float(b[i * 8 + 7])) / 255
                var top = 0
                for q in 1..<4 where k[q] > k[top] { top = q }
                if f.contains(j[top]) { c.append(Lab.Sole(v: V3(v[i].px, v[i].py, v[i].pz), b: j, w: k)) }
            }
            guard let z0 = c.map(\.v.z).min(), let z1 = c.map(\.v.z).max(), z1 - z0 > 0.1 else { return [] }
            let mid = (c.map(\.v.x).min()! + c.map(\.v.x).max()!) / 2
            var o: [Int: Lab.Sole] = [:]
            for q in c {
                let k = min(Int((q.v.z - z0) / (z1 - z0) * 7), 6) * 2 + (q.v.x < mid ? 0 : 1)
                if o[k].map({ q.v.y < $0.v.y }) ?? true { o[k] = q }
            }
            return o.keys.sorted().map { (o[$0]!, max(o[$0]!.v.y - gap, 0)) }
        }
    }
    /// how far a shoe slides while it stands, in metres: worst and mean of all steps; steps a minute, how long a step is, and the share of the time a foot stands. Measured on the drawn shoe, whatever the walk itself thinks: a foot stands from the moment any point of its sole comes down to the ground until the last one leaves it, and what counts is how far a point moves over the ground while it touches it. A shoe that scrapes along the ground in full swing counts as well
    static func slip(_ w: Persona, _ v: Float) -> (worst: Float, mean: Float, steps: Float, reach: Float, stands: Float)? {
        guard let b = Body(w), let gap = b.motion?.gap else { return nil }
        let base = Node(), sole = tread(b.node, gap), S = w.tall
        if sole.contains(where: { $0.count < 8 }) { return nil }
        b.node.simdScale = V3(1, 1, 1) * S
        base.addChildNode(b.node)
        struct Step { var n = 0, gone = 0, from: [Int: V2] = [:], far: Float = 0 }
        var now = [Step(), Step()], all: [Float] = [], down = 0, seen = 0
        let near: Float = 0.006
        walk(b, base, 7, { _ in v }) { i, _ in
            if i < 90 { return }
            for k in 0..<2 {
                let P = sole[k].map { base.simdPosition + base.simdOrientation.act(Lab.place($0.0, b.rig) * S) },
                    on = P.indices.map { P[$0].y - Floor.high(V2(P[$0].x, P[$0].z)) - sole[k][$0].1 * S < near },
                    G = P.map { V2($0.x, $0.z) }
                seen += 1
                if ProcessInfo.processInfo.environment["SOLE"] == w.name && i < 200
                    && k == Int(ProcessInfo.processInfo.environment["FOOT"] ?? "0")
                {
                    print(
                        i, "\(b.motion!.s[k].way)",
                        P.indices.map { String(format: "%.0f/%.3f", (P[$0].y - Floor.high(G[$0]) - sole[k][$0].1 * S) * 1000, P[$0].z) }
                            .joined(separator: " "))
                }
                if on.contains(true) {
                    down += 1
                    var s = now[k]
                    s.n += 1
                    s.gone = 0
                    for q in on.indices {
                        if on[q] {
                            if let f = s.from[q] { s.far = max(s.far, simd_distance(f, G[q])) } else { s.from[q] = G[q] }
                        } else {
                            s.from[q] = nil
                        }
                    }
                    now[k] = s
                } else if now[k].n > 0 {
                    now[k].from = [:]
                    now[k].gone += 1
                    if now[k].gone > 6 {
                        all.append(now[k].far)
                        if ProcessInfo.processInfo.environment["SOLE"] == w.name {
                            print(String(format: "step ends at %d, foot %d: %.1f mm", i, k, now[k].far * 1000))
                        }
                        now[k] = Step()
                    }
                }
            }
        }  // a tip that touches again within a tenth of a second is still the same step
        if all.count < 3 { return (9, 9, 0, 0, 0) }
        let n = Float(all.count) / 5.5
        return (all.max()!, all.reduce(0, +) / Float(all.count), n * 60, v / n, Float(down) / Float(max(seen, 1)))
    }
    /// share of the leg's surface above the hem that lies more than 3 mm outside the coat or skirt, over one walk
    static func through(_ w: Persona, _ v: Float) -> (share: Float, worst: Float)? {
        guard let cast = Cast.shared, let f = cast.flaps(w).first, let b = Body(w) else { return nil }
        let base = Node()
        b.node.simdScale = V3(1, 1, 1) * w.tall
        base.addChildNode(b.node)
        var bad = 0, seen = 0, worst: Float = 0
        let hipI = 1
        walk(b, base, 4, { _ in v }) { i, _ in
            if i < 100 || i % 7 != 0 { return }
            let pts = b.cloth(0), R = f.rows, C = f.cols
            guard pts.count >= R * C, let s = skin(b.node) else { return }
            let hip = b.rig.spot(hipI), hem = (0..<C).map { pts[(R - 1) * C + $0].y }.max()!
            for x in s.p.indices where s.kind[x] == 0 && s.sub[x] >= 2 && s.p[x].y < hip.y - 0.10 && s.p[x].y > hem + 0.05 && x % 3 == 0 {
                let p = s.p[x]
                var best: Float = 1e9, at = 0
                for r in 1..<R {
                    for c in 0..<C {
                        let d = simd_distance_squared(pts[r * C + c], p)
                        if d < best {
                            best = d
                            at = r * C + c
                        }
                    }
                }
                let c = at % C, r = at / C
                if !f.loop && (c == 0 || c == C - 1) { continue }
                func q(_ r: Int, _ c: Int) -> V3 { pts[min(max(r, 0), R - 1) * C + (f.loop ? (c + C) % C : min(max(c, 0), C - 1))] }
                var out: Float = -1e9
                for (dr, dc) in [(0, 0), (-1, 0), (0, -1), (-1, -1)] where r + dr >= 0 && r + dr + 1 < R {
                    let a = q(r + dr, c + dc), e = q(r + dr, c + dc + 1), g = q(r + dr + 1, c + dc), n = simd_cross(g - a, e - a),
                        l = simd_length(n)
                    if l > 1e-8 {
                        let d = simd_dot(p - a, n / l)
                        out = out == -1e9 ? d : min(out, d)
                    }
                }
                seen += 1
                if out > 0.003 {
                    bad += 1
                    worst = max(worst, out)
                    if ProcessInfo.processInfo.environment["WHERE"] != nil && bad % 7 == 1 {
                        print(i, r, c, (p.x * 100).rounded(), ((p.y - hem) * 100).rounded(), (p.z * 100).rounded(), (out * 1000).rounded())
                    }
                }
            }
        }
        return (Float(bad) / Float(max(seen, 1)), worst)
    }
    /// what people in coats and skirts walk over and do: name, seconds, speed, turning, the ground
    struct Course {
        let name: String, secs: Float, v: (Float) -> Float, turn: (Float) -> Float, high: (V2) -> Float, low: (V2) -> Float
        var sit = false, car = false
    }
    static let courses: [Course] = {
        let flat: (V2) -> Float = { _ in 0 }, on: (Float) -> Float = { _ in 0 }
        func up(_ z: Float) -> Float { z < 1 ? 0 : (min(floor((z - 1) / 0.32), 24) + 1) * 0.16 }
        func hill(_ z: Float) -> Float { clampf(z - 1, 0, 8) * 0.5 }
        func kerbs(_ p: V2) -> Float { p.y.truncatingRemainder(dividingBy: 3.1) > 1.6 ? 0.16 : 0 }
        return [
            Course(name: "stroll", secs: 5, v: { _ in 0.9 }, turn: on, high: flat, low: flat),
            Course(name: "walk", secs: 5, v: { _ in 1.35 }, turn: on, high: flat, low: flat),
            Course(name: "brisk", secs: 5, v: { _ in 1.75 }, turn: on, high: flat, low: flat),
            Course(name: "run", secs: 5, v: { _ in 3.4 }, turn: on, high: flat, low: flat),
            Course(name: "fast run", secs: 5, v: { _ in 5 }, turn: on, high: flat, low: flat),
            Course(name: "kerbs", secs: 8, v: { _ in 1.35 }, turn: on, high: kerbs, low: flat),
            Course(name: "run over kerbs", secs: 5, v: { _ in 3.4 }, turn: on, high: kerbs, low: flat),
            Course(name: "stairs up", secs: 8, v: { _ in 0.9 }, turn: on, high: { up($0.y) }, low: { hill($0.y) }),
            Course(name: "stairs down", secs: 8, v: { _ in 0.9 }, turn: on, high: { up(9 - $0.y) }, low: { hill(9 - $0.y) }),
            Course(
                name: "start and stop", secs: 8,
                v: { t in
                    1.5 * smooth(0, 0.4, t.truncatingRemainder(dividingBy: 2))
                        * (1 - smooth(1.1, 1.5, t.truncatingRemainder(dividingBy: 2)))
                }, turn: on, high: flat, low: flat),
            Course(
                name: "turns", secs: 8, v: { _ in 1.35 }, turn: { t in 2.6 * (t.truncatingRemainder(dividingBy: 2.4) < 1.2 ? 1 : -1) },
                high: flat, low: flat), Course(name: "stands", secs: 5, v: { _ in 0 }, turn: on, high: flat, low: flat),
            Course(name: "sits down", secs: 5, v: { _ in 0 }, turn: on, high: flat, low: flat, sit: true),
            Course(name: "gets into a car", secs: 5, v: { _ in 0 }, turn: on, high: flat, low: flat, sit: true, car: true)
        ]
    }()
    /// one person on one course, `each` after every sixtieth of a second: which one, how much time has passed, and the speed
    static func tour(_ b: Body, _ base: Node, _ c: Course, _ each: (Int, Float) -> Void) {
        if c.car {
            board(b, base, c, each)
            return
        }
        var ph: Float = 0
        for i in 0..<Int(c.secs * 60) {
            let t = Float(i) / 60, sp = c.v(t), a = c.turn(t)
            base.simdPosition += base.simdOrientation.act(V3(0, 0, 1)) * (sp / 60)
            let h = Floor.high(V2(base.simdPosition.x, base.simdPosition.z))
            base.simdPosition.y = i == 0 ? h : damp(base.simdPosition.y, h, 10, 1 / 60)
            if a != 0 { base.simdOrientation = simd_quatf(angle: a / 60, axis: V3(0, 1, 0)) * base.simdOrientation }
            ph += Pose.cadence(sp) / 60
            let p: Pose = sp > 0.2 ? .move(ph, Pose.runs(sp), Pose.amp(sp)) : .idle(t)
            b.apply(p, p, speed: sp, scene: c.sit && t > 1 ? "sit" : nil, 1 / 60, 13, gaze: nil, at: base)
            each(i, t)
        }
    }
    /// the same for somebody who stands beside a small car for a second, then gets in behind the wheel and drives off, moved by what moves the driver in the game
    private static func board(_ b: Body, _ base: Node, _ c: Course, _ each: (Int, Float) -> Void) {
        guard let p = Perch.of(.hatch) else { return }
        let hw = Spec.all[.hatch]!.W / 2, dt: Float = 1 / 60
        base.simdPosition = V3(hw + 0.58, 0, p.hip.z + 0.05)
        base.simdOrientation = simd_quatf(angle: -1.45, axis: V3(0, 1, 0))
        var q = Body.Saddle(), ch: Change? = nil
        for i in 0..<Int(c.secs * 60) {
            let t = Float(i) * dt
            if t < 1 {
                b.apply(.idle(t), .idle(t), speed: 0, scene: nil, dt, 13, gaze: nil, at: base)
            } else {
                if ch == nil {
                    ch = Change(
                        from: b.shot, dur: 0.95, leg: 1, duck: 0.95, side: 1, sill: 0.35, lid: Change.lid(.hatch),
                        crown: b.stand?.out.crown ?? [])
                    b.node.simdPosition = V3(p.hip.x, p.floor, p.hip.z)
                }
                ch!.t = t - 1
                b.ride(p, &q, steer: 0.2 * sin(max(0, t - 2.5)), speed: max(0, t - 2.5) * 4, near: true, change: ch!.over ? nil : ch, dt)
            }
            each(i, t)
        }
    }
    /// where a line from `a` to `b` goes through a triangle, 0...1
    static func cut(_ a: V3, _ b: V3, _ p: V3, _ q: V3, _ r: V3) -> Float? {
        let d = b - a, e = q - p, f = r - p, h = simd_cross(d, f), k = simd_dot(e, h)
        if abs(k) < 1e-9 { return nil }
        let s = a - p, u = simd_dot(s, h) / k
        if u < 0 || u > 1 { return nil }
        let n = simd_cross(s, e), v = simd_dot(d, n) / k
        if v < 0 || u + v > 1 { return nil }
        let t = simd_dot(f, n) / k
        return t >= 0 && t <= 1 ? t : nil
    }
    /// how one garment does on one course: the share of the leg that should be covered and lies more than 3 mm outside, and how deep; how wide the rows stand against the way they were sewn; how far a thread from waist to hem is stretched at most; and how much its points tremble: what is left of their way over the body when everything smooth is taken out, in millimetres
    struct Hang { var out: Float = 0, deep: Float = 0, wide: Float = 0, shake: Float = 0, long: Float = 0, at = "" }
    static func hang(_ b: Body, _ w: Persona, _ k: Int, _ c: Course) -> Hang {
        let f = Cast.shared!.flaps(w)[k], base = Node(), R = f.rows, C = f.cols
        b.node.simdScale = V3(1, 1, 1) * w.tall
        base.addChildNode(b.node)
        b.settle()
        var bad = 0, seen = 0, o = Hang(), wide: Float = 0, frames: Float = 0, shake: Float = 0, p1: [V3] = [], p2: [V3] = [], p3: [V3] = []
        let g = b.node.geometry!, v = (g.vb.contents() + g.vo).bindMemory(to: PV.self, capacity: g.vn), sit = c.sit, hipY = b.rig.pivot[1].y
        let leg = (0..<g.vn).filter { v[$0].aux >> 28 == 0 && v[$0].aux >> 24 & 15 >= 2 && $0 % 3 == 0 && v[$0].py < hipY - 0.10 },
            L = b.limbs!.legs
        func width(_ q: [V3], _ r: Int) -> Float {
            var m = V3(0, 0, 0)
            for i in 0..<C { m += q[r * C + i] }
            m /= Float(C)
            var s: Float = 0
            for i in 0..<C {
                let d = q[r * C + i] - m
                s += simd_length(V2(d.x, d.z))
            }
            return s
        }
        let sewn = (0..<R).map { max(width(f.p, $0), 0.01) }
        tour(b, base, c) { i, t in
            let S = w.tall, q = b.cloth(k)
            if i < 50 || q.count < R * C { return }
            frames += 1
            for c in 0..<C {
                var a: Float = 0, e: Float = 0
                for r in 1..<R {
                    a += simd_distance(q[r * C + c], q[(r - 1) * C + c])
                    e += simd_distance(f.p[r * C + c], f.p[(r - 1) * C + c])
                }
                o.long = max(o.long, a / e)
            }
            if !sit { wide += (1..<R).map { width(q, $0) / sewn[$0] }.max()! }
            let W = q.map { $0 * S }
            if p3.count == W.count {
                var s: Float = 0
                for x in C..<(R * C) { s += simd_length(W[x] - 3 * p1[x] + 3 * p2[x] - p3[x]) }
                shake += s / Float((R - 1) * C) / 8
            }
            p3 = p2
            p2 = p1
            p1 = W
            if i % 6 != 0 || sit && t < 1.6 { return }
            let hip = b.rig.spot(1), sk = (g.skin!.0.contents() + g.skin!.1).bindMemory(to: UInt8.self, capacity: g.vn * 8),
                pal = b.rig.palette
            // as far as the leg comes out at the hem, or between the fronts of a coat, it is not covered: where the line from hip to knee to ankle goes through the opening, counted in thighs and shins. Nor is what lies past the edge of the hem
            var mid = V3(0, 0, 0)
            for y in 0..<C { mid += q[(R - 1) * C + y] }
            mid /= Float(C)
            func opening(_ a: V3, _ b: V3) -> Float? {
                var t: Float = 9
                for y in 0..<C { if let u = cut(a, b, mid, q[(R - 1) * C + y], q[(R - 1) * C + (y + 1) % C]) { t = min(t, u) } }
                if !f.loop {
                    for r in 0..<(R - 1) {
                        let e = q[r * C], g = q[r * C + C - 1], h = q[(r + 1) * C], k = q[(r + 1) * C + C - 1]
                        if let u = cut(a, b, e, g, h) ?? cut(a, b, g, k, h) { t = min(t, u) }
                    }
                }
                return t < 2 ? t : nil
            }
            let A = L.map { [b.rig.spot($0.thigh), b.rig.spot($0.calf), b.rig.spot($0.foot)] },
                leaves = A.map { a in opening(a[0], a[1]) ?? opening(a[1], a[2]).map { 1 + $0 } ?? 9 }
            for x in leg {
                var m = V4(0, 0, 0, 0)
                for j in 0..<4 {
                    let w = Float(sk[x * 8 + 4 + j]) / 255
                    if w > 0 { m += w * (pal[Int(sk[x * 8 + j])] * V4(v[x].px, v[x].py, v[x].pz, 1)) }
                }
                let P = V3(m.x, m.y, m.z)
                let a = A[v[x].px > 0 ? 0 : 1], u0 = simd_dot(P - a[0], a[1] - a[0]) / simd_length_squared(a[1] - a[0]),
                    u1 = simd_dot(P - a[1], a[2] - a[1]) / simd_length_squared(a[2] - a[1]),
                    far =
                        u1 > 0
                            && simd_distance_squared(P, a[1] + (a[2] - a[1]) * min(u1, 1))
                                < simd_distance_squared(P, a[0] + (a[1] - a[0]) * clampf(u0, 0, 1))
                        ? 1 + u1 : u0
                if far > leaves[v[x].px > 0 ? 0 : 1] - 0.12 || far < 0.22 { continue }
                var best: Float = 1e9, at = 0
                for y in C..<(R * C) {
                    let d = simd_distance_squared(q[y], P)
                    if d < best {
                        best = d
                        at = y
                    }
                }
                let cc = at % C, r = at / C
                if !f.loop && (cc == 0 || cc == C - 1) || r == R - 1 && simd_dot(P - q[at], q[at] - q[at - C]) > 0 { continue }
                func n(_ r: Int, _ c: Int) -> V3 { q[min(max(r, 0), R - 1) * C + (f.loop ? (c + C) % C : min(max(c, 0), C - 1))] }
                var out: Float = -1e9
                for (dr, dc) in [(0, 0), (-1, 0), (0, -1), (-1, -1)] where r + dr >= 0 && r + dr + 1 < R {
                    let a = n(r + dr, cc + dc), e = n(r + dr, cc + dc + 1), g = n(r + dr + 1, cc + dc), z = simd_cross(g - a, e - a),
                        l = simd_length(z)
                    if l > 1e-8 {
                        let d = simd_dot(P - a, z / l)
                        out = out == -1e9 ? d : min(out, d)
                    }
                }
                seen += 1
                if out > 0.003 && opening(a[far > 1 ? 1 : 0], P) != nil { continue }
                if out > 0.003, ProcessInfo.processInfo.environment["WHERE"] == w.name {
                    print(
                        String(
                            format: "%@ %.2f s leg %d far %.2f leaves %.2f out %.0f mm r %d c %d near %.0f mm at %.2f %.2f %.2f", c.name, t,
                            v[x].px > 0 ? 0 : 1, far, leaves[v[x].px > 0 ? 0 : 1], out * 1000, r, cc, best.squareRoot() * 1000, P.x, P.y,
                            P.z))
                }
                if out > 0.003 {
                    bad += 1
                    if out > o.deep {
                        o.deep = out
                        o.at = String(
                            format: "%.2f s, %.0f cm below the hip, %.0f cm to the %@, %.0f cm %@", t, (hip.y - P.y) * 100, abs(P.x) * 100,
                            P.x > 0 ? "left" : "right", abs(P.z) * 100, P.z > 0 ? "ahead" : "behind")
                    }
                }
            }
        }
        o.out = Float(bad) / Float(max(seen, 1))
        o.wide = wide / max(frames, 1)
        o.shake = shake / max(frames, 1) * 1000
        return o
    }
    /// everybody in a coat or a skirt on every course
    static func hangs(_ ws: [Persona], only: [String] = []) -> [(Bool, String)] {
        guard let cast = Cast.shared else { return [] }
        let l = ws.filter { w in cast.flaps(w).contains { $0.kind != .scarf } }, high = Floor.high, low = Floor.ground, gust = Swing.gust
        defer {
            Floor.high = high
            Floor.ground = low
            Swing.gust = gust
        }
        Swing.gust = V3(0.5, 0, 0.2)
        var res: [(Bool, String)] = []
        Visage.eye = V3(0, 1.5, 3)
        for c in courses where only.isEmpty || only.contains(c.name) {
            Floor.high = c.high
            Floor.ground = c.low
            let bodies = l.map { Body($0) }
            var r = [Hang](repeating: Hang(), count: l.count)
            Swing.close = true
            r.withUnsafeMutableBufferPointer { p in
                let u = UncheckedBox(p)
                DispatchQueue.concurrentPerform(iterations: l.count) { i in
                    if let b = bodies[i] { u.v[i] = hang(b, l[i], cast.flaps(l[i]).firstIndex { $0.kind != .scarf }!, c) }
                }
            }
            Swing.close = false
            let o = r.indices.sorted { r[$0].out > r[$1].out }
            func top(_ k: KeyPath<Hang, Float>, _ f: String, _ m: Float) -> String {
                r.indices.sorted { r[$0][keyPath: k] > r[$1][keyPath: k] }.prefix(3).map {
                    String(format: f, r[$0][keyPath: k] * m) + " " + l[$0].name
                }.joined(separator: ", ")
            }
            let rest = "longest " + top(\.long, "%.2f", 1) + "; trembles " + top(\.shake, "%.2f mm", 1)
            res.append(
                (
                    r[o[0]].out < 0.01,
                    "\(l.count) coats and skirts, \(c.name): leg outside " + top(\.out, "%.2f %%", 100) + "; deepest "
                        + top(\.deep, "%.0f mm", 1000) + (r[o[0]].out > 0 ? " (\(l[o[0]].name) at \(r[o[0]].at))" : "")
                        + "; width against the cut " + top(\.wide, "%.2f", 1) + "; " + rest
                ))
        }
        return res
    }
    /// scanned cloth that should be hidden but sticks out below the hem or a cuff: how many triangles
    static func leftovers(_ w: Persona) -> Int? {
        guard let cast = Cast.shared, w.outfit.contains(where: { $0.over }), cast.flaps(w).count >= 0, let n = Body(w)?.node,
            let s = skin(n)
        else { return nil }
        let sew = s.p.indices.filter { s.kind[$0] == 4 }
        if sew.isEmpty { return nil }
        let hip = n.rig!.pivot[1].y, low = sew.filter { abs(s.p[$0].x) < 0.22 && s.p[$0].y > hip - 0.75 }.map { s.p[$0].y }.min() ?? 0
        var bad = 0
        for t in stride(from: 0, to: s.idx.count, by: 3) {
            let a = Int(s.idx[t]), b = Int(s.idx[t + 1]), c = Int(s.idx[t + 2])
            if s.kind[a] != 0 || s.sub[a] > 1 { continue }
            let y = [s.p[a].y, s.p[b].y, s.p[c].y]
            if abs(s.p[a].x) < 0.22, y.min()! < low - 0.002, y.max()! - y.min()! > 0.012 { bad += 1 }
        }
        return bad
    }
    /// everything at once, a line each; false means it failed
    static func all(_ ws: [Persona]) -> [(Bool, String)] {
        var o: [(Bool, String)] = []
        Cast.shared?.prepare(ws)
        if let w = ws.first {
            let seed = w.walk % 2 == 0 ? 1 : 2,
                gait = Gait(
                    w, Outline(), { $0.hasSuffix("walk_neutral") || $0.hasSuffix("run_neutral") ? Scans.shared?.clip($0) : nil }, seed,
                    strides: nil)
            o.append(
                (
                    gait?.ways.count == 2 && gait?.ways.first?.clip.name.hasSuffix("walk_neutral") == true
                        && Gait(w, Outline(), { $0.hasSuffix("walk_neutral") ? Scans.shared?.clip($0) : nil }, seed, strides: nil) == nil,
                    "a missing alternate leaves a walk and a run, a missing run rejects the gait"
                ))
        }
        for v in [Float(0.9), 1.3, 1.65] {
            var worst: Float = 0, sum: Float = 0, who = "", lo: Float = 9, hi: Float = 0, part: Float = 0
            for w in ws {
                if let s = slip(w, v) {
                    if s.worst > worst {
                        worst = s.worst
                        who = w.name
                    }
                    sum += s.mean
                    lo = min(lo, s.reach)
                    hi = max(hi, s.reach)
                    part += s.stands
                    if ProcessInfo.processInfo.environment["WHERE"] != nil {
                        print(
                            String(
                                format: "%@ %.2f m/s: worst %.1f mean %.1f mm, %.0f steps a minute, stands %.0f %%", w.name, v,
                                s.worst * 1000, s.mean * 1000, s.steps, s.stands * 100))
                    }
                }
            }
            o.append(
                (
                    worst <= 0.010 && lo > 0.2,
                    String(
                        format:
                            "feet stay where they are put at %.2f m/s: worst %.1f mm (%@), mean %.1f mm; a step is %.2f to %.2f m, a foot stands %.0f %% of the time",
                        v, worst * 1000, who, sum / Float(ws.count) * 1000, lo, hi, part / Float(ws.count) * 100)
                ))
        }
        var most: Float = 0, deep: Float = 0, who = ""
        for w in ws {
            if let t = through(w, 1.35), t.share > most {
                most = t.share
                deep = t.worst
                who = w.name
            }
        }
        o.append(
            (
                most < 0.01,
                String(
                    format: "legs stay inside coats and skirts: at most %.2f %% of the surface outside, %.1f mm (%@)", most * 100,
                    deep * 1000, who)
            ))
        o += Seams.check(ws)
        o += NeckCheck.check(ws)
        let left = ws.compactMap { w in leftovers(w).map { (w.name, $0) } }.filter { $0.1 > 0 }
        o.append(
            (
                left.isEmpty,
                "nothing of the scanned shirt below a hem: "
                    + (left.isEmpty ? "none" : left.map { "\($0.0) \($0.1)" }.joined(separator: ", "))
            ))
        return o
    }
}

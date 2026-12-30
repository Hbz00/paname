import Foundation
import QuartzCore
import simd

/// The town as it is built, cut level at the heights between a bumper and a bonnet: what a vehicle could run into, whatever shapes City.cols knows. For tests.
final class Cuts {
    // y: height in the world; up: above the ground; of: number of the model, -1 for what is built into the town, -2 - m for part m of a house
    struct Cut { var a: V2, b: V2, y: Float, up: Float, of: Int32, m: UInt8 = 0 }
    // above the bonnets only what stands out from a wall
    static let at: [Float] = [0.36, 0.60, 0.84, 1.04, 1.30, 1.70, 2.10, 2.30, 2.50, 2.90], s: Float = 4
    static let soft = Set(
        [M.leaf, .foliage, .blade, .grass, .glowCard, .beam, .marker, .stain, .stencil, .mark, .print].map { UInt8($0.rawValue) })
    var cuts: [Cut] = [], cells: [Int: [Int32]] = [:]
    init(_ c: City) {
        let W = c.world
        var jobs: [(Geo, SInst?, Int32)] = (W.chunks + W.details).map { ($0, nil, -1) }
        for q in W.cells.flatMap({ $0.2 }) {
            let m = W.models[q.model].lods
            jobs.append((m[min(1, m.count - 1)], q.inst, Int32(q.model)))
        }
        for b in W.blds {
            for r in b.runs {
                let m = W.models[r.model].lods
                for k in r.first..<(r.first + r.count) { jobs.append((m[min(1, m.count - 1)], W.insts[k], Int32(-2 - r.model))) }
            }
        }
        let n = 48
        var out = [[Cut]](repeating: [], count: n)
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: n) { t in
            var o: [Cut] = []
            var i = t
            while i < jobs.count {
                let (m, q, of) = jobs[i]
                i += n
                if let q {
                    let g = City.ground(V2(q.pos.x, q.pos.z))
                    if q.pos.y - g > 14 { continue }
                }
                func world(_ p: V3) -> V3 {
                    guard let q else { return p }
                    let x = V4(p, 1)
                    return V3(simd_dot(q.r0, x), simd_dot(q.r1, x), simd_dot(q.r2, x))
                }
                m.triangles { p0, p1, p2, mat in
                    let p = [world(p0), world(p1), world(p2)], lo = min(p[0].y, p[1].y, p[2].y), hi = max(p[0].y, p[1].y, p[2].y),
                        mid = (p[0] + p[1] + p[2]) / 3
                    let g = City.ground(V2(mid.x, mid.z))
                    if lo > g + 2.9 || hi < g + 0.36 || hi - lo < 0.004 { return }
                    let up = !Cuts.soft.contains(mat) && (of > -2 || max(p0.z, p1.z, p2.z) > 0.06)
                    if !up && lo > g + 1.04 { return }
                    let nn = simd_cross(p[1] - p[0], p[2] - p[0]), steep = abs(nn.y) < 0.9 * simd_length(nn)
                    for h in Cuts.at {
                        let y = g + h
                        if y <= lo || y >= hi || h > 1.1 && !up { continue }
                        var e: [V2] = []
                        for k in 0..<3 {
                            let a = p[k], b = p[(k + 1) % 3]
                            if (a.y > y) != (b.y > y) {
                                let u = (y - a.y) / (b.y - a.y)
                                e.append(V2(a.x + (b.x - a.x) * u, a.z + (b.z - a.z) * u))
                            }
                        }
                        if e.count == 2 && dist(e[0], e[1]) > 0.002 && abs(y - City.ground((e[0] + e[1]) / 2) - h) < 0.12 && steep {
                            o.append(Cut(a: e[0], b: e[1], y: y, up: h, of: of, m: mat))
                        }
                    }
                }
            }
            lock.lock()
            out[t] = o
            lock.unlock()
        }
        // flowers give way
        cuts = out.flatMap { $0 }
        let beds = c.lawns.map { q in q.reduce((V2(1e9, 1e9), V2(-1e9, -1e9))) { (simd_min($0.0, $1), simd_max($0.1, $1)) } }
        cuts.removeAll { q in
            q.of == -1 && q.m == UInt8(M.plain.rawValue) && q.y - City.ground(q.a) < 0.7
                && c.lawns.indices.contains {
                    q.a.x > beds[$0].0.x && q.a.y > beds[$0].0.y && q.a.x < beds[$0].1.x && q.a.y < beds[$0].1.y
                        && polyContains(c.lawns[$0], q.a)
                }
        }
        // steps are ground
        cuts.removeAll { q in
            q.of == -1
                && c.flights.contains { f in
                    let r = q.a - f.from, s = simd_dot(r, f.down)
                    return s > -0.5 && s < Float(f.y.count) * f.deep + 0.5 && abs(simd_dot(r, perp(f.down))) < f.half + 0.05
                }
        }
        for (i, q) in cuts.enumerated() {
            let u = simd_min(q.a, q.b) / Cuts.s, v = simd_max(q.a, q.b) / Cuts.s
            for x in Int(floor(u.x))...Int(floor(v.x)) {
                for y in Int(floor(u.y))...Int(floor(v.y)) {
                    cells[City.key(V2(Float(x) + 0.5, Float(y) + 0.5), 1), default: []].append(Int32(i))
                }
            }
        }
    }
    @inline(__always) func near(_ p: V2, _ R: Float, _ f: (Int, Cut) -> Void) {
        let u = (p - R) / Cuts.s, v = (p + R) / Cuts.s
        for x in Int(floor(u.x))...Int(floor(v.x)) {
            for y in Int(floor(u.y))...Int(floor(v.y)) {
                for i in cells[City.key(V2(Float(x) + 0.5, Float(y) + 0.5), 1)] ?? [] { f(Int(i), cuts[Int(i)]) }
            }
        }
    }
    static func name(_ of: Int32) -> String {
        of == -1 ? "town" : (of >= 0 ? "\(World.names[Int(of)]) #\(of)" : "house part \(World.names[Int(-2 - of)]) #\(-2 - of)")
    }
}

/// Points of a vehicle as it is drawn from close by, part by part: body without its mirrors, fork, wheels.
struct Cloud {
    // tall: a van or a bus above the bonnet, storey by storey
    var body: [V3] = [], fork: [V3] = [], wheel: [V3] = [], tall: [(Float, Float, [V3])] = []
    static func rim(_ q: [V3]) -> [V3] {
        var o: [V3] = [], y: Float = 0.1
        while y < 1.3 {
            let l = q.filter { $0.y >= y && $0.y < y + 0.12 }
            for h in Chassis.Outline.hull(l.map { V2($0.x, $0.z) }) { o.append(l.first { $0.x == h.x && $0.z == h.y }!) }
            y += 0.12
        }
        return o
    }
    init(_ k: Kind, _ m: CarModels) {
        func v(_ g: Geo) -> [V3] { g.corners.map { V3($0.px, $0.py, $0.pz) } }
        body = Cloud.rim(m.skin(k, (0..<12).map { 0.1 + Float($0) * 0.12 + 0.0601 }))
        if k == .scooter {
            let q = v(m.forks.lods[0]) + v(m.legs.lods[0]), y = CarModels.wheelPos(k)[0].y
            fork = Cloud.rim(q.map { $0 + V3(0, y, 0) }).map { $0 - V3(0, y, 0) }
        }
        // The foot of a steep windscreen sticks out much further than the top. Overlap the two cuts by the margins in higher.
        if Spec.all[k]!.H > 1.7 {
            let F: [(Float, Float)] = [(1.15, 1.45), (1.45, 1.8), (1.8, 2.04), (1.98, 2.2), (2.2, 2.4), (2.4, 2.7), (2.7, 3.2)],
                q = m.skin(k, F.flatMap { [$0.0 + 0.001, $0.1 - 0.001] })
            for (lo, hi) in F {
                let l = q.filter { $0.y > lo && $0.y < hi }
                if l.count > 2 {
                    let top = min(hi, l.map(\.y).max()!)
                    tall.append((lo, top, Chassis.Outline.hull(l.map { V2($0.x, $0.z) }).map { V3($0.x, (lo + top) / 2, $0.y) }))
                }
            }
        }
        // the tyres' own surface, coarsely: the outermost point for every 15 degrees and every fifth of the width
        var far: [Int: V3] = [:]
        let w = v(m.wheel(k, 0).geometry!), R = CarModels.wheelPos(k)[0].y
        for p in w {
            let r = len(V2(p.y, p.z))
            if r < R * 0.85 { continue }
            let i = Int((atan2(p.y, p.z) / 0.2618).rounded()) * 10 + Int((p.x / CarModels.tyre(k) * 5).rounded())
            if r > far[i].map({ len(V2($0.y, $0.z)) }) ?? 0 { far[i] = p }
        }
        wheel = Array(far.values)
        if k != .scooter {
            let h = Set(Chassis.Outline.hull(body.map { V2($0.x, $0.z) }).map { SIMD2<Float>($0.x, $0.y) })
            var seen = Set<SIMD2<Float>>()
            body = body.filter { h.contains(V2($0.x, $0.z)) && seen.insert(V2($0.x, $0.z)).inserted }
        }
    }
}

extension SelfTest {
    /// what a run into something came to
    struct Bang {
        var shiver: Float = 0, built: Float = 0 /* how deep in what is built, not in what falls over */, met = false, body = 0, wheel = 0,
            deep: Float = 0, sunk: Float = 0, by = "", how = "", thrown = false, shook = false, stuck = false, away: Float = 0,
            rest: Float = 0, roof = 0, glass = 0, high: Float = 0, bent: Float = 0, above = "", beside = ""
    }
    static var clouds: [Kind: Cloud] = [:], tracing = false, deepest = ""
    /// the drawn vehicle seen from above, between 15 cm and 1.1 m over the ground it stands on, and how far its tyres are under the road
    static func drawn(_ v: Vehicle) -> ([V2], Float) {
        let q = clouds[v.kind]!, M = v.node.local, S = M * v.shell.local, two = v.kind == .scooter
        var h: [V2] = []
        let p0 = v.node.simdPosition, up = p0.y - City.ground(V2(p0.x, p0.z))
        func put(_ T: simd_float4x4, _ l: [V3]) {
            for p in l {
                let w = T * V4(p, 1), y = w.y - City.ground(V2(w.x, w.z)) - up
                if y > 0.14 && y < (two ? 1.33 : 1.12) { h.append(V2(w.x, w.z)) }
            }
        }
        put(S, q.body)
        if let f = v.fork { put(S * f.local, q.fork) }
        var sunk: Float = -9
        for w in v.wheels {
            let T = (two ? S : M) * w.local * (w.children.first?.local ?? matrix_identity_float4x4)
            put(T, q.wheel)
            for p in q.wheel {
                let x = T * V4(p, 1), z = V2(x.x, x.z), u = g.city.under(z, 0)
                let d = u.h + (u.kerb <= 0 ? u.up : 0) - x.y
                if d > sunk {
                    sunk = d
                    if tracing { deepest = String(format: " at %.2f, %.2f h %.2f up %.2f kerb %.2f", z.x, z.y, u.h, u.up, u.kerb) }
                }
            }
        }
        return (Chassis.Outline.hull(h), sunk)
    }
    /// the same above the bonnet: how deep the town is inside the upper storeys of a van or a bus, and inside a mirror as it stands at that moment
    static func higher(_ v: Vehicle, _ cuts: Cuts) -> ((Float, String), (Float, String)) {
        let M = v.node.local * v.shell.local, up = v.y - City.ground(v.pos)
        func deep(_ q: [V3], _ T: simd_float4x4, _ lo: Float, _ hi: Float) -> (Float, String) {
            let H = Chassis.Outline.hull(
                q.map {
                    let w = T * V4($0, 1)
                    return V2(w.x, w.z)
                })
            if H.count < 3 { return (0, "") }
            let o = Chassis.Outline(H, most: 99), at = H.reduce(V2(0, 0), +) / Float(H.count)
            var b: (Float, String) = (0, "")
            let R = H.map { dist($0, at) }.max()!
            cuts.near(at, R) { _, c in
                let e = c.up - up
                if e < lo + 0.02 || e > hi - 0.03 || simd_reduce_max(simd_max(simd_min(c.a, c.b) - at, at - simd_max(c.a, c.b))) > R {
                    return
                }
                let n = max(1, Int(dist(c.a, c.b) / 0.05))
                for t in 0...n {
                    let z = mix2(c.a, c.b, Float(t) / Float(n)), k = o.inside(z)
                    if k > b.0 { b = (k, Cuts.name(c.of) + (tracing ? String(format: " %.2f, %.2f up %.2f", z.x, z.y, c.up) : "")) }
                }
            }
            return b
        }
        let a = (clouds[v.kind]?.tall ?? []).map { deep($0.2, M, $0.0, $0.1) }.max { $0.0 < $1.0 } ?? (0, "")
        guard let w = g.models.wings[v.kind] else { return (a, (0, "")) }
        let m = (0..<2).map { i in
            !v.mirrors.isEmpty && v.mirrors[i].isHidden
                ? (0, "")
                : deep(
                    w.rim.map { V3(i == 0 ? $0.x : -$0.x, w.lo, $0.y) }, v.mirrors.isEmpty ? M : M * v.mirrors[i].local, w.lo - 0.01,
                    w.hi + 0.01)
        }.max { $0.0 < $1.0 }!
        return (a, m)
    }
    /// how deep two convex outlines are inside each other
    static func overlap(_ a: [V2], _ b: [V2]) -> Float {
        var s = -Float.infinity
        for (p, q) in [(a, b), (b, a)] {
            for i in p.indices {
                let e = p[(i + 1) % p.count] - p[i]
                if len(e) < 1e-5 { continue }
                let m = -perp(norm(e))
                s = max(s, q.map { simd_dot($0 - p[i], m) }.min()!)
            }
        }
        return -s
    }
    /// how deep the town is inside an outline: by its triangles and by the shapes people walk into
    static func enters(_ H: [V2], _ at: V2, _ y: Float, _ cuts: Cuts) -> (Float, String) {
        let o = Chassis.Outline(H, most: 99), c: City = g.city
        var d: Float = 0, by = "", lo = H[0], hi = H[0]
        for p in H {
            lo = simd_min(lo, p)
            hi = simd_max(hi, p)
        }
        let up = y - City.ground(at)
        cuts.near(at, o.p.map { dist($0, at) }.max()!) { _, q in
            let e = q.up - up
            if e < 0.14 || e > 1.12 || min(q.a.x, q.b.x) > hi.x || max(q.a.x, q.b.x) < lo.x || min(q.a.y, q.b.y) > hi.y
                || max(q.a.y, q.b.y) < lo.y
            {
                return
            }
            let n = max(1, Int(dist(q.a, q.b) / 0.08))
            for t in 0...n {
                let k = o.inside(mix2(q.a, q.b, Float(t) / Float(n)))
                if k > d {
                    d = k
                    by = Cuts.name(q.of)
                    if tracing {
                        let z = mix2(q.a, q.b, Float(t) / Float(n))
                        by += String(format: " %.2f, %.2f up %.2f, %.3f from a shape", z.x, z.y, q.y - City.ground(z), c.solids.depth(z).0)
                    }
                }
            }
        }
        var R: Float = 0
        for p in H { R = max(R, dist(p, at)) }
        c.solids.near(at, R) { i, s in
            let p = Array(c.solids.pts[s.at..<(s.at + s.n)])
            if s.n > 2 {
                let k = overlap(H, p)
                if k > d {
                    d = k
                    by = "shape \(i)"
                }
            } else {
                let n = s.n == 1 ? 0 : max(1, Int(dist(p[0], p[1]) / 0.08))
                for t in 0...n {
                    let k = o.inside(n == 0 ? p[0] : mix2(p[0], p[1], Float(t) / Float(n))) + s.r
                    if k > d {
                        d = k
                        by = "shape \(i)"
                    }
                }
            }
        }
        return (d, by)
    }
    /// a thing that gives way as it is drawn, seen from above, where a vehicle at height y can meet it
    static func lying(_ o: PropObj, _ y: Float) -> [V2] {
        let M = o.node.local,
            q =
                skins[o.shapeKey]
                ?? {
                    let l = o.node.geometry!.corners.map { V3($0.px, $0.py, $0.pz) }
                    var h = Cloud.rim(l)
                    for i in 0..<160 {
                        let y = 1 - (Float(i) + 0.5) / 80, r = (1 - y * y).squareRoot(), a = Float(i) * 2.39996,
                            d = V3(cos(a) * r, y, sin(a) * r)
                        h.append(l.max { simd_dot($0, d) < simd_dot($1, d) }!)
                    }
                    skins[o.shapeKey] = h
                    return h
                }()
        var h: [V2] = []
        for p in q {
            let w = M * V4(p, 1)
            if w.y > y + 0.14 && w.y < y + 1.12 { h.append(V2(w.x, w.z)) }
        }
        return h.count < 3 ? [] : Chassis.Outline.hull(h)
    }
    /// puts out the things that give way around a place, and no others
    /// no side of an outline may leave one of its own corners outside, however the vehicle tilts, leans or steers: what touches it there would not be noticed
    static func outlines() {
        var r = RNG(7), n = 0, worst: Float = 0, all = 0
        for k in Kind.allCases {
            func see(_ o: Chassis.Outline) {
                var w: Float = 0
                for i in o.p.indices { for q in o.p { w = max(w, simd_dot(q, o.m[i]) - o.d[i]) } }
                all += 1
                worst = max(worst, w)
                if w > 0.001 { n += 1 }
            }
            see(Chassis.Outline.of(k))
            for t in Chassis.Outline.parts[k]!.tall { see(t.o) }
            for i in 0..<2000 {
                var c = Chassis(Chassis.Frame.all[k]!)
                c.pitch = r.r(-0.06, 0.06)
                if i % 2 == 1 { c.roll = r.r(-0.05, 0.05) }
                if i % 3 == 2 { c.bars = r.r(-0.6, 0.6) }
                if k == .scooter { c.lean = r.r(-0.8, 0.8) }
                see(Chassis.Outline.now(c))
            }
        }
        check(
            n == 0,
            String(format: "outlines are sound: %d of %d with a corner outside one of their own sides, %.3f m at worst", n, all, worst))
    }
    static func furnish(_ p: V2?) {
        for o in g.props.values { o.node.removeFromParentNode() }
        g.props = [:]
        g.broken = []
        guard let p else { return }
        for w in g.city.props where dist(w.p, p) < 12 {
            let m = g.propNode(w.kind)
            g.scene.rootNode.addChildNode(m)
            g.props[w.id] = PropObj(w, m, g.city)
        }
    }
    static var skins: [Int: [V3]] = [:]
    static func empty() {
        for o in g.vehicles { o.node.removeFromParentNode() }
        g.vehicles = []
        for q in g.peds { g.removePed(q) }
        g.peds = []
        g.player.vehicle = nil
        g.player.hp = 100
        g.player.downT = 0
        g.stepLeft = 0
        g.scene.parts = []
    }
    static func set(_ k: Kind, _ p: V2, _ h: Float, _ v: Float) -> Vehicle {
        let c = g.spawnCar(k, 4, p, h)
        c.awake = true
        c.wake()
        if c.wheels.isEmpty {
            c.awake = false
            c.wake()
        }
        c.manned = true
        c.mission = true
        c.heading = h
        c.vel = c.fwd * v
        return c
    }
    /// a picture of a traced run, from so far to the right, ahead and up, looking at a point ahead of the middle: SEE=right,ahead,up,at
    static func see(_ v: Vehicle, _ e: [Float]) {
        let q = v.pos + perp(v.fwd) * e[0] + v.fwd * e[1], hud = noHud
        noHud = true
        g.sky.hour = 11
        g.fixedRain = 0
        g.sky.stale = true
        g.scene.cam.pos = v3(q, v.y + e[2])
        g.scene.cam.look = v3(v.pos + v.fwd * e[3], v.y + 0.5)
        g.scene.cam.fieldOfView = 42
        g.camPos = g.scene.cam.pos
        g.atmosphere(0)
        g.scene.cut = true
        shot("see_\(v.kind)_\(Int(abs(v.pos.x)))", 40)
        noHud = hud
    }
    /// 100 pictures of full gas with the wheel held, then 50 backwards
    static func crashTest(
        _ k: Kind, _ p: V2, _ h: Float, _ kmh: Float, _ turn: Float, _ cuts: Cuts, dt: Float = 1 / 60, others: [Vehicle] = [],
        gas: Float = 1, kerb: Bool = false
    ) -> Bang? {
        var b = Bang()
        g.vehicles.removeAll { o in
            if others.contains(where: { $0 === o }) { return false }
            o.node.removeFromParentNode()
            return true
        }
        g.stepLeft = 0
        let v = set(k, p, h, kmh / 3.6)
        v.c.settle { g.city.under($0, 0) }
        v.landed = true
        v.place()
        g.scene.cam.pos = v3(p, 4)
        do {
            let (H, _) = drawn(v)
            if enters(H, v.pos, v.y, cuts).0 > 0.005 || !g.city.hits(v.c).isEmpty { return nil }
            for o in g.props.values {
                let q = lying(o, v.y)
                if q.count > 2 && overlap(H, q) > 0.005 {
                    if tracing { log("starts inside thing \(o.prop.kind) (\(o.prop.id)) by \(overlap(H, q))") }
                    return nil
                }
            }
        }
        if !v.mirrors.isEmpty || v.kind != .scooter && higher(v, cuts).1.0 > 0.005 { return nil }
        var inRoof = 0, inGlass = 0, inBody = 0, inWheel = 0, was = v.c, flips = 0, late = 0, from = v.pos, push = V2(0, 0),
            spun: Float = 0, fast: Float = 0, soft: [Int: Int] = [:]
        let N = Int(1.67 / dt), M = Int(2.5 / dt)
        for t in 0..<M {
            v.throttle = t < N ? gas : -1
            v.turn = turn
            g.player.pos = v.pos
            g.traffic(dt)
            if !g.props.isEmpty {
                for o in g.props.values where o.loose || o.shape != nil {
                    b.met = b.met || o.loose
                    let J = o.loose && o.centre.y > v.y + 1.1 ? [] : lying(o, v.y)
                    if J.count < 3 {
                        soft[o.prop.id] = 0
                        continue
                    }
                    let q = overlap(drawn(v).0, J)
                    if q > 0.01 {
                        soft[o.prop.id, default: 0] += 1
                        if soft[o.prop.id]! > Int(0.1 / dt) {
                            b.body = max(b.body, soft[o.prop.id]!)
                            if q > b.deep {
                                b.deep = q
                                b.by = "thing \(o.prop.kind)"
                            }
                        }
                        if tracing {
                            log(
                                String(
                                    format:
                                        "      thing %d (%d) at %.2f, %.2f, %.2f centre %.2f v %.2f, %.2f, %.2f w %.1f still %.2f loose %@ inside %.3f",
                                    o.prop.kind, o.prop.id, o.p.x, o.p.y, o.y, o.centre.y, o.v.x, o.v.y, o.vy, simd_length(o.w), o.still,
                                    o.loose ? "yes" : "no", q))
                        }
                    } else {
                        soft[o.prop.id] = 0
                    }
                }
            }
            v.health = 100
            v.burning = 0
            v.dead = false
            for o in others {
                o.health = 100
                o.burning = 0
                o.dead = false
            }
            let (H, low) = drawn(v)
            var (d, by) = enters(H, v.pos, v.y, cuts)
            for o in others {
                let (J, _) = drawn(o), q = overlap(H, J)
                if q > d {
                    d = q
                    by = "\(o.kind)"
                }
                let w = enters(J, o.pos, o.y, cuts)
                if w.0 > d {
                    d = w.0
                    by = "\(o.kind) into " + w.1
                }
            }
            if tracing {
                let q = g.city.hits(v.c)
                log(
                    String(
                        format:
                            "%3d  at %.3f, %.3f h %.3f v %.2f, %.2f yaw %.2f lean %.2f steer %.2f y %.2f pitch %.2f travel %.2f %.2f  body %.3f low %.3f  ",
                        t, v.pos.x, v.pos.y, v.heading, v.vel.x, v.vel.y, v.yaw, v.c.lean, v.steer, v.y, v.c.pitch, v.c.travel.x,
                        v.c.travel.y, d, low) + by
                        + (low > 0.01
                            ? deepest + " wheels "
                                + v.of4().map { String(format: "(%.2f of %.2f up %.2f kerb %.2f)", $0.0, $0.1.h, $0.1.up, $0.1.kerb) }
                                .joined() : "")
                        + q.map { String(format: " [%.2f %.2f, %.3f at %.2f %.2f]", $0.n.x, $0.n.y, $0.deep, $0.at.x, $0.at.y) }.joined())
            }
            g.scene.cam.pos = v3(v.pos, 4)
            if k != .scooter {
                let (a, m) = higher(v, cuts)
                inRoof = a.0 > 0.01 ? inRoof + 1 : 0
                inGlass = m.0 > 0.01 ? inGlass + 1 : 0
                b.roof = max(b.roof, inRoof)
                b.glass = max(b.glass, inGlass)
                if inRoof > Int(0.1 / dt) && a.0 > b.high {
                    b.high = a.0
                    b.above = a.1
                }
                if inGlass > Int(0.1 / dt) && m.0 > b.bent {
                    b.bent = m.0
                    b.beside = m.1
                }
                if tracing {
                    log(String(format: "      above %.3f %@, mirror %.3f %@, folded %.2f %.2f", a.0, a.1, m.0, m.1, v.fold.x, v.fold.y))
                }
            }
            if d > 0.01 {
                inBody += 1
                if inBody > Int(0.1 / dt) {
                    b.built = max(b.built, d)
                    if d > b.deep {
                        b.deep = d
                        b.by = by
                    }
                }
            } else {
                inBody = 0
            }
            b.body = max(b.body, inBody)
            if low > 0.01 {
                inWheel += 1
                if inWheel > Int(0.1 / dt) { b.sunk = max(b.sunk, low) }
            } else {
                inWheel = 0
            }
            b.wheel = max(b.wheel, inWheel)
            if v.c.scrape > 0 || v.wasHit > 0 { b.met = true }
            if t == Int(1 / dt) && !b.met && b.body == 0 && others.isEmpty && !kerb { return b }
            let jump = dist(v.pos, was.pos) - max(len(was.vel), len(v.vel)) * dt
            let more = len(v.vel) - max(len(was.vel), fast) - 11 * dt
            fast = others.map { len($0.vel) }.max() ?? 0
            if jump > 0.12 || more > 1.5 || v.c.vz > 4 + max(0, max(v.c.pitch, was.pitch)) * max(len(was.vel), len(v.vel))
                || v.c.vz < was.vz - 11 * dt - 0.5
                    && v.c.vz < -4 /* upwards, or down faster than it falls by itself: a leap off a crest is none */
            {
                b.thrown = true
                b.how = String(format: "jump %.2f m, %.1f m/s faster, %.1f up", jump, more, v.c.vz)
            }
            // trembling: pushed against something, it goes back and forth from picture to picture, by more than 1.5 mm or a tenth of a degree
            let d2 = v.pos - was.pos, h2 = wrapPi(v.heading - was.heading)
            if t >= N - Int(0.5 / dt) && t < N
                && (simd_dot(d2, push) < 0 && min(len(d2), len(push)) > 0.0015
                    || h2 * spun < 0 && min(abs(h2), abs(spun)) > (len(d2) > dt ? 0.36 : 0.09) * dt)
            {
                flips += 1
                late = t
                b.shiver = max(b.shiver, simd_dot(d2, push) < 0 ? min(len(d2), len(push)) * 1000 : min(abs(h2), abs(spun)) * 2000)
            }
            push = d2
            spun = h2
            if tracing && t == N - 1, let e = ProcessInfo.processInfo.environment["SEE"] {
                see(v, e.split(separator: ",").map { Float($0)! })
            }
            if t == N - Int(0.5 / dt) { from = v.pos }
            if t == N - 1 {
                b.shook = flips > 2 && t - late < Int(0.13 / dt)
                b.rest = dist(v.pos, from)
                from = v.pos
            }
            was = v.c
        }
        b.away = dist(v.pos, from)
        // a scooter that threw its rider off lies there
        b.stuck = b.met && b.away < 0.3 && len(v.vel) < 0.7 && !v.fallen
        return b
    }

    enum Contact {
        struct Tally {
            var roof = 0, glass = 0, high: Float = 0, bent: Float = 0, hard = 0, built: Float = 0, runs = 0, met = 0, body = 0, wheel = 0,
                thrown = 0, shook = 0, stuck = 0, deep: Float = 0, sunk: Float = 0, worst: [(Float, String)] = []
        }
    }
    static var tally: [(String, Contact.Tally)] = []
    static func note(_ group: String, _ b: Bang, _ dt: Float, _ how: @autoclosure () -> String) {
        let
            i =
                tally.firstIndex { $0.0 == group }
                ?? {
                    tally.append((group, Contact.Tally()))
                    return tally.count - 1
                }(), lim = Int(0.1 / dt)
        tally[i].1.runs += 1
        if b.met { tally[i].1.met += 1 }
        if b.thrown { tally[i].1.thrown += 1 }
        if b.shook { tally[i].1.shook += 1 }
        if b.stuck { tally[i].1.stuck += 1 }
        tally[i].1.deep = max(tally[i].1.deep, b.deep)
        tally[i].1.sunk = max(tally[i].1.sunk, b.sunk)
        if b.roof > lim {
            tally[i].1.roof += 1
            tally[i].1.high = max(tally[i].1.high, b.high)
            tally[i].1.worst.append((b.high, "above the bonnet \(String(format: "%.2f", b.high)) m inside \(b.above): " + how()))
        }
        if b.glass > lim {
            tally[i].1.glass += 1
            tally[i].1.bent = max(tally[i].1.bent, b.bent)
            tally[i].1.worst.append((b.bent, "mirror \(String(format: "%.2f", b.bent)) m inside \(b.beside): " + how()))
        }
        if b.built > 0 {
            tally[i].1.hard += 1
            tally[i].1.built = max(tally[i].1.built, b.built)
        }
        if b.body > lim {
            tally[i].1.body += 1
            tally[i].1.worst.append((b.deep, "body \(String(format: "%.2f", b.deep)) m inside \(b.by): " + how()))
        }
        if b.wheel > lim {
            tally[i].1.wheel += 1
            tally[i].1.worst.append((b.sunk, "wheel \(String(format: "%.2f", b.sunk)) m under the road: " + how()))
        }
        if b.thrown { tally[i].1.worst.append((0.005, "thrown: " + b.how + " " + how())) }
        if b.shook { tally[i].1.worst.append((0.004, String(format: "trembles by %.1f mm: ", b.shiver) + how())) }
        if b.stuck { tally[i].1.worst.append((0.003, "stuck: " + how())) }
    }

    /// `drive contacts [things,walls,awnings,posts,kerbs,furniture,cars,gaps]`, with `some` one run in eight as in every test: drives every kind of vehicle into everything there is, at 15, 50 and 90 km/h, straight and at an angle, in the middle and off it. Fails when a body or a wheel as drawn is more than 1 cm inside something as built for longer than a tenth of a second, or when it is thrown, trembles or cannot get away again. No pictures. HZ=30 for another picture rate, WHY=20 for more of the worst cases
    static func contacts(_ a: String) {
        begin()
        g.models.settle()
        sim(8, until: { !g.player.gone })
        g.missions.clean()
        GameRig.ground(g)
        empty()
        furnish(nil)
        let env = ProcessInfo.processInfo.environment, want = a.split(separator: ",").map(String.init),
            dt: Float = 1 / (env["HZ"].flatMap { Float($0) } ?? 60), why = env["WHY"].flatMap { Int($0) } ?? 2
        func m9(_ k: Kind) -> Float { g.models.wheel(k, 0).geometry!.corners.map { len(V2($0.py, $0.pz)) }.max()! }
        requireNames(want, ["some", "gaps", "shapes", "ground", "furniture", "posts", "things", "walls", "awnings", "kerbs", "cars"])
        func on(_ s: String) -> Bool { want.isEmpty || want == ["some"] || want.contains(s) }
        var was = Chassis(Chassis.Frame.all[.hatch]!)
        let x = V2(1, 0), y = V2(0, 1), a = x * was.roomToPush(.zero, x, 0.04), b = a + y * was.roomToPush(a, y, 0.2)
        check(abs(len(b) - 0.05) < 0.0001 && was.roomToPush(b, x, 0.2) < 0.0001, "two contacts share one step's push")
        do {
            var c = was
            let h = Chassis.Hit(at: .zero, n: x, deep: 0.009), q = Chassis.Hit(at: .zero, n: -x, deep: 0.009)
            _ = c.push([h, q])
            check(c.pos == .zero, "equally tight on both sides stays still")
            var most: Float = 0
            for _ in 0..<30 {
                let r = c.roll
                for _ in 0..<2 { c.step(0, 0, false) { Under(h: $0.x > 0 ? 0.8 : 0) } }
                most = max(most, abs(c.roll - r))
            }
            check(most > 0.005 && most < 0.03, "one side meets another level without a snap")
        }
        do {
            let p = V2(7000, -100)
            var c = was
            c.pos = p
            c.vel = y * 25
            c.slope.y = 0.2
            c.vz = 5
            g.city.solids.add([p - x * 4 + y * (c.of.shape.half.y + 0.04), p + x * 4 + y * (c.of.shape.half.y + 0.04)], 0)
            let start = c
            c.pos += y * 0.2
            _ = c.meet(g.city, start)
            check(abs(c.vz) < 1, "stopping uphill stops the climb")
            for s in [Float(-1), 1] {
                var c = was
                _ = c.strike([Chassis.Hit(at: perp(y) * (s * 0.6) - y * 1.8, n: y, deep: 0.005)])
                c.step(-1, 0, false) { _ in Under() }
                check(c.yaw * s < 0, "backing off a post at either corner")
            }
        }
        do {
            let p = V2(7000, -120)
            var c = Chassis(Chassis.Frame.all[.van]!)
            c.pos = p
            let w = c.of.shape.half.x + 0.015
            for s in [Float(-1), 1] { g.city.solids.add([p + x * (s * w) - y * 5, p + x * (s * w) + y * 5], 0) }
            let start = c
            c.roll = 0.08
            _ = c.meet(g.city, start)
            check(!g.city.hits(c).contains { $0.deep > City.skin }, "a tilt that no longer fits between walls stays out")
        }
        do {
            let p = V2(7000, -160), b = Chassis.Outline.parts[.van]!.tall.last!, h = (b.lo + b.hi) / 2, w = b.o.p.map(\.x).max()! + 0.03
            var c = Chassis(Chassis.Frame.all[.van]!)
            c.pos = p
            let start = c, at = p - x * w
            g.city.roofs.add([at - y * 5, at + y * 5], h, b.hi)
            func inside(_ a: Chassis) -> Float { b.o.p.map { $0.x * cos(a.roll) + h * sin(a.roll) }.max()! + at.x - a.pos.x }
            c.roll = 0.08
            c.sway.w = c.roll
            let before = inside(c)
            _ = c.meet(g.city, start)
            check(before > 0.06 && inside(c) <= 0, "a tilt under a ledge leaves the roof clear")
        }
        do {
            let p = V2(7000, -130), v = set(.hatch, p, 0, 50 / 3.6), at = g.player.pos,
                q = Prop(kind: 7, p: p + y * (v.hl + 0.6), yaw: 0, id: 0)
            g.props[0] = PropObj(q, g.propNode(7), g.city)
            g.player.pos = p
            for _ in 0..<Int(0.13 / Chassis.h) {
                v.pos += v.vel * Chassis.h
                g.clutter(Chassis.h, [v])
            }
            let l = Array(g.props.values)
            check(
                l.count == 3 && l.allSatisfy { $0.single && $0.loose } && dist(l[0].v, l[1].v) > 0.1 && len(v.vel) * 3.6 > 47,
                "three loose cartons, little speed lost at 50 km/h")
            g.player.pos = at
            furnish(nil)
            empty()
        }
        do {
            let p = V2(7000, -140), v = set(.hatch, p, 0, 0), q = p + y * (Chassis.Outline.reach(v.c) + 2.01), at = g.player.pos
            let o = PropObj(Prop(kind: 3, p: q, yaw: 0, id: -1), g.propNode(3), g.city)
            o.loose = true
            o.still = 1
            o.y = v.y + 0.4
            o.rot = simd_quatf(angle: -.pi / 2, axis: V3(1, 0, 0))
            g.props[-1] = o
            g.player.pos = p
            g.clutter(Chassis.h, [v])
            g.player.pos = at
            check(o.p.y > q.y, "a fallen parasol meets the bonnet even when its foot is far away")
            furnish(nil)
            empty()
        }
        do {
            let t = Solids()
            t.add([-x, x], 2, 2.3)
            var q: [Chassis.Hit] = []
            if !t.span.isEmpty { t.touch(was.of.shape, y * (was.of.shape.half.y - 0.1), y, 0, .zero, &q) }
            check(!q.isEmpty, "a hanging sheet has a solid edge")
        }
        do {
            let R = g.city.roads, center = polyCentroid(R.pts(R.faces.first { $0.kind == .monument(1) }!)), f = norm(V2(465, 186)),
                d = V2(122, 32)
            let p = center + perp(f) * 15 - f * 3.215, q = V2(-318, -308) + d * Float(9.5 / 32) - perp(norm(d)) * 6.91
            check(
                g.city.solids.depth(p).0 < 0.002 && g.city.solids.depth(q).0 < 0.002, "stone plinth and window sill reach their drawn faces"
            )
        }
        for k in [Kind.hatch, .van, .bus] {
            guard let w = g.models.wings[k] else {
                check(false, "separate mirrors on \(k)")
                continue
            }
            let eye = g.scene.cam.pos, p = V2(7000, Float(k.rawValue) * 40), tip = w.steps[1][0].p.min { $0.x < $1.x }!,
                q = p + V2(-tip.x, tip.y)
            g.scene.cam.pos = v3(p, 3)
            g.city.solids.add([q], 0.04)
            g.city.roofs.add(g.city.rect(q, 0.08, 0.08, 0), 0, 3)
            let v = set(k, p, 0, 2)
            g.lookRound()
            g.brush(1 / 60)
            check(v.fold.x > 0 && v.fold.y == 0, "a light touch folds one mirror on \(k)")
            empty()
            let a = set(k, p - y * 0.2, 0, 24)
            g.traffic(1 / 60)
            a.pos += y * 3
            g.traffic(1 / 60)
            check(a.fold.x < 0 && a.mirrors.first?.isHidden == true && a.fold.y == 0, "a post between pictures takes one mirror off \(k)")
            empty()
            if k == .hatch {
                let o = Chassis.Outline.of(k), wall = p + y * (o.p.map(\.y).max()! + 0.52)
                g.city.solids.add([wall - x, wall + x], 0)
                for hz in [30, 60] {
                    let a = set(k, p - y * 0.2, 0, 24)
                    for _ in 0..<(hz / 30) { g.traffic(1 / Float(hz)) }
                    check(abs(a.speed) < 8 && a.fold.x < 0 && a.fold.y == 0, "the mirror hits the post before the bumper stops at \(hz) Hz")
                    empty()
                }
                let at = p + y * 40 + x * 30, edge = at + x * ((o.half.x - tip.x) / 2), a = set(k, at, 0, 2)
                g.city.solids.add([edge - y * 20, edge + y * 20], 0)
                g.city.roofs.add([edge - y * 20, edge + y * 20], 0, 3)
                g.traffic(1 / 60)
                let bent = a.fold.x
                a.vel = y * 12
                for _ in 0..<40 { g.traffic(1 / 60) }
                check(bent > 0 && a.fold.x > 0 && a.speed > 8, "a mirror cannot break by trying to open along a wall")
                empty()
            }
            if k == .bus {
                let at = p + x * 30, a = set(k, at, 0, 0)
                a.c.roll = 0.2
                a.place()
                func glass() -> Float {
                    let m = a.node.local * (a.mirrors.first?.local ?? matrix_identity_float4x4)
                    return w.rim.map { (m * V4($0.x, w.lo, $0.y, 1)).x }.max()!
                }
                let edge = glass() - 0.03
                g.city.roofs.add([V2(edge, at.y), V2(edge, at.y + 9)], 1.5, 3)
                g.lookRound()
                g.brush(dt)
                check(a.fold.x > 0 && glass() <= edge, "the low end of a leaning bus mirror stays out of a ledge")
                empty()
            }
            g.scene.cam.pos = eye
        }
        do {
            let p = V2(6000, 0), a = set(.sedan, p - x * 16, .pi / 2, 10), b = set(.sedan, p - y * 15, 0, 10), d = Driver(.cruise, seed: 1),
                e = Driver(.cruise, seed: 2)
            a.driver = d
            b.driver = e
            d.path = [WP(p: p + x * 40)]
            e.path = [WP(p: p + y * 40)]
            g.player.pos = p + V2(-300, 300)  // nobody on foot in the way
            check(
                d.among(a, g, 10, dt, 10) < 9 && e.among(b, g, 10, dt, 10) >= 10,
                "on crossing streets without a shared node only the later car yields")
            let R = g.city.roads, i = R.nodes.count, j = R.edges.count, out = R.edges.indices.first { !Driver.inner(g.city, $0, a.hl * 2) }!
            R.nodes += [RoadNode(p: p - x * 9, group: 1), RoadNode(p: p + x * 3, group: 1)]
            R.edges.append(RoadEdge(a: i, b: i + 1, cls: 1, name: ""))
            defer {
                R.nodes.removeLast(2)
                R.edges.removeLast()
            }
            d.path = [
                WP(p: R.nodes[i].p, node: i), WP(p: p - x * 6, out: j), WP(p: R.nodes[i + 1].p, node: i + 1), WP(p: p + x * 10, out: out)
            ]
            _ = d.among(a, g, 10, dt, 10)
            let took = d.busy && d.path[3].last
            a.vel = .zero
            _ = d.among(a, g, 0, dt, 0)
            check(took && !d.busy && !d.path[3].last, "a stopped car short of the junction gives it back")
            _ = d.among(a, g, 10, dt, 10)
            d.path.removeFirst()
            a.pos = p - x * 7
            _ = d.among(a, g, 0, dt, 0)
            e.path = [WP(p: p - y * 5, node: i + 1), WP(p: p + y * 8, out: out)]
            check(
                d.busy && d.path[2].last && e.among(b, g, 10, dt, 10) < 9 && !e.busy,
                "a car stopped inside a linked junction keeps the crossing clear")
            d.busyT = 25
            _ = d.among(a, g, 0, dt, 0)
            check(!d.busy && !d.path[2].last && e.among(b, g, 10, dt, 10) >= 10 && e.busy, "the junction still times out")
            empty()
        }
        do {
            let p = V2(7000, -180), at = g.player.pos, heat = g.heat, c = g.spawnPed(.cop, p, 0)
            defer {
                g.player.pos = at
                g.heat = heat
                empty()
            }
            g.lookRound()
            g.city.addBox(p + y * 1.4, 1, 0.2, top: 0.85)
            g.heat = 6
            g.player.pos = p + y * 2.8
            c.snag = 3
            _ = c.fight(g, dt)
            check(c.arrest > 0, "an officer can reach across a low wall")
            g.player.pos = p + x * 2.8
            _ = c.fight(g, dt)
            check(c.arrest == 0 && c.snag < 3 && c.speed > 0, "clear of the wall the officer runs again")
            g.player.pos = p + x
            _ = c.fight(g, dt)
            check(c.arrest == dt, "a fresh arrest takes the full time")
            g.player.pos = p + x * 5
            _ = c.fight(g, dt)
            check(c.arrest == 0, "running away cancels the arrest")
        }
        was.vel = x * 24
        check(was.roomToPush(x * 0.2, -x, 0.2) == 0.2, "all the travel into a wall can be taken back")
        do {
            let q = V2(6000, 0), h = Chassis.Outline.of(.hatch).p.map(\.y), gap = V2(0, h.max()! - h.min()! + 0.05)
            let a = g.spawnCar(.hatch, 1, q - gap, 0), b = g.spawnCar(.hatch, 1, q, 0, parked: true),
                d = g.spawnCar(.hatch, 1, q + gap, 0, parked: true)
            a.vel = a.fwd * 12
            g.traffic(1 / 30)
            check(
                b.awake && d.awake && b.landed && d.speed > 1 && b.old.pos.y > 0.04 && abs(b.node.simdPosition.z - b.old.pos.y) < 0.001,
                "a parked car moves, is drawn and hits the next one in one picture")
            empty()
        }
        do {
            let v = g.spawnCar(.hatch, 1, V2(6000, 0), 0), w = v.wheels[0]
            v.c.bars = 0.3
            v.show(1)
            let prev = w.local
            v.c.spin[0] = 0.7
            v.c.travel[0] = 0.06
            v.c.bars = -0.2
            v.show(1)
            if let q = w.was {
                let p = prev * simd_float4x4(q)
                check(
                    p.columns.3 == prev.columns.3 && w.local.columns.3 != p.columns.3 && simd_distance(p.columns.0, prev.columns.0) < 0.001
                        && abs(q.angle - 0.5) < 0.001, "fast wheel keeps its last height and steering")
            } else {
                check(false, "spin limited")
            }
            empty()
        }
        do {
            let v = g.spawnCar(.scooter, 1, V2(6000, 0), 0), t = v.shell.geometry?.trace
            v.dead = true
            v.wreck()
            check(
                t != nil && v.shell.geometry === t && t?.corners.contains { $0.py > 1 && abs($0.px) > 0.29 && $0.pz > 0 } == true,
                "the traced and burnt scooter still has handlebars")
            empty()
        }
        for hz in [30, 60, 120] {
            let v = g.spawnCar(.scooter, 1, V2(6000, 0), 0)
            v.manned = true
            for _ in 0..<(hz / 6) { g.traffic(1 / Float(hz)) }
            v.show(1)
            check(abs(v.tucked - 0.6) < 0.001, "stand after a sixth of a second at \(hz) Hz: \(v.tucked)")
            empty()
        }
        if want == ["gaps"] {
            gaps(dt)
            return
        }
        for k in Kind.allCases {
            check(abs(m9(k) - Chassis.Frame.all[k]!.spec.wheelR) < 0.003, "tyre radius \(k)")
            clouds[k] = Cloud(k, g.models)
            let o = Chassis.Outline.of(k)
            log(
                String(
                    format: "outline of the \(k), tyre %.3f of %.3f m, half as wide as %.3f m, its model from %.3f to %.3f, body to %.3f: ",
                    m9(k), Spec.all[k]!.wheelR, Chassis.Frame.all[k]!.half, g.models.wheel(k, 0).geometry!.corners.map { $0.px }.min()!,
                    g.models.wheel(k, 0).geometry!.corners.map { $0.px }.max()!, g.models.skin(k).filter { $0.y < 1.1 }.map(\.x).max()!)
                    + o.p.map { String(format: "(%.2f,%.2f)", $0.x, $0.y) }.joined())
        }
        for k in Kind.allCases {
            for (steer, lean) in [(Float(0), Float(0)), (0.5, 0), (-0.3, 0), (0, 0.5), (0, -0.7), (0, 1.36), (0, 9)]
            where lean == 0 || k == .scooter || lean == 9 {
                empty()
                let v = set(k, V2(6000, 0), 0.7, 0)
                v.c.settle { g.city.under($0, 0) }
                v.steer = steer
                v.c.lean = lean
                if lean == 9 {
                    v.c.lean = 0
                    v.c.roll = k == .scooter ? 0 : 0.09
                    v.c.pitch = 0.06
                }
                v.place()
                let o = Chassis.Outline.now(v.c),
                    H = drawn(v).0.map { p in
                        let d = p - v.pos
                        return V2(simd_dot(d, perp(v.fwd)), simd_dot(d, v.fwd))
                    }, w = H.min { o.inside($0) < o.inside($1) }!, slack = o.p.map { Chassis.Outline(H, most: 99).inside($0) }.min()!
                if o.inside(w) < -0.004 || slack < -0.08 {
                    log(
                        String(
                            format:
                                "   \(k) steered %.1f leaning %.1f: drawn %.3f m outside its outline at %.2f, %.2f; outline up to %.3f m too big",
                            steer, lean, -o.inside(w), w.x, w.y, -slack))
                }
            }
        }
        empty()
        outlines()
        var t0 = CACurrentMediaTime()
        let c: City = g.city, cuts = Cuts(c)
        log(String(format: "%d cuts through the town in %.1f s", cuts.cuts.count, CACurrentMediaTime() - t0))
        if want.contains("shapes") {
            bare(cuts)
            return
        }
        if want.contains("ground") {
            floor()
            return
        }
        t0 = CACurrentMediaTime()
        tally = []
        func clock(_ s: String) { log(String(format: "%@ after %.1f s", s, CACurrentMediaTime() - t0)) }
        _ = c.hits(Chassis(Chassis.Frame.all[.hatch]!))
        let kinds: [Kind] = [.scooter, .hatch, .sport, .van, .scooter, .bus, .sedan, .police, .taxi], speeds: [Float] = [15, 50, 90]
        let part = want.contains("some") ? 8 : 1
        var r = RNG(5), n = 0
        let seed = Int(env["SEED"] ?? "") ?? 0
        func before(_ a: V2, _ b: V2) -> Bool { a.x != b.x ? a.x < b.x : a.y < b.y }
        r = RNG(UInt64(17 + seed))
        /// every run has its own dice, so that a single one can be looked at again
        func fresh() { r = RNG(UInt64(5 + n * 7919 + seed * 104729)) }
        /// drives into the point p from a side where there is room
        func into(
            _ p: V2, _ group: String, _ tries: Int, _ size: Float,
            _ kinds: [Kind] = [.scooter, .hatch, .sport, .van, .scooter, .bus, .sedan, .police, .taxi], beside: Bool = false
        ) {
            for _ in 0..<tries {
                fresh()
                let k = kinds[n % kinds.count], sp = speeds[n / kinds.count % 3], s = Spec.all[k]!
                n += 1
                for _ in 0..<10 {
                    let h = r.r(-.pi, .pi), f = headingVec(h),
                        off =
                            beside
                            ? (r.chance(0.5) ? 1 : -1) * (Chassis.Outline.of(k).half.x + size + r.r(0.03, k == .bus ? 0.26 : 0.14))
                            : r.r(-1, 1) * (s.W / 2 + size * 0.5), d = r.r(0.6, 2.5) + s.L / 2 + size, q = p - f * d + perp(f) * off,
                        twist = beside ? 0 : r.chance(0.3) ? r.r(-0.6, 0.6) : 0, turn: Float = beside || r.chance(0.5) ? 0 : r.r(-1, 1)
                    if c.insideBuilding(q) { continue }
                    let name = String(format: "%@,%.0f,%.3f,%.3f,%.3f,%.3f at %.1f, %.1f", "\(k)", sp, q.x, q.y, h + twist, turn, p.x, p.y)
                    tracing = env["CASE"].map { $0.split(separator: ";").contains { name.hasPrefix($0) } } ?? false
                    if tracing { log("trace " + name) }
                    defer { tracing = false }
                    guard let b = crashTest(k, q, h + twist, sp, turn, cuts, dt: dt) else { continue }
                    if !b.met && b.body == 0 && !beside { continue }
                    note(group, b, dt, name)
                    break
                }
            }
        }
        if let l = env["AT"] {
            for t in l.split(separator: ";") {
                let w = t.split(separator: ",").map { Float($0)! }, p = V2(w[0], w[1])
                log("at \(p), ground \(City.ground(p))")
                for (z, r) in (c.rims.map { ("pavement", $0) } + c.lawns.map { ("lawn", $0) }).enumerated() {
                    for i in r.1.indices {
                        let u = r.1[i], v = r.1[(i + 1) % r.1.count], d = dist(closestOnSeg(u, v, p).0, p)
                        if d < 2 {
                            log(
                                String(format: "  edge \(i) of \(r.0) \(z), %.2f m away: %.2f,%.2f to %.2f,%.2f, ", d, u.x, u.y, v.x, v.y)
                                    + (polyContains(r.1, p) ? "inside" : "outside"))
                        }
                    }
                }
                let q = c.under(p, 0)
                log(String(format: "  told: %.2f, up %.2f, kerb %.2f, normal %.2f %.2f", q.h, q.up, q.kerb, q.n.x, q.n.y))
                c.solids.near(p, 1) { i, q in
                    log(
                        "  shape \(i) \(c.solids.gap(i, p)): "
                            + c.solids.pts[q.at..<(q.at + q.n)].map { String(format: "%.2f,%.2f", $0.x, $0.y) }.joined(separator: " "))
                }
                cuts.near(p, 0.3) { _, q in
                    if min(dist(q.a, p), dist(q.b, p)) < 0.3 {
                        log("  cut \(Cuts.name(q.of)) up \(q.up) \(q.a) \(q.b) gap \(c.solids.depth((q.a + q.b) / 2).0)")
                    }
                }
                for b in c.world.blds {
                    for r in b.runs {
                        for k in r.first..<(r.first + r.count) {
                            let i = c.world.insts[k]
                            if dist(V2(i.pos.x, i.pos.z), p) < 2.5 { log("  part \(r.model) at \(i.pos) \(i.r0) \(i.r1) \(i.r2)") }
                        }
                    }
                }
                for q in c.world.cells.flatMap({ $0.2 }) where dist(V2(q.inst.pos.x, q.inst.pos.z), p) < 1.6 {
                    log("  thing \(q.model) \(q.inst.r0) \(q.inst.r1) \(q.inst.r2)")
                }
            }
        }
        if let l = env["SHAPE"] {
            let i = Int(l)!, q = c.solids.shapes[i]
            log("shape \(i): \(q) \(c.solids.pts[q.at..<(q.at + q.n)].map { "\($0.x),\($0.y)" })")
        }
        if let l = env["TRACE"] {
            for q in l.split(separator: ";") {
                let w = q.split(separator: ",").map(String.init), k = Kind.allCases.first { "\($0)" == w[0] }!,
                    n = w.dropFirst().map { Float($0)! }
                tracing = true
                log("trace \(q)")
                if on("furniture") { furnish(V2(n[1], n[2])) }
                let b = crashTest(k, V2(n[1], n[2]), n[3], n[0], n[4], cuts, dt: dt)
                tracing = false
                if let b { log("   -> \(b)") } else { check(false, "no room to start") }
            }
            return
        }
        if on("posts") {
            for (p, h, speed, turn) in [
                (V2(-254.759, -893.020), Float(0.047), Float(50), Float(0)), (V2(-265.902, -1084.138), 2.197, 15, -0.551)
            ] {
                let b = crashTest(.bus, p, h, speed, turn, cuts, dt: dt)
                check(b.map { $0.glass <= Int(0.1 / dt) } == true, "the bus mirror clears the post on the hill from \(p)")
                empty()
            }
        }
        if on("things") {
            var by: [Int: [V2]] = [:], big: [Int: Float] = [:]
            for q in c.world.cells.flatMap({ $0.2 }) { by[q.model, default: []].append(V2(q.p.x, q.p.z)) }
            var seen = Set<Int32>()
            for q in cuts.cuts where q.of >= 0 { seen.insert(q.of) }
            for q in cuts.cuts where q.of >= 0 {
                if let p = by[Int(q.of)]?.first, dist(q.a, p) < 4 { big[Int(q.of)] = max(big[Int(q.of)] ?? 0, dist(q.a, p)) }
            }
            for m in by.keys.sorted() where seen.contains(Int32(m)) {
                let l = by[m]!.sorted(by: before)
                for _ in 0..<min(part > 1 ? 1 : 4, l.count) {
                    into(l[r.i(l.count)], "things \(World.names[m])", part > 1 ? 3 : 9, min(big[m] ?? 0.3, 2))
                }
            }
        }
        clock("walls")
        if on("walls") {
            let town = cuts.cuts.filter { $0.of < 0 }
            for _ in 0..<(420 / part) {
                let q = town[r.i(town.count)]
                into(q.a, "walls", 2, 0.1)
            }
            for q in part > 1 ? [] : worstBare(cuts, 60) { into(q, "walls without a shape", 4, 0.3) }
            for f in c.flights {
                for s in stride(from: -f.half, through: f.half, by: max(0.5, f.half / 3 * Float(min(part, 3)))) {
                    into(f.from + perp(f.down) * s + f.down * Float(f.y.count) * f.deep * 0.5, "steps", 4, 1)
                }
            }
        }
        // awnings, signs and ledges over the pavement, for those who are tall; posts and trunks past which the car itself just fits
        clock("awnings")
        if on("awnings") {
            let l = c.roofs.span.indices.filter {
                let q = c.roofs.shapes[$0]
                return q.R > 0.5 && c.roofs.span[$0].x - City.ground(q.c) > 1.6
            }
            for _ in 0..<(240 / part) { into(c.roofs.shapes[l[r.i(l.count)]].c, "awnings and signs", 2, 0.8, [.van, .bus, .bus]) }
        }
        clock("posts")
        if on("posts") {
            let l = c.cols.filter { $0.kind == 1 && $0.r < 0.4 && $0.r > 0.03 }
            for _ in 0..<(400 / part) {
                let q = l[r.i(l.count)]
                into(q.a, "posts and trunks at the mirrors", 1, q.r, [.hatch, .sedan, .van, .bus, .sport, .police, .taxi], beside: true)
            }
        }
        clock("kerbs")
        if on("kerbs") {
            for _ in 0..<(500 / part) {
                let q = c.rims[r.i(c.rims.count)], i = r.i(q.count), e = q[(i + 1) % q.count] - q[i]
                if len(e) < 1 { continue }
                let m = mix2(q[i], q[(i + 1) % q.count], r.f()), k = kinds[n % kinds.count], sp = speeds[n / kinds.count % 3],
                    h = headingOf(perp(norm(e))) + r.r(-1.45, 1.45), f = headingVec(h), at = m - f * r.r(1, 6)
                n += 1
                let name = String(format: "%@,%.0f,%.3f,%.3f,%.3f,0", "\(k)", sp, at.x, at.y, h)
                tracing = env["CASE"].map { $0.split(separator: ";").contains { name.hasPrefix($0) } } ?? false
                if tracing { log("trace " + name) }
                defer { tracing = false }
                if let b = crashTest(k, at, h, sp, 0, cuts, dt: dt, gas: 0.6, kerb: true) {
                    note("kerbs", b, dt, String(format: "%@,%.0f,%.3f,%.3f,%.3f,0", "\(k)", sp, at.x, at.y, h))
                }
            }
        }
        clock("furniture")
        if on("furniture") {
            var by: [Int: [Prop]] = [:]
            for q in c.props { by[q.kind, default: []].append(q) }
            for k in by.keys.sorted() {
                for _ in 0..<(24 / part) {
                    n += 1
                    fresh()
                    let q = by[k]![r.i(by[k]!.count)]
                    furnish(q.p)
                    into(q.p, "things that give way \(k)", 1, 0.3)
                }
            }
            furnish(nil)
        }
        clock("cars")
        if on("cars") {
            let o = V2(6000, 0)
            c.addBox(o + V2(0, -300), 40, 1)
            for k in Kind.allCases {
                for j in Kind.allCases {
                    for (i, a) in [Float(0), 0.5, 1.2, 1.57, 2.6, 3.14].enumerated()
                    where part == 1 || (i + k.rawValue + j.rawValue) % part == 0 {
                        for wall in [false, true] {
                            let sp = speeds[(i + j.rawValue) % 3], base = o + V2(0, wall ? -300 + 0.55 + 6.4 : 0), s = Spec.all[k]!,
                                t = Spec.all[j]!
                            empty()
                            let it = set(j, base, a, 0)
                            it.manned = false
                            it.vel = i % 2 == 1 && !wall ? it.fwd * 8 : .zero
                            if wall {
                                var z = it.c
                                z.pos = base
                                while c.hits(z).isEmpty && z.pos.y > -302 { z.pos.y -= 0.02 }
                                it.pos = z.pos + V2(0, 0.03)
                            }
                            it.c.settle { c.under($0, 0) }
                            it.landed = true
                            it.place()
                            n = 100000 + k.rawValue * 1000 + j.rawValue * 20 + i * 2 + (wall ? 1 : 0)
                            fresh()
                            let off = r.r(-0.9, 0.9) * (s.W + t.W) / 2, q = it.pos + V2(off, t.L / 2 + s.L / 2 + 0.9)
                            let name = String(format: "%@ %.0f km/h into %@ turned %.2f, %.2f off", "\(k)", sp, "\(j)", a, off)
                            tracing = env["PAIR"].map { name.hasPrefix($0) && wall } ?? false
                            if tracing { log("trace " + name) }
                            defer { tracing = false }
                            guard let b = crashTest(k, q, .pi, sp, r.chance(0.5) ? 0 : r.r(-0.6, 0.6), cuts, dt: dt, others: [it]) else {
                                continue
                            }
                            note(wall ? "vehicle against a vehicle at a wall" : "vehicle against vehicle", b, dt, name)
                        }
                    }
                }
            }
            empty()
        }
        clock("gaps")
        if on("gaps") || want.isEmpty { gaps(dt) }
        for (g, t) in tally {
            log(
                String(
                    format:
                        "%@: %d runs, %d met it; body inside %d (%.3f m), wheel under the road %d (%.3f m), above the bonnet %d (%.3f m), mirrors %d (%.3f m), thrown %d, trembles %d, stuck %d",
                    g, t.runs, t.met, t.body, t.deep, t.wheel, t.sunk, t.roof, t.high, t.glass, t.bent, t.thrown, t.shook, t.stuck))
            for f in ["body", "above", "mirror", "wheel", "thrown", "trembles", "stuck"] {
                for w in t.worst.filter({ $0.1.hasPrefix(f) }).sorted(by: { $0.0 > $1.0 }).prefix(why) { log("      " + w.1) }
            }
        }
        let soft = tally.filter { $0.0.hasPrefix("things that give") }
        if !soft.isEmpty {
            let n = soft.reduce(0) { $0 + $1.1.runs }, m = soft.reduce(0) { $0 + $1.1.body }
            check(
                m == 0,
                "chairs, tables, bins, plants, parasols and cones give way: \(m) of \(n) runs with one more than 1 cm in the bodywork for over 0.1 s, as it falls"
                    + String(format: ", %.3f m at worst", soft.map(\.1.deep).max()!))
            tally = tally.map { t in
                t.0.hasPrefix("things that give")
                    ? (
                        t.0,
                        {
                            var q = t.1
                            q.body = q.hard
                            q.deep = q.built
                            return q
                        }()
                    ) : t
            }
        }
        let all = tally.reduce(into: Contact.Tally()) { s, q in
            s.runs += q.1.runs
            s.met += q.1.met
            s.body += q.1.body
            s.wheel += q.1.wheel
            s.thrown += q.1.thrown
            s.shook += q.1.shook
            s.stuck += q.1.stuck
            s.deep = max(s.deep, q.1.deep)
            s.sunk = max(s.sunk, q.1.sunk)
            s.roof += q.1.roof
            s.glass += q.1.glass
            s.high = max(s.high, q.1.high)
            s.bent = max(s.bent, q.1.bent)
        }
        log(String(format: "%.1f s of driving into things", CACurrentMediaTime() - t0))
        guard all.runs > 0 && all.met > 0 else {
            check(false, "no contacts measured")
            return
        }
        check(
            all.runs > 100 && all.body == 0,
            "no body more than 1 cm inside anything for over 0.1 s: \(all.body) of \(all.runs) runs"
                + String(format: ", %.3f m at worst", all.deep))
        check(
            all.wheel == 0,
            "no wheel more than 1 cm in the road for over 0.1 s: \(all.wheel) of \(all.runs) runs"
                + String(format: ", %.3f m at worst", all.sunk))
        check(
            all.roof == 0,
            "no van or bus more than 1 cm inside an awning, a sign or a house above its bonnet: \(all.roof) of \(all.runs) runs"
                + String(format: ", %.3f m at worst", all.high))
        check(
            all.glass == 0,
            "no mirror more than 1 cm inside anything for over 0.1 s: \(all.glass) of \(all.runs) runs"
                + String(format: ", %.3f m at worst", all.bent))
        check(all.thrown == 0, "nothing is thrown away: \(all.thrown) of \(all.runs)")
        check(all.shook == 0, "nothing trembles against a wall: \(all.shook) of \(all.runs)")
        check(all.stuck * 50 <= all.met, "whatever hits something gets away backwards: \(all.met - all.stuck) of \(all.met)")
    }

    /// two walls that come closer to each other than the car is wide, straight and with one wheel turned: it stops where it no longer fits, its speed with it, and it comes out again backwards without a leap
    static func gaps(_ dt: Float) {
        let c: City = g.city, o = V2(6000, 0)
        var ghost: (Float, String) = (0, "-"), leap: (Float, String) = (0, "-"), held = 0, runs = 0
        // the second gap is as wide everywhere, and a finger too narrow
        for (i, k) in Kind.allCases.enumerated() {
            let w = Chassis.Outline.of(k).half.x, at = o + V2(Float(i) * 24 - 90, 500)
            for s in [Float(-1), 1] {
                c.addPoly(c.rect(at + V2(s * (w + 0.05 + 1), 8), 2, 16, s * 0.022))
                c.addPoly(c.rect(at + V2(s * (w + 0.007 + 1), 60), 2, 20, 0))
            }
        }
        for (i, k) in Kind.allCases.enumerated() {
            for turn in [Float(0), 0.25, -1] {
                for v0 in [Float(-1), 0, 25, 60] {
                    let at = o + V2(Float(i) * 24 - 90, 500)
                    empty()
                    let v = set(k, at + V2(0, v0 < 0 ? 60 : -Spec.all[k]!.L / 2 - 1), v0 < 0 ? 0.004 : 0, max(v0, 0) / 3.6)
                    v.c.settle { c.under($0, 0) }
                    v.landed = true
                    v.place()
                    tracing = ProcessInfo.processInfo.environment["GAP"] == "\(k),\(Int(v0)),\(turn)"
                    defer { tracing = false }
                    var trail: [V2] = [v.pos], fast: [Float] = [v.speed]
                    let name = String(format: "\(k) %.0f km/h turned %.2f", v0, turn)
                    runs += 1
                    for t in 0..<Int(5.5 / dt) {
                        let on = Float(t) * dt
                        v.throttle = on < 3.5 ? 1 : -1
                        v.turn = on < 3.5 ? turn : 0
                        let was = len(v.vel)
                        g.traffic(dt)
                        v.health = 100
                        v.burning = 0
                        v.dead = false
                        trail.append(v.pos)
                        fast.append(len(v.vel))
                        let n = Int(0.5 / dt)
                        if on < 3.5, trail.count > n + 1 {
                            let gone = dist(trail[trail.count - 1], trail[trail.count - 1 - n]), slow = fast.suffix(n).min()!
                            if slow - gone / 0.5 > ghost.0 { ghost = (slow - gone / 0.5, name) }
                        }
                        if tracing, t % 6 == 0 || t < 6 {
                            log(
                                String(
                                    format: "   \(name) %.2f s at %.3f, %.3f h %.4f v %.2f yaw %.2f", on, v.pos.x - at.x, v.pos.y - at.y,
                                    v.heading, len(v.vel), v.yaw)
                                    + c.hits(v.c).map {
                                        String(
                                            format: " [%.2f %.2f, %.3f at %.2f %.2f]", $0.n.x, $0.n.y, $0.deep, $0.at.x - v.pos.x,
                                            $0.at.y - v.pos.y)
                                    }.joined())
                        }
                        let more = len(v.vel) - was - 12 * dt
                        if more > leap.0 { leap = (more, name + String(format: " after %.1f s", on)) }
                        if Float(t + 1) * dt >= 3.5, on < 3.5 { trail = [v.pos] }
                    }
                    if dist(v.pos, trail[0]) < 1 {
                        held += 1
                        log("   stays: \(name)")
                    }
                }
            }
        }
        empty()
        check(
            ghost.0 < 0.6, String(format: "a wedged car has no speed it does not move with: %.2f m/s too much at most, \(ghost.1)", ghost.0)
        )
        check(leap.0 < 1, String(format: "it does not shoot off: %.2f m/s in a picture at most, \(leap.1)", leap.0))
        check(held * 25 <= runs, "it gets out backwards: \(runs - held) of \(runs)")
    }

    /// how far a cut is from every shape
    static func bareness(_ q: Cuts.Cut) -> Float { max(g.city.solids.depth(q.a, 3).0, g.city.solids.depth(q.b, 3).0) }
    static func worstBare(_ cuts: Cuts, _ n: Int) -> [V2] {
        var by: [Int: (Float, V2)] = [:]
        for q in cuts.cuts {
            let d = min(bareness(q), 3)
            if d < 0.05 { continue }
            let k = City.key(q.a, 8)
            if d > by[k]?.0 ?? 0 { by[k] = (d, q.a) }
        }
        return by.values.sorted { $0.0 > $1.0 || ($0.0 == $1.0 && $0.1.x < $1.1.x) }.prefix(n).map(\.1)
    }
    /// `drive contacts shapes`: everything built that stands outside all shapes, by what it is and where
    static func bare(_ cuts: Cuts) {
        _ = g.city.hits(Chassis(Chassis.Frame.all[.hatch]!))
        var by: [Int32: (Int, Int, Float, V2)] = [:], loose: [Int: [Int]] = [:], all = 0
        for (i, q) in cuts.cuts.enumerated() {
            let d = min(bareness(q), 3)
            var w = by[q.of] ?? (0, 0, 0, q.a)
            w.0 += 1
            if d > 0.05 {
                w.1 += 1
                all += 1
                if d > w.2 {
                    w.2 = d
                    w.3 = q.a
                }
                if q.of == -1 { loose[City.key(q.a, 1), default: []].append(i) }
            }
            by[q.of] = w
        }
        log("\(g.city.cols.count) shapes for everybody, \(g.city.solids.shapes.count) for vehicles")
        log("\(all) of \(cuts.cuts.count) cuts more than 5 cm outside every shape")
        for (k, w) in by.sorted(by: { $0.value.1 > $1.value.1 }) where w.1 > 0 {
            log(String(format: "  %@: %d of %d, %.2f m at worst, at %.1f, %.1f", Cuts.name(k), w.1, w.0, w.2, w.3.x, w.3.y))
        }
        // what hangs together, square metre by square metre
        var things: [(V2, V2, Float, Int, String)] = [], left = Set(loose.keys)
        while let k0 = left.popFirst() {
            var st = [k0], ids: [Int] = []
            while let k = st.popLast() {
                ids += loose[k]!
                for dx in -1...1 {
                    for dy in -1...1 {
                        let n = k + dx * 20000 + dy
                        if left.remove(n) != nil { st.append(n) }
                    }
                }
            }
            var lo = V2(1e9, 1e9), hi = -lo, d: Float = 0, m = Set<String>(), y: Float = 0
            for i in ids {
                let q = cuts.cuts[i]
                lo = simd_min(lo, simd_min(q.a, q.b))
                hi = simd_max(hi, simd_max(q.a, q.b))
                d = max(d, min(bareness(q), 3))
                m.insert("\(M(rawValue: Int(q.m))!)")
                y = max(y, q.y - City.ground(q.a))
            }
            things.append((lo, hi, d, ids.count, m.sorted().joined(separator: ",") + String(format: " up to %.2f", y)))
        }
        var sort: [String: (Int, V2, V2, Float)] = [:]
        for t in things {
            let s = t.1 - t.0, k = String(format: "%.1f x %.1f, %.1f m out, ", min(s.x, 20), min(s.y, 20), t.2) + t.4
            var w = sort[k] ?? (0, t.0, t.1, 0)
            w.0 += 1
            w.3 = max(w.3, t.2)
            sort[k] = w
        }
        log("built into the town, \(things.count) separate things, \(sort.count) sorts")
        for (k, w) in sort.sorted(by: { Float($0.value.0) * $0.value.3 > Float($1.value.0) * $1.value.3 }).prefix(130) {
            log(String(format: "    %d of %@, e.g. %.1f, %.1f ... %.1f, %.1f", w.0, k, w.1.x, w.1.y, w.2.x, w.2.y))
        }
    }
}

extension Vehicle {
    /// for traces: what each wheel stands on and what is under it
    func of4() -> [(Float, Under)] {
        c.of.wheels.enumerated().map {
            (c.ground[$0.offset], SelfTest.g.city.under(pos + perp(fwd) * $0.element.x + fwd * $0.element.y, 0))
        }
    }
}

extension SelfTest {
    /// `drive contacts ground`: what wheels are told about the ground against the surfaces as they are drawn, at places all over the town
    private static func floor() {
        let c: City = g.city
        struct T { var a: V3, b: V3, c: V3, m: UInt8 }
        var cells: [Int: [Int32]] = [:], all: [T] = []
        for m in c.world.chunks + c.world.details {
            m.triangles { p, q, r, mat in
                let n = simd_cross(q - p, r - p)
                if abs(n.y) < 0.8 * simd_length(n) { return }
                let mid = (p + q + r) / 3, g = City.ground(V2(mid.x, mid.z))
                if min(p.y, q.y, r.y) > g + 0.6 || max(p.y, q.y, r.y) < g - 0.4 { return }
                let i = Int32(all.count)
                all.append(T(a: p, b: q, c: r, m: mat))
                let lo = simd_min(p, simd_min(q, r)) / 4, hi = simd_max(p, simd_max(q, r)) / 4
                if hi.x - lo.x > 30 || hi.z - lo.z > 30 { return }
                for x in Int(lo.x.rounded(.down))...Int(hi.x.rounded(.down)) {
                    for y in Int(lo.z.rounded(.down))...Int(hi.z.rounded(.down)) {
                        cells[City.key(V2(Float(x) + 0.5, Float(y) + 0.5), 1), default: []].append(i)
                    }
                }
            }
        }
        var r = RNG(9), n = 0, bad = 0, sort: [String: (Int, V2)] = [:]
        for _ in 0..<400000 {
            let p = V2(r.r(-1300, 1000), r.r(-1200, 1000))
            if c.insideBuilding(p) { continue }
            var h: Float = -9, mat: UInt8 = 0
            for i in cells[City.key(p / 4, 1)] ?? [] {
                let t = all[Int(i)], a = V2(t.a.x, t.a.z), u = V2(t.b.x, t.b.z) - a, v = V2(t.c.x, t.c.z) - a, k = cross2(u, v)
                if abs(k) < 1e-7 { continue }
                let e = p - a, s = cross2(e, v) / k, q = cross2(u, e) / k
                if s < 0 || q < 0 || s + q > 1 { continue }
                let y = t.a.y + (t.b.y - t.a.y) * s + (t.c.y - t.a.y) * q
                if y > h {
                    h = y
                    mat = t.m
                }
            }
            if h < -5 { continue }
            let u = c.under(p, 0), y = u.h + (u.kerb <= 0 ? u.up : 0)
            n += 1
            if abs(u.kerb) < 0.2 || abs(y - h) < 0.05 { continue }
            bad += 1
            let k =
                String(format: "drawn %.2f told %.2f, ", h - City.ground(p), y - City.ground(p)) + "\(M(rawValue: Int(mat))!)"
                + (abs(u.kerb) < 9 ? " near a kerb" : "") + (c.roads.onRoad(p) ? " on the road by the plan" : "")
            var w = sort[k] ?? (0, p)
            w.0 += 1
            sort[k] = w
        }
        log("ground: \(bad) of \(n) places wrong by more than 5 cm")
        for (k, w) in sort.sorted(by: { $0.value.0 > $1.value.0 }).prefix(40) {
            log(String(format: "   %6d  %@  e.g. %.1f, %.1f", w.0, k, w.1.x, w.1.y))
        }
    }
}

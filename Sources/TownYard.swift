import simd

/// What stands and hangs in the yards behind the houses: a door in the wall, wheeled bins, a bicycle against the wall, plants in pots, a tap over a stone basin.
extension SideWall {
    struct Thing { var x: Float, half: Float, deep: Float, kind: Int }
    private var dice: RNG { RNG(look.seed &+ UInt64(abs(a.x * 23 + a.y * 9 + b.y * 5)) &+ 4409) }
    /// middle of the door along the wall, if it has one: most walls of some length do
    var door: Float? {
        let W = dist(a, b)
        if !yard || room < 1.4 || W < 2.7 || eaves - up < 2.9 { return nil }
        var g = dice
        return g.chance(W > 6 ? 0.92 : 0.5) ? g.r(1.0, W - 1.0) : nil
    }
    /// what stands at the foot of the wall, beside the door
    var things: [Thing] {
        let W = dist(a, b)
        if !yard || room < 2.4 || W < 2.6 { return [] }
        var g = dice
        _ = g.f()
        _ = g.f()
        let d = door
        var all: [Thing] = []
        for _ in 0..<min(3, 1 + Int(W / 5)) {
            if !g.chance(0.62) { continue }
            let k = g.f(), kind = k < 0.34 ? 0 : (k < 0.50 ? 1 : (k < 0.90 ? 2 : 3)), half: Float = [0.62, 0.92, 0.60, 0.34][kind]
            if W < half * 2 + 0.5 { continue }
            let x = g.r(half + 0.2, W - half - 0.2)
            if let d = d, abs(x - d) < half + 0.85 { continue }
            if all.contains(where: { abs($0.x - x) < $0.half + half + 0.2 }) { continue }
            all.append(Thing(x: x, half: half, deep: [0.66, 0.42, 0.46, 0.42][kind], kind: kind * 8 + g.i(3)))
        }
        return all
    }
    func at(_ x: Float, _ z: Float) -> V2 {
        let d = norm(b - a)
        return a + d * x + o * z
    }

    private static let models: [Int: Mesh] = {
        var r: [Int: Mesh] = [:]
        for k in 0..<4 {
            for v in 0..<3 {
                let m = Mesh()
                switch k {
                case 0: bins(m, v)
                case 1: bicycle(m, v)
                case 2: pots(m, v)
                default: tap(m, v)
                }
                r[k * 8 + v] = m
            }
        }
        return r
    }()
    func furnish(_ m: Mesh) {
        let yaw = headingOf(o)
        for t in things { if let q = SideWall.models[t.kind] { m.join(q, yaw, v3(at(t.x, 0.03), up)) } }
    }

    // MARK: things, their backs to the wall at z 0
    private static func bins(_ m: Mesh, _ v: Int) {
        var g = RNG(UInt64(v) &+ 61)
        let lids = [V3(0.030, 0.105, 0.050), V3(0.42, 0.30, 0.020), V3(0.40, 0.40, 0.38)], n = v == 2 ? 1 : 2,
            body = V3(0.030, 0.040, 0.036)
        for i in 0..<n {
            let x = n == 1 ? 0 : Float(i) * 0.60 - 0.30
            BinModel.draw(m, x, 0.05 + g.r(0, 0.05), body, lids[(v + i) % 3])
        }
    }
    // leans with its bar and saddle on the wall
    private static func bicycle(_ m: Mesh, _ v: Int) {
        let q = Mesh()
        Craft.bicycle(q, 1, v)
        m.join(q, .pi / 2, V3(0, 0, 0.26), lean: 0)
        for i in m.v.indices { m.v[i].pz -= m.v[i].py * 0.13 }
    }
    private static func pots(_ m: Mesh, _ v: Int) {
        var g = RNG(UInt64(v) &* 7 &+ 19)
        let n = 2 + v % 2
        for i in 0..<n {
            let r = g.r(0.13, 0.20), h = r * g.r(1.55, 1.9), x = (Float(i) - Float(n - 1) / 2) * 0.44 + g.r(-0.03, 0.03), z = 0.06 + r,
                clay = g.pick([V3(0.40, 0.165, 0.085), V3(0.36, 0.17, 0.10), V3(0.17, 0.175, 0.17)]) * g.r(0.8, 1.1), c = V3(x, 0, z)
            m.lathe(
                c,
                [
                    V2(r * 0.68, 0), V2(r * 0.93, h * 0.80), V2(r * 1.04, h * 0.80), V2(r * 1.06, h), V2(r * 0.93, h),
                    V2(r * 0.90, h * 0.90), V2(0.001, h * 0.91)
                ], 16, .plain, clay)
            let tall = r * g.r(2.4, 5.0), wide = r * g.r(1.4, 2.0), green = V3(0.22, 0.235, 0.20) * g.r(0.85, 1.2), sp = g.i(8)
            m.tube([c + V3(0, h * 0.88, 0), c + V3(g.r(-0.03, 0.03), h + tall * 0.6, 0)], 0.012, .wood, V3(0.17, 0.12, 0.08), seg: 5)
            m.wind = 0.03
            for k in 0..<18 {
                let u = (Float(k) + 0.5) / 18, t = Float(k) * 2.4 + g.f(), out = V3(cos(t), 0, sin(t)), s = g.r(0.32, 0.52) * (r / 0.16),
                    p = c + V3(0, h * 0.86 + tall * u * 0.85, 0) + out * (wide * 0.25 * sqrt(u)),
                    ay = simd_normalize(out * g.r(0.5, 1.0) + V3(0, g.r(0.35, 1.0), 0)),
                    ax = simd_normalize(simd_cross(ay, V3(-out.z, g.r(-0.3, 0.3), out.x) + out * 0.2)),
                    side = simd_normalize(simd_cross(ax, ay))
                _ = side
                var q: [UInt32] = []
                let across = simd_normalize(V3(-out.z, g.r(-0.25, 0.25), out.x)), nn = simd_normalize(out * 0.5 + V3(0, 0.8, 0))
                for (a, b) in [(Float(-0.5), Float(0)), (0.5, 0), (0.5, 1), (-0.5, 1)] {
                    m.ao = mix(0.55, 1, b)
                    q.append(
                        m.add(
                            p + across * (a * s) + ay * (b * s), nn,
                            Foliage.cardUV(1, false, (sp + k) % 8, V2(a * Foliage.shootBox.0, Foliage.shootBox.1 + b * Foliage.shootBox.0)),
                            green * g.r(0.8, 1.2)))
                }
                m.tri(q[0], q[2], q[1], .foliage)
                m.tri(q[0], q[3], q[2], .foliage)
            }
            m.ao = 1
            m.wind = 0
        }
    }
    private static func tap(_ m: Mesh, _ v: Int) {
        let s = V3(0.40, 0.385, 0.35)
        m.box(V3(0, 0.16, 0.21), V3(0.58, 0.32, 0.40), .kerb, s)
        m.box(V3(0, 0.325, 0.215), V3(0.44, 0.02, 0.27), .plain, V3(0.05, 0.05, 0.05))
        for (x, z, w, d) in [
            (Float(0), Float(0.045), Float(0.62), Float(0.07)), (0, 0.385, 0.62, 0.07), (-0.275, 0.215, 0.07, 0.40),
            (0.275, 0.215, 0.07, 0.40)
        ] { m.box(V3(x, 0.345, z), V3(w, 0.05, d), .kerb, s * 1.1) }
        m.tube([V3(0.02, 0, 0.02), V3(0.02, 0.86, 0.02)], 0.012, .iron, V3(0.30, 0.17, 0.09), seg: 6)
        m.tube([V3(0.02, 0.84, 0.02), V3(0.02, 0.85, 0.12), V3(0.02, 0.80, 0.135)], 0.012, .iron, V3(0.42, 0.30, 0.13), seg: 6)
        m.box(V3(0.02, 0.885, 0.08), V3(0.075, 0.012, 0.012), .iron, V3(0.42, 0.30, 0.13))
    }
}
extension HouseLook {
    typealias Along = (Float, Float) -> V2
    /// the narrow sides of a bar that can be seen: towards the start of the wall and its end, up and down
    private struct Edges: OptionSet {
        let rawValue: Int
        static let left = Edges(rawValue: 1), right = Edges(rawValue: 2), up = Edges(rawValue: 4), down = Edges(rawValue: 8),
            all: Edges = [.left, .right, .up, .down]
    }
    /// a flat bar on the wall with its sides, from z0 to z1 before it. edge: where its sides go if they are too narrow to be seen from afar
    private func bar(
        _ m: Mesh, _ at: Along, _ d: V2, _ o: V2, _ x0: Float, _ x1: Float, _ y0: Float, _ y1: Float, _ z0: Float, _ z1: Float, _ mat: M,
        _ c: V3, side: Edges = .all, edge: Mesh? = nil
    ) {
        let n = v3(o, 0), u = v3(d, 0)
        m.quad(
            v3(at(x1, z1), y0), v3(at(x0, z1), y0), v3(at(x0, z1), y1), v3(at(x1, z1), y1), mat, c,
            uv: (V2(x1, -y0), V2(x0, -y0), V2(x0, -y1), V2(x1, -y1)), n: n)
        let m = edge ?? m
        if side.contains(.left) {
            m.quad(v3(at(x0, z1), y0), v3(at(x0, z0), y0), v3(at(x0, z0), y1), v3(at(x0, z1), y1), mat, c * 0.8, n: -u)
        }
        if side.contains(.right) {
            m.quad(v3(at(x1, z0), y0), v3(at(x1, z1), y0), v3(at(x1, z1), y1), v3(at(x1, z0), y1), mat, c * 0.8, n: u)
        }
        if side.contains(.up) {
            m.quad(v3(at(x1, z1), y1), v3(at(x0, z1), y1), v3(at(x0, z0), y1), v3(at(x1, z0), y1), mat, c, n: V3(0, 1, 0))
        }
        if side.contains(.down) {
            m.quad(v3(at(x1, z0), y0), v3(at(x0, z0), y0), v3(at(x0, z1), y0), v3(at(x1, z1), y0), mat, c * 0.55, n: V3(0, -1, 0))
        }
    }
    /// panes with a room behind them. own: any number, so that no two windows show the same room
    private func panes(_ m: Mesh, _ at: Along, _ o: V2, _ x0: Float, _ x1: Float, _ y0: Float, _ y1: Float, _ e: inout RNG) {
        let r = e.f(), g = e.f(), c = V3(r * r, g * g, 0.125), mid = (x0 + x1) / 2
        func U(_ x: Float) -> Float { clampf(0.5 - (x - mid) / 3.6, 0, 1) }
        func V(_ y: Float) -> Float { clampf((y - y0 + 0.42) / 2.95, 0, 1) }
        m.ao = 0.85
        m.quad(
            v3(at(x1, 0.016), y0), v3(at(x0, 0.016), y0), v3(at(x0, 0.016), y1), v3(at(x1, 0.016), y1), .window, c,
            uv: (V2(U(x1), V(y0)), V2(U(x0), V(y0)), V2(U(x0), V(y1)), V2(U(x1), V(y1))), n: v3(o, 0))
        m.ao = 1
    }
    /// a window of a yard: panes, casements of old painted wood, a surround that stands out from the render, sometimes bars on the ground floor
    func casement(
        _ m: Mesh, _ e2: Mesh, _ at: Along, _ d: V2, _ o: V2, _ x: Float, _ y: Float, _ w: Float, _ h: Float, _ wood: V3, _ trim: V3?,
        barred: Bool, _ e: inout RNG
    ) {
        let l = x - w / 2, r = x + w / 2, f: Float = 0.055
        panes(m, at, o, l, r, y, y + h, &e)
        let bare = trim == nil
        bar(m, at, d, o, l, l + f, y, y + h, 0.016, 0.040, .wood, wood, side: bare ? [.left, .right] : .right, edge: e2)
        bar(m, at, d, o, r - f, r, y, y + h, 0.016, 0.040, .wood, wood, side: bare ? [.left, .right] : .left, edge: e2)
        bar(m, at, d, o, l + f, r - f, y + h - f, y + h, 0.016, 0.040, .wood, wood, side: .down, edge: e2)
        bar(m, at, d, o, l + f, r - f, y, y + 0.09, 0.016, 0.040, .wood, wood, side: .up, edge: e2)
        if w > 0.7 {
            bar(m, at, d, o, x - 0.045, x + 0.045, y + 0.09, y + h - f, 0.016, 0.048, .wood, wood, side: [.left, .right], edge: e2)
        }
        let n = h > 1.5 ? 3 : (h > 0.9 ? 2 : 1)
        for k in 1..<max(n, 1) {
            let q = y + h * Float(k) / Float(n)
            bar(m, at, d, o, l + f, r - f, q - 0.014, q + 0.014, 0.016, 0.034, .wood, wood, side: [])
        }
        if let c = trim {
            let t: Float = 0.12, z: Float = 0.055
            bar(m, at, d, o, l - t, l, y - 0.02, y + h + t, 0, z, .plain, c, side: [.left, .right, .up], edge: e2)
            bar(m, at, d, o, r, r + t, y - 0.02, y + h + t, 0, z, .plain, c, side: [.left, .right, .up], edge: e2)
            bar(m, at, d, o, l, r, y + h, y + h + t, 0, z, .plain, c, side: [.up, .down], edge: e2)
        }
        if barred {
            let iron = V3(0.045, 0.042, 0.038)
            let k = max(3, Int(w / 0.13))
            for i in 0..<k {
                let q = l + w * (Float(i) + 0.5) / Float(k)
                bar(m, at, d, o, q - 0.009, q + 0.009, y + 0.01, y + h - 0.01, 0.075, 0.093, .iron, iron, side: [.left, .right], edge: e2)
            }
            for q in [y + 0.14, y + h - 0.16] {
                bar(m, at, d, o, l - 0.02, r + 0.02, q - 0.013, q + 0.013, 0.060, 0.075, .iron, iron, side: [.up, .down], edge: e2)
            }
        }
    }
    /// the door from the yard to the stairs: step, surround, leaf with panels, a light over it, a lamp
    func way(_ m: Mesh, _ at: Along, _ d: V2, _ o: V2, _ x: Float, _ y: Float, room h: Float, broad: Bool, _ e: inout RNG) {
        let w: Float = broad ? 1.42 : 0.96, leaf: Float = 2.12, over: Float = h > 3.0 ? 0.42 : 0, l = x - w / 2, r = x + w / 2,
            t: Float = 0.15, top = y + 0.12 + leaf + (over > 0 ? over + 0.06 : 0), stone = V3(0.60, 0.575, 0.52) * e.r(0.82, 1.0),
            c =
                (e.chance(0.5)
                    ? paint
                    : e.pick([
                        V3(0.055, 0.085, 0.070), V3(0.070, 0.042, 0.028), V3(0.22, 0.23, 0.22), V3(0.10, 0.030, 0.026),
                        V3(0.075, 0.095, 0.125)
                    ])) * e.r(0.85, 1.15), q = y + 0.12
        bar(m, at, d, o, l - 0.22, r + 0.22, y - 0.30, y + 0.12, 0, 0.40, .kerb, V3(1, 1, 1))
        bar(m, at, d, o, l - t, l, q, top + t, 0, 0.085, .plain, stone)
        bar(m, at, d, o, r, r + t, q, top + t, 0, 0.085, .plain, stone)
        bar(m, at, d, o, l, r, top, top + t, 0, 0.085, .plain, stone)
        bar(m, at, d, o, l - t - 0.05, r + t + 0.05, top + t, top + t + 0.06, 0, 0.13, .plain, stone * 1.05)
        if over > 0 {
            var g = e
            panes(m, at, o, l, r, q + leaf + 0.06, top, &g)
            bar(m, at, d, o, l, r, q + leaf, q + leaf + 0.06, 0.012, 0.055, .wood, c)
            for k in 1..<3 {
                let s = l + w * Float(k) / 3
                bar(m, at, d, o, s - 0.012, s + 0.012, q + leaf + 0.06, top, 0.014, 0.035, .wood, c, side: [])
            }
        }
        for k in 0..<(broad ? 2 : 1) {
            let a = broad ? l + Float(k) * w / 2 : l, b = broad ? a + w / 2 : r
            bar(m, at, d, o, a + 0.004, b - 0.004, q, q + leaf, 0.012, 0.030, .wood, c)
            for (s0, s1) in [(Float(0.14), Float(0.78)), (0.92, 1.28), (1.42, 1.98)] {
                bar(m, at, d, o, a + 0.10, b - 0.10, q + s0, q + s1, 0.030, 0.046, .wood, c * 1.12)
                bar(m, at, d, o, a + 0.15, b - 0.15, q + s0 + 0.05, q + s1 - 0.05, 0.046, 0.0465, .wood, c * 0.80, side: [])
            }
        }
        let hx = broad ? x + 0.06 : r - 0.085
        bar(m, at, d, o, hx - 0.018, hx + 0.018, q + 0.98, q + 1.16, 0.030, 0.038, .iron, V3(0.40, 0.29, 0.12))
        bar(m, at, d, o, hx - 0.055, hx + 0.012, q + 1.055, q + 1.075, 0.055, 0.075, .iron, V3(0.42, 0.31, 0.13))
        let z = at(x, 0.13)
        m.box(v3(z, top + t + 0.24), V3(0.15, 0.20, 0.15), .lamp, V3(1, 0.86, 0.62), yaw: headingOf(o))
        m.box(v3(z, top + t + 0.355), V3(0.20, 0.03, 0.20), .iron, V3(0.05, 0.05, 0.05), yaw: headingOf(o))
    }
    /// a hole in the render: a rim of broken plaster, small bricks inside it. A metre from every corner of the wall
    func bare(_ m: Mesh, _ at: Along, _ o: V2, _ W: Float, _ y0: Float, _ y1: Float, _ e: inout RNG) {
        let w = e.r(0.28, 0.62), h = e.r(0.22, 0.50)
        if W < 2 * (w + 1.05) || y1 - y0 < 2 * h + 1.2 { return }
        let x = e.r(w + 1.02, W - w - 1.02), y = e.r(y0 + h + 0.4, y1 - h - 0.6), n = v3(o, 0), k = 15, p = e.r(0, 6), sq = e.r(0.5, 0.95)
        var r: [Float] = []
        for _ in 0..<k { r.append(e.r(0.74, 1.0)) }
        func put(_ i: Int, _ s: Float, _ z: Float, _ c: V3) -> UInt32 {
            let t = p + Float(i % k) / Float(k) * 2 * .pi, u = cos(t), v = sin(t),
                l = pow(pow(abs(u), 2 / sq) + pow(abs(v), 2 / sq), -sq / 2) * r[i % k], px = x + u * l * w * s, py = y + v * l * h * s
            return m.add(v3(at(px, z), py), n, V2(px, -py), c)
        }
        let brick = V3(0.62, 0.56, 0.50) * e.r(0.75, 1.0), lime = simd_min(rear * 1.12 + V3(0.05, 0.05, 0.045), V3(1, 1, 1))
        m.dirt = 0.25
        let mid = m.add(v3(at(x, 0.010), y), n, V2(x, -y), brick)
        var ring: [UInt32] = []
        for i in 0..<k { ring.append(put(i, 1, 0.010, brick * (sin(p + Float(i) / Float(k) * 6.28) > 0.2 ? 0.55 : 0.9))) }
        for i in 0..<k { m.tri(mid, ring[(i + 1) % k], ring[i], .brick) }
        // the broken edge stands a finger's breadth before the bricks
        var a: [UInt32] = [], b: [UInt32] = [], c: [UInt32] = []
        for i in 0..<k {
            a.append(put(i, 0.99, 0.011, lime * 0.62))
            b.append(put(i, 1.05, 0.024, lime))
            c.append(put(i, 1.22, 0.006, rear * 0.96))
        }
        for i in 0..<k {
            let j = (i + 1) % k
            for (f, g) in [(a, b), (b, c)] {
                m.tri(f[i], f[j], g[j], .plaster)
                m.tri(f[i], g[j], g[i], .plaster)
            }
        }
        m.dirt = 0
    }
}

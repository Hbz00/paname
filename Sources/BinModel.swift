import simd

enum BinModel {
    /// close by, in the street, far away
    static func make(_ yellow: Bool) -> [Geo] { (0...2).map { mesh(yellow, $0).geo()! } }

    static func mesh(_ yellow: Bool, _ level: Int) -> Mesh {
        let green = V3(0.012, 0.125, 0.045), lid = yellow ? V3(0.62, 0.42, 0.020) : green * 1.12, m = Mesh()
        if level < 2 { street(m, green, lid, fine: level == 0) } else { draw(m, 0, -0.266, green, lid, far: true) }
        return m
    }

    // MARK: the bin at the kerb
    /// A closed line: its points and which way it runs at each of them. Seen along it, the surface goes up on the outside.
    private typealias Loop = [(p: V3, way: V3)]

    /// The skin between two lines, smooth round the bin and with an edge where the next strip begins
    private static func skin(_ m: Mesh, _ a: Loop, _ b: Loop, _ c: V3, _ d: V3? = nil) {
        var last: (UInt32, UInt32)?
        for i in 0...a.count {
            let k = i % a.count, p = a[k].p, q = b[k].p
            var n = simd_cross(a[k].way, q - p)
            n = simd_length_squared(n) > 1e-12 ? simd_normalize(n) : V3(0, 1, 0)
            let v = Float(i) / Float(a.count), now = (m.add(p, n, V2(v, 1), c), m.add(q, n, V2(v, 0), d ?? c))
            if let o = last {
                m.tri(o.0, now.0, now.1, .rubber)
                m.tri(o.0, now.1, o.1, .rubber)
            }
            last = now
        }
    }
    private static func lid(_ m: Mesh, _ a: Loop, _ c: V3, rise: Float = 0) {
        let o = a.reduce(V3.zero) { $0 + $1.p } / Float(a.count) + V3(0, rise, 0)
        skin(m, a, a.map { (o, $0.way) }, c)
    }

    /// The middle of the bin stands over the origin, its grips look to -z. How it lies when it has fallen follows from the edge of the lid,
    /// the foot of the front and the outside of the wheels: see `StreetBin.flat`.
    private static func street(_ m: Mesh, _ body: V3, _ top: V3, fine: Bool) {
        let bends = fine ? 4 : 1
        /// a rectangle with round corners
        func ring(_ w: Float, _ z0: Float, _ z1: Float, _ r: Float, _ y: (Float) -> Float) -> Loop {
            var l = Loop()
            for corner in 0..<4 {
                let c = V2(corner < 2 ? w - r : r - w, corner == 0 || corner == 3 ? z1 - r : z0 + r)
                for k in 0...bends {
                    let a = (Float(corner) + Float(k) / Float(bends)) * .pi / 2, z = c.y + r * cos(a)
                    l.append((V3(c.x + r * sin(a), y(z), z), V3(cos(a), 0, -sin(a))))
                }
            }
            return l
        }
        func tub(_ y: Float, _ out: Float) -> Loop {
            let t = (y - 0.055) / 0.865
            return ring(0.192 + 0.048 * t + out, -0.246 - 0.020 * t - out, 0.2072 + 0.0468 * t + out, 0.036 + out) { _ in y }
        }
        // the tub: dirty near the ground, a collar under its rim
        let foot = body * 0.5 + V3(0.018, 0.017, 0.014)
        lid(m, tub(0.055, 0).reversed().map { ($0.p, -$0.way) }, foot * 0.6)
        skin(m, tub(0.055, 0), tub(0.26, 0), foot, body * 0.92)
        skin(m, tub(0.26, 0), tub(fine ? 0.79 : 0.872, 0), body * 0.92, body)
        if fine {
            skin(m, tub(0.79, 0), tub(0.795, 0.007), body)
            skin(m, tub(0.795, 0.007), tub(0.872, 0.007), body)
        }
        skin(m, tub(0.872, fine ? 0.007 : 0), tub(0.876, 0.018), body * 0.9)
        skin(m, tub(0.876, 0.018), tub(0.918, 0.018), body)
        skin(m, tub(0.918, 0.018), tub(0.920, 0), body)
        // the lid overhangs it, higher behind than in front
        func cover(_ inset: Float, _ y: @escaping (Float) -> Float) -> Loop {
            ring(0.265 - inset, -0.276 + inset, 0.304 - inset, max(0.045 - inset * 0.5, 0.012), y)
        }
        let slope = { (z: Float) in 1.0125 - (z + 0.236) * 0.0918 }
        skin(m, tub(0.920, 0), cover(0.012) { _ in 0.932 }, body * 0.35)
        skin(m, cover(0.012) { _ in 0.932 }, cover(0) { _ in 0.936 }, top * 0.8)
        skin(m, cover(0) { _ in 0.936 }, cover(0) { _ in 0.952 }, top)
        skin(m, cover(0) { _ in 0.952 }, cover(0.022) { slope($0) - 0.010 }, top)
        if fine { skin(m, cover(0.022) { slope($0) - 0.010 }, cover(0.045, slope), top) }
        lid(m, fine ? cover(0.045, slope) : cover(0.022) { slope($0) - 0.010 }, top * 1.04, rise: 0.010)

        /// round about an axis across the bin; the profile (how far out, radius) runs outwards
        func turned(_ x: Float, _ y: Float, _ z: Float, _ side: Float, _ profile: [(V2, V3)], _ sides: Int) {
            func circle(_ q: V2) -> Loop {
                (0..<sides).map { k in
                    let a = Float(k) / Float(sides) * 2 * .pi
                    return (V3(x + side * q.x, y + q.y * cos(a), z + side * q.y * sin(a)), V3(0, -sin(a), side * cos(a)))
                }
            }
            for (a, b) in zip(profile, profile.dropFirst()) { skin(m, circle(a.0), circle(b.0), b.1) }
        }
        let tyre = V3(0.016, 0.016, 0.016), hub = V3(0.045, 0.046, 0.048)
        for s in [Float(-1), 1] {
            let all: [(V2, V3)] = [
                (V2(-0.022, 0.02), tyre), (V2(-0.022, 0.092), tyre), (V2(-0.014, 0.100), tyre), (V2(0.014, 0.100), tyre),
                (V2(0.0225, 0.092), tyre), (V2(0.0225, 0.070), tyre), (V2(0.012, 0.064), hub), (V2(0.012, 0.026), hub),
                (V2(0.021, 0.022), hub), (V2(0.021, 0.0005), hub)
            ]
            let few = [all[1], all[3], all[4], (V2(0.0225, 0.0005), hub)]
            turned(s * 0.200, 0.100, -0.186, s, fine ? all : few, fine ? 18 : 8)
        }
        m.box(V3(0, 0.03, 0.154), V3(0.34, 0.06, 0.06), .rubber, foot)
        if !fine { return }
        turned(-0.178, 0.100, -0.186, 1, [(V2(0, 0.011), hub), (V2(0.356, 0.011), hub)], 6)
        // two grips and the bar the lid turns on
        for s in [Float(-1), 1] {
            turned(
                s * 0.045, 0.945, -0.318, s,
                [(V2(0, 0.0005), body), (V2(0, 0.013), body), (V2(0.13, 0.013), body), (V2(0.13, 0.0005), body)], 8)
            for x in [Float(0.055), 0.165] { m.box(V3(s * x, 0.935, -0.296), V3(0.018, 0.030, 0.056), .rubber, body) }
        }
        // the label with the house it belongs to, too worn to read
        let y0: Float = 0.60, y1: Float = 0.68, z = { (y: Float) in 0.2072 + 0.0468 * (y - 0.055) / 0.865 + 0.0015 }
        m.quad(V3(-0.06, y0, z(y0)), V3(0.06, y0, z(y0)), V3(0.06, y1, z(y1)), V3(-0.06, y1, z(y1)), .rubber, V3(0.46, 0.46, 0.42))
    }

    /// Back of the tub at z = back. In a yard the underside never shows.
    static func draw(_ m: Mesh, _ x: Float, _ back: Float, _ body: V3, _ c: V3, far: Bool = false) {
        let w: Float = 0.24, y0: Float = 0.055, h: Float = 0.92
        func ring(_ y: Float, _ s: Float) -> [V3] {
            let q = w * s, z0 = back + 0.05 * (1 - s) * 2, z1 = back + 0.52 * (0.55 + 0.45 * s)
            return [V3(x - q, y, z0), V3(x + q, y, z0), V3(x + q, y, z1), V3(x - q, y, z1)]
        }
        let lo = ring(far ? 0 : y0, 0.80), hi = ring(far ? h + 0.02 : h, 1)
        for k in 0..<4 {
            let j = (k + 1) % 4
            m.quad(lo[j], lo[k], hi[k], hi[j], .rubber, body)
        }
        if far {
            m.quad(lo[0], lo[1], lo[2], lo[3], .rubber, body * 0.65)
        }
        // rim, lid with a slope to the front, grip behind, wheels
        if !far { m.box(V3(x, h, back + 0.27), V3(0.52, 0.035, 0.57), .rubber, body * 1.1) }
        let
            l = [
                V3(x - 0.265, h + 0.02, back - 0.01), V3(x + 0.265, h + 0.02, back - 0.01), V3(x + 0.265, h + 0.02, back + 0.57),
                V3(x - 0.265, h + 0.02, back + 0.57)
            ],
            t = [
                V3(x - 0.235, h + 0.105, back + 0.03), V3(x + 0.235, h + 0.105, back + 0.03), V3(x + 0.225, h + 0.060, back + 0.52),
                V3(x - 0.225, h + 0.060, back + 0.52)
            ]
        for k in 0..<4 {
            let j = (k + 1) % 4
            m.quad(l[j], l[k], t[k], t[j], .rubber, c)
        }
        m.quad(t[3], t[2], t[1], t[0], .rubber, c * 1.1)
        if far { return }
        m.box(V3(x, h + 0.01, back - 0.02), V3(0.40, 0.035, 0.035), .rubber, body * 1.2)
        for s in [Float(-1), 1] {
            m.box(V3(x + s * 0.20, 0.10, back + 0.08), V3(0.045, 0.20, 0.13), .rubber, V3(0.015, 0.015, 0.015))
            m.box(V3(x + s * 0.20, 0.10, back + 0.08), V3(0.040, 0.13, 0.20), .rubber, V3(0.015, 0.015, 0.015))
        }
        m.box(V3(x, 0.03, back + 0.42), V3(0.34, 0.06, 0.06), .rubber, body)
    }
}

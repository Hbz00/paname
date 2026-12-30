import Foundation
import simd

/// Things that shops sell, modelled once and used many times. Base at y = 0, centred, in metres. `l` is the fineness: 0 near, 1 across the pavement, 2 across the street.
enum Goods {
    static let X = V3(1, 0, 0), Y = V3(0, 1, 0), Z = V3(0, 0, 1), one = V3(1, 1, 1)
    static func n(_ l: Int, _ a: Int, _ b: Int, _ c: Int) -> Int { [a, b, c][l] }
    /// takes the dye given when it is put down
    static func dyed(mid: Bool = false, fine: Float = 1, _ f: @escaping (Mesh, Int) -> Void) -> Good {
        Good(mid: mid, fine: fine) { m, l in
            m.tint = 1
            f(m, l)
        }
    }
    static func wob(_ a: Float, _ b: Float) -> Float {
        sin(a * 7.1 + b * 3.3) * 0.5 + sin(a * 13.7 - b * 8.1 + 1.3) * 0.3 + sin(a * 29 + b * 17) * 0.2
    }

    // MARK: bread and pastry
    /// fields of the baked picture `22_bread.metal`, in points of 1024
    enum Skin {
        case long, batard, country, round, croissant, roll, choco, shell, sheets
        var field: (Float, Float, Float, Float) {
            switch self {
            case .long: return (0, 0, 1024, 160)
            case .batard: return (0, 160, 512, 256)
            case .country: return (512, 160, 512, 256)
            case .round: return (0, 416, 320, 320)
            case .croissant: return (320, 416, 512, 256)
            case .roll: return (832, 416, 192, 256)
            case .choco: return (320, 672, 256, 192)
            case .shell: return (576, 672, 448, 192)
            case .sheets: return (0, 736, 320, 128)
            }
        }
        func uv(_ u: Float, _ v: Float) -> V2 {
            let f = field
            return V2(f.0 + 2.5 + clampf(u, 0, 1) * (f.2 - 5), f.1 + 2.5 + clampf(v, 0, 1) * (f.3 - 5)) / 1024
        }
    }
    /// a loaf along x; the picture runs once round it and meets itself underneath. The dye is how dark it was baked. waves: how often the cuts make its back swell
    static func loaf(_ L: Float, _ wx: Float, _ hy: Float, _ k: Skin, waves: Float, end: Float = 2.8, sq: Float = 1) -> Good {
        dyed { m, l in
            let N = n(l, 44, 14, 4), S = n(l, 18, 10, 5)
            let P: [[V3]] = (0...N).map { i in
                let t = Float(i) / Float(N), e = pow(max(1 - pow(abs(t * 2 - 1), end), 0.0006), 0.44), x = (t - 0.5) * L
                return (0..<S).map { j in
                    let a = Float(j) / Float(S) * 2 * .pi, up = -cos(a), z = -sin(a),
                        q =
                            e
                            * (1 + wob(t * 9, a * 0.5) * 0.022
                                + (waves > 0 ? 0.050 * cos((t * waves) * 2 * .pi + z * 1.2) * max(up, 0) * e : 0))
                    return V3(x, hy * 0.80 + (up > 0 ? pow(up, sq) * hy : up * hy * 0.80) * q, z * wx * q)
                }
            }
            m.weave(P, .crust, wrap: true, uv: { k.uv(Float($0) / Float(N), Float($1) / Float(S)) }) { i, j in
                (one, 0.55 + 0.45 * smooth(-0.9, 0.1, -cos(Float(j) / Float(S) * 2 * .pi)))
            }
        }
    }
    static let baguette = loaf(0.62, 0.036, 0.030, .long, waves: 6), ficelle = loaf(0.46, 0.026, 0.022, .long, waves: 6),
        batard = loaf(0.34, 0.062, 0.050, .batard, waves: 3), country = loaf(0.36, 0.115, 0.075, .country, waves: 0, end: 2.3),
        roll = loaf(0.12, 0.034, 0.028, .roll, waves: 0, end: 2.4)
    static let boule = dyed { m, l in
        let
            rows: [(y: Float, r: Float)] = [
                (0.000, 0.080), (0.010, 0.116), (0.034, 0.134), (0.064, 0.131), (0.092, 0.110), (0.112, 0.080), (0.1235, 0.045),
                (0.1275, 0.018), (0.128, 0.0005)
            ],
            S = n(l, 34, 14, 7), R = l == 0 ? rows : (l == 1 ? [0, 2, 4, 6, 8].map { rows[$0] } : [0, 3, 5, 8].map { rows[$0] })
        var arc: [Float] = [0]
        for i in 1..<R.count { arc.append(arc[i - 1] + simd_distance(V2(R[i].y, R[i].r), V2(R[i - 1].y, R[i - 1].r))) }
        m.weave(
            R.enumerated().map { i, q in
                (0..<S).map { j in
                    let a = -Float(j) / Float(S) * 2 * .pi, w = 1 + wob(a, q.y * 20) * 0.018
                    return V3(cos(a) * q.r * w, q.y * (1 + wob(a * 0.5, 2) * 0.03), sin(a) * q.r * w)
                }
            }, .crust, wrap: true,
            uv: { i, j in
                let a = -Float(j) / Float(S) * 2 * .pi, d = (arc.last! - arc[i]) / 0.21 * 0.5
                return Skin.round.uv(0.5 + cos(a) * d, 0.5 + sin(a) * d)
            }
        ) { i, _ in (one, i == 0 ? 0.6 : 1) }
    }
    /// rolled up from a triangle of layered dough: every turn ends in a step, and lies a little lower than the one before
    static let croissant = dyed { m, l in
        let N = n(l, 64, 18, 6), S = n(l, 16, 9, 5), B: [Float] = [-0.17, 0.17, 0.37, 0.55, 0.71, 0.84, 0.94, 1.12]
        let P: [[V3]] = (0...N).map { i in
            let t = Float(i) / Float(N) * 2 - 1, a = t * 1.32, side = V3(sin(a), 0, -cos(a)),
                mid = V3(sin(a) * 0.060, 0, 0.060 - cos(a) * 0.060)
            return (0..<S).map { j in
                let b = Float(j) / Float(S) * 2 * .pi, up = -cos(b), out = sin(b), c = abs(t) + 0.030 * cos(b)
                var q = 0
                while q < 6 && c > B[q + 1] { q += 1 }
                let u = q == 0 ? 0.6 : (c - B[q]) / (B[q + 1] - B[q]), step = q == 0 ? 1 : 0.90 + 0.10 * smooth(0, 0.35, u) - 0.03 * u
                let R = 0.0385 * pow(max(1 - pow(abs(t), 2.1), 0), 0.72) * step + 0.0035
                return mid + side * (out * R) + V3(0, R * 0.74 + (up > 0 ? up * R * 0.92 : up * R * 0.74), 0)
            }
        }
        m.weave(P, .crust, wrap: true, uv: { Skin.croissant.uv(Float($0) / Float(N), Float($1) / Float(S)) }) { i, j in
            (one, 0.55 + 0.45 * smooth(-0.9, 0.0, -cos(Float(j) / Float(S) * 2 * .pi)))
        }
    }
    /// folded over two sticks of chocolate, which show at its ends
    static let choco = dyed { m, l in
        let N = n(l, 14, 6, 3), S = n(l, 24, 10, 6), L: Float = 0.125
        func sec(_ a: Float, _ e: Float) -> (Float, Float) {
            let c = -cos(a), s = -sin(a)
            func p(_ x: Float) -> Float { (x < 0 ? -1 : 1) * pow(abs(x), 0.72) }
            let v = abs(a / .pi - 1), st: Float = 1 + (v < 0.30 ? 0.05 : (v < 0.52 ? 0.02 : 0))
            return (0.0205 + p(c) * (c > 0 ? 0.0245 : 0.0205) * e * st, p(s) * 0.040 * e * st)
        }
        let P: [[V3]] = (0...N).map { i in
            let t = Float(i) / Float(N), e = 0.86 + 0.14 * pow(max(1 - pow(abs(t * 2 - 1), 5), 0), 0.5)
            return (0..<S).map { j in
                let (y, z) = sec(Float(j) / Float(S) * 2 * .pi, e)
                return V3((t - 0.5) * L, y, z)
            }
        }
        m.weave(P, .crust, wrap: true, uv: { Skin.choco.uv(Float($0) / Float(N), Float($1) / Float(S)) }) { i, j in
            (one, 0.55 + 0.45 * smooth(-0.9, 0.0, -cos(Float(j) / Float(S) * 2 * .pi)))
        }
        for s in [Float(-1), 1] {
            let x = s * L / 2, E = s < 0 ? P[0] : P[N], c = m.add(V3(x + s * 0.004, 0.0205, 0), V3(s, 0, 0), Skin.sheets.uv(0.5, 0.5), one),
                id = E.map { m.add($0, V3(s, 0, 0), Skin.sheets.uv(0.5 + $0.z * 6, 0.5 - ($0.y - 0.02) * 14), one) }
            for j in 0..<S {
                let k = (j + 1) % S
                s > 0 ? m.tri(c, id[j], id[k], .crust) : m.tri(c, id[k], id[j], .crust)
            }
            if l < 2 {
                m.tint = 0
                for z in [Float(-0.014), 0.014] {
                    m.box(V3(x + s * 0.003, 0.021, z), V3(0.008, 0.009, 0.011), .lens, V3(0.045, 0.016, 0.007))
                }
                m.tint = 1
            }
        }
    }
    /// a small round or long case of short pastry with a pinched edge; `f` fills it
    static func pastry(_ m: Mesh, _ l: Int, _ R: Float, _ H: Float) {
        let S = n(l, 60, 16, 6),
            rows: [(Float, Float, Float)] =
                l == 2
                ? [(0, 0.80, 0), (H, 1, 0), (H * 0.8, 0.86, 0)]
                : [(0, 0.80, 0), (0.001, 0.83, 0.2), (H * 0.94, 0.985, 1), (H * 1.0, 0.965, 1), (H * 0.98, 0.91, 0.5), (H * 0.70, 0.88, 0)]
        m.weave(
            rows.map { y, r, w in
                (0..<S).map { j in
                    let a = -Float(j) / Float(S) * 2 * .pi, q = R * r * (1 + (l == 0 ? cos(a * 20) * 0.028 * w : 0))
                    return V3(cos(a) * q, y, sin(a) * q)
                }
            }, .crust, wrap: true, uv: { Skin.shell.uv(Float($1) / Float(S), Float($0) / 5 * 0.45) }
        ) { i, _ in (one * (i < 2 ? 0.75 : 1), i == 5 ? 0.6 : 1) }
    }
    /// tartlet: the dye is the fruit, whole and glazed
    static let tart = Good { m, l in
        m.tint = 0
        pastry(m, l, 0.045, 0.020)
        m.tint = 1
        let k = n(l, 22, 9, 5)
        m.lathe(.zero, [V2(0.040, 0.014), V2(0.034, 0.0165), V2(0.001, 0.0175)], k, .lens, one * 0.7)
        if l < 2 {
            var r = RNG(11)
            let ring: [(Int, Float)] = l == 0 ? [(1, 0), (6, 0.0145), (11, 0.0285)] : [(1, 0), (6, 0.022)]
            for (c, R) in ring {
                for i in 0..<c {
                    let a = (Float(i) + r.r(-0.15, 0.15)) / Float(c) * 6.283 + R * 90, s: Float = (l == 0 ? 0.0082 : 0.012) * r.r(0.9, 1.1),
                        p = V3(cos(a) * R, 0.0165 + (0.030 - R) * 0.12, sin(a) * R)
                    m.body(
                        [
                            (0, s * 0.6, s * 0.6), (s * 0.55, s, s), (s * 1.25, s * 0.82, s * 0.82), (s * 1.62, s * 0.40, s * 0.40),
                            (s * 1.66, 0.0002, 0.0002)
                        ], l == 0 ? 9 : 5, .lens, one * r.r(0.75, 1.1), at: p)
                }
            }
        }
        m.tint = 0
    }
    static let eclair = Good { m, l in
        let N = n(l, 24, 8, 3), S = n(l, 14, 8, 5)
        func skin(_ e0: Float) -> [[V3]] {
            (0...N).map { i in
                let t = Float(i) / Float(N), e = pow(max(1 - pow(abs(t * 2 - 1), 5), 0.0005), 0.5) * e0
                return (0..<S).map { j in
                    let a = Float(j) / Float(S) * 2 * .pi
                    return V3((t - 0.5) * 0.135, 0.0150 - cos(a) * 0.0155 * e, -sin(a) * 0.0215 * e * (1 + wob(t * 6, a) * 0.03))
                }
            }
        }
        m.weave(skin(1), .crust, wrap: true, uv: { Skin.shell.uv(Float($0) / Float(N) * 0.45, Float($1) / Float(S)) }) { _, j in
            (V3(1.0, 0.92, 0.85), 0.6 + 0.4 * smooth(-0.9, 0.2, -cos(Float(j) / Float(S) * 2 * .pi)))
        }
        m.tint = 1
        let w = n(l, 10, 5, 3)
        m.weave(
            (0...N).map { i in
                let t = Float(i) / Float(N), e = pow(max(1 - pow(abs(t * 2 - 1), 5), 0.0005), 0.5)
                return (0...w).map { j in
                    let b = (Float(j) / Float(w) * 2 - 1) * (1.05 + 0.13 * wob(t * 7, 3)), z = sin(b),
                        lift: Float = j == 0 || j == w ? 0.0002 : 0.0022
                    return V3((t - 0.5) * 0.126, 0.0150 + cos(b) * (0.0155 * e + lift), z * (0.0215 * e + lift))
                }
            }, .lens, wrap: false, uv: { V2(Float($1) * 0.004, Float($0) * 0.006) }
        ) { _, _ in (one, 1) }
        if l == 0 {
            m.bar(
                (0...26).map {
                    let t = Float($0) / 26
                    return V3((t - 0.5) * 0.105, 0.0333, sin(t * 31) * 0.0085 * (1 - pow(abs(t * 2 - 1), 6)))
                }, .lens, one * 1.9, seg: 5
            ) { _ in V2(0.0011, 0.0009) }
        }
        m.tint = 0
    }
    static let macaron = dyed { m, l in
        let S = n(l, 40, 11, 5),
            rows: [(Float, Float, Float)] =
                l == 2
                ? [(0, 0.014, 0), (0.008, 0.0225, 0), (0.020, 0.0225, 0), (0.0275, 0.001, 0)]
                : [
                    (0, 0.014, 0), (0.0035, 0.0208, 0), (0.0070, 0.0222, 0), (0.0076, 0.0232, 1), (0.0100, 0.0228, 1), (0.0108, 0.0196, 0),
                    (0.0150, 0.0196, 0), (0.0158, 0.0228, 1), (0.0182, 0.0232, 1), (0.0188, 0.0222, 0), (0.0232, 0.0200, 0),
                    (0.0262, 0.0130, 0), (0.0272, 0.0005, 0)
                ]
        m.weave(
            rows.map { y, r, w in
                (0..<S).map { j in
                    let a = -Float(j) / Float(S) * 2 * .pi, q = r + (l == 0 ? w * (wob(a * 3, y * 400) * 0.0009) : 0)
                    return V3(cos(a) * q, y + (l == 0 ? w * wob(a * 7, 1) * 0.0005 : 0), sin(a) * q)
                }
            }, .food, wrap: true, uv: { V2(Float($1) / Float(S) * 0.14, Float($0) * 0.003) }
        ) { i, _ in
            let foot = rows[i].2 > 0, cream = rows.count > 5 && (i == 5 || i == 6)
            return (cream ? V3(1.0, 0.94, 0.86) * 0.95 : one * (foot ? 0.90 : 1), cream ? 0.65 : 1)
        }
    }
    /// a piped rosette of cream: a star nozzle turned once while it is lifted off
    static func rosette(_ m: Mesh, _ p: V3, _ R: Float, _ H: Float, _ l: Int, _ c: V3, _ mt: M = .food) {
        let N = l == 0 ? 21 : 7
        let pr: [(Float, Float)] =
            l == 0 ? [(0, 0.90), (0.22, 1), (0.42, 0.86), (0.60, 0.60), (0.80, 0.34), (1, 0.02)] : [(0, 1), (0.5, 0.75), (1, 0.03)]
        m.body(pr.map { (y: $0.0 * H, x: $0.1 * R, z: $0.1 * R) }, N, mt, c, at: p) { a, h in
            let g = l == 0 ? cos((a * 7 + h * 1.5) * 2 * .pi) : 0
            return (g * R * 0.13 * (1 - h * 0.7), c * (0.90 + 0.10 * g) * (0.86 + 0.14 * h))
        }
    }
    /// a strawberry on its shoulder or on its base, with seeds and a green collar
    static func berry(_ m: Mesh, _ p: V3, _ s: Float, _ l: Int, _ tip: simd_quatf, whole: Bool = true) {
        let t = Mesh(), c = V3(0.60, 0.022, 0.022),
            pr: [(Float, Float)] =
                l == 0
                ? [(0, 0.30), (0.12, 0.78), (0.55, 1), (1.15, 0.78), (1.62, 0.42), (1.86, 0.02)] : [(0, 0.6), (0.5, 1), (1.86, 0.02)]
        t.body(pr.map { (y: $0.0 * s, x: $0.1 * s, z: $0.1 * s) }, l == 0 ? 11 : 5, .lens, c) { a, h in
            (0, mix3(V3(0.70, 0.10, 0.04), c, smooth(0.0, 0.25, h)))
        }
        if l == 0 {
            for i in 0..<22 {
                let h = 0.18 + 0.66 * Float(i) / 22, a = Float(i) * 2.4,
                    q = s * (h < 0.35 ? 0.80 + h * 0.55 : 1.02 - pow((h - 0.35) / 0.65, 1.4) * 0.72), y = s * 1.86 * h,
                    n = V3(cos(a), 0.25, sin(a)), o = V3(cos(a) * q, y, sin(a) * q) + n * 0.0002, u = V3(-sin(a), 0, cos(a)) * s * 0.055
                t.triangle(o - u, o + V3(0, s * 0.16, 0), o + u, .food, V3(0.80, 0.56, 0.16))
                t.triangle(o - u, o + u, o + V3(0, s * 0.16, 0), .food, V3(0.80, 0.56, 0.16))
            }
            if whole {
                for i in 0..<6 {
                    let a = Float(i) * 1.047, d = V3(cos(a), 0, sin(a)), w = V3(-sin(a), 0, cos(a)) * s * 0.20
                    t.quad(
                        w * 0.4, -w * 0.4, d * s * 0.85 - w * 0.2 + V3(0, -s * 0.10, 0), d * s * 0.85 + w * 0.2 + V3(0, -s * 0.10, 0),
                        .felt, V3(0.09, 0.20, 0.04))
                    t.quad(
                        -w * 0.4, w * 0.4, d * s * 0.85 + w * 0.2 + V3(0, -s * 0.10, 0), d * s * 0.85 - w * 0.2 + V3(0, -s * 0.10, 0),
                        .felt, V3(0.09, 0.20, 0.04))
                }
            }
        }
        m.stamp(t, p, tip, one, one)
    }
    private static func card(_ m: Mesh, _ l: Int, _ R: Float) {
        let k = n(l, 72, 16, 7)
        let c = V3(0.86, 0.66, 0.30), pr: [(Float, Float)] = l == 0 ? [(0, 0.96), (0.0022, 1), (0.0024, 0.93)] : [(0, 1), (0.0024, 0.93)]
        m.body(pr.map { (y: $0.0, x: $0.1 * R, z: $0.1 * R) }, k, .alloy, c) { a, h in
            let wave: Float = l == 0 && h > 0.2 && h < 0.8 ? cos(a * 150.8) * 0.0022 : 0
            return (wave, c)
        }
        m.lathe(.zero, [V2(R * 0.93, 0.0024), V2(R * 0.80, 0.0026)], k, .alloy, V3(0.82, 0.62, 0.28))
    }
    /// a dab of meringue drawn up to a point, browned where the flame reached it
    private static func peak(
        _ m: Mesh, _ l: Int, _ steps: [(Float, Float)], _ q: Float, _ a: Float, _ s: Float, _ tall: Float, _ lean: V3, _ w: V3, _ b: V3
    ) {
        let n = l == 0 ? 11 : 6, H = s * tall, o = V3(cos(a) * q, 0.025 + (0.09 - q) * 0.10, sin(a) * q)
        var P: [[V3]] = []
        for (h, e) in steps {
            P.append(
                (0..<n).map { j in
                    let t = -Float(j) / Float(n) * 2 * .pi, f: Float = l == 0 ? 1 + sin(t * 3 + h * 5) * 0.05 : 1, z: Float = s * e * f
                    return o + V3(cos(t) * z, h * H, sin(t) * z) + lean * (h * h)
                })
        }
        m.weave(P, .food, wrap: true, uv: { V2(Float($1) * 0.004, Float($0) * 0.004) }) { i, j in
            let h = steps[i].0, spot: Float = l == 0 ? wob(Float(j) * 0.21 + a, h * 2) * 0.25 * smooth(0.1, 0.4, h) : 0
            return (mix3(w, b, clampf(smooth(0.35, 1.0, h) * 0.85 + spot, 0, 1)), 0.62 + 0.38 * smooth(0, 0.35, h))
        }
    }
    /// round cakes on a gilt card: 0 strawberries set in cream between two sponges, 1 chocolate glaze that ran down the side, 2 lemon under browned meringue, 3 apples laid in a fan
    static let cakes: [Good] = [fraisier, foret, meringue, apples].map { f in
        Good { m, l in
            card(m, l, 0.122)
            f(m, l, 0.100, n(l, 56, 18, 7), V3(0.90, 0.85, 0.74), 0.0026)
        }
    }
    private static func fraisier(_ m: Mesh, _ l: Int, _ R: Float, _ k: Int, _ cream: V3, _ y0: Float) {
        let sp = V3(0.72, 0.50, 0.20)
        m.body([(y0, R * 0.98, R * 0.98), (y0 + 0.002, R, R), (0.016, R, R), (0.017, R * 0.985, R * 0.985)], k, .food, sp) { a, h in
            (l == 0 ? wob(a * 9, h * 5) * 0.0006 : 0, sp * (0.82 + 0.22 * wob(a * 21, h * 7) + (h < 0.05 ? -0.2 : 0)))
        }
        m.lathe(.zero, [V2(R * 0.985, 0.017), V2(R * 0.985, 0.046)], k, .food, cream)
        m.body([(0.046, R * 0.985, R * 0.985), (0.047, R, R), (0.059, R, R), (0.060, R * 0.98, R * 0.98)], k, .food, sp) { a, h in
            (0, sp * (0.86 + 0.22 * wob(a * 17 + 2, h * 9)))
        }
        // cut halves against the side
        if l < 2 {
            let N = l == 0 ? 17 : 11
            for i in 0..<N {
                let a = Float(i) / Float(N) * 2 * .pi, d = V3(cos(a), 0, sin(a)), u = V3(-sin(a), 0, cos(a)),
                    s: Float = l == 0 ? 0.0145 : 0.018, o = d * (R * 0.985 + 0.0009)
                func P(_ x: Float, _ y: Float) -> V3 { o + u * -x + V3(0, 0.0185 + y, 0) - d * (x * x * 5) }
                let
                    rim: [(Float, Float)] = [
                        (-0.30, 0), (0.30, 0), (0.80, 0.30), (0.78, 0.85), (0.40, 1.50), (0, 1.80), (-0.40, 1.50), (-0.78, 0.85),
                        (-0.80, 0.30)
                    ],
                    c = m.add(P(0, s * 0.75), d, .zero, V3(0.90, 0.52, 0.40)),
                    id = rim.map { m.add(P($0.0 * s, $0.1 * s), d, .zero, V3(0.62, 0.035, 0.03)) }
                for j in 0..<rim.count { m.tri(c, id[j], id[(j + 1) % rim.count], .lens) }
            }
        }
        m.tint = 1
        m.lathe(.zero, [V2(R * 0.995, 0.0595), V2(R * 0.985, 0.0625), V2(R * 0.6, 0.0632), V2(0.0005, 0.0632)], k, .lens, one)
        m.tint = 0
        if l < 2 {
            let N = l == 0 ? 12 : 8
            for i in 0..<N {
                let a = Float(i) / Float(N) * 2 * .pi
                rosette(m, V3(cos(a) * R * 0.86, 0.0622, sin(a) * R * 0.86), 0.0112, 0.0165, l, cream)
            }
            berry(m, V3(0.012, 0.070, 0.004), 0.0125, l, simd_quatf(angle: 1.25, axis: V3(0.2, 0, 1)))
            berry(m, V3(-0.018, 0.070, 0.012), 0.0115, l, simd_quatf(angle: 1.4, axis: V3(1, 0, 0.3)))
            berry(m, V3(-0.006, 0.070, -0.018), 0.0120, l, simd_quatf(angle: -1.3, axis: V3(1, 0, -0.4)))
        }
    }
    private static func foret(_ m: Mesh, _ l: Int, _ R: Float, _ k: Int, _ cream: V3, _ y0: Float) {
        let dark = V3(0.060, 0.020, 0.010)
        m.body([(y0, R * 0.97, R * 0.97), (0.056, R * 0.97, R * 0.97)], k, .food, V3(0.20, 0.085, 0.038)) { a, h in
            (0, V3(0.20, 0.085, 0.038) * (0.8 + 0.5 * wob(a * 31, h * 11)))
        }
        m.body(
            [
                (0.0, R * 0.972, R * 0.972), (0.004, R * 1.006, R * 1.006), (0.056, R * 1.008, R * 1.008), (0.0615, R * 0.985, R * 0.985),
                (0.0632, R * 0.93, R * 0.93), (0.0636, R * 0.5, R * 0.5), (0.0636, 0.0005, 0.0005)
            ].map { (y: $0.0, x: $0.1, z: $0.2) }, k, .lens, dark)
        // shavings in the middle, crumbs round the foot
        if l < 2 {
            for i in 0..<(l == 0 ? 9 : 6) {
                let a = Float(i) / Float(l == 0 ? 9 : 6) * 2 * .pi, p = V3(cos(a) * R * 0.76, 0.0632, sin(a) * R * 0.76)
                rosette(m, p, 0.0150, 0.0175, l, cream)
                m.stamp(cherry.lod[l == 0 ? 0 : 2], p + V3(0, 0.0135, 0), simd_quatf(angle: Float(i), axis: Y), V3(0.80, 0.80, 0.80), one)
            }
            if l == 0 {
                var r = RNG(5)
                for _ in 0..<150 {
                    let a = r.r(0, 6.283), q = r.f().squareRoot() * R * 0.52,
                        o = V3(cos(a) * q, 0.0640 + r.r(0, 0.007) * (1 - q / (R * 0.52)), sin(a) * q), b = r.r(0, 6.283),
                        u = V3(cos(b), r.r(-0.3, 0.5), sin(b)) * r.r(0.004, 0.009), w = V3(-sin(b), 0.5, cos(b)) * r.r(0.0012, 0.0022),
                        c = V3(0.085, 0.032, 0.015) * r.r(0.7, 1.7)
                    m.quad(o - u - w, o + u - w, o + u + w, o - u + w, .food, c)
                    m.quad(o + u - w, o - u - w, o - u + w, o + u + w, .food, c)
                }
                for i in 0..<90 {
                    let a = Float(i) / 90 * 2 * .pi + r.r(-0.03, 0.03), q = R * r.r(0.985, 1.05), s = r.r(0.0014, 0.0030)
                    m.body(
                        [(0, s * 0.8, s * 0.8), (s, s, s), (s * 1.7, 0.0002, 0.0002)], 5, .food, V3(0.10, 0.038, 0.018) * r.r(0.7, 1.4),
                        at: V3(cos(a) * q, y0, sin(a) * q))
                }
            }
        }
    }
    private static func meringue(_ m: Mesh, _ l: Int, _ R: Float, _ k: Int, _ cream: V3, _ y0: Float) {
        pastry(m, l, R * 1.06, 0.030)
        m.lathe(.zero, [V2(R * 0.93, 0.024), V2(0.0005, 0.026)], k, .lens, V3(0.90, 0.68, 0.10))
        let w = V3(0.93, 0.89, 0.80), b = V3(0.56, 0.27, 0.075)
        if l == 2 {
            m.body([(0.026, 0.09, 0.09), (0.046, 0.08, 0.08), (0.060, 0.001, 0.001)], 7, .food, mix3(w, b, 0.25))
        } else {
            var r = RNG(3)
            let ring: [(Int, Float)] = l == 0 ? [(17, 0.082), (12, 0.058), (7, 0.034), (1, 0)] : [(10, 0.076), (6, 0.044), (1, 0)]
            let steps: [(Float, Float)] =
                l == 0
                ? [(0, 0.92), (0.14, 1.0), (0.32, 0.92), (0.52, 0.66), (0.72, 0.38), (0.90, 0.16), (1.0, 0.01)]
                : [(0, 1), (0.4, 0.85), (1, 0.01)]
            for (c, q) in ring {
                for i in 0..<c {
                    peak(
                        m, l, steps, q, (Float(i) + r.r(-0.08, 0.08)) / Float(max(c, 1)) * 2 * .pi + q * 40,
                        (l == 0 ? 0.0148 : 0.022) * r.r(0.92, 1.1), r.r(1.7, 2.1), V3(r.r(-0.006, 0.006), 0, r.r(-0.006, 0.006)), w, b)
                }
            }
        }
    }
    // half-moons lapping over each other
    private static func apples(_ m: Mesh, _ l: Int, _ R: Float, _ k: Int, _ cream: V3, _ y0: Float) {
        pastry(m, l, R * 1.10, 0.026)
        m.lathe(.zero, [V2(R * 0.97, 0.018), V2(0.0005, 0.021)], k, .lens, V3(0.62, 0.36, 0.10))
        if l < 2 {
            var r = RNG(9)
            let rings: [(Int, Float, Float)] =
                l == 0 ? [(30, 0.071, 0.052), (17, 0.036, 0.046), (7, 0.013, 0.026)] : [(16, 0.068, 0.060), (8, 0.030, 0.05)]
            for (c, q, L) in rings {
                for i in 0..<c {
                    let a: Float = Float(i) / Float(c) * 2 * .pi, d = V3(cos(a), 0, sin(a)), u = V3(-sin(a), 0, cos(a)),
                        y: Float = 0.0215 + (0.09 - q) * 0.10, col: V3 = V3(0.88, 0.66, 0.24) * r.r(0.88, 1.08), th: Float = 0.0035,
                        wd: Float = 2 * .pi * q / Float(c) * 2.1
                    func P(_ s: Float, _ t: Float) -> V3 {
                        let along: Float = q + s * L * 0.5, over: Float = (t - 0.5) * wd + (1 - s * s) * 0.006,
                            up: Float = y + t * 0.0062 - (1 - t) * 0.0012
                        return d * along + u * over + V3(0, up, 0)
                    }
                    let S = l == 0 ? 6 : 2
                    for z in 0..<S {
                        let s0: Float = Float(z) / Float(S) * 2 - 1, s1: Float = Float(z + 1) / Float(S) * 2 - 1,
                            e0: Float = max(1 - s0 * s0, 0).squareRoot() * 0.5, e1: Float = max(1 - s1 * s1, 0).squareRoot() * 0.5,
                            A = P(s0, 0.5 - e0), B = P(s1, 0.5 - e1), C = P(s1, 0.5 + e1), D = P(s0, 0.5 + e0), dn = V3(0, -th, 0),
                            edge = V3(0.70, 0.36, 0.09) * r.r(0.8, 1.1)
                        m.quad(A, D, C, B, .lens, col)
                        m.quad(D, D + dn, C + dn, C, .lens, edge)
                    }
                }
            }
        }
    }
    static let cake = cakes[0]
    /// what they lie on in the window: 0 a steel tray with a paper lace mat, 1 a wooden board with baking paper; 0.52 x 0.29 m
    static let trays: [Good] = (0..<2).map { kind in
        Good { m, l in
            let W: Float = 0.26, D: Float = 0.145
            if kind == 0 {
                let st = V3(0.66, 0.64, 0.60)
                m.slab(-W, W, 0, 0.004, -D, D, l == 0 ? 0.13 : 9, .alloy, st, 3)
                if l < 2 {
                    for (a, b, c, d) in [
                        (-W, W, D - 0.005, D), (-W, W, -D, -D + 0.005), (-W, -W + 0.005, -D + 0.005, D - 0.005),
                        (W - 0.005, W, -D + 0.005, D - 0.005)
                    ] as [(Float, Float, Float, Float)] { m.slab(a, b, 0.004, 0.012, c, d, l == 0 ? 0.13 : 9, .alloy, st * 1.1, 31) }
                }
                let pw = V3(0.88, 0.87, 0.83), w = W - 0.022, d = D - 0.022
                m.slab(-w, w, 0.004, 0.0052, -d, d, l == 0 ? 0.03 : 9, .felt, pw, 2)
                if l == 0 {
                    func lace(_ o: V3, _ u: V3, _ v: V3) {
                        let r: Float = 0.0078
                        for j in 0..<6 {
                            let a = Float(j) / 6 * .pi, b = Float(j + 1) / 6 * .pi
                            for (q0, q1) in [(Float(0), Float(0.38)), (0.62, 1.0)] {
                                func P(_ q: Float, _ t: Float) -> V3 { o + u * (cos(t) * r * q) + v * (sin(t) * r * q) }
                                let k = [P(q0, a), P(q1, a), P(q1, b), P(q0, b)], up = simd_cross(k[1] - k[0], k[2] - k[0]).y > 0
                                up ? m.quad(k[0], k[1], k[2], k[3], .felt, pw, n: Y) : m.quad(k[3], k[2], k[1], k[0], .felt, pw, n: Y)
                            }
                        }
                    }
                    let nx = 30, nz = 15
                    for i in 0..<nx {
                        let x = -w + (Float(i) + 0.5) / Float(nx) * 2 * w
                        for s in [Float(-1), 1] { lace(V3(x, 0.0052, s * d), V3(1, 0, 0), V3(0, 0, s)) }
                    }
                    for i in 0..<nz {
                        let z = -d + (Float(i) + 0.5) / Float(nz) * 2 * d
                        for s in [Float(-1), 1] { lace(V3(s * w, 0.0052, z), V3(0, 0, 1), V3(s, 0, 0)) }
                    }
                }
            } else {
                m.slab(-W, W, 0, 0.012, -D, D, l == 0 ? 0.13 : 9, .boards, V3(0.95, 0.70, 0.42), 7)
                m.slab(-W + 0.012, W - 0.012, 0.012, 0.0130, -D + 0.008, D - 0.008, l == 0 ? 0.03 : 9, .felt, V3(0.74, 0.62, 0.43), 2)
            }
        }
    }

    // MARK: chocolate
    /// filled chocolates, 0 a square with ridges, 1 a dome with a swirl, 2 a bar with white threads, 3 a truffle rolled in cocoa, 4 a moulded shell. The dye is the chocolate
    static func praline(_ k: Int) -> Good {
        Good(fine: 2.6) { m, l in
            m.tint = 1
            let S = n(l, 20, 10, 6), white = V3(0.80, 0.70, 0.52)
            func rows(_ p: [(Float, Float)], _ x: Float = 1, _ z: Float = 1) -> [(y: Float, x: Float, z: Float)] {
                (l == 2 ? [p[0], p[p.count / 2], p[p.count - 1]] : p).map { (y: $0.0, x: $0.1 * x, z: $0.1 * z) }
            }
            switch k {
            case 0:
                m.body(rows([(0, 0.0138), (0.0095, 0.0133), (0.0118, 0.0122), (0.0126, 0.0100), (0.0128, 0.0003)]), S, .lens, one, sq: 6)
                if l == 0 {
                    for i in -1...1 {
                        let o = Float(i) * 0.0052
                        m.bar(
                            [V3(-0.0085 + max(o, 0), 0.0127, -0.0085 - min(o, 0)), V3(0.0085 + min(o, 0), 0.0127, 0.0085 - max(o, 0))],
                            .lens, one, e: 2, seg: 6
                        ) { _ in V2(0.0011, 0.0011) }
                    }
                }
            case 1:
                m.body(
                    rows([(0, 0.0125), (0.0015, 0.0142), (0.0060, 0.0140), (0.0110, 0.0108), (0.0142, 0.0060), (0.0152, 0.0003)]), S, .lens,
                    one)
                if l < 2 {
                    m.bar(
                        (0...(l == 0 ? 22 : 8)).map {
                            let t = Float($0) / (l == 0 ? 22 : 8), a = t * 11, q = 0.0086 * (1 - t)
                            return V3(cos(a) * q, 0.0124 + 0.0032 * t, sin(a) * q)
                        }, .lens, one * 1.12, e: 2, seg: l == 0 ? 6 : 4
                    ) { V2(0.0016 - 0.0006 * $0, 0.0016 - 0.0006 * $0) }
                }
            case 2:
                m.body(
                    rows([(0, 0.0100), (0.0085, 0.0096), (0.0108, 0.0084), (0.0114, 0.0060), (0.0115, 0.0003)], 1, 1.55), S, .lens, one,
                    sq: 5)
                if l == 0 {
                    m.tint = 0
                    m.bar(
                        (0...30).map {
                            let t = Float($0) / 30
                            return V3(sin(t * 34) * 0.0074, 0.0117, (t - 0.5) * 0.024)
                        }, .lens, white, e: 2, seg: 5
                    ) { _ in V2(0.0007, 0.0006) }
                    m.tint = 1
                }
            case 3:
                m.body(
                    rows([
                        (0, 0.0060), (0.0012, 0.0098), (0.0052, 0.0136), (0.0104, 0.0138), (0.0160, 0.0104), (0.0192, 0.0056),
                        (0.0202, 0.0003)
                    ]), S, .felt, one
                ) { a, h in
                    let w = wob(cos(a * 6.283) * 1.4, sin(a * 6.283) * 1.4 + h * 3)
                    return (w * 0.0010 * sin(h * .pi), one * (1.0 + w * 0.22))
                }
            default:
                m.body(
                    rows([(0, 0.0132), (0.0020, 0.0142), (0.0064, 0.0128), (0.0104, 0.0092), (0.0126, 0.0048), (0.0131, 0.0003)]),
                    l == 0 ? 32 : S, .lens, one
                ) { a, h in
                    let g = l == 0 ? cos(a * 6.283 * 8) : 0
                    return (g * 0.0011 * (1 - h * 0.6), one * (1 + g * 0.10))
                }
            }
            m.tint = 0
        }
    }
    static let pralines = (0..<5).map { praline($0) }
    /// a raspberry standing on its open end: little beads in rows, each with a shine of its own
    static let raspberry = Good(fine: 2.2) { m, l in
        let c = V3(0.56, 0.030, 0.070), N = l == 0 ? 13 : (l == 1 ? 7 : 4)
        m.body(
            (0...N).map {
                let t = Float($0) / Float(N)
                return (
                    y: 0.0215 * (1 - cos(t * .pi * 0.94 + 0.12)) / 2, x: max(0.0098 * pow(sin(t * .pi * 0.94 + 0.12), 0.72), 0.0004),
                    z: max(0.0098 * pow(sin(t * .pi * 0.94 + 0.12), 0.72), 0.0004)
                )
            }, l == 0 ? 30 : (l == 1 ? 14 : 7), .lens, c
        ) { a, h in
            let row = h * 6.5, f = l == 2 ? 0.5 : abs(sin(row * .pi)) * abs(sin((a * 10 + (Int(row) % 2 == 0 ? 0 : 0.5)) * .pi))
            return ((f - 0.4) * 0.0024 * sin(min(h * 1.1, 1) * .pi), mix3(c * 0.45, c * 1.25, f))
        }
    }

    // MARK: cheese
    /// a piece of a wheel, from angle `open` to a full turn, standing on its flat side round `at`. The rind is rounded and mottled; where it is cut, a thin line of rind runs round the paste. eyes: small holes in the paste; blue: veins of mould
    static func wheel(
        _ m: Mesh, _ l: Int, _ R: Float, _ h: Float, rind: V3, paste: V3, open a0: Float = 0, bulge: Float = 0.03, top: V3? = nil,
        eyes: Bool = false, blue: Bool = false, round: Float = 0.16, seg: (Int, Int, Int) = (40, 22, 12), at o: V3 = .zero
    ) {
        let a1 = 2 * Float.pi, e = min(R, h) * round, k = max(3, Int(Float(n(l, seg.0, seg.1, seg.2)) * (a1 - a0) / a1 + 0.5)),
            lid = top ?? rind * 1.06,
            pr = [
                V2(R - e, 0), V2(R - e * 0.30, e * 0.30), V2(R, e), V2(R + bulge * h, h * 0.5), V2(R, h - e),
                V2(R - e * 0.30, h - e * 0.30), V2(R - e, h), V2(R * 0.62, h + 0.0004), V2(R * 0.32, h + 0.0007), V2(0.0004, h + 0.0010)
            ]
        m.thrown(o, l == 2 ? [pr[0], pr[2], pr[4], pr[6], pr[9]] : pr, k, .food, rind, fine: l == 0 ? 3 : 1, from: a0, to: a1) { q in
            mix3(rind, lid, smooth(h - e, h, q.y))
                * (1 + 0.13 * wob(q.x * 6 / R.squareRoot() + R * 40, q.z * 7 / R.squareRoot() + q.y * 26))
        }
        if a0 <= 0 { return }
        let line = rind * 0.78 + paste * 0.10, th = max(min(R, h) * 0.055, 0.0022), rows = l == 0 ? 7 : (l == 1 ? 3 : 1),
            cols = l == 0 ? 9 : (l == 1 ? 4 : 1)
        func edge(_ y: Float) -> Float {
            let q = clampf((abs(y - h / 2) - (h / 2 - e)) / e, 0, 1)
            return R - e * (1 - max(1 - q * q, 0).squareRoot()) + bulge * h * max(1 - pow(abs(y / h * 2 - 1), 2), 0)
        }
        for (s, a) in [(Float(-1), a0), (1, a1)] {
            let q = V3(cos(a), 0, sin(a)), nn = V3(-sin(a), 0, cos(a)) * s
            func P(_ r: Float, _ y: Float, _ out: Float = 0) -> V3 { o + q * r + V3(0, y, 0) + nn * out }
            func face(_ a: V3, _ b: V3, _ c: V3, _ d: V3, _ k: V3) {
                m.quad(
                    a, b, c, d, .food, k,
                    uv: (V2(0, 0), V2(simd_distance(a, b), 0), V2(simd_distance(a, b), simd_distance(b, c)), V2(0, simd_distance(b, c))),
                    n: nn)
            }
            for i in 0..<rows {
                let u0 = Float(i) / Float(rows), u1 = Float(i + 1) / Float(rows), ya = th + (h - 2 * th) * u0, yb = th + (h - 2 * th) * u1
                for j in 0..<cols {
                    let v0 = Float(j) / Float(cols), v1 = Float(j + 1) / Float(cols), w = wob(v0 * 3 + R * 9, u0 * 2.4 + s),
                        near = smooth(0.72, 1.0, v1)
                    face(
                        P((edge(ya) - th) * v0, ya), P((edge(ya) - th) * v1, ya), P((edge(yb) - th) * v1, yb), P((edge(yb) - th) * v0, yb),
                        paste * (1 + w * 0.05) * mix3(V3(1, 1, 1), V3(0.94, 0.88, 0.76), near))
                }
                face(P(edge(ya) - th, ya), P(edge(ya), ya), P(edge(yb), yb), P(edge(yb) - th, yb), line)
            }
            face(P(0, 0), P(edge(0), 0), P(edge(th), th), P(0, th), line)
            face(P(0, h - th), P(edge(h - th), h - th), P(edge(h), h), P(0, h), line)
            if l < 2 && (eyes || blue) {
                var r = RNG(UInt64(R * 1000) + (s > 0 ? 7 : 3))
                for _ in 0..<(blue ? (l == 0 ? 46 : 16) : (l == 0 ? 11 : 5)) {
                    let y = th + r.r(0.10, 0.90) * (h - 2 * th), x = r.r(0.10, 0.90) * (edge(y) - th), b = r.r(0, 6.283),
                        L = blue ? r.r(0.003, 0.009) : r.r(0.0016, 0.0036) * (R > 0.2 ? 1.8 : 1), W = blue ? r.r(0.0010, 0.0026) : L * 0.8,
                        u = q * cos(b) + V3(0, sin(b), 0), v = V3(0, cos(b), 0) - q * sin(b), c = P(x, y, 0.0005), N = blue ? 5 : 7,
                        col = blue ? V3(0.12, 0.20, 0.19) * r.r(0.7, 1.6) : paste * V3(0.62, 0.54, 0.42)
                    let mid = m.add(c, nn, .zero, col),
                        ring = (0..<N).map { i -> UInt32 in
                            let t = Float(i) / Float(N) * 6.283, z = r.r(0.75, 1.2)
                            return m.add(c + u * (cos(t) * L * z) + v * (sin(t) * W * z), nn, .zero, col * 1.15)
                        }
                    for i in 0..<N {
                        let x = ring[i], y = ring[(i + 1) % N]
                        if simd_dot(simd_cross(u, v), nn) > 0 { m.tri(mid, x, y, .food) } else { m.tri(mid, y, x, .food) }
                    }
                }
            }
        }
    }
    static func drum(
        _ R: Float, _ h: Float, rind: V3, paste: V3, open: Float = 0, bulge: Float = 0.03, top: V3? = nil, eyes: Bool = false,
        blue: Bool = false, round: Float = 0.16, fine: Float = 1
    ) -> Good {
        dyed(fine: fine) { m, l in
            wheel(
                m, l, R, h, rind: rind, paste: paste, open: open, bulge: bulge, top: top, eyes: eyes, blue: blue, round: round,
                seg: R > 0.2 ? (56, 28, 14) : (40, 22, 12))
        }
    }
    static let mountain = drum(0.29, 0.105, rind: V3(0.40, 0.235, 0.095), paste: V3(0.88, 0.68, 0.32), top: V3(0.47, 0.30, 0.13)),
        mountainCut = drum(
            0.29, 0.105, rind: V3(0.40, 0.235, 0.095), paste: V3(0.90, 0.71, 0.34), open: 1.15, top: V3(0.47, 0.30, 0.13), eyes: true),
        tomme = drum(0.105, 0.085, rind: V3(0.40, 0.345, 0.255), paste: V3(0.88, 0.80, 0.56), top: V3(0.47, 0.42, 0.33)),
        tommeCut = drum(
            0.105, 0.085, rind: V3(0.40, 0.345, 0.255), paste: V3(0.93, 0.78, 0.42), open: 1.4, top: V3(0.47, 0.42, 0.33), eyes: true)
    static let
        bloomy = drum(
            0.056, 0.032, rind: V3(0.88, 0.84, 0.72), paste: V3(0.92, 0.84, 0.58), top: V3(0.93, 0.90, 0.82), round: 0.34, fine: 1.7),
        wheelSoft = drum(
            0.17, 0.030, rind: V3(0.90, 0.86, 0.76), paste: V3(0.94, 0.82, 0.50), open: 0.9, top: V3(0.93, 0.90, 0.81), round: 0.30),
        washed = drum(
            0.055, 0.036, rind: V3(0.78, 0.38, 0.12), paste: V3(0.90, 0.72, 0.36), top: V3(0.84, 0.47, 0.18), round: 0.32, fine: 1.7),
        blue = drum(0.095, 0.105, rind: V3(0.72, 0.69, 0.58), paste: V3(0.95, 0.90, 0.68), open: 1.7, blue: true),
        red = drum(0.075, 0.12, rind: V3(0.66, 0.045, 0.022), paste: V3(0.94, 0.62, 0.20), open: 1.2, bulge: 0.12, round: 0.40)
    /// a log of goat's cheese rolled in ash, lying, one end cut off
    static let log = dyed(fine: 1.7) { m, l in
        let ash = V3(0.40, 0.39, 0.37), k = n(l, 22, 13, 7), t = Mesh()
        t.thrown(
            .zero, [V2(0.0004, 0), V2(0.018, 0.0004), V2(0.0262, 0.003), V2(0.0290, 0.010), V2(0.0285, 0.120)], k, .food, ash,
            fine: l == 0 ? 3 : 1
        ) { q in ash * (1 + wob(q.x * 60 + q.y * 9, q.z * 60 + q.y * 40) * 0.26) }
        let white = V3(0.95, 0.93, 0.86)
        t.tint = 1
        t.thrown(V3(0, 0.120, 0), [V2(0.0285, 0), V2(0.0268, 0.0002)], k, .food, ash * 0.8)
        t.thrown(V3(0, 0.1202, 0), [V2(0.0268, 0), V2(0.018, 0.0003), V2(0.0004, 0.0004)], k, .food, white) { q in
            mix3(V3(0.90, 0.85, 0.70), white, q.y / 0.0004)
        }
        m.tint = 0
        m.stamp(t, V3(-0.06, 0.0285, 0), simd_quatf(angle: -.pi / 2, axis: V3(0, 0, 1)), one, one)
        for i in m.v.indices { m.v[i].tint = 1 }
    }
    /// a cut-off pyramid of goat's cheese, its edges rounded by hand
    static let pyramid = dyed(fine: 1.7) { m, l in
        let ash = V3(0.47, 0.46, 0.43)
        m.body(
            l == 2
                ? [(0, 0.033, 0.033), (0.050, 0.020, 0.020), (0.055, 0.0004, 0.0004)]
                : [
                    (0, 0.031, 0.031), (0.003, 0.0345, 0.0345), (0.008, 0.0345, 0.0345), (0.028, 0.0280, 0.0280), (0.048, 0.0212, 0.0212),
                    (0.0525, 0.0185, 0.0185), (0.0545, 0.0140, 0.0140), (0.0550, 0.0004, 0.0004)
                ], n(l, 28, 16, 8), .food, ash, sq: 5
        ) { a, t in (0, ash * (1 + wob(cos(a * 6.283) * 1.1, sin(a * 6.283) * 1.3 + t * 3) * 0.24)) }
    }
    /// fresh cheese out of its mould, with the marks of the basket round it
    static let fresh = dyed(fine: 1.9) { m, l in
        let w = V3(0.95, 0.94, 0.89)
        m.body(
            l == 2
                ? [(0, 0.031, 0.031), (0.020, 0.033, 0.033), (0.027, 0.028, 0.028), (0.0275, 0.0004, 0.0004)]
                : [
                    (0, 0.0300, 0.0300), (0.003, 0.0335, 0.0335), (0.007, 0.0342, 0.0342), (0.014, 0.0340, 0.0340), (0.021, 0.0333, 0.0333),
                    (0.0245, 0.0315, 0.0315), (0.0265, 0.0270, 0.0270), (0.0272, 0.0150, 0.0150), (0.0275, 0.0004, 0.0004)
                ], n(l, 40, 18, 9), .food, w
        ) { a, t in
            let g = l == 0 && t > 0.1 && t < 0.65 ? cos(a * 6.283 * 20) : 0
            return (g * 0.0005, w * (1 + g * 0.025))
        }
    }
    /// a wedge cut from a bigger wheel, its rind to one side
    static let wedge = dyed { m, l in
        wheel(
            m, l, 0.175, 0.072, rind: V3(0.42, 0.25, 0.10), paste: V3(0.91, 0.72, 0.36), open: 2 * .pi - 0.52, top: V3(0.50, 0.32, 0.14),
            eyes: true, seg: (90, 44, 24), at: V3(-0.115, 0, 0.030))
    }
    /// price card on a pick; what each one says is in `Textures.tickets`
    static func tag(_ i: Int) -> Good {
        Good(fine: 1.3) { m, l in
            if l < 2 || i % 2 == 0 {
                let c = one * 0.8
                if i < 12 {
                    m.card(V3(-0.034, 0.045, 0.002), V3(0.068, 0, 0), V3(0, 0.050, -0.012), .price, i)
                } else {
                    m.card(V3(-0.034, 0.045, 0.002), V3(0.068, 0, 0), V3(0, 0.050, -0.012), .tag, i - 12)
                }
                if l == 2 { return }
                m.beam(V3(0, 0, 0.0005), V3(0, 0.050, 0), 0.003, .chrome, V3(0.7, 0.7, 0.7))
                if l == 0 {
                    m.quad(V3(0.034, 0.045, 0.001), V3(-0.034, 0.045, 0.001), V3(-0.034, 0.095, -0.011), V3(0.034, 0.095, -0.011), .flat, c)
                }
            }
        }
    }
    static let tags = (0..<36).map { tag($0) }

    // MARK: bottles, jars, pots
    static let bordeaux: [V2] = [
        V2(0.030, 0), V2(0.037, 0.004), V2(0.037, 0.190), V2(0.033, 0.212), V2(0.016, 0.232), V2(0.0135, 0.245), V2(0.0135, 0.292),
        V2(0.015, 0.294), V2(0.0145, 0.300), V2(0.0, 0.300)
    ]
    static let burgundy: [V2] = [
        V2(0.034, 0), V2(0.041, 0.004), V2(0.041, 0.150), V2(0.037, 0.180), V2(0.022, 0.220), V2(0.0145, 0.248), V2(0.0135, 0.290),
        V2(0.015, 0.292), V2(0.0145, 0.298), V2(0.0, 0.298)
    ]
    static let bubbly: [V2] = [
        V2(0.036, 0), V2(0.045, 0.005), V2(0.045, 0.160), V2(0.040, 0.195), V2(0.024, 0.235), V2(0.0175, 0.262), V2(0.0175, 0.296),
        V2(0.0205, 0.300), V2(0.0205, 0.316), V2(0.012, 0.324), V2(0.0, 0.325)
    ]
    static func bottle(_ p: [V2], _ glass: V3, _ foil: V3, _ label: Int, lh: Float = 0.075) -> Good {
        Good(mid: true) { m, v in
            let l = v == 3 ? 0 : v, k = v == 3 ? 12 : n(l, 16, 8, 4),
                q = l == 0 ? p : (l == 1 ? [p[1], p[2], p[3], p[4], p[5], p[6], p.last!] : [p[1], p[2], p.last!]), neck = p[5].y
            m.thrown(.zero, q, k, .glassWin, glass, fine: v == 0 ? 3 : (v == 3 ? 2 : 1))
            if l < 2 {
                let r0 = p[5].x + 0.0012
                m.thrown(.zero, [V2(r0, neck), V2(r0, p[6].y), V2(p[7].x + 0.001, p[7].y), V2(0.001, p.last!.y + 0.001)], k, .paint, foil)
            }
            let R = p[2].x + 0.0009, y0: Float = 0.045, S = v == 3 ? 5 : n(l, 7, 4, 2)
            let (u0, u1, u2, _) = Print.label.uv(label), sp: Float = 1.05
            for i in 0..<S {
                let a = -sp + 2 * sp * Float(i) / Float(S), b = -sp + 2 * sp * Float(i + 1) / Float(S), f0 = Float(i) / Float(S),
                    f1 = Float(i + 1) / Float(S)
                let A = V3(sin(a) * R, y0, cos(a) * R), B = V3(sin(b) * R, y0, cos(b) * R)
                let i0 = m.add(A, simd_normalize(V3(A.x, 0, A.z)), V2(mix(u0.x, u1.x, f0), u0.y), one),
                    i1 = m.add(B, simd_normalize(V3(B.x, 0, B.z)), V2(mix(u0.x, u1.x, f1), u0.y), one),
                    i2 = m.add(B + Y * lh, simd_normalize(V3(B.x, 0, B.z)), V2(mix(u0.x, u1.x, f1), u2.y), one),
                    i3 = m.add(A + Y * lh, simd_normalize(V3(A.x, 0, A.z)), V2(mix(u0.x, u1.x, f0), u2.y), one)
                m.tri(i0, i1, i2, .wares)
                m.tri(i0, i2, i3, .wares)
            }
        }
    }
    static let green = V3(0.018, 0.040, 0.016), amber = V3(0.075, 0.034, 0.008), rose = V3(0.62, 0.22, 0.16), pale = V3(0.42, 0.44, 0.26)
    static let bottles: [Good] = [
        bottle(bordeaux, green, V3(0.16, 0.012, 0.02), 0), bottle(burgundy, V3(0.03, 0.05, 0.018), V3(0.28, 0.19, 0.05), 1),
        bottle(bordeaux, green * 0.8, V3(0.02, 0.02, 0.03), 2), bottle(burgundy, pale, V3(0.50, 0.40, 0.16), 4),
        bottle(bordeaux, rose, V3(0.55, 0.48, 0.42), 5), bottle(bubbly, green, V3(0.50, 0.36, 0.10), 9, lh: 0.06),
        bottle(burgundy, green, V3(0.20, 0.02, 0.03), 6), bottle(bordeaux, amber, V3(0.05, 0.10, 0.07), 3),
        bottle(burgundy, V3(0.02, 0.035, 0.014), V3(0.03, 0.03, 0.03), 7),
        bottle(bubbly, V3(0.02, 0.03, 0.012), V3(0.30, 0.03, 0.05), 8, lh: 0.06)
    ]
    /// jar with a cloth or metal lid: the dye is what is inside
    static let jar = Good { m, l in
        let k = n(l, 20, 10, 5)
        m.tint = 1
        m.thrown(.zero, [V2(0.030, 0), V2(0.035, 0.004), V2(0.035, 0.078), V2(0.030, 0.088)], k, .lens, one, fine: l == 0 ? 3 : 1)
        m.tint = 0
        m.thrown(
            .zero, [V2(0.0325, 0.086), V2(0.0325, 0.100), V2(0.030, 0.102), V2(0.001, 0.102)], k, .gold, V3(0.75, 0.58, 0.30),
            fine: l == 0 ? 2 : 1)
        let u = Print.label.uv(3), N = l == 1 ? 2 : 5, R: Float = 0.0353
        for i in 0..<N {
            let f0 = Float(i) / Float(N), f1 = Float(i + 1) / Float(N), a = (f0 - 0.5) * 1.25, b = (f1 - 0.5) * 1.25
            m.quad(
                V3(sin(a) * R, 0.022, cos(a) * R), V3(sin(b) * R, 0.022, cos(b) * R), V3(sin(b) * R, 0.062, cos(b) * R),
                V3(sin(a) * R, 0.062, cos(a) * R), .wares, one,
                uv: (mix2(u.0, u.1, f0), mix2(u.0, u.1, f1), mix2(u.3, u.2, f1), mix2(u.3, u.2, f0)))
        }
    }
    /// a bottle in a rack, seen from its neck: it lies along z with the foot at the wall. The dye is the foil
    static let lying = Good(mid: true, fine: 1.5) { m, v in
        let l = v == 3 ? 0 : v, q = simd_quatf(angle: .pi / 2, axis: X), T = Mesh()
        T.thrown(
            .zero,
            l == 0
                ? [V2(0.040, 0), V2(0.040, 0.13), V2(0.034, 0.158), V2(0.0165, 0.188), V2(0.0140, 0.215)]
                : [V2(0.040, 0), V2(0.039, 0.13), V2(0.015, 0.19)], v == 3 ? 10 : n(l, 14, 7, 4), .glassWin, green, fine: v == 0 ? 2 : 1)
        T.tint = 1
        T.thrown(
            .zero, [V2(0.0152, 0.20), V2(0.0152, 0.288), V2(0.0145, 0.291), V2(0.0004, 0.2915)], v == 3 ? 9 : n(l, 12, 6, 4), .paint, one)
        m.tint = 0
        m.stamp(T, .zero, q, one, one)
        for i in m.v.indices { m.v[i].tint = T.v[i].tint }
    }
    static func pot(_ p: [V2], _ mat: M, _ seg: Int = 32) -> Good {
        dyed(mid: true) { m, l in
            m.thrown(
                .zero, l != 2 ? p : stride(from: 0, to: p.count - 1, by: 2).map { p[$0] } + [p.last!],
                l == 3 ? seg * 3 / 4 : n(l, seg, seg / 2, 7), mat, one, fine: l == 0 ? 4 : (l == 3 ? 2 : 1))
        }
    }  // 3: from three metres on
    static let
        vase = pot(
            [
                V2(0.045, 0), V2(0.050, 0.01), V2(0.085, 0.10), V2(0.095, 0.17), V2(0.070, 0.24), V2(0.038, 0.28), V2(0.040, 0.31),
                V2(0.050, 0.325), V2(0.044, 0.324), V2(0.034, 0.30)
            ], .lens),
        bowl = pot(
            [V2(0.040, 0), V2(0.042, 0.008), V2(0.080, 0.035), V2(0.105, 0.075), V2(0.102, 0.077), V2(0.075, 0.040), V2(0.001, 0.014)],
            .lens),
        plate = pot([V2(0.07, 0), V2(0.075, 0.004), V2(0.128, 0.018), V2(0.128, 0.021), V2(0.078, 0.009), V2(0.001, 0.007)], .lens, 40),
        cup = pot(
            [V2(0.022, 0), V2(0.026, 0.006), V2(0.036, 0.040), V2(0.038, 0.062), V2(0.036, 0.062), V2(0.033, 0.040), V2(0.001, 0.012)],
            .lens, 24),
        planter = pot(
            [V2(0.075, 0), V2(0.100, 0.17), V2(0.108, 0.17), V2(0.108, 0.195), V2(0.098, 0.195), V2(0.095, 0.165), V2(0.001, 0.160)], .food,
            26),
        bucket = pot(
            [
                V2(0.085, 0), V2(0.088, 0.02), V2(0.118, 0.28), V2(0.123, 0.285), V2(0.120, 0.290), V2(0.112, 0.27), V2(0.102, 0.19),
                V2(0.001, 0.188)
            ], .zinc, 28)
    /// stoneware pot with a lid: the dye is the glaze
    static let crock = pot(
        [
            V2(0.050, 0), V2(0.058, 0.006), V2(0.062, 0.10), V2(0.054, 0.115), V2(0.062, 0.118), V2(0.060, 0.128), V2(0.020, 0.134),
            V2(0.014, 0.142), V2(0.018, 0.152), V2(0.001, 0.158)
        ], .lens, 28)
    /// copper saucepan with its handle
    /// painted plates to hang on a wall: a coloured edge, sprigs on the rim, and a flower, a rooster's tail, a star or a wreath in the middle. They face +z and hang from their centre
    static let faience: [Good] = (0..<4).map { k in
        Good(fine: 1.5) { m, l in
            let white = V3(0.88, 0.86, 0.79),
                ink = [V3(0.035, 0.085, 0.30), V3(0.46, 0.13, 0.035), V3(0.06, 0.20, 0.17), V3(0.16, 0.045, 0.17)][k],
                gold = [V3(0.62, 0.40, 0.10), V3(0.10, 0.26, 0.16), V3(0.62, 0.40, 0.10), V3(0.16, 0.30, 0.10)][k], R: Float = 0.145
            func paint(_ a: Float, _ q: Float) -> V3 {
                let t = a / (2 * .pi)
                func petals(_ n: Float, _ r0: Float, _ r1: Float, _ wide: Float, _ turn: Float = 0) -> Float {
                    if q < r0 || q > r1 { return 0 }
                    let u = (q - r0) / (r1 - r0), c = abs((t * n + turn) - (t * n + turn).rounded()) / n * 6.283 * q
                    return c < wide * sin(u * .pi) ? 1 : 0
                }
                if q > 0.955 { return ink }
                if q > 0.905 && q < 0.925 { return gold }
                if q > 0.70 && q < 0.88 {
                    if petals(12, 0.71, 0.87, 0.050) > 0 { return ink * 1.1 }
                    if petals(12, 0.75, 0.83, 0.030, 0.5) > 0 { return gold }
                    return white
                }
                if q > 0.645 && q < 0.665 { return ink }
                if q < 0.07 { return gold }
                switch k {
                case 0: return petals(8, 0.09, 0.46, 0.085) > 0 ? ink : (petals(8, 0.30, 0.56, 0.030, 0.5) > 0 ? gold : white)
                case 1:
                    return petals(5, 0.08, 0.50, 0.15) > 0
                        ? ink * (q > 0.34 ? 1.5 : 1) : (petals(5, 0.16, 0.58, 0.06, 0.5) > 0 ? gold : white)
                case 2: return petals(16, 0.10, 0.54, 0.030) > 0 ? ink : (petals(8, 0.10, 0.34, 0.06, 0.5) > 0 ? gold : white)
                default: return petals(18, 0.36, 0.56, 0.040) > 0 ? gold : (petals(6, 0.08, 0.30, 0.085) > 0 ? ink : white)
                }
            }
            func z(_ q: Float) -> Float {
                q < 0.60 ? 0.004 : (q < 0.72 ? 0.004 + 0.011 * smooth(0.60, 0.72, q) : 0.015 + (q - 0.72) * 0.016)
            }
            let N = [96, 24, 10][l],
                rows: [Float] =
                    l == 0
                    ? (0...26).map { Float($0) / 26 } : (l == 1 ? [0, 0.08, 0.30, 0.52, 0.65, 0.72, 0.88, 0.955, 1] : [0, 0.6, 0.94, 1])
            var P: [[UInt32]] = []
            for q in rows {
                let s = (z(min(q + 0.02, 1)) - z(max(q - 0.02, 0))) / ((min(q + 0.02, 1) - max(q - 0.02, 0)) * R)
                P.append(
                    (0..<N).map { j in
                        let a = Float(j) / Float(N) * 2 * .pi, c = l < 2 ? paint(a, q) : (q > 0.9 ? ink : mix3(white, ink, 0.18))
                        return m.add(V3(cos(a) * R * q, sin(a) * R * q, z(q)), simd_normalize(V3(-cos(a) * s, -sin(a) * s, 1)), .zero, c)
                    })
            }
            for i in 0..<(rows.count - 1) {
                for j in 0..<N {
                    let e = (j + 1) % N
                    if i > 0 { m.tri(P[i][j], P[i + 1][j], P[i][e], .lens) }
                    m.tri(P[i][e], P[i + 1][j], P[i + 1][e], .lens)
                }
            }
            if l < 2 { m.band(.zero, R * 0.97, R, 0, 2 * .pi, 0.0185, N, .lens, ink, depth: 0.012) }
        }
    }
    static let pan = Good { m, l in
        let k = n(l, 36, 18, 8), c = V3(0.72, 0.32, 0.16)
        m.thrown(
            .zero,
            [
                V2(0.085, 0), V2(0.092, 0.006), V2(0.095, 0.095), V2(0.098, 0.097), V2(0.093, 0.099), V2(0.090, 0.09), V2(0.088, 0.008),
                V2(0.001, 0.007)
            ], k, .gold, c, fine: l == 0 ? 3 : 1)
        if l < 2 {
            m.bar(
                Craft.curve([V3(0.095, 0.085, 0), V3(0.17, 0.095, 0), V3(0.29, 0.115, 0)], l == 0 ? 8 : 3), .iron, V3(0.10, 0.09, 0.08),
                e: 3, seg: l == 0 ? 8 : 4
            ) { _ in V2(0.009, 0.004) }
        } else {
            m.beam(V3(0.09, 0.085, 0), V3(0.29, 0.115, 0), 0.014, .iron, V3(0.10, 0.09, 0.08))
        }
    }
    static let teapot = Good { m, l in
        let k = n(l, 32, 15, 7)
        m.tint = 1
        m.thrown(
            .zero,
            [
                V2(0.045, 0), V2(0.050, 0.006), V2(0.080, 0.045), V2(0.078, 0.080), V2(0.048, 0.110), V2(0.044, 0.112), V2(0.020, 0.126),
                V2(0.008, 0.130), V2(0.013, 0.142), V2(0.001, 0.150)
            ], k, .lens, one, fine: l == 0 ? 4 : 1)
        if l < 2 {
            let s = l == 0 ? 12 : 6
            m.bar(Craft.curve([V3(0.070, 0.045, 0), V3(0.110, 0.065, 0), V3(0.130, 0.110, 0)], s), .lens, one, e: 2, seg: s) {
                V2(0.013 - $0 * 0.006, 0.013 - $0 * 0.006)
            }
            m.bar(
                Craft.curve([V3(-0.055, 0.100, 0), V3(-0.115, 0.110, 0), V3(-0.120, 0.060, 0), V3(-0.070, 0.035, 0)], s + 4), .lens, one,
                e: 2, seg: s
            ) { _ in V2(0.006, 0.006) }
        } else {
            m.beam(V3(0.070, 0.045, 0), V3(0.130, 0.110, 0), 0.018, .lens, one)
            let a = V3(-0.105, 0.10, 0), b = V3(-0.11, 0.05, 0)
            m.beam(V3(-0.052, 0.10, 0), a, 0.012, .lens, one)
            m.beam(a, b, 0.012, .lens, one)
            m.beam(b, V3(-0.07, 0.035, 0), 0.012, .lens, one)
        }
    }

    // MARK: books and boxes
    /// a book lying or standing with its cover to the street; thickness along z
    static func book(_ i: Int) -> Good {
        Good { m, l in
            let w: Float = 0.145, h: Float = 0.205, t: Float = 0.022
            m.card(V3(-w / 2, 0, t / 2), V3(w, 0, 0), V3(0, h, 0), .cover, i)
            let p = V3(0.86, 0.82, 0.70)
            m.quad(V3(w / 2, 0, t / 2), V3(w / 2, 0, -t / 2), V3(w / 2, h, -t / 2), V3(w / 2, h, t / 2), .felt, p)
            m.quad(V3(-w / 2, h, t / 2), V3(w / 2, h, t / 2), V3(w / 2, h, -t / 2), V3(-w / 2, h, -t / 2), .felt, p)
            m.quad(
                V3(-w / 2, 0, -t / 2), V3(-w / 2, 0, t / 2), V3(-w / 2, h, t / 2), V3(-w / 2, h, -t / 2), .wares, one,
                uv: Print.spine.uv(i * 3))
            if l < 2 {
                m.quad(
                    V3(w / 2, 0, -t / 2), V3(-w / 2, 0, -t / 2), V3(-w / 2, h, -t / 2), V3(w / 2, h, -t / 2), .wares, one * 0.9,
                    uv: Print.cover.uv(i))
            }
        }
    }
    static let books = (0..<16).map { book($0) }
    static let carton = dyed { m, l in m.box(V3(0, 0.5, 0), one, .felt, one) }
    /// gift box with a ribbon: the dye is the paper
    static let gift = Good { m, l in
        m.tint = 1
        m.box(V3(0, 0.035, 0), V3(0.16, 0.07, 0.11), .wares, one * 1.1)
        for i in m.v.indices {
            m.v[i].u = 0.44
            m.v[i].v = 0.905
        }
        m.tint = 0
        let g = V3(0.70, 0.50, 0.20)
        m.box(V3(0.02, 0.0355, 0), V3(0.014, 0.0715, 0.1115), .gold, g)
        if l < 2 {
            m.box(V3(0, 0.0355, 0.01), V3(0.1615, 0.0715, 0.012), .gold, g)
            if l == 0 {
                for s in [Float(-1), 1] {
                    m.bar(
                        Craft.curve(
                            [
                                V3(0.02, 0.071, 0.01), V3(0.02 + s * 0.030, 0.092, 0.012), V3(0.02 + s * 0.036, 0.076, 0.006),
                                V3(0.02, 0.072, 0.01)
                            ], 9), .gold, g, seg: 5
                    ) { _ in V2(0.006, 0.0012) }
                }
            }
        }
    }

    // MARK: flowers
    /// one long leaf from its stalk to its tip, hanging over at the end. Near by it is folded a little along its middle and curves; both sides catch the light, the lower one paler
    static func leafy(_ m: Mesh, _ p: V3, _ dir: V3, _ L: Float, _ w: Float, _ c: V3, bend: Float = 0.4, near: Bool = false, steps: Int = 4)
    {
        let s = simd_normalize(simd_cross(dir, abs(dir.y) > 0.9 ? X : Y)),
            up = simd_normalize(simd_cross(s, dir)) * (simd_cross(s, dir).y < 0 ? -1 : 1), N = near ? steps : 2,
            under = mix3(c, V3(0.16, 0.22, 0.10), 0.30)
        func mid(_ t: Float) -> V3 {
            let a: V3 = p + dir * (L * t), b: V3 = up * (L * 0.10 * sin(t * .pi))
            return a + b - Y * (L * bend * 0.5 * t * t)
        }
        func wide(_ t: Float) -> Float {
            w * (near ? max(pow(sin(min(t * 0.92 + 0.06, 1) * .pi), 0.75), 0.03) : (t == 0 ? 0.2 : (t < 1 ? 1 : 0.08)))
        }
        var rows: [[UInt32]] = [[], []]
        for i in 0...N {
            let t = Float(i) / Float(N), o = mid(t), h = wide(t), T = simd_normalize(mid(min(t + 0.1, 1)) - mid(max(t - 0.1, 0))),
                n0 = simd_normalize(simd_cross(s, T)), n = simd_normalize((n0.y < 0 ? -n0 : n0) + Y * 0.35), k = c * (0.82 + 0.34 * t)
            let sh: V3 = s * h, up: V3 = n * (h * 0.28), ku: V3 = under * (0.82 + 0.34 * t)
            let P: [V3] = near ? [o - sh + up, o - n * (h * 0.10), o + sh + up] : [o - sh, o + sh]
            for (j, q) in P.enumerated() {
                let side: V3 = near ? s * ((Float(j) - 1) * -0.45) : V3(0, 0, 0), rib: Float = near && j == 1 ? 1.22 : 1,
                    nu: V3 = Y * 0.55 - n * 0.6 - side
                rows[0].append(m.add(q, simd_normalize(n + side), .zero, k * rib))
                rows[1].append(m.add(q, simd_normalize(nu), .zero, ku * rib))
            }
        }
        let K = near ? 3 : 2
        for i in 0..<N {
            for j in 0..<(K - 1) {
                let a = i * K + j, b = a + 1, d = a + K, e = d + 1
                func one(_ r: [UInt32], _ x: Int, _ y: Int, _ z: Int, _ face: V3) {
                    func V(_ i: Int) -> V3 {
                        let q = m.v[Int(r[i])]
                        return V3(q.px, q.py, q.pz)
                    }
                    simd_dot(simd_cross(V(y) - V(x), V(z) - V(x)), face) > 0
                        ? m.tri(r[x], r[y], r[z], .felt) : m.tri(r[x], r[z], r[y], .felt)
                }
                let f0 = simd_cross(s, simd_normalize(mid(Float(i + 1) / Float(N)) - mid(Float(i) / Float(N)))), f = f0.y < 0 ? -f0 : f0
                one(rows[0], a, b, e, f)
                one(rows[0], a, e, d, f)
                one(rows[1], a, b, e, -f)
                one(rows[1], a, e, d, -f)
            }
        }
    }
    /// a flower head seen from above: 0 rose, 1 daisy, 2 tulip, 3 puffy (hydrangea, peony)
    static func bloom(_ m: Mesh, _ p: V3, _ up: V3, _ k: Int, _ s: Float, _ c: V3, _ l: Int, _ spin: Float) {
        let q = simd_quatf(from: Y, to: up)
        let t = Mesh(), near = l == 0 || l == 3, N = l == 0 ? 20 : (l == 3 ? 11 : 5)
        switch k {
        case 0:
            if near {
                let rings: [(r: Float, y: Float, n: Float)] = [(1, 0, 5), (0.80, 0.14, 5), (0.58, 0.27, 4), (0.34, 0.36, 3)],
                    rows: [(h: Float, r: Float, up: Float, k: Float)] = [
                        (-0.34, 0.30, 0, 0.62), (-0.06, 0.76, 0, 0.80), (0.24, 0.97, 0.7, 0.98), (0.38, 1.10, 1, 1.10),
                        (0.31, 0.93, 1, 0.92), (0.02, 0.62, 0, 0.60)
                    ]  // ring within ring of petals that overlap a little and curl outwards at their edge
                for (i, q) in rings.prefix(l == 0 ? 4 : 3).enumerated() {
                    func edge(_ j: Int) -> (a: Float, e: Float) {
                        let a: Float = -Float(j) / Float(N) * 6.283
                        return (a, abs(sin(a * q.n / 2 + Float(i) * 1.3)))
                    }
                    let cut: [Int] = l == 0 ? Array(0..<6) : (i == 0 ? [0, 1, 3, 4, 5] : [1, 3, 4, 5]), rows = cut.map { rows[$0] }
                    let P: [[V3]] = rows.map { w in
                        (0..<N).map { j in
                            let (a, e) = edge(j), R: Float = s * q.r * w.r * (1 - w.up * 0.13 * (1 - e)),
                                y: Float = s * (q.y + w.h * (1 - w.up * 0.30 * (1 - e)))
                            return V3(cos(a) * R, y, sin(a) * R)
                        }
                    }
                    t.weave(P, .felt, wrap: true, uv: { _, _ in V2(0, 0) }) { n, j in
                        let g: Float = rows[n].k * (0.86 + 0.14 * edge(j).e)
                        return (c * g, 1)
                    }
                }
                t.thrown(
                    .zero, [V2(s * 0.22, 0), V2(s * 0.27, s * 0.34), V2(s * 0.20, s * 0.52), V2(s * 0.07, s * 0.58), V2(0.0004, s * 0.50)],
                    l == 0 ? 12 : 7, .felt, c * 0.78)
            } else {
                t.lathe(.zero, [V2(0.3 * s, -0.3 * s), V2(s, 0.2 * s), V2(0.7 * s, 0.4 * s), V2(0.001, 0.2 * s)], N, .felt, c)
            }
        case 1:
            let n = near ? 13 : 6
            for i in 0..<n {
                let a = Float(i) / Float(n) * 6.283, rise: Float = near ? 0 : 0.18, wide: Float = s * (near ? 0.22 : 0.45),
                    d: V3 = V3(cos(a), rise, sin(a)), w: V3 = V3(-sin(a), 0, cos(a)) * wide
                if !near {
                    let u: V3 = d * (s * 0.2), v: V3 = d * (s * 1.1), hw: V3 = w * 0.5
                    t.quad(u - hw, u + hw, v + w, v - w, .felt, c, n: Y)
                    continue
                }
                let r0: V3 = d * (s * 0.18) + Y * (s * 0.02), r1: V3 = d * (s * 0.85) + Y * (s * 0.20),
                    tip: V3 = d * (s * 1.14) + Y * (s * 0.14)
                func add(_ o: V3, _ e: Float, _ g: Float) -> UInt32 {
                    let n: V3 = Y - d * 0.15 + w * (e * 0.35 / wide)
                    return t.add(o + w * e, simd_normalize(n), .zero, c * g)
                }
                let id =
                    l == 3
                    ? [add(r0, 0, 0.80), add(r1, -1, 1), add(tip, 0, 1.06), add(r1, 1, 1)]
                    : [add(r0, -0.4, 0.80), add(r1, -1, 1), add(tip, -0.4, 1.06), add(tip, 0.4, 1.06), add(r1, 1, 1), add(r0, 0.4, 0.80)]
                for k in 1..<(id.count - 1) {
                    t.tri(id[0], id[k], id[k + 1], .felt)
                    t.tri(id[0], id[k + 1], id[k], .felt)
                }
            }
            t.lathe(
                V3(0, s * 0.05, 0), [V2(s * 0.30, 0), V2(s * 0.22, s * 0.16), V2(0.001, s * 0.2)], l == 0 ? 9 : 6, .felt,
                V3(0.72, 0.42, 0.05))
        case 2:
            let N = l == 0 ? 15 : (l == 3 ? 9 : 5)
            t.body(
                [
                    (-0.2 * s, s * 0.2, s * 0.2), (0.1 * s, s * 0.62, s * 0.62), (s * 0.8, s * 0.66, s * 0.66),
                    (s * 1.35, s * 0.42, s * 0.42), (s * 1.2, s * 0.30, s * 0.30)
                ], N, .felt, c
            ) { a, h in (h > 0.7 ? sin(a * 6.283 * 3) * s * 0.12 : 0, mix3(c * 0.75, c * 1.1, h)) }
        default:
            t.body(
                [
                    (-0.55 * s, s * 0.4, s * 0.4), (-0.1 * s, s, s), (0.45 * s, s * 0.86, s * 0.86), (0.85 * s, s * 0.42, s * 0.42),
                    (0.95 * s, 0.001, 0.001)
                ], l == 0 ? 12 : 9, .felt, c
            ) { a, h in
                let b = wob(a * 19 + spin, h * 13), under = l == 0 || l == 3
                return (
                    under ? -s * 0.08 : b * s * 0.10,
                    under ? mix3(c * 0.66, V3(0.16, 0.24, 0.07), h < 0.25 ? 0.6 : 0) : c * (0.85 + b * 0.35)
                )
            }
            if l == 3 {
                let F = 46
                for i in 0..<F {
                    let y = 1 - (Float(i) + 0.5) / Float(F) * 1.55, w = (1 - y * y).squareRoot(), a = Float(i) * 2.39996 + spin,
                        d = V3(cos(a) * w, y, sin(a) * w), e = simd_normalize(simd_cross(d, abs(d.y) > 0.8 ? X : Y)), f = simd_cross(d, e),
                        b = Float(i) * 1.7, lit = simd_normalize(d + Y * 0.22),
                        o = V3(d.x, d.y * 0.78 + 0.10, d.z) * (s * (0.99 + 0.045 * sin(b * 3))), cc = c * (0.94 + 0.13 * sin(b * 2.3)),
                        tone = mix3(cc, V3(0.80, 0.82, 0.60), 0.05)
                    let ring = (0..<8).map { j -> UInt32 in
                        let u = b + Float(j) * 0.7854,
                            q = (e * cos(u) + f * sin(u)) * (s * (j % 2 == 0 ? 0.255 : 0.195)) * (0.92 + 0.10 * sin(b * 5))
                        return t.add(o + q, simd_normalize(lit + q * (0.4 / s)), .zero, tone * (j % 2 == 0 ? 1.03 : 0.92))
                    }
                    for (x, y, z) in [(0, 1, 2), (2, 3, 4), (4, 5, 6), (6, 7, 0), (0, 2, 4), (0, 4, 6)] {
                        t.tri(ring[x], ring[y], ring[z], .felt)
                    }
                }
            }
            if l == 0 {
                let F = 62
                for i in 0..<F {
                    // a floret of four broad petals round a tiny eye; the whole head takes the light like one round thing
                    let y = 1 - (Float(i) + 0.5) / Float(F) * 1.55, w = (1 - y * y).squareRoot(), a = Float(i) * 2.39996 + spin,
                        d = V3(cos(a) * w, y, sin(a) * w), e = simd_normalize(simd_cross(d, abs(d.y) > 0.8 ? X : Y)), f = simd_cross(d, e),
                        b = Float(i) * 1.7, g = (e * cos(b) + f * sin(b)) * (s * 0.190), h = (f * cos(b) - e * sin(b)) * (s * 0.190),
                        tip: V3 = (e * sin(b * 5.1) + f * cos(b * 3.7)) * 0.16,
                        o = V3(d.x, d.y * 0.78 + 0.10, d.z) * (s * (0.99 + 0.060 * sin(b * 3))), cc = c * (0.95 + 0.15 * sin(b * 2.3)),
                        lit = simd_normalize(d + Y * 0.22 + tip)
                    let mid = t.add(o - d * (s * 0.030), lit, .zero, mix3(cc, V3(0.80, 0.82, 0.60), 0.45))
                    for (p, q) in [(g, h), (h, -g), (-g, -h), (-h, g)] {
                        let r = p + q,
                            i0 = t.add(
                                o + p * 0.86 + r * 0.07 - d * (s * 0.012) + d * simd_dot(p, tip), simd_normalize(lit + p * (0.9 / s)),
                                .zero, cc * 0.90),
                            i1 = t.add(
                                o + p * 0.72 + r * 0.42 + d * (s * 0.026) + d * simd_dot(p, tip), simd_normalize(lit + p * (0.3 / s)),
                                .zero, cc * 1.08),
                            i2 = t.add(
                                o + q * 0.72 + r * 0.42 + d * (s * 0.026) + d * simd_dot(q, tip), simd_normalize(lit + q * (0.3 / s)),
                                .zero, cc * 1.08),
                            i3 = t.add(
                                o + q * 0.86 + r * 0.07 - d * (s * 0.012) + d * simd_dot(q, tip), simd_normalize(lit + q * (0.9 / s)),
                                .zero, cc * 0.90)
                        for (x, y) in [(i0, i1), (i1, i2), (i2, i3)] { t.tri(mid, x, y, .felt) }
                    }
                }
            }
        }
        m.stamp(t, p, q * simd_quatf(angle: spin, axis: Y), one, one)
    }
    /// a cut bunch as it stands in a florist's bucket: stems meet at the bottom
    static func bunch(
        _ k: Int, _ cols: [V3], _ N: Int, _ s: Float, _ H: Float, _ spread: Float, _ seed: UInt64, leaf: V3 = V3(0.055, 0.12, 0.030)
    ) -> Good {
        Good(mid: true) { m, l in
            var r = RNG(seed)
            if l == 2 {
                m.lathe(.zero, [V2(0.05, 0), V2(spread * 0.9, H * 0.72), V2(spread, H)], 6, .felt, leaf)
                m.body(
                    [
                        (H * 0.86, spread, spread), (H + s, spread * 0.9, spread * 0.9), (H + s * 2.4, spread * 0.4, spread * 0.4),
                        (H + s * 2.6, 0.001, 0.001)
                    ], 7, .felt, cols[0]
                ) { a, h in (0, cols[Int(a * 6.9 + h * 3) % cols.count] * (0.8 + 0.4 * h)) }
                return
            }
            for i in 0..<N {
                let q = (Float(i) + 0.5) / Float(N), a = Float(i) * 2.4 + r.r(-0.3, 0.3), R = spread * q.squareRoot(),
                    h = H * (1.06 - 0.26 * q) + r.r(-0.02, 0.02), p = V3(cos(a) * R, h, sin(a) * R),
                    up = simd_normalize(V3(cos(a) * q * 0.9, 1, sin(a) * q * 0.9))
                bloom(m, p, up, k, s * r.r(0.82, 1.15), r.pick(cols) * r.r(0.82, 1.1), l, r.r(0, 6))
                if l == 0 || l == 3 { m.beam(p - up * s * 0.3, V3(cos(a) * R * 0.3, h * 0.35, sin(a) * R * 0.3), 0.005, .felt, leaf * 0.9) }
            }
            for _ in 0..<(l == 0 || l == 3 ? N : N / 2) {
                let a = r.r(0, 6.283), h = H * r.r(0.42, 0.92), R = spread * r.r(0.45, 0.8) * h / H
                leafy(
                    m, V3(cos(a) * R, h, sin(a) * R), simd_normalize(V3(cos(a), r.r(0.2, 1.1), sin(a))), r.r(0.07, 0.13), 0.020,
                    leaf * r.r(0.8, 1.35), near: l == 0 || l == 3, steps: l == 3 ? 2 : 4)
            }
        }
    }
    static let bunches: [Good] = [
        bunch(0, [V3(0.62, 0.02, 0.03), V3(0.52, 0.01, 0.02)], 15, 0.030, 0.40, 0.14, 1),
        bunch(0, [V3(0.90, 0.72, 0.62), V3(0.92, 0.80, 0.70)], 15, 0.032, 0.38, 0.15, 2),
        bunch(3, [V3(0.80, 0.30, 0.42), V3(0.86, 0.46, 0.54)], 10, 0.055, 0.36, 0.17, 3),
        bunch(1, [V3(0.92, 0.90, 0.84)], 24, 0.026, 0.42, 0.17, 4),
        bunch(2, [V3(0.86, 0.52, 0.04), V3(0.80, 0.20, 0.03)], 18, 0.024, 0.34, 0.14, 5),
        bunch(3, [V3(0.22, 0.27, 0.62), V3(0.34, 0.32, 0.66)], 8, 0.070, 0.34, 0.18, 6),
        bunch(1, [V3(0.88, 0.62, 0.06), V3(0.90, 0.40, 0.04)], 20, 0.030, 0.40, 0.16, 7),
        bunch(2, [V3(0.50, 0.12, 0.42), V3(0.66, 0.30, 0.60)], 18, 0.024, 0.36, 0.14, 8),
        bunch(0, [V3(0.86, 0.76, 0.36), V3(0.88, 0.60, 0.22)], 14, 0.030, 0.37, 0.14, 9),
        bunch(3, [V3(0.86, 0.85, 0.76), V3(0.70, 0.78, 0.56)], 9, 0.060, 0.35, 0.17, 10)
    ]
    /// potted greenery: 0 bushy, 1 fern-like, 2 tall palm-like
    static func plant(_ k: Int, _ seed: UInt64) -> Good {
        Good(mid: true) { m, v in
            let l = v == 3 ? 0 : v, near = l == 0, steps = v == 3 ? (k == 0 ? 2 : 3) : 4
            var r = RNG(seed)
            let c = [V3(0.085, 0.175, 0.050), V3(0.110, 0.225, 0.060), V3(0.070, 0.155, 0.055)][k],
                N = [n(l, 70, 30, 10), n(l, 60, 26, 10), n(l, 46, 22, 9)][k], S: Float = l == 0 ? 1 : (l == 1 ? 1.5 : 2.6)
            for i in 0..<N {
                let a = Float(i) * 2.39996, q = Float(i) / Float(N), cc = c * r.r(0.75, 1.35)
                switch k {
                case 0:
                    let R = 0.16 * (1 - q * 0.5) * r.r(0.5, 1), y = 0.05 + q * 0.30
                    leafy(
                        m, V3(cos(a) * R, y, sin(a) * R), simd_normalize(V3(cos(a), r.r(0, 0.9), sin(a))), 0.09 * r.r(0.8, 1.3), 0.024 * S,
                        cc, near: near, steps: steps)
                case 1:
                    leafy(
                        m, V3(0, 0.02, 0), simd_normalize(V3(cos(a), 0.5 + q * 2.2, sin(a))), 0.34 * r.r(0.7, 1.1), 0.016 * S, cc,
                        bend: 1.1 - q * 0.7, near: near, steps: steps)
                default:
                    let y = 0.12 + q * 0.75
                    leafy(
                        m, V3(0, y, 0), simd_normalize(V3(cos(a), 0.45 + q, sin(a))), 0.38 * r.r(0.7, 1.05), 0.026 * S, cc, bend: 0.8,
                        near: near, steps: steps)
                }
            }
            if k == 2 { m.beam(V3(0, 0, 0), V3(0, 0.95, 0), 0.02, .felt, V3(0.16, 0.10, 0.05)) }
        }
    }
    static let plants = [plant(0, 21), plant(1, 22), plant(2, 23), plant(0, 24)]

    // MARK: fruit and vegetables
    /// a round fruit; `stalk`: 0 none, 1 a pit with a woody stalk (apples), 2 a green star (tomatoes), 3 a small button (citrus). Near, in the crates, and from across the street
    static func fruit(_ R: Float, _ sy: Float, _ c: V3, _ c2: V3, _ mat: M = .food, dimple: Float = 0.12, stalk: Int = 0, lump: Float = 0)
        -> Good
    {
        Good { m, l in
            let N = n(l, 7, 4, 2), pit: Float = stalk == 1 ? 0.30 : dimple
            m.body(
                (0...N).map {
                    let a = Float($0) / Float(N) * .pi, s = sin(a), top = smooth(0.80, 1.0, Float($0) / Float(N))
                    return (y: R * sy * (1 - cos(a)) - top * R * pit, x: max(R * s, 0.0006), z: max(R * s, 0.0006))
                }, n(l, 13, 8, 4), mat, c
            ) { a, t in
                (
                    lump > 0 && l < 2 ? wob(a * 2, t * 2.2 + R * 90) * lump * R * sin(t * .pi) : 0,
                    mix3(c, c2, clampf(0.5 + wob(a * 5, t * 3) * 0.9, 0, 1)) * (stalk == 1 && t > 0.9 ? 0.6 : 1)
                )
            }
            if l == 0 {
                let y = R * sy * 2 - R * pit
                switch stalk {
                case 1: m.beam(V3(0, y, 0), V3(R * 0.12, y + R * 0.55, R * 0.05), R * 0.09, .felt, V3(0.12, 0.07, 0.03))
                case 2:
                    for i in 0..<5 {
                        let a = Float(i) * 1.257, d = V3(cos(a), 0, sin(a)), w = V3(-sin(a), 0, cos(a)) * R * 0.13
                        m.quad(
                            V3(0, y + R * 0.05, 0) + w, V3(0, y + R * 0.05, 0) - w, d * (R * 0.55) + V3(0, y - R * 0.10, 0) - w * 0.3,
                            d * (R * 0.55) + V3(0, y - R * 0.10, 0) + w * 0.3, .felt, V3(0.08, 0.17, 0.035), n: Y)
                    }
                    m.beam(V3(0, y, 0), V3(0, y + R * 0.3, 0), R * 0.08, .felt, V3(0.08, 0.16, 0.04))
                case 3:
                    m.lathe(
                        V3(0, y - R * 0.01, 0), [V2(R * 0.12, 0), V2(R * 0.07, R * 0.05), V2(0.0003, R * 0.05)], 6, .felt,
                        V3(0.16, 0.20, 0.05))
                default: break
                }
            }
        }
    }
    static let orange = fruit(0.038, 0.95, V3(0.86, 0.32, 0.02), V3(0.92, 0.42, 0.03), stalk: 3),
        lemon = fruit(0.030, 1.25, V3(0.88, 0.70, 0.05), V3(0.90, 0.76, 0.12)),
        apple = fruit(0.038, 0.92, V3(0.52, 0.035, 0.03), V3(0.70, 0.42, 0.06), .lens, stalk: 1),
        green1 = fruit(0.037, 0.92, V3(0.40, 0.56, 0.08), V3(0.52, 0.62, 0.14), .lens, stalk: 1),
        tomato = fruit(0.036, 0.82, V3(0.66, 0.045, 0.015), V3(0.74, 0.10, 0.02), .lens, stalk: 2),
        peach = fruit(0.036, 0.95, V3(0.85, 0.42, 0.14), V3(0.70, 0.14, 0.09)),
        plum = fruit(0.022, 1.15, V3(0.10, 0.03, 0.14), V3(0.18, 0.06, 0.18)),
        potato = fruit(0.034, 0.8, V3(0.46, 0.32, 0.16), V3(0.56, 0.42, 0.22), dimple: 0, lump: 0.26),
        cherry = fruit(0.013, 0.95, V3(0.34, 0.01, 0.02), V3(0.48, 0.02, 0.03), .lens),
        melon = fruit(0.075, 0.92, V3(0.56, 0.54, 0.32), V3(0.66, 0.60, 0.36))
    /// one leaf that grows from the origin along +y and leans over towards +z: a pale rib, a ruffled edge. `fold` makes a gutter of it
    private static func leaf(
        _ m: Mesh, _ at: V3, _ yaw: Float, lean: Float, curl: Float, _ L: Float, _ W: Float, fold: Float, ruffle: Float, _ N: Int, _ K: Int,
        _ rib: V3, _ edge: V3, _ seed: Float, tip: Float = 0.55
    ) {
        let q = simd_quatf(angle: yaw, axis: V3(0, 1, 0))
        var y: Float = 0, z: Float = 0, P: [[V3]] = []
        for i in 0...N {
            let t = Float(i) / Float(N), a = lean + curl * t,
                wide = W * (0.34 + 0.66 * sin(min(t / 0.62, 1) * .pi / 2)) * (t > 0.62 ? (1 - (1 - tip) * pow((t - 0.62) / 0.38, 2)) : 1)
            var row: [V3] = []
            for j in 0...K {
                let s = Float(j) / Float(K) * 2 - 1,
                    wave = ruffle * t * s * s * (sin(s * 6 + t * 5 + seed) + 0.5 * sin(s * 13 - t * 9 + seed * 2)),
                    up = fold * abs(s) * wide + wave
                row.append(at + q.act(V3(s * wide, y + up * sin(a), z - up * cos(a))))
            }
            P.append(row)
            y += cos(a) * L / Float(N)
            z += sin(a) * L / Float(N)
        }
        func col(_ i: Int, _ j: Int, _ b: Float) -> (V3, Float) {
            let t = Float(i) / Float(N), s = abs(Float(j) / Float(K) * 2 - 1)
            return (mix3(rib, edge, clampf(s * 0.75 + t * 0.55, 0, 1)) * b, 0.45 + 0.55 * t)
        }
        m.weave(P, .felt, wrap: false, uv: { V2(Float($1) * 0.03, Float($0) * 0.03) }) { col($0, $1, 1) }
        m.weave(P.map { Array($0.reversed()) }, .felt, wrap: false, uv: { V2(Float($1) * 0.03, Float($0) * 0.03) }) { col($0, $1, 0.85) }
    }
    static let lettuce = Good { m, l in
        let edge = V3(0.24, 0.42, 0.07), pale = V3(0.62, 0.70, 0.34)
        m.body(
            [(0, 0.02, 0.02), (0.03, 0.060, 0.060), (0.075, 0.070, 0.070), (0.115, 0.045, 0.045), (0.125, 0.001, 0.001)], n(l, 18, 9, 6),
            .felt, pale
        ) { a, t in
            let w = wob(a * 23, t * 19)
            return (w * 0.010 * t, mix3(edge, pale, clampf(0.5 + w, 0, 1)))
        }
        let rings: [(Int, Float, Float, Float)] = [(8, 1.05, -0.75, 0.145), (7, 0.72, -0.95, 0.140), (5, 0.38, -1.05, 0.130)]
        for (k, r) in rings.enumerated() where l < 2 || k < 2 {
            let c = l == 0 ? r.0 : (l == 1 ? r.0 - 2 : 4)
            for i in 0..<c {
                let a = (Float(i) + Float(k) * 0.4) / Float(c) * 2 * .pi
                leaf(
                    m, V3(sin(a), 0, cos(a)) * (0.020 + 0.012 * Float(i % 2)) + V3(0, 0.008 + Float(k) * 0.006, 0), a,
                    lean: r.1 + 0.16 * Float(i % 2), curl: r.2, r.3, l == 2 ? 0.080 : 0.050, fold: 0.22, ruffle: 0.010, n(l, 9, 4, 2),
                    n(l, 12, 5, 2), pale, edge * (0.8 + 0.25 * Float(k)), Float(i * 3 + k), tip: 0.7)
            }
        }
    }
    /// four leeks side by side: hairy roots, a white shaft that turns green, stiff folded leaves in a fan
    static let leek = Good { m, l in
        let k = n(l, 14, 8, 4), white = V3(0.88, 0.89, 0.78), pale = V3(0.52, 0.66, 0.30), dark = V3(0.045, 0.135, 0.065)
        for i in 0..<4 {
            let x = Float(i) * 0.047 - 0.07, o = Float((i * 7) % 4) * 0.012, R: Float = 0.0165 + Float(i % 3) * 0.0015
            m.body(
                [
                    (0, 0.004, 0.004), (0.004, R * 0.95, R * 0.95), (0.02, R * 1.05, R * 1.05), (0.06, R, R), (0.15, R, R),
                    (0.20, R * 1.15, R * 0.95), (0.23, R * 1.3, R * 0.7)
                ], k, .felt, white, at: V3(x, o, 0)
            ) { a, t in (0, mix3(white, pale, clampf((t - 0.62) * 3 + 0.12 * sin(a * 9), 0, 1))) }
            if l == 0 {
                for j in 0..<9 {
                    let a = Float(j) * 2.4, r: Float = 0.004 + Float(j % 3) * 0.004
                    m.bar(
                        [
                            V3(x + cos(a) * r, o + 0.003, sin(a) * r), V3(x + cos(a) * r * 1.8, o - 0.010, sin(a) * r * 1.8),
                            V3(x + cos(a + 0.5) * r * 2.4, o - 0.020, sin(a + 0.5) * r * 2)
                        ], .felt, V3(0.66, 0.60, 0.44), e: 2, seg: 3
                    ) { V2(0.0011 * (1.2 - $0), 0.0011 * (1.2 - $0)) }
                }
            }
            for j in 0..<n(l, 5, 4, 2) {
                let s = Float(j) - Float(n(l, 5, 4, 2) - 1) / 2,
                    q = simd_quatf(angle: -s * (l == 2 ? 0.45 : 0.20) - (x * 1.6), axis: V3(0, 0, 1)), t = Mesh()
                leaf(
                    t, .zero, 0, lean: 0.05 + 0.05 * Float(j % 2), curl: 0.35 - 0.3 * Float(j % 3), 0.21 - abs(s) * 0.012, 0.017,
                    fold: 0.55, ruffle: 0.002, n(l, 5, 3, 1), n(l, 4, 2, 2), pale * 0.75, dark, Float(j), tip: 0.25)
                m.stamp(t, V3(x, o + 0.175 + abs(s) * 0.004, Float(j % 3) * 0.004 - 0.004), q, V3(1, 1, 1), V3(1, 1, 1))
            }
        }
    }
    static let aubergine = Good { m, l in
        m.body(
            [
                (0, 0.004, 0.004), (0.01, 0.028, 0.028), (0.06, 0.040, 0.040), (0.13, 0.028, 0.028), (0.17, 0.018, 0.018),
                (0.175, 0.001, 0.001)
            ], n(l, 12, 7, 4), .lens, V3(0.045, 0.012, 0.055))
        m.lathe(V3(0, 0.155, 0), [V2(0.024, 0), V2(0.012, 0.022), V2(0.004, 0.045)], 6, .felt, V3(0.10, 0.18, 0.05))
    }
    /// a hand of bananas: they grow side by side out of one crown and curve up towards dark tips
    static let banana = Good { m, l in
        let N = n(l, 6, 5, 3), S = n(l, 10, 4, 2), col = V3(0.86, 0.62, 0.06), up = V3(0.60, 0.60, 0.10), tip = V3(0.10, 0.06, 0.025)
        for i in 0..<N {
            let t = N == 1 ? 0 : Float(i) / Float(N - 1) - 0.5, x0 = t * 0.045, x1 = t * 0.150, sag = 0.006 * cos(Float(i) * 2.1),
                path = Craft.curve(
                    [
                        V3(x0, 0.052, -0.070), V3(mix(x0, x1, 0.35), 0.030 + sag, -0.030), V3(mix(x0, x1, 0.8), 0.022 + sag, 0.030),
                        V3(x1, 0.050 + sag, 0.088)
                    ], S), P = path.count
            m.weave(
                (0..<P).map { j in
                    let q = Float(j) / Float(P - 1), T = simd_normalize(path[min(j + 1, P - 1)] - path[max(j - 1, 0)]),
                        U = simd_normalize(simd_cross(T, V3(1, 0, 0))), sd = simd_cross(U, T),
                        w: Float = 0.0165 * (q < 0.16 ? 0.34 + 0.66 * smooth(0, 0.16, q) : 1) * (1 - 0.74 * smooth(0.84, 1.0, q)),
                        k = n(l, 10, 6, 4)
                    return (0..<k).map {
                        let a = Float($0) / Float(k) * 2 * .pi, e: Float = 1 + (l == 0 ? 0.055 * cos(a * 5) : 0)
                        return path[j] + (sd * cos(a) + U * sin(a)) * (w * e)
                    }
                }, .food, wrap: true, uv: { V2(Float($1) * 0.01, Float($0) * 0.016) }
            ) { j, _ in
                let q = Float(j) / Float(P - 1)
                return (mix3(mix3(up, col * (0.94 + 0.10 * sin(Float(i) * 3)), smooth(0.05, 0.28, q)), tip, smooth(0.93, 0.99, q)), 1)
            }
        }
        if l < 2 {
            m.body(
                [(0.040, 0.020, 0.008), (0.052, 0.030, 0.012), (0.062, 0.024, 0.010), (0.064, 0.001, 0.001)], 8, .food,
                V3(0.34, 0.27, 0.09), at: V3(0, 0, -0.074))
        }
    }
    /// slatted fruit crate, 0.50 x 0.34 m
    static let crate = Good { m, l in
        let c = V3(0.52, 0.38, 0.22), W: Float = 0.25, D: Float = 0.17
        if l == 2 {
            m.slab(-W, W, 0, 0.147, -D, D, 1, .boards, c * 2, 21)
            m.slab(-W, W, 0, 0.013, -D, D, 1, .boards, c, 10)
            return
        }
        for s in [Float(-1), 1] {
            for y in [Float(0.028), 0.075, 0.118] {
                m.box(V3(0, y, s * D), V3(W * 2, 0.034, 0.008), .boards, c * 2.2)
                m.box(V3(s * W, y, 0), V3(0.008, 0.034, D * 2), .boards, c * 2.0)
            }
            for z in [Float(-1), 1] { m.box(V3(s * (W - 0.012), 0.072, z * (D - 0.012)), V3(0.022, 0.150, 0.022), .boards, c * 1.8) }
        }
        m.box(V3(0, 0.008, 0), V3(W * 2, 0.010, D * 2), .boards, c)
    }

    // MARK: clothes
    static func garment(_ kind: Int) -> Good {
        // on a hanger, seen edge-on in a rail or flat in a window; hangs from y = 0 downwards. 0 shirt, 1 dress, 2 coat, 3 trousers
        dyed { m, l in
            let R = n(l, 12, 6, 2), S = n(l, 22, 10, 6), L: Float = [0.72, 1.08, 1.02, 1.0][kind],
                sh: Float = [0.21, 0.19, 0.225, 0.17][kind]
            var P: [[V3]] = [], K: [[V3]] = []
            for i in 0...R {
                let t = Float(i) / Float(R), drop: Float = -0.045 - t * L
                let hw: Float, dp: Float
                switch kind {
                case 1:
                    hw = t < 0.36 ? mix(sh, 0.155, smooth(0.02, 0.36, t)) : mix(0.155, 0.30, (t - 0.36) / 0.64)
                    dp = 0.045 + 0.05 * t
                case 3:
                    hw = mix(0.17, 0.12, t)
                    dp = 0.03
                case 2:
                    hw = mix(sh, 0.25, t)
                    dp = 0.065
                default:
                    hw = mix(sh, 0.225, t)
                    dp = 0.045
                }
                P.append(
                    (0..<S).map { j in
                        let a = -Float(j) / Float(S) * 2 * .pi, x = cos(a), z = sin(a), top = max(0, 1 - t * 9),
                            slope = -abs(x) * 0.065 * max(0, 1 - t * 3), f = sin(x * 15 + Float(kind) * 2 + t * 2) * (0.004 + 0.018 * t)
                        return V3(
                            (x < 0 ? -1 : 1) * pow(abs(x), 0.8) * hw * (1 - top * 0.25), drop + slope,
                            (z < 0 ? -1 : 1) * pow(abs(z), 0.7) * dp * (1 - top * 0.5) + f)
                    })
                K.append((0..<S).map { j in one * (0.86 + 0.14 * sin(Float(j) * 2.1 + t * 3)) })
            }
            m.weave(P, .cloth, wrap: true, uv: { V2(Float($1) / Float(S) * 1.1, Float($0) / Float(R) * L) }) { (K[$0][$1], 1) }
            for i in m.idx[M.cloth.rawValue].indices where i % 3 == 0 { m.idx[M.cloth.rawValue].swapAt(i + 1, i + 2) }
            for i in m.v.indices {
                m.v[i].nx *= -1
                m.v[i].ny *= -1
                m.v[i].nz *= -1
            }
            if kind == 0 || kind == 2 {
                for s in [Float(-1), 1] {
                    m.bar(
                        Craft.curve(
                            [V3(s * (sh - 0.015), -0.09, 0), V3(s * (sh + 0.035), -0.30, 0.01), V3(s * (sh + 0.03), -0.62, 0.02)],
                            n(l, 8, 4, 2)), .cloth, one * 0.94, e: 2, seg: n(l, 9, 6, 4)
                    ) { V2(0.056 - 0.018 * $0, 0.034 - 0.010 * $0) }
                }
            }
            m.tint = 0
            if l < 2 {
                m.bar(
                    Craft.curve(
                        [V3(-sh + 0.02, -0.075, 0), V3(-0.08, -0.030, 0), V3(0, -0.015, 0), V3(0.08, -0.030, 0), V3(sh - 0.02, -0.075, 0)],
                        n(l, 8, 4, 2)), .wood, V3(0.34, 0.18, 0.07), seg: 5
                ) { _ in V2(0.006, 0.010) }
                m.bar(
                    Craft.curve(
                        [V3(0, -0.02, 0), V3(0, 0.025, 0), V3(0.02, 0.045, 0), V3(0.012, 0.060, 0), V3(-0.012, 0.052, 0)], n(l, 8, 4, 2)),
                    .chrome, V3(0.7, 0.7, 0.7), seg: 5
                ) { _ in V2(0.002, 0.002) }
            }
        }
    }
    static let clothes = (0..<4).map { garment($0) }
    /// dressmaker's figure on a stand: 0 dress, 1 jacket over a skirt, 2 man's jacket; the dye is the cloth
    static func form(_ k: Int) -> Good {
        Good { m, l in
            let S = n(l, 30, 14, 7), linen = V3(0.62, 0.53, 0.40), man = k == 2
            let T: [(y: Float, x: Float, z: Float)] =
                man
                ? [
                    (0.92, 0.155, 0.110), (1.02, 0.150, 0.108), (1.12, 0.155, 0.112), (1.26, 0.178, 0.122), (1.36, 0.200, 0.115),
                    (1.43, 0.190, 0.090), (1.475, 0.110, 0.070), (1.50, 0.062, 0.062), (1.57, 0.058, 0.060)
                ]
                : [
                    (0.90, 0.165, 0.120), (1.00, 0.140, 0.105), (1.06, 0.120, 0.092), (1.14, 0.132, 0.100), (1.24, 0.156, 0.128),
                    (1.32, 0.160, 0.108), (1.39, 0.168, 0.080), (1.435, 0.100, 0.062), (1.46, 0.052, 0.052), (1.54, 0.048, 0.050)
                ]
            m.body(T, S, .canvas, linen, sq: 2.2)
            m.lathe(
                V3(0, T.last!.y, 0), [V2(0.05, 0), V2(0.052, 0.012), V2(0.03, 0.026), V2(0.012, 0.045), V2(0.001, 0.05)], n(l, 14, 7, 5),
                .wood, V3(0.16, 0.07, 0.03))
            m.lathe(
                .zero, [V2(0.15, 0), V2(0.15, 0.012), V2(0.03, 0.035), V2(0.016, 0.06), V2(0.016, 0.92)], n(l, 14, 7, 5), .iron,
                V3(0.05, 0.045, 0.04))
            m.tint = 1
            let bust = T.filter { $0.y > 0.98 && $0.y < (man ? 1.46 : 1.41) }.map { (y: $0.y, x: $0.x + 0.012, z: $0.z + 0.012) }
            let hem: Float = man ? 0.74 : (k == 0 ? 0.42 : 0.50), top = bust[0],
                skirt: [(y: Float, x: Float, z: Float)] = (0..<8).map {
                    let t = Float($0) / 8
                    return (
                        y: mix(hem, top.y, t), x: mix(man ? 0.19 : 0.31, top.x, pow(t, 0.7)), z: mix(man ? 0.145 : 0.27, top.z, pow(t, 0.7))
                    )
                }
            m.body(skirt + bust, S * (l == 0 ? 2 : 1), .cloth, one, sq: 2.2) { a, t in
                let y = mix(hem, bust.last!.y, t), f = clampf((top.y - y) / (top.y - hem), 0, 1)
                let w = man ? (abs(a - 0.75) < 0.02 ? -0.006 : 0) : sin(a * 6.283 * 9 + sin(a * 12) * 1.2) * 0.020 * f
                return (w, one * (1 + w * 7))
            }
            if k > 0 {
                for s in [Float(-1), 1] {
                    m.bar(
                        Craft.curve(
                            [V3(s * 0.165, 1.385, -0.005), V3(s * 0.222, 1.22, 0.0), V3(s * 0.232, 1.02, 0.03), V3(s * 0.225, 0.84, 0.05)],
                            n(l, 10, 5, 2)), .cloth, one * 0.96, e: 2, seg: n(l, 12, 7, 4)
                    ) { V2(0.058 - 0.022 * $0, 0.055 - 0.020 * $0) }
                }
                if l < 2 {
                    m.tint = 0
                    for s in [Float(-1), 1] {
                        let a = V3(s * 0.010, 1.09, 0.156), b = V3(s * 0.088, 1.30, 0.158), c = V3(s * 0.072, 1.40, 0.116),
                            d = V3(s * 0.018, 1.33, 0.150)
                        m.tint = 1
                        s > 0 ? m.quad(a, b, c, d, .cloth, V3(0.80, 0.80, 0.80)) : m.quad(b, a, d, c, .cloth, V3(0.80, 0.80, 0.80))
                        m.tint = 0
                    }
                    m.triangle(V3(-0.030, 1.36, 0.128), V3(0.0, 1.16, 0.152), V3(0.030, 1.36, 0.128), .cloth, V3(0.80, 0.78, 0.73))
                    for y in [Float(1.02), 1.09] {
                        m.lathe(V3(0.02, y, 0.128), [V2(0.009, 0), V2(0.001, 0.004)], 6, .gold, V3(0.6, 0.45, 0.2))
                    }
                }
            }
        }
    }
    static let forms = (0..<3).map { form($0) }
    static let jumper = dyed { m, l in
        m.body(
            [(0, 0.150, 0.115), (0.008, 0.160, 0.125), (0.030, 0.160, 0.125), (0.040, 0.148, 0.112), (0.042, 0.001, 0.001)],
            n(l, 20, 10, 5), .knit, one, sq: 5)
    }
    static let hat = dyed { m, l in
        m.lathe(
            .zero,
            [
                V2(0.155, 0.012), V2(0.150, 0.004), V2(0.095, 0.006), V2(0.090, 0.012), V2(0.088, 0.085), V2(0.075, 0.110),
                V2(0.030, 0.108), V2(0.001, 0.100)
            ], n(l, 26, 12, 7), .felt, one)
        m.tint = 0
        if l < 2 { m.lathe(.zero, [V2(0.0925, 0.012), V2(0.0915, 0.040)], n(l, 26, 12, 7), .cloth, V3(0.03, 0.03, 0.035)) }
    }
    static let handbag = dyed { m, l in
        m.body(
            [
                (0, 0.13, 0.045), (0.01, 0.145, 0.052), (0.10, 0.135, 0.044), (0.19, 0.115, 0.026), (0.20, 0.110, 0.020),
                (0.200, 0.001, 0.001)
            ], n(l, 22, 10, 6), .leather, one, sq: 5)
        if l < 2 {
            for z in [Float(-0.014), 0.014] {
                m.bar(
                    Craft.curve([V3(-0.07, 0.19, z), V3(-0.05, 0.30, z), V3(0.05, 0.30, z), V3(0.07, 0.19, z)], n(l, 12, 6, 2)), .leather,
                    one * 0.8, seg: 6
                ) { _ in V2(0.005, 0.005) }
            }
            m.tint = 0
            m.box(V3(0, 0.165, 0.036), V3(0.03, 0.02, 0.006), .gold, V3(0.75, 0.58, 0.30))
        } else {
            for s in [Float(-1), 1] { m.beam(V3(s * 0.07, 0.19, 0), V3(0, 0.31, 0), 0.012, .leather, one * 0.8) }
        }
    }
    static let shoe = dyed { m, l in
        let N = n(l, 10, 5, 3)
        m.body(
            (0...N).map {
                let t = Float($0) / Float(N)
                return (y: t * 0.085, x: mix(0.034, 0.026, t), z: t < 0.45 ? 0.125 - t * 0.06 : mix(0.098, 0.040, smooth(0.45, 0.8, t)))
            }, n(l, 16, 8, 5), .leather, one, sq: 2.6
        ) { a, t in (0, one * (t < 0.12 ? 0.25 : 1)) }
    }

    // MARK: furniture
    static let bentwood = Good { m, l in
        let c = V3(0.10, 0.045, 0.018), s = n(l, 9, 5, 3), k = n(l, 8, 5, 4)
        m.lathe(V3(0, 0.44, 0), [V2(0.19, 0), V2(0.20, 0.012), V2(0.195, 0.028), V2(0.001, 0.024)], n(l, 22, 10, 6), .wood, c * 1.5)
        for (x, z, b) in [(Float(-0.15), Float(0.14), false), (0.15, 0.14, false), (-0.14, -0.15, true), (0.14, -0.15, true)] {
            m.bar(
                b
                    ? Craft.curve(
                        [
                            V3(x * 1.25, 0, z * 1.3), V3(x, 0.44, z), V3(x * 1.05, 0.72, z * 1.22), V3(x * 0.6, 0.90, z * 1.42),
                            V3(0, 0.935, z * 1.45)
                        ], s) : Craft.curve([V3(x * 1.2, 0, z * 1.25), V3(x, 0.44, z)], 2), .wood, c, e: 2, seg: k
            ) { _ in V2(0.013, 0.013) }
        }
        if l < 2 {
            m.bar(
                Craft.curve(
                    [V3(-0.09, 0.47, -0.16), V3(-0.08, 0.70, -0.19), V3(0, 0.82, -0.205), V3(0.08, 0.70, -0.19), V3(0.09, 0.47, -0.16)],
                    s + 3), .wood, c, e: 2, seg: k
            ) { _ in V2(0.010, 0.010) }
            m.lathe(V3(0, 0.24, 0), [V2(0.165, 0), V2(0.175, 0.008), V2(0.165, 0.016)], n(l, 18, 9, 6), .wood, c)
        }
    }
    static let bistroTable = Good { m, l in
        let k = n(l, 28, 12, 7)
        m.lathe(V3(0, 0.72, 0), [V2(0.29, 0), V2(0.305, 0.008), V2(0.30, 0.024), V2(0.001, 0.025)], k, .lens, V3(0.78, 0.76, 0.72))
        m.lathe(V3(0, 0.722, 0), [V2(0.303, 0), V2(0.309, 0.010), V2(0.303, 0.021)], k, .gold, V3(0.7, 0.5, 0.25))
        m.lathe(
            .zero, [V2(0.20, 0), V2(0.19, 0.03), V2(0.05, 0.07), V2(0.025, 0.12), V2(0.028, 0.40), V2(0.022, 0.62), V2(0.08, 0.71)],
            n(l, 14, 8, 5), .iron, V3(0.035, 0.035, 0.035))
    }
    static let stool = Good { m, l in
        m.lathe(
            V3(0, 0.74, 0), [V2(0.165, 0), V2(0.175, 0.02), V2(0.165, 0.06), V2(0.001, 0.07)], n(l, 18, 9, 6), .leather,
            V3(0.24, 0.03, 0.025))
        m.cyl(.zero, 0.022, 0.75, n(l, 10, 6, 4), .chrome, V3(0.7, 0.7, 0.7))
        m.lathe(.zero, [V2(0.19, 0), V2(0.17, 0.02), V2(0.03, 0.05)], n(l, 18, 9, 6), .chrome, V3(0.7, 0.7, 0.7))
    }
    /// upholstered chair with carved legs: the dye is the cloth
    static let fauteuil = Good { m, l in
        let g = V3(0.56, 0.40, 0.18), k = n(l, 8, 5, 4), s = n(l, 9, 5, 3)
        for (x, z) in [(Float(-0.27), Float(0.25)), (0.27, 0.25), (-0.23, -0.25), (0.23, -0.25)] {
            m.lathe(
                V3(x, 0, z), [V2(0.012, 0), V2(0.020, 0.03), V2(0.016, 0.06), V2(0.028, 0.26), V2(0.034, 0.30), V2(0.034, 0.38)], k, .wood,
                g)
        }
        m.box(V3(0, 0.36, 0), V3(0.60, 0.06, 0.56), .wood, g)
        m.tint = 1
        m.body(
            [(0.39, 0.27, 0.25), (0.42, 0.285, 0.265), (0.47, 0.27, 0.25), (0.50, 0.18, 0.17), (0.505, 0.001, 0.001)], n(l, 22, 10, 6),
            .cloth, one, sq: 5)
        m.tint = 0
        for s2 in [Float(-1), 1] {
            m.bar(
                Craft.curve(
                    [
                        V3(s2 * 0.27, 0.38, 0.22), V3(s2 * 0.29, 0.54, 0.16), V3(s2 * 0.29, 0.66, 0.12), V3(s2 * 0.27, 0.66, -0.10),
                        V3(s2 * 0.25, 0.64, -0.26)
                    ], s), .wood, g, seg: k
            ) { _ in V2(0.018, 0.016) }
        }
        let B = Mesh()
        B.tint = 1
        B.body(
            [(-0.03, 0.21, 0.26), (0.0, 0.225, 0.275), (0.045, 0.21, 0.26), (0.055, 0.001, 0.001)], n(l, 24, 10, 6), .cloth, one, sq: 2.6)
        B.tint = 0
        B.lathe(V3(0, -0.03, 0), [V2(0.24, 0), V2(0.275, 0.012), V2(0.26, 0.035), V2(0.22, 0.035)], n(l, 24, 10, 6), .wood, g)
        let bt = m.v.count
        m.append(B, simd_float4x4(translationQuat: V3(0, 0.78, -0.27), simd_quatf(angle: .pi / 2 - 0.16, axis: X)))
        _ = bt
    }
    /// table lamp: the dye is the shade
    static let lampe = Good { m, l in
        let k = n(l, 22, 10, 6)
        m.lathe(
            .zero,
            [
                V2(0.06, 0), V2(0.055, 0.015), V2(0.025, 0.03), V2(0.055, 0.10), V2(0.060, 0.15), V2(0.030, 0.24), V2(0.010, 0.28),
                V2(0.010, 0.33)
            ], k, .lens, V3(0.12, 0.20, 0.26))
        m.lathe(V3(0, 0.30, 0), [V2(0.16, 0), V2(0.095, 0.20)], k, .signal, V3(0.85, 0.52, 0.26))
        m.lathe(V3(0, 0.30, 0), [V2(0.093, 0.20), V2(0.158, 0)], k, .signal, V3(1.2, 0.85, 0.5))
    }
    /// a gilt mirror that leans on its foot
    static let mirror = Good { m, l in
        let W: Float = 0.30, H: Float = 0.72, c = V3(0.72, 0.52, 0.22)
        m.quad(V3(-W, 0.06, 0.01), V3(W, 0.06, 0.01), V3(W, 0.06 + H, -0.06), V3(-W, 0.06 + H, -0.06), .chrome, V3(0.75, 0.74, 0.71))
        for (a, b, y0, y1, z) in [
            (-W - 0.06, W + 0.06, Float(0), Float(0.07), Float(0.012)), (-W - 0.06, W + 0.06, 0.05 + H, 0.12 + H, -0.062),
            (-W - 0.06, -W + 0.005, 0.03, 0.09 + H, -0.03), (W - 0.005, W + 0.06, 0.03, 0.09 + H, -0.03)
        ] { m.bx(a, b, y0, y1, z - 0.03, z + 0.035, .gold, c) }
        if l == 0 {
            m.lathe(V3(0, 0.12 + H, -0.06), [V2(0.07, 0), V2(0.055, 0.04), V2(0.02, 0.07), V2(0.0005, 0.10)], 16, .gold, c)
        } else {
            m.lathe(V3(0, 0.12 + H, -0.06), [V2(0.07, 0), V2(0.0005, 0.10)], 6, .gold, c)
        }
    }
}
extension simd_float4x4 {
    init(translationQuat t: V3, _ q: simd_quatf) {
        self.init(q)
        columns.3 = V4(t, 1)
    }
}
extension Goods {
    /// for counting which goods weigh most
    static let named: [(String, Good)] = {
        var a: [(String, Good)] = [
            ("baguette", baguette), ("ficelle", ficelle), ("batard", batard), ("country", country), ("roll", roll), ("boule", boule),
            ("croissant", croissant), ("choco", choco), ("tart", tart), ("eclair", eclair), ("macaron", macaron), ("cake", cakes[0]),
            ("cake1", cakes[1]), ("cake2", cakes[2]), ("cake3", cakes[3]), ("mountain", mountain), ("mountainCut", mountainCut),
            ("tomme", tomme), ("tommeCut", tommeCut), ("bloomy", bloomy), ("wheelSoft", wheelSoft), ("washed", washed), ("blue", blue),
            ("red", red), ("log", log), ("fresh", fresh), ("jar", jar), ("vase", vase), ("bowl", bowl), ("plate", plate), ("cup", cup),
            ("pan", pan), ("teapot", teapot), ("gift", gift), ("orange", orange), ("lemon", lemon), ("apple", apple), ("tomato", tomato),
            ("cherry", cherry), ("plum", plum), ("lettuce", lettuce), ("banana", banana), ("jumper", jumper), ("handbag", handbag),
            ("shoe", shoe), ("crate", crate), ("hat", hat), ("bentwood", bentwood)
        ]
        let sets: [(String, [Good])] = [
            ("bottle", bottles), ("bunch", bunches), ("plant", plants), ("clothes", clothes), ("form", forms), ("book", books)
        ]
        for (n, gs) in sets { for (i, g) in gs.enumerated() { a.append((n + String(i), g)) } }
        return a
    }()
}

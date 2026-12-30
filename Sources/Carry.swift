import Foundation
import simd

/// What people hold: cup, tray, umbrella, shopping, crate, cigarette. Everything hangs level from the hand; y = 0 is where the hand closes.
enum Thing: Int, CaseIterable {
    case cup, tray, brolly, brollyRed, brollyGreen, brollyClear, bag, bagWhite, crate, cigarette, leaf, dark, pot, helmet, cycleHelmet,
        tail, post, bay, wing, stick, mobile
    var hold: Hold {
        switch self {
        case .brolly, .brollyRed, .brollyGreen, .brollyClear, .stick: return .umbrella
        case .tray: return .tray
        case .cup: return .drink
        case .crate: return .parcel
        case .mobile: return .phone
        default: return .free
        }
    }
    private static var made: [Int: [Geo]] = [:]
    /// the shell of a helmet, seen from the bone of the head: its middle and its half sizes, and how far down it reaches on each side as an angle from the top
    static func shell(_ jet: Bool) -> (V3, V3) {
        (V3(0, jet ? 0.115 : 0.135, 0.022), jet ? V3(0.142, 0.152, 0.166) : V3(0.128, 0.118, 0.158))
    }
    static func rim(_ jet: Bool, _ a: Float) -> Float {
        let z: Float = sin(a)
        if !jet { return mix(1.72, 1.36, smooth(-0.4, 0.8, z)) }
        let q: Float = mix(2.05, 2.25, smooth(-1, -0.2, z))
        return mix(q, 1.02, smooth(0.35, 0.80, z))
    }
    /// how far this place on or beside the head stands out through the shell, in metres; nought under the rim, where hair may hang out
    static func through(_ jet: Bool, _ p: V3) -> Float {
        let (c, r) = shell(jet), d = p - c, v = d / r, l = simd_length(v)
        return l > 1 && acos(clampf(v.y / l, -1, 1)) < rim(jet, atan2(v.z, v.x)) ? simd_length(d) * (1 - 1 / l) : 0
    }
    private static let reach: [Thing: Float] = [
        .cup: 9, .tray: 12, .brolly: 14, .brollyRed: 14, .brollyGreen: 14, .brollyClear: 14, .bag: 16, .bagWhite: 16, .crate: 14,
        .helmet: 16, .cycleHelmet: 16
    ]
    /// models are made once, on the main thread, the first time somebody needs one
    static func node(_ t: Thing) -> Node {
        let g =
            made[t.rawValue]
            ?? {
                let a = (0..<(reach[t] == nil ? 1 : 2)).map { l in
                    let m = Mesh()
                    t.build(m, l)
                    let g = m.geo()!
                    g.group()
                    return g
                }
                made[t.rawValue] = a
                return a
            }()
        let n = Node(geometry: g[0])
        if g.count > 1 { n.lods = [(reach[t]!, g[1])] }
        if t != .crate && t.canopy == nil { n.castsShadow = false }
        return n
    }
    static func prepare() { for t in allCases { _ = node(t) } }
    var canopy: V3? {
        switch self {
        case .brolly: return V3(0.018, 0.019, 0.023)
        case .brollyRed: return V3(0.20, 0.018, 0.022)
        case .brollyGreen: return V3(0.020, 0.062, 0.050)
        case .brollyClear: return V3(0.17, 0.19, 0.24)
        default: return nil
        }
    }
    static let china = V3(0.82, 0.81, 0.78)
    private static func cup(_ m: Mesh, _ p: V3, _ n: Int, coffee: Bool = true) {
        m.lathe(
            p, [V2(0.020, 0), V2(0.033, 0.028), V2(0.038, 0.058), V2(0.0355, 0.058), V2(0.030, 0.030), V2(0.001, 0.010)], n, .lens, china)
        if coffee { m.lathe(p + V3(0, 0.046, 0), [V2(0.0345, 0), V2(0.001, 0.0005)], n, .lens, V3(0.035, 0.014, 0.006)) }
        if n > 8 { m.ring(p + V3(0.046, 0.032, 0), 0.014, 0.0038, .lens, china, seg: 10) }
    }
    func build(_ m: Mesh, _ l: Int) {
        let f = l == 0
        m.tint = 0
        if let c = canopy {
            let N = 8, R: Float = 0.53, top: Float = 0.93, K = f ? 4 : 2, wood = V3(0.20, 0.10, 0.045), steel = V3(0.34, 0.34, 0.35)
            func P(_ a: Float, _ t: Float) -> V3 { V3(cos(a) * R * t, top - 0.245 * pow(t, 1.9), sin(a) * R * t) }
            m.beam(V3(0, -0.05, 0), V3(0, top + 0.055, 0), 0.0095, .iron, steel)
            m.lathe(
                V3(0, -0.055, 0), [V2(0.001, 0), V2(0.0135, 0.006), V2(0.0145, 0.05), V2(0.012, 0.105), V2(0.006, 0.112)], f ? 10 : 5,
                .wood, wood)
            if f {
                let h = (0...6).map { i -> V3 in
                    let a = Float(i) / 6 * .pi
                    return V3(0, -0.055 - sin(a) * 0.036, 0.032 - cos(a) * 0.032)
                }
                for i in 0..<6 { m.beam(h[i], h[i + 1], 0.019, .wood, wood) }
            }
            for i in 0..<N {
                let a = Float(i) / Float(N) * 2 * .pi, b = Float(i + 1) / Float(N) * 2 * .pi, mid = (a + b) / 2, S = f ? 2 : 1
                func Q(_ s: Float, _ t: Float) -> V3 {
                    let p = mix3(P(a, t), P(b, t), s), sag = 4 * s * (1 - s)
                    return V3(p.x, p.y + 0.012 * sag * t, p.z)
                        * V3(1 - 0.035 * sag * smooth(0.7, 1, t), 1, 1 - 0.035 * sag * smooth(0.7, 1, t))
                }
                for k in 0..<K {
                    let t0 = Float(k) / Float(K), t1 = Float(k + 1) / Float(K)
                    for s in 0..<S {
                        let s0 = Float(s) / Float(S), s1 = Float(s + 1) / Float(S),
                            n = simd_normalize(V3(cos(mid) * 0.5 * t1, 1, sin(mid) * 0.5 * t1))
                        let A = Q(s0, t0), B = Q(s1, t0), C = Q(s1, t1), D = Q(s0, t1), e = V3(0, -0.003, 0)
                        m.quad(D, C, B, A, .canvas, c, n: n)
                        m.quad(A + e, B + e, C + e, D + e, .canvas, c * 0.55, n: -n)
                    }
                }
                if f {
                    m.beam(P(a, 0.02) - V3(0, 0.012, 0), P(a, 0.98) - V3(0, 0.006, 0), 0.0035, .iron, steel)
                    m.beam(V3(0, 0.56, 0), P(a, 0.5) - V3(0, 0.008, 0), 0.003, .iron, steel)
                }
            }
            return
        }
        switch self {
        case .cup: Thing.cup(m, V3(0, -0.030, 0), f ? 16 : 7)
        case .stick:
            // of a rolled-up umbrella, whose cloth is drawn thinner than the stick can be
            let wood = V3(0.20, 0.10, 0.045), steel = V3(0.34, 0.34, 0.35)
            m.beam(V3(0, -0.05, 0), V3(0, 1.0, 0), 0.0095, .iron, steel)
            m.lathe(
                V3(0, -0.055, 0), [V2(0.001, 0), V2(0.0135, 0.006), V2(0.0145, 0.05), V2(0.012, 0.105), V2(0.006, 0.112)], 10, .wood, wood)
            let h = (0...6).map { i -> V3 in
                let a = Float(i) / 6 * .pi
                return V3(0, -0.055 - sin(a) * 0.036, 0.032 - cos(a) * 0.032)
            }
            for i in 0..<6 { m.beam(h[i], h[i + 1], 0.019, .wood, wood) }
        case .pot:
            m.lathe(V3(0, 0, 0), [V2(0.066, 0), V2(0.074, 0.010), V2(0.03, 0.006)], 18, .lens, Thing.china)
            Thing.cup(m, V3(0, 0.007, 0), 16)
        case .tray:
            m.lathe(
                V3(0, 0.022, 0), [V2(0.001, 0), V2(0.182, 0), V2(0.190, 0.014), V2(0.186, 0.015), V2(0.179, 0.004), V2(0.001, 0.003)],
                f ? 30 : 12, .chrome, V3(0.52, 0.52, 0.52))
            for (x, z) in [(Float(0.07), Float(0.05)), (-0.08, 0.03), (0.0, -0.09)] {
                m.lathe(V3(x, 0.026, z), [V2(0.05, 0), V2(0.060, 0.008), V2(0.03, 0.005)], f ? 14 : 7, .lens, Thing.china)
                Thing.cup(m, V3(x, 0.033, z), f ? 14 : 7)
            }
        case .bag, .bagWhite:
            let c = self == .bag ? V3(0.40, 0.255, 0.135) : V3(0.78, 0.77, 0.73), w: Float = 0.055, d: Float = 0.125, y0: Float = -0.52,
                y1: Float = -0.19
            for s in [Float(1), -1] {
                m.quad(
                    V3(s * w, y0, s * d), V3(s * w, y0, -s * d), V3(s * w * 0.8, y1, -s * d), V3(s * w * 0.8, y1, s * d), .plain, c,
                    n: V3(s, 0, 0))
                m.quad(
                    V3(-s * w, y0, s * d), V3(s * w, y0, s * d), V3(s * w * 0.8, y1, s * d), V3(-s * w * 0.8, y1, s * d), .plain, c * 0.86,
                    n: V3(0, 0, s))
            }
            m.quad(V3(-w, y0, -d), V3(w, y0, -d), V3(w, y0, d), V3(-w, y0, d), .plain, c * 0.5, n: V3(0, -1, 0))
            m.quad(
                V3(-w * 0.8, y1 - 0.02, d), V3(w * 0.8, y1 - 0.02, d), V3(w * 0.8, y1 - 0.02, -d), V3(-w * 0.8, y1 - 0.02, -d), .plain,
                c * 0.35, n: V3(0, 1, 0))
            for s in [Float(1), -1] {
                let x = s * w * 0.75
                m.beam(V3(x, y1, 0.06), V3(0, -0.01, 0.022), 0.005, .canvas, c * 0.55)
                m.beam(V3(x, y1, -0.06), V3(0, -0.01, -0.022), 0.005, .canvas, c * 0.55)
            }
            m.beam(V3(0, -0.012, 0.024), V3(0, -0.012, -0.024), 0.007, .canvas, c * 0.55)
            if f {
                m.box(
                    V3(w * 0.905, (y0 + y1) / 2, 0), V3(0.002, 0.10, 0.10), .plain,
                    self == .bag ? V3(0.05, 0.10, 0.07) : V3(0.30, 0.04, 0.05))
            }
        case .crate:
            let c = V3(0.42, 0.27, 0.14)
            for y in [Float(-0.10), -0.02, 0.06] {
                for s in [Float(1), -1] {
                    m.box(V3(0, y, s * 0.145), V3(0.44, 0.062, 0.010), .wood, c)
                    m.box(V3(s * 0.215, y, 0), V3(0.010, 0.062, 0.28), .wood, c * 0.9)
                }
            }
            m.box(V3(0, -0.128, 0), V3(0.43, 0.010, 0.29), .wood, c * 0.8)
            for (x, z) in [(Float(0.2), Float(0.13)), (-0.2, 0.13), (0.2, -0.13), (-0.2, -0.13)] {
                m.box(V3(x, -0.02, z), V3(0.024, 0.22, 0.024), .wood, c * 0.85)
            }
            var r = RNG(11)
            for i in 0..<(f ? 26 : 8) {
                let q = V3(r.r(-0.18, 0.18), r.r(0.02, 0.07), r.r(-0.11, 0.11)), k = f ? r.r(0.030, 0.042) : 0.07
                m.lathe(
                    q, [V2(0.004, -k), V2(k * 0.8, -k * 0.6), V2(k, 0), V2(k * 0.8, k * 0.6), V2(0.004, k * 0.85)], f ? 9 : 5, .lens,
                    i % 3 == 0 ? V3(0.46, 0.33, 0.05) : V3(0.36, 0.045, 0.030))
            }
        case .mobile:
            m.pill(V3(0, 0.012, 0), V3(0.0360, 0.0740, 0.0042), .lens, V3(0.012, 0.012, 0.014), n: 9, seg: f ? 16 : 8)
            m.pill(V3(0, 0.012, 0.0012), V3(0.0372, 0.0752, 0.0036), .chrome, V3(0.16, 0.16, 0.17), n: 9, seg: f ? 16 : 8)
            m.quad(
                V3(0.033, -0.056, -0.0046), V3(-0.033, -0.056, -0.0046), V3(-0.033, 0.080, -0.0046), V3(0.033, 0.080, -0.0046), .lens,
                V3(0.045, 0.055, 0.070), n: V3(0, 0, -1))
            m.pill(V3(-0.020, 0.064, 0.0052), V3(0.0105, 0.0135, 0.0022), .lens, V3(0.02, 0.02, 0.022), n: 5, seg: 8)
        case .cigarette:
            m.beam(V3(0, 0, 0.01), V3(0, 0.006, 0.062), 0.0075, .plain, V3(0.85, 0.84, 0.80))
            m.beam(V3(0, 0, -0.015), V3(0, 0, 0.012), 0.0078, .plain, V3(0.60, 0.32, 0.12))
            m.box(V3(0, 0.0065, 0.064), V3(0.0072, 0.0072, 0.006), .signal, V3(1, 0.16, 0.03))
        case .leaf:
            m.tint = 1
            let w: Float = 0.84, h: Float = 2.04, c = Kit.white
            for s in [Float(0), 1] { m.box(V3(0.05 + s * (w - 0.10), h / 2, 0), V3(0.10, h, 0.045), .wood, c) }
            m.box(V3(w / 2, 0.28, 0), V3(w - 0.2, 0.56, 0.036), .wood, c)
            m.box(V3(w / 2, h - 0.05, 0), V3(w - 0.2, 0.10, 0.045), .wood, c)
            m.box(V3(w / 2, 0.58, 0), V3(w - 0.2, 0.05, 0.05), .wood, c)
            m.tint = 0
            m.box(V3(w / 2, 1.27, 0), V3(w - 0.2, 1.36, 0.008), .glass, V3(0.85, 0.92, 0.90))
            for z in [Float(0.045), -0.045] { m.box(V3(w - 0.06, 1.05, z), V3(0.028, 0.34, 0.024), .gold, V3(0.8, 0.6, 0.3)) }
        case .dark: m.quad(V3(0, 0, 0), V3(0.84, 0, 0), V3(0.84, 2.06, 0), V3(0, 2.06, 0), .plain, V3(0.0065, 0.0052, 0.0042))
        case .helmet, .cycleHelmet:
            m.tint = 1
            // open-faced on a scooter, a shell with slots on a bicycle
            let jet = self == .helmet, (C, R) = Thing.shell(jet), n = f ? 30 : 12, k = f ? 10 : 4
            func low(_ a: Float) -> Float { Thing.rim(jet, a) }
            func P(_ a: Float, _ t: Float, _ q: Float) -> V3 {
                let b: Float = low(a) * t, sb: Float = sin(b), v = V3(cos(a) * sb * R.x, cos(b) * R.y, sin(a) * sb * R.z)
                return C + v * q
            }
            for (q, rev, c) in [(Float(1), true, Kit.white), (0.93, false, V3(0.03, 0.03, 0.03))] {
                m.tint = rev ? 1 : 0
                var G: [[V3]] = []
                for i in 0...k {
                    var w: [V3] = []
                    for j in 0..<n {
                        let a: Float = Float(j) / Float(n) * 2 * .pi * (rev ? 1 : -1)
                        w.append(P(a, max(Float(i) / Float(k), 0.0008), q))
                    }
                    G.append(w)
                }
                m.weave(G, .paint, wrap: true, uv: { V2(Float($1), Float($0)) }) { _, _ in (c, 1) }
            }
            m.tint = 0
            var E: [[V3]] = []
            for q in [Float(1.004), 0.93] {
                var w: [V3] = []
                for j in 0..<n {
                    let a: Float = Float(j) / Float(n) * 2 * .pi
                    w.append(P(a, 1, q))
                }
                E.append(w)
            }
            m.weave(E, .rubber, wrap: true, uv: { V2(Float($1), Float($0)) }) { _, _ in (V3(0.015, 0.015, 0.016), 1) }
            if !jet {
                for x in [Float(-0.062), -0.021, 0.021, 0.062] {
                    var S: [[V3]] = []
                    for i in 0...6 {
                        let q = Float(i) / 6, z: Float = mix(-0.10, 0.115, q), w: Float = 0.008 * sin(q * .pi) + 0.001
                        var o: [V3] = []
                        for s in [Float(1), -1] {
                            let X: Float = x * (1 - z * z * 18) + s * w, h: Float = 1 - X * X / (R.x * R.x) - z * z / (R.z * R.z),
                                y: Float = max(0, h).squareRoot() * R.y
                            o.append(C + V3(X, y + 0.0015, z))
                        }
                        S.append(o)
                    }
                    m.weave(S, .rubber, wrap: false, uv: { V2(Float($1), Float($0)) }) { _, _ in (V3(0.012, 0.012, 0.013), 1) }
                }
            }
            // the strap: a flat band from inside the shell down before the ear, along the jaw and under the chin; on a bicycle a second one comes from behind the ear
            func band(_ p: [V3]) {
                m.bar(
                    Craft.curve(p, f ? (p.count - 1) * 4 : p.count), .canvas, V3(0.02, 0.02, 0.022), e: 4, seg: f ? 8 : 4, side: V3(0, 0, 1)
                ) { _ in V2(0.0065, 0.0011) }
            }
            let jaw = [
                V3(0.089, 0.135, 0.052), V3(0.0815, 0.080, 0.045), V3(0.0730, 0.030, 0.036), V3(0.0580, -0.013, 0.050),
                V3(0.0300, -0.033, 0.067)
            ]
            band(jaw + [V3(0, -0.038, 0.072)] + jaw.reversed().map { V3(-$0.x, $0.y, $0.z) })
            if !jet {
                for s in [Float(-1), 1] {
                    band([V3(s * 0.090, 0.135, -0.030), V3(s * 0.086, 0.080, -0.021), V3(s * 0.0722, 0.024, 0.036)])
                }
            }
        case .tail:
            m.tint = 1
            m.box(V3(0.39, 0.71, 0), V3(0.78, 1.42, 0.035), .paint, Kit.white)
            m.tint = 0
            m.box(V3(0.39, 0.71, 0.0185), V3(0.70, 1.34, 0.002), .plain, V3(0.20, 0.20, 0.20))
            m.box(V3(0.70, 0.62, -0.026), V3(0.05, 0.16, 0.018), .rubber, V3(0.02, 0.02, 0.02))
        case .bay:
            // the doorway of a bus: dark, with the step, seats and the windows of the far side behind it
            let w: Float = 0.54, h: Float = 2.0, dn = V3(0, -1, 0)
            func q(_ x0: Float, _ y0: Float, _ x1: Float, _ y1: Float, _ z: Float, _ c: V3, _ k: Float = 1) {
                m.quad(V3(x0, y0, z), V3(x1, y0, z), V3(x1 * k, y1, z), V3(x0 * k, y1, z), .plain, c, n: dn)
            }
            q(-w, 0, w, h, 0, V3(0.006, 0.006, 0.007))
            q(-w, 0, w, 0.30, 0.002, V3(0.10, 0.10, 0.105), 0.70)
            q(-0.37, 1.02, 0.37, 1.70, 0.002, V3(0.50, 0.56, 0.62))
            q(-0.02, 1.02, 0.02, 1.70, 0.003, V3(0.01, 0.01, 0.01))
            for x in [Float(-0.30), 0.10] { q(x, 0.42, x + 0.22, 1.16, 0.004, V3(0.03, 0.06, 0.13), 0.96) }
            m.box(V3(0, 0.015, 0.006), V3(w * 2, 0.03, 0.012), .plain, V3(0.62, 0.42, 0.03))
            for x in [Float(-0.40), 0.40] { m.beam(V3(x, 0.12, 0.008), V3(x, 1.85, 0.008), 0.014, .iron, V3(0.62, 0.42, 0.03)) }
            for x in [-w, w] { m.box(V3(x, h / 2, 0.006), V3(0.05, h + 0.05, 0.03), .rubber, V3(0.014, 0.014, 0.015)) }
            m.box(V3(0, h, 0.006), V3(w * 2 + 0.05, 0.06, 0.03), .rubber, V3(0.014, 0.014, 0.015))
        case .wing:
            let w: Float = 0.52, h: Float = 1.95, k = V3(0.022, 0.022, 0.024)  // one leaf of it: glass in a dark frame, green below
            for s in [Float(-1), 1] { m.box(V3(s * (w / 2 - 0.022), h / 2 + 0.02, 0), V3(0.044, h, 0.030), .rubber, k) }
            m.box(V3(0, h - 0.01, 0), V3(w, 0.06, 0.030), .rubber, k)
            m.box(V3(0, 0.40, 0), V3(w, 0.04, 0.030), .rubber, k)
            m.tint = 1
            m.box(V3(0, 0.205, 0), V3(w - 0.06, 0.37, 0.024), .paint, Kit.white)
            m.tint = 0
            m.quad(
                V3(-w / 2 + 0.04, 0.41, 0.006), V3(w / 2 - 0.04, 0.41, 0.006), V3(w / 2 - 0.04, h - 0.03, 0.006),
                V3(-w / 2 + 0.04, h - 0.03, 0.006), .glass, V3(0.80, 0.86, 0.86))
            m.beam(V3(-0.16, 0.95, 0.03), V3(0.16, 1.20, 0.03), 0.012, .iron, V3(0.62, 0.42, 0.03))
        case .post:
            let k = V3(0.020, 0.075, 0.055)
            m.lathe(
                V3(0, 0, 0), [V2(0.13, 0), V2(0.13, 0.025), V2(0.05, 0.06), V2(0.034, 0.07), V2(0.034, 2.42), V2(0.0, 2.44)], 16, .iron, k)
            m.box(V3(0, 2.62, 0), V3(0.50, 0.40, 0.045), .iron, k)
            for s in [Float(1), -1] {
                m.quad(
                    V3(-s * 0.225, 2.445, s * 0.024), V3(s * 0.225, 2.445, s * 0.024), V3(s * 0.225, 2.795, s * 0.024),
                    V3(-s * 0.225, 2.795, s * 0.024), .plain, V3(0.60, 0.60, 0.56), n: V3(0, 0, s))
                let B = V3(0.025, 0.05, 0.20)
                func b(_ x: Float, _ y: Float, _ w: Float, _ h: Float, _ c: V3) { m.box(V3(x, y, s * 0.0255), V3(w, h, 0.003), .plain, c) }
                b(0, 2.655, 0.27, 0.15, B)
                b(0, 2.690, 0.225, 0.050, V3(0.50, 0.55, 0.58))
                b(-0.08, 2.572, 0.045, 0.035, V3(0.02, 0.02, 0.02))
                b(0.08, 2.572, 0.045, 0.035, V3(0.02, 0.02, 0.02))
            }
            m.box(V3(0, 1.45, 0), V3(0.34, 0.52, 0.05), .iron, k)
            for s in [Float(1), -1] {
                m.box(V3(0, 1.45, s * 0.026), V3(0.29, 0.47, 0.003), .plain, V3(0.62, 0.61, 0.56))
                for i in 0..<9 {
                    m.box(
                        V3(-0.02 + Float(i % 3) * 0.012, 1.64 - Float(i) * 0.044, s * 0.0285),
                        V3(0.20 - Float(i % 3) * 0.024, 0.010, 0.002), .plain, V3(0.10, 0.10, 0.12))
                }
            }
        default: break
        }
    }
}

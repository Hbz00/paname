import simd
import Foundation

/// Small things people have in their hands. Made once, shared by everybody. Axes of a held thing: x away from the palm, y towards the thumb (right hand; the little finger for the left), z along the fingers.
enum Held: Int, CaseIterable {
    case phone, watch, paperCup, cup, snack, cigarette, tray, parcel, umbrella
    private static let made: [Geo] = Held.allCases.map { p in
        let m = Mesh()
        p.build(m)
        return m.geo()!
    }
    var geo: Geo { Held.made[rawValue] }
    /// `left`: the thumb is on the other side
    func node(left: Bool) -> Node {
        let n = Node(geometry: geo)
        n.simdOrientation = turn(left)
        n.simdPosition = shift(left)
        n.castsShadow = self == .umbrella || self == .tray || self == .parcel
        return n
    }
    private func turn(_ l: Bool) -> simd_quatf {
        let up = l ? simd_quatf(angle: .pi, axis: V3(0, 0, 1)) : simd_quatf(angle: 0, axis: V3(0, 1, 0))
        switch self {
        case .tray: return simd_quatf(angle: -.pi / 2, axis: V3(0, 0, 1))  // lies on the open palm
        case .parcel: return simd_quatf(from: V3(0, 1, 0), to: simd_normalize(V3(0.58, 0.80, 0.10)))
        case .umbrella: return simd_quatf(angle: 0.12, axis: V3(1, 0, 0))
        default: return up
        }
    }
    private func shift(_ l: Bool) -> V3 {
        switch self {
        case .phone: return V3(-0.004, 0, 0.012)
        case .paperCup: return V3(0.024, -0.030, -0.004)
        case .cup: return V3(0.016, l ? 0.016 : -0.016, 0.026)
        case .cigarette: return V3(0.004, l ? -0.022 : 0.022, 0.050)
        case .snack: return V3(0.006, 0, 0)
        case .tray: return V3(0.012, 0, 0.02)
        case .umbrella: return V3(0.002, 0, 0)
        case .parcel: return V3(0.115, 0.02, 0.075)
        case .watch: return V3(-0.026, 0, -0.105)
        }
    }
    private func build(_ m: Mesh) {
        switch self {
        case .phone:
            m.pill(V3(0, 0, 0), V3(0.0042, 0.0360, 0.0740), .lens, V3(0.012, 0.012, 0.014), n: 9, seg: 16)
            m.pill(V3(0.0012, 0, 0), V3(0.0036, 0.0372, 0.0752), .chrome, V3(0.16, 0.16, 0.17), n: 9, seg: 16)
            m.pill(V3(-0.0040, 0.020, 0.052), V3(0.0022, 0.0105, 0.0135), .lens, V3(0.02, 0.02, 0.022), n: 5, seg: 10)
        case .watch:
            let s = simd_quatf(angle: .pi / 2, axis: V3(1, 0, 0)), w = Mesh()
            w.lathe(
                V3(0, 0, 0), [V2(0.0010, -0.0095), V2(0.0325, -0.0095), V2(0.0338, 0), V2(0.0325, 0.0095), V2(0.0300, 0.0095)], 22,
                .leather, V3(0.030, 0.018, 0.011))
            m.append(w, simd_float4x4(s))
            m.pill(V3(-0.0330, 0, 0), V3(0.0042, 0.0165, 0.0165), .chrome, V3(0.55, 0.50, 0.40), n: 2.6, seg: 14)
            m.pill(V3(-0.0352, 0, 0), V3(0.0030, 0.0140, 0.0140), .lens, V3(0.55, 0.54, 0.50), n: 2.6, seg: 14)
        case .paperCup:
            m.lathe(V3(0, 0, 0), [V2(0.001, 0.004), V2(0.027, 0.004), V2(0.028, 0), V2(0.0385, 0.088)], 20, .flat, V3(0.55, 0.50, 0.42))
            m.lathe(V3(0, 0.030, 0), [V2(0.0318, 0), V2(0.0360, 0.036)], 20, .flat, V3(0.20, 0.090, 0.040))
            m.lathe(
                V3(0, 0.086, 0),
                [
                    V2(0.0385, 0), V2(0.0405, 0.002), V2(0.0405, 0.007), V2(0.0365, 0.010), V2(0.0345, 0.018), V2(0.0325, 0.018),
                    V2(0.030, 0.013), V2(0.001, 0.013)
                ], 20, .vinyl, V3(0.025, 0.023, 0.022))
        case .cup:
            let c = V3(0.62, 0.61, 0.58)
            m.lathe(
                V3(0, -0.022, 0.030),
                [
                    V2(0.001, 0.003), V2(0.016, 0.003), V2(0.017, 0), V2(0.022, 0.006), V2(0.030, 0.026), V2(0.0315, 0.048),
                    V2(0.0300, 0.049), V2(0.0285, 0.030), V2(0.001, 0.028)
                ], 20, .paint, c)
            m.lathe(V3(0, 0.018, 0.030), [V2(0.0292, 0), V2(0.001, 0.0005)], 16, .lens, V3(0.035, 0.016, 0.007))
            let h = (0...10).map { i in
                let a = Float(i) / 10 * .pi
                return V3(0, 0.002 + cos(a) * 0.0135, 0.0015 - sin(a) * 0.0150)
            }
            m.tube(h, 0.0030, .paint, c, seg: 7)
        case .snack:
            m.pill(V3(0, 0.052, 0), V3(0.024, 0.075, 0.026), .lens, V3(0.36, 0.17, 0.055), n: 2.6, seg: 16)
            m.lathe(
                V3(0, -0.070, 0), [V2(0.001, 0), V2(0.020, 0.002), V2(0.030, 0.060), V2(0.034, 0.108), V2(0.031, 0.104)], 12, .flat,
                V3(0.62, 0.58, 0.50))
            for i in 0..<4 {
                m.pill(V3(0.016, 0.055 + Float(i) * 0.020, 0.010), V3(0.010, 0.004, 0.012), .plain, V3(0.62, 0.40, 0.18), n: 2, seg: 6)
            }
        case .cigarette:
            m.tube([V3(-0.012, 0, 0), V3(0.012, 0.002, 0)], 0.0040, .flat, V3(0.42, 0.24, 0.10), seg: 8)
            m.tube([V3(-0.060, -0.004, 0), V3(-0.012, 0, 0)], 0.0039, .flat, V3(0.70, 0.69, 0.66), seg: 8)
            m.pill(V3(-0.0625, -0.0042, 0), V3(0.0035, 0.0037, 0.0037), .plain, V3(0.35, 0.10, 0.03), n: 2, seg: 8)
        case .tray:
            m.lathe(
                V3(0, 0, 0),
                [
                    V2(0.001, 0), V2(0.165, 0), V2(0.178, 0.004), V2(0.184, 0.016), V2(0.186, 0.016), V2(0.180, 0.002), V2(0.166, -0.003),
                    V2(0.001, -0.003)
                ], 40, .chrome, V3(0.46, 0.46, 0.45))
            m.lathe(V3(0, 0.0005, 0), [V2(0.160, 0), V2(0.001, 0.0006)], 36, .rubber, V3(0.03, 0.022, 0.016))
            for (x, z) in [(Float(-0.07), Float(0.05)), (0.065, 0.070)] {
                m.lathe(
                    V3(x, 0.002, z),
                    [V2(0.001, 0.001), V2(0.030, 0), V2(0.058, 0.010), V2(0.057, 0.012), V2(0.030, 0.003), V2(0.001, 0.003)], 20, .paint,
                    V3(0.62, 0.61, 0.58))
                m.lathe(
                    V3(x, 0.006, z),
                    [
                        V2(0.001, 0), V2(0.018, 0), V2(0.031, 0.026), V2(0.0325, 0.050), V2(0.031, 0.050), V2(0.029, 0.034),
                        V2(0.001, 0.033)
                    ], 18, .paint, V3(0.62, 0.61, 0.58))
            }
            m.lathe(
                V3(-0.02, 0.002, -0.07),
                [V2(0.001, 0), V2(0.032, 0), V2(0.034, 0.004), V2(0.037, 0.110), V2(0.0355, 0.110), V2(0.032, 0.008), V2(0.001, 0.008)], 18,
                .lens, V3(0.30, 0.34, 0.33))
            m.lathe(
                V3(0.085, 0.002, -0.045),
                [V2(0.001, 0.002), V2(0.030, 0), V2(0.032, 0.006), V2(0.032, 0.140), V2(0.012, 0.185), V2(0.012, 0.215), V2(0.001, 0.216)],
                18, .lens, V3(0.012, 0.045, 0.022))
        case .parcel:
            let c = V3(0.31, 0.205, 0.115)
            m.pill(V3(0, 0, 0), V3(0.150, 0.100, 0.120), .flat, c, n: 22, seg: 20)
            m.box(V3(0, 0, 0), V3(0.050, 0.2012, 0.2412), .vinyl, V3(0.36, 0.27, 0.17))
            m.quad(
                V3(0.03, 0.1006, 0.10), V3(0.13, 0.1006, 0.10), V3(0.13, 0.1006, 0.03), V3(0.03, 0.1006, 0.03), .flat, V3(0.66, 0.65, 0.62))
        case .umbrella:
            let n = 8, R: Float = 0.52, H: Float = 0.80, c = V3(0.020, 0.021, 0.026)
            m.tube([V3(0, -0.10, 0), V3(0, H + 0.035, 0)], 0.0050, .chrome, V3(0.16, 0.16, 0.17), seg: 8)
            let hook = (0...9).map { i in
                let a = Float(i) / 9 * .pi
                return V3(0, -0.10 - sin(a) * 0.030, 0.026 - cos(a) * 0.026)
            }
            m.tube([V3(0, 0.05, 0), V3(0, -0.10, 0)] + hook, 0.0110, .wood, V3(0.085, 0.040, 0.020), seg: 9)
            func top(_ k: Float, _ t: Float) -> V3 {
                let a = k / Float(n) * 2 * .pi, f = k - floor(k), sag = 4 * f * (1 - f), r = R * t * (1 - 0.055 * sag * t), q = t * t
                return V3(cos(a) * r, H - 0.215 * q - 0.020 * sag * t + 0.012 * sag * q, sin(a) * r)
            }
            let rows = 9, per = 6
            for s in [Float(1), -1] {
                m.weave(
                    (0...rows).map { i in
                        (0..<(n * per)).map { j in
                            let q = s > 0 ? j : (n * per - j) % (n * per)
                            return top(Float(q) / Float(per), max(Float(i) / Float(rows), 0.02)) - V3(0, s > 0 ? 0 : 0.0018, 0)
                        }
                    }, .canvas, wrap: true, uv: { i, j in V2(Float(j) * 0.05, Float(i) * 0.06) }
                ) { _, _ in (s > 0 ? c : c * 0.8, s > 0 ? 1 : 0.6) }
            }
            for k in 0..<n {
                let p = (0...6).map { top(Float(k), Float($0) / 6 * 1.012 + 0.0) - V3(0, 0.004, 0) }
                m.tube(p, 0.0016, .chrome, V3(0.25, 0.25, 0.26), seg: 5)
                m.tube([V3(0, H - 0.30, 0), top(Float(k), 0.52) - V3(0, 0.005, 0)], 0.0013, .chrome, V3(0.25, 0.25, 0.26), seg: 4)
            }
        }
    }
}

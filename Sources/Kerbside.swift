import Foundation
import simd

/// The larger pieces on the pavement: newspaper stand, advertising column, bicycles, works barrier.
extension Mesh {
    /// a roof over a rectangle: the profile (how far out from the middle block, height) runs round all four sides, corners stay sharp
    func hip(_ hx: Float, _ hz: Float, _ p: [V2], _ m: M, _ c: V3, _ o: V3 = .zero) {
        for k in 0..<4 {
            let a = Float(k) * .pi / 2, q = simd_quatf(angle: a, axis: V3(0, 1, 0)), w = k % 2 == 0 ? hx : hz, d = k % 2 == 0 ? hz : hx
            weave(
                p.map { r in [Float(-1), 1].map { o + q.act(V3($0 * (w + r.x), r.y, d + r.x)) } }, m, wrap: false,
                uv: { i, j in V2(Float(j) * 2 * (w + p[i].x), p[i].y) }
            ) { _, _ in (c, 1) }
        }
    }
    /// a framed panel standing at z, seen from +z
    func panel(_ x: Float, _ y: Float, _ z: Float, _ w: Float, _ h: Float, _ t: Float, _ m: M, _ c: V3, fine: Bool) {
        let r: Float = fine ? min(t * 0.3, 0.006) : 0
        for s in [Float(-1), 1] {
            soft(V3(x + s * (w - t), y, z), V3(t, h, t * 0.6), r, m, c)
            soft(V3(x, y + s * (h - t), z), V3(w - 2 * t, t, t * 0.6), r, m, c)
        }
    }
}
extension Craft {
    /// newspaper stand, 3.2 m wide, open towards +z with the rolled-up shutter above the counter
    static func kiosk() -> Model {
        Kit.craft([14, 45, 240], shadow: 120) { m, l in
            let c = V3(0.016, 0.060, 0.042), lo = c * 0.72, f = l == 0, W: Float = 1.60, D: Float = 0.90, e: Float = f ? 0.008 : 0,
                gold = V3(0.62, 0.42, 0.14)
            if l < 2 { m.soft(V3(0, 0.06, 0), V3(W + 0.06, 0.06, D + 0.06), f ? 0.012 : 0, .iron, lo) }
            let roof: [V2] = [
                V2(0.10, 2.52), V2(0.16, 2.54), V2(0.17, 2.60), V2(0.10, 2.64), V2(0.08, 2.86), V2(0.18, 2.92), V2(0.26, 2.95),
                V2(0.27, 3.01), V2(0.20, 3.05), V2(0.02, 3.12), V2(-0.14, 3.24), V2(-0.27, 3.42), V2(-0.38, 3.58), V2(-0.50, 3.66),
                V2(-0.60, 3.68)
            ]
            m.hip(W, D, f ? eased(roof, 0.014, 2) : l == 1 ? roof : [V2(0, 2.52), roof[4], roof[7], roof[11], roof[14]], .iron, c)
            m.quad(V3(-W, 3.68, D - 0.6), V3(W, 3.68, D - 0.6), V3(W, 3.68, -D + 0.6), V3(-W, 3.68, -D + 0.6), .iron, c, n: V3(0, 1, 0))
            m.quad(V3(-W, 2.52, D), V3(W, 2.52, D), V3(W, 2.52, -D), V3(-W, 2.52, -D), .iron, V3(0.20, 0.20, 0.18), n: V3(0, -1, 0))
            if l == 2 {
                m.card(.zero, V3(W, 0, 0), V3(0, 0, D), .iron, (0, 0, 1, 1), lo)
                m.face(-W, W, 0, 0.80, D - 0.07, .iron, lo)
                m.face(-W, W, 0.80, 2.52, -0.28, .iron, V3(0.10, 0.075, 0.05))
                m.card(V3(0, 0.80, D - 0.18), V3(W, 0, 0), V3(0, 0, -0.24), .wood, (0, 0, 1, 1), V3(0.16, 0.085, 0.040))
                m.face(-1.2, 1.2, 2.405, 2.435, 0.46, .lamp, V3(1, 0.80, 0.52))
                m.card(V3(0, 2.405, 0.42), V3(1.2, 0, 0), V3(0, 0, 0.04), .lamp, (0, 0, 1, 1), V3(1, 0.80, 0.52))
                for x in [W - 0.35, -W + 0.35] {
                    let a = V3(x - 0.075, 3.67, 0), b = V3(x + 0.075, 3.67, 0), q = V3(x, 4.13, 0)
                    m.triangle(a, b, q, .iron, c)
                    m.triangle(b, a, q, .iron, c)
                }
            } else {
                // corner posts with a turned collar
                for x in [-W, W] {
                    for z in [-D, D] {
                        m.turned(
                            V3(x, 0.12, z),
                            f
                                ? eased(
                                    [
                                        V2(0.085, 0), V2(0.085, 0.10), V2(0.060, 0.14), V2(0.055, 0.20), V2(0.055, 2.10), V2(0.075, 2.13),
                                        V2(0.080, 2.18), V2(0.060, 2.22), V2(0.075, 2.38), V2(0.09, 2.40)
                                    ], 0.008, 2) : [V2(0.08, 0), V2(0.055, 0.14), V2(0.055, 2.10), V2(0.08, 2.18), V2(0.09, 2.40)],
                            f ? 24 : 7, .iron, c, step: f ? 0.05 : 9, dirt: 0.8,
                            f ? { a, y in y > 0.26 && y < 2.04 ? flutes(a, 10, 0.006) : 0 } : nil)
                    }
                }
            }
            // the three closed sides: panelled below, lit posters above
            for (yaw, w, d) in [(Float.pi, W, D), (Float.pi / 2, D, W), (-Float.pi / 2, D, W)] {
                let s = Mesh()
                let n = yaw == .pi ? 2 : 1, cw = (w - 0.06) / Float(n)
                if l == 2 {
                    s.face(-w, w, 0, 2.52, d - 0.03, .iron, lo)
                } else {
                    s.soft(V3(0, 1.32, d - 0.06), V3(w - 0.05, 1.20, 0.03), 0, .iron, lo)
                    s.soft(V3(0, 0.62, d - 0.005), V3(w - 0.05, 0.030, 0.035), e, .iron, c)
                    s.soft(V3(0, 2.47, d - 0.01), V3(w - 0.05, 0.045, 0.035), e, .iron, c)
                }
                for k in 0..<n {
                    let x = (Float(k) - Float(n - 1) / 2) * 2 * cw, pw = min(cw - 0.06, 0.60)
                    if l < 2 {
                        s.panel(x, 0.36, d - 0.022, cw - 0.06, 0.20, 0.022, .iron, c, fine: f)
                        if f { s.soft(V3(x, 0.36, d - 0.028), V3(cw - 0.12, 0.14, 0.010), 0.006, .iron, c) }
                        s.panel(x, 1.54, d - 0.012, pw, 0.86, 0.035, .iron, c * 1.15, fine: f)
                    }
                    let u = Float((k + (yaw == .pi ? 0 : (yaw > 0 ? 2 : 3))) % 4) / 4
                    s.card(V3(x, 1.54, d - 0.024), V3(pw - 0.06, 0, 0), V3(0, 0.80, 0), .poster, (u + 0.004, 0.10, u + 0.246, 0.98))
                    if f { s.card(V3(x, 1.54, d - 0.010), V3(pw - 0.06, 0, 0), V3(0, 0.80, 0), .glass, (0, 0, 1, 1), V3(0.02, 0.02, 0.02)) }
                }
                m.join(s, yaw)
            }
            // inside, counter and racks of papers
            if l < 2 {
                m.soft(V3(0, 1.32, -0.30), V3(W - 0.08, 1.20, 0.02), 0, .iron, V3(0.10, 0.075, 0.05))
                m.soft(V3(0, 0.45, D - 0.10), V3(W - 0.06, 0.34, 0.03), e, .iron, lo)
                m.soft(V3(0, 0.80, D - 0.18), V3(W - 0.04, 0.022, 0.24), f ? 0.008 : 0, .wood, V3(0.16, 0.085, 0.040))
                m.box(V3(0, 2.42, 0.42), V3(2.4, 0.03, 0.08), .lamp, V3(1, 0.80, 0.52))
            }
            var g = RNG(17)
            func paper(_ p: V3, _ w: Float, _ h: Float, _ lean: Float, _ k: Int) {
                if h <= 0 { return }
                let up = V3(0, cos(lean) * h, -sin(lean) * h)
                m.card(p, V3(w, 0, 0), up, .print, cut(Float(k % 8) * 192, 1024 + Float(k / 8) * 256, 192, 256))
                if f {
                    let n = simd_normalize(simd_cross(V3(1, 0, 0), up))
                    m.quad(
                        p + up - V3(w, 0, 0), p + up + V3(w, 0, 0), p + up + V3(w, 0, 0) - n * 0.005, p + up - V3(w, 0, 0) - n * 0.005,
                        .flat, V3(0.7, 0.7, 0.66))
                }
            }
            for r in 0..<4 {
                for k in 0..<13 {
                    paper(
                        V3(-1.38 + Float(k) * 0.230 + g.r(-0.008, 0.008), 1.05 + Float(r) * 0.34, -0.24 + 0.02 * Float(3 - r)), 0.100,
                        0.138, 0.16, g.i(16))
                }
                if f { m.soft(V3(0, 0.905 + Float(r) * 0.34, -0.20), V3(W - 0.1, 0.006, 0.030), 0.002, .iron, c) }
            }
            if l < 2 {
                for r in 0..<2 {
                    for k in 0..<11 {
                        if r == 1 && k > 7 { continue }
                        paper(
                            V3(-1.32 + Float(k) * 0.262 + g.r(-0.01, 0.01), 0.945 - Float(r) * 0.01, D - 0.30 + Float(r) * 0.0), 0.112,
                            r == 0 ? 0.120 : 0, 0.85, g.i(16))
                    }
                }
                for k in 0..<5 {
                    let x = -1.2 + Float(k) * 0.31, n = 5 + g.i(9)
                    if l == 0 {
                        for q in 0..<n {
                            m.soft(
                                V3(x + g.r(-0.003, 0.003), 0.829 + Float(q) * 0.012, D - 0.06 + g.r(-0.003, 0.003)),
                                V3(0.123, 0.0052, 0.093), 0.0015, .flat, V3(0.42, 0.40, 0.35) * g.r(0.75, 1.1), yaw: g.r(-0.03, 0.03))
                        }
                    } else {
                        m.soft(
                            V3(x, 0.823 + Float(n) * 0.006, D - 0.06), V3(0.125, Float(n) * 0.006, 0.095), 0.002, .flat,
                            V3(0.40, 0.38, 0.34))
                    }
                    m.quad(
                        V3(x - 0.12, 0.824 + Float(n) * 0.012, D + 0.03), V3(x + 0.12, 0.824 + Float(n) * 0.012, D + 0.03),
                        V3(x + 0.12, 0.824 + Float(n) * 0.012, D - 0.15), V3(x - 0.12, 0.824 + Float(n) * 0.012, D - 0.15), .print,
                        uv: {
                            let u = cut(Float((k * 6) % 16 % 8) * 192, 1024 + Float((k * 6) % 16 / 8) * 256, 192, 256)
                            return (V2(u.0, u.3), V2(u.2, u.3), V2(u.2, u.1), V2(u.0, u.1))
                        }())
                }
            }
            for k in 0..<12 { paper(V3(-1.40 + Float(k) * 0.255, 0.46, D - 0.052 + 0.02), 0.108, 0.150, 0.06, (k * 5 + 3) % 16) }
            if f {
                for y in [Float(0.40), 0.60] {
                    m.tube([V3(-W + 0.08, y, D - 0.01), V3(W - 0.08, y, D - 0.01)], 0.004, .chrome, V3(0.5, 0.45, 0.3), seg: 6)
                }
            }
            // awning, name board, cresting and finials
            let A = V3(-W - 0.02, 2.50, D + 0.10), B = V3(W + 0.02, 2.50, D + 0.10), dn = V3(0, -0.24, 0.62)
            m.quad(A + dn, B + dn, B, A, .canvas, V3(0.020, 0.075, 0.052))
            m.quad(
                B + dn - V3(0, 0.012, 0), A + dn - V3(0, 0.012, 0), A - V3(0, 0.012, 0), B - V3(0, 0.012, 0), .canvas,
                V3(0.018, 0.060, 0.042))
            m.quad(A + dn - V3(0, 0.10, 0), B + dn - V3(0, 0.10, 0), B + dn, A + dn, .canvas, V3(0.024, 0.085, 0.060))
            if l < 2 {
                m.tube([A + dn, B + dn], 0.012, .iron, c, seg: f ? 8 : 4)
                for p in [A, B] { m.tube([p + dn, V3(p.x, 2.05, D + 0.02)], 0.009, .iron, c, seg: f ? 8 : 4) }
            }
            for (yaw, d, w, n) in [(Float(0), D, Float(0.62), 1), (.pi, D, 0.62, 1), (.pi / 2, W, 0.42, 0), (-.pi / 2, W, 0.42, 0)] {
                let s = Mesh()
                if l < 2 { s.soft(V3(0, 2.75, d + 0.10), V3(w, 0.088, 0.014), e * 0.5, .iron, gold * 0.5) }
                s.card(V3(0, 2.75, d + 0.1160), V3(w - 0.012, 0, 0), V3(0, 0.078, 0), .print, cut(1536, n == 1 ? 1024 : 1120, 512, 96))
                m.join(s, yaw)
            }
            if l == 2 { return }
            if f {
                for s in [Float(-1), 1] {
                    for k in 0...26 {
                        let x = -W - 0.1 + Float(k) / 26 * (2 * W + 0.2)
                        m.lathe(
                            V3(x, 3.05, s * (D + 0.20)),
                            [V2(0.012, 0), V2(0.020, 0.020), V2(0.007, 0.034), V2(0.013, 0.052), V2(0.0005, 0.075)], 6, .iron, c)
                    }
                    for k in 1..<14 {
                        let z = -D - 0.1 + Float(k) / 14 * (2 * D + 0.2)
                        m.lathe(
                            V3(s * (W + 0.20), 3.05, z),
                            [V2(0.012, 0), V2(0.020, 0.020), V2(0.007, 0.034), V2(0.013, 0.052), V2(0.0005, 0.075)], 6, .iron, c)
                    }
                }
            }
            for s in [Float(-1), 1] {
                m.turned(
                    V3(s * (W - 0.35), 3.67, 0),
                    eased(
                        [
                            V2(0.10, 0), V2(0.07, 0.04), V2(0.03, 0.08), V2(0.055, 0.14), V2(0.030, 0.20), V2(0.012, 0.26), V2(0.008, 0.40),
                            V2(0.0005, 0.46)
                        ], 0.008, 2), f ? 16 : 7, .iron, c)
                for (hx, hz) in [(Float(1), Float(1)), (1, -1)] {
                    m.bar(
                        curve(roof.dropFirst(9).map { V3(s * (W + $0.x) * hx, $0.y + 0.004, hz * (D + $0.x)) }, f ? 14 : 5), .iron, c, e: 2,
                        seg: f ? 8 : 4
                    ) { _ in V2(0.014, 0.014) }
                }
            }
            m.tube([V3(-W + 0.35, 3.70, 0), V3(W - 0.35, 3.70, 0)], 0.022, .iron, c, seg: f ? 10 : 5)
        }
    }
    /// advertising column: moulded base, three framed posters, crown with a ribbed dome
    static func column() -> Model {
        Kit.craft([14, 45, 240], shadow: 120) { m, l in
            let c = V3(0.016, 0.060, 0.042), f = l == 0, sg = [72, 30, 14][l], Y = V3(0, 1, 0)
            func E(_ p: [V2]) -> [V2] { f ? eased(p, 0.010, 2) : p }
            func Q(_ d: V3, _ r: Float, _ y: Float) -> V3 { V3(d.x * r, y, d.z * r) }
            func T(_ d: V3, _ s: V3, _ r: Float, _ o: Float, _ y: Float) -> V3 { V3(d.x * r + s.x * o, y, d.z * r + s.z * o) }
            m.turned(
                .zero,
                E([
                    V2(0.80, 0), V2(0.80, 0.09), V2(0.755, 0.115), V2(0.735, 0.15), V2(0.720, 0.42), V2(0.755, 0.45), V2(0.760, 0.49),
                    V2(0.715, 0.52), V2(0.700, 0.56)
                ]), sg, .iron, c, step: f ? 0.10 : 9, dirt: 1,
                f
                    ? { (a: Float, y: Float) -> Float in
                        let t: Float = a * 12
                        let q: Float = abs(t - floor(t) - 0.5)
                        return y > 0.17 && y < 0.40 && q < 0.42 ? -0.010 : 0
                    } : nil)
            m.lathe(V3(0, 0.56, 0), [V2(0.685, 0), V2(0.685, 2.36)], sg, .iron, c * 0.8)
            for k in 0..<3 {
                let a0 = (Float(k) + 0.045) / 3 * 2 * .pi, a1 = (Float(k) + 0.955) / 3 * 2 * .pi, n = f ? 20 : 8, u = Float(k) / 4
                for i in 0..<n {
                    let a = mix(a0, a1, Float(i) / Float(n)), b = mix(a0, a1, Float(i + 1) / Float(n)), R: Float = 0.690
                    func P(_ t: Float, _ y: Float) -> V3 { V3(sin(t) * R, y, cos(t) * R) }
                    let ua = u + 0.25 * Float(i) / Float(n), ub = u + 0.25 * Float(i + 1) / Float(n), am = (a + b) / 2
                    m.quad(
                        P(a, 0.66), P(b, 0.66), P(b, 2.84), P(a, 2.84), .poster, uv: (V2(ua, 1), V2(ub, 1), V2(ub, 0), V2(ua, 0)),
                        n: V3(sin(am), 0, cos(am)))
                }
                if l < 2 {
                    for y in [Float(0.63), 2.87] {
                        m.bar(
                            (0...n).map {
                                let t = mix(a0, a1, Float($0) / Float(n))
                                return V3(sin(t) * 0.695, y, cos(t) * 0.695)
                            }, .iron, c, e: 5, seg: f ? 8 : 4, side: Y
                        ) { _ in V2(0.030, 0.014) }
                    }
                    for t in [a0, a1] {
                        m.bar(
                            [V3(sin(t) * 0.695, 0.60, cos(t) * 0.695), V3(sin(t) * 0.695, 2.90, cos(t) * 0.695)], .iron, c, e: 5,
                            seg: f ? 8 : 4, side: V3(cos(t), 0, -sin(t))
                        ) { _ in V2(0.028, 0.014) }
                    }
                }
            }
            m.turned(
                V3(0, 2.92, 0),
                E([
                    V2(0.690, 0), V2(0.720, 0.02), V2(0.730, 0.06), V2(0.700, 0.09), V2(0.705, 0.22), V2(0.78, 0.27), V2(0.86, 0.30),
                    V2(0.90, 0.33), V2(0.90, 0.38), V2(0.84, 0.41), V2(0.70, 0.44)
                ]), sg, .iron, c)
            if l < 2 {
                for k in 0..<(f ? 12 : 6) {
                    let a = Float(k) / (f ? 12 : 6) * 2 * .pi, d = V3(cos(a), 0, sin(a)), t = V3(-sin(a), 0, cos(a))
                    m.bar(
                        curve([Q(d, 0.715, 3.02), Q(d, 0.755, 3.04), Q(d, 0.790, 3.12), Q(d, 0.855, 3.19)], f ? 8 : 3), .iron, c, e: 3,
                        seg: f ? 8 : 4, side: t
                    ) { q in V2(0.020, 0.016 + 0.014 * q) }
                    if f {
                        m.lathe(
                            Q(d, 0.87, 3.30),
                            [V2(0.030, 0), V2(0.036, 0.02), V2(0.016, 0.04), V2(0.026, 0.075), V2(0.010, 0.11), V2(0.0005, 0.15)], 10,
                            .iron, c)
                        let q = a + .pi / 12, e = V3(cos(q), 0, sin(q)), s = V3(-sin(q), 0, cos(q))
                        m.bar(
                            curve(
                                [
                                    T(e, s, 0.875, -0.19, 3.31), T(e, s, 0.885, -0.10, 3.36), T(e, s, 0.888, 0, 3.40),
                                    T(e, s, 0.885, 0.10, 3.36), T(e, s, 0.875, 0.19, 3.31)
                                ], 12), .iron, c, e: 2, seg: 6
                        ) { _ in V2(0.007, 0.009) }
                    }
                }
            }
            m.turned(
                V3(0, 3.34, 0),
                E([
                    V2(0.72, 0), V2(0.70, 0.06), V2(0.655, 0.22), V2(0.555, 0.42), V2(0.400, 0.60), V2(0.235, 0.72), V2(0.130, 0.77),
                    V2(0.120, 0.82), V2(0.150, 0.85), V2(0.150, 0.88), V2(0.085, 0.92), V2(0.055, 0.99), V2(0.075, 1.05), V2(0.090, 1.10),
                    V2(0.060, 1.16), V2(0.022, 1.20), V2(0.012, 1.34), V2(0.0005, 1.42)
                ]), sg, .iron, c, step: f ? 0.03 : 9,
                f
                    ? { (a: Float, y: Float) -> Float in
                        if y > 0.74 { return 0 }
                        let t: Float = a * 12
                        let q: Float = abs(t - floor(t) - 0.5) * 2
                        let odd: Float = floor(t).truncatingRemainder(dividingBy: 2) * 0.5
                        let sc: Float = abs(sin((y * 16 + odd) * .pi))
                        return 0.012 * smooth(0.86, 0.97, q) + 0.005 * sc
                    } : nil)
        }
    }
    /// steel hoop to lock bicycles to; its long side runs along z
    static func hoop(_ m: Mesh, _ l: Int) {
        let p = curve(
            [
                V3(0, -0.02, -0.36), V3(0, 0.50, -0.36), V3(0, 0.74, -0.29), V3(0, 0.79, -0.16), V3(0, 0.79, 0.16), V3(0, 0.74, 0.29),
                V3(0, 0.50, 0.36), V3(0, -0.02, 0.36)
            ], [36, 12, 7][l])
        m.tube(p, 0.024, .alloy, V3(0.50, 0.50, 0.50), seg: [14, 6, 4][l])
        if l == 0 {
            for z in [Float(-0.36), 0.36] {
                m.lathe(V3(0, 0, z), [V2(0.058, 0), V2(0.056, 0.005), V2(0.026, 0.007)], 18, .alloy, V3(0.45, 0.45, 0.45))
            }
        }
    }
    /// town bicycle, front towards +z, standing on y = 0. kind 0: step-through with basket, 1: diamond frame with rack, 2: slim with drop bars
    static func bicycle(_ kind: Int) -> Model { Kit.craft([8, 24, 70], shadow: 35) { bicycle($0, $1, kind) } }
    static func bicycle(_ m: Mesh, _ l: Int, _ kind: Int, go: Bool = false) {
        let f = l == 0, paint = [V3(0.030, 0.105, 0.075), V3(0.085, 0.012, 0.012), V3(0.40, 0.36, 0.28)][kind], st = V3(0.58, 0.58, 0.58),
            blk = V3(0.016, 0.016, 0.017), r: Float = 0.340, n = [44, 18, 9][l], s8 = [10, 5, 3][l]
        let R = V3(0, r, -0.525), F = V3(0, r, 0.525), bb = V3(0, 0.275, -0.085), seat = V3(0, 0.760, -0.235),
            hT = V3(0, kind == 0 ? 0.80 : 0.775, 0.335), hB = V3(0, 0.650, 0.375)
        func t(_ a: V3, _ b: V3, _ q: Float, _ mm: M = .iron, _ c: V3? = nil) { m.tube([a, b], q, mm, c ?? paint, seg: s8) }
        for (o, w) in [(R, Float(0)), (F, 1)] {
            func ring(_ q: Float) -> [V3] {
                (0...n).map {
                    let a = Float($0) / Float(n) * 2 * .pi
                    return o + V3(0, sin(a) * q, cos(a) * q)
                }
            }
            let tw: Float = kind == 2 ? 0.0125 : 0.018
            m.bar(ring(r - tw), .tyre, blk, e: 2, seg: s8, side: V3(1, 0, 0)) { _ in V2(tw, tw) }
            if l < 2 {
                m.bar(ring(r - tw * 2 - 0.006), .chrome, st * 0.9, e: 4, seg: f ? 6 : 4, side: V3(1, 0, 0)) { _ in V2(0.0105, 0.008) }
                let k = go ? 0 : (f ? 28 : 10)
                for i in 0..<k {
                    let a = Float(i) / Float(k) * 2 * .pi, h = a + (i % 2 == 0 ? 0.45 : -0.45), x: Float = i % 4 < 2 ? 0.024 : -0.024
                    m.tube(
                        [o + V3(x, sin(h) * 0.018, cos(h) * 0.018), o + V3(0, sin(a) * (r - 0.045), cos(a) * (r - 0.045))],
                        f ? 0.0011 : 0.0016, .chrome, st * 0.8, seg: 3)
                }
                m.tube(
                    [o - V3(0.050, 0, 0), o - V3(0.018, 0, 0), o + V3(0.018, 0, 0), o + V3(0.050, 0, 0)], f ? 0.013 : 0.016, .chrome, st,
                    seg: s8)
            } else {
                m.band2(o, r - tw * 2 - 0.014, r - tw * 2 + 0.004, n, .chrome, st * 0.9)
                m.beam(o - V3(0.05, 0, 0), o + V3(0.05, 0, 0), 0.030, .chrome, st)
                if !go { for p in ring(r - tw * 2 - 0.006).dropLast() { m.beam(o, p, 0.003, .chrome, st * 0.8) } }
            }
            if kind != 2 && l < 2 {
                let q = r + 0.022, a0: Float = w == 0 ? 0.30 : 0.55, a1: Float = w == 0 ? 3.55 : 3.15
                m.bar(
                    (0...(f ? 26 : 9)).map {
                        let a = mix(a0, a1, Float($0) / (f ? 26 : 9))
                        return o + V3(0, sin(a) * q, cos(a) * q)
                    }, .iron, kind == 0 ? paint : blk * 1.4, e: 3, seg: f ? 8 : 4, side: V3(1, 0, 0)
                ) { _ in V2(0.027, 0.0035) }
            }
        }
        t(seat, bb, 0.0145)
        t(hT + V3(0, 0.02, -0.007), hB - V3(0, 0.02, -0.007), 0.0185)
        if kind == 0 {
            m.tube(curve([hB + V3(0, 0.015, -0.01), V3(0, 0.47, 0.20), V3(0, 0.325, 0.02), bb], 10), 0.018, .iron, paint, seg: s8)
            m.tube(
                curve([hT - V3(0, 0.03, 0.01), V3(0, 0.58, 0.16), V3(0, 0.47, -0.02), V3(0, 0.45, -0.142)], 10), 0.0135, .iron, paint,
                seg: s8)
        } else {
            t(hB + V3(0, 0.02, -0.006), bb, 0.0165)
            t(hT - V3(0, 0.02, 0.008), seat - V3(0, 0.03, -0.01), 0.014)
        }
        for x in [Float(-1), 1] {
            t(bb + V3(x * 0.022, 0, -0.02), R + V3(x * 0.052, 0, 0), 0.0095)
            t(seat + V3(x * 0.012, -0.035, 0), R + V3(x * 0.052, 0, 0), 0.0075)
            m.tube(
                curve(
                    [
                        hB + V3(x * 0.030, -0.030, 0.008), hB + V3(x * 0.045, -0.12, 0.035), F + V3(x * 0.050, 0.06, -0.02),
                        F + V3(x * 0.050, 0, 0)
                    ], f ? 8 : 3), 0.0100, .iron, paint, seg: s8)
        }
        m.soft(hB + V3(0, -0.032, 0.008), V3(0.040, 0.012, 0.014), f ? 0.005 : 0, .iron, paint)
        // saddle, bars, cranks, chain
        t(seat, seat + V3(0, 0.135, -0.035), 0.0125, .chrome, st)
        let S = seat + V3(0, 0.150, -0.035)
        m.weave(
            (0...8).map { i in
                let u = Float(i) / 8, z = mix(-0.115, 0.150, u), w = mix(0.075, 0.018, smooth(0.15, 0.75, u)) * (i == 0 ? 0.6 : 1),
                    y = 0.012 * cos(u * 5) - 0.008
                return (0..<10).map { j in
                    let a = Float(j) / 10 * 2 * .pi
                    return S + V3(cos(a) * w, y + sin(a) * (sin(a) > 0 ? 0.020 : 0.030), z)
                }
            }, .leather, wrap: true, uv: { V2(Float($1) / 10 * 0.2, Float($0) * 0.03) }
        ) { _, _ in (kind == 1 ? V3(0.12, 0.055, 0.022) : blk, 1) }
        let stem = hT + V3(0, 0.075, -0.026), H = stem + V3(0, 0.02, kind == 2 ? 0.09 : 0.035)
        t(hT, stem, 0.011, .chrome, st)
        t(stem, H, 0.011, .chrome, st)
        for x in [Float(-1), 1] {
            let P: [V3] =
                kind == 2
                ? [
                    H, H + V3(x * 0.17, 0.005, 0.0), H + V3(x * 0.205, 0.0, 0.06), H + V3(x * 0.205, -0.07, 0.085),
                    H + V3(x * 0.205, -0.135, 0.02), H + V3(x * 0.205, -0.135, -0.07)
                ] : [H, H + V3(x * 0.10, 0.035, 0.01), H + V3(x * 0.235, 0.050, -0.04), H + V3(x * 0.285, 0.040, -0.17)]
            m.tube(curve(P, f ? 14 : 5), 0.0108, .chrome, st, seg: s8)
            let e = P[P.count - 1], d = simd_normalize(e - P[P.count - 2])
            m.tube([e - d * 0.10, e + d * 0.006], 0.0155, .rubber, kind == 1 ? V3(0.12, 0.055, 0.022) : blk, seg: s8)
            if f {
                m.tube(
                    curve(
                        [
                            e - d * 0.125 + V3(0, 0, 0.012), e - d * 0.10 + V3(-x * 0.02, -0.018, 0.045),
                            e - d * 0.02 + V3(-x * 0.02, -0.020, 0.048)
                        ], 6), 0.0045, .chrome, st, seg: 6)
                m.tube(
                    curve(
                        [e - d * 0.125 + V3(0, 0, 0.02), H + V3(x * 0.12, 0.06, 0.12), hT + V3(x * 0.03, 0.0, 0.06), hB + V3(0, 0, 0.03)],
                        14), 0.0025, .rubber, blk, seg: 5)
            }
        }
        if l < 2 {
            let cr = bb + V3(0.052, 0, 0)
            m.band2(cr, 0.074, 0.088, f ? 30 : 12, .chrome, st * 0.8)
            for k in 0..<(go ? 0 : 5) {
                let a = Float(k) / 5 * 2 * .pi
                t(cr, cr + V3(0, sin(a) * 0.078, cos(a) * 0.078), 0.005, .chrome, st * 0.8)
            }
            for (x, a) in go ? [] : [(Float(0.066), Float(0.5)), (-0.060, 0.5 + .pi)] {
                let e = bb + V3(x, sin(a) * 0.168, cos(a) * 0.168)
                t(bb + V3(x, 0, 0), e, 0.0085, .chrome, st)
                m.soft(e + V3(x > 0 ? 0.045 : -0.045, 0, 0), V3(0.038, 0.009, 0.034), 0.004, .rubber, blk)
            }
            m.bar([cr + V3(0, 0.083, 0), R + V3(0.052, 0.034, 0)], .iron, V3(0.10, 0.08, 0.06), e: 4, seg: 4) { _ in V2(0.0035, 0.004) }
            m.bar([cr - V3(0, 0.083, 0), R + V3(0.052, -0.034, 0)], .iron, V3(0.10, 0.08, 0.06), e: 4, seg: 4) { _ in V2(0.0035, 0.004) }
            m.band2(R + V3(0.050, 0, 0), 0.012, 0.036, 12, .iron, V3(0.14, 0.12, 0.10))
        }
        if l < 2 && kind != 2 {
            for x in [Float(-1), 1] {
                t(V3(x * 0.055, 0.735, -0.72), V3(x * 0.055, 0.735, -0.33), 0.0055)
                t(V3(x * 0.055, 0.735, -0.66), R + V3(x * 0.058, 0.01, 0), 0.0045)
            }
            for k in 0..<4 {
                let z = -0.71 + Float(k) * 0.115
                t(V3(-0.055, 0.735, z), V3(0.055, 0.735, z), 0.0045)
            }
            m.pill(V3(0, 0.715, -0.735), V3(0.028, 0.020, 0.012), .lens, V3(0.35, 0.010, 0.008), n: 3, seg: f ? 10 : 6)
        }
        if l < 2 {
            m.pill(H + V3(0, -0.055, 0.075), V3(0.030, 0.030, 0.026), .chrome, st * 0.8, n: 2.4, seg: f ? 14 : 7)
            m.pill(H + V3(0, -0.055, 0.098), V3(0.025, 0.025, 0.008), .lens, V3(0.55, 0.55, 0.50), n: 2, seg: f ? 12 : 6)
        }
        if kind == 0 {
            let B = V3(0, 0.80, 0.545), wk = V3(0.30, 0.185, 0.080)
            let rw = f ? 7 : 3
            for k in 0...rw {
                let q = Float(k) / Float(rw), w = mix(0.120, 0.165, q), d = mix(0.085, 0.120, q), y = -0.10 + q * 0.21
                m.bar(
                    (0...(f ? 28 : 10)).map {
                        let a = Float($0) / (f ? 28 : 10) * 2 * .pi
                        func sp(_ x: Float) -> Float { (x < 0 ? -1 : 1) * pow(abs(x), 0.45) }
                        return B + V3(sp(cos(a)) * w, y, sp(sin(a)) * d)
                    }, .wood, wk * (k % 2 == 0 ? 1 : 0.8), e: 2, seg: f ? 6 : 4, side: V3(0, 1, 0)
                ) { _ in V2(k == rw ? 0.012 : (f ? 0.010 : 0.030), 0.006) }
            }
            m.soft(B + V3(0, -0.10, 0), V3(0.115, 0.006, 0.080), 0, .wood, wk * 0.7)
            if f {
                for k in 0..<22 {
                    let a = Float(k) / 22 * 2 * .pi
                    func sp(_ x: Float) -> Float { (x < 0 ? -1 : 1) * pow(abs(x), 0.45) }
                    m.tube(
                        [B + V3(sp(cos(a)) * 0.122, -0.10, sp(sin(a)) * 0.087), B + V3(sp(cos(a)) * 0.166, 0.11, sp(sin(a)) * 0.121)],
                        0.0045, .wood, wk * 0.75, seg: 5)
                }
            }
        }
        if f {
            m.tube(
                curve(
                    [V3(0.03, 0.50, -0.17), V3(0.07, 0.42, -0.26), V3(0.02, 0.36, -0.34), V3(-0.07, 0.42, -0.26), V3(0.03, 0.50, -0.17)], 18
                ), 0.009, .rubber, [V3(0.05, 0.05, 0.05), V3(0.02, 0.06, 0.16), V3(0.05, 0.05, 0.05)][kind], seg: 7)
        }
    }
    static func hoopModel() -> Model { Kit.craft([10, 28, 70], shadow: 35) { hoop($0, $1) } }
    /// steel crowd barrier, 2.3 m long along x
    static func barrier() -> Model {
        Kit.craft([10, 32, 100], shadow: 40) { m, l in
            let g = V3(0.44, 0.45, 0.46), s = [12, 5, 4][l], r: Float = 0.019
            let ck = [8, 4, 2][l],
                left: [V3] = (0...ck).map {
                    let a = Float($0) / Float(ck) * .pi / 2
                    return V3(-0.99 - 0.14 * cos(a), 0.96 + 0.14 * sin(a), 0)
                },
                right: [V3] = left.reversed().map { V3(-$0.x, $0.y, 0) }
            m.tube([V3(-1.13, 0.10, 0)] + left + right + [V3(1.13, 0.10, 0)], r, .alloy, g, seg: s)
            m.tube([V3(-1.13, 0.22, 0), V3(1.13, 0.22, 0)], r * 0.8, .alloy, g, seg: s)
            let n = l == 2 ? 9 : 17
            for k in 1..<n {
                let x = -1.13 + 2.26 * Float(k) / Float(n)
                m.tube([V3(x, 0.22, 0), V3(x, 1.10, 0)], l == 0 ? 0.0070 : 0.009, .alloy, g * 0.95, seg: l == 0 ? 7 : 3)
            }
            for x in [Float(-0.85), 0.85] {
                m.tube(
                    curve(
                        [
                            V3(x, 0.02, -0.30), V3(x, 0.05, -0.27), V3(x, 0.20, -0.02), V3(x, 0.20, 0.02), V3(x, 0.05, 0.27),
                            V3(x, 0.02, 0.30)
                        ], [12, 5, 3][l]), r * 0.85, .alloy, g, seg: s)
            }
            m.soft(V3(0, 0.72, 0.014), V3(0.22, 0.13, 0.002), 0, .alloy, g)
            m.card(V3(0, 0.72, 0.0165), V3(0.215, 0, 0), V3(0, 0.125, 0), .plain, (0, 0, 1, 1), V3(0.62, 0.60, 0.55))
            m.card(V3(0, 0.72, 0.0172), V3(0.215, 0, 0), V3(0, 0.04, 0), .flat, (0, 0, 1, 1), V3(0.50, 0.03, 0.02))
        }
    }
    /// striped cone
    static func cone() -> Model {
        Kit.craft([9, 26, 70], shadow: 25) { m, l in
            let o = V3(0.62, 0.10, 0.018), w = V3(0.70, 0.69, 0.66), n = [28, 10, 6][l]
            m.soft(V3(0, 0.017, 0), V3(0.19, 0.017, 0.19), l == 0 ? 0.008 : 0, .vinyl, o * 0.8)
            func R(_ y: Float) -> Float { mix(0.138, 0.026, y / 0.70) }
            let ys: [Float] = [0.034, 0.22, 0.34, 0.46, 0.55, 0.70]
            for i in 0..<5 { m.lathe(.zero, [V2(R(ys[i]), ys[i]), V2(R(ys[i + 1]), ys[i + 1])], n, .vinyl, i % 2 == 1 ? w : o) }
            m.lathe(.zero, [V2(0.026, 0.70), V2(0.020, 0.706), V2(0.0005, 0.700)], n, .vinyl, o * 0.6)
        }
    }
}
extension Mesh {
    /// flat ring facing +x and -x
    func band2(_ c: V3, _ r0: Float, _ r1: Float, _ n: Int, _ m: M, _ col: V3) {
        for i in 0..<n {
            let a = Float(i) / Float(n) * 2 * .pi, b = Float(i + 1) / Float(n) * 2 * .pi
            func P(_ r: Float, _ t: Float, _ x: Float) -> V3 { c + V3(x, sin(t) * r, cos(t) * r) }
            for x in [Float(0.0015), -0.0015] {
                quad(P(r0, a, x), P(r1, a, x), P(r1, b, x), P(r0, b, x), m, col, n: V3(x > 0 ? 1 : -1, 0, 0))
            }
        }
    }
    /// adds another mesh, turned round the upright axis
    func join(_ o: Mesh, _ yaw: Float, _ at: V3 = .zero, lean: Float = 0) {
        let q = simd_quatf(angle: lean, axis: V3(0, 0, 1)) * simd_quatf(angle: yaw, axis: V3(0, 1, 0)), b = UInt32(v.count)
        for var x in o.v {
            let p = at + q.act(V3(x.px, x.py, x.pz)), n = q.act(V3(x.nx, x.ny, x.nz))
            x.px = p.x
            x.py = p.y
            x.pz = p.z
            x.nx = n.x
            x.ny = n.y
            x.nz = n.z
            v.append(x)
        }
        for (k, l) in o.idx.enumerated() { idx[k] += l.map { $0 + b } }
    }
}

extension Craft {
    /// café parasol: eight sewn panels hanging between their ribs, a vented top, a scalloped edge with piping, a turned pole in a cast foot
    static func parasol() -> Model {
        Kit.craft([9, 30, 120], shadow: 60) { m, l in
            let R: Float = 1.48, H: Float = 2.66, drop: Float = 0.50, red = V3(0.215, 0.020, 0.024), cream = V3(0.62, 0.56, 0.44),
                wood = V3(0.40, 0.255, 0.125), nu = l == 0 ? 8 : l == 1 ? 4 : 1, nt = l == 0 ? 6 : l == 1 ? 3 : 1, n8 = 8
            func rib(_ k: Int, _ t: Float, _ r: Float, _ y: Float) -> V3 {
                let a = Float(k) * .pi / 4 + .pi / 8
                return V3(cos(a) * r * t, y - drop * (r / R) * pow(t, 1.18), sin(a) * r * t)
            }
            func skin(_ k: Int, _ u: Float, _ t: Float, _ r: Float, _ y: Float) -> V3 {
                let p = mix(rib(k, t, r, y), rib(k + 1, t, r, y), t: u), s = u * (1 - u) * 4
                return p - V3(0, 0.045 * s * t * r / R, 0) - V3(p.x, 0, p.z) * (0.030 * s)
            }
            /// a sheet of cloth seen from both sides
            func cloth(_ g: [[V3]], _ c: V3, _ inner: V3) {
                let A = g.count - 1, B = g[0].count - 1
                for side in [Float(1), -1] {
                    var id: [[UInt32]] = []
                    for i in 0...A {
                        var row: [UInt32] = []
                        for j in 0...B {
                            let e = g[min(i + 1, A)][j] - g[max(i - 1, 0)][j], f = g[i][min(j + 1, B)] - g[i][max(j - 1, 0)]
                            var n = simd_cross(f, e)
                            let q = simd_length(n)
                            n = q > 1e-7 ? n / q : V3(0, 1, 0)
                            if simd_dot(n, V3(g[i][j].x, 1.2, g[i][j].z)) < 0 { n = -n }
                            row.append(
                                m.add(
                                    g[i][j] - n * (side < 0 ? 0.0025 : 0), n * side, V2(Float(j) / Float(B) * 1.1, Float(i) * 0.25),
                                    side > 0 ? c : inner))
                        }
                        id.append(row)
                    }
                    for i in 0..<A {
                        for j in 0..<B {
                            let P = g[i][j], Q = g[i + 1][j + 1], S = g[i][j + 1], T = g[i + 1][j], w = simd_cross(Q - P, S - T),
                                up = simd_dot(w, V3(P.x + Q.x, 1.2, P.z + Q.z)) * side > 0
                            let q = [id[i][j], id[i + 1][j], id[i + 1][j + 1], id[i][j + 1]], cw = simd_dot(simd_cross(T - P, Q - P), w) > 0
                            if up == cw {
                                m.tri(q[0], q[1], q[2], .canvas)
                                m.tri(q[0], q[2], q[3], .canvas)
                            } else {
                                m.tri(q[0], q[2], q[1], .canvas)
                                m.tri(q[0], q[3], q[2], .canvas)
                            }
                        }
                    }
                }
            }
            for k in 0..<n8 {
                let us = (0...nu).map { Float($0) / Float(nu) }
                cloth((0...nt).map { i in us.map { skin(k, $0, 0.10 + 0.90 * Float(i) / Float(nt), R, H) } }, red, red * 0.62)
                func hem(_ d: Float) -> [V3] {
                    us.map { u in
                        let e = skin(k, u, 1, R, H), o = simd_normalize(V3(e.x, 0, e.z)), w = sin(u * .pi * 4 + Float(k) * 1.7) * 0.012
                        return e + o * (d * 0.10 + w * d / 0.16) - V3(0, d * (0.88 + 0.12 * abs(sin(u * .pi * 2))), 0)
                    }
                }
                cloth(l == 2 ? [hem(0), hem(0.16)] : [hem(0), hem(0.07), hem(0.142)], red, red * 0.62)
                if l < 2 { cloth([hem(0.142), hem(0.160)], cream, cream * 0.7) }
                cloth([0.02, 1].map { t in us.map { skin(k, $0, t, 0.30, H + 0.075) } }, red, red * 0.6)
                if l < 2 {
                    let a = rib(k, 0.03, R, H) - V3(0, 0.016, 0), b = rib(k, 0.5, R, H) - V3(0, 0.016, 0),
                        c = rib(k, 0.985, R, H) - V3(0, 0.014, 0)
                    m.tube([a, b, c], 0.0075, .wood, wood, seg: l == 0 ? 6 : 4)
                    m.tube(
                        [V3(0, H - 0.62, 0) + simd_normalize(V3(b.x, 0, b.z)) * 0.045, b - V3(0, 0.006, 0)], 0.0065, .wood, wood * 0.9,
                        seg: l == 0 ? 6 : 4)
                }
            }
            let sg = l == 0 ? 18 : l == 1 ? 10 : 5
            m.lathe(
                V3(0, 0, 0),
                [
                    V2(0.285, 0), V2(0.290, 0.018), V2(0.278, 0.034), V2(0.215, 0.050), V2(0.080, 0.064), V2(0.046, 0.082), V2(0.040, 0.30),
                    V2(0.036, 0.312)
                ], sg + 6, .iron, V3(0.026, 0.028, 0.028))
            m.lathe(
                V3(0, 0.05, 0),
                [V2(0.0235, 0), V2(0.0235, 2.55), V2(0.021, 2.66), V2(0.012, 2.70), V2(0.018, 2.735), V2(0.012, 2.765), V2(0.001, 2.775)],
                sg, .wood, wood)
            if l < 2 {
                m.lathe(
                    V3(0, 1.18, 0), [V2(0.0245, 0), V2(0.0285, 0.004), V2(0.0285, 0.070), V2(0.0245, 0.074)], sg, .chrome,
                    V3(0.50, 0.40, 0.20))
                m.lathe(V3(0, H - 0.66, 0), [V2(0.024, 0), V2(0.046, 0.008), V2(0.046, 0.050), V2(0.024, 0.058)], sg, .wood, wood * 0.8)
                m.tube(
                    [V3(0.030, 0.27, 0), V3(0.062, 0.27, 0), V3(0.070, 0.27, 0.012), V3(0.070, 0.27, 0.030)], 0.006, .iron,
                    V3(0.03, 0.03, 0.03), seg: 6)
            }
        }
    }
}

extension Craft {
    /// things people drop, standing upright: 0 paper cup with a lid, 1 drink can, 2 wine bottle, 3 crumpled paper
    static func scrap(_ k: Int) -> Model {
        Kit.craft([6, 16, 40], shadow: 14) { m, l in
            let sg = [20, 10, 6][l]
            switch k {
            case 0:
                let c = V3(0.55, 0.50, 0.42)
                m.lathe(V3(0, 0, 0), [V2(0.001, 0.004), V2(0.027, 0.004), V2(0.028, 0), V2(0.0385, 0.088)], sg, .flat, c)
                m.lathe(V3(0, 0.030, 0), [V2(0.0318, 0), V2(0.0360, 0.036)], sg, .flat, V3(0.20, 0.090, 0.040))
                m.lathe(
                    V3(0, 0.086, 0),
                    [
                        V2(0.0385, 0), V2(0.0405, 0.002), V2(0.0405, 0.007), V2(0.0365, 0.010), V2(0.0345, 0.018), V2(0.0325, 0.018),
                        V2(0.030, 0.013), V2(0.001, 0.013)
                    ], sg, .vinyl, V3(0.025, 0.023, 0.022))
            case 1:
                let c = V3(0.05, 0.16, 0.30)
                m.lathe(
                    V3(0, 0, 0), [V2(0.001, 0.008), V2(0.020, 0.006), V2(0.025, 0), V2(0.0325, 0.012)], sg, .chrome, V3(0.6, 0.6, 0.61))
                m.lathe(V3(0, 0.012, 0), [V2(0.0325, 0), V2(0.0325, 0.030)], sg, .paint, c)
                m.lathe(V3(0, 0.042, 0), [V2(0.0326, 0), V2(0.0326, 0.022)], sg, .paint, V3(0.62, 0.60, 0.55))
                m.lathe(V3(0, 0.064, 0), [V2(0.0325, 0), V2(0.0325, 0.038)], sg, .paint, c)
                m.lathe(
                    V3(0, 0.102, 0),
                    [V2(0.0325, 0), V2(0.0265, 0.011), V2(0.0265, 0.014), V2(0.0245, 0.014), V2(0.024, 0.010), V2(0.001, 0.010)], sg,
                    .chrome, V3(0.6, 0.6, 0.61))
            case 2:
                let c = V3(0.010, 0.030, 0.012)
                m.lathe(
                    V3(0, 0, 0),
                    eased(
                        [
                            V2(0.001, 0.010), V2(0.030, 0.002), V2(0.0375, 0.006), V2(0.0378, 0.185), V2(0.032, 0.215), V2(0.0150, 0.245),
                            V2(0.0138, 0.300), V2(0.0155, 0.301), V2(0.0155, 0.312), V2(0.010, 0.314), V2(0.009, 0.300)
                        ], 0.010), sg, .lens, c)
                m.lathe(V3(0, 0.060, 0), [V2(0.0384, 0), V2(0.0384, 0.085)], sg, .flat, V3(0.56, 0.51, 0.40))
            default:
                var g = RNG(77)
                let r = (0..<9).map { _ in (0..<12).map { _ in g.r(0.72, 1.12) } }
                m.weave(
                    (0..<9).map { i in
                        (0..<12).map { j in
                            let a = Float(i) / 8 * .pi, b = Float(j) / 12 * 2 * .pi, q = 0.040 * (i == 0 || i == 8 ? 0.8 : r[i][j])
                            return V3(sin(a) * cos(b) * q * 1.2, 0.030 - cos(a) * q * 0.85, -sin(a) * sin(b) * q)
                        }
                    }, .flat, wrap: true, uv: { _, _ in V2(0, 0) }
                ) { i, j in (V3(0.60, 0.585, 0.54) * r[i][j], r[i][j] * 0.9) }
            }
        }
    }
}

extension Craft {
    /// a delivery man's hand truck, standing on its plate, handles leaning back
    static func trolley() -> Model {
        Kit.craft([9, 26, 70], shadow: 25) { m, l in
            let sg = [10, 6, 4][l], c = V3(0.030, 0.085, 0.24), n = [14, 7, 4][l]
            for s in [Float(-1), 1] {
                m.tube(
                    curve(
                        [
                            V3(s * 0.155, 0.02, 0.0), V3(s * 0.155, 0.35, -0.030), V3(s * 0.155, 0.95, -0.085), V3(s * 0.150, 1.10, -0.120),
                            V3(s * 0.135, 1.17, -0.205), V3(s * 0.130, 1.18, -0.255)
                        ], n), 0.0135, .paint, c, seg: sg)
                m.tube([V3(s * 0.130, 1.18, -0.240), V3(s * 0.129, 1.182, -0.345)], 0.0175, .vinyl, V3(0.018, 0.018, 0.018), seg: sg)
                m.tube([V3(s * 0.155, 0.30, -0.026), V3(s * 0.165, 0.135, -0.140)], 0.0090, .paint, c, seg: sg)
                if l < 2 { m.pill(V3(s * 0.155, 0.02, 0.0), V3(0.017, 0.022, 0.017), .chrome, V3(0.35, 0.35, 0.36), n: 3, seg: 8) }
                let o = V3(s * 0.215, 0.130, -0.150), q = simd_quatf(angle: -s * .pi / 2, axis: V3(0, 0, 1)), w = Mesh()
                w.lathe(
                    V3(0, -0.024, 0),
                    [
                        V2(0.078, 0), V2(0.112, 0.001), V2(0.126, 0.010), V2(0.130, 0.024), V2(0.126, 0.038), V2(0.112, 0.047),
                        V2(0.078, 0.048)
                    ], [28, 14, 8][l], .rubber, V3(0.024, 0.024, 0.024))
                w.lathe(
                    V3(0, -0.020, 0),
                    [
                        V2(0.001, 0.008), V2(0.024, 0.006), V2(0.028, 0.012), V2(0.070, 0.016), V2(0.080, 0.004), V2(0.080, 0.036),
                        V2(0.070, 0.026), V2(0.028, 0.030), V2(0.024, 0.036), V2(0.001, 0.034)
                    ], [24, 12, 8][l], .paint, V3(0.42, 0.42, 0.42))
                m.append(w, translationOf(o) * simd_float4x4(q))
            }
            m.tube([V3(-0.235, 0.130, -0.150), V3(0.235, 0.130, -0.150)], 0.0095, .chrome, V3(0.40, 0.40, 0.41), seg: sg)
            for (y, z) in [(Float(0.22), Float(-0.020)), (0.52, -0.047), (0.80, -0.072), (1.03, -0.100)] {
                m.tube(
                    l == 0
                        ? curve([V3(-0.155, y, z), V3(-0.08, y, z - 0.030), V3(0.08, y, z - 0.030), V3(0.155, y, z)], 8)
                        : [V3(-0.155, y, z), V3(0.155, y, z)], 0.0100, .paint, c, seg: sg)
            }
            m.soft(V3(0, 0.010, 0.095), V3(0.190, 0.0045, 0.105), 0.002, .paint, c * 0.75)
            m.soft(V3(0, 0.055, -0.004), V3(0.175, 0.045, 0.004), 0.002, .paint, c * 0.85)
        }
    }
    private static func translationOf(_ o: V3) -> simd_float4x4 {
        var t = matrix_identity_float4x4
        t.columns.3 = V4(o, 1)
        return t
    }
}

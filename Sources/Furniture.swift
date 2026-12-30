import Foundation
import simd

extension Mesh {
    /// a round tube along a path
    func tube(_ p: [V3], _ r: Float, _ m: M, _ c: V3, seg: Int = 10) { bar(p, m, c, e: 2, seg: seg) { _ in V2(r, r) } }
    /// a box whose edges are eased by r, shaded smoothly round the corners
    func soft(_ c: V3, _ h: V3, _ r: Float, _ m: M, _ col: V3, yaw: Float = 0, pitch: Float = 0, bottom: Bool = true) {
        let q = simd_quatf(angle: yaw, axis: V3(0, 1, 0)) * simd_quatf(angle: pitch, axis: V3(1, 0, 0))
        var id = [[UInt32]](repeating: [0, 0, 0], count: 8), ps = [[V3]](repeating: [.zero, .zero, .zero], count: 8)
        for k in 0..<8 {
            let s = V3(k & 1 == 0 ? -1 : 1, k & 2 == 0 ? -1 : 1, k & 4 == 0 ? -1 : 1)
            for a in 0..<3 {
                var p = s * (h - V3(r, r, r))
                p[a] = s[a] * h[a]
                var n = V3(0, 0, 0)
                n[a] = s[a]
                let uv = a == 0 ? V2(p.z, -p.y) : (a == 1 ? V2(p.x, p.z) : V2(p.x, -p.y))
                ps[k][a] = p
                id[k][a] = add(c + q.act(p), q.act(n), uv, col)
            }
        }
        func f(_ v: [(Int, Int)]) {
            let P = v.map { ps[$0.0][$0.1] }, mid = P.reduce(V3(0, 0, 0), +), i = v.map { id[$0.0][$0.1] },
                g = simd_dot(simd_cross(P[1] - P[0], P[2] - P[0]), mid) > 0
            for t in 1..<(v.count - 1) { if g { tri(i[0], i[t], i[t + 1], m) } else { tri(i[0], i[t + 1], i[t], m) } }
        }
        for a in 0..<3 {
            let b = (a + 1) % 3, d = (a + 2) % 3, B = 1 << b, D = 1 << d, A = 1 << a
            for s in [0, A] where bottom || a != 1 || s != 0 { f([(s, a), (s | B, a), (s | B | D, a), (s | D, a)]) }
            if r > 0 { for s in [0, B, D, B | D] { f([(s, b), (s | A, b), (s | A, d), (s, d)]) } }
        }
        if r > 0 { for k in 0..<8 { f([(k, 0), (k, 1), (k, 2)]) } }
    }
    /// a flat picture; o is its middle, x and y its half axes, uv the part of the sheet it shows
    func card(_ o: V3, _ x: V3, _ y: V3, _ m: M, _ uv: (Float, Float, Float, Float), _ col: V3 = V3(1, 1, 1), both: Bool = false) {
        let t = (V2(uv.0, uv.3), V2(uv.2, uv.3), V2(uv.2, uv.1), V2(uv.0, uv.1))
        quad(o - x - y, o + x - y, o + x + y, o - x + y, m, col, uv: t)
        if both { quad(o + x - y, o - x - y, o - x + y, o + x + y, m, col, uv: (t.1, t.0, t.3, t.2)) }
    }
}

/// Street furniture for close view. Everything stands on y = 0 and faces +z unless it says otherwise.
extension Craft {
    static let green = V3(0.016, 0.052, 0.036), mast = V3(0.030, 0.036, 0.036), galv = V3(0.42, 0.43, 0.44),
        enamel = V3(0.012, 0.040, 0.120)
    /// part of the drawn sheet: x, y, w, h in 2048ths
    static func cut(_ x: Float, _ y: Float, _ w: Float, _ h: Float) -> (Float, Float, Float, Float) {
        ((x + 2) / 2048, (y + 2) / 2048, (x + w - 2) / 2048, (y + h - 2) / 2048)
    }

    // MARK: lights
    /// traffic light. y = 0 is the road, the pavement starts at 0.16; the lit discs are added by the game at 2.45, 2.75 and 3.05, 0.25 in front of the post
    static func signal() -> Model {
        Kit.craft([14, 45, 200], shadow: 70) { m, l in
            let c = mast, f = l == 0, sg = [24, 10, 5][l], Z = V3(0, 0, 1), blk = V3(0.024, 0.025, 0.026)
            if l == 2 {
                m.lathe(V3(0, 0.12, 0), [V2(0.10, 0), V2(0.07, 0.9), V2(0.05, 3.2), V2(0, 3.24)], 5, .iron, c)
                m.box(V3(0, 2.75, 0.155), V3(0.30, 0.98, 0.18), .iron, blk)
                return
            }
            var p: [V2] = [
                V2(0.165, 0.10), V2(0.165, 0.178), V2(0.140, 0.190), V2(0.105, 0.205), V2(0.092, 0.26), V2(0.088, 1.02), V2(0.100, 1.035),
                V2(0.103, 1.055), V2(0.094, 1.075), V2(0.064, 1.10), V2(0.056, 1.16), V2(0.053, 3.34), V2(0.062, 3.352), V2(0.062, 3.372),
                V2(0.050, 3.386), V2(0.040, 3.40), V2(0.044, 3.425), V2(0.030, 3.455), V2(0.0005, 3.468)
            ]
            if f { p = eased(p, 0.006, 2) }
            m.turned(.zero, p, sg, .iron, c, step: f ? 0.16 : 9, dirt: 1)
            if f {
                for k in 0..<4 {
                    let a = (Float(k) + 0.5) * .pi / 2
                    m.pill(V3(cos(a) * 0.140, 0.193, sin(a) * 0.140), V3(0.011, 0.009, 0.011), .chrome, V3(0.32, 0.31, 0.30), n: 5, seg: 6)
                }
                m.soft(V3(0, 0.62, 0.087), V3(0.038, 0.115, 0.006), 0.004, .iron, c * 1.12)
                for y in [Float(0.525), 0.715] {
                    m.pill(V3(0, y, 0.094), V3(0.006, 0.006, 0.003), .chrome, V3(0.3, 0.3, 0.3), n: 2, seg: 6)
                }
            }
            // head: housing, three lenses under deep visors, backing board with a pale rim
            m.soft(V3(0, 2.75, 0.145), V3(0.136, 0.470, 0.080), f ? 0.018 : 0, .iron, blk)
            m.soft(V3(0, 2.75, 0.198), V3(0.205, 0.560, 0.006), f ? 0.004 : 0, .iron, blk * 1.2)
            if f {
                for (a, b, w, h) in [
                    (Float(0), Float(0.552), Float(0.205), Float(0.008)), (0, -0.552, 0.205, 0.008), (0.197, 0, 0.008, 0.544),
                    (-0.197, 0, 0.008, 0.544)
                ] { m.card(V3(a, 2.75 + b, 0.2052), V3(w, 0, 0), V3(0, h, 0), .iron, (0, 0, 1, 1), V3(0.50, 0.50, 0.48)) }
                for y in [Float(2.36), 3.14] {
                    m.tube([V3(0, y, 0.03), V3(0, y, 0.09)], 0.018, .iron, c, seg: 8)
                    m.lathe(V3(0, y - 0.022, 0), [V2(0.063, 0), V2(0.063, 0.044)], 16, .iron, c)
                }
                m.tube(curve([V3(0.03, 3.20, 0.075), V3(0.05, 3.36, 0.06), V3(0.02, 3.40, 0.02)], 8), 0.007, .rubber, blk, seg: 6)
            }
            for (k, y) in [Float(3.05), 2.75, 2.45].enumerated() {
                let g = [V3(0.055, 0.006, 0.005), V3(0.070, 0.030, 0.004), V3(0.005, 0.045, 0.028)][k], n = f ? 22 : 10
                m.band(V2(0, y), 0.100, 0.122, 0, 2 * .pi, 0.218, n, .iron, blk * 1.3, depth: 0.018)
                m.pill(V3(0, y, 0.214), V3(0.101, 0.101, 0.016), .lens, g, n: 2, seg: f ? 18 : 10)
                for i in 0..<n {
                    let a = -0.42 + Float(i) / Float(n) * (.pi + 0.84), b = -0.42 + Float(i + 1) / Float(n) * (.pi + 0.84)
                    func e(_ t: Float) -> Float { 0.218 + 0.205 * smooth(-0.42, 0.9, min(t, .pi - t)) }
                    let A = V3(cos(a) * 0.120, y + sin(a) * 0.120, 0.214), B = V3(cos(b) * 0.120, y + sin(b) * 0.120, 0.214),
                        C = V3(B.x, B.y, e(b)), D = V3(A.x, A.y, e(a)), nn = V3(cos((a + b) / 2), sin((a + b) / 2), 0)
                    m.quad(A, B, C, D, .iron, blk * 1.2, n: nn)
                    m.quad(A - nn * 0.004, B - nn * 0.004, C - nn * 0.004, D - nn * 0.004, .iron, blk * 0.7, n: -nn)
                }
            }
            // small repeater at the height of a driver's eyes
            m.soft(V3(0, 1.56, 0.090), V3(0.046, 0.150, 0.036), f ? 0.010 : 0, .iron, blk)
            if f {
                for (k, y) in [Float(1.655), 1.56, 1.465].enumerated() {
                    let g = [V3(0.055, 0.006, 0.005), V3(0.070, 0.030, 0.004), V3(0.005, 0.045, 0.028)][k]
                    m.pill(V3(0, y, 0.127), V3(0.031, 0.031, 0.007), .lens, g, n: 2, seg: 14)
                    m.band(V2(0, y), 0.031, 0.037, 0, 2 * .pi, 0.131, 16, .iron, blk * 1.4, depth: 0.008)
                    m.band(V2(0, y), 0.034, 0.037, 0.2, .pi - 0.2, 0.158, 10, .iron, blk, depth: 0.03)
                }
            }
            _ = Z
        }
    }
    /// light for people on foot: a slim post with a two-part box, red over green, and a push button
    static func walkLight() -> Model {
        Kit.craft([12, 40, 130], shadow: 50) { m, l in
            let c = mast, f = l == 0, blk = V3(0.024, 0.025, 0.026)
            if l == 2 {
                m.lathe(.zero, [V2(0.05, 0), V2(0.04, 2.6), V2(0, 2.62)], 5, .iron, c)
                m.box(V3(0, 2.24, 0.12), V3(0.24, 0.52, 0.14), .iron, blk)
                return
            }
            var p: [V2] = [
                V2(0.115, -0.03), V2(0.115, 0.016), V2(0.095, 0.026), V2(0.062, 0.04), V2(0.056, 0.10), V2(0.054, 0.86), V2(0.062, 0.872),
                V2(0.062, 0.892), V2(0.046, 0.91), V2(0.042, 2.64), V2(0.050, 2.65), V2(0.050, 2.668), V2(0.030, 2.69), V2(0.0005, 2.70)
            ]
            if f { p = eased(p, 0.005, 2) }
            m.turned(.zero, p, f ? 20 : 8, .iron, c, step: f ? 0.2 : 9, dirt: 1)
            m.soft(V3(0, 2.24, 0.115), V3(0.112, 0.245, 0.066), f ? 0.014 : 0, .iron, blk)
            for y in [Float(2.36), 2.12] {
                m.card(V3(0, y, 0.1815), V3(0.092, 0, 0), V3(0, 0.100, 0), .lens, (0, 0, 1, 1), V3(0.010, 0.010, 0.011))
                if f {
                    m.soft(V3(0, y + 0.108, 0.225), V3(0.100, 0.0035, 0.048), 0.002, .iron, blk * 1.2)
                    for s in [Float(-1), 1] { m.soft(V3(s * 0.100, y + 0.02, 0.215), V3(0.0035, 0.090, 0.038), 0.002, .iron, blk * 1.2) }
                }
            }
            if f {
                for y in [Float(2.08), 2.40] { m.tube([V3(0, y, 0.02), V3(0, y, 0.06)], 0.014, .iron, c, seg: 8) }
                m.soft(V3(0, 1.06, 0.060), V3(0.036, 0.080, 0.028), 0.008, .iron, V3(0.42, 0.27, 0.02))
                m.pill(V3(0, 1.035, 0.090), V3(0.017, 0.017, 0.007), .chrome, V3(0.5, 0.5, 0.5), n: 2.6, seg: 14)
                m.card(V3(0, 1.095, 0.0886), V3(0.026, 0, 0), V3(0, 0.026, 0), .print, cut(1024, 768, 256, 256))
            }
        }
    }
    /// the lit figure, standing or walking
    static func figure(walking w: Bool) -> Geo {
        let m = Mesh(), z: Float = 0.184, c = V3(1, 1, 1)
        m.tint = 1
        func b(_ a: V2, _ q: V2, _ r: Float) { m.bar([v3(a.x, a.y, z), v3(q.x, q.y, z)], .signal, c, e: 2, seg: 6) { _ in V2(r, 0.002) } }
        func v3(_ x: Float, _ y: Float, _ z: Float) -> V3 { V3(x, y, z) }
        m.pill(V3(0, 0.064, z), V3(0.0135, 0.0135, 0.003), .signal, c, n: 2, seg: 12)
        m.pill(V3(0, 0.022, z), V3(0.019, 0.030, 0.003), .signal, c, n: 3, seg: 10)
        if w {
            b(V2(0.004, 0), V2(0.026, -0.036), 0.0075)
            b(V2(0.026, -0.036), V2(0.036, -0.072), 0.0065)
            b(V2(-0.004, 0), V2(-0.014, -0.038), 0.0075)
            b(V2(-0.014, -0.038), V2(-0.038, -0.066), 0.0065)
            b(V2(0.010, 0.040), V2(0.036, 0.012), 0.0058)
            b(V2(-0.010, 0.040), V2(-0.034, 0.008), 0.0058)
        } else {
            for s in [Float(-1), 1] {
                b(V2(s * 0.009, 0), V2(s * 0.010, -0.074), 0.0078)
                b(V2(s * 0.022, 0.042), V2(s * 0.026, -0.006), 0.0058)
            }
        }
        return m.geo()!
    }

    // MARK: posts and bins
    static func bollard() -> Model {
        Kit.craft([9, 30, 95], shadow: 40) { m, l in
            let c = V3(0.034, 0.032, 0.028), f = l == 0
            if l == 2 {
                m.lathe(.zero, [V2(0.045, 0), V2(0.036, 0.95), V2(0.05, 1.03), V2(0, 1.09)], 5, .iron, c)
                m.lathe(.zero, [V2(0.045, 0.70), V2(0.045, 0.76)], 5, .iron, V3(0.50, 0.50, 0.47))
                return
            }
            var p: [V2] = [
                V2(0.078, -0.02), V2(0.078, 0.012), V2(0.062, 0.022), V2(0.052, 0.036), V2(0.047, 0.060), V2(0.045, 0.30), V2(0.0425, 0.86),
                V2(0.052, 0.872), V2(0.055, 0.886), V2(0.051, 0.900), V2(0.038, 0.912), V2(0.034, 0.935), V2(0.042, 0.948),
                V2(0.034, 0.962)
            ]
            for k in 0...8 {
                let a = -0.95 + Float(k) / 8 * (0.95 + .pi / 2)
                p.append(V2(max(cos(a) * 0.054, 0.0005), 1.008 + sin(a) * 0.054))
            }
            m.turned(.zero, p, f ? 28 : 9, .iron, c, step: f ? 0.14 : 9, dirt: 1)
            if !f {
                m.lathe(.zero, [V2(0.045, 0.70), V2(0.045, 0.76)], 9, .iron, V3(0.50, 0.50, 0.47))
            } else {
                m.lathe(
                    V3(0, 0.700, 0), [V2(0.0450, 0), V2(0.0455, 0.002), V2(0.0450, 0.058), V2(0.044, 0.060)], 28, .iron,
                    V3(0.50, 0.50, 0.47))
                m.lathe(V3(0, -0.004, 0), [V2(0.118, 0), V2(0.112, 0.006), V2(0.07, 0.009)], 20, .plain, V3(0.34, 0.33, 0.31))
            }
        }
    }
    /// hoop bin with a clear green sack
    static func bin(_ m: Mesh, _ l: Int) {
        let c = V3(0.050, 0.062, 0.058), f = l == 0, sk = V3(0.030, 0.105, 0.050)
        m.turned(
            V3(0, 0, -0.265),
            f
                ? eased(
                    [
                        V2(0.070, 0), V2(0.070, 0.014), V2(0.044, 0.028), V2(0.034, 0.05), V2(0.032, 1.10), V2(0.040, 1.108),
                        V2(0.040, 1.125), V2(0.024, 1.146), V2(0.0005, 1.152)
                    ], 0.004, 2) : [V2(0.05, 0), V2(0.032, 0.05), V2(0.032, 1.14), V2(0.001, 1.15)], f ? 18 : 6, .iron, c,
            step: f ? 0.2 : 9, dirt: 1)
        let n = f ? 44 : 12, R: Float = 0.225, y: Float = 0.985
        func hoop(_ y: Float, _ r: Float, _ t: Float, _ mm: M, _ col: V3, _ sg: Int) {
            m.bar(
                (0...n).map {
                    let a = Float($0) / Float(n) * 2 * .pi
                    return V3(cos(a) * r, y, sin(a) * r)
                }, mm, col, e: 3, seg: sg, side: V3(0, 1, 0)
            ) { _ in V2(t * 1.5, t) }
        }
        hoop(y, R, 0.011, .iron, c, f ? 8 : 4)
        hoop(0.235, R * 0.78, 0.008, .iron, c, f ? 8 : 4)
        if f { hoop(y - 0.034, R + 0.004, 0.0045, .rubber, V3(0.02, 0.02, 0.02), 6) }
        for a in [Float(0.25), 0.75, 1.25, 1.75] {
            let d = V3(cos(a * .pi), 0, sin(a * .pi))
            m.bar([d * R + V3(0, y, 0), d * (R + 0.012) + V3(0, 0.60, 0), d * R * 0.78 + V3(0, 0.235, 0)], .iron, c, e: 3, seg: f ? 8 : 4) {
                _ in V2(0.011, 0.004)
            }
        }
        for q in [Float(0.30), y] {
            m.bar([V3(0, q, -0.255), V3(0, q, -R * (q > 0.5 ? 1 : 0.78))], .iron, c, e: 3, seg: 6) { _ in V2(0.014, 0.010) }
        }
        // the sack, folded over the hoop and sagging with rubbish
        let seg = f ? 56 : 14,
            pr: [V2] =
                f
                ? [
                    V2(0.20, 0.258), V2(0.232, 0.93), V2(0.250, 0.972), V2(0.243, 1.004), V2(0.222, 1.008), V2(0.210, 0.985),
                    V2(0.205, 0.90), V2(0.196, 0.70), V2(0.180, 0.52), V2(0.168, 0.40), V2(0.130, 0.300), V2(0.060, 0.262),
                    V2(0.001, 0.256)
                ].dropFirst().map { $0 }
                : [V2(0.235, 0.95), V2(0.235, 1.0), V2(0.20, 0.98), V2(0.185, 0.45), V2(0.10, 0.28), V2(0.001, 0.26)]
        func sack(_ k: Float, _ inner: Bool) {
            var rows: [[V3]] = []
            for (i, q) in pr.enumerated() {
                let t = clampf((0.98 - q.y) / 0.7, 0, 1)
                rows.append(
                    (0..<seg).map { j in
                        let a = Float(j) / Float(seg) * 2 * .pi,
                            w: Float =
                                f
                                ? (sin(a * 11 + Float(i) * 0.9) * 0.006 + sin(a * 23 + Float(i) * 2.1) * 0.0035) * (0.4 + t) + sin(
                                    a * 3 + 1.3) * 0.016 * t * (1 - t) * 4 : 0
                        let r = max(q.x * k + (q.x > 0.05 ? w : 0), 0.001)
                        return V3(cos(a) * r, q.y, -sin(a) * r)
                    })
            }
            m.weave(
                inner ? rows : rows.reversed(), .vinyl, wrap: true,
                uv: { i, j in V2(Float(j) / Float(seg) * 0.3, pr[inner ? i : pr.count - 1 - i].y * 0.3) }
            ) { _, j in (sk * (f ? 0.86 + 0.28 * abs(sin(Float(j) * 0.7)) : 1), 1) }
        }
        sack(1, false)
        if f {
            sack(0.985, true)
            var g = RNG(31)
            for k in 0..<9 {
                let a = Float(k) * 2.4, r = 0.10 * g.f()
                let q = V3(cos(a) * r, 0.50 + g.r(0, 0.16), sin(a) * r)
                if k % 3 == 0 {
                    m.lathe(
                        q, [V2(0.028, 0), V2(0.038, 0.10), V2(0.040, 0.104), V2(0.036, 0.10), V2(0.027, 0.004)], 12, .plain,
                        V3(0.74, 0.72, 0.68))
                } else {
                    m.soft(
                        q, V3(g.r(0.03, 0.07), g.r(0.015, 0.05), g.r(0.03, 0.06)), 0.008, .plain,
                        g.pick([V3(0.55, 0.42, 0.25), V3(0.62, 0.60, 0.56), V3(0.45, 0.08, 0.06), V3(0.10, 0.18, 0.32)]), yaw: g.r(0, 3),
                        pitch: g.r(-0.6, 0.6))
                }
            }
        }
        if f {
            m.soft(V3(0, 1.06, -0.243), V3(0.066, 0.042, 0.005), 0.003, .chrome, V3(0.45, 0.45, 0.45))
            m.card(V3(0, 0.84, -0.231), V3(0.028, 0, 0), V3(0, 0.05, 0), .iron, (0, 0, 1, 1), V3(0.40, 0.40, 0.38))
        }
    }
    static func binModel() -> Model { Kit.craft([9, 28, 80], shadow: 40) { bin($0, $1) } }

    // MARK: in the ground
    /// round cast grille for a tree pit: rings of ribs like rays, in two halves, set flush in a square frame
    static func grate() -> Model {
        Kit.craft([10, 26, 60], shadow: 0) { m, l in
            let c = V3(0.070, 0.058, 0.046), hi = V3(0.115, 0.098, 0.080), f = l == 0, R: Float = 0.86, y: Float = 0.014
            m.lathe(V3(0, 0.001, 0), [V2(R, 0), V2(0.02, 0.0004)], f ? 40 : 14, .soil, V3(0.62, 0.62, 0.60))
            if l == 2 {
                m.lathe(V3(0, 0, 0), [V2(R, 0), V2(R, 0.014), V2(0.34, 0.0141)], 14, .iron, c * 0.55)
                return
            }
            let rr: [(Float, Float)] = [(0.255, 0.030), (0.475, 0.020), (0.690, 0.020), (R - 0.018, 0.036)]
            for (r, w) in rr {
                m.lathe(
                    .zero,
                    [
                        V2(r + w / 2, 0), V2(r + w / 2, y - 0.002), V2(r + w / 2 - 0.002, y), V2(r - w / 2 + 0.002, y),
                        V2(r - w / 2, y - 0.002), V2(r - w / 2, 0)
                    ], f ? 72 : 24, .iron, c)
            }
            for (i, n) in [28, 44, 60].enumerated() {
                let a0 = rr[i].0 + rr[i].1 / 2 - 0.004, a1 = rr[i + 1].0 - rr[i + 1].1 / 2 + 0.004, step = f ? 1 : 2
                for k in stride(from: 0, to: n, by: step) {
                    let t = (Float(k) + 0.5) / Float(n) * 2 * .pi, d = V3(cos(t), 0, sin(t)), s = V3(-sin(t), 0, cos(t)),
                        w0: Float = .pi * a0 / Float(n) * 0.52 * Float(step), w1: Float = .pi * a1 / Float(n) * 0.52 * Float(step),
                        up = V3(0, y - 0.001, 0), sl: Float = 0.003
                    let p0: V3 = d * a0, p1: V3 = d * a1
                    let A = p0 - s * w0, B = p1 - s * w1, C = p1 + s * w1, D = p0 + s * w0
                    m.quad(A + s * sl + up, B + s * sl + up, C - s * sl + up, D - s * sl + up, .iron, hi, n: V3(0, 1, 0))
                    if f {
                        m.quad(A, B, B + s * sl + up, A + s * sl + up, .iron, c, n: simd_normalize(-s + V3(0, 0.35, 0)))
                        m.quad(D, C, C - s * sl + up, D - s * sl + up, .iron, c, n: simd_normalize(s + V3(0, 0.35, 0)))
                    }
                }
            }
            if f {
                for s in [Float(-1), 1] {
                    m.soft(V3(s * 0.55, y - 0.004, 0), V3(0.30, 0.006, 0.012), 0.002, .iron, c)
                    for x in [Float(0.33), 0.80] { m.pill(V3(s * x, y + 0.001, 0.03), V3(0.010, 0.003, 0.010), .iron, hi, n: 2, seg: 8) }
                }
            }
        }
    }
    /// cast cover in the road, 60 cm, with a studded pattern worn bright
    static func manhole() -> Model {
        Kit.craft([9, 26, 60], shadow: 0) { m, l in
            let c = V3(0.062, 0.060, 0.060), hi = V3(0.135, 0.130, 0.126), f = l == 0, n = f ? 48 : 16
            m.lathe(.zero, [V2(0.425, 0.001), V2(0.425, 0.0035), V2(0.345, 0.0035)], n, .iron, hi * 0.8)
            m.lathe(.zero, [V2(0.338, 0.0008), V2(0.001, 0.0009)], n, .iron, c * 0.8)
            if l == 2 { return }
            m.lathe(.zero, [V2(0.345, 0.0035), V2(0.343, 0.0005)], n, .iron, V3(0.01, 0.01, 0.01))
            m.lathe(.zero, [V2(0.337, 0.0008), V2(0.335, 0.0045), V2(0.312, 0.0045), V2(0.309, 0.0008)], n, .iron, hi)
            if f {
                for i in -7...7 {
                    for j in -7...7 {
                        let x = Float(i) * 0.040 + (j % 2 == 0 ? 0 : 0.020), z = Float(j) * 0.0365, r = (x * x + z * z).squareRoot()
                        if r > 0.290 || (r > 0.055 && r < 0.095) || (r < 0.055 && r > 0.02) { continue }
                        m.lathe(
                            V3(x, 0, z), [V2(0.0145, 0.0008), V2(0.0115, 0.0050), V2(0.0005, 0.0052)], 6, .iron,
                            hi * (0.85 + 0.3 * abs(sin(x * 40 + z * 77))))
                    }
                }
                m.lathe(.zero, [V2(0.083, 0.0008), V2(0.081, 0.0046), V2(0.068, 0.0046), V2(0.066, 0.0008)], 28, .iron, hi)
                for s in [Float(-1), 1] {
                    m.soft(V3(s * 0.250, 0.0035, 0), V3(0.030, 0.0025, 0.012), 0.001, .iron, V3(0.012, 0.012, 0.012))
                }
            }
        }
    }
    /// covers in the pavement: 0 square frame filled with asphalt, 1 round water valve, 2 small twin cover
    static func plate(_ k: Int) -> Model {
        Kit.craft([8, 24, 45], shadow: 0) { m, l in
            let c = V3(0.105, 0.098, 0.090), hi = V3(0.19, 0.18, 0.165), f = l == 0
            if k == 1 {
                m.lathe(
                    .zero, [V2(0.092, 0.0005), V2(0.090, 0.005), V2(0.070, 0.0055), V2(0.066, 0.002), V2(0.001, 0.0025)], f ? 22 : 16,
                    .iron, c)
                if f {
                    m.soft(V3(0, 0.0045, 0), V3(0.045, 0.0018, 0.009), 0.001, .iron, hi)
                    m.soft(V3(0, 0.0045, 0), V3(0.009, 0.0018, 0.045), 0.001, .iron, hi)
                }
                return
            }
            let W: Float = k == 0 ? 0.37 : 0.42, D: Float = k == 0 ? 0.37 : 0.20
            for q in k == 0 ? [Float(0)] : [-0.21, 0.21] {
                let w = k == 0 ? W : 0.205
                m.card(
                    V3(q, 0.0012, 0), V3(w, 0, 0), V3(0, 0, -D), k == 0 ? .foot : .iron, (0, 0, w * 2, D * 2),
                    k == 0 ? V3(1.12, 1.12, 1.12) : c * 0.8)
                for s in [Float(-1), 1] {
                    m.soft(V3(q + s * w, 0.002, 0), V3(0.013, 0.004, D + 0.013), 0.0015, .iron, hi)
                    m.soft(V3(q, 0.002, s * D), V3(w, 0.004, 0.013), 0.0015, .iron, hi)
                }
                if f {
                    if k == 2 {
                        for i in 0..<9 {
                            for j in 0..<9 {
                                let x = (Float(i) - 4) * 0.042, z = (Float(j) - 4) * 0.042
                                m.soft(
                                    V3(q + x, 0.0025, z), V3(0.012, 0.0022, 0.004), 0.001, .iron, hi * 0.9,
                                    yaw: (i + j) % 2 == 0 ? 0.785 : -0.785)
                            }
                        }
                    }
                    for s in [Float(-1), 1] {
                        m.lathe(
                            V3(q + s * (w - 0.05), 0.0014, D - 0.05), [V2(0.014, 0), V2(0.001, 0.0002)], 8, .iron, V3(0.008, 0.008, 0.008))
                    }
                }
            }
        }
    }
    /// opening in the kerb where the gutter drains. z = 0 is the kerb face, +z the pavement, y = 0 the road
    static func drain() -> Model {
        Kit.craft([10, 30, 60], shadow: 0) { m, l in
            let c = V3(0.055, 0.050, 0.046), f = l == 0, b = V3(0.003, 0.003, 0.003)
            m.quad(
                V3(0.42, -0.02, -0.004), V3(-0.42, -0.02, -0.004), V3(-0.42, 0.118, 0.006), V3(0.42, 0.118, 0.006), .flat, b,
                n: V3(0, 0, -1))
            m.soft(V3(0, 0.143, 0.135), V3(0.47, 0.022, 0.150), f ? 0.008 : 0, .iron, c)
            if l == 2 { return }
            for s in [Float(-1), 1] { m.soft(V3(s * 0.445, 0.058, 0.018), V3(0.026, 0.070, 0.034), f ? 0.006 : 0, .iron, c) }
            m.soft(V3(0, 0.055, -0.006), V3(0.010, 0.065, 0.010), 0.003, .iron, c * 0.8)
            if f {
                for i in 0..<13 {
                    for j in 0..<4 {
                        m.soft(
                            V3((Float(i) - 6) * 0.066 + (j % 2 == 0 ? 0 : 0.016), 0.1655, 0.045 + Float(j) * 0.058),
                            V3(0.018, 0.0022, 0.005), 0.001, .iron, V3(0.13, 0.125, 0.12), yaw: (i + j) % 2 == 0 ? 0.785 : -0.785)
                    }
                }
            }
        }
    }
    /// slab with rows of domes that tells blind people where the crossing starts, 0.6 x 0.42
    static func studs() -> Model {
        Kit.craft([6, 16, 45], shadow: 0) { m, l in
            let c = V3(0.40, 0.39, 0.365)
            m.soft(V3(0, 0.0005, 0), V3(0.299, 0.0045, 0.209), l == 0 ? 0.0015 : 0, .plain, c)
            if l < 2 {
                for i in 0..<8 {
                    for j in 0..<6 where l == 0 || (i + j) % 2 == 0 {
                        if l == 0 {
                            m.lathe(
                                V3((Float(i) - 3.5) * 0.075, 0.0053, (Float(j) - 2.5) * 0.070), [V2(0.0225, 0), V2(0.014, 0.0002)], 10,
                                .plain, c * 0.55)
                        }
                        m.lathe(
                            V3((Float(i) - 3.5) * 0.075, 0.0045, (Float(j) - 2.5) * 0.070),
                            l == 0
                                ? [V2(0.0155, 0), V2(0.0130, 0.0050), V2(0.0080, 0.0072), V2(0.0005, 0.0076)]
                                : [V2(0.014, 0), V2(0.001, 0.005)], l == 0 ? 10 : 5, .vinyl, c * 1.30)
                    }
                }
            }
        }
    }

    // MARK: signs
    /// enamel street name on a wall; n is the name in the sheet
    static func name(_ n: Int) -> Model {
        Kit.craft([14, 90], shadow: 0) { m, l in
            let w: Float = 0.40, h: Float = 0.20, u = cut(Float(n % 4) * 512, Float(n / 4) * 256, 512, 256)
            if l == 0 {
                m.soft(V3(0, 0, 0.010), V3(w, h, 0.008), 0.004, .iron, V3(0.008, 0.055, 0.030))
                for x in [Float(-1), 1] {
                    for y in [Float(-1), 1] {
                        m.pill(
                            V3(x * (w - 0.022), y * (h - 0.022), 0.020), V3(0.006, 0.006, 0.003), .chrome, V3(0.5, 0.46, 0.4), n: 2, seg: 8)
                    }
                }
            }
            m.card(V3(0, 0, 0.0196), V3(w - 0.002, 0, 0), V3(0, h - 0.002, 0), .print, u)
        }
    }
    /// sign on a grey post. top is one of the 256 cells of the sheet, sub a second plate below it
    static func sign(_ top: (Int, Int), _ sub: (Int, Int)?, round: Bool = false) -> Model {
        Kit.craft([12, 40, 130], shadow: 45) { m, l in
            let g = V3(0.30, 0.31, 0.32), f = l == 0, s: Float = 0.25
            m.turned(
                .zero,
                f
                    ? eased(
                        [
                            V2(0.075, 0), V2(0.075, 0.006), V2(0.036, 0.014), V2(0.030, 0.03), V2(0.030, 2.92), V2(0.024, 2.935),
                            V2(0.0005, 2.938)
                        ], 0.003, 2) : [V2(0.03, 0), V2(0.03, 2.93), V2(0.001, 2.94)], f ? 18 : 6, .alloy, g, step: 9)
            func plate(_ y: Float, _ w: Float, _ h: Float, _ c: (Int, Int), _ disc: Bool) {
                let u = cut(Float(c.0) * 256, Float(c.1) * 256, 256, 256)
                if disc {
                    let n = f ? 32 : 14
                    m.band(V2(0, y), 0.0, s, 0, 2 * .pi, 0.0445, 1, .alloy, g)
                    for i in 0..<n {
                        let a = Float(i) / Float(n) * 2 * .pi, b = Float(i + 1) / Float(n) * 2 * .pi,
                            mu = V2((u.0 + u.2) / 2, (u.1 + u.3) / 2), ru = (u.2 - u.0) / 2
                        func P(_ t: Float, _ z: Float) -> V3 { V3(cos(t) * s, y + sin(t) * s, z) }
                        func U(_ t: Float) -> V2 { mu + V2(cos(t), -sin(t)) * ru }
                        m.quad(V3(0, y, 0.046), P(a, 0.046), P(b, 0.046), V3(0, y, 0.046), .print, V3(1, 1, 1), uv: (mu, U(a), U(b), mu))
                        m.quad(V3(0, y, 0.040), P(b, 0.040), P(a, 0.040), V3(0, y, 0.040), .alloy, g * 0.9, n: V3(0, 0, -1))
                        m.quad(P(a, 0.040), P(b, 0.040), P(b, 0.046), P(a, 0.046), .alloy, g, n: V3(cos(a), sin(a), 0))
                    }
                } else {
                    m.soft(V3(0, y, 0.042), V3(w, h, 0.0045), f ? 0.002 : 0, .alloy, g)
                    let q = h / w
                    m.card(
                        V3(0, y, 0.0481), V3(w - 0.001, 0, 0), V3(0, h - 0.001, 0), .print,
                        q < 0.99 ? (u.0, mix(u.1, u.3, 0.5 - q / 2), u.2, mix(u.1, u.3, 0.5 + q / 2)) : u)
                }
                if f { for d in [Float(-0.6), 0.6] { m.soft(V3(0, y + d * h, 0.012), V3(0.045, 0.012, 0.026), 0.003, .alloy, g * 0.8) } }
            }
            plate(2.62, s, s, top, round)
            if let u = sub { plate(2.21, s, 0.125, u, false) }
        }
    }
    /// parking machine with a solar panel on a stalk
    static func meter() -> Model {
        Kit.craft([10, 34, 110], shadow: 50) { m, l in
            let g = V3(0.075, 0.085, 0.088), f = l == 0, e: Float = f ? 0.022 : 0
            m.soft(V3(0, 0.02, 0), V3(0.19, 0.022, 0.16), f ? 0.006 : 0, .iron, g * 0.6)
            m.soft(V3(0, 0.76, 0), V3(0.165, 0.735, 0.130), e, .iron, g)
            if l == 2 {
                m.beam(V3(0, 1.48, -0.04), V3(0, 1.96, -0.04), 0.044, .iron, g)
            } else {
                m.soft(V3(0, 1.52, 0.004), V3(0.180, 0.050, 0.146), f ? 0.020 : 0, .iron, V3(0.012, 0.050, 0.125))
                m.tube([V3(0, 1.55, -0.04), V3(0, 1.90, -0.04)], 0.022, .iron, g, seg: f ? 12 : 6)
            }
            m.soft(V3(0, 1.95, -0.02), V3(0.185, 0.012, 0.130), f ? 0.005 : 0, .iron, g, pitch: 0.42)
            if l == 2 {
                m.card(
                    V3(0, 1.967, -0.013), V3(0.172, 0, 0), V3(0, 0.118 * sin(0.42), -0.118 * cos(0.42)), .lens, (0, 0, 1, 1),
                    V3(0.008, 0.013, 0.040))
            } else {
                m.soft(V3(0, 1.964, -0.014), V3(0.172, 0.003, 0.118), 0, .lens, V3(0.008, 0.013, 0.040), pitch: 0.42)
            }
            m.card(V3(0, 1.18, 0.1316), V3(0.135, 0, 0), V3(0, 0.255, 0), .print, cut(0, 1536, 270, 510))
            if f {
                m.soft(V3(0, 0.80, 0.128), V3(0.075, 0.050, 0.010), 0.006, .iron, g * 0.5)
                m.soft(V3(0, 0.80, 0.134), V3(0.060, 0.034, 0.010), 0.002, .lens, V3(0.02, 0.02, 0.022))
                m.soft(V3(0, 0.38, 0.1305), V3(0.128, 0.250, 0.0022), 0.001, .iron, g * 1.1)
                m.pill(V3(0.095, 0.42, 0.135), V3(0.012, 0.012, 0.005), .chrome, V3(0.5, 0.5, 0.5), n: 2, seg: 10)
                for k in 0..<5 { m.soft(V3(0, 0.26 - Float(k) * 0.018, 0.133), V3(0.07, 0.003, 0.003), 0.001, .iron, g * 0.4) }
            }
        }
    }
    /// menu board outside a café
    static func board(_ k: Int) -> Model {
        Kit.craft([9, 28, 70], shadow: 35) { m, l in
            let w = V3(0.075, 0.036, 0.016), f = l == 0
            for s in [Float(1), -1] {
                let q = simd_quatf(angle: s * -0.17, axis: V3(1, 0, 0)), o = V3(0, 0.02, s * 0.215)
                func P(_ v: V3) -> V3 { o + q.act(v) }
                for x in [Float(-0.29), 0.29] {
                    m.bar([P(V3(x, 0, 0)), P(V3(x, 1.10, 0))], .wood, w, e: 6, seg: f ? 12 : 4, side: V3(1, 0, 0)) { _ in V2(0.022, 0.013) }
                }
                for y in [Float(0.16), 1.08] {
                    m.bar([P(V3(-0.29, y, 0)), P(V3(0.29, y, 0))], .wood, w, e: 6, seg: f ? 12 : 4, side: V3(0, 1, 0)) { _ in
                        V2(0.022, 0.012)
                    }
                }
                let c = P(V3(0, 0.62, 0)), up = q.act(V3(0, 0.44, 0)), n = q.act(V3(0, 0, s))
                m.card(c + n * 0.004, V3(0.27 * s, 0, 0), up, .print, cut(Float(1024 + ((k + (s > 0 ? 0 : 1)) % 2) * 288), 1536, 288, 466))
                m.card(c - n * 0.004, V3(-0.27 * s, 0, 0), up, .wood, (0, 0, 1, 1), w * 0.6)
            }
            if f {
                for x in [Float(-0.312), 0.312] {
                    m.tube(curve([V3(x, 0.55, 0.12), V3(x, 0.50, 0), V3(x, 0.55, -0.12)], 6), 0.003, .chrome, V3(0.4, 0.38, 0.3), seg: 5)
                }
            }
        }
    }
    /// yellow letter box on a wall or a cabinet
    static func letters() -> Model {
        Kit.craft([10, 34, 110], shadow: 35) { m, l in
            let y = V3(0.62, 0.33, 0.010), f = l == 0
            m.soft(V3(0, 1.12, 0.14), V3(0.235, 0.36, 0.135), f ? 0.018 : 0, .iron, y)
            m.soft(V3(0, 0.40, 0.12), V3(0.05, 0.40, 0.045), f ? 0.008 : 0, .iron, y * 0.55)
            m.soft(V3(0, 0.012, 0.12), V3(0.16, 0.012, 0.12), f ? 0.004 : 0, .iron, y * 0.5)
            if l < 2 { m.soft(V3(0, 1.498, 0.145), V3(0.245, 0.020, 0.150), f ? 0.010 : 0, .iron, y * 0.9) }
            m.card(V3(0, 1.09, 0.2767), V3(0.19, 0, 0), V3(0, 0.19, 0), .print, cut(1280, 768, 256, 256))
            for x in [Float(-0.112), 0.112] {
                if l == 2 {
                    m.face(x - 0.088, x + 0.088, 1.355, 1.395, 0.278, .flat, V3(0.004, 0.004, 0.004))
                    continue
                }
                m.soft(V3(x, 1.375, 0.272), V3(0.088, 0.020, 0.006), 0.002, .flat, V3(0.004, 0.004, 0.004))
                if f { m.soft(V3(x, 1.405, 0.288), V3(0.094, 0.005, 0.018), 0.003, .iron, y) }
            }
            if f { m.pill(V3(0.19, 0.84, 0.276), V3(0.011, 0.011, 0.004), .chrome, V3(0.5, 0.48, 0.4), n: 2, seg: 10) }
        }
    }
}
extension Craft {
    /// two hoops with two bicycles, for the rest of the town
    static func parked() -> Model {
        Kit.craft([8, 24, 70], shadow: 35) { m, l in
            for (x, k) in [(Float(-0.6), 1), (0.6, 0)] {
                let h = Mesh()
                hoop(h, l)
                m.join(h, 0, V3(x, 0, 0))
                let q = Mesh()
                bicycle(q, l, k)
                m.join(q, k == 0 ? .pi : 0, V3(x + 0.17, 0, 0), lean: -0.07)
            }
        }
    }
}

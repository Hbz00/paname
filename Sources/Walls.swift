import Foundation
import simd

/// Things of a trade that end up on its walls and on top of its cupboards.
enum Fittings {
    private static let Y = V3(0, 1, 0), one = V3(1, 1, 1)
    private static func n(_ l: Int, _ a: Int, _ b: Int, _ c: Int) -> Int { [a, b, c][l] }
    /// a round willow basket with a handle: rows of rods that go over and under
    static let basket = Goods.dyed { m, l in
        let S = n(l, 40, 14, 6), rows = n(l, 13, 4, 2), c = V3(0.60, 0.42, 0.20)
        func R(_ t: Float) -> Float { 0.125 + 0.045 * pow(t, 0.7) }
        m.weave(
            (0...rows).map { i in
                let t = Float(i) / Float(rows), y = t * 0.15
                return (0..<S).map { j in
                    let a = -Float(j) / Float(S) * 2 * .pi, q = R(t) + (l == 0 ? 0.0035 * cos(a * 20 + (i % 2 == 0 ? 0 : .pi)) : 0)
                    return V3(cos(a) * q, y, sin(a) * q)
                }
            }, .felt, wrap: true, uv: { V2(Float($1) * 0.03, Float($0) * 0.012) }
        ) { i, j in (c * (l == 0 && (i + j / 2) % 2 == 0 ? 0.72 : 1.0), 0.75 + 0.25 * Float(i) / Float(rows)) }
        m.weave(
            [Float(1), 0].map { t in
                (0..<S).map { j in
                    let a = -Float(j) / Float(S) * 2 * .pi, q = max(R(t) - 0.010, 0.001) * (t == 0 ? 0.96 : 1)
                    return V3(cos(a) * q, t * 0.15 + 0.004, sin(a) * q)
                }
            }, .felt, wrap: true, uv: { V2(Float($1) * 0.03, Float($0) * 0.15) }
        ) { i, _ in (c * 0.6, i == 0 ? 0.8 : 0.35) }
        m.lathe(.zero, [V2(0.120, 0.012), V2(0.001, 0.012)], S / 2, .felt, c * 0.45)
        if l < 2 {
            m.bar(
                (0...14).map {
                    let a = Float($0) / 14 * .pi
                    return V3(cos(a) * 0.168, 0.145 + sin(a) * 0.165, 0)
                }, .felt, c * 0.9, e: 2, seg: l == 0 ? 7 : 4
            ) { _ in V2(0.008, 0.008) }
        }
    }
    /// apothecary jar of white faience with a painted band and a lid
    static let jar = Goods.dyed { m, l in
        let k = n(l, 24, 12, 6), w = V3(0.86, 0.86, 0.82)
        m.lathe(
            .zero,
            [V2(0.052, 0), V2(0.050, 0.008), V2(0.062, 0.035), V2(0.068, 0.10), V2(0.064, 0.155), V2(0.050, 0.180), V2(0.054, 0.190)], k,
            .lens, w)
        m.lathe(
            V3(0, 0.190, 0),
            [V2(0.057, 0), V2(0.057, 0.008), V2(0.040, 0.030), V2(0.012, 0.040), V2(0.014, 0.052), V2(0.008, 0.062), V2(0.0005, 0.064)], k,
            .lens, w)
        if l < 2 {
            m.tint = 1
            for (y, h) in [(Float(0.062), Float(0.004)), (0.132, 0.004), (0.022, 0.003)] {
                m.lathe(.zero, [V2(0.0690, y), V2(0.0694, y + h)], k, .lens, V3(0.05, 0.13, 0.36))
            }
            for i in 0..<9 {
                let t = (Float(i) / 9 - 0.5) * 1.5, u = V2(sin(t), cos(t)) * 0.0697
                m.quad(
                    V3(u.x - 0.002, 0.088, u.y), V3(u.x + 0.002, 0.088, u.y),
                    V3(u.x + 0.002, 0.088 + 0.018 * (0.5 + 0.5 * abs(sin(Float(i) * 2.7))), u.y), V3(u.x - 0.002, 0.108, u.y), .felt,
                    V3(0.06, 0.10, 0.26))
            }
        }
    }
    /// copper cauldron with an iron bail
    static let cauldron = Good { m, l in
        let k = n(l, 28, 14, 7), c = V3(0.78, 0.38, 0.20)
        m.lathe(
            .zero,
            [
                V2(0.06, 0), V2(0.13, 0.03), V2(0.165, 0.10), V2(0.160, 0.19), V2(0.172, 0.205), V2(0.166, 0.21), V2(0.150, 0.19),
                V2(0.150, 0.10), V2(0.001, 0.02)
            ], k, .gold, c)
        if l < 2 {
            m.bar(
                (0...12).map {
                    let a = Float($0) / 12 * .pi
                    return V3(cos(a) * 0.170, 0.19 + sin(a) * 0.06, 0.06 * sin(a))
                }, .iron, V3(0.06, 0.055, 0.05), e: 2, seg: 6
            ) { _ in V2(0.005, 0.005) }
        }
    }
    /// milk churn
    static let churn = Good { m, l in
        let k = n(l, 24, 12, 6), c = V3(0.60, 0.61, 0.60)
        m.lathe(
            .zero,
            [
                V2(0.115, 0), V2(0.118, 0.01), V2(0.118, 0.20), V2(0.075, 0.27), V2(0.070, 0.31), V2(0.085, 0.325), V2(0.085, 0.345),
                V2(0.03, 0.36), V2(0.02, 0.375), V2(0.0005, 0.377)
            ], k, .alloy, c)
        if l < 2 {
            for s in [Float(-1), 1] {
                m.bar(
                    [V3(s * 0.082, 0.30, 0), V3(s * 0.125, 0.29, 0), V3(s * 0.128, 0.24, 0), V3(s * 0.108, 0.22, 0)], .alloy, c, e: 2,
                    seg: 6
                ) { _ in V2(0.006, 0.006) }
            }
        }
    }
    /// wicker-clad demijohn
    static let demijohn = Good { m, l in
        let S = n(l, 36, 14, 7), c = V3(0.46, 0.32, 0.15),
            rows: [(Float, Float)] = [(0, 0.13), (0.03, 0.150), (0.10, 0.165), (0.19, 0.160), (0.25, 0.130), (0.29, 0.080)],
            N = n(l, 16, 5, 3)
        m.weave(
            (0...N).map { i in
                let t = Float(i) / Float(N) * 5, k = min(Int(t), 4), y = mix(rows[k].0, rows[k + 1].0, t - Float(k)),
                    r = mix(rows[k].1, rows[k + 1].1, t - Float(k))
                return (0..<S).map { j in
                    let a = -Float(j) / Float(S) * 2 * .pi, q = r + (l == 0 ? 0.003 * cos(a * 18 + (i % 2 == 0 ? 0 : .pi)) : 0)
                    return V3(cos(a) * q, y, sin(a) * q)
                }
            }, .felt, wrap: true, uv: { V2(Float($1) * 0.03, Float($0) * 0.02) }
        ) { i, j in (c * (l == 0 && (i + j / 2) % 2 == 0 ? 0.70 : 1), 1) }
        m.lathe(
            V3(0, 0.285, 0),
            [V2(0.082, 0), V2(0.040, 0.05), V2(0.026, 0.08), V2(0.026, 0.13), V2(0.031, 0.132), V2(0.031, 0.145), V2(0.022, 0.146)],
            n(l, 16, 8, 5), .lens, V3(0.045, 0.085, 0.040))
        m.lathe(V3(0, 0.43, 0), [V2(0.021, 0), V2(0.019, 0.022), V2(0.0005, 0.023)], 8, .felt, V3(0.50, 0.36, 0.20))
    }
    /// round hat box with a lid and a ribbon
    static let hatbox = Goods.dyed { m, l in
        let k = n(l, 30, 14, 7)
        m.lathe(.zero, [V2(0.150, 0), V2(0.150, 0.13)], k, .felt, one)
        m.lathe(.zero, [V2(0.155, 0.12), V2(0.156, 0.165), V2(0.152, 0.168), V2(0.0005, 0.169)], k, .felt, one * 0.86)
        if l < 2 {
            m.tint = 0
            m.lathe(.zero, [V2(0.1566, 0.136), V2(0.1566, 0.150)], k, .cloth, V3(0.80, 0.72, 0.56))
        }
    }
    /// a braid of onions or garlic, hung by its tied end at the origin
    static func braid(_ c: V3, _ s: Float) -> Good {
        Good { m, l in
            var r = RNG(31)
            if l == 2 {
                m.body([(-0.52, 0.03, 0.03), (-0.45, 0.06, 0.05), (-0.12, 0.05, 0.04), (0, 0.008, 0.008)], 6, .food, c * 0.8)
                return
            }
            m.bar(
                [V3(0, 0, 0), V3(0.004, -0.10, 0.012), V3(-0.003, -0.30, 0.012), V3(0, -0.50, 0.010)], .felt, V3(0.52, 0.42, 0.22), e: 2,
                seg: 6
            ) { V2(0.010 + 0.008 * $0, 0.010 + 0.005 * $0) }
            for i in 0..<(l == 0 ? 17 : 13) {
                let t = Float(i) / Float(l == 0 ? 17 : 13), a = Float(i) * 2.1,
                    q = V3(sin(a) * 0.030, -0.09 - t * 0.42, 0.028 + 0.016 * cos(a)), z = s * r.r(0.85, 1.12), T = Mesh()
                T.body(
                    [(-0.80, 0.03, 0.03), (-0.62, 0.55, 0.55), (-0.1, 1, 1), (0.40, 0.80, 0.80), (0.80, 0.28, 0.28), (1.25, 0.10, 0.10)].map
                    { (y: $0.0 * z, x: $0.1 * z, z: $0.2 * z) }, l == 0 ? 12 : 7, .lens, c
                ) { a, h in (0, c * (0.86 + 0.20 * sin(a * 44) * (1 - h))) }
                m.stamp(T, q, simd_quatf(angle: -sin(a) * 0.9, axis: V3(0, 0, 1)), one, one * r.r(0.85, 1.1))
            }
        }
    }
    static let garlic = braid(V3(0.82, 0.77, 0.70), 0.026), onions = braid(V3(0.60, 0.30, 0.10), 0.030)
    /// a cow bell on a strap; the origin is the nail
    static let bell = Good { m, l in
        m.bar(
            [V3(-0.045, -0.14, 0.05), V3(-0.030, -0.03, 0.03), V3(0, 0, 0.012), V3(0.030, -0.03, 0.03), V3(0.045, -0.14, 0.05)], .leather,
            V3(0.20, 0.09, 0.035), e: 5, seg: 6
        ) { _ in V2(0.004, 0.016) }
        m.body(
            l == 2
                ? [(-0.30, 0.075, 0.055), (-0.14, 0.05, 0.035), (-0.13, 0.001, 0.001)]
                : [
                    (-0.292, 0.060, 0.042), (-0.300, 0.078, 0.057), (-0.285, 0.076, 0.055), (-0.22, 0.064, 0.047), (-0.155, 0.054, 0.038),
                    (-0.140, 0.040, 0.026), (-0.138, 0.001, 0.001)
                ], n(l, 20, 10, 5), .gold, V3(0.66, 0.46, 0.20), sq: 3, at: V3(0, 0, 0.05))
    }
    /// a vinyl record, upright, for a frame
    static func disc(_ m: Mesh, _ c: V2, _ R: Float, _ z: Float, _ l: Int, _ label: V3) {
        let k = l == 0 ? 40 : 18
        for i in 0..<(l == 0 ? 5 : 1) {
            let r0 = R * (l == 0 ? 0.36 + 0.128 * Float(i) : 0.36), r1 = R * (l == 0 ? 0.36 + 0.128 * Float(i + 1) - 0.006 : 1)
            m.band(c, r0, r1, 0, 2 * .pi, z, k, .lens, V3(0.012, 0.012, 0.013))
        }
        m.band(c, R * 0.03, R * 0.36, 0, 2 * .pi, z, k / 2, .felt, label)
    }
}

extension Fit {
    enum Border { case thin(V3), gilt, mount(V3), battens, pins }
    /// something fixed to a wall. s: -1 left, 0 back, 1 right; u: where along it (x on the back wall, z on the sides). In `f` x runs along the wall, y is the height, z sticks out into the room
    func on(_ s: Float, _ u: Float, upTo l: Int = 1, _ f: (Mesh, Int) -> Void) {
        let p = s == 0 ? V3(u, 0, -d + 0.004) : V3(s * (w / 2 - 0.004), 0, u), q = simd_quatf(angle: -s * .pi / 2, axis: V3(0, 1, 0))
        each(l) { m, i in
            let t = Mesh()
            f(t, i)
            m.stamp(t, p, q, V3(1, 1, 1), V3(1, 1, 1))
        }
    }
    /// goods hung on a wall
    func hook(
        _ g: Good, _ s: Float, _ u: Float, _ y: Float, out z: Float = 0.02, k: Float = 1, _ dye: V3 = V3(1, 1, 1), tip: simd_quatf? = nil
    ) { put(g, s == 0 ? V3(u, y, -d + z) : V3(s * (w / 2 - z), y, u), -s * .pi / 2, V3(k, k, k), dye, tip: tip) }
    /// moulding round an opening of W x H that starts at height y; the profile goes outwards (x) and forwards (y)
    private static func rim(_ m: Mesh, _ W: Float, _ y: Float, _ H: Float, _ pr: [V2], _ mt: M, _ c: V3) {
        let k: [V2] = [V2(-1, -1), V2(1, -1), V2(1, 1), V2(-1, 1)]
        func P(_ i: Int, _ o: V2) -> V3 { V3(k[i % 4].x * (W / 2 + o.x), y + H / 2 + k[i % 4].y * (H / 2 + o.x), o.y) }
        for i in 0..<4 {
            for j in 0..<(pr.count - 1) {
                m.quad(
                    P(i, pr[j + 1]), P(i + 1, pr[j + 1]), P(i + 1, pr[j]), P(i, pr[j]), mt, c,
                    uv: (V2(0, pr[j + 1].x), V2(W, pr[j + 1].x), V2(W, pr[j].x), V2(0, pr[j].x)))
            }
        }
    }
    /// picture number k of this shop's own set, H tall, its lower edge at height y
    func hang(_ k: Int, _ s: Float, _ u: Float, _ y: Float, _ H: Float, _ b: Border, part: (V2, V2)? = nil) {
        if pics.isEmpty { return }
        let i = pics[k % pics.count]
        picture(i, s, u, y, H, b, part: part)
    }
    /// `part`: only this piece of it (from, to in shares of its width and height, seen upright)
    func picture(_ i: Int, _ s: Float, _ u: Float, _ y: Float, _ H: Float, _ b: Border, part: (V2, V2)? = nil) {
        let g = Gallery.uv(i), q = part ?? (V2(0, 0), V2(1, 1)), full: Float = Gallery.list[i].wide ? 341.0 / 256 : 256.0 / 341,
            W = H * full * (q.1.x - q.0.x) / (q.1.y - q.0.y)
        func at(_ x: Float, _ t: Float) -> V2 {
            let lo = g.0 + (g.1 - g.0) * x, hi = g.3 + (g.2 - g.3) * x
            return hi + (lo - hi) * t
        }
        on(s, u, upTo: 2) { m, l in
            let z: Float = 0.010
            m.quad(
                V3(-W / 2, y, z), V3(W / 2, y, z), V3(W / 2, y + H, z), V3(-W / 2, y + H, z), .gallery, V3(1, 1, 1),
                uv: (at(q.0.x, q.1.y), at(q.1.x, q.1.y), at(q.1.x, q.0.y), at(q.0.x, q.0.y)))
            if l == 2 { return }
            func line(_ p: [V2], _ o: Float, _ mt: M, _ c: V3) {
                let a = p.map { $0 + V2(o, 0) }
                Fit.rim(m, W, y, H, l == 0 ? a : [a[0], a[a.count / 2], a[a.count - 1]], mt, c)
            }
            switch b {
            case .thin(let c):
                line([V2(0, 0.010), V2(0, 0.022), V2(0.004, 0.025), V2(0.016, 0.025), V2(0.020, 0.021), V2(0.020, 0)], 0, .wood, c)
            case .gilt:
                line(
                    [
                        V2(0, 0.010), V2(0.004, 0.018), V2(0.012, 0.014), V2(0.026, 0.022), V2(0.040, 0.040), V2(0.052, 0.042),
                        V2(0.060, 0.032), V2(0.064, 0)
                    ], 0, .gold, V3(0.74, 0.52, 0.22))
            case .mount(let c):
                let t = H * 0.10
                Fit.rim(m, W, y, H, [V2(-0.002, 0.0125), V2(t, 0.0125)], .felt, V3(0.84, 0.82, 0.75))
                line([V2(0, 0.0125), V2(0, 0.024), V2(0.004, 0.027), V2(0.014, 0.027), V2(0.018, 0.022), V2(0.018, 0)], t, .wood, c)
            case .battens:
                for (a, e) in [(y - 0.012, y + 0.012), (y + H - 0.012, y + H + 0.012)] {
                    m.slab(-W / 2 - 0.012, W / 2 + 0.012, a, e, 0.0, 0.022, 9, .wood, V3(0.20, 0.10, 0.045), 31)
                }
                for x in [-W / 2 + 0.02, W / 2 - 0.02] {
                    m.beam(V3(x, y + H + 0.01, 0.012), V3(0, y + H + 0.13, 0.008), 0.003, .felt, V3(0.40, 0.32, 0.20))
                }
            case .pins:
                for x in [-W / 2 + 0.015, W / 2 - 0.015] {
                    for h in [y + 0.015, y + H - 0.015] {
                        m.slab(x - 0.005, x + 0.005, h - 0.005, h + 0.005, 0.010, 0.015, 9, .gold, Fit.brass, 31)
                    }
                }
            }
        }
    }
    /// plaster moulding where wall and ceiling meet, and under it a band of wall in another tone
    func cornice(_ c: V3, band: (from: Float, tone: V3)? = nil) {
        let a = -w / 2, b = w / 2, H = h
        each(1) { m, l in
            let pr: [V2] =
                l == 0
                ? [
                    V2(0.0, 0.135), V2(0.010, 0.132), V2(0.012, 0.115), V2(0.030, 0.095), V2(0.070, 0.050), V2(0.082, 0.032),
                    V2(0.094, 0.030), V2(0.096, 0.0)
                ] : [V2(0, 0.135), V2(0.030, 0.095), V2(0.096, 0)]
            for j in 0..<(pr.count - 1) {
                let p = pr[j], q = pr[j + 1]
                m.sheet(
                    V3(a + p.x, H - p.y, -self.d + p.x), V3(b - p.x, H - p.y, -self.d + p.x), V3(b - q.x, H - q.y, -self.d + q.x),
                    V3(a + q.x, H - q.y, -self.d + q.x), 0.6, .flat, c)
                m.sheet(
                    V3(a + p.x, H - p.y, 0), V3(a + p.x, H - p.y, -self.d + p.x), V3(a + q.x, H - q.y, -self.d + q.x),
                    V3(a + q.x, H - q.y, 0), 0.6, .flat, c)
                m.sheet(
                    V3(b - p.x, H - p.y, -self.d + p.x), V3(b - p.x, H - p.y, 0), V3(b - q.x, H - q.y, 0),
                    V3(b - q.x, H - q.y, -self.d + q.x), 0.6, .flat, c)
            }
        }
        if let k = band {
            let e: Float = 0.003, y = k.from, t = H - 0.13
            each(1) { m, l in
                let s: Float = l == 0 ? 0.32 : 0.6
                m.sheet(V3(a, y, -self.d + e), V3(b, y, -self.d + e), V3(b, t, -self.d + e), V3(a, t, -self.d + e), s, .plaster, k.tone)
                m.sheet(V3(a + e, y, 0), V3(a + e, y, -self.d), V3(a + e, t, -self.d), V3(a + e, t, 0), s, .plaster, k.tone)
                m.sheet(V3(b - e, y, -self.d), V3(b - e, y, 0), V3(b - e, t, 0), V3(b - e, t, -self.d), s, .plaster, k.tone)
                m.slab(a, b, y - 0.022, y, -self.d, -self.d + 0.018, 0.6, .flat, c, 11)
                m.slab(a, a + 0.018, y - 0.022, y, -self.d, 0, 0.6, .flat, c, 14)
                m.slab(b - 0.018, b, y - 0.022, y, -self.d, 0, 0.6, .flat, c, 14)
                m.quad(
                    V3(a + 0.018, y - 0.022, 0), V3(a + 0.018, y - 0.022, -self.d), V3(a + 0.018, y, -self.d), V3(a + 0.018, y, 0), .flat, c
                )
                m.quad(
                    V3(b - 0.018, y - 0.022, -self.d), V3(b - 0.018, y - 0.022, 0), V3(b - 0.018, y, 0), V3(b - 0.018, y, -self.d), .flat, c
                )
            }
        }
    }
    /// white tiles on both side walls up to height `y`
    private func tiled(_ top: Float, _ c: V3) {
        each { m, l in
            for s in [Float(-1), 1] {
                let X = s * (self.w / 2 - 0.006), k = [0.15, 0.45, 9][l] as Float
                var y = self.y0
                while y < top - 0.01 {
                    let e = min(y + k, top) - 0.005
                    if s < 0 {
                        m.sheet(V3(X, y, 0), V3(X, y, -self.d), V3(X, e, -self.d), V3(X, e, 0), 0.3, .lens, c)
                    } else {
                        m.sheet(V3(X, y, -self.d), V3(X, y, 0), V3(X, e, 0), V3(X, e, -self.d), 0.3, .lens, c)
                    }
                    y += k
                }
            }
        }
    }
    /// a rail with pegs
    private func pegs(_ s: Float, _ u: Float, _ y: Float, _ L: Float, _ N: Int, _ c: V3) {
        on(s, u) { m, l in
            m.slab(-L / 2, L / 2, y - 0.035, y + 0.035, 0, 0.020, 9, .wood, c, 31)
            for i in 0..<N {
                let x = (Float(i) + 0.5) / Float(N) * L - L / 2
                m.beam(V3(x, y, 0.015), V3(x, y + 0.012, 0.085), 0.016, .wood, c * 1.1)
                m.body(
                    [(-0.012, 0.006, 0.006), (0, 0.014, 0.014), (0.012, 0.006, 0.006)], l == 0 ? 8 : 4, .wood, c * 1.1,
                    at: V3(x, y + 0.013, 0.088))
            }
        }
    }

    /// pictures and tools of the trade on what would be bare wall
    func dress(_ name: String) {
        typealias F = Fittings
        let a = -w / 2, b = w / 2, turned = simd_quatf(angle: .pi, axis: V3(1, 0, 0)), black = V3(0.045, 0.040, 0.036), oak = Fit.oak,
            dark = V3(0.13, 0.060, 0.030), one = V3(1, 1, 1)
        switch name {
        case "boulangerie":
            cornice(V3(0.84, 0.83, 0.76), band: (2.36, V3(0.40, 0.50, 0.45)))
            hang(2, 1, -1.64, 2.44, 0.38, .gilt)
            hang(0, 1, -1.22, 1.32, 0.72, .thin(dark))
            hang(1, 1, -2.05, 1.32, 0.72, .mount(oak))
            aisle(-1, -0.95, -2.9, [2.40], .wood, Fit.oak, [([F.basket], 0.37, [one, one * 0.8, V3(1.15, 1.0, 0.8)])], deep: 0.30)
            // peels for the oven
            on(0, -1.62) { m, l in
                for (y, L, k) in [(Float(2.72), Float(0.62), Float(0.17)), (2.50, 0.50, 0.12)] {
                    m.beam(V3(-L, y, 0.03), V3(L * 0.35, y, 0.03), 0.028, .wood, Fit.oak)
                    let N = l == 0 ? 14 : 6
                    m.body(
                        [(0.020, 0.001, 0.001), (0.021, 1, 1), (0.036, 1, 1), (0.037, 0.001, 0.001)].map {
                            (y: $0.0, x: $0.1 * 0.30, z: $0.2 * k * 0.5)
                        }, N, .wood, Fit.oak * 1.12, sq: 4)
                    let q = simd_quatf(angle: .pi / 2, axis: V3(1, 0, 0)), from = m.v.count - N * 4
                    for i in max(from, 0)..<m.v.count {
                        let p = q.act(V3(m.v[i].px, m.v[i].py, m.v[i].pz)) + V3(L * 0.35 + 0.28, y, 0),
                            n = q.act(V3(m.v[i].nx, m.v[i].ny, m.v[i].nz))
                        (m.v[i].px, m.v[i].py, m.v[i].pz) = (p.x, p.y, p.z)
                        (m.v[i].nx, m.v[i].ny, m.v[i].nz) = (n.x, n.y, n.z)
                    }
                    for x in [-L * 0.7, L * 0.1] { m.beam(V3(x, y - 0.02, 0), V3(x, y - 0.02, 0.05), 0.008, .iron, Fit.iron) }
                }
            }
            // sieves
            on(0, 2.02) { m, l in
                for (x, y, R) in [(Float(-0.22), Float(2.66), Float(0.19)), (0.20, 2.60, 0.14)] {
                    m.band(V2(x, y), R - 0.010, R, 0, 2 * .pi, 0.085, l == 0 ? 36 : 14, .wood, Fit.oak, depth: 0.085)
                    m.band(V2(x, y), 0.001, R - 0.010, 0, 2 * .pi, 0.020, l == 0 ? 24 : 12, .felt, V3(0.40, 0.36, 0.28))
                }
            }
        case "fromagerie":
            cornice(V3(0.78, 0.76, 0.68))
            spread([F.churn, F.cauldron, F.basket], a + 0.3, b - 0.3, 2.69, -d + 0.23, gap: 0.46, miss: 0.1, run: false)
            hang(1, 1, -2.02, 1.40, 0.48, .thin(dark))
            hang(0, 1, -2.92, 1.32, 0.72, .thin(black))
            hang(2, 1, -2.02, 2.08, 0.72, .battens)
            pegs(1, -3.0, 2.62, 1.0, 4, oak * 0.6)
            for i in 0..<4 { hook(F.bell, 1, -2.625 - Float(i) * 0.25, 2.62, out: 0.075, k: 1.10 - Float(i) * 0.13) }
        case "cave":
            for z in [Float(-0.9), -1.9, -2.9, -3.9] { box(a, b, h - 0.16, h, z - 0.09, z + 0.09, .boards, V3(0.30, 0.18, 0.10), 25) }
            spread([F.demijohn], a + 0.2, b - 0.2, 2.66, -d + 0.19, gap: 0.40, miss: 0.12)
            hang(2, -1, -1.0, 1.32, 0.80, .battens)
            hang(0, 1, -0.88, 1.36, 0.74, .thin(dark))
            hang(1, 1, -2.7, 2.52, 0.42, .thin(dark))
        case "librairie":
            hang(0, -1, -0.44, 1.10, 0.66, .thin(black))
            hang(1, 1, -0.44, 1.10, 0.66, .thin(black))
            hang(2, -1, -0.44, 1.95, 0.72, .battens)
        case "opticien":
            cornice(V3(0.84, 0.84, 0.82))
            hang(0, 0, 0, 2.24, 0.66, .thin(V3(0.55, 0.55, 0.54)))
            hang(1, 1, -1.9, 2.14, 0.62, .thin(black))
            hang(2, -1, -1.9, 2.18, 0.50, .thin(black))
            on(1, -2.9) { m, l in
                Fit.rim(m, 0.42, 2.18, 0.42, [V2(0, 0.010), V2(0.006, 0.02), V2(0.020, 0.02), V2(0.024, 0)], .chrome, V3(0.72, 0.72, 0.72))
                m.quad(
                    V3(-0.21, 2.18, 0.010), V3(0.21, 2.18, 0.010), V3(0.21, 2.60, 0.010), V3(-0.21, 2.60, 0.010), .chrome,
                    V3(0.76, 0.76, 0.75))
            }
        // wooden lasts
        case "cordonnier":
            hang(0, 1, -1.5, 2.02, 0.56, .battens)
            hang(1, 1, -2.75, 1.32, 0.58, .thin(dark))
            hang(2, -1, -0.62, 1.35, 0.74, .thin(dark))
            pegs(0, 0, 2.88, w - 0.3, 7, dark)
            for i in 0..<7 {
                hook(
                    Goods.shoe, 0, (Float(i) + 0.5) / 7 * (w - 0.3) - (w - 0.3) / 2, 2.84, out: 0.10, V3(0.62, 0.42, 0.22),
                    tip: simd_quatf(angle: -1.35, axis: V3(1, 0, 0)))
            }
        case "pharmacie":
            cornice(V3(0.86, 0.87, 0.85), band: (2.62, V3(0.42, 0.56, 0.48)))
            let ink = [one, V3(1, 1, 1), V3(2.4, 0.9, 0.35)]
            spread([F.jar], a + 0.15, b - 0.15, 2.49, -d + 0.18, gap: 0.185, dyes: ink, turn: 0.3, miss: 0.05)
            for s in [Float(-1), 1] {
                var z: Float = -1.05
                while z > -d + 0.35 {
                    put(F.jar, V3(s * (w / 2 - 0.18), 2.49, z), -s * .pi / 2, k: 1, r.pick(ink))
                    z -= 0.19
                }
            }
        case "chocolatier":
            cornice(V3(0.62, 0.50, 0.36), band: (2.30, V3(0.24, 0.075, 0.050)))
            spread(
                [F.hatbox, F.cauldron, F.hatbox], a + 0.3, b - 0.3, 2.62, -d + 0.20, gap: 0.42,
                dyes: [V3(0.56, 0.25, 0.10), V3(0.05, 0.16, 0.18), V3(0.62, 0.52, 0.36)], miss: 0.05)
            hang(0, -1, -2.2, 2.37, 0.56, .gilt)
            hang(1, 1, -2.2, 2.37, 0.56, .gilt)
        case "cafe":
            cornice(V3(0.70, 0.62, 0.46), band: (2.42, V3(0.46, 0.17, 0.085)))
            hang(2, 0, a + 0.80, 1.62, 0.62, .thin(dark))
            hang(0, -1, -2.35, 1.40, 0.82, .thin(black))
            hang(1, -1, -3.20, 1.40, 0.82, .thin(black))
            hang(1, 1, -3.05, 1.46, 0.76, .thin(black))
            hang(0, 1, -0.95, 1.46, 0.76, .thin(black))
            pegs(-1, -4.25, 1.78, 0.9, 5, dark)
            for i in [0, 1, 3] {
                hook(
                    Goods.clothes[i % 4], -1, -3.89 - Float(i) * 0.18, 1.72, out: 0.12,
                    [V3(0.05, 0.055, 0.075), V3(0.22, 0.15, 0.09), one, V3(0.16, 0.05, 0.05)][i])
            }
        case "bistrot":
            cornice(V3(0.62, 0.50, 0.28), band: (2.36, V3(0.13, 0.055, 0.030)))
            hang(0, -1, -2.10, 1.38, 0.80, .thin(black))
            hang(2, -1, -3.15, 1.52, 0.52, .mount(dark))
            hang(1, 1, -2.95, 1.40, 0.78, .thin(black))
            hang(0, 1, -0.95, 1.52, 0.50, .mount(dark), part: (V2(0.12, 0.10), V2(0.90, 0.78)))
            pegs(1, -3.95, 1.82, 0.8, 4, dark)
            for i in 0..<2 {
                hook(
                    Goods.hat, 1, -3.75 - Float(i) * 0.4, 1.80, out: 0.12, [V3(0.10, 0.09, 0.08), V3(0.30, 0.22, 0.13)][i],
                    tip: simd_quatf(angle: 1.35, axis: V3(1, 0, 0)))
            }
        case "vaisselle":
            cornice(V3(0.72, 0.76, 0.74), band: (2.52, V3(0.30, 0.42, 0.42)))
            for s in [Float(-1), 1] {
                for i in 0..<8 {
                    hook(
                        Goods.faience[(i + (s > 0 ? 2 : 0)) % 4], s, -0.75 - Float(i) * 0.42, 2.76, out: 0.030, k: i % 2 == 0 ? 1.12 : 0.86)
                }
            }
            hang(0, -1, -0.60, 1.30, 0.72, .thin(V3(0.70, 0.68, 0.62)))
            hang(1, 1, -0.60, 1.30, 0.72, .thin(V3(0.70, 0.68, 0.62)))
        case "tailleur":
            cornice(V3(0.62, 0.56, 0.44))
            hang(0, 0, -0.52, 2.34, 0.62, .gilt)
            hang(1, 0, 0.52, 2.34, 0.62, .gilt)
            for i in 0..<5 {
                put(
                    F.hatbox, V3(a + 0.28, 2.40, -1.75 - Float(i) * 0.40), 0, k: 1,
                    [V3(0.10, 0.16, 0.13), V3(0.50, 0.42, 0.28), V3(0.20, 0.05, 0.05)][i % 3])
            }
            box(a, a + 0.42, 2.375, 2.40, -3.75, -1.5, .wood, V3(0.17, 0.09, 0.05), 15)
        case "mode":
            cornice(V3(0.82, 0.78, 0.72), band: (2.44, V3(0.62, 0.40, 0.34)))
            hang(0, 0, -0.52, 2.50, 0.46, .mount(oak))
            hang(1, 0, 0.52, 2.50, 0.46, .mount(oak))
            hang(1, -1, -0.62, 1.35, 0.62, .mount(oak))
            hang(0, 1, -0.62, 1.35, 0.62, .mount(oak))
        case "primeur":
            tiled(1.52, V3(0.78, 0.80, 0.76))
            cornice(V3(0.74, 0.74, 0.66))
            hang(0, 0, 0, 2.56, 0.44, .thin(black))
            hang(1, -1, -1.45, 1.72, 1.02, .battens)
            hang(2, 1, -1.35, 1.70, 0.82, .thin(oak * 0.6))
            pegs(-1, -2.85, 2.52, 1.3, 6, oak * 0.7)
            for i in 0..<6 { hook(i % 2 == 0 ? F.garlic : F.onions, -1, -2.31 - Float(i) * 0.217, 2.52, out: 0.075) }
            pegs(1, -2.75, 2.42, 1.3, 3, oak * 0.7)
            for i in 0..<3 {
                hook(
                    F.basket, 1, -2.32 - Float(i) * 0.433, 2.12, out: 0.20, k: 1 - Float(i % 2) * 0.12,
                    [one, one * 0.75, V3(1.1, 1, 0.8)][i])
            }
        case "antiquaire":
            cornice(V3(0.70, 0.64, 0.52))
            hang(0, 0, -0.2, 1.62, 0.78, .gilt)
            hang(1, 0, -1.22, 1.55, 0.74, .gilt)
            hang(2, 0, 1.12, 1.80, 0.56, .gilt)
            hang(3, 0, 2.05, 1.62, 0.52, .gilt)
            hang(3, 0, 1.12, 2.62, 0.30, .gilt, part: (V2(0.45, 0.25), V2(0.95, 0.85)))
            hang(2, 0, -2.25, 1.50, 0.50, .gilt, part: (V2(0.30, 0.10), V2(0.72, 1.0)))
            hang(0, 0, -2.25, 2.35, 0.42, .gilt, part: (V2(0.52, 0.0), V2(1.0, 0.75)))
            // mirrors
            hang(3, -1, -2.55, 1.60, 0.60, .gilt)
            hang(2, 1, -1.75, 1.55, 0.72, .gilt)
            hang(1, 1, -2.85, 1.66, 0.44, .gilt, part: (V2(0.18, 0.12), V2(0.82, 0.68)))
            hang(0, -1, -3.55, 1.70, 0.44, .gilt, part: (V2(0.0, 0.1), V2(0.55, 1.0)))
            for (s, u, y, W, H) in [
                (Float(-1), Float(-1.45), Float(1.42), Float(0.62), Float(1.05)), (1, -3.75, 1.45, 0.50, 0.80), (0, -0.2, 2.62, 0.72, 0.36)
            ] {
                on(s, u, upTo: 2) { m, l in
                    m.quad(
                        V3(-W / 2, y, 0.010), V3(W / 2, y, 0.010), V3(W / 2, y + H, 0.010), V3(-W / 2, y + H, 0.010), .chrome,
                        V3(0.74, 0.73, 0.70))
                    if l < 2 {
                        Fit.rim(
                            m, W, y, H,
                            l == 0
                                ? [V2(0, 0.010), V2(0.006, 0.022), V2(0.030, 0.016), V2(0.055, 0.045), V2(0.075, 0.040), V2(0.080, 0)]
                                : [V2(0, 0.010), V2(0.05, 0.045), V2(0.08, 0)], .gold, V3(0.74, 0.52, 0.22))
                    }
                }
            }
        // framed records
        case "disquaire":
            hang(0, -1, -1.45, 1.22, 0.92, .thin(black))
            hang(1, -1, -2.40, 1.22, 0.92, .thin(black))
            hang(2, -1, -3.35, 1.22, 0.92, .thin(black))
            for (i, z) in [Float(-1.95), -2.55, -3.15].enumerated() {
                let X: Float = 0.72, t = [V3(0.62, 0.10, 0.05), V3(0.70, 0.50, 0.10), V3(0.06, 0.24, 0.30)][i]
                each(1) { m, l in
                    let q = Mesh()
                    q.quad(
                        V3(-0.21, 1.42, 0.006), V3(0.21, 1.42, 0.006), V3(0.21, 1.84, 0.006), V3(-0.21, 1.84, 0.006), .felt,
                        V3(0.80, 0.78, 0.70))
                    F.disc(q, V2(0, 1.63), 0.155, 0.012, l, t)
                    Fit.rim(
                        q, 0.42, 1.42, 0.42,
                        l == 0
                            ? [V2(0, 0.006), V2(0.004, 0.028), V2(0.020, 0.028), V2(0.022, 0)]
                            : [V2(0, 0.006), V2(0.010, 0.028), V2(0.022, 0)], .wood, black)
                    m.stamp(q, V3(X - 0.006, 0, z), simd_quatf(angle: -.pi / 2, axis: V3(0, 1, 0)), one, one)
                }
            }
        case "tabac":
            cornice(V3(0.66, 0.60, 0.46), band: (2.44, V3(0.66, 0.58, 0.40)))
            hang(0, 1, -0.72, 1.32, 0.72, .thin(dark))
            hang(1, 1, -1.50, 2.20, 0.42, .thin(dark))
            hang(1, 0, -1.2, 2.10, 0.52, .thin(dark))
            hang(0, 0, -0.35, 2.06, 0.60, .thin(dark))
        // bunches drying head down
        case "fleuriste":
            cornice(V3(0.52, 0.58, 0.48))
            hang(0, -1, -1.75, 1.42, 0.74, .mount(oak))
            hang(1, 1, -1.75, 1.42, 0.74, .mount(oak))
            for s in [Float(-1), 1] {
                on(s, -2.55) { m, l in
                    m.beam(V3(-1.35, 2.82, 0.16), V3(1.35, 2.82, 0.16), 0.020, .iron, Fit.iron)
                    for x in [Float(-1.2), 0, 1.2] { m.beam(V3(x, 2.82, 0), V3(x, 2.82, 0.17), 0.014, .iron, Fit.iron) }
                }
                for i in 0..<6 {
                    let z: Float = -1.42 - Float(i) * 0.44
                    put(
                        Goods.bunches[[8, 4, 9, 6, 7, 3][(i + (s > 0 ? 3 : 0)) % 6]], V3(s * (w / 2 - 0.17), 2.80, z), Float(i) * 1.3,
                        V3(0.72, 0.95, 0.72), V3(1, 1, 1), tip: turned)
                }
            }
        default: break
        }
    }
}

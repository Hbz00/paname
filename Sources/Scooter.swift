import Foundation
import simd

/// The city scooter: apron with two slanted lights, flat floor, stepped seat, engine beside the rear wheel.
enum Scooter {
    typealias P = CarForm.P
    typealias Tri = CarForm.Tri
    typealias K = CarForm.K
    static let R: Float = 0.23, base: Float = 1.25, zf: Float = 0.625, zr: Float = -0.625, black = CarParts.black
    private static func sec(_ x: Float, _ y: Float, _ w: Float, _ c: Float, _ h: Float, _ e: Float) -> Float {
        let h = max(h, 0.004)
        return (pow(pow(abs(x) / w, e) + pow(abs(y - c) / h, e), 1 / e) - 1) * min(w, h)
    }

    // ---- shapes, as fields (negative inside)
    private static let bW = Curve([
        (-0.88, 0.040), (-0.80, 0.078), (-0.70, 0.122), (-0.55, 0.160), (-0.40, 0.172), (-0.25, 0.158), (-0.14, 0.128), (-0.05, 0.085)
    ])
    private static let bT = Curve([
        (-0.88, 0.792), (-0.75, 0.786), (-0.60, 0.768), (-0.40, 0.748), (-0.25, 0.736), (-0.14, 0.712), (-0.05, 0.640)
    ])
    private static let bB = Curve([
        (-0.88, 0.715), (-0.80, 0.672), (-0.70, 0.610), (-0.55, 0.520), (-0.40, 0.438), (-0.25, 0.372), (-0.14, 0.338), (-0.05, 0.320)
    ])
    static func body(_ q: V3) -> Float {
        let z = clampf(q.z, -0.88, -0.05), t = bT(z), b = bB(z), c = (t + b) / 2, l: Float = 0.560 - 0.24 * (q.z + 0.30),
            g = (q.y - l) / 0.040
        let w = bW(z) - 0.0105 * exp(-g * g) * smooth(-0.84, -0.70, q.z) + 0.006 * Assembly.ease(l - 0.01, l + 0.03, q.y)
        return CarForm.smax(CarForm.smax(sec(q.x, q.y, w, c, (t - b) / 2, 2.7), -0.868 - q.z, 0.05), q.z + 0.062, 0.05)
    }
    private static let sT = Curve([
        (-0.77, 0.838), (-0.70, 0.848), (-0.60, 0.842), (-0.545, 0.826), (-0.49, 0.804), (-0.36, 0.795), (-0.25, 0.787), (-0.12, 0.776),
        (-0.02, 0.752)
    ])
    private static let sW = Curve([
        (-0.77, 0.082), (-0.70, 0.112), (-0.55, 0.140), (-0.40, 0.146), (-0.25, 0.134), (-0.12, 0.104), (-0.02, 0.070)
    ])
    static func seat(_ q: V3) -> Float {
        let z = clampf(q.z, -0.77, -0.02), t = sT(z), b = bT(z) - 0.030, u = q.x / sW(z)
        return CarForm.smax(
            CarForm.smax(sec(q.x, q.y, sW(z), b, t - b - 0.010 * min(u * u, 1), 3.0), -0.772 - q.z, 0.045), q.z + 0.026, 0.045)
    }
    private static let aF = Curve([
        (0.25, 0.350), (0.34, 0.388), (0.46, 0.462), (0.56, 0.514), (0.68, 0.530), (0.80, 0.512), (0.90, 0.478), (0.98, 0.440)
    ])
    private static let aW = Curve([
        (0.25, 0.120), (0.36, 0.172), (0.46, 0.200), (0.60, 0.218), (0.74, 0.220), (0.86, 0.192), (0.93, 0.142), (0.98, 0.100)
    ])
    private static let aB = Curve([(0.25, 0.300), (0.40, 0.326), (0.60, 0.350), (0.80, 0.366), (0.98, 0.372)])
    private static func apronBack(_ y: Float) -> Float { aB(clampf(y, 0.25, 0.98)) }
    static func apron(_ q: V3) -> Float {
        let y = clampf(q.y, 0.25, 0.98), x2 = q.x * q.x, u = q.x / aW(y)
        var f = (q.z - (aF(y) - 2.35 * x2 - 0.020 * u * u * u * u)) * 0.88
        let d = (abs(q.x) - 0.066 - 0.05 * smooth(0.6, 0.85, q.y)) / 0.020
        f += 0.0065 * smooth(-1, 1, d) * smooth(0.38, 0.50, q.y) * smooth(0.95, 0.86, q.y)
        let bk = (apronBack(y) + 0.10 * abs(q.x) * u * u - q.z) * 0.95
        return CarForm.smax(
            CarForm.smax(CarForm.smax(f, (abs(q.x) - aW(y)) * 0.92, 0.030), bk, 0.022), max(q.y - 0.955, 0.262 - q.y), 0.040)
    }
    static func cowl(_ q: V3) -> Float {
        let k = V3(q.x, q.y - 0.992 - 0.16 * (q.z - 0.42), q.z - 0.425)
        let e = Solid.egg(k, V3(0.135, 0.070, 0.105), 2.5)
        return CarForm.smax(e, (k.y * 0.80 - k.z * 0.60) - 0.066, 0.018)
    }

    /// half of a small solid, its symmetric twin is added when it is laid down
    private static func half(_ a: V3, _ b: V3, _ n: (Int, Int, Int), _ reach: Float, _ f: (V3) -> Float) -> [Tri] {
        var t = Solid.pod(a, b, n, reach: reach, f)
        CarForm.split(&t, [0], nil) { $0.x }
        return t.filter { $0.a.p.x + $0.b.p.x + $0.c.p.x > 1e-4 }
    }
    /// a joint 3.4 mm wide where f is 0: cut on both sides, so that it is there however large the triangles are
    private static func band(_ t: inout [Tri], _ f: @escaping (V3) -> Float) {
        let side = 40
        CarForm.split(&t, [0], side, f)
        CarForm.split(&t, [0], K.gap) { f($0) - 0.0017 }
        CarForm.split(&t, [side], K.gap) { -0.0017 - f($0) }
        for i in t.indices where t[i].k == side { t[i].k = 0 }
    }
    private static func of(_ t: [Tri], _ k: Int...) -> [Tri] { t.filter { k.contains($0.k) } }
    private static func on(_ f: (V3) -> Float, _ o: V3, _ d: V3, _ far: Float = 0.4) -> P {
        var t = far, s: Float = 0.01
        while t > 0.002 {
            let v = f(o + d * t)
            if v < 0 { break }
            s = clampf(v * 0.7, 0.0015, 0.05)
            t -= s
        }
        var a = max(t, 0), b = a + s
        for _ in 0..<11 {
            let m = (a + b) / 2
            if f(o + d * m) < 0 { a = m } else { b = m }
        }
        let p = o + d * a, e: Float = 0.0012
        return P(
            p: p,
            n: simd_normalize(
                V3(
                    f(p + V3(e, 0, 0)) - f(p - V3(e, 0, 0)), f(p + V3(0, e, 0)) - f(p - V3(0, e, 0)),
                    f(p + V3(0, 0, e)) - f(p - V3(0, 0, e)))))
    }
    static func face(_ x: Float, _ y: Float) -> P { on(apron, V3(x, y, 0.36), V3(0, 0, 1)) }
    static func flank(_ z: Float, _ y: Float) -> P { on(body, V3(0, y, z), V3(1, 0, 0)) }
    /// front lights: two slanted slits
    private static let slit = Line(
        CarForm.loop(
            [V3(0.074, 0.850, 0.007), V3(0.098, 0.852, 0.007), V3(0.176, 0.700, 0.007), V3(0.178, 0.662, 0.007), V3(0.160, 0.668, 0.007)],
            0.006))
    private static func headD(_ q: V3) -> Float { sec(q.x, q.y, 0.082, 0.990, 0.036, 2.6) }
    private static func tailD(_ q: V3) -> Float {
        let y = q.y - 0.742
        return max(abs(y) - 0.021 - 0.10 * max(-q.z - 0.80, 0), q.z + 0.735 + 0.6 * abs(y))
    }

    static func build(_ lod: Int) -> Mesh {
        let m = Mesh(), fine = lod == 0, one = CarParts.one, q = min(lod, 2)
        // ---- rear body
        var b = half(V3(0, 0.54, -0.20), V3(0, 0.715, -0.72), [(16, 64, 112), (7, 18, 32), (3, 7, 14)][q], 0.36, body)
        if lod < 2 {
            CarForm.split(&b, [0], K.tail, near: { $0.z < -0.70 }, tailD)
            CarForm.split(&b, [0], K.plastic) { p in max(p.y - (0.500 - 0.30 * (p.z + 0.30)), p.z + 0.06) }
            if fine {
                let l: (V3) -> Float = { p in p.y - (0.500 - 0.30 * (p.z + 0.30)) }
                CarForm.split(&b, [0], K.gap) { l($0) - 0.0032 }
                band(&b) { p in p.z + 0.150 - 0.25 * (p.y - 0.6) }
            }
        }
        m.tint = 1
        m.lay(of(b, 0), .paint, one)
        m.tint = 0
        m.lay(of(b, K.plastic), .trim, black)
        m.lay(of(b, K.gap), .flat, Assembly.slot, sink: 0.0025)
        m.lay(of(b, K.tail), .lens, V3(0.20, 0.006, 0.005))
        // ---- seat, with a seam and piping
        var s = half(V3(0, 0.765, -0.14), V3(0, 0.790, -0.66), [(12, 40, 64), (6, 18, 30), (3, 7, 12)][q], 0.30, seat)
        let seam: (V3) -> Float = { p in p.y - (sT(clampf(p.z, -0.77, -0.02)) - 0.024) }
        if lod < 2 { CarForm.split(&s, [0], 1, seam) }
        m.lay(of(s, 0), .leather, V3(0.022, 0.021, 0.021), uv: 1.4)
        m.lay(of(s, 1), .leather, V3(0.030, 0.029, 0.028), uv: 1.4)
        if fine {
            for sd in [Float(1), -1] {
                m.bar(
                    (0...30).map {
                        let z = mix(-0.045, -0.755, Float($0) / 30), y = sT(z) - 0.024
                        return CarParts.X(on(seat, V3(0, y, z), V3(1, 0, 0), 0.25).p, sd)
                    }, .leather, V3(0.05, 0.048, 0.046), e: 2, seg: 6
                ) { _ in V2(0.0024, 0.0024) }
            }
        }
        // ---- apron: painted front, dark spine and dark inside
        var a = half(V3(0, 0.40, 0.385), V3(0, 0.84, 0.425), [(14, 34, 88), (7, 16, 36), (3, 6, 14)][q], 0.32, apron)
        var slitCut: [CarForm.Cut] = []
        let inner: (V3) -> Float = { p in p.z - (apronBack(p.y) + 0.026 + 0.12 * abs(p.x) * abs(p.x) / 0.2) }
        CarForm.split(&a, [0], K.plastic, inner)
        if fine { CarForm.split(&a, [0], K.gap) { inner($0) - 0.0024 } }
        if lod < 2 {
            let xy: (V3) -> Float = { slit(V2($0.x, $0.y)) }
            if fine { CarForm.split(&a, [0], K.seal, near: { $0.z > 0.40 }) { xy($0) - 0.0030 } }
            slitCut = CarForm.split(&a, [0, K.seal], K.lamp, near: { $0.z > 0.40 }, xy)
            CarForm.split(&a, [0], K.gloss, near: { $0.z > 0.42 }) { p in
                max(abs(p.x) - (0.030 + 0.20 * max(p.y - 0.52, 0) * smooth(1.05, 0.70, p.y)), 0.50 - p.y)
            }
        }
        m.tint = 1
        m.lay(of(a, 0), .paint, one)
        m.tint = 0
        m.lay(of(a, K.plastic), .trim, black * 1.15)
        m.lay(of(a, K.gap), .flat, Assembly.slot, sink: 0.0012)
        m.lay(of(a, K.gloss, K.seal), .lens, CarParts.gloss)
        if lod < 2 {
            Assembly.lampBox(m, of(a, K.lamp), slitCut, depth: 0.018, lod, box: V3(0.030, 0.031, 0.033), edge: V3(0.05, 0.051, 0.054))
            CarParts.guide(m, slitLine(lod), sink: 0.009, V2(0.0046, 0.004), .lens, CarParts.clear, lod)
        }
        if fine {
            for k in 0..<5 {
                let y = 0.565 + Float(k) * 0.0165, w = 0.022 + 0.16 * max(y - 0.52, 0) * 0.6
                m.bar(
                    [-w, 0, w].map {
                        let p = face(abs($0), y)
                        return V3($0, y, p.p.z + 0.0004)
                    }, .trim, black, e: 3, seg: 6, side: V3(0, 1, 0)
                ) { _ in V2(0.0038, 0.0030) }
            }
            // glove box, hook, lock
            m.place(V3(0, 0.735, apronBack(0.735) - 0.0045), yaw: .pi) { g in
                g.slab(.zero, 0.112, 0.062, 0.006, 0.020, .trim, black * 1.3, seg: 6)
                g.slab(V3(0, 0.045, 0.003), 0.024, 0.007, 0.004, 0.006, .trim, black * 0.7)
            }
            m.bar(
                Craft.curve([V3(0, 0.655, 0.352), V3(0, 0.652, 0.322), V3(0, 0.632, 0.312), V3(0, 0.622, 0.322)], 10), .chrome,
                V3(0.5, 0.5, 0.51), e: 2, seg: 8
            ) { _ in V2(0.0045, 0.0045) }
            m.place(V3(0.078, 0.862, apronBack(0.862) - 0.004), yaw: .pi) { g in
                g.pill(.zero, V3(0.017, 0.017, 0.007), .chrome, V3(0.42, 0.42, 0.43), n: 2.4, seg: 18)
                g.box(V3(0, 0, 0.007), V3(0.0022, 0.013, 0.002), .flat, Assembly.slot)
            }
        }
        // ---- floor
        let fl: (V3) -> Float = { p in Solid.box(p - V3(0, 0.281, 0.105), V3(0.190 - 0.045 * smooth(0.1, 0.35, p.z), 0.0385, 0.262), 0.026)
        }
        var f = half(V3(0, 0.281, -0.05), V3(0, 0.281, 0.26), [(10, 16, 44), (5, 8, 22), (2, 3, 12)][q], 0.40, fl)
        CarForm.split(&f, [0], K.plastic) { 0.3095 - $0.y }
        CarForm.split(&f, [0], K.plastic) { $0.y - 0.262 }
        m.tint = 1
        m.lay(of(f, 0), .paint, one)
        m.tint = 0
        m.lay(of(f, K.plastic), .trim, black)
        if lod < 2 {
            for k in 0..<(fine ? 9 : 5) {
                let x = mix(-0.146, 0.146, Float(k) / (fine ? 8 : 4))
                m.bar([V3(x, 0.3205, -0.09), V3(x, 0.3205, 0.27)], .trim, black * 0.8, e: 4, seg: fine ? 8 : 4, side: V3(1, 0, 0)) { _ in
                    V2(0.0085, 0.0030)
                }
            }
        }
        m.box(V3(0, 0.235, 0.06), V3(0.17, 0.05, 0.46), .flat, V3(0.010, 0.010, 0.010))
        engine(m, lod)
        // ---- tail: plate arm, inner guard, grab rail
        m.bar(
            Craft.curve([V3(0, 0.690, -0.800), V3(0, 0.600, -0.862), V3(0, 0.470, -0.905), V3(0, 0.405, -0.915)], [14, 6, 3][q]), .trim,
            black, e: 4, seg: [16, 8, 4][q], side: V3(1, 0, 0)
        ) { t in V2(mix(0.045, 0.082, smooth(0.1, 0.7, t)), 0.007) }
        m.place(V3(0, 0.520, -0.912), yaw: .pi, pitch: 0.14) { g in
            let w: Float = 0.105, h: Float = 0.0225 * 2.4
            if lod < 2 { g.slab(V3(0, 0, -0.001), w + 0.005, h + 0.005, 0.006, 0.006, .trim, black, seg: 2) }
            g.quad(
                V3(-w, -h, 0.0006), V3(w, -h, 0.0006), V3(w, h, 0.0006), V3(-w, h, 0.0006), .plate,
                uv: (V2(0, 0.115), V2(0.5, 0.115), V2(0.5, 0.010), V2(0, 0.010)), n: V3(0, 0, 1))
        }
        for sd in [Float(1), -1] {
            m.bar(
                Craft.curve(
                    [
                        V3(0.128, 0.770, -0.560), V3(0.142, 0.795, -0.640), V3(0.122, 0.806, -0.770), V3(0.060, 0.808, -0.850),
                        V3(0, 0.808, -0.862)
                    ].map { CarParts.X($0, sd) }, [18, 8, 4][q]), .trim, V3(0.05, 0.05, 0.052), e: 2.4, seg: [12, 6, 4][q],
                side: V3(0, 1, 0)
            ) { _ in V2(0.0105, 0.0125) }
        }
        if lod < 2 {
            for sd in [Float(1), -1] {
                let p = V3(sd * 0.112, 0.655, -0.800)
                m.bar([V3(sd * 0.050, 0.662, -0.795), p], .trim, black, e: 2, seg: 8) { _ in V2(0.007, 0.007) }
                m.pill(p + V3(sd * 0.030, 0, -0.004), V3(0.034, 0.0135, 0.016), .lens, V3(0.36, 0.13, 0.02), n: 2.8, seg: fine ? 18 : 8)
            }
        }
        return m
    }
    private static func slitLine(_ lod: Int) -> [P] {
        let n = [36, 18, 6][min(lod, 2)]
        return (0...n).map {
            let t = Float($0) / Float(n)
            return face(mix(0.088, 0.167, t), mix(0.840, 0.682, t))
        }
    }

    /// what the hands steer with: cowl, headlamp, instrument, screen and bars, in the scooter's own space
    private static func helm(_ lod: Int) -> Mesh {
        let m = Mesh(), fine = lod == 0, one = CarParts.one, q = min(lod, 2)
        // ---- handlebar cowl, headlamp, instrument
        var c = half(V3(-0.055, 0.985, 0.425), V3(0.055, 0.985, 0.425), [(14, 12, 72), (7, 6, 32), (3, 2, 14)][q], 0.20, cowl)
        var hc: [CarForm.Cut] = []
        if lod < 2 {
            hc = CarForm.split(&c, [0], K.lamp, near: { $0.z > 0.45 }, headD)
            if fine { CarForm.split(&c, [0], K.gloss, near: { $0.z > 0.44 }) { headD($0) - 0.0048 } }
            CarForm.split(&c, [0], K.plastic, near: { $0.z < 0.46 }) { p in p.z - 0.402 }
            CarForm.split(&c, [K.plastic, 0], K.screen, near: { $0.y > 0.99 && $0.z < 0.46 }) { p in sec(p.x, p.z, 0.070, 0.385, 0.036, 3) }
        }
        m.tint = 1
        m.lay(of(c, 0), .paint, one)
        m.tint = 0
        m.lay(of(c, K.plastic), .trim, black)
        m.lay(of(c, K.screen, K.gloss), .lens, CarParts.gloss)
        if lod < 2 {
            Assembly.lampBox(m, of(c, K.lamp), hc, depth: 0.026, lod, box: V3(0.40, 0.405, 0.415), edge: V3(0.50, 0.505, 0.52)) { p in
                0.026 * smooth(0, -0.014, headD(p)) + 0.0022 * sin(p.x * 380) * smooth(-0.014, -0.022, headD(p))
            }
            CarParts.projector(m, on(cowl, V3(0.036, 0.990, 0.42), V3(0, 0, 1)), V3(0, -0.02, 1), 0.0195, sink: 0.018, lod)
        } else {
            m.pill(V3(0, 0.990, 0.512), V3(0.078, 0.034, 0.016), .lens, V3(0.26, 0.265, 0.27), n: 2.6, seg: 8)
        }
        // small smoked screen
        if lod < 2 {
            let n = fine ? 12 : 5
            m.weave(
                (0...n).map { i in
                    let t = Float(i) / Float(n)
                    return (0...n).map { j in
                        let u = mix(-1, 1, Float(j) / Float(n)), w = mix(0.108, 0.070, t * t)
                        return V3(u * w, 1.036 + 0.135 * t - 0.020 * u * u * t, 0.488 - 0.075 * t - 0.045 * u * u)
                    }
                }, .glass, wrap: false, uv: { i, j in V2(Float(j), Float(i)) * 0.1 }
            ) { _, _ in (V3(0.2, 0.2, 0.2), 1) }
        }
        bars(m, lod)
        return m
    }

    /// bars, grips, levers, mirrors
    private static func bars(_ m: Mesh, _ lod: Int) {
        let q = min(lod, 2), g = [16, 8, 4][q], steel = V3(0.46, 0.46, 0.475)
        for s in [Float(1), -1] {
            func X(_ v: V3) -> V3 { CarParts.X(v, s) }
            let a = V3(0.212, 1.048, 0.172), b = V3(0.306, 1.054, 0.092), d = simd_normalize(b - a)
            m.bar(
                Craft.curve([V3(0.085, 1.000, 0.405), V3(0.142, 1.020, 0.360), V3(0.178, 1.038, 0.270), a, b].map(X), [18, 8, 4][q]),
                .chrome, steel, e: 2, seg: g
            ) { _ in V2(0.011, 0.011) }
            if lod == 0 {
                let n = 26
                m.bar((0...n * 2).map { X(a + (b - a) * (Float($0) / Float(n * 2))) }, .rubber, black, e: 2, seg: 18) { t in
                    let k = (t * Float(n)).truncatingRemainder(dividingBy: 1)
                    let r: Float = t < 0.05 || t > 0.96 ? 0.0185 : 0.0160 + (k < 0.5 ? 0.0011 : 0)
                    return V2(r, r)
                }
            } else {
                m.bar([X(a), X(b)], .rubber, black, e: 2, seg: g) { _ in V2(0.0165, 0.0165) }
            }
            m.bar([X(b), X(b + d * 0.018)], .chrome, steel, e: 2, seg: g) { _ in V2(0.0150, 0.0150) }
            m.pill(X(V3(0.190, 1.043, 0.222)), V3(0.024, 0.022, 0.026), .trim, black, n: 3, seg: [16, 8, 6][q])
            if lod < 2 {
                m.pill(X(V3(0.184, 1.071, 0.246)), V3(0.024, 0.014, 0.019), .trim, black, n: 3.5, seg: 12)
                m.pill(X(V3(0.184, 1.086, 0.246)), V3(0.022, 0.0025, 0.017), .chrome, steel * 0.7, n: 4, seg: 12)
                m.bar(
                    Craft.curve(
                        [V3(0.192, 1.043, 0.246), V3(0.232, 1.048, 0.232), V3(0.284, 1.050, 0.188), V3(0.330, 1.052, 0.128)].map(X),
                        lod == 0 ? 14 : 5), .alloy, steel * 1.1, e: 2.4, seg: lod == 0 ? 10 : 5, side: V3(0, 1, 0)
                ) { t in V2(0.0075 - 0.0015 * t, 0.0045 + 0.002 * smooth(0.93, 1, t)) }
            }
            // mirror on its stalk
            m.bar(
                Craft.curve(
                    [V3(0.180, 1.070, 0.258), V3(0.200, 1.120, 0.296), V3(0.240, 1.195, 0.330), V3(0.262, 1.222, 0.334)].map(X),
                    [14, 6, 3][q]), .trim, black, e: 2, seg: [10, 6, 4][q]
            ) { _ in V2(0.0052, 0.0052) }
            let c = X(V3(0.282, 1.238, 0.334)), h = V3(0.066, 0.040, 0.024)
            if lod == 2 {
                m.pill(c, h, .trim, black, n: 3, seg: 6)
                continue
            }
            m.place(c, yaw: s * 0.12) { k in
                var t = Solid.pod(V3(-0.030, 0, 0), V3(0.030, 0, 0), lod == 0 ? (12, 10, 44) : (5, 4, 18), reach: 0.12) { p in
                    CarForm.smax(Solid.egg(V3(p.x, p.y - 0.12 * p.x * s, p.z), h, 2.7), -0.010 - p.z, 0.004)
                }
                for i in t.indices { t[i].k = 0 }
                k.lay(t, .trim, black, sides: [1])
                k.place(V3(0, 0, -0.0102), yaw: .pi) { e in
                    e.slab(V3(0, 0, 0.0014), h.x * 0.88, h.y * 0.86, 0.002, h.y * 0.46, .chrome, V3(0.80, 0.82, 0.84), seg: 6)
                }
            }
        }
    }
    /// engine and gear case on the left, silencer on the right, shock absorbers, stand
    private static func engine(_ m: Mesh, _ lod: Int) {
        let q = min(lod, 2), g = [24, 12, 6][q], cast = V3(0.16, 0.162, 0.168), k = [22, 10, 4][q]
        // belt case
        let o = (0..<max(k * 2, 10)).map { i -> V2 in
            let a = Float(i) / Float(max(k * 2, 10)) * 2 * .pi, u = cos(a), v = sin(a)
            return V2(u > 0 ? -0.300 + 0.115 * u : -0.610 + 0.098 * u, (u > 0 ? 0.322 : 0.262) + v * (u > 0 ? 0.090 : 0.082))
        }
        func case_(_ grow: Float, _ x: Float) -> [V3] {
            let c = V2(-0.45, 0.295)
            return o.map {
                let e = $0 + norm($0 - c) * grow
                return V3(x, e.y, e.x)
            }
        }
        m.weave(
            [case_(0, 0.060), case_(0, 0.126), case_(-0.006, 0.134), case_(-0.020, 0.136), case_(-0.030, 0.131), case_(-0.075, 0.131)],
            .trim, wrap: true, uv: { i, j in V2(Float(j), Float(i)) * 0.05 }
        ) { i, _ in (i < 3 ? cast : cast * 0.55, 1) }
        m.box(V3(0.131 - 0.004, 0.300, -0.45), V3(0.008, 0.085, 0.34), .trim, cast * 0.55)
        if lod == 0 {
            for i in 0..<9 {
                let a = Float(i) / 9 * 2 * .pi,
                    p = V2(cos(a) > 0 ? -0.300 + 0.104 * cos(a) : -0.610 + 0.088 * cos(a), (cos(a) > 0 ? 0.322 : 0.262) + sin(a) * 0.076)
                m.place(V3(0.1355, p.y, p.x)) { b in
                    b.pill(.zero, V3(0.004, 0.0062, 0.0062), .chrome, V3(0.40, 0.40, 0.41), n: 2.6, seg: 10)
                }
            }
            for i in 0..<6 {
                m.bar(
                    [V3(0.1325, 0.335 - Float(i) * 0.013, -0.345), V3(0.1325, 0.310 - Float(i) * 0.013, -0.555)], .trim, cast * 0.8, e: 3,
                    seg: 6, side: V3(0, 1, 0)
                ) { _ in V2(0.0030, 0.0030) }
            }
        }
        m.pill(V3(0.085, 0.425, -0.470), V3(0.045, 0.040, 0.135), .trim, black, n: 4, seg: g)
        m.pill(V3(0, 0.335, -0.335), V3(0.095, 0.085, 0.130), .trim, cast * 0.55, n: 3.4, seg: g)
        m.box(V3(0, 0.40, -0.30), V3(0.15, 0.14, 0.26), .flat, V3(0.009, 0.009, 0.009))
        silencer(m, lod)
        // springs
        for s in [Float(1), -1] {
            let a = V3(s * 0.122, 0.300, -0.640), b = V3(s * 0.112, 0.560, -0.590)
            m.bar([a, b], .chrome, V3(0.35, 0.35, 0.36), e: 2, seg: max(g / 3, 4)) { _ in V2(0.0085, 0.0085) }
            if lod == 0 {
                let n = 120
                m.bar(
                    (0...n).map { i in
                        let t = Float(i) / Float(n), w = t * 8.5 * 2 * .pi
                        return mix3(a, b, mix(0.18, 0.86, t)) + V3(cos(w) * 0.0205, 0, sin(w) * 0.0205)
                    }, .trim, V3(0.028, 0.028, 0.029), e: 2, seg: 6
                ) { _ in V2(0.0042, 0.0042) }
            } else {
                m.bar([mix3(a, b, 0.18), mix3(a, b, 0.86)], .trim, V3(0.028, 0.028, 0.029), e: 2, seg: 6) { _ in V2(0.021, 0.021) }
            }
        }
        // rear guard over the wheel, stand folded under the floor
        let n = [18, 8, 4][q]
        m.weave(
            (0...n).map { i in
                let a = mix(0.55, 2.15, Float(i) / Float(n)), r = R + 0.024
                return [Float(-0.062), -0.052, 0, 0.052, 0.062].enumerated().map { (j, x) in
                    V3(x, R + sin(a) * (r - (j == 0 || j == 4 ? 0.016 : 0)), zr - cos(a) * -(r - (j == 0 || j == 4 ? 0.016 : 0)))
                }
            }, .trim, wrap: false, uv: { i, j in V2(Float(j), Float(i)) * 0.05 }
        ) { _, _ in (black, 1) }
        if lod < 2 {
            for s in [Float(1), -1] {
                m.bar(
                    Craft.curve([V3(s * 0.070, 0.205, -0.180), V3(s * 0.105, 0.145, -0.300), V3(s * 0.130, 0.120, -0.400)], 6), .trim,
                    black, e: 2, seg: 8
                ) { _ in V2(0.010, 0.010) }
            }
        }
    }

    /// The side stand, hanging from its hinge as it stands on the ground; `rest` is where the hinge sits and how far it is folded back when somebody rides.
    static let hinge = V3(0.112, 0.238, 0.030),
        folded = simd_quatf(from: simd_normalize(V3(0.115, -0.226, -0.020)), to: simd_normalize(V3(0.10, 0.02, -1)))
    static func stand(_ lod: Int) -> Mesh {
        let m = Mesh(), q = min(lod, 2), g = [8, 5, 3][q]
        m.bar(
            Craft.curve([V3(0, 0, 0), V3(0.040, -0.085, -0.004), V3(0.085, -0.170, -0.010), V3(0.115, -0.224, -0.020)], [8, 4, 2][q]),
            .trim, black, e: 2, seg: g
        ) { _ in V2(0.0080, 0.0080) }
        m.box(V3(0.121, -0.2335, -0.020), V3(0.036, 0.007, 0.050), .trim, black)
        if lod == 0 {
            m.bar([V3(0.060, -0.122, -0.006), V3(0.082, -0.120, -0.040)], .trim, black, e: 2, seg: 6) { _ in V2(0.0052, 0.0052) }
            m.pill(V3(0, 0, 0), V3(0.010, 0.013, 0.013), .chrome, V3(0.35, 0.35, 0.36), n: 3, seg: 10)
        }
        return m
    }

    /// silencer: a black can between two rolled seams, a cast end with a short pipe, and a slotted heat shield that stands clear of it on two bolts
    private static func silencer(_ m: Mesh, _ lod: Int) {
        let q = min(lod, 2), g = [44, 18, 8][q], A = V3(-0.134, 0.258, -0.436), B = V3(-0.152, 0.318, -0.806),
            can = V3(0.026, 0.026, 0.0265), cast = V3(0.30, 0.30, 0.305), b = Mesh()
        func oval(_ t: Float, _ y: Float) -> Float {
            let c = cos(t * 2 * .pi)
            return y > 0.03 && y < 0.3685 ? -0.0055 * c * c : 0
        }
        b.turned(
            .zero,
            [
                V2(0.0140, -0.004), V2(0.0145, 0.004), V2(0.0190, 0.007), V2(0.0430, 0.036), V2(0.0480, 0.046), V2(0.0500, 0.060),
                V2(0.0500, 0.0605), V2(0.0528, 0.0625), V2(0.0528, 0.0705), V2(0.0500, 0.0725), V2(0.0500, 0.0730), V2(0.0500, 0.180),
                V2(0.0500, 0.300)
            ], g, .trim, can, oval)
        b.turned(
            .zero,
            [
                V2(0.0500, 0.2995), V2(0.0532, 0.3015), V2(0.0532, 0.3020), V2(0.0532, 0.3130), V2(0.0530, 0.3135), V2(0.0506, 0.3155),
                V2(0.0506, 0.3160), V2(0.0500, 0.3440), V2(0.0470, 0.3560), V2(0.0400, 0.3640), V2(0.0300, 0.3672), V2(0.0004, 0.3680)
            ], g, .alloy, cast, oval)
        // the pipe leaves low on the outside and turns down
        let e = Mesh(), r: Float = 0.0128
        e.turned(
            .zero,
            [
                V2(r + 0.0060, -0.014), V2(r + 0.0055, 0.004), V2(r + 0.0005, 0.0065), V2(r, 0.0070), V2(r, 0.0560), V2(r - 0.0008, 0.0570),
                V2(r - 0.0026, 0.0568), V2(r - 0.0028, 0.0550), V2(r - 0.0028, 0.010)
            ], max(g / 2, 6), .chrome, V3(0.36, 0.345, 0.33))
        e.turned(.zero, [V2(r - 0.0024, 0.018), V2(0.0004, 0.018)], max(g / 2, 6), .flat, Assembly.slot)
        var u = simd_float4x4(simd_quatf(angle: -0.26, axis: V3(1, 0, 0)) * simd_quatf(angle: 0.10, axis: V3(0, 0, 1)))
        u.columns.3 = V4(-0.012, 0.3640, -0.014, 1)
        b.append(e, u)
        // shield: part of a wider tube, its corners rounded and its rim turned in towards the can
        let nu = [26, 10, 3][q], nv = [22, 8, 4][q], mid: Float = .pi + 0.42
        func on(_ t: Float, _ v: Float, _ lift: Float) -> V3 {
            let k = abs(2 * t - 1), wide: Float = 1.12 * (1 - 0.34 * pow(k, 9)), a = mid + v * wide, rim = max(pow(abs(v), 14), pow(k, 20)),
                R = 0.0592 - 0.0052 * rim - 0.0045 * cos(a) * cos(a) + lift
            return V3(cos(a) * R, mix(0.088, 0.286, t), -sin(a) * R)
        }
        b.weave(
            (0...nu).map { i in (0...nv).map { j in on(Float(i) / Float(nu), mix(-1, 1, Float(j) / Float(nv)), 0) } }, .alloy, wrap: false,
            uv: { i, j in V2(Float(j), Float(i)) * 0.02 }
        ) { _, _ in (V3(0.40, 0.40, 0.41), 1) }
        if lod < 2 {
            for k in 0..<6 {
                let t = 0.24 + Float(k) * 0.104
                b.bar(
                    (0...8).map { on(t + 0.030 * (Float($0) / 8 - 0.5), mix(-0.46, 0.46, Float($0) / 8), 0.0002) }, .flat, Assembly.slot,
                    e: 3, seg: 6, side: V3(0, 1, 0)
                ) { _ in V2(0.0036, 0.0006) }
            }
            for t in [Float(0.10), 0.90] {
                let p = on(t, 0, 0.0005)
                b.pill(p, V3(0.0046, 0.0058, 0.0058), .chrome, V3(0.42, 0.42, 0.43), n: 2.6, seg: lod == 0 ? 12 : 6)
            }
        }
        let d = simd_normalize(B - A)
        var w = simd_float4x4(simd_quatf(from: V3(0, 1, 0), to: d))
        w.columns.3 = V4(A, 1)
        m.append(b, w)
        if lod < 2 {
            m.bar(
                Craft.curve([V3(-0.060, 0.250, -0.260), V3(-0.108, 0.212, -0.318), V3(-0.129, 0.236, -0.398), A], 12), .chrome,
                V3(0.30, 0.255, 0.21), e: 2, seg: 12
            ) { _ in V2(0.0130, 0.0130) }
            let p = A + d * 0.175
            m.bar(
                [p + V3(0.030, 0.034, 0), p + V3(0.052, 0.062, 0.010), V3(-0.070, 0.352, -0.560)], .trim, black, e: 4, seg: 8,
                side: V3(0, 0, 1)
            ) { _ in V2(0.017, 0.0042) }
        }
    }

    /// The steering head leans back like the fork legs and its line runs through the axle: bars, cowl, lamp, legs and wheel all turn about it. Angle to the right, as Chassis.bars
    static let head = simd_normalize(V3(0, 0.390, -0.114)), axle = V3(0, R, zf)
    static func turned(_ bars: Float) -> simd_quatf { simd_quatf(angle: -bars, axis: head) }
    /// a grip of the turned bars in the scooter's own space: its middle and the way it points outwards. s 1 left, -1 right
    static func grip(_ s: Float, _ bars: Float) -> (V3, V3) {
        let q = turned(bars), a = V3(s * 0.212, 1.048, 0.172), b = V3(s * 0.306, 1.054, 0.092)
        return (axle + q.act(mix3(a, b, 0.52) - axle), q.act(simd_normalize(b - a)))
    }

    /// fork, mudguard and everything the hands steer with: they turn with the front wheel. Origin = the axle. `part`: 1 what hangs on the frame, tubes, hood and bars; 2 what goes up and down with the wheel, sliders and mudguard; 0 both
    static func fork(_ lod: Int, _ part: Int = 0) -> Mesh {
        let up = part < 2, low = part != 1
        let m = Mesh(), q = min(lod, 2), n = [28, 12, 6][q], c = [12, 6, 4][q], r = R + 0.026
        for s in [Float(1), -1] {
            let top = V3(s * 0.076, 0.300, -0.090), mid = V3(s * 0.080, 0.135, -0.040)
            if low {
                m.bar([V3(s * 0.082, -0.026, 0.006), mid], .trim, V3(0.050, 0.050, 0.052), e: 2.4, seg: [18, 8, 4][q]) { t in
                    V2(0.0225 - 0.003 * t, 0.0225 - 0.003 * t)
                }
            }
            if up {
                m.bar([V3(s * 0.0824, 0.036, -0.010), top], .chrome, V3(0.46, 0.46, 0.475), e: 2, seg: [14, 8, 4][q]) { _ in
                    V2(0.0140, 0.0140)
                }
            }
            if s > 0 && up {
                m.bar(
                    [V3(-0.092, 0.296, -0.089), V3(0, 0.302, -0.092), V3(0.092, 0.296, -0.089)], .trim, V3(0.030, 0.030, 0.031), e: 3.2,
                    seg: [16, 8, 4][q], side: V3(0, 0, 1)
                ) { _ in V2(0.018, 0.014) }
                m.bar([V3(0, 0.290, -0.088), V3(0, 0.560, -0.180)], .trim, V3(0.030, 0.030, 0.031), e: 2, seg: [16, 8, 4][q]) { _ in
                    V2(0.024, 0.024)
                }
            }
            // a painted hood hides the joint
            if s > 0 && up {
                let f: (V3) -> Float = { p in
                    let k = V3(p.x, p.y - 0.268, p.z + 0.086), y = k.y * 0.94 - k.z * 0.34, z = k.z * 0.94 + k.y * 0.34
                    return Solid.box(V3(p.x, y, z), V3(0.108 - 0.10 * abs(y), 0.066, 0.052 - 0.4 * p.x * p.x), 0.034)
                }
                m.tint = 1
                m.lay(
                    Solid.pod(V3(-0.05, 0.268, -0.086), V3(0.05, 0.268, -0.086), [(12, 8, 40), (6, 4, 18), (2, 2, 8)][q], reach: 0.16, f),
                    .paint, CarParts.one, sides: [1])
                m.tint = 0
            }
            if lod < 2 && low { m.pill(V3(s * 0.106, 0, 0), V3(0.007, 0.013, 0.013), .chrome, V3(0.4, 0.4, 0.41), n: 3, seg: 12) }
        }
        if low {
            m.tint = 1
            let rows = (0...n).map { i -> [V3] in
                let t = Float(i) / Float(n), a = mix(0.42, 2.62, t), e = min(t, 1 - t), w = 0.066 * mix(0.62, 1, smooth(0, 0.22, e))
                return (0...c).map { j in
                    let u = mix(-1, 1, Float(j) / Float(c)), k = r - 0.036 * pow(abs(u), 3.2)
                    return V3(u * w, sin(a) * k, cos(a) * k)
                }
            }
            m.weave(rows, .paint, wrap: false, uv: { i, j in V2(Float(j), Float(i)) * 0.03 }) { _, _ in (CarParts.one, 1) }
            m.tint = 0
            m.weave(
                rows.map { $0.reversed().map { V3($0.x * 0.97, $0.y * 0.985, $0.z * 0.985) } }, .trim, wrap: false,
                uv: { i, j in V2(Float(j), Float(i)) * 0.03 }
            ) { _, _ in (black, 0.6) }
            if lod == 0 {
                m.bar(
                    Craft.curve([V3(0.070, 0.060, -0.030), V3(0.092, 0.170, -0.085), V3(0.070, 0.300, -0.105)], 10), .rubber, black, e: 2,
                    seg: 6
                ) { _ in V2(0.0035, 0.0035) }
                m.pill(V3(0.062, 0.050, -0.085), V3(0.016, 0.040, 0.022), .trim, V3(0.30, 0.225, 0.06), n: 4, seg: 14)
            }
        }
        if up {
            var t = matrix_identity_float4x4
            t.columns.3 = V4(-axle, 1)
            m.append(helm(lod), t)
        }
        return m
    }

    /// cast wheel with six spokes, brake disc on the left, round tyre. Axle = x, spinning about it
    static func wheel(_ m: Mesh, _ c: V3, _ lod: Int) {
        let b = Mesh(), q = min(lod, 2), seg = [120, 40, 18][q], h: Float = 0.056, r: Float = 0.156, col = V3(0.085, 0.086, 0.090),
            wall = V3(0.0175, 0.0177, 0.0180)
        let
            half: [V3] = [
                V3(r - 0.004, h - 0.020, 0), V3(r + 0.006, h - 0.010, 0), V3(r + 0.022, h - 0.0015, 0), V3(r + 0.040, h - 0.002, 0),
                V3(R - 0.017, h - 0.012, 0), V3(R - 0.006, h - 0.028, 0), V3(R - 0.0010, 0.012, 0), V3(R, 0, 0)
            ],
            up = Craft.curve(half, [22, 10, 5][q]).map { V2($0.x, $0.y) }
        b.turned(.zero, up.map { V2($0.x, -$0.y) } + up.dropLast().reversed(), seg, .tyre, wall * 1.1) { t, y in
            if lod > 0 { return 0 }
            let a = abs(y)
            if a > h - 0.0235 { return 0 }
            let k = t * 30 + (y > 0 ? 0 : 0.5) + a * 14, f = k - floor(k)
            return f < 0.13 && a > 0.006 ? -0.0042 : 0
        }
        for s in [Float(1), -1] {
            let e = Mesh(), y0 = h - 0.0205
            e.turned(
                .zero,
                [V2(r - 0.014, 0), V2(r - 0.011, y0 - 0.010), V2(r - 0.004, y0 - 0.001), V2(r + 0.0015, y0), V2(r + 0.0015, y0 - 0.010)]
                    .reversed(), seg, .trim, col)
            let L: Float = 0.10
            if lod < 2 {
                for k in 0..<6 {
                    let a = Float(k) / 6 * 2 * .pi
                    CarParts.spoke(e, a, 0.034, r - 0.012, lod == 0 ? 12 : 5, .trim, col, col * 0.8, crown: 0.002) { t in
                        V4(
                            0.22 * t, 0.0085 + 0.012 * exp(-(1 - t) * L / 0.012) + 0.004 * exp(-t * L / 0.012), 0.0215 - 0.006 * t,
                            0.021 - 0.006 * t)
                    }
                }
                e.turned(
                    .zero, [V2(0.040, 0), V2(0.040, 0.026), V2(0.036, 0.031), V2(0.020, 0.032), V2(0.0004, 0.032)], lod == 0 ? 32 : 14,
                    .trim, col)
            } else {
                e.turned(.zero, [V2(r, 0.012), V2(0.0004, 0.012)], 12, .trim, col * 0.7)
            }
            if s > 0 && lod < 2 {
                e.turned(
                    .zero, [V2(0.110, 0.0400), V2(0.110, 0.0440), V2(0.072, 0.0440), V2(0.072, 0.0400)], lod == 0 ? 60 : 20, .alloy,
                    V3(0.42, 0.415, 0.41))
                e.turned(
                    .zero, [V2(0.074, 0.036), V2(0.074, 0.0425), V2(0.040, 0.040), V2(0.0004, 0.040)], 24, .trim, V3(0.05, 0.05, 0.052))
            }
            var t = simd_float4x4(simd_quatf(angle: s > 0 ? -.pi / 2 : .pi / 2, axis: V3(0, 0, 1)))
            t.columns.3 = V4(c, 1)
            m.append(e, t)
        }
        var t = simd_float4x4(simd_quatf(angle: -.pi / 2, axis: V3(0, 0, 1)))
        t.columns.3 = V4(c, 1)
        m.append(b, t)
    }

    /// what some of them carry behind the seat. 0 delivery crate, 1 black top case
    static func box(_ kind: Int, _ lod: Int) -> Mesh {
        let m = Mesh(), q = min(lod, 2), n = [(14, 12, 64), (6, 5, 28), (3, 2, 12)][q]
        if kind == 0 {
            let c = V3(0, 1.040, -0.735), h = V3(0.205, 0.195, 0.195),
                f: (V3) -> Float = { p in Solid.box(p - c, h, 0.022) + 0.004 * smooth(0.012, 0.004, abs(p.y - c.y - 0.118)) }
            var t = half(c - V3(0, 0, 0.09), c + V3(0, 0, 0.09), n, 0.42, f)
            CarForm.split(&t, [0], 1) { c.y + 0.118 - $0.y }
            CarForm.split(&t, [0], 2) { $0.y - (c.y - h.y + 0.050) }
            m.lay(of(t, 0), .canvas, V3(0.72, 0.40, 0.022), uv: 2)
            m.lay(of(t, 1, 2), .trim, V3(0.020, 0.020, 0.021))
            if lod < 2 {
                m.box(c + V3(0, -0.020, -h.z - 0.0006), V3(0.28, 0.034, 0.0012), .trim, V3(0.62, 0.62, 0.62))
                for s in [Float(1), -1] {
                    m.box(c + V3(s * (h.x + 0.0006), -0.020, 0), V3(0.0012, 0.034, 0.27), .trim, V3(0.62, 0.62, 0.62))
                    m.pill(c + V3(s * 0.12, 0.118, -h.z - 0.004), V3(0.020, 0.028, 0.006), .trim, CarParts.black, n: 4, seg: 10)
                }
            }
        } else {
            // two shells: the lid is a finger wider than the tray, with a dark joint between them
            let c = V3(0, 0.975, -0.790), seam: Float = -0.018
            let f: (V3) -> Float = { p in
                let k = p - c, up = smooth(seam - 0.0010, seam + 0.0010, k.y),
                    h = V3(
                        0.203 - 0.16 * max(k.y - 0.02, 0) - 0.14 * max(-k.y - 0.03, 0) - 0.0035 * (1 - up),
                        0.143 - 0.36 * k.x * k.x * smooth(0, 0.1, k.y), 0.168 - 0.10 * max(k.y, 0) - 0.0035 * (1 - up))
                return Solid.box(V3(k.x, k.y, k.z + 0.05 * k.y), h, 0.052)
            }
            var t = half(c - V3(0, 0, 0.09), c + V3(0, 0, 0.09), [(18, 16, 128), (7, 6, 36), (3, 2, 12)][q], 0.34, f)
            if lod < 2 { band(&t) { $0.y - c.y - seam } }
            CarForm.split(&t, [0], 1, near: { $0.z < c.z }) { p in
                let e = simd_abs(V2(p.x, p.y - c.y - 0.040)) - V2(0.112, 0.008)
                return len(simd_max(e, .zero)) - 0.010
            }
            m.lay(of(t, 0), .trim, V3(0.018, 0.018, 0.0185))
            m.lay(of(t, K.gap), .flat, Assembly.slot, sink: 0.0025)
            m.lay(of(t, 1), .lens, V3(0.17, 0.006, 0.005))
            if lod < 2 {
                let z = c.z - 0.170
                m.pill(V3(0, c.y + seam - 0.030, z), V3(0.030, 0.021, 0.0075), .trim, V3(0.030, 0.030, 0.031), n: 5, seg: 16)
                m.pill(V3(0, c.y + seam - 0.030, z - 0.0062), V3(0.0085, 0.0085, 0.0028), .chrome, V3(0.38, 0.38, 0.39), n: 2.2, seg: 14)
            }
        }
        m.box(V3(0, 0.838, -0.775), V3(0.20, 0.020, 0.24), .trim, CarParts.black)
        return m
    }

    static func lights(_ part: Int, _ lod: Int) -> Mesh {
        let m = Mesh(), w = V3(1, 0.96, 0.90), red = V3(1, 0.020, 0.010), amber = V3(1, 0.36, 0.02)
        func tail(_ y: Float, _ h: Float, _ mt: M) {
            m.bar(
                (-8...8).map { i in
                    let a = Float(i) / 8 * 1.05, p = on(body, V3(0, y, -0.74), V3(sin(a), 0, -cos(a)), 0.3)
                    return p.p + p.n * 0.0015
                }, mt, red, e: 3, seg: 6, side: V3(0, 1, 0)
            ) { _ in V2(h, 0.003) }
        }
        switch part {
        case 0:
            CarParts.guide(m, slitLine(1), sink: 0.0065, V2(0.0050, 0.0044), .head, w, 1)
            tail(0.742, 0.0050, .tail)
            m.tint = 1
            let k: Float = lod == 0 ? 0.6 : 1.6
            Assembly.glow(m, V3(0, 0.742, -0.95), V3(0, 0, -1), V2(0.17, 0.13) * k, V3(0.55, 0.012, 0.006))
            m.tint = 0
        case 1:
            tail(0.742, 0.0150, .signal)
            m.tint = 1
            Assembly.glow(m, V3(0, 0.742, -0.95), V3(0, 0, -1), V2(0.2, 0.1), V3(1.6, 0.034, 0.016))
            m.tint = 0
        // the headlamp turns with the bars
        case 4:
            for s in [Float(1), -1] {
                let p = on(cowl, V3(0.036, 0.990, 0.42), V3(0, 0, 1))
                m.pill(CarParts.X(p.p - p.n * 0.008, s) - axle, V3(0.0165, 0.0165, 0.005), .head, w * 1.4, n: 2, seg: 12)
            }
            m.tint = 1
            let k: Float = lod == 0 ? 0.6 : 1.6
            Assembly.glow(m, V3(0, 0.990, 0.60) - axle, V3(0, 0, 1), V2(0.26, 0.22) * k, V3(1, 0.90, 0.72))
            m.tint = 0
        default:
            let s: Float = part == 2 ? 1 : -1
            m.pill(V3(s * 0.142, 0.655, -0.804), V3(0.035, 0.0145, 0.017), .signal, amber, n: 2.8, seg: 10)
            CarParts.guide(m, slitLine(1), sink: 0.0055, V2(0.0054, 0.0050), .signal, amber, 1, sides: [s])
        }
        return m
    }
}

extension Scooter {
    /// Lowest point of the tread including its round shoulder. The hub turns with the fork, the tyre is symmetric about its axle.
    private static func low(_ q: simd_quatf) -> V3 {
        let axis = q.act(V3(1, 0, 0)), down = V3(0, -1, 0) + axis * axis.y, l = simd_length(down)
        let w = abs(axis.y), across = axis.y < 0 ? axis : -axis
        var best = V2(R, 0)
        for p in [V2(0.229, 0.012), V2(0.224, 0.028), V2(0.213, 0.044), V2(0.196, 0.054), V2(0.178, 0.0545)] {
            if p.x * l + p.y * w > best.x * l + best.y * w { best = p }
        }
        return across * best.y + down * (best.x / max(l, 1e-5))
    }

    /// With the weight off the springs the two wheels come out and the bars turn to the stop.
    /// Pitch puts both treads on the road. Roll brings the low side down until a solid part carries it.
    static func rest(_ p: V2, _ heading: Float, _ side: Float, _ bars: Float) -> (q: simd_quatf, y: Float) {
        let yaw = simd_quatf(angle: heading, axis: V3(0, 1, 0)), fork = turned(bars)
        var lean: Float = 1.2, pitch: Float = 0, q = yaw, y: Float = 0
        func height(_ point: V3) -> Float { Floor.high(p + V2(point.x, point.z)) - point.y }
        for i in 0..<6 {
            q = yaw * simd_quatf(angle: -pitch, axis: V3(1, 0, 0)) * simd_quatf(angle: -side * lean, axis: V3(0, 0, 1))
            let f = height(q.act(frontOut) + low(q * fork)), r = height(q.act(rearOut) + low(q))
            y = (f + r) / 2
            if i == 5 { break }
            pitch += clampf((f - r) / (frontOut.z - zr), -0.15, 0.15)
            let board = height(q.act(V3(side * 0.188, 0.259, -0.12)))
            let grip = height(q.act(axle + fork.act(V3(side * 0.320, 1.055, 0.080) - axle))) + 0.015
            let stand = height(q.act(V3(side * 0.130, 0.120, -0.400))) + 0.010
            let pipe = side < 0 ? height(q.act(V3(-0.142, 0.285, -0.620))) + 0.054 : stand
            let roll = min((y - board) / 0.37, (y - grip) / 1.10, (y - stand) / 0.23, (y - pipe) / 0.38)
            lean = clampf(lean + roll, 0.95, 1.36)
        }
        return (q, y)
    }
    static let frontOut = axle - head * (0.085 / head.y), rearOut = V3(0, R - 0.11, zr)
}

extension Vehicle {
    // The rider mounts in shell space, so both must start where the bike was drawn.
    func pickUp() {
        guard wheels.count == 2 else { return }
        pickup = (shell.simdOrientation, shell.simdPosition, wheels[0].simdPosition, wheels[1].simdPosition, 0)
    }
    /// Blend from the blow and rebound into the three contacts as the fork swings over.
    func lieDown(_ s: Chassis) {
        let side: Float = s.lean > 0 ? 1 : -1, k = smooth(-0.25, 0.60, side * s.bars)
        guard k > 0, abs(s.lean) > 1.3, wheels.count == 2 else { return }
        let pose = Scooter.rest(s.pos, s.heading, side, shownBars), home = node.simdOrientation.inverse
        shell.simdOrientation = simd_slerp(shell.simdOrientation, home * pose.q, k)
        shell.simdPosition = mix3(shell.simdPosition, home.act(V3(0, pose.y - s.mid, 0)), k)
        wheels[0].simdPosition = mix3(wheels[0].simdPosition, Scooter.frontOut, k)
        wheels[1].simdPosition = mix3(wheels[1].simdPosition, Scooter.rearOut, k)
        legs?.simdPosition = wheels[0].simdPosition
    }
}

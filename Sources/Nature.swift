import simd
import Foundation

/// Street furniture, each with cheaper versions for the distance.
extension Kit {
    private static func lodded(_ d: [Float], shadow: Float = 90, trace: Bool = true, _ f: (Mesh, Int) -> Void) -> Model {
        let g = d.indices.map { k -> Geo in
            let m = Mesh()
            f(m, k)
            return m.geo()!
        }
        return Model(lods: g, dist: d, shadow: shadow, trace: trace ? g.last! : nil)
    }

    /// detailed bench, lamp post and everyday car. Start the game with OWN=old to see the simple ones again, for before-and-after pictures
    static let own = ProcessInfo.processInfo.environment["OWN"] != "old"
    static func lampPost(_ big: Bool) -> Model {
        own
            ? Craft.lamp(big)
            : lodded([35, 260], shadow: 110) { m, l in
                let c = V3(0.020, 0.030, 0.027), H: Float = big ? 5.4 : 4.4, n = l == 0 ? 14 : 6
                if l == 0 {
                    m.lathe(
                        .zero,
                        [
                            V2(0.26, 0), V2(0.26, 0.10), V2(0.22, 0.14), V2(0.20, 0.50), V2(0.23, 0.56), V2(0.18, 0.62), V2(0.13, 0.95),
                            V2(0.15, 1.02), V2(0.10, 1.08), V2(0.075, 1.4), V2(0.062, H - 0.9), V2(0.10, H - 0.86), V2(0.10, H - 0.80),
                            V2(0.055, H - 0.72), V2(0.05, H - 0.16), V2(0.13, H - 0.06), V2(0.15, H)
                        ], n, .iron, c)
                    for k in 0..<8 {
                        let a = Float(k) * .pi / 4
                        m.beam(V3(cos(a) * 0.20, 0.16, sin(a) * 0.20), V3(cos(a) * 0.185, 0.5, sin(a) * 0.185), 0.035, .iron, c)
                    }
                    m.beam(V3(-0.34, H - 0.70, 0), V3(0.34, H - 0.70, 0), 0.035, .iron, c)
                    for s in [Float(-1), 1] {
                        m.lathe(V3(s * 0.34, H - 0.735, 0), [V2(0.01, 0), V2(0.035, 0.035), V2(0.01, 0.07)], 8, .iron, c)
                    }
                } else {
                    m.lathe(
                        .zero, [V2(0.24, 0), V2(0.2, 0.55), V2(0.10, 1.05), V2(0.065, 1.5), V2(0.05, H - 0.2), V2(0.14, H)], n, .iron, c)
                    m.beam(V3(-0.37, H - 0.70, 0), V3(0.37, H - 0.70, 0), 0.035, .iron, c)
                }
                // lantern: lit core in a four-sided glazed cage
                m.lathe(
                    V3(0, H + 0.05, 0), [V2(0.06, 0), V2(0.10, 0.12), V2(0.09, 0.34), V2(0.02, 0.42)], l == 0 ? 10 : 5, .lamp,
                    V3(1, 0.76, 0.46))
                let b: Float = 0.15, t: Float = 0.25, h: Float = 0.52
                for k in 0..<4 {
                    let a = Float(k) * .pi / 2 + .pi / 4, d = V3(cos(a), 0, sin(a))
                    m.beam(d * b * 1.41 + V3(0, H, 0), d * t * 1.41 + V3(0, H + h, 0), 0.026, .iron, c)
                }
                if l == 0 {
                    for k in 0..<4 {
                        let a = Float(k) * .pi / 2, n = V3(cos(a), -0.18, sin(a)), s = V3(-sin(a), 0, cos(a)), d = V3(cos(a), 0, sin(a))
                        m.quad(
                            d * b + s * b + V3(0, H, 0), d * b - s * b + V3(0, H, 0), d * t - s * t + V3(0, H + h, 0),
                            d * t + s * t + V3(0, H + h, 0), .glass, V3(1, 1, 1), n: simd_normalize(n))
                    }
                }
                m.lathe(
                    V3(0, H + h, 0),
                    [V2(0.29, 0), V2(0.29, 0.04), V2(0.17, 0.17), V2(0.10, 0.22), V2(0.12, 0.27), V2(0.05, 0.34), V2(0.0, 0.46)], 4, .iron,
                    c)
            }
    }
    static func bench() -> Model {
        own
            ? Craft.bench()
            : lodded([28, 110], shadow: 45) { m, l in
                let g = V3(0.030, 0.085, 0.048), ir = V3(0.022, 0.040, 0.030)
                for s in [Float(-1), 1] {
                    for k in 0..<4 {
                        let x = s * (0.10 + Float(k) * 0.085)
                        m.box(V3(x, 0.45 - Float(k) * 0.006, 0), V3(0.066, 0.034, 2.3), .wood, g)
                    }
                    if l == 0 {
                        for z in [Float(-0.95), 0, 0.95] {
                            m.beam(V3(s * 0.05, 0.42, z), V3(s * 0.40, 0.42, z), 0.045, .iron, ir)
                            m.beam(V3(s * 0.12, 0.42, z), V3(s * 0.34, 0.0, z), 0.05, .iron, ir)
                            m.beam(V3(s * 0.12, 0.22, z), V3(-s * 0.12, 0.22, z), 0.03, .iron, ir)
                        }
                    } else {
                        for z in [Float(-0.95), 0.95] { m.beam(V3(0, 0.42, z), V3(s * 0.34, 0, z), 0.05, .iron, ir) }
                    }
                }
                for y in [Float(0.62), 0.74, 0.86] { m.box(V3(0, y, 0), V3(0.03, 0.085, 2.3), .wood, g) }
                for z in [Float(-0.95), 0.95] { m.beam(V3(0, 0.05, z), V3(0, 0.96, z), 0.05, .iron, ir) }
            }
    }
    static func morris() -> Model {
        lodded([40, 240], shadow: 120) { m, l in
            let c = V3(0.012, 0.045, 0.030), n = l == 0 ? 28 : 12
            m.lathe(.zero, [V2(0.84, 0), V2(0.84, 0.10), V2(0.76, 0.16), V2(0.76, 0.46), V2(0.80, 0.50), V2(0.72, 0.56)], n, .iron, c)
            m.lathe(V3(0, 0.56, 0), [V2(0.68, 0), V2(0.68, 2.4)], n, .poster, V3(1, 1, 1), uRep: -1)
            m.lathe(
                V3(0, 2.96, 0),
                [
                    V2(0.70, 0), V2(0.92, 0.08), V2(0.98, 0.14), V2(0.98, 0.24), V2(0.86, 0.32), V2(0.74, 0.44), V2(0.72, 0.62),
                    V2(0.76, 0.68), V2(0.60, 0.92), V2(0.36, 1.22), V2(0.16, 1.42), V2(0.10, 1.52), V2(0.13, 1.60), V2(0.03, 1.72),
                    V2(0.0, 2.0)
                ], n, .iron, c)
            if l == 0 {
                for k in 0..<12 {
                    let a = Float(k) / 12 * 2 * .pi, d = V3(cos(a), 0, sin(a))
                    m.lathe(d * 0.96 + V3(0, 3.14, 0), [V2(0.05, 0), V2(0.07, 0.08), V2(0.01, 0.2)], 6, .iron, c)
                }
                for k in 0..<4 {
                    let a = Float(k) / 4 * 2 * .pi, d = V3(cos(a), 0, sin(a))
                    m.beam(d * 0.70 + V3(0, 0.56, 0), d * 0.70 + V3(0, 2.96, 0), 0.05, .iron, c)
                }
            }
        }
    }
    static func fountain() -> Model {
        lodded([30, 170], shadow: 60) { m, l in
            let c = V3(0.014, 0.070, 0.042), n = l == 0 ? 16 : 8
            m.lathe(
                .zero,
                [
                    V2(0.55, 0), V2(0.55, 0.12), V2(0.46, 0.18), V2(0.40, 0.42), V2(0.32, 0.50), V2(0.30, 0.95), V2(0.36, 1.00),
                    V2(0.46, 1.06), V2(0.46, 1.12), V2(0, 1.12)
                ], n, .iron, c)
            for k in 0..<4 {
                let a = Float(k) * .pi / 2, d = V3(cos(a), 0, sin(a)) * 0.30
                if l == 0 {
                    m.lathe(
                        d + V3(0, 1.12, 0),
                        [
                            V2(0.095, 0), V2(0.085, 0.18), V2(0.06, 0.40), V2(0.052, 0.52), V2(0.075, 0.66), V2(0.07, 0.78),
                            V2(0.025, 0.86), V2(0.045, 0.92), V2(0.05, 0.98), V2(0.03, 1.06), V2(0.05, 1.12)
                        ], 10, .iron, c)
                } else {
                    m.cyl(d + V3(0, 1.12, 0), 0.07, 1.12, 5, .iron, c)
                }
            }
            m.lathe(
                V3(0, 2.24, 0),
                [
                    V2(0.46, 0), V2(0.50, 0.05), V2(0.48, 0.12), V2(0.40, 0.18), V2(0.36, 0.32), V2(0.22, 0.46), V2(0.08, 0.52),
                    V2(0.10, 0.60), V2(0.02, 0.74), V2(0, 0.88)
                ], n, .iron, c)
        }
    }
    static func kiosk() -> Model {
        lodded([40, 240], shadow: 120) { m, l in
            let c = V3(0.014, 0.055, 0.038), n = l == 0 ? 16 : 8
            for sx in [Float(-1), 1] { for z in [Float(-1.5), 0, 1.5] { m.box(V3(sx * 0.95, 1.25, z), V3(0.09, 2.5, 0.09), .iron, c) } }
            m.box(V3(0, 0.45, 0), V3(1.84, 0.9, 2.96), .iron, c)
            m.box(V3(0, 1.75, 0), V3(1.70, 1.5, 2.8), .iron, c * 0.7)
            for sz in [Float(-1), 1] {
                m.quad(
                    V3(-sz * 0.8, 0.95, sz * 1.46), V3(sz * 0.8, 0.95, sz * 1.46), V3(sz * 0.8, 2.4, sz * 1.46),
                    V3(-sz * 0.8, 2.4, sz * 1.46), .poster, V3(1, 1, 1),
                    uv: (V2(0.02, 0.98), V2(0.23, 0.98), V2(0.23, 0.02), V2(0.02, 0.02)))
            }
            for s in [Float(-1), 1] {
                for k in 0..<3 {
                    let z = -s * (1.4 - Float(k) * 0.95), e = z + s * 0.88, u = Float((k + (s > 0 ? 1 : 0)) % 4) / 4
                    m.quad(
                        V3(s * 0.90, 0.95, z), V3(s * 0.90, 0.95, e), V3(s * 0.90, 2.35, e), V3(s * 0.90, 2.35, z), .poster, V3(1, 1, 1),
                        uv: (V2(u + 0.02, 0.98), V2(u + 0.23, 0.98), V2(u + 0.23, 0.02), V2(u + 0.02, 0.02)), n: V3(s, 0, 0))
                }
                if l == 0 {
                    m.quad(
                        V3(s * 0.95, 2.45, -s * 1.5), V3(s * 1.75, 2.15, -s * 1.5), V3(s * 1.75, 2.15, s * 1.5),
                        V3(s * 0.95, 2.45, s * 1.5), .canvas, V3(0.05, 0.16, 0.10), n: simd_normalize(V3(s * 0.35, 1, 0)))
                }
            }
            m.box(V3(0, 2.58, 0), V3(2.3, 0.18, 3.4), .iron, c)
            m.box(V3(0, 2.70, 0), V3(2.45, 0.06, 3.55), .iron, c)
            for z in [Float(-0.75), 0.75] {
                m.lathe(
                    V3(0, 2.73, z),
                    [V2(0.95, 0), V2(0.90, 0.20), V2(0.70, 0.42), V2(0.38, 0.60), V2(0.10, 0.70), V2(0.08, 0.80), V2(0.02, 1.05)], n, .iron,
                    c)
            }
        }
    }
    static func metro() -> Model {
        lodded([45, 240], shadow: 120) { m, l in
            let c = V3(0.024, 0.090, 0.060)
            for s in [Float(-1), 1] {
                m.box(V3(s * 1.2, 0.10, 0), V3(0.24, 0.2, 5.1), .plain, V3(0.75, 0.75, 0.72))
                m.box(V3(s * 1.2, 1.02, 0), V3(0.09, 0.07, 5), .iron, c)
                for k in 0..<9 {
                    let z = -2.4 + Float(k) * 0.6
                    if l > 0 {
                        m.card(V3(s * 1.2, 0.6, z), V3(0, 0, 0.04), V3(0, 0.4, 0), .iron, (0, 0, 1, 1), c, both: true)
                        continue
                    }
                    m.beam(V3(s * 1.2, 0.2, z), V3(s * 1.2, 1.0, z), 0.05, .iron, c)
                    if k < 8 {
                        for q in 0..<8 {
                            let a = Float(q) * .pi / 4, b = a + .pi / 4
                            m.beam(
                                V3(s * 1.2, 0.6 + sin(a) * 0.30, z + 0.3 + cos(a) * 0.22),
                                V3(s * 1.2, 0.6 + sin(b) * 0.30, z + 0.3 + cos(b) * 0.22), 0.026, .iron, c)
                        }
                    }
                }
                let b = V3(s * 1.2, 0, 2.5)
                var p = b
                for k in 1...(l == 0 ? 10 : 4) {
                    let t = Float(k) / (l == 0 ? 10 : 4), q = b + V3(-s * 0.55 * smooth(0.45, 1, t), t * 3.15 + sin(t * .pi) * 0.12, 0)
                    m.beam(p, q, mix(0.13, 0.05, t), .iron, c)
                    p = q
                }
                m.lathe(
                    p + V3(0, -0.12, 0), [V2(0.02, 0), V2(0.13, 0.10), V2(0.15, 0.22), V2(0.09, 0.40), V2(0.01, 0.52)], 10, .lamp,
                    V3(1, 0.50, 0.18))
            }
            m.box(V3(0, 0.5, -2.5), V3(2.4, 1.0, 0.09), .iron, c)
            m.box(V3(0, 2.72, 2.5), V3(1.7, 0.46, 0.07), .iron, c)
            m.box(V3(0, 2.72, 2.5), V3(1.6, 0.38, 0.09), .flat, V3(0.62, 0.52, 0.22))
            for q in [Float(1), -1] {
                m.card(
                    V3(0, 2.72, 2.5 + q * 0.0465), V3(0.79 * q, 0, 0), V3(0, 0.185, 0), .print,
                    (514 / 2048, 770 / 2048, 1022 / 2048, 888 / 2048))
            }
            for k in 0..<9 {
                let z = 2.2 - Float(k) * 0.5, y = -Float(k) * 0.02
                m.box(V3(0, 0.012 + y * 0, z), V3(2.2, 0.03, 0.46), .flat, V3(1, 1, 1) * max(0.008, 0.10 - Float(k) * 0.013))
            }
        }
    }
    static func grate() -> Model {
        lodded([40], shadow: 0, trace: false) { m, _ in
            let c = V3(0.05, 0.045, 0.04)
            m.lathe(V3(0, 0.0, 0), [V2(0.92, 0), V2(0.92, 0.022), V2(0.84, 0.022)], 4, .iron, c)
            for k in 0..<13 {
                let x = -0.78 + Float(k) * 0.13
                let h = (abs(x) < 0.26 ? Float(0.28) : 0)
                for s in [Float(-1), 1] { m.box(V3(x, 0.010, s * (0.84 + h) / 2), V3(0.055, 0.018, 0.84 - h), .iron, c) }
            }
            m.flat(
                V2(-0.85, -0.85), V2(0.85, -0.85), V2(0.85, 0.85), V2(-0.85, 0.85), (0.003, 0.003, 0.003, 0.003), .soil, V3(0.7, 0.7, 0.7))
        }
    }
    static func manhole() -> Model {
        lodded([45], shadow: 0, trace: false) { m, _ in
            m.lathe(V3(0, 0, 0), [V2(0.40, 0.012), V2(0.0, 0.0121)], 22, .iron, V3(0.055, 0.055, 0.058))
            m.lathe(V3(0, 0, 0), [V2(0.46, 0.0), V2(0.46, 0.016), V2(0.41, 0.016), V2(0.41, 0.012)], 22, .iron, V3(0.09, 0.09, 0.09))
            for k in 0..<5 {
                for j in 0..<5 {
                    let p = V3(Float(k - 2) * 0.13, 0.014, Float(j - 2) * 0.13)
                    if simd_length(V2(p.x, p.z)) < 0.36 { m.box(p, V3(0.07, 0.008, 0.07), .iron, V3(0.08, 0.08, 0.082)) }
                }
            }
        }
    }
    static func bikes() -> Model {
        lodded([30, 80], shadow: 45, trace: false) { m, l in  // a rack with three bicycles
            let cs = [V3(0.04, 0.22, 0.14), V3(0.35, 0.05, 0.04), V3(0.10, 0.12, 0.16)]
            for i in 0..<3 {
                let x = Float(i - 1) * 0.75, c = cs[i], r: Float = 0.33
                m.beam(V3(x - 0.2, 0, -0.35), V3(x - 0.2, 0.8, -0.35), 0.045, .chrome, V3(0.6, 0.6, 0.6))
                m.beam(V3(x - 0.2, 0.8, -0.35), V3(x - 0.2, 0.8, 0.35), 0.045, .chrome, V3(0.6, 0.6, 0.6))
                m.beam(V3(x - 0.2, 0.8, 0.35), V3(x - 0.2, 0, 0.35), 0.045, .chrome, V3(0.6, 0.6, 0.6))
                for z in [Float(-0.52), 0.52] {
                    let n = l == 0 ? 18 : 8
                    for k in 0..<n {
                        let a = Float(k) / Float(n) * 2 * .pi, b = Float(k + 1) / Float(n) * 2 * .pi
                        m.beam(
                            V3(x, r + sin(a) * r, z + cos(a) * r), V3(x, r + sin(b) * r, z + cos(b) * r), 0.035, .rubber,
                            V3(0.02, 0.02, 0.02))
                        if l == 0 && k % 2 == 0 {
                            m.beam(V3(x, r, z), V3(x, r + sin(a) * r, z + cos(a) * r), 0.006, .chrome, V3(0.6, 0.6, 0.6))
                        }
                    }
                }
                let bb = V3(x, 0.30, -0.05), st = V3(x, 0.80, -0.22), hd = V3(x, 0.78, 0.34)
                for (a, b) in [
                    (bb, st), (bb, hd), (st, hd), (V3(x, r, -0.52), bb), (V3(x, r, -0.52), st), (V3(x, r, 0.52), hd),
                    (hd, hd + V3(0, 0.22, -0.03)), (st, st + V3(0, 0.10, -0.03))
                ] { m.beam(a, b, 0.034, .iron, c) }
                m.box(st + V3(0, 0.13, -0.05), V3(0.13, 0.05, 0.24), .leather, V3(0.04, 0.025, 0.02))
                m.beam(hd + V3(-0.27, 0.24, -0.05), hd + V3(0.27, 0.24, -0.05), 0.03, .chrome, V3(0.6, 0.6, 0.6))
            }
        }
    }
    static func signal() -> Model {
        lodded([60, 200], shadow: 70) { m, l in
            let c = V3(0.020, 0.026, 0.026), n = l == 0 ? 12 : 6
            m.lathe(.zero, [V2(0.14, 0), V2(0.14, 0.25), V2(0.075, 0.45), V2(0.06, 3.2), V2(0, 3.22)], n, .iron, c)
            m.box(V3(0, 2.75, 0), V3(0.30, 0.98, 0.20), .iron, c * 0.7)
            m.box(V3(0, 1.55, 0.02), V3(0.16, 0.46, 0.14), .iron, c * 0.7)
            if l == 0 {
                for y in [Float(3.05), 2.75, 2.45] {
                    for k in 0..<8 {
                        let a = Float(k) / 8 * .pi, b = Float(k + 1) / 8 * .pi
                        m.quad(
                            V3(cos(a) * 0.125, y + sin(a) * 0.125, 0.10), V3(cos(a) * 0.125, y + sin(a) * 0.125, 0.25),
                            V3(cos(b) * 0.125, y + sin(b) * 0.125, 0.25), V3(cos(b) * 0.125, y + sin(b) * 0.125, 0.10), .iron, c,
                            n: V3(cos((a + b) / 2), sin((a + b) / 2), 0))
                    }
                    m.lathe(V3(0, y, 0.1), [V2(0.01, 0)], 3, .iron, c)
                    m.band(V2(0, y), 0.001, 0.10, 0, 2 * .pi, 0.102, 12, .lens, V3(0.03, 0.03, 0.03))
                }
            }
        }
    }
    static func bollard() -> Model {
        lodded([30, 90], shadow: 40) { m, l in
            let c = V3(0.020, 0.026, 0.026)
            m.lathe(
                .zero,
                l == 0
                    ? [
                        V2(0.075, 0), V2(0.075, 0.05), V2(0.05, 0.08), V2(0.048, 0.82), V2(0.06, 0.84), V2(0.06, 0.87), V2(0.045, 0.90),
                        V2(0.062, 0.97), V2(0.045, 1.03), V2(0.005, 1.06)
                    ] : [V2(0.06, 0), V2(0.05, 1.0), V2(0, 1.04)], l == 0 ? 12 : 5, .iron, c)
        }
    }
}

import Foundation
import simd

/// Whoever sits at the wheel of a moving car, as you see them through the glass. Hips at the origin, facing +z; the clothes take the node's tint.
/// The hands lie on the rim of the wheel that car really has: shoulders are given, the rim is given, elbows follow.
enum CarDriver {
    static let seats: [Kind: V3] = [
        .hatch: V3(0.37, 0.535, -0.215), .sedan: V3(0.37, 0.525, -0.110), .taxi: V3(0.37, 0.525, -0.110), .van: V3(0.44, 0.855, 0.575),
        .police: V3(0.37, 0.525, -0.107), .bus: BusCar.driver, .sport: V3(0.355, 0.355, -0.300)
    ]
    static let clothes: [V3] = [
        V3(0.030, 0.034, 0.045), V3(0.17, 0.17, 0.175), V3(0.36, 0.35, 0.33), V3(0.022, 0.050, 0.105), V3(0.14, 0.030, 0.028),
        V3(0.045, 0.060, 0.040), V3(0.20, 0.155, 0.105), V3(0.012, 0.012, 0.013)
    ]
    /// Zélie's yellow jumper behind glass: the same yarn as on the street, but not the brightest thing in the car
    static let hers = V3(0.185, 0.098, 0.015)
    /// what the police and the bus company hand out
    static let uniform = V3(0.012, 0.016, 0.034)
    static let looks = 2, places = kinds.count
    /// which steering wheel: every kind has its own, the taxi that of the saloon
    private static let kinds: [Kind] = [.hatch, .sedan, .van, .police, .sport, .bus]
    static func place(_ k: Kind) -> Int { kinds.firstIndex(of: k == .taxi ? .sedan : k) ?? 1 }
    /// middle of the steering wheel from the hips, how far it leans, and its radius
    static func wheel(_ place: Int) -> (V3, Float, Float) {
        let k = kinds[place], c: (V3, Float)
        switch k {
        case .bus: return BusCar.rim
        case .hatch: c = HatchCar.inside.wheel
        case .van: c = VanCar.inside.wheel
        case .sport: c = SportCar.inside.wheel
        case .police:
            let q = SaloonCar.inside(false).wheel
            c = (q.0 * V3(1, 1, PoliceCar.squash), q.1)
        default: c = SaloonCar.inside(false).wheel
        }
        return (c.0 - seats[k]!, c.1, 0.183)
    }
    /// a joint between two bones of length a and b, bent towards `out`. Bones grow a little when the way is longer than both
    static func joint(_ p: V3, _ q: V3, _ a: Float, _ b: Float, _ out: V3) -> V3 {
        let d = q - p, L = simd_length(d), u = d / max(L, 1e-5), k = max(1, L / ((a + b) * 0.995)), x = a * k, y = b * k,
            c = clampf((x * x + L * L - y * y) / (2 * x * L), -1, 1), o = simd_normalize(out - u * simd_dot(out, u))
        return p + u * (x * c) + o * (x * (1 - c * c).squareRoot())
    }

    /// look 0: short hair, 1: hair tied back. at: whose steering wheel
    /// between the shoulders
    private static let sh = V3(0, 0.455, -0.115)
    /// jumper: chest, belly and shoulders in one, with folds where a sitting person has them
    private static func trunk(_ p: V3, _ w: Float, _ fine: Bool) -> Float {
        let x = V3(abs(p.x), p.y, p.z), lean: Float = -0.045 + 0.09 * (0.30 - p.y)
        let a = Solid.egg(x - V3(0, 0.30, lean), V3(0.172 * w, 0.225, 0.112), 2.5),
            b = Solid.rod(x, sh + V3(0, -0.012, 0), sh + V3(0.150 * w, -0.030, 0.005), 0.062),
            c = Solid.egg(x - V3(0, 0.075, 0.035), V3(0.165 * w, 0.120, 0.125), 2.4)
        var d = CarForm.smin(CarForm.smin(a, b, 0.07), c, 0.09)
        if fine {
            let ph: Float = p.y * 105 + sin(p.x * 21) * 1.3 + p.z * 14
            d += 0.0032 * sin(ph) * smooth(0.24, 0.12, p.y)
            d += 0.0030 * sin((p.y - x.x * 0.9) * 75 + 1) * smooth(0.07, 0.15, x.x) * smooth(0.24, 0.34, p.y)
        }
        return d
    }
    static func build(_ look: Int, _ at: Int, _ lod: Int) -> Mesh {
        let m = Mesh(), q = min(lod, 2), fine = lod == 0, n = [(12, 14, 72), (5, 6, 24), (2, 2, 9)][q], g = [16, 8, 5][q],
            skin = look == 0 ? V3(0.44, 0.270, 0.195) : V3(0.50, 0.32, 0.24),
            hair = look == 0 ? V3(0.026, 0.017, 0.012) : V3(0.060, 0.034, 0.019), w: Float = look == 0 ? 1 : 0.90, one = CarParts.one
        func trunk(_ p: V3) -> Float { CarDriver.trunk(p, w, fine) }
        func wool(_ p: V3, _ k: V3) -> (V3, Float) {
            let ph: Float = p.y * 105 + sin(p.x * 21) * 1.3 + p.z * 14, low: Float = smooth(0.24, 0.12, p.y),
                s: Float = (fine ? 0.5 + 0.5 * sin(ph) : 0.5) * low
            let pit: Float = smooth(0.13, 0.17, abs(p.x)) * smooth(0.40, 0.30, p.y)
            return (one * (0.92 - 0.16 * s), 1 - 0.35 * s - 0.25 * pit)
        }
        m.tint = 1
        m.lay(Solid.pod(V3(0, 0.08, 0.02), V3(0, 0.40, -0.085), n, reach: 0.34, trunk), .knit, one, uv: 2, sides: [1], shade: wool)
        let c = V3(0, 0.672, -0.062)
        if q < 2 {
            m.bar(
                (0...(fine ? 26 : 12)).map {
                    let a = Float($0) / Float(fine ? 26 : 12) * 2 * .pi
                    return V3(sin(a) * 0.060 * w, 0.478 + 0.018 * cos(a + .pi), -0.105 + cos(a) * 0.062)
                }, .knit, one * 0.8, e: 2.4, seg: g
            ) { _ in V2(0.011, 0.014) }
        }

        // hands on the rim. A frame at the grip: up along the rim, out from its middle, and towards the driver
        let (hub, tilt, R) = wheel(at), bus = at == place(.bus), U = V3(0, cos(tilt), sin(tilt)), A = V3(0, sin(tilt), -cos(tilt)),
            turn: [Float] = look == 0 ? [1.13, 1.32] : [1.05, 1.05]
        for (i, s) in [Float(1), -1].enumerated() {
            let a = turn[i], O = V3(s * sin(a), 0, 0) + U * cos(a), T = V3(-s * cos(a), 0, 0) + U * sin(a), G = hub + O * R
            // round the tube of the rim: f = 0 faces the driver, 90 is outside; o runs along the rim
            func at(_ r: Float, _ f: Float, _ o: Float) -> V3 {
                let k: Float = f * .pi / 180, sag: Float = o * o / (2 * R)
                var p: V3 = A * cos(k) + O * sin(k)
                p = G + p * r
                p += T * o
                return p - O * sag
            }
            let D = simd_normalize(at(1, 38, 0) - G), L = simd_normalize(at(1, 128, 0) - G), P = G + D * 0.0300 - T * 0.002,
                wr = P - L * 0.062 - T * 0.016 + D * 0.006
            // arm
            let sd = sh + V3(s * 0.172 * w, -0.035, 0.010), e = joint(sd, wr, 0.295 * w, 0.250, V3(s * 0.62, -1, -0.15)),
                fa = simd_normalize(wr - e), cuff = wr - fa * 0.012
            m.tint = 1
            let up = Craft.curve([sd, mix3(sd, e, 0.5) + V3(s * 0.006, 0.004, 0), e], [12, 6, 3][q]),
                fore = Craft.curve([e, mix3(e, cuff, 0.5) - V3(0, 0.004, 0), cuff], [12, 6, 3][q])
            m.bar(up + fore.dropFirst(), .knit, one * 0.9, e: 2, seg: g) { t in
                let r: Float = mix(0.057, 0.036, t) * w, x: Float = (t - 0.52) / 0.13
                var fold: Float = 0
                if fine {
                    fold = 0.0030 * sin(t * 58) * exp(-x * x)
                    fold += 0.0022 * sin(t * 90) * smooth(0.80, 0.95, t)
                }
                return V2(r + fold, r * 0.96 + fold)
            }
            if q < 2 {
                m.bar([cuff - fa * 0.020, cuff - fa * 0.008, cuff + fa * 0.006], .knit, one * 0.72, e: 2, seg: g) { _ in V2(0.0375, 0.0345)
                }
            }
            // hand: palm and wrist in one piece, four fingers round the rim, the thumb along it
            m.tint = 0
            if q == 2 {
                m.pill(P, V3(0.036, 0.036, 0.030), .skin, skin, n: 2.4, seg: g)
                m.bar([wr - fa * 0.02, P], .skin, skin, e: 2, seg: g) { _ in V2(0.026, 0.024) }
            } else {
                func palm(_ p: V3) -> Float {
                    let k = p - P, v = V3(simd_dot(k, T), simd_dot(k, D), simd_dot(k, L))
                    let arch: Float = 0.002 - 4.2 * v.x * v.x
                    let slab = Solid.box(v - V3(0, arch, 0), V3(0.040, 0.0130, 0.041), 0.0125),
                        heel = Solid.rod(p, wr - fa * 0.030, P - L * 0.028 - T * 0.004, 0.0225),
                        ball = Solid.rod(v, V3(0.012, -0.004, -0.030), V3(0.036, -0.004, 0.000), 0.0135)
                    return CarForm.smin(CarForm.smin(slab, heel, 0.022), ball, 0.012)
                }
                let up = simd_normalize(T),
                    t = Solid.pod(
                        P - up * 0.018 - L * 0.006, P + up * 0.018 - L * 0.006, fine ? (9, 5, 40) : (4, 2, 16), reach: 0.115, palm)
                m.lay(t, .skin, skin, sides: [1]) { p, _ in (skin * (1 - 0.14 * smooth(0.024, 0.040, simd_dot(p - P, L))), 1) }
                let rows: [(Float, Float)] = [(0.0400, 66), (0.0475, 94), (0.0400, 128), (0.0280, 168), (0.0262, 212), (0.0258, 256)],
                    thick: [Float] = [0.0088, 0.0096, 0.0094, 0.0080], short: [Float] = [6, 0, 5, 26]
                for f in 0..<4 {
                    let o = 0.0275 - Float(f) * 0.0186, r = thick[f] * (look == 0 ? 1 : 0.9)
                    m.bar(
                        Craft.curve(
                            rows.enumerated().map { (j, k) in
                                at(k.0 - (f == 3 ? 0.003 : 0), k.1 - short[f] * Float(j) / 5, o - 0.0010 * Float(j))
                            }, fine ? 18 : 7), .skin, skin * 0.97, e: 2, seg: fine ? 12 : 6
                    ) { t in
                        let a: Float = (t - 0.44) / 0.05, b: Float = (t - 0.74) / 0.05
                        var k: Float = r * (1 - 0.20 * t)
                        if fine { k *= 1 + 0.07 * exp(-a * a) + 0.05 * exp(-b * b) }
                        return V2(k, k)
                    }
                }
                m.bar(
                    Craft.curve(
                        [
                            P - L * 0.034 + T * 0.014 - D * 0.002, P - L * 0.020 + T * 0.033, at(0.0290, 10, 0.051), at(0.0264, -8, 0.067),
                            at(0.0256, -22, 0.078)
                        ], fine ? 16 : 6), .skin, skin, e: 2, seg: fine ? 12 : 6
                ) { t in
                    let a: Float = (t - 0.72) / 0.10
                    let k: Float = mix(0.0150, 0.0092, smooth(0, 0.65, t)) * (1 + 0.10 * exp(-a * a))
                    return V2(k, k * 0.92)
                }
                if fine {
                    let a = at(0.0342, -15, 0.0715), b = at(0.0340, -21, 0.0785)
                    m.bar([a, b], .skin, V3(0.60, 0.42, 0.34), e: 3, seg: 8, side: O) { _ in V2(0.0058, 0.0012) }
                }
            }
            // leg, bent at the knee
            m.bar(
                Craft.curve(
                    [V3(s * 0.085, 0.055, 0.03), V3(s * 0.125, 0.105, 0.290), V3(s * 0.140, 0.085, 0.445), V3(s * 0.140, -0.060, 0.520)],
                    [12, 6, 3][q]), .denim, V3(0.022, 0.026, 0.036), e: 2, seg: g
            ) { t in
                let r = mix(0.082, 0.056, t)
                return V2(r, r)
            }
            // through the front door one sees down to the shoes
            if bus {
                m.bar(
                    Craft.curve([V3(s * 0.140, 0.040, 0.500), V3(s * 0.142, -0.150, 0.530), V3(s * 0.145, -0.395, 0.500)], [9, 5, 2][q]),
                    .denim, V3(0.022, 0.026, 0.036), e: 2, seg: g
                ) { t in
                    let r = mix(0.058, 0.050, t)
                    return V2(r, r)
                }
                m.pill(V3(s * 0.150, -0.432, 0.555), V3(0.046, 0.038, 0.135), .leather, CarParts.black, n: 3, seg: g)
            }
        }
        // belt: from the pillar over the shoulder to the buckle, lying on the chest
        if q < 2 {
            func front(_ x: Float, _ y: Float) -> V3 {
                var z: Float = 0.30
                for _ in 0..<60 {
                    let d = trunk(V3(x, y, z))
                    if d < 0.0005 { break }
                    z -= max(d * 0.7, 0.0008)
                }
                return V3(x, y, z + 0.003)
            }
            let a = V2(0.128 * w, 0.432), b = V2(-0.150 * w, 0.055), k = simd_normalize(b - a), v = V3(-k.y, k.x, 0)
            m.bar(
                [V3(0.150, 0.500, -0.230), V3(0.140 * w, 0.478, -0.150)]
                    + (0...(fine ? 22 : 9)).map {
                        let x = mix2(a, b, Float($0) / Float(fine ? 22 : 9))
                        return front(x.x, x.y)
                    }, .seat, V3(0.020, 0.020, 0.021), e: 7, seg: 8, side: v
            ) { _ in V2(0.0225, 0.0012) }
        }

        // head and neck. Hair is thin at its edge and thicker above, in locks, with an uneven outline
        func noise(_ p: V3) -> Float {
            let a: Float = atan2(p.x, p.z + 0.012), y = p.y
            var s: Float = sin(a * 9 + y * 34) * 0.45
            s += sin(a * 17 - y * 51 + 1.7) * 0.33
            s += sin(a * 31 + y * 96 + 0.6) * 0.22
            return s
        }
        func line(_ p: V3) -> Float {
            let k = p - c, back = smooth(0.036, -0.032, k.z), temple = smooth(0.030, 0.066, abs(k.x)) * smooth(-0.01, 0.035, k.z)
            var y: Float = 0.064 - 0.024 * smooth(0.02, 0.06, abs(k.x))
            y += 0.010 * temple
            y -= (look == 0 ? 0.108 : 0.112) * back
            return k.y - y + (lod < 2 ? 0.0065 * noise(k) : 0)
        }
        func coat(_ p: V3) -> Float {
            let k = p - c, f = line(p)
            var h: Float = look == 0 ? 0.0035 + 0.0165 * smooth(0, 0.060, f) : 0.0030 + 0.0095 * smooth(0, 0.05, f)
            if look == 0 { h += 0.007 * smooth(0.02, 0.09, k.z) * smooth(0.05, 0.09, k.y) }
            let lock: Float = lod < 2 ? 0.34 * noise(k * V3(1, 0.5, 1)) : 0
            return h * smooth(-0.001, 0.006, f) * (1 + lock)
        }
        func head(_ p: V3) -> Float {
            let k = V3(abs(p.x), p.y, p.z) - c, chin: Float = smooth(0, -0.10, k.y), jaw: Float = 1 - 0.26 * chin
            let sq = V3(k.x / jaw, k.y, k.z - 0.010 * chin)
            let skull = Solid.egg(sq, V3(0.076, 0.112, 0.094), 2.15),
                nose = Solid.rod(k, V3(0, 0.012, 0.086), V3(0, -0.022, 0.106), 0.0095),
                ear = Solid.egg(k - V3(0.077, -0.005, -0.006), V3(0.010, 0.030, 0.018), 2),
                neck = Solid.rod(k, V3(0, -0.05, -0.030), V3(0, -0.20, -0.058), 0.0475 * w),
                point = Solid.egg(k - V3(0, -0.086, 0.052), V3(0.026, 0.020, 0.024), 2)
            var d = CarForm.smin(CarForm.smin(skull, nose, 0.016), point, 0.022)
            d = CarForm.smin(d, neck, 0.016)
            if fine {
                d = CarForm.smin(d, ear, 0.006)
                func bump(_ x: Float, _ y: Float, _ a: Float, _ b: Float) -> Float {
                    let u = (k.x - x) / a, v = (k.y - y) / b
                    return exp(-(u * u + v * v))
                }
                let f = smooth(0.04, 0.07, k.z)
                d += 0.0085 * bump(0.031, 0.018, 0.017, 0.012) * smooth(0, 0.05, k.z)
                d -= 0.0030 * bump(0, -0.047, 0.024, 0.0055) * f
                d -= 0.0032 * bump(0, -0.0575, 0.020, 0.0055) * f
            }
            return k.y > -0.21 ? d - coat(p) : d
        }
        let face = Solid.pod(
            c + V3(0, -0.12, -0.020), c + V3(0, 0.012, 0), (n.0 + (fine ? 14 : 5), n.1 + 2, fine ? 120 : n.2 + 12), reach: 0.17, head)
        func hairy(_ t: CarForm.Tri) -> Bool { line((t.a.p + t.b.p + t.c.p) / 3) > 0.0015 }
        m.lay(face.filter { !hairy($0) }, .skin, skin, sides: [1]) { p, _ in
            let k = V3(abs(p.x), p.y, p.z) - c
            let stub = smooth(-0.012, 0.002, line(p))
            if k.z < 0.03 { return (mix3(skin, hair, stub * 0.7), 0.9) }
            let bx: Float = k.x - 0.030, arch: Float = abs(k.y - 0.0370 + 5 * bx * bx)
            let brow: Float = smooth(0.0048, 0.0024, arch) * smooth(0.012, 0.016, k.x) * smooth(0.050, 0.044, k.x)
            let lid: Float = smooth(0.0100, 0.0070, abs(k.y - 0.018)) * smooth(0.013, 0.018, k.x) * smooth(0.049, 0.043, k.x)
            let lip: Float = smooth(0.0095, 0.0060, abs(k.y + 0.052)) * smooth(0.027, 0.020, k.x)
            let beard: Float = look == 0 ? 0.22 * smooth(-0.022, -0.040, k.y) * smooth(-0.115, -0.095, k.y) : 0
            var t: V3 = mix3(skin, V3(0.10, 0.075, 0.065), beard)
            t = mix3(t, hair, max(brow * 0.85, stub * 0.7))
            t = mix3(t, skin * 0.45, lid * (q == 0 ? 0.75 : 1))
            t = mix3(t, V3(0.33, 0.13, 0.11), lip * 0.55)
            return (t, 1)
        }
        m.lay(face.filter(hairy), .hair, hair, sides: [1]) { p, _ in
            let v = noise((p - c) * V3(1, 0.6, 1))
            return (hair * (1.0 + 0.35 * v), 1)
        }
        if fine {
            for s in [Float(1), -1] {
                let e = c + V3(s * 0.0310, 0.0175, 0.0705)
                m.pill(e, V3(0.0118, 0.0092, 0.0118), .lens, V3(0.46, 0.44, 0.42), n: 2, seg: 18)
                m.pill(e + V3(s * -0.0004, -0.0004, 0.0092), V3(0.0052, 0.0052, 0.0031), .lens, V3(0.045, 0.028, 0.018), n: 2, seg: 12)
                m.bar(
                    (0...6).map {
                        let t = Float($0) / 6 * 2 - 1
                        return e + V3(t * 0.0132, 0.0066 - 0.0042 * t * t, 0.0098 - 0.0050 * t * t)
                    }, .skin, skin * 0.55, e: 2, seg: 6
                ) { t in V2(0.0021, 0.0026) }
            }
        }
        if look == 1 && q < 2 {
            let o = c + V3(0, 0.020, -0.100)
            m.pill(o, V3(0.017, 0.017, 0.014), .trim, CarParts.black, n: 2.4, seg: g)
            m.bar(
                Craft.curve(
                    [o + V3(0, 0, 0.010), o + V3(0.004, 0.006, -0.030), o + V3(0.010, -0.070, -0.052), o + V3(0.006, -0.165, -0.040)],
                    fine ? 18 : 7), .hair, hair, e: 2, seg: fine ? 22 : 8
            ) { t in
                var r: Float = 0.015 + 0.017 * sin(min(t * 1.5, 1) * .pi * 0.62)
                r -= 0.022 * smooth(0.62, 1, t)
                return V2(r * (1 + 0.06 * sin(t * 40)), r * 0.8)
            }
        }
        return m
    }

    /// what makes a uniform of the jumper: the collar of a light shirt over its neck and marks on the shoulders. Worn over `build` by police officers and bus drivers
    static func badge(_ look: Int, _ lod: Int) -> Mesh {
        let m = Mesh(), w: Float = look == 0 ? 1 : 0.90, q = min(lod, 2), n = [30, 13, 7][q], shirt = V3(0.40, 0.48, 0.58),
            navy = V3(0.013, 0.016, 0.030)
        // on the wool, seen from d
        func on(_ q: V3, _ d: V3, _ up: Float) -> V3 {
            let k = simd_normalize(d)
            var t: Float = 0.22
            for _ in 0..<60 {
                let e = trunk(q + k * t, w, false)
                if e < 0.0005 || t < -0.05 { break }
                t -= max(e * 0.7, 0.0008)
            }
            return q + k * (t + up)
        }
        func top(_ x: Float, _ z: Float) -> V3 { on(V3(x, 0.45, z), V3(0, 1, 0), 0) }
        m.bar(
            (0...n).map {
                let a = mix(0.20, 2 * .pi - 0.20, Float($0) / Float(n))
                return top(sin(a) * 0.0600 * w, -0.103 + cos(a) * 0.061) + V3(0, 0.011, 0)
            }, .canvas, shirt, e: 3, seg: [10, 6, 4][q], side: V3(0, 1, 0)
        ) { _ in V2(0.0175, 0.0055) }
        for s in [Float(1), -1] {
            let a = on(V3(s * 0.016 * w, 0.44, -0.046), V3(0, 1, 0.30), 0.012),
                b = on(V3(s * 0.029 * w, 0.43, -0.052), V3(0, 1, 0.7), 0.0065),
                c = on(V3(s * 0.041 * w, 0.42, -0.058), V3(0, 1, 0.9), 0.0040)
            m.bar(
                Craft.curve([a, b, c], [8, 4, 2][q]), .canvas, shirt, e: 4, seg: [8, 5, 4][q],
                side: simd_normalize(V3(1, 0.45 * s, -0.3 * s))
            ) { t in V2(0.0200 * (1 - 0.66 * t), 0.0038) }
            m.bar(
                [Float(0.084), 0.112, 0.140, 0.160].map { top(s * $0 * w, -0.112) + V3(0, 0.0045, 0) }, .canvas, navy, e: 5,
                seg: [8, 5, 4][q], side: V3(0, 0, 1)
            ) { _ in V2(0.0240, 0.0050) }
            if q < 2 {
                for x in [Float(0.132), 0.146] {
                    let p = top(s * x * w, -0.112) + V3(0, 0.0095, 0)
                    m.bar([p - V3(0, 0, 0.021), p + V3(0, 0, 0.021)], .canvas, V3(0.55, 0.55, 0.53), e: 4, seg: 5, side: V3(1, 0, 0)) { _ in
                        V2(0.0035, 0.0014)
                    }
                }
            }
        }
        return m
    }
}

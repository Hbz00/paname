import simd
import Foundation

/// Turns a distance field into a smooth mesh: only blocks near the surface are evaluated, one vertex per surface cell.
enum Field {
    static func mesh(_ f: (V3) -> Float, _ lo: V3, _ hi: V3, _ h: Float) -> (p: [V3], n: [V3], ao: [Float], i: [UInt32]) {
        func cells(_ a: Float) -> Int { max(4, (Int((a / h).rounded(.up)) + 3) / 4 * 4) }
        let nx = cells(hi.x - lo.x), ny = cells(hi.y - lo.y), nz = cells(hi.z - lo.z), px = nx + 1, py = ny + 1
        var v = [Float](repeating: 9, count: px * py * (nz + 1)), live = [Bool](repeating: false, count: nx / 4 * (ny / 4) * (nz / 4))
        func P(_ i: Int, _ j: Int, _ k: Int) -> V3 { lo + V3(Float(i), Float(j), Float(k)) * h }
        for bz in 0..<(nz / 4) {
            for by in 0..<(ny / 4) {
                for bx in 0..<(nx / 4) {
                    let d = f(P(bx * 4 + 2, by * 4 + 2, bz * 4 + 2)), near = abs(d) < h * 5.4
                    live[(bz * (ny / 4) + by) * (nx / 4) + bx] = near
                    for k in (bz * 4)..<(bz * 4 + (bz == nz / 4 - 1 ? 5 : 4)) {
                        for j in (by * 4)..<(by * 4 + (by == ny / 4 - 1 ? 5 : 4)) {
                            for i in (bx * 4)..<(bx * 4 + (bx == nx / 4 - 1 ? 5 : 4)) {
                                v[(k * py + j) * px + i] = near ? f(P(i, j, k)) : d
                            }
                        }
                    }
                }
            }
        }
        var id = [Int32](repeating: -1, count: nx * ny * nz), pos: [V3] = [], nor: [V3] = [], ao: [Float] = [], ix: [UInt32] = []
        let cs: [(Int, Int, Int)] = [(0, 0, 0), (1, 0, 0), (0, 1, 0), (1, 1, 0), (0, 0, 1), (1, 0, 1), (0, 1, 1), (1, 1, 1)],
            es = [(0, 1), (2, 3), (4, 5), (6, 7), (0, 2), (1, 3), (4, 6), (5, 7), (0, 4), (1, 5), (2, 6), (3, 7)]
        for k in 0..<nz {
            for j in 0..<ny {
                for i in 0..<nx {
                    let b = (k * py + j) * px + i
                    let s0 = v[b] < 0
                    if (v[b + 1] < 0) == s0 && (v[b + px] < 0) == s0 && (v[b + px + 1] < 0) == s0 && (v[b + px * py] < 0) == s0
                        && (v[b + px * py + 1] < 0) == s0 && (v[b + px * py + px] < 0) == s0 && (v[b + px * py + px + 1] < 0) == s0
                    {
                        continue
                    }
                    var c = V3(0, 0, 0), n: Float = 0
                    for (a, q) in es {
                        let A = cs[a], B = cs[q], va = v[((k + A.2) * py + j + A.1) * px + i + A.0],
                            vb = v[((k + B.2) * py + j + B.1) * px + i + B.0]
                        if (va < 0) == (vb < 0) { continue }
                        let t = va / (va - vb)
                        c += mix3(P(i + A.0, j + A.1, k + A.2), P(i + B.0, j + B.1, k + B.2), t)
                        n += 1
                    }
                    var p = c / n
                    func grad(_ p: V3) -> V3 {
                        let e = h * 0.5, x = V3(e, 0, 0), y = V3(0, e, 0), z = V3(0, 0, e)
                        let g = V3(f(p + x) - f(p - x), f(p + y) - f(p - y), f(p + z) - f(p - z)) / (2 * e)
                        return g
                    }
                    let g = grad(p), l = max(simd_length(g), 0.2), st = clampf(f(p) / l, -h * 0.6, h * 0.6)
                    p -= g / l * st
                    let nn = grad(p), q = simd_length(nn) > 1e-5 ? simd_normalize(nn) : V3(0, 1, 0)
                    id[(k * ny + j) * nx + i] = Int32(pos.count)
                    pos.append(p)
                    nor.append(q)
                    ao.append(
                        clampf(0.35 + 0.65 * min(f(p + q * 0.016) / 0.016, 1) * clampf(0.3 + 0.7 * f(p + q * 0.06) / 0.055, 0, 1), 0, 1))
                }
            }
        }
        func quad(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ f: Bool) {
            let q = [id[a], id[b], id[c], id[d]]
            if q.contains(-1) { return }
            let u = q.map { UInt32($0) }
            if f { ix += [u[0], u[1], u[2], u[0], u[2], u[3]] } else { ix += [u[0], u[2], u[1], u[0], u[3], u[2]] }
        }
        for k in 1..<nz {
            for j in 1..<ny {
                for i in 1..<nx {
                    let b = (k * py + j) * px + i, s = v[b] < 0
                    func C(_ x: Int, _ y: Int, _ z: Int) -> Int { (z * ny + y) * nx + x }
                    if (v[b + 1] < 0) != s { quad(C(i, j - 1, k - 1), C(i, j, k - 1), C(i, j, k), C(i, j - 1, k), s) }
                    if (v[b + px] < 0) != s { quad(C(i - 1, j, k - 1), C(i - 1, j, k), C(i, j, k), C(i, j, k - 1), s) }
                    if (v[b + px * py] < 0) != s { quad(C(i - 1, j - 1, k), C(i, j - 1, k), C(i, j, k), C(i - 1, j, k), s) }
                }
            }
        }
        return (pos, nor, ao, ix)
    }
    @inline(__always) static func ell(_ p: V3, _ c: V3, _ r: V3) -> Float {
        let q = (p - c) / r, k0 = simd_length(q), k1 = simd_length(q / r)
        return k1 < 1e-6 ? -min(r.x, r.y, r.z) : k0 * (k0 - 1) / k1
    }
    @inline(__always) static func cone(_ p: V3, _ a: V3, _ b: V3, _ ra: Float, _ rb: Float) -> Float {
        let d = b - a, t = clampf(simd_dot(p - a, d) / simd_length_squared(d), 0, 1)
        return simd_distance(p, a + d * t) - (ra + (rb - ra) * t)
    }
    @inline(__always) static func box(_ p: V3, _ c: V3, _ h: V3, _ r: Float) -> Float {
        let q = simd_abs(p - c) - h + r
        return simd_length(simd_max(q, V3(0, 0, 0))) + min(max(q.x, q.y, q.z), 0) - r
    }
    @inline(__always) static func un(_ a: Float, _ b: Float, _ k: Float) -> Float {
        let h = max(k - abs(a - b), 0) / k
        return min(a, b) - h * h * k * 0.25
    }
    @inline(__always) static func cut(_ a: Float, _ b: Float, _ k: Float) -> Float { -un(-a, -b, k) }
}

/// A person modelled as cloth, skin and hair over an anatomy, then bound to the skeleton.
struct Sculptor {
    typealias F = Field
    let l: Look, fem: Bool, b: Float, sd: Float, jaw: Float, nose: Float, age: Float, eye: V3, kind: Int, hair: Int
    static let lift: Float = 0.62, S = V3(0.19, 1.42, 0)
    init(_ k: Look) {
        l = k
        fem = k.longHair
        b = k.build * (k.longHair ? 0.94 : 1)
        let q = k.skin.x * 91 + k.hair.y * 173 + k.top.z * 57 + k.legs.x * 211 + k.build * 37
        var r = RNG(UInt64(abs(q) * 1000))
        sd = r.r(0, 9)
        jaw = r.r(0.92, 1.10)
        nose = r.r(0.88, 1.18)
        age = r.f()
        eye = r.pick([V3(0.055, 0.026, 0.012), V3(0.055, 0.026, 0.012), V3(0.10, 0.16, 0.22), V3(0.07, 0.10, 0.045)])
        kind = k.style == 4 ? 1 : r.i(3)
        hair = k.style >= 0 ? k.style : (k.longHair ? [2, 2, 3, 4][r.i(4)] : [0, 0, 1, 0, 5][r.i(5)])
    }
    // arms are modelled raised, so sleeves and flanks do not fuse
    @inline(__always) func hang(_ a: V3) -> V3 {
        let c = cos(Sculptor.lift), s = sin(Sculptor.lift), d = a - Sculptor.S
        return V3(Sculptor.S.x + d.x * c + d.y * s, Sculptor.S.y - d.x * s + d.y * c, a.z)
    }
    @inline(__always) func fold(_ p: V3, _ f: Float) -> Float {
        sin(p.y * 62 * f + sin(p.x * 21 + sd) * 2.3 + p.z * 17) * sin(p.x * 15 + p.z * 19 + sd * 2 + p.y * 11)
    }

    func torso(_ p: V3, _ o: Float) -> Float {
        let a = V3(abs(p.x), p.y, p.z)
        var d: Float
        if fem {
            d = F.ell(p, V3(0, 1.31, -0.008), V3(0.142 * b + o, 0.20, 0.098 * b + o))
            d = F.un(d, F.ell(p, V3(0, 1.10, 0), V3(0.122 * b + o, 0.17, 0.090 * b + o)), 0.07)
            d = F.un(d, F.ell(p, V3(0, 0.935, -0.012), V3(0.168 * b + o, 0.13, 0.122 * b + o)), 0.08)
            d = F.un(d, F.ell(a, V3(0.064, 1.285, 0.068), V3(0.060, 0.062, 0.058) + o), 0.035)
            d = F.un(d, F.cone(a, V3(0, 1.43, -0.012), V3(0.150 * b, 1.418, -0.008), 0.052 + o, 0.045 + o), 0.05)
        } else {
            d = F.ell(p, V3(0, 1.31, -0.006), V3(0.166 * b + o, 0.20, 0.112 * b + o))
            d = F.un(d, F.ell(p, V3(0, 1.10, 0.004), V3(0.147 * b + o, 0.17, 0.103 * b + o + max(0, b - 1.05) * 0.2)), 0.07)
            d = F.un(d, F.ell(p, V3(0, 0.945, -0.006), V3(0.158 * b + o, 0.12, 0.115 * b + o)), 0.08)
            d = F.un(d, F.cone(a, V3(0, 1.43, -0.012), V3(0.165 * b, 1.420, -0.008), 0.058 + o, 0.054 + o), 0.05)
        }
        return F.un(d, F.cone(a, V3(0.02, 1.50, -0.018), V3(0.13, 1.44, -0.012), 0.040 + o, 0.036 + o), 0.05)
    }
    func arm(_ q: V3, _ o: Float) -> Float {
        let r: Float = fem ? 0.86 : 1.0, bb = 0.5 + b * 0.5
        let u = F.cone(q, V3(0.192, 1.412, -0.004), V3(0.225, 1.14, 0), 0.050 * r * bb + o, 0.039 * r + o),
            f = F.cone(q, V3(0.225, 1.14, 0), V3(0.238, 0.885, 0.012), 0.040 * r + o, 0.027 * r + o)
        return F.un(F.un(u, F.ell(q, V3(0.214, 1.29, 0.010), V3(0.040, 0.10, 0.046) * r + o), 0.03), f, 0.02)
    }
    func leg(_ a: V3, _ o: Float, _ loose: Float) -> Float {
        let r: Float = fem ? 0.96 : 1
        let t = F.cone(a, V3(0.088, 0.90, -0.004), V3(0.10, 0.50, 0.004), 0.083 * b * r + o, 0.055 * r + o + loose * 0.4),
            s = F.cone(a, V3(0.10, 0.50, 0.002), V3(0.10, 0.085, -0.010), 0.052 * r + o + loose * 0.4, 0.036 * r + o + loose)
        return F.un(F.un(t, s, 0.03), F.ell(a, V3(0.10, 0.37, -0.022), V3(0.050, 0.11, 0.052) * r + o), 0.03)
    }

    /// upper garment: 0 sweater, 1 jacket, 2 shirt; coats reach the knees
    func top(_ p: V3) -> Float {
        let a = V3(abs(p.x), p.y, p.z), q = hang(a), o: Float = l.coat ? 0.018 : (kind == 1 ? 0.012 : 0.008)
        var d = torso(p, o), s = F.cut(arm(q, o + 0.004), 0.893 - q.y, 0.006)
        s = F.un(s, simd_length(V2(simd_length(V2(q.x - 0.237, q.z - 0.012)) - 0.030 - o, q.y - 0.900)) - 0.007, 0.006)  // cuff
        let el = smooth(0.13, 0.02, simd_distance(q, V3(0.225, 1.14, 0))), wr = smooth(1.05, 0.91, q.y)
        s -= fold(q, 1.3) * (0.0018 + 0.0040 * el + 0.0026 * wr)
        d -= fold(p, 0.8) * (0.0014 + 0.0034 * smooth(1.22, 1.04, p.y) + 0.002 * smooth(1.33, 1.42, p.y))
        if l.coat {
            let ry = clampf((1.02 - p.y) / 0.40, 0, 1), rx = mix(0.158, 0.205, ry) * b, rz = mix(0.120, 0.160, ry) * b
            let sw = sin(atan2(p.x, p.z) * 9 + sd) * 0.010 * ry, sk = (simd_length(V2(p.x / rx, p.z / rz)) - 1) * rz - sw
            d = F.un(d, F.cut(sk, max(0.60 - p.y, p.y - 1.10), 0.01), 0.04)
        } else {
            d = F.cut(d, (kind == 0 ? 0.915 : 0.895) - p.y, 0.010)
            if kind == 0 { d = F.un(d, abs(p.y - 0.935) - 0.018 > 0 ? 9 : torso(p, 0.004), 0.01) }
        }
        d = F.un(d, s, 0.040)
        let nk = simd_length(V2(p.x, (p.z + 0.014 + (p.y - 1.5) * 0.25) * 0.95))
        d = F.cut(d, -(F.cone(p, V3(0, 1.44, 0.006), V3(0, 1.66, -0.01), 0.055, 0.075)), 0.008)
        if l.coat || kind != 0 {
            let open = max(0, p.z) * (l.coat ? 0.55 : 0.30), cy: Float = 1.478 - open * 0.9
            let ring = V2(nk - 0.066, p.y - cy)
            d = F.un(
                d,
                F.cut(
                    simd_length(V2(max(abs(ring.x) - 0.004, 0), max(abs(ring.y) - 0.020, 0))) - 0.005, 0.010 - (a.x + 0.05 - p.z * 0.55),
                    0.006), 0.010)
            let v = clampf((p.y - 1.10) / 0.36, 0, 1)
            if p.z > 0 {
                d += 0.007 * smooth(0.0045, 0.0015, abs(p.x - 0.006)) * smooth(1.45, 1.40, p.y)
                let lx = a.x - 0.010 - v * 0.052
                if l.coat || kind == 1 {
                    d -= 0.0055 * smooth(0.012, 0.004, abs(lx - 0.014) - 0.012) * smooth(1.12, 1.20, p.y) * smooth(1.47, 1.43, p.y)
                }
            }
        } else {
            d = F.un(d, simd_length(V2(nk - 0.063, p.y - 1.480)) - 0.0095, 0.010)
        }
        return d
    }
    func trousers(_ p: V3) -> Float {
        let a = V3(abs(p.x), p.y, p.z)
        var d = F.un(torso(p, 0.004), leg(a, 0.011, 0.012), 0.022)
        d = F.cut(d, p.y - 1.0, 0.004)
        let kn = smooth(0.16, 0.03, abs(p.y - 0.50)), an = smooth(0.24, 0.10, p.y), cr = smooth(0.80, 0.90, p.y) * smooth(1.0, 0.94, p.y)
        d -= fold(a + V3(0, 0, p.x > 0 ? 0.3 : 0), 1.1) * (0.0012 + 0.0032 * kn + 0.0042 * an + 0.0028 * cr)
        d += 0.0025 * smooth(0.004, 0.001, abs(a.z + 0.004)) * smooth(0.86, 0.80, p.y)
        return F.cut(d, 0.042 - p.y, 0.006)
    }
    func skirt(_ p: V3) -> Float {
        let ry = clampf((1.0 - p.y) / 0.42, 0, 1), rx = mix(0.135, 0.215, pow(ry, 0.8)) * b, rz = mix(0.100, 0.175, pow(ry, 0.8)) * b
        return F.cut(
            (simd_length(V2(p.x / rx, p.z / rz)) - 1) * rz - sin(atan2(p.x, p.z) * 13 + sd) * 0.011 * ry, max(0.58 - p.y, p.y - 1.0), 0.008)
    }
    func shoe(_ p: V3) -> Float {
        let a = V3(abs(p.x), p.y, p.z)
        var d = F.un(
            F.cone(a, V3(0.100, 0.046, -0.034), V3(0.106, 0.040, 0.085), 0.037, 0.040),
            F.ell(a, V3(0.107, 0.034, 0.118), V3(0.038, 0.030, 0.052)), 0.03)
        d = F.un(d, F.cone(a, V3(0.10, 0.07, -0.014), V3(0.10, 0.125, -0.016), 0.041, 0.040), 0.035)
        d += 0.0025 * smooth(0.003, 0.001, abs(p.y - 0.026))
        if p.z > 0.02 && p.z < 0.09 {
            d -=
                0.0030 * smooth(0.003, 0.0, abs((p.z - 0.02).truncatingRemainder(dividingBy: 0.014) - 0.007))
                * smooth(0.020, 0.012, abs(a.x - 0.103))
        }
        return F.cut(F.cut(d, 0.003 - p.y, 0.004), p.y - 0.118, 0.006)
    }
    func hand(_ p: V3) -> Float {
        let q = hang(V3(abs(p.x), p.y, p.z)), k: Float = fem ? 0.9 : 1
        var d = F.un(
            F.cone(q, V3(0.236, 0.93, 0.011), V3(0.239, 0.872, 0.014), 0.025 * k, 0.023 * k),
            F.box(q, V3(0.241, 0.834, 0.017), V3(0.0155, 0.043, 0.038) * k, 0.014), 0.020)
        for (i, (z, len)) in [(Float(-0.013), Float(0.80)), (0.007, 0.96), (0.027, 1.04), (0.046, 0.94)].enumerated() {
            let r: Float = (0.0088 - Float(3 - i) * 0.0003) * k, z = 0.017 + (z - 0.017) * k, A = V3(0.243, 0.798, z),
                B = V3(0.238, 0.798 - 0.040 * len, z + 0.001), C = V3(0.225, 0.798 - 0.074 * len, z + 0.002)
            d = F.un(d, min(F.cone(q, A, B, r * 1.1, r), F.cone(q, B, C, r, r * 0.86)), 0.006)
        }
        return F.un(
            d,
            min(
                F.cone(q, V3(0.237, 0.862, 0.040), V3(0.228, 0.826, 0.064), 0.013 * k, 0.0108 * k),
                F.cone(q, V3(0.228, 0.826, 0.064), V3(0.222, 0.797, 0.071), 0.0105 * k, 0.0088 * k)), 0.012)
    }
    static let eyeC = V3(0.0312, 1.6675, 0.0745)
    func head(_ p: V3) -> Float {
        let a = V3(abs(p.x), p.y, p.z), fw: Float = fem ? 0.93 : 1
        var d = F.ell(p, V3(0, 1.692, -0.012), V3(0.0765, 0.084, 0.094))
        d = F.un(d, F.ell(p, V3(0, 1.640, 0.024), V3(0.0625 * fw, 0.082, 0.066)), 0.030)
        // jaw, chin, cheekbones
        d = F.un(d, F.cone(a, V3(0, 1.572, 0.066), V3(0.050 * jaw * fw, 1.606, 0.004), 0.0205, 0.021), 0.030)
        d = F.un(d, F.ell(p, V3(0, 1.567, 0.074), V3(0.021 * jaw, 0.015, 0.016) * (fem ? 0.9 : 1.05)), 0.016)
        d = F.un(d, F.ell(a, V3(0.041 * fw, 1.638, 0.058), V3(0.021, 0.019, 0.021)), 0.026)
        // brow, sockets
        d = F.un(d, F.cone(a, V3(0.010, 1.6885, 0.0855), V3(0.041, 1.6900, 0.0700), fem ? 0.0075 : 0.0100, fem ? 0.007 : 0.0092), 0.014)
        d = F.cut(d, -(simd_distance(a, V3(0.0315, 1.6675, 0.0985)) - 0.0155), 0.016)
        d = F.un(d, F.cone(p, V3(0, 1.677, 0.0860), V3(0, 1.638, 0.0860 + 0.0205 * nose), 0.0072, 0.0092), 0.010)
        d = F.un(d, F.ell(p, V3(0, 1.6335, 0.0865 + 0.0205 * nose), V3(0.0115, 0.0095, 0.0110) * nose), 0.006)
        d = F.un(d, F.ell(a, V3(0.0128 * nose, 1.6320, 0.0920), V3(0.0070, 0.0068, 0.0095)), 0.006)
        d = F.cut(d, -F.ell(a, V3(0.0066, 1.6245, 0.0985), V3(0.0034, 0.0036, 0.0055)), 0.003)
        // mouth
        d = F.un(d, F.ell(p, V3(0, 1.6035, 0.0790), V3(0.026, 0.017, 0.0150)), 0.012)
        let full: Float = fem ? 1.22 : 0.95
        d = F.un(d, F.cone(a, V3(0.0040, 1.6070, 0.0915), V3(0.0225, 1.6030, 0.0800), 0.0050 * full, 0.0024), 0.005)
        d = F.un(d, F.cone(a, V3(0, 1.5970, 0.0900), V3(0.0195, 1.6005, 0.0795), 0.0062 * full, 0.0028), 0.005)
        d = F.cut(d, -F.cone(a, V3(0, 1.6018, 0.1010), V3(0.0215, 1.6012, 0.0875), 0.0028, 0.0016), 0.0050)
        var ear = F.ell(a, V3(0.0785, 1.655, -0.010), V3(0.0085, 0.0300, 0.0175))
        ear = F.cut(ear, -F.ell(a, V3(0.0865, 1.659, -0.008), V3(0.0060, 0.0190, 0.0100)), 0.004)
        d = F.un(d, ear, 0.006)
        let nk: Float = fem ? 0.88 : 1
        let neck = F.un(
            F.cone(p, V3(0, 1.43, -0.012), V3(0, 1.60, -0.014), 0.056 * nk, 0.052 * nk),
            F.cone(a, V3(0.012, 1.465, 0.040), V3(0.055, 1.61, -0.020), 0.009, 0.012), 0.020)
        d = F.un(d, neck, 0.018)
        if !fem { d = F.un(d, F.ell(p, V3(0, 1.525, 0.040), V3(0.008, 0.012, 0.010)), 0.012) }
        return d
    }
    func strands(_ p: V3) -> Float {
        let t = atan2(p.x, p.z + 0.02)
        return sin(t * 34 + p.y * 22 + sd) * 0.0016 + sin(t * 13 - p.y * 31 + sd * 3) * 0.0030
    }
    func hairF(_ p: V3) -> Float {
        let a = V3(abs(p.x), p.y, p.z), th: Float = [0.009, 0.017, 0.014, 0.011, 0.030, 0][hair]
        var d = F.ell(p, V3(0, 1.692 + th * 0.35, -0.014 - th * 0.1), V3(0.0775, 0.085, 0.095) + th)
        d = F.un(d, F.ell(p, V3(0, 1.655, -0.034), V3(0.0715, 0.085, 0.066) + th * 0.8), 0.03)
        let face = F.ell(p, V3(0, 1.632 - th * 0.2, 0.082), V3(0.0665 + (hair >= 2 ? 0.002 : 0), 0.0985, 0.078)),
            side = max(max(F.box(a, V3(0.085, 1.62, 0.022), V3(0.03, 0.055, 0.034), 0.02), -0.0), 0)
        d = F.cut(d, -face, 0.010)
        switch hair {
        case 0, 1:
            d = F.cut(d, -side + 0.004, 0.006)
            d = F.cut(d, 1.590 - p.y + max(p.z, -0.04) * 0.5, 0.008)
            d = F.cut(d, -F.ell(a, V3(0.083, 1.652, -0.010), V3(0.016, 0.034, 0.022)), 0.006)
            d -= strands(p) * (hair == 1 ? 1.5 : 0.8) + (hair == 1 ? fold(p, 1.6) * 0.004 : 0)
        case 2:
            d = F.un(d, F.ell(p, V3(0, 1.555, -0.060), V3(0.084, 0.150, 0.046)), 0.03)
            d = F.un(d, F.cone(a, V3(0.074, 1.690, 0.012), V3(0.080, 1.500, 0.024), 0.020, 0.017), 0.022)
            d -= strands(p) * 1.3
            d = F.cut(d, 1.425 + a.x * 0.2 - p.y, 0.012)
        case 3:
            d = F.un(d, F.ell(p, V3(0, 1.752, -0.085), V3(0.042, 0.038, 0.040)), 0.010)
            d = F.cut(d, 1.600 - p.y, 0.008)
            d -= strands(p)
        case 4:
            d = F.un(d, F.ell(p, V3(0, 1.640, -0.050), V3(0.104, 0.100, 0.078)), 0.03)
            d = F.cut(d, -F.ell(p, V3(0, 1.622, 0.090), V3(0.069, 0.098, 0.082)), 0.014)
            let w = p * 118, fq = smooth(-0.002, 0.030, F.ell(p, V3(0, 1.628, 0.090), V3(0.069, 0.098, 0.082)))
            d -=
                fq * (sin(w.x + sin(w.y * 0.7) * 1.4) * sin(w.y + sin(w.z * 0.8)) * sin(w.z + sin(w.x * 0.6))) * 0.0060 + fq
                * sin(p.x * 57 + sd) * sin(p.y * 61) * sin(p.z * 53) * 0.0045
            d = F.cut(d, 1.555 - p.y, 0.012)
        default: d = 9
        }
        return d
    }
    func scarf(_ p: V3) -> Float {
        let nk = simd_length(V2(p.x, p.z + 0.010))
        var d = simd_length(V2((nk - 0.074) * 0.95, (p.y - 1.482 + p.z * 0.22) * 0.72)) - 0.030
        d -= sin(atan2(p.x, p.z) * 3 + p.y * 90 + sd) * 0.0045
        d = F.un(
            d,
            F.box(p, V3(0.045, 1.345, 0.135 + (1.42 - p.y) * -0.06), V3(0.034, 0.115, 0.010), 0.008) - sin(p.x * 160 + p.y * 14) * 0.0022,
            0.022)
        return F.un(d, F.box(p, V3(0.010, 1.375, 0.132), V3(0.032, 0.085, 0.009), 0.007) - sin(p.x * 150 - p.y * 10) * 0.0022, 0.018)
    }
    func pack(_ p: V3) -> Float {
        let a = V3(abs(p.x), p.y, p.z)
        var d = F.box(p, V3(0, 1.245, -0.205), V3(0.138, 0.185, 0.070), 0.050)
        d = F.un(d, F.box(p, V3(0, 1.160, -0.278), V3(0.100, 0.080, 0.020), 0.018), 0.008)
        d += 0.003 * smooth(0.0035, 0.001, abs(p.y - 1.335 + abs(p.z + 0.2) * 0.1))
        d -= fold(p, 0.5) * 0.0022
        var s: Float = 9
        let q: [V3] = [
            V3(0.088, 1.40, -0.150), V3(0.090, 1.497, -0.055), V3(0.092, 1.482, 0.045), V3(0.097, 1.390, 0.118), V3(0.112, 1.255, 0.128),
            V3(0.146, 1.140, 0.070), V3(0.150, 1.095, -0.060), V3(0.125, 1.090, -0.150)
        ]
        for i in 0..<(q.count - 1) { s = min(s, F.cone(a, q[i], q[i + 1], 0.0165, 0.0165)) }
        return min(d, s)
    }

    enum Bind { case top, legs, head, hand, shoe, pack, scarf, skirt }
    func weights(_ p: V3, _ k: Bind) -> [(Int, Float)] {
        let s = p.x >= 0, th = s ? 7 : 9, sh = s ? 8 : 10, ua = s ? 3 : 5, fa = s ? 4 : 6
        switch k {
        case .head:
            let h = smooth(1.475, 1.565, p.y - p.z * 0.25)
            return [(1, 1 - h), (2, h)]
        case .scarf: return [(1, 0.85), (2, 0.15)]
        case .pack: return [(1, 1)]
        case .shoe: return [(sh, 1)]
        case .hand: return [(fa, 1)]
        case .legs:
            let side = smooth(0, 0.030, abs(p.x)), t = smooth(0.985, 0.845, p.y) * mix(0.5, 1, side), kn = smooth(0.555, 0.445, p.y)
            return [(0, 1 - t), (th, t * (1 - kn)), (sh, t * kn)]
        case .skirt:
            let t = smooth(0.95, 0.66, p.y) * 0.62 * smooth(0, 0.10, abs(p.x))
            return [(0, 1 - t), (th, t)]
        case .top:
            let a = V3(abs(p.x), p.y, p.z), q = hang(a), ax = simd_normalize(V3(0.035, -0.28, 0)), al = simd_dot(q - Sculptor.S, ax),
                off = simd_length(q - Sculptor.S - ax * al),
                w = al > 0.16 && off < 0.09 ? 1 : smooth(-0.055, 0.055, al) * smooth(0.125, 0.075, off),
                e = smooth(-0.045, 0.045, simd_dot(q - V3(0.225, 1.14, 0), ax))
            let hip = smooth(1.10, 0.985, p.y), t = l.coat ? smooth(0.94, 0.66, p.y) * 0.60 * smooth(0, 0.10, abs(p.x)) : 0
            let r = 1 - w
            return [(ua, w * (1 - e)), (fa, w * e), (1, r * (1 - hip))]
                + (r * hip > 0.01 ? [t > 0.01 ? (th, r * hip * t) : (0, 0), (0, r * hip * (1 - t))] : [])
        }
    }

    /// lod 0 close-up, 1 across the street, 2 far away
    func build(_ lod: Int) -> (Mesh, [UInt8]) {
        let m = Mesh()
        var sk: [UInt8] = []
        let cl = cos(-Sculptor.lift), sl = sin(-Sculptor.lift)
        func part(_ f: (V3) -> Float, _ lo: V3, _ hi: V3, _ h: [Float], _ mat: M, _ bind: Bind, _ col: (V3, V3) -> V3) {
            let r = Field.mesh(f, lo, hi, h[lod]), base = UInt32(m.v.count)
            for i in r.p.indices {
                var p = r.p[i], n = r.n[i]
                var w = weights(p, bind).filter { $0.1 > 0.004 }.sorted { $0.1 > $1.1 }
                if w.count > 4 { w = Array(w[0..<4]) }
                let tot = w.reduce(0) { $0 + $1.1 }
                let c = col(p, n)
                let aw = bind == .hand ? 1 : w.reduce(Float(0)) { $0 + ((3...6).contains($1.0) ? $1.1 : 0) } / max(tot, 1e-5)
                if aw > 0 && (bind == .top || bind == .hand) {
                    let s: Float = p.x >= 0 ? 1 : -1, d = p - V3(0.19 * s, 1.42, 0),
                        q = V3(0.19 * s + d.x * cl - d.y * sl * s, 1.42 + d.x * sl * s + d.y * cl, p.z),
                        k = V3(n.x * cl - n.y * sl * s, n.x * sl * s + n.y * cl, n.z)
                    p = mix3(p, q, aw)
                    n = simd_normalize(mix3(n, k, aw))
                }
                m.ao = r.ao[i]
                _ = m.add(p, n, V2(atan2(p.x, p.z + 0.001) * 0.12, p.y), c)
                var a: [UInt8] = [0, 0, 0, 0], b: [UInt8] = [0, 0, 0, 0], left = 255
                for (j, x) in w.enumerated() {
                    a[j] = UInt8(x.0)
                    let q = j == w.count - 1 ? left : min(left, Int(x.1 / tot * 255 + 0.5))
                    b[j] = UInt8(q)
                    left -= q
                }
                sk += a
                sk += b
            }
            m.ao = 1
            var k = 0
            while k < r.i.count {
                m.tri(base + r.i[k], base + r.i[k + 1], base + r.i[k + 2], mat)
                k += 3
            }
        }
        func solid(_ bone: Int, _ f: (Mesh) -> Void) {
            f(m)
            while sk.count < m.v.count * 8 { sk += [UInt8(bone), 0, 0, 0, 255, 0, 0, 0] }
        }
        let T = l.top, P = l.legs, S = l.skin, big: [Float] = [0.0095, 0.018, 0.034], shirt = V3(0.62, 0.61, 0.58)
        let tm: M = l.coat ? .cloth : (kind == 0 ? .knit : (kind == 1 && l.style != 4 ? (sd > 6 ? .leather : .denim) : .cloth))
        let deep: Float = l.coat ? 0.24 : 0.22
        part(
            top, V3(-0.62, l.coat ? 0.57 : 0.87, -deep), V3(0.62, 1.56, deep), big, tm, .top,
            { p, _ in
                let rib: Float = tm == .knit && abs(p.y - 0.935) < 0.022 ? 0.82 : 1
                return T * rib
            })
        if l.skirt {
            part(skirt, V3(-0.27, 0.55, -0.24), V3(0.27, 1.02, 0.24), big, .cloth, .skirt, { _, _ in P * 1.5 + 0.015 })
            part(
                { leg(V3(abs($0.x), $0.y, $0.z), 0, 0) }, V3(-0.20, 0.05, -0.13), V3(0.20, 0.72, 0.13), big, .cloth, .legs,
                { _, _ in V3(0.018, 0.017, 0.020) })
        } else {
            part(
                trousers, V3(-0.24, 0.02, -0.20), V3(0.24, 1.02, 0.20), big, l.coat || kind == 2 ? .cloth : .denim, .legs,
                { p, _ in
                    P * (abs(p.y - 0.058) < 0.012 ? 0.8 : 1)
                        * (1 + 0.35 * smooth(0.05, 0.0, abs(p.z - 0.07)) * smooth(0.45, 0.62, p.y) * smooth(0.85, 0.70, p.y))
                })
        }
        part(
            shoe, V3(-0.17, -0.01, -0.10), V3(0.17, 0.14, 0.19), [0.0055, 0.011, 0.022], .leather, .shoe,
            { p, _ in p.y < 0.026 ? (l.shoes.x > 0.4 ? V3(0.62, 0.61, 0.58) : V3(0.03, 0.028, 0.026)) : l.shoes })
        part(
            hand, V3(-0.66, 0.78, -0.03), V3(0.66, 1.16, 0.11), [0.0034, 0.0075, 0.018], .skin, .hand,
            { _, n in S * mix(0.88, 1.03, clampf(n.x * 0.5 + 0.5, 0, 1)) })
        let br = l.hair * 0.8,
            lip = mix3(S * V3(0.92, 0.56, 0.54), fem ? V3(0.42, 0.085, 0.085) : S * V3(0.95, 0.62, 0.60), fem ? 0.55 : 0.5),
            beard: Float = fem ? 0 : (age > 0.65 ? 0.62 : (age > 0.35 ? 0.22 : 0.06))
        part(
            head, V3(-0.105, 1.425, -0.125), V3(0.105, 1.795, 0.125), [0.0027, 0.0066, 0.017], .skin, .head,
            { p, n in
                let a = V3(abs(p.x), p.y, p.z)
                var c = S
                let e = Sculptor.eyeC
                c =
                    c
                    * mix3(
                        V3(1, 1, 1), V3(1.10, 0.86, 0.84),
                        0.36 * smooth(0.030, 0.008, simd_distance(a, V3(0.040, 1.634, 0.076))) + 0.45
                            * smooth(0.020, 0.008, simd_distance(p, V3(0, 1.634, 0.105))))
                c *= mix(1, 0.86, smooth(0.024, 0.014, simd_distance(a, e + V3(0, -0.006, 0.012))))
                if p.z > 0.05 {
                    let up = F.cone(a, V3(0.0030, 1.6068, 0.0930), V3(0.0230, 1.6028, 0.0810), 0.0044, 0.0022),
                        dn = F.cone(a, V3(0, 1.5968, 0.0920), V3(0.0200, 1.6000, 0.0805), 0.0056, 0.0026)
                    c = mix3(c, lip, smooth(0.0022, -0.0004, min(up, dn)))
                    c = mix3(c, S * 0.25, smooth(0.0016, 0.0004, abs(p.y - 1.6016)) * smooth(0.026, 0.022, a.x) * smooth(0.078, 0.082, p.z))
                }
                if beard > 0 && p.z > -0.03 {
                    let z =
                        smooth(1.628, 1.606, p.y) * smooth(1.50, 1.545, p.y)
                        * smooth(0.0, 0.010, min(F.cone(a, V3(0, 1.602, 0.09), V3(0.02, 1.602, 0.08), 0.006, 0.003), 1) + 0.004)
                    c = mix3(c, l.hair * 0.7 + S * 0.10, z * beard)
                }
                let bd = F.cone(a, V3(0.0140, 1.6845, 0.0935), V3(0.0320, 1.6905, 0.0860), 0.0030, 0.0032),
                    b2 = F.cone(a, V3(0.0320, 1.6905, 0.0860), V3(0.0480, 1.6850, 0.0690), 0.0032, 0.0014)
                c = mix3(c, br, 0.88 * smooth(fem ? 0.0020 : 0.0034, -0.0010, min(bd, b2)))
                _ = n
                return c
            })
        if lod < 2 {
            solid(2) { m in
                for s in [Float(-1), 1] {
                    let c = V3(Sculptor.eyeC.x * s, Sculptor.eyeC.y, Sculptor.eyeC.z), sg = lod == 0 ? 18 : 8,
                        q = simd_quatf(angle: s * 0.03, axis: V3(0, 1, 0))
                    var pr: [UInt32] = []
                    for (a, col) in [
                        (Float(0.001), V3(0.004, 0.004, 0.004)), (0.20, V3(0.004, 0.004, 0.004)), (0.21, eye), (0.42, eye * 1.5),
                        (0.50, eye * 0.35), (0.53, V3(0.56, 0.52, 0.49)), (0.9, V3(0.56, 0.50, 0.47)), (1.5, V3(0.50, 0.30, 0.27))
                    ] {
                        let row = (0...sg).map { j -> UInt32 in
                            let t = Float(j) / Float(sg) * 2 * .pi, n = q.act(V3(sin(a) * cos(t), sin(a) * sin(t), cos(a)))
                            return m.add(c + n * 0.0125, n, .zero, col)
                        }
                        if !pr.isEmpty {
                            for j in 0..<sg {
                                m.tri(pr[j], row[j], row[j + 1], .lens)
                                m.tri(pr[j], row[j + 1], pr[j + 1], .lens)
                            }
                        }
                        pr = row
                    }
                    // lids: thin shells over the eyeball, opening in an almond
                    let ns = lod == 0 ? 16 : 6, nr = lod == 0 ? 7 : 3, skc = S * V3(0.90, 0.84, 0.82),
                        lash = simd_min(l.hair * 0.35, V3(0.02, 0.016, 0.014))
                    func on(_ az: Float, _ el: Float, _ r: Float) -> (V3, V3) {
                        let n = q.act(V3(sin(az) * cos(el), sin(el), cos(az) * cos(el)))
                        return (c + n * r, n)
                    }
                    for up in [true, false] {
                        var pr: [UInt32] = []
                        for k in 0...(nr + 1) {
                            let row = (0...ns).map { j -> UInt32 in
                                let u = Float(j) / Float(ns) * 2 - 1, az = u * 1.16, arch = pow(max(0, 1 - u * u), 0.62),
                                    ed = up ? 0.335 * arch + 0.05 * u * s : -0.27 * arch + 0.05 * u * s
                                let t = max(0, Float(k - 1) / Float(nr)), el = ed + (up ? 1 : -1) * t * (1.30 - abs(ed))
                                let g = on(
                                    az, k == 0 ? ed + (up ? 0.012 : -0.012) : el, k == 0 ? 0.0122 : 0.0138 + (up && k == 1 ? 0.0004 : 0))
                                return m.add(
                                    g.0, k == 0 ? V3(0, up ? -1 : 1, 0) : g.1, .zero,
                                    up
                                        ? (k <= 1 ? lash : mix3(lash, skc, smooth(0.02, 0.10, t)))
                                        : (k <= 1 ? skc * V3(0.82, 0.62, 0.60) : skc))
                            }
                            if !pr.isEmpty {
                                for j in 0..<ns {
                                    if up {
                                        m.tri(pr[j], pr[j + 1], row[j + 1], .skin)
                                        m.tri(pr[j], row[j + 1], row[j], .skin)
                                    } else {
                                        m.tri(pr[j], row[j + 1], pr[j + 1], .skin)
                                        m.tri(pr[j], row[j], row[j + 1], .skin)
                                    }
                                }
                            }
                            pr = row
                        }
                    }
                }
            }
        }
        if hair < 5 && l.hat != 4 {
            let hh = l.hair
            part(
                l.hat > 0 ? { F.cut(hairF($0), $0.y - 1.728, 0.004) } : hairF, V3(-0.145, 1.40, -0.165), V3(0.145, 1.84, 0.105),
                [0.0040, 0.0085, 0.020], .hair, .head, { p, _ in hh * (0.85 + 0.3 * sin(p.x * 300 + p.y * 40) * 0.5) })
        }
        if l.scarf != nil {
            let c = l.scarf!
            part(
                scarf, V3(-0.13, 1.20, -0.13), V3(0.13, 1.56, 0.17), [0.0055, 0.011, 0.024], .knit, .scarf,
                { p, _ in c * (abs(p.y - 1.25) < 0.008 || abs(p.y - 1.30) < 0.006 ? 1.5 : 1) })
        }
        if l.bag {
            part(
                pack, V3(-0.19, 1.03, -0.32), V3(0.19, 1.54, 0.16), [0.0065, 0.013, 0.028], .canvas, .pack,
                { p, _ in
                    p.z > -0.13 ? V3(0.022, 0.026, 0.028) : (p.z < -0.262 && p.y < 1.25 ? V3(0.040, 0.16, 0.17) : V3(0.055, 0.22, 0.23))
                })
        }
        let sg = [24, 14, 8][lod]
        switch l.hat {
        case 1:
            let c = V3(0.17, 0.014, 0.022)
            part(
                { p in
                    let q = p - V3(0.014, 1.768 - p.x * 0.20, -0.016)
                    return F.un(
                        F.ell(q, V3(0, 0.006, 0), V3(0.128, 0.034, 0.124)) - sin(atan2(q.x, q.z) * 7 + sd) * 0.003,
                        F.ell(p, V3(0, 1.735, -0.010), V3(0.088, 0.030, 0.104)), 0.02)
                }, V3(-0.15, 1.68, -0.16), V3(0.17, 1.84, 0.14), [0.0060, 0.012, 0.022], .knit, .head, { _, _ in c })
        case 2:
            let c = T * 0.6
            solid(2) { m in
                m.lathe(
                    V3(0, 1.708, -0.008),
                    [V2(0.095, 0), V2(0.099, 0.02), V2(0.094, 0.058), V2(0.066, 0.086), V2(0.02, 0.098), V2(0.001, 0.099)], sg, .cloth, c)
                m.pill(V3(0, 1.713, 0.112), V3(0.066, 0.006, 0.054), .cloth, c * 0.8, n: 3, pitch: 0.16)
            }
        case 3:
            let c = V3(0.010, 0.014, 0.040)
            solid(2) { m in
                m.lathe(
                    V3(0, 1.706, -0.008),
                    [
                        V2(0.098, 0), V2(0.101, 0.012), V2(0.101, 0.036), V2(0.118, 0.052), V2(0.128, 0.066), V2(0.120, 0.080),
                        V2(0.07, 0.088), V2(0.001, 0.090)
                    ], sg, .cloth, c)
                m.lathe(V3(0, 1.713, -0.008), [V2(0.1025, 0), V2(0.1025, 0.016)], sg, .leather, V3(0.012, 0.012, 0.013))
                m.pill(V3(0, 1.704, 0.108), V3(0.070, 0.0055, 0.045), .lens, V3(0.010, 0.010, 0.011), n: 3, pitch: 0.35)
                m.pill(V3(0, 1.748, 0.103), V3(0.014, 0.018, 0.005), .gold, V3(0.9, 0.62, 0.22), n: 2.4)
            }
        case 4:
            let c = T * 0.95
            part(
                { p in
                    F.cut(
                        F.un(
                            F.ell(p, V3(0, 1.668, -0.026), V3(0.108, 0.132, 0.120)), F.ell(p, V3(0, 1.52, -0.035), V3(0.105, 0.06, 0.09)),
                            0.05) - fold(p, 1) * 0.003, -F.ell(p, V3(0, 1.640, 0.095), V3(0.074, 0.112, 0.090)), 0.012)
                }, V3(-0.14, 1.44, -0.18), V3(0.14, 1.83, 0.12), [0.0060, 0.012, 0.024], .knit, .head, { _, _ in c })
        default: break
        }
        if (l.coat || kind == 2) && lod == 0 {
            solid(1) { m in
                for i in 0..<4 {
                    let y = 1.375 - Float(i) * 0.095
                    if y < 1.02 && !l.coat { continue }
                    var z: Float = 0.24
                    while z > 0 && top(V3(0.018, y, z)) > 0 { z -= 0.002 }
                    m.pill(V3(0.018, y, z + 0.001), V3(0.0075, 0.0075, 0.003), .lens, l.coat ? V3(0.02, 0.018, 0.016) : shirt, n: 2, seg: 8)
                }
            }
        }
        return (m, sk)
    }

    /// rough solid pieces, one per bone, seen only by traced light
    func pieces() -> [(Int, Mesh)] {
        let J = Figure.joints, T = l.top, P = l.legs
        func tube(_ a: V3, _ b: V3, _ r0: Float, _ r1: Float, _ rz: Float, _ c: V3, _ bone: Int) -> (Int, Mesh) {
            let m = Mesh()
            var id: [UInt32] = []
            for (p, r) in [(a, r0 * 0.4), (mix3(a, b, 0.12), r0), (mix3(a, b, 0.88), r1), (b, r1 * 0.4)] {
                for i in 0..<6 {
                    let t = Float(i) / 6 * 2 * .pi, n = V3(cos(t), 0, sin(t))
                    id.append(m.add(p + V3(n.x * r, 0, n.z * r * rz) - J[bone], n, .zero, c))
                }
            }
            let up = b.y > a.y
            for k in 0..<3 {
                for i in 0..<6 {
                    let q = id[k * 6 + i], w = id[k * 6 + (i + 1) % 6], x = id[k * 6 + 6 + i], y = id[k * 6 + 6 + (i + 1) % 6]
                    if up {
                        m.tri(q, x, y, .flat)
                        m.tri(q, y, w, .flat)
                    } else {
                        m.tri(q, y, x, .flat)
                        m.tri(q, w, y, .flat)
                    }
                }
            }
            return (bone, m)
        }
        var o = [
            tube(V3(0, 0.84, 0), V3(0, 1.06, 0), 0.15 * b, 0.15 * b, 0.7, l.coat ? T : P, 0),
            tube(V3(0, 1.0, 0), V3(0, 1.50, 0), 0.145 * b, 0.16 * b, 0.66, T, 1),
            tube(V3(0, 1.48, 0), V3(0, 1.79, 0), 0.07, 0.085, 1.1, mix3(l.skin, l.hair, 0.4), 2)
        ]
        for (s, a, f, t, k) in [(Float(1), 3, 4, 7, 8), (-1, 5, 6, 9, 10)] {
            o += [
                tube(V3(0.19 * s, 1.45, 0), V3(0.225 * s, 1.13, 0), 0.052, 0.045, 1, T, a),
                tube(V3(0.225 * s, 1.15, 0), V3(0.238 * s, 0.76, 0.012), 0.044, 0.030, 1, mix3(T, l.skin, 0.3), f),
                tube(V3(0.09 * s, 0.92, 0), V3(0.10 * s, 0.49, 0), 0.082 * b, 0.060, 1, P, t),
                tube(V3(0.10 * s, 0.51, 0), V3(0.10 * s, 0.02, 0), 0.058, 0.048, 1.1, P, k)
            ]
        }
        return o
    }
}

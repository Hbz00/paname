import simd

/// Short cut-outs on the photographed arch. Each end follows the skin underneath,
/// including the middle brow bone shared by both sides.
enum Brows {
    private struct Sample {
        var p: V3, n: V3, skin: (UInt32, UInt32)
    }

    static func grow(_ w: Persona, _ o: inout Cast.Soup, _ b: Cast.Base, _ p: [V3], _ n: [V3], _ sk: [(UInt32, UInt32)]) {
        var rng = RNG(Hair.seed(w.name) ^ 0xB804)
        var extra = RNG(Hair.seed(w.name) ^ 0xB805)
        let base = w.female ? rng.r(0, 0.52) : min(1, rng.r(0.32, 0.78) + w.age * 0.54)
        let full = clampf(base + w.form.density * 0.46, 0, 1)
        let curve = w.form.arch * 0.006
        let count = 180 + Int(full * 80)
        for side: Float in [1, -1] {
            var triangles: [SIMD3<Int32>] = []
            for t in b.code.indices where b.code[t] == Cast.Kind.face.rawValue << 4 {
                let a = Int(b.tri[3 * t]), u = b.uv[a]
                if (u.x - 0.5) * side < 0 || abs(u.x - 0.5) > 0.17 || abs(u.y - 0.25) > 0.065 { continue }
                triangles.append(SIMD3(Int32(a), Int32(b.tri[3 * t + 1]), Int32(b.tri[3 * t + 2])))
            }
            func sample(_ uv: V2) -> Sample? {
                for tri in triangles {
                    let i = Int(tri.x), j = Int(tri.y), k = Int(tri.z)
                    let x = b.uv[j] - b.uv[i], y = b.uv[k] - b.uv[i], d = uv - b.uv[i]
                    let area = cross2(x, y)
                    if abs(area) < 1e-10 { continue }
                    let u = cross2(d, y) / area, v = cross2(x, d) / area, t = 1 - u - v
                    if min(t, u, v) < 0 { continue }
                    var weights: [UInt32: Float] = [:]
                    for (index, f) in [(i, t), (j, u), (k, v)] {
                        let (ids, values) = index < sk.count ? sk[index] : b.sk[index]
                        for slot in stride(from: 0, to: 32, by: 8) {
                            let value = values >> slot & 255
                            if value > 0 { weights[ids >> slot & 255, default: 0] += Float(value) * f }
                        }
                    }
                    let normal = simd_normalize(n[i] * t + n[j] * u + n[k] * v)
                    return Sample(p: p[i] * t + p[j] * u + p[k] * v, n: normal, skin: Wardrobe.Fit.pack(weights))
                }
                return nil
            }
            // One triangle per hair leaves room for a second independent set of roots.
            func scatter(_ rng: inout RNG) {
                var made = 0
                for _ in 0..<(count * 2) {
                    if made == count { break }
                    // More roots along the lower middle. The tail narrows as the hairs turn outwards.
                    let t = rng.chance(0.48) ? (rng.f() + rng.f()) * 0.42 : rng.f()
                    let fall = smooth(0.56, 1, t), arch = smooth(0, 0.65, t)
                    let band = mix(0.0042, 0.012, full) * (1 - fall * 0.70)
                    let height = 0.258 - arch * (0.016 + curve) + fall * (0.009 + curve * 0.6) + (rng.f() + rng.f() - 0.86) * band
                    let uv = V2(0.5 + side * (0.024 + t * 0.078), height)
                    guard let a = sample(uv) else { continue }
                    let angle = 0.33 + 0.84 * smooth(0.30, 0, t) - 0.71 * smooth(0.46, 0.95, t) + rng.r(-0.19, 0.19)
                    let step = V2(side * cos(angle), -sin(angle)) / V2(0.53, 0.56)
                    let length = rng.r(0.0053, 0.0084)
                    guard let test = sample(uv + step * length) else { continue }
                    let ratio = length / max(0.001, simd_distance(test.p, a.p))
                    guard let end = sample(uv + step * (length * ratio)) else { continue }
                    let root = a.p + a.n * 0.00012
                    let tip = end.p + end.n * rng.r(0.00042, 0.00095 + full * 0.00065)
                    if !(0.0051...0.0089).contains(simd_distance(root, tip)) { continue }
                    // The shader bends a narrower strand within this taper.
                    let width = rng.r(0.000132, 0.00019) + full * 0.000145
                    let across = simd_normalize(simd_cross(a.n + end.n, tip - root)) * (0.5 * width)
                    let grey = rng.chance(w.grey * 0.72)
                    let warm = w.hair * V3(0.99, 0.93, 0.88) + V3(0.012, 0.008, 0.006)
                    let colour = (grey ? V3(0.34, 0.32, 0.29) : warm) * rng.r(0.70, 1.16)
                    let first = UInt32(o.v.count)
                    _ = o.add(root - across, a.n, V2(-side, 0), col: colour, mat: 0, kind: .lash, sub: 2, sk: a.skin)
                    _ = o.add(tip, end.n, V2(0, 1), col: colour, mat: 0, kind: .lash, sub: 2, sk: end.skin)
                    _ = o.add(root + across, a.n, V2(side, 0), col: colour, mat: 0, kind: .lash, sub: 2, sk: a.skin)
                    o.c += [first, first + 1, first + 2]
                    made += 1
                }
            }
            scatter(&rng)
            scatter(&extra)
        }
    }
}

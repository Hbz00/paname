import Foundation
import simd

/// Fine modelling in code: swept bars, carved columns and planed boards, and the street furniture made from them.
extension Mesh {
    /// a smooth skin over a grid of points; `wrap` closes it across the columns. shade gives colour and occlusion
    func weave(_ p: [[V3]], _ m: M, wrap: Bool, uv: (Int, Int) -> V2, _ shade: (Int, Int) -> (V3, Float)) {
        let R = p.count, C = p[0].count, cn = wrap ? C : C - 1
        var n = [[V3]](repeating: [V3](repeating: .zero, count: C), count: R)
        for i in 0..<(R - 1) {
            for j in 0..<cn {
                let k = (j + 1) % C, q = simd_cross(p[i + 1][k] - p[i][j], p[i + 1][j] - p[i][k])
                n[i][j] += q
                n[i][k] += q
                n[i + 1][j] += q
                n[i + 1][k] += q
            }
        }
        var id = [[UInt32]]()
        let keep = ao
        defer { ao = keep }
        for i in 0..<R {
            id.append(
                (0..<(cn + 1)).map { jj in
                    let j = jj % C, l = simd_length(n[i][j]), s = shade(i, j)
                    ao = s.1
                    return add(p[i][j], l > 1e-12 ? n[i][j] / l : V3(0, 1, 0), uv(i, jj), s.0)
                })
        }
        for i in 0..<(R - 1) {
            for j in 0..<cn {
                tri(id[i][j], id[i][j + 1], id[i + 1][j + 1], m)
                tri(id[i][j], id[i + 1][j + 1], id[i + 1][j], m)
            }
        }
    }
    /// a cast or forged bar along a path. w: half sizes across (along `side`) and through, for t 0...1; e: 2 round, 4 squarish
    func bar(_ path: [V3], _ m: M, _ col: V3, e: Float = 3, seg: Int = 10, side: V3? = nil, _ w: (Float) -> V2) {
        let N = path.count
        if N < 2 { return }
        var L: [Float] = [0]
        for i in 1..<N { L.append(L[i - 1] + simd_distance(path[i], path[i - 1])) }
        var S = side ?? V3(0, 0, 1), rows: [[V3]] = [], ls: [Float] = []
        func sp(_ x: Float) -> Float { (x < 0 ? -1 : 1) * pow(abs(x), 2 / e) }
        for i in 0..<N {
            let T = simd_normalize(path[min(i + 1, N - 1)] - path[max(i - 1, 0)])
            if abs(simd_dot(S, T)) > 0.97 { S = abs(T.x) < 0.8 ? V3(1, 0, 0) : V3(0, 1, 0) }
            S = simd_normalize(S - T * simd_dot(S, T))
            let U = simd_cross(T, S), h = w(L[i] / L[N - 1]), q = min(h.x, h.y)
            func ring(_ k: Float, _ o: Float) {
                rows.append(
                    (0..<seg).map { j in
                        let a = (Float(j) + 0.5) / Float(seg) * 2 * .pi
                        return path[i] + T * o + (S * (sp(cos(a)) * h.x) + U * (sp(sin(a)) * h.y)) * k
                    })
                ls.append(L[i] + o)
            }
            if i == 0 {
                ring(0.001, -q * 0.55)
                ring(0.72, -q * 0.40)
            }
            ring(1, 0)
            if i == N - 1 {
                ring(0.72, q * 0.40)
                ring(0.001, q * 0.55)
            }
        }
        weave(rows, m, wrap: true, uv: { i, j in V2(Float(j) / Float(seg) * 0.2, ls[i]) }) { _, _ in (col, 1) }
    }
    /// a turned column with carving: d(turn 0...1, height) pushes the surface in or out
    func turned(
        _ c: V3, _ prof: [V2], _ seg: Int, _ m: M, _ col: V3, step: Float = 9, dirt: Float = 0, _ d: ((Float, Float) -> Float)? = nil
    ) {
        var pr: [V2] = []
        for k in 0..<(prof.count - 1) {
            let n = max(1, Int(ceil(simd_distance(prof[k], prof[k + 1]) / step)))
            for i in 0..<n { pr.append(mix2(prof[k], prof[k + 1], Float(i) / Float(n))) }
        }
        pr.append(prof[prof.count - 1])
        var ds = [[Float]]()
        let p: [[V3]] = pr.map { q in
            let r = (0..<seg).map { j in d?(Float(j) / Float(seg), q.y) ?? 0 }
            ds.append(r)
            return (0..<seg).map { j in
                let a = Float(j) / Float(seg) * 2 * .pi
                return c + V3(cos(a) * (q.x + r[j]), q.y, -sin(a) * (q.x + r[j]))
            }
        }
        weave(p, m, wrap: true, uv: { i, j in V2(Float(j) / Float(seg) * max(1, (pr[i].x * 6.28).rounded()), pr[i].y) }) { i, j in
            let up = ds[max(i - 1, 0)][j], dn = ds[min(i + 1, ds.count - 1)][j], l = ds[i][(j + 1) % seg], r = ds[i][(j + seg - 1) % seg],
                hollow = clampf(((up + dn + l + r) / 4 - ds[i][j]) * 110, -1, 1), low = clampf(-ds[i][j] * 14, 0, 0.5)
            let grime = dirt * smooth(0.30, 0.0, p[i][j].y - c.y)
            return (mix3(col * (1 - hollow * 0.45), V3(0.075, 0.066, 0.052), grime * 0.55), clampf(1 - max(hollow, 0) * 0.5 - low, 0.3, 1))
        }
    }
    /// a planed board along z with eased edges, tilted by `roll`; edges and ends are worn
    func plank(_ c: V3, _ h: V3, roll: Float = 0, r: Float, _ m: M, _ col: V3, worn: V3, seed: Int, rings: Int, arc: Int = 3) {
        var g = RNG(UInt64(seed) &* 9973 &+ 5)
        var sec: [(V2, V2, Bool)] = []
        let q = V2(cos(roll), sin(roll)), u0 = g.f() * 7, v0 = g.f() * 5
        for (k, s) in [V2(1, 1), V2(-1, 1), V2(-1, -1), V2(1, -1)].enumerated() {
            for i in 0..<arc {
                let a = (Float(k) + (arc == 1 ? 0.5 : Float(i) / Float(arc - 1))) * .pi / 2, n = V2(cos(a), sin(a))
                sec.append((V2(s.x * (h.x - r), s.y * (h.y - r)) + n * r, n, true))
            }
        }
        let keep = ao
        defer { ao = keep }
        var zs: [(Float, Float)] = [(-h.z, 0.86), (-h.z + r * 0.7, 1)]
        for i in 1..<max(rings, 1) { zs.append((mix(-h.z, h.z, Float(i) / Float(rings)), 1)) }
        zs += [(h.z - r * 0.7, 1), (h.z, 0.86)]
        var id: [[UInt32]] = []
        let bow = g.r(-0.0022, 0.0022)
        for (n, z) in zs.enumerated() {
            let end: Float = n == 0 ? -0.75 : (n == zs.count - 1 ? 0.75 : 0), w = V2(0, bow * (1 - (z.0 / h.z) * (z.0 / h.z))), rub = g.f(),
                at: Float = abs(z.0) > h.z * 0.93 ? 0.45 : 0.12 + 0.42 * rub * rub
            var per: Float = u0
            id.append(
                (0...sec.count).map { jj in
                    let s = sec[jj % sec.count]
                    if jj > 0 { per += simd_distance(s.0, sec[jj - 1].0) }
                    let p = s.0 * z.1 + w, k = V3(p.x * q.x - p.y * q.y, p.x * q.y + p.y * q.x, z.0),
                        nn = simd_normalize(V3(s.1.x * q.x - s.1.y * q.y, s.1.x * q.y + s.1.y * q.x, end))
                    let mid = arc > 1 && (jj % sec.count) % arc == arc / 2
                    ao = s.1.y < -0.5 ? 0.55 : 1
                    return add(c + k, nn, V2(per, v0 + z.0), mid ? mix3(col, worn, at) : col)
                })
        }
        for i in 0..<(id.count - 1) {
            for j in 0..<sec.count {
                tri(id[i][j], id[i][j + 1], id[i + 1][j + 1], m)
                tri(id[i][j], id[i + 1][j + 1], id[i + 1][j], m)
            }
        }
        for (i, s) in [(0, Float(-1)), (id.count - 1, 1)] {
            let o = add(c + V3(0, 0, zs[i].0), V3(0, 0, s), V2(u0, v0), mix3(col, worn, 0.3))
            for j in 0..<sec.count {
                let a = v[Int(id[i][j])], b = v[Int(id[i][j + 1])],
                    x = add(V3(a.px, a.py, a.pz), V3(0, 0, s), V2(u0 + a.px, v0 + a.py), mix3(col, worn, 0.3)),
                    y = add(V3(b.px, b.py, b.pz), V3(0, 0, s), V2(u0 + b.px, v0 + b.py), mix3(col, worn, 0.3))
                if s > 0 { tri(o, x, y, m) } else { tri(o, y, x, m) }
            }
        }
    }
}

enum Craft {
    /// smooth curve through points
    static func curve(_ p: [V3], _ n: Int) -> [V3] {
        let k = p.count - 1
        return (0...n).map { i in
            let t = Float(i) / Float(n) * Float(k), a = min(Int(t), k - 1), f = t - Float(a), p0 = p[max(a - 1, 0)], p1 = p[a],
                p2 = p[a + 1], p3 = p[min(a + 2, k)]
            let c1: V3 = (p2 - p0) * f, c2: V3 = (p0 * 2 - p1 * 5 + p2 * 4 - p3) * (f * f),
                c3: V3 = (p1 * 3 - p0 - p2 * 3 + p3) * (f * f * f)
            return (p1 * 2 + c1 + c2 + c3) * 0.5
        }
    }
    /// spiral in a plane given by two axes, from radius r0 at angle a0 to r1 at a1
    static func spiral(_ c: V3, _ x: V3, _ y: V3, _ r0: Float, _ r1: Float, _ a0: Float, _ a1: Float, _ n: Int) -> [V3] {
        (0...n).map { i in
            let t = Float(i) / Float(n), a = mix(a0, a1, t), r = r0 * pow(r1 / r0, t)
            return c + (x * cos(a) + y * sin(a)) * r
        }
    }
    /// rounds the corners of a turned profile
    static func eased(_ p: [V2], _ r: Float, _ k: Int = 3) -> [V2] {
        var o = [p[0]]
        for i in 1..<(p.count - 1) {
            let a = p[i - 1], b = p[i], c = p[i + 1], u = b + (a - b) * min(0.45, r / max(dist(a, b), 1e-5)),
                v = b + (c - b) * min(0.45, r / max(dist(c, b), 1e-5))
            for q in 0...k {
                let t = Float(q) / Float(k)
                o.append(mix2(mix2(u, b, t), mix2(b, v, t), t))
            }
        }
        o.append(p[p.count - 1])
        return o
    }
    /// a ring of carved leaves growing up from y0
    static func leaves(_ turn: Float, _ y: Float, _ n: Float, _ y0: Float, _ h: Float, _ th: Float, _ phase: Float = 0) -> Float {
        let t = (y - y0) / h
        if t <= 0 || t >= 1 { return 0 }
        let x = turn * n + phase, f = x - floor(x) - 0.5, w = 0.49 * pow(max(1 - pow(t, 2.6), 0), 0.62) * (0.90 + 0.10 * cos(t * 34)),
            a = abs(f) / max(w, 1e-3)
        if a >= 1 { return 0 }
        let body = (1 - a * a * a).squareRoot(), rib = -0.34 * exp(-(f / 0.040) * (f / 0.040)) * (1 - t),
            vein = 0.16 * cos((t * 4.5 - a * 1.5) * 6.283) * smooth(0.05, 0.3, a) * (1 - a * 0.5),
            curl = 1 + 1.7 * smooth(0.60, 0.92, t) * (1 - smooth(0.965, 1, t))
        return th * body * (0.80 + rib + vein) * curl * smooth(0, 0.04, t)
    }
    static func flutes(_ turn: Float, _ n: Float, _ depth: Float) -> Float {
        let x = turn * n, f = (x - floor(x) - 0.5) / 0.43
        return abs(f) < 1 ? -depth * (1 - f * f).squareRoot() : 0
    }

    /// double bench: cast feet with scrolls, planed slats on a dished seat
    static func bench() -> Model { Kit.craft([9, 30, 110], shadow: 45) { bench($0, $1) } }
    private static func bench(_ m: Mesh, _ l: Int) {
        let iron = V3(0.026, 0.040, 0.034), green = V3(0.024, 0.076, 0.045), worn = V3(0.115, 0.125, 0.085), X = V3(1, 0, 0),
            Y = V3(0, 1, 0), Z = V3(0, 0, 1), fine = l == 0, mid = l == 1
        func seat(_ x: Float) -> Float { 0.424 + 0.30 * (x - 0.16) * (x - 0.16) }
        for z in l < 2 ? [Float(-0.92), 0, 0.92] : [-0.92, 0.92] {
            let o = V3(0, 0, z), sg = fine ? 10 : (mid ? 6 : 4), n = fine ? 18 : (mid ? 6 : 3)
            m.bar(
                curve([V3(0, 0.02, z), V3(0, 0.30, z), V3(0, 0.60, z), V3(0, 0.885, z)], fine ? 22 : 4), .iron, iron, e: 3.4,
                seg: fine ? 12 : sg, side: X
            ) { t in V2(0.020 + 0.022 * exp(-t * t * 160) + 0.016 * exp(-pow((t - 0.42) / 0.10, 2)) - 0.004 * t, 0.017) }
            for s in [Float(1), -1] {
                let sx = X * s
                func P(_ x: Float, _ y: Float) -> V3 { sx * x + Y * y + o }
                m.bar(
                    curve([P(0.0, 0.335), P(0.085, 0.300), P(0.185, 0.215), P(0.245, 0.105), P(0.300, 0.030), P(0.362, 0.020)], n), .iron,
                    iron, e: 3, seg: sg, side: Z
                ) { t in V2(0.019, 0.021 - 0.008 * sin(t * .pi)) }
                m.bar(
                    curve(
                        [
                            P(0.0, 0.412), P(0.10, seat(0.10) - 0.026), P(0.22, seat(0.22) - 0.026), P(0.34, seat(0.34) - 0.026),
                            P(0.408, seat(0.408) - 0.028)
                        ], n), .iron, iron, e: 3.4, seg: sg, side: Z
                ) { _ in V2(0.019, 0.013) }
                if l < 2 {
                    m.turned(
                        P(0.362, 0), eased([V2(0.044, 0), V2(0.044, 0.010), V2(0.020, 0.018), V2(0.0005, 0.020)], 0.004), fine ? 14 : 6,
                        .iron, iron)
                }
                if fine {  // scrolls: under the seat edge, between leg and seat, and at the post
                    m.bar(spiral(P(0.398, 0.388), sx, Y, 0.034, 0.007, 1.2, -6.6, 26), .iron, iron, e: 2.4, seg: 8, side: Z) { t in
                        V2(0.015 - 0.005 * t, 0.0065 - 0.0025 * t)
                    }
                    m.bar(
                        curve([P(0.330, 0.418), P(0.262, 0.385), P(0.222, 0.318)], 8)
                            + spiral(P(0.182, 0.334), sx, Y, 0.043, 0.008, -0.36, -7.4, 30), .iron, iron, e: 2.4, seg: 8, side: Z
                    ) { t in V2(0.014 - 0.005 * t, 0.007 - 0.003 * t) }
                    m.bar(spiral(P(0.050, 0.372), sx, Y, 0.030, 0.006, 0.4, 6.6, 22), .iron, iron, e: 2.4, seg: 8, side: Z) { t in
                        V2(0.013 - 0.004 * t, 0.006 - 0.0025 * t)
                    }
                    m.bar(spiral(P(0.052, 0.500), sx, Y, 0.034, 0.006, -1.7, -8.2, 24), .iron, iron, e: 2.4, seg: 8, side: Z) { t in
                        V2(0.012 - 0.004 * t, 0.006 - 0.0025 * t)
                    }
                    let d = Mesh()
                    d.turned(
                        .zero, eased([V2(0.046, 0), V2(0.046, 0.006), V2(0.036, 0.010), V2(0.034, 0.006), V2(0.0005, 0.008)], 0.002), 20,
                        .iron, iron)
                    d.pill(V3(0, 0.008, 0), V3(0.013, 0.006, 0.013), .iron, iron, n: 2, seg: 10)
                    for k in 0..<8 {
                        let a = Float(k) * .pi / 4
                        d.pill(V3(cos(a) * 0.0235, 0.007, sin(a) * 0.0235), V3(0.0075, 0.004, 0.0075), .iron, iron, n: 2, seg: 6)
                    }
                    var t = simd_float4x4(simd_quatf(angle: s * .pi / 2, axis: X))
                    t.columns.3 = V4(0, 0.225, z + s * 0.012, 1)
                    m.append(d, t)
                }
            }
            if fine { m.pill(V3(0, 0.905, z), V3(0.021, 0.021, 0.019), .iron, iron, n: 2.2, seg: 12) }
        }
        if l < 2 {
            for y in [Float(0.175)] {
                m.bar([V3(0, y, -0.92), V3(0, y, -0.03), V3(0, y, 0.03), V3(0, y, 0.92)], .iron, iron, e: 2, seg: fine ? 10 : 5, side: X) {
                    _ in V2(0.010, 0.010)
                }
            }
        }
        for s in [Float(1), -1] {
            for k in 0..<5 {
                let x: Float = 0.088 + Float(k) * 0.0735, a = atan(0.60 * (x - 0.16)) * s, y = seat(x) + 0.0145, sd = k + (s > 0 ? 0 : 5),
                    tone = green * [0.93, 1.04, 0.98, 1.08, 0.90, 1.02, 0.95, 1.06, 0.99, 0.92][sd]
                m.plank(
                    V3(x * s, y, 0), V3(0.0315, 0.0145, 1.15), roll: a, r: fine ? (k == 4 ? 0.010 : 0.0055) : 0.004, .slat, tone,
                    worn: worn, seed: sd, rings: fine ? 22 : 1, arc: fine ? 3 : 1)
                if fine {
                    for z in [Float(-0.92), 0, 0.92] {
                        let u = V3(-sin(a), cos(a), 0)
                        m.pill(V3(x * s, y, z) + u * 0.0145, V3(0.0085, 0.0045, 0.0085), .iron, V3(0.075, 0.062, 0.046), n: 2, seg: 8)
                    }
                }
            }
            for (k, y) in [Float(0.615), 0.765].enumerated() where s > 0 || l < 2 {
                m.plank(
                    V3(0.0325 * s, y, 0), V3(0.0125, 0.056, 1.15), roll: 0, r: fine ? 0.006 : 0.004, .slat, green * (k == 0 ? 0.97 : 1.04),
                    worn: worn, seed: 20 + k + (s > 0 ? 0 : 2), rings: fine ? 22 : 1, arc: fine ? 3 : 1)
                if fine {
                    for z in [Float(-0.92), 0, 0.92] {
                        for dy in [Float(-0.028), 0.028] {
                            m.pill(V3(0.045 * s, y + dy, z), V3(0.0045, 0.0085, 0.0085), .iron, V3(0.075, 0.062, 0.046), n: 2, seg: 8)
                        }
                    }
                }
            }
        }
    }

    /// Paris candelabra: carved base, fluted shaft, ladder bar, four-sided lantern
    static func lamp(_ big: Bool) -> Model { Kit.craft([8, 32, 260], shadow: 110) { lamp($0, $1, big) } }
    private static func lamp(_ m: Mesh, _ l: Int, _ big: Bool) {
        let c = V3(0.030, 0.047, 0.040), H: Float = big ? 5.4 : 4.4, f = l == 0, Y = V3(0, 1, 0), sg = f ? 96 : 14
        if l == 2 {
            m.lathe(.zero, [V2(0.24, 0), V2(0.18, 0.6), V2(0.10, 1.05), V2(0.072, 1.5), V2(0.05, H - 0.2), V2(0.14, H)], 6, .iron, c)
            m.beam(V3(-0.37, H - 0.76, 0), V3(0.37, H - 0.76, 0), 0.028, .iron, c)
        } else {
            var base: [V2] = []
            base.append(V2(0.275, 0))
            base.append(V2(0.275, 0.085))
            base.append(V2(0.250, 0.105))
            base.append(V2(0.250, 0.135))
            base.append(V2(0.262, 0.158))
            base.append(V2(0.250, 0.182))
            base.append(V2(0.212, 0.205))
            base.append(V2(0.196, 0.240))
            base.append(V2(0.184, 0.590))
            base.append(V2(0.200, 0.612))
            base.append(V2(0.226, 0.630))
            base.append(V2(0.232, 0.655))
            base.append(V2(0.216, 0.680))
            base.append(V2(0.172, 0.700))
            base.append(V2(0.150, 0.740))
            base.append(V2(0.120, 0.930))
            base.append(V2(0.104, 1.020))
            base.append(V2(0.122, 1.036))
            base.append(V2(0.128, 1.058))
            base.append(V2(0.114, 1.080))
            base.append(V2(0.090, 1.100))
            base.append(V2(0.084, 1.160))
            m.turned(
                .zero, f ? eased(base, 0.012) : base, sg, .iron, c, step: f ? 0.011 : 9, dirt: 1,
                f
                    ? { a, y in
                        var d: Float = 0
                        if y > 0.24 && y < 0.60 {
                            let x = a * 8, u = abs(x - floor(x) - 0.5) / 0.40, v = abs(y - 0.425) / 0.135, e = max(u, v),
                                rim = smooth(1.0, 0.90, e)
                            d -= 0.013 * rim
                            let k = V2((x - floor(x) - 0.5) * 0.145, y - 0.425), r = len(k), th = atan2(k.y, k.x)
                            d +=
                                0.013 * smooth(0.045, 0.030, r) * (0.55 + 0.45 * abs(cos(th * 3))) * smooth(0.004, 0.012, r) + 0.012
                                * smooth(0.012, 0.005, r)
                        }
                        d += leaves(a, y, 16, 0.205, 0.075, 0.007)
                        d += max(leaves(a, y, 8, 0.700, 0.185, 0.017), leaves(a, y, 8, 0.700, 0.295, 0.011, 0.5))
                        if y > 0.635 && y < 0.675 {
                            let x = a * 32
                            d += 0.007 * abs(sin(x * .pi))
                        }
                        return d
                    } : nil)
            let s0: Float = 1.16, s1 = H - 2.15, rs: Float = 0.080, re: Float = 0.064
            var shaft: [V2] = [V2(rs, s0)]
            if f {
                shaft.append(V2(rs, s0 + 0.03))
                for q in 0...6 {
                    let t = Float(q) / 6
                    shaft.append(V2(mix(rs, re, t), mix(s0 + 0.07, s1 - 0.07, t)))
                }
                shaft.append(V2(re, s1 - 0.03))
            }
            shaft.append(V2(re, s1))
            func fluted(_ a: Float, _ y: Float) -> Float {
                let lo = smooth(s0 + 0.02, s0 + 0.07, y), hi = smooth(s1 - 0.02, s1 - 0.07, y)
                return flutes(a, 12, 0.0085) * lo * hi
            }
            m.turned(.zero, shaft, f ? 96 : 10, .iron, c, f ? fluted : nil)
            var col: [V2] = []
            col.append(V2(re, s1))
            col.append(V2(0.082, s1 + 0.012))
            col.append(V2(0.090, s1 + 0.034))
            col.append(V2(0.080, s1 + 0.056))
            col.append(V2(0.066, s1 + 0.070))
            col.append(V2(0.060, s1 + 0.24))
            col.append(V2(0.054, s1 + 0.30))
            let yl: Float = s1 + 0.066, yb: Float = s1 + 0.034
            func collar(_ a: Float, _ y: Float) -> Float {
                let p = leaves(a, y, 8, yl, 0.17, 0.009)
                let bead: Float = abs(y - yb) < 0.014 ? 0.006 * abs(sin(a * 20 * .pi)) : 0
                return p + bead
            }
            m.turned(.zero, f ? eased(col, 0.008) : col, f ? 64 : 10, .iron, c, step: f ? 0.012 : 9, f ? collar : nil)
            m.turned(.zero, [V2(0.054, s1 + 0.30), V2(0.047, H - 0.92)], f ? 24 : 8, .iron, c)
            var top: [V2] = []
            top.append(V2(0.047, H - 0.92))
            top.append(V2(0.064, H - 0.90))
            top.append(V2(0.070, H - 0.88))
            top.append(V2(0.058, H - 0.855))
            top.append(V2(0.062, H - 0.70))
            top.append(V2(0.088, H - 0.665))
            top.append(V2(0.092, H - 0.645))
            top.append(V2(0.066, H - 0.620))
            top.append(V2(0.044, H - 0.58))
            top.append(V2(0.040, H - 0.30))
            top.append(V2(0.056, H - 0.27))
            top.append(V2(0.058, H - 0.25))
            top.append(V2(0.044, H - 0.23))
            top.append(V2(0.050, H - 0.16))
            top.append(V2(0.092, H - 0.07))
            top.append(V2(0.128, H - 0.025))
            top.append(V2(0.128, H))
            let y1: Float = H - 0.85, y2: Float = H - 0.23
            func neck(_ a: Float, _ y: Float) -> Float {
                let p = leaves(a, y, 8, y1, 0.19, 0.012), q = leaves(a, y, 8, y2, 0.17, 0.009)
                return p + q
            }
            m.turned(.zero, f ? eased(top, 0.008) : top, f ? 48 : 8, .iron, c, step: f ? 0.014 : 9, f ? neck : nil)
            for s in [Float(1), -1] {
                let X = V3(s, 0, 0), y = H - 0.76
                m.bar([V3(0, y, 0), X * 0.15 + Y * y, X * 0.33 + Y * y], .iron, c, e: 2, seg: f ? 12 : 5, side: Y) { t in V2(0.014, 0.014) }
                m.pill(X * 0.352 + Y * y, V3(0.026, 0.026, 0.026), .iron, c, n: 2, seg: f ? 14 : 6)
                if f {
                    for x in [Float(0.315), 0.10] { m.pill(X * x + Y * y, V3(0.007, 0.021, 0.021), .iron, c, n: 2.6, seg: 12) }
                    let k0 = V3(s * 0.050, y - 0.125, 0), k1 = V3(s * 0.12, y - 0.105, 0), k2 = V3(s * 0.185, y - 0.045, 0),
                        kc = V3(s * 0.202, y - 0.082, 0)
                    var sc: [V3] = curve([k0, k1, k2], 8)
                    sc += spiral(kc, X, Y, 0.036, 0.007, 1.75, -5.4, 26)
                    m.bar(sc, .iron, c, e: 2.4, seg: 8, side: V3(0, 0, 1)) { t in V2(0.0095 - 0.003 * t, 0.0075 - 0.003 * t) }
                }
            }
        }
        // the lantern
        let b: Float = 0.150, t: Float = 0.248, h: Float = 0.52, sq: Float = 1.4142, g = f ? 8 : 4
        func corner(_ k: Int, _ r: Float, _ y: Float) -> V3 {
            let a = (Float(k) + 0.5) * .pi / 2
            return V3(cos(a) * r * sq, y, sin(a) * r * sq)
        }
        m.pill(V3(0, H + 0.205, 0), V3(0.066, 0.085, 0.066), .lamp, V3(1, 0.80, 0.54), n: 2.2, seg: f ? 18 : 6)
        if f {
            m.turned(
                V3(0, H, 0),
                eased(
                    [
                        V2(0.10, 0.0), V2(0.10, 0.012), V2(0.035, 0.022), V2(0.022, 0.06), V2(0.034, 0.085), V2(0.050, 0.115),
                        V2(0.046, 0.130)
                    ], 0.006), 20, .gold, V3(0.42, 0.29, 0.11))
            m.turned(
                V3(0, H + 0.285, 0), [V2(0.030, 0), V2(0.036, 0.02), V2(0.036, 0.13), V2(0.024, 0.15), V2(0.024, 0.22)], 14, .gold,
                V3(0.42, 0.29, 0.11))
        }
        for k in 0..<4 {
            let a0 = corner(k, b, H), a1 = corner(k + 1, b, H), t0 = corner(k, t, H + h), t1 = corner(k + 1, t, H + h),
                out = simd_normalize(V3(a0.x + a1.x, 0, a0.z + a1.z))
            m.bar([a0 - Y * 0.01, t0 + Y * 0.01], .iron, c, e: 3.4, seg: g, side: simd_normalize(V3(-a0.z, 0, a0.x))) { _ in
                V2(0.0135, 0.0135)
            }
            m.bar([a0, a1], .iron, c, e: 3.4, seg: g, side: Y) { _ in V2(0.016, 0.013) }
            m.bar([t0, t1], .iron, c, e: 3.4, seg: g, side: Y) { _ in V2(0.022, 0.016) }
            if l < 2 {
                let nn = simd_normalize(simd_cross(t0 - a0, a1 - a0))
                m.quad(a0, a1, t1, t0, .glass, V3(1, 1, 1), n: simd_dot(nn, out) > 0 ? nn : -nn)
            }
            if f {  // glazing beads, a cast crown on each side, brackets under the corners
                let oo: V3 = out * 0.004, up: V3 = Y * 0.024
                let i0: V3 = mix3(a0, a1, 0.085) + oo + up, i1: V3 = mix3(a1, a0, 0.085) + oo + up, j0: V3 = mix3(t0, t1, 0.055) + oo - up,
                    j1: V3 = mix3(t1, t0, 0.055) + oo - up
                let beads: [(V3, V3)] = [(i0, j0), (i1, j1), (i0, i1), (j0, j1)]
                for (x, y) in beads { m.bar([x, y], .iron, c, e: 2, seg: 6, side: out) { _ in V2(0.004, 0.005) } }
                let mid: V3 = (t0 + t1) * 0.5, lift: V3 = Y * 0.055 + out * 0.022
                let mt: V3 = mid + lift, sx: V3 = simd_normalize(t1 - t0)
                for s in [Float(1), -1] {
                    let mc: V3 = mt + sx * (s * 0.052) - Y * 0.006
                    m.bar(spiral(mc, sx * s, Y, 0.032, 0.006, 3.3, -3.6, 22), .iron, c, e: 2.4, seg: 7, side: out) { q in
                        V2(0.008 - 0.002 * q, 0.0055 - 0.002 * q)
                    }
                }
                m.pill(mt + Y * 0.045, V3(0.018, 0.034, 0.018), .iron, c, n: 1.7, seg: 10)
                let br: [V3] = [
                    corner(k, 0.030, H - 0.20), corner(k, 0.078, H - 0.175), corner(k, 0.122, H - 0.09), corner(k, 0.140, H - 0.005)
                ]
                m.bar(curve(br, 12), .iron, c, e: 2.4, seg: 8, side: simd_normalize(V3(-a0.z, 0, a0.x))) { q in V2(0.008, 0.007) }
                let tc = V3(t0.x * 1.05, t0.y + 0.030, t0.z * 1.05)
                m.pill(tc + Y * 0.032, V3(0.015, 0.030, 0.015), .iron, c, n: 1.8, seg: 10)
                m.pill(tc, V3(0.018, 0.008, 0.018), .iron, c, n: 2.4, seg: 10)
            }
        }
        let roof: [V2] = [
            V2(0.262, 0.0), V2(0.286, 0.014), V2(0.286, 0.034), V2(0.262, 0.046), V2(0.205, 0.085), V2(0.150, 0.145), V2(0.116, 0.205),
            V2(0.104, 0.235)
        ]
        m.lathe(
            V3(0, H + h, 0), l == 2 ? [V2(0.286, 0), V2(0.286, 0.04), V2(0.15, 0.145), V2(0.10, 0.235)] : (f ? eased(roof, 0.012) : roof),
            4, .iron, c)
        m.quad(
            corner(0, 0.26, H + h + 0.002), corner(1, 0.26, H + h + 0.002), corner(2, 0.26, H + h + 0.002), corner(3, 0.26, H + h + 0.002),
            .iron, V3(0.30, 0.29, 0.26), n: V3(0, -1, 0))
        if f {
            for k in 0..<4 {
                m.bar(roof.dropFirst(3).map { corner(k, $0.x, H + h + $0.y) }, .iron, c, e: 2, seg: 7, side: Y) { _ in V2(0.007, 0.007) }
            }
        }
        var chim: [V2] = []
        chim.append(V2(0.106, 0.225))
        chim.append(V2(0.112, 0.245))
        chim.append(V2(0.096, 0.258))
        chim.append(V2(0.082, 0.268))
        chim.append(V2(0.082, 0.330))
        chim.append(V2(0.108, 0.342))
        chim.append(V2(0.112, 0.356))
        chim.append(V2(0.080, 0.392))
        chim.append(V2(0.036, 0.420))
        chim.append(V2(0.022, 0.440))
        chim.append(V2(0.030, 0.458))
        chim.append(V2(0.022, 0.476))
        chim.append(V2(0.010, 0.500))
        chim.append(V2(0.0055, 0.590))
        chim.append(V2(0.0005, 0.610))
        m.turned(
            V3(0, H + h, 0), f ? eased(chim, 0.006) : chim, f ? 48 : 6, .iron, c, step: f ? 0.02 : 9,
            f ? { a, y in y > 0.27 && y < 0.328 ? flutes(a, 12, 0.012) : 0 } : nil)
    }
}
extension Kit {
    static func craft(_ d: [Float], shadow: Float, _ f: (Mesh, Int) -> Void) -> Model {
        let g = d.indices.map { k -> Geo in
            let m = Mesh()
            f(m, k)
            return m.geo()!
        }
        return Model(lods: g, dist: d, shadow: shadow, trace: g.last!)
    }
}

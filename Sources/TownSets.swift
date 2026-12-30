import simd
import Foundation

/// The large pieces that give the squares of the real district their middle: a fountain with four preachers, a fountain as high as the house behind it, a king on horseback.
/// Each piece is built by eye and placed from its own square, forecourt or terrace.
struct TownSet {
    enum Kind: Int { case square, wall, rider }
    let kind: Kind, p: V2, h: Float, y: Float, foot: [V2]
    static let id = 899_000_000
    /// its ground, taken out of the pavement
    var area: PlanArea { PlanArea(id: TownSet.id + kind.rawValue, kind: .house, rings: [foot.map(TownRim.M)]) }
    static func ring(_ p: V2, _ h: Float, _ l: [V2]) -> [V2] {
        let f = headingVec(h), r = perp(f)
        return TownRim.way(l.map { p + r * $0.x + f * $0.y })
    }

    static func find(_ tiles: [PlanTile], _ what: (V2) -> Ground?, _ high: (V2) -> Float?) -> [TownSet] {
        var o: [TownSet] = []
        // Keep the fountain on Place Saint-Sulpice as the town grows.
        var center: V2?
        let place = MM(1_073_000, 588_000)
        search: for t in tiles {
            for a in t.areas where a.kind == .square && a.level == 0 {
                let r = a.rings[0].map { V2(Float(Double($0.x) / 1000), Float(Double($0.y) / 1000)) }, b = r[0]
                guard Monument.inside(place, a.rings[0]), !a.rings.dropFirst().contains(where: { Monument.inside(place, $0) }) else {
                    continue
                }
                var s: Float = 0, c = V2(0, 0)
                for i in r.indices {
                    let p = r[i] - b, q = r[(i + 1) % r.count] - b, k = cross2(p, q)
                    s += k
                    c += (p + q) * k
                }
                guard abs(s) > 1 else { continue }
                center = b + c / (3 * s)
                break search
            }
        }
        if let center, let y = high(center) {
            let h: Float = .pi / 2,
                l: [V2] = (0..<8).map {
                    let a = (Float($0) + 0.5) * .pi / 4
                    return V2(cos(a), sin(a)) * 9.1
                }
            o.append(TownSet(kind: .square, p: center, h: h, y: y, foot: ring(center, h, l)))
        }
        // the wall behind a small forecourt at the end of a block, not far from here
        let q = V2(1841, 340)
        var w: (Float, V2, V2) = (0, .zero, .zero)
        for t in tiles {
            for h in t.houses {
                for r in h.rings {
                    let v = r.map { V2(Float(Double($0.x) / 1000), Float(Double($0.y) / 1000)) }, s: Float = polyArea(v) < 0 ? -1 : 1
                    for i in v.indices {
                        let a = v[i], b = v[(i + 1) % v.count], L = dist(a, b), m = (a + b) / 2
                        if L < w.0 || L < 7 || dist(m, q) > 13 { continue }
                        let n = perp(norm(b - a))
                        for d in [n * s, -n * s]
                        where [Float(1), 4, 7].allSatisfy({ what(m + d * $0).map { $0 != .house && $0 != .road } ?? false }) {
                            w = (L, m, d)
                            break
                        }
                    }
                }
            }
        }
        if w.0 > 0, let y = high(w.1 + w.2 * 2) {
            let h = headingOf(w.2), p = w.1 + w.2 * 0.05,
                l: [V2] = [V2(-7.2, 0), V2(7.2, 0), V2(7.2, 3.2), V2(5.4, 6.0), V2(-5.4, 6.0), V2(-7.2, 3.2)]
            o.append(TownSet(kind: .wall, p: p, h: h, y: y, foot: ring(p, h, l)))
        }
        // the terrace half way over the bridge
        let k = V2(1652, -101)
        if what(k) == .walk, let y = high(k) {
            let h = headingOf(norm(V2(1, 0.55)))
            o.append(
                TownSet(kind: .rider, p: k, h: h, y: y, foot: ring(k, h, [V2(-1.9, -2.9), V2(1.9, -2.9), V2(1.9, 2.9), V2(-1.9, 2.9)])))
        }
        return o
    }

    // MARK: the pieces, facing +z on y = 0
    static let stone = V3(0.78, 0.74, 0.65), bronze = V3(0.095, 0.135, 0.105), red = V3(0.25, 0.10, 0.078)
    static func model(_ k: Kind) -> Model {
        let g = (0..<3).map { l -> Geo in
            let m = Mesh()
            switch k {
            case .square: square(m, l)
            case .wall: wall(m, l)
            case .rider: rider(m, l)
            }
            return m.geo()!
        }
        return Model(lods: g, dist: [32, 110, 700], shadow: 150, trace: g[2])
    }

    /// a shape carved from a distance field, set down at a place, turned and made larger
    private static func carve(
        _ m: Mesh, _ f: (V3) -> Float, _ lo: V3, _ hi: V3, _ cell: Float, at o: V3, yaw: Float = 0, by s: Float = 1, _ mat: M, _ c: V3,
        tone: ((V3, V3) -> V3)? = nil
    ) {
        let r = Field.mesh(f, lo, hi, cell), q = simd_quatf(angle: yaw, axis: V3(0, 1, 0)), base = UInt32(m.v.count)
        for i in r.p.indices {
            m.ao = r.ao[i]
            let n = q.act(r.n[i])
            _ = m.add(o + q.act(r.p[i]) * s, n, V2(r.p[i].x + r.p[i].z, r.p[i].y) * s, tone.map { $0(n, r.p[i]) } ?? c)
        }
        m.ao = 1
        var k = 0
        while k < r.i.count {
            m.tri(base + r.i[k], base + r.i[k + 1], base + r.i[k + 2], mat)
            k += 3
        }
    }
    /// an eight-sided basin: outer wall, rim, water
    private static func basin(_ m: Mesh, _ r: Float, _ y0: Float, _ y1: Float, _ n: Int = 8) {
        func P(_ i: Int, _ r: Float, _ y: Float) -> V3 {
            let a = (Float(i) + 0.5) * 2 * .pi / Float(n)
            return V3(cos(a) * r, y, sin(a) * r)
        }
        let lines: [(Float, Float)] = [
            (r + 0.12, y0), (r + 0.12, y0 + 0.14), (r, y0 + 0.18), (r, y1 - 0.20), (r + 0.10, y1 - 0.14), (r + 0.10, y1), (r - 0.34, y1),
            (r - 0.36, y1 - 0.4)
        ]
        for i in 0..<n {
            let mid = simd_normalize((P(i, 1, 0) + P(i + 1, 1, 0)) / 2)
            for k in 1..<lines.count {
                let a = lines[k - 1], b = lines[k], s = V2(b.1 - a.1, a.0 - b.0), l = simd_length(s)
                if l < 1e-4 { continue }
                m.quad(
                    P(i + 1, a.0, a.1), P(i, a.0, a.1), P(i, b.0, b.1), P(i + 1, b.0, b.1), .dressed, stone,
                    n: simd_normalize(mid * (s.x / l) + V3(0, s.y / l, 0)))
            }
        }
        m.lathe(
            V3(0, y1 - 0.13, 0), [V2(r - 0.33, 0), V2(0, 0.001)], n, .water, V3(1, 1, 1), from: .pi / Float(n), to: .pi / Float(n) + 2 * .pi
        )
    }

    private static func lion(_ p: V3) -> Float {
        typealias F = Field
        let a = V3(abs(p.x), p.y, p.z)
        // body, chest, haunches
        var d = F.ell(p, V3(0, 0.46, -0.30), V3(0.30, 0.31, 0.74))
        d = F.un(d, F.ell(p, V3(0, 0.62, 0.42), V3(0.31, 0.44, 0.40)), 0.16)
        d = F.un(d, F.ell(a, V3(0.24, 0.32, -0.72), V3(0.17, 0.30, 0.36)), 0.08)
        d = F.un(d, F.cone(a, V3(0.22, 0.50, 0.55), V3(0.24, 0.13, 0.72), 0.13, 0.11), 0.08)
        d = F.un(d, F.cone(a, V3(0.24, 0.12, 0.66), V3(0.25, 0.11, 1.28), 0.11, 0.13), 0.05)
        d = F.un(d, F.cone(a, V3(0.34, 0.10, -0.55), V3(0.36, 0.09, -0.12), 0.10, 0.10), 0.05)
        let h = V3(0, 1.16, 0.70)
        var mane = F.ell(p, h - V3(0, 0.10, 0.14), V3(0.38, 0.46, 0.36))
        mane += sin(atan2(p.x, p.y - 1.1) * 13 + p.z * 9) * 0.018
        d = F.un(d, mane, 0.14)
        d = F.un(d, F.ell(p, h + V3(0, 0.02, 0.13), V3(0.20, 0.23, 0.24)), 0.05)
        d = F.un(d, F.ell(p, h + V3(0, -0.06, 0.34), V3(0.125, 0.115, 0.16)), 0.05)
        d = F.un(d, F.ell(a, h + V3(0.19, 0.25, 0.0), V3(0.07, 0.08, 0.05)), 0.03)
        d = F.cut(d, -F.ell(a, h + V3(0.085, 0.07, 0.345), V3(0.035, 0.028, 0.05)), 0.02)
        return F.un(d, F.cone(p, V3(0.16, 0.20, -1.0), V3(0.52, 0.12, -0.72), 0.055, 0.06), 0.04)
    }

    /// a robed man, arms close to the body; 2 m high
    private static func robed(_ p: V3) -> Float {
        typealias F = Field
        let a = V3(abs(p.x), p.y, p.z), an = atan2(p.x, p.z), y = clampf(p.y / 1.5, 0, 1),
            rr = mix(0.36, 0.21, pow(y, 0.6)) + sin(an * 10 + y * 2) * 0.020 * (1 - y)
        var d = max((simd_length(V2(p.x, p.z * 1.25)) - rr) * 0.8, p.y - 1.52)
        d = max(d, -p.y)
        d = F.un(d, F.ell(p, V3(0, 1.45, 0), V3(0.26, 0.20, 0.17)), 0.08)
        d = F.un(d, F.cone(a, V3(0.25, 1.50, 0), V3(0.31, 1.15, 0.06), 0.085, 0.085), 0.05)
        d = F.un(d, F.cone(a, V3(0.31, 1.15, 0.06), V3(0.10, 1.12, 0.27), 0.085, 0.055), 0.04)
        d = F.un(d, F.box(p, V3(0.02, 1.14, 0.31), V3(0.11, 0.14, 0.035), 0.02), 0.02)
        d = F.un(d, F.cone(p, V3(0, 1.60, 0), V3(0, 1.72, 0.01), 0.075, 0.07), 0.04)
        return F.un(d, F.ell(p, V3(0, 1.86, 0.02), V3(0.105, 0.145, 0.125)), 0.03)
    }

    private static func square(_ m: Mesh, _ l: Int) {
        let s = stone, f = l == 0
        for (r, y) in [(Float(9.1), Float(0.14)), (8.7, 0.28)] {
            m.lathe(V3(0, y - 0.45, 0), [V2(r, 0), V2(r, 0.45), V2(0, 0.451)], 8, .slabs, s * 0.95, from: .pi / 8, to: .pi / 8 + 2 * .pi)
        }
        basin(m, 8.0, 0.28, 1.05)
        basin(m, 5.3, 0.6, 2.35)
        basin(m, 3.4, 1.9, 3.75)
        // the tower: a base, four sides with a niche between pilasters, an attic, gables, a square dome
        m.box(V3(0, 4.05, 0), V3(4.0, 0.9, 4.0), .dressed, s)
        m.box(V3(0, 4.58, 0), V3(4.3, 0.18, 4.3), .plain, s)
        m.box(V3(0, 7.0, 0), V3(2.5, 4.7, 2.5), .dressed, s * 0.9)
        for i in 0..<4 {
            let a = Float(i) * .pi / 2, q = simd_quatf(angle: a, axis: V3(0, 1, 0))
            func Q(_ x: Float, _ y: Float, _ z: Float) -> V3 { q.act(V3(x, y, z)) }
            for x in [Float(-1.58), 1.58] {
                m.box(Q(x, 6.9, 1.58), V3(0.62, 4.5, 0.62), .dressed, s, yaw: a)
                if l < 2 {
                    m.box(Q(x, 4.85, 1.60), V3(0.74, 0.35, 0.74), .plain, s, yaw: a)
                    m.box(Q(x, 8.95, 1.60), V3(0.76, 0.30, 0.76), .plain, s, yaw: a)
                }
            }
            m.arch(Q(-1.27, 7.7, 1.26), Q(1.27, 7.7, 1.26), rise: 1.0, top: 1.45, dir: Q(0, 0, 0.5), .plain, s, seg: [14, 8, 4][l])
            m.box(Q(0, 4.95, 1.42), V3(1.5, 0.55, 0.9), .plain, s, yaw: a)
            carve(
                m, robed, V3(-0.5, -0.05, -0.4), V3(0.5, 2.1, 0.5), [0.045, 0.08, 0.16][l], at: Q(0, 5.22, 1.42), yaw: a, by: 1.32, .plain,
                s * 1.04)
            // gable
            let y0: Float = 9.75, w: Float = 2.05, z: Float = 2.08
            m.tri(
                m.add(Q(-w, y0, z), Q(0, 0, 1), V2(0, 0), s), m.add(Q(w, y0, z), Q(0, 0, 1), V2(w * 2, 0), s),
                m.add(Q(0, y0 + 0.95, z), Q(0, 0, 1), V2(w, 0.95), s), .plain)
            for x in [Float(-1), 1] { m.beam(Q(x * w, y0 + 0.02, z - 0.1), Q(0, y0 + 0.98, z - 0.1), 0.24, .plain, s) }
            carve(
                m, lion, V3(-0.7, -0.05, -1.35), V3(0.7, 1.75, 1.5), [0.06, 0.10, 0.2][l],
                at: simd_quatf(angle: a + .pi / 4, axis: V3(0, 1, 0)).act(V3(0, 2.36, 4.35)), yaw: a + .pi / 4, by: 1.05, .plain, s)
        }
        for (y, h, w) in [(Float(9.25), Float(0.30), Float(3.9)), (9.55, 0.22, 4.25), (9.95, 0.6, 3.6)] {
            m.box(V3(0, y, 0), V3(w, h, w), .plain, s)
        }
        m.lathe(
            V3(0, 10.2, 0),
            f
                ? [
                    V2(1.75, 0), V2(1.75, 0.35), V2(1.68, 0.7), V2(1.48, 1.15), V2(1.10, 1.62), V2(0.58, 1.95), V2(0.35, 2.05),
                    V2(0.35, 2.3), V2(0.42, 2.36), V2(0.16, 2.62), V2(0, 2.9)
                ] : [V2(1.75, 0), V2(1.68, 0.7), V2(1.10, 1.62), V2(0.35, 2.05), V2(0, 2.9)], 4, .plain, s * 0.93)
        m.beam(V3(0, 12.9, 0), V3(0, 13.9, 0), 0.09, .iron, dark)
        m.beam(V3(-0.3, 13.5, 0), V3(0.3, 13.5, 0), 0.09, .iron, dark)
    }
    private static let dark = V3(0.05, 0.055, 0.05)

    /// old bronze: green where rain runs over it, nearly black underneath and in its folds
    private static func patina(_ n: V3, _ p: V3) -> V3 {
        let up: Float = simd_dot(n, V3(0.334, 0.811, 0.477)), a: Float = sin(p.x * 9 + p.y * 4), b: Float = sin(p.y * 11 - p.z * 5),
            u: Float = clampf(0.5 + 0.5 * up + a * b * 0.10, 0, 1)
        return mix3(V3(0.052, 0.050, 0.040), V3(0.235, 0.325, 0.262), smooth(0.30, 0.95, u))
    }
    /// a polished shaft of rose marble with pale and dark veins, darker towards the wall it stands before
    private static func shaft(_ m: Mesh, _ c: V3, _ y0: Float, _ y1: Float, _ r0: Float, _ r1: Float, _ n: Int, _ k: Int, _ seed: Float) {
        var id: [[UInt32]] = []
        func marble(_ u: Float, _ w: Float) -> V3 {
            let bend: Float = sin(w * 2.1 + seed) * 1.5 + sin(u * 3.1) * 0.9, v: Float = abs(sin(u * 1.7 + w * 1.5 + bend)),
                curl: Float = sin(w * 4.7) * 1.2, g: Float = abs(sin(u * 4.3 - w * 3.4 + curl)), cloud: Float = sin(w * 1.3 + u * 2)
            var q = mix3(V3(0.205, 0.108, 0.082), V3(0.128, 0.060, 0.047), smooth(-0.6, 0.8, cloud))
            q = mix3(q, V3(0.42, 0.34, 0.28), smooth(0.13, 0, v) * 0.70)
            return mix3(q, V3(0.066, 0.031, 0.027), smooth(0.16, 0, g) * 0.6)
        }
        for j in 0...k {
            let t = Float(j) / Float(k), y = mix(y0, y1, t), r: Float = mix(r0, r1, t) + sin(t * .pi) * 0.014
            var row: [UInt32] = []
            for i in 0...n {
                let a: Float = Float(i) / Float(n) * 2 * .pi, nx = cos(a), nz = sin(a), q = marble(nx * 1.3 + nz * 0.9 + seed, y * 0.9),
                    s: Float = mix(0.50, 1.16, smooth(-0.55, 0.95, nz * 0.75 + nx * 0.55))
                m.ao = mix(0.30, 1, smooth(-0.75, 0.55, nz))
                row.append(m.add(c + V3(nx * r, y, nz * r), V3(nx, 0, nz), V2(a * r0, y), q * s))
            }
            id.append(row)
        }
        m.ao = 1
        for j in 0..<k {
            for i in 0..<n {
                m.tri(id[j][i], id[j + 1][i], id[j + 1][i + 1], .trim)
                m.tri(id[j][i], id[j + 1][i + 1], id[j][i + 1], .trim)
            }
        }
    }
    /// a bowl like half a shell before the wall: lip, belly and a dark wet foot, its water, and the threads of water that fall from its lip to the height `to`
    private static func shell(_ m: Mesh, _ l: Int, _ r: Float, _ y: Float, _ zz: Float, to: Float, drum: Float, seed: UInt64) {
        let n = [36, 16, 8][l], s = stone
        func P(_ t: Float, _ q: Float, _ h: Float) -> V3 { V3(cos(t) * q, h, zz + sin(t) * q * 0.74) }
        func out(_ t: Float) -> V3 { simd_normalize(V3(cos(t), 0, sin(t) * 1.35)) }
        let wet = V3(0.34, 0.33, 0.27),
            pr: [(Float, Float, V3)] = [
                (drum - 0.05, to - 0.45, wet * 0.62), (drum, y - 0.62, wet * 0.75), (r - 0.55, y - 0.50, wet),
                (r - 0.14, y - 0.26, wet * 1.15), (r - 0.02, y - 0.13, s * 0.62), (r, y - 0.11, s * 0.80), (r, y - 0.02, s * 0.88),
                (r - 0.03, y, s), (r - 0.26, y, s), (r - 0.28, y - 0.10, wet)
            ]
        for i in 0..<n {
            let a = Float(i) / Float(n) * .pi, b = Float(i + 1) / Float(n) * .pi, oa = out(a), ob = out(b)
            for k in 1..<pr.count {
                let p = pr[k - 1], q = pr[k], d = simd_normalize(V2(q.1 - p.1, p.0 - q.0))
                if abs(p.1 - q.1) + abs(p.0 - q.0) < 1e-4 { continue }
                func N(_ o: V3) -> V3 { simd_normalize(o * d.x + V3(0, d.y, 0)) }
                let i0 = m.add(P(b, p.0, p.1), N(ob), V2(b * r, p.1), p.2), i1 = m.add(P(a, p.0, p.1), N(oa), V2(a * r, p.1), p.2),
                    i2 = m.add(P(a, q.0, q.1), N(oa), V2(a * r, q.1 + 0.3), q.2),
                    i3 = m.add(P(b, q.0, q.1), N(ob), V2(b * r, q.1 + 0.3), q.2)
                m.tri(i0, i1, i2, .plain)
                m.tri(i0, i2, i3, .plain)
            }
            m.quad(
                P(b, r - 0.27, y - 0.055), P(a, r - 0.27, y - 0.055), V3(0, y - 0.055, zz), V3(0, y - 0.055, zz), .water, V3(1, 1, 1),
                n: V3(0, 1, 0))
        }
        if l == 2 || y - to < 0.3 { return }
        var d = RNG(seed)
        // the water: it leaves the lip in a sheet and falls apart into threads, foam where it lands
        let count = Int(r * (l == 0 ? 34 : 13))
        for k in 0..<count {
            let t = (Float(k) + d.r(0.1, 0.9)) / Float(count) * .pi, o = out(t), side = V3(-o.z, 0, o.x),
                e = d.f() < 0.72 ? 1 : d.r(0.35, 0.8), w = d.r(0.009, 0.030) * (l == 0 ? 1 : 2.2), fall = y - to,
                c = V3(0.66, 0.71, 0.73) * d.r(0.70, 1.18)
            var last = P(t, r + 0.004, y - 0.004)
            let steps = l == 0 ? 4 : 2
            for q in 1...steps {
                let u = Float(q) / Float(steps) * e, x = u.squareRoot() * 0.20, p = P(t, r + 0.004, y) + o * x - V3(0, fall * u, 0),
                    a = w * mix(1.25, 0.55, u), b = w * mix(1.25, 0.55, max(0, u - e / Float(steps)))
                m.quad(last - side * b, last + side * b, p + side * a, p - side * a, .trim, c, n: simd_normalize(o + V3(0, 0.25, 0)))
                m.quad(last + side * b, last - side * b, p - side * a, p + side * a, .trim, c * 0.8, n: -o)
                last = p
            }
            if l == 0 && e == 1 {
                let z = d.r(0.05, 0.14), p = V3(last.x, to + 0.012, last.z), a = d.r(0, 3), x = V3(cos(a), 0, sin(a)) * z,
                    y1 = V3(-sin(a), 0, cos(a)) * z * 0.7
                m.quad(p - x, p - y1, p + x, p + y1, .trim, V3(0.60, 0.65, 0.66) * d.r(0.6, 1.0), n: V3(0, 1, 0))
            }
        }
    }

    /// 14.4 m wide, 21 m high, steps of water in front
    private static func wall(_ m: Mesh, _ l: Int) {
        let s = stone, z: Float = 1.5
        func B(_ x0: Float, _ x1: Float, _ y0: Float, _ y1: Float, _ z0: Float, _ z1: Float, _ mt: M = .dressed, _ c: V3? = nil) {
            m.box(V3((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2), V3(x1 - x0, y1 - y0, z1 - z0), mt, c ?? s)
        }
        // base, two piers, the back of the niche, before the windows of the house
        B(-7.2, 7.2, -0.4, 4.0, 0, z)
        B(-7.4, 7.4, 4.0, 4.3, 0, z + 0.2, .plain)
        B(-7.2, -2.7, 4.3, 14.6, 0, z)
        B(2.7, 7.2, 4.3, 14.6, 0, z)
        B(-2.7, 2.7, 4.3, 12.5, 0, 0.35, .dressed, s * 0.88)
        m.arch(V3(-2.7, 9.6, 0.05), V3(2.7, 9.6, 0.05), rise: 2.7, top: 5.0, dir: V3(0, 0, z - 0.05), .dressed, s, seg: [20, 10, 6][l])
        for x in [Float(-2.7), 2.7] { B(x - 0.35, x + 0.35, 4.3, 9.6, z - 0.05, z + 0.12, .plain) }
        B(-7.6, 7.6, 14.6, 15.0, 0, z + 0.5, .plain)
        B(-7.3, 7.3, 15.0, 15.5, 0, z + 0.15)
        B(-7.8, 7.8, 15.5, 15.85, 0, z + 0.7, .plain)
        B(-5.4, 5.4, 15.85, 19.0, 0, z - 0.2)
        B(-5.7, 5.7, 19.0, 19.35, 0, z + 0.15, .plain)
        B(-3.6, 3.6, 16.5, 18.4, z - 0.25, z - 0.14, .plain, V3(0.50, 0.38, 0.33))
        m.arch(V3(-4.2, 19.35, 0.1), V3(4.2, 19.35, 0.1), rise: 0.01, top: 0.4, dir: V3(0, 0, z - 0.3), .plain, s, seg: 4)
        m.lathe(V3(0, 19.6, z - 0.35), [V2(0, 0), V2(0.01, 0.01)], 3, .plain, s)
        for k in 0..<(l == 0 ? 14 : 6) {
            let n = Float(l == 0 ? 14 : 6), a = Float(k) / n * .pi, b = Float(k + 1) / n * .pi
            m.quad(
                V3(cos(a) * 4.6, 19.35, z - 0.2), V3(cos(a) * 4.6, 19.35 + sin(a) * 1.7, z - 0.2),
                V3(cos(b) * 4.6, 19.35 + sin(b) * 1.7, z - 0.2), V3(cos(b) * 4.6, 19.35, z - 0.2), .plain, s, n: V3(0, 0, 1))
            m.beam(V3(cos(a) * 4.6, 19.35 + sin(a) * 1.7, z - 0.25), V3(cos(b) * 4.6, 19.35 + sin(b) * 1.7, z - 0.25), 0.34, .plain, s)
        }
        // four red columns, a figure on each
        for (i, x) in [Float(-6.1), -3.9, 3.9, 6.1].enumerated() {
            let c = V3(x, 4.3, z + 0.62)
            B(x - 0.62, x + 0.62, 1.2, 4.3, z, z + 1.25, .plain)
            B(x - 0.70, x + 0.70, 4.05, 4.34, z, z + 1.33, .plain)
            m.lathe(
                c,
                l == 2
                    ? [V2(0.60, 0), V2(0.46, 0.42)]
                    : [
                        V2(0.62, 0), V2(0.62, 0.14), V2(0.60, 0.17), V2(0.64, 0.23), V2(0.60, 0.30), V2(0.52, 0.33), V2(0.55, 0.39),
                        V2(0.50, 0.44), V2(0.45, 0.46)
                    ], [28, 14, 6][l], .plain, s)
            shaft(m, c, 0.44, 8.3, 0.455, 0.385, [30, 16, 8][l], [90, 30, 6][l], Float(i) * 2.7)
            m.box(c + V3(0, 9.4, 0), V3(1.35, 0.2, 1.35), .plain, s)
            // two rows of leaves and the corner scrolls of its capital
            if l < 2 {
                m.lathe(
                    c, [V2(0.40, 8.28), V2(0.46, 8.34), V2(0.42, 8.42), V2(0.40, 8.50), V2(0.44, 8.95), V2(0.60, 9.22), V2(0.66, 9.30)],
                    [28, 14][l], .plain, s * 0.92)
                for (row, h, q) in [(8, Float(8.52), Float(0.30)), (8, 8.76, 0.34), (4, 8.96, 0.40)] {
                    for k in 0..<row {
                        let a = (Float(k) + (h > 8.6 && h < 8.9 ? 0.5 : 0) + (row == 4 ? 0.5 : 0)) / Float(row) * 2 * .pi,
                            o = V3(cos(a), 0, sin(a)), t = V3(-sin(a), 0, cos(a)), p0 = c + V3(0, h, 0) + o * 0.42,
                            p1 = p0 + V3(0, q * 0.78, 0) + o * 0.07, p2 = p1 + V3(0, q * 0.10, 0) + o * 0.12,
                            w: Float = row == 4 ? 0.05 : 0.10
                        m.quad(
                            p0 + t * w, p0 - t * w, p1 - t * w * 0.9, p1 + t * w * 0.9, .plain, s * 0.95,
                            n: simd_normalize(o + V3(0, -0.15, 0)))
                        m.quad(
                            p1 + t * w * 0.9, p1 - t * w * 0.9, p2 - t * w * 0.35, p2 + t * w * 0.35, .plain, s * 1.05,
                            n: simd_normalize(o * 0.4 + V3(0, 0.9, 0)))
                    }
                }
            } else {
                m.lathe(c, [V2(0.40, 8.3), V2(0.62, 9.3)], 6, .plain, s)
            }
            B(x - 0.75, x + 0.75, 13.8, 14.6, z, z + 1.35, .plain)
            carve(
                m, robed, V3(-0.5, -0.05, -0.4), V3(0.5, 2.1, 0.5), [0.05, 0.09, 0.18][l], at: V3(x, 15.85, z + 0.62),
                yaw: Float(i) * 0.2 - 0.3, by: 1.35, .iron, bronze, tone: patina)
        }
        // rock in the niche, the winged fighter on it and the one who lost
        carve(
            m, rock, V3(-2.55, -1.15, -0.9), V3(2.55, 2.45, 2.2), [0.075, 0.15, 0.34][l], at: V3(0, 4.2, 0.9), .plain, s * 0.62,
            tone: { n, p in
                let u = clampf(0.45 + 0.55 * n.y + 0.25 * n.z, 0, 1), wet = smooth(0.9, -0.9, p.y + sin(p.x * 3) * 0.3)
                return mix3(V3(0.20, 0.185, 0.155), V3(0.62, 0.575, 0.48), u) * mix(1, 0.62, wet)
            })
        carve(
            m, fighter, V3(-2.0, -0.85, -1.0), V3(2.0, 3.45, 1.15), [0.042, 0.08, 0.18][l], at: V3(0, 6.48, 1.5), by: 1.25, .iron, bronze,
            tone: patina)
        m.beam(V3(-0.32, 9.63, 1.67), V3(0.62, 10.40, 1.82), 0.06, .iron, V3(0.16, 0.20, 0.16))
        m.beam(V3(-0.44, 9.78, 1.66), V3(-0.18, 9.48, 1.70), 0.05, .iron, V3(0.16, 0.20, 0.16))
        // the front between and beside the columns: sunk panels, a wreath over each, a keystone, teeth under the cornice, a frame round the tablet
        if l < 2 {
            for sx in [Float(-1), 1] {
                let x0 = sx * 5.0
                for (y0, y1) in [(Float(5.2), Float(8.4)), (8.9, 9.9)] {
                    let w: Float = 0.52
                    for (a, b, c, d) in [
                        (x0 - w, x0 + w, y0, y0 + 0.09), (x0 - w, x0 + w, y1 - 0.09, y1), (x0 - w, x0 - w + 0.09, y0, y1),
                        (x0 + w - 0.09, x0 + w, y0, y1)
                    ] { B(a, b, c, d, z - 0.02, z + 0.06, .plain) }
                }
                let n = l == 0 ? 20 : 8
                for k in 0..<n {
                    let a = Float(k) / Float(n) * 2 * .pi, b = Float(k + 1) / Float(n) * 2 * .pi
                    m.beam(
                        V3(x0 + cos(a) * 0.46, 11.2 + sin(a) * 0.46, z + 0.05), V3(x0 + cos(b) * 0.46, 11.2 + sin(b) * 0.46, z + 0.05),
                        0.15 + (k % 2 == 0 ? 0.03 : 0), .plain, s)
                }
                m.lathe(V3(sx * 2.05, 12.7, z), [V2(0.01, 0), V2(0.01, 0.001)], 3, .plain, s)
            }
            for k in 0..<38 {
                let x = (Float(k) - 18.5) * 0.385
                B(x - 0.11, x + 0.11, 14.36, 14.6, z, z + 0.30, .plain)
            }
            B(-0.34, 0.34, 11.75, 13.0, z - 0.1, z + 0.30, .plain)
            for (a, b, c, d) in [
                (Float(-3.75), Float(3.75), Float(18.4), Float(18.55)), (-3.75, 3.75, 16.35, 16.5), (-3.75, -3.6, 16.35, 18.55),
                (3.6, 3.75, 16.35, 18.55)
            ] { B(a, b, c, d, z - 0.26, z - 0.06, .plain) }
        }
        // the water steps down from shell to shell into the basin on the ground
        shell(m, l, 2.1, 3.45, z, to: 2.55, drum: 1.3, seed: 5)
        shell(m, l, 3.4, 2.60, z, to: 1.72, drum: 2.3, seed: 6)
        shell(m, l, 4.6, 1.78, z, to: 0.66, drum: 3.5, seed: 7)
        shell(m, l, 5.9, 0.72, z, to: 0.0, drum: 5.6, seed: 8)
        for x in [Float(-1), 1] {
            B(x * 6.2 - 0.95, x * 6.2 + 0.95, -0.3, 1.5, 2.6, 5.2)
            carve(
                m, lion, V3(-0.7, -0.05, -1.35), V3(0.7, 1.75, 1.5), [0.05, 0.10, 0.2][l], at: V3(x * 6.2, 1.5, 3.8), by: 0.95, .iron,
                bronze, tone: patina)
        }
    }

    /// split blocks heaped on each other: each the space between a dozen flat faces
    private static let blocks: [(V3, [(V3, Float)])] = {
        var d = RNG(41), o: [(V3, [(V3, Float)])] = []
        for (c, r) in [
            (V3(0, -0.2, 0.2), Float(1.35)), (V3(-1.15, -0.55, 0.5), 1.0), (V3(1.2, -0.5, 0.45), 1.05), (V3(-0.5, 0.75, 0.35), 0.95),
            (V3(0.6, 0.95, 0.4), 0.98), (V3(0.05, 1.45, 0.45), 0.78), (V3(-1.0, 0.3, 0.95), 0.62), (V3(0.9, 0.1, 1.15), 0.66),
            (V3(-0.1, -0.5, 1.35), 0.70), (V3(1.75, -0.8, 0.9), 0.55), (V3(-1.75, -0.85, 0.95), 0.55), (V3(0.15, 0.55, 1.05), 0.50)
        ] {
            var f: [(V3, Float)] = []
            for _ in 0..<13 { f.append((simd_normalize(V3(d.r(-1, 1), d.r(-0.8, 1), d.r(-1, 1)) + 1e-3), r * d.r(0.62, 0.95))) }
            o.append((c, f))
        }
        return o
    }()
    // edges a little worn: thin ones would tear in the coarse steps of the mesh
    private static func rock(_ p: V3) -> Float {
        let w = V3(sin(p.y * 7 + p.z * 5), sin(p.x * 6 - p.z * 7), sin(p.x * 5 + p.y * 8)) * 0.022, q = p + w
        var d: Float = 9
        for (c, f) in blocks {
            let e = q - c
            var m: Float = -9
            for (n, h) in f {
                let k: Float = 0.085, s = simd_dot(e, n) - h, t = max(k - abs(m - s), 0) / k
                m = max(m, s) + t * t * k * 0.25
            }
            let j = max(0.05 - abs(d - m), 0) / 0.05
            d = min(d, m) - j * j * 0.05 * 0.25
        }
        return d * 0.85
    }

    private static let quills: [(V3, V3, Float, Float)] = {
        var o: [(V3, V3, Float, Float)] = []
        let A = V3(0.10, 1.62, -0.22), B = V3(0.58, 2.10, -0.36), C = V3(1.02, 2.62, -0.38)
        // from hanging outwards to standing up
        for k in 0..<9 {
            let t = Float(k) / 8, s = B + (C - B) * t, a = mix(-0.55, 1.15, pow(t, 0.85)), l = mix(0.72, 0.92, sin(t * .pi))
            o.append((s, s + V3(cos(a) * l, sin(a) * l, -0.02 * Float(k % 3)), 0.062, 0.030))
        }
        for k in 0..<6 {
            let t = Float(k) / 6, s = A + (B - A) * t, a = mix(-1.35, -0.65, t), l = mix(0.46, 0.70, t)
            o.append((s, s + V3(cos(a) * l, sin(a) * l, -0.03), 0.062, 0.032))
        }
        for k in 0..<8 {
            let t = Float(k) / 7, s = t < 0.5 ? A + (B - A) * t * 2 : B + (C - B) * (t * 2 - 1), a = mix(-1.2, 0.8, t)
            o.append((s + V3(0, 0, 0.05), s + V3(cos(a) * 0.30, sin(a) * 0.30, 0.03), 0.055, 0.030))
        }
        return o
    }()
    private static func fighter(_ p: V3) -> Float {
        typealias F = Field
        let a = V3(abs(p.x), p.y, p.z)
        var d = F.cone(p, V3(0, 1.15, 0), V3(0, 1.72, 0.04), 0.20, 0.25)
        d = F.un(d, F.ell(p, V3(0, 1.05, 0), V3(0.26, 0.20, 0.20)), 0.08)
        d = F.un(d, F.cone(p, V3(0.12, 1.0, 0), V3(0.20, 0.52, 0.22), 0.13, 0.09), 0.05)
        d = F.un(d, F.cone(p, V3(0.20, 0.52, 0.22), V3(0.18, 0.02, 0.05), 0.085, 0.06), 0.03)
        d = F.un(d, F.cone(p, V3(-0.12, 1.0, 0), V3(-0.22, 0.50, -0.05), 0.13, 0.09), 0.05)
        d = F.un(d, F.cone(p, V3(-0.22, 0.50, -0.05), V3(-0.30, -0.02, -0.12), 0.085, 0.06), 0.03)
        d = F.un(d, F.cone(p, V3(0, 1.85, 0.04), V3(0, 2.0, 0.05), 0.08, 0.07), 0.04)
        d = F.un(d, F.ell(p, V3(0, 2.12, 0.07), V3(0.115, 0.15, 0.13)), 0.03)
        d = F.un(d, F.cone(p, V3(-0.26, 1.74, 0.02), V3(-0.46, 2.12, 0.08), 0.09, 0.07), 0.05)
        d = F.un(d, F.cone(p, V3(-0.46, 2.12, 0.08), V3(-0.26, 2.52, 0.14), 0.065, 0.05), 0.03)
        d = F.un(d, F.cone(p, V3(0.26, 1.74, 0.02), V3(0.52, 1.42, 0.16), 0.09, 0.07), 0.05)
        d = F.un(d, F.cone(p, V3(0.52, 1.42, 0.16), V3(0.60, 1.05, 0.40), 0.065, 0.05), 0.03)
        let sk = max(
            simd_length(V2(p.x, p.z * 1.2)) - mix(0.36, 0.22, clampf((p.y - 0.62) / 0.5, 0, 1)) - sin(atan2(p.x, p.z) * 11) * 0.02,
            max(0.62 - p.y, p.y - 1.15))
        d = F.un(d, sk * 0.8, 0.04)
        // wings of single feathers: long ones along the outer arm, shorter ones hanging from the inner, a row of small ones over their roots
        for (u, v, r0, r1) in quills {
            let e = (v + u) / 2, h = simd_length(v - u) / 2 + 0.12
            if simd_distance_squared(a, e) > (h + 0.35) * (h + 0.35) {
                d = min(d, simd_distance(a, e) - h)
                continue
            }
            let q = V3(a.x, a.y, u.z + (a.z - u.z) * 1.5)
            d = F.un(d, F.cone(q, u, v, r0, r1) * 0.72, 0.012)
        }
        d = F.un(d, F.cone(a, V3(0.10, 1.62, -0.20), V3(0.58, 2.10, -0.34), 0.10, 0.085), 0.04)
        d = F.un(d, F.cone(a, V3(0.58, 2.10, -0.34), V3(1.02, 2.62, -0.36), 0.085, 0.05), 0.03)
        // hair, belt, the cloak blown to his side
        d = F.un(d, F.ell(p, V3(0, 2.17, 0.02), V3(0.135, 0.13, 0.145)) + sin(p.x * 60 + p.y * 40) * 0.006, 0.02)
        d = F.un(d, max(abs(simd_length(V2(p.x, p.z * 1.2)) - 0.235), abs(p.y - 1.10)) - 0.03, 0.01)
        let ck = clampf((1.8 - p.y) / 1.5, 0, 1), cx = -0.10 - ck * 0.62,
            cloak = max(
                abs(p.z + 0.24 + ck * 0.20 + sin(p.x * 13 + p.y * 3) * 0.045) - 0.032,
                max(abs(p.x - cx) - 0.22 - ck * 0.20, max(p.y - 1.80, 0.28 + ck * 0.1 - p.y)))
        d = F.un(d, cloak * 0.7, 0.03)
        // the other one, on his back over the rock
        func limb(_ d: Float, _ q: [V3], _ r: [Float], _ k: Float = 0.035) -> Float {
            var d = d
            for i in 1..<q.count { d = F.un(d, F.cone(p, q[i - 1], q[i], r[i - 1], r[i]), i == 1 ? k : 0.02) }
            return d
        }
        if p.y > 1.0 { return d }
        // chest, belly, hips
        var o = F.ell(p, V3(-0.62, 0.02, 0.46), V3(0.36, 0.215, 0.27))
        o = F.un(o, F.ell(p, V3(-0.66, 0.13, 0.60), V3(0.17, 0.10, 0.13)), 0.05)
        o = F.un(o, F.ell(p, V3(-0.66, 0.13, 0.36), V3(0.17, 0.10, 0.12)), 0.05)
        o = F.un(o, F.cone(p, V3(-0.36, -0.04, 0.46), V3(0.08, -0.13, 0.44), 0.185, 0.165), 0.08)
        o = F.un(o, F.ell(p, V3(0.20, -0.14, 0.44), V3(0.22, 0.18, 0.23)), 0.07)
        o = limb(o, [V3(-0.90, 0.10, 0.48), V3(-1.08, 0.17, 0.52)], [0.085, 0.075], 0.05)
        o = F.un(o, F.ell(p, V3(-1.20, 0.20, 0.55), V3(0.135, 0.115, 0.115)), 0.02)
        o = F.un(o, F.ell(p, V3(-1.28, 0.16, 0.55), V3(0.10, 0.13, 0.13)) + sin(p.x * 50 + p.z * 46) * 0.007, 0.02)
        o = limb(
            o, [V3(0.26, -0.12, 0.54), V3(0.80, 0.20, 0.74), V3(1.06, -0.34, 0.72), V3(1.24, -0.40, 0.80)], [0.135, 0.090, 0.055, 0.040],
            0.06)
        o = limb(
            o, [V3(0.28, -0.18, 0.34), V3(0.92, -0.16, 0.34), V3(1.42, -0.46, 0.44), V3(1.60, -0.42, 0.50)], [0.135, 0.090, 0.055, 0.040],
            0.06)
        o = limb(
            o, [V3(-0.76, 0.10, 0.72), V3(-0.66, 0.38, 0.92), V3(-0.40, 0.56, 0.78), V3(-0.33, 0.62, 0.74)], [0.090, 0.068, 0.045, 0.040],
            0.05)
        o = limb(
            o, [V3(-0.80, 0.08, 0.26), V3(-1.10, -0.16, 0.10), V3(-1.42, -0.30, 0.30), V3(-1.50, -0.34, 0.36)],
            [0.090, 0.068, 0.045, 0.040], 0.05)
        let sash =
            max(abs(F.ell(p, V3(0.16, -0.14, 0.44), V3(0.27, 0.215, 0.27))) - 0.022, max(abs(p.x - 0.16) - 0.17, p.y - 0.06)) + sin(
                p.x * 40 + p.y * 16) * 0.010
        o = F.un(o, sash * 0.8, 0.03)
        return min(d, o)
    }

    private static func horse(_ p: V3) -> Float {
        typealias F = Field
        let a = V3(abs(p.x), p.y, p.z)
        var d = F.ell(p, V3(0, 1.62, -0.05), V3(0.36, 0.41, 0.86))
        d = F.un(d, F.ell(p, V3(0, 1.66, 0.62), V3(0.34, 0.46, 0.38)), 0.16)
        d = F.un(d, F.ell(a, V3(0.12, 1.68, -0.68), V3(0.26, 0.43, 0.42)), 0.14)
        d = F.un(d, F.cone(p, V3(0, 1.88, 0.76), V3(0, 2.52, 1.12), 0.27, 0.155), 0.14)
        d = F.un(d, F.cone(p, V3(0, 2.58, 1.12), V3(0, 2.18, 1.52), 0.150, 0.085), 0.07)
        d = F.un(d, F.ell(p, V3(0, 2.14, 1.55), V3(0.085, 0.085, 0.10)), 0.04)
        d = F.un(d, F.cone(a, V3(0.07, 2.68, 1.06), V3(0.085, 2.84, 1.06), 0.045, 0.012), 0.02)
        let c = clampf((p.y - 1.9) / 0.85, 0, 1),
            mane = F.box(p, V3(0, 2.3, 0.80 + c * 0.24 - 0.06), V3(0.055, 0.46, 0.14), 0.05) + sin(p.y * 24 + p.z * 9) * 0.012
        d = F.un(d, mane * 0.8, 0.06)
        func leg(_ q: [V3], _ r: [Float]) { for i in 1..<q.count { d = F.un(d, F.cone(p, q[i - 1], q[i], r[i - 1], r[i]), 0.045) } }
        let r: [Float] = [0.18, 0.095, 0.062, 0.062, 0.085]
        leg([V3(0.19, 1.45, 0.66), V3(0.20, 0.84, 0.70), V3(0.20, 0.34, 0.68), V3(0.20, 0.17, 0.72), V3(0.20, 0.05, 0.75)], r)
        leg([V3(-0.19, 1.45, 0.70), V3(-0.20, 1.12, 1.16), V3(-0.20, 0.72, 0.98), V3(-0.20, 0.58, 0.94), V3(-0.20, 0.50, 0.90)], r)
        leg(
            [V3(0.21, 1.42, -0.74), V3(0.21, 0.86, -0.62), V3(0.21, 0.68, -0.96), V3(0.21, 0.18, -0.90), V3(0.21, 0.05, -0.85)],
            [0.22, 0.125, 0.085, 0.062, 0.085])
        leg(
            [V3(-0.21, 1.42, -0.70), V3(-0.21, 0.86, -0.36), V3(-0.21, 0.66, -0.60), V3(-0.21, 0.18, -0.46), V3(-0.21, 0.05, -0.41)],
            [0.22, 0.125, 0.085, 0.062, 0.085])
        d = F.un(d, F.cone(p, V3(0, 1.86, -1.02), V3(0, 1.62, -1.34), 0.07, 0.11), 0.05)
        d = F.un(d, F.cone(p, V3(0, 1.62, -1.34), V3(0, 0.86, -1.36), 0.115, 0.045) + sin(p.x * 60 + p.y * 5) * 0.006, 0.05)
        // the rider: seat, trunk with a sash, head, reins, a short staff, boots
        d = F.un(d, F.ell(p, V3(0, 2.05, -0.10), V3(0.24, 0.17, 0.26)), 0.03)
        d = F.un(d, F.cone(p, V3(0, 2.12, -0.12), V3(0, 2.62, -0.08), 0.17, 0.215), 0.05)
        d = F.un(d, F.ell(p, V3(0, 2.68, -0.08), V3(0.27, 0.13, 0.16)), 0.05)
        d = F.un(d, F.cone(p, V3(0, 2.80, -0.07), V3(0, 2.90, -0.05), 0.075, 0.07), 0.03)
        d = F.un(d, F.ell(p, V3(0, 3.02, -0.03), V3(0.105, 0.145, 0.125)), 0.02)
        d = F.un(d, F.ell(p, V3(0, 2.92, 0.07), V3(0.07, 0.085, 0.05)), 0.03)
        d = F.un(d, max(abs(simd_length(V2(p.x, p.z + 0.06)) - 0.15), abs(p.y - 2.83 + max(0, p.z) * 0.2)) - 0.028, 0.03)
        d = F.un(d, F.cone(p, V3(0.27, 2.68, -0.08), V3(0.36, 2.36, 0.02), 0.095, 0.075), 0.04)
        d = F.un(d, F.cone(p, V3(0.36, 2.36, 0.02), V3(0.10, 2.26, 0.34), 0.07, 0.05), 0.03)
        d = F.un(d, F.cone(p, V3(-0.27, 2.68, -0.08), V3(-0.42, 2.38, 0.04), 0.095, 0.075), 0.04)
        d = F.un(d, F.cone(p, V3(-0.42, 2.38, 0.04), V3(-0.40, 2.46, 0.38), 0.07, 0.05), 0.03)
        d = min(d, F.cone(p, V3(-0.38, 2.30, 0.30), V3(-0.44, 2.78, 0.52), 0.022, 0.022))
        d = F.un(d, F.cone(a, V3(0.16, 2.02, -0.06), V3(0.42, 1.72, 0.30), 0.13, 0.095), 0.04)
        d = F.un(d, F.cone(a, V3(0.42, 1.72, 0.30), V3(0.45, 1.20, 0.16), 0.095, 0.06), 0.03)
        d = F.un(d, F.cone(a, V3(0.45, 1.16, 0.14), V3(0.48, 1.14, 0.36), 0.055, 0.045), 0.02)
        let k = clampf((2.7 - p.y) / 0.9, 0, 1),
            cloak = max(
                abs(p.z + 0.26 + k * 0.42 + sin(p.x * 16) * 0.02) - 0.035, max(abs(p.x) - 0.24 - k * 0.16, max(p.y - 2.72, 1.92 - p.y)))
        return F.un(d, cloak * 0.75, 0.05)
    }

    private static func rider(_ m: Mesh, _ l: Int) {
        let s = stone * 1.06, f = l < 2
        for (w, d, y) in [(Float(1.9), Float(2.9), Float(0.18)), (1.62, 2.62, 0.36)] {
            m.box(V3(0, y - 0.3, 0), V3(w * 2, 0.6, d * 2), .slabs, s * 0.92)
        }
        for (w, d, y0, y1) in [
            (Float(1.28), Float(2.18), Float(0.36), Float(0.95)), (1.10, 2.0, 0.95, 3.5), (1.22, 2.12, 3.5, 3.72), (1.34, 2.24, 3.72, 3.92)
        ] as [(Float, Float, Float, Float)] { m.box(V3(0, (y0 + y1) / 2, 0), V3(w * 2, y1 - y0, d * 2), .plain, s) }
        if f {
            for x in [Float(-1), 1] { m.soft(V3(x * 1.11, 2.25, 0), V3(0.03, 0.72, 1.35), 0.015, .iron, bronze) }
            m.soft(V3(0, 2.25, 2.01), V3(0.62, 0.62, 0.03), 0.015, .plain, s * 0.86)
        }
        carve(m, horse, V3(-0.75, -0.02, -1.6), V3(0.75, 3.25, 1.75), [0.042, 0.075, 0.15][l], at: V3(0, 3.98, 0), by: 1.34, .iron, bronze)
        m.box(V3(0, 3.96, 0), V3(1.5, 0.10, 3.5), .iron, bronze)
    }
}

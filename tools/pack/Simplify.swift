import Foundation
import simd

/// Cheaper versions of a model for the distance: repeatedly folds the edge whose loss shows least (quadric error).
enum Simplify {
    struct Q { var a = SIMD4<Double>(), b = SIMD4<Double>(), c = SIMD2<Double>()     // symmetric 4x4: xx xy xz xw | yy yz yw zz | zw ww
        static func plane(_ n: SIMD3<Double>, _ d: Double, _ w: Double) -> Q { Q(a: SIMD4(n.x * n.x, n.x * n.y, n.x * n.z, n.x * d) * w, b: SIMD4(n.y * n.y, n.y * n.z, n.y * d, n.z * n.z) * w, c: SIMD2(n.z * d, d * d) * w) }
        static func + (l: Q, r: Q) -> Q { Q(a: l.a + r.a, b: l.b + r.b, c: l.c + r.c) }
        func err(_ p: SIMD3<Double>) -> Double { let x = p.x, y = p.y, z = p.z; let s = a.x * x * x + b.x * y * y + b.w * z * z + c.y, t = a.y * x * y + a.z * x * z + b.y * y * z, u = a.w * x + b.z * y + c.x * z; return s + 2 * (t + u) } }
    /// folds to about `want` triangles; never moves a vertex further than `maxErr` metres
    static func run(_ m: IMesh, _ want: Int, maxErr: Double) -> IMesh {
        if m.tris <= want { return m }
        // corners at one place form one point; seams (several corners) and open borders resist folding
        var pid: [V3: Int32] = [:], pt = [Int32](repeating: 0, count: m.p.count), P: [SIMD3<Double>] = []; for i in m.p.indices { if let k = pid[m.p[i]] { pt[i] = k } else { pid[m.p[i]] = Int32(P.count); pt[i] = Int32(P.count); P.append(SIMD3<Double>(m.p[i])) } }
        var tri = m.idx, mat = m.mat, q = [Q](repeating: Q(), count: P.count); var ec: [UInt64: (Int, Int)] = [:]
        func key(_ a: Int32, _ b: Int32) -> UInt64 { UInt64(UInt32(min(a, b))) << 32 | UInt64(UInt32(max(a, b))) }
        for t in 0..<m.tris { let i = (0..<3).map { Int(pt[Int(tri[t * 3 + $0])]) }, n = simd_cross(P[i[1]] - P[i[0]], P[i[2]] - P[i[0]]), l = simd_length(n); if l < 1e-14 { continue }; let k = n / l, Z = Q.plane(k, -simd_dot(k, P[i[0]]), l * 0.5); for v in i { q[v] = q[v] + Z }; for e in 0..<3 { let kk = key(Int32(i[e]), Int32(i[(e + 1) % 3])); ec[kk] = ((ec[kk]?.0 ?? 0) + 1, t) } }
        for (k, v) in ec where v.0 == 1 { let a = Int(k >> 32), b = Int(k & 0xffffffff), t = v.1, i = (0..<3).map { Int(pt[Int(tri[t * 3 + $0])]) }, n = simd_cross(P[i[1]] - P[i[0]], P[i[2]] - P[i[0]]), e = P[b] - P[a], c = simd_cross(e, n), l = simd_length(c); if l < 1e-16 { continue }; let Z = Q.plane(c / l, -simd_dot(c / l, P[a]), simd_length_squared(e) * 6); q[a] = q[a] + Z; q[b] = q[b] + Z }
        var area = [Double](repeating: 1e-12, count: P.count); for t in 0..<m.tris { let i = (0..<3).map { Int(pt[Int(tri[t * 3 + $0])]) }, l = simd_length(simd_cross(P[i[1]] - P[i[0]], P[i[2]] - P[i[0]])) * 0.5; for v in i { area[v] += l } }
        var live = m.tris, lim = 1e-9, pass = 0
        while live > want && pass < 60 { pass += 1
            // corner folds: each corner may slide onto a neighbour along an edge of a triangle that uses both
            var at = [Int32](repeating: 0, count: P.count + 1); for x in tri { at[Int(pt[Int(x)]) + 1] += 1 }; for i in 1...P.count { at[i] += at[i - 1] }; var fill = at, use = [Int32](repeating: 0, count: tri.count); for (k, x) in tri.enumerated() { let p = Int(pt[Int(x)]); use[Int(fill[p])] = Int32(k); fill[p] += 1 }
            var cand: [(Double, Int32, Int32)] = []; cand.reserveCapacity(tri.count); for t in 0..<(tri.count / 3) { for e in 0..<3 { let a = pt[Int(tri[t * 3 + e])], b = pt[Int(tri[t * 3 + (e + 1) % 3])]; if a == b { continue }; let z = q[Int(a)] + q[Int(b)], w = area[Int(a)] + area[Int(b)]; let e1 = z.err(P[Int(b)]) / w, e2 = z.err(P[Int(a)]) / w; if min(e1, e2) <= lim { cand.append(e1 <= e2 ? (e1, a, b) : (e2, b, a)) } } }
            cand.sort { $0.0 < $1.0 }; var busy = [Bool](repeating: false, count: P.count), done = 0; let goal = live - want
            for (_, a, b) in cand { if done >= goal { break }; if busy[Int(a)] || busy[Int(b)] { continue }; let ua = use[Int(at[Int(a)])..<Int(at[Int(a) + 1])]
                // map every corner at a to a corner at b through shared triangles
                var to: [UInt32: UInt32] = [:]; for k in ua { let t = Int(k) / 3; for e in 0..<3 where pt[Int(tri[t * 3 + e])] == b { to[tri[Int(k)]] = tri[t * 3 + e] } }
                if ua.contains(where: { to[tri[Int($0)]] == nil }) { continue }
                var ok = true, gone = 0; for k in ua { let t = Int(k) / 3, i = (0..<3).map { pt[Int(tri[t * 3 + $0])] }; if i.contains(b) { gone += 1; continue }; let o = i.map { P[Int($0)] }, w = i.map { $0 == a ? P[Int(b)] : P[Int($0)] }; let n0 = simd_cross(o[1] - o[0], o[2] - o[0]), n1 = simd_cross(w[1] - w[0], w[2] - w[0]); if simd_dot(n0, n1) < 0.25 * simd_length(n0) * simd_length(n1) || simd_length(n1) < 1e-12 { ok = false; break } }
                if !ok { continue }
                for k in ua { let t = Int(k) / 3; for e in 0..<3 { busy[Int(pt[Int(tri[t * 3 + e])])] = true } }; busy[Int(b)] = true; for k in ua { tri[Int(k)] = to[tri[Int(k)]]! }; q[Int(b)] = q[Int(b)] + q[Int(a)]; area[Int(b)] += area[Int(a)]; done += gone }
            var nt: [UInt32] = [], nm: [Int] = []; nt.reserveCapacity(tri.count); for t in 0..<(tri.count / 3) { let a = tri[t * 3], b = tri[t * 3 + 1], c = tri[t * 3 + 2]; if pt[Int(a)] == pt[Int(b)] || pt[Int(b)] == pt[Int(c)] || pt[Int(a)] == pt[Int(c)] { continue }; nt += [a, b, c]; nm.append(mat[t]) }; tri = nt; mat = nm; let was = live; live = tri.count / 3; if was - live < max(8, was / 200) { if lim >= maxErr * maxErr { break }; lim = min(lim * 8, maxErr * maxErr) } }
        return pick(m, tri, mat) }
    /// keeps only the corners still in use
    static func pick(_ m: IMesh, _ tri: [UInt32], _ mat: [Int]) -> IMesh { var o = IMesh(), id = [Int32](repeating: -1, count: m.p.count); o.idx.reserveCapacity(tri.count); for x in tri { let i = Int(x); if id[i] < 0 { id[i] = Int32(o.p.count); o.p.append(m.p[i]); if !m.dye.isEmpty { o.dye.append(m.dye[i]) }; o.n.append(m.n[i]); o.t.append(m.t[i]); o.c.append(m.c[i]); if !m.j.isEmpty { o.j.append(m.j[i]); o.w.append(m.w[i]) } }; o.idx.append(UInt32(id[i])) }; o.mat = mat; return o }
    /// leaves: keeps a share of the separate cards and enlarges them so the crown keeps its density
    static func thin(_ m: IMesh, _ keep: Double, _ leaf: Set<Int>) -> IMesh {
        var par = Array(0..<Int32(m.p.count)); func find(_ a: Int32) -> Int32 { var x = a; while par[Int(x)] != x { par[Int(x)] = par[Int(par[Int(x)])]; x = par[Int(x)] }; return x }
        for t in 0..<m.tris where leaf.contains(m.mat[t]) { let a = find(Int32(m.idx[t * 3])); for e in 1..<3 { let b = find(Int32(m.idx[t * 3 + e])); if a != b { par[Int(b)] = a } } }
        var sum: [Int32: (V3, Float)] = [:]; var isL = [Bool](repeating: false, count: m.p.count); for t in 0..<m.tris where leaf.contains(m.mat[t]) { for e in 0..<3 { isL[Int(m.idx[t * 3 + e])] = true } }; for i in m.p.indices where isL[i] { let r = find(Int32(i)); let s = sum[r] ?? (.zero, 0); sum[r] = (s.0 + m.p[i], s.1 + 1) }
        func hash(_ r: Int32) -> Double { var x = UInt64(bitPattern: Int64(r)) &* 0x9E3779B97F4A7C15; x ^= x >> 31; x = x &* 0xBF58476D1CE4E5B9; x ^= x >> 29; return Double(x >> 11) / Double(1 << 53) }
        let k = Float(min(1 / keep.squareRoot(), 2.6)); var o = m; for i in m.p.indices where isL[i] { let s = sum[find(Int32(i))]!; let c = s.0 / s.1; o.p[i] = c + (m.p[i] - c) * k }
        var tri: [UInt32] = [], mat: [Int] = []; for t in 0..<m.tris { if leaf.contains(m.mat[t]), hash(find(Int32(m.idx[t * 3]))) > keep { continue }; tri += m.idx[(t * 3)..<(t * 3 + 3)]; mat.append(m.mat[t]) }; return pick(o, tri, mat) }
}

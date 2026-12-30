import Metal
import simd
import Foundation
import QuartzCore

/// Meshes for further away, made from finer ones: corners are left out as long as the surface stays within a given distance of where it was. That distance is a third of a point of the picture, so nobody can see it, and the chip no longer places a dozen corners for one point.
/// Only the list of triangles is new; the corners are those of the finer mesh.
enum Simpler {
    /// metres of error for every metre from the eye: a third of a point of the finished picture (1604 lines, 62 degrees), which the upscaler does resolve
    static let fine: Float = 0.00025
    private struct Q {
        // xx yy zz xy | xz yz (n d) x y ... kept as sums of weighted planes
        var a = SIMD4<Double>.zero, b = SIMD4<Double>.zero, c = 0.0, w = 0.0
        var d = SIMD2<Double>.zero
        mutating func add(_ n: SIMD3<Double>, _ o: Double, _ k: Double) {
            a += SIMD4(n.x * n.x, n.y * n.y, n.z * n.z, n.x * n.y) * k
            d += SIMD2(n.x * n.z, n.y * n.z) * k
            b += SIMD4(n.x * o, n.y * o, n.z * o, 0) * k
            c += o * o * k
        }
        static func += (_ l: inout Q, _ r: Q) {
            l.a += r.a
            l.b += r.b
            l.d += r.d
            l.c += r.c
            l.w += r.w
        }
        /// mean square distance from all planes
        func at(_ p: SIMD3<Double>) -> Double {
            let x = a.x * p.x * p.x + a.y * p.y * p.y + a.z * p.z * p.z, y = 2 * (a.w * p.x * p.y + d.x * p.x * p.z + d.y * p.y * p.z),
                z = 2 * (b.x * p.x + b.y * p.y + b.z * p.z)
            return max(x + y + z + c, 0) / max(w, 1e-18)
        }
    }

    /// the triangles `t` with fewer corners, none of it further than about `err` metres from the old surface
    static func thin(_ v: UnsafePointer<PV>, _ t: [UInt32], _ err: Float) -> [UInt32] {
        if t.count < 60 { return t }
        var top: UInt32 = 0
        for i in t { top = max(top, i) }
        // corners in use, and the places they share
        var id = [Int32](repeating: -1, count: Int(top) + 1), old: [UInt32] = [], T = [Int32]()
        T.reserveCapacity(t.count)
        for i in t {
            if id[Int(i)] < 0 {
                id[Int(i)] = Int32(old.count)
                old.append(i)
            }
            T.append(id[Int(i)])
        }
        id = []
        let n = old.count
        var size = 1024
        while size < n * 2 { size *= 2 }
        var slot = [Int32](repeating: -1, count: size), at = [Int32](repeating: 0, count: n), P: [SIMD3<Double>] = []
        P.reserveCapacity(n)
        var N = [V3]()
        N.reserveCapacity(n)
        var first: [Int32] = []
        for i in 0..<n {
            let q = v[Int(old[i])]
            N.append(Geo.normal(q.n))
            var h = UInt64(q.px.bitPattern) &* 0x9E3779B97F4A7C15
            h = (h ^ (h >> 29) ^ UInt64(q.py.bitPattern)) &* 0xBF58476D1CE4E5B9
            h = (h ^ (h >> 31) ^ UInt64(q.pz.bitPattern)) &* 0x94D049BB133111EB
            h ^= h >> 32
            var s = Int(truncatingIfNeeded: h) & (size - 1)
            while slot[s] >= 0 {
                let o = v[Int(old[Int(first[Int(slot[s])])])]
                if o.px == q.px && o.py == q.py && o.pz == q.pz { break }
                s = (s + 1) & (size - 1)
            }
            if slot[s] < 0 {
                slot[s] = Int32(P.count)
                first.append(Int32(i))
                P.append(SIMD3(Double(q.px), Double(q.py), Double(q.pz)))
            }
            at[i] = slot[s]
        }
        slot = []
        let m = P.count, limit = Double(err) * Double(err)
        // parts that are smaller than a point go altogether
        var up = Array(0..<Int32(m))
        func root(_ i: Int32) -> Int32 {
            var i = i
            while up[Int(i)] != i {
                up[Int(i)] = up[Int(up[Int(i)])]
                i = up[Int(i)]
            }
            return i
        }
        for k in stride(from: 0, to: T.count, by: 3) {
            let a = root(at[Int(T[k])]), b = root(at[Int(T[k + 1])])
            if a != b { up[Int(a)] = b }
            let c = root(at[Int(T[k + 2])]), e = root(b)
            if c != e { up[Int(c)] = e }
        }
        do {
            var lo = [SIMD3<Double>](repeating: SIMD3(repeating: 1e9), count: m),
                hi = [SIMD3<Double>](repeating: SIMD3(repeating: -1e9), count: m)
            for i in 0..<m {
                let r = Int(root(Int32(i)))
                lo[r] = simd_min(lo[r], P[i])
                hi[r] = simd_max(hi[r], P[i])
            }
            var K: [Int32] = []
            K.reserveCapacity(T.count)
            for k in stride(from: 0, to: T.count, by: 3) {
                let r = Int(root(at[Int(T[k])]))
                if simd_distance(lo[r], hi[r]) > Double(err) * 1.5 && at[Int(T[k])] != at[Int(T[k + 1])]
                    && at[Int(T[k + 1])] != at[Int(T[k + 2])] && at[Int(T[k])] != at[Int(T[k + 2])]
                {
                    K += T[k..<(k + 3)]
                }
            }
            T = K
        }
        up = []
        if T.isEmpty { return [] }
        // how far a place may move: the planes of its triangles, and walls along open edges and along seams of colour or material
        var q = [Q](repeating: Q(), count: m)
        for k in stride(from: 0, to: T.count, by: 3) {
            let a = Int(at[Int(T[k])]), b = Int(at[Int(T[k + 1])]), c = Int(at[Int(T[k + 2])]), x = simd_cross(P[b] - P[a], P[c] - P[a]),
                l = simd_length(x)
            if l < 1e-14 { continue }
            let e = x / l
            var z = Q()
            z.add(e, -simd_dot(e, P[a]), l)
            z.w = l
            q[a] += z
            q[b] += z
            q[c] += z
        }
        func edges(_ T: [Int32], _ f: (Int, Int) -> Void) {
            for k in stride(from: 0, to: T.count, by: 3) {
                f(k, k + 1)
                f(k + 1, k + 2)
                f(k + 2, k)
            }
        }
        do {
            var cap = 1024
            while cap < T.count * 2 { cap *= 2 }
            // each directed edge by its two corners; an inner one has its twin with the same corners
            var key = [UInt64](repeating: .max, count: cap), val = [Int32](repeating: -1, count: cap)
            func place(_ k: UInt64) -> Int {
                var h = k &* 0x9E3779B97F4A7C15
                h ^= h >> 32
                var s = Int(truncatingIfNeeded: h) & (cap - 1)
                while key[s] != .max && key[s] != k { s = (s + 1) & (cap - 1) }
                return s
            }
            edges(T) { i, j in
                let k = UInt64(UInt32(T[i])) << 32 | UInt64(UInt32(T[j])), s = place(k)
                key[s] = k
                val[s] = Int32(i / 3 * 3)
            }
            edges(T) { i, j in
                if val[place(UInt64(UInt32(T[j])) << 32 | UInt64(UInt32(T[i])))] >= 0 { return }
                let k = i / 3 * 3, a = P[Int(at[Int(T[i])])], b = P[Int(at[Int(T[j])])], c = P[Int(at[Int(T[k + (3 - i % 3 - j % 3)])])],
                    d = b - a, x = simd_cross(simd_cross(d, c - a), d), l = simd_length(x)
                if l < 1e-18 { return }
                let e = x / l, w = simd_length_squared(d)
                var z = Q()
                z.add(e, -simd_dot(e, a), w * 2)
                z.w = 0
                q[Int(at[Int(T[i])])] += z
                q[Int(at[Int(T[j])])] += z
            }
        }
        // pass after pass: every place looks for the neighbour that it can fall together with at the least cost, the cheapest first
        var to = Array(0..<Int32(n)), pto = Array(0..<Int32(m)), held = [Bool](repeating: false, count: m),
            start = [Int32](repeating: 0, count: m + 1), near = [Int32](), best = [(Double, Int32)](repeating: (.infinity, -1), count: m)
        for _ in 0..<24 {
            let F = T.count / 3
            for i in 0...m { start[i] = 0 }
            for i in T { start[Int(at[Int(i)]) + 1] += 1 }
            for i in 0..<m { start[i + 1] += start[i] }
            near = [Int32](repeating: 0, count: T.count)
            var fill = start
            for (k, i) in T.enumerated() {
                let a = Int(at[Int(i)])
                near[Int(fill[a])] = Int32(k / 3 * 3)
                fill[a] += 1
            }
            for i in 0..<m {
                best[i] = (.infinity, -1)
                held[i] = false
                pto[i] = Int32(i)
            }
            edges(T) { i, j in
                for (x, y) in [(i, j), (j, i)] {
                    let a = Int(at[Int(T[x])]), b = at[Int(T[y])], e = q[a].at(P[Int(b)])
                    if e < best[a].0 && e < limit { best[a] = (e + 1e-15 * simd_distance_squared(P[a], P[Int(b)]), b) }
                }
            }
            var list = (0..<Int32(m)).filter { best[Int($0)].1 >= 0 }
            if list.isEmpty { break }
            list.sort { best[Int($0)].0 < best[Int($1)].0 }
            var done = 0
            let most = max(list.count / 3, 8)
            next: for u in list {
                if done >= most { break }
                let a = Int(u), b = Int(best[a].1)
                if held[a] || held[b] { continue }
                var pairs: [(Int32, Int32)] = [], open: [Int32] = []
                for s in start[a]..<start[a + 1] {
                    let k = Int(near[Int(s)])
                    var mine: Int32 = -1, his: Int32 = -1, c = [Int](), me = 0
                    for j in 0..<3 {
                        let i = T[k + j], p = Int(pto[Int(at[Int(i)])])
                        if Int(at[Int(i)]) == a {
                            mine = i
                            me = j
                        }
                        if p == b { his = to[Int(i)] }
                        c.append(p)
                    }
                    if his >= 0 {
                        if !pairs.contains(where: { $0.0 == mine }) { pairs.append((mine, his)) }
                        continue
                    }
                    if !open.contains(mine) { open.append(mine) }
                    if c[0] == c[1] || c[1] == c[2] || c[0] == c[2] { continue }  // already gone in this pass
                    let o = P[c[(me + 1) % 3]], r = P[c[(me + 2) % 3]], x = simd_cross(o - P[a], r - P[a]),
                        y = simd_cross(o - P[b], r - P[b]), lx = simd_length(x), ly = simd_length(y)
                    if simd_dot(x, y) <= 0.35 * lx * ly { continue next }
                }
                for i in open where !pairs.contains(where: { $0.0 == i }) { continue next }
                for (i, j) in pairs where simd_dot(N[Int(i)], N[Int(j)]) < 0.55 { continue next }
                for (i, j) in pairs { to[Int(i)] = j }
                pto[a] = Int32(b)
                held[a] = true
                held[b] = true
                q[b] += q[a]
                done += 1
            }
            if done == 0 { break }
            var K: [Int32] = []
            K.reserveCapacity(T.count)
            for k in stride(from: 0, to: T.count, by: 3) {
                let a = to[Int(T[k])], b = to[Int(T[k + 1])], c = to[Int(T[k + 2])]
                if at[Int(a)] != at[Int(b)] && at[Int(b)] != at[Int(c)] && at[Int(a)] != at[Int(c)] {
                    K.append(a)
                    K.append(b)
                    K.append(c)
                }
            }
            T = K
            if done * 60 < F { break }
        }
        return T.map { old[Int($0)] }
    }

    /// gives a mesh its simpler versions for further away: each from 1.6 times the distance of the one before, as long as it saves at least a third.
    /// Lacquer, chrome and glossy black (dark panes, lamp covers) keep every triangle: they show the street mirrored, and a mirror is bent by slopes far too small to be seen as a shape
    static func dress(_ g: Geo, _ from: Float, _ to: Float) {
        if !g.far.isEmpty || g.opaque.count < 900 || g.leafy { return }
        let v = (g.vb.contents() + g.vo).assumingMemoryBound(to: PV.self), all = g.order(g.opaque),
            shiny = [UInt32(M.paint.rawValue), UInt32(M.chrome.rawValue), UInt32(M.lens.rawValue)]
        var out: [(Float, Geo)] = [], mirror: [UInt32] = [], rest: [UInt32] = []
        // moves in the wind
        for k in stride(from: 0, to: all.count, by: 3) {
            let t = all[k..<(k + 3)]
            for i in t {
                let a = v[Int(i)].aux
                if a >> 9 & 127 != 0 && a & 255 != shiny[0] { return }
            }
            if shiny.contains(v[Int(all[k])].aux & 255) { mirror += t } else { rest += t }
        }
        // every version is made from the full mesh, so that no error is passed on. One more up to 13 metres: a mesh that is itself used from some metres on (vehicles: from 6.5 to their middle) has it from 5 metres to its surface
        let near: Float = from < 5 ? 8 : 5
        if from < 8 && to > near {
            let n = mirror + thin(v, rest, near * fine)
            if !n.isEmpty && Float(n.count) < Float(all.count) * 0.67 { out.append((near, Geo(of: g, n))) }
        }
        var d = max(from, 8) * 1.6, had = out.first.map { Float($0.1.opaque.count) * 1.3 } ?? Float(all.count)
        while d < min(to * 0.85, 320) && rest.count > 300 {
            let n = mirror + thin(v, rest, d * fine)
            if Float(n.count) < had * 0.67 {
                had = Float(n.count)
                if n.isEmpty { break }
                out.append((d, Geo(of: g, n)))
            }
            d *= 1.6
        }
        g.far = out
    }
    /// all distance versions of one thing
    static func dress(_ l: [Geo], _ d: [Float], last: Float = 1e4, _ jobs: inout [(Geo, Float, Float)]) {
        for (i, g) in l.enumerated() where i > 0 || (d.first ?? last) > 14 {
            jobs.append((g, i == 0 ? 0 : d[i - 1], i < d.count ? d[i] : last))
        }
    }
    /// vehicles, what belongs to them, and people, once at the end of loading. Not the town: wrought iron is all thin rings, and those close up long before their error is a third of a point
    static func all(_ g: Game) {
        var jobs: [(Geo, Float, Float)] = [], seen = Set<Int>()
        for s in g.models.sets { dress(s.lods, s.dist, &jobs) }
        for l in Cast.shared?.shapes ?? [] { dress(l, [9, 26], last: 160, &jobs) }
        jobs = jobs.filter { seen.insert($0.0.gid).inserted }.sorted { $0.0.tris > $1.0.tris }
        let t = CACurrentMediaTime(), l = jobs
        DispatchQueue.concurrentPerform(iterations: l.count) { i in autoreleasepool { dress(l[i].0, l[i].1, l[i].2) } }
        if CommandLine.arguments.contains("--test") {
            let q = l.filter { !$0.0.far.isEmpty }
            print(
                String(
                    format: "simpler: %d of %d meshes in %.2f s, %.1f MB: ", q.count, l.count, CACurrentMediaTime() - t,
                    Double(q.reduce(0) { $0 + $1.0.far.reduce(0) { $0 + $1.1.tris * 3 * $1.1.step } }) / 1e6)
                    + q.prefix(60).map { j in
                        "\(j.0.opaque.count / 3) -> "
                            + j.0.far.map { String(format: "%d at %.0f", $0.1.opaque.count / 3, $0.0) }.joined(separator: ", ")
                    }.joined(separator: "; "))
        }
    }
}

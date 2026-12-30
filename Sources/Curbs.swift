import simd

/// Where the pavement is, from the outlines of the kerbs as they are built, rounded corners included, and not from the width of the streets: on a junction the two differ by whole square metres, and whoever walks there would float a kerb high above the asphalt. A grid of squares, each either road or pavement, or cut by a few pieces of kerb.
final class Curbs {
    static let s: Float = 4
    private let lo: V2, w: Int, h: Int
    // 0 road, 1 pavement, 2 not known here; for a square with kerbs in it: what its corner is
    private var kind: [UInt8] = [], first: [Int32] = [], a: [V2] = [], b: [V2] = []
    init?(_ c: City) {
        let s = Curbs.s
        var lines = c.rims
        if lines.isEmpty { return nil }
        // blocks whose kerb is not on the list bring the outline they were planned with
        var seen: [Int: [Int]] = [:]
        for (i, r) in lines.enumerated() {
            var last = Int.min
            for p in r {
                let k = City.key(p, 40)
                if k != last {
                    last = k
                    if seen[k]?.last != i { seen[k, default: []].append(i) }
                }
            }
        }
        for q in c.blocks {
            let n = q.curb.count
            if n < 3 { continue }
            let k = (0..<n).max { dist(q.curb[$0], q.curb[($0 + 1) % n]) < dist(q.curb[$1], q.curb[($1 + 1) % n]) }!,
                m = (q.curb[k] + q.curb[(k + 1) % n]) / 2, L = dist(q.curb[k], q.curb[(k + 1) % n]) / 2 + 45
            var known = false
            for x in -Int(L / 40 + 1)...Int(L / 40 + 1) where !known {
                for y in -Int(L / 40 + 1)...Int(L / 40 + 1) where !known {
                    for i in seen[City.key(m + V2(Float(x), Float(y)) * 40, 40)] ?? [] where !known {
                        let r = lines[i]
                        known = r.indices.contains { dist(closestOnSeg(r[$0], r[($0 + 1) % r.count], m).0, m) < 0.6 }
                    }
                }
            }
            if !known { lines.append(q.curb) }
        }
        var p0 = V2(1e9, 1e9), p1 = -p0
        for r in lines {
            for p in r {
                p0 = simd_min(p0, p)
                p1 = simd_max(p1, p)
            }
        }
        lo = p0 - 9.37
        w = Int((p1.x - lo.x + 9) / s) + 1
        h = Int((p1.y - lo.y + 9) / s) + 1
        kind = [UInt8](repeating: 2, count: w * h)
        var cut = [[(V2, V2)]](repeating: [], count: w * h)
        func disc(_ m: V2, _ r: Float) {
            let u = simd_max((m - r - lo) / s, V2(0, 0)), v = simd_min((m + r - lo) / s, V2(Float(w - 1), Float(h - 1)))
            if u.x > v.x || u.y > v.y { return }
            for y in Int(u.y)...Int(v.y) {
                for x in Int(u.x)...Int(v.x) where dist(lo + V2(Float(x), Float(y)) * s, m) < r { kind[y * w + x] = 0 }
            }
        }
        for n in c.roads.nodes where n.edges.count > 1 { disc(n.p, 24) }
        for r in lines {
            var u = r[0], v = r[0]
            for p in r {
                u = simd_min(u, p)
                v = simd_max(v, p)
            }
            // corners of the squares inside the outline, row by row
            for y in max(0, Int((u.y - lo.y) / s))...min(h - 1, Int((v.y - lo.y) / s) + 1) {
                let z = lo.y + Float(y) * s
                var xs: [Float] = []
                for i in r.indices {
                    let p = r[i], q = r[(i + 1) % r.count]
                    if (p.y > z) != (q.y > z) { xs.append(p.x + (q.x - p.x) * (z - p.y) / (q.y - p.y)) }
                }
                xs.sort()
                var i = 0
                while i + 1 < xs.count {
                    var x = Int(((xs[i] - lo.x) / s).rounded(.up))
                    while x < w && lo.x + Float(x) * s < xs[i + 1] {
                        kind[y * w + x] = 1
                        x += 1
                    }
                    i += 2
                }
            }
            for i in r.indices {
                let p = r[i], q = r[(i + 1) % r.count], d = q - p, c0 = (simd_min(p, q) - lo) / s, c1 = (simd_max(p, q) - lo) / s
                for y in Int(c0.y)...Int(c1.y) {
                    for x in Int(c0.x)...Int(c1.x) {
                        let m = lo + V2(Float(x) + 0.5, Float(y) + 0.5) * s - p
                        if abs(cross2(d, m)) <= (abs(d.x) + abs(d.y)) * s * 0.5 + 1e-3 { cut[y * w + x].append((p, q)) }
                    }
                }
            }
        }
        for (i, c) in cut.enumerated() {
            first.append(Int32(a.count))
            if !c.isEmpty && kind[i] == 2 { kind[i] = 0 }
            for q in c {
                a.append(q.0)
                b.append(q.1)
            }
        }
        first.append(Int32(a.count))
    }
    /// is there pavement at p? nil where nothing is known
    @inline(__always) func up(_ p: V2) -> Bool? {
        let q = (p - lo) / Curbs.s
        if q.x < 0 || q.y < 0 || q.x >= Float(w) || q.y >= Float(h) { return nil }
        let x = Int(q.x), y = Int(q.y), i = y * w + x, k = kind[i]
        var j = Int(first[i])
        let e = Int(first[i + 1])
        if j == e { return k == 2 ? nil : k == 1 }
        // from the corner of the square to p: every kerb on the way changes it
        let o = lo + V2(Float(x), Float(y)) * Curbs.s, d = p - o
        var on = k == 1
        while j < e {
            let u = a[j] - o, v = b[j] - o
            j += 1
            if (cross2(d, u) > 0) != (cross2(d, v) > 0) {
                let f = v - u, z = cross2(d, f)
                if z != 0 {
                    let t = cross2(u, f) / z
                    if t > 0 && t <= 1 { on.toggle() }
                }
            }
        }
        return on
    }
}

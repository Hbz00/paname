import simd
import Foundation

/// Open edges in what people wear: found by welding a mesh by position and looking for edges that only one triangle has.
enum Seams {
    /// one line of open edges, in order as far as it goes
    struct Line { var p: [Int], closed: Bool }
    /// number of the place every corner lies at
    static func weld(_ p: [V3], _ fine: Float = 8000) -> (at: [Int], n: Int) {
        var ix: [SIMD3<Int32>: Int] = [:]
        let w = p.map { q -> Int in
            let k = SIMD3<Int32>(Int32((q.x * fine).rounded()), Int32((q.y * fine).rounded()), Int32((q.z * fine).rounded()))
            if let i = ix[k] { return i }
            ix[k] = ix.count
            return ix.count - 1
        }
        return (w, ix.count)
    }
    /// the open lines of some triangles, walked with their cloth on the left. `tri` are corners, `w` their places
    static func lines(_ tri: [UInt32], _ w: [Int]) -> [Line] {
        var used: [SIMD2<Int>: Int] = [:]
        for t in stride(from: 0, to: tri.count, by: 3) {
            let q = (0..<3).map { w[Int(tri[t + $0])] }
            if q[0] == q[1] || q[1] == q[2] || q[0] == q[2] { continue }
            for j in 0..<3 {
                let a = q[j], b = q[(j + 1) % 3]
                used[SIMD2(min(a, b), max(a, b)), default: 0] += 1
            }
        }
        var next: [Int: [Int]] = [:]
        for t in stride(from: 0, to: tri.count, by: 3) {
            let q = (0..<3).map { Int(tri[t + $0]) }
            if w[q[0]] == w[q[1]] || w[q[1]] == w[q[2]] || w[q[0]] == w[q[2]] { continue }
            for j in 0..<3 {
                let a = q[j], b = q[(j + 1) % 3]
                if used[SIMD2(min(w[a], w[b]), max(w[a], w[b]))] == 1 { next[w[a], default: []].append(b) }
            }
        }
        var o: [Line] = []
        for s in next.keys.sorted() {
            while next[s] != nil {
                var path = [Int](), was = [s: 0], a = s
                while var q = next[a], let b = q.popLast() {
                    next[a] = q.isEmpty ? nil : q
                    path.append(b)
                    a = w[b]
                    if let i = was[a] {
                        o.append(Line(p: Array(path[i...]), closed: true))
                        for e in path[i...] where w[e] != a { was[w[e]] = nil }
                        path.removeSubrange(i...)
                        if path.isEmpty { break }
                    } else {
                        was[a] = path.count
                    }
                }
                if !path.isEmpty { o.append(Line(p: path, closed: false)) }
            }
        }
        return o
    }
    /// the corners and triangles of one distance version, sorted by kind and sort
    static func parts(_ g: Geo) -> (p: [V3], by: [UInt32: [UInt32]], cut: [Bool], tied: [Bool]) {
        let v = (g.vb.contents() + g.vo).bindMemory(to: PV.self, capacity: g.vn), ix = g.order(g.opaque)
        var by: [UInt32: [UInt32]] = [:]
        for t in stride(from: 0, to: ix.count, by: 3) {
            let z = v[Int(ix[t])].aux >> 24
            by[z >> 4 == 0 ? 0 : z, default: []] += ix[t..<(t + 3)]
        }
        return (
            (0..<g.vn).map { V3(v[$0].px, v[$0].py, v[$0].pz) }, by, (0..<g.vn).map { v[$0].aux >> 16 & 255 == 153 },
            (0..<g.vn).map { v[$0].aux >> 24 == 6 }
        )
    }
    /// length, enclosed area and middle of a line
    static func size(_ q: Line, _ p: [V3]) -> (long: Float, area: Float, mid: V3) {
        let P = q.p.map { p[$0] }
        var L: Float = 0, A = V3(0, 0, 0), m = A
        for i in P.indices {
            m += P[i] / Float(P.count)
            let e = P[(i + 1) % P.count]
            if i + 1 < P.count || q.closed { L += simd_distance(P[i], e) }
            A += simd_cross(P[i] - P[0], e - P[0]) / 2
        }
        return (L, simd_length(A), m)
    }
    /// everybody's clothes and shoes, near and at middle distance: no tear in scanned cloth (an opening that is long and narrow; neck, cuffs and hems are round; where cloth was cut away it lies under other cloth), and nothing open under a shoe
    static func check(_ ws: [Persona]) -> [(Bool, String)] {
        Cast.shared?.prepare(ws)
        var torn: [String] = [], bare: [String] = []
        for w in ws {
            guard let n = Body(w)?.node else { continue }
            for l in 0..<2 {
                guard let g = l == 0 ? n.geometry : n.lods[l - 1].1 else { continue }
                let (p, by, cut, tied) = parts(g), W = weld(p).at
                for q in lines(by[0] ?? [], W) {
                    let s = size(q, p)
                    if s.area > 0.2e-4 && s.long > 0.02 && (0.0006...0.008).contains(2 * s.area / s.long),
                        q.p.filter({ tied[$0] }).count * 2 < q.p.count /* belts and ties are open strips */,
                        !q.p.contains(where: { cut[$0] })
                    {
                        torn.append(
                            String(
                                format: "%@ %d: %.1f x %.0f mm at %.2f %.2f %.2f", w.name, l, 2 * s.area / s.long * 1000, s.long * 500,
                                s.mid.x, s.mid.y, s.mid.z))
                    }
                }
                let low = by.filter { [0, 4, 5].contains($0.key >> 4) }.flatMap(\.value)
                var k = 0
                for q in lines(low, W) {
                    for e in q.p.indices where e + 1 < q.p.count || q.closed {
                        if max(p[q.p[e]].y, p[q.p[(e + 1) % q.p.count]].y) < 0.018 { k += 1 }
                    }
                }
                if k > 0 { bare.append("\(w.name) \(l): \(k)") }
            }
        }
        return [
            (
                torn.isEmpty,
                "no tear in the scanned clothes of \(ws.count) people: \(torn.count)" + torn.prefix(12).map { "; " + $0 }.joined()
            ),
            (bare.isEmpty, "every shoe is closed underneath: \(bare.count) with open edges" + bare.prefix(12).map { "; " + $0 }.joined())
        ]
    }
}

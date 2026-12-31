import Foundation
import simd

/// Where the town ends. The last squares get a wall on their outer side; beyond it squares of the same town stand once more, moved there, so that streets, roofs and skyline go on.
/// Nobody gets there: they are only scenery, and they are never offered as a place on the map. Plain Swift, no graphics.
struct TownEdge {
    struct Sides: OptionSet {
        let rawValue: Int
        static let west = Sides(rawValue: 1), east = Sides(rawValue: 2), north = Sides(rawValue: 4), south = Sides(rawValue: 8)
    }
    /// for each kind of piece in the loader, how many squares beyond the wall it is made: near squares, their fronts, far squares
    let rows: [Int]
    static let wall: Float = 3.2, thick: Float = 0.45
    private(set) var out: [Int: Int] = [:]
    let at: [(Int, Int)], lo: (Int, Int), n: (Int, Int)
    private let inside: Set<Int>
    init(_ f: PlanFile, rows r: [Int] = [2, 1, 11]) {
        rows = r
        at = f.places
        inside = Set(f.index.keys)
        let xs = at.map(\.0), zs = at.map(\.1)
        lo = (xs.min() ?? 0, zs.min() ?? 0)
        n = ((xs.max() ?? 0) - lo.0 + 1, (zs.max() ?? 0) - lo.1 + 1)
        // squares round the town, by how many steps they are away from it
        var front = at
        for k in 1...rows.max()! {
            var next: [(Int, Int)] = []
            for (x, z) in front {
                for j in -1...1 {
                    for i in -1...1 where i != 0 || j != 0 {
                        let q = PlanFile.key(x + i, z + j)
                        if !inside.contains(q) && out[q] == nil {
                            out[q] = k
                            next.append((x + i, z + j))
                        }
                    }
                }
            }
            front = next
        }
    }
    func has(_ x: Int, _ z: Int) -> Bool { inside.contains(PlanFile.key(x, z)) }
    /// does a kind of piece also stand at this place beyond the wall?
    func scenery(_ layer: Int, _ x: Int, _ z: Int) -> Bool {
        // fronts and yards go by quarters of a square; what belongs to a square, its paint and its light, is wherever the square is
        let quarter = layer == 1 || layer == 3, h = quarter ? (x >> 1, z >> 1) : (x, z)
        return (out[PlanFile.key(h.0, h.1)] ?? 99) <= rows[quarter ? 1 : (layer == 2 ? 2 : 0)]
    }
    /// which square of the town stands there: the one a whole town further on, or any other where the town has a gap
    func source(_ x: Int, _ z: Int) -> (Int, Int) {
        func m(_ v: Int, _ l: Int, _ c: Int) -> Int {
            let r = (v - l) % c
            return l + (r < 0 ? r + c : r)
        }
        let q = (m(x, lo.0, n.0), m(z, lo.1, n.1))
        return has(q.0, q.1) ? q : at[abs(x &* 7919 &+ z &* 104_729) % at.count]
    }
    func sides(_ x: Int, _ z: Int) -> Sides {
        var s: Sides = []
        if !has(x, z) { return s }
        if !has(x - 1, z) { s.insert(.west) }
        if !has(x + 1, z) { s.insert(.east) }
        if !has(x, z - 1) { s.insert(.north) }
        if !has(x, z + 1) { s.insert(.south) }
        return s
    }

    /// a square moved to another place, onto the ground there (`ground`: height in cm at the points of the 16 m grid); every house keeps its height over the ground
    static func moved(_ t: PlanTile, _ x: Int, _ z: Int, _ ground: (Int, Int) -> Int) -> PlanTile {
        let d = MM((x - t.x) * PlanTile.size, (z - t.z) * PlanTile.size)
        var o = PlanTile(x: x, z: z)
        o.heights.reserveCapacity(289)
        for j in 0..<PlanTile.side {
            for i in 0..<PlanTile.side { o.heights.append(ground(x * (PlanTile.side - 1) + i, z * (PlanTile.side - 1) + j)) }
        }
        func r(_ q: [[MM]]) -> [[MM]] { q.map { $0.map { $0 + d } } }
        o.areas = t.areas.map {
            var a = $0
            a.rings = r(a.rings)
            return a
        }
        o.items = t.items.map {
            var i = $0
            i.p = i.p + d
            return i
        }
        o.houses = t.houses.map {
            var h = $0
            if h.home {
                let q = h.rings[0], c = q.reduce(MM(0, 0), +), m = MM(c.x / q.count, c.y / q.count),
                    up = Int((PlanTile.height(o.heights, o.lo, m + d) - PlanTile.height(t.heights, t.lo, m)).rounded())
                h.base += up
                h.sides = h.sides.map {
                    $0.map {
                        var s = $0
                        if s.kind == .party { s.to += up }
                        return s
                    }
                }
            }
            h.rings = r(h.rings)
            return h
        }
        return o
    }

    /// the nearest place inside the town for a circle of radius r whose middle has got out of it; nil when it is inside
    func back(_ p: SIMD2<Float>, _ r: Float) -> SIMD2<Float>? {
        let x = Int((p.x / 256).rounded(.down)), z = Int((p.y / 256).rounded(.down))
        if has(x, z) { return nil }
        let g = TownEdge.thick + r
        var best: SIMD2<Float>? = nil, bd = Float.infinity
        func look(_ i: Int, _ j: Int) {
            let a = SIMD2(Float(i), Float(j)) * 256, s = sides(i, j),
                l = SIMD2(a.x + (s.contains(.west) ? g : 0.01), a.y + (s.contains(.north) ? g : 0.01)),
                h = SIMD2(a.x + 256 - (s.contains(.east) ? g : 0.01), a.y + 256 - (s.contains(.south) ? g : 0.01)),
                q = SIMD2(min(max(p.x, l.x), h.x), min(max(p.y, l.y), h.y)), d = ((q - p) * (q - p)).sum()
            if d < bd {
                bd = d
                best = q
            }
        }
        for j in -1...1 { for i in -1...1 where has(x + i, z + j) { look(x + i, z + j) } }
        if best == nil { for (i, j) in at { look(i, j) } }
        return best
    }
    /// ground heights for the gaps of a town that is no full rectangle: the nearest known ones, smoothed
    static func fill(_ h: inout [Float], _ known: [Bool], _ w: Int, _ n: Int) {
        if !known.contains(false) { return }
        var done = known, edge = known.indices.filter { known[$0] }
        while !edge.isEmpty {
            var next: [Int] = []
            for k in edge {
                let x = k % w, y = k / w
                for (a, b) in [(x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)] where a >= 0 && b >= 0 && a < w && b < n {
                    let q = b * w + a
                    if !done[q] {
                        done[q] = true
                        h[q] = h[k]
                        next.append(q)
                    }
                }
            }
            edge = next
        }
        for _ in 0..<40 {
            let o = h
            for y in 0..<n {
                for x in 0..<w where !known[y * w + x] {
                    let k = y * w + x
                    h[k] =
                        (o[y * w + max(x - 1, 0)] + o[y * w + min(x + 1, w - 1)] + o[max(y - 1, 0) * w + x] + o[min(y + 1, n - 1) * w + x])
                        / 4
                }
            }
        }
    }
}

extension TownEdge {
    /// A block can straddle a bend even when every corner is outside. Keep the
    /// cut segments, including the backs of houses, in small neighbourhoods.
    final class Outline {
        struct Cut {
            let a: V2, b: V2, kind: Ground
        }
        private var cells: [Int: [Cut]] = [:]
        private var tiles: [Int: TownLay]

        init(_ lays: [TownLay]) {
            tiles = Dictionary(uniqueKeysWithValues: lays.map { (PlanFile.key($0.x, $0.z), $0) })
        }

        // A bridge extension covers open river. Its cut only appears on the finished sheet.
        func use(_ finished: [Int: TownLay]) {
            tiles = finished
            for l in finished.values where l.low.count > 0 {
                let t = l.top, o = V2(Float(l.x), Float(l.z)) * 256
                func known(_ i: Int) -> Bool {
                    let a = Int(t.area[i])
                    return l.real.indices.contains(a) && l.real[a]
                }
                for i in 0..<t.count where t.kind[i] != .open && t.kind[i] != .house && known(i) {
                    for e in 0..<3 {
                        let j = Int(t.nb[i * 3 + e])
                        if j < 0 || t.kind[j] == .none || t.kind[j] == .open || known(j) { continue }
                        add(t.p(i, e) + o, t.p(i, (e + 1) % 3) + o, t.kind[i])
                    }
                }
            }
        }

        func contains(_ p: V2) -> Bool {
            let x = Int(floor(p.x / 256)), z = Int(floor(p.y / 256))
            guard let l = tiles[PlanFile.key(x, z)] else { return false }
            guard let i = l.top.find(p - V2(Float(x), Float(z)) * 256) else { return false }
            let a = Int(l.top.area[i])
            return l.real.indices.contains(a) && l.real[a]
        }

        private func visit(_ a: V2, _ b: V2, _ body: (Int) -> Bool) -> Bool {
            for x in Int(floor(a.x / 32))...Int(floor(b.x / 32)) {
                for z in Int(floor(a.y / 32))...Int(floor(b.y / 32)) {
                    if body(PlanFile.key(x, z)) { return true }
                }
            }
            return false
        }

        func add(_ a: V2, _ b: V2, _ k: Ground) {
            if dist(a, b) > 6 {
                let mid = (a + b) / 2
                add(a, mid, k)
                add(mid, b, k)
                return
            }
            let cut = Cut(a: a, b: b, kind: k)
            _ = visit(simd_min(a, b), simd_max(a, b)) {
                cells[$0, default: []].append(cut)
                return false
            }
        }

        func touches(_ lo: V2, _ hi: V2) -> Bool {
            contains((lo + hi) / 2) || crosses(lo, hi)
        }

        func crosses(_ lo: V2, _ hi: V2) -> Bool {
            return visit(lo, hi) { i in
                guard let cuts = cells[i] else { return false }
                for c in cuts {
                    let a = simd_min(c.a, c.b), b = simd_max(c.a, c.b)
                    if a.x <= hi.x && a.y <= hi.y && b.x >= lo.x && b.y >= lo.y { return true }
                }
                return false
            }
        }

        /// A last safeguard at a seam if the neighbouring square is still loading.
        func back(_ p: V2, _ r: Float) -> V2? {
            guard !contains(p) else { return nil }
            var best: V2?, near = r + 2
            _ = visit(p - near, p + near) { i in
                for c in cells[i] ?? [] where c.kind != .house && c.kind != .open {
                    let q = closestOnSeg(c.a, c.b, p).0, d = dist(p, q)
                    if d >= near { continue }
                    let inside = q + perp(norm(c.b - c.a)) * (r + 0.01)
                    if contains(inside) {
                        near = d
                        best = inside
                    }
                }
                return false
            }
            return best
        }
    }
}

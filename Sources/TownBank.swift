import Foundation
import simd

/// The river bank of a real town. The survey's grid of heights blurs the quay with the wall and the ramps beside it: here every quay gets back its level surface, a little higher towards the wall.
/// It is one floor of setts laid along the river, and what belongs to it stands there: bollards, rings, ladders, moored boats, benches with their backs to the wall.
struct TownBank {
    private struct Edge { var a: V2, b: V2, y: Float }
    private var edges: [Edge] = [], grid: [Int: [Int]] = [:], wet: [Int: Float] = [:], way: [Int: V2] = [:]
    /// an even way from the quay up to the street: where it starts, which way it climbs, its length and the heights of both ends
    private struct Ramp {
        var o: V2, d: V2, long: Float, y0: Float, y1: Float
        func y(_ p: V2) -> Float { mix(y0, y1, clampf(simd_dot(p - o, d) / long, 0, 1)) }
    }
    private var ramps: [Int: Ramp] = [:]
    private(set) var climbs = 0
    /// which way the river runs beside every area of the bank
    func along(_ id: Int) -> V2 { way[id] ?? V2(1, 0) }

    init(_ all: [(PlanTile, TownLay)]) {
        var mid: [Int: (V2, Float)] = [:], dir: [Int: V2] = [:]
        for (t, l) in all where l.low.count > 0 {
            let L = l.low, o = V2(Float(l.x), Float(l.z)) * 256
            for k in 0..<L.count where L.kind[k] != .water && Int(L.area[k]) < t.areas.count {
                let id = t.areas[Int(L.area[k])].id, c = (L.p(k, 0) + L.p(k, 1) + L.p(k, 2)) / 3 + o,
                    s = cross2(L.p(k, 1) - L.p(k, 0), L.p(k, 2) - L.p(k, 0))
                let m = mid[id] ?? (V2(0, 0), 0)
                mid[id] = (m.0 + c * s, m.1 + s)
                for e in 0..<3 {
                    let n = Int(L.nb[k * 3 + e])
                    if n < 0 || L.kind[n] != .water { continue }
                    let a = L.p(k, e) + o, b = L.p(k, (e + 1) % 3) + o, y = (L.y[k * 3 + e] + L.y[k * 3 + (e + 1) % 3]) / 2, d = b - a,
                        len = simd_length(d)
                    if len < 0.05 { continue }
                    if L.kind[k] != .stairs && L.kind[k] != .gardenSteps {
                        edges.append(Edge(a: a, b: b, y: y))
                        wet[id, default: 0] += len
                    }
                    var v = dir[id] ?? V2(0, 0)
                    v += simd_dot(v, d) < 0 ? -d : d
                    dir[id] = v
                }
            }
        }
        for (i, e) in edges.enumerated() {
            let n = max(1, Int(dist(e.a, e.b) / 8))
            var seen = Set<Int>()
            for k in 0...n {
                let c = City.key(mix2(e.a, e.b, Float(k) / Float(n)), 16)
                if seen.insert(c).inserted { grid[c, default: []].append(i) }
            }
        }
        for (id, v) in dir { way[id] = norm(v) }
        let known = dir.keys.sorted().compactMap { k in mid[k].map { (k, $0.0 / max($0.1, 1e-3)) } }
        for (id, m) in mid where way[id] == nil {
            let c = m.0 / max(m.1, 1e-3)
            if let q = known.min(by: { dist($0.1, c) < dist($1.1, c) }) { way[id] = way[q.0] }
        }
        climb(all.map(\.0))
    }

    private static func at(_ m: MM) -> V2 { V2(Float(Double(m.x) / 1000), Float(Double(m.y) / 1000)) }
    /// finds the ramps. The survey's grid drags their edges down to the quay and their upper end down the wall: a ramp gets one even slope from its foot to the street, level from side to side, and a landing at the top
    private mutating func climb(_ all: [PlanTile]) {
        var dry: [Int: PlanArea] = [:]
        for t in all {
            for a in t.areas
            where a.level < 0 && [.quay, .road, .walk].contains(a.kind) && (wet[a.id] ?? 0) <= 8 && a.y.count == a.rings.count {
                let y = a.y.joined()
                if (y.max() ?? 0) - (y.min() ?? 0) > 180 { dry[a.id] = a }
            }
        }
        // parts of one ramp share corners
        var of: [Int: Int] = [:], first: [MM: Int] = [:]
        func root(_ i: Int) -> Int {
            var i = i
            while let q = of[i], q != i { i = q }
            return i
        }
        for id in dry.keys.sorted() {
            of[id] = id
            for m in dry[id]!.rings.joined() {
                if let q = first[m] {
                    let a = root(q), b = root(id)
                    of[max(a, b)] = min(a, b)
                } else {
                    first[m] = id
                }
            }
        }
        for (_, ids) in Dictionary(grouping: dry.keys.sorted(), by: { root($0) }).sorted(by: { $0.key < $1.key }) {
            let pts = ids.flatMap { id in zip(dry[id]!.rings.joined(), dry[id]!.y.joined()).map { (TownBank.at($0.0), Float($0.1) / 100) } }
            var mid = V2(0, 0)
            for q in pts { mid += q.0 }
            mid /= Float(pts.count)
            var xx: Float = 0, xz: Float = 0, zz: Float = 0
            for q in pts {
                let v = q.0 - mid
                xx += v.x * v.x
                xz += v.x * v.y
                zz += v.y * v.y
            }
            let an = 0.5 * atan2f(2 * xz, xx - zz)
            var d = V2(cosf(an), sinf(an))
            let top = pts.max { $0.1 < $1.1 }!
            if simd_dot(top.0 - mid, d) < 0 { d = -d }
            let s = pts.map { simd_dot($0.0 - mid, d) }, s0 = s.min()!, s1 = simd_dot(top.0 - mid, d), long = s1 - s0
            if long < 20 || s.max()! - s1 > long * 0.3 { continue }
            // the highest corner of every eighth of the way: on a ramp these lie on one line
            var high = [Float](repeating: -1, count: 9)
            for (i, q) in pts.enumerated() where s[i] <= s1 + 0.01 {
                let k = min(8, Int((s[i] - s0) / long * 8.999))
                high[k] = max(high[k], q.1)
            }
            let foot = zip(s, pts).filter { $0.0 < s0 + 2 }.map(\.1.1).sorted(), y0 = foot[foot.count / 2],
                off = high.indices.filter { high[$0] > 0 }.map { abs(high[$0] - mix(y0, top.1, (Float($0) + 0.5) / 9)) }.max() ?? 9
            let slope = (top.1 - y0) / long
            if slope < 0.02 || slope > 0.14 || off > 0.9 { continue }
            let o = mid + d * s0, q = Ramp(o: o, d: d, long: long, y0: level(o).map { abs($0 - y0) < 0.7 ? $0 : y0 } ?? y0, y1: top.1)
            climbs += 1
            for id in ids { ramps[id] = q }
        }
    }

    /// Only the lower quays border the river. Garden ponds are at street level.
    func shore(_ p: V2) -> V2? {
        var best: Float = 45 * 45, point: V2?
        let cell = City.key(p, 16)
        for i in -4...4 {
            for j in -4...4 {
                for k in grid[cell + i * 20000 + j] ?? [] {
                    let edge = edges[k], q = closestOnSeg(edge.a, edge.b, p).0, d = simd_distance_squared(q, p)
                    if d < best {
                        best = d
                        point = q
                    }
                }
            }
        }
        return point
    }

    /// the level of the quay at a place: that of its edge near by, rising two centimetres a metre away from the water. nil far from any
    private func level(_ p: V2) -> Float? {
        var near: [(y: Float, w: Float)] = [], sum: Float = 0, least: Float = 1e9
        let c = (Int(floor(p.x / 16)), Int(floor(p.y / 16)))
        var seen = Set<Int>()
        for i in -2...2 {
            for j in -2...2 {
                for k in grid[City.key(V2(Float(c.0 + i), Float(c.1 + j)) * 16 + 8, 16)] ?? [] where seen.insert(k).inserted {
                    let e = edges[k], d = e.b - e.a, L = simd_length(d), s = clampf(simd_dot(p - e.a, d) / (L * L), 0, 1),
                        r = dist(p, e.a + d * s)
                    if r > 34 { continue }
                    least = min(least, r)
                    let w = L * exp(-r / 6) / (r + 1)
                    near.append((e.y, w))
                    sum += w
                }
            }
        }
        if near.isEmpty { return nil }
        near.sort { $0.y < $1.y }
        var run: Float = 0
        for q in near {
            run += q.w
            if run >= sum * 0.42 { return q.y + 0.04 + least * 0.02 }
        }
        return near.last!.y
    }

    /// brings the quays of a square down to their level. Stairs and ramps that end on them come along at their foot; where a ramp climbs beside a quay a wall is left between the two
    func flat(_ t: inout PlanTile) -> Int {
        var moved: [MM: (Int, Int)] = [:], n = 0
        for k in t.areas.indices {
            if let q = ramps[t.areas[k].id] {
                for r in t.areas[k].rings.indices {
                    for i in t.areas[k].rings[r].indices {
                        t.areas[k].y[r][i] = Int((q.y(TownBank.at(t.areas[k].rings[r][i])) * 100).rounded())
                    }
                }
            }
        }
        for k in t.areas.indices
        where t.areas[k].level < 0 && ![.water, .stairs, .gardenSteps, .lawn, .hedge, .flowerBed, .cemetery].contains(t.areas[k].kind)
            && (wet[t.areas[k].id] ?? 0) > 8
        {
            let a = t.areas[k]
            for r in a.rings.indices where r < a.y.count && a.y[r].count == a.rings[r].count {
                for i in a.rings[r].indices {
                    let m = a.rings[r][i], p = V2(Float(Double(m.x) / 1000), Float(Double(m.y) / 1000))
                    guard let h = level(p) else { continue }
                    let y = Int((h * 100).rounded())
                    if a.y[r][i] > y + 2 {
                        moved[m] = (a.y[r][i], y)
                        t.areas[k].y[r][i] = y
                        n += 1
                    }
                }
            }
        }
        if moved.isEmpty { return 0 }
        for k in t.areas.indices
        where t.areas[k].level < 0 && t.areas[k].kind != .water && ramps[t.areas[k].id] == nil
            && !((wet[t.areas[k].id] ?? 0) > 8 && t.areas[k].kind != .stairs && t.areas[k].kind != .gardenSteps)
        {
            let a = t.areas[k]
            for r in a.rings.indices where r < a.y.count && a.y[r].count == a.rings[r].count {
                let foot = (a.y[r].min() ?? 0) + 30
                for i in a.rings[r].indices {
                    let y = a.y[r][i]
                    if let q = moved[a.rings[r][i]], abs(q.0 - y) < 20, y <= foot || q.0 - q.1 < 25 { t.areas[k].y[r][i] = q.1 }
                }
            }
        }
        // two floors of the bank that meet within a hand's breadth of each other meet at one height
        var at: [MM: [(Int, Int, Int)]] = [:]
        for k in t.areas.indices
        where t.areas[k].level < 0 && ![.water, .stairs, .gardenSteps, .lawn, .hedge, .flowerBed, .cemetery].contains(t.areas[k].kind) {
            let a = t.areas[k]
            for r in a.rings.indices where r < a.y.count && a.y[r].count == a.rings[r].count {
                for i in a.rings[r].indices { at[a.rings[r][i], default: []].append((k, r, i)) }
            }
        }
        for (_, q) in at where q.count > 1 {
            let y = q.map { t.areas[$0.0].y[$0.1][$0.2] }, lo = y.min()!, hi = y.max()!
            if hi > lo, hi - lo < 22 { for c in q { t.areas[c.0].y[c.1][c.2] = lo } }
        }
        return n
    }

    // MARK: what stands on it
    struct Thing {
        enum Kind { case ring, ladder, bollard, bench, barge, house, launch, gangway, rope }
        var kind: Kind, p: V3, yaw: Float, size: Float = 1, to: V3? = nil
    }
    /// everything along the water of one square, in its own metres. The same list every time it is asked for
    static func things(_ l: TownLay) -> [Thing] {
        let L = l.low
        if L.count == 0 || !l.measured { return [] }
        var out: [Thing] = [], next: [Int32: (Int32, V2, V2, Float, Float)] = [:], from = Set<Int32>()
        for t in 0..<L.count where L.kind[t] == .quay || L.kind[t] == .walk || L.kind[t] == .road {
            if !l.real[Int(L.area[t])] { continue }
            for e in 0..<3 {
                let n = Int(L.nb[t * 3 + e])
                if n < 0 || L.kind[n] != .water { continue }
                let a = L.tri[t * 3 + e], b = L.tri[t * 3 + (e + 1) % 3]
                next[a] = (b, L.p(t, e), L.p(t, (e + 1) % 3), L.y[t * 3 + e], L.y[t * 3 + (e + 1) % 3])
                from.insert(b)
            }
        }
        func water(_ p: V2) -> Float? { L.find(p).flatMap { L.kind[$0] == .water ? L.level(L.y, $0, p) : nil } }
        func sky(_ p: V2) -> Bool {
            guard let t = l.top.find(p) else { return false }
            return !l.top.under[t] || l.top.kind[t] == .open
        }
        func quay(_ p: V2) -> Float? { L.find(p).flatMap { [.quay, .walk, .road].contains(L.kind[$0]) ? L.level(L.y, $0, p) : nil } }
        // straight stretches of the edge: the quay lies to the right of the way a → b as the triangle is wound, the water on the other side
        var runs: [(V2, V2, Float, Float)] = []
        var left = next
        let starts = next.keys.filter { !from.contains($0) }.sorted() + next.keys.sorted()
        for s in starts {
            var k = s, now: (V2, V2, Float, Float)? = nil
            while let q = left.removeValue(forKey: k) {
                if let r = now, dist(r.1, q.1) < 0.01, simd_dot(norm(r.1 - r.0), norm(q.2 - q.1)) > 0.9985 {
                    now = (r.0, q.2, r.2, q.4)
                } else {
                    if let r = now { runs.append(r) }
                    now = (q.1, q.2, q.3, q.4)
                }
                k = q.0
            }
            if let r = now { runs.append(r) }
        }
        for (n, r) in runs.enumerated() {
            let len = dist(r.0, r.1)
            if len < 5 { continue }
            let u = norm(r.1 - r.0), side = perp(u), test = (r.0 + r.1) / 2, sea: V2 = water(test - side * 0.6) != nil ? -side : side,
                yaw = headingOf(sea)
            var d = RNG(UInt64(abs(r.0.x * 13 + r.0.y * 7 + Float(l.x * 31 + l.z * 17)) * 10) &+ UInt64(n))
            if water(test + sea * 0.6) == nil { continue }
            func at(_ s: Float) -> (V2, Float) { (r.0 + u * s, mix(r.2, r.3, s / len)) }
            func level(_ s: Float) -> Bool {
                let (p, y) = at(s)
                return y - (water(p + sea * 0.5) ?? 99) > 0.7 && y - (water(p + sea * 0.5) ?? 99) < 5
            }
            var s = d.r(2, 9)
            while s < len - 1 {
                if level(s) {
                    let (p, y) = at(s)
                    out.append(Thing(kind: .ring, p: v3(p, y - 0.62), yaw: yaw))
                    if let h = quay(p - sea * 0.85), sky(p - sea * 0.85) {
                        out.append(Thing(kind: .bollard, p: v3(p - sea * 0.85, h), yaw: yaw))
                    }
                }
                s += d.r(13, 19)
            }
            s = d.r(9, 26)
            while s < len - 1 {
                if level(s) {
                    let (p, y) = at(s), w = water(p + sea * 0.5)!
                    out.append(Thing(kind: .ladder, p: v3(p, w - 0.5), yaw: yaw, size: y + 0.02 - w + 0.5))
                }
                s += d.r(38, 60)
            }
            // boats lie in the open, never under a bridge, nor where the river is narrow
            s = d.r(3, 12)
            while s < len - 12 {
                let kind: Thing.Kind = d.chance(0.22) ? .launch : (d.chance(0.5) ? .house : .barge),
                    half: Float = kind == .launch ? 4.4 : (kind == .house ? 12.6 : 15.2), beam: Float = kind == .launch ? 1.25 : 2.35,
                    off = beam + 0.55
                if s + half * 2 > len - 1.5 {
                    s += 9
                    continue
                }
                let c = s + half, (p, y) = at(c)
                let m = p + sea * off
                let
                    free = stride(from: -half - 3, through: half + 3, by: 2).allSatisfy { a in
                        [Float(0.4), off, off + beam + 7].allSatisfy { b in
                            let q = p + u * a + sea * b
                            return min(q.x, q.y) > 1 && max(q.x, q.y) < 255 && (water(q) != nil || b < 1 && abs(a) > half) && sky(q)
                        }
                    }, w = water(m) ?? 0
                if !free || !level(c) || d.chance(0.12) {
                    s += 7
                    continue
                }
                let flip = d.chance(0.5), z = flip ? -u : u
                out.append(Thing(kind: kind, p: v3(m, w), yaw: headingOf(z), size: d.f()))
                // two ropes to the shore, and a plank for those who live on it
                for e in [Float(-1), 1] {
                    let b = p + u * (half - 1.4) * e + sea * (off - beam * 0.62), q = p + u * (half + 1.6) * e - sea * 0.30
                    if let h = quay(q) {
                        out.append(Thing(kind: .rope, p: v3(b, w + (kind == .launch ? 0.72 : 1.32)), yaw: 0, to: v3(q, h + 0.03)))
                        out.append(Thing(kind: .bollard, p: v3(q, h), yaw: yaw, size: 0.8))
                    }
                }
                if kind != .launch {
                    let g = p + u * half * (flip ? 0.42 : -0.42)
                    if let h = quay(g - sea * 1.0) {
                        out.append(
                            Thing(kind: .gangway, p: v3(g + sea * (off - beam + 0.35), w + 1.02), yaw: yaw, to: v3(g - sea * 1.0, h + 0.02))
                        )
                    }
                }
                _ = y
                s += half * 2 + d.r(6, 26)
            }
            // benches with their backs to the wall look over the water
            s = d.r(5, 16)
            while s < len - 3 {
                let (p, _) = at(s)
                for back in [Float(7.5), 6, 4.5, 3.2] {
                    let q = p - sea * back
                    guard let h = quay(q), sky(q), L.find(q).map({ L.kind[$0] != .road }) ?? false,
                        [V2(1.2, 0), V2(-1.2, 0), V2(0, 1), V2(0, -1.4)].allSatisfy({
                            let k = q + u * $0.x + sea * $0.y
                            return quay(k).map { abs($0 - h) < 0.12 } ?? false
                        })
                    else { continue }
                    out.append(Thing(kind: .bench, p: v3(q, h), yaw: yaw, size: d.f()))
                    break
                }
                s += d.r(11, 24)
            }
        }
        return out
    }

    // MARK: models. A boat lies along z with its bow at +z, y = 0 is the water
    static let rust = V3(0.085, 0.052, 0.036), cast = V3(0.040, 0.040, 0.038)
    static func ring(_ m: Mesh, _ l: Int) {
        m.box(V3(0, 0.02, 0.012), V3(0.20, 0.26, 0.024), .iron, rust)
        if l > 1 { return }
        m.tube(
            [V3(-0.045, 0.06, 0.01), V3(-0.03, 0.075, 0.075), V3(0.03, 0.075, 0.075), V3(0.045, 0.06, 0.01)], 0.017, .iron, rust,
            seg: l == 0 ? 8 : 4)
        let n = l == 0 ? 20 : 8
        m.tube(
            (0...n).map {
                let a = Float($0) / Float(n) * 2 * .pi
                return V3(sin(a) * 0.115, -0.052 + cos(a) * 0.115, 0.062)
            }, 0.014, .iron, rust * 1.2, seg: l == 0 ? 7 : 4)
    }
    /// one metre high; stretched to the height of the quay
    static func ladder(_ m: Mesh, _ l: Int) {
        for x in [Float(-0.21), 0.21] { m.box(V3(x, 0.5, 0.075), V3(0.045, 1.0, 0.018), .iron, rust) }
        if l > 1 { return }
        for k in 0..<11 {
            let y = (Float(k) + 0.4) / 11
            m.beam(V3(-0.21, y, 0.075), V3(0.21, y, 0.075), l == 0 ? 0.022 : 0.028, .iron, rust * 1.15)
        }
        for y in [Float(0.12), 0.52, 0.93] {
            for x in [Float(-0.21), 0.21] { m.box(V3(x, y, 0.034), V3(0.045, 0.015, 0.07), .iron, rust) }
        }
    }
    static func bollard(_ m: Mesh, _ l: Int) {
        let p: [V2] =
            l == 2
            ? [V2(0.16, 0), V2(0.12, 0.3), V2(0.17, 0.42), V2(0, 0.47)]
            : [
                V2(0.24, 0), V2(0.24, 0.03), V2(0.17, 0.05), V2(0.135, 0.10), V2(0.125, 0.27), V2(0.14, 0.31), V2(0.19, 0.345),
                V2(0.20, 0.39), V2(0.17, 0.435), V2(0.09, 0.465), V2(0, 0.47)
            ]
        m.lathe(.zero, p, [18, 9, 5][l], .iron, cast)
    }
    /// from (0, 0, 0) to (0, 0, 1), sagging in the middle by nine times its thickness; x and y are stretched to that
    static func rope(_ m: Mesh, _ l: Int) {
        let n = [14, 7, 3][l], k = [7, 4, 3][l]
        func P(_ i: Int, _ j: Int) -> (V3, V3) {
            let t = Float(i) / Float(n), a = Float(j) / Float(k) * 2 * .pi, o = V3(cos(a), sin(a), 0)
            return (o + V3(0, -36 * t * (1 - t), t), o)
        }
        for i in 0..<n {
            for j in 0..<k {
                let q = [P(i, j), P(i, j + 1), P(i + 1, j + 1), P(i + 1, j)],
                    id = q.map { m.add($0.0, $0.1, V2($0.0.z * 60, 0), V3(0.36, 0.31, 0.21)) }
                m.tri(id[0], id[1], id[2], .canvas)
                m.tri(id[0], id[2], id[3], .canvas)
            }
        }
    }
    static func gangway(_ m: Mesh, _ l: Int) {
        let w: Float = 0.42, c = V3(0.36, 0.37, 0.37)
        m.box(V3(0, 0, 0.5), V3(w * 2, 0.05, 1), .boards, V3(0.55, 0.47, 0.36))
        for x in [-w, w] {
            m.box(V3(x, 0.0, 0.5), V3(0.05, 0.11, 1), .iron, c)
            if l > 1 { continue }
            m.beam(V3(x, 0.98, 0), V3(x, 0.98, 1), 0.038, .iron, c)
            m.beam(V3(x, 0.52, 0), V3(x, 0.52, 1), 0.022, .iron, c)
            for k in 0..<4 {
                let z = Float(k) / 3 * 0.98 + 0.01
                m.beam(V3(x, 0, z), V3(x, 0.98, z), 0.030, .iron, c)
            }
        }
    }

    /// a cargo boat of the canals: long, low and black with a coloured band. `home`: someone lives on it, with a row of windows, flowers and bicycles; else its hatches are shut
    static func barge(_ m: Mesh, _ l: Int, home: Bool) {
        let half: Float = home ? 12.6 : 15.2, B: Float = 2.35, f = l == 0, n = [44, 22, 10][l]
        let black = home ? V3(0.020, 0.030, 0.052) : V3(0.022, 0.024, 0.026), band = home ? V3(0.55, 0.53, 0.47) : V3(0.24, 0.045, 0.035),
            deckC = home ? V3(0.20, 0.22, 0.21) : V3(0.16, 0.17, 0.165), white = V3(0.66, 0.64, 0.58)
        func beam(_ z: Float) -> Float {
            let bow = clampf((z - (half - 4.6)) / 4.6, 0, 1), stern = clampf((-z - (half - 3.0)) / 3.0, 0, 1)
            return max(0.10, B * sqrt(max(0, 1 - bow * bow * 0.985)) * (1 - 0.42 * stern * stern))
        }
        func sheer(_ z: Float) -> Float {
            let a = clampf((z - (half - 8)) / 8, 0, 1), b = clampf((-z - (half - 5)) / 5, 0, 1)
            return 0.92 + 0.62 * a * a + 0.26 * b * b
        }
        func rake(_ z: Float, _ y: Float) -> Float { z + clampf((z - (half - 2)) / 2, 0, 1) * (y - 0.9) * 0.42 }
        let zs: [Float] = (0...n).map { k in
            let t = Float(k) / Float(n) * 2 - 1
            return half * (t * 0.62 + t * t * t * 0.38)
        }
        // the sides: red below, wet and dark at the waterline, black, a rubbing strake, the band, the rail
        for s in [Float(-1), 1] {
            for k in 0..<n {
                let a = zs[k], b = zs[k + 1]
                func P(_ z: Float, _ y: Float, _ o: Float) -> V3 {
                    V3(s * max(0.02, beam(z) * (y < 0.2 ? 0.965 + y * 0.12 : 1) + o), y, rake(z, y))
                }
                let ha = sheer(a), hb = sheer(b),
                    rows: [(Float, Float, Float, Float, V3, Float)] = [
                        (-0.6, -0.6, 0.02, 0.02, V3(0.10, 0.028, 0.022), 0), (0.02, 0.02, 0.16, 0.16, V3(0.035, 0.040, 0.032), 0),
                        (0.16, 0.16, ha - 0.30, hb - 0.30, black, 0), (ha - 0.30, hb - 0.30, ha - 0.02, hb - 0.02, band, 0.012),
                        (ha - 0.02, hb - 0.02, ha + 0.26, hb + 0.26, black, 0)
                    ]
                for (y0a, y0b, y1a, y1b, c, o) in rows {
                    let q = [P(a, y0a, o), P(b, y0b, o), P(b, y1b, o), P(a, y1a, o)],
                        d = simd_normalize(V3(s, 0.02, -(beam(b) - beam(a)) / max(b - a, 1e-3)))
                    if s > 0 { m.quad(q[1], q[0], q[3], q[2], .trim, c, n: d) } else { m.quad(q[0], q[1], q[2], q[3], .trim, c, n: d) }
                }
                if l < 2 {
                    for (h0, h1, t, c) in [
                        (ha - 0.33, hb - 0.33, Float(0.075), black * 1.5), (ha + 0.27, hb + 0.27, Float(0.07), home ? white : black * 1.8)
                    ] { m.beam(P(a, h0, 0.02), P(b, h1, 0.02), t, .trim, c) }
                }
                // inside of the rail and half of the deck
                let i0 = P(a, ha, -0.07), i1 = P(b, hb, -0.07), t0 = P(a, ha + 0.26, -0.07), t1 = P(b, hb + 0.26, -0.07),
                    inn = V3(-s, 0, 0), c0 = V3(0, ha + 0.03, rake(a, ha)), c1 = V3(0, hb + 0.03, rake(b, hb))
                if s > 0 {
                    m.quad(i0, i1, t1, t0, .trim, black * 1.8, n: inn)
                    m.quad(i1, i0, c0, c1, .plain, deckC, n: V3(0, 1, 0))
                } else {
                    m.quad(i1, i0, t0, t1, .trim, black * 1.8, n: inn)
                    m.quad(i0, i1, c1, c0, .plain, deckC, n: V3(0, 1, 0))
                }
            }
        }
        do {
            let z = -half, w = beam(z), h = sheer(z)
            m.quad(V3(w, -0.6, z), V3(-w, -0.6, z), V3(-w, h + 0.26, z), V3(w, h + 0.26, z), .trim, black, n: V3(0, 0, -1))
        }
        // hold or home
        let z0 = -half + 6.2, z1 = half - (home ? 6.2 : 6.6), w: Float = home ? 1.72 : 1.78, y0: Float = 0.9,
            y1: Float = home ? 2.28 : 1.62, wall = home ? V3(0.60, 0.57, 0.49) : V3(0.075, 0.110, 0.085),
            top = home ? V3(0.30, 0.33, 0.32) : V3(0.052, 0.066, 0.058), mid = (z0 + z1) / 2, dz = z1 - z0
        m.box(V3(0, (y0 + y1) / 2, mid), V3(w * 2, y1 - y0, dz), .trim, wall)
        let arc: [V2] = [
            V2(-w - 0.10, y1), V2(-w - 0.10, y1 + 0.07), V2(-w * 0.62, y1 + 0.17), V2(0, y1 + 0.22), V2(w * 0.62, y1 + 0.17),
            V2(w + 0.10, y1 + 0.07), V2(w + 0.10, y1)
        ]
        for k in 1..<arc.count {
            let a = arc[k - 1], b = arc[k], d = simd_normalize(V3(-(b.y - a.y), b.x - a.x, 0))
            m.quad(V3(a.x, a.y, z1 + 0.12), V3(b.x, b.y, z1 + 0.12), V3(b.x, b.y, z0 - 0.12), V3(a.x, a.y, z0 - 0.12), .trim, top, n: d)
        }
        for (z, s) in [(z1 + 0.12, Float(1)), (z0 - 0.12, Float(-1))] {
            for k in 1..<(arc.count - 1) {
                let a = arc[0], b = arc[k], c = arc[k + 1]
                let i = [a, b, c].map { m.add(V3($0.x, $0.y, z), V3(0, 0, s), V2($0.x, $0.y), top * 0.9) }
                if s > 0 { m.tri(i[0], i[2], i[1], .trim) } else { m.tri(i[0], i[1], i[2], .trim) }
            }
        }
        if l < 2 {
            if home {
                let c = max(3, Int(dz / 1.55))
                for s in [Float(-1), 1] {
                    for k in 0..<c {
                        let z = z0 + (Float(k) + 0.5) * dz / Float(c), x = s * (w + 0.012), yy: Float = 1.72
                        m.box(V3(x, yy, z), V3(0.03, 0.60, 0.86), .trim, V3(0.14, 0.055, 0.035))
                        m.box(V3(x + s * 0.014, yy, z), V3(0.02, 0.48, 0.74), .glassWin, V3(0.030, 0.038, 0.042))
                        if f {
                            m.box(V3(x + s * 0.024, yy, z), V3(0.012, 0.48, 0.03), .trim, V3(0.14, 0.055, 0.035))
                            if k % 2 == 0 { m.box(V3(x + s * 0.004, yy, z + 0.27), V3(0.03, 0.44, 0.16), .cloth, V3(0.58, 0.50, 0.38)) }
                        }
                    }
                }
            } else {
                let c = Int(dz / 0.95)
                for k in 0...c {
                    let z = z0 + Float(k) * dz / Float(c)
                    for q in 1..<arc.count {
                        let a = arc[q - 1], b = arc[q]
                        m.beam(V3(a.x, a.y + 0.012, z), V3(b.x, b.y + 0.012, z), 0.06, .trim, top * 1.35)
                    }
                    if f { for s in [Float(-1), 1] { m.box(V3(s * (w + 0.02), 1.26, z), V3(0.05, 0.66, 0.07), .trim, wall * 1.3) } }
                }
            }
        }
        // wheelhouse with windows all round
        let c = V3(0, 0, -half + 4.3), hw: Float = 1.18, hd: Float = 1.05, g: Float = 1.02,
            wood = home ? V3(0.105, 0.050, 0.026) : V3(0.50, 0.48, 0.42)
        m.box(c + V3(0, g + 0.50, 0), V3(hw * 2, 1.02, hd * 2), .trim, wood)
        m.box(c + V3(0, g + 1.38, 0), V3(hw * 2 - 0.10, 0.80, hd * 2 - 0.10), .glassWin, V3(0.030, 0.038, 0.042))
        m.soft(c + V3(0, g + 1.86, 0), V3(hw + 0.20, 0.07, hd + 0.24), f ? 0.03 : 0, .trim, white)
        for x in [-hw, -hw / 3, hw / 3, hw] {
            for z in [-hd, hd] { m.box(c + V3(x * 0.98, g + 1.40, z * 0.98), V3(0.075, 0.86, 0.075), .trim, wood * 1.1) }
        }
        if l < 2 { for x in [-hw, hw] { m.box(c + V3(x * 0.98, g + 1.40, 0), V3(0.075, 0.86, 0.075), .trim, wood * 1.1) } }
        if l == 2 { return }
        // fenders of old tyres, a mast that folds, lifebuoy, stovepipe, winch and anchor
        for s in [Float(-1), 1] {
            for z in stride(from: -half + 4, through: half - 5.5, by: 4.2) {
                let k = f ? 14 : 7
                m.tube(
                    (0...k).map {
                        let a = Float($0) / Float(k) * 2 * .pi
                        return V3(s * (B + 0.10), 0.52 + sin(a) * 0.23, z + cos(a) * 0.23)
                    }, 0.085, .rubber, V3(0.026, 0.026, 0.026), seg: f ? 7 : 4)
                m.beam(V3(s * (B + 0.08), 0.74, z), V3(s * (B - 0.02), 1.18, z), 0.022, .canvas, V3(0.40, 0.35, 0.25))
            }
        }
        m.lathe(V3(0, sheer(half - 2.6) + 0.03, half - 2.6), [V2(0.05, 0), V2(0.035, 2.9), V2(0, 2.92)], 8, .trim, white)
        m.pill(V3(0, sheer(half - 2.6) + 2.72, half - 2.6), V3(0.07, 0.09, 0.07), .lamp, V3(0.35, 0.33, 0.28), n: 2, seg: 10)
        let wx = sheer(half - 3.6)
        m.soft(V3(0, wx + 0.28, half - 3.7), V3(0.34, 0.22, 0.20), 0.03, .trim, V3(0.08, 0.11, 0.10))
        m.beam(V3(-0.42, wx + 0.34, half - 3.7), V3(0.42, wx + 0.34, half - 3.7), 0.15, .iron, rust)
        for x in [Float(-0.75), 0.75] {
            m.lathe(
                V3(x, sheer(half - 2.2), half - 2.2), [V2(0.09, 0), V2(0.07, 0.05), V2(0.07, 0.26), V2(0.10, 0.29), V2(0, 0.32)],
                f ? 12 : 6, .iron, cast)
        }
        let buoy = f ? 18 : 8
        m.tube(
            (0...buoy).map {
                let a = Float($0) / Float(buoy) * 2 * .pi
                return c + V3(hw + 0.07, g + 0.52 + sin(a) * 0.27, cos(a) * 0.27)
            }, 0.06, .trim, V3(0.62, 0.15, 0.05), seg: f ? 8 : 4)
        if home {
            m.lathe(
                V3(0.7, y1 + 0.1, z0 + 2.2), [V2(0.075, 0), V2(0.075, 0.85), V2(0.14, 0.87), V2(0.02, 0.99), V2(0, 0.99)], f ? 12 : 6,
                .iron, cast * 1.6)
            // boxes and pots with flowers on the roof, a table with two chairs, two bicycles at the rail
            var d = RNG(77)
            for k in 0..<6 {
                let z = z0 + 1.0 + Float(k) * (dz - 2) / 5, x: Float = (k % 2 == 0 ? -1 : 1) * d.r(1.0, 1.35), y = y1 + 0.13
                m.soft(V3(x, y + 0.11, z), V3(0.14, 0.12, 0.42), 0.015, .trim, k % 3 == 0 ? V3(0.34, 0.14, 0.08) : V3(0.12, 0.17, 0.15))
                for _ in 0..<(f ? 26 : 9) {
                    let p = V3(x + d.r(-0.13, 0.13), y + 0.24 + d.r(0, 0.24), z + d.r(-0.40, 0.40)), t = d.r(0, 6.28),
                        e = d.r(0.05, 0.10) * (f ? 1 : 1.6), a = V3(cos(t), d.r(-0.3, 0.3), sin(t)) * e,
                        b = V3(-sin(t) * 0.5, 0.8, cos(t) * 0.5) * e, green = V3(0.06, 0.13, 0.035) * d.r(0.7, 1.5),
                        bloom = d.pick([V3(0.55, 0.05, 0.06), V3(0.62, 0.55, 0.50), V3(0.45, 0.08, 0.28)]) as V3,
                        col = d.chance(0.3) ? bloom : green
                    m.quad(p - a, p + a * 0.2 - b, p + a, p + b, .plain, col, n: V3(0, 1, 0))
                    m.quad(p + a, p + a * 0.2 - b, p - a, p + b, .plain, col, n: V3(0, 1, 0))
                }
            }
            let tz = half - 5.0, ty = sheer(tz) + 0.03
            m.lathe(
                V3(0.2, ty, tz), [V2(0.16, 0), V2(0.02, 0.03), V2(0.02, 0.70), V2(0.34, 0.71), V2(0.34, 0.735), V2(0, 0.735)], f ? 18 : 8,
                .iron, V3(0.10, 0.13, 0.12))
            for s in [Float(-1), 1] {
                let q = V3(0.2 + s * 0.68, ty, tz)
                m.box(q + V3(0, 0.44, 0), V3(0.38, 0.03, 0.38), .slat, V3(0.30, 0.34, 0.30))
                m.box(q + V3(s * 0.19, 0.68, 0), V3(0.025, 0.32, 0.38), .slat, V3(0.30, 0.34, 0.30))
                for x in [Float(-0.16), 0.16] {
                    for z in [Float(-0.16), 0.16] { m.beam(q + V3(x, 0, z), q + V3(x, 0.44, z), 0.022, .iron, cast) }
                }
            }
        }
    }

    /// a small open motor boat under a grey cover, white with a varnished edge
    static func launch(_ m: Mesh, _ l: Int) {
        let half: Float = 3.9, n = [26, 12, 6][l], hull = V3(0.64, 0.63, 0.59), wood = V3(0.26, 0.12, 0.050)
        func w(_ z: Float) -> Float {
            let t = clampf((z + 0.4) / (half + 0.4), 0, 1)
            return max(0.04, 1.18 * sqrt(max(0, 1 - pow(t, 2.4))))
        }
        func h(_ z: Float) -> Float { 0.52 + 0.24 * pow(clampf((z + half) / (2 * half), 0, 1), 2) }
        let cover = V3(0.105, 0.135, 0.170)
        for s in [Float(-1), 1] {
            for k in 0..<n {
                let a = -half + Float(k) / Float(n) * half * 2, b = -half + Float(k + 1) / Float(n) * half * 2
                func P(_ z: Float, _ y: Float, _ q: Float) -> V3 { V3(s * w(z) * q, y, z + max(0, z - 2.6) * y * 0.35) }
                let d = simd_normalize(V3(s, -0.25, -(w(b) - w(a)) / (b - a)))
                for (ya, yb, qa, qb, c) in [
                    (Float(-0.35), Float(0.10), Float(0.55), Float(0.84), V3(0.05, 0.10, 0.13)), (0.10, 9, 0.84, 1, hull)
                ] {
                    let ta = yb > 5 ? h(a) : yb, tb = yb > 5 ? h(b) : yb, q = [P(a, ya, qa), P(b, ya, qa), P(b, tb, qb), P(a, ta, qb)]
                    if s > 0 { m.quad(q[1], q[0], q[3], q[2], .trim, c, n: d) } else { m.quad(q[0], q[1], q[2], q[3], .trim, c, n: d) }
                }
                if l < 2 { m.beam(P(a, h(a) + 0.02, 1), P(b, h(b) + 0.02, 1), 0.07, .trim, wood) }
                func top(_ z: Float) -> Float { h(z) + (z < 1.4 ? 0.34 * (1 - pow((z + 1.2) / 2.75, 2)) : 0.05) + 0.03 }
                let c0 = V3(0, max(top(a), h(a) + 0.04), a), c1 = V3(0, max(top(b), h(b) + 0.04), b), e0 = P(a, h(a) + 0.03, 1),
                    e1 = P(b, h(b) + 0.03, 1), col = b <= 1.6 ? cover : wood * 0.9, nn = simd_normalize(V3(s * 0.35, 1, 0))
                if s > 0 {
                    m.quad(e1, e0, c0, c1, b <= 1.6 ? .canvas : .trim, col, n: nn)
                } else {
                    m.quad(e0, e1, c1, c0, b <= 1.6 ? .canvas : .trim, col, n: nn)
                }
            }
        }
        let z = -half, q = w(z), t = h(z)
        m.quad(V3(q, -0.3, z), V3(-q, -0.3, z), V3(-q, t, z), V3(q, t, z), .trim, wood, n: V3(0, 0, -1))
        if l < 2 {
            m.soft(V3(0, 0.42, z - 0.22), V3(0.15, 0.28, 0.18), 0.05, .trim, V3(0.035, 0.036, 0.040))
            m.box(V3(0, 0.0, z - 0.24), V3(0.09, 0.7, 0.12), .trim, V3(0.10, 0.10, 0.10))
            for s in [Float(-1), 1] {
                for k in [Float(-1.6), 1.0] {
                    m.pill(V3(s * (w(k) + 0.10), 0.28, k), V3(0.085, 0.24, 0.085), .trim, V3(0.10, 0.13, 0.19), n: 2, seg: l == 0 ? 12 : 6)
                }
            }
        }
    }
}

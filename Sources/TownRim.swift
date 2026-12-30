import simd
import Foundation

/// Streets continue a little beyond the survey, between invented blocks.
/// The southern square instead opens onto a separately drawn skyline.
final class TownRim {
    static func deck(_ i: Int) -> Bool { i >= id + 800_000 && i < id + 900_000 }  // ground of a bridge that goes on over the open river
    static let id = 900_000_000, deep: Float = 64, cross: Float = 13  // first row of houses behind the edge, and the street behind it
    typealias Face = TestTown.Face
    struct End { var p: V2, d: V2, w: Float }  // where a street reaches the edge, the way it goes on, how wide
    struct River { var left: [V2], right: [V2] }  // both quay walls, seen down the way it runs on
    let outline: TownEdge.Outline?
    let lo: V2, hi: V2, rivers: [River], ends: [End]
    private(set) var areas: [PlanArea] = [], houses: [PlanHouse] = [], items: [PlanItem] = [], bridges: [TownBridge] = []
    private var byArea: [Int: [Int]] = [:], byHouse: [Int: [Int]] = [:], byItem: [Int: [Int]] = [:]
    var sure: ((V2) -> Bool)?  // is a place surveyed ground?
    private var group: [Range<Int>] = []  // the houses that share a block with one
    private var tiled: [(ring: [MM], kerb: [MM], front: [MM], houses: [PlanHouse])] = [], tiledBy: [Int: [Int]] = [:]
    private let ground: (V2) -> Float
    var closedBridges: [V2] { decks.map { ($0.a + $0.b) / 2 + $0.d * 2 } }
    private var made = 30_000, decks: [(a: V2, b: V2, d: V2, long: Float, y: Float, road: Bool)] = []

    /// lays: the ground as the plan has it; way: direction of the street next to a place; ground: height in metres
    init(_ lays: [TownLay], extended: Bool, way: (V2) -> V2?, ground g: @escaping (V2) -> Float) {
        ground = g
        let border = extended ? TownEdge.Outline(lays) : nil
        outline = border
        var lo = V2(1e9, 1e9), hi = V2(-1e9, -1e9), n = 0
        var hist: [[Float]] = [[], []]
        // Only the first survey used a rectangular cut.
        var raw: [(V2, V2, Ground)] = []
        for l in lays {
            let T = l.top, o = V2(Float(l.x), Float(l.z)) * 256
            for t in 0..<T.count {
                let k = T.kind[t]
                if k == .none || (k == .house && border == nil) { continue }
                for e in 0..<3 {
                    let nb = Int(T.nb[t * 3 + e])
                    if nb >= 0 && T.kind[nb] == .none {
                        let a = T.p(t, e) + o, b = T.p(t, (e + 1) % 3) + o
                        border?.add(a, b, k)
                        if k == .house { continue }
                        raw.append((a, b, k))
                        n += 1
                        if abs(a.x - b.x) < 0.3 { hist[0].append((a.x + b.x) / 2) }
                        if abs(a.y - b.y) < 0.6 { hist[1].append((a.y + b.y) / 2) }
                    }
                }
            }
        }
        for q in raw {
            lo = simd_min(lo, simd_min(q.0, q.1))
            hi = simd_max(hi, simd_max(q.0, q.1))
        }
        let mid = (lo + hi) / 2
        func middle(_ v: [Float]) -> Float? { v.isEmpty ? nil : v.sorted()[v.count / 2] }
        if border == nil {
            lo.x = middle(hist[0].filter { $0 < mid.x }) ?? lo.x
            hi.x = middle(hist[0].filter { $0 > mid.x }) ?? hi.x
            lo.y = middle(hist[1].filter { $0 < mid.y }) ?? lo.y
            hi.y = middle(hist[1].filter { $0 > mid.y }) ?? hi.y
        }
        self.lo = lo
        self.hi = hi
        // street ends: pieces of roadway border that hang together
        var groups: [[(V2, V2)]] = []
        for q in raw where TownLay.drive.contains(q.2) {
            let hit = groups.indices.filter { i in
                groups[i].contains { min(dist($0.0, q.0), dist($0.0, q.1), dist($0.1, q.0), dist($0.1, q.1)) < 1.5 }
            }
            if let f = hit.first {
                groups[f].append((q.0, q.1))
                for k in hit.dropFirst().reversed() {
                    groups[f] += groups[k]
                    groups.remove(at: k)
                }
            } else {
                groups.append([(q.0, q.1)])
            }
        }
        ends = groups.compactMap { g in
            let L = g.reduce(Float(0)) { $0 + dist($1.0, $1.1) }
            if L < 2 { return nil }
            let p = g.reduce(V2(0, 0)) { $0 + ($1.0 + $1.1) / 2 * dist($1.0, $1.1) } / L
            guard var d = way(p) else { return nil }
            let c = (lo + hi) / 2, q = (p - c) / ((hi - lo) / 2)
            let n: V2
            if border != nil {
                let along = g.reduce(V2.zero) { $0 + ($1.1 - $1.0) }
                if len(along) < 1 { return nil }
                n = -perp(norm(along))
            } else {
                n = abs(q.x) > abs(q.y) ? V2(q.x > 0 ? 1 : -1, 0) : V2(0, q.y > 0 ? 1 : -1)
            }
            if simd_dot(d, n) < 0 { d = -d }
            if simd_dot(d, n) < 0.55 {
                let s: Float = cross2(n, d) > 0 ? 1 : -1
                d = norm(n * 0.55 + perp(n) * s * 0.83)
            }
            let r = perp(d), v = g.flatMap { [simd_dot($0.0 - p, r), simd_dot($0.1 - p, r)] }
            return End(p: p, d: d, w: min(v.max()! - v.min()!, 30))
        }
        rivers = TownRim.water
        // where a bridge breaks off over the open river before the edge
        var stub: [(V2, V2, Ground)] = []
        for l in lays {
            let T = l.top, o = V2(Float(l.x), Float(l.z)) * 256
            for t in 0..<T.count where TownLay.drive.contains(T.kind[t]) {
                for e in 0..<3 {
                    let nb = Int(T.nb[t * 3 + e])
                    if nb < 0 || T.kind[nb] != .open { continue }
                    let a = T.p(t, e) + o, b = T.p(t, (e + 1) % 3) + o, m = (a + b) / 2
                    if !TownRim.water.contains(where: { TownRim.gap(m, $0) < 0.01 }) { continue }
                    if abs(simd_dot(TownRim.across(m), norm(b - a))) < 0.6 { stub.append((a, b, T.kind[t])) }
                }
            }
        }
        // bridges that the edge cuts through go on to the other bank
        var cut: [[(V2, V2, Ground)]] = []
        let whole = raw
        for q in whole + stub
        where q.2 != .open && q.2 != .water && q.2 != .quay && q.2 != .house
            && rivers.contains(where: { TownRim.gap((q.0 + q.1) / 2, $0) < 0.01 })
        {
            let hit = cut.indices.filter { i in
                cut[i].contains { min(dist($0.0, q.0), dist($0.0, q.1), dist($0.1, q.0), dist($0.1, q.1)) < 1.5 }
            }
            if let f = hit.first {
                cut[f].append(q)
                for k in hit.dropFirst().reversed() {
                    cut[f] += cut[k]
                    cut.remove(at: k)
                }
            } else {
                cut.append([q])
            }
        }
        func level(_ p: V2) -> Float? {
            for l in lays {
                let q = p - V2(Float(l.x), Float(l.z)) * 256
                if q.x < 0 || q.y < 0 || q.x > 256 || q.y > 256 { continue }
                for (dx, dy) in [(0, 0), (0.3, 0), (-0.3, 0), (0, 0.3), (0, -0.3)] as [(Float, Float)] {
                    if let t = l.top.find(q + V2(dx, dy)), l.top.kind[t] != .none, l.top.kind[t] != .open {
                        return l.top.level(l.top.y, t, q)
                    }
                }
            }
            return nil
        }
        // with its pavements
        for g in cut {
            let pts = g.flatMap { [$0.0, $0.1] }, mid = pts.reduce(V2(0, 0), +) / Float(pts.count)
            let road = g.contains { TownLay.drive.contains($0.2) }, off = road && !outside(mid, -3)
            guard var d = off ? TownRim.across(mid) : way(mid) else { continue }
            let r0 = perp(d)
            guard var a = pts.min(by: { simd_dot($0, r0) < simd_dot($1, r0) }),
                var b = pts.max(by: { simd_dot($0, r0) < simd_dot($1, r0) }), dist(a, b) > 5, let y = level(mid) ?? level(a) ?? level(b)
            else { continue }
            func free(_ s: Float) -> Bool {
                (2...8).allSatisfy {
                    let p = mid + d * (s * Float($0) * 3)
                    return level(p) == nil && rivers.contains { TownRim.gap(p, $0) < 0.01 }
                }
            }
            if !free(1) {
                if !free(-1) { continue }
                d = -d
            }
            if off {
                let u = norm(b - a) * 3.5
                a -= u
                b += u
            }
            var L: Float = 0
            while L < 260 && rivers.contains(where: { TownRim.gap(mid + d * L, $0) < 0.01 }) { L += 1 }
            if L < 8 || L > 250 { continue }
            L += 6
            decks.append((a - d * 2, b - d * 2, d, L + 2, y, road))
        }
        build()
    }

    /// the Seine beyond the known piece, by hand: only roughly where it runs, with a bend that closes the view
    static let water: [River] = [
        River(
            left: [V2(1011, -282), V2(867, -347), V2(560, -486), V2(200, -640), V2(-300, -790), V2(-900, -850)],
            right: [
                V2(1600, -296), V2(1582, -301), V2(1422, -344), V2(1070, -446), V2(700, -600), V2(320, -760), V2(-300, -920),
                V2(-900, -985)
            ]),
        River(
            left: [V2(1890, -193), V2(1928, -177), V2(2250, -52), V2(2560, 90), V2(2900, 300), V2(3500, 520)],
            right: [V2(1890, -64), V2(1930, -50), V2(2210, 60), V2(2490, 190), V2(2820, 420), V2(3420, 660)]),
        River(
            left: [V2(1911.5, 212), V2(2070, 324), V2(2260, 480), V2(2440, 700), V2(2560, 1000), V2(2600, 1500)],
            right: [V2(1881.7, 254), V2(2040, 366), V2(2222, 516), V2(2392, 724), V2(2505, 1010), V2(2545, 1500)])
    ]
    static let sheet = 2640, bank = 2860  // height of the water and of the low quay, cm
    static func M(_ p: V2) -> MM { MM(Int((p.x * 1000).rounded()), Int((p.y * 1000).rounded())) }
    /// a line drawn aside; corners mitred
    static func aside(_ l: [V2], _ s: Float) -> [V2] {
        l.indices.map { i in
            let a = i > 0 ? perp(norm(l[i] - l[i - 1])) : perp(norm(l[1] - l[0])), b = i + 1 < l.count ? perp(norm(l[i + 1] - l[i])) : a
            let m = a + b
            return l[i] + m * (2 * s / max(simd_length_squared(m), 0.5))
        }
    }
    static func way(_ r: [V2]) -> [V2] { polyArea(r) < 0 ? r.reversed() : r }
    private func high(_ p: V2) -> Int { Int((max(ground(p), 32.5) * 100).rounded()) }
    private func area(_ k: Ground, _ level: Int, _ r: [V2], over: Bool = false, _ y: (V2) -> Int) {
        let q = TownRim.way(r)
        areas.append(
            PlanArea(
                id: TownRim.id + (over ? 800_000 : 0) + areas.count, kind: k, level: level, h: y(q[0]), rings: [q.map(TownRim.M)],
                y: [q.map(y)]))
    }

    private func build() {
        // the river: water, a low quay on both sides, the quay streets above with their trees
        for r in rivers {
            area(.open, 0, r.left + r.right.reversed(), high)
            area(.water, -1, r.left + r.right.reversed()) { _ in TownRim.sheet }
            for (l, s) in [(r.left, r.left[0].y < r.right[0].y ? Float(1) : -1), (r.right, r.left[0].y < r.right[0].y ? Float(-1) : 1)] {
                let side: Float = s, sgn: Float = simd_dot(perp(norm(l[1] - l[0])), (r.left[0] + r.right[0]) / 2 - l[0]) > 0 ? 1 : -1
                _ = side
                area(.quay, -1, l + TownRim.aside(l, sgn * 9).reversed()) { _ in TownRim.bank }
                let k1 = TownRim.aside(l, -sgn * 5), k2 = TownRim.aside(l, -sgn * 14), k3 = TownRim.aside(l, -sgn * 17)
                area(.walk, 0, l + k1.reversed()) { self.high($0) + 12 }
                area(.road, 0, k1 + k2.reversed(), high)
                area(.walk, 0, k2 + k3.reversed()) { self.high($0) + 12 }
                var s: Float = 6
                let t = TownRim.aside(l, -sgn * 3)
                for i in 1..<t.count {
                    let L = dist(t[i - 1], t[i]), u = norm(t[i] - t[i - 1])
                    while s < L {
                        let p = t[i - 1] + u * s
                        if outside(p, 1) {
                            items.append(
                                PlanItem(
                                    id: TownRim.id + items.count, kind: .tree, p: TownRim.M(p), turn: Int(s * 37) % 360,
                                    size: 900 + Int(s * 7) % 500, sort: 1, wide: 40))
                        }
                        s += 9
                    }
                    s -= L
                }
                // houses along it, in blocks with streets between
                let f = TownRim.aside(l, -sgn * 17), b = TownRim.aside(l, -sgn * 60)
                for i in 1..<f.count {
                    let L = dist(f[i - 1], f[i]), c = max(1, Int((L / 92).rounded()))
                    for k in 0..<c {
                        let u0 = Float(k) / Float(c), u1 = Float(k + 1) / Float(c)
                        let q = [mix2(f[i - 1], f[i], u0), mix2(f[i - 1], f[i], u1), mix2(b[i - 1], b[i], u1), mix2(b[i - 1], b[i], u0)]
                        face(q, [0.4, 9, 9, 9], 0)
                    }
                }
            }
        }
        for q in decks {
            let n = max(2, Int(q.long / 12)), end = Float(high((q.a + q.b) / 2 + q.d * q.long)) / 100
            func Y(_ p: V2) -> Int {
                let s = clampf(simd_dot(p - q.a, q.d) / q.long, 0, 1)
                return Int((mix(q.y, end, s) * 100).rounded())
            }
            func strip(_ u: Float, _ v: Float) -> [V2] {
                let a = mix2(q.a, q.b, u), b = mix2(q.a, q.b, v), st: V2 = q.d * (q.long / Float(n))
                var o: [V2] = []
                for i in 0...n { o.append(a + st * Float(i)) }
                for i in 0...n { o.append(b + st * Float(n - i)) }
                return o
            }
            area(.square, 0, strip(0, 1), over: true, Y)
            if q.road { area(.road, 0, strip(0.18, 0.82), over: true, Y) }
        }
        // the rows behind the four sides
        let D = TownRim.deep, C = TownRim.cross, w = hi.x - lo.x, h = hi.y - lo.y
        let sides: [(V2, V2, V2, Float, Float)] = [
            (V2(lo.x, hi.y), V2(1, 0), V2(0, 1), w, 140), (V2(hi.x, lo.y), V2(-1, 0), V2(0, -1), w, 140), (lo, V2(0, 1), V2(-1, 0), h, 0),
            (hi, V2(0, -1), V2(1, 0), h, 0)
        ]
        if outline != nil {
            // The repeating blocks can come right up to a winding border. Leave
            // a street through the first block in the direction of each exit.
            for e in ends where !rivers.contains(where: { TownRim.gap(e.p, $0) < 65 }) {
                let a = e.p, b = a + e.d * D, r = perp(e.d), w = max(2, e.w / 2)
                area(.road, 0, [a - r * w, b - r * w, b + r * w, a + r * w], high)
                for sign: Float in [-1, 1] {
                    let u = r * (sign * w), v = r * (sign * (w + 2))
                    area(.walk, 0, [a + u, b + u, b + v, a + v]) { self.high($0) + 12 }
                }
            }
        }
        for (at, u, n, L, ext) in sides where outline == nil {
            var cut: [(Float, Float, Float)] = []
            for e in ends {
                let q = e.p - at, s = simd_dot(q, u), o = simd_dot(q, n), up = simd_dot(e.d, n)
                if o < -25 || o > 75 || s < -20 || s > L + 20 || up < 0.5 { continue }
                let k = simd_dot(e.d, u) / up, s0 = s - o * k
                cut.append((s0, s0 + k * D, e.w + 5))
            }
            cut.sort { $0.0 < $1.0 }
            // streets must not meet before the next one behind them
            for _ in 0..<4 {
                for i in cut.indices.dropFirst() where cut[i].1 - cut[i - 1].1 < 24 {
                    let m = (cut[i].1 + cut[i - 1].1) / 2
                    cut[i - 1].1 = m - 12
                    cut[i].1 = m + 12
                }
            }
            let first: (Float, Float, Float) = (-ext - 6, -ext - 6, 12), last: (Float, Float, Float) = (L + ext + 6, L + ext + 6, 12)
            var line = [first]
            line += cut
            line.append(last)
            func P(_ s: Float, _ o: Float) -> V2 { at + u * s + n * o }
            for i in 1..<line.count {
                let a = line[i - 1], b = line[i]
                var parts = 1
                let g0 = b.0 - a.0, g1 = b.1 - a.1
                if min(g0, g1) < 16 { continue }
                parts = max(1, Int((max(g0, g1) / 105).rounded()))
                for k in 0..<parts {
                    let u0 = Float(k) / Float(parts), u1 = Float(k + 1) / Float(parts)
                    func t(_ v: Float, _ o: Float) -> V2 { P(mix(mix(a.0, b.0, v), mix(a.1, b.1, v), o / D), o) }
                    face([t(u0, 1), t(u1, 1), t(u1, D), t(u0, D)], [0.4, k + 1 == parts ? b.2 : 9, C, k == 0 ? a.2 : 9], 1)
                }
            }
            // a second row, its blocks in front of the streets that end there
            var mids: [Float] = [-ext]
            for i in 1..<line.count {
                let m = (line[i].1 + line[i - 1].1) / 2
                if m > -ext + 20 && m < L + ext - 20 { mids.append(m) }
            }
            mids.append(L + ext)
            for i in 1..<mids.count where mids[i] - mids[i - 1] > 16 {
                face([P(mids[i - 1], D), P(mids[i], D), P(mids[i], D + 48), P(mids[i - 1], D + 48)], [C, 9, 9, 9], 2)
            }
        }
        // ordinary blocks for everything further out: one square kilometre of them, over and over
        var t = TestTown(seed: 31, side: 4)
        t.blocks = []
        let K = TestTown.Kind(cls: 1, wide: 11_000, walk: 2_500), S = 1_024_000
        t.split(Face(p: [MM(0, 0), MM(S, 0), MM(S, S), MM(0, S)], s: [K, K, K, K], old: 0.4), 0)
        let bs = t.blocks
        let made = Many.map(bs.count) { TestTown.block(bs[$0], 40_000 + $0, 31, height: { _ in 0 }) }
        for case let m? in made {
            let k = tiled.count
            tiled.append((m.0.front, m.0.kerb, m.0.front, m.1))
            let c = TownRim.box(m.0.kerb)
            for z in c.2...c.3 { for x in c.0...c.1 { tiledBy[(z & 3) * 4 + (x & 3), default: []].append(k) } }
        }
        for (i, a) in areas.enumerated() {
            let c = TownRim.box(a.rings[0])
            for z in c.2...c.3 {
                for x in c.0...c.1
                where PlanFile.touches(
                    a.rings, MM(x * PlanTile.size, z * PlanTile.size), MM((x + 1) * PlanTile.size, (z + 1) * PlanTile.size))
                { byArea[PlanFile.key(x, z), default: []].append(i) }
            }
        }
        for (i, a) in houses.enumerated() {
            let c = TownRim.box(a.rings[0])
            for z in c.2...c.3 { for x in c.0...c.1 { byHouse[PlanFile.key(x, z), default: []].append(i) } }
        }
        for (i, a) in items.enumerated() {
            byItem[PlanFile.key(Int((Double(a.p.x) / 256_000).rounded(.down)), Int((Double(a.p.y) / 256_000).rounded(.down))), default: []]
                .append(i)
        }
    }
    static func box(_ r: [MM]) -> (Int, Int, Int, Int) {
        func c(_ v: Int) -> Int { Int((Double(v) / 256_000).rounded(.down)) }
        return (c(r.map(\.x).min()!), c(r.map(\.x).max()!), c(r.map(\.y).min()!), c(r.map(\.y).max()!))
    }

    /// one block of houses with a street on every side; wide: those streets, from wall to wall
    private func face(_ q0: [V2], _ wide0: [Float], _ row: Int) {
        var q = q0, wide = wide0
        // the sides keep their streets when the outline is turned round
        if polyArea(q) < 0 {
            q = q.reversed()
            wide = [wide[2], wide[1], wide[0], wide[3]]
        }
        for i in 0..<4 where cross2(q[(i + 1) % 4] - q[i], q[(i + 2) % 4] - q[(i + 1) % 4]) <= 0 { return }
        let mid = q.reduce(V2(0, 0), +) / 4,
            wet = row > 0 && rivers.contains { r in q.contains { TownRim.gap($0, r) < 58 } || TownRim.gap(mid, r) < 58 },
            half = row == 0 && q.contains { !outside($0, 3) }
        if row == 0 && !outside(mid, 3) { return }
        if row == 0 { for r in rivers where TownRim.gap(mid, r) < 14 { return } }
        let
            s = wide.map { w -> TestTown.Kind in
                let walk = w < 1 ? 0 : min(2.5, w * 0.18)
                return TestTown.Kind(cls: w > 10 ? 1 : 0, wide: Int((w - 2 * walk) * 1000), walk: Int(walk * 1000))
            }, no = made % 29 == 7 ? made + 1 : made
        made = no + 1  // number 7 of 29 would be a green square without houses
        guard
            let m = TestTown.block(
                Face(p: q.map(TownRim.M), s: s, old: 0.35), no, 53,
                height: { p in Double(self.high(V2(Float(p.x) / 1000, Float(p.y) / 1000))) })
        else { return }
        // beside a river or on the border only the houses that find room, without a pavement of their own
        if wet || half {
            put(
                m.1.filter { h in
                    let v = h.rings[0].map { V2(Float($0.x) / 1000, Float($0.y) / 1000) }
                    return !v.contains { p in rivers.contains { TownRim.gap(p, $0) < (wet ? 61 : 13) } || !outside(p, wet ? 0 : 3) }
                })
            return
        }
        for (k, r) in [(Ground.walk, m.0.kerb), (.yard, m.0.front)] {
            areas.append(
                PlanArea(
                    id: TownRim.id + areas.count, kind: k, rings: [r], y: [r.map { high(V2(Float($0.x) / 1000, Float($0.y) / 1000)) + 12 }])
            )
        }
        put(m.1)
    }
    private func put(_ h: [PlanHouse]) {
        let r = houses.count..<(houses.count + h.count)
        houses += h
        group += h.map { _ in r }
    }
    func outside(_ p: V2, _ by: Float) -> Bool {
        if let outline {
            if by < 0 { return !outline.contains(p) || outline.crosses(p + by, p - by) }
            return !outline.touches(p - by, p + by)
        }
        return p.x < lo.x - by || p.y < lo.y - by || p.x > hi.x + by || p.y > hi.y + by
    }
    /// straight across the river next to a place
    static func across(_ p: V2) -> V2 {
        var best = (Float.infinity, V2(0, 1))
        for r in water {
            for l in [r.left, r.right] {
                for i in 1..<l.count {
                    let d = dist(p, closestOnSeg(l[i - 1], l[i], p).0)
                    if d < best.0 { best = (d, perp(norm(l[i] - l[i - 1]))) }
                }
            }
        }
        return best.1
    }
    /// how far a place lies from a river, 0 on the water
    static func gap(_ p: V2, _ r: River) -> Float {
        let ring = r.left + r.right.reversed()
        if polyContains(way(ring), p) { return 0 }
        var d = Float.infinity
        for i in ring.indices { d = min(d, dist(p, closestOnSeg(ring[i], ring[(i + 1) % ring.count], p).0)) }
        return d
    }

    /// what is invented on one square, laid beside or beyond what is known of it; `known`: is there real ground at a place?
    func add(to t: PlanTile, known: ((V2) -> Bool)?) -> PlanTile {
        var o = t
        let k = PlanFile.key(t.x, t.z), at = V2(Float(t.x), Float(t.z)) * 256
        for i in byArea[k] ?? [] { o.areas.append(areas[i]) }
        for i in byItem[k] ?? [] {
            let p = V2(Float(items[i].p.x) / 1000, Float(items[i].p.y) / 1000)
            if known?(p) != true { o.items.append(items[i]) }
        }
        let real = t.houses.map { $0.rings[0].map { V2(Float($0.x) / 1000, Float($0.y) / 1000) } }
        func free(_ h: PlanHouse) -> Bool {
            let r = h.rings[0].map { V2(Float($0.x) / 1000, Float($0.y) / 1000) }, c = r.reduce(V2(0, 0), +) / Float(r.count)
            if let outline {
                let a = r.reduce(c, simd_min), b = r.reduce(c, simd_max)
                if Montparnasse.reserved(a, b) || outline.touches(a - 1, b + 1) { return false }
                let radius = dist(a, b) / 2
                return !ends.contains { e in
                    dist(c, closestOnSeg(e.p, e.p + e.d * TownRim.deep, c).0) < radius + e.w / 2 + 2
                }
            }
            if outside(c, 120) { return true }
            if let q = known ?? sure {
                for i in r.indices {
                    let a = r[i], b = r[(i + 1) % r.count], n = max(1, Int(dist(a, b) / 3))
                    for j in 0..<n { if q(mix2(mix2(a, b, Float(j) / Float(n)), c, 0.06)) { return false } }
                }
                if q(c) { return false }
            }
            return !real.contains { w in
                dist(w[0], c) < 220
                    && (w.contains { polyContains(TownRim.way(r), $0) } || polyContains(TownRim.way(w), c)
                        || r.contains { polyContains(TownRim.way(w), mix2($0, c, 0.03)) })
            }
        }
        func take(_ h: PlanHouse, _ shift: MM, _ up: Int) {
            var h = h
            if shift != MM(0, 0) { h.rings = h.rings.map { $0.map { $0 + shift } } }
            if up != 0 {
                h.base += up
                h.sides = h.sides.map {
                    $0.map {
                        var s = $0
                        if s.kind == .party { s.to += up }
                        return s
                    }
                }
            }
            let b = h.rings[0],
                c = TownRim.box([MM((b.map(\.x).min()! + b.map(\.x).max()!) / 2, (b.map(\.y).min()! + b.map(\.y).max()!) / 2)])
            if c.0 == t.x && c.2 == t.z {
                h.id += TownRim.id
                o.houses.append(h)
            } else if PlanFile.touches(h.rings, t.lo, t.hi) {
                o.houses.append(PlanHouse(id: h.id + TownRim.id, home: false, rings: h.rings, tall: 0, floors: 0, age: 0, roof: 0))
            }
        }
        // where a neighbour is missing the party wall shows down to the ground
        struct Edge: Hashable { var a: MM, b: MM }
        func alone(_ all: [PlanHouse], _ stays: [Bool]) -> [PlanHouse] {
            if !stays.contains(false) { return all }
            var have = Set<Edge>()
            for (h, y) in zip(all, stays) where y {
                for r in h.rings { for i in r.indices { have.insert(Edge(a: r[i], b: r[(i + 1) % r.count])) } }
            }
            return zip(all, stays).filter(\.1).map { h, _ in
                var h = h
                for (j, r) in h.rings.enumerated() {
                    for i in r.indices where h.sides[j][i].kind == .party && !have.contains(Edge(a: r[(i + 1) % r.count], b: r[i])) {
                        h.sides[j][i].to = h.base - 50
                    }
                }
                return h
            }
        }
        func moved(_ h: PlanHouse, _ by: MM) -> PlanHouse {
            var h = h
            h.rings = h.rings.map { $0.map { $0 + by } }
            return h
        }
        for g in Set((byHouse[k] ?? []).map { group[$0] }) {
            let all = Array(houses[g])
            for h in alone(all, all.map(free)) { take(h, MM(0, 0), 0) }
        }
        // the pattern, except where something better stands
        let far = TownRim.deep + 48 + 4
        for bx in -1...0 { for bz in -1...0 { _ = (bx, bz) } }
        for i in tiledBy[(t.z & 3) * 4 + (t.x & 3)] ?? [] {
            let b = tiled[i], S = 1_024_000
            let c = b.kerb.reduce(MM(0, 0), +), m = MM(c.x / b.kerb.count, c.y / b.kerb.count),
                s = MM(
                    ((t.x * 256_000 + 128_000 - m.x) / S + (t.x * 256_000 + 128_000 - m.x < 0 ? -1 : 0)) * S,
                    ((t.z * 256_000 + 128_000 - m.y) / S + (t.z * 256_000 + 128_000 - m.y < 0 ? -1 : 0)) * S)
            for q in [s, s + MM(S, 0), s + MM(0, S), s + MM(S, S)] {
                let ring = b.kerb.map { $0 + q }
                if !PlanFile.touches([ring], t.lo, t.hi) { continue }
                let v = ring.map { V2(Float($0.x) / 1000, Float($0.y) / 1000) }
                let mid = v.reduce(V2(0, 0), +) / Float(v.count), up = high(mid)
                // a block that reaches into the rows or the quays is cut off there: its houses end with a blind wall, as they do beside any gap
                let
                    cut =
                        outline.map { border in
                            let a = v.reduce(mid, simd_min), b = v.reduce(mid, simd_max)
                            return Montparnasse.reserved(a, b) || border.touches(a - 2, b + 2)
                                || ends.contains { dist(mid, $0.p) < dist(a, b) / 2 + TownRim.deep + 18 }
                        } ?? v.contains { !outside($0, far) }, wet = rivers.contains { r in v.contains { TownRim.gap($0, r) < 66 } }
                if cut || wet {
                    for h in alone(
                        b.houses,
                        b.houses.map { h in
                            let w = h.rings[0].map { V2(Float(($0 + q).x) / 1000, Float(($0 + q).y) / 1000) }
                            return !w.contains { p in
                                (outline == nil && !outside(p, far)) || wet && rivers.contains { TownRim.gap(p, $0) < 66 }
                            }
                                && free(moved(h, q))
                        })
                    { take(h, q, up) }
                    continue
                }
                func y(_ r: [MM]) -> [[Int]] { [r.map { high(V2(Float($0.x) / 1000, Float($0.y) / 1000)) + 12 }] }
                let fr = b.front.map { $0 + q }
                o.areas.append(PlanArea(id: TownRim.id + 500_000 + i, kind: .walk, rings: [ring], y: y(ring)))
                o.areas.append(PlanArea(id: TownRim.id + 600_000 + i, kind: .yard, rings: [fr], y: y(fr)))
                for h in alone(b.houses, b.houses.map { free(moved($0, q)) }) { take(h, q, up) }
            }
        }
        _ = at
        return o
    }

    // MARK: closed streets
    /// the end of the known ground: a works fence across streets and pavements, a wall behind gardens and yards. Solid on both sides
    static func close(
        _ f: TownFloor, _ a: V2, _ b: V2, _ ya: Float, _ yb: Float, _ s: Float, _ ia: V2, _ ib: V2, _ k: Ground, low deep: Bool = false
    ) {
        let m = f.base, u = norm(b - a), L = dist(a, b), inn = perp(u), out = -inn
        if L < 0.02 { return }
        let garden = k == .yard || k == .lawn || k == .sand || k == .flowerBed || k == .hedge || k == .cemetery,
            h: Float = garden ? 2.7 : 2.2, top = max(ya, yb) + h
        f.ground.line(a, b, top, low: deep)
        if f.lay.extended && !deep && Montparnasse.square((a + b) / 2 + f.o) {
            Montparnasse.railing(m, a, b, ya, yb, s)
            return
        }
        if garden {
            let w: Float = 0.3, a1 = a + ia * w, b1 = b + ib * w, c = TownFloor.stone * 0.95
            m.wall(a, b, ya - 0.3, yb - 0.3, ya + h, yb + h, out: out, .plaster, c)
            m.wall(b1, a1, yb - 0.3, ya - 0.3, yb + h, ya + h, out: inn, .plaster, c)
            m.quad(
                v3(a - ia * 0.05, ya + h), v3(b - ib * 0.05, yb + h), v3(b1 + ib * 0.05, yb + h + 0.08), v3(a1 + ia * 0.05, ya + h + 0.08),
                .plain, TownFloor.cap, n: V3(0, 1, 0))
            m.quad(
                v3(b1 + ib * 0.05, yb + h), v3(a1 + ia * 0.05, ya + h), v3(a1 + ia * 0.05, ya + h + 0.08),
                v3(b1 + ib * 0.05, yb + h + 0.08), .plain, TownFloor.cap, n: v3(inn, 0))
            return
        }
        // panels two metres wide on concrete feet, a green band at the bottom, a rail on top
        let W: Float = 2, off: Float = 0.12
        var x: Float = 0
        let grey = V3(0.62, 0.64, 0.63), green = V3(0.05, 0.16, 0.11), steel = V3(0.30, 0.31, 0.31)
        while x < L - 1e-3 {
            let g = ((s + x) / W).rounded(.down), e = min(L, (g + 1) * W - s), f0 = x / L, f1 = max(e, x + 1e-3) / L,
                p = mix2(a + ia * off, b + ib * off, f0), q = mix2(a + ia * off, b + ib * off, f1), y0 = mix(ya, yb, f0),
                y1 = mix(ya, yb, f1), t = 0.93 + 0.12 * Float((Int(g) &* 7919) & 15) / 15
            for (A, B, c0, c1, o) in [(p, q, y0, y1, out), (q, p, y1, y0, inn)] {
                m.wall(A, B, c0 + 0.06, c1 + 0.06, c0 + 0.62, c1 + 0.62, out: o, .plain, green * t)
                m.wall(A, B, c0 + 0.62, c1 + 0.62, c0 + h, c1 + h, out: o, .plain, grey * t)
            }
            m.beam(v3(p, y0 + h), v3(q, y1 + h), 0.06, .iron, steel)
            if e - ((g + 1) * W - s) > -1e-3 && e < L {
                m.beam(v3(q + inn * 0.05, y1), v3(q + inn * 0.05, y1 + h + 0.03), 0.07, .iron, steel)
                m.box(v3(q + inn * 0.22, y1 + 0.09), V3(0.50, 0.18, 0.26), .plain, V3(0.55, 0.54, 0.51), yaw: headingOf(inn) + .pi / 2)
            }
            x = max(e, x + 1e-3)
        }
    }
}

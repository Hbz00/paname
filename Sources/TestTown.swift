import Foundation

/// An invented town made from one number: irregular streets, old lanes, boulevards, a river with two levels, a hill. As dense as the real one, only there to try the engine.
/// It is not Paris and is never shown as Paris; its file says so in its name and in its credits.
struct TestTown {
    static let version = 1
    typealias D2 = SIMD2<Double>
    // wide, walk in mm; from, to: how much of each end lies in the roadway of the crossing street
    struct Kind { var cls: Int, wide: Int, walk: Int, name = 0, flags = 0, from = 0, to = 0 }
    struct Face { var p: [MM], s: [Kind], old: Double }  // convex; s[i]: the street along side i
    var side: Int, size: Int, dice: Dice, streets: [(MM, MM, Kind)] = [], cells: [Int: [MM]] = [:], blocks: [Face] = [],
        names: [String] = [""]
    var north: [MM] = [], south: [MM] = []  // middle of the two quay streets
    static let quay = Kind(cls: 2, wide: 12_000, walk: 4_500), rim = Kind(cls: 2, wide: 14_000, walk: 5_000)

    // MARK: ground height, cm. A hill of 78 m in the north west, a long gentle rise in the south
    static func rise(_ x: Double, _ z: Double) -> Double {
        let a = ((x - 1500) * (x - 1500) + (z - 1250) * (z - 1250)) / (520 * 520), s = min(max((z - 4000) / 2000, 0), 1)
        return (78 * exp(-a) + 26 * s * s * (3 - 2 * s)) * 100
    }
    static func spot(_ i: Int, _ j: Int) -> Int { Int(rise(Double(i * 16), Double(j * 16)).rounded()) }
    static func height(_ p: MM) -> Double {
        let s = PlanTile.step, i = Int((Double(p.x) / Double(s)).rounded(.down)), j = Int((Double(p.y) / Double(s)).rounded(.down)),
            a = Double(p.x - i * s) / Double(s), b = Double(p.y - j * s) / Double(s)
        return (Double(spot(i, j)) * (1 - a) + Double(spot(i + 1, j)) * a) * (1 - b)
            + (Double(spot(i, j + 1)) * (1 - a) + Double(spot(i + 1, j + 1)) * a) * b
    }

    // MARK: small geometry on convex outlines
    static func D(_ p: MM) -> D2 { D2(Double(p.x), Double(p.y)) }
    static func R(_ p: D2) -> MM { MM(Int(p.x.rounded()), Int(p.y.rounded())) }
    static func unit(_ a: D2) -> D2 {
        let l = (a * a).sum().squareRoot()
        return l > 0 ? a / l : a
    }
    static func len(_ a: D2) -> Double { (a * a).sum().squareRoot() }
    static func size(_ p: [D2]) -> Double {
        var s = 0.0
        for i in p.indices {
            let a = p[i], b = p[(i + 1) % p.count]
            s += a.x * b.y - a.y * b.x
        }
        return s / 2
    }
    /// the part of p on the inner side of the line through a with direction d; t: which side each edge came from, `mine` for the new one
    static func cut(_ p: [D2], _ t: [Int], _ a: D2, _ d: D2, _ mine: Int) -> ([D2], [Int]) {
        var o: [D2] = [], u: [Int] = []
        let n = D2(-d.y, d.x)
        for i in p.indices {
            let q = p[i], r = p[(i + 1) % p.count], s = ((q - a) * n).sum(), e = ((r - a) * n).sum()
            if s >= 0 {
                o.append(q)
                u.append(t[i])
                if e < 0 {
                    o.append(q + (r - q) * (s / (s - e)))
                    u.append(mine)
                }
            } else if e >= 0 {
                o.append(q + (r - q) * (s / (s - e)))
                u.append(t[i])
            }
        }
        var i = 0
        while i < o.count && o.count > 2 {
            if len(o[(i + 1) % o.count] - o[i]) < 60 {
                u.remove(at: i)
                o.remove(at: (i + 1) % o.count)
                if i >= o.count { break }
            } else {
                i += 1
            }
        }
        return o.count > 2 ? (o, u) : ([], [])
    }
    /// convex outline drawn in, each side by its own width; also says which old side each new one belongs to
    static func inset(_ p: [D2], _ w: [Double]) -> ([D2], [Int]) {
        var o = p, t = Array(p.indices)
        for i in p.indices {
            let a = p[i], d = unit(p[(i + 1) % p.count] - a)
            if o.isEmpty { break }
            (o, t) = cut(o, t, a + D2(-d.y, d.x) * w[i], d, i)
        }
        return size(o) > 1e6 ? (o, t) : ([], [])
    }
    static func narrow(_ p: [D2]) -> Double {
        p.indices.map { i in
            let a = p[i], d = unit(p[(i + 1) % p.count] - a), n = D2(-d.y, d.x)
            return p.map { (($0 - a) * n).sum() }.max()!
        }.min() ?? 0
    }
    /// corners turned into short arcs
    static func round(_ p: [D2], _ r: Double) -> [MM] {
        var o: [MM] = []
        for i in p.indices {
            let a = p[(i + p.count - 1) % p.count], b = p[i], c = p[(i + 1) % p.count], u = unit(a - b), v = unit(c - b),
                k = min(r, len(a - b) * 0.4, len(c - b) * 0.4)
            for t in [0.0, 0.3, 0.7, 1] {
                let q = b + u * (k * (1 - t) * (1 - t)) + v * (k * t * t)
                let m = R(q)
                if o.last != m { o.append(m) }
            }
        }
        if o.first == o.last { o.removeLast() }
        return o
    }

    // MARK: streets, by cutting the town again and again
    init(seed: UInt64, side: Int) {
        self.side = side
        size = side * PlanTile.size
        dice = Dice(seed)
        names[0] = "Essai"
        let e = 40_000, n = max(2, side / 3), bend = [0, -430, 90, 520, 260, -200, -380, 60, 300]
        var up: [MM] = [], down: [MM] = []
        for i in 0...n {
            let x = e + (size - 2 * e) * i / n, mid = i == 0 || i == n
            north.append(MM(x + (mid ? 0 : dice.i(-60, 60) * 1000), size * 47 / 100 + bend[i % bend.count] * 1000 * side / 25))
            up.append(MM(x + (mid ? 0 : dice.i(-220, 220) * 1000), e))
            down.append(MM(x + (mid ? 0 : dice.i(-220, 220) * 1000), size - e))
        }
        // the southern quay: 160 m further on, square to the river
        for i in 0...n {
            let a = TestTown.D(north[max(i - 1, 0)]), b = TestTown.D(north[min(i + 1, n)]), d = TestTown.unit(b - a),
                q = TestTown.D(north[i]) + D2(-d.y, d.x) * 160_000
            south.append(i == 0 || i == n ? MM(north[i].x, Int(q.y)) : TestTown.R(q))
        }
        var big: [Kind] = []
        for i in 0...n {
            big.append(
                i == 0 || i == n
                    ? TestTown.rim
                    : Kind(cls: 3, wide: [21_000, 17_000, 24_000][i % 3], walk: [7_000, 6_000, 8_500][i % 3], name: named()))
        }
        for i in 0..<n {
            let q = TestTown.quay
            for (a, b, k) in [
                (up[i], up[i + 1], TestTown.rim), (down[i], down[i + 1], TestTown.rim), (north[i], north[i + 1], q),
                (south[i], south[i + 1], q)
            ] { streets.append((a, b, k)) }
            split(Face(p: [up[i], up[i + 1], north[i + 1], north[i]], s: [TestTown.rim, big[i + 1], q, big[i]], old: 0), 0)
            split(Face(p: [south[i], south[i + 1], down[i + 1], down[i]], s: [q, big[i + 1], TestTown.rim, big[i]], old: 0), 0)
        }
        for i in 0...n {
            streets.append((up[i], north[i], big[i]))
            streets.append((south[i], down[i], big[i]))
            if i > 0 && i < n {
                var b = big[i]
                b.flags = PlanEdge.bridge
                streets.append((north[i], south[i], b))
            }
        }
    }
    mutating func named() -> Int {
        names.append("Essai \(names.count)")
        return names.count - 1
    }
    static func oldness(_ p: D2, _ size: Int) -> Double {
        let c = D2(Double(size) * 0.46, Double(size) * 0.38), d = len(p - c) / (Double(size) * 0.17)
        return max(0, 1 - d * d * 0.5)
    }

    /// a junction that is already there, close to p on the same line
    func known(_ p: MM, _ a: MM, _ b: MM, _ reach: Double) -> MM? {
        var best: MM? = nil, bd = reach
        for i in -1...1 {
            for j in -1...1 {
                for q in cells[(p.x / 20_000 + i) * 100_000 + p.y / 20_000 + j] ?? [] {
                    let d = TestTown.len(TestTown.D(q) - TestTown.D(p))
                    if d < bd && off(q, a, b) < 3 {
                        bd = d
                        best = q
                    }
                }
            }
        }
        return best
    }
    func off(_ p: MM, _ a: MM, _ b: MM) -> Double {
        let d = b - a
        return abs(Double(turn(a, b, p))) / Double(max(d.sq, 1)).squareRoot()
    }

    mutating func split(_ f: Face, _ depth: Int) {
        let p = f.p.map(TestTown.D), area = TestTown.size(p) / 1e6, mid = p.reduce(D2(0, 0), +) / Double(p.count),
            old = TestTown.oldness(mid, size), far = depth == 0 ? 0 : 1
        let goal = (4200 + 15000 * pow(dice.f(), 2)) * (old > 0.3 ? 0.5 : 1)
        if far == 1 && area < goal {
            blocks.append(Face(p: f.p, s: f.s, old: old))
            return
        }
        let steep = TestTown.rise(mid.x / 1000 + 20, mid.y / 1000) - TestTown.rise(mid.x / 1000 - 20, mid.y / 1000),
            steep2 = TestTown.rise(mid.x / 1000, mid.y / 1000 + 20) - TestTown.rise(mid.x / 1000, mid.y / 1000 - 20),
            slope = (steep * steep + steep2 * steep2).squareRoot() / 4000
        var k: Kind
        switch area {
        case 500_000...: k = Kind(cls: 2, wide: dice.i(13, 17) * 1000, walk: dice.i(45, 60) * 100)
        case 120_000...: k = Kind(cls: 1, wide: dice.i(90, 125) * 100, walk: dice.i(28, 42) * 100)
        case 32_000...:
            k = Kind(
                cls: 0, wide: old > 0.3 ? dice.i(42, 70) * 100 : dice.i(65, 90) * 100,
                walk: old > 0.3 ? dice.i(9, 16) * 100 : dice.i(18, 27) * 100)
        default:
            k = Kind(
                cls: 0, wide: old > 0.3 ? dice.i(30, 50) * 100 : dice.i(50, 72) * 100,
                walk: old > 0.3 ? dice.i(6, 12) * 100 : dice.i(14, 22) * 100)
            if old > 0.3 && dice.chance(0.16) {
                k = Kind(cls: 0, wide: dice.i(15, 24) * 100, walk: 0, flags: PlanEdge.closed)
            } else if slope > 0.09 && dice.chance(0.5) {
                k = Kind(cls: 0, wide: 3500, walk: 0, flags: PlanEdge.closed | PlanEdge.stairs)
            } else if k.wide < 5600 {
                k.flags = PlanEdge.oneway
            }
        }
        let N = p.count, room = Double(k.wide / 2 + k.walk) + (old > 0.3 ? 9_000 : 13_000)
        for _ in 0..<24 {
            // across the longer way: from a long side to whatever lies opposite
            var best = 0, bl = 0.0
            for i in 0..<N {
                let l = TestTown.len(p[(i + 1) % N] - p[i]) * dice.r(0.75, 1.1)
                if l > bl {
                    bl = l
                    best = i
                }
            }
            let a = p[best], b = p[(best + 1) % N], d = TestTown.unit(b - a), t = dice.r(0.33, 0.67)
            var s = TestTown.R(a + (b - a) * t)
            if let q = known(s, f.p[best], f.p[(best + 1) % N], dice.chance(0.06) ? 3_500 : 15_000) { s = q }
            let lean = dice.r(-0.13, 0.13) + (dice.chance(old > 0.3 ? 0.3 : 0.1) ? dice.r(-0.5, 0.5) : 0),
                n = D2(-d.y * cos(lean) - d.x * sin(lean), d.x * cos(lean) - d.y * sin(lean)), S = TestTown.D(s)
            var hit = -1, E = S
            for i in 0..<N where i != best {
                let u = p[i], v = p[(i + 1) % N] - u, den = n.x * v.y - n.y * v.x
                if abs(den) < 1e-9 { continue }
                let w = u - S, x = (w.x * v.y - w.y * v.x) / den, y = (w.x * n.y - w.y * n.x) / den
                if x > 1000 && y > 0 && y < 1 {
                    hit = i
                    E = S + n * x
                }
            }
            if hit < 0 { continue }
            var g = TestTown.R(E)
            if let q = known(g, f.p[hit], f.p[(hit + 1) % N], dice.chance(0.06) ? 3_500 : 15_000) { g = q }
            if [s, g].contains(where: { q in f.p.contains { TestTown.len(TestTown.D($0) - TestTown.D(q)) < room } }) { continue }
            let c = TestTown.unit(TestTown.D(g) - S), h = TestTown.unit(p[(hit + 1) % N] - p[hit])
            if abs(c.x * d.y - c.y * d.x) < 0.55 || abs(c.x * h.y - c.y * h.x) < 0.5 { continue }
            // one part holds the corners from the end of side `best` to the start of side `hit`
            var A = [s], sa: [Kind] = [f.s[best]], i = (best + 1) % N
            while true {
                A.append(f.p[i])
                if i == hit { break }
                sa.append(f.s[i])
                i = (i + 1) % N
            }
            sa.append(f.s[hit])
            A.append(g)
            sa.append(k)
            var B = [g], sb: [Kind] = [f.s[hit]]
            i = (hit + 1) % N
            while true {
                B.append(f.p[i])
                if i == best { break }
                sb.append(f.s[i])
                i = (i + 1) % N
            }
            sb.append(f.s[best])
            B.append(s)
            sb.append(k)
            func fine(_ q: [MM], _ w: [Kind]) -> Bool {
                let (r, _) = TestTown.inset(q.map(TestTown.D), w.map { Double($0.wide / 2 + $0.walk) })
                return !r.isEmpty && TestTown.narrow(r) > (old > 0.3 ? 9_000 : 14_000)
            }
            if !fine(A, sa) || !fine(B, sb) { continue }
            k.name = area > 32_000 || dice.chance(0.7) ? named() : 0
            let kk = k
            sa[sa.count - 1] = kk
            sb[sb.count - 1] = kk
            for q in [s, g] { cells[(q.x / 20_000) * 100_000 + q.y / 20_000, default: []].append(q) }
            var cut = kk
            cut.from = Int(Double(f.s[best].wide / 2) / abs(c.x * d.y - c.y * d.x))
            cut.to = Int(Double(f.s[hit].wide / 2) / abs(c.x * h.y - c.y * h.x))
            streets.append((s, g, cut))
            split(Face(p: A, s: sa, old: old), depth + 1)
            split(Face(p: B, s: sb, old: old), depth + 1)
            return
        }
        blocks.append(Face(p: f.p, s: f.s, old: old))
    }

    // MARK: plots
    /// a convex piece cut into houses; `out`: sides of the piece on the building line
    static func solid(_ p: [D2], _ front: [Bool], _ goal: Double, _ d: inout Dice, _ out: inout [[[MM]]]) {
        let a = size(p) / 1e6
        if a < 32 { return }
        let n = p.count
        var bl = 0.0, best = 0
        for i in 0..<n {
            let l = len(p[(i + 1) % n] - p[i])
            if l > bl {
                bl = l
                best = i
            }
        }
        if a < goal || bl < 11_000 {
            if !zip(p.indices, front).contains(where: { $1 && len(p[($0 + 1) % n] - p[$0]) > 3000 }) { return }
            let q = p.map(R)
            if area2(q) < 40_000_000 { return }
            if a > 420 && narrow(p) > 19_000 {
                let c = p.reduce(D2(0, 0), +) / Double(n), h = p.map { R(c + ($0 - c) * 0.32) }
                out.append([q, h.reversed()])
            } else {
                out.append([q])
            }
            return
        }
        let u = unit(p[(best + 1) % n] - p[best]), at = p[best] + u * bl * d.r(0.4, 0.6), w = d.r(-0.08, 0.08),
            c = unit(D2(-u.y - u.x * w, u.x - u.y * w))
        let s = D(R(at)), T = Array(0..<n)
        for (dir, f) in [(c, 1), (c * -1, 2)] {
            _ = f
            let (q, t) = cut(p, T, s, dir, -1)
            if !q.isEmpty { solid(q, t.map { $0 >= 0 && front[$0] }, goal, &d, &out) }
        }
    }

    /// houses round a yard; false when the block is too small for that
    static func ring(_ p: [D2], _ depth: Double, _ d: inout Dice, _ out: inout [[[MM]]]) -> Bool {
        let n = p.count, (I, t) = inset(p, [Double](repeating: depth, count: n))
        if I.count != n || t != Array(0..<n) || narrow(I) < 7_000 { return false }
        var cuts: [[(D2, D2, Double)]] = []
        let deep = min(narrow(I) * 0.3, 5_000)
        for i in 0..<n {
            let a = p[i], b = p[(i + 1) % n], u = unit(b - a), m = D2(-u.y, u.x) * depth, x = ((I[i] - a) * u).sum(),
                y = ((I[(i + 1) % n] - a) * u).sum(), l = y - x
            if l < 7_000 { return false }
            var c: [Double] = []
            var g = x + d.r(2_600, 6_500)
            let e = y - d.r(2_600, 6_500)
            if g > e {
                c = [(x + y) / 2]
            } else {
                while g < e - 7_000 {
                    c.append(g)
                    g += d.chance(0.12) ? d.r(19_000, 27_000) : d.r(9_000, 17_000)
                }
                if e - (c.last ?? -1e9) < 7_000 && c.count > 1 { c.removeLast() }
                c.append(e)
            }
            cuts.append(c.map { (a + u * $0, a + u * $0 + m, $0 - x) })
        }
        for i in 0..<n {
            let h = (i + n - 1) % n, l = cuts[h].last!, f = cuts[i][0]
            out.append([[l.0, p[i], f.0, f.1, I[i], l.1].map(R)])
            let a = p[i], b = p[(i + 1) % n], u = unit(b - a), m = D2(-u.y, u.x), L = len(I[(i + 1) % n] - I[i])
            for k in 1..<max(cuts[i].count, 1) {
                let q = cuts[i][k - 1], r = cuts[i][k], w = r.2 - q.2, clear = q.2 > deep + 7_500 && r.2 < L - deep - 7_500
                var o = [q.0, r.0, r.1, q.1]
                if clear && d.chance(0.45) {
                    switch d.i(0, 2) {
                    case 0:
                        let e = m * d.r(1_500, deep)
                        o[2] += e
                        o[3] += e
                    case 1 where w > 9_000:
                        let e = m * deep, v = u * 4_600
                        o = [q.0, r.0, r.1 + e, r.1 + e - v, r.1 - v, q.1]
                    default:
                        let e = m * d.r(1_000, 2_500)
                        o[2] -= e
                        o[3] -= e
                    }
                }
                out.append([o.map(R)])
            }
        }
        // small houses in a large yard
        let (Y, _) = inset(I, [Double](repeating: deep + 4_500, count: n))
        if !Y.isEmpty && narrow(Y) > 7_000 && size(Y) / 1e6 > 90 && d.chance(0.7) {
            var o: [[[MM]]] = []
            solid(Y, [Bool](repeating: true, count: Y.count), 170, &d, &o)
            out += o.filter { _ in d.chance(0.55) }
        }
        return true
    }

    // MARK: the finished town
    static func make(seed: UInt64 = 75, side: Int = 25) -> (PlanFile, [PlanTile]) {
        var t = TestTown(seed: seed, side: side), f = PlanFile()
        f.name = "Ville d'essai"
        f.credits = "Invented town no. \(seed), version \(version). Not a real place."
        f.names = t.names
        // streets drawn together: where one ends on another, both get a junction
        let g = Flat(MM(0, 0), MM(t.size, t.size), cell: 20_000)
        for (i, s) in t.streets.enumerated() { g.line(s.0, s.1, area: Int32(i)) }
        var number: [Int32: Int] = [:]
        for e in g.eu.indices where g.live[e] && !g.own[e].isEmpty {
            let k = t.streets[Int(g.own[e][0].area)].2
            for v in [g.eu[e], g.ev[e]] where number[v] == nil {
                number[v] = f.nodes.count
                f.nodes.append(PlanNode(p: g.pts[Int(v)]))
            }
            f.edges.append(PlanEdge(a: number[g.eu[e]]!, b: number[g.ev[e]]!, cls: k.cls, wide: k.wide / 10, flags: k.flags, name: k.name))
        }
        var tiles = (0..<(side * side)).map { i in
            PlanTile(
                x: i % side, z: i / side,
                heights: (0..<(PlanTile.side * PlanTile.side)).map {
                    spot(i % side * 16 + $0 % PlanTile.side, i / side * 16 + $0 / PlanTile.side)
                })
        }
        func box(_ r: [MM]) -> (ClosedRange<Int>, ClosedRange<Int>) {
            let S = PlanTile.size, x = r.map(\.x), y = r.map(\.y)
            func c(_ v: Int) -> Int { min(max(v, 0), side - 1) }
            return (c((x.min()! - 1) / S)...c((x.max()! + 1) / S), c((y.min()! - 1) / S)...c((y.max()! + 1) / S))
        }
        func add(_ a: PlanArea) {
            let (xs, ys) = box(a.rings[0])
            for z in ys {
                for x in xs where PlanFile.touches(a.rings, tiles[z * side + x].lo, tiles[z * side + x].hi) {
                    tiles[z * side + x].areas.append(a)
                }
            }
        }
        var next = 1
        func id() -> Int {
            next += 1
            return next - 1
        }
        // the land outside, the river, its two banks, the bridges
        let far = t.size + 200_000, half = Double(rim.wide / 2 + rim.walk), e = 40_000 - Int(half)
        add(
            PlanArea(
                id: id(), kind: .lawn,
                rings: [
                    [MM(-200_000, -200_000), MM(far, -200_000), MM(far, far), MM(-200_000, far)],
                    [MM(e, e), MM(e, t.size - e), MM(t.size - e, t.size - e), MM(t.size - e, e)]
                ]))
        let walk = 40_000 - rim.wide / 2
        add(
            PlanArea(
                id: id(), kind: .walk,
                rings: [
                    [MM(e, e), MM(t.size - e, e), MM(t.size - e, t.size - e), MM(e, t.size - e)],
                    [MM(walk, walk), MM(walk, t.size - walk), MM(t.size - walk, t.size - walk), MM(t.size - walk, walk)]
                ]))
        func bank(_ d: Double) -> [MM] {
            func shift(_ l: [MM], _ s: Double) -> [MM] {
                l.indices.map { i in
                    let u = unit(D(l[min(i + 1, l.count - 1)]) - D(l[max(i - 1, 0)]))
                    return R(D(l[i]) + D2(-u.y, u.x) * s)
                }
            }
            var a = shift(t.north, d), b = shift(t.south, -d)
            a[0].x = e
            b[0].x = e
            a[a.count - 1].x = t.size - e
            b[b.count - 1].x = t.size - e
            return a + b.reversed()
        }
        let kerb = Double(quay.wide / 2), top = kerb + Double(quay.walk)
        add(PlanArea(id: id(), kind: .walk, rings: [bank(kerb)]))
        add(PlanArea(id: id(), kind: .open, rings: [bank(top)]))
        add(PlanArea(id: id(), kind: .quay, level: -1, h: -480, rings: [bank(top)]))
        add(PlanArea(id: id(), kind: .water, level: -1, h: -640, rings: [bank(top + 9_000)]))
        for s in t.streets where s.2.flags & PlanEdge.bridge != 0 {
            let a = D(s.0), b = D(s.1), u = unit(b - a), n = D2(-u.y, u.x)
            for (k, w) in [(Ground.square, Double(s.2.wide / 2 + s.2.walk)), (.road, Double(s.2.wide / 2))] {
                add(
                    PlanArea(
                        id: id(), kind: k,
                        rings: [[a + u * (kerb) - n * w, b - u * (kerb) - n * w, b - u * (kerb) + n * w, a + u * (kerb) + n * w].map(R)]))
            }
        }
        for s in t.streets where s.2.flags & PlanEdge.stairs != 0 {
            let a = D(s.0), b = D(s.1), u = unit(b - a), n = D2(-u.y, u.x) * Double(s.2.wide / 2)
            if len(b - a) > 24_000 {
                add(
                    PlanArea(
                        id: id(), kind: .stairs,
                        rings: [[a + u * 8_000 - n, b - u * 8_000 - n, b - u * 8_000 + n, a + u * 8_000 + n].map(R)]))
            }
        }
        for s in t.streets where s.2.flags & (PlanEdge.closed | PlanEdge.stairs) == PlanEdge.closed {
            let a = D(s.0), b = D(s.1), u = unit(b - a), n = D2(-u.y, u.x) * Double(s.2.wide / 2 + 40), g = a + u * Double(s.2.from),
                h = b - u * Double(s.2.to)
            if len(b - a) > Double(s.2.from + s.2.to) + 2_000 {
                add(PlanArea(id: id(), kind: .setts, rings: [[g - n, h - n, h + n, g + n].map(R)]))
            }
        }
        // blocks, each with dice of its own: spread over all cores
        let made = Many.map(t.blocks.count) { TestTown.block(t.blocks[$0], $0, seed) }
        for (n, m) in made.enumerated() {
            guard let m = m else { continue }
            f.blocks.append(m.0)
            add(PlanArea(id: 1_000_000 + n, kind: .walk, rings: [m.0.kerb]))
            add(PlanArea(id: 2_000_000 + n, kind: m.0.kind, rings: [m.0.front]))
            for h in m.1 {
                let (xs, ys) = box(h.rings[0]), b = h.rings[0],
                    c = MM((b.map(\.x).min()! + b.map(\.x).max()!) / 2, (b.map(\.y).min()! + b.map(\.y).max()!) / 2)
                let hx = c.x / PlanTile.size, hz = c.y / PlanTile.size
                for z in ys {
                    for x in xs {
                        let mine = x == hx && z == hz
                        if mine || PlanFile.touches(h.rings, tiles[z * side + x].lo, tiles[z * side + x].hi) {
                            var q = h
                            if !mine { q = PlanHouse(id: h.id, home: false, rings: h.rings, tall: 0, floors: 0, age: 0, roof: 0) }
                            tiles[z * side + x].houses.append(q)
                        }
                    }
                }
            }
            for i in m.2 { tiles[i.p.y / PlanTile.size * side + i.p.x / PlanTile.size].items.append(i) }
        }
        return (f, tiles)
    }

    static func block(_ f: Face, _ no: Int, _ seed: UInt64, height: (MM) -> Double = TestTown.height) -> (
        PlanBlock, [PlanHouse], [PlanItem]
    )? {
        var d = Dice(Int(seed), no)
        let p = f.p.map(D), (K, kt) = inset(p, f.s.map { Double($0.wide / 2) }),
            (B, bt) = inset(p, f.s.map { Double($0.wide / 2 + $0.walk) })
        if K.isEmpty || B.isEmpty { return nil }
        let area = size(B) / 1e6, green = no % 29 == 7 && area > 1500, kind: Ground = green ? (no % 2 == 0 ? .lawn : .sand) : .yard,
            front = B.map(R), kerb = round(K, min(4_500, narrow(K) * 0.15))
        var items: [PlanItem] = [], count = 0
        func num() -> Int {
            count += 1
            return no * 1024 + count
        }
        // along the kerb: lamps, trees, places to park
        for i in K.indices {
            let k = f.s[kt[i]], a = K[i], b = K[(i + 1) % K.count], u = unit(b - a), n = D2(-u.y, u.x), l = len(b - a),
                yaw = Int((atan2(u.x, u.y) * 180 / .pi).rounded())
            if l < 14_000 { continue }
            if k.walk > 1200 {
                var s = d.r(7_000, 12_000)
                while s < l - 6_000 {
                    items.append(PlanItem(id: num(), kind: .lamp, p: R(a + u * s + n * 500), turn: yaw))
                    s += k.walk > 5_000 ? 30_000 : 26_000
                }
            }
            if k.walk >= 4_000 {
                var s = d.r(5_000, 8_000)
                while s < l - 5_000 {
                    items.append(PlanItem(id: num(), kind: .tree, p: R(a + u * s + n * 1_300), turn: d.i(0, 359), size: d.i(700, 1300)))
                    s += 8_500
                }
            }
            if k.wide >= 6_500 && k.flags == 0 {
                var s = 11_000.0
                while s < l - 11_000 {
                    if d.chance(0.8) { items.append(PlanItem(id: num(), kind: .slot, p: R(a + u * s - n * 1_100), turn: yaw)) }
                    s += 5_800
                }
            }
        }
        if green {
            let (g, _) = inset(B, [Double](repeating: 5_000, count: B.count))
            if !g.isEmpty {
                let lo = D2(g.map(\.x).min()!, g.map(\.y).min()!), hi = D2(g.map(\.x).max()!, g.map(\.y).max()!)
                var y = lo.y
                while y < hi.y {
                    var x = lo.x + d.r(0, 4_000)
                    while x < hi.x {
                        let q = D2(x + d.r(-1500, 1500), y + d.r(-1500, 1500))
                        if winds(g.map(R), R(q)) != 0 && d.chance(0.6) {
                            items.append(PlanItem(id: num(), kind: .tree, p: R(q), turn: d.i(0, 359), size: d.i(900, 1600)))
                        }
                        x += 9_000
                    }
                    y += 9_000
                }
            }
        }
        var plots: [[[MM]]] = []
        if !green {
            let deep = f.old > 0.3 ? d.r(8_500, 11_500) : d.r(10_500, 14_500)
            if !ring(B, deep, &d, &plots) {
                plots = []
                solid(B, [Bool](repeating: true, count: B.count), f.old > 0.3 ? 170 : 260, &d, &plots)
            }
        }
        plots = plots.map { r in
            r.map { q in
                var o: [MM] = []
                for v in q where o.last != v { o.append(v) }
                if o.count > 1 && o.first == o.last { o.removeLast() }
                return o
            }
        }.filter { $0[0].count > 2 && area2($0[0]) > 0 }
        // corners of the neighbours on my walls become corners of mine, so that every party wall belongs to exactly two houses
        let all = plots.flatMap { $0.flatMap { $0 } }
        plots = plots.map {
            $0.map { r in
                var o: [MM] = []
                for i in r.indices {
                    let a = r[i], b = r[(i + 1) % r.count], v = b - a
                    o.append(a)
                    var on: [(Int, MM)] = []
                    for q in all {
                        let w = q - a, s = w.x * v.x + w.y * v.y
                        if s > 0 && s < v.sq {
                            let c = Double(turn(a, b, q))
                            if c * c <= 9 * Double(v.sq) && !on.contains(where: { $0.1 == q }) { on.append((s, q)) }
                        }
                    }
                    for (_, q) in on.sorted(by: { $0.0 < $1.0 }) where q != o.last! { o.append(q) }
                }
                return o
            }
        }
        let age = f.old > 0.3 ? 1 : (f.old > 0.08 ? 2 : [3, 3, 3, 5, 3, 6, 3, 7][(no / 40) % 8])
        var tall: [Int] = [], floors: [Int] = []
        for _ in plots {
            let wide = f.s.map(\.wide).max()!,
                n = age == 7 ? d.i(5, 10) : (age == 6 ? d.i(5, 9) : (wide > 11_000 ? d.i(5, 7) : (wide > 6_000 ? d.i(4, 6) : d.i(3, 5))))
            floors.append(n)
            tall.append((age >= 6 ? 330 + (n - 1) * 285 : 400 + (n - 1) * 315) + d.i(-20, 25))
        }
        struct Side: Hashable { var a: MM, b: MM }
        var who: [Side: Int] = [:]
        for (h, r) in plots.enumerated() { for q in r { for i in q.indices { who[Side(a: q[i], b: q[(i + 1) % q.count])] = h } } }
        var houses: [PlanHouse] = [], bases: [Int] = []
        let lines = B.indices.map { (front[$0], front[($0 + 1) % B.count]) }
        func open(_ a: MM, _ b: MM) -> Bool {
            lines.contains { l in
                [a, b].allSatisfy {
                    let v = l.1 - l.0, w = $0 - l.0, s = w.x * v.x + w.y * v.y
                    let c = Double(turn(l.0, l.1, $0))
                    return s > -3000 * 1000 && s < v.sq + 3000 * 1000 && c * c <= 16 * Double(v.sq)
                }
            }
        }
        for r in plots {
            var top = -1e9, any = -1e9
            for q in r {
                for i in q.indices {
                    let a = q[i], b = q[(i + 1) % q.count], h = max(height(a), height(b))
                    any = max(any, h)
                    if open(a, b) { top = max(top, h) }
                }
            }
            bases.append(Int((top > -1e8 ? top : any).rounded(.up)))
        }
        for (h, r) in plots.enumerated() {
            let sides = r.map { q in
                q.indices.map { i -> PlanSide in
                    let a = q[i], b = q[(i + 1) % q.count]
                    if let o = who[Side(a: b, b: a)], o != h { return PlanSide(kind: .party, to: bases[o] + tall[o]) }
                    return PlanSide(kind: open(a, b) ? .street : .yard)
                }
            }
            houses.append(
                PlanHouse(
                    id: no * 1024 + h, rings: r, sides: sides, base: bases[h], tall: tall[h], floors: floors[h], age: age,
                    roof: d.chance(0.06) ? 0 : (age >= 5 ? 3 : (age == 3 ? 1 : 2))))
        }
        _ = bt
        return (PlanBlock(id: no, kind: kind, kerb: kerb, front: front), houses, items)
    }
}

/// the same work for many things, spread over all cores; the result is in order
enum Many {
    static func map<T>(_ n: Int, part: Int = 32, _ f: @escaping (Int) -> T) -> [T] {
        if n == 0 { return [] }
        let p = UnsafeMutablePointer<T?>.allocate(capacity: n)
        p.initialize(repeating: nil, count: n)
        defer {
            p.deinitialize(count: n)
            p.deallocate()
        }
        DispatchQueue.concurrentPerform(iterations: (n + part - 1) / part) { k in
            for i in (k * part)..<min((k + 1) * part, n) { p[i] = f(i) }
        }
        return (0..<n).map { p[$0]! }
    }
}

extension PlanFile {
    /// does an outline reach into a square?
    static func touches(_ rings: [[MM]], _ lo: MM, _ hi: MM) -> Bool {
        if let b = rings.first {
            if b.map(\.x).max()! < lo.x || b.map(\.x).min()! > hi.x || b.map(\.y).max()! < lo.y || b.map(\.y).min()! > hi.y { return false }
        }
        for r in rings {
            for i in r.indices {
                let a = r[i], b = r[(i + 1) % r.count]
                if max(a.x, b.x) < lo.x || min(a.x, b.x) > hi.x || max(a.y, b.y) < lo.y || min(a.y, b.y) > hi.y { continue }
                var s = 0
                for c in [lo, MM(hi.x, lo.y), hi, MM(lo.x, hi.y)] {
                    let t = turn(a, b, c)
                    s |= t > 0 ? 1 : (t < 0 ? 2 : 3)
                }
                if s == 3 { return true }
            }
        }
        let c = MM((lo.x + hi.x) / 2, (lo.y + hi.y) / 2)
        return rings.reduce(0) { $0 + winds($1, c) } != 0
    }
}

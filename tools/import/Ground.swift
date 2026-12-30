import Foundation

/// One piece of the street plan as it goes into the flat map. n: its number in the file it came from; level: 0 street, -1 river bank
struct Street { var kind: Ground, level = 0, rings: [[MM]], from: Source.Layer, n: Int, id = 0, hand = false }

/// The surveyed heights, sorted into road level and pavement level. On a kerb the city measured twice, 9 cm apart: the point on the
/// line is the gutter, the other one the top of the kerb.
struct Spots {
    enum Role: UInt8 { case single, low, high }
    var p: [MM] = [], y: [Double] = [], role: [Role] = [], mate: [Int] = [], dots = Dots(5000)  // y in cm over sea level (city system)
    init(_ s: [Shape], _ log: Log) {
        for h in s {
            guard let v = h.num("altitude_en_metre") else {
                log.add("heights without a number, left out")
                continue
            }
            p.append(h.at)
            y.append((v * 100).rounded())
            dots.add(h.at)
        }
        role = p.map { _ in .single }
        mate = p.map { _ in -1 }
        for i in p.indices where mate[i] < 0 {
            guard let j = dots.around(p[i], 120).first(where: { $0.i != i })?.i, mate[j] < 0,
                dots.around(p[j], 120).first(where: { $0.i != j })?.i == i
            else { continue }
            mate[i] = j
            mate[j] = i
            if y[i] != y[j] {
                let lo = y[i] < y[j] ? i : j
                role[lo] = .low
                role[i + j - lo] = .high
            }
        }
    }
}

/// The town while it is being made. Each part of the work is an extension in a file of its own.
final class Town {
    var trafficReport: [String] = []
    var gardens: Gardens?
    var district: District?
    let area: Area, src: Source, log = Log(), lo: MM, hi: MM, box: [MM], proof: [MM]
    var spots: Spots, streets: [Street] = [], homes: [Plot] = [], moves: [Double] = [], blockLine: Segs! = nil, streetAt: Finder! = nil
    /// the flat map of street level: the plan, what each number in it means, and the winner for every triangle (-1: nothing known)
    var map: Flat! = nil, labels: [Label] = [], piece: [Int32] = [], stripLabel = -1, river: [Int] = [], low: [(Int, Ground)] = [],
        // sheds: buildings only the volume file knows; rimPlots, onPlot: open ground of plots at the rim
        sheds: [Shed] = [], rimPlots: [[[MM]]] = [], onPlot: [Bool] = []
    /// the finished levels
    var street: Level! = nil, river1: Level! = nil, ground: Heights! = nil
    var streetHeights: [[[Int]]] = [], riverHeights: [[[Int]]] = []  // cm at every corner of every piece
    var built: [Built] = [], lost: [Int] = []
    var net: Net! = nil, crossings: [Crossing] = [], file = PlanFile(), items: [PlanItem] = [], wallGates: [P2] = [],
        // doorStop: where the way to a house begins, by its number in `built`
        openings: [(P2, Double)] = [], doorStop: [Int] = [], apart: [String] = [], mainWalk = 0
    lazy var streetFind = Finder(street.f)
    lazy var riverFind = Finder(river1.f)
    // piece of the map -> its house; ground height of a house by the house file in cm, nil where it cannot be right
    var drive: Drive! = nil, land: Land! = nil, houseOf: [Int: Int] = [:], fileGround: [Double?] = []
    // sides with a kerb; corners on the edge of the roadway: how many sides with and without one
    var kerbed: [[[Bool]]] = [], edgeOf: [MM: SIMD2<Int32>] = [:]
    /// heights that mean river bank, in cm: some of a piece must lie below the first, a share of it below the second
    static let bank = (3050.0, 3180.0)
    init(_ s: Source, area: Area, outline: String = "area6.geojson", original: Source? = nil) {
        self.area = area
        src = s
        let bounds = Area.ring(area.box)
        proof = Area.ring(area.proof)
        let t = PlanTile.size
        func tile(_ v: Int) -> Int { Int((Double(v) / Double(t)).rounded(.down)) }
        lo = MM(tile(bounds.map(\.x).min()!) * t, tile(bounds.map(\.y).min()!) * t)
        hi = MM((tile(bounds.map(\.x).max()!) + 1) * t, (tile(bounds.map(\.y).max()!) + 1) * t)
        box = area.boundary(outline, lo, hi)
        if let original { s.extend(original, into: box) }
        spots = Spots(s[.height], log)
    }

    /// which pairs of outlines cover the same ground, in m2
    static func shared(_ r: [[[MM]]], _ lo: MM, _ hi: MM) -> [(Int, Int, Double)] {
        let f = Flat(lo, hi)
        for (i, x) in r.enumerated() { f.add(x, area: Int32(i)) }
        f.build()
        var pair: [SIMD2<Int32>: Int] = [:]
        for t in 0..<f.count {
            let g = f.regions[Int(f.region[t])]
            if g.count < 2 { continue }
            let s = g.filter { $0.turn != 0 }.map(\.area).sorted()
            for i in s.indices { for j in s.indices where j > i { pair[SIMD2(s[i], s[j]), default: 0] += f.size2(t) } }
        }
        return pair.sorted { ($0.key.x, $0.key.y) < ($1.key.x, $1.key.y) }.map { (Int($0.key.x), Int($0.key.y), Double($0.value) / 2e6) }
    }

    /// 1. the pieces of the street plan: which level they lie on, second copies out
    func gather() {
        let kinds: [(Source.Layer, Ground)] = [
            (.road, .road), (.walk, .walk), (.mixed, .mixed), (.strip, .isle), (.isle, .isle), (.stairs, .stairs)
        ]
        for (l, k) in kinds {
            var part: [Street] = []
            for s in src[l] {
                let a = m2(s.rings)
                if a < 0.3 {
                    log.add("scraps under 0.3 m2 of the street plan, left out")
                    log.note("scrap", "\(l) \(s.n) at \(Log.place(s.at)), \(String(format: "%.2f", a)) m2")
                    continue
                }
                var q = Street(kind: k == .isle && a > 400 ? .square : k, rings: s.rings, from: l, n: s.n)
                let y = heights(in: s.rings, near: l == .stairs ? 400 : 0)
                if l == .stairs {
                    if let m = y.min(), m < 3250 { q.level = -1 }
                } else if let m = y.min(), m < Town.bank.0, Double(y.filter { $0 < Town.bank.1 }.count) >= 0.15 * Double(y.count) {
                    q.level = -1
                }
                part.append(q)
            }
            // a second version of the same place: nearly all of the smaller one lies in the larger one, on the same level
            var out = Set<Int>()
            for (i, j, a) in Town.shared(part.map(\.rings), lo, hi) {
                let x = m2(part[i].rings), y = m2(part[j].rings)
                if a > 0.8 * min(x, y) && part[i].level == part[j].level {
                    let k = x < y ? i : j
                    if out.insert(k).inserted {
                        log.add("second copies in the street plan, left out")
                        log.note(
                            "copy",
                            "\(l) \(part[k].n) at \(Log.place(middle(part[k].rings[0]))), \(Int(min(x, y))) m2, lies in "
                                + "\(part[i + j - k].n)"
                        )
                    }
                }
            }
            streets += part.enumerated().filter { !out.contains($0.offset) }.map(\.element)
        }
        streets += missingQuays()
        findLost()
        // small pieces without a height of their own that lie among pieces of the bank belong to it
        let low = streets.filter { $0.level < 0 }
        log.add("pieces of the street plan on the river bank", low.count)
    }
    func heights(in r: [[MM]], near: Double) -> [Double] {
        spots.dots.box(r[0], Int(near)).filter { within(r, spots.p[$0]) || (near > 0 && away(D(spots.p[$0]), r[0]) < near) }.map {
            spots.y[$0]
        }
    }
}

/// A house outline while it is being placed. raw: as surveyed
struct Plot { var id: Int, n: Int, raw: [[MM]], rings: [[MM]], s: Shape, inside: Bool, moved = false }
/// an edge of an outline by its two corners
struct Side: Hashable { var a: MM, b: MM }

extension Town {
    /// 2. houses are pulled to the block line, corner by corner. Corners shared by neighbours move together, so party walls stay closed.
    func pull() {
        for s in src[.house] {
            homes.append(
                Plot(id: s.int("OBJECTID"), n: s.n, raw: s.rings, rings: s.rings, s: s, inside: within([box], R(middle(s.rings[0])))))
        }
        // buildings only the volume file knows: their height follows from their floors, the ground from the houses round them
        let feet = homes.map { ($0.s.num("al_med_mnt") ?? 0, middle($0.raw[0])) }
        for (i, q) in sheds.enumerated() {
            let c = middle(q.rings[0]), near = feet.map { ($0.0, len($0.1 - c)) }.sorted { ($0.1, $0.0) < ($1.1, $1.0) }.prefix(7).map(\.0),
                tall = q.floors == 0 ? 3.4 : floorTop[min(q.floors, 10)]
            let id = 10_000_000 + q.n
            if homes.contains(where: { $0.id == id }) { continue }
            homes.append(
                Plot(
                    id: id, n: src[.house].count + i, raw: q.rings, rings: q.rings,
                    s: Shape(
                        n: src[.house].count + i, rings: q.rings,
                        p: [
                            "OBJECTID": id as NSNumber, "al_med_mnt": mid(near) as NSNumber, "h_med": tall as NSNumber,
                            "h_max": (tall + (q.floors > 2 ? 3 : 0.3)) as NSNumber, "c_perconst": 99 as NSNumber,
                            "n_sq_pc": q.plot as NSNumber, "c_forme_toit": (q.floors < 3 ? 1 : 0) as NSNumber
                        ]), inside: within([box], R(c))))
            log.add("buildings the house file leaves out, taken from the volume file")
            log.add("m2 of them", Int(m2(q.rings)))
            if q.floors > 0 { log.add("of them with upper floors") }
        }
        // their corners on a house wall move with that wall, and the corners of houses on their walls become corners of theirs
        let firstShed = src[.house].count, walls = Segs(4000), corners = Dots(4000, homes[..<firstShed].flatMap { $0.raw.flatMap { $0 } })
        var on: [MM: (MM, MM, Double)] = [:]
        for h in homes[..<firstShed] { for r in h.raw { walls.add(r) } }
        for i in homes.indices.dropFirst(firstShed) {
            homes[i].raw = homes[i].raw.map { r in
                var o: [MM] = []
                for j in r.indices {
                    let a = D(r[j]), b = D(r[(j + 1) % r.count]), l = len(b - a)
                    o.append(corners.around(r[j], 6).first.map { corners.p[$0.i] } ?? r[j])
                    for c in corners.box([r[j], r[(j + 1) % r.count]], 5).compactMap({ k -> (Double, MM)? in
                        let q = onto(a, b, D(corners.p[k]))
                        return len(q.0 - D(corners.p[k])) < 4 && q.1 * l > 10 && (1 - q.1) * l > 10 ? (q.1, corners.p[k]) : nil
                    }).sorted(by: { $0.0 < $1.0 }) where c.1 != o[o.count - 1] { o.append(c.1) }
                }
                return o
            }
            for v in homes[i].raw.flatMap({ $0 }) where corners.around(v, 0).isEmpty {
                let g = walls.nearest(D(v), 6)
                if g.i >= 0 {
                    let s = walls.s[g.i]
                    on[v] = (R(s.a), R(s.b), onto(s.a, s.b, D(v)).1)
                }
            }
        }
        let f = Flat(lo, hi)
        for (i, s) in streets.enumerated() { f.add(s.rings, area: Int32(i)) }
        f.build()
        let line = Segs(2000)
        for r in f.rings({ !f.regions[$0].isEmpty }) { line.add(r) }
        blockLine = line
        streetAt = Finder(f)
        // sides without a twin are open; the corners at their ends may move
        var sides = Set<Side>()
        for h in homes { for r in h.raw { for i in r.indices { sides.insert(Side(a: r[i], b: r[(i + 1) % r.count])) } } }
        var pulls: [MM: [(P2, Double)]] = [:]  // corner: lines it should lie on, as direction across and place
        for h in homes {
            for r in h.raw {
                for i in r.indices {
                    let a = r[i], b = r[(i + 1) % r.count]
                    if sides.contains(Side(a: b, b: a)) { continue }
                    let d = unit(D(b) - D(a)), l = len(D(b) - D(a))
                    if l < 300 { continue }
                    for (v, s) in [(a, D(a) + d * min(400, l / 2)), (b, D(b) - d * min(400, l / 2))] {
                        let g = line.nearest(s, 400) { dot(unit(line.s[$0].b - line.s[$0].a), d) < -0.978 }
                        if g.i < 0 { continue }
                        let q = line.s[g.i], n = inward(unit(q.b - q.a))
                        pulls[v, default: []].append((n, dot(n, q.a)))
                    }
                }
            }
        }
        var to: [MM: MM] = [:]
        let most = 350.0
        for (v, c) in pulls {
            let p = D(v)
            func solve(_ c: [(P2, Double)]) -> P2 {
                var a = 0.01, b = 0.0, e = 0.01, x = 0.0, y = 0.0
                for (n, k) in c {
                    let o = k - dot(n, p)
                    a += n.x * n.x
                    b += n.x * n.y
                    e += n.y * n.y
                    x += n.x * o
                    y += n.y * o
                }
                let q = a * e - b * b
                return P2((x * e - y * b) / q, (y * a - x * b) / q)
            }
            var s = solve(c)
            if len(s) > most { s = c.map { solve([$0]) }.min { (len($0), $0.x, $0.y) < (len($1), $1.x, $1.y) }! }
            if len(s) <= most, R(p + s) != v { to[v] = R(p + s) }
        }
        func moved(_ p: MM) -> MM {
            if let w = on[p], to[w.0] != nil || to[w.1] != nil {
                let a = D(to[w.0] ?? w.0), b = D(to[w.1] ?? w.1)
                return R(a + (b - a) * w.2)
            }
            return to[p] ?? p
        }
        func apply() {
            for i in homes.indices {
                homes[i].rings = homes[i].raw.map { r in
                    var o: [MM] = []
                    for p in r {
                        let q = moved(p)
                        if q != o.last { o.append(q) }
                    }
                    if o.count > 1 && o.first == o.last { o.removeLast() }
                    return o
                }
                homes[i].moved = homes[i].rings != homes[i].raw
            }
        }
        func crossed(_ r: [MM]) -> Bool {
            let n = r.count
            if n < 3 { return true }
            for i in 0..<n {
                let a = r[i], b = r[(i + 1) % n]
                for j in (i + 1)..<n where j != i + 1 && !(i == 0 && j == n - 1) {
                    let c = r[j], d = r[(j + 1) % n]
                    if (turn(a, b, c) > 0) != (turn(a, b, d) > 0) && (turn(c, d, a) > 0) != (turn(c, d, b) > 0) { return true }
                }
            }
            return false
        }
        // whatever does not come out as a sound outline, or runs into another house, goes back to where it was
        let before = Dictionary(uniqueKeysWithValues: Town.shared(homes.map(\.raw), lo, hi).map { (SIMD2($0.0, $0.1), $0.2) })
        var undone = Set<Int>()
        for _ in 0..<8 {
            apply()
            var bad = Set<Int>()
            for (i, h) in homes.enumerated() where h.moved {
                let a = m2(h.raw), b = m2(h.rings)
                if h.rings.contains(where: { crossed($0) }) || h.rings.count != h.raw.count || abs(a - b) > max(1, 0.06 * a)
                    || zip(h.rings, h.raw).contains(where: { (area2($0) > 0) != (area2($1) > 0) })
                {
                    bad.insert(i)
                }
            }
            for (i, j, a) in Town.shared(homes.map(\.rings), lo, hi) where a > 0.05 + (before[SIMD2(i, j)] ?? 0) {
                bad.insert(i)
                bad.insert(j)
            }
            if bad.isEmpty { break }
            undone.formUnion(bad)
            for i in bad { for r in homes[i].raw { for p in r { to[p] = nil } } }
        }
        apply()
        let far = to.map { len(D($0.key) - D($0.value)) }.sorted()
        log.add("house corners pulled to the block line", to.count)
        log.add("houses with a pulled corner", homes.filter(\.moved).count)
        log.add("houses left as surveyed because pulling would spoil them", undone.count)
        moves = far
    }
}

/// What a piece of the flat map is and where it comes from. n: number in its file, or below zero for pieces that had to be made
struct Label { var kind: Ground, level = 0, from: Source.Layer?, n: Int, rank: Int, id = 0 }

extension Town {
    /// kerb strokes joined to closed outlines, for the small islands that the island file does not hold
    func loops() -> [[MM]] {
        var left: [[MM]] = [], out: [[MM]] = []
        for s in src[.kerb] {
            let r = s.rings[0]
            if r.count < 2 { continue }
            if r.count > 3 && (r[0] - r[r.count - 1]).sq < 400 { out.append(Array(r.dropLast())) } else { left.append(r) }
        }
        var ends = Dots(1000)
        for r in left {
            ends.add(r[0])
            ends.add(r[r.count - 1])
        }
        var used = left.map { _ in false }
        for i in left.indices where !used[i] {
            used[i] = true
            var p = left[i]
            while (p[0] - p[p.count - 1]).sq > 400 {
                guard let e = ends.around(p[p.count - 1], 20).first(where: { !used[$0.i / 2] })?.i else { break }
                let j = e / 2
                used[j] = true
                p += (e % 2 == 0 ? left[j] : left[j].reversed()).dropFirst()
            }
            if p.count > 3 && (p[0] - p[p.count - 1]).sq <= 400 {
                p.removeLast()
                out.append(p)
            }
        }
        return out.map { area2($0) < 0 ? $0.reversed() : $0 }
    }

    /// 3. everything on street level into one flat map. The rank says who wins where two pieces overlap.
    func lay() {
        labels = streets.map { s in
            Label(
                kind: s.level < 0 ? .open : s.kind, level: s.level, from: s.from, n: s.n,
                rank: s.level < 0
                    ? 1
                    : (s.hand
                        ? 0
                        : (s.from == .stairs
                            ? 9 : (s.from == .isle ? 8 : (s.from == .strip ? 7 : (s.from == .mixed ? 6 : (s.from == .walk ? 5 : 2)))))),
                id: s.id)
        }
        let f = Flat(lo, hi)
        func add(_ r: [[MM]], _ l: Label) {
            labels.append(l)
            f.add(r, area: Int32(labels.count - 1))
        }
        for (i, s) in streets.enumerated() { f.add(s.rings, area: Int32(i)) }
        // islands known only by their kerb: closed kerb lines with roadway inside
        for r in loops() {
            let a = Double(area2(r)) / 2e6
            if a < 0.5 || a > 400 { continue }
            let c = inner(r)
            guard let t = streetAt.at(c) else { continue }
            let g = streetAt.f.regions[Int(streetAt.f.region[t])].map { streets[Int($0.area)] }
            if g.isEmpty || g.contains(where: { $0.kind != .road }) { continue }
            // small islands always lie wholly on the roadway: a loop that reaches elsewhere is a parking bay or a block
            log.add("small islands found by their kerb alone")
            log.note("island", "\(Log.place(c)), \(String(format: "%.1f", a)) m2")
            add([r], Label(kind: .isle, from: .kerb, n: -1, rank: 8))
        }
        for s in src[.cross] { add(s.rings, Label(kind: .cross, from: .cross, n: s.n, rank: 3)) }
        for h in homes { add(h.rings, Label(kind: .house, from: .house, n: h.n, rank: 20, id: h.id)) }
        // narrow gaps between a wall and the street: strips along the wall, seen only where nothing else lies
        var sides = Set<Side>()
        for h in homes { for r in h.rings { for i in r.indices { sides.insert(Side(a: r[i], b: r[(i + 1) % r.count])) } } }
        labels.append(Label(kind: .walk, from: nil, n: -2, rank: 0))
        let strip = Int32(labels.count - 1)
        stripLabel = Int(strip)
        labels.append(Label(kind: .walk, from: nil, n: -3, rank: 4))
        let edge = Int32(labels.count - 1)
        func facing(_ p: MM) -> Ground? {
            guard let t = streetAt.at(p) else { return nil }
            var best: Label? = nil
            for o in streetAt.f.regions[Int(streetAt.f.region[t])] where o.turn != 0 {
                let l = labels[Int(o.area)]
                if l.level == 0 && (best == nil || l.rank > best!.rank) { best = l }
            }
            return best?.kind
        }
        // trees that the files put on the roadway get a nose of pavement round them
        for s in src[.tree] where facing(s.at) == .road {
            let p = D(s.at)
            var best: P2? = nil
            search: for r in stride(from: 300.0, through: 4500, by: 300) {
                for k in 0..<24 {
                    let a = Double(k) * .pi / 12, d = P2(cos(a), sin(a))
                    if facing(R(p + d * r)) == .walk {
                        best = d * r
                        break search
                    }
                }
            }
            guard let b = best else { continue }
            let u = unit(b), n = inward(u) * 1200, a = p - u * 1100, e = p + b + u * 100
            f.add([[R(a - n * 0.6), R(e - n), R(e + n), R(a + n * 0.6)]], area: edge)
            log.add("trees on the roadway that got pavement round them")
        }
        for h in homes {
            for r in h.rings {
                for i in r.indices {
                    let a = r[i], b = r[(i + 1) % r.count]
                    if sides.contains(Side(a: b, b: a)) { continue }
                    let l = len(D(b) - D(a)), d = unit(D(b) - D(a)), o = P2(d.y, -d.x), n = max(1, Int(l / 250)), w = l / Double(n)
                    var from = -1, deep = 0.0, was = 0
                    // what the wall looks at: 0 nothing near, 1 street with a gap up to 0.6 m, 2 roadway straight at the wall
                    func close(_ k: Int) {
                        if from >= 0 {
                            let u = D(a) + d * max(0, Double(from) * w - 300), v = D(a) + d * min(l, Double(k) * w + 300),
                                q = o * (deep + (was == 2 ? 500 : 30))
                            f.add([[R(u), R(u + q), R(v + q), R(v)]], area: was == 2 ? edge : strip)
                            if was == 2 {
                                log.add(
                                    "metres of wall on the roadway that got a pavement of 0.5 m",
                                    Int((Double(k - from) * w / 1000).rounded()))
                            }
                            from = -1
                            deep = 0
                        }
                        was = 0
                    }
                    for k in 0..<n {
                        let p = D(a) + d * ((Double(k) + 0.5) * w) + o * 4
                        var g = facing(R(p)) == nil ? blockLine.ray(p, o, 600).d : 0
                        let s = g < 600 ? facing(R(p + o * (g + 60))) : nil,
                            now = s == nil ? 0 : (s! == .road || s! == .cross ? 2 : (g > 0 ? 1 : 0))
                        if now != was {
                            close(k)
                            was = now
                            if now > 0 { from = k }
                        }
                        if now == 0 { g = 0 }
                        deep = max(deep, g)
                    }
                    close(n)
                }
            }
        }
        for i in box.indices { f.line(box[i], box[(i + 1) % box.count]) }
        for r in rimPlots { add(r, Label(kind: .none, from: .open, n: -30, rank: -1)) }
        gardens?.constrain(self, f)
        f.build()
        if let w = f.fault(minHeight: 0.2) {
            print("flat map: \(w)")
            exit(1)
        }
        map = f
        let best = f.regions.map { r -> Int32 in
            var b: Int32 = -1
            for o in r where o.turn != 0 && labels[Int(o.area)].rank >= -1 {
                if b < 0 || (labels[Int(o.area)].rank, -o.area) > (labels[Int(b)].rank, -b) { b = o.area }
            }
            return b
        }
        piece = f.region.map { best[Int($0)] }
        onPlot = piece.map { $0 >= 0 && labels[Int($0)].n == -30 }
        for t in piece.indices where onPlot[t] { piece[t] = -1 }
    }

    /// a point well inside an outline
    func inner(_ r: [MM]) -> MM {
        let ys = r.map(\.y), a = ys.min()!, b = ys.max()!
        var best = r[0], w = -1
        for k in [0.5, 0.3, 0.7, 0.15, 0.85] {
            let y = Double(a) + Double(b - a) * k + 0.37
            var x: [Double] = []
            for i in r.indices {
                let p = D(r[i]), q = D(r[(i + 1) % r.count])
                if (p.y <= y) != (q.y <= y) { x.append(p.x + (y - p.y) * (q.x - p.x) / (q.y - p.y)) }
            }
            x.sort()
            for i in stride(from: 0, to: x.count - 1, by: 2) where Int(x[i + 1] - x[i]) > w {
                w = Int(x[i + 1] - x[i])
                best = MM(Int((x[i] + x[i + 1]) / 2), Int(y))
            }
        }
        return best
    }

    /// connected patches of the triangles for which `take` holds
    struct Patch {
        var t: [Int], area = 0.0, touch: [Int32: Double] = [:], rim = false, lo = MM(Int.max, Int.max), hi = MM(Int.min, Int.min),
            round = 0.0  // touch: metres of border with each neighbouring label
        var place: String { "\((lo.x + hi.x) / 2000),\((lo.y + hi.y) / 2000)" }
    }
    func patches(_ take: (Int) -> Bool) -> [Patch] {
        let f = map!
        var seen = [Bool](repeating: false, count: f.count), out: [Patch] = []
        for s in 0..<f.count where !seen[s] && take(s) {
            var p = Patch(t: []), st = [s]
            seen[s] = true
            while let t = st.popLast() {
                p.t.append(t)
                p.area += Double(f.size2(t)) / 2e6
                for k in 0..<3 {
                    let a = f.pts[Int(f.tv[t * 3 + k])], b = f.pts[Int(f.tv[t * 3 + (k + 1) % 3])], n = Int(f.tn[t * 3 + k])
                    p.lo = MM(min(p.lo.x, a.x), min(p.lo.y, a.y))
                    p.hi = MM(max(p.hi.x, a.x), max(p.hi.y, a.y))
                    if n < 0 {
                        p.rim = true
                        continue
                    }
                    if take(n) {
                        if !seen[n] {
                            seen[n] = true
                            st.append(n)
                        }
                    } else {
                        let l = len(D(b) - D(a)) / 1000
                        p.touch[piece[n], default: 0] += l
                        p.round += l
                    }
                }
            }
            p.t.sort()
            out.append(p)
        }
        return out
    }
}

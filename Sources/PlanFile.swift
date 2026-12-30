import Foundation

/// What the ground is, seen from above. Raw values are stored in plan files: add new ones at the end only.
/// open: nothing on this level, look at the next one below. isle: raised island in the roadway; mixed: one surface for cars and people; cross: marked crossing, on the roadway; none: beyond what is known of the town
enum Ground: UInt8, CaseIterable {
    case road, walk, yard, lawn, sand, setts, stairs, water, quay, open, house, square, isle, mixed, cross, none
    case hedge, flowerBed, sport, cemetery, gardenSteps
    /// where several areas lie on top of each other the last one in this list is seen; where there is none, there is roadway
    static let order: [Ground] =
        [
            .none, .quay, .water, .setts, .stairs, .walk, .open, .square, .road, .cross, .mixed, .isle, .yard, .lawn, .sand, .house
        ]
        + [.hedge, .flowerBed, .sport, .cemetery, .gardenSteps]
    static let rank: [Int] = Ground.allCases.map { order.firstIndex(of: $0)! }
    static func top(_ g: [Ground]) -> Ground { g.max { rank[Int($0.rawValue)] < rank[Int($1.rawValue)] } ?? .road }
}
/// a piece of ground with its whole outline, even where it reaches beyond the tile. level 0 is the street; -1 the river bank, `h` its height in cm
// y: where measured, the height of every corner in cm over sea level; two areas that meet at a kerb have different heights at the same corner
struct PlanArea: Equatable { var id: Int, kind: Ground, level: Int = 0, h: Int = 0, rings: [[MM]], y: [[Int]] = [] }
/// one side of a house. to: height of the neighbour's eaves over sea level in cm, for party walls
struct PlanSide: Equatable {
    enum Kind: UInt8 { case street, yard, party }
    var kind: Kind, to: Int = 0
}
/// `home`: built by this tile; the other tiles it touches only leave the ground out. base: cm over sea level; tall: cm from there to the eaves
/// age: 1 before 1800, 2 to 1850, 3 to 1914, 5 to 1939, 6 to 1967, 7 later, 99 not known. roof: 0 not known, 1 mansard, 2 pitched, 3 flat
struct PlanHouse: Equatable {
    var id: Int, home = true, rings: [[MM]], sides: [[PlanSide]] = [], base = 0, tall: Int, floors: Int, age: Int, roof: Int,
        more: PlanMore? = nil
    // Runtime only. Street run to an observation in the local content file.
    var fronts: [Int: Int] = [:]
    var roofRise: Double?  // surveyed rise in centimetres
}
/// a tree, lamp or parking place. turn: degrees from south towards east; size: cm
/// signal: pole of a traffic light; stone: gate stone; mouth: stairs down to the metro or a car park
struct PlanItem: Equatable {
    /// High bit of tree sort. A row inferred from a wood outline has no individual survey record.
    static let invented = 128
    enum Kind: UInt8 { case tree, lamp, slot, bench, signal, post, barrier, bin, planter, stone, mouth }
    // sort: see paris-layout.txt; wide, long in cm
    var id: Int, kind: Kind, p: MM, turn = 0, size = 0, sort = 0, wide = 0, long = 0, level = 0
}
/// what is known of a house beyond its walls. top: highest point in cm over the base; year: 0 not known; flags: 1 monument, 2 height taken from the number of floors, 4 nobody can walk in from the ground
struct PlanMore: Equatable {
    static let monument = 1, guessed = 2, closed = 4
    var year = 0, top = 0, flags = 0, spots: [PlanSpot] = []
}
/// something in a wall: ring and side of the outline, `at` cm from the side's first corner to the middle, `wide` cm. trade: what a shop sells, see paris-layout.txt; sill: height of the threshold in cm over the sea, 0 where it is that of the house; steps: up from there to the floor, below zero down
struct PlanSpot: Equatable {
    enum Kind: UInt8 { case door, gate, shop }
    var kind: Kind, ring: Int, side: Int, at: Int, wide: Int, trade = 0, sill = 0, steps = 0
}
/// a line on the ground. kerb: `step` cm high; parapet: edge above the river bank; wall, fence: between a yard or garden and the street; bus, cycle: outline of a painted lane
struct PlanLine: Equatable {
    enum Kind: UInt8 { case kerb, parapet, wall, fence, bus, cycle }
    var kind: Kind, closed = false, p: [MM], y: [Int], step = 0
    var boundary: Int? = nil  // runtime index, like PlanHouse.fronts
}

/// One square of the town, 256 m wide.
struct PlanTile: Equatable {
    static let size = 256_000, step = 16_000, side = 17
    var x: Int, z: Int, heights: [Int] = [], areas: [PlanArea] = [], houses: [PlanHouse] = [], items: [PlanItem] = [],
        lines: [PlanLine] = []  // heights: 17 x 17 points, cm
    var lo: MM { MM(x * PlanTile.size, z * PlanTile.size) }
    var hi: MM { MM((x + 1) * PlanTile.size, (z + 1) * PlanTile.size) }
}
// y: height in cm, 0 where it was not measured; lights: junction with traffic lights
struct PlanNode: Equatable { var p: MM, level = 0, y = 0, lights = false }
// wide: from one border of the street to the other, islands included, cm; a piece inside a junction has that of the street it continues. closed: also where posts leave no way for a car. seen: direction read from the traffic lights; thought: direction chosen for a street too narrow for two cars; over: crosses a lowered kerb
struct PlanEdge: Equatable {
    static let oneway = 1, bridge = 2, stairs = 4, closed = 8, seen = 16, thought = 32, over = 64
    var a: Int, b: Int, cls: Int, wide: Int, flags = 0, name = 0
}
/// a path for people. wide: free width in cm
struct PlanPath: Equatable {
    // crossing: marked; unmarked: over the roadway without a crossing; gate: through a wall, or through one house, never two (from house to house at the wall they share); yard: inside a block; door: the last steps to a house door; thought: not in the sources
    static let crossing = 1, lights = 2, stairs = 4, gate = 8, unmarked = 16, thought = 32, yard = 64, door = 128
    var a: Int, b: Int, wide: Int, flags = 0
}
/// where people walk round a block, and its building line; `kind` as in Ground: yard for ordinary blocks
struct PlanBlock: Equatable { var id: Int, kind: Ground, kerb: [MM], front: [MM] }

/// A town in one file: what holds for all of it first (streets, blocks, names), then the tiles, each to be read by itself.
struct PlanFile {
    var wholeSixth: Bool { name == "Paris 6" }
    static let magic: [UInt8] = Array("PLAN".utf8), version = 1
    // stops, paths: where people walk; layout: goes up when plots move, so that saved games know
    var name = "", layout = 1, nodes: [PlanNode] = [], edges: [PlanEdge] = [], names: [String] = [], blocks: [PlanBlock] = [],
        stops: [PlanNode] = [], paths: [PlanPath] = []
    var index: [Int: Range<Int>] = [:], data = Data(), credits = ""
    static func key(_ x: Int, _ z: Int) -> Int { (x + 4096) << 13 | (z + 4096) }

    // MARK: small numbers in few bytes
    struct Out {
        var b: [UInt8] = []
        mutating func n(_ v: Int) {
            var u = UInt64(bitPattern: Int64(v << 1 ^ v >> 63))
            while u > 127 {
                b.append(UInt8(u & 127) | 128)
                u >>= 7
            }
            b.append(UInt8(u))
        }
        mutating func s(_ v: String) {
            let u = Array(v.utf8)
            n(u.count)
            b += u
        }
        mutating func ring(_ r: [MM], _ o: MM) {
            n(r.count)
            var l = o
            for p in r {
                n(p.x - l.x)
                n(p.y - l.y)
                l = p
            }
        }
    }
    struct In {
        let p: UnsafeRawBufferPointer
        var i: Int, end: Int, bad = false
        mutating func n() -> Int {
            var u: UInt64 = 0, k: UInt64 = 0
            while i < end {
                let c = p[i]
                i += 1
                u |= UInt64(c & 127) << k
                if c < 128 { return Int(bitPattern: UInt(u >> 1)) ^ -Int(u & 1) }
                k += 7
                if k > 63 { break }
            }
            bad = true
            return 0
        }
        mutating func count() -> Int {
            let c = n()
            if c < 0 || c > end - i {
                bad = true
                return 0
            }
            return c
        }
        mutating func s() -> String {
            let c = count()
            if bad { return "" }
            defer { i += c }
            return String(decoding: UnsafeRawBufferPointer(rebasing: p[i..<(i + c)]), as: UTF8.self)
        }
        mutating func ring(_ o: MM) -> [MM] {
            let c = count()
            var l = o, r: [MM] = []
            r.reserveCapacity(c)
            for _ in 0..<c {
                l = MM(l.x + n(), l.y + n())
                r.append(l)
            }
            return r
        }
    }

    static func pack(_ t: PlanTile) -> [UInt8] {
        var o = Out()
        let c = t.lo
        o.n(t.x)
        o.n(t.z)
        var l = 0
        for h in t.heights {
            o.n(h - l)
            l = h
        }
        o.n(t.areas.count)
        for a in t.areas {
            o.n(a.id)
            o.n(Int(a.kind.rawValue))
            o.n(a.level)
            o.n(a.h)
            o.n(a.rings.count)
            for r in a.rings { o.ring(r, c) }
        }
        o.n(t.houses.count)
        for h in t.houses {
            o.n(h.id)
            o.n(h.home ? 1 : 0)
            o.n(h.rings.count)
            for r in h.rings { o.ring(r, c) }
            if h.home {
                for s in h.sides {
                    for q in s {
                        o.n(Int(q.kind.rawValue))
                        if q.kind == .party { o.n(q.to - h.base) }
                    }
                }
                for v in [h.base, h.tall, h.floors, h.age, h.roof] { o.n(v) }
            }
        }
        o.n(t.items.count)
        for q in t.items {
            o.n(q.id)
            o.n(Int(q.kind.rawValue))
            o.n(q.p.x - c.x)
            o.n(q.p.y - c.y)
            o.n(q.turn)
            o.n(q.size)
        }
        // further parts, each with its number and length: readers skip what they do not know, and a tile without them stays as it always was
        func part(_ k: Int, _ f: (inout Out) -> Void) {
            var q = Out()
            f(&q)
            o.n(k)
            o.n(q.b.count)
            o.b += q.b
        }
        if t.areas.contains(where: { !$0.y.isEmpty }) {
            part(1) { q in
                for a in t.areas {
                    q.n(a.y.isEmpty ? 0 : 1)
                    if a.y.isEmpty { continue }
                    var l = t.heights.first ?? 0
                    for r in a.y {
                        for v in r {
                            q.n(v - l)
                            l = v
                        }
                    }
                }
            }
        }
        if t.houses.contains(where: { $0.more != nil }) {
            part(2) { q in
                for h in t.houses {
                    q.n(h.more == nil ? 0 : 1)
                    guard let m = h.more else { continue }
                    for v in [m.year, m.top, m.flags, m.spots.count] { q.n(v) }
                    for s in m.spots { for v in [Int(s.kind.rawValue), s.ring, s.side, s.at, s.wide, s.trade] { q.n(v) } }
                }
            }
        }
        if t.items.contains(where: { $0.sort != 0 || $0.wide != 0 || $0.long != 0 || $0.level != 0 }) {
            part(3) { q in
                q.n(t.items.count)
                for i in t.items { for v in [i.sort, i.wide, i.long, i.level] { q.n(v) } }
            }
        }
        if !t.lines.isEmpty {
            part(4) { q in
                q.n(t.lines.count)
                for i in t.lines {
                    q.n(Int(i.kind.rawValue))
                    q.n(i.closed ? 1 : 0)
                    q.n(i.step)
                    q.ring(i.p, c)
                    var l = t.heights.first ?? 0
                    for v in i.y {
                        q.n(v - l)
                        l = v
                    }
                }
            }
        }
        if t.houses.contains(where: { $0.more?.spots.contains { $0.sill != 0 } ?? false }) {
            part(5) { q in
                for h in t.houses {
                    for s in h.more?.spots ?? [] {
                        q.n(s.sill - h.base)
                        q.n(s.steps)
                    }
                }
            }
        }
        return o.b
    }
    /// reads one tile; nil when the bytes make no sense
    static func unpack(_ p: UnsafeRawBufferPointer, _ r: Range<Int>) -> PlanTile? {
        var f = In(p: p, i: r.lowerBound, end: r.upperBound), t = PlanTile(x: 0, z: 0)
        t.x = f.n()
        t.z = f.n()
        let c = t.lo
        var l = 0, strange = false
        t.heights = (0..<(PlanTile.side * PlanTile.side)).map { _ in
            l += f.n()
            return l
        }
        for _ in 0..<f.count() {
            let id = f.n(), k = Ground(rawValue: UInt8(truncatingIfNeeded: f.n())), lv = f.n(), h = f.n(), n = f.count()
            let rs = (0..<n).map { _ in f.ring(c) }
            if let k = k { t.areas.append(PlanArea(id: id, kind: k, level: lv, h: h, rings: rs)) } else { strange = true }
        }
        for _ in 0..<f.count() {
            let id = f.n(), home = f.n() == 1, n = f.count()
            let rs = (0..<n).map { _ in f.ring(c) }
            var h = PlanHouse(id: id, home: home, rings: rs, tall: 0, floors: 0, age: 0, roof: 0)
            if home {
                var to: [[(PlanSide.Kind, Int)]] = []
                for r in rs {
                    to.append(
                        r.map { _ in
                            let k = PlanSide.Kind(rawValue: UInt8(truncatingIfNeeded: f.n())) ?? .yard
                            return (k, k == .party ? f.n() : 0)
                        })
                }
                h.base = f.n()
                h.tall = f.n()
                h.floors = f.n()
                h.age = f.n()
                h.roof = f.n()
                h.sides = to.map { $0.map { PlanSide(kind: $0.0, to: $0.0 == .party ? $0.1 + h.base : 0) } }
            }
            t.houses.append(h)
        }
        for _ in 0..<f.count() {
            let id = f.n(), k = PlanItem.Kind(rawValue: UInt8(truncatingIfNeeded: f.n())), x = f.n(), y = f.n(), a = f.n(), s = f.n()
            if let k = k { t.items.append(PlanItem(id: id, kind: k, p: MM(c.x + x, c.y + y), turn: a, size: s)) } else { strange = true }
        }
        // a kind this reader does not know: the parts would not fit the lists
        while f.i < f.end && !f.bad {
            let k = f.n(), n = f.count()
            if f.bad { break }
            var q = In(p: p, i: f.i, end: f.i + n)
            f.i += n
            if strange { continue }
            switch k {
            case 1:
                for i in t.areas.indices where q.n() == 1 {
                    var l = t.heights[0]
                    t.areas[i].y = t.areas[i].rings.map {
                        $0.map { _ in
                            l += q.n()
                            return l
                        }
                    }
                }
            case 2:
                for i in t.houses.indices where q.n() == 1 {
                    var m = PlanMore(year: q.n(), top: q.n(), flags: q.n())
                    for _ in 0..<q.count() {
                        let k = PlanSpot.Kind(rawValue: UInt8(truncatingIfNeeded: q.n())), v = (0..<5).map { _ in q.n() }
                        if let k = k { m.spots.append(PlanSpot(kind: k, ring: v[0], side: v[1], at: v[2], wide: v[3], trade: v[4])) }
                    }
                    t.houses[i].more = m
                }
            case 3:
                if q.count() == t.items.count {
                    for i in t.items.indices {
                        t.items[i].sort = q.n()
                        t.items[i].wide = q.n()
                        t.items[i].long = q.n()
                        t.items[i].level = q.n()
                    }
                }
            case 4:
                for _ in 0..<q.count() {
                    let k = PlanLine.Kind(rawValue: UInt8(truncatingIfNeeded: q.n())), z = q.n() == 1, s = q.n(), r = q.ring(c)
                    var l = t.heights[0]
                    let y = r.map { _ in
                        l += q.n()
                        return l
                    }
                    if let k = k { t.lines.append(PlanLine(kind: k, closed: z, p: r, y: y, step: s)) }
                }
            case 5:
                for i in t.houses.indices {
                    for j in (t.houses[i].more?.spots ?? []).indices {
                        t.houses[i].more!.spots[j].sill = t.houses[i].base + q.n()
                        t.houses[i].more!.spots[j].steps = q.n()
                    }
                }
            default: break
            }
            if q.bad { f.bad = true }
        }
        return f.bad ? nil : t
    }

    /// everything into one block of bytes; tiles in the order of their place, so that the same town always gives the same bytes
    func bytes(_ tiles: [PlanTile]) -> [UInt8] {
        var h = Out()
        h.s(name)
        h.n(layout)
        h.s(credits)
        h.n(names.count)
        for s in names { h.s(s) }
        h.n(nodes.count)
        var l = MM(0, 0)
        for q in nodes {
            h.n(q.p.x - l.x)
            h.n(q.p.y - l.y)
            h.n(q.level)
            l = q.p
        }
        h.n(edges.count)
        for e in edges { for v in [e.a, e.b - e.a, e.cls, e.wide, e.flags, e.name] { h.n(v) } }
        h.n(blocks.count)
        l = MM(0, 0)
        for b in blocks {
            h.n(b.id)
            h.n(Int(b.kind.rawValue))
            h.ring(b.kerb, l)
            if let q = b.kerb.first { l = q }
            h.ring(b.front, l)
        }
        let ts = tiles.sorted { ($0.z, $0.x) < ($1.z, $1.x) }.map { ($0.x, $0.z, PlanFile.pack($0)) }
        h.n(ts.count)
        var at = 0
        for t in ts {
            h.n(t.0)
            h.n(t.1)
            h.n(at)
            h.n(t.2.count)
            at += t.2.count
        }
        func part(_ k: Int, _ f: (inout Out) -> Void) {
            var q = Out()
            f(&q)
            h.n(k)
            h.n(q.b.count)
            h.b += q.b
        }
        if nodes.contains(where: { $0.y != 0 || $0.lights }) {
            part(1) { q in
                for v in nodes {
                    q.n(v.y)
                    q.n(v.lights ? 1 : 0)
                }
            }
        }
        if !stops.isEmpty {
            part(2) { q in
                q.n(stops.count)
                var l = MM(0, 0), y = 0
                for v in stops {
                    for k in [v.p.x - l.x, v.p.y - l.y, v.level, v.y - y] { q.n(k) }
                    l = v.p
                    y = v.y
                }
                q.n(paths.count)
                var a = 0
                for e in paths {
                    for k in [e.a - a, e.b - e.a, e.wide, e.flags] { q.n(k) }
                    a = e.a
                }
            }
        }
        var out = PlanFile.magic + [UInt8(PlanFile.version & 255), UInt8(PlanFile.version >> 8)]
        var n = Out()
        n.n(h.b.count)
        out += n.b + h.b
        for t in ts { out += t.2 }
        return out
    }

    static func read(_ d: Data) -> PlanFile? {
        d.withUnsafeBytes { (p: UnsafeRawBufferPointer) -> PlanFile? in
            guard p.count > 8, Array(p[0..<4]) == magic, Int(p[4]) | Int(p[5]) << 8 == version else { return nil }
            var f = In(p: p, i: 6, end: p.count)
            let hl = f.count(), base = f.i + hl
            f.end = base
            var o = PlanFile()
            o.name = f.s()
            o.layout = f.n()
            o.credits = f.s()
            o.names = (0..<f.count()).map { _ in f.s() }
            var l = MM(0, 0)
            o.nodes = (0..<f.count()).map { _ in
                l = MM(l.x + f.n(), l.y + f.n())
                return PlanNode(p: l, level: f.n())
            }
            o.edges = (0..<f.count()).map { _ in
                let a = f.n()
                return PlanEdge(a: a, b: a + f.n(), cls: f.n(), wide: f.n(), flags: f.n(), name: f.n())
            }
            l = MM(0, 0)
            o.blocks = (0..<f.count()).map { _ in
                let i = f.n(), k = Ground(rawValue: UInt8(truncatingIfNeeded: f.n())) ?? .yard, r = f.ring(l)
                if let q = r.first { l = q }
                return PlanBlock(id: i, kind: k, kerb: r, front: f.ring(l))
            }
            for _ in 0..<f.count() {
                let x = f.n(), z = f.n(), a = f.n(), n = f.n()
                if a < 0 || n < 0 || base + a + n > p.count { return nil }
                o.index[key(x, z)] = (base + a)..<(base + a + n)
            }
            while f.i < f.end && !f.bad {
                let k = f.n(), n = f.count()
                if f.bad { break }
                var q = In(p: p, i: f.i, end: f.i + n)
                f.i += n
                if k == 1 {
                    for i in o.nodes.indices {
                        o.nodes[i].y = q.n()
                        o.nodes[i].lights = q.n() == 1
                    }
                } else if k == 2 {
                    var l = MM(0, 0), y = 0
                    o.stops = (0..<q.count()).map { _ in
                        l = MM(l.x + q.n(), l.y + q.n())
                        let v = q.n()
                        y += q.n()
                        return PlanNode(p: l, level: v, y: y)
                    }
                    var a = 0
                    o.paths = (0..<q.count()).map { _ in
                        a += q.n()
                        return PlanPath(a: a, b: a + q.n(), wide: q.n(), flags: q.n())
                    }
                }
                if q.bad { f.bad = true }
            }
            if f.bad
                || o.edges.contains(where: {
                    $0.a < 0 || $0.b < 0 || $0.a >= o.nodes.count || $0.b >= o.nodes.count || $0.name >= max(o.names.count, 1)
                }) || o.paths.contains(where: { $0.a < 0 || $0.b < 0 || $0.a >= o.stops.count || $0.b >= o.stops.count })
            {
                return nil
            }
            o.data = d
            return o
        }
    }
    /// opens a file without reading it whole: tiles come from the disk when they are asked for
    static func open(_ u: URL) -> PlanFile? { (try? Data(contentsOf: u, options: .alwaysMapped)).flatMap(read) }
    func tile(_ x: Int, _ z: Int) -> PlanTile? {
        guard let r = index[PlanFile.key(x, z)] else { return nil }
        return data.withUnsafeBytes { PlanFile.unpack($0, r) }
    }
    var places: [(Int, Int)] { index.keys.sorted().map { ($0 >> 13 - 4096, $0 & 8191 - 4096) } }
}
extension PlanTile {
    /// height of the ground in cm, between the points of the grid; the same from both sides of a border
    static func height(_ h: [Int], _ lo: MM, _ p: MM) -> Double {
        let u = min(max(Double(p.x - lo.x) / Double(step), 0), Double(side - 1)),
            v = min(max(Double(p.y - lo.y) / Double(step), 0), Double(side - 1)), i = min(Int(u), side - 2), j = min(Int(v), side - 2),
            a = u - Double(i), b = v - Double(j), k = j * side + i
        return (Double(h[k]) * (1 - a) + Double(h[k + 1]) * a) * (1 - b) + (Double(h[k + side]) * (1 - a) + Double(h[k + side + 1]) * a) * b
    }
}

import Foundation
import simd

/// A picture in numbers: for every square of 25 cm which kinds of ground cover it. Painted line by line, by another way than the flat
/// map, so that the two can check each other.
final class Raster {
    static let cell = 250
    let lo: MM, w: Int, h: Int
    var v: [UInt16]
    init(_ lo: MM, _ hi: MM) {
        self.lo = lo
        w = (hi.x - lo.x) / Raster.cell
        h = (hi.y - lo.y) / Raster.cell
        v = [UInt16](repeating: 0, count: w * h)
    }
    /// `add`: beside what is there already; otherwise in its place
    func paint(_ rings: [[MM]], _ bit: UInt16, add: Bool) {
        let c = Double(Raster.cell)
        var a = Int.max, b = Int.min
        for r in rings {
            for p in r {
                a = min(a, p.y)
                b = max(b, p.y)
            }
        }
        if a > b { return }
        let j0 = max(0, (a - lo.y) / Raster.cell - 1), j1 = min(h - 1, (b - lo.y) / Raster.cell + 1)
        if j0 > j1 { return }
        var x: [[Double]] = Array(repeating: [], count: j1 - j0 + 1)
        for r in rings {
            for i in r.indices {
                let p = r[i], q = r[i + 1 == r.count ? 0 : i + 1]
                if p.y == q.y { continue }
                let (u, d) = p.y < q.y ? (p, q) : (q, p)
                let s = max(j0, Int((Double(u.y - lo.y) / c - 0.5).rounded(.up))),
                    e = min(j1, Int((Double(d.y - lo.y) / c - 0.5).rounded(.up)) - 1)
                if s > e { continue }
                let k = Double(d.x - u.x) / Double(d.y - u.y)
                for j in s...e {
                    let y = (Double(j) + 0.5) * c + Double(lo.y)
                    x[j - j0].append(Double(u.x) + (y - Double(u.y)) * k)
                }
            }
        }
        for j in j0...j1 {
            let l = x[j - j0].sorted()
            var i = 0
            while i + 1 < l.count {
                let s = max(0, Int(((l[i] - Double(lo.x)) / c - 0.5).rounded(.up))),
                    e = min(w - 1, Int(((l[i + 1] - Double(lo.x)) / c - 0.5).rounded(.up)) - 1)
                if s <= e { for k in s...e { if add { v[j * w + k] |= bit } else { v[j * w + k] = bit } } }
                i += 2
            }
        }
    }
    func area(_ k: Int) -> MM { MM(lo.x + (k % w) * Raster.cell + Raster.cell / 2, lo.y + (k / w) * Raster.cell + Raster.cell / 2) }
}
/// kinds told apart when result and source are compared
enum Seen: UInt16 {
    case road = 1, walk = 2, isle = 4, mixed = 8, stairs = 16, house = 32, cross = 64, rest = 128, bank = 256
    static func of(_ g: Ground) -> Seen {
        switch g {
        case .road: return .road
        case .cross: return .cross
        case .walk, .square: return .walk
        case .isle: return .isle
        case .mixed: return .mixed
        case .stairs: return .stairs
        case .house: return .house
        case .quay: return .bank
        default: return .rest
        }
    }
    static let names: [(Seen, String)] = [
        (.road, "roadway"), (.walk, "pavement"), (.isle, "islands"), (.mixed, "shared areas"), (.stairs, "stairs"), (.house, "houses"),
        (.cross, "crossings")
    ]
}

/// Everything here is measured on the file as it was read back from its bytes, not on what the converter believes.
final class Check {
    let f: PlanFile, tiles: [PlanTile], town: Town
    var lines: [String] = [], more: [String] = [], bad = 0
    private var areas: [Int: PlanArea] = [:], homes: [PlanHouse] = [], shown: [PlanHouse] = [], result: Raster! = nil, source: Raster! = nil
    init(_ f: PlanFile, _ t: Town) {
        self.f = f
        town = t
        tiles = Many1.map(f.places.count) {
            let p = f.places[$0]
            return f.tile(p.0, p.1)!
        }
        for t in tiles {
            for a in t.areas { areas[a.id] = a }
            homes += t.houses.filter(\.home)
        }
        var had = Set<Int>()
        for t in tiles { for h in t.houses where had.insert(h.id).inserted { shown.append(h) } }
    }
    func say(_ s: String) { lines.append(s) }
    func detail(_ s: String) { more.append(s) }  // only for the report
    func test(_ ok: Bool, _ s: String) {
        lines.append((ok ? "PASS  " : "FAIL  ") + s)
        if !ok { bad += 1 }
    }

    /// every tile laid out again: each spot has exactly one kind of ground
    func ground() {
        struct Sum { var gap = 0.0, over = 0.0, tri = 0, fault: String? = nil, below = 0.0, open = 0.0, ms = 0.0 }
        let s = Many1.map(tiles.count) { k -> Sum in
            let t = self.tiles[k]
            var o = Sum()
            let t0 = DispatchTime.now().uptimeNanoseconds
            func lay(_ lv: Int) -> (Flat, [Ground]) {
                let g = Flat(t.lo, t.hi)
                var kind: [Ground] = []
                for a in t.areas where a.level == lv {
                    g.add(a.rings, area: Int32(kind.count))
                    kind.append(a.kind)
                }
                if lv == 0 {
                    for h in t.houses {
                        g.add(h.rings, area: Int32(kind.count))
                        kind.append(.house)
                    }
                }
                g.build()
                return (g, kind)
            }
            let (g, kind) = lay(0)
            o.tri = g.count
            o.fault = g.fault()
            let (b, _) = lay(-1)
            if o.fault == nil, let w = b.fault() { o.fault = "river level: " + w }
            let find = Finder(b)
            for q in 0..<g.count {
                let r = g.regions[Int(g.region[q])], n = r.reduce(0) { $0 + Int($1.turn) }, a = Double(g.size2(q)) / 2e6
                if n == 0 { o.gap += a } else if n != 1 || r.count != 1 { o.over += a }
                if n == 1 && kind[Int(r[0].area)] == .open {
                    o.open += a
                    let v = g.tri(q),
                        c = MM((g.pts[v.0].x + g.pts[v.1].x + g.pts[v.2].x) / 3, (g.pts[v.0].y + g.pts[v.1].y + g.pts[v.2].y) / 3)
                    if a > 0.01, let u = find.at(c), b.regions[Int(b.region[u])].isEmpty { o.below += a }
                }
            }
            for q in 0..<b.count {
                let n = b.regions[Int(b.region[q])].reduce(0) { $0 + Int($1.turn) }
                if n > 1 || n < 0 { o.over += Double(b.size2(q)) / 2e6 }
            }
            o.ms = Double(DispatchTime.now().uptimeNanoseconds - t0) / 1e6
            return o
        }
        let gap = s.reduce(0) { $0 + $1.gap }, over = s.reduce(0) { $0 + $1.over }, f = s.compactMap(\.fault)
        for (k, q) in s.enumerated() where q.fault != nil { say("      tile \(tiles[k].x),\(tiles[k].z): \(q.fault!)") }
        test(
            gap == 0 && over == 0,
            String(
                format: "flat map: gaps %.4f m2, overlaps %.4f m2 in %d tiles, %d triangles", gap, over, tiles.count,
                s.reduce(0) { $0 + $1.tri }))
        test(f.isEmpty, "flat map: \(f.count) tiles with a broken or needle-thin triangle")
        test(
            s.reduce(0) { $0 + $1.below } < 1,
            String(
                format: "river: under %.0f m2 of open ground lies %.2f m2 of nothing", s.reduce(0) { $0 + $1.open },
                s.reduce(0) { $0 + $1.below }))
        // the same outline in every tile it touches; the same heights on both sides of a border
        var first: [Int: PlanArea] = [:], differ = 0, wall: [MM: Int] = [:]
        for t in tiles {
            for a in t.areas { if let b = first[a.id] { if a != b { differ += 1 } } else { first[a.id] = a } }
            for j in 0..<PlanTile.side {
                for i in 0..<PlanTile.side where i == 0 || j == 0 || i == PlanTile.side - 1 || j == PlanTile.side - 1 {
                    let p = MM(t.lo.x + i * PlanTile.step, t.lo.y + j * PlanTile.step), h = t.heights[j * PlanTile.side + i]
                    if let o = wall[p], o != h { differ += 1 }
                    wall[p] = h
                }
            }
        }
        test(differ == 0, "borders between tiles: \(differ) outlines or heights differ")
        // heights along shared edges: equal unless there is a kerb, a parapet, a wall
        var at: [MM: [(Ground, Int)]] = [:]
        for a in areas.values.sorted(by: { $0.id < $1.id }) where a.level == 0 && !a.y.isEmpty {
            for (r, ring) in a.rings.enumerated() { for (i, p) in ring.enumerated() { at[p, default: []].append((a.kind, a.y[r][i])) } }
        }
        var step = 0, same = 0
        for (_, v) in at {
            let d = v.filter { $0.0.driven }.map(\.1), w = v.filter { !$0.0.driven }.map(\.1)
            if Set(d).count > 1 || Set(w).count > 1 { step += 1 } else { same += 1 }
        }
        test(step == 0, "heights: at \(step) of \(step + same) corners two pieces of the same side of a kerb have different heights")
    }

    /// no ground too steep to walk on; every threshold at the height of the ground before it
    func slopes() {
        struct Steep { var rise: Double, l: Double, p: P2, kind: Ground }
        let found = Many1.map(tiles.count) { k -> ([Steep], Double) in
            let t = self.tiles[k], a = t.areas.filter { $0.level == 0 && $0.kind.known && !$0.y.isEmpty }, g = Flat(t.lo, t.hi)
            var y: [MM: Double] = [:], yr = y
            for (i, q) in a.enumerated() {
                g.add(q.rings, area: Int32(i))
                for (r, ring) in q.rings.enumerated() {
                    for (j, p) in ring.enumerated() { if q.kind.driven { yr[p] = Double(q.y[r][j]) } else { y[p] = Double(q.y[r][j]) } }
                }
            }
            g.build()
            var o: [Steep] = [], most = 0.0
            for q in 0..<g.count {
                guard let w = g.regions[Int(g.region[q])].first(where: { $0.turn != 0 }) else { continue }
                let kind = a[Int(w.area)].kind
                if kind == .stairs { continue }
                for j in 0..<3 {
                    let u = g.pts[Int(g.tv[q * 3 + j])], v = g.pts[Int(g.tv[q * 3 + (j + 1) % 3])]
                    guard let h = (kind.driven ? yr : y)[u], let e = (kind.driven ? yr : y)[v] else { continue }
                    let l = len(D(v) - D(u)) / 10, d = abs(h - e)
                    if l > 200 { most = max(most, d / l) }
                    if d > 0.12 * l + 1.5 { o.append(Steep(rise: d, l: l, p: (D(u) + D(v)) / 2, kind: kind)) }
                }
            }
            return (o, most)
        }
        let s = found.flatMap(\.0).sorted { ($0.rise - 0.12 * $0.l, $0.p.x) > ($1.rise - 0.12 * $1.l, $1.p.x) }
        test(
            s.isEmpty,
            String(
                format:
                    "slopes: %d sides of ground (no stairs) steeper than 12 %% (heights are whole cm, so 1.5 cm more is let "
                    + "pass); steepest over more than 2 m: %.1f %%",
                s.count, 100 * (found.map(\.1).max() ?? 0)))
        for q in s.prefix(8) { say(String(format: "      %.0f cm over %.0f cm at %@ (%@)", q.rise, q.l, Log.place(q.p), "\(q.kind)")) }
        // thresholds
        let edge = Segs(3000)
        var ends: [(Double, Double)] = []
        for a in areas.values.filter({ $0.level == 0 && $0.kind.known && !$0.y.isEmpty }).sorted(by: { $0.id < $1.id }) {
            for (r, ring) in a.rings.enumerated() {
                for j in ring.indices {
                    edge.add(D(ring[j]), D(ring[(j + 1) % ring.count]), ends.count)
                    ends.append((Double(a.y[r][j]), Double(a.y[r][(j + 1) % ring.count])))
                }
            }
        }
        var n = 0, off: [String] = [], stepped: [(Int, String)] = [], blind: [String] = [], rim = 0
        for h in homes {
            for q in h.more?.spots ?? [] {
                let a = D(h.rings[q.ring][q.side]), b = D(h.rings[q.ring][(q.side + 1) % h.rings[q.ring].count]), u = unit(b - a),
                    p = a + u * Double(q.at * 10)
                let g = edge.nearest(p, 40) {
                    let e = edge.s[$0]
                    return dot(unit(e.b - e.a), u) < -0.99
                }
                if g.i < 0 {
                    let o = R(p + P2(u.y, -u.x) * 60)
                    if tiles.contains(where: { t in o.x >= t.lo.x && o.y >= t.lo.y && o.x < t.hi.x && o.y < t.hi.y }) {
                        blind.append("\(h.id) at \(Log.place(p))")
                    } else {
                        rim += 1
                    }
                    continue
                }
                n += 1
                let e = edge.s[g.i], t = onto(e.a, e.b, p).1, y = ends[e.id].0 + (ends[e.id].1 - ends[e.id].0) * t
                if abs(y - Double(q.sill)) > 4 {
                    off.append(String(format: "%d at %@: threshold %d, ground %.0f", h.id, Log.place(p), q.sill, y))
                }
                let d = h.base - q.sill
                if q.steps != (abs(d) > 17 ? (d > 0 ? 1 : -1) * ((abs(d) + 16) / 17) : 0) {
                    off.append("\(h.id) at \(Log.place(p)): \(q.steps) steps for \(d) cm")
                }
                if q.steps != 0 {
                    stepped.append(
                        (
                            q.steps,
                            "\(h.id) at \(Log.place(p)): \(q.kind), \(abs(q.steps)) steps \(q.steps > 0 ? "up" : "down") to the "
                                + "floor (\(d) cm)"
                        ))
                }
            }
        }
        test(
            off.isEmpty && blind.isEmpty,
            "thresholds: \(n) doors, gateways and shops, \(off.count) not at the height of the ground before them, \(blind.count) "
                + "without ground before them\(rim > 0 ? " (and \(rim) that look onto a tile this piece leaves out)" : ""); "
                + "\(stepped.count) with steps to the floor, \(stepped.filter { abs($0.0) > 5 }.count) of them more than five (listed)"
        )
        for q in (off + blind).prefix(8) { say("      " + q) }
        more.append("  -- doors, gateways and shops with more than three steps to the floor")
        for q in stepped.filter({ abs($0.0) > 3 }).sorted(by: { (abs($0.0), $0.1) > (abs($1.0), $1.1) }) { more.append("  " + q.1) }
    }

    /// 98 percent: the finished map against the untouched files
    func agree(_ only: Bool = false) {
        result = Raster(town.lo, town.hi)
        source = Raster(town.lo, town.hi)
        let all = areas.values.sorted { $0.id < $1.id }
        for a in all where a.level < 0 { result.paint(a.rings, Seen.of(a.kind == .lawn ? .quay : a.kind).rawValue, add: false) }
        for a in all where a.level == 0 && a.kind != .open { result.paint(a.rings, Seen.of(a.kind).rawValue, add: false) }
        for h in shown { result.paint(h.rings, Seen.house.rawValue, add: false) }
        for (l, k) in [
            (Source.Layer.road, Seen.road), (.walk, .walk), (.isle, .isle), (.strip, .isle), (.mixed, .mixed), (.stairs, .stairs),
            (.cross, .cross), (.house, .house)
        ] { for s in town.src[l] { source.paint(s.rings, k.rawValue, add: true) } }
        let vol = town.plotMap()
        for (name, q) in [("proof piece", town.proof), ("district", town.box)].prefix(only ? 1 : 2) {
            var known = 0, more = 0, fit = 0, ok = 0, two = 0, extra = 0, hit = [UInt16: (Int, Int)](), added: [UInt16: Int] = [:]
            let mask = Raster(town.lo, town.hi)
            mask.paint([q], 1, add: true)
            for k in mask.v.indices where mask.v[k] != 0 {
                let s = source.v[k], r = result.v[k]
                if s == 0 {
                    if vol.v[k] != 0 {
                        more += 1
                        if r == Seen.house.rawValue
                            ? vol.v[k] & 6 != 0 : (vol.v[k] & 2 == 0 && r & (Seen.rest.rawValue | Seen.bank.rawValue) != 0)
                        {
                            fit += 1
                        }
                    }
                    if r & (Seen.rest.rawValue | Seen.bank.rawValue) == 0 && !(r == Seen.house.rawValue && vol.v[k] & 6 != 0) {
                        extra += 1
                        added[r, default: 0] += 1
                    }
                    continue
                }
                known += 1
                if s & (s &- 1) != 0 && s & ~(Seen.cross.rawValue | Seen.road.rawValue) != 0 { two += 1 }
                if same(s, r) { ok += 1 }
                for (c, _) in Seen.names where s == c.rawValue || (c == .cross && s & c.rawValue != 0) {
                    hit[c.rawValue, default: (0, 0)].0 += 1
                    if r == c.rawValue || (c == .isle && r == Seen.walk.rawValue) || (r == Seen.bank.rawValue && c == .walk) {
                        hit[c.rawValue]!.1 += 1
                    }
                }
            }
            let m = Double(Raster.cell * Raster.cell) / 1e6, share = 100 * Double(ok) / Double(known + extra)
            test(
                share >= 98,
                String(
                    format:
                        "%@: %.2f %% of %.0f m2 agree with the street plan and the house file (%.0f m2 differ, %.0f m2 are "
                        + "described by us alone; on %.0f m2 the sources contradict each other and one of them is right)",
                    name, share, Double(known + extra) * m, Double(known - ok) * m, Double(extra) * m, Double(two) * m))
            let wide = 100 * Double(ok + fit) / Double(known + more)
            test(
                wide >= 98,
                String(
                    format:
                        "%@: with the two volume files for the ground behind the houses %.2f %% of %.0f m2 agree; of the %.0f m2 "
                        + "only they describe %.2f %%",
                    name, wide, Double(known + more) * m, Double(more) * m, 100 * Double(fit) / Double(max(more, 1))))
            say(
                "      "
                    + Seen.names.compactMap { c, n in
                        hit[c.rawValue].map { String(format: "%@ %.1f %%", n, 100 * Double($0.1) / Double($0.0)) }
                    }.joined(separator: ", ") + "  (where only that source speaks)")
            say(
                "      added by us: "
                    + Seen.names.compactMap { c, n in added[c.rawValue].map { String(format: "%@ %.0f m2", n, Double($0) * m) } }.joined(
                        separator: ", "))
        }
    }
    /// what only the volume files hold: every building of them is in the result or on the list with the reason; and no yard shows
    /// signs of a street
    func yards() {
        let vol = town.plotMap()
        var n = 0, small = 0, left: [String] = [], sum = 0.0
        let known = Raster(town.lo, town.hi), inBox = Raster(town.lo, town.hi)
        inBox.paint([town.box], 1, add: true)
        for l in [Source.Layer.road, .walk, .isle, .strip, .mixed, .stairs, .cross, .house] {
            for s in town.src[l] { known.paint(s.rings, 1, add: true) }
        }
        for v in town.src[.built] where within([town.box], R(middle(v.rings[0]))) {
            n += 1
            var all = 0, no = 0, street = 0, under = 0
            Raster.around(v.rings, town.lo, town.hi).each { k in
                all += 1
                let r = self.result.v[k]
                if r != Seen.house.rawValue && known.v[k] == 0 {
                    no += 1
                    if r & Seen.rest.rawValue == 0 { street += 1 }
                    if vol.v[k] & 1 != 0 { under += 1 }
                }
            }
            let a = Double(no) * 0.0625
            if a < 8 || 4 * no < 3 * all { continue }
            small += 1
            sum += a
            left.append(
                String(
                    format: "  %d at %@, %.0f m2, %d upper floors: %@", v.int("objectid"), Log.place(middle(v.rings[0])), a,
                    v.int("h_et_max"),
                    v.int("b_rdc") == 0
                        ? "free ground under it, only upper floors: left as open ground"
                        : (2 * street > no
                            ? "lies on public ground"
                            : (2 * under > no
                                ? "the other volume file calls the same ground open"
                                : "narrower than a metre once the shift between the files is taken off"))))
        }
        test(
            small * 50 < n,
            String(
                format: "buildings of the volume file: %d in the box, %d of 8 m2 or more are not built (%.0f m2, listed with the reason)",
                n, small, sum))
        more.append(contentsOf: left.isEmpty ? [] : ["  -- buildings of the volume file that are not built"])
        more += left
        // signs of a street on ground that is called a yard
        let ys = areas.values.filter { $0.level == 0 && $0.kind == .yard }.sorted { $0.id < $1.id },
            bays = Dots(4000, town.src[.parking].map(\.at)), gates = Dots(4000, town.src[.gate].map { R(middle($0.rings[0])) }),
            high = Dots(4000, town.src[.height].map(\.at))
        var bad: [String] = []
        for a in ys {
            func count(_ d: Dots) -> Int { d.box(a.rings[0], 0).filter { within(a.rings, d.p[$0]) }.count }
            let b = count(bays), g = count(gates), h = count(high)
            if b > 0 || g > 0 || h > 5 {
                bad.append(
                    "\(Int(m2(a.rings))) m2 at \(Log.place(middle(a.rings[0]))): \(b) parking places, \(g) gateways, \(h) surveyed heights")
            }
        }
        test(bad.isEmpty, "yards: \(ys.count), \(bad.count) of them hold parking places, carriage gates or more than five surveyed heights")
        for s in bad.prefix(12) { say("      " + s) }
        // ground without a name inside the box
        let none = areas.values.filter { $0.level == 0 && $0.kind == .none }.sorted { $0.id < $1.id }
        var m = 0, told = 0
        for a in none {
            var one = 0, own = 0
            Raster.around(a.rings, town.lo, town.hi).each { k in
                if inBox.v[k] != 0 {
                    one += 1
                    if vol.v[k] != 0 { own += 1 }
                }
            }
            m += one
            told += own
            if one > 160 {
                detail(
                    String(
                        format: "  nothing known: %.0f m2 at %@ (%.0f m2 of it on a plot of the volume files)", Double(one) * 0.0625,
                        Log.place(middle(a.rings[0])), Double(own) * 0.0625))
            }
        }
        test(
            Double(told) * 0.0625 < 100,
            String(
                format: "ground of which nothing is known: %.0f m2 inside the box; on %.0f m2 of it the volume files do speak",
                Double(m) * 0.0625, Double(told) * 0.0625))
    }
    private func same(_ s: UInt16, _ r: UInt16) -> Bool {
        s & r != 0 || (r == Seen.bank.rawValue && s & (Seen.walk.rawValue | Seen.road.rawValue) != 0)
            || (r == Seen.walk.rawValue && s & Seen.isle.rawValue != 0)
    }

    func houses() {
        let raw = town.src[.house], have = Set(homes.map(\.id))
        let gone = town.homes.filter { !have.contains($0.id) }
        test(
            homes.count + gone.count >= raw.count && Set(homes.map(\.id)).count == homes.count,
            "houses: \(raw.count) outlines in the source, \(homes.count) houses in the file, \(gone.count) outlines missing")
        let odd = homes.filter { h in area2(h.rings[0]) <= 0 || h.rings.dropFirst().contains { area2($0) >= 0 } }
        test(odd.isEmpty, "houses: \(odd.count) with more than one outer outline")
        for g in gone { say("      left out: \(g.id) at \(Log.place(middle(g.rings[0])))") }
        // the ground in front of every street front
        let find = At(areas.values.filter { $0.level == 0 }, shown)
        var front = 0.0, miss = 0.0, tight = 0.0, n = 0, list: [String] = [], wrong = 0.0
        for h in homes {
            for (r, ring) in h.rings.enumerated() {
                for j in ring.indices {
                    let a = D(ring[j]), b = D(ring[(j + 1) % ring.count]), l = len(b - a), u = unit(b - a), k = h.sides[r][j].kind
                    if l < 1 { continue }
                    let g = find.kind(R((a + b) / 2 + P2(u.y, -u.x) * 6))
                    if k == .street {
                        front += l
                        n += 1
                        if ![.walk, .mixed, .isle, .square, .stairs, .quay].contains(
                            find.kind(R((a + b) / 2 + P2(u.y, -u.x) * 400)) ?? .none)
                        {
                            tight += l
                        }
                        if ![.walk, .mixed, .isle, .square, .stairs, .quay].contains(g ?? .none) {
                            miss += l
                            list.append("\(h.id) \(g.map { "\($0)" } ?? "?") \(Int(l)) mm at \(Log.place((a + b) / 2))")
                        }
                    } else if g == .road || g == .cross {
                        wrong += l
                    }
                }
            }
        }
        test(
            miss == 0,
            String(
                format:
                    "street fronts: %d with %.1f km, pavement or shared area missing before %.2f m (before %.0f m it is less than "
                    + "40 cm wide)",
                n, front / 1e6, miss / 1000, tight / 1000))
        for s in list.prefix(8) { say("      " + s) }
        test(wrong == 0, String(format: "walls that stand straight on the roadway: %.2f m", wrong / 1000))
        // no eaves above the highest point the house file knows, counted from its ground or, where that is impossible, from ours
        var high: [String] = []
        let top = Dictionary(raw.map { ($0.int("OBJECTID"), $0) }, uniquingKeysWith: { a, _ in a })
        for h in homes {
            guard let s = top[h.id % 1_000_000], h.id < 10_000_000, let m = s.num("h_max"), let g = s.num("al_med_mnt") else { continue }
            let ours = Double(h.base) / 100, e = Double(h.tall) / 100, off = g - 0.33 - ours, most = abs(off) < 5 ? max(m, m + off) : m
            if e > max(2.4, most) + 0.05 {
                high.append(String(format: "%d at %@: eaves %.1f m, highest point %.1f m", h.id, Log.place(middle(h.rings[0])), e, most))
            }
        }
        test(high.isEmpty, "houses: \(high.count) with eaves above the highest point in the source")
        for s in high.prefix(8) { say("      " + s) }
        let t = homes.map { Double($0.tall) / 100 }
        say(
            String(
                format: "      eaves: %.1f m in the middle, from %.1f to %.1f; %d with a height worked out from the floors; %d closed",
                mid(t), t.min()!, t.max()!, homes.filter { ($0.more?.flags ?? 0) & PlanMore.guessed != 0 }.count,
                homes.filter { ($0.more?.flags ?? 0) & PlanMore.closed != 0 }.count))
    }

    /// every open street, looked at each 25 cm: only on what cars may drive on, and nothing fixed in the way
    func driving() {
        let items = tiles.flatMap(\.items), drive = At(areas.values.filter { $0.level == 0 && ($0.kind.driven || $0.kind == .mixed) }, []),
            river = At(areas.values.filter { $0.level == -1 && ($0.kind.driven || $0.kind == .mixed || $0.kind == .quay) }, [])
        let things = [Segs(2000), Segs(2000)]
        var fat: [[Double]] = [[], []]
        for i in items {
            if let (a, b, r) = Drive.body(i) {
                let k = i.level < 0 ? 1 : 0
                things[k].add(a, b, i.id)
                fat[k].append(r)
            }
        }
        struct Bad { var off = 0.0, low = 0.0, over = 0.0, hit: [Int: (Double, PlanItem.Kind)] = [:], tight = 0.0 }
        let open = f.edges.indices.filter { f.edges[$0].flags & PlanEdge.closed == 0 }
        let r = Many1.map(open.count) { [self] x -> Bad in
            let e = f.edges[open[x]], A = f.nodes[e.a], B = f.nodes[e.b], a = D(A.p), b = D(B.p), l = len(b - a),
                n = max(1, Int((l / 250).rounded(.up))), k = A.level < 0 || B.level < 0 ? 1 : 0
            var o = Bad()
            for j in 0...n {
                let p = a + (b - a) * (Double(j) / Double(n)), q = R(p)
                if drive.kind(q) == nil {
                    if k == 1 {
                        if river.kind(q) == nil { o.low += l / Double(n) }
                    } else if e.flags & PlanEdge.over != 0 {
                        o.over += l / Double(n)
                    } else {
                        o.off += l / Double(n)
                    }
                }
                things[k].near(p - P2(1500, 1500), p + P2(1500, 1500)) { i in
                    let s = things[k].s[i], d = len(p - onto(s.a, s.b, p).0) - fat[k][i]
                    if d < 900 { if d < (o.hit[s.id]?.0 ?? 1e9) { o.hit[s.id] = (d, .post) } }
                }
            }
            return o
        }
        let off = r.reduce(0) { $0 + $1.off } / 1000, low = r.reduce(0) { $0 + $1.low } / 1000
        func name(_ x: Int) -> String {
            let e = f.edges[open[x]]
            return "\(Log.place(f.nodes[e.a].p)) to \(Log.place(f.nodes[e.b].p)) (\(f.names[e.name]))"
        }
        test(
            off == 0,
            String(
                format:
                    "driving lines: %.1f m of open streets are not on roadway, crossing or shared area; %.1f m go over a lowered "
                    + "kerb and are marked so",
                off, r.reduce(0) { $0 + $1.over } / 1000))
        for x in r.indices.filter({ r[$0].off > 0 }).sorted(by: { r[$0].off > r[$1].off }).prefix(24) {
            say(String(format: "      %.1f m on %@", r[x].off / 1000, name(x)))
        }
        test(low == 0, String(format: "driving lines on the river bank: %.1f m are not on roadway or quay there", low))
        for x in r.indices.filter({ r[$0].low > 0 }).sorted(by: { r[$0].low > r[$1].low }).prefix(12) {
            say(String(format: "      %.1f m on %@", r[x].low / 1000, name(x)))
        }
        var near: [Int: (Double, Int)] = [:]
        for x in r.indices { for (i, h) in r[x].hit { if h.0 < (near[i]?.0 ?? 1e9) { near[i] = (h.0, x) } } }
        let what = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let hit = near.sorted { ($0.value.0, $0.key) < ($1.value.0, $1.key) }
        test(
            !hit.contains { $0.value.0 < 750 },
            "driving lines: \(hit.filter { $0.value.0 < 750 }.count) fixed things in the way of a car 1.5 m wide on the middle "
                + "line, \(hit.count) in the way of one 1.8 m wide"
        )
        for (i, h) in hit.prefix(30) {
            say(String(format: "      %@ %.0f mm from the line at %@, %@", "\(what[i]!.kind)", h.0, Log.place(what[i]!.p), name(h.1)))
        }
    }
    /// all carriageways covered by the network; every junction open to cars reaches every other
    func streets() {
        driving()
        let cover = Raster(town.lo, town.hi)
        for e in f.edges {
            let a = D(f.nodes[e.a].p), b = D(f.nodes[e.b].p), w = Double(e.wide) * 5, u = unit(b - a), n = inward(u) * w
            let c = a, d = b
            cover.paint([[R(c - n), R(d - n), R(d + n), R(c + n)]], 1, add: true)
        }
        var radius = f.nodes.map { _ in 0 }
        for e in f.edges {
            radius[e.a] = max(radius[e.a], e.wide)
            radius[e.b] = max(radius[e.b], e.wide)
        }
        for v in f.nodes.indices {
            let r = Double(radius[v]) * 5
            let c = D(f.nodes[v].p)
            cover.paint([(0..<16).map { R(c + P2(cos(Double($0) * .pi / 8), sin(Double($0) * .pi / 8)) * r) }], 1, add: true)
        }
        let inBox = Raster(town.lo, town.hi)
        inBox.paint([town.box], 1, add: true)
        var total = 0, open = 0, n = 0, lost: [(Double, P2)] = []
        for s in town.src[.road] {
            let one = Raster.around(s.rings, town.lo, town.hi)
            var a = 0, c = 0
            one.each { k in
                if inBox.v[k] != 0 && self.result.v[k] & (Seen.road.rawValue | Seen.cross.rawValue | Seen.mixed.rawValue) != 0 {
                    a += 1
                    if cover.v[k] != 0 { c += 1 }
                }
            }
            if a == 0 { continue }
            n += 1
            total += a
            open += a - c
            if 2 * c < a { lost.append((Double(a) * 0.0625, middle(s.rings[0]))) }
        }
        // what is left over, in connected spots, and how far the furthest place of it is from a driving line: a street left out would
        // lie far off
        let near = Segs(8000)
        for e in f.edges { near.add(D(f.nodes[e.a].p), D(f.nodes[e.b].p)) }
        var spot: [(m2: Double, far: Double, at: MM)] = [], seen = [Bool](repeating: false, count: cover.v.count)
        func left(_ k: Int) -> Bool {
            !seen[k] && inBox.v[k] != 0 && cover.v[k] == 0
                && result.v[k] & (Seen.road.rawValue | Seen.cross.rawValue | Seen.mixed.rawValue) != 0
        }
        for k in cover.v.indices where left(k) {
            var st = [k], c = 0, far = 0.0, at = cover.area(k)
            seen[k] = true
            while let q = st.popLast() {
                c += 1
                if c & 7 == 1 {
                    let d = near.nearest(D(cover.area(q)), 60_000).d
                    if d > far {
                        far = d
                        at = cover.area(q)
                    }
                }
                for d in [1, -1, cover.w, -cover.w] where q + d >= 0 && q + d < cover.v.count && left(q + d) {
                    seen[q + d] = true
                    st.append(q + d)
                }
            }
            spot.append((Double(c) * 0.0625, far / 1000, at))
        }
        spot.sort { ($0.far, $0.at.x) > ($1.far, $1.at.x) }
        let far = spot.filter { $0.far > 20 && $0.m2 > 5 }
        test(
            !lost.contains { $0.0 >= 15 } && far.isEmpty,
            String(
                format:
                    "carriageways: %d pieces of the source, %d of them more than half beside the widths of the network (%.1f m2 "
                    + "together); %.2f %% of their area is inside, no margin added; %d spots lie more than 20 m from a driving line",
                n, lost.count, lost.reduce(0) { $0 + $1.0 }, 100 * Double(total - open) / Double(total), far.count))
        for q in lost { say(String(format: "      outside: %.1f m2 at %@", q.0, Log.place(q.1))) }
        say(
            String(
                format:
                    "      the furthest roadway from a line is %.1f m away; %d spots beside the widths have more than 5 m2: bus "
                    + "lanes behind a separator, bays, wide corners (listed in the report)",
                spot.first?.far ?? 0, spot.filter { $0.m2 > 5 }.count))
        for q in spot.filter({ $0.m2 > 5 }) {
            detail(
                String(
                    format: "  roadway beside the widths of the network: %.1f m2, up to %.1f m from a line, at %@", q.m2, q.far,
                    Log.place(q.at)))
        }
        func reach(_ from: Int, _ back: Bool) -> [Bool] {
            var next: [[Int]] = Array(repeating: [], count: f.nodes.count)
            for e in f.edges where e.flags & PlanEdge.closed == 0 {
                next[back ? e.b : e.a].append(back ? e.a : e.b)
                if e.flags & PlanEdge.oneway == 0 { next[back ? e.a : e.b].append(back ? e.b : e.a) }
            }
            var s = [Bool](repeating: false, count: f.nodes.count), st = [from]
            s[from] = true
            while let v = st.popLast() {
                for u in next[v] where !s[u] {
                    s[u] = true
                    st.append(u)
                }
            }
            return s
        }
        let cars = Set(f.edges.filter { $0.flags & PlanEdge.closed == 0 }.flatMap { [$0.a, $0.b] }).sorted()
        if let v = cars.first {
            let a = reach(v, false), b = reach(v, true), out = cars.filter { !a[$0] || !b[$0] }.count
            test(out == 0, "cars: \(cars.count) places on open streets, \(out) cannot be reached from all others and back")
        }
        let km = f.edges.reduce(0.0) { $0 + len(D(f.nodes[$1.a].p) - D(f.nodes[$1.b].p)) } / 1e6
        say(
            String(
                format: "      %.1f km in %d pieces, %.1f km one way, %.1f km closed to cars, %d names", km, f.edges.count,
                f.edges.filter { $0.flags & PlanEdge.oneway != 0 }.reduce(0.0) { $0 + len(D(f.nodes[$1.a].p) - D(f.nodes[$1.b].p)) } / 1e6,
                f.edges.filter { $0.flags & PlanEdge.closed != 0 }.reduce(0.0) { $0 + len(D(f.nodes[$1.a].p) - D(f.nodes[$1.b].p)) } / 1e6,
                f.names.count - 1))
    }

    /// a way through a house stays inside one house; paths on the river bank stay on the bank; nobody climbs over a parapet or a fence
    func passages() {
        let low = At(areas.values.filter { $0.level == -1 }, []), find = At(areas.values.filter { $0.level == 0 }, shown)
        let rail = Segs(4000)
        for t in tiles {
            for l in t.lines where [.wall, .fence, .parapet].contains(l.kind) {
                for i in l.p.indices where l.closed || i + 1 < l.p.count {
                    rail.add(D(l.p[i]), D(l.p[(i + 1) % l.p.count]), Int(l.kind.rawValue))
                }
            }
        }
        struct Way { var houses = 0, road = 0.0, off = 0.0, over = false, l = 0.0, gate = false, low = false }
        let r = Many1.map(f.paths.count) { [self] x -> Way in
            let e = f.paths[x], A = f.stops[e.a], B = f.stops[e.b], a = D(A.p), b = D(B.p), l = len(b - a), n = max(1, Int(l / 100))
            var o = Way()
            o.l = l
            o.gate = e.flags & PlanPath.gate != 0
            func rails() {
                rail.near(simd_min(a, b), simd_max(a, b)) { j in
                    let s = rail.s[j], u = unit(s.b - s.a)
                    if abs(cross(u, a - s.a)) > 10 && abs(cross(u, b - s.a)) > 10
                        && (cross(s.b - s.a, a - s.a) > 0) != (cross(s.b - s.a, b - s.a) > 0)
                        && (cross(b - a, s.a - a) > 0) != (cross(b - a, s.b - a) > 0)
                    {
                        o.over = true
                    }
                }
            }
            if A.level != B.level {
                rails()
                return o
            }
            if A.level < 0 {
                o.low = true
                for i in 0..<n {
                    let g = low.kind(R(a + (b - a) * ((Double(i) + 0.5) / Double(n))))
                    if g == nil || g! == .water || g! == .house || g! == .none { o.off += l / Double(n) }
                }
                return o
            }
            if o.gate {
                var m: [Int: Double] = [:]
                for i in 0..<n {
                    let q = R(a + (b - a) * ((Double(i) + 0.5) / Double(n)))
                    guard let h = find.which(q) else {
                        o.off += l / Double(n)
                        continue
                    }
                    if find.what(h) == .house { m[h, default: 0] += l / Double(n) } else if find.what(h).driven { o.road += l / Double(n) }
                }
                o.houses = m.values.filter { $0 > 350 }.count
            } else {
                rails()
            }
            return o
        }
        func at(_ x: Int) -> String { "\(Log.place(f.stops[f.paths[x].a].p)) to \(Log.place(f.stops[f.paths[x].b].p))" }
        let gate = r.indices.filter { r[$0].gate }, many = gate.filter { r[$0].houses > 1 }, road = gate.filter { r[$0].road > 300 },
            off = r.indices.filter { r[$0].low && r[$0].off > 300 }, over = r.indices.filter { r[$0].over }
        test(
            many.isEmpty && road.isEmpty,
            String(
                format:
                    "ways through houses and gates: %d with %.1f km, the longest straight piece %.0f m; %d touch more than one "
                    + "house, %d the roadway",
                gate.count, gate.reduce(0) { $0 + r[$1].l } / 1e6, (gate.map { r[$0].l }.max() ?? 0) / 1000, many.count, road.count))
        for x in (many + road).prefix(10) { say("      \(at(x)), \(r[x].houses) houses, \(Int(r[x].road / 100)) dm of roadway") }
        test(
            off.isEmpty,
            String(
                format: "paths on the river bank: %.1f km, %.1f m over water or through solid ground",
                r.filter(\.low).reduce(0) { $0 + $1.l } / 1e6, off.reduce(0) { $0 + r[$1].off } / 1000))
        for x in off.prefix(10) { say(String(format: "      %.1f m at %@", r[x].off / 1000, at(x))) }
        test(over.isEmpty, "paths over a wall, a fence or a parapet without a gate: \(over.count)")
        for x in over.prefix(30) { say("      \(at(x)) flags \(f.paths[x].flags)") }
    }

    /// on foot from every house door to every other, in the network of the file
    func doors() {
        var up = Array(f.stops.indices)
        func root(_ i: Int) -> Int {
            var i = i
            while up[i] != i {
                up[i] = up[up[i]]
                i = up[i]
            }
            return i
        }
        for p in f.paths {
            let a = root(p.a), b = root(p.b)
            if a != b { up[max(a, b)] = min(a, b) }
        }
        var at: [MM: Int] = [:]
        for (i, s) in f.stops.enumerated() where s.level == 0 { at[s.p] = i }
        var own = 0, noStop: [String] = [], group: [Int: Int] = [:], none: [PlanHouse] = [], shut = 0
        for h in homes {
            let q = (h.more?.spots ?? []).filter { $0.kind != .shop }
            if q.isEmpty {
                if (h.more?.flags ?? 0) & PlanMore.closed != 0 { shut += 1 }
                none.append(h)
                continue
            }
            for s in q {
                let a = D(h.rings[s.ring][s.side]), b = D(h.rings[s.ring][(s.side + 1) % h.rings[s.ring].count]), u = unit(b - a),
                    p = R(a + u * Double(s.at * 10) + P2(u.y, -u.x) * 350)
                if let i = at[p] {
                    own += 1
                    group[root(i), default: 0] += 1
                } else {
                    noStop.append("\(h.id) at \(Log.place(p))")
                }
            }
        }
        test(
            group.count == 1 && noStop.isEmpty,
            "doors: \(own) doors and gateways, \(noStop.count) without a path, "
                + "\(group.count == 1 ? "all in one network" : "in \(group.count) separate networks")"
        )
        for s in noStop.prefix(8) { say("      no path: " + s) }
        say(
            "      \(none.count) houses have no door of their own: \(none.count - shut) stand at the rim and are entered through "
                + "the house beside them, \(shut) are marked closed (\(town.built.filter { $0.why.hasPrefix("no wall") }.count) "
                + "have no wall on a street or yard, \(town.built.filter { $0.why.hasPrefix("stands") }.count) stand on ground "
                + "beyond the district)"
        )
        for h in none {
            if let b = town.built.first(where: { $0.id == h.id }), (h.more?.flags ?? 0) & PlanMore.closed != 0 {
                detail("  \(h.id) at \(Log.place(middle(h.rings[0]))): \(b.why)")
            }
        }
        passages()
        // paths must not run through walls or over the roadway unless they say so
        let find = At(areas.values.filter { $0.level == 0 }, shown)
        var wall = 0.0, road = 0.0, all = 0.0, narrow = 0.0, narrowest = Int.max, spots: [String] = []
        for p in f.paths
        where p.flags & (PlanPath.gate | PlanPath.stairs | PlanPath.crossing | PlanPath.unmarked) == 0 && f.stops[p.a].level == 0 {
            let a = D(f.stops[p.a].p), b = D(f.stops[p.b].p), l = len(b - a), n = max(1, Int(l / 400))
            all += l
            if p.flags == 0 && p.wide < 90 { narrow += l }
            if p.flags == 0 { narrowest = min(narrowest, p.wide) }
            for i in 0..<n {
                let q = R(a + (b - a) * ((Double(i) + 0.5) / Double(n))), g = find.kind(q)
                if g == .house {
                    wall += l / Double(n)
                    if spots.count < 14 { spots.append("\(Log.place(q)) flags \(p.flags) wide \(p.wide)") }
                } else if g == .road {
                    road += l / Double(n)
                }
            }
        }
        test(
            wall / all < 0.001 && road / all < 0.001,
            String(
                format:
                    "paths: %.1f km; %.1f m lead through a wall and %.1f m over the roadway without saying so; %.1f km of "
                    + "pavement under 0.9 m wide",
                all / 1e6, wall / 1000, road / 1000, narrow / 1e6))
        if !spots.isEmpty { say("      at " + spots.joined(separator: " ")) }
    }

    func things() {
        var n: [PlanItem.Kind: Int] = [:], odd = 0
        let find = At(areas.values.filter { $0.level == 0 }, shown)
        for t in tiles {
            for i in t.items {
                n[i.kind, default: 0] += 1
                if i.level == 0 && (find.kind(i.p) == .house || find.kind(i.p) == nil) {
                    odd += 1
                    say("misplaced \(i.kind) \(i.id) at \(i.p)")
                }
            }
        }
        let ids = tiles.flatMap { $0.items.map(\.id) }
        test(odd == 0 && Set(ids).count == ids.count, "things: \(ids.count), \(odd) inside a house or off the map, every number once")
        say("      " + n.sorted { $0.key.rawValue < $1.key.rawValue }.map { "\($0.key) \($0.value)" }.joined(separator: ", "))
    }

    /// result, source and their difference, north up
    func pictures(_ dir: String, _ name: String, _ lo: MM, _ hi: MM, _ width: Int) {
        let a = Pic(lo, hi, width)
        for q in areas.values.sorted(by: { ($0.level, $0.id) < ($1.level, $1.id) }) where q.kind != .open {
            a.fill(q.rings, Pic.inks[q.kind]!)
            a.line(q.rings[0], 0x8a8a8a, 0.4, closed: true)
        }
        for h in shown {
            a.fill(h.rings, Pic.inks[.house]!)
            for r in h.rings { a.line(r, 0x8a6a48, 0.6, closed: true) }
        }
        let px = a.s * 1000
        for t in tiles {
            for l in t.lines {
                a.line(
                    l.p,
                    [.kerb: 0x303840, .parapet: 0x7a3b10, .wall: 0x5a4a3a, .fence: 0x2c6b2c, .bus: 0xd06000, .cycle: 0x008060][l.kind]!,
                    l.kind == .kerb ? 0.8 : 1.2, closed: l.closed)
            }
            for i in t.items {
                switch i.kind {
                case .tree: a.dot(i.p, Double(i.size) / 100 * 0.22 * px, 0x2f8f2f, 0.4)
                case .lamp: a.dot(i.p, 0.45 * px, 0xffb000)
                case .signal: a.dot(i.p, 0.5 * px, 0xe00000)
                case .slot:
                    let r = Double(i.turn) * .pi / 180, d = P2(sin(r), cos(r)), u = d * Double(i.long * 5),
                        v = inward(d) * Double(i.wide * 5), c = D(i.p)
                    a.line([R(c - u - v), R(c + u - v), R(c + u + v), R(c - u + v)], 0x3060e0, 0.8, closed: true)
                case .post, .stone: a.dot(i.p, 0.2 * px, 0x202020)
                case .bench, .planter, .bin, .barrier, .mouth: a.dot(i.p, 0.3 * px, 0x7030a0)
                }
            }
        }
        a.scale(100_000)
        a.save(dir + "/\(name)-result.png")
        if town.area == .sixth && (name == "district" || name == "garden") {
            if name == "district" {
                a.line(town.box, 0x79381b, 2, closed: true)
                a.line(Area.original, 0x235990, 2, closed: true)
            } else {
                for path in f.paths where path.flags & PlanPath.yard != 0 {
                    let p = f.stops[path.a].p, q = f.stops[path.b].p
                    if p.x < lo.x || p.y < lo.y || p.x > hi.x || p.y > hi.y { continue }
                    a.line([p, q], path.flags & PlanPath.stairs == 0 ? 0x875d25 : 0xf4f5f7, 1)
                    if path.flags & PlanPath.gate != 0 { a.dot(p, 6, 0x016189) }
                }
            }
            a.save(dir + (name == "district" ? "/whole.png" : "/garden.png"))
        }
        let b = Pic(lo, hi, width)
        for (l, k) in [
            (Source.Layer.road, Ground.road), (.cross, .cross), (.walk, .walk), (.mixed, .mixed), (.strip, .isle), (.isle, .isle),
            (.stairs, .stairs), (.house, .house)
        ] {
            for s in town.src[l] {
                b.fill(s.rings, Pic.inks[k]!)
                if l == .house || l == .road { b.line(s.rings[0], 0x8a8a8a, 0.5, closed: true) }
            }
        }
        b.scale(100_000)
        b.save(dir + "/\(name)-source.png")
        let d = Pic(lo, hi, width, paper: 0xffffff)
        for q in areas.values.sorted(by: { ($0.level, $0.id) < ($1.level, $1.id) }) where q.kind != .open && q.kind != .none {
            d.fill(q.rings, q.kind.driven ? 0xc8ccd2 : 0xeeeeee)
        }
        for h in shown { d.fill(h.rings, 0xdedad4) }
        let S = Raster.cell, red = Pic.ink(0xe00000), blue = Pic.ink(0x2060ff)
        for j in max(0, (lo.y - result.lo.y) / S)..<min(result.h, (hi.y - result.lo.y) / S) {
            for i in max(0, (lo.x - result.lo.x) / S)..<min(result.w, (hi.x - result.lo.x) / S) {
                let k = j * result.w + i, s = source.v[k], r = result.v[k]
                if s == 0 ? r & (Seen.rest.rawValue | Seen.bank.rawValue) != 0 : same(s, r) { continue }
                let p = d.at(MM(result.lo.x + i * S, result.lo.y + (j + 1) * S))
                d.c.setFillColor(s == 0 ? blue : red)
                d.c.fill(CGRect(x: p.x, y: p.y, width: max(1, Double(S) * d.s), height: max(1, Double(S) * d.s)))
            }
        }
        d.line(town.box, 0x000000, 1, closed: true)
        d.line(town.proof, 0x000000, 1, closed: true)
        d.scale(100_000)
        d.save(dir + "/\(name)-difference.png")
    }
}
extension Raster {
    /// the squares one outline covers
    static func around(_ rings: [[MM]], _ lo: MM, _ hi: MM) -> One {
        let a = MM(rings[0].map(\.x).min()!, rings[0].map(\.y).min()!), b = MM(rings[0].map(\.x).max()!, rings[0].map(\.y).max()!)
        let c = cell, l = MM(max(lo.x, lo.x + ((a.x - lo.x) / c - 1) * c), max(lo.y, lo.y + ((a.y - lo.y) / c - 1) * c)),
            h = MM(min(hi.x, lo.x + ((b.x - lo.x) / c + 2) * c), min(hi.y, lo.y + ((b.y - lo.y) / c + 2) * c))
        if h.x <= l.x || h.y <= l.y { return One(r: Raster(lo, lo), i: 0, j: 0, w: (hi.x - lo.x) / c) }
        let r = Raster(l, h)
        r.paint(rings, 1, add: true)
        return One(r: r, i: (l.x - lo.x) / c, j: (l.y - lo.y) / c, w: (hi.x - lo.x) / c)
    }
    struct One {
        let r: Raster, i: Int, j: Int, w: Int
        func each(_ f: (Int) -> Void) { for y in 0..<r.h { for x in 0..<r.w where r.v[y * r.w + x] != 0 { f((y + j) * w + x + i) } } }
    }
}
/// which piece of ground lies at a place, asked of the outlines themselves
final class At {
    private var cells: [Int: [Int]] = [:], items: [(Ground, [[MM]])] = [], box: [(MM, MM)] = []
    private let c = 8000
    init(_ a: [PlanArea], _ h: [PlanHouse]) {
        items = a.sorted { $0.id < $1.id }.map { ($0.kind, $0.rings) } + h.map { (.house, $0.rings) }
        for (i, q) in items.enumerated() {
            let r = q.1[0], a = MM(r.map(\.x).min()!, r.map(\.y).min()!), b = MM(r.map(\.x).max()!, r.map(\.y).max()!)
            box.append((a, b))
            for y in (a.y / c - 1)...(b.y / c + 1) {
                for x in (a.x / c - 1)...(b.x / c + 1) { cells[y * 100_003 + x, default: []].append(i) }
            }
        }
    }
    func kind(_ p: MM) -> Ground? { which(p).map { items[$0].0 } }
    func what(_ i: Int) -> Ground { items[i].0 }
    /// the number of the piece at a place
    func which(_ p: MM) -> Int? {
        for i in cells[Int((Double(p.y) / Double(c)).rounded(.towardZero)) * 100_003 + p.x / c] ?? [] {
            let b = box[i]
            if p.x < b.0.x || p.x > b.1.x || p.y < b.0.y || p.y > b.1.y { continue }
            if within(items[i].1, p) { return i }
        }
        return nil
    }
}

extension Check {
    func garden() {
        guard let gardens = town.gardens else { return }
        let first = lines.count
        func inside(_ p: MM) -> Bool { within(gardens.park, p) }
        let trees = tiles.flatMap(\.items).filter { $0.kind == .tree && inside($0.p) }
        let invent = trees.filter { $0.sort & PlanItem.invented != 0 }
        let water = areas.values.filter { $0.kind == .water && $0.level == 0 && inside($0.rings[0][0]) }
        let paths = f.paths.filter { inside(f.stops[$0.a].p) && inside(f.stops[$0.b].p) }
        let cars = f.edges.filter { e in
            e.flags & PlanEdge.closed == 0 && inside(R((D(f.nodes[e.a].p) + D(f.nodes[e.b].p)) / 2))
        }
        let stairs = paths.filter { $0.flags & PlanPath.stairs != 0 }
        let gates = f.paths.filter { $0.flags & PlanPath.gate != 0 && inside(f.stops[$0.b].p) }
        test(
            water.count >= 2 && !stairs.isEmpty && !trees.isEmpty && !gates.isEmpty && cars.isEmpty,
            "Luxembourg: \(water.count) basins, \(trees.count) trees (\(invent.count) inferred), "
                + "\(paths.count) walk pieces, \(stairs.count) on steps, \(gates.count) gate links, \(cars.count) open car pieces")
        // The survey's named park stops inside the fence in places. Count only
        // the intersection, even for a concave plot whose centre is outside.
        let mask = Flat(town.lo, town.hi)
        mask.add(gardens.park, area: 0)
        let kinds: [Ground] = [.sand, .lawn, .hedge, .water, .sport, .stairs]
        for a in areas.values.sorted(by: { $0.id < $1.id }) where kinds.contains(a.kind) && a.level == 0 {
            mask.add(a.rings, area: Int32(a.id))
        }
        mask.build()
        var ids = [Ground: Set<Int>](), size = [Ground: Int]()
        for t in 0..<mask.count {
            let region = Int(mask.region[t])
            guard mask.has(region, 0) else { continue }
            for part in mask.regions[region] where part.turn != 0 && part.area > 0 {
                let id = Int(part.area), kind = areas[id]!.kind
                ids[kind, default: []].insert(id)
                size[kind, default: 0] += Int(mask.size2(t))
            }
        }
        for k in kinds {
            say("  \(k): \(ids[k]?.count ?? 0) pieces, \((size[k] ?? 0) / 2000000) m2")
        }
        let levels = water.map { Set($0.y.flatMap { $0 }) }
        let steps = stairs.map { abs(f.stops[$0.a].y - f.stops[$0.b].y) }.reduce(0, +)
        test(
            levels.allSatisfy { $0.count == 1 } && steps > 0,
            "basin levels \(levels.compactMap { $0.first }.sorted()) cm, cumulative stair rise and fall \(steps) cm")
        let hedges = areas.values.filter { $0.kind == .hedge }
        let borders = hedges.filter { $0.level == 1 && away(middle($0.rings[0]), gardens.park[0]) < 45000 }
        say("  district hedge pieces \(hedges.count), of which \(borders.count) are roadside canopies beside Luxembourg")
        let rail = tiles.flatMap(\.lines).filter { $0.kind == .parapet && inside($0.p[0]) }
        let monuments = homes.filter { [105921, 77560, 126519].contains($0.id) }
        test(
            monuments.count == 3 && !rail.isEmpty && !hedges.isEmpty,
            "garden buildings \(monuments.map(\.id).sorted()), terrace parapets \(rail.count), drops \(rail.map(\.step).sorted()) cm")
        print(lines.dropFirst(first).joined(separator: "\n"))
    }
}

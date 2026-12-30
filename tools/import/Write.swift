import Foundation

let creditsText = "Contains data of the City of Paris and Apur, Open Database License 1.0."

extension Town {
    /// does an outline cover any ground of a tile, or run along its border?
    static func reaches(_ rings: [[MM]], _ lo: MM, _ hi: MM) -> Bool {
        let b = rings[0]
        var x0 = Int.max, x1 = Int.min, y0 = Int.max, y1 = Int.min
        for p in b {
            x0 = min(x0, p.x)
            x1 = max(x1, p.x)
            y0 = min(y0, p.y)
            y1 = max(y1, p.y)
        }
        if x1 < lo.x || x0 > hi.x || y1 < lo.y || y0 > hi.y { return false }
        if x0 >= lo.x && x1 <= hi.x && y0 >= lo.y && y1 <= hi.y { return true }
        if [lo, MM(hi.x, lo.y), hi, MM(lo.x, hi.y)].contains(where: { within(rings, $0) }) { return true }
        for r in rings {
            for i in r.indices {
                let a = D(r[i]), d = D(r[i + 1 == r.count ? 0 : i + 1]) - a
                var s = 0.0, e = 1.0, out = false
                for (p, q, l, h) in [(a.x, d.x, Double(lo.x), Double(hi.x)), (a.y, d.y, Double(lo.y), Double(hi.y))] {
                    if abs(q) < 1e-9 {
                        if p < l || p > h { out = true }
                        continue
                    }
                    let u = (l - p) / q, v = (h - p) / q
                    s = max(s, min(u, v))
                    e = min(e, max(u, v))
                }
                if !out && s <= e { return true }
            }
        }
        return false
    }
    private func tile(_ p: MM) -> SIMD2<Int> {
        SIMD2(Int((Double(p.x) / Double(PlanTile.size)).rounded(.down)), Int((Double(p.y) / Double(PlanTile.size)).rounded(.down)))
    }

    /// kerbs, walls of yards, fences of gardens, parapets above the river, painted lanes
    func outlines() -> [(SIMD2<Int>, PlanLine)] {
        var out: [(SIMD2<Int>, PlanLine)] = []
        let S = street!
        var sum: [PlanLine.Kind: Double] = [:]
        for (i, q) in S.parts.enumerated() where q.label.kind.known && q.label.kind != .house && !q.label.kind.driven {
            let inner = q.label.kind.inner, H = streetHeights[i]
            for (r, ring) in q.rings.enumerated() {
                let n = ring.count
                let what: [PlanLine.Kind?] = ring.indices.map { j in
                    let o = Int(q.beside[r][j])
                    if o < 0 { return nil }
                    let k = S.parts[o].label.kind
                    if inner { return k.known && k != .house && !k.inner ? (q.label.kind == .yard ? .wall : .fence) : nil }
                    if kerbed[i].count > r && kerbed[i][r][j] { return .kerb }
                    if k == .open {
                        let a = D(ring[j]), b = D(ring[(j + 1) % n]), u = unit(b - a), m = (a + b) / 2 + P2(u.y, -u.x) * 400
                        if let t = riverFind.at(R(m)), river1.of[t] >= 0, river1.parts[Int(river1.of[t])].label.kind != .water,
                            abs(ground.low.at(R(m)) - ground.walk.at(R(m))) < 45
                        {
                            return nil
                        }
                        return .parapet
                    }
                    return nil
                }
                let home: [SIMD2<Int>] = ring.indices.map { tile(R((D(ring[$0]) + D(ring[($0 + 1) % n])) / 2)) }
                func put(_ k: PlanLine.Kind, _ t: SIMD2<Int>, _ p: [MM], _ y: [Int], _ closed: Bool) {
                    var rise = 0.0
                    if k == .kerb {
                        for j in p.indices {
                            rise +=
                                Double(y[j])
                                - (self.land.corner(p[j]).map { self.land.road[$0] }.flatMap { $0.isNaN ? nil : $0 }
                                    ?? self.ground.road.at(p[j]))
                        }
                        rise /= Double(p.count)
                    }
                    let step = Int(rise.rounded())
                    for j in 1..<p.count { sum[k, default: 0] += len(D(p[j]) - D(p[j - 1])) }
                    if closed { sum[k]! += len(D(p[0]) - D(p[p.count - 1])) }
                    out.append((t, PlanLine(kind: k, closed: closed, p: p, y: y, step: max(0, step))))
                }
                if let k = what[0], !inner, what.allSatisfy({ $0 == k }), home.allSatisfy({ $0 == home[0] }) {
                    put(k, home[0], ring, H[r], true)
                    continue
                }
                var first = 0
                for j in 0..<n {
                    let b = (j + n - 1) % n
                    if what[j] != what[b] || home[j] != home[b] {
                        first = j
                        break
                    }
                }
                var p: [MM] = [], y: [Int] = [], at = SIMD2(0, 0), kind: PlanLine.Kind? = nil
                func close() {
                    if let k = kind, p.count > 1 { put(k, at, p, y, false) }
                    p = []
                    y = []
                    kind = nil
                }
                for c in 0..<n {
                    let j = (first + c) % n, e = (j + 1) % n
                    guard let k = what[j] else {
                        close()
                        continue
                    }
                    if k != kind || home[j] != at {
                        close()
                        kind = k
                        at = home[j]
                        p = [ring[j]]
                        y = [H[r][j]]
                    }
                    // a gate leaves a gap in the wall, stairs and ramps to the river bank one in the parapet
                    if inner || k == .parapet {
                        let a = D(ring[j]), b = D(ring[e]), L = len(b - a), u = unit(b - a)
                        var here: [(Double, Double)] = []
                        if L > 900 {
                            for o in openings {
                                let q = onto(a, b, o.0)
                                if len(q.0 - o.0) < 30 { here.append((q.1 * L, o.1)) }
                            }
                        }
                        here.sort { $0.0 < $1.0 }
                        for g in here {
                            let w = min(g.1, L - 300), s = min(max(g.0, w / 2 + 100), L - w / 2 - 100), h0 = Double(H[r][j]),
                                h1 = Double(H[r][e])
                            func h(_ t: Double) -> Int { Int((h0 + (h1 - h0) * t / L).rounded()) }
                            p.append(R(a + u * (s - w / 2)))
                            y.append(h(s - w / 2))
                            close()
                            kind = k
                            p = [R(a + u * (s + w / 2))]
                            y = [h(s + w / 2)]
                        }
                    }
                    p.append(ring[e])
                    y.append(H[r][e])
                }
                close()
            }
        }
        for (k, n) in [(PlanLine.Kind.kerb, "kerb"), (.parapet, "parapet above the river"), (.wall, "yard wall"), (.fence, "garden fence")]
        { log.add("lines: metres of " + n, Int((sum[k] ?? 0) / 1000)) }
        for s in src[.lane] {
            let c = R(middle(s.rings[0]))
            guard let g = ground(at: c), g.kind.known else { continue }
            let ring = s.rings[0]
            out.append(
                (
                    tile(c),
                    PlanLine(
                        kind: s.text("lib_classe").contains("bus") ? .bus : .cycle, closed: s.closed, p: ring,
                        y: ring.map { Int(height(at: $0).rounded()) })
                ))
            log.add("painted bus and cycle lanes")
        }
        return out
    }

    /// outer kerb and building line of every block
    func blockLines() {
        let S = street!, keep = labels
        labels = [Label(kind: .walk, from: nil, n: 0, rank: 0), Label(kind: .yard, from: nil, n: 1, rank: 0)]
        defer { labels = keep }
        func on(_ f: (Ground) -> Bool, _ l: Int32) -> Level { level(S.f, S.of.map { $0 >= 0 && f(S.parts[Int($0)].label.kind) ? l : -1 }) }
        let body = on({ $0.known && !$0.driven && $0 != .mixed }, 0), walls = on({ $0 == .house || $0.inner }, 1)
        var inside: [Int: [Int]] = [:]
        for (i, w) in walls.parts.enumerated() {
            let b = Int(body.of[w.first])
            if b >= 0 { inside[b, default: []].append(i) }
        }
        file.blocks = []
        for (i, b) in body.parts.enumerated() {
            let fronts = (inside[i] ?? []).filter { walls.parts[$0].area > 30 }
            if fronts.isEmpty {
                if b.area > 150 { file.blocks.append(PlanBlock(id: file.blocks.count + 1, kind: .walk, kerb: b.rings[0], front: [])) }
                continue
            }
            for w in fronts {
                file.blocks.append(PlanBlock(id: file.blocks.count + 1, kind: .yard, kerb: b.rings[0], front: walls.parts[w].rings[0]))
            }
        }
        log.add("blocks and squares", file.blocks.count)
    }

    /// 12. everything into tiles
    func tiles() -> [PlanTile] {
        let S = PlanTile.size, x0 = lo.x / S, z0 = lo.y / S, nx = hi.x / S - x0, nz = hi.y / S - z0
        var areas: [PlanArea] = []
        for (i, q) in street.parts.enumerated() where q.label.kind != .house {
            areas.append(
                PlanArea(
                    id: areas.count + 1, kind: q.label.kind == .gardenSteps ? .stairs : q.label.kind, level: 0, h: 0, rings: q.rings,
                    y: streetHeights[i]))
        }
        for (i, q) in river1.parts.enumerated() {
            let y = riverHeights[i].flatMap { $0 }
            areas.append(
                PlanArea(
                    id: areas.count + 1, kind: q.label.kind, level: -1, h: y.reduce(0, +) / max(1, y.count), rings: q.rings,
                    y: riverHeights[i]))
        }
        // The overhang of a roadside hedge can span a footway or even a kerb.
        // Preserve it above the surveyed surface without closing the path beneath it.
        if let garden = gardens {
            for s in garden.woods where s.text("nature") == "Haie" {
                let centre = R(middle(s.rings[0]))
                if garden.places.contains(where: { within($0.rings, centre) }) || !inside(centre) { continue }
                let heights = s.rings.map { $0.map { garden.terrain.cm($0) } }
                areas.append(PlanArea(id: areas.count + 1, kind: .hedge, level: 1, rings: s.rings, y: heights))
            }
        }
        let houses = built.map { b -> PlanHouse in
            if var old = district?.houses[b.id], old.rings == b.rings, Area.core(R(middle(old.rings[0]))) {
                // A party wall carries the neighbour's height in the released plan.
                // Retain it even if the neighbour at the cut now has another roof.
                let previous = old.more?.spots ?? []
                var current = b.more
                for i in previous.indices where i < current.spots.count {
                    var s = current.spots[i]
                    if abs(s.sill - previous[i].sill) > 3 { continue }
                    s.sill = previous[i].sill
                    s.steps = previous[i].steps
                    if s == previous[i] { current.spots[i] = s }
                }
                old.more = current
                return old
            }
            return PlanHouse(
                id: b.id, rings: b.rings,
                sides: b.kind.enumerated().map { r, k in
                    k.enumerated().map { j, x in
                        PlanSide(
                            kind: x, to: x == .party && b.party[r][j] >= 0 ? Int(built[b.party[r][j]].base) + built[b.party[r][j]].tall : 0)
                    }
                }, base: Int(b.base), tall: b.tall, floors: b.floors, age: b.age, roof: b.roof, more: b.more)
        }
        let lines = outlines() + terraceLines()
        blockLines()
        let homeOf = houses.map { tile(R(middle($0.rings[0]))) }
        file.name = area == .first ? "Paris 1" : "Paris 6"
        file.layout = 1
        file.credits = creditsText + (area == .first ? "" : " IGN - BD TOPO and RGE ALTI, December 2026.")
        return Many1.map(nx * nz) { k in
            let x = x0 + k % nx, z = z0 + k / nx
            var t = PlanTile(x: x, z: z)
            let me = SIMD2(x, z)
            for j in 0..<PlanTile.side {
                for i in 0..<PlanTile.side {
                    let p = MM(t.lo.x + i * PlanTile.step, t.lo.y + j * PlanTile.step)
                    if let y = self.district?.grid[p], Area.core(p) {
                        t.heights.append(y)
                    } else if let gardens = self.gardens, within(gardens.park, p) {
                        t.heights.append(gardens.terrain.cm(p))
                    } else {
                        t.heights.append(Int(self.height(at: p).rounded()))
                    }
                }
            }
            t.areas = areas.filter { Town.reaches($0.rings, t.lo, t.hi) }
            for (i, h) in houses.enumerated() where homeOf[i] == me || Town.reaches(h.rings, t.lo, t.hi) {
                var h = h
                if homeOf[i] != me { h = PlanHouse(id: h.id, home: false, rings: h.rings, tall: 0, floors: 0, age: 0, roof: 0) }
                t.houses.append(h)
            }
            t.items = self.items.filter { self.tile($0.p) == me }
            t.lines = lines.filter { $0.0 == me }.map(\.1)
            return t
        }.filter { self.area == .first || Town.reaches([self.box], $0.lo, $0.hi) }
    }

    /// the text that goes with the layout file: what it holds, where it comes from, its licence
    func manual(_ dir: String, _ size: Int, _ tiles: Int, _ ign: String, _ original: String) -> String {
        let list = (area == .first ? [dir] : [dir, original, ign]).map {
            (try? String(contentsOfFile: $0 + "/sources.txt", encoding: .utf8)) ?? ""
        }.joined(separator: "\n")
        let b = area.box
        let name = area == .first ? "district 1" : "6th arrondissement with a 60 m rim and district 1"
        let boxText = String(format: "%.4f, %.4f to %.4f, %.4f", b.0, b.1, b.2, b.3)
        let files = list.split(separator: "\n").map { $0.split(separator: "\t").map(String.init) }.filter {
            $0.count == 4 && $0[0].hasSuffix(".geojson")
        }.map { "  \($0[0])\n    \($0[3])" }
        func numbered(_ a: [String]) -> String { a.enumerated().map { "  \($0.offset)  \($0.element)" }.joined(separator: "\n") }
        return """
            paris-layout.plan: layout of the true-size town, \(name)
            ===========================================================

            CREDITS
              \(file.credits)
              Contient des données de la Ville de Paris et de l'Apur, licence Open Database License 1.0.

            LICENCE
              This file and paris-layout.plan are a database derived from the files listed below. They are under the Open
              Database License (ODbL) 1.0, https://opendatacommons.org/licenses/odbl/1-0/
              Whoever is given the game must be offered these two files under the same licence. The game's code, models,
              missions and people are not part of them.
              The files hold no personal data: of shops only the type of trade and the place.

            MADE FROM (fetched \(area.date); box \(boxText))
            \(files.joined(separator: "\n"))

            HOW
              tools/paris-import.sh turns the files above into this one. The same files always give the same bytes. report.txt
              says what was repaired and measured.

            FRAME
              Whole millimetres. x = east (Lambert-93) - 650,000 m; z = 6,862,000 m - north (Lambert-93). Tiles are 256 m wide;
              \(tiles) tiles, \(size) bytes.
              Heights in cm over sea level (city system, as in the levelling file). The river lies at \(Heights.water).

            GROUND (one flat map without gaps or overlaps on level 0; level -1 is the river bank, seen where level 0 is "open",
            and the water under bridges)
            \(Ground.allCases.map { "  \($0.rawValue)  \($0)" }.joined(separator: "\n"))
              Outlines are whole, also where they reach beyond the tile. Every corner has its own height. At a kerb the two
              sides have different heights at the same corner.
              "none": ground beyond the district, and a few strips along its rim of which none of the files says what they are
              (listed in report.txt).
              Streets at the rim that the surface files leave out are drawn along their surveyed kerbs, heights, lamps and
              parking bays; a few last metres by hand (Jardin du Luxembourg, two quays, three kerbs).

            HOUSES
              Numbers are those of Apur's outlines. sides: 0 street, 1 yard, 2 party wall (with the height of the neighbour's
              eaves). Flags: 1 known monument, 2 height worked out from the number of floors, 4 nobody can walk in from the
              ground.
              Numbers from 10,000,000 on: buildings the house file leaves out (sheds, glass roofs, back buildings), outline and
              floors from the volume file, height worked out from the floors.
              Spots in walls: 0 door, 1 gateway, 2 shop; each with the height of its threshold, which is that of the ground
              before it, and the number of steps of about 17 cm inside from there up (or down, below zero) to the floor. Doors
              without a gateway are placed by us.
              Trades of shops:
            \(numbered(trades.map(\.0)))

            THINGS (kind, then `sort`)
              tree: size = height in cm, wide = trunk in cm; sort:
            \(numbered(treeSorts.map(\.0)))
              lamp: size = height of the light in cm (0: not known); wide = colour of the light in kelvin; long = number of
              lights; sort 0 on a wall, 1 on a post, 2 under a ceiling, 3 floodlight, 4 in the ground; + 8 old style
              slot: parking place, middle, wide x long in cm; size = number of vehicles; sort + 16 square to the kerb, + 32
              slanting, + 64 on the pavement:
            \(numbered(parkSorts))
              signal: pole; turn = where it looks; sort 1 light for cars, + 2 for walkers, + 4 small repeat light
              post: wide in cm; sort 0 thin, 1 heavy, 2 square, 3 large round
              barrier: wide x long; sort 0 railing, 1 crossed barrier, 2 bicycle stand or short rail
              bench: sort 0 single, 1 double.  bin, planter, stone (guard stone at a gate), mouth (stairs down to the metro or a
              car park): wide x long

            LINES
              kerb (step = its height in cm), parapet above the river, wall of a yard, fence of a garden (with gaps at gates and
              where stairs and ramps arrive), outlines of painted bus and cycle lanes

            STREETS
              Pieces between junctions with name, width and direction. The width runs from one border of the street to the other
              with the islands between; a piece inside a junction has that of the street it continues. The line keeps clear of
              islands, posts and railings; where an island parts a street, each direction has a line of its own.
              Flags: 1 one way, 2 bridge, 4 stairs, 8 closed to cars (by the street plan, or because posts leave no way), 16
              direction read from the traffic lights, 32 direction chosen by us because two cars cannot pass, 64 crosses a
              lowered kerb.
              In district 1 the directions come from the city survey and may differ from current traffic rules.
            WALKERS
              Paths of people: 1 marked crossing, 2 with lights, 4 stairs, 8 through a gate in a wall or through a house (one
              house for each path; two houses meet at the wall they share), 16 over the roadway without a crossing, 32 not in
              the sources, 64 inside a block, 128 last steps to a door.
            """ + "\n" + (area == .sixth ? extraSources : "")
    }

    private var extraSources: String {
        """
        DISTRICT 1 AND GARDEN SUPPLEMENT
          District 1 survey of 23 December 2026, 48.8488, 2.3288 to 48.8590, 2.3448.
          Boundary from area6.geojson. IGN - BD TOPO and RGE ALTI, December 2026, Licence Ouverte 2.0.
          rgealti-heights.json and rgealti-heights.f32 provide the local ground heights.
          Hedges on level 1 are roadside canopies above the street surface.
          Tree sort bit 128 marks an invented row. Subtract 128 for its type.
          The garden parapets follow the retaining walls. Their step is the estimated drop in cm.
          Path widths and the layout of the central lawns are inferred. No individual flower beds are surveyed.
          IGN directions are used on matching streets outside district 1 where there is a return route.
        """ + "\n"
    }
}

extension Town {
    // The IGN retaining walls are open at the stairs. The high side carries the
    // balustrade, while the low side still belongs to the lower promenade.
    func terraceLines() -> [(SIMD2<Int>, PlanLine)] {
        guard let garden = gardens else { return [] }
        var result: [(SIMD2<Int>, PlanLine)] = []
        for wall in garden.walls {
            let r = wall.rings[0]
            var points: [MM] = [], high: [Int] = [], drop: [Int] = []
            func finish() {
                if points.count > 1 {
                    let h = drop.reduce(0, +) / drop.count
                    let line = PlanLine(kind: .parapet, p: points, y: high, step: h)
                    result.append((tile(points[points.count / 2]), line))
                }
                points = []
                high = []
                drop = []
            }
            for (a, b) in zip(r, r.dropFirst()) {
                let n = max(1, Int(ceil(len(D(b) - D(a)) / 1500)))
                let normal = inward(unit(D(b) - D(a))) * 3500
                for i in 0...n {
                    let q = D(a) + (D(b) - D(a)) * (Double(i) / Double(n))
                    if garden.steps.nearest(q, 4000).i >= 0 {
                        finish()
                        continue
                    }
                    if points.last == R(q) { continue }
                    let left = garden.terrain.cm(R(q + normal)), right = garden.terrain.cm(R(q - normal))
                    points.append(R(q))
                    high.append(max(left, right))
                    drop.append(abs(left - right))
                }
            }
            finish()
        }
        return result
    }
}

import Metal
import simd
import Foundation
import QuartzCore

/// The default map loads in pieces around the player.
/// TestTown supplies an invented layout for tests without survey data.
final class Town {
    /// The town build selects this automatically. Use --town or PANAME_TOWN=1 on the small build.
    static let wanted =
        CommandLine.arguments.contains("--town") || ProcessInfo.processInfo.environment["PANAME_TOWN"] == "1"
        || Bundle.main.object(forInfoDictionaryKey: "PanameTown") != nil
    /// a plan made elsewhere: PANAME_PLAN=<file>, or town.plan inside the app. Without one the town is invented
    static let plan: URL? =
        ProcessInfo.processInfo.environment["PANAME_PLAN"].map { URL(fileURLWithPath: $0) }
        ?? Bundle.main.url(forResource: "town", withExtension: "plan")
    static let source = plan.flatMap(PlanFile.open)
    /// what stands under the street names
    var name: String { invented ? L("Ville d’essai", "Test town") : file.name }
    func greeting(_ p: V2, _ hour: Float) -> String {
        if invented { return L("Ville fictive", "Fictional town") }
        let m = Int(hour * 60 + 0.5) % 1440, h = m / 60, q = m % 60
        return Game.district(p) + ", "
            + L(
                q == 0 ? "\(h) h" : String(format: "%d h %02d", h, q),
                (q == 0 ? "\((h + 11) % 12 + 1)" : String(format: "%d:%02d", (h + 11) % 12 + 1, q)) + (h < 12 ? " am" : " pm"))
    }
    let file: PlanFile, graph: TownGraph, guide: TownGraph.Guide, lead: TownLead, edge: TownEdge, start: V2, invented: Bool
    private let finder: TownGraph.Finder
    private unowned let city: City
    weak var renderer: Renderer?
    // a real town: its squares with the invented land round them, the ground of all of them, its bridges
    private(set) var ready: [Int: PlanTile] = [:], lays: [Int: TownLay] = [:], bridges: [TownBridge] = [], rim: TownRim?
    private(set) var skip = Set<Int>(), stops: [(V2, V2, Float)] = [], look: [Int: Float] = [:], bays: [Int: [TownBay]] = [:],
        paved = Set<Int>(), bank: TownBank?,
        levelled = 0, added = 0 /* street lamps the plan does not have */, walk: TownWalk?, shore: TownShore?, street: TownStreet?,
        sets: [TownSet] = []
    /// The café terraces and where every chair stands, as the survey left them. The workers read this copy: while they build,
    /// the game still adds places to the lists of the city.
    private(set) var seats: (cafes: [Terrasse], spots: [V2]) = ([], [])
    var rounds: Later<TownRounds>?
    private(set) var bins = BinPlan()
    private(set) var routes: TownRoutes?
    private var addresses = TownFront.Book()
    var garden: TownGarden? { kit?.garden }
    private var kit: TownKit!, plain: World!, posts: [Int: [(Int, V2, Float)]] = [:]  // signals of every square, put down with it
    // heights of the whole town, one number every 16 m
    private var heights: [Float] = [], hx = 0, hz = 0, hn = 0, hm = 0
    private(set) var loader: Loader, tiles: [Int: TilePiece] = [:]
    private var fronts: [Loader.Key: FrontPiece] = [:], yards: [Loader.Key: YardPiece] = [:], fars: [Int: FarPiece] = [:],
        paints: [Loader.Key: PaintPiece] = [:], lights: [Loader.Key: LightPiece] = [:]
    private let pool = DispatchQueue(label: "town", qos: .userInitiated, attributes: .concurrent), lock = NSLock()
    private var inbox: [(key: Loader.Key, piece: AnyObject, ms: Double, bytes: Int)] = [], grave: [(Int, AnyObject)] = [], picture = 0,
        changed = false, first = 0
    // what the tests ask for
    // sag: worst gap between the drawn ground and where one stands, in which square, over how many squares
    private(set) var lateSquares = 0, lateFronts = 0, slowestStep = 0.0, slowestSwap = 0.0, stepMS: [Double] = [], swapped = 0,
        squareMS: [Double] = [], frontMS: [Double] = [], opened = 0.0, sag: (Float, Int, Int, Int) = (0, 0, 0, 0)

    init(_ c: City) {
        let t0 = CACurrentMediaTime()
        city = c
        let plan = Town.source
        if plan == nil && Startup.release { Startup.fail(.file("town.plan")) }
        if var f = plan {
            guard !f.index.isEmpty, f.blocks.allSatisfy({ !$0.kerb.isEmpty }) else { Startup.fail(.file("town.plan")) }
            TownMend.unfold(&f)
            TownMend.shut(&f)
            if f.wholeSixth { TownMend.unfold(&f, driving: true) }
            file = f
            invented = false
        } else {
            // invented, but through the same bytes as a file
            let (f, ts) = TestTown.make()
            file = GPU.need(PlanFile.read(Data(f.bytes(ts))))
            invented = true
        }
        graph = TownGraph(file)
        guide = TownGraph.Guide(graph)
        lead = TownLead(graph)
        edge = TownEdge(file, rows: invented ? [2, 1, 11] : [1, 0, 8])
        finder = TownGraph.Finder(graph)
        let index = file.index, size = 256.0
        loader = Loader.standard { x, z, s in
            let k = Int(size / s)
            return index[PlanFile.key(Int((Double(x) / Double(k)).rounded(.down)), Int((Double(z) / Double(k)).rounded(.down)))] != nil
        }
        // Numbered as in `YardPiece`, `PaintPiece` and `LightPiece`. Each is due a little beyond where it is last seen: yards 110 m, paint 240 m,
        // and rays reach 420 m, but a tile counts for them by the ball round it, which stands out some 57 m
        loader.layers += [
            .init(name: "yards", size: 128, reach: 180, due: 120, keep: 330, after: 0, ms: 10, bytes: 5e5),
            .init(name: "paint", size: 256, reach: 310, due: 250, keep: 460, after: 0, ms: 15, bytes: 1.5e6),
            .init(name: "light", size: 256, reach: 540, due: 480, keep: 690, after: 0, ms: 5, bytes: 1.7e6)
        ]
        let at = file.places
        hx = at.map(\.0).min()! * 16
        hz = at.map(\.1).min()! * 16
        hn = (at.map(\.0).max()! + 1) * 16 - hx + 1
        hm = (at.map(\.1).max()! + 1) * 16 - hz + 1
        heights = Array(repeating: 0, count: hn * hm)
        var known = [Bool](repeating: false, count: hn * hm)
        loader.beyond = { [edge] l, x, z in edge.scenery(l, x, z) }
        if invented {
            start = V2(3300, 3300)
        } else if file.wholeSixth || file.name == "Paris 1" {
            start = V2(1369.5283, 348.04346)
        } else {
            var s = V2(0, 0)
            for b in file.blocks { s += V2(Float(b.kerb[0].x / 1000), Float(b.kerb[0].y / 1000)) / Float(max(file.blocks.count, 1)) }
            start = s
        }
        // heights, lamps and parking places of the whole town: small, and numbered once and for all
        let R = city.roads
        R.take(graph)
        let g = graph, made = invented
        let read = Many.map(at.count, part: 1) { [file] i -> (PlanTile, [V3], [(V2, Float)])? in
            guard let t = file.tile(at[i].0, at[i].1) else { return nil }
            var l: [V3] = [], s: [(V2, Float)] = []
            for q in t.items where made {
                let p = V2(Float(Double(q.p.x) / 1000), Float(Double(q.p.y) / 1000)), y = Float(PlanTile.height(t.heights, t.lo, q.p) / 100)
                if q.kind == .lamp {
                    l.append(v3(p, y + 0.1 + (Town.wide(g, p) ? 5.4 : 4.4) + 0.3))
                } else if q.kind == .slot {
                    s.append((p, Float(q.turn) * .pi / 180))
                }
            }
            return (t, l, s)
        }
        if Startup.release && read.contains(where: { $0 == nil }) { Startup.fail(.file("town.plan")) }
        for case let (t, l, s)? in read {
            if !made { ready[PlanFile.key(t.x, t.z)] = t }
            for j in 0...16 {
                for i in 0...16 {
                    let k = (t.z * 16 + j - hz) * hn + t.x * 16 + i - hx
                    heights[k] = Float(t.heights[j * 17 + i]) / 100
                    known[k] = true
                }
            }
            for p in l {
                c.lampGrid[City.key(V2(p.x, p.z), 40), default: []].append(c.lamps.count)
                c.lamps.append(p)
            }
            for q in s {
                c.slotGrid[City.key(q.0, 40), default: []].append(c.slots.count)
                c.slots.append(Slot(p: q.0, h: q.1, id: c.slots.count))
            }
        }
        if file.name == "Paris 1" || file.wholeSixth {
            var missing = TownMend.outlines
            for key in Array(ready.keys) {
                guard var tile = ready[key] else { continue }
                for i in tile.houses.indices {
                    let h = tile.houses[i]
                    if file.wholeSixth && tile.x == 1 && tile.z == 5 && Montparnasse.fragment(h.id) {
                        tile.houses[i].home = false
                    }
                    if !h.home || missing[h.id] == nil { continue }
                    if TownMend.unchanged(h) {
                        missing[h.id] = nil
                    } else {
                        // Fall back to a plain house until the carving fits the new outline.
                        tile.houses[i].more?.flags &= ~PlanMore.monument
                    }
                }
                ready[key] = tile
            }
            for (id, entry) in missing {
                print("PANAME: missing or changed outline of \(entry.0) (\(id)). Check the corner numbers in Monument.swift.")
            }
        }
        if invented { addresses = TownFront.addresses(read.compactMap { $0?.0 }, [:], graph) }
        TownEdge.fill(&heights, known, hn, hm)
        // where people walk: just inside the kerb
        let bs = file.blocks,
            loops = Many.map(bs.count) { i -> [V2] in
                let b = bs[i], r = Flat.shrink([b.kerb], 700).max { abs(area2($0)) < abs(area2($1)) } ?? b.kerb
                return r.map { V2(Float(Double($0.x) / 1000), Float(Double($0.y) / 1000)) }
            }
        for (i, b) in bs.enumerated() {
            let k = b.kerb.map { V2(Float(Double($0.x) / 1000), Float(Double($0.y) / 1000)) }, lo = k.reduce(k[0]) { simd_min($0, $1) },
                hi = k.reduce(k[0]) { simd_max($0, $1) }
            city.blocks.append(Block(face: i, curb: k, facade: [], loop: loops[i], center: (lo + hi) * 0.5, style: 0, kind: .block))
        }
        opened = CACurrentMediaTime() - t0
    }
    /// the houses of the plan with a corner in a box
    func planned(_ lo: V2, _ hi: V2) -> [PlanHouse] {
        ready.values.flatMap(\.houses).filter {
            $0.rings.contains {
                $0.contains {
                    let p = TownMend.m($0)
                    return p.x > lo.x && p.y > lo.y && p.x < hi.x && p.y < hi.y
                }
            }
        }
    }
    /// boulevards and avenues have the tall lamps
    static func wide(_ g: TownGraph, _ p: V2) -> Bool { g.nearest(p, reach: 1).map { g.edges[$0.0].cls >= 2 } ?? false }
    static var begun = 0.0
    static var clock: Double { CACurrentMediaTime() }
    private func lapped(_ n: String, _ t0: Double) { parts.append((n + " until", CACurrentMediaTime() - t0)) }
    private let wait = DispatchGroup()
    private var monuments: Later<[Model]>?
    func beginSurvey() {
        if !invented {
            let t = Town.clock
            DispatchQueue.global(qos: .userInitiated).async(group: wait) {
                self.surveyTimes.append(("survey queued", Town.clock - t))
                self.survey()
            }
        }
    }
    /// after the shared models are there
    func furnish() {
        let t0 = CACurrentMediaTime()
        defer { parts.append(("models of the town", CACurrentMediaTime() - t0)) }
        kit = TownKit(world: city.world, kit: city.kit, trees: city.mTree, lamps: city.mLamp, bench: city.mBench, radius: [])
        parts.append(("shared models", t0 - Town.begun))
        lapped("houses' parts", t0)
        if !invented {
            kit.things = TownThings(city.world)
            lapped("things", t0)
            wait.wait()
            parts += surveyTimes
            lapped("survey waited for", t0)
            kit.street = street
            kit.letters = city.world.add(Craft.letters())
            kit.shelter = city.world.add(TownPaths.shelter())
            kit.stalls = street?.stalls ?? [:]
            kit.sets = zip(sets, monuments!.value).map { ($0, city.world.add($1)) }
            lapped("monuments", t0)
            kit.garden = TownGarden(self, city.world)
            kit.garden?.finish(city, kit.things![.chestnut])
            kit.bikes = city.mBikes
        }
        kit.houses.numberPlates(addresses)
        if rim != nil {
            var names = StreetPlates(self, kit.houses, city.kit)
            names.makeModels(kit.houses)
            kit.houses.streets = names
            lapped("street plates", t0)
        }
        kit.radius = city.world.models.map(\.radius)
        if file.wholeSixth { Montparnasse.install(city.world) }
        plain = TownPlain.make(box.0, box.1, drop: invented ? 9 : 16, grid)  // a real river lies lower than nine metres under its streets
        for (i, e) in city.roads.edges.enumerated() where !e.dead && invented {
            let R = city.roads, a = R.nodes[e.a].p, b = R.nodes[e.b].p, d = norm(b - a), L = dist(a, b)
            if L < 24 { continue }
            for n in [e.a, e.b] where R.nodes[n].lights && !(e.oneway && n == e.a) {
                let dir = n == e.b ? d : -d, sb = n == e.b ? city.setback[i].1 : city.setback[i].0,
                    q = R.nodes[n].p - dir * (sb + City.stopBack) + perp(dir) * (e.w * 0.5 + 0.62), h = headingOf(-dir)
                city.sigGrid[City.key(q - dir * 0.17, 40), default: []].append(city.signals.count)
                city.signals.append(Signal(node: n, edge: i, p: q - dir * 0.17, h: h))
                posts[PlanFile.key(Int(floor(q.x / 256)), Int(floor(q.y / 256))), default: []].append((city.mSignal, q, h))
            }
        }
    }

    /// a real town is known from the start: the ground of every square, the land beyond its edge, the bridges
    private(set) var mended: [TownMend.Count] = [], parts: [(String, Double)] = []
    private var surveyTimes: [(String, Double)] = []
    func survey(binsOnly: Bool = false) {
        var clock = CACurrentMediaTime()
        func lap(_ s: String) {
            let n = CACurrentMediaTime()
            surveyTimes.append((s, n - clock))
            clock = n
        }
        defer { lap("lamps") }
        let at = file.places, g = graph
        let raw = Many.map(at.count, part: 1) { [ready] i -> (PlanTile, TownLay)? in
            ready[PlanFile.key(at[i].0, at[i].1)].map { ($0, TownLay($0, lanes: [])) }
        }.compactMap { $0 }
        var first: [Int: TownLay] = [:]
        for q in raw { first[PlanFile.key(q.0.x, q.0.z)] = q.1 }
        lap("squares, first time")
        func known(_ p: V2) -> Bool {
            let x = Int(floor(p.x / 256)), z = Int(floor(p.y / 256))
            guard let k = first[PlanFile.key(x, z)]?.what(p - V2(Float(x), Float(z)) * 256) else { return false }
            return k != .none
        }
        let r = TownRim(
            raw.map(\.1), extended: file.wholeSixth,
            way: { p in
                g.nearest(p, cars: false, reach: 2).map { n in
                    let e = g.edges[n.0]
                    return norm(g.p[Int(e.b)] - g.p[Int(e.a)])
                }
            }, ground: { [unowned self] in self.grid($0) })
        rim = r
        if r.outline == nil { r.sure = known }
        // stairs down leave a hole in the ground
        func pit(_ q: PlanItem) -> PlanArea {
            let d = headingVec(Float(q.turn) * .pi / 180), n = perp(d), a = Float(max(q.long, 200)) * 5, b = Float(max(q.wide, 140)) * 5
            let r: [V2] = [d * -a - n * b, d * a - n * b, d * a + n * b, d * -a + n * b]
            return PlanArea(id: q.id, kind: .house, rings: [r.map { q.p + MM(Int($0.x), Int($0.y)) }])
        }
        let items = raw.sorted { ($0.0.x, $0.0.z) < ($1.0.x, $1.0.z) }.flatMap(\.0.items)
        func high(_ p: V2) -> Float? {
            let x = Int(floor(p.x / 256)), z = Int(floor(p.y / 256))
            return first[PlanFile.key(x, z)]?.at(p - V2(Float(x), Float(z)) * 256, 0)
        }
        func what(_ p: V2) -> Ground? {
            let x = Int(floor(p.x / 256)), z = Int(floor(p.y / 256))
            return first[PlanFile.key(x, z)]?.what(p - V2(Float(x), Float(z)) * 256)
        }
        // Wall classification only needs the first survey. It can run while
        // traffic measures the streets and the walking map is connected.
        let repairs = Later {
            Many.map(raw.count, part: 1) { i -> (PlanTile, TownMend.Count) in
                var t = raw[i].0
                // Most of the short sight lines from yard walls stay in one square.
                let l = raw[i].1, o = V2(Float(l.x), Float(l.z)) * 256
                func local(_ p: V2) -> Ground? {
                    let q = p - o
                    if q.x >= 0 && q.y >= 0 && q.x < 256 && q.y < 256 { return l.what(q) }
                    return what(p)
                }
                let count = TownMend.mend(&t, what: local, high: high)
                if self.file.wholeSixth {
                    do { _ = try FrontSurvey.attach(&t) } catch { fatalError(String(describing: error)) }
                }
                return (t, count)
            }
        }
        let T = TownTraffic(city, file, items, what: what, high: high)
        skip = T.skip
        stops = T.stops
        look = T.look
        for b in T.bays { for k in b.squares { bays[k, default: []].append(b) } }
        freed = (T.nudged, T.blocked + T.unfit)
        stray = T.stray
        for s in T.slots {
            city.slotGrid[City.key(s.p, 40), default: []].append(city.slots.count)
            city.slots.append(s)
        }
        for l in T.lights {
            if l.cars {
                let p = l.p + headingVec(l.h) * 0.17
                city.sigGrid[City.key(p, 40), default: []].append(city.signals.count)
                city.signals.append(Signal(node: l.node, edge: l.edge, p: p, h: l.h, y: l.y - 0.13))
            }
            if let w = l.walkers { city.walks.append(WalkLight(p: v3(l.p, l.y), h: w, node: l.node, edge: l.edge)) }
        }
        sets = TownSet.find(raw.map(\.0), what, high)
        let S = sets
        if !binsOnly { monuments = Later { S.map { TownSet.model($0.kind) } } }
        let entrances = Dictionary(
            grouping: items.filter { $0.kind == .mouth && $0.level == 0 }.map { q in
                (
                    V2(Float(Double(q.p.x) / 1000), Float(Double(q.p.y) / 1000)), headingVec(Float(q.turn) * .pi / 180),
                    Float(max(q.long, 200)) / 200 + 0.25, Float(max(q.wide, 140)) / 200 + 0.25
                )
            }, by: { City.key($0.0, 12) })
        // A doorway only affects this cell and its neighbours. Index it once.
        let pits = entrances.reduce(into: entrances) { table, pair in
            guard let a = pair.value.first else { return }
            for x in -1...1 {
                for z in -1...1 where x != 0 || z != 0 {
                    let k = City.key(a.0 + V2(Float(x), Float(z)) * 12, 12)
                    table[k, default: []] += pair.value
                }
            }
        }
        func shut(_ p: V2) -> Bool {
            for (c, d, a, b) in pits[City.key(p, 12)] ?? [] {
                let q = p - c
                if abs(simd_dot(q, d)) < a && abs(simd_dot(q, perp(d))) < b { return true }
            }
            return false
        }
        walk = TownWalk(file, city.roads, T.lights, what: { p in shut(p) || S.contains { polyContains($0.foot, p) } ? .house : what(p) })
        func below(_ p: V2) -> Ground? {
            let x = Int(floor(p.x / 256)), z = Int(floor(p.y / 256))
            return first[PlanFile.key(x, z)]?.deep(p - V2(Float(x), Float(z)) * 256)
        }
        var rounds = Set<Int>()
        for i in city.blocks.indices {
            let k = City.key(city.blocks[i].center, 0.5)
            if !rounds.insert(k).inserted {
                city.blocks[i].loop = []
            } else if r.outline == nil {
                city.blocks[i].loop = TownWalk.open(city.blocks[i].loop, what)
            }
        }
        lap("what stands about, ways")
        let fixed = repairs.value
        mended = fixed.map(\.1)
        lap("walls of yards")
        let quay = TownBank(raw)
        bank = quay
        let down = UnsafeMutableBufferPointer<Int>.allocate(capacity: raw.count)
        down.initialize(repeating: 0)
        defer {
            levelled = down.reduce(0, +)
            down.deallocate()
        }
        var done = Many.map(raw.count, part: 1) { i -> (PlanTile, TownLay) in
            var t = r.add(to: fixed[i].0, known: known)
            down[i] = quay.flat(&t)
            for q in t.items where q.kind == .mouth { t.areas.append(pit(q)) }
            for q in S {
                let a = q.area
                if PlanFile.touches(a.rings, t.lo, t.hi) { t.areas.append(a) }
            }
            let l = TownLay(t, lanes: self.lanes(t.x, t.z), extended: r.outline != nil)
            l.covers = CoveredWalk.of(t, l)
            return (t, l)
        }
        if file.wholeSixth, let walk { added = TownLamps.fill(&done, walk, what: what) }
        for q in done {
            let k = PlanFile.key(q.0.x, q.0.z)
            ready[k] = q.0
            lays[k] = q.1
        }
        // The lights were set on the first survey. The second one cuts the lanes, and a post may stand a few centimetres higher or lower on it.
        for i in city.signals.indices {
            let s = city.signals[i]
            if let (l, q) = lay(s.p - headingVec(s.h) * 0.17), let y = l.at(q, 0) { city.signals[i].y = y - 0.13 }
        }
        for i in city.walks.indices {
            if let (l, q) = lay(V2(city.walks[i].p.x, city.walks[i].p.z)), let y = l.at(q, 0) { city.walks[i].p.y = y }
        }
        // A house can reach into the next square, and its covered walk with it.
        for (t, l) in done {
            for w in l.covers {
                for (t2, l2) in done where t2.x != t.x || t2.z != t.z {
                    if t2.houses.contains(where: { $0.id == w.house && !$0.home }) {
                        l2.covers.append(w.moved(V2(Float(t.x - t2.x), Float(t.z - t2.z)) * 256))
                    }
                }
            }
        }
        if let border = r.outline {
            border.use(lays)
            // Metro openings and monuments also cut across the original kerb loops.
            let blocks = city.blocks
            let open = Many.map(blocks.count, part: 8) { i in TownWalk.open(blocks[i].loop, self.what) }
            for i in open.indices { city.blocks[i].loop = open[i] }
        }
        addresses = TownFront.addresses(done.map(\.0), lays, graph)
        lap("squares, second time")
        let riverPaths = Later { [self] in
            TownShore(
                file, city.roads, what: below, bed: { [unowned self] in self.bed($0) }, step: { [unowned self] in self.tread($0, $1) })
        }
        if !binsOnly {
            TownSky.fill(
                TownSky.map(done.map(\.0), wide: file.wholeSixth, ground: { [unowned self] in self.grid($0) }), center: (box.0 + box.1) / 2)
        }
        lap("sky over the streets")
        bridges = TownBridge.find(done.map(\.1))
        paved = TownPave.stone(done)
        let s = TownStreet(
            city, done, walk: walk!,
            name: { p in
                g.nearest(p, reach: 1).map {
                    let n = Int(g.edges[$0.0].name)
                    return g.names.indices.contains(n) ? g.names[n] : ""
                } ?? ""
            }, what: { p in shut(p) || S.contains { polyContains($0.foot, p) } ? .house : what(p) })
        street = s
        if ProcessInfo.processInfo.environment["PANAME_HALTS"] != nil {
            for b in s.zigzags { print("halt", b.foot.x, b.foot.y, headingOf(b.out), b.half) }
        }
        for b in s.zigzags { for k in b.squares { bays[k, default: []].append(b) } }
        walk!.taken = s.table
        if !binsOnly, file.wholeSixth || file.name == "Paris 1", let walk {
            self.rounds = Later { [file, lays, addresses] in
                TownRounds(file.wholeSixth, done.map(\.0), lays, g, walk, addresses, { s.table($0, margin: 0.4) })
            }
        }
        shore = riverPaths.value
        // The walkers keep their ground queries. Let them use the finished sheets.
        if file.wholeSixth { first = lays }
        lap("bridges, tables")
        let clearance = TownClearance(self)
        bins = BinPlan.make(.init(self, city, clearance))
        lap("bins")
        if binsOnly { return }
        routes = TownRoutes(city, self, clearance)
        lap("traffic routes")
        // the benches by the river, some with two on them; now and then somebody stands there and talks
        for q in done.sorted(by: { ($0.0.x, $0.0.z) < ($1.0.x, $1.0.z) }) {
            let o = V2(Float(q.0.x), Float(q.0.z)) * 256
            for b in TownBank.things(q.1) where b.kind == .bench {
                let p = V2(b.p.x, b.p.z) + o, f = headingVec(b.yaw), u = perp(f)
                for s in b.size < 0.55 ? [Float(-0.38), 0.40] : [Float(0.1)] {
                    city.spots.append(Spot(p: p + u * s + f * 0.06, h: b.yaw, scene: "sit", prop: -1))
                }
                if b.size > 0.7 {
                    let c = p + f * 2.6 + u * 2.2
                    city.spots.append(Spot(p: c - u * 0.46, h: headingOf(u), scene: "talk", prop: -1))
                    city.spots.append(Spot(p: c + u * 0.46, h: headingOf(-u), scene: "listen", prop: -1))
                }
            }
        }
        for (i, q) in city.props.enumerated() { city.propGrid[City.key(q.p, 40), default: []].append(i) }
        for (i, q) in city.spots.enumerated() { city.spotGrid[City.key(q.p, 40), default: []].append(i) }
        seats = (city.cafes, city.spots.map(\.p))
        for q in done.sorted(by: { ($0.0.x, $0.0.z) < ($1.0.x, $1.0.z) }) {
            let o = V2(Float(q.0.x), Float(q.0.z)) * 256
            for i in q.0.items where i.id < TownRim.id {
                let p = V2(Float(Double(i.p.x) / 1000), Float(Double(i.p.y) / 1000)), y = q.1.at(p - o, i.level) ?? grid(p)
                if i.kind == .lamp {
                    if let l = TownThings.light(i, p, y, top: TownThings.wall(i, p - o, q.1)) {
                        city.lampGrid[City.key(p, 40), default: []].append(city.lamps.count)
                        city.lamps.append(l.0)
                        city.lampLook.append(l.1)
                    }
                }
            }
        }
    }

    // Map palette shared by the two surveys.
    private func ink(_ g: Ground) -> Int? {
        switch g {
        case .open, .none: return nil
        case .water: return 0
        case .house: return 1
        case .yard: return 2
        case .lawn, .sand, .hedge, .flowerBed, .cemetery: return 3
        case .sport: return 5
        default: return 4
        }
    }

    /// The plan repeats whole outlines at tile seams. Paint each once, keeping its holes.
    func map(_ fill: ([[MM]], Int) -> Void) {
        let tiles = file.places.compactMap { ready[PlanFile.key($0.0, $0.1)] }
        var seen = Set<Int>()
        for level in [-1, 0] {
            for tile in tiles {
                for a in tile.areas where a.id < TownRim.id && a.level == level && (level == 0 || a.kind == .water) {
                    if a.kind == .house || !seen.insert(a.id).inserted { continue }
                    if let k = ink(a.kind) { fill(a.rings, k) }
                }
            }
        }
        for tile in tiles {
            for a in tile.areas where a.kind == .house && a.level == 0 && a.id < TownRim.id { fill(a.rings, 1) }
            // Both maps stop at the playable cut, even for a building that continues beyond it.
            for h in tile.houses where h.id < TownRim.id && (h.home || file.wholeSixth && Montparnasse.fragment(h.id)) {
                fill(h.rings, 1)
            }
        }
    }

    /// Keep the first district's map, including the overlap along the edges of triangles.
    func chart(_ f: (Int, [V2]) -> Void) {
        for (_, l) in lays {
            let o = V2(Float(l.x), Float(l.z)) * 256
            for t in 0..<l.low.count where l.low.kind[t] == .water { f(0, (0..<3).map { l.low.p(t, $0) + o }) }
        }
        for (_, l) in lays {
            let o = V2(Float(l.x), Float(l.z)) * 256, T = l.top
            for t in 0..<T.count {
                let c = (T.p(t, 0) + T.p(t, 1) + T.p(t, 2)) / 3 + o
                if !known(c) { continue }
                guard T.kind[t] != .water, let k = ink(T.kind[t]) else { continue }
                f(
                    k,
                    (0..<3).map {
                        let p = T.p(t, $0) + o
                        return p + norm(p - c) * 0.25
                    })
            }
        }
    }
    /// is a place on surveyed ground, inside the fence?
    func known(_ p: V2) -> Bool {
        guard let (l, q) = lay(p), let t = l.top.find(q), l.top.kind[t] != .none else { return false }
        let a = Int(l.top.area[t])
        return a >= 0 && a < l.real.count && l.real[a]
    }
    var districts: [(String, V2)] { file.wholeSixth ? Town.quarters : Town.firstArea }
    static let quarters =
        firstArea + [
            ("Luxembourg", V2(1345, 1100)), ("Vavin", V2(795, 1434)), ("Montparnasse", V2(406, 1354)),
            ("Notre-Dame-des-Champs", V2(792, 1250)), ("Rennes", V2(657, 952)), ("Saint-Placide", V2(524, 906)),
            ("Sèvres-Babylone", V2(595, 490)), ("Cherche-Midi", V2(245, 1010)), ("Observatoire", V2(1344, 1648)),
            ("Sénat", V2(1360, 861))
        ]
    private static let firstArea: [(String, V2)] = [
        ("Saint-Germain-des-Prés", V2(1130, 250)), ("Saint-Sulpice", V2(1090, 590)), ("Odéon", V2(1500, 470)), ("Théâtre", V2(1465, 730)),
        ("Sorbonne", V2(1830, 700)), ("Saint-Michel", V2(1860, 340)), ("Pont Neuf", V2(1690, -110)), ("Île de la Cité", V2(1830, 40)),
        ("Monnaie", V2(1470, 0)), ("Beaux-Arts", V2(1190, -40)), ("Quai Voltaire", V2(930, -230)), ("Rue du Bac", V2(810, 40)),
        ("Rue de Rennes", V2(830, 640))
    ]

    // MARK: questions of the game
    @inline(__always) func lay(_ p: V2) -> (TownLay, V2)? {
        let x = Int(floor(p.x / 256)), z = Int(floor(p.y / 256))
        return lays[PlanFile.key(x, z)].map { ($0, p - V2(Float(x), Float(z)) * 256) }
    }
    /// the ground without kerbs: what wheels feel. Measured where the plan was measured
    func height(_ p: V2) -> Float {
        if let (l, q) = lay(p), let h = l.stand(q) { return h.0 - h.1 }
        return grid(p)
    }
    /// where feet stand: the pavement, or the river bank for one who is down there
    func stand(_ p: V2, _ y: Float) -> Float {
        if let (l, q) = lay(p), let h = l.stand(q, y) { return h.0 }
        return height(p) + lift(p)
    }
    /// the 16 m grid of the plan, also beyond it
    func grid(_ p: V2) -> Float {
        let u = min(max(p.x / 16 - Float(hx), 0), Float(hn - 1) - 1e-3), v = min(max(p.y / 16 - Float(hz), 0), Float(hm - 1) - 1e-3),
            i = Int(u), j = Int(v), a = u - Float(i), b = v - Float(j), k = j * hn + i
        return mix(mix(heights[k], heights[k + 1], a), mix(heights[k + hn], heights[k + hn + 1], a), b)
    }
    @inline(__always) private func tile(_ p: V2) -> TilePiece? { tiles[PlanFile.key(Int(floor(p.x / 256)), Int(floor(p.y / 256)))] }
    func what(_ p: V2) -> Ground? {
        if let (l, q) = lay(p) { return l.what(q) }
        guard let t = tile(p) else { return nil }
        return t.ground.what(V2(p.x - t.origin.x, p.y - t.origin.z))
    }
    /// how much higher one stands than the roadway: a kerb's height on pavements and yards
    func under(_ p: V2, _ y: Float?, _ grip: Float) -> Under {
        let x = Int(floor(p.x / 256)), z = Int(floor(p.y / 256)), k = PlanFile.key(x, z), a = p - V2(Float(x), Float(z)) * 256
        guard let l = lays[k] ?? tiles[k]?.ground.lay, let i = l.top.find(a) else { return Under(h: grid(p), grip: grip) }
        let below = l.top.kind[i] == .open || (l.top.under[i] && l.top.level(l.top.y, i, a) > (y ?? .infinity) + 1.6)
        let low = below ? l.low.find(a) : nil, m = low == nil ? l.top : l.low, j = low ?? i, h = l.surface(m, j, a)
        var q = Under(h: h, grip: grip)
        switch m.kind[j] {
        case .setts:
            q.grip *= City.settGrip
            q.rough = 1
        case .hedge, .flowerBed, .cemetery, .lawn, .sand:
            if rim?.outline != nil {
                q.grip *= 0.72
                q.rough = 0.6
            }
        default: break
        }
        tiles[k]?.ground.wheel(a, h, &q)
        if min(a.x, a.y, 256 - max(a.x, a.y)) < 0.6 {
            for dz in (a.y < 0.6 ? -1 : 0)...(a.y > 255.4 ? 1 : 0) {
                for dx in (a.x < 0.6 ? -1 : 0)...(a.x > 255.4 ? 1 : 0) where dx != 0 || dz != 0 {
                    tiles[PlanFile.key(x + dx, z + dz)]?.ground.wheel(a - V2(Float(dx), Float(dz)) * 256, h, &q)
                }
            }
        }
        return q
    }
    func lift(_ p: V2) -> Float {
        if let (l, q) = lay(p) { return l.stand(q)?.1 ?? 0 }
        guard let k = what(p) else { return city.roads.onRoad(p) ? 0 : 0.16 }
        return TownLay.raised.contains(k) ? 0.16 : 0
    }
    /// moved off the walls of houses alone, not off posts and fences: for the camera
    func shy(_ p0: V2, _ r: Float) -> V2 {
        guard let t = tile(p0) else { return p0 }
        var q = V2(p0.x - t.origin.x, p0.y - t.origin.z)
        t.ground.shy(&q, r)
        return q + V2(t.origin.x, t.origin.z)
    }
    /// every covered walk of the town with the corner of its square
    var passages: [(V2, CoveredWalk)] {
        lays.values.sorted { ($0.x, $0.z) < ($1.x, $1.z) }.flatMap { l in
            l.covers.filter { !$0.copy }.map { (V2(Float(l.x), Float(l.z)) * 256, $0) }
        }
    }
    func inside(_ p: V2) -> Bool {
        guard what(p) == .house else { return false }
        return lay(p).map { $0.0.covered($0.1) == nil } ?? true
    }
    // Only show and letGo change the shapes. Cars may keep their nearby list until the next change.
    private(set) var revision = 0
    func near(_ p: V2, _ r: Float, _ f: (Solids, Int) -> Void) {
        let a = (p - (r + 8)) / 256, b = (p + (r + 8)) / 256
        for z in Int(floor(a.y))...Int(floor(b.y)) {
            for x in Int(floor(a.x))...Int(floor(b.x)) {
                guard let t = tiles[PlanFile.key(x, z)] else { continue }
                if let s = t.solids { s.near(p, r) { i, _ in f(s, i) } }
                for case let s? in t.upper { s.near(p, r) { i, _ in f(s, i) } }
            }
        }
    }
    func push(_ p0: V2, _ r: Float, y: Float? = nil) -> (V2, V2)? {
        var p = p0, n = V2(0, 0), hit = false
        if let q = rim?.outline?.back(p, r) ?? edge.back(p, r) {
            n = norm(q - p)
            p = q
            hit = true
        }
        let x0 = Int(floor((p.x - r) / 256)), x1 = Int(floor((p.x + r) / 256)), z0 = Int(floor((p.y - r) / 256)),
            z1 = Int(floor((p.y + r) / 256))
        for z in z0...z1 {
            for x in x0...x1 {
                if let t = tiles[PlanFile.key(x, z)] {
                    let o = V2(t.origin.x, t.origin.z)
                    var q = p - o
                    if t.ground.push(&q, r, &n, y: y) {
                        p = q + o
                        hit = true
                    }
                }
            }
        }
        let h = y ?? stand(p, .infinity)
        near(p, r) { s, i in
            let a = s.span[i]
            if a.x < h + 1.6 && a.y > h + 0.25 && s.push(i, &p, r, &n) { hit = true }
        }
        // nobody on free ground is thrown further than he is wide
        if hit {
            let d = p - p0, l = len(d)
            if l > r + 0.05, let k = what(p0), k != .house { p = p0 + d * ((r + 0.05) / l) }
        }
        return hit ? (p, norm(n)) : nil
    }
    /// is the square of this place loaded, with its walls and posts?
    func here(_ p: V2) -> Bool { tiles[PlanFile.key(Int(floor(p.x / 256)), Int(floor(p.y / 256)))] != nil }
    /// for tests: the walls near a place
    /// parking places moved a step, and left empty, because of a tree, lamp or post
    private(set) var freed = (0, 0), stray = 0
    func walls(_ p: V2, _ r: Float) -> String {
        guard let t = tiles[PlanFile.key(Int(floor(p.x / 256)), Int(floor(p.y / 256)))] else { return "no square" }
        let o = V2(t.origin.x, t.origin.z)
        return t.ground.walls.filter { dist(closestOnSeg($0.a + o, $0.b + o, p).0, p) < r }.map {
            String(
                format: "%.2f,%.2f-%.2f,%.2f top %.2f lo %.1f%@", $0.a.x + o.x, $0.a.y + o.y, $0.b.x + o.x, $0.b.y + o.y, $0.top, $0.lo,
                $0.low ? " low" : "")
        }.joined(separator: " | ")
            + t.ground.posts.filter { dist($0.p + o, p) < $0.r + r }.map {
                String(format: " post %.2f,%.2f r %.2f%@", $0.p.x + o.x, $0.p.y + o.y, $0.r, $0.low ? " low" : "")
            }.joined()
    }
    func ray(_ a: V2, _ b: V2, _ y0: Float, _ y1: Float) -> Float {
        var best: Float = 1
        let d = b - a, n = max(1, Int(len(d) / 12)), r = len(d) / (2 * Float(n))
        for j in 0..<n {
            if Float(j) >= best * Float(n) { break }
            near(a + d * ((Float(j) + 0.5) / Float(n)), r + 0.01) { s, i in s.ray(i, a, d, y0, y1 - y0, &best) }
        }
        return best
    }
    /// short ways at once, long ones as soon as they are found on another thread; until then the last answer
    func foot(_ a: V2, _ b: V2) -> [V2]? { finder.way(a, b, cars: false) }
    func way(_ a: V2, _ b: V2) -> [V2] {
        if dist(a, b) < 700 { return finder.way(a, b) ?? [a, b] }
        let who = Int(b.x / 40) &* 100_000 &+ Int(b.y / 40)
        return guide.way(who, a, b) ?? [a, b]
    }

    /// the streets that cross a square, for its road surface. Reads only what no longer changes after the start
    private func lanes(_ x: Int, _ z: Int) -> [Lane] {
        let o = V2(Float(x), Float(z)) * 256, R = city.roads
        return graph.near(o + V2(128, 128), 150).sorted().compactMap { i in
            let e = R.edges[i]
            if e.dead { return nil }
            let a = R.nodes[e.a].p, b = R.nodes[e.b].p, L = dist(a, b)
            if L < 1 { return nil }
            let s = city.setback[i], z = invented && e.cls >= 1 && L > 40 && e.w >= 5
            return Lane(
                a: a - o, d: (b - a) / L, w: e.w, s0: s.0, s1: L - s.1, cls: e.cls, one: e.oneway,
                cross: (z && s.0 > 3 && R.nodes[e.a].edges.count >= 3, z && s.1 > 3 && R.nodes[e.b].edges.count >= 3),
                stop: (invented && R.nodes[e.a].lights && L > 24 && !e.oneway, invented && R.nodes[e.b].lights && L > 24), id: i,
                free: e.half, mid: e.shift, inner: !invented && L < 26 && R.nodes[e.a].edges.count >= 3 && R.nodes[e.b].edges.count >= 3)
        }
    }

    /// a square as it is to be built, and how far it was moved: from the plan, or beyond the wall the same town once more on the ground there
    func land(_ x: Int, _ z: Int) -> (PlanTile, V2)? {
        if let r = rim {
            if let t = ready[PlanFile.key(x, z)] { return (t, V2(0, 0)) }
            var t = PlanTile(x: x, z: z)
            for j in 0..<17 {
                for i in 0..<17 {
                    let p = V2(Float(x * 16 + i), Float(z * 16 + j)) * 16
                    t.heights.append(Int((grid(p) * 100).rounded()))
                }
            }
            t.areas = [PlanArea(id: TownRim.id - 1, kind: .none, rings: [[t.lo, MM(t.hi.x, t.lo.y), t.hi, MM(t.lo.x, t.hi.y)]])]
            return (r.add(to: t, known: nil), V2(0, 0))
        }
        if edge.has(x, z) { return file.tile(x, z).map { ($0, V2(0, 0)) } }
        let q = edge.source(x, z)
        guard let t = file.tile(q.0, q.1) else { return nil }
        return (
            TownEdge.moved(t, x, z) { i, j in Int((heights[min(max(j - hz, 0), hm - 1) * hn + min(max(i - hx, 0), hn - 1)] * 100).rounded())
            }, V2(Float(x - q.0), Float(z - q.1)) * 256
        )
    }

    /// what a square of a real town must know beyond itself
    private func hints(_ x: Int, _ z: Int) -> TownHints? {
        if rim == nil { return nil }
        return TownHints(
            way: { [graph] q in
                graph.nearest(q, reach: 1).map {
                    let e = graph.edges[$0.0]
                    return norm(graph.p[Int(e.b)] - graph.p[Int(e.a)])
                }
            }, skip: skip, stops: stops, look: look, bays: bays[PlanFile.key(x, z)] ?? [], paved: paved, bank: bank,
            extended: rim?.outline != nil)
    }

    // MARK: loading
    private func make(_ k: Loader.Key) {
        let t0 = CACurrentMediaTime()
        func hand(_ p: AnyObject, _ bytes: Int) {
            let ms = (CACurrentMediaTime() - t0) * 1000
            lock.lock()
            inbox.append((k, p, ms, bytes))
            lock.unlock()
        }
        switch k.layer {
        case 0:
            let g = graph, extra = posts[PlanFile.key(k.x, k.z)] ?? []
            pool.async { [kit] in
                autoreleasepool {
                    guard let (t, off) = self.land(k.x, k.z) else { return hand(self, 0) }
                    let from = (k.x - Int(off.x / 256), k.z - Int(off.y / 256))
                    let p = TilePiece(
                        t, kit!, posts: extra, lanes: self.lanes(from.0, from.1), lay: self.lays[PlanFile.key(k.x, k.z)],
                        bridges: self.bridges, wall: self.edge.sides(k.x, k.z), hints: self.hints(k.x, k.z)
                    ) { q in
                        guard let n = g.nearest(q - off, reach: 2) else { return (0, 2) }
                        let e = g.edges[n.0]
                        return (Int(e.cls), max(n.2 - e.wide / 2, 0))
                    }
                    if let walk = self.walk, let street = self.street {
                        p.paths = TownPaths(p, t, walk, street, self.garden, self.seats)
                        p.bytes += p.paths!.bytes
                    }
                    p.solids = Solids.rise(p.world, ground: p.ground)()
                    hand(p, p.bytes)
                }
            }
        case 1:
            let tx = Int((Double(k.x) / 2).rounded(.down)), tz = Int((Double(k.z) / 2).rounded(.down)),
                q = (k.x - tx * 2) + (k.z - tz * 2) * 2
            guard let t = tiles[PlanFile.key(tx, tz)] else { return hand(self, 0) }
            let list = t.fronts[q].map { ($0, t.plans[$0]) }
            pool.async { [kit] in
                autoreleasepool {
                    let p = FrontPiece((tx, tz), q, list, kit!.kit)
                    p.solids = Solids.rise(t.world, ground: t.ground, front: p)()
                    hand(p, p.bytes)
                }
            }
        case YardPiece.layer:
            let tx = Int((Double(k.x) / 2).rounded(.down)), tz = Int((Double(k.z) / 2).rounded(.down))
            guard let t = tiles[PlanFile.key(tx, tz)] else { return hand(self, 0) }
            let sides = t.sides[(k.x - tx * 2) + (k.z - tz * 2) * 2]
            pool.async {
                autoreleasepool {
                    let p = YardPiece((tx, tz), sides)
                    hand(p, p.bytes)
                }
            }
        case PaintPiece.layer:
            guard let t = tiles[PlanFile.key(k.x, k.z)] else { return hand(self, 0) }
            pool.async { [kit] in
                autoreleasepool {
                    guard let (plan, off) = self.land(k.x, k.z) else { return hand(self, 0) }
                    let p = PaintPiece(
                        plan, t, kit!, lanes: self.lanes(k.x - Int(off.x / 256), k.z - Int(off.y / 256)), bridges: self.bridges,
                        hints: self.hints(k.x, k.z))
                    hand(p, p.bytes)
                }
            }
        case LightPiece.layer:
            guard let t = tiles[PlanFile.key(k.x, k.z)], !t.solid.isEmpty else { return hand(self, 0) }
            pool.async {
                autoreleasepool {
                    Tracer.shared.build(t.solid) { built in
                        let p = LightPiece(built ?? [])
                        // the chip has read the corners only now: until then the square must not give them back
                        withExtendedLifetime(t) { hand(p, p.bytes) }
                    }
                }
            }
        default:
            pool.async {
                autoreleasepool {
                    guard let (t, _) = self.land(k.x, k.z) else { return hand(self, 0) }
                    let p = FarPiece(t, extended: self.file.wholeSixth)
                    hand(p, p.bytes)
                }
            }
        }
    }
    private func show(_ k: Loader.Key, _ p: AnyObject) {
        swapped += 1
        if k.layer < 2 { revision += 1 }
        if let t = p as? TilePiece {
            tiles[PlanFile.key(k.x, k.z)] = t
            changed = true
            sag.3 += 1
            if t.sag > sag.0 { sag = (t.sag, t.x, t.z, sag.3) }
        } else if let f = p as? FrontPiece, let t = tiles[PlanFile.key(f.tile.0, f.tile.1)] {
            fronts[k] = f
            t.upper[f.quarter] = f.solids
            let w = t.world, base = UnsafePointer(f.insts.baseAddress!)
            for (n, r) in f.runs where !r.isEmpty {
                w.blds[n].runs = r
                w.blds[n].own = base
            }
            w.details += f.detail
            let o = V2(t.origin.x, t.origin.z)
            for g in f.glow {
                var g = g
                g.p += t.origin
                city.shopGrid[City.key(V2(g.p.x, g.p.z), 40), default: []].append(g)
            }
            _ = o
        } else if let y = p as? YardPiece, let t = tiles[PlanFile.key(y.tile.0, y.tile.1)] {
            yards[k] = y
            t.world.details += y.detail
        } else if let p = p as? PaintPiece, let t = tiles[PlanFile.key(k.x, k.z)] {
            paints[k] = p
            t.world.details.insert(contentsOf: p.detail, at: 0)
        } else if let l = p as? LightPiece, let t = tiles[PlanFile.key(k.x, k.z)] {
            lights[k] = l
            // a square that was made again in the meantime has the same shapes in the same order
            for (g, s) in zip(t.solid, l.built) { g.blas = s }
        } else if let f = p as? FarPiece {
            fars[PlanFile.key(k.x, k.z)] = f
            changed = true
        }
    }
    private func letGo(_ k: Loader.Key) {
        if k.layer < 2 { revision += 1 }
        if k.layer == 0 {
            if let t = tiles.removeValue(forKey: PlanFile.key(k.x, k.z)) {
                for q in 0..<4 {
                    let f = Loader.Key(layer: 1, x: k.x * 2 + q % 2, z: k.z * 2 + q / 2)
                    if let p = fronts.removeValue(forKey: f) {
                        dark(p, t)
                        grave.append((Int(renderer?.frame ?? 0), p))
                        loader.lost(f)
                    }
                    let y = Loader.Key(layer: YardPiece.layer, x: f.x, z: f.z)
                    if let p = yards.removeValue(forKey: y) {
                        grave.append((Int(renderer?.frame ?? 0), p))
                        loader.lost(y)
                    }
                }
                for layer in [PaintPiece.layer, LightPiece.layer] {
                    let q = Loader.Key(layer: layer, x: k.x, z: k.z)
                    if let p: AnyObject = paints.removeValue(forKey: q) ?? lights.removeValue(forKey: q) {
                        grave.append((Int(renderer?.frame ?? 0), p))
                    }
                    loader.lost(q)
                }
                grave.append((Int(renderer?.frame ?? 0), t))
                changed = true
            }
        } else if k.layer == 1 {
            if let p = fronts.removeValue(forKey: k) {
                if let t = tiles[PlanFile.key(p.tile.0, p.tile.1)] {
                    t.upper[p.quarter] = nil
                    let w = t.world
                    for (n, _) in p.runs {
                        w.blds[n].runs = []
                        w.blds[n].own = nil
                    }
                    let removed = Set(p.detail.map(ObjectIdentifier.init))
                    w.details.removeAll { removed.contains(ObjectIdentifier($0)) }
                    dark(p, t)
                }
                grave.append((Int(renderer?.frame ?? 0), p))
            }
        } else if k.layer == YardPiece.layer {
            if let p = yards.removeValue(forKey: k) {
                if let t = tiles[PlanFile.key(p.tile.0, p.tile.1)] {
                    let removed = Set(p.detail.map(ObjectIdentifier.init))
                    t.world.details.removeAll { removed.contains(ObjectIdentifier($0)) }
                }
                grave.append((Int(renderer?.frame ?? 0), p))
            }
        } else if k.layer == PaintPiece.layer {
            if let p = paints.removeValue(forKey: k) {
                let removed = Set(p.detail.map(ObjectIdentifier.init))
                tiles[PlanFile.key(k.x, k.z)]?.world.details.removeAll { removed.contains(ObjectIdentifier($0)) }
                grave.append((Int(renderer?.frame ?? 0), p))
            }
        } else if k.layer == LightPiece.layer {
            if let p = lights.removeValue(forKey: k) {
                for g in tiles[PlanFile.key(k.x, k.z)]?.solid ?? [] { g.blas = nil }
                grave.append((Int(renderer?.frame ?? 0), p))
            }
        } else if let f = fars.removeValue(forKey: PlanFile.key(k.x, k.z)) {
            grave.append((Int(renderer?.frame ?? 0), f))
            changed = true
        }
    }
    /// takes the shop windows of a piece out of the lights again
    private func dark(_ p: FrontPiece, _ t: TilePiece) {
        let c = V2(t.origin.x + Float(p.quarter % 2) * 128, t.origin.z + Float(p.quarter / 2) * 128)
        var seen = Set<Int>()
        for g in p.glow { seen.insert(City.key(V2(g.p.x + t.origin.x, g.p.z + t.origin.z), 40)) }
        let mine = Set(p.glow.map { V3($0.p.x + t.origin.x, $0.p.y, $0.p.z + t.origin.z) })
        _ = c
        for k in seen {
            city.shopGrid[k]?.removeAll { mine.contains($0.p) }
            if city.shopGrid[k]?.isEmpty == true { city.shopGrid[k] = nil }
        }
    }
    private var lastDrawn = -1, drawnAt = 0.0
    /// the chip has finished every picture, and no other one begins before `arrive` is done
    private var idle = false
    private func bury() {
        let old = grave
        grave = []
        // Large meshes may own thousands of allocations.
        pool.async { withExtendedLifetime(old) {} }
    }
    /// once a picture. Shows at most a few finished pieces and asks for new ones; never waits for anything
    func step(_ p: V2, _ v: V2, all: Bool = false) {
        let t0 = CACurrentMediaTime()
        picture += 1
        let drawn = Int(renderer?.frame ?? 0)
        if drawn != lastDrawn {
            lastDrawn = drawn
            drawnAt = t0
        }
        // no picture for five seconds, as when the window is hidden: the chip has long finished, and waiting would only fill the memory
        let still = t0 - drawnAt > 5 || idle
        // counted in pictures really drawn: the chip may still be reading what was dropped; after a jump a few at a time
        while let g = grave.first, drawn - g.0 > 4 || still {
            grave.removeFirst()
            if file.wholeSixth && !all {
                // Large meshes may own thousands of allocations.
                pool.async { withExtendedLifetime(g.1) {} }
            }
            if !all && CACurrentMediaTime() - t0 > 0.0003 { break }
        }
        repeat {
            lock.lock()
            let q = inbox.isEmpty ? nil : inbox.removeFirst()
            lock.unlock()
            guard let q = q else { break }
            let ok = loader.finished(q.key, ms: q.ms, bytes: q.bytes)
            if ok {
                show(q.key, q.piece)
                loader.shown(q.key)
                if q.key.layer == 0 { squareMS.append(q.ms) } else if q.key.layer == 1 { frontMS.append(q.ms) }
            } else if file.wholeSixth {
                pool.async { withExtendedLifetime(q.piece) {} }
            }
        } while all || CACurrentMediaTime() - t0 < 0.0005
        let t1 = CACurrentMediaTime()
        slowestSwap = max(slowestSwap, (t1 - t0) * 1000)
        if all || picture % 3 == 0 {
            let (start, drop) = loader.step(Double(p.x), Double(p.y), Double(v.x), Double(v.y), now: t0, blind: all)
            for k in drop { letGo(k) }
            for k in start { make(k) }
            if !all {
                lateSquares += loader.lateNow.contains { $0.layer == 0 } ? 1 : 0
                lateFronts += loader.lateNow.contains { $0.layer == 1 } ? 1 : 0
            }
        }
        if changed {
            changed = false
            if let r = renderer {
                r.pieces =
                    tiles.keys.sorted().map { tiles[$0]!.world }
                    + fars.keys.sorted().compactMap { tiles[$0] == nil ? fars[$0]!.world : nil } + [plain]
            }
        }
        let ms = (CACurrentMediaTime() - t0) * 1000
        if !all {
            slowestStep = max(slowestStep, ms)
            stepMS.append(ms)
        }
    }
    /// north-west and south-east corner of the whole plan, metres
    var box: (V2, V2) { (V2(Float(hx), Float(hz)) * 16, V2(Float(hx + hn - 1), Float(hz + hm - 1)) * 16) }
    /// asks for the first squares while the rest of the game is still being made
    func early(_ p: V2) {
        loader.workers = 8
        step(p, V2(0, 0), all: true)
    }
    /// The district tests sweep every street without moving the camera.
    func loadSurvey() {
        let mid = (box.0 + box.1) / 2
        guard rim?.outline != nil else {
            arrive(mid, whole: true)
            return
        }
        let layers = loader.layers, limit = loader.limit, beyond = loader.beyond
        defer {
            loader.layers = layers
            loader.limit = limit
            loader.beyond = beyond
        }
        loader.beyond = nil
        loader.limit = max(limit, 2_500_000_000)
        let radius = Double(dist(mid, box.1)) + 1
        loader.layers[0].reach = radius
        loader.layers[0].due = radius
        loader.layers[0].keep = radius
        arrive(mid, whole: true)
    }

    /// waits until everything near a place is there: at the start and after a jump
    @discardableResult func arrive(_ p: V2, whole: Bool = false, share: Double = 1) -> Double {
        let t0 = CACurrentMediaTime()
        loader.workers = 8
        defer {
            loader.workers = 3
            idle = false
        }
        while CACurrentMediaTime() - t0 < 60 {
            step(p, V2(0, 0), all: true)
            // Nothing is drawn until the new place is there. What was let go need not wait for more pictures, only for the last ones
            if !idle && !grave.isEmpty && renderer?.drain() != false {
                idle = true
                bury()
            }
            if loader.ready(Double(p.x), Double(p.y), share: share) && (!whole || loader.making == 0) { break }
            usleep(1500)
        }
        return CACurrentMediaTime() - t0
    }
    func forget() {
        lateSquares = 0
        lateFronts = 0
        slowestStep = 0
        slowestSwap = 0
        stepMS = []
        swapped = 0
        squareMS = []
        frontMS = []
    }
    /// how much of the full distance the town is shown to: less when memory runs short
    var view: Double { loader.squeeze }
    /// bytes of the ray tracing structures of all squares that are there
    var tracing: Double { Double(lights.values.reduce(0) { $0 + $1.bytes }) }
    var summary: String {
        let g = tiles.values.reduce(0) { $0 + $1.bytes }
        return String(
            format: "%d squares (%.0f MB), %d fronts, %d yards, %d far squares; pages %.0f MB held, %.0f MB used, tracing %.0f MB",
            tiles.count, Double(g) / 1e6, fronts.count, yards.count, fars.count, Double(Pages.shared.held) / 1e6,
            Double(Pages.shared.used) / 1e6, tracing / 1e6)
    }
}

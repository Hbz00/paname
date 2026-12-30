import Foundation
import simd

extension TownFront {
    struct Address: Equatable {
        var street: Int, along: Float, right: Bool, number: Int
    }
    struct Entrance: Hashable {
        var tile: Int, house: Int, run: Int, index: Int
    }
    typealias Book = [Entrance: Address]

    static func ground(_ p: V2, _ lay: TownLay?, _ tile: PlanTile) -> Float {
        if let lay, lay.what(p) != .house, let y = lay.stand(p) { return y.0 }
        let lo = tile.lo
        let q = MM(lo.x + Int((p.x * 1000).rounded()), lo.y + Int((p.y * 1000).rounded()))
        return Float(PlanTile.height(tile.heights, lo, q) / 100) + 0.16
    }

    // Use the same entrances after FrontPlan has trimmed shops and discarded openings that don't fit.
    static func layouts(
        _ h: PlanHouse, _ L: (MM) -> V2, _ origin: V2, _ foot: (V2) -> Float, _ near: (V2) -> (Int, Float),
        _ visit: (Int, FrontPlan, HouseLevels, Float, Bool) -> Void
    ) {
        let runs = FrontRun.of(h.rings.map { $0.map(L) }, h.sides.map { $0.map(\.kind) })
        guard let main = runs.indices.max(by: { runs[$0].W < runs[$1].W }) else { return }
        let feet = runs.flatMap { r in (0...4).map { foot(r.at(r.W * Float($0) / 4, 0.35)) } }
        let v = HouseLevels(h, low: feet.min()!, mid: foot(runs[main].at(runs[main].W / 2, 0.35)), high: feet.max()!)
        // A side nobody could photograph takes the stone, storeys and colours of the longest measured one.
        let kin = h.fronts.max { runs[$0.key].W < runs[$1.key].W }.flatMap { FrontSurvey.book[$0.value].kin }
        for (n, r) in runs.enumerated() {
            let (cls, wk) = near(r.at(r.W / 2) + origin)
            var e = RNG(UInt64(h.id) &* 64 &+ UInt64(n) &* 13 &+ 3)
            var plan = FrontPlan(r, v, spots: h.more?.spots ?? [], known: h.more != nil, cls: cls, look: &e, foot: foot)
            var levels = v
            if let index = h.fronts[n] {
                FrontSurvey.book[index].apply(&plan, &levels, foot)
            } else {
                kin?.apply(&plan, &levels, foot)
            }
            func open(_ k: Int) -> Bool {
                h.fronts[(k + runs.count) % runs.count].map { FrontSurvey.book[$0].rows[0]?.window == .arcade } ?? false
            }
            if open(n) {
                func beyond(_ p: V2, _ d: V2) -> FrontPlan.Onward {
                    let on = FrontSurvey.arcades.contains {
                        let q = $0 - p - origin
                        return (1..<45).contains(simd_dot(q, d)) && abs(cross2(q, d)) < 1.2
                    }
                    return on ? .straight : .ends
                }
                plan.onward.0 = r.from != nil && open(n - 1) ? .corner : beyond(r.p[0], -r.dir(0))
                plan.onward.1 = r.to != nil && open(n + 1) ? .corner : beyond(r.p.last!, r.dir(r.p.count - 2))
            }
            visit(n, plan, levels, wk, n == main)
        }
    }

    // A graph edge can serve a door even where cars are forbidden. Look out from the threshold,
    // not through the house to the street behind it. Cross tile boundaries in world coordinates.
    static func serving(_ run: FrontRun, _ x: Float, _ origin: V2, _ lays: [Int: TownLay], _ g: TownGraph) -> Int? {
        let p = run.at(x) + origin, out = -perp(run.dir(run.piece(x))), probe = p + out * 2
        func ground(_ q: V2) -> Ground? {
            let x = Int(floor(q.x / 256)), z = Int(floor(q.y / 256))
            return lays[PlanFile.key(x, z)]?.what(q - V2(Float(x), Float(z)) * 256)
        }
        var best: Int?, score = Float.infinity
        // As in TownMend, allow a setback of 15 m from the roadside. A square or quay
        // may span much more than that. Only extend the search across open public ground.
        func consider(_ id: Int) {
            let e = g.edges[id], a = g.p[Int(e.a)], b = g.p[Int(e.b)]
            if g.level[Int(e.a)] < 0 && g.level[Int(e.b)] < 0 && ground(probe) != .quay && ground(probe) != .open { return }
            let q = TownGraph.onto(a, b, probe), delta = q - p, d = len(delta)
            if d > 90 || simd_dot(delta, out) < -0.1 { return }
            let cost = dist(q, probe) + (e.name > 0 ? 0 : 3)
            if cost >= score { return }
            let setback = d - e.wide / 2
            var plaza: Float = 0
            if !lays.isEmpty {
                var x: Float = 0.5
                while x < d {
                    guard let k = ground(p + delta * (x / d)), k != .house, k != .water, k != .none else { return }
                    if k == .square || k == .quay { plaza += 1 }
                    x += 1
                }
            }
            if setback - plaza <= 15 {
                best = id
                score = cost
            }
        }
        // A visible named nearest edge cannot be improved by a wider search.
        if let nearest = g.nearest(probe, reach: 2), g.edges[nearest.0].name > 0 {
            consider(nearest.0)
            if let best { return best }
        }
        for id in g.near(probe, 90) { consider(id) }
        return best
    }

    static func addresses(_ tiles: [PlanTile], _ lays: [Int: TownLay], _ g: TownGraph) -> Book {
        // One axis per street, even if the graph changes direction at a junction. East is +x, south is +z.
        func street(_ i: Int) -> Int { g.edges[i].name > 0 ? Int(g.edges[i].name) : -i - 1 }
        var bounds: [Int: (V2, V2, V2, V2)] = [:]
        for (i, e) in g.edges.enumerated() {
            let a = g.p[Int(e.a)], b = g.p[Int(e.b)], k = street(i)
            var q = bounds[k] ?? (a, a, a, a)
            for p in [a, b] {
                if p.x < q.0.x { q.0 = p }
                if p.x > q.1.x { q.1 = p }
                if p.y < q.2.y { q.2 = p }
                if p.y > q.3.y { q.3 = p }
            }
            bounds[k] = q
        }
        // Along the quays towards the west, across them towards the south bank's interior.
        let axes = bounds.mapValues { q -> V2 in
            let d = norm(q.1.x - q.0.x > q.3.y - q.2.y ? q.1 - q.0 : q.3 - q.2)
            let flow = V2(-0.86, -0.51), inland = V2(-0.51, 0.86)
            let u = simd_dot(d, flow), v = simd_dot(d, inland)
            return (abs(u) > abs(v) ? u : v) < 0 ? -d : d
        }
        let real = !lays.isEmpty && !HouseNumbers.all.isEmpty
        let groups = Many.map(tiles.count, part: 1) { n -> [(Entrance, Address, V2)] in
            let t = tiles[n], key = PlanFile.key(t.x, t.z), lo = t.lo, origin = V2(Float(t.x), Float(t.z)) * 256
            let lay = lays[key]
            func L(_ p: MM) -> V2 { V2(Float(p.x - lo.x) / 1000, Float(p.y - lo.y) / 1000) }
            func foot(_ p: V2) -> Float { ground(p, lay, t) }
            var out: [(Entrance, Address, V2)] = []
            // TownRim puts scenery behind the survey fence, including in some surveyed tiles.
            for h0 in t.houses where h0.home && h0.id < TownRim.id {
                if let m = h0.more, !m.spots.contains(where: { $0.kind != .shop }) { continue }
                let great = Monument.of(h0)
                if great?.own == true { continue }
                // Reserve the original door slots before numbering the street. A replaced
                // ground floor is anonymous and must not renumber the rest of the block.
                var h = great?.plain(h0) ?? h0
                if !real { h.fronts = h.fronts.filter { !FrontSurvey.book[$0.value].replacesEntries } }
                layouts(
                    h, L, origin, foot,
                    { p in
                        if h.more == nil, let e = g.nearest(p, reach: 2) { return (Int(g.edges[e.0].cls), 0) }
                        return (0, 0)
                    }
                ) { run, plan, _, _, _ in
                    for (j, i) in plan.items.enumerated() where i.kind == .door || i.kind == .gate {
                        let p = plan.run.at(i.s) + origin
                        guard let id = serving(plan.run, i.s, origin, lays, g) else { continue }
                        let e = g.edges[id], k = street(id), axis = axes[k]!, a = g.p[Int(e.a)], b = g.p[Int(e.b)]
                        let forward = simd_dot(b - a, axis) < 0 ? a - b : b - a
                        let projected = TownGraph.onto(a, b, p)
                        let along = simd_dot(projected, axis) + simd_dot(p - projected, norm(forward))
                        let address = Address(street: k, along: along, right: cross2(forward, p - a) > 0, number: 0)
                        out.append((Entrance(tile: key, house: h.id, run: run, index: j), address, p))
                    }
                }
            }
            return out
        }
        var book = Book()
        let sorted = groups.flatMap { $0 }.sorted { a, b in
            if a.1.street != b.1.street { return a.1.street < b.1.street }
            if a.1.along != b.1.along { return a.1.along < b.1.along }
            return (a.0.house, a.0.tile, a.0.run, a.0.index) < (b.0.house, b.0.tile, b.0.run, b.0.index)
        }
        if real {
            let found = HouseNumbers.assign(sorted.map { .init(at: $0.2, street: $0.1.street) }, g.names)
            for (q, n) in zip(sorted, found) {
                guard let n else { continue }
                var a = q.1
                a.number = n.code
                if n.street > 0 { a.street = n.street }
                book[q.0] = a
            }
            return book
        }
        // Without the list of the city the doors are counted along each street.
        var last = 0, even = 2, odd = 1
        for (key, address, _) in sorted {
            if last != address.street {
                last = address.street
                even = 2
                odd = 1
            }
            var q = address
            q.number = q.right ? even : odd
            if q.right { even += 2 } else { odd += 2 }
            book[key] = q
        }
        return book
    }
}

extension Town.HouseKit {
    struct Fittings {
        var plates: [Int: Int] = [:]
        var phone = 0, bells = 0, arch = 0, meter = 0, scraper = 0, plaster = 0, mortar = 0
        var shutter: [Int] = [], paper: [Int] = [], paint: [M: Int] = [:]
        var lines: [[Int]] = [], drop = 0
    }

    // Cut each digit just once. An entire address costs one instance, however many digits it has.
    func numberPlates(_ book: TownFront.Book) {
        addresses = book
        let digits = (0...9).map { d in
            let q = Letters.outline(String(d), "HelveticaNeue-Bold", spacing: 0, fine: 1)
            return (w: q.width, strips: q.glyphs.flatMap(Letters.strips))
        }
        let endings = HouseNumbers.endings.map { e in
            let q = Letters.outline(e, "HelveticaNeue-Bold", spacing: 0, fine: 1)
            return (w: q.width, strips: q.glyphs.flatMap(Letters.strips))
        }
        let blue = V3(0.009, 0.032, 0.13), green = V3(0.015, 0.22, 0.12), white = V3(0.95, 0.94, 0.87)
        for n in Set(book.values.map(\.number)).union([1, 2]).sorted() {
            let text = String(n % 1000).utf8.map { Int($0) - 48 }, ending = endings[n / 1000]
            // bis, ter or a letter stands small behind the number
            let tail: Float = n < 1000 ? 0 : min(0.075, 0.03 * Float(HouseNumbers.ending(n).count) + 0.012)
            let fine = text.reduce(0) { $0 + digits[$1].strips.count } <= 188
            fittings.plates[n] = part([18, 45], shadow: 0) { m, l in
                if l == 0 {
                    m.bx(-0.125, 0.125, 0, 0.17, 0, 0.009, .iron, green)
                    for x in [Float(-0.111), 0.111] {
                        for y in [Float(0.014), 0.156] { m.face(x - 0.003, x + 0.003, y - 0.003, y + 0.003, 0.016, .iron, white) }
                    }
                } else {
                    m.face(-0.125, 0.125, 0, 0.17, 0.009, .plain, green)
                }
                m.face(-0.120, 0.120, 0.005, 0.165, 0.011, .plain, white)
                m.face(-0.116, 0.116, 0.009, 0.161, 0.013, .plain, blue)
                let step = min(0.086, (0.202 - tail) / Float(text.count))
                if l == 0 && tail > 0 {
                    let from = step * Float(text.count) / 2 - tail / 2 + 0.006, wide = tail - 0.008
                    func P(_ p: V2) -> V3 { V3(from + p.x / ending.w * wide, 0.030 + p.y * 0.055, 0.016) }
                    for t in ending.strips { m.quad(P(t.0), P(t.1), P(t.2), P(t.3), .plain, white, n: V3(0, 0, 1)) }
                }
                for (j, d) in text.enumerated() {
                    let x = step * (Float(j) - Float(text.count - 1) / 2) - tail / 2, shape = digits[d]
                    if l == 0 && fine {
                        func P(_ p: V2) -> V3 { V3(x + (p.x / shape.w - 0.5) * step, 0.030 + p.y * 0.110, 0.016) }
                        for t in shape.strips { m.quad(P(t.0), P(t.1), P(t.2), P(t.3), .plain, white, n: V3(0, 0, 1)) }
                    } else {
                        // At distance join consecutive vertical strokes.
                        let mask = [119, 36, 93, 109, 46, 107, 123, 37, 127, 111][d], w = step * 0.37
                        for k in 0...2 where mask & (1 << (3 * k)) != 0 {
                            let y = 0.126 - Float(k) * 0.048
                            m.face(x - w, x + w, y, y + 0.014, 0.016, .plain, white)
                        }
                        for k in 1...2 {
                            let upper = mask & (1 << k) != 0, lower = mask & (8 << k) != 0
                            if !upper && !lower { continue }
                            let a = k == 1 ? x - w : x + w - 0.014
                            m.face(a, a + 0.014, lower ? 0.030 : 0.085, upper ? 0.140 : 0.085, 0.016, .plain, white)
                        }
                    }
                }
            }
        }
    }

    func footParts() {
        let iron = Self.iron, steel = V3(0.46, 0.48, 0.47), white = Self.white, grey = V3(0.11, 0.10, 0.092)
        func small(_ reach: Float = 28, _ draw: (Mesh, Int) -> Void) -> Int { part([12, reach], shadow: 0, draw) }
        func phone(_ bells: Bool) -> Int {
            small { m, l in
                let metal = bells ? V3(0.56, 0.38, 0.15) : steel
                m.bx(-0.05, 0.05, 0, 0.22, 0, 0.019, bells ? .gold : .iron, metal)
                m.face(-0.037, 0.037, 0.018, 0.132, 0.020, .plain, iron)
                m.face(-0.022, 0.022, 0.194, 0.205, 0.021, .lamp, V3(0.66, 0.93, 0.56))
                if l == 0 {
                    for k in 0..<4 {
                        let y = 0.147 + 0.011 * Float(k)
                        m.face(-0.031, 0.031, y, y + 0.004, 0.021, .iron, iron)
                        for j in -1...1 {
                            let x = Float(j) * 0.023, b = 0.024 + 0.027 * Float(k)
                            m.bx(x - 0.008, x + 0.008, b, b + 0.017, 0.020, 0.024, .iron, steel)
                        }
                    }
                }
                if bells {
                    m.bx(-0.05, 0.05, 0.228, 0.344, 0, 0.015, .gold, metal)
                    for k in 0..<4 {
                        let y = 0.236 + Float(k) * 0.027
                        m.face(-0.041, 0.016, y, y + 0.018, 0.017, .plain, white * 0.82)
                        m.face(0.025, 0.041, y, y + 0.018, 0.017, .iron, iron)
                    }
                }
            }
        }
        fittings.phone = phone(false)
        fittings.bells = phone(true)
        fittings.arch = small(36) { m, l in
            let n = l == 0 ? 12 : 6
            func rim(_ j: Int, _ r: Float) -> V3 {
                let t = Float(j) * .pi / Float(n)
                return V3(-0.30 * r * cos(t), 0.11 + 0.14 * r * sin(t), 0.010)
            }
            for j in 0..<n {
                m.triangle(V3(0, 0.11, 0.010), rim(j + 1, 0.86), rim(j, 0.86), .plain, iron * 0.32)
                m.quad(rim(j, 0.86), rim(j + 1, 0.86), rim(j + 1, 1), rim(j, 1), .iron, grey)
            }
            m.face(-0.30, 0.30, 0, 0.11, 0.010, .iron, grey)
            m.face(-0.258, 0.258, 0.018, 0.11, 0.012, .plain, iron * 0.32)
            for k in -1...1 {
                let x = 0.13 * Float(k), h: Float = k == 0 ? 0.24 : 0.22
                if l == 0 {
                    m.bx(x - 0.009, x + 0.009, 0.012, h, 0.012, 0.032, .iron, grey)
                } else {
                    m.face(x - 0.01, x + 0.01, 0.012, h, 0.016, .iron, grey)
                }
            }
        }
        fittings.meter = small(34) { m, l in
            m.tint = 1
            m.bx(-0.225, 0.225, 0, 0.60, 0, 0.009, .iron, white * 0.46)
            m.face(-0.216, 0.216, 0.009, 0.591, 0.011, .flat, white)
            m.tint = 0
            m.face(0.146, 0.192, 0.277, 0.323, 0.014, .iron, grey)
            m.triangle(V3(0.154, 0.29, 0.016), V3(0.184, 0.29, 0.016), V3(0.169, 0.316, 0.016), .iron, steel)
            if l == 0 {
                for y in [Float(0.08), 0.46] { m.bx(-0.219, -0.205, y, y + 0.06, 0.011, 0.020, .iron, steel) }
                for k in 0..<3 {
                    let y = 0.055 + Float(k) * 0.018
                    m.face(0.032, 0.18, y, y + 0.006, 0.014, .iron, grey)
                }
            }
        }
        fittings.scraper = small(22) { m, l in
            for x in [Float(-0.116), 0.116] {
                m.bx(x - 0.010, x + 0.010, 0, 0.12, 0, 0.043, .iron, iron)
                if l == 0 { m.bx(x - 0.022, x + 0.022, 0, 0.05, 0, 0.012, .iron, grey) }
            }
            m.bx(-0.106, 0.106, 0.08, 0.12, 0.040, 0.052, .iron, iron, back: true)
        }
        // Build both hands with increasing x for every face, including the louvres and turn button.
        fittings.shutter = [false, true].map { left in
            small(32) { m, l in
                let a: Float = left ? -0.18 : -0.25, x = a + 0.05, b = a + 0.38
                m.tint = 1
                m.bx(a, a + 0.43, 0, 1.5, 0, 0.036, .wood, white)
                for j in 0..<2 {
                    let y = 0.06 + Float(j) * 0.73
                    m.face(x, b, y, y + 0.65, 0.038, .wood, white * 0.56)
                    if l == 0 {
                        for k in 0..<11 {
                            let t = y + Float(k) * 0.058
                            m.quad(V3(x, t, 0.052), V3(b, t, 0.052), V3(b, t + 0.05, 0.039), V3(x, t + 0.05, 0.039), .wood, white)
                        }
                    }
                }
                m.tint = 0
                let pin: Float = left ? -0.22 : 0.22, stop: Float = left ? -0.25 : 0.145
                m.bx(pin - 0.02, pin + 0.02, 0.32, 0.38, 0, 0.067, .iron, iron)
                m.bx(stop, stop + 0.105, 0.34, 0.364, 0.067, 0.083, .iron, iron)
            }
        }
        fittings.paper = (0..<5).map { kind in
            small(22) { m, l in
                // Dimensions in mm. Each strip runs from the torn lower edge to the straight upper edge.
                func scrap(_ centre: V2, _ w: Float, _ h: Float, _ angle: Float, _ z: Float, _ c: V3, _ tear: [Float]) {
                    let u = V2(cos(angle), sin(angle)), v = perp(u)
                    func point(_ x: Float, _ y: Float) -> V3 {
                        let p = centre + u * (x - w / 2) + v * (y - h / 2)
                        return V3(p.x * 0.001, 0.10 + p.y * 0.001, z)
                    }
                    let n = tear.count - 1
                    for j in 0..<n {
                        let a = w * Float(j) / Float(n), b = w * Float(j + 1) / Float(n)
                        m.quad(point(a, tear[j]), point(b, tear[j + 1]), point(b, h), point(a, h), .flat, c)
                    }
                }
                switch kind {
                case 0:
                    scrap(.zero, 122, 148, 0.09, 0.002, V3(0.74, 0.73, 0.69), [7, 23, 6, 38, 29, 51, 58, 96])
                case 1:
                    scrap(V2(-12, 4), 78, 154, -0.21, 0.002, V3(0.71, 0.60, 0.36), [81, 34, 42, 13, 21, 0])
                    scrap(V2(57, 35), 29, 48, -0.18, 0.002, V3(0.60, 0.49, 0.31), [0, 22, 13])
                case 2:
                    scrap(V2(-12, -6), 143, 90, 0.13, 0.002, V3(0.28, 0.29, 0.28), [0, 20, 9, 12, 3])
                    scrap(V2(18, 6), 106, 113, -0.08, 0.004, V3(0.43, 0.44, 0.42), [65, 32, 35, 11, 0])
                    if l == 0 { scrap(V2(4, 2), 74, 57, 0.04, 0.006, V3(0.57, 0.56, 0.54), [4, 0, 21, 12, 47]) }
                case 3:
                    scrap(V2(2, -10), 125, 99, -0.12, 0.002, V3(0.68, 0.65, 0.55), [27, 10, 21, 4, 0, 18])
                    scrap(V2(-16, 39), 89, 21, 0.24, 0.004, V3(0.31, 0.15, 0.06), [0, 0])
                default:
                    scrap(.zero, 89, 81, 0.31, 0.002, V3(0.66, 0.62, 0.52), [0, 17, 12, 43, 50, 72])
                    scrap(V2(-6, 3), 73, 67, 0.31, 0.004, V3(0.41, 0.20, 0.16), [4, 26, 21, 53, 66])
                }
            }
        }
        // All three wall materials use world projection. Keep the same normal and stand only 1 mm proud.
        for mat in [M.ashlar, .plaster, .plain] {
            fittings.paint[mat] = small(32) { m, _ in
                m.tint = 1
                let bottom: [Float] = [0.018, 0.006, 0.022, 0, 0.012]
                let top: [Float] = [0.982, 1, 0.987, 0.994, 0.98]
                for j in 0..<4 {
                    let x = Float(j) * 0.25 - 0.5
                    m.quad(
                        V3(x, bottom[j], 0), V3(x + 0.25, bottom[j + 1], 0),
                        V3(x + 0.25, top[j + 1], 0), V3(x, top[j], 0), mat, white)
                }
            }
        }
        fittings.mortar = small(30) { m, _ in
            m.tint = 1
            m.quad(V3(-0.5, 0.486, 0), V3(0, 0.493, 0), V3(0, 0.517, 0), V3(-0.5, 0.51, 0), .flat, white)
            m.quad(V3(0, 0.493, 0), V3(0.5, 0.488, 0), V3(0.5, 0.505, 0), V3(0, 0.517, 0), .flat, white)
        }
        fittings.plaster = small(30) { m, l in
            m.tint = 1
            var d = RNG(1201)
            let n = l == 0 ? 7 : 5
            let points = (0..<n).map { TownFront.patchPoint($0, n, &d) }
            for j in 0..<n {
                func P(_ k: Int) -> V3 { V3(points[k].x * points[k].z * 0.47, 0.5 + points[k].y * points[k].z * 0.47, 0.005) }
                m.triangle(V3(0, 0.5, 0.005), P(j), P((j + 1) % n), .plaster, white)
            }
        }
        fittings.lines = (1...2).map { count in
            (1...16).map { clips in
                small(32) { m, l in
                    let w = Float(clips) * 0.30
                    let end = w - 0.023
                    for j in 0..<count {
                        let y = Float(j) * 0.025
                        if l == 0 {
                            m.bx(-end, end, y, y + 0.014, 0, 0.018, .iron, grey)
                            // Turn each wire through the wall behind the clip.
                            for a in [-end - 0.014, end] { m.bx(a, a + 0.014, y, y + 0.014, -0.006, 0.018, .iron, grey) }
                        } else {
                            m.face(-end, end, y, y + 0.016, 0.014, .iron, grey)
                        }
                    }
                    let top: Float = count == 1 ? 0.026 : 0.05
                    for x in [-end, end] { m.bx(x - 0.023, x + 0.023, 0, top, -0.002, 0.026, .iron, steel) }
                    if l == 0 {
                        for j in 0..<clips {
                            let x = Float(j) * 0.60 + 0.30 - w
                            m.bx(x - 0.012, x + 0.012, 0, top, 0, 0.025, .iron, steel)
                        }
                    }
                }
            }
        }
        fittings.drop = small(32) { m, l in
            m.bx(-0.075, 0.075, 0, 0.13, 0, 0.046, .iron, steel)
            m.bx(-0.008, 0.008, 0.13, 1.35, 0, 0.016, .iron, grey)
            // The junction reaches back to the wall even if the box stands on the 32 mm skirting.
            m.bx(-0.016, 0.016, 1.324, 1.35, -0.035, 0.022, .iron, steel)
            if l == 0 {
                for y in [Float(0.36), 0.96] { m.bx(-0.016, 0.016, y, y + 0.025, 0, 0.022, .iron, steel) }
                m.face(-0.067, 0.067, 0.009, 0.121, 0.048, .iron, white * 0.55)
            }
        }
    }
}

extension TownFront {
    static func patchPoint(_ i: Int, _ n: Int, _ d: inout RNG) -> V3 {
        let t = Float(i) / Float(n) * 2 * .pi
        let u = pow(max(abs(cos(t)), abs(sin(t))), Float(-0.72)) * d.r(0.86, 1.05)
        return V3(cos(t), sin(t), u)
    }

    func splashed(_ c: V3) -> V3 {
        c * film(V3(0.82, 0.67, 0.52), 0.42 + look.wear * 0.48)
    }

    var pipePosition: Float? {
        if let x = plan.observed?.pipes.first { return W - x }
        guard plan.observed?.replacesEntries != true && first && W > 4 && look.family != .modern else { return nil }
        let x: Float = seed >> 6 & 1 == 0 ? 0.13 : W - 0.13
        return plan.items.contains(where: { abs($0.s - x) < $0.w / 2 + 0.05 }) ? nil : x
    }

    func quoinSize(_ foot: Float) -> (Float, Float)? {
        guard look.quoin > 0 && !v.floors.isEmpty && W > 4 else { return nil }
        let left = plan.axes.first ?? W / 2, right = W - (plan.axes.last ?? W / 2)
        let used = plan.wide * (look.blinds ? 1.05 : 0.5) + 0.20
        var room = min(left, right) - used
        if let b = plan.observed, b.corners == true {
            room = W / 2
            for k in v.floors.indices {
                let r = b.row(k + 1), axes = r.axes?.centres(W) ?? plan.axes
                for (i, x) in axes.enumerated() {
                    let width = r.width(axes.count - i, plan.wide)
                    let reach = r.shutters == true && r.folding != true ? width * 0.75 : width * 0.66
                    room = min(room, min(x, W - x) - reach - 0.03)
                }
            }
        }
        let y = look.foot == .ashlar ? v.y1 + 0.12 : foot + 0.62
        return room >= 0.24 && v.top - 0.12 - y >= 2 ? (min(room, 0.52), y) : nil
    }

    /// Corner stones stand on a shop or an entrance that reaches the end of the wall, not before its glass.
    func quoinStart(_ y: Float, _ a: Float, _ b: Float) -> Float {
        plan.items.reduce(y) {
            let h = hole($1)
            return h.0 < b - 0.02 && h.1 > a + 0.02 && h.3 > $0 - 0.14 ? h.3 + 0.14 : $0
        }
    }

    // The threshold samples keep a long wall on a hill close to the pavement between its corners.
    func pavement(_ x: Float) -> Float {
        let k = run.piece(x)
        var a = run.s[k], b = run.s[k + 1], y = plan.feet[k], z = plan.feet[k + 1]
        for i in plan.items where i.s > a && i.s < b {
            if x < i.s {
                b = i.s
                z = i.foot
                break
            }
            a = i.s
            y = i.foot
        }
        return mix(y, z, clampf((x - a) / max(0.001, b - a), 0, 1))
    }

    struct WallRect: Equatable {
        let a: Float, b: Float, bottom: Float, top: Float
        init(_ x: Float, _ width: Float, _ y: Float, _ height: Float) {
            a = x - width / 2
            b = x + width / 2
            bottom = y
            top = y + height
        }
        var mid: Float { (a + b) / 2 }
        var width: Float { b - a }
        func touches(_ q: Self) -> Bool { a < q.b && b > q.a && bottom < q.top - 0.00001 && top > q.bottom + 0.00001 }
    }
    enum Detail: String, CaseIterable {
        case number, phone, bells, grille, arch, meter, cable, box, scraper, shutter, paper, paint, plaster, mortar
    }
    struct Fitting: Equatable {
        let kind: Detail, area: WallRect, model: Int, scale: V3, tint: V3, depth: Float, item: Int
        var mount: Mount = .wall
    }
    func surround(_ i: FrontPlan.Item) -> WallRect {
        let h = hole(i)
        var side: Float, bottom = h.2, top = h.3
        switch i.kind {
        case .shop:
            // The cloth and both boards stay within the spread of the cornice.
            side = max(0.05, 0.04 * Town.HouseKit.shopFit(i.w).1)
            top += 0.03
        case .window:
            if look.family == .old || look.family == .low {
                side = 0.07 * i.w / 1.05
                bottom -= 0.09
                top += 0.03
            } else {
                let scale = Town.HouseKit.fit(h.3 - h.2).1
                side = 0.205 * i.w / Town.HouseKit.wide
                bottom -= 0.11 * scale
                top += 0.165 * scale
            }
        case .door, .gate:
            if i.kind == .gate && i.w >= 1.95 {
                side = 0.26 * i.w / Town.HouseKit.gateWide[i.w < 2.75 ? 0 : 1]
                top += (look.gate == 2 ? 0.29 : 0.53) * gate(i)
            } else {
                let hood = i.kind == .door && look.door == 1
                side = (hood ? 0.20 : 0.15) * i.w / 1.26
                top += (hood ? 0.45 : 0.15) * (i.kind == .door ? leaf(i) : gate(i))
            }
        }
        return WallRect(i.s, i.w + 2 * side + 0.012, bottom - 0.006, top - bottom + 0.012)
    }

    func obstacles(_ lamps: [WallRect]) -> [WallRect] {
        var busy: [WallRect] = []
        busy.reserveCapacity(2 * plan.items.count + lamps.count + 12)
        for i in plan.items { busy.append(surround(i)) }
        busy += lamps
        // A projecting cornice is wider than the jambs only at the head.
        for (j, i) in plan.items.enumerated() {
            if i.kind == .door && look.door == 1 {
                busy.append(WallRect(i.s, busy[j].width + 0.18 * i.w / 1.26, busy[j].top - 0.21 * leaf(i), 0.21 * leaf(i)))
            } else if i.kind == .gate && i.w >= 1.95 && look.gate != 2 {
                let extra = 0.24 * i.w / Town.HouseKit.gateWide[i.w < 2.75 ? 0 : 1]
                busy.append(WallRect(i.s, busy[j].width + extra, busy[j].top - 0.27 * gate(i), 0.27 * gate(i)))
            }
        }
        if !v.floors.isEmpty && look.perch != 0 {
            for (j, x) in plan.axes.enumerated() where perched(0, j) {
                busy.append(WallRect(x, 1.9, v.y1 - 0.16, 0.75))
                for dx: Float in [-0.64, 0.64] { busy.append(WallRect(x + dx, 0.16, v.y1 - 0.61, 0.46)) }
            }
        }
        for i in plan.items where i.kind == .door || (i.kind == .gate && i.w < 1.95) {
            // The older four brass buttons on the left jamb are part of the door model.
            let scale = i.w / 1.26, h = i.kind == .door ? leaf(i) : gate(i)
            let b: Float = i.kind == .door && look.door == 1 ? 0.20 : 0.15
            busy.append(WallRect(i.s + (0.71 + b) * scale, 0.10 * scale + 0.012, i.foot + 1.30 * h - 0.006, 0.22 * h + 0.012))
        }
        if let x = pipePosition { busy.append(WallRect(x, 0.20, low - 1, v.eaves - low + 2)) }
        if let b = plan.observed {
            for x in b.pipes.dropFirst() { busy.append(WallRect(W - x, 0.20, low - 1, v.eaves - low + 2)) }
            for p in b.piers { busy.append(WallRect(W - p.x, p.width, v.foot + p.bottom, p.top - p.bottom)) }
            for c in b.bands { busy.append(WallRect(W / 2, W, v.foot + c.y, c.height)) }
        }
        if let (w, y) = quoinSize(plan.feet.max() ?? low) {
            for (x, a) in [(w / 2, Float(0)), (W - w / 2, W - w)] {
                let y = quoinStart(y, a, a + w)
                busy.append(WallRect(x, w, y, v.top - y))
            }
        }
        return busy
    }

    func abovePavement(_ r: WallRect, _ high: Float) -> Bool {
        if r.bottom > high + 0.70 { return true }
        if r.bottom <= max(pavement(r.a), pavement(r.b)) + 0.008 { return false }
        if plan.items.contains(where: { $0.s > r.a && $0.s < r.b && $0.foot + 0.008 >= r.bottom }) { return false }
        // A stair or a kerb can rise between threshold samples.
        for x in [r.a, r.mid, r.b] {
            let p = run.at(x, 0.35)
            guard let j = lay.top.find(p), lay.top.kind[j] != .house else { continue }
            let y = lay.top.kind[j] == .open ? lay.stand(p)?.0 : lay.surface(lay.top, j, p)
            if let y, r.bottom <= y + 0.008 { return false }
        }
        return true
    }

    // The host replaces just one reservation. Its solid face must cover the whole plate.
    enum Mount: Equatable {
        case wall, surround, above, pier(Int)
    }

    var detailCeiling: Float { v.y1 - [Float(0.02), 0.10, 0.20, 0.26, 0.02, 0.26][look.family.rawValue] }

    // On a low stone storey there may still be wall between the upper edge of
    // the string course and the underside of the first window sills.
    var aboveCourse: (Float, Float)? {
        guard look.family == .stone, let f = v.floors.first, !f.bal else { return nil }
        return (v.y1 + 0.13, f.y + f.sill - 0.11 * Town.HouseKit.fit(f.tall).1 - 0.01)
    }

    func plate(_ j: Int, _ model: Int, _ side: Float, _ busy: [WallRect], _ footing: Float, _ highest: Float) -> Fitting? {
        let i = plan.items[j], frame = busy[j], ceiling = detailCeiling
        let wide = i.kind == .gate && i.w >= 1.95, sy = i.kind == .door ? leaf(i) : gate(i)
        let kind = i.kind == .door ? look.door : (wide ? look.gate : 2)
        let sx = i.w / (wide ? Town.HouseKit.gateWide[i.w < 2.75 ? 0 : 1] : 1.26)
        for small in [false, true] {
            let w: Float = small ? 0.20 : 0.25, h: Float = small ? 0.13 : 0.17
            let scale = V3(w / 0.25, h / 0.17, 1)
            func fit(_ x: Float, _ bottom: Float, _ top: Float, _ depth: Float, _ mount: Mount) -> Fitting? {
                let a = x - w / 2, b = x + w / 2
                guard a >= 0.025, b <= W - 0.025, run.piece(a) == run.piece(b) else { return nil }
                // The cheeks of a recessed entrance can face each other across the gate.
                // Reject a face if another piece of this run hides any of the sign from straight ahead.
                if run.p.count >= 4 {
                    let piece = run.piece(x), along = run.dir(piece), out = -perp(along), centre = run.at(x)
                    for k in run.p.indices.dropLast() where abs(k - piece) > 1 && simd_dot(run.dir(k), along) < 0 {
                        let p = run.p[k] - centre, q = run.p[k + 1] - centre
                        let u = simd_dot(p, along), v = simd_dot(q, along)
                        if min(u, v) < w / 2 && max(u, v) > -w / 2 && max(simd_dot(p, out), simd_dot(q, out)) > depth {
                            return nil
                        }
                    }
                }
                let y = pavement(x), high: Float = mount == .above || mount == .surround ? 3.60 : 2.90
                let lo = max(bottom, y + 2.30 - h / 2)
                var limit = ceiling
                if mount == .above && bottom > v.y1 {
                    limit = top
                } else if mount == .surround && look.family == .plain {
                    // The first bevel rises 30 mm in 50 mm of projection. It can pass behind a proud lintel.
                    limit += min(depth, 0.05) * 0.6 - 0.001
                }
                let hi = min(top - h, limit - h, y + high - h / 2)
                guard lo <= hi else { return nil }
                let target = mount == .surround ? (bottom + top - h) / 2 : (mount == .above ? lo : y + 2.55 - h / 2)
                let host: Int
                switch mount {
                case .surround: host = j
                case .pier(let k): host = k
                default: host = -1
                }
                // A repeated part spans the chord of its opening. Only use it on a matching plane.
                if host >= 0 {
                    let q = plan.items[host]
                    if run.piece(q.s - q.w / 2) != run.piece(a) || run.piece(q.s + q.w / 2) != run.piece(a) { return nil }
                }
                func tryHeight(_ y0: Float, _ z: Float) -> Fitting? {
                    let r = WallRect(x, w, y0, h)
                    for k in busy.indices where k != host && r.touches(busy[k]) { return nil }
                    guard abovePavement(r, highest) else { return nil }
                    return Fitting(
                        kind: .number, area: r, model: model, scale: scale, tint: Town.HouseKit.white, depth: z + 0.001,
                        item: j, mount: mount)
                }
                if host == -1 && grand {
                    let (start, n, rise) = courses(footing)
                    for k in 0..<n {
                        let line = start + Float(k) * rise
                        let y0 = max(lo, line + 0.02), y1 = min(hi, line + rise - 0.02 - h)
                        if y0 > y1 { continue }
                        if solid(plan.items.map(hole), line, line + rise, 0.27).contains(where: { $0.0 <= a && b <= $0.1 }),
                            let plate = tryHeight(clampf(target, y0, y1), 0.038)
                        {
                            return plate
                        }
                    }
                    return nil
                }
                if host == -1 && look.foot != .ashlar && look.family != .modern && lo <= footing + 0.64 { return nil }
                let preferred = clampf(target, lo, hi)
                if let plate = tryHeight(preferred, depth) { return plate }
                // A lantern or a balcony bracket may occupy only part of the height interval.
                for k in busy.indices where k != host && a < busy[k].b && b > busy[k].a {
                    let q = busy[k]
                    if q.bottom <= lo && q.top >= hi + h { return nil }
                    for y0 in [q.top + 0.004, q.bottom - h - 0.004] where y0 >= lo && y0 <= hi {
                        if let plate = tryHeight(y0, depth) { return plate }
                    }
                }
                return nil
            }

            // Beside the jamb, on either side. Do not jump across a neighbouring opening.
            for dir in [side, -side] {
                let k = j + Int(dir)
                let end = plan.items.indices.contains(k) ? (dir > 0 ? busy[k].a : busy[k].b) : (dir > 0 ? W : 0)
                let start = i.s + dir * frame.width / 2, room = (end - start) * dir - w
                if room < 0 { continue }
                for gap in [min(0.009, room / 2), 0.15, 0.32, 0.50] where gap <= room {
                    if let q = fit(start + dir * (gap + w / 2), low, ceiling, 0, .wall) { return q }
                }
            }

            // HouseKit.houseDoor and gateway. The outer beads, the strip under the cornice
            // and the projecting keystone are separate from the flat stone.
            if !wide {
                let b: Float = kind == 1 ? 0.20 : 0.15
                if let q = fit(
                    i.s, i.foot + 2.72 * sy + 0.001, i.foot + (2.72 + b) * sy - 0.001,
                    kind == 0 ? 0.03 : 0.045, .surround)
                {
                    return q
                }
            } else {
                let flat = kind == 1, head: Float = flat ? 3.15 : 3.30
                let top = i.foot + (head + 0.22) * sy - 0.002
                if flat {
                    if let q = fit(i.s, i.foot + head * sy + 0.002, top, 0.05, .surround) { return q }
                } else {
                    // The arch is made of chords inside this curve. Use the highest point under the plate.
                    let r = i.w / (2 * sx), rise: Float = kind == 0 ? 0.55 : min(r, 1.25)
                    let u = r - (w + 0.012) / sx
                    let arch = head - rise + rise * sqrt(max(0, 1 - pow(u / r, kind == 0 ? 2.6 : 2)))
                    for dir in [side, -side] {
                        let x = i.s + dir * (i.w / 2 - w / 2 - 0.012)
                        if let q = fit(x, i.foot + arch * sy + 0.003, top, 0.05, .surround) { return q }
                    }
                }
                if kind != 2 && 0.20 * sx >= w + 0.002 {
                    for dir in [side, -side] {
                        let x = i.s + dir * (i.w / 2 + 0.10 * sx)
                        if let q = fit(x, i.foot + 0.63 * sy, i.foot + (flat ? 3.15 : 3.52) * sy - 0.002, 0.05, .surround) { return q }
                    }
                }
            }

            let over = frame.top + 0.012
            if over + h <= ceiling {
                for x in [i.s, i.s - i.w / 4, i.s + i.w / 4] {
                    if let q = fit(x, over, ceiling, 0, .above) { return q }
                }
            }
            if let (bottom, top) = aboveCourse, max(over, bottom) + h <= top,
                let q = fit(i.s, max(over, bottom), top, 0, .above)
            {
                return q
            }

            // Only the stone shop has a plain 34 cm pier. Keep below its capital and away from the awning.
            for dir in [side, -side] {
                let k = j + Int(dir)
                guard plan.items.indices.contains(k) else { continue }
                let shopItem = plan.items[k]
                guard shopItem.kind == .shop, !awned(shopItem) else { continue }
                var d = RNG(seed &+ UInt64(shopItem.s * 100) &* 37 &+ 3)
                guard Trade.of(shopItem.trade).kind(&d, look.family) == 2 else { continue }
                let width = 0.34 * Town.HouseKit.shopFit(shopItem.w).1
                guard width >= w + 0.008 else { continue }
                let edge = shopItem.s - dir * shopItem.w / 2, sy = shop(shopItem)
                // The door jamb sometimes covers the outer part of the pier.
                for shift in [width / 2, width - w / 2 - 0.004] {
                    let x = edge + dir * shift
                    if let q = fit(x, shopItem.foot + 0.46 * sy, shopItem.foot + 2.43 * sy, 0.03, .pier(k)) { return q }
                }
            }
        }
        return nil
    }

    func foot(_ s: inout Parts) {
        for q in fittings(s.lamps) {
            let a = q.area
            put(&s, q.model, a.mid, a.width, a.bottom, q.scale, q.tint, 0, out: q.depth, height: a.top - a.bottom)
        }
    }

    // Linear diffuse colour before lighting. Use the scan means in corner.json or
    // estimates for the procedural textures in 20_bake. The meter face itself uses flat white.
    /// A photograph shows a white wall as white as paper. No wall in the open throws back more than four fifths of the light.
    /// Colours are read from photographs, where the camera has already taken out some of the sun's warmth.
    /// The game's daylight adds it again, so that all stone would turn yellow: half of that is taken back here.
    static func real(_ seen: V3) -> V3 {
        let c = seen * V3(0.97, 1, 1.055)
        // The camera also lifts a wall in the shade: against the road before it, a light wall came out a quarter brighter than on the same photograph.
        let light = c.max(), fair = 1 - 0.24 * min(max((light - 0.18) / 0.27, 0), 1)
        return c * min(fair, 0.66 / max(light, 1e-3))
    }
    static func tint(_ seen: V3, _ material: M) -> V3 { real(seen) / albedo(material) }
    /// The film of the game deepens strong colours: brown oak came out orange, its red 1.3 to 2 times too strong against its green.
    /// Paint therefore starts paler by as much, with the same brightness.
    static func calm(_ c: V3) -> V3 {
        let light = (c.x + c.y + c.z) / 3
        guard light > 0.0005 else { return c }
        let q = V3(powf(c.x / light, 0.7), powf(c.y / light, 0.7), powf(c.z / light, 0.7))
        return q * (3 * light / (q.x + q.y + q.z))
    }
    static func albedo(_ material: M) -> V3 {
        let scan = Scans.shared != nil
        switch material {
        case .brick: return V3(0.39, 0.20, 0.13)
        case .paleBrick: return V3(0.60, 0.52, 0.42)
        case .wood: return V3(repeating: 0.93)
        case .canvas: return V3(repeating: 0.86)
        case .glassWin, .flat: return V3(repeating: 1)
        case .ashlar: return scan ? V3(0.50, 0.46, 0.39) : V3(0.68, 0.61, 0.49)
        case .plaster: return scan ? V3(0.50, 0.475, 0.42) : V3(0.78, 0.76, 0.73)
        default: return scan ? V3(0.56, 0.535, 0.48) : V3(0.90, 0.89, 0.86)
        }
    }

    func footTone(_ r: WallRect, _ footing: Float) -> V3 {
        let y = (r.bottom + r.top) / 2
        if grand {
            let course = courses(footing)
            guard course.height > 0 else { return look.stone }
            let row = Int(floor((y - course.bottom) / course.height))
            return look.stone * (row.isMultiple(of: 2) ? 0.97 : 1)
        }
        let base = look.foot == .ashlar ? look.stone : look.tone * 0.94
        let c = base * mottle(r.mid, y)
        return y < footing + 0.30 ? c * V3(0.66, 0.65, 0.63) : c
    }

    // TownGrand.skirting can put a dressed stone base under a plaster wall.
    var skirtMaterial: M { seed >> 29 & 1 == 0 ? .ashlar : look.foot }

    // On rusticated fronts paint only the part within the raised course at the centre.
    // Stay clear of the 18 mm gap at either edge.
    func paintedCourse(_ r: WallRect, _ footing: Float) -> WallRect? {
        let course = courses(footing)
        guard course.height > 0 else { return nil }
        let k = floor(((r.bottom + r.top) / 2 - course.bottom) / course.height)
        guard k >= 0 && k < Float(course.count) else { return nil }
        let a = course.bottom + k * course.height, b = a + course.height
        let y = max(r.bottom, a + 0.02), h = min(r.top, b - 0.02) - y
        guard h > 0.15, solid(plan.items.map(hole), a, b, 0.27).contains(where: { $0.0 <= r.a && r.b <= $0.1 }) else { return nil }
        return WallRect(r.mid, r.width, y, h)
    }

    // The shader picks a projection axis from the dominant normal component. A smoothed
    // bend can change that choice halfway across the wall, which a flat film cannot follow.
    func canPaint(_ r: WallRect) -> Bool {
        if run.p.count == 2 { return true }
        let k = run.piece(r.mid)
        func axis(_ n: V2) -> Int {
            if abs(n.x) > abs(n.y) { return n.x < 0 ? -1 : 1 }
            return n.y < 0 ? -2 : 2
        }
        let face = axis(-perp(run.dir(k)))
        for j in k...k + 1 where j > 0 && j < run.p.count - 1 && run.bend(j) <= 14 {
            if axis(run.mitre(j)) != face { return false }
        }
        return true
    }

    func fittings(_ lamps: [WallRect]) -> [Fitting] {
        if W < 0.15 { return [] }
        if plan.observed?.replacesEntries == true { return signs(lamps) }
        let parts = H.fittings, family = look.family
        let footing = plan.feet.max() ?? low
        let high = plan.items.reduce(footing) { max($0, $1.foot) }
        let skirt = !grand && look.foot != .ashlar && family != .modern
        let skirtTop = footing + 0.30 + 0.34 * Float(seed >> 23 & 15) / 15
        let ceiling = detailCeiling
        var finish = RNG(seed ^ 0xC7AD_3E15)
        var d = RNG(seed ^ 0xD748_950A), busy = obstacles(lamps), made: [Fitting] = []
        let limit = max(1, Int(W.rounded(.up)))
        made.reserveCapacity(min(16, limit))
        func clear(_ r: WallRect) -> Bool {
            if r.a < 0.025 || r.b > W - 0.025 || run.piece(r.a) != run.piece(r.b) { return false }
            if busy.contains(where: { $0.touches(r) }) { return false }
            return abovePavement(r, high)
        }
        @discardableResult func add(
            _ kind: Detail, _ model: Int, _ r: WallRect, _ scale: V3 = V3(1, 1, 1), _ tint: V3 = V3(1, 1, 1), item: Int = -1
        ) -> Bool {
            if made.count >= limit && kind != .phone && kind != .bells { return false }
            if kind != .cable && kind != .box && r.top > ceiling { return false }
            if kind == .shutter && (grand || (skirt && r.bottom <= skirtTop)) { return false }
            guard clear(r) else { return false }
            var out: Float = 0.001
            if grand {
                if r.bottom < footing + 0.61 { return false }
                out += 0.038
            } else if skirt && r.bottom <= skirtTop {
                out += 0.032
            }
            var colour = tint
            if kind == .meter {
                let wall = footTone(r, footing) * Self.albedo(look.foot)
                let shade = wall * finish.r(0.80, 0.90)
                switch finish.i(12) {
                case 0: colour = V3(repeating: min(0.42, shade.min()))
                case 1: colour = simd_min(shade, V3(0.035, 0.085, 0.055))
                default: colour = shade
                }
            }
            busy.append(r)
            made.append(Fitting(kind: kind, area: r, model: model, scale: scale, tint: colour, depth: out, item: item))
            return true
        }
        var paperAt: Float?
        for (j, i) in plan.items.enumerated() where i.kind == .door || i.kind == .gate {
            let frame = busy[j]
            var key = entry
            key.index = j
            let side: Float = d.chance(0.5) ? 1 : -1
            func beside(_ direction: Float, _ gap: Float) -> Float { i.s + direction * (frame.width / 2 + gap) }
            if let address = H.addresses[key], let q = plate(j, parts.plates[address.number]!, side, busy, footing, high) {
                busy.append(q.area)
                made.append(q)
            }
            if inUse {
                let bells = d.chance(0.38)
                phones: for gap in [Float(0.065), 0.22, 0.35] {
                    for dir in [side, -side] {
                        let x = beside(dir, gap)
                        if add(
                            bells ? .bells : .phone, bells ? parts.bells : parts.phone,
                            WallRect(x, 0.10, pavement(x) + 1.24, bells ? 0.344 : 0.22), item: j)
                        {
                            break phones
                        }
                    }
                }
            }
            if family == .old && i.kind == .door && d.chance(0.25) {
                for dir in [side, -side] {
                    let x = beside(dir, 0.175)
                    if add(.scraper, parts.scraper, WallRect(x, 0.276, pavement(x) + 0.055, 0.12)) { break }
                }
            }
            paperAt = beside(-side, 0.18)
        }

        if first {
            let count = W > 7 && d.chance(0.38) ? 2 : 1
            var meters = 0
            // Try the piers first, then the wall below a high sill.
            for j in 0...plan.items.count {
                let a = j == 0 ? 0.04 : busy[j - 1].b + 0.014, b = j == plan.items.count ? W - 0.04 : busy[j].a - 0.014
                if b - a < 0.45 { continue }
                for x in [a + 0.23, b - 0.23, (a + b) / 2] {
                    let y = max(pavement(x) + 0.26, grand ? footing + 0.67 : (skirt ? skirtTop + 0.012 : low))
                    if add(.meter, parts.meter, WallRect(x, 0.45, y, 0.60)) {
                        meters += 1
                        paperAt = paperAt ?? x
                    }
                    if meters == count { break }
                }
                if meters == count { break }
            }
            if meters == 0 && !skirt && !grand {
                for i in plan.items where i.kind == .window {
                    if add(.meter, parts.meter, WallRect(i.s, 0.45, i.foot + 0.14, 0.60)) {
                        paperAt = paperAt ?? i.s
                        break
                    }
                }
            }
        }

        if family == .old || family == .plain || family == .stone {
            func vent(_ x: Float) {
                let round = d.chance(0.40), y = pavement(x) + d.r(0.10, 0.20)
                if round { add(.arch, parts.arch, WallRect(x, 0.60, y, 0.25)) } else { add(.grille, H.grille, WallRect(x, 0.72, y, 0.30)) }
            }
            var use = d.chance(0.5), from: Float = 0
            for j in 0...plan.items.count {
                let to = j < plan.items.count ? busy[j].a : W
                if to - from >= 3 {
                    let n = max(1, Int(((to - from) / 4).rounded()))
                    for k in 0..<n { vent(from + (to - from) * (Float(k) + 0.5) / Float(n)) }
                }
                if j == plan.items.count { break }
                let i = plan.items[j]
                if i.kind == .window {
                    if use { vent(i.s) }
                    use.toggle()
                }
                from = busy[j].b
            }
        }

        if look.blinds && plan.blinds {
            for (j, i) in plan.items.enumerated() where i.kind == .window && d.chance(0.60) {
                let h = hole(i), y = h.2 + 0.04, tall = h.3 - y - 0.04
                for dir: Float in [-1, 1] {
                    let x = i.s + dir * (busy[j].width / 2 + 0.265)
                    add(.shutter, parts.shutter[dir > 0 ? 1 : 0], WallRect(x, 0.50, y, tall), V3(1, tall / 1.5, 1), look.blind)
                }
            }
        }
        if (family == .old || family == .plain || family == .low) && d.chance(0.5) && made.count + 2 <= limit {
            let count = d.chance(0.45) ? 2 : 1
            let y = v.floors.isEmpty ? ceiling - 0.075 : v.y1 + 0.14
            if let f = v.floors.first, f.bal || f.sill < 0.39 {
                for x in plan.axes { busy.append(WallRect(x, max(2.1, plan.wide * 2 + 0.06), v.y1 - 0.35, 1)) }
            }
            // Clip to a clear stretch below the sills. The drop must find a free pier on that stretch.
            var best: (WallRect, WallRect)?
            for k in run.s.indices.dropLast() {
                var a = run.s[k] + 0.04, end = run.s[k + 1] - 0.04
                while end - a > 1.2 {
                    var b = end, next = end
                    for q in busy where q.bottom < y + 0.05 && q.top > y && q.b > a && q.a < b {
                        b = q.a - 0.012
                        next = q.b + 0.012
                    }
                    if b - a > max(1.15, best?.0.width ?? 0) {
                        let length = min(9.6, b - a), line = WallRect(a + length / 2, length, y, 0.05)
                        if clear(line) {
                            for j in 0..<(3 + plan.items.count) {
                                let x: Float
                                switch j {
                                case 0: x = a + 0.105
                                case 1: x = a + length - 0.105
                                case 2: x = line.mid
                                default: x = busy[j - 3].b + 0.10
                                }
                                if x < a + 0.08 || x > a + length - 0.08 { continue }
                                let box = WallRect(x, 0.15, y - 1.35, 1.35)
                                if clear(box) {
                                    best = (line, box)
                                    break
                                }
                            }
                        }
                    }
                    a = next
                }
            }
            if let (line, box) = best {
                let clips = min(16, max(1, Int((line.width / 0.6).rounded())))
                if add(.cable, parts.lines[count - 1][clips - 1], line, V3(line.width / (Float(clips) * 0.60), 1, 1)) {
                    add(.box, parts.drop, box)
                }
            }
        }
        if let x = paperAt, d.chance(0.62) {
            let paper = finish.pick(parts.paper)
            for u in [Float(1.14), 1.68, 0.86] {
                if add(.paper, paper, WallRect(x, 0.20, pavement(x) + u, 0.20)) { break }
            }
        }
        for j in 0...plan.items.count where made.count < limit {
            let a = j == 0 ? 0.09 : busy[j - 1].b + 0.06, b = j == plan.items.count ? W - 0.09 : busy[j].a - 0.06
            if b - a < 0.40 || !d.chance(0.32 + look.wear * 0.35) { continue }
            let patch = (family == .old || family == .plain) && d.chance(0.55)
            let w = min(b - a, d.r(0.54, 1.48)), x = d.r(a + w / 2, b - w / 2), h = d.r(0.34, 0.84)
            let y = pavement(x) + d.r(0.79, 1.90 - h)
            let dark = d.chance(0.5)
            var r = WallRect(x, w, y, h)
            if grand {
                guard y >= footing + 0.61, clear(r), let face = paintedCourse(r, footing) else { continue }
                r = face
            }
            if skirt && y <= skirtTop && r.top > skirtTop {
                // Keep a repair on just one plane. Omit paint across the step.
                if !patch { continue }
                let divide = skirtTop - y
                if divide >= h / 2 {
                    r = WallRect(x, w, y, divide)
                } else {
                    r = WallRect(x, w, skirtTop + 0.002, h - divide - 0.002)
                }
            }
            let onBase = skirt && r.bottom <= skirtTop
            let material = onBase ? skirtMaterial : look.foot
            let scale = V3(w, r.top - r.bottom, 1)
            let tone = onBase ? (material == .ashlar ? look.stone * 0.80 : look.tone * V3(0.62, 0.61, 0.60)) : footTone(r, footing)
            if patch {
                if material == .ashlar {
                    add(.mortar, parts.mortar, r, scale, tone * Self.albedo(material) * 1.12)
                } else if material == .plaster {
                    let tint = tone * (dark ? V3(0.92, 0.89, 0.84) : V3(1.08, 1.06, 1.04))
                    add(.plaster, parts.plaster, r, scale, tint)
                }
            } else if let model = parts.paint[material], canPaint(r) {
                let albedo = Self.albedo(material), c = tone * albedo
                let grey = V3(repeating: simd_dot(c, V3(0.213, 0.715, 0.072)))
                let tint = (c + (grey - c) * 0.12) * finish.r(0.88, 0.94) / albedo
                add(.paint, model, r, scale, tint)
            }
        }
        // Thin only after reserving the original sites, so no other detail moves into a gap.
        // Alternate on long walls to avoid strings of consecutive painted rectangles.
        var omit = finish.chance(0.5)
        made.removeAll { q in
            if q.kind == .paper { return finish.chance(1 / 3) }
            if q.kind != .paint { return false }
            omit.toggle()
            return omit
        }
        return made
    }
}

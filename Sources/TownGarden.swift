import Foundation
import simd

/// Shared parts for the Luxembourg. Plan coordinates here, tile coordinates only at installation.
final class TownGarden {
    // Materials are built concurrently with the town, before the survey is ready.
    static let available =
        Town.plan.flatMap(PlanFile.open)?.tile(5, 3)?.houses.contains {
            $0.id == 105921 && $0.home && Palace.height($0) != nil
        } == true

    struct Seat {
        let place: V2
        let heading: Float
        let height: Float  // top of the seat above sea level
    }

    enum Part: String, CaseIterable {
        case chestnut, interior, litter, hedge, hoop, flowers, label, rail, pier, terrace, urn, queen, mantle, book
        case armchair, recliner, octagon, canal, jet, grotto, bandstand, kiosk, playground, bench, bin, lamp, bay, frontage, shutters
    }

    struct Piece {
        let part: Part
        let p: V2
        let y: Float
        let yaw: Float
        let size: V3
        let tint: V3
        let rise: Float
        let tilt: Float
    }

    struct Line {
        let a: V2
        let b: V2
        func distance(_ p: V2) -> Float { dist(p, closestOnSeg(a, b, p).0) }
    }

    // Bucket long segments as well as the short links of the walking graph.
    struct Index {
        var cells: [Int: [Line]] = [:]
        mutating func add(_ a: V2, _ b: V2, _ margin: Float) {
            let lo = simd_min(a, b) - margin
            let hi = simd_max(a, b) + margin
            for z in Int(lo.y / 8)...Int(hi.y / 8) {
                for x in Int(lo.x / 8)...Int(hi.x / 8) { cells[x * 1024 + z, default: []].append(Line(a: a, b: b)) }
            }
        }
        func near(_ p: V2, _ radius: Float) -> Bool {
            cells[Int(p.x / 8) * 1024 + Int(p.y / 8)]?.contains { $0.distance(p) < radius } == true
        }
    }

    private(set) var streetTree = -1, treeWithDistance = -1
    static func inside(_ p: V2) -> Bool {
        (1245...1460).contains(p.x) && (948...1305).contains(p.y)
    }
    static func longView(_ p: V2) -> Bool {
        region(p) || (1340...1400).contains(p.x) && (725...775).contains(p.y)
    }

    private(set) var seats: [Seat] = []
    /// The chairs with an upright back, by square of the walkers' map: people sit down on these.
    private(set) var upright: [Int: [Seat]] = [:]
    private(set) var pieces: [Int: [Piece]] = [:]
    private(set) var models: [Part: Int] = [:]
    private var walks = Index(), trees = Index(), walls = Index(), occupied = Index(), steps = Index()
    private var groves = Set<Int>(), parterres = Set<Int>()
    private var lines: [Int: [Line]] = [:]
    private var pools: [Part: [V2]] = [:]
    private var gates = 0, ends = 0
    private(set) var flights: [GardenSteps] = []
    private static let centre = V2(1359.6, 1032.3)
    private static let stone = V3(0.79, 0.74, 0.63), iron = V3(0.018, 0.031, 0.025), gold = V3(0.86, 0.53, 0.12)
    private static let green = V3(0.024, 0.096, 0.059)
    private static let roundHouses: Set<Int> = [82712, 37388, 1622]
    static func replaces(_ h: PlanHouse) -> Bool { roundHouses.contains(h.id) && region(TownMend.m(h.rings[0][0])) }
    private static func region(_ p: V2) -> Bool {
        p.x > 1005 && p.x < 1592 && p.y > 775 && p.y < 1352
    }
    private static func key(_ p: V2) -> Int { PlanFile.key(Int(p.x / 256), Int(p.y / 256)) }
    private static func perimeter(_ l: PlanLine) -> Bool {
        guard l.kind == .fence, let a = l.p.first, let b = l.p.last else { return false }
        let p = (TownMend.m(a) + TownMend.m(b)) / 2
        return region(p) && (p.x > 1080 || p.y > 810) && (p.y < 1320 || p.x > 1390)
    }
    private func add(
        _ part: Part, _ p: V2, _ y: Float, _ yaw: Float = 0, _ size: V3 = V3(repeating: 1),
        _ tint: V3 = V3(repeating: 1), rise: Float = 0, tilt: Float = 0
    ) {
        pieces[Self.key(p), default: []].append(Piece(part: part, p: p, y: y, yaw: yaw, size: size, tint: tint, rise: rise, tilt: tilt))
    }
    private func span(_ part: Part, _ a: V2, _ b: V2, _ y: Float, _ h: Float, unit: Float = 1, tint: V3 = V3(repeating: 1)) {
        let d = b - a
        if len(d) < 0.015 { return }
        add(part, (a + b) / 2, (y + h) / 2, atan2(-d.y, d.x), V3(len(d) / unit, 1, 1), tint, rise: (h - y) / unit)
    }

    init?(_ town: Town, _ world: World) {
        let tiles = town.ready.sorted { $0.key < $1.key }.map(\.value).filter { (3...6).contains($0.x) && (3...5).contains($0.z) }
        guard Self.available, tiles.contains(where: { $0.houses.contains { $0.id == 105921 && $0.home && Palace.height($0) != nil } })
        else { return nil }
        var areas: [Int: PlanArea] = [:]
        var rows: [V2] = []
        var rng = RNG(1849)
        var trim = RNG(959)
        var grid = Index()
        for t in tiles {
            for i in t.items where i.kind == .tree && i.id < TownRim.id && i.sort & PlanItem.invented != 0 {
                let p = TownMend.m(i.p)
                if Self.region(p) { grid.add(p, p, 1) }
            }
        }
        for t in tiles {
            for a in t.areas where a.id < TownRim.id && [.lawn, .water, .hedge, .stairs].contains(a.kind) { areas[a.id] = a }
            for h in t.houses where h.home {
                guard Self.region(TownMend.m(h.rings[0][0])) else { continue }
                let ring = h.rings[0].map(TownMend.m)
                for i in ring.indices { walls.add(ring[i], ring[(i + 1) % ring.count], 2) }
                if Self.replaces(h) {
                    let p = polyCentroid(ring)
                    let r = sqrt(abs(polyArea(ring)) / Float.pi)
                    let s = h.id == 82712 ? r / 7.6 : r / 3
                    add(h.id == 82712 ? .bandstand : .kiosk, p, Float(h.base) / 100, -0.05, V3(s, 1, s))
                }
                if Palace.height(h) != nil {
                    Palace.bays(h, TownMend.m) { p, y, yaw, scale in
                        let garden = h.id == 105921 && p.y > 911 && abs(yaw) < 0.15
                        self.add(garden ? .frontage : .bay, p, y, yaw, scale)
                        if garden && [2, 4, 7, 12, 15, 18, 20].contains(Int((p.x - 1323) / 4)) {
                            self.add(.shutters, p, y + 16.04, yaw, scale)
                        }
                    }
                }
            }
            for i in t.items where i.kind == .tree && i.id < TownRim.id {
                let p = TownMend.m(i.p)
                guard Self.region(p) else { continue }
                trees.add(p, p, 8)
                if i.sort & PlanItem.invented == 0 { continue }
                let y = town.stand(p, 0)
                let yaw = Float(i.turn) * Float.pi / 180
                rows.append(p)
                // Quarter turns exchange the faces without losing the overlap on a 7.8 m grid.
                let turn = yaw + Float(trim.i(4)) * .pi / 2 + trim.r(-0.012, 0.012)
                // Follow the slope along both rows. Keep the trunks vertical on uneven ground.
                var inside = true
                var bend: Float = 0
                func slope(_ axis: V2) -> Float {
                    func height(_ sign: Float) -> Float? {
                        let q = p + axis * (sign * 7.8)
                        let bucket = grid.cells[Int(q.x / 8) * 1024 + Int(q.y / 8)]
                        guard let a = bucket?.first(where: { dist($0.a, q) < 0.32 }) else {
                            inside = false
                            return nil
                        }
                        let h = town.stand(a.a, 0) - y
                        if abs(h) >= 0.32 { inside = false }
                        return h
                    }
                    let a = height(-1), b = height(1)
                    if let a, let b {
                        bend += a + b
                        return (b - a) / 15.6
                    }
                    return ((b ?? 0) - (a ?? 0)) / 7.8
                }
                let d = headingVec(turn)
                let sx = slope(-perp(d)), sz = slope(d)
                let w = trim.r(0.995, 1.018), h = clampf(trim.r(-0.027, 0.027) + bend * 0.018, -0.028, 0.028)
                let size = V3(w, 1 + h, trim.r(0.995, 1.018))
                let tint = mix3(V3(0.77, 0.84, 1.08), V3(1.12, 1.11, 0.93), rng.f()) * rng.r(0.86, 1.12)
                add(inside ? .interior : .chestnut, p, y, turn, size, tint, rise: sx * size.x, tilt: sz * size.z)
                add(.litter, p, y, rng.r(0, 6.28))
            }
        }
        let all = tiles.flatMap(\.lines)
        for l in all where Self.perimeter(l) || l.kind == .parapet && Self.region(TownMend.m(l.p[0])) {
            let r = l.p.map(TownMend.m)
            for i in 0..<(l.closed ? r.count : r.count - 1) {
                let a = r[i], b = r[(i + 1) % r.count]
                walls.add(a, b, 2)
                if l.kind == .fence { fence(a, b, town) }
            }
        }
        for link in town.file.paths {
            let a = TownMend.m(town.file.stops[link.a].p), b = TownMend.m(town.file.stops[link.b].p)
            guard Self.region(a) || Self.region(b) else { continue }
            walks.add(a, b, 3)
            if link.flags & PlanPath.stairs != 0 { steps.add(a, b, 4) }
            if link.flags == PlanPath.gate | PlanPath.yard && link.wide == 220 && dist(a, b) < 1 {
                let p = (a + b) / 2, u = perp(norm(b - a))
                guard p.y < 1325, walls.near(p, 1.9) else { continue }
                gates += 1
                for s in [Float(-1), 1] {
                    let q = p + u * s * 1.57
                    add(.pier, q, town.stand(q, 0), headingOf(norm(b - a)))
                }
            }
        }
        let tips = all.filter { $0.kind == .parapet && !$0.p.isEmpty }.flatMap { [TownMend.m($0.p[0]), TownMend.m($0.p.last!)] }
        for a in areas.values.sorted(by: { $0.id < $1.id }) {
            let r = a.rings[0].map(TownMend.m), c = polyCentroid(r)
            if a.kind == .water && (dist(c, Self.centre) < 5 || dist(c, V2(1487, 906)) < 6) {
                let part: Part = r.count == 8 ? .octagon : .canal
                let ring = r.map { $0 - c }
                pools[part] = part == .canal ? Self.rounded(ring) : ring
                for i in r.indices { walls.add(r[i], r[(i + 1) % r.count], 2) }
                let y = Float(a.y[0][0]) / 100
                add(part, c, y)
                if part == .octagon { add(.jet, c, y) } else { medici(town, y) }
            }
            if a.kind == .hedge && a.level == 1 && r.contains(where: Self.region) { hedge(a, town) }
            if a.kind == .stairs, steps.near(r[0], 4), let run = GardenSteps(a, town, tips) { flights.append(run) }
            if a.kind != .lawn || !Self.region(c) { continue }
            if (1320...1395).contains(c.x) && ((949...985).contains(c.y) || (1077...1130).contains(c.y)) && abs(polyArea(r)) > 500 {
                parterres.insert(a.id)
                parterre(r, town)
            } else {
                // Most lawns are well away from the rows. Skip their polygon tests.
                let lo = r.reduce(r[0]) { simd_min($0, $1) }
                let hi = r.reduce(r[0]) { simd_max($0, $1) }
                if rows.contains(where: { simd_clamp($0, lo, hi) == $0 && polyContains(r, $0) }) { groves.insert(a.id) }
            }
        }
        for l in all where l.kind == .parapet && Self.region(TownMend.m(l.p[0])) { terrace(l, town) }
        for f in flights {
            for s: Float in [-1, 1] {
                let p = f.head + f.across * (s * f.width)
                if !occupied.near(p, 0.65) {
                    add(.urn, p, f.high)
                    occupied.add(p, p, 2)
                }
            }
        }
        for (key, lay) in town.lays {
            let o = V2(Float(lay.x), Float(lay.z)) * 256
            let near = flights.filter { dist($0.head, simd_clamp($0.head, o, o + 256)) < 24 }
            if near.isEmpty { continue }
            let ids = Set(near.map(\.id))
            guard let tile = town.ready[key] else { continue }
            let stairs = Set(tile.areas.indices.filter { ids.contains(tile.areas[$0].id) })
            lay.terrace = { p, h, k, area in
                guard k == .sand || k == .lawn || k == .stairs else { return nil }
                for f in near {
                    if let y = f.level(f.local(p + o), h) { return y }
                }
                if k == .stairs && stairs.contains(area) { return h }
                return nil
            }
        }
        furnish(town, rows, &rng)
        occupied = Index()
        for part in Part.allCases {
            if part == .frontage, let id = models[.bay] {
                // Only the bays facing the basin need to carry their arches across the garden.
                var front = world.models[id]
                front.dist[1] = 405
                front.shade = 0
                models[part] = world.add(front)
            } else if part == .interior, let id = models[.chestnut] {
                // All four neighbours hide the sides. Keep the rim, wood and shaded core.
                var tree = world.models[id]
                for l in 1...2 {
                    let m = Mesh()
                    m.tint = 1
                    Self.crown(m, l, true, inside: true)
                    tree.lods[l] = m.geo()!
                    tree.lods[l].leafy = true
                }
                models[part] = world.add(tree)
            } else if let model = model(part) {
                models[part] = world.add(model)
            }
        }
    }

    /// A run crossing a tile boundary belongs to both collision grids, but its picture has just one owner.
    private func fence(_ a: V2, _ b: V2, _ town: Town) {
        let n = max(1, Int((dist(a, b) / 2).rounded()))
        for i in 0..<n {
            let p = mix2(a, b, Float(i) / Float(n)), q = mix2(a, b, Float(i + 1) / Float(n))
            span(.rail, p, q, town.stand(p, 0), town.stand(q, 0), unit: 2)
            let lo = simd_min(p, q) - 4, hi = simd_max(p, q) + 4
            for z in Int(lo.y / 256)...Int(hi.y / 256) {
                for x in Int(lo.x / 256)...Int(hi.x / 256) { lines[PlanFile.key(x, z), default: []].append(Line(a: p, b: q)) }
            }
        }
    }

    func install(_ t: PlanTile, _ ground: TileGround, _ kit: TownKit, _ placed: inout [Placed]) -> PlanTile {
        let k = PlanFile.key(t.x, t.z)
        guard pieces[k] != nil || lines[k] != nil else { return t }
        let o = TownMend.m(t.lo)
        var local = t
        local.lines.removeAll(where: Self.perimeter)
        local.items.removeAll { i in
            guard i.kind == .tree && i.sort & PlanItem.invented != 0 && Self.region(TownMend.m(i.p)) else { return false }
            ground.post(TownMend.m(i.p) - o, clampf(Float(i.wide) / 200, 0.10, 0.45))
            return true
        }
        for l in lines[k] ?? [] {
            let a = l.a - o, b = l.b - o
            let top = ground.lay.stand((a + b) / 2)?.0 ?? ground.lay.stand(a)?.0 ?? ground.lay.stand(b)?.0
            if let h = top { ground.line(a, b, h + 1.7) }
        }
        for q in pieces[k] ?? [] {
            guard let id = models[q.part] else { continue }
            let p = v3(q.p - o, q.y)
            var inst = SInst.at(p, yaw: q.yaw, scale: q.size, tint: q.tint, seed: abs(sin(q.p.x + q.p.y)) * 0.98)
            inst.r1.x = q.rise
            inst.r1.z = q.tilt
            if q.part == .litter || q.part == .armchair || q.part == .recliner {
                func slope(_ v: V2) -> Float {
                    let a = q.p - o
                    let u = ground.lay.stand(a + v * 0.44)?.0 ?? q.y
                    let b = ground.lay.stand(a - v * 0.44)?.0 ?? q.y
                    return (u - b) / 0.88
                }
                let d = headingVec(q.yaw)
                inst.r1.x = slope(-perp(d))
                inst.r1.z = slope(d)
            }
            let r = kit.radius[id] * max(q.size.max(), 1 + abs(q.rise))
            placed.append(Placed(model: id, inst: inst, p: p, r: r))
        }
        return local
    }

    func surface(_ a: PlanArea, _ m: M) -> (M, V3) {
        guard a.kind == .lawn || a.kind == .sand || a.kind == .sport else { return (m, V3(repeating: 1)) }
        if groves.contains(a.id) { return (.gravel, V3(0.875, 0.90, 0.91)) }
        if parterres.contains(a.id) { return (.grass, V3(0.78, 1, 0.79)) }
        guard let p = a.rings.first?.first, Self.region(TownMend.m(p)) else { return (m, V3(repeating: 1)) }
        if a.kind == .sand { return (.gravel, V3(0.94, 0.99, 1)) }
        if a.kind == .sport { return (.sand, V3(0.82, 0.37, 0.23)) }
        return (m, V3(repeating: 1))
    }

    func worn(_ p: V2, _ tint: V3) -> V3 {
        guard tint.x < 0.9, let bucket = walks.cells[Int(p.x / 8) * 1024 + Int(p.y / 8)] else { return tint }
        let distance = bucket.reduce(Float(3)) { min($0, $1.distance(p)) }
        return mix3(tint, V3(0.93, 0.97, 1), smooth(2.75, 0.55, distance))
    }

    // The sand lip follows the lawn triangle, including the little banks on slopes.
    func wear(_ m: Mesh, _ l: TownLay.Layer, _ t: Int, _ e: Int, _ area: PlanArea) {
        guard let point = area.rings.first?.first, Self.region(TownMend.m(point)) else { return }
        let a = l.p(t, e), b = l.p(t, (e + 1) % 3), c = l.p(t, (e + 2) % 3)
        let u = norm(b - a), n = perp(u), length = dist(a, b)
        guard length > 0.12 else { return }
        let up = V3(0, 1, 0)
        if !groves.contains(area.id) {
            let f = min(0.71, 0.145 / max(0.001, simd_dot(c - a, n)))
            func p(_ v: V2) -> V3 { v3(v, l.level(l.y, t, v) + 0.005) }
            m.dirt = 1
            m.quad(p(a), p(b), p(mix2(b, c, f)), p(mix2(a, c, f)), .gravel, V3(0.94, 0.99, 1), n: up)
            m.dirt = 0
            let x = p(a), y = p(b), w = v3(n * 0.012, 0), h = up * 0.042
            m.quad(x, y, y + h, x + h, .iron, Self.iron, n: v3(-n, 0))
            m.quad(x + h, y + h, y + w + h, x + w + h, .iron, Self.iron * 1.8, n: up)
            m.quad(y + w, x + w, x + w + h, y + w + h, .iron, Self.iron, n: v3(n, 0))
        }
        let other = Int(l.nb[t * 3 + e])
        guard other >= 0 else { return }
        var rng = RNG(UInt64(truncatingIfNeeded: area.id) &+ UInt64(abs(a.x * 991 + a.y * 103)))
        func onSand(_ v: V2, _ h: Float) -> V3 { v3(v, l.level(l.y, other, v) + h) }
        // Wind packs the fallen leaves in pockets.
        for _ in 0..<min(7, Int(length / 3 + rng.f())) {
            let q = mix2(a, b, rng.r(0.08, 0.92))
            for _ in 0..<rng.i(5) {
                let p = q + u * rng.r(-0.38, 0.38) - n * rng.r(0.023, 0.34)
                if l.find(p) != other { continue }
                let x = headingVec(rng.r(0, 6.28)) * rng.r(0.038, 0.088)
                let v = perp(x)
                let cell: Float = rng.chance(0.5) ? 0.004 : 0.504
                m.quad(
                    onSand(p - x - v, 0.009), onSand(p + x - v, 0.012), onSand(p + x + v, 0.016), onSand(p - x + v, 0.011),
                    .palmate, V3(1, rng.r(0.32, 0.65), 0.26), uv: (V2(cell, 1), V2(cell + 0.492, 1), V2(cell + 0.492, 0), V2(cell, 0)),
                    n: up)
            }
        }
        if !rng.chance(min(0.73, length / 31)) { return }
        let q = mix2(a, b, rng.r(0.22, 0.78)) - n * 0.39
        let x = u * 0.23, z = n * 0.145
        guard [q - x - z, q + x - z, q + x + z, q - x + z].allSatisfy({ l.find($0) == other }) else { return }
        func grate(_ p: V2, _ w: V2, _ d: V2, _ h: Float, _ col: V3) {
            m.quad(onSand(p - w - d, h), onSand(p + w - d, h), onSand(p + w + d, h), onSand(p - w + d, h), .iron, col, n: up)
        }
        grate(q, x, z, 0.006, V3(0.012, 0.01, 0.009))
        let metal = V3(0.095, 0.084, 0.067)
        for i in -5...5 { grate(q + u * (0.043 * Float(i)), u * 0.012, z, 0.012, metal) }
        for i: Float in [-1, 0, 1] { grate(q + n * (0.13 * i), x, n * 0.014, 0.014, metal) }
    }

    private func medici(_ t: Town, _ y: Float) {
        let d = norm(V2(1, 0.045)), n = perp(d)
        let c = V2(1485.1, 905.76)
        add(.grotto, c + d * 27.45, y, headingOf(-d))
        for x: Float in [-15.3, 4.1, 22.9] {
            let p = c + d * x + n * (x == 4.1 ? 6.7 : -6.7)
            add(.lamp, p, t.stand(p, 0))
            occupied.add(p, p, 2)
        }
        for side in [Float(-1), 1] {
            for i in -3...3 {
                let p = c + d * Float(i) * 7.3 + n * side * (i == -3 ? 6.7 : i == -2 ? 5.92 : 4.72)
                add(.urn, p, t.stand(p, 0), 0, V3(repeating: 0.83))
                occupied.add(p, p, 2)
            }
        }
    }

    private func parterre(_ r: [V2], _ t: Town) {
        var rng = RNG(331)
        for i in r.indices {
            let a = r[i], b = r[(i + 1) % r.count], u = norm(b - a), n = perp(u)
            let count = max(1, Int((dist(a, b) / 1.8).rounded()))
            for j in 0..<count {
                let p = mix2(a, b, Float(j) / Float(count)), q = mix2(a, b, Float(j + 1) / Float(count))
                span(.hoop, p, q, t.stand(p, 0), t.stand(q, 0), unit: 1.8)
                let x = p + n * 0.83, z = q + n * 0.83
                let c = [V3(1, 0.46, 0.51), V3(1, 0.91, 0.56), V3(0.71, 0.62, 1)][(j / 3 + i) % 3]
                span(.flowers, x, z, t.stand(x, 0), t.stand(z, 0), unit: 1.8, tint: c * rng.r(0.92, 1.05))
                walls.add(x, z, 2)
            }
            if dist(a, b) > 10 {
                let p = (a + b) / 2 + n * 0.27
                add(.label, p, t.stand(p, 0), headingOf(-n))
            }
        }
    }

    private func clear(_ t: Town, _ p: V2, _ r: Float) -> Bool {
        guard !walks.near(p, r + 1.41), !walls.near(p, r + 0.31), !trees.near(p, r + 0.34), !occupied.near(p, r + 0.64) else {
            return false
        }
        let y = t.stand(p, 0)
        for i in 0...8 {
            let q = i == 8 ? p : p + headingVec(Float(i) * Float.pi / 4) * r
            guard let g = t.what(q), g == .lawn || g == .sand, abs(t.stand(q, 0) - y) < 0.13 else { return false }
        }
        return true
    }

    private func terrace(_ l: PlanLine, _ t: Town) {
        let r = l.p.map(TownMend.m)
        var travel: Float = 0, next: Float = 7
        var last = 0
        for i in 1..<r.count {
            let p = r[last], q = r[i]
            if i + 1 < r.count && dist(p, q) < 2.4 && simd_dot(norm(q - p), norm(r[i + 1] - q)) > 0.998 { continue }
            let x = max(t.stand(p, 0), Float(l.y[last]) / 100 - 0.22)
            let y = max(t.stand(q, 0), Float(l.y[i]) / 100 - 0.22)
            span(.terrace, p, q, x, y, unit: 2.7)
            if last == 0 || i == r.count - 1 {
                let a = last == 0 ? p : q
                if !steps.near(a, 3.45) && !occupied.near(a, 1) {
                    add(.urn, a, last == 0 ? x : y)
                    occupied.add(a, a, 2)
                }
            }
            last = i
            travel += dist(p, q)
            if travel < next || l.step < 60 { continue }
            let out = -perp(norm(q - p))
            for offset: Float in [1.55, 2.4, 3.35] {
                let c = q + out * offset
                if !clear(t, c, 0.95) { continue }
                let pose = Int(c.x + c.y) % 3
                add([.queen, .book, .mantle][pose], c, t.stand(c, 0), headingOf(-out))
                occupied.add(c, c, 2.5)
                next = travel + 22
                break
            }
        }
    }

    /// Nobody should lose the way after dark: a lamp beside every path that has none within thirty metres.
    private func light(_ t: Town) {
        var lamps = pieces.values.flatMap { $0 }.filter { $0.part == .lamp }.map(\.p)
        for link in t.file.paths where link.flags & (PlanPath.stairs | PlanPath.door | PlanPath.crossing) == 0 {
            let a = TownMend.m(t.file.stops[link.a].p), b = TownMend.m(t.file.stops[link.b].p)
            guard Self.region(a) && Self.region(b) && dist(a, b) > 0.5 else { continue }
            let u = norm(b - a), n = perp(u)
            for travel in stride(from: Float(0), through: dist(a, b), by: 3) {
                let c = a + u * travel
                if lamps.contains(where: { dist($0, c) < 30 }) { continue }
                // At the edge of a wide avenue rather than in the middle, out of reach of the shoots if there is room.
                let places = stride(from: Float(8), through: 2, by: -0.5).flatMap { [c + n * $0, c - n * $0] }
                    .filter { [.sand, .lawn].contains(t.what($0)) && clear(t, $0, 0.49) }
                if let p = places.first(where: { !trees.near($0, 4.5) }) ?? places.first(where: { !trees.near($0, 2.8) }) {
                    add(.lamp, p, t.stand(p, 0))
                    occupied.add(p, p, 2)
                    lamps.append(p)
                }
            }
        }
    }

    private func furnish(_ t: Town, _ rows: [V2], _ rng: inout RNG) {
        let play = [V2(1111, 1057), V2(1177, 1060), V2(1176, 1087), V2(1110, 1084)]
        for i in play.indices {
            let a = play[i], b = play[(i + 1) % 4], count = Int(dist(a, b) / 2)
            for j in 0..<count {
                let p = mix2(a, b, Float(j) / Float(count)), q = mix2(a, b, Float(j + 1) / Float(count))
                if walks.near((p + q) / 2, 2.2) || trees.near((p + q) / 2, 1.3) || (i == 0 && abs(j - count / 2) < 2) { continue }
                span(.playground, p, q, t.stand(p, 0), t.stand(q, 0), unit: 2)
                walls.add(p, q, 2)
            }
        }
        for i in 0..<64 {
            let a = Float(i) * Float.pi / 32, d = headingVec(a)
            let p = Self.centre + d * V2(67, 83)
            for (part, offset) in [(Part.lamp, Float(0)), (.bench, 2.8), (.bin, 4.8)] {
                if i % 3 != 0 && part != .bench { continue }
                let q = p + perp(d) * offset
                if !clear(t, q, part == .bench ? 1.1 : 0.49) { continue }
                add(part, q, t.stand(q, 0), headingOf(-d))
                occupied.add(q, q, 2)
            }
        }
        // The southern walk runs between two double rows. Keep the lamps clear of the low shoots.
        for side: Float in [-1, 1] {
            for i in 0..<4 {
                let z = Float(1284 - i * 26)
                let p = V2(1345.1 + (1286 - z) * 0.048 + side * 9.18, z)
                if clear(t, p, 0.49) {
                    add(.lamp, p, t.stand(p, 0))
                    occupied.add(p, p, 2)
                }
            }
        }
        light(t)
        guard !rows.isEmpty else { return }
        for attempt in 0..<650 where seats.count < 250 {
            let sand = seats.count < 160 && attempt < 420
            let d = headingVec(rng.r(0, 6.283))
            let rim = sand && attempt < 18
            let p: V2
            if rim, let pool = pools[.octagon] {
                let j = (attempt * 3) % pool.count
                let a = pool[j], b = pool[(j + 1) % pool.count]
                let outward = -perp(norm(b - a))
                p = Self.centre + mix2(a, b, rng.r(0.2, 0.8)) + outward * rng.r(1.93, 2.83)
            } else {
                p = sand ? Self.centre + d * V2(27, 31) * rng.r(1.02, 1.42) : rng.pick(rows) + d * 2.5
            }
            if !sand && (t.what(p) != .lawn || polyContains(play, p)) { continue }
            let view = sand ? norm(Self.centre - p) : d
            let circle = !rim && rng.chance(0.57)
            let n = rim ? 1 + rng.i(2) : circle ? 3 + rng.i(2) : 1 + rng.i(3)
            let phase = rng.r(-0.89, 0.89)
            for j in 0..<n where seats.count < 250 {
                let s = Float(j) - Float(n - 1) / 2
                let angle = phase + 2 * .pi * Float(j) / Float(n)
                let away = headingVec(angle + rng.r(-0.12, 0.12))
                let offset = circle ? away * rng.r(1.12, 1.46) : perp(view) * (s * 1.59) + view * rng.r(-0.58, 0.58)
                let q = p + offset
                if sand && t.what(q) != .sand || !clear(t, q, 0.72) { continue }
                let yaw = headingOf(circle ? -away : view) + rng.r(-0.52, 0.52) + (circle ? 0 : phase + s * 0.47)
                let low = rng.chance(0.45), y = t.stand(q, 0)
                add(low ? .recliner : .armchair, q, y, yaw, V3(repeating: 1), V3(repeating: rng.r(0.85, 1.08)))
                seats.append(Seat(place: q, heading: yaw, height: y + (low ? 0.355 : 0.445)))
                if !low { upright[TownPaths.key(q), default: []].append(seats[seats.count - 1]) }
                occupied.add(q, q, 2)
            }
        }
    }

    // Short closed sections follow the bends. The level-one rows leave the pavement clear.
    private func hedge(_ a: PlanArea, _ town: Town) {
        let r = a.rings[0].map(TownMend.m)
        let i = r.indices.max { dist(r[$0], r[($0 + 1) % r.count]) < dist(r[$1], r[($1 + 1) % r.count]) }!
        let u = norm(r[(i + 1) % r.count] - r[i]), v = perp(u)
        let s = r.map { V2(simd_dot($0, u), simd_dot($0, v)) }
        let lo = s.map(\.x).min()!, hi = s.map(\.x).max()!
        let count = max(1, Int((hi - lo) / 3)), w = (hi - lo) / Float(count)
        var trim = RNG(UInt64(a.id))
        for j in 0..<count {
            let x = lo + (Float(j) + 0.5) * w
            var cuts: [Float] = []
            for k in s.indices {
                let p = s[k], q = s[(k + 1) % s.count]
                if (p.x > x) != (q.x > x) { cuts.append(mix(p.y, q.y, (x - p.x) / (q.x - p.x))) }
            }
            cuts.sort()
            for k in stride(from: 1, to: cuts.count, by: 2) {
                let p = u * x + v * ((cuts[k] + cuts[k - 1]) / 2)
                let width = max(0.4, cuts[k] - cuts[k - 1])
                let size = V3((w + trim.r(0.28, 0.4)) / 3, trim.r(0.988, 1.012), width / 5)
                let turn = headingOf(v) + trim.r(-0.017, 0.017) + (j % 2 == 0 ? 0 : .pi)
                add(.hedge, p, town.stand(p, 0), turn, size, V3(repeating: trim.r(0.92, 1.05)))
                ends += 2
            }
        }
    }

    private func model(_ part: Part) -> Model? {
        func make(_ d: [Float], _ shadow: Float, _ f: (Mesh, Int) -> Void) -> Model {
            let g = d.indices.map { i -> Geo in
                let m = Mesh()
                m.tint = 1
                f(m, i)
                return m.geo()!
            }
            return Model(lods: g, dist: d, shadow: shadow, trace: shadow > 0 ? g.last : nil, shade: 1)
        }
        switch part {
        case .interior, .frontage: return nil
        case .chestnut, .hedge:
            var model = make([20, 57, 390], 125) { Self.crown($0, $1, part == .chestnut) }
            for g in model.lods { g.leafy = true }
            model.soft = 0.16
            model.shade = 0
            model.cast = 1
            let trace = Mesh()
            Self.crown(trace, 2, part == .chestnut, trace: true)
            model.trace = trace.geo()
            return model
        case .litter: return make([15], 0) { m, _ in Self.litter(m) }
        case .hoop, .flowers, .label:
            return make(part == .flowers ? [15, 41, 146] : [12, 30, 59], 0) { Self.bed($0, $1, part) }
        case .rail, .playground: return make([13, 47, 205], 38) { Self.rail($0, $1, part == .rail) }
        case .terrace: return make([17, 61, 245], 62, Self.balustrade)
        case .pier, .urn, .lamp: return make([18, 60, 170], 54) { Self.pier($0, $1, part) }
        case .queen, .mantle, .book: return make([21, 66, 220], 73) { Self.queen($0, $1, part) }
        case .armchair, .recliner: return make([12, 35, 83], 27) { Self.chair($0, $1, part == .recliner) }
        case .octagon, .canal:
            guard let ring = pools[part] else { return nil }
            return make([95, 285], 55) { Self.rim($0, $1, ring) }
        case .jet: return make([62, 165], 0, Self.jet)
        case .grotto: return make([34, 90, 250], 106, Self.grotto)
        case .bandstand, .kiosk: return make([25, 80, 270], 95) { Self.shelter($0, $1, part == .bandstand) }
        case .bench, .bin: return make([12, 32, 90], 24) { Self.furniture($0, $1, part == .bin) }
        case .bay:
            var model = make([38, 88, 565], 48, Palace.bay)
            model.soft = 0.16
            return model
        case .shutters:
            var model = make([40, 132, 415], 0, Palace.shutters)
            model.soft = 0.15
            return model
        }
    }

    // MARK: planting
    private static func spray(_ m: Mesh, _ p: V3, _ x: V3, _ y: V3, _ k: Int, _ tint: V3) {
        func uv(_ a: Float, _ b: Float) -> V2 { Foliage.cardUV(1, true, k % 8, V2(a, b)) }
        m.wind = 0.13
        m.quad(
            p - x - y, p + x - y, p + x + y, p - x + y, .foliage, tint,
            uv: (uv(-1.14, -0.11), uv(1.14, -0.11), uv(1.14, 2.16), uv(-1.14, 2.16)))
        m.wind = 0
    }

    private static func wood(_ m: Mesh, _ l: Int, _ trace: Bool) {
        let up = V3(0, 1, 0), bark = V3(0.88, 0.91, 0.94)
        m.tint = 0
        m.dirt = 1
        let profile = [V2(0.37, -0.18), V2(0.24, 0.42), V2(0.19, 2.8), V2(0.12, 4.1), V2(0.024, 6.1)]
        m.lathe(.zero, l == 2 ? [V2(0.22, -0.2), V2(0.042, 6.1)] : profile, [12, 6, 3][l], .chestnutBark, bark)
        // One turn is about 1.32 m at shoulder height. The weathering byte carries bark age.
        for i in m.v.indices {
            m.v[i].v = -m.v[i].py / 1.32
            m.v[i].dirt = smooth(5.4, 3.1, m.v[i].py)
        }
        var buds = RNG(643)
        // Nest each tip in leaves, even where the underside lets light through.
        func cluster(_ tip: V3, _ joint: V3, _ across: V3) {
            if trace || l == 2 { return }
            let root = mix3(tip, joint, 0.46)
            let out = simd_cross(up, across)
            m.tint = 1
            m.dirt = 0
            m.wind = 0.13
            m.ao = 0.52
            let tint = V3(0.39, 0.49, 0.63)
            m.card(tip - up * 0.016, across * 0.71, (out + up * 0.18) * 0.7, .clipped, (0, 0, 1, 1), tint)
            spray(m, root, across * 0.72, (up - out * 0.6) * 0.65, buds.i(8), tint)
            if l == 0 {
                twig(m, root, -across, up, out, tint, &buds)
                twig(m, tip, across, up, out, tint, &buds)
            }
            m.tint = 0
            m.ao = 1
            m.wind = 0
        }
        func branch(_ path: [V3], _ radius: Float, _ seg: Int) {
            let across = simd_normalize(simd_cross(path.last! - path[0], up))
            var length: Float = 0
            for (i, p) in path.enumerated() {
                if i > 0 { length += simd_distance(path[i - 1], p) }
                let axis = simd_normalize(path[min(i + 1, path.count - 1)] - path[max(i - 1, 0)])
                let x = simd_normalize(simd_cross(axis, across))
                let z = simd_cross(x, axis)
                let f = Float(i) / Float(path.count - 1)
                let r = radius * (1 - f) + 0.005 * f
                m.dirt = smooth(0.024, 0.135, r)
                for j in 0...seg {
                    let t = Float(j) / Float(seg)
                    let n = x * cos(2 * .pi * t) + z * sin(2 * .pi * t)
                    let uv = V2(t * radius * 3.6, -length / 1.32)
                    let a = m.add(p + n * r, n, uv, bark)
                    if i > 0 && j > 0 {
                        let b = a - UInt32(seg + 1)
                        m.tri(b - 1, a - 1, a, .chestnutBark)
                        m.tri(b - 1, a, b, .chestnutBark)
                    }
                }
            }
            cluster(path.last!, path[path.count - 2], across)
        }
        cluster(up * 6.1, up * 4.1, V3(1, 0, 0))
        var rng = RNG(298)
        for i in 0..<[8, 6, 3][l] {
            let u = v3(headingVec(Float(i) * 2.4 + rng.r(-0.19, 0.19)), 0), v = simd_cross(u, up)
            let tier = Float(i % 3)
            let a = up * (2.88 + 0.54 * tier + rng.r(-0.11, 0.11))
            let reach = rng.r(2.43, 2.93) - tier * 0.38
            let bend = v * rng.r(-0.55, 0.55)
            let b = a + u * (reach * 0.2) + up * 0.45
            let c = a + u * (reach * 0.48) + up * (1.24 - 0.11 * tier) + bend * 0.25
            let d = u * (reach * 0.8) + up * (4.98 + 0.2 * tier) + bend
            let end = u * reach + up * rng.r(5.86, 6.34) + bend * 0.74
            let radius = 0.126 - 0.018 * tier
            if l == 2 {
                branch([a, end], radius, 3)
                continue
            }
            branch(l == 0 ? [a, b, c, d, end] : [a, c, d, end], radius, l == 0 ? 7 : 4)
            let side = i % 2 == 0 ? v : -v
            let fork = c + side * 0.58 + up * 0.53
            let tip = c + side * 1.31 + up * (5.74 - c.y) + u * 0.46
            branch([c, fork, tip], radius * 0.46, l == 0 ? 5 : 3)
            if l == 0 {
                branch([fork, fork - u * 0.39 + up * (5.56 - fork.y)], 0.028, 3)
                branch([c, d - side * 0.67, d - side * 1.05 + up * 1.1], 0.041, 4)
            }
        }
        m.tint = 1
        m.dirt = 0
    }

    // Opposite pairs of leaves on a twig. The base stays inside the older shoots.
    private static func twig(_ m: Mesh, _ root: V3, _ n: V3, _ u: V3, _ v: V3, _ tint: V3, _ rng: inout RNG) {
        let angle = rng.r(0, 6.283)
        let side = u * cos(angle) + v * sin(angle), along = simd_cross(n, side)
        let axis = simd_normalize(n + along * rng.r(0.36, 1.55))
        let end = root + axis * rng.r(0.26, 0.49)
        let w = side * 0.005
        m.wind = 0.27
        m.quad(root - w, root + w, end + w * 0.4, end - w * 0.4, .chestnutBark, V3(0.62, 0.48, 0.32))
        for j in 0..<4 {
            let sign: Float = j % 2 == 0 ? 1 : -1
            let base = j < 2 ? mix3(root, end, 0.61) : end
            let dir = simd_normalize(side * sign + axis * rng.r(0.12, 0.8) + along * rng.r(-0.9, 0.9))
            let x = simd_normalize(simd_cross(dir, n + along * rng.r(-0.83, 0.83)))
            let size = rng.r(0.179, 0.221), width = x * (size * 0.5)
            let tip = base + dir * size
            let cell: Float = rng.chance(0.5) ? 0 : 0.5
            let c = rng.chance(0.0018) ? V3(1, 0.18, 0.072) : tint * rng.r(0.72, 1.25)
            m.wind = j < 2 ? 0.29 : 0.39
            m.ao = j < 2 ? 0.62 : 0.84
            m.quad(
                base - width, base + width, tip + width, tip - width, .palmate, c * 0.74,
                uv: (V2(cell + 0.004, 1), V2(cell + 0.496, 1), V2(cell + 0.496, 0), V2(cell + 0.004, 0)), col2: c)
        }
    }

    private static func crown(_ m: Mesh, _ l: Int, _ tree: Bool, trace: Bool = false, inside: Bool = false) {
        let w: Float = tree ? 3.99 : 1.5, d: Float = tree ? 3.99 : 2.5
        let top: Float = tree ? 13.8 : 9.1, low: Float = tree ? 4.51 : 4.1
        let half = V3(w, (top - low) / 2, d), centre = V3(0, (low + top) / 2, 0)
        let up = V3(0, 1, 0)
        if tree { wood(m, l, trace) }
        if trace { m.tint = 0 }
        let x = V3(1, 0, 0), z = V3(0, 0, 1)
        for (face, n) in [x, -x, z, -z, up, -up].enumerated() {
            let u = n.y == 0 ? simd_cross(up, n) : x, v = simd_cross(n, u)
            let a = abs(simd_dot(u, half)), b = abs(simd_dot(v, half))
            let bottom = n.y < 0
            var rng = RNG(UInt64(2347 + face * 313))
            // Bow the centre of each side and draw the shoulders in towards the next tree.
            let phase = Float(face) * 2.38
            func surface(_ h: Float, _ k: Float) -> V3 {
                let q = n * half + u * h + v * k
                let f = q / half
                let r = f * f
                let wave = sin(h * 1.42 + k * 0.73 + phase) * cos(k * 1.64 - h * 0.56)
                if !tree { return q + n * (0.13 * wave) }
                // Shoulders fall away above. Below, the rim hangs lower than the middle.
                let y: Float = f.y > 0 ? 0.18 : -0.062
                let breadth = 1.075 - 0.17 * r.y
                let scale = V3(breadth - 0.19 * r.z, 1 - y * (r.x + r.z), breadth - 0.19 * r.x)
                return q * scale + n * (0.29 * wave)
            }
            func layer(_ nx: Int, _ ny: Int, inner: Bool, shoot: Bool = false) {
                let dx = 2 * a / Float(nx), dy = 2 * b / Float(ny)
                let side = sqrt(dx * dy) * (inner ? 0.466 : bottom ? 0.574 : 0.608)
                for i in 0..<nx {
                    for j in 0..<ny {
                        let jitter: Float = shoot ? 0.4 : 0.085
                        let h = (Float(i) + 0.5 + rng.r(-jitter, jitter)) * dx - a
                        // Neighbouring columns are set off by half a patch, or their seams join into one dark band.
                        let set: Float = shoot || ny < 3 ? 0 : i % 2 == 0 ? 0.25 : -0.25
                        let k = (Float(j) + 0.5 + set + rng.r(-jitter, jitter)) * dy - b
                        let depth: Float = inner ? rng.r(-1.35, -1.04) : shoot ? rng.r(-0.36, -0.02) : rng.r(-0.29, -0.064)
                        let centrePoint = surface(h, k) + n * depth
                        // Rotate square patches in the tangent plane. Stretching a patch stretches every leaf.
                        let slope: Float = tree && !inner ? (bottom ? 0.13 : n.y > 0 ? 0.41 : 0.33) : 0.05
                        let lean: Float = shoot ? 0.41 : 0.1
                        var du = h / a * slope + rng.r(-lean, lean)
                        var dv = k / b * slope + rng.r(-lean, lean)
                        if shoot {
                            // Every other shoot looks up the avenue, the next one down it: from anywhere, some face the eye.
                            let turn = rng.r(0.85, 1.7) * ((i + j) % 2 == 0 ? 1 : -1)
                            if bottom && i % 2 == 0 { dv += turn } else { du += turn }
                        }
                        let normal = simd_normalize(n + u * du + v * dv)
                        let angle = shoot ? rng.r(0, 6.283) : rng.r(-0.23, 0.23)
                        let right = simd_normalize(simd_cross(v * cos(angle) - u * sin(angle), normal))
                        let axis = simd_cross(normal, right)
                        let size = shoot ? rng.r(0.58, 0.8) : side
                        let cell = rng.i(8), flip = rng.chance(0.5), swap = rng.chance(0.5)
                        let tone = rng.r(0.77, 1.12) * (inner ? 0.53 : shoot ? 0.84 : 1.08)
                        let base = UInt32(m.v.count)
                        let mat: M = trace ? .flat : shoot ? .foliage : .clipped
                        for t in [V2(-1, -1), V2(1, -1), V2(1, 1), V2(-1, 1)] {
                            let delta = right * t.x + axis * t.y
                            let p = centrePoint + delta * size
                            let sun = clampf((p.y + half.y) / (top - low), 0, 1)
                            let edge = abs(simd_dot(p, u)) / a
                            let seam = n.y == 0 ? smooth(0.56, 1, edge) : 0
                            let curl = simd_normalize(normal + delta * (shoot ? 0.42 : 0.28))
                            let light = tone * (1 - 0.52 * seam)
                            let col = mix3(V3(0.45, 0.56, 0.80), V3(0.83, 0.81, 0.98), sqrt(sun)) * light
                            let uv: V2
                            if trace {
                                uv = V2(repeating: 5000) + V2(h, k) + t
                            } else if shoot {
                                uv = Foliage.cardUV(1, true, cell, t * 1.14 + V2(0, 1.03))
                            } else {
                                let q = V2(flip ? -t.x : t.x, t.y)
                                uv = (swap ? V2(q.y, q.x) : q) * 0.497 + 0.5
                            }
                            m.ao = (inner ? 0.36 : 0.68) + sun * 0.27 - seam * 0.15
                            m.wind = trace ? 0 : shoot ? (t.y > 0 ? 0.41 : 0.17) : 0.19
                            // The solid proxy averages gaps, wood and foliage for bounced light.
                            let bounce = mix3(V3(0.066, 0.079, 0.075), V3(0.072, 0.099, 0.062), sun)
                            _ = m.add(centre + p, curl, uv, trace ? bounce * tone : col)
                        }
                        m.tri(base, base + 1, base + 2, mat)
                        m.tri(base, base + 2, base + 3, mat)
                    }
                }
            }
            if n.y == 0 && !trace { layer(tree || a > 2 ? 2 : 1, 2, inner: true) }
            if inside && n.y == 0 { continue }
            let nx = tree ? (n.y > 0 ? 3 : 4) : (a > 2 ? 3 : 2)
            layer(nx, tree ? nx : 3, inner: false)
            if trace { continue }
            if l < 2 && n.y <= 0 {
                let pitch: Float = 1.12
                layer(Int(ceil(2 * a / pitch)), Int(ceil(2 * b / pitch)), inner: false, shoot: true)
            }
            if n.y == 0 {
                // Keep the same hanging shoots and sparse tips through the last fade.
                var fringe = RNG(UInt64(face + 640))
                let count = tree ? 6 : 4
                for i in 0..<count {
                    let h = a * (2 * (Float(i) + fringe.r(0.16, 0.84)) / Float(count) - 1)
                    let sign: Float = i % 2 == 0 ? 1 : -1
                    let reach = sign > 0 ? fringe.r(0.08, 0.33) : fringe.r(0.2, 0.6)
                    let p = centre + surface(h, sign * b) + v * (sign * (reach - 0.45))
                    m.ao = sign > 0 ? 0.83 : 0.61
                    let tint = sign > 0 ? V3(0.71, 0.74, 0.93) : V3(0.36, 0.46, 0.68)
                    spray(m, p, u * 0.53, (v * sign + n * 0.33) * 0.53, fringe.i(8), tint)
                }
            }
            if tree && bottom && l < 2 {
                // Shoots hang round the limbs, so the wood goes into leaves instead of ending below them.
                var hang = RNG(977)
                for i in 0..<34 {
                    let far = 0.7 + 3.1 * sqrt((Float(i) + 0.5) / 34)
                    let out = v3(headingVec(Float(i) * 2.4 + hang.r(-0.3, 0.3)), 0), side = simd_cross(out, up)
                    let p = centre + surface(simd_dot(out, u) * far, simd_dot(out, v) * far) - up * hang.r(-0.12, 0.34)
                    let size = hang.r(0.46, 0.68)
                    m.ao = 0.5
                    spray(m, p, side * size, (out * hang.r(0.35, 0.9) - up * hang.r(0.25, 0.7)) * size, hang.i(8), V3(0.37, 0.48, 0.66))
                }
            }
            if l == 0 && n.y <= 0 {
                let count = Int(a * b * (bottom ? 16 : 4.35))
                for _ in 0..<count {
                    let h = rng.r(-a, a), k = rng.r(-b, bottom ? b : -b * 0.27)
                    let p = centre + surface(h, k) + n * rng.r(-0.33, -0.069)
                    twig(m, p, n, u, v, bottom ? V3(0.385, 0.51, 0.72) : V3(0.64, 0.71, 0.88), &rng)
                }
            }
        }
        m.wind = 0
        m.ao = 1
    }

    private static func litter(_ m: Mesh) {
        var rng = RNG(102)
        for _ in 0..<22 {
            let p = v3(headingVec(rng.r(0, 6.28)) * rng.r(0.4, 3.35), 0.005)
            let s = rng.r(0.009, 0.037)
            m.pill(p, V3(s, s * 0.45, s * 0.65), .plain, stone * rng.r(0.38, 0.86), n: 2, seg: 5)
        }
        for i in 0..<93 {
            let p = v3(headingVec(rng.r(0, 6.28)) * (i < 33 ? rng.r(0.31, 0.93) : rng.r(0.28, 2.4)), 0.016)
            let x = v3(headingVec(Float(i) * 2.4), 0) * rng.r(0.035, 0.09)
            let z = V3(x.z, 0.012, -x.x)
            let a: Float = i % 2 == 0 ? 0.004 : 0.504
            m.card(p, x, z, .palmate, (a, 0, a + 0.492, 1), V3(1, rng.r(0.25, 0.72), 0.31) * rng.r(0.5, 1))
        }
    }

    private static func bed(_ m: Mesh, _ l: Int, _ part: Part) {
        if part == .label {
            m.beam(V3(0, 0, 0), V3(0, 0.44, 0), 0.022, .iron, iron)
            m.soft(V3(0, 0.44, 0), V3(0.16, 0.073, 0.009), 0, .iron, green, pitch: -0.48)
            if l == 0 {
                for i in 0..<3 {
                    let h = Float(i - 1) * 0.031
                    m.box(V3(0, 0.448 + h, 0.018 - h * 0.52), V3(i == 1 ? 0.21 : 0.15, 0.009, 0.004), .plain, stone)
                }
            }
        } else if part == .hoop {
            let n = [8, 4, 2][l]
            for i in 0..<3 {
                func p(_ k: Int) -> V3 {
                    let a = Float(k) * Float.pi / Float(n)
                    return V3(Float(i - 1) * 0.6 + cos(a) * 0.32, 0.33 * sin(a) - 0.02, 0)
                }
                for k in 0..<n { m.beam(p(k), p(k + 1), 0.014, .iron, green) }
            }
        } else {
            let leaf = V3(0.064, 0.17, 0.043)
            m.box(V3(0, 0.055, 0), V3(1.8, 0.24, 1.18), .plain, leaf)
            if l == 2 {
                m.box(V3(0, 0.215, 0), V3(1.78, 0.11, 0.65), .plain, V3(0.79, 0.26, 0.37))
                return
            }
            var rng = RNG(371)
            for i in 0..<(l == 0 ? 64 : 18) {
                let p = V3(rng.r(-0.87, 0.87), rng.r(0.2, 0.38), rng.r(-0.51, 0.51))
                let s: Float = l == 0 ? 0.135 : 0.235
                let x = v3(headingVec(Float(i) * 2.4), 0) * s, z = V3(-x.z, s, x.x)
                let (a, b) = Foliage.leafUV(i % 3 == 0 ? 6 : 7)
                m.card(p, x, z, .blade, (a.x, a.y, a.x + b.x, a.y + b.y), V3(0.99, 0.75, 0.81) * rng.r(0.65, 1))
                if l == 0 && i % 2 == 0 {
                    m.pill(
                        p + V3(0, 0.075, 0), V3(0.083, 0.06, 0.083), .plain, i % 4 == 0 ? V3(1, 0.77, 0.35) : V3(0.92, 0.1, 0.3), n: 2,
                        seg: 5)
                }
            }
        }
    }

    // MARK: iron and stone
    private static func rail(_ m: Mesh, _ l: Int, _ formal: Bool) {
        let h: Float = formal ? 2.12 : 1.08
        let y: Float = formal ? 0.34 : 0
        let c = formal ? iron : green
        if formal {
            m.box(V3(0, 0.055, 0), V3(2.01, 0.52, 0.29), .ashlar, stone * 0.89)
            if l < 2 { m.box(V3(0, 0.315, 0), V3(2.01, 0.072, 0.35), .plain, stone) }
        }
        if l < 2 {
            for z in [y + 0.16, h - 0.24] { m.beam(V3(-1, z, 0), V3(1, z, 0), 0.047, .iron, c) }
        }
        if l == 0 {
            for i in 0..<16 {
                let x = Float(i) * 0.125 - 0.9375
                m.beam(V3(x, y, 0), V3(x, h, 0), 0.028, .iron, c)
                if formal {
                    m.lathe(
                        V3(x, h - 0.085, 0), [V2(0.022, 0), V2(0.035, 0.03), V2(0.019, 0.057), V2(0.037, 0.11), V2(0, 0.21)], 4, .gold, gold
                    )
                }
            }
        } else {
            m.card(V3(0, (y + h) / 2, 0), V3(1, 0, 0), V3(0, (h - y) / 2, 0), .bars, (0, 0, 2, h - y), c, both: true)
        }
    }

    private static func balustrade(_ m: Mesh, _ l: Int) {
        m.box(V3(0, -0.63, 0), V3(2.74, 1.64, 0.51), .ashlar, stone * 0.92)
        m.box(V3(0, 1.04, 0), V3(2.75, 0.16, 0.57), .plain, stone)
        if l == 2 {
            m.card(V3(0, 0.55, 0), V3(1.35, 0, 0), V3(0, 0.41, 0), .plain, (0, 0, 1, 1), stone * 0.56, both: true)
            return
        }
        m.box(V3(0, 0.91, 0), V3(2.72, 0.115, 0.43), .plain, stone * 0.83)
        for i in 0..<6 {
            let p = V3((Float(i) - 2.5) * 0.45, 0, 0)
            if l == 0 {
                m.lathe(
                    p,
                    [
                        V2(0.155, 0.18), V2(0.155, 0.25), V2(0.091, 0.29), V2(0.14, 0.4), V2(0.135, 0.46), V2(0.062, 0.68), V2(0.067, 0.76),
                        V2(0.13, 0.79), V2(0.13, 0.86)
                    ], 9, .plain, stone)
            } else {
                m.lathe(p, [V2(0.115, 0.18), V2(0.13, 0.42), V2(0.075, 0.88)], 4, .plain, stone)
            }
        }
    }

    private static func pier(_ m: Mesh, _ l: Int, _ part: Part) {
        let urn = part == .urn, lamp = part == .lamp
        let h: Float = urn ? 1.18 : lamp ? 3.74 : 2.84
        let n = [14, 8, 5][l]
        if lamp {
            m.lathe(.zero, [V2(0.19, -0.1), V2(0.16, 0.48), V2(0.09, 0.72), V2(0.05, h - 0.25), V2(0.13, h)], n, .iron, green)
        } else {
            m.lathe(
                .zero, [V2(0.49, -0.65), V2(0.49, 0.17), V2(0.38, 0.24), V2(0.38, h - 0.19), V2(0.51, h - 0.1), V2(0.51, h), V2(0, h)], 4,
                .plain, stone)
            if l == 0 && !urn {
                for i in 1..<8 { m.box(V3(0, 0.18 + Float(i) * 0.31, 0), V3(0.79, 0.29, 0.79), .ashlar, stone) }
            }
        }
        if part == .pier && l < 2 {
            // Both leaves fold into the garden, away from the walking link.
            for y: Float in [0.39, 2.19] { m.beam(V3(0, y, 0.36), V3(0, y, 1.74), 0.065, .iron, iron) }
            for k in 0..<10 {
                let z = 0.45 + Float(k) * 0.14
                m.beam(V3(0, 0.21, z), V3(0, 2.36, z), 0.038, .iron, iron)
                m.cyl(V3(0, 2.35, z), 0.049, 0.16, 4, .gold, gold, r2: 0)
            }
            if l == 0 {
                for z: Float in [0.69, 1.07, 1.45] {
                    for j in 0..<10 {
                        func at(_ i: Int) -> V3 {
                            let a = Float(i) * Float.pi / 5
                            return V3(0, 1.42 + cos(a) * 0.295, z + sin(a) * 0.172)
                        }
                        m.beam(at(j), at(j + 1), 0.028, .gold, gold)
                    }
                }
            }
        }
        if urn {
            let profile = [
                V2(0.25, 0), V2(0.25, 0.08), V2(0.11, 0.15), V2(0.14, 0.23), V2(0.35, 0.34), V2(0.42, 0.51), V2(0.34, 0.71), V2(0.46, 0.81),
                V2(0.46, 0.87), V2(0.32, 0.86), V2(0.23, 0.57), V2(0, 0.55)
            ]
            m.lathe(V3(0, h, 0), l == 2 ? [V2(0.15, 0), V2(0.4, 0.6), V2(0, 0.83)] : profile, n, .plain, stone)
            if l == 0 {
                for s in [Float(-1), 1] { m.ring(V3(s * 0.42, h + 0.58, 0), 0.114, 0.034, .plain, stone, seg: 9) }
            }
        } else {
            m.cyl(V3(0, h, 0), 0.21, 0.53, 6, .lamp, V3(0.9, 0.62, 0.34), r2: 0.31)
            m.lathe(V3(0, h + 0.53, 0), [V2(0.37, 0), V2(0.35, 0.07), V2(0.1, 0.25), V2(0, 0.46)], 6, .iron, green)
            if l < 2 {
                for i in 0..<6 {
                    let d = v3(headingVec(Float(i) * Float.pi / 3), 0)
                    m.beam(V3(0, h, 0) + d * 0.21, V3(0, h + 0.54, 0) + d * 0.31, 0.025, .iron, iron)
                }
            }
        }
    }

    private static func queen(_ m: Mesh, _ l: Int, _ part: Part) {
        let c = V3(0.84, 0.82, 0.76)
        m.lathe(
            .zero, [V2(0.66, -0.32), V2(0.66, 0.19), V2(0.53, 0.33), V2(0.49, 1.53), V2(0.61, 1.62), V2(0.61, 1.78), V2(0, 1.78)], 4,
            .plain, stone)
        if l == 2 {
            m.lathe(
                V3(0, 1.77, 0), [V2(0.47, 0), V2(0.24, 1.24), V2(0.34, 1.65), V2(0.13, 1.87), V2(0.16, 2.16), V2(0, 2.26)], 6, .plain, c)
            return
        }
        let turn: Float = part == .queen ? -0.58 : part == .book ? 0.41 : 0.06
        let lean: Float = part == .book ? -0.09 : 0.07
        let head = V3(lean, 2.02, 0.04), gaze = v3(headingVec(turn), 0)
        func figure(_ p: V3) -> Float {
            let a = atan2(p.x, p.z)
            let waist = clampf(p.y / 1.32, 0, 1)
            let fold = sin(13 * a + waist * 2) * 0.039 + cos(7 * a - waist * 3) * 0.02
            let r = mix(0.46, 0.205, waist) + fold * (1 - waist * 0.66)
            let q = V2(p.x - lean * waist, p.z * 1.18)
            var d = max(len(q) - r, max(-p.y, p.y - 1.49))
            func join(_ f: Float, _ k: Float = 0.045) { d = Field.un(d, f, k) }
            join(Field.ell(p, V3(lean, 1.57, 0), V3(0.31, 0.22, 0.19)))
            join(Field.cone(p, V3(lean, 1.61, 0), head, 0.107, 0.078))
            join(Field.ell(p, head, V3(0.134, 0.176, 0.141)))
            join(Field.ell(p, head + gaze * 0.123, V3(0.041, 0.046, 0.04)), 0.012)
            join(Field.ell(p, head - gaze * 0.107 + V3(0, 0.053, 0), V3(0.155, 0.15, 0.14)))
            for s in [Float(-1), 1] {
                let elbow = V3(s * 0.36 + lean, 1.23, 0.06)
                let hand = V3(s * 0.10 + lean, part == .book ? 1.32 : 1.25 + s * turn * 0.55, 0.28)
                join(Field.cone(p, V3(s * 0.24 + lean, 1.61, 0), elbow, 0.12, 0.105))
                join(Field.cone(p, elbow, hand, 0.101, 0.071))
            }
            if part == .book { join(Field.box(p, V3(lean, 1.4, 0.285), V3(0.18, 0.145, 0.056), 0.016), 0.012) }
            if part == .mantle { join(Field.cone(p, V3(-0.18, 1.65, -0.06), V3(-0.35, 0.17, -0.21), 0.134, 0.19)) }
            return d
        }
        let f = Field.mesh(figure, V3(-0.7, -0.08, -0.63), V3(0.7, 2.37, 0.66), l == 0 ? 0.038 : 0.103)
        let b = UInt32(m.v.count)
        for i in f.p.indices {
            m.ao = f.ao[i]
            _ = m.add(f.p[i] + V3(0, 1.77, 0), f.n[i], V2(f.p[i].x, f.p[i].y), c * (0.94 + 0.06 * f.n[i].y))
        }
        m.ao = 1
        m.idx[M.plain.rawValue] += f.i.map { b + $0 }
        if part == .queen { m.cyl(head + V3(0, 1.9, 0), 0.14, 0.08, 10, .plain, c, r2: 0.17) }
        m.box(V3(0, 0.97, 0.52), V3(0.57, 0.34, 0.04), .iron, V3(0.16, 0.16, 0.12))
    }

    private static func chair(_ m: Mesh, _ l: Int, _ low: Bool) {
        let c = V3(0.059, 0.136, 0.088), y: Float = low ? 0.34 : 0.43
        let reach: Float = low ? 0.31 : 0.14
        func back(_ f: Float) -> V3 { V3(0, y + f * 0.49, -0.21 - f * reach) }
        for x in [Float(-0.263), 0.263] {
            let u = V3(x, 0, 0)
            let a = V3(x, -0.012, 0.274), b = V3(x, y, 0.195), d = V3(x, y, -0.21), e = V3(x, -0.012, -0.31)
            if l == 0 {
                m.tube([a, b, d, e], 0.014, .iron, c, seg: 7)
                m.tube([d, u + back(1)], 0.014, .iron, c, seg: 7)
                m.tube([b, b + V3(0, 0.164, 0), b + V3(0, 0.198, -0.047), u + back(0.404)], 0.014, .iron, c, seg: 7)
                m.box(V3(x, y + 0.2, -0.045), V3(0.055, 0.018, 0.39), .iron, c)
            } else {
                m.beam(a, b, 0.027, .iron, c)
                m.beam(e, u + back(1), 0.027, .iron, c)
                if l == 1 { m.beam(b + V3(0, 0.19, 0), u + back(0.4), 0.036, .iron, c) }
            }
        }
        if l == 2 {
            m.box(V3(0, y, 0), V3(0.54, 0.024, 0.48), .iron, c)
            m.card(back(0.66), V3(0.27, 0, 0), (back(1) - back(0.32)) / 2, .iron, (0, 0, 1, 1), c, both: true)
            return
        }
        for i in 0..<5 {
            let z = Float(i - 2) * 0.098
            if l == 0 {
                m.soft(V3(0, y + z * z * 0.31, z), V3(0.265, 0.0115, 0.04), 0.005, .iron, c, pitch: -z * 0.62)
            } else {
                m.box(V3(0, y + z * z * 0.31, z), V3(0.53, 0.023, 0.081), .iron, c)
            }
        }
        for i in 0..<3 {
            let p = back(0.46 + Float(i) * 0.215)
            m.soft(p, V3(0.27, 0.044, 0.012), 0, .iron, c, pitch: -atan(reach / 0.49))
        }
        if l == 0 {
            for z in [Float(-0.21), 0.19] { m.beam(V3(-0.26, y - 0.023, z), V3(0.26, y - 0.023, z), 0.025, .iron, c) }
        }
    }

    // MARK: water
    // Limit corner cutting on the long sides to keep the water under the coping.
    private static func rounded(_ ring: [V2]) -> [V2] {
        var r = ring
        for _ in 0..<3 {
            var next: [V2] = []
            for i in r.indices {
                let p = r[i], q = r[(i + 1) % r.count]
                let f = min(0.25, 0.37 / max(0.01, dist(p, q)))
                next.append(mix2(p, q, f))
                next.append(mix2(q, p, f))
            }
            r = next
        }
        return r
    }
    private static func rim(_ m: Mesh, _ l: Int, _ r: [V2]) {
        let normals = r.indices.map { -perp(norm(r[($0 + 1) % r.count] - r[$0])) }
        let mitres = r.indices.map { i -> V2 in
            let s = normals[i] + normals[(i + r.count - 1) % r.count]
            return s / max(0.4, simd_dot(s, normals[i]))
        }
        let profile =
            l == 0
            ? [
                V2(-0.12, -0.5), V2(-0.12, 0.16), V2(-0.19, 0.23), V2(-0.19, 0.32), V2(-0.15, 0.36), V2(0.56, 0.36), V2(0.61, 0.32),
                V2(0.61, 0.23), V2(0.52, 0.18), V2(0.52, 0.13), V2(0.47, 0.11), V2(0.47, -0.6)
            ] : [V2(-0.13, -0.5), V2(-0.13, 0.36), V2(0.56, 0.36), V2(0.56, -0.6)]
        var joint: Float = 0
        for i in r.indices {
            let j = (i + 1) % r.count
            func p(_ k: Int, _ v: V2) -> V3 { v3(r[k] + mitres[k] * v.x, v.y) }
            for (a, b) in zip(profile, profile.dropFirst()) {
                let n = simd_normalize(v3(normals[i] * (a.y - b.y), b.x - a.x))
                m.quad(p(i, a), p(j, a), p(j, b), p(i, b), .dressed, stone * (a.y < 0.2 ? 0.78 : 1), n: n)
            }
            if l == 0 {
                let length = dist(r[i], r[j])
                while joint < length {
                    let t = joint / length
                    joint += r.count == 8 ? length / max(1, floor(length / 1.43)) : 1.38
                    m.beam(
                        mix3(p(i, profile[4]), p(j, profile[4]), t), mix3(p(i, profile[5]), p(j, profile[5]), t), 0.011, .plain,
                        stone * 0.49)
                }
                joint = r.count == 8 ? 0 : joint - length
            }
        }
    }
    private static func jet(_ m: Mesh, _ l: Int) {
        m.lathe(.zero, [V2(0.37, -0.1), V2(0.39, 0.05), V2(0.18, 0.14), V2(0.09, 1.7), V2(0, 1.94)], 9, .water, V3(repeating: 1))
        var rng = RNG(340)
        for i in 0..<(l == 0 ? 24 : 7) {
            let d = headingVec(Float(i) * 2.4) * rng.r(0.55, 1.68)
            let h = rng.r(0.9, 1.69)
            func p(_ t: Float) -> V3 { v3(d * t, h * (1 - t * t)) }
            for j in 0..<5 {
                let a = p(Float(j) * 0.2), b = p(Float(j + 1) * 0.2)
                m.beam(a, b, 0.028, .water, V3(repeating: 1))
                if l == 0 { m.pill(b + V3(0.06, 0.05, 0), V3(0.022, 0.043, 0.022), .plain, V3(0.79, 0.9, 0.93), n: 2, seg: 4) }
            }
        }
    }
    private static func grotto(_ m: Mesh, _ l: Int) {
        let c = stone * 0.61
        let s = Monument.Site(m: m, o: .zero, u: V2(1, 0), g: 0, near: l == 0)
        s.box(-7.4, 7.4, -2.1, 0, -0.55, 7.7, .ashlar, c)
        for i in -1...1 {
            let x = Float(i) * 4.4
            s.arch(
                V2(x, 0), V2(0, 1), i == 0 ? 3.6 : 2.84, 0.23, i == 0 ? 7.1 : 6.3, frame: 0.29, out: 0.49, .ashlar, V3(0.13, 0.16, 0.115),
                lead: false)
            s.box(x - 1.67, x + 1.67, 0, 1.2, -0.36, 0.65, .ashlar, c)
            let patina = i == 0 ? V3(0.081, 0.137, 0.109) : stone * 0.76
            let n = [12, 7, 5][l]
            for j in 0..<(i == 0 ? 3 : 1) {
                let a = V3(x + Float(j == 0 ? 0 : j == 1 ? -1 : 1), j == 0 ? 0.66 : 0.42, 0.78)
                let h: Float = j == 0 ? 1 : 0.57
                func ball(_ p: V3, _ r: V3) { m.pill(a + p * h, r * h, .plain, patina, n: 2, seg: n) }
                ball(V3(0, 0.61, 0), V3(0.71, 0.78, 0.52))
                ball(V3(-0.16, 1.61, 0), V3(0.45, 0.71, 0.28))
                ball(V3(-0.27, 2.41, 0.03), V3(0.232, 0.315, 0.252))
                if l < 2 {
                    for k in [Float(-1), 1] {
                        let b = a + V3(0.53 * k, 1.23, 0.34) * h
                        m.beam(a + V3(-0.12 + 0.31 * k, 1.94, 0) * h, b, 0.21 * h, .plain, patina)
                        m.beam(b, a + V3(0.13 * k, 1.36, 0.54) * h, 0.17 * h, .plain, patina)
                    }
                }
            }
        }
        for x in [Float(-6.6), -2.2, 2.2, 6.6] {
            m.cyl(V3(x, 0, 0.36), 0.43, 7.68, 10, .dressed, c)
            if l < 2 {
                for j in 0..<15 {
                    m.cyl(V3(x, Float(j) * 0.5, 0.36), j % 2 == 0 ? 0.55 : 0.48, 0.43, 10, .ashlar, c * 1.18)
                }
                for y: Float in [0, 7.32] { m.box(V3(x, y, 0.36), V3(1.39, 0.51, 1.42), .dressed, stone) }
            }
        }
        s.cornice(-7.4, 7.4, -2, 0.61, 7.5, [V2(0, 0), V2(0.28, 0.28), V2(0.29, 0.56), V2(0.68, 0.74), V2(0.68, 0.95), V2(-0.6, 1)])
        m.triangle(V3(-6, 8.4, 0.88), V3(6, 8.4, 0.88), V3(0, 11.2, 0.88), .ashlar, c)
        for x: Float in [-6, 6] {
            m.beam(V3(x, 8.4, 0.94), V3(0, 11.2, 0.94), 0.39, .dressed, stone)
        }
        m.pill(V3(0, 9.19, 1), V3(0.75, 0.87, 0.21), .dressed, stone, n: 2, seg: 12)
    }

    private static func shelter(_ m: Mesh, _ l: Int, _ stage: Bool) {
        let n = stage ? 12 : 10
        let r: Float = stage ? 7.6 : 3, h: Float = stage ? 5.8 : 3.4
        m.cyl(V3(0, -0.74, 0), r, stage ? 1.61 : 0.93, n, .ashlar, stone)
        if !stage { m.cyl(.zero, r - 0.18, h, n, .boards, green) }
        m.lathe(
            V3(0, h, 0),
            [
                V2(0, -0.18), V2(r + 0.53, -0.18), V2(r + 0.53, 0.08), V2(r * 0.65, 0.43), V2(0.58, r * 0.42), V2(0.56, r * 0.49),
                V2(0, r * 0.54)
            ], n, .zinc, V3(0.14, 0.21, 0.19))
        m.cyl(V3(0, h + r * 0.51, 0), 0.12, 0.84, 6, .gold, gold, r2: 0)
        func at(_ i: Int, _ y: Float) -> V3 { v3(headingVec(Float(i) * 2 * Float.pi / Float(n)) * (r - 0.09), y) }
        for i in 0..<n {
            m.beam(at(i, 0.1), at(i, h), stage ? 0.17 : 0.11, .iron, green)
            if !stage {
                m.quad(
                    at(i, 1), at(i + 1, 1), at(i + 1, 2.78), at(i, 2.78), .glassWin, V3(0.07, 0.11, 0.11),
                    n: simd_normalize(at(i, 0) + at(i + 1, 0)))
                m.beam(at(i, 1), at(i + 1, 1), 0.14, .wood, stone)
            }
            if l == 2 { continue }
            m.beam(at(i, h - 0.42), at(i + 1, h - 0.42), 0.083, .iron, gold)
            m.beam(at(i, h), V3(0, h + r * 0.52, 0), 0.091, .iron, green)
            if stage {
                m.beam(at(i, h - 1.15), mix3(at(i, h), at(i + 1, h), 0.39), 0.087, .iron, green)
                if i % 3 != 0 {
                    m.beam(at(i, 1.76), at(i + 1, 1.76), 0.08, .iron, green)
                    for j in 1..<12 {
                        let a = mix3(at(i, 0.85), at(i + 1, 0.85), Float(j) / 12)
                        m.beam(a, a + V3(0, 0.91, 0), 0.035, .iron, green)
                    }
                }
            } else {
                let a = (at(i, 1) + at(i + 1, 1)) / 2
                m.beam(a, a + V3(0, 1.85, 0), 0.05, .wood, green)
            }
        }
    }
    private static func furniture(_ m: Mesh, _ l: Int, _ bin: Bool) {
        if bin {
            m.lathe(
                .zero, [V2(0.22, 0), V2(0.26, 0.78), V2(0.27, 0.82), V2(0.21, 0.84), V2(0.19, 0.64), V2(0, 0.64)], l == 0 ? 16 : 7, .iron,
                green)
            if l == 0 {
                for i in 0..<18 {
                    let p = headingVec(Float(i) * Float.pi / 9)
                    m.beam(v3(p * 0.23, 0.06), v3(p * 0.27, 0.78), 0.023, .iron, iron)
                }
            }
            return
        }
        for x in [Float(-0.7), 0.7] {
            m.beam(V3(x, -0.05, 0.17), V3(x, 0.45, 0.17), 0.072, .iron, iron)
            m.beam(V3(x, -0.05, -0.16), V3(x, 0.92, -0.24), 0.072, .iron, iron)
        }
        for j in 0..<4 { m.box(V3(0, 0.45, Float(j) * 0.113 - 0.17), V3(1.97, 0.045, 0.101), .boards, green) }
        for j in 0..<2 { m.box(V3(0, 0.68 + Float(j) * 0.155, -0.21), V3(1.97, 0.14, 0.04), .boards, green) }
    }
}

extension TownGarden {
    struct View {
        let name: String
        let eye: V2
        let target: V2
        let up: Float
        let aim: Float
    }
    var views: [View] {
        let seat = seats.first?.place ?? V2(1333, 1061)
        let trunk = V2(1359.959, 1279.138)
        let row = norm(V2(1, 0.047))
        let stairs = flights.first { $0.id == 5777 }
        let foot = stairs?.foot ?? V2(1439, 1036)
        let head = stairs?.head ?? V2(1450, 1036)
        return [
            View(name: "near", eye: trunk - row * 7.1, target: trunk - row * 4, up: 1.69, aim: 3.94),
            View(name: "under", eye: trunk + row * 3.24, target: V2(1370, 1138), up: 1.65, aim: 6),
            View(name: "stairs", eye: foot + norm(foot - head) * 5, target: head, up: 1.67, aim: 0.38),
            View(name: "top", eye: V2(1350.5, 1183.4), target: V2(1365.55, 916.77), up: 1.73, aim: 6),
            View(name: "south", eye: V2(1345, 1286), target: V2(1365, 917), up: 2.4, aim: 12),
            View(name: "basin", eye: V2(1358, 1065), target: V2(1365, 917), up: 1.66, aim: 9),
            View(name: "steps", eye: V2(1426, 1031), target: V2(1450, 1036), up: 1.57, aim: 0.91),
            View(name: "medici", eye: V2(1456, 910), target: V2(1512, 907), up: 1.7, aim: 3.34),
            View(name: "gate", eye: V2(1446, 788), target: V2(1452, 797), up: 1.65, aim: 1.82),
            View(name: "chairs", eye: seat + V2(-2.5, 2.61), target: seat, up: 1.26, aim: 0.57),
            View(name: "tournon", eye: V2(1372, 745), target: V2(1372, 780), up: 1.69, aim: 14.1)
        ]
    }

    // Conservative main pass before depth rejection. The renderer groups all tiles by mesh and fade.
    func count(_ t: Town, _ world: World, _ v: View) -> String {
        let eye = v3(v.eye, t.stand(v.eye, 0) + v.up)
        let f = simd_normalize(v3(v.target, t.stand(v.target, 0) + v.aim) - eye)
        let x = simd_normalize(simd_cross(f, V3(0, 1, 0))), y = simd_cross(x, f)
        let half = tan(Float.pi * 31 / 180)
        func visible(_ p: V3, _ r: Float) -> Bool {
            let d = p - eye, z = simd_dot(d, f)
            return z > -r && abs(simd_dot(d, x)) < z * half * 1.6 + r * 1.4 && abs(simd_dot(d, y)) < z * half + r * 1.17
        }
        var triangles = 0, draws = 0, shadows = 0, seen = Set<Int>()
        for q in pieces.values.joined() {
            guard let id = models[q.part] else { continue }
            let m = world.models[id], p = v3(q.p, q.y)
            let d = simd_distance(p, eye)
            guard let k = m.dist.firstIndex(where: { d <= $0 }), visible(p, m.radius * max(q.size.max(), 1 + abs(q.rise))) else { continue }
            let g = m.lods[k], fade = k == m.lods.count - 1 && d > 0.9 * m.dist[k]
            triangles += g.tris
            if d < m.shadow { shadows += 1 }
            if seen.insert(id * 16 + k * 2 + (fade ? 1 : 0)).inserted {
                for r in [g.opaque, g.cut, g.blend] where !r.isEmpty { draws += 1 }
            }
        }
        return "garden instances \(triangles) triangles, \(draws) draws, \(shadows) potential casters"
    }

    func audit(_ t: Town, _ world: World, _ log: (String) -> Void, _ check: (Bool, String) -> Void) {
        let all = pieces.values.flatMap { $0 }
        let totals = Dictionary(grouping: all, by: \.part)
        log(Part.allCases.map { "\($0.rawValue) \(totals[$0]?.count ?? 0)" }.joined(separator: ", "))
        check(
            seats.count == 250 && pools.count == 2 && parterres.count == 4 && gates >= 16,
            "\(seats.count) seats, \(pools.count) basins, \(parterres.count) lawns, \(gates) gates")
        var bytes = all.count * (MemoryLayout<Piece>.stride + MemoryLayout<Placed>.stride)
        for (part, id) in models {
            let m = world.models[id]
            for (i, q) in m.lods.enumerated() where part != .frontage && (part != .interior || i != 0) {
                bytes += q.vn * 32 + q.tris * 3 * q.step
            }
            if part == .chestnut || part == .hedge, let q = m.trace { bytes += q.vn * 32 + q.tris * 3 * q.step }
            if part == .armchair || part == .recliner {
                let n = m.lods.map(\.tris)
                check(n.first! < 900 && n.last! < 60, "\(part) triangles \(n)")
            }
        }
        for index in [trees, walks, walls, steps] {
            bytes += index.cells.capacity * 64
            for bucket in index.cells.values { bytes += bucket.capacity * MemoryLayout<Line>.stride + 32 }
        }
        for list in lines.values { bytes += list.capacity * MemoryLayout<Line>.stride }
        log("shared meshes, indexes and instance lists \(bytes) bytes")
        var failures: [String] = []
        var statues = 0
        for q in all where [.armchair, .recliner, .queen, .book, .mantle].contains(q.part) {
            let chair = q.part == .armchair || q.part == .recliner
            if !chair { statues += 1 }
            let r: Float = chair ? 0.7 : 0.94
            var fault = ""
            if trees.near(q.p, r + 0.3) { fault = "tree" }
            if walls.near(q.p, r + 0.3) { fault = "wall" }
            if walks.near(q.p, r + 1.4) { fault = "walk" }
            for i in 0...8 {
                let p = i == 8 ? q.p : q.p + headingVec(Float(i) * Float.pi / 4) * r
                guard let g = t.what(p) else {
                    fault = "unmapped ground"
                    continue
                }
                if g != .lawn && g != .sand { fault = "\(g)" }
            }
            if !fault.isEmpty { failures.append("\(q.part) at \(q.p) on \(fault)") }
        }
        check(statues >= 16 && failures.isEmpty, "\(statues) statues, \(failures.count) obstructions \(failures.prefix(6))")
        let rails = totals[.terrace] ?? []
        let blocked = rails.filter { q in
            let x = -perp(headingVec(q.yaw)) * q.size.x * 1.35
            return (-5...5).contains { i in steps.near(q.p + x * (Float(i) / 5), 3.2) }
        }
        check(
            flights.count == 8 && !rails.isEmpty && blocked.isEmpty,
            "\(flights.count) stairways, \(blocked.count) parapet sections across steps")
        for f in flights {
            var error: Float = 0
            for i in 0..<f.count {
                for x: Float in [-0.8, 0, 0.8] {
                    let p = f.head + f.down * ((Float(i) + 0.5) * f.tread) + f.across * (x * f.width)
                    error = max(error, abs(t.stand(p, 0) - (f.high - Float(i) * f.rise)))
                }
            }
            check(error < 0.005 && f.rise < 0.18, "stairs \(f.id) × \(f.count), rise \(f.rise), standing error \(error)")
        }
        for part: Part in [.chestnut, .interior, .hedge] {
            guard let id = models[part] else { continue }
            let lods = world.models[id].lods
            let leaves = lods.allSatisfy { $0.leafy && !$0.cut.isEmpty }
            check(leaves && ends > 0 && lods.last!.tris <= 300, "\(part) triangles \(lods.map(\.tris)), \(ends) hedge ends")
        }
    }
}

extension SelfTest {
    static func garden(_ t: Town) {
        guard let garden = t.garden else { return check(false, "town garden needs the whole sixth plan") }
        garden.audit(t, g.city.world, log, check)
        begin()
        let prior = (noHud, g.fixedRain, g.sky.hour, r.prof, g.player.fig.node.isHidden)
        defer {
            (noHud, g.fixedRain, g.sky.hour, r.prof, g.player.fig.node.isHidden) = prior
            g.sky.stale = true
        }
        noHud = true
        let square = V2(1073, 588)
        let reference = TownGarden.View(name: "sulpice", eye: square, target: square + headingVec(1.6) * 60, up: 1.7, aim: 1.7)
        var costs: [Int: Double] = [:]
        for view in [reference] + garden.views {
            log("\(view.name) " + garden.count(t, g.city.world, view))
            put(view.eye, headingOf(view.target - view.eye))
            t.arrive(view.eye, whole: true)
            for hour: Float in [11, 17, 22.5] {
                g.fixedRain = hour > 22 ? 0.86 : 0
                g.sky.hour = hour
                g.sky.stale = true
                sim(0.38)
                g.player.fig.node.isHidden = true
                g.camPos = v3(view.eye, t.stand(view.eye, 0) + view.up)
                g.scene.cam.pos = g.camPos
                g.scene.cam.look = v3(view.target, t.stand(view.target, 0) + view.aim)
                g.scene.cam.fieldOfView = 62
                g.scene.cut = true
                let name = "garden_\(view.name)_\(Int(hour*10))"
                r.tris = [:]
                r.prof = true
                shot(name, 24)
                r.prof = false
                guard !blind else { continue }
                let main = r.tris["main"] ?? "unavailable"
                log("\(name) whole view \(r.drawn) draws, triangles " + main)
                if let runs = r.tris["garden runs"] { log("\(name) " + runs) }
                let key = Int(hour * 10)
                guard hour != 17 else { continue }
                let target = Measure.screen(big, tall, false)
                var times: [Double] = []
                for i in 0..<40 {
                    autoreleasepool {
                        r.render(g.scene, time: g.time + Float(i + 24) / 60, dt: 1 / 60, hud: nil, target: target, wait: true)
                        times.append(r.lastMS)
                    }
                }
                let ms = times.sorted()[times.count / 4]
                guard ms > 0 && ms.isFinite else {
                    check(false, "\(name) missing GPU time")
                    continue
                }
                if view.name == "sulpice" {
                    costs[key] = ms
                    log(String(format: "%@ GPU quarter %.3f ms", name, ms))
                } else if let base = costs[key] {
                    check(
                        ms <= base + 2, String(format: "%@ GPU quarter %.3f ms vs Saint-Sulpice %.3f ms (%+.3f)", name, ms, base, ms - base)
                    )
                } else {
                    check(false, "\(name) missing Saint-Sulpice time")
                }
            }
        }
    }
}

extension TownGarden {
    func finish(_ city: City, _ chestnut: Int) {
        streetTree = chestnut
        // Beyond the Luxembourg allées the individual twigs cover less than a pixel sooner: the rows hide each other.
        var tree = city.world.models[chestnut]
        tree.dist[3] = 218
        treeWithDistance = city.world.add(tree)
        for key in pieces.keys.sorted() {
            for q in pieces[key]! where q.part == .pier || q.part == .lamp {
                let post = q.part == .lamp
                city.lampGrid[City.key(q.p, 40), default: []].append(city.lamps.count)
                city.lamps.append(v3(q.p, q.y + (post ? 4 : 3.1)))
                city.lampLook.append(V3(1, 0.56, 0.24) * (post ? 28 : 16))
            }
        }
    }
}

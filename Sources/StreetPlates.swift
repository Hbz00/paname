import Foundation
import simd

/// Match the two sides of a corner independently. Do it before streaming so that two tiles
/// can compete for the same corner without depending on which one arrives first.
struct StreetPlates {
    typealias Key = TownFront.Entrance
    typealias Rect = TownFront.WallRect
    struct Plate {
        let front: Key, junction: Int, name: Int, district: Int
        let rect: Rect, anchor: Float, point: V2, out: V2, score: Float
        var scale: Float { rect.width / 0.90 }
        var centre: V3 { v3(point, rect.bottom + scale * 0.20) }
    }
    struct Crossing {
        var nodes: [Int], names: Set<Int>, fronts = 0, placed = 0
    }
    var crossings: [Crossing] = []
    var byFront: [Key: [Plate]] = [:]
    var models: [Int: Int] = [:], crowns: [Int: Int] = [:]
    var ms = 0.0

    // The survey extends past the arrondissement. Use the named dividing streets,
    // leaving gaps at ambiguous junctions, on the islands and beyond the surveyed axes.
    struct Borders {
        var lines: [String: [(V2, V2)]] = [:]
        init(_ g: TownGraph) {
            let names: Set<String> = [
                "Rue des Saints-Pères", "Rue de Sèvres", "Boulevard Saint-Michel", "Boulevard du Montparnasse",
                "Quai Voltaire", "Quai Malaquais", "Quai de Conti", "Quai des Grands Augustins", "Quai Saint-Michel"
            ]
            for e in g.edges where e.name > 0 {
                let n = g.names[Int(e.name)]
                if names.contains(n) { lines[n, default: []].append((g.p[Int(e.a)], g.p[Int(e.b)])) }
            }
        }
        func district(_ p: V2) -> Int {
            func cut(_ names: [String], _ vertical: Bool) -> Float? {
                var hits: [Float] = []
                for name in names {
                    for (a, b) in lines[name] ?? [] {
                        let d = b - a, u = vertical ? d.y : d.x
                        if abs(u) < 0.1 { continue }
                        let t = (vertical ? p.y - a.y : p.x - a.x) / u
                        if t >= 0 && t <= 1 { hits.append(vertical ? a.x + t * d.x : a.y + t * d.y) }
                    }
                }
                guard let l = hits.min(), let h = hits.max(), h - l < 24 else { return nil }
                return (l + h) / 2
            }
            if p.y < 310 {
                guard
                    let bank = cut(
                        ["Quai Voltaire", "Quai Malaquais", "Quai de Conti", "Quai des Grands Augustins", "Quai Saint-Michel"], false),
                    p.y > bank + 3
                else { return 0 }
            }
            if p.y < 473 {
                guard let west = cut(["Rue des Saints-Pères"], true), abs(p.x - west) > 2 else { return 0 }
                if p.x < west { return 7 }
            } else if p.x < 735 {
                guard let west = cut(["Rue de Sèvres"], false), abs(p.y - west) > 3 else { return 0 }
                if p.y < west { return 7 }
            }
            if p.y > 1020 && (p.x < 1311 || p.y > 1690) {
                guard let south = cut(["Boulevard du Montparnasse"], false), abs(p.y - south) > 5 else { return 0 }
                if p.y > south { return p.x > 470 ? 14 : 0 }
            }
            if p.y >= 313 {
                guard let east = cut(["Boulevard Saint-Michel"], true), abs(p.x - east) > 4 else { return 0 }
                if p.x > east { return 5 }
            } else if p.x > 1820 {
                return 0
            }
            return 6
        }
    }

    // Reuse the actual ground-floor layout and the lamp and number reservations.
    static func visit(_ t: Town, _ tile: PlanTile, _ houses: Town.HouseKit, _ body: (TownFront) -> Void) {
        let key = PlanFile.key(tile.x, tile.z), origin = V2(Float(tile.x), Float(tile.z)) * 256
        guard let lay = t.lays[key] else { return }
        func local(_ p: MM) -> V2 { V2(Float(p.x - tile.lo.x), Float(p.y - tile.lo.y)) / 1000 }
        func near(_ p: V2) -> (Int, Float) {
            guard let n = t.graph.nearest(p, reach: 2) else { return (0, 2) }
            let e = t.graph.edges[n.0]
            return (Int(e.cls), max(n.2 - e.wide / 2, 0))
        }
        for h0 in tile.houses where h0.home && h0.id < TownRim.id {
            let monument = Monument.of(h0)
            if monument?.own == true { continue }
            let h = monument?.plain(h0) ?? h0, look = HouseLook(h)
            let low = h.rings.reduce(1e9) { min($0, $1.reduce(1e9) { min($0, PlanTile.height(tile.heights, tile.lo, $1)) }) }
            TownFront.layouts(h, local, origin, { TownFront.ground($0, lay, tile) }, near) { n, plan, levels, walk, main in
                body(
                    TownFront(
                        run: plan.run, v: levels, plan: plan, look: plan.dressed(look), H: houses, walk: walk,
                        seed: look.seed &+ UInt64(n & 63),
                        low: min(plan.feet.min()!, Float(low) / 100), steep: 0, first: main, roof: { _ in 0 },
                        entry: Key(tile: key, house: h.id, run: n, index: 0), inUse: (h.more?.flags ?? 0) & PlanMore.closed == 0, lay: lay))
            }
        }
    }

    init(_ town: Town, _ houses: Town.HouseKit, _ kit: Kit) {
        let start = Town.clock, g = town.graph, borders = Borders(g)
        var cells: [Int: [Int]] = [:]
        // A divided carriageway can put two nodes in one junction.
        for n in g.p.indices where g.level[n] == 0 && g.at(n).count >= 3 {
            let names = Set(
                g.at(n).map { Int(g.edges[Int($0)].name) }.filter {
                    $0 > 0 && $0 < StreetInk.limit && g.names.indices.contains($0) && !g.names[$0].isEmpty
                })
            guard names.count >= 2 else { continue }
            let p = g.p[n], key = City.key(p, 40)
            let j = (cells[key] ?? []).first { crossings[$0].names == names && dist(g.p[crossings[$0].nodes[0]], p) < 16 }
            if let j {
                crossings[j].nodes.append(n)
            } else {
                for x in -1...1 {
                    for z in -1...1 {
                        cells[City.key(p + V2(Float(x), Float(z)) * 40, 40), default: []].append(crossings.count)
                    }
                }
                crossings.append(Crossing(nodes: [n], names: names))
            }
        }
        let tiles = town.ready.keys.sorted().compactMap { town.ready[$0] }
        var lamps: [Int: [V2]] = [:]
        for tile in tiles {
            for i in tile.items where i.kind == .lamp && i.level == 0 {
                let p = TownMend.m(i.p)
                for x in -1...1 {
                    for z in -1...1 {
                        lamps[City.key(p + V2(Float(x), Float(z)) * 8, 8), default: []].append(p)
                    }
                }
            }
        }
        let lists = Many.map(tiles.count, part: 1) { [crossings, cells, lamps] i -> [(Int, Plate?)] in
            var result: [(Int, Plate?)] = []
            Self.visit(town, tiles[i], houses) { f in
                let run = f.run, origin = V2(Float(f.lay.x), Float(f.lay.z)) * 256
                var busy: [Rect]?
                for k in run.pieces.indices where run.pieces[k].ring == 0 {
                    let a = run.p[k] + origin, d = run.dir(k), out = -perp(d), length = run.pieces[k].long
                    var seen = Set<Int>()
                    for sample in 0...Int(length / 18) {
                        let key = City.key(a + d * (Float(sample) * 18), 40)
                        for j in cells[key] ?? [] where seen.insert(j).inserted {
                            for n in crossings[j].nodes {
                                let delta = g.p[n] - a, depth = simd_dot(delta, out), along = simd_dot(delta, d)
                                let edge = clampf(along, 0, length), corner = abs(along - edge)
                                guard depth > 0.6 && depth < 26 && corner < 22 else { continue }
                                var best: (Int, Float)?, wide: Float = 0
                                for id in g.at(n) {
                                    let e = g.edges[Int(id)], name = Int(e.name)
                                    wide = max(wide, e.wide)
                                    if !crossings[j].names.contains(name) || depth > e.wide / 2 + 12 { continue }
                                    let dir = norm(g.p[g.far(Int(id), n)] - g.p[n])
                                    let alignment = simd_dot(dir, d)
                                    guard abs(alignment) > 0.76, (length / 2 - along) * alignment > -1.5 || corner == 0 else { continue }
                                    let cost = 18 * (1 - abs(alignment)) + abs(depth - e.wide / 2 - 2)
                                    if cost < best?.1 ?? .infinity { best = (name, cost) }
                                }
                                guard let (name, cost) = best, corner < wide / 2 + 9 else { continue }
                                let wall = a + d * clampf(edge, min(0.4, length / 2), max(length / 2, length - 0.4))
                                let ray = g.p[n] - wall
                                var clear = true
                                for u in stride(from: Float(0.45), to: len(ray), by: 0.85) {
                                    let q = town.what(wall + norm(ray) * u)
                                    if q == .house || q == .water || q == Ground.none || q == nil {
                                        clear = false
                                        break
                                    }
                                }
                                if !clear { continue }
                                let x = run.s[k] + edge
                                if busy == nil {
                                    var s = TownFront.Parts()
                                    for item in f.plan.items { f.ground(item, kit, &s) }
                                    busy = f.obstacles(s.lamps) + f.fittings(s.lamps).map(\.area)
                                }
                                let district = borders.district(wall)
                                let fit = f.streetPlace(town, k, x, origin, busy!, lamps, district)
                                let plate = fit.map { r in
                                    Plate(
                                        front: f.entry, junction: j, name: name, district: district, rect: r, anchor: x,
                                        point: run.at(r.mid) + origin, out: out, score: cost + corner + abs(r.mid - x) - r.width * 5)
                                }
                                result.append((j, plate))
                            }
                        }
                    }
                }
            }
            return result
        }
        var offers = [[Plate]](repeating: [], count: crossings.count)
        for list in lists {
            for (j, p) in list {
                crossings[j].fronts += 1
                if let p { offers[j].append(p) }
            }
        }
        // Give scarce walls first choice. Avoid repeating a name on the same side of the same street.
        var used: [Int: [Plate]] = [:]
        for j in offers.indices.sorted(by: { offers[$0].count < offers[$1].count }) {
            for p in offers[j].sorted(by: { $0.score < $1.score }) {
                if byFront[p.front]?.contains(where: { $0.rect.touches(p.rect) }) == true { continue }
                if used[p.name]?.contains(where: {
                    simd_dot($0.out, p.out) > 0.6 && ($0.junction == j || dist($0.point, p.point) < 14)
                }) == true {
                    continue
                }
                used[p.name, default: []].append(p)
                byFront[p.front, default: []].append(p)
                crossings[j].placed += 1
            }
        }
        ms = (Town.clock - start) * 1000
    }
}

extension TownFront {
    func streetPlace(_ t: Town, _ k: Int, _ x: Float, _ origin: V2, _ busy: [WallRect], _ lamps: [Int: [V2]], _ district: Int) -> WallRect?
    {
        // A single straight piece below the first string course. Rusticated civic walls have open joints.
        guard !grand else { return nil }
        let top = min(detailCeiling, v.y1 - (v.floors.first?.bal == true ? 0.65 : 0.04)) - 0.025
        let out = -perp(run.dir(k))
        for width: Float in [0.90, 0.76, 0.62] {
            let half = width / 2 + 0.035, height = (district == 0 ? Float(0.40) : 0.51) * width / 0.90
            let a = max(x - 1.5, run.s[k] + half), b = min(x + 1.5, run.s[k + 1] - half)
            if a > b { continue }
            var positions = [clampf(x, a, b), a, b]
            for r in busy where r.b >= a - half && r.a <= b + half {
                positions.append(r.a - half)
                positions.append(r.b + half)
            }
            for s in positions.sorted(by: { abs($0 - x) < abs($1 - x) }) where s >= a && s <= b {
                let point = run.at(s) + origin
                if lamps[City.key(point, 8)]?.contains(where: { dist(point, $0) < width / 2 + 0.48 }) == true { continue }
                let heights = [-width / 2, 0, width / 2].compactMap { u -> Float? in
                    let p = point + run.dir(k) * u + out * 0.30
                    guard let (l, q) = t.lay(p), let kind = l.what(q), TownMend.street.contains(kind) || kind == .quay else { return nil }
                    return l.stand(q)?.0
                }
                guard heights.count == 3, let floor = heights.max() else { continue }
                let lo = max(floor + 2.26, floor + 2.5 - height / 2), hi = min(top - height, floor + 3.2 - height / 2)
                if lo > hi { continue }
                for y in [min(hi, floor + 2.65), hi, lo] {
                    let r = WallRect(s, width, y, height)
                    if !busy.contains(where: { $0.touches(r) }) { return r }
                }
            }
        }
        return nil
    }
}

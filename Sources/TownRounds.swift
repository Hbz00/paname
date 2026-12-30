import Foundation
import simd

// Use the connected pavements, including crossings, that survived the survey.
final class Pavements {
    let walk: TownWalk
    let ground: (V2) -> Ground?
    private var cells: [Int: [Int]] = [:]

    init(_ w: TownWalk, _ what: @escaping (V2) -> Ground?) {
        walk = w
        ground = what
        var seen = Set<Int>(), largest = [Int]()
        for i in w.p.indices where !w.at[i].isEmpty && seen.insert(i).inserted {
            var q = [i], j = 0
            while j < q.count {
                for e in w.at[q[j]] where seen.insert(e.to).inserted { q.append(e.to) }
                j += 1
            }
            if q.count > largest.count { largest = q }
        }
        for i in largest { cells[City.key(w.p[i], 16), default: []].append(i) }
    }

    func clear(_ a: V2, _ b: V2) -> Bool {
        let n = max(1, Int(dist(a, b) * 3))
        for j in 0...n {
            guard let k = ground(mix2(a, b, Float(j) / Float(n))), ![.house, .water, .none, .open, .hedge].contains(k) else { return false }
        }
        return true
    }

    func nearest(_ p: V2, _ reach: Float = 12, publicOnly: Bool = false) -> Int? {
        let r = Int(ceil(reach / 16))
        var best: Int?, d = reach
        for x in -r...r {
            for y in -r...r {
                for i in cells[City.key(p + V2(Float(x), Float(y)) * 16, 16)] ?? [] {
                    let a = walk.p[i], l = dist(p, a)
                    if l >= d { continue }
                    if publicOnly && ![Ground.walk, .square, .mixed, .sand, .lawn, .setts, .quay].contains(ground(a) ?? .none) { continue }
                    if clear(p, a) {
                        best = i
                        d = l
                    }
                }
            }
        }
        return best
    }

    // A tree rooted at the door serves every subsequent approach, including wrong turns.
    func tree(_ end: Int) -> [Int] {
        let p = walk.p
        var next = [Int](repeating: -1, count: p.count), cost = [Float](repeating: .infinity, count: p.count)
        var pending = [Bool](repeating: false, count: p.count), q = [end], j = 0
        cost[end] = 0
        next[end] = end
        while j < q.count {
            let a = q[j]
            j += 1
            pending[a] = false
            for e in walk.at[a] {
                let b = e.to, d = cost[a] + dist(p[a], p[b])
                if d >= cost[b] { continue }
                cost[b] = d
                next[b] = a
                if !pending[b] {
                    q.append(b)
                    pending[b] = true
                }
            }
        }
        return next
    }

    func way(_ from: V2, _ to: V2, _ next: [Int]) -> [V2]? {
        guard var i = nearest(from) ?? nearest(from, 40), next[i] >= 0 else { return nil }
        var points = [from, walk.p[i]]
        while next[i] != i {
            i = next[i]
            points.append(walk.p[i])
        }
        return points + [to]
    }
}

enum Parcel: Int, CaseIterable {
    case letters, cake, meal, crate
    var trades: [Int] {
        switch self {
        case .letters: return [38, 39, 40, 64, 69]
        case .cake: return [10, 9]
        case .meal: return [8, 50, 51, 53]
        case .crate: return [12, 13, 16, 17, 20]
        }
    }
}

struct TownDoor {
    let p: V2, out: V2, y: Float, street: String, number: Int, trade: Int
    let jamb: Float
    var stand: V2 { p + out * 0.78 }
    var address: String { "\(HouseNumbers.text(number)) \(street)" }
    var serves: Bool { [9, 10, 11, 52, 54, 55].contains(trade) }
}

struct TownRounds {
    let paths: Pavements
    var counters: [(TownDoor, Parcel)] = [], doors: [TownDoor] = [], garage: TownDoor?
    var food: [Int: [TownDoor]] = [:]
    let finds: [TownFind]

    init(
        _ whole: Bool, _ tiles: [PlanTile], _ lays: [Int: TownLay], _ graph: TownGraph, _ w: TownWalk, _ book: TownFront.Book,
        _ tables: (V2) -> Bool
    ) {
        func what(_ p: V2) -> Ground? {
            let x = Int(floor(p.x / 256)), z = Int(floor(p.y / 256))
            return lays[PlanFile.key(x, z)]?.what(p - V2(Float(x), Float(z)) * 256)
        }
        let paths = Pavements(w, what)
        self.paths = paths
        finds = TownFind.survey(paths, tiles, whole)
        var shops = [TownDoor](), homes = [TownDoor](), gates = [TownDoor]()
        let items = Dictionary(grouping: tiles.flatMap(\.items).filter { $0.level == 0 }, by: { City.key(TownMend.m($0.p), 8) })
        func free(_ p: V2) -> Bool {
            if tables(p) { return false }
            for x in -1...1 {
                for z in -1...1 {
                    for item in items[City.key(p + V2(Float(x), Float(z)) * 8, 8)] ?? [] {
                        if dist(TownMend.m(item.p), p) < 0.85 + Float(max(item.wide, item.long)) / 200 { return false }
                    }
                }
            }
            return true
        }
        for tile in tiles.sorted(by: { ($0.x, $0.z) < ($1.x, $1.z) }) {
            let key = PlanFile.key(tile.x, tile.z), origin = V2(Float(tile.x), Float(tile.z)) * 256
            func local(_ p: MM) -> V2 { V2(Float(p.x - tile.lo.x), Float(p.y - tile.lo.y)) / 1000 }
            func foot(_ p: V2) -> Float { TownFront.ground(p, lays[key], tile) }
            for h in tile.houses where h.home && h.id < TownRim.id && Monument.of(h) == nil {
                TownFront.layouts(
                    h, local, origin, foot,
                    { p in
                        if let e = graph.nearest(p, reach: 2) { return (Int(graph.edges[e.0].cls), 0) }
                        return (0, 0)
                    }
                ) { run, plan, v, _, _ in
                    for (index, i) in plan.items.enumerated() where i.kind != .window {
                        let a = plan.run.at(i.s - i.w / 2), b = plan.run.at(i.s + i.w / 2), r = norm(a - b), out = perp(r)
                        let shop = i.kind == .shop
                        let dx = shop ? Self.offset(h.id, run, i, v.family) : 0
                        let p = origin + (a + b) / 2 + r * dx, stand = p + out * 0.78
                        let address = book[.init(tile: key, house: h.id, run: run, index: index)]
                        guard let road = graph.nearest(stand, cars: true, reach: 2) else { continue }
                        let e = graph.edges[road.0], name = address?.street ?? Int(e.name)
                        let street = name > 0 && graph.names.indices.contains(name) ? graph.names[name] : ""
                        let jamb: Float = shop ? 0.485 * Town.HouseKit.shopFit(i.w).1 : 0.30
                        let door = TownDoor(
                            p: p, out: out, y: i.foot, street: street, number: address?.number ?? 0, trade: i.trade, jamb: jamb)
                        if shop && door.serves { food[City.key(p, 8), default: []].append(door) }
                        guard !street.isEmpty, road.2 < 12, simd_dot(road.1 - p, out) > 1, paths.clear(stand, road.1),
                            [Ground.walk, .square, .mixed, .setts].contains(what(stand) ?? .none),
                            paths.nearest(stand, 4, publicOnly: true) != nil, free(stand),
                            what(p + out * 1.5) != .house, free(p + out * 1.5)
                        else { continue }
                        if shop {
                            if i.w > 2.6 && !Trade.of(i.trade).empty { shops.append(door) }
                        } else if address != nil && Int(e.name) == name {
                            if i.kind == .door { homes.append(door) } else if i.w >= 2.5 && e.cls <= 1 && road.2 < 7 { gates.append(door) }
                        }
                    }
                }
            }
        }
        let anchors: [(V2, Parcel)] = [
            (V2(1370, 350), .letters), (V2(1040, 140), .cake), (V2(1710, 320), .meal), (V2(955, 650), .crate),
            (whole ? V2(340, 970) : V2(1470, 690), .meal), (whole ? V2(865, 1490) : V2(1420, 65), .cake)
        ]
        for (p, kind) in anchors {
            let choices = shops.filter { kind.trades.contains($0.trade) }
            let available = choices.filter { d in counters.allSatisfy { dist(d.p, $0.0.p) > 135 } }
            if let d = available.min(by: { dist($0.p, p) < dist($1.p, p) }) { counters.append((d, kind)) }
        }
        let centre = V2(1310, 530)
        garage = gates.min { dist($0.p, centre) < dist($1.p, centre) }
        // Keep several nearby choices even after six three-stop rounds.
        for (counter, _) in counters {
            var n = 0
            for d in homes.sorted(by: { dist($0.p, counter.p) < dist($1.p, counter.p) }) where dist(d.p, counter.p) > 85 {
                if doors.contains(where: { dist($0.p, d.p) < 58 || $0.address == d.address }) { continue }
                doors.append(d)
                n += 1
                if n == 9 { break }
            }
        }
    }

    // Match the door recess chosen by TownFront.ground and HouseKit.front.
    private static func offset(_ id: Int, _ run: Int, _ i: FrontPlan.Item, _ family: Family) -> Float {
        let seed = UInt64(id) &* 64 &+ UInt64(run & 63)
        var d = RNG(seed &+ UInt64(i.s * 100) &* 37 &+ 3)
        let kind = Trade.of(i.trade).kind(&d, family), side = d.i(2)
        let (n, sx) = Town.HouseKit.shopFit(i.w), w = Town.HouseKit.shopWide[n]
        var g = RNG(UInt64((kind * 2 + side) * 10 + n + 5))
        if w > 4.2 && g.chance(0.55) { return 0 }
        let edge: Float = kind == 1 ? 0.07 : (kind == 2 ? 0.34 : 0.21)
        return g.pick([Float(-1), 1]) * (w / 2 - edge - (w < 2.5 ? 0.42 : 0.46) - 0.05) * sx
    }
}

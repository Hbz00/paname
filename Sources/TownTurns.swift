import Foundation
import simd

/// Street-level collision geometry is needed even when neither end of a turn is loaded.
final class TownClearance {
    struct Body {
        let a: V2, b: V2, radius: Float, wall: Bool
        func gap(_ p: V2) -> Float {
            dist(p, a == b ? a : closestOnSeg(a, b, p).0) - radius
        }
    }
    private var cells: [Int: [Body]] = [:]
    private static let cell: Float = 5

    init(_ town: Town) {
        let tiles = town.ready.keys.sorted()
        let groups = Many.map(tiles.count, part: 1) { i in
            TownClearance.bodies(town, tiles[i])
        }
        for group in groups {
            for body in group {
                let pad = body.radius + 2
                let a = (simd_min(body.a, body.b) - pad) / Self.cell
                let b = (simd_max(body.a, body.b) + pad) / Self.cell
                for x in Int(floor(a.x))...Int(floor(b.x)) {
                    for z in Int(floor(a.y))...Int(floor(b.y)) {
                        cells[PlanFile.key(x, z), default: []].append(body)
                    }
                }
            }
        }
    }

    func near(_ p: V2) -> [Body] {
        cells[PlanFile.key(Int(floor(p.x / Self.cell)), Int(floor(p.y / Self.cell)))] ?? []
    }

    static func bodies(_ town: Town, _ key: Int) -> [Body] {
        guard let tile = town.ready[key], let lay = town.lays[key] else { return [] }
        let o = V2(Float(tile.x), Float(tile.z)) * 256
        var result: [Body] = []
        func point(_ p: MM) -> V2 { o + V2(Float(p.x - tile.lo.x), Float(p.y - tile.lo.y)) / 1000 }
        func line(_ a: V2, _ b: V2, _ radius: Float = 0, wall: Bool = true) {
            result.append(Body(a: a, b: b, radius: radius, wall: wall))
        }
        func post(_ p: V2, _ r: Float) { line(p, p, r, wall: false) }
        for h in tile.houses where h.home {
            for (r, ring) in h.rings.enumerated() {
                for i in ring.indices {
                    if h.sides.indices.contains(r), h.sides[r].indices.contains(i), h.sides[r][i].kind == .party { continue }
                    line(point(ring[i]), point(ring[(i + 1) % ring.count]))
                }
            }
        }
        for l in tile.lines where l.p.count > 1 && (l.kind == .wall || l.kind == .fence || l.kind == .parapet && l.step > 0) {
            for i in 0..<(l.closed ? l.p.count : l.p.count - 1) {
                line(point(l.p[i]), point(l.p[(i + 1) % l.p.count]))
            }
        }
        // The quay parapet follows the drop to the lower sheet, including the sides of bridges.
        if lay.low.count > 0 {
            let ground = TileGround(lay)
            _ = TownFloor(lay, Mesh(), ground, [], town.bridges, o, bank: town.bank, areas: tile.areas)
            for w in ground.walls where !w.low { line(w.a + o, w.b + o) }
        }
        for s in town.sets where PlanFile.key(Int(floor(s.p.x / 256)), Int(floor(s.p.y / 256))) == key {
            for i in s.foot.indices { line(s.foot[i], s.foot[(i + 1) % s.foot.count]) }
        }
        for (p, d) in town.street?.stops[key] ?? [] { line(p - perp(d) * 1.15, p + perp(d) * 1.15, wall: false) }
        for (p, _, h, _) in town.street?.stalls[key] ?? [] {
            let d = headingVec(h), a = p + d * 0.62, u = perp(d) * 1.02
            line(a - u, a + u, wall: false)
        }
        for item in tile.items where item.level >= 0 && (item.id >= TownRim.id || !town.skip.contains(item.id)) {
            let p = point(item.p), u = headingVec(Float(item.turn) * .pi / 180)
            let w = Float(item.wide) / 200, l = Float(item.long) / 200
            func bar(_ half: Float, _ r: Float = 0) { line(p - u * half, p + u * half, r, wall: false) }
            switch item.kind {
            case .tree: post(p, clampf(w, 0.1, 0.45))
            case .lamp: if item.sort & 7 == 1 { post(p, item.sort >= 8 ? 0.17 : 0.11) }
            case .signal: post(p, 0.09)
            case .post: post(p, clampf(w, 0.04, 0.6))
            case .stone: post(p, 0.14)
            case .bin: post(p, 0.25)
            case .barrier:
                let d = u * max(l, 0.2)
                line(p - d, p + d)
            case .bench: bar(0.8)
            case .planter: bar(max(l - w, 0), max(w, 0.2))
            case .slot:
                switch item.sort & 15 {
                case 4, 5: bar(max(l, 0.6))
                case 9: for s in [-1, 0, 1] { post(p + u * (Float(s) * 1.28), 0.6) }
                default: break
                }
            case .mouth:
                let a = u * max(l, 1), b = perp(u) * max(w, 0.7)
                for v in [b, -b] {
                    line(p - a + v, p + a + v)
                }
                line(p - b + a, p + b + a)
            }
        }
        return result
    }
}

extension TownRoutes {
    /// Include both ends of every chord. No gap between samples exceeds half a metre.
    static func walk(_ path: [V2], _ visit: (V2) -> Bool) -> Bool {
        guard let start = path.first, visit(start) else { return false }
        for (a, b) in zip(path, path.dropFirst()) {
            let n = max(1, Int(ceil(dist(a, b) / 0.5)))
            for j in 1...n {
                if !visit(j == n ? b : mix2(a, b, Float(j) / Float(n))) { return false }
            }
        }
        return true
    }

    func audit(_ map: TownClearance, log: (String) -> Void, check: (Bool, String) -> Void) {
        var worst: [(Float, String, V2)] = []
        for size in Size.allCases {
            var runs = 0, bends = 0, walls = 0, objects = 0, blocked = 0
            var arrivals = Set<Lane>(), departures = Set<Lane>()
            func inspect(_ points: [V2], _ name: String) {
                var hitWall = false, hitObject = false, depth = -Float.infinity, place = V2.zero, obstacle = ""
                _ = Self.walk(points) { p in
                    for body in map.near(p) {
                        let d = size.radius - body.gap(p)
                        if d > 0 {
                            if body.wall { hitWall = true } else { hitObject = true }
                        }
                        if d > depth {
                            depth = d
                            place = p
                            obstacle = body.wall ? "wall" : "fixture"
                        }
                    }
                    return true
                }
                if hitWall { walls += 1 }
                if hitObject { objects += 1 }
                if depth > 0 { blocked += 1 }
                if depth.isFinite { worst.append((depth, "\(size) \(name) \(obstacle)", place)) }
            }
            for (l, path) in streets where l.size == size {
                runs += 1
                arrivals.insert(l)
                inspect(path, "edge \(l.edge) from \(l.from) lane \(l.number)")
            }
            for (turn, path) in turns where turn.incoming.size == size && !refused.contains(turn) {
                let a = turn.incoming, b = turn.outgoing
                bends += 1
                departures.insert(a)
                inspect(path, "turn \(a.edge)/\(a.number) via \(b.from) to \(b.edge)/\(b.number)")
            }
            let lost = arrivals.subtracting(departures).count
            let bans = refused.filter { $0.incoming.size == size }.count
            let total = "\(size) \(runs + bends) ways (\(runs) edges, \(bends) turns)"
            log("\(total), \(blocked) blocked, \(walls) walls, \(objects) fixtures, \(bans) refused")
            check(lost == 0, "\(size) lanes without an exit: \(lost)")
            if size.large == nil { check(walls == 0 && runs > 0 && bends > 0, "\(size) ways clear of walls") }
        }
        worst.sort { $0.0 != $1.0 ? $0.0 > $1.0 : $0.1 < $1.1 }
        for (depth, name, p) in worst.prefix(10) {
            let result = depth > 0 ? "overlap" : "clearance"
            log("\(name) \(result) " + String(format: "%.3f m at (%.2f, %.2f)", abs(depth), p.x, p.y))
        }
    }
}

extension SelfTest {
    static func townTurns(_ town: Town) {
        guard let routes = town.routes else { return check(false, "town turns needs a surveyed plan") }
        let start = Town.clock
        routes.audit(TownClearance(town), log: log, check: check)
        let elapsed = Town.clock - start
        check(elapsed < 60, String(format: "town turns took %.3f s", elapsed))
    }
}

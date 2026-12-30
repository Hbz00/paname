import simd
import Foundation

/// The small map written as a plan file, the same kind the large town is loaded from. For trials of the loader with a second layout, one that lies on both sides of the origin.
/// Simplified on purpose: a block becomes one house round its yard, without the monuments and the street furniture.
extension City {
    func plan() -> (PlanFile, [PlanTile]) {
        func R(_ p: V2) -> MM { MM(Int((p.x * 1000).rounded()), Int((p.y * 1000).rounded())) }
        func ring(_ q: [V2]) -> [MM] {
            var r: [MM] = []
            for p in q.map(R) where r.last != p { r.append(p) }
            while r.count > 1 && r.first == r.last { r.removeLast() }
            return area2(r) < 0 ? r.reversed() : r
        }
        func big(_ r: [[MM]]) -> [MM]? {
            r.max { abs(area2($0)) < abs(area2($1)) }.flatMap {
                $0.count > 2 && abs(area2($0)) > 30_000_000 ? (area2($0) < 0 ? $0.reversed() : $0) : nil
            }
        }
        var f = PlanFile()
        f.name = "Carte compacte"
        f.credits = "PANAME"
        f.nodes = roads.nodes.map { PlanNode(p: R($0.p)) }
        var known: [String: Int] = [:]
        for e in roads.edges {
            if known[e.name] == nil {
                known[e.name] = f.names.count
                f.names.append(e.name)
            }
            f.edges.append(
                PlanEdge(
                    a: e.a, b: e.b, cls: e.cls == 4 ? 2 : e.cls, wide: Int((e.w * 100).rounded()),
                    flags: (e.oneway ? PlanEdge.oneway : 0) | (e.bridge ? PlanEdge.bridge : 0) | (e.dead ? PlanEdge.closed : 0),
                    name: known[e.name]!))
        }
        let size = Float(PlanTile.size) / 1000
        var lo = V2(1e9, 1e9), hi = -lo
        for n in roads.nodes {
            lo = simd_min(lo, n.p - 40)
            hi = simd_max(hi, n.p + 40)
        }
        let x0 = Int(floor(lo.x / size)), x1 = Int(floor(hi.x / size)), z0 = Int(floor(lo.y / size)), z1 = Int(floor(hi.y / size)),
            w = x1 - x0 + 1
        func high(_ x: Int, _ z: Int, _ i: Int) -> Int {
            let px = Float(x) * size + Float(i % 17) * 16, pz = Float(z) * size + Float(i / 17) * 16
            return Int((City.ground(V2(px, pz)) * 100).rounded())
        }
        var tiles: [PlanTile] = []
        for z in z0...z1 { for x in x0...x1 { tiles.append(PlanTile(x: x, z: z, heights: (0..<289).map { high(x, z, $0) })) } }
        func each(_ r: [[MM]], _ g: (Int) -> Void) {
            let b = r[0], s = PlanTile.size
            func d(_ a: Int) -> Int { Int((Double(a) / Double(s)).rounded(.down)) }
            for z in max(z0, d(b.map(\.y).min()!))...min(z1, d(b.map(\.y).max()!)) {
                for x in max(x0, d(b.map(\.x).min()!))...min(x1, d(b.map(\.x).max()!)) {
                    let i = (z - z0) * w + x - x0
                    if PlanFile.touches(r, tiles[i].lo, tiles[i].hi) { g(i) }
                }
            }
        }
        var id = 0
        func lay(_ k: Ground, _ r: [[MM]], level: Int = 0, h: Int = 0) {
            id += 1
            let a = PlanArea(id: id, kind: k, level: level, h: h, rings: r)
            each(r) { tiles[$0].areas.append(a) }
        }
        // the river between its quays; what lies beyond the last streets
        for q in roads.faces {
            switch q.kind {
            case .water:
                let r = ring(roads.pts(q))
                if let k = big(Flat.shrink([r], 6_500)) { lay(.walk, [k]) }
                if let k = big(Flat.shrink([r], 10_000)) {
                    lay(.open, [k])
                    lay(.quay, [k], level: -1, h: -480)
                }
                if let k = big(Flat.shrink([r], 19_000)) { lay(.water, [k], level: -1, h: -640) }
            case .void:
                let r = ring(roads.pts(q))
                if r.count > 2 {
                    let a = MM(x0 * PlanTile.size - 9_000, z0 * PlanTile.size - 9_000),
                        b = MM((x1 + 1) * PlanTile.size + 9_000, (z1 + 1) * PlanTile.size + 9_000)
                    if let k = big(Flat.shrink([r], -9_000)) { lay(.lawn, [[a, MM(b.x, a.y), b, MM(a.x, b.y)], k.reversed()]) }
                }
            default: break
            }
        }
        // blocks, each with its pavement, its house round the yard, or its garden
        for (n, b) in blocks.enumerated() where b.curb.count > 2 {
            let k = ring(b.curb)
            lay(.walk, [k])
            let isBlock = b.kind == .block && b.facade.count > 2, front = isBlock ? ring(b.facade) : (big(Flat.shrink([k], 4_000)) ?? k)
            f.blocks.append(PlanBlock(id: n, kind: isBlock ? .yard : .lawn, kerb: k, front: front))
            lay(isBlock ? .yard : .lawn, [front])
            if !isBlock { continue }
            let
                mine = world.blds.filter {
                    let p = V2($0.center.x, $0.center.z)
                    return PlanFile.touches([k], R(p), R(p))
                }, base = Int((front.map { City.ground(V2(Float($0.x), Float($0.y)) / 1000) }.min()! * 100).rounded()),
                top = mine.isEmpty ? 18 : mine.reduce(Float(0)) { $0 + $1.top } / Float(mine.count), tall = max(900, Int(top * 100) - base)
            let yard = big(Flat.shrink([front], 11_500)), rings = [front] + (yard.map { [$0.reversed()] } ?? []),
                house = PlanHouse(
                    id: n * 1024, rings: rings,
                    sides: rings.enumerated().map { i, r in r.map { _ in PlanSide(kind: i == 0 ? .street : .yard) } }, base: base,
                    tall: tall, floors: max(2, (tall - 100) / 320), age: b.style == 0 ? 3 : 2, roof: b.style == 0 ? 1 : 2)
            let c = R(b.center), s = PlanTile.size, hx = min(max(Int((Double(c.x) / Double(s)).rounded(.down)), x0), x1),
                hz = min(max(Int((Double(c.y) / Double(s)).rounded(.down)), z0), z1), home = (hz - z0) * w + hx - x0
            tiles[home].houses.append(house)
            each(rings) {
                if $0 != home {
                    tiles[$0].houses.append(PlanHouse(id: house.id, home: false, rings: rings, tall: 0, floors: 0, age: 0, roof: 0))
                }
            }
        }
        // lamps, parked cars, trees, benches
        var item = 0
        func set(_ k: PlanItem.Kind, _ p: V2, _ turn: Float, _ size: Int = 0) {
            item += 1
            let x = Int(floor(p.x / self.tile)), z = Int(floor(p.y / self.tile))
            if x < x0 || x > x1 || z < z0 || z > z1 { return }
            tiles[(z - z0) * w + x - x0].items.append(
                PlanItem(id: item, kind: k, p: R(p), turn: Int((turn * 180 / .pi).rounded()), size: size))
        }
        for l in lamps { set(.lamp, V2(l.x, l.z), 0) }
        for s in slots { set(.slot, s.p, s.h) }
        for (_, _, list) in world.cells {
            for q in list {
                let tree = mTree.contains(q.model)
                if tree || q.model == mBench {
                    set(
                        tree ? .tree : .bench, V2(q.p.x, q.p.z), atan2(q.inst.r0.z, q.inst.r0.x),
                        tree ? Int(simd_length(V3(q.inst.r0.y, q.inst.r1.y, q.inst.r2.y)) * 1000) : 0)
                }
            }
        }
        return (f, tiles)
    }
    private var tile: Float { Float(PlanTile.size) / 1000 }
}

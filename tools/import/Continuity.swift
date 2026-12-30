import Foundation
import CryptoKit

// Build from the released survey, never from a previous output file. This also makes a clean build reproducible.
struct District {
    // Only the exact release bytes qualify. An old sixth output or a stale test plan
    // must never be used as the reference for a later import.
    static func released(_ url: URL) -> District? {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe),
            data.count == 2_221_808,
            SHA256.hash(data: data).map({ String(format: "%02x", $0) }).joined()
                == "7667b41b08f91dac93fbb60271595e426456868f1830e607e48e3d18da78b52e",
            let f = PlanFile.read(data)
        else { return nil }
        return District(f, f.places.compactMap { f.tile($0.0, $0.1) })
    }
    let file: PlanFile
    let houses: [Int: PlanHouse]
    let items: [PlanItem]
    var walk: [MM: Int] = [:]
    var road: [MM: Int] = [:]
    var grid: [MM: Int] = [:]
    var borders: [MM: [MM]] = [:]
    let pavement = Segs(5000)

    init(_ f: PlanFile, _ tiles: [PlanTile]) {
        file = f
        houses = Dictionary(uniqueKeysWithValues: tiles.flatMap(\.houses).filter(\.home).map { ($0.id, $0) })
        items = tiles.flatMap(\.items)
        var indexed = Set<Int>()
        for tile in tiles {
            for (i, h) in tile.heights.enumerated() {
                let p = tile.lo + MM(i % PlanTile.side * PlanTile.step, i / PlanTile.side * PlanTile.step)
                grid[p] = h
            }
            for a in tile.areas where a.level == 0 && indexed.insert(a.id).inserted {
                for (r, y) in zip(a.rings, a.y) {
                    if !a.kind.driven && !y.isEmpty {
                        for i in r.indices {
                            let p = r[i], q = r[(i + 1) % r.count]
                            borders[p, default: []].append(q)
                            pavement.add(D(p), D(q))
                        }
                    }
                    for (p, h) in zip(r, y) {
                        if a.kind.driven { road[p] = h } else { walk[p] = h }
                    }
                }
            }
        }
    }

    struct StreetPiece: Hashable {
        var a: MM, b: MM, start: Int, end: Int, flags: Int, wide: Int, name: String, cls: Int
        init(_ f: PlanFile, _ e: PlanEdge) {
            a = f.nodes[e.a].p
            b = f.nodes[e.b].p
            start = f.nodes[e.a].y
            end = f.nodes[e.b].y
            flags = e.flags
            wide = e.wide
            name = f.names[e.name]
            cls = e.cls
        }
    }

    func compare(_ other: District) -> [String] {
        let byID = Dictionary(uniqueKeysWithValues: other.items.map { ($0.id, $0) })
        let streets = Set(other.file.edges.map { StreetPiece(other.file, $0) })
        let ends = Set(streets.map { Side(a: $0.a, b: $0.b) })
        var out: [String] = []
        for core in [true, false] {
            func take(_ p: MM) -> Bool { !core || Area.core(p) }
            let old = houses.values.filter { take(R(middle($0.rings[0]))) }
            let same = old.filter { $0 == other.houses[$0.id] }
            let things = items.filter { take($0.p) }
            let edges = file.edges.map { StreetPiece(file, $0) }.filter { take($0.a) && take($0.b) }
            func position(_ h: PlanHouse, _ s: PlanSpot) -> MM {
                let r = h.rings[s.ring], a = D(r[s.side]), b = D(r[(s.side + 1) % r.count])
                return R(a + unit(b - a) * Double(s.at * 10))
            }
            var moved = 0, doors = 0, kept = 0, missing = 0, walls = 0, height = 0, facades = 0
            for h in old {
                let q = other.houses[h.id]
                for s in h.more?.spots ?? [] where s.kind != .shop {
                    doors += 1
                    guard let q,
                        let spot = q.more?.spots.first(where: {
                            $0.kind == s.kind && position(q, $0) == position(h, s)
                        })
                    else {
                        moved += 1
                        continue
                    }
                    if spot.wide == s.wide && spot.sill == s.sill && spot.steps == s.steps { kept += 1 }
                }
                guard let q else {
                    missing += 1
                    continue
                }
                if h.rings != q.rings { walls += 1 }
                if h.base != q.base || h.tall != q.tall { height += 1 }
                if h.more != q.more || h.sides != q.sides || h.age != q.age || h.floors != q.floors || h.roof != q.roof { facades += 1 }
            }
            let at = edges.filter { ends.contains(Side(a: $0.a, b: $0.b)) || ends.contains(Side(a: $0.b, b: $0.a)) }
            let gridPoints = grid.keys.filter(take)
            let changed = edges.filter { !streets.contains($0) }
            let lost = things.filter { byID[$0.id] == nil }
            let changedThings = things.filter { byID[$0.id] != $0 }
            let changedNames = Set(changed.map(\.name)).sorted().joined(separator: ", ")
            let changedKinds = Set(changedThings.map { String(describing: $0.kind) }).sorted().joined(separator: ", ")
            out += [
                core ? "First district, at least 40 m inside" : "First district including the cut rim",
                "  unchanged houses \(same.count)/\(old.count), doors and gates \(kept)/\(doors), "
                    + "street pieces \(edges.count - changed.count)/\(edges.count), things "
                    + "\(things.count - changedThings.count)/\(things.count)",
                "  moved or missing doors and gates \(moved), different width, sill or steps \(doors - kept - moved)",
                "  changed street geometry \(edges.count - at.count), other changes \(changed.count - edges.count + at.count)",
                "  affected streets \(changedNames)",
                "  missing item IDs \(lost.count), changed records \(changedThings.count - lost.count) \(changedKinds)",
                "  differences (may overlap): missing house IDs \(missing), outlines \(walls), base or eaves \(height), sides, "
                    + "roof, floors or details \(facades)",
                "  street endpoints unchanged \(at.count), matching grid heights "
                    + "\(gridPoints.filter { grid[$0] == other.grid[$0] }.count)/\(gridPoints.count)"
            ]
        }
        return out
    }
}

extension Town {
    func restoreItems() {
        guard let old = district else { return }
        // Serial numbers used to depend on all preceding categories. Reserve that entire range.
        var byPoint: [MM: [PlanItem]] = [:]
        for i in old.items.sorted(by: { $0.id > $1.id }) { byPoint[i.p, default: []].append(i) }
        var next = old.items.map(\.id).max() ?? 0
        // Changes to a street direction can turn a signal or rotate a row of bays.
        // The original item, including its turn, belongs to the original position.
        items.removeAll { Area.core($0.p) }
        for i in items.indices {
            let item = items[i]
            if let j = byPoint[item.p]?.lastIndex(where: { $0.kind == item.kind }) {
                let previous = byPoint[item.p]!.remove(at: j)
                items[i].id = previous.id
            } else {
                next += 1
                items[i].id = next
            }
        }
        items += old.items.filter { Area.core($0.p) }.sorted { $0.id < $1.id }
    }

    func restoreHouses() {
        guard let old = district else { return }
        for i in built.indices {
            let b = built[i]
            guard let h = old.houses[b.id], Area.core(R(middle(h.rings[0]))), let more = h.more else { continue }
            // The wall simplifier can retain different intermediate corners along
            // the same straight front. Spot offsets refer to the released corners.
            if h.rings != b.rings {
                guard h.rings.count == b.rings.count,
                    zip(h.rings, b.rings).allSatisfy({ a, c in
                        a.allSatisfy { away(D($0), c) <= 7.0 } && c.allSatisfy { away(D($0), a) <= 7.0 }
                    })
                else { continue }
                built[i].rings = h.rings
                built[i].kind = h.sides.map { $0.map(\.kind) }
                built[i].party = h.rings.enumerated().map { r, ring in
                    ring.indices.map { j in
                        guard h.sides[r][j].kind == .party else { return -1 }
                        let p = (D(ring[j]) + D(ring[(j + 1) % ring.count])) / 2
                        let nearest = b.rings[r].indices.min { a, c in
                            let u = b.ends(r, a), v = b.ends(r, c)
                            return len(onto(u.0, u.1, p).0 - p) < len(onto(v.0, v.1, p).0 - p)
                        }
                        return nearest.map { b.party[r][$0] } ?? -1
                    }
                }
            }
            built[i].base = Double(h.base)
            built[i].tall = h.tall
            built[i].floors = h.floors
            built[i].age = h.age
            built[i].roof = h.roof
            built[i].more = more
            built[i].door = more.spots.first { $0.kind == .gate } ?? more.spots.first { $0.kind == .door } ?? more.spots.first
        }
    }
}

extension Town {
    // A straight wall can have several nearly collinear height samples. Carry
    // the pavement's original corners along with the corresponding house wall.
    func restoreFrontages() {
        guard let old = district else { return }
        func chain(_ p: [MM]) -> [MM]? {
            let end = p.last!
            var result = [p[0]]
            while result.count <= p.count + 20 {
                let a = result.last!
                guard let next = old.borders[a] else { return nil }
                if next.contains(end) {
                    result.append(end)
                    break
                }
                guard next.count == 1, !result.contains(next[0]) else { return nil }
                result.append(next[0])
            }
            guard result.last == end, p != result else { return nil }
            func follows(_ points: [MM], _ wall: [MM]) -> Bool {
                points.allSatisfy { v in
                    zip(wall, wall.dropFirst()).contains { a, b in len(onto(D(a), D(b), D(v)).0 - D(v)) < 8 }
                }
            }
            return follows(p, result) && follows(result, p) ? result : nil
        }
        for (i, q) in street.parts.enumerated() where !q.label.kind.driven && q.label.kind != .house {
            for (r, ring) in q.rings.enumerated() {
                let beside = q.beside[r]
                var points: [MM] = [], neighbours: [Int32] = []
                var j = 0
                while j < ring.count {
                    let other = Int(beside[j])
                    var end = j + 1
                    // A house at the rim can have one end of a wall in the core.
                    // The decision to keep its corners belongs to the whole house.
                    if other >= 0, street.parts[other].label.kind == .house, old.borders[ring[j]] != nil, Area.core(ring[j]),
                        let house = old.houses[street.parts[other].label.id], Area.core(R(middle(house.rings[0])))
                    {
                        while end < ring.count && beside[end] == beside[j] && old.borders[ring[end]] == nil { end += 1 }
                        let p = Array(ring[j..<end]) + [ring[end % ring.count]]
                        if let restored = chain(p) {
                            points += restored.dropLast()
                            neighbours += Array(repeating: beside[j], count: restored.count - 1)
                            j = end
                            continue
                        }
                    }
                    points.append(ring[j])
                    neighbours.append(beside[j])
                    j += 1
                }
                street.parts[i].rings[r] = points
                street.parts[i].beside[r] = neighbours
            }
        }
    }
}

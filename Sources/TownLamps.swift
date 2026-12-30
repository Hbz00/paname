import simd

/// The city lists its own street lamps, and the list ends where the district ends. Streets that would lie in the dark get lamps of the plain kind.
enum TownLamps {
    static let first = 880_000_000  // ids of what is added; the rim of the town counts from 900 million
    static let reach: Float = 30  // nobody walks further than this from a lamp

    static func fill(_ tiles: inout [(PlanTile, TownLay)], _ walk: TownWalk, what: (V2) -> Ground?) -> Int {
        let cell: Float = 40
        var lamps: [Int: [V2]] = [:], things: [Int: [(V2, Float)]] = [:], home: [Int: Int] = [:]
        for (n, t) in tiles.enumerated() {
            home[PlanFile.key(t.0.x, t.0.z)] = n
            for i in t.0.items where i.level >= 0 {
                let p = TownMend.m(i.p)
                things[City.key(p, 8), default: []].append((p, i.kind == .tree || i.kind == .mouth ? 2.4 : i.kind == .post ? 0.5 : 1.1))
                if i.kind == .lamp && i.sort & 7 < 3 { lamps[City.key(p, cell), default: []].append(p) }
            }
        }
        func around(_ p: V2, _ size: Float) -> [Int] {
            (-1...1).flatMap { x in (-1...1).map { City.key(p + V2(Float(x), Float($0)) * size, size) } }
        }
        func lit(_ p: V2) -> Bool { around(p, cell).contains { lamps[$0]?.contains { dist($0, p) < reach } == true } }
        func free(_ p: V2) -> Bool {
            !around(p, 8).contains { things[$0]?.contains { dist($0.0, p) < $0.1 } == true }
                && (0..<8).allSatisfy { what(p + headingVec(Float($0) * .pi / 4) * 0.32) == .walk }
        }
        /// just inside the kerb on one side of somebody who walks there
        func kerb(_ c: V2, _ n: V2) -> V2? {
            for s in stride(from: Float(0.2), to: 7, by: 0.15) {
                guard let g = what(c + n * s) else { return nil }
                if g == .walk || g == .square { continue }
                return g == .road || g == .setts ? c + n * (s - 0.55) : nil
            }
            return nil
        }
        /// where the wall of a house meets the pavement, for streets too narrow for a mast
        func wall(_ c: V2, _ n: V2) -> V2? {
            for s in stride(from: Float(0.2), to: 5, by: 0.05) {
                guard let g = what(c + n * s) else { return nil }
                if g == .walk || g == .square { continue }
                return g == .house ? c + n * (s - 0.05) : nil
            }
            return nil
        }
        var added = 0
        for a in walk.p.indices {
            for w in walk.at[a] where w.kind == 0 && w.to > a && !w.garden {
                let p = walk.p[a], q = walk.p[w.to], long = dist(p, q)
                if long < 0.5 { continue }
                let u = (q - p) / long
                for s in stride(from: Float(0), through: long, by: 2.5) {
                    let c = p + u * s
                    if lit(c) { continue }
                    let sides = [perp(u), -perp(u)]
                    let mast = sides.compactMap { n in kerb(c, n).map { ($0, n) } }.first { free($0.0) }
                    guard let (x, n) = mast ?? sides.compactMap({ n in wall(c, n).map { ($0, -n) } }).first,
                        let t = home[PlanFile.key(Int(floor(x.x / 256)), Int(floor(x.y / 256)))]
                    else { continue }
                    tiles[t].0.items.append(
                        PlanItem(
                            id: first + added, kind: .lamp, p: MM(Int(x.x * 1000), Int(x.y * 1000)),
                            turn: Int((headingOf(n) * 180 / .pi).rounded()), size: mast == nil ? 560 : 650, sort: mast == nil ? 0 : 1,
                            wide: 2700))
                    lamps[City.key(x, cell), default: []].append(x)
                    things[City.key(x, 8), default: []].append((x, 1.1))
                    added += 1
                }
            }
        }
        return added
    }
}

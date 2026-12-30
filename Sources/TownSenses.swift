import Foundation
import simd

/// Built on the tile worker. Only tiles in Town.tiles answer queries, even while old worlds wait for the GPU.
struct TownSenses {
    /// pool: middle of a basin in a garden or on a square; mouth: stairs of the metro
    enum Kind: Int { case tree, cover, grate, plate, flock, pool, mouth }
    private var cells: [Int: [V2]] = [:]

    private mutating func add(_ kind: Kind, _ p: V2) {
        cells[City.key(p, 32) * 8 + kind.rawValue, default: []].append(p)
    }

    init() {}
    init(_ placed: [Placed], _ kit: TownKit, _ ground: TileGround, mouths: [V2] = []) {
        let lay = ground.lay
        let origin = V2(Float(lay.x), Float(lay.z)) * 256
        var trees = Set(kit.trees), plates = Set<Int>()
        if let m = kit.things {
            trees.formUnion([m[.poplar], m[.chestnut], m[.small], m[.conifer]])
            plates = [m[.lid], m[.twin], m[.valve], m[.gully]]
        }
        var anchors: [V2] = []
        for item in placed {
            let m = item.model, p = V2(item.p.x, item.p.z) + origin
            if trees.contains(m) {
                add(.tree, p)
                anchors.append(p)
            } else if m == kit.bench {
                anchors.append(p)
            } else if m == kit.things?[.cover] {
                add(.cover, p)
            } else if m == kit.things?[.grate] {
                add(.grate, p)
            } else if plates.contains(m) {
                add(.plate, p)
            }
        }
        anchors += kit.street?.cafes[PlanFile.key(lay.x, lay.z)] ?? []
        for p in Flock.places(anchors, origin, ground, kit.street) { add(.flock, p) }
        for p in mouths { add(.mouth, p) }
        // water at street level lies in basins, the Seine is one level down
        var basins: [Int32: (V2, Float)] = [:]
        let top = lay.top
        for i in top.kind.indices where top.kind[i] == .water {
            let a = top.p(i, 0), b = top.p(i, 1), c = top.p(i, 2), s = abs(cross2(b - a, c - a)) / 2, o = basins[top.area[i]] ?? (.zero, 0)
            basins[top.area[i]] = (o.0 + (a + b + c) / 3 * s, o.1 + s)
        }
        for (p, s) in basins.values where s > 4 { add(.pool, p / s + origin) }
    }

    static func near(_ town: Town, _ kind: Kind, _ p: V2, _ r: Float) -> [V2] {
        var found: [V2] = []
        // Eight cells on each side of a tile. Floor also works north of the plan origin.
        let x0 = Int(floor((p.x - r) / 32)), z0 = Int(floor((p.y - r) / 32))
        let x1 = Int(floor((p.x + r) / 32)), z1 = Int(floor((p.y + r) / 32))
        for x in x0...x1 {
            for z in z0...z1 {
                guard let tile = town.tiles[PlanFile.key(x >> 3, z >> 3)] else { continue }
                let key = City.key(V2(Float(x), Float(z)) * 32, 32) * 8 + kind.rawValue
                for q in tile.senses.cells[key] ?? [] where simd_distance_squared(q, p) < r * r { found.append(q) }
            }
        }
        return found
    }
}

import simd

/// The surveyed ground under one body, square metre by square metre. Keep the triangle order at kerbs and tile seams.
final class FallGround {
    private struct Triangle {
        let a: V2, b: V2, c: V2
        let ab: V2, bc: V2, ca: V2, twiceArea: Float
        let heights: V3, base: V3
        let open: Bool, stepped: Bool
        let kind: Ground, area: Int
        init(_ lay: TownLay, _ layer: TownLay.Layer, _ i: Int, _ a: V2, _ b: V2, _ c: V2) {
            self.a = a
            self.b = b
            self.c = c
            // Thousands of skin points use the same three edges on a flight of stairs.
            ab = b - a
            bc = c - b
            ca = a - c
            twiceArea = cross2(ab, c - a)
            let k = i * 3
            func slopes(_ v: [Float]) -> V3 { V3(v[k], v[k + 1] - v[k], v[k + 2] - v[k]) }
            heights = slopes(layer.y)
            base = slopes(layer.base)
            kind = layer.kind[i]
            area = Int(layer.area[i])
            open = kind == .open
            stepped = lay.stepped(layer, i)
        }

        // Use the same arithmetic as Layer.level, including rounding at the kerb.
        @inline(__always) func high(
            _ p: V2, raised: Bool, terrace: ((V2, Float, Ground, Int) -> Float?)?, covered: ((V2) -> Float?)?
        ) -> Float {
            let offset = p - a
            func weight(_ edge: V2) -> Float {
                if twiceArea < 1e-6 { return 0 }
                return min(max(side(edge, offset) / twiceArea, -0.02), 1.02)
            }
            let w = weight(ca), u = weight(ab)
            let raw = heights.x + heights.y * w + heights.z * u
            let h = (kind == .house ? covered?(p) : nil) ?? terrace?(p, raw, kind, area) ?? (stepped ? TownLay.tread(raw) : raw)
            if !raised { return h }
            let lift = h - (base.x + base.y * w + base.z * u)
            return (h - lift) + lift
        }

        @inline(__always) private func side(_ edge: V2, _ offset: V2) -> Float {
            edge.x * offset.y - edge.y * offset.x
        }

        @inline(__always) func contains(_ p: V2) -> Bool {
            side(ab, p - a) >= -1e-3 && side(bc, p - b) >= -1e-3 && side(ca, p - c) >= -1e-3
        }
    }
    /// one square metre
    private struct Cell {
        var x = Int.min, z = Int.min
        var origin = V2.zero
        var terrace: ((V2, Float, Ground, Int) -> Float?)?, covered: ((V2) -> Float?)?
        var top: [Triangle] = [], low: [Triangle] = []
    }
    // One step asks at the new place, at the last one and on the way between them: metres apart after a hard push. So a metre is read when a point first asks for it, wherever that is,
    // and kept until another one 16 m away needs its room
    private static let side = 16
    private let cells = UnsafeMutablePointer<Cell>.allocate(capacity: side * side)
    private weak var owner: Town?
    private var surveyed = false
    init() { cells.initialize(repeating: Cell(), count: FallGround.side * FallGround.side) }
    deinit {
        cells.deinitialize(count: FallGround.side * FallGround.side)
        cells.deallocate()
    }

    /// before a step: is there a survey, and is it still the same?
    func prepare() {
        surveyed = City.town?.rim != nil
        if owner === City.town { return }
        owner = City.town
        for i in 0..<FallGround.side * FallGround.side { cells[i] = Cell() }
    }

    private func read(_ x: Int, _ z: Int) -> Cell {
        var cell = Cell()
        (cell.x, cell.z) = (x, z)
        let start = V2(Float(x), Float(z))
        guard let town = City.town, let (lay, p) = town.lay(start) else { return cell }
        cell.terrace = lay.terrace
        if !lay.covers.isEmpty { cell.covered = lay.covered }
        cell.origin = start - p
        func collect(_ l: TownLay.Layer) -> [Triangle] {
            var list: [Triangle] = []
            // Each metre lies wholly in one survey cell. Keep its original tie breaks.
            l.touch(p, p) { j in
                let a = l.p(j, 0), b = l.p(j, 1), c = l.p(j, 2)
                func outside(_ a: V2, _ b: V2) -> Bool {
                    let d = b - a
                    return cross2(d, p + 0.5 - a) < -0.5 * (abs(d.x) + abs(d.y)) - 0.003
                }
                if outside(a, b) || outside(b, c) || outside(c, a) { return }
                list.append(Triangle(lay, l, j, a, b, c))
            }
            return list
        }
        cell.top = collect(lay.top)
        if cell.top.contains(where: \.open) { cell.low = collect(lay.low) }
        return cell
    }

    @inline(__always) func high(_ p: V2) -> Float {
        if surveyed {
            let x = Int(p.x.rounded(.down)), z = Int(p.y.rounded(.down)), n = FallGround.side
            let cell = cells + ((z & (n - 1)) * n + (x & (n - 1)))
            if cell.pointee.x != x || cell.pointee.z != z { cell.pointee = read(x, z) }
            let local = p - cell.pointee.origin
            for i in cell.pointee.top.indices where cell.pointee.top[i].contains(local) {
                let t = cell.pointee.top[i]
                if !t.open { return t.high(local, raised: true, terrace: cell.pointee.terrace, covered: cell.pointee.covered) }
                for j in cell.pointee.low.indices where cell.pointee.low[j].contains(local) {
                    return cell.pointee.low[j].high(local, raised: false, terrace: cell.pointee.terrace, covered: cell.pointee.covered)
                }
                return t.high(local, raised: false, terrace: cell.pointee.terrace, covered: cell.pointee.covered)
            }
        }
        return Floor.high(p)
    }

    func depth(
        _ points: [FallSkin.Point], _ palette: [simd_float4x4], _ m: simd_float4x4, _ patch: V2, _ bounds: [Float],
        _ seed: Float
    ) -> Float {
        var low = seed
        for v in points {
            let p = m * v.at(palette), x = V2(p.x, p.z), at = (x - patch) * 4
            if at.x >= 0 && at.y >= 0 && at.x < 16 && at.y < 16 {
                if p.y + low > bounds[Int(at.x) + Int(at.y) * 16] { continue }
            }
            low = max(low, high(x) - p.y)
        }
        return low
    }
}

/// Keep the narrow phase in TileGround. Seams and the lower river bank still need the full town query.
final class FallContacts {
    private var at = V2.zero, origin = V2.zero
    private var walls: [Int32] = [], posts: [Int32] = []
    private var solids: [(Solids, Int)] = []
    private var ground: TileGround?
    private var revision = -1
    private weak var owner: Town?

    func prepare(_ p: V2) {
        guard let town = City.town, town.rim != nil else {
            ground = nil
            return
        }
        if owner === town && revision == town.revision && dist(at, p) < 0.45 { return }
        owner = town
        revision = town.revision
        at = p
        ground = nil
        walls.removeAll(keepingCapacity: true)
        posts.removeAll(keepingCapacity: true)
        solids.removeAll(keepingCapacity: true)
        let x = Int(floor(p.x / 256)), z = Int(floor(p.y / 256))
        guard let g = town.tiles[PlanFile.key(x, z)]?.ground, town.edge.has(x, z) else { return }
        if let border = town.rim?.outline, !border.contains(p) || border.crosses(p - 2, p + 2) { return }
        origin = V2(Float(x), Float(z)) * 256
        let local = p - origin
        var layered = false
        if g.lay.low.count > 0 {
            let top = g.lay.top
            top.touch(local - 2, local + 2) { i in
                if top.under[i] || top.kind[i] == .open { layered = true }
            }
        }
        if layered { return }
        ground = g
        g.nearby(local, walls: &walls, posts: &posts)
        town.near(p, 2.5) { s, i in
            if s.shapes[i].n >= 3 { solids.append((s, i)) }
        }
    }

    // A long, uninterrupted facade needs only a signed distance per skin point.
    func plane(_ p: V2, _ y: Float) -> (V2, V2)? {
        guard posts.isEmpty, solids.isEmpty else { return nil }
        return facade(p, y)
    }

    // A post needs its own collision test, but doesn't make the wall safe to kneel through.
    func facade(_ p: V2, _ y: Float) -> (V2, V2)? {
        guard let ground, walls.count == 1 else { return nil }
        let w = ground.walls[Int(walls[0])]
        guard !w.thin, !w.low, y + 1.6 >= w.lo else { return nil }
        let axis = norm(w.b - w.a), along = simd_dot(p - origin - w.a, axis)
        guard along > 1.6, along < dist(w.b, w.a) - 1.6 else { return nil }
        return (origin + w.a, perp(axis))
    }

    /// A quick limb can pass the face of a wall within one step. The shortest way back out for a point up to 30 cm behind it
    func out(_ p: V2, _ y: Float) -> V2? {
        guard let ground else { return nil }
        var best: Float = 0.3, way: V2?
        for i in walls {
            let w = ground.walls[Int(i)]
            if w.thin || w.low || y + 1.6 < w.lo { continue }
            let axis = norm(w.b - w.a), inward = perp(axis), q = p - origin - w.a
            let along = simd_dot(q, axis), deep = simd_dot(q, inward)
            if along < 0 || along > dist(w.a, w.b) || deep < 0 || deep >= best { continue }
            best = deep
            way = -inward * (deep + 0.01)
        }
        return way
    }

    func resolve(_ city: City, _ p: V2, _ radius: Float, _ y: Float, _ over: Float) -> (V2, V2)? {
        var q = p - origin, n = V2.zero
        guard let ground, dist(at, p) + radius < 1.9, min(q.x, q.y, 256 - q.x, 256 - q.y) > radius else {
            return city.resolve(p, radius, y: y, over: over)
        }
        var hit = ground.push(&q, radius, &n, y, false, walls, posts)
        q = hit ? q + origin : p
        if hit && dist(p, q) > radius + 0.05 { return city.resolve(p, radius, y: y, over: over) }
        let base = q
        for (s, i) in solids {
            let h = s.span[i], body = s.shapes[i]
            if h.x >= y + 1.6 || h.y <= y + 0.25 { continue }
            let reach = radius + body.R + body.r
            if simd_distance_squared(body.c, base) >= reach * reach { continue }
            if s.push(i, &q, radius, &n) {
                // Adjacent cells can visit overlapping solids in a different order.
                if solids.count > 1 || dist(p, q) > radius + 0.05 { return city.resolve(p, radius, y: y, over: over) }
                hit = true
            }
        }
        return hit ? (q, norm(n)) : nil
    }
}

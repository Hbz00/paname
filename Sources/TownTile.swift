import Metal
import simd
import Foundation

/// Short lists of numbers for the cells of a grid. While they grow every cell has its own; `pack` lays them end to end, since a town of them is two hundred thousand small blocks.
struct CellLists {
    private var open: [[Int32]], from: [Int32] = [], all: [Int32] = []
    init(_ n: Int) { open = Array(repeating: [], count: n) }
    mutating func add(_ i: Int32, to c: Int) {
        if open.isEmpty { open = (0..<from.count - 1).map { Array(self[$0]) } }
        open[c].append(i)
    }
    mutating func pack() {
        if open.isEmpty { return }
        from = [0]
        from.reserveCapacity(open.count + 1)
        all = []
        all.reserveCapacity(open.reduce(0) { $0 + $1.count })
        for l in open {
            all += l
            from.append(Int32(all.count))
        }
        open = []
    }
    @inline(__always) subscript(_ c: Int) -> ArraySlice<Int32> { open.isEmpty ? all[Int(from[c])..<Int(from[c + 1])] : open[c][...] }
}

/// What one bumps into on one square. Coordinates are metres from its north-west corner; what lies underfoot is in `lay`.
final class TileGround {
    struct Wall {
        var a: V2, b: V2, top: Float, lo: Float = -100
        var low = false  // Only people on the river bank meet it.
        var thin = false  // Both sides are free, as at a fence.
        var hedge = false
    }
    let lay: TownLay
    private(set) var walls: [Wall] = [], posts: [(p: V2, r: Float, low: Bool)] = []
    private var wallCells = CellLists(wn * wn), postCells = CellLists(wn * wn)
    static let wn = 32, wc: Float = 8
    init(_ l: TownLay) {
        lay = l
    }
    /// nothing more will stand here
    func pack() {
        wallCells.pack()
        postCells.pack()
        edges.pack()
        walls.trim()
        posts.trim()
        steps.trim()
    }
    private struct Step { let a: V2, b: V2, n: V2, up: V2, y: V2 }
    private var steps: [Step] = [], edges = CellLists(wn * wn)
    func riser(_ a: V2, _ b: V2, _ u: Float, _ v: Float, _ h: Float, _ k: Float, _ n: V2? = nil) {
        if max(u, v) < 0.001 || dist(a, b) < 0.001 { return }
        let i = Int32(steps.count)
        steps.append(Step(a: a, b: b, n: n ?? perp(norm(b - a)), up: V2(u, v), y: V2(h, k)))
        over(simd_min(a, b) - 0.6, simd_max(a, b) + 0.6) { edges.add(i, to: $0) }
    }
    func wheel(_ p: V2, _ h: Float, _ q: inout Under) {
        let i = min(max(Int(p.x / TileGround.wc), 0), TileGround.wn - 1), j = min(max(Int(p.y / TileGround.wc), 0), TileGround.wn - 1)
        for id in edges[j * TileGround.wn + i] {
            let e = steps[Int(id)], (a, t) = closestOnSeg(e.a, e.b, p), d = dist(p, a)
            if d >= min(abs(q.kerb), 0.6) { continue }
            let up = max(0, mix(e.up.x, e.up.y, t)), high = simd_dot(p - a, e.n) >= 0
            if abs(mix(e.y.x, e.y.y, t) - (high ? h : h + up)) > 0.14 { continue }
            q.kerb = high ? -d : d
            q.n = e.n
            q.up = up
            q.h = high ? h - up : h
        }
    }
    func what(_ p: V2) -> Ground? { lay.what(p) }
    /// The cell includes 3.5 m beyond each wall and 2 m beyond each post.
    func nearby(_ p: V2, walls w: inout [Int32], posts q: inout [Int32]) {
        over(p, p) { cell in
            for i in wallCells[cell] {
                let wall = walls[Int(i)]
                let limit: Float = wall.thin ? 2.1 : 5.1
                if dist(closestOnSeg(wall.a, wall.b, p).0, p) <= limit { w.append(i) }
            }
            for i in postCells[cell] {
                let post = posts[Int(i)]
                if dist(p, post.p) <= 2.1 + post.r { q.append(i) }
            }
        }
    }
    private func over(_ lo: V2, _ hi: V2, _ f: (Int) -> Void) {
        func c(_ v: Float) -> Int { min(max(Int(v / TileGround.wc), 0), TileGround.wn - 1) }
        for j in c(lo.y)...c(hi.y) { for i in c(lo.x)...c(hi.x) { f(j * TileGround.wn + i) } }
    }
    /// a wall with its solid side on the right-hand side of a -> b seen from above with south down
    func wall(_ a: V2, _ b: V2, _ top: Float, lo: Float = -100, low: Bool = false) {
        let i = Int32(walls.count)
        walls.append(Wall(a: a, b: b, top: top, lo: lo, low: low))
        over(simd_min(a, b) - 3.5, simd_max(a, b) + 3.5) { wallCells.add(i, to: $0) }
    }
    /// a fence or a low wall: one is pushed back to the side one came from
    func line(_ a: V2, _ b: V2, _ top: Float, lo: Float = -100, low: Bool = false) {
        let i = Int32(walls.count)
        var lo = lo
        if !low && lo == -100 {
            let p = (a + b) / 2
            if let j = lay.top.find(p), lay.top.under[j] { lo = lay.top.level(lay.top.y, j, p) - 0.25 }
        }
        walls.append(Wall(a: a, b: b, top: top, lo: lo, low: low, thin: true))
        over(simd_min(a, b) - 3.5, simd_max(a, b) + 3.5) { wallCells.add(i, to: $0) }
    }
    func hedge(_ a: V2, _ b: V2, _ top: Float) {
        line(a, b, top)
        walls[walls.count - 1].hedge = true
    }
    func post(_ p: V2, _ r: Float, low: Bool = false) {
        let i = Int32(posts.count)
        posts.append((p, r, low))
        over(p - r - 2, p + r + 2) { postCells.add(i, to: $0) }
    }
    /// push a circle out of walls and posts; hits add up in p and n. y: how high it stands, where that matters; without it the street is meant.
    /// Whoever got into a house comes out through the wall he is behind; on free ground a wall only holds back what touches it from its own side
    func push(_ p: inout V2, _ r: Float, _ n: inout V2, y: Float? = nil) -> Bool {
        let i = Int(p.x / TileGround.wc), j = Int(p.y / TileGround.wc)
        if p.x < -4 || p.y < -4 || p.x > 260 || p.y > 260 { return false }
        let c = min(max(j, 0), TileGround.wn - 1) * TileGround.wn + min(max(i, 0), TileGround.wn - 1)
        var deep = false
        if let y = y, !wallCells[c].isEmpty || !postCells[c].isEmpty, let s = lay.stand(p), let q = lay.stand(p, y) {
            deep = s.0 > q.0 + 1.6 || lay.what(p) == .open
        }
        return push(&p, r, &n, y, deep, wallCells[c], postCells[c])
    }

    func push<L: Sequence>(_ p: inout V2, _ r: Float, _ n: inout V2, _ y: Float?, _ deep: Bool, _ wallIDs: L, _ postIDs: L) -> Bool
    where L.Element == Int32 {
        var hit = false, home: Bool? = nil
        for k in wallIDs {
            let w = walls[Int(k)]
            if w.hedge, let y, y >= w.top { continue }
            if w.low ? !deep : (y.map { $0 + 1.6 < w.lo } ?? false) { continue }
            let d = w.b - w.a, l = simd_length(d)
            if l < 0.01 { continue }
            let u = d / l, m = perp(u), s = simd_dot(p - w.a, u), e = -simd_dot(p - w.a, m)  // e: how far outside
            if w.thin {
                let q = w.a + u * min(max(s, 0), l), f = dist(p, q)
                if f < r {
                    let v = f > 1e-4 ? (p - q) / f : -m
                    p += v * (r - f)
                    n += v
                    hit = true
                }
                continue
            }
            if s >= 0 && s <= l {
                if e < r && e > -3 {
                    if home == nil { home = lay.what(p) == .house && lay.covered(p) == nil }
                    if e < -0.05 {
                        if home == false { continue }
                        home = nil
                    }
                    p -= m * (r - e)
                    n -= m
                    hit = true
                }
            } else if e > -0.3 {
                let q = s < 0 ? w.a : w.b, f = dist(p, q)
                if f < r && f > 1e-4 {
                    let v = (p - q) / f
                    p += v * (r - f)
                    n += v
                    hit = true
                }
            }
        }
        for k in postIDs {
            let q = posts[Int(k)]
            if q.low != deep { continue }
            let f = dist(p, q.p)
            if f < r + q.r && f > 1e-4 {
                let v = (p - q.p) / f
                p += v * (r + q.r - f)
                n += v
                hit = true
            }
        }
        return hit
    }
    func shy(_ p: inout V2, _ r: Float) {
        for _ in 0..<2 {
            if !(p.x >= 0 && p.y >= 0 && p.x < 256 && p.y < 256) { return }
            for k in wallCells[Int(p.y / TileGround.wc) * TileGround.wn + Int(p.x / TileGround.wc)] {
                let w = walls[Int(k)]
                if w.thin || w.low { continue }
                let q = closestOnSeg(w.a, w.b, p).0, f = dist(p, q)
                if f < r && f > 1e-3 && cross2(w.b - w.a, p - w.a) < 0 { p += (p - q) / f * (r - f) }
            }
        }
    }
    /// how far along a -> b (0...1) the first wall is that stands higher than the line
    func ray(_ a: V2, _ b: V2, _ y0: Float, _ y1: Float, _ best: inout Float) {
        let d = b - a, L = simd_length(d)
        if L < 1e-4 { return }
        var seen = Set<Int32>()
        let n = Int(L / 4) + 1
        for s in 0...n {
            let p = a + d * (Float(s) / Float(n))
            if p.x < 0 || p.y < 0 || p.x >= 256 || p.y >= 256 { continue }
            for k in wallCells[Int(p.y / TileGround.wc) * TileGround.wn + Int(p.x / TileGround.wc)] where seen.insert(k).inserted {
                let w = walls[Int(k)], e = w.b - w.a, den = cross2(d, e)
                if abs(den) < 1e-6 { continue }
                let t = cross2(w.a - a, e) / den, u = cross2(w.a - a, d) / den
                if t >= 0 && t < best && u >= 0 && u <= 1 {
                    let y = mix(y0, y1, t)
                    if y < w.top && y > w.lo { best = t }
                }
            }
        }
    }
}

/// One tile of the town, ready to be shown: ground, plain houses, drawn fronts, trees and lamps, walls to bump into. Made on any thread.
final class TilePiece {
    var paths: TownPaths?
    private(set) var senses = TownSenses()
    var solids: Solids?, upper = [Solids?](repeating: nil, count: 4)
    let x: Int, z: Int, origin: V3, world = World(), ground: TileGround
    // per quarter of the tile: numbers of the fronts, the same as in world.blds
    var fronts: [[Int]] = [[], [], [], []], plans: [TownFront] = [], sides: [[SideWall]] = [[], [], [], []]
    /// what ray tracing knows of it, as soon as its `LightPiece` is there
    private(set) var solid: [Geo] = []
    var sag: Float = 0, bytes = 0, ms: [Double] = []
    // for tests: what the grounds are made of
    static var count = false, made: [String: Int] = [:]
    static let gate = NSLock()
    static func tally(_ n: String, _ m: Mesh, _ was: inout [Int]) {
        let now = m.idx.map(\.count)
        if count {
            gate.lock()
            for t in M.allCases {
                let d = (now[t.rawValue] - (was.isEmpty ? 0 : was[t.rawValue])) / 3
                if d > 0 { made[n + " \(t)", default: 0] += d }
            }
            gate.unlock()
        }
        was = now
    }
    /// h: heights of the whole tile; near: nearest street of a place (class, width of the pavement); models: which numbers the shared models have
    init(
        _ t: PlanTile, _ C: TownKit, posts: [(Int, V2, Float)], lanes: [Lane], lay ready: TownLay? = nil, bridges: [TownBridge] = [],
        wall: TownEdge.Sides = [], hints: TownHints? = nil, near: (V2) -> (Int, Float)
    ) {
        x = t.x
        z = t.z
        origin = V3(Float(t.x) * 256, 0, Float(t.z) * 256)
        let lo = t.lo
        var clock = CFAbsoluteTimeGetCurrent()
        func lap() {
            let n = CFAbsoluteTimeGetCurrent()
            ms.append((n - clock) * 1000)
            clock = n
        }
        func L(_ p: MM) -> V2 { V2(Float(p.x - lo.x) / 1000, Float(p.y - lo.y) / 1000) }
        func H(_ p: MM) -> Float { Float(PlanTile.height(t.heights, lo, p) / 100) }
        let lay = ready ?? TownLay(t, lanes: lanes, extended: hints?.extended == true), ground = TileGround(lay)
        self.ground = ground
        sag = lay.sag
        lap()
        // the ground, the river, what is painted
        let base = Mesh(),
            floor = TownFloor(
                lay, base, ground, lanes, bridges, V2(origin.x, origin.z), bank: hints?.bank, areas: t.areas, garden: C.garden),
            road = floor.road, walk = floor.walk
        if !lay.measured && hints == nil {
            TownEdge.build(
                wall, base, ground, y: { p in H(MM(lo.x + Int((p.x * 1000).rounded()), lo.y + Int((p.y * 1000).rounded()))) },
                what: { ground.what($0) })
        }
        var was: [Int] = []
        TilePiece.tally("floor", base, &was)
        let pave = TownPave(floor, C.things == nil ? [] : floor.edges, ids: t.areas.map(\.id), paved: hints?.paved ?? [])
        lap()
        // houses
        // roofs and yard walls lie in parcels of 64 m, so that only what is in view goes to the chip. The second mesh of a parcel is what light and mirrors know of its fronts
        var parcels: [Int: (Mesh, Mesh)] = [:]
        var fars: [Mesh] = [], blds: [(TownFront, V3, Float)] = [], stacks: [(HouseLook.Stack, V3, V3)] = []
        // where one stands before a wall
        func foot(_ p: V2) -> Float { TownFront.ground(p, lay, t) }
        for h0 in t.houses where h0.home {
            if C.garden != nil && TownGarden.replaces(h0) {
                for ring in h0.rings {
                    for i in ring.indices { ground.wall(L(ring[i]), L(ring[(i + 1) % ring.count]), Float(h0.base + h0.tall) / 100) }
                }
                continue
            }
            let great = Monument.of(h0), h = great?.plain(h0) ?? h0,
                low = Double(h.rings.reduce(1e9) { min($0, $1.reduce(1e9) { min($0, PlanTile.height(t.heights, lo, $1)) }) }),
                b = PlotHouse(h, floor: low)
            let look = HouseLook(h), house = SideWall.House(look), tone = look.tone, up = Float(h.base) / 100 + 0.16,
                eaves = Float(b.eaves) / 100
            let c0 = L(h0.rings[0][0]), ck = Int(clampf(c0.y / 64, 0, 3)) * 4 + Int(clampf(c0.x / 64, 0, 3))
            if parcels[ck] == nil { parcels[ck] = (Mesh(), Mesh()) }
            let (base, seen) = parcels[ck]!, qk = (c0.x < 128 ? 0 : 1) + (c0.y < 128 ? 0 : 2)
            var weld: [SIMD4<Int32>: UInt32] = [:]  // corners of a slope are shared by its pieces
            for q in b.roof {
                let a = v3(L(q.a), Float(q.ya) / 100), e = v3(L(q.b), Float(q.yb) / 100), c = v3(L(q.c), Float(q.yc) / 100)
                var n = simd_cross(c - a, e - a)
                let l = simd_length(n)
                n = l > 1e-7 ? n / l : V3(0, 1, 0)
                // the piece takes the plane of its slope where it hardly differs from it: seams and slates then run straight down all of it
                let plane = simd_normalize(V3(Float(-q.fall.x * q.fall.z), 1, Float(-q.fall.y * q.fall.z))), own = simd_dot(plane, n) > 0.93
                if own { n = plane }
                let g = simd_float3((n * 40).rounded(.toNearestOrAwayFromZero))
                n = simd_normalize(g)
                let steep = q.steep && h.roof == 1,
                    m = steep ? look.slate : (look.family == .civic && own && q.fall.z == 0 ? M.zinc : look.flat),
                    ax =
                        own && abs(n.y) > 0.98 && abs(q.fall.x) + abs(q.fall.y) > 0.1
                        ? V3(Float(q.fall.y), 0, Float(-q.fall.x))
                        : abs(n.y) > 0.98 ? V3(1, 0, 0) : simd_normalize(simd_cross(V3(0, 1, 0), n)), ay = simd_cross(n, ax)
                let face = Int(g.x + 50) * 20_000 + Int(g.y + 50) * 200 + Int(g.z + 50) * 2 + (steep ? 1 : 0)
                let i = [a, e, c].map { p -> UInt32 in
                    let k = SIMD4<Int32>(
                        Int32((p.x * 200).rounded()), Int32((p.y * 100).rounded()), Int32((p.z * 200).rounded()), Int32(face))
                    if let v = weld[k] { return v }
                    let v = base.add(
                        p, n, V2(simd_dot(p, ax), -simd_dot(p, ay)),
                        steep ? look.sc : (m == .zinc && look.flat != .zinc ? V3(0.60, 0.61, 0.63) : look.rc))
                    weld[k] = v
                    return v
                }
                base.tri(i[0], i[2], i[1], m)
            }
            func roofY(_ p: V2) -> Float { TownFront.roofHeight(p, b, L) }
            let sk = great?.kind == .palace ? [] : look.stacks(h, L, top: Float(b.top) / 100, y: roofY)
            stacks += sk.map { ($0, look.brick, look.pots) }
            for w in b.walls {
                let A = L(w.a), B = L(w.b), o = -perp(norm(B - A))
                let y0 = Float(w.y0) / 100, a1 = Float(w.y1a) / 100, b1 = Float(w.y1b) / 100
                if great?.own == true && !w.inner {
                    base.wall(A, B, y0, y0, a1, b1, out: o, .ashlar, Monument.stone)
                    continue
                }
                // up to the eaves it is a TownFront
                if w.side == .street && !w.inner {
                    if max(a1, b1) > eaves + 0.01 { base.wall(A, B, eaves, eaves, a1, b1, out: o, .plain, tone) }
                    continue
                }
                if w.inner || (w.side != .yard && w.side != .party) {
                    base.wall(A, B, y0, y0, a1, b1, out: o, .plaster, look.rear)
                    continue
                }
                // over a low part of itself a public building has windows
                let W = dist(A, B), pit = look.family == .civic && w.side == .party && W > 3 && eaves - y0 > 3.4
                let up = pit ? y0 : up
                var q = SideWall(house: house, a: A, b: B, o: o, y0: y0, up: up, eaves: eaves, ya: a1, yb: b1, yard: w.side == .yard || pit)
                if q.yard && eaves - up > (pit ? 3.4 : 5) && W > 1.4 {
                    let n = max(1, (W / 2.75).rounded()), fl = max(1, ((eaves - up) / 3.1).rounded()), u0 = Float(h.id & 3) / 4
                    base.wall(A, B, y0, y0, up, up, out: o, .plaster, look.rear * 0.9)
                    base.wall(
                        A, B, up, up, eaves, eaves, out: o, .facadeM, look.rear * City.farTone[2] * 1.12, u0: u0, u1: u0 + n / 4,
                        v0: fl / 4, v1: 0)
                    if max(a1, b1) > eaves + 0.01 { base.wall(A, B, eaves, eaves, a1, b1, out: o, .plaster, look.rear) }
                } else {
                    base.wall(A, B, y0, y0, a1, b1, out: o, .plaster, look.rear)
                }
                // a side wall that stands over a low neighbour and is seen from the street behind it has more windows than any other
                if !q.yard {
                    look.flues(base, sk, A, B, o, y0, a1, b1)
                    let mid = (A + B) / 2
                    q.stacks = sk
                    q.seen =
                        C.things != nil && W > 4.5 && eaves - y0 > 6
                        && stride(from: Float(1), to: 13, by: 1).contains { z in
                            ground.what(mid + o * z).map { TownMend.street.contains($0) } ?? false
                        }
                }
                if q.yard && !pit && W > 2.5 && C.things != nil {
                    let mid = (A + B) / 2
                    for z in stride(from: Float(0.5), through: 3.5, by: 0.5) {
                        guard let g = ground.what(mid + o * z), g != .house, g != .none, g != .water, g != .open, g != .stairs,
                            g != .gardenSteps, g != .hedge, g != .flowerBed, g != .sport, g != .cemetery
                        else {
                            break
                        }
                        q.room = z
                    }
                    if q.room > 2, let y = foot(mid + o * 0.6) as Float?, abs(y - up) < 0.6 { q.up = y } else if q.room > 0 { q.room = 0 }
                    for t in q.things {
                        let a = q.at(t.x - t.half, t.deep), b = q.at(t.x + t.half, t.deep), y = q.up + (t.kind < 8 ? 1.0 : 0.8)
                        ground.line(a, b, y)
                        ground.line(q.at(t.x - t.half, 0), a, y)
                        ground.line(b, q.at(t.x + t.half, 0), y)
                    }
                }
                if W > 0.02 { sides[qk].append(q) }
            }
            let open = lay.covers.filter { $0.house == h0.id }, gone = open.flatMap { $0.run.pieces }
            for w in open { w.walls(ground, eaves) }
            for (r, s) in h0.sides.enumerated() {
                let ring = h0.rings[r]
                for (i, q) in s.enumerated() where q.kind != .party && !gone.contains(where: { $0.ring == r && $0.side == i }) {
                    ground.wall(L(ring[i]), L(ring[(i + 1) % ring.count]), eaves)
                }
            }
            if let q = great {
                q.draw(base, h0, L, near: true)
                if q.own { continue }
            }
            // street fronts
            TownFront.layouts(h, L, V2(origin.x, origin.z), foot, near) { n, plan, v, wk, main in
                let r = plan.run, steep = TownFront.slope(h, b, v)
                let fr = TownFront(
                    run: r, v: v, plan: plan, look: plan.dressed(look), H: C.houses, walk: wk, seed: look.seed &+ UInt64(n & 63),
                    low: min(plan.feet.min()!, Float(low) / 100), steep: steep, first: main,
                    loft: TownFront.loft(plan, steep, b, L),
                    entry: .init(tile: PlanFile.key(t.x, t.z), house: h.id, run: n, index: 0),
                    inUse: (h.more?.flags ?? 0) & PlanMore.closed == 0, lay: lay)
                let m = Mesh()
                fr.drawn(m)
                if m.isEmpty { return }
                fr.mirrored(seen)
                let q = fr.ball
                fars.append(m)
                blds.append((fr, q.0, q.1))
            }
        }
        lap()
        TilePiece.tally("houses", base, &was)
        // things that stand about
        var placed: [Placed] = []
        func put(_ m: Int, _ p: V3, _ yaw: Float, _ sc: V3 = V3(1, 1, 1), _ tint: V3 = V3(1, 1, 1), _ seed: Float) {
            placed.append(
                Placed(model: m, inst: SInst.at(p, yaw: yaw, scale: sc, tint: tint, seed: seed), p: p, r: C.radius[m] * max(sc.x, sc.y)))
        }
        if let T = C.things {
            for (i, s) in (C.stalls[PlanFile.key(t.x, t.z)] ?? []).enumerated() {
                let p = s.0 - V2(origin.x, origin.z), u = perp(headingVec(s.2))
                var d = RNG(UInt64(i) &* 91 &+ 3)
                put(
                    T[s.3 == 0 ? .stallShut : (s.3 == 1 ? .stallOpen : .stallPrints)], v3(p, s.1), s.2, V3(1, 1, 1),
                    V3(1, d.r(0.86, 1.12), 1) * d.r(0.8, 1.15), d.f())
                let e = p + headingVec(s.2) * 0.62
                ground.line(e - u * 1.02, e + u * 1.02, s.1 + 1.5)
            }
        }
        for (s, id) in C.sets {
            let o = V2(origin.x, origin.z), p = s.p - o
            if p.x >= 0 && p.y >= 0 && p.x < 256 && p.y < 256 { put(id, v3(p, s.y), s.h, V3(1, 1, 1), V3(1, 1, 1), 0.5) }
            if s.foot.contains(where: { $0.x > o.x - 4 && $0.y > o.y - 4 && $0.x < o.x + 260 && $0.y < o.y + 260 }) {
                for i in s.foot.indices {
                    ground.wall(s.foot[i] - o, s.foot[(i + 1) % s.foot.count] - o, s.y + (s.kind == .square ? 1.0 : 4))
                }
            }
        }
        // its lid lies on the kerbstone and leans with it along the street and towards the houses; its box is as deep as the kerb is high
        if let T = C.things {
            for q in pave.things {
                guard let g = ground.what(q.p) ?? (q.road ? .road : nil), let (p, n) = pave.laid(q) else { continue }
                if q.kind == .gully {
                    let i = headingVec(q.yaw), u = perp(i)
                    func high(_ a: Float, _ b: Float) -> Float? { lay.stand(q.p + u * a + i * b)?.0 }
                    if let r0 = high(-0.4, -0.05), let r1 = high(0.4, -0.05), let a = high(-0.4, 0.03), let b = high(0.4, 0.03),
                        let c = high(0, 0.27), let e = high(0, 0.03)
                    {
                        let road = min(r0, r1), top = max((a + b) / 2, e) + 0.0095, X = simd_normalize(simd_cross(V3(0, 1, 0), v3(i, 0))),
                            s = simd_dot(V2(X.x, X.z), u) * (b - a) / 0.8, sy = (top - road + 0.006) / 0.1652
                        if sy > 0.35 && sy < 1.9 {
                            placed.append(
                                Placed(
                                    model: T[q.kind],
                                    inst: SInst.axes(
                                        simd_normalize(X + V3(0, s, 0)), V3(0, sy, 0),
                                        simd_normalize(v3(i, clampf((c - e) / 0.24, -0.08, 0.08))), v3(q.p, top - 0.1652 * sy),
                                        tint: V3(1, 1, 1), seed: 0.5), p: v3(q.p, top), r: C.radius[T[q.kind]]))
                        }
                    }
                    continue
                }
                if q.kind == .cover ? g != .road : g != .walk && g != .isle { continue }
                let z = headingVec(q.yaw), X = simd_normalize(simd_cross(n, v3(z, 0))), Z = simd_cross(X, n), m = T[q.kind]
                placed.append(Placed(model: m, inst: SInst.axes(X, n, Z, p, tint: V3(1, 1, 1), seed: 0.5), p: p, r: C.radius[m]))
            }
        }
        // along the river
        if let T = C.things {
            for q in TownBank.things(lay) {
                let v = q.size, tint = V3(1, 1, 1)
                func to(_ k: TownThings.Kind, _ p: V3, _ sc: V3 = V3(1, 1, 1), _ c: V3 = V3(1, 1, 1)) { put(T[k], p, q.yaw, sc, c, 0.5) }
                switch q.kind {
                case .ring: to(.ring, q.p)
                case .ladder: to(.ladder, q.p, V3(1, v, 1))
                case .bollard:
                    to(.bollard, q.p, V3(v, v, v))
                    ground.post(V2(q.p.x, q.p.z), 0.18, low: true)
                case .bench:
                    put(C.bench, q.p, q.yaw, tint, tint, v)
                    let c = V2(q.p.x, q.p.z), u = perp(headingVec(q.yaw)) * 0.8
                    ground.line(c - u, c + u, q.p.y + 0.8, low: true)
                case .barge: to(.barge, q.p, tint, mix3(V3(1.25, 1.05, 0.95), V3(0.9, 1.05, 1.25), v))
                case .house: to(.house, q.p, tint, mix3(V3(1.12, 1.0, 0.88), V3(0.90, 1.02, 1.12), v))
                case .launch: to(.launch, q.p, tint, V3(1, 1, 1) * mix(0.8, 1.05, v))
                case .rope, .gangway:
                    guard let e = q.to else { continue }
                    let d = e - q.p, L = simd_length(d), z = d / L, x = simd_normalize(simd_cross(V3(0, 1, 0), z)),
                        k: TownThings.Kind = q.kind == .rope ? .rope : .gangway, r: Float = 0.016
                    placed.append(
                        Placed(
                            model: T[k],
                            inst: q.kind == .rope
                                ? SInst.axes(x * r, V3(0, r, 0), d, q.p, tint: tint, seed: 0.5)
                                : SInst.axes(x, simd_cross(z, x), d, q.p, tint: tint, seed: 0.5), p: q.p + d / 2, r: L))
                }
            }
        }
        if let q = C.things, let h = hints {
            let furnished = C.garden?.install(t, ground, C, &placed) ?? t
            q.stand(furnished, h, floor, C, V2(origin.x, origin.z), put)
        } else {
            for i in t.items {
                let p = L(i.p), y = H(i.p)
                var d = RNG(UInt64(i.id) &* 2 &+ 1)
                let yaw = Float(i.turn) * .pi / 180
                switch i.kind {
                case .tree:
                    let k = C.trees[d.i(C.trees.count)], s = Float(i.size) / 1000 * 0.95 + 0.05
                    put(
                        k, v3(p, y + 0.1), yaw, V3(s, s * d.r(0.95, 1.06), s),
                        V3(mix(0.94, 1.12, d.f()), 1, mix(1.04, 0.90, d.f())) * d.r(0.93, 1.07), d.f())
                    ground.post(p, 0.28 * s)
                case .lamp:
                    put(C.lamps[near(p + V2(origin.x, origin.z)).0 >= 2 ? 1 : 0], v3(p, y + 0.1), yaw, V3(1, 1, 1), V3(1, 1, 1), d.f())
                    ground.post(p, 0.16)
                case .slot: break
                case .bench: put(C.bench, v3(p, y + 0.16), yaw, V3(1, 1, 1), V3(1, 1, 1), d.f())
                default: break
                }
            }
        }
        if let street = C.street {
            for (q, d) in street.stops[PlanFile.key(t.x, t.z)] ?? [] {
                let p = q - V2(origin.x, origin.z)
                put(C.shelter, v3(p, lay.stand(p)?.0 ?? 0), headingOf(d), V3(repeating: 1), V3(repeating: 1), 0)
                ground.line(p - perp(d) * 1.15, p + perp(d) * 1.15, (lay.stand(p)?.0 ?? 0) + 2.2)
            }
            for (f, _, _) in blds {
                if let (p, d) = TownPaths.letter(f) {
                    put(C.letters, v3(p, lay.stand(p)?.0 ?? 0), headingOf(d), V3(repeating: 1), V3(repeating: 1), 0)
                    ground.post(p + d * 0.14, 0.2)
                }
            }
        }
        for q in posts {
            let p = V2(q.1.x - origin.x, q.1.y - origin.z), m = MM(Int((q.1.x * 1000).rounded()), Int((q.1.y * 1000).rounded()))
            put(q.0, v3(p, H(m)), q.2, V3(1, 1, 1), V3(1, 1, 1), 0.5)
            ground.post(p, 0.12)
        }
        for (q, k, c) in stacks {
            let y = headingOf(perp(q.d))
            put(C.houses.stack, v3(q.c, q.y1), y, V3(q.long / 1.6, (q.y1 - q.y0) / 2.4, 1), k, 0)
            put(C.houses.pots, v3(q.c, q.y1 + 0.10), y, V3(q.long / 1.5, 1, 1), c, 0)
        }
        // houses that belong to the next square but reach into this one
        for h in t.houses where !h.home {
            let open = lay.covers.filter { $0.house == h.id }, gone = open.flatMap { $0.run.pieces }
            for w in open { w.walls(ground, H(h.rings[0][0]) + 15) }
            for (k, r) in h.rings.enumerated() {
                for i in r.indices where !gone.contains(where: { $0.ring == k && $0.side == i }) {
                    let y = H(r[i]) + 15
                    var a = L(r[i]), b = L(r[(i + 1) % r.count])
                    for w in open { w.clear(&a, &b) }
                    ground.wall(a, b, y)
                }
            }
        }
        // fronts with their windows are only looked at; light and mirrors know the plain ones in the parcels
        var none: [Range<Int>] = [], shown: [Range<Int>] = [], lean: [Range<Int>] = [], roofs: [Geo] = []
        world.origin = origin
        world.models = C.world.models
        // as many fronts to a chunk as two bytes can number the corners of
        var pile: [Mesh] = [], corners = 0, home: [Int] = []
        func stack() {
            var a: [Range<Int>] = [], b = a
            if let g = Mesh.only(pile, &a, lean: &b) { world.chunks.append(g) }
            shown += a
            lean += b
            pile = []
            corners = 0
        }
        for m in fars {
            if corners + m.v.count >= 65535 { stack() }
            home.append(world.chunks.count)
            pile.append(m)
            corners += m.v.count
        }
        stack()
        if !world.chunks.isEmpty {
            for (i, q) in blds.enumerated() {
                let f = q.0, k = (q.1.x < 128 ? 0 : 1) + (q.1.z < 128 ? 0 : 2)
                fronts[k].append(world.blds.count)
                let c = f.chord
                world.blds.append(
                    Bld(
                        center: q.1, radius: q.2, chunk: home[i], far: shown[i], runs: [], a: c.0, b: c.1, top: f.v.eaves,
                        hi: f.v.eaves + 4,
                        open: f.plan.observed?.row(0).window == .arcade, lean: lean[i]))
                plans.append(f)
            }
        }
        let ps = parcels.keys.sorted().map { parcels[$0]! }
        TilePiece.tally("things", base, &was)
        if TilePiece.count {
            TilePiece.gate.lock()
            for p in ps {
                for t in M.allCases where !p.0.idx[t.rawValue].isEmpty {
                    TilePiece.made["parcels \(t)", default: 0] += p.0.idx[t.rawValue].count / 3
                }
            }
            TilePiece.gate.unlock()
        }
        let earth = base.geo(lent: true)
        if let g = earth { world.chunks.append(g) }
        if let g = road.geo(lent: true) {
            g.casts = 0
            world.chunks.append(g)
        }
        if let g = walk.geo(lent: true) {
            g.casts = 1
            world.chunks.append(g)
        }
        // roofs and yard walls are drawn parcel by parcel from the corners that light and mirrors read
        if let g = Mesh().geo(fars: ps.map(\.0) + ps.map(\.1), &none, lent: true) {
            world.lit = [g]
            // The skyline hides a chunk as a whole. The ground shows between the houses, so it counts as high as they are and goes by its cells
            if let q = earth { q.hi = max(q.hi, g.hi) }
            var first = 0
            for (m, _) in ps {
                if let q = m.geo(lent: true, over: (g, first)) { roofs.append(q) }
                first += m.v.count
            }
        }
        solid = (world.chunks + world.lit).filter { !$0.opaque.isEmpty || !$0.extra.isEmpty }
        world.chunks += roofs
        for g in world.chunks {
            g.grid(25)
            g.simple?.grid(25)
        }
        senses = TownSenses(placed, C, ground, mouths: t.items.filter { $0.kind == .mouth && $0.level == 0 }.map { TownMend.m($0.p) })
        world.finish([], placed)
        var a = V3(0, 0, 0), b = V3(256, 0, 256)
        let all = world.chunks + world.lit
        for g in all {
            a = simd_min(a, g.center - g.radius)
            b = simd_max(b, g.center + g.radius)
        }
        for g in all {
            a.x = min(a.x, g.center.x - g.radius)
            b.y = max(b.y, g.hi + 4)
        }
        world.bound = ((a + b) * 0.5, simd_distance(a, b) * 0.5)
        bytes = all.reduce(0) { $0 + $1.bytes } + placed.count * 96
        ground.pack()
        plans.trim()
        for k in 0..<4 {
            fronts[k].trim()
            sides[k].trim()
        }
        lap()
    }
}
/// the shared models by number, for makers on other threads
struct TownKit {
    var garden: TownGarden?
    var street: TownStreet?, shelter = -1, letters = -1
    var world: World, kit: Kit, trees: [Int], lamps: [Int], bench: Int, radius: [Float], things: TownThings? = nil, bikes = 0,
        sets: [(TownSet, Int)] = [], stalls: [Int: [(V2, Float, Float, Int)]] = [:], houses: Town.HouseKit
    /// the parts of the town's own houses join the shared models here, so that a game without the town never makes them
    init(world w: World, kit k: Kit, trees t: [Int], lamps l: [Int], bench b: Int, radius r: [Float]) {
        world = w
        kit = k
        trees = t
        lamps = l
        bench = b
        radius = r
        houses = Town.HouseKit(w)
    }
}
/// what a square of a real town must know beyond itself: the way the next street runs, what of the plan is left out, where cars stop at lights (place, way they go, half the width they fill)
struct TownHints {
    var way: (V2) -> V2?, skip: Set<Int>, stops: [(V2, V2, Float)], look: [Int: Float], bays: [TownBay] = [], paved: Set<Int> = [],
        bank: TownBank? = nil,
        extended = false
}  // paved: pavements that are slabs all round their block

/// What is painted on the ground of one tile, how it is worn and what lies about on it. Nobody sees that from afar, so it does not stay with the tile over the whole skyline.
final class PaintPiece {
    static let layer = 4
    private(set) var detail: [Geo] = [], bytes = 0
    /// t: the tile as it was built, with its things still where the plan has them
    init(_ t: PlanTile, _ p: TilePiece, _ C: TownKit, lanes: [Lane], bridges: [TownBridge], hints: TownHints?) {
        // the ground is drawn once more for the edges of its pavements; only the paint is kept
        let lay = p.ground.lay,
            floor = TownFloor(
                lay, Mesh(), TileGround(lay), lanes, bridges, V2(p.origin.x, p.origin.z), bank: hints?.bank, areas: t.areas,
                garden: C.garden)
        if let h = hints {
            floor.painted(t, h)
            floor.bays(h.bays)
        }
        var was: [Int] = []
        TilePiece.tally("marks", floor.paint, &was)
        let pave = TownPave(floor, C.things == nil ? [] : floor.edges, ids: t.areas.map(\.id), paved: hints?.paved ?? [])
        if C.things != nil { pave.litter(t) }
        TilePiece.tally("wear", floor.paint, &was)
        for (m, far) in [(floor.paint, Float(240)), (floor.thin, 90)] {
            guard let g = m.welded() else { continue }
            g.casts = 0
            g.upTo = far
            g.grid(32)
            detail.append(g)
        }
        bytes = detail.reduce(0) { $0 + $1.bytes }
    }
}

/// What rays need of one tile. They go no further than `reach` from the eye, so tiles beyond that do without.
final class LightPiece {
    static let layer = 5, reach: Float = 420
    let built: [MTLAccelerationStructure], bytes: Int
    init(_ b: [MTLAccelerationStructure]) {
        built = b
        bytes = b.reduce(0) { $0 + $1.size }
    }
}

/// What yards and bare side walls of one quarter of a tile show close by. It is drawn only near the player and is therefore a layer of its own that reaches less far than the fronts.
final class YardPiece {
    static let layer = 3, reach: Float = 110
    let tile: (Int, Int)
    var detail: [Geo] = [], bytes = 0
    init(_ t: (Int, Int), _ sides: [SideWall]) {
        tile = t
        let m = Mesh(), h = Mesh(), e = Mesh()
        for w in sides {
            w.build(m, e)
            w.furnish(h)
        }
        if m.v.isEmpty { return }
        if TilePiece.count {
            var a: [Int] = [], b: [Int] = [], c: [Int] = []
            TilePiece.tally("yards", m, &a)
            TilePiece.tally("yard things", h, &b)
            TilePiece.tally("yard edges", e, &c)
        }
        for (q, far, casts) in [(m, YardPiece.reach, 0), (h, 70, 4), (e, 45, 0)] where !q.v.isEmpty {
            guard let g = q.geo(lent: true) else { continue }
            g.grid(25)
            g.casts = casts
            g.upTo = far
            detail.append(g)
        }
        bytes = detail.reduce(0) { $0 + $1.bytes }
    }
}

/// The parts of all fronts in one quarter of a tile.
final class FrontPiece {
    var solids: Solids?
    let tile: (Int, Int), quarter: Int
    var runs: [(Int, [Run])] = [], insts: UnsafeMutableBufferPointer<SInst>, detail: [Geo] = [], glow: [ShopGlow] = [], bytes = 0
    init(_ t: (Int, Int), _ q: Int, _ list: [(Int, TownFront)], _ K: Kit) {
        tile = t
        quarter = q
        let m = Mesh(), e = Mesh()
        var all: [SInst] = []
        for (n, f) in list {
            var p = TownFront.Parts()
            f.built(K, m, e, &p)
            glow += p.glow
            var r: [Run] = []
            for k in p.m.keys.sorted() {
                let a = p.m[k]!
                r.append(Run(model: k, first: all.count, count: a.count))
                all += a
            }
            runs.append((n, r))
        }
        if TilePiece.count {
            var a: [Int] = []
            TilePiece.tally("fronts", m, &a)
            var b: [Int] = []
            TilePiece.tally("front edges", e, &b)
        }
        insts = .allocate(capacity: max(all.count, 1))
        _ = insts.initialize(from: all)
        for (q, far, casts) in [(m, World.near + World.fade + 26, 4), (e, 64, 1)] where !q.v.isEmpty {
            guard let g = q.geo(lent: true) else { continue }
            g.grid(25)
            g.casts = casts
            g.upTo = far
            detail.append(g)
        }
        bytes = all.count * 64 + detail.reduce(0) { $0 + $1.bytes }
    }
    deinit { insts.deallocate() }
}

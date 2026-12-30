import simd
import Foundation

struct Block {
    var face: Int
    var curb: [V2]
    var facade: [V2]
    var loop: [V2]
    var center: V2
    var style: Int
    var kind: FaceKind
}
struct Slot {
    var p: V2
    var h: Float
    var id: Int
    var kind = 0, up = false
}
struct Prop {
    // 0 table 1 chair 2 bin 3 parasol; scanned: 4 potted plant 5 planter 6 crates 7 boxes 8 bin and bag 9 cone
    var kind: Int
    var p: V2
    var yaw: Float
    var id: Int
}
/// a place where someone sits or stands: a café chair, a chat on the pavement; `prop` is the chair
/// a way into a shop, on the plane of the door itself, `out` towards the street; `paint` is the colour of the leaf, `high` its scale
struct Door {
    var p: V2, out: V2, y: Float, wide: Float, high: Float, paint: V3, cafe = false
    /// a shop one can look into: its own leaves turn on their hinges (yaw when shut), `deep` is how far one can walk in from the door, and nobody may vanish in there while it is watched
    var browse: V2?
    var real = false, deep: Float = 0.80, leaves: [(geo: [Geo], at: V3, yaw: Float, flip: Bool)] = [],
        times: (from: Float, to: Float) = (-1, 99)
}  // times: when the shop is open, see Life.trades
/// the floor of a modelled shop: middle of its front, along it, and out to the street
struct Parlour { var p: V2, t: V2, out: V2, half: Float, d: Float, y: Float, seed: Float, times: (from: Float, to: Float), trade = 0 }
/// one café's tables: a row along the wall, `t` along it, `out` towards the street; chairs first..<last among the spots
struct Terrasse { var mid: V2, t: V2, out: V2, first: Int, last: Int, door: Int, reach: Float }
struct Spot {
    var p: V2
    var h: Float
    var scene: String
    var prop: Int
}
struct Collider {
    var kind: Int
    var a: V2
    var b: V2
    var r: Float
    var poly: Int
    // top: how high it stands, in metres
    var top: Float = 30
}
struct Signal {
    var node: Int
    var edge: Int
    var p: V2
    var h: Float
    var y: Float? = nil
}

final class Chunk {
    // carriageways; kerbs and pavements up close and from afar
    let base = Mesh(), detail = Mesh(), ground = Mesh(), walk = Mesh(), walkFar = Mesh()
    var center = V2(0, 0), blds: [Shell] = []
}

/// One building while it is being put together: the simple far version and the parts seen up close.
final class Shell {
    let far = Mesh()
    var painted: Mesh?, shops: [String] = []
    var parts: [Int: [SInst]] = [:], center = V3(0, 0, 0), radius: Float = 0, a = V2(0, 0), b = V2(0, 0), top: Float = 0, hi: Float = 0
}

final class City {
    static var tap: ((Mesh) -> Void)?  // a test looks at the ground while it is being built
    let world = World()
    private(set) var kit: Kit!, row: Row!
    var placed: [Placed] = [], look = RNG(75)
    private var lastTrees: [Int] = []
    var mTree: [Int] = [], mLamp = [0, 0], mBench = 0, mMorris = 0, mFountain = 0, mKiosk = 0, mMetro = 0, mGrate = 0, mHole = 0,
        mBikes = 0, mSignal = 0, mBollard = 0, mBeds: [Int] = []
    let roads = Roads()
    var rng = RNG(1789)
    var chunks: [Int: Chunk] = [:], figures: [Int: Int] = [:]
    var blocks: [Block] = []
    var slots: [Slot] = [], props: [Prop] = [], signals: [Signal] = [], spots: [Spot] = [], spotGrid: [Int: [Int]] = [:]
    var slopes: [(V3, V3, V3)] = [], slopeGrid: [SIMD2<Int32>: [Int]] = [:]  // carriageway on the hill, see onto
    var lastTone: V3? = nil, lastMans = false  // the house built last: its colour, and whether it has a mansard
    // what a wheel can climb: the kerb lines as built, rounded corners included; raised lawns; outdoor stairs
    var rims: [[V2]] = [], lawns: [[V2]] = [], flights: [Flight] = []
    var kerbs: Kerbs?  // the same, ready for quick looks from the wheels
    // quiet: the dice roll, but nothing is put down; used where the street is arranged by hand
    var coarse = false, quiet = false, walks: [WalkLight] = []
    var dress = RNG(4242), mCabinet = -1  // its own dice, so that scanned extras never change the layout of the city
    func prop(_ kind: Int, _ p: V2, _ yaw: Float) { props.append(Prop(kind: kind, p: p, yaw: yaw, id: props.count)) }
    /// drawn far facades are tuned to the brightness of the surfaces used close up: scans are darker than the painted ones
    static var farTone: [V3] {
        Scans.shared == nil ? [V3(1, 1, 1), V3(1, 1, 1), V3(1, 1, 1)] : [V3(0.72, 0.73, 0.76), V3(0.66, 0.64, 0.60), V3(0.66, 0.64, 0.60)]
    }
    var cols: [Collider] = [], polys: [[V2]] = [], polyTop: [Float] = []
    var shopFronts: [(Int, Geo)] = []
    let solids = Solids()  // the same shapes for vehicles, see Bump.swift
    // what stands out above their bonnets
    var roofs = Solids(), high: [([V2], Float, Float)] = [], made: Solids? = nil
    let rising = DispatchGroup()
    var colGrid: [Int: [Int]] = [:], slotGrid: [Int: [Int]] = [:], propGrid: [Int: [Int]] = [:], sigGrid: [Int: [Int]] = [:]
    var setback: [(Float, Float)] = [], crossings: [Crossing] = [], crossGrid: [Int: Set<Int>] = [:]
    let root = Node()
    var spinners: [(Node, Float)] = []
    var beacon: Node?
    // staffed: how many of the first places are behind and before shop counters
    var lamps: [V3] = [], lampLook: [V3] = [], lampGrid: [Int: [Int]] = [:], shopGrid: [Int: [ShopGlow]] = [:],
        keepers: [(p: V3, out: V2, reach: Float)] = [], staffed = 0
    var interiors: [ShopFloor] = []
    var doors: [Door] = [], doorGrid: [Int: [Int]] = [:], cafes: [Terrasse] = [], stalls: [(V2, Float)] = [], rooms: [Parlour] = [],
        whose: [Int] = []  // whose: for each of the first `staffed` places the shop it is in
    /// how high the floor is inside a modelled shop
    func indoor(_ p: V2) -> Float? {
        for r in rooms {
            let q = p - r.p, z = simd_dot(q, r.out)
            if z < 0.10 && z > -r.d && abs(simd_dot(q, r.t)) < r.half { return r.y }
        }
        return nil
    }
    /// where an awning keeps the rain off: the middle of the shopfront and the way out
    var awnings: [(V2, V2)] = []
    var progress: (Float) -> Void = { _ in }
    /// where the pavement is, once the streets are laid
    var curbs: Curbs?

    // MARK: terrain
    static let hill = V2(-125, -950)
    /// a large town in place of the map built here
    static var town: Town?
    static func ground(_ p: V2) -> Float {
        if let t = town { return t.height(p) }
        let d = simd_distance(p, hill)
        if d > 277 { return 0 }
        let t = 1 - clampf((d - 62) / 215, 0, 1)
        return 30 * t * t * (3 - 2 * t)
    }
    func g(_ p: V2) -> Float { City.ground(p) }

    // MARK: chunks & grids
    static let cs: Float = 200
    func chunk(_ p: V2) -> Chunk {
        let k = (Int(floor(p.x / City.cs)) + 100) * 1000 + Int(floor(p.y / City.cs)) + 100
        if let c = chunks[k] { return c }
        let c = Chunk()
        chunks[k] = c
        c.center = V2((floor(p.x / City.cs) + 0.5) * City.cs, (floor(p.y / City.cs) + 0.5) * City.cs)
        return c
    }
    static let gs: Float = 16
    @inline(__always) static func key(_ p: V2, _ s: Float) -> Int { (Int(floor(p.x / s)) + 5000) * 20000 + Int(floor(p.y / s)) + 5000 }
    /// set when the pavements begin to be measured on other threads: from then on nothing may be added to the town
    var sealed = false, late = 0
    func insert(_ i: Int, _ lo: V2, _ hi: V2) {
        if sealed { late += 1 }
        let s = City.gs
        for x in Int(floor(lo.x / s))...Int(floor(hi.x / s)) {
            for y in Int(floor(lo.y / s))...Int(floor(hi.y / s)) {
                colGrid[(x + 5000) * 20000 + y + 5000, default: []].append(i)
            }
        }
    }
    func addPoly(_ p: [V2], top: Float = 30) {
        if quiet { return }
        let q = polyArea(p) >= 0 ? p : p.reversed()
        polys.append(q)
        polyTop.append(top)
        cols.append(Collider(kind: 0, a: .zero, b: .zero, r: 0, poly: polys.count - 1))
        var lo = q[0], hi = q[0]
        for v in q {
            lo = simd_min(lo, v)
            hi = simd_max(hi, v)
        }
        insert(cols.count - 1, lo - 3, hi + 3)
    }
    func addCircle(_ p: V2, _ r: Float) {
        if quiet { return }
        cols.append(Collider(kind: 1, a: p, b: p, r: r, poly: 0))
        insert(cols.count - 1, p - r - 2, p + r + 2)
    }
    func addSeg(_ a: V2, _ b: V2, _ r: Float, top: Float = 30) {
        if quiet { return }
        cols.append(Collider(kind: 2, a: a, b: b, r: r, poly: 0, top: top))
        insert(cols.count - 1, simd_min(a, b) - 3, simd_max(a, b) + 3)
    }
    func addBox(_ c: V2, _ sx: Float, _ sz: Float, yaw: Float = 0, top: Float = 30) { addPoly(rect(c, sx, sz, yaw), top: top) }
    func rect(_ c: V2, _ sx: Float, _ sz: Float, _ yaw: Float) -> [V2] {
        let x = V2(cos(yaw), -sin(yaw)) * sx * 0.5, z = V2(sin(yaw), cos(yaw)) * sz * 0.5
        return [c - x - z, c + x - z, c + x + z, c - x + z]
    }

    /// the seat of a bench is this high; somebody who is thrown goes over it, or lands on it
    static let seat: Float = 0.80
    /// the top of a low thing within `r` of `p`, in metres above the pavement
    func low(_ p: V2, _ r: Float) -> Float? {
        if City.town != nil { return nil }
        var top: Float? = nil
        for i in colGrid[City.key(p, City.gs)] ?? [] {
            let c = cols[i]
            if c.kind == 2 && c.top < 2 && dist(closestOnSeg(c.a, c.b, p).0, p) < r + c.r { top = max(top ?? 0, c.top) }
        }
        return top
    }

    /// push a circle out of the static world. returns corrected position and contact normal. `over`: how high above the pavement it flies, so that it passes over what is lower
    func resolve(_ p0: V2, _ r: Float, y: Float? = nil, over: Float = 0) -> (V2, V2)? {
        if let t = City.town { return t.push(p0, r, y: y) }
        guard let ids = colGrid[City.key(p0, City.gs)] else { return nil }
        var p = p0, n = V2(0, 0), hit = false
        for i in ids {
            let c = cols[i]
            if c.kind == 0 {
                let q = polys[c.poly]
                var ms = Float.infinity, mi = 0, mn = V2(0, 0)
                for k in 0..<q.count {
                    let a = q[k], e = norm(q[(k + 1) % q.count] - a), nn = perp(e)
                    let s = simd_dot(nn, p - a)
                    if s < ms {
                        ms = s
                        mi = k
                        mn = nn
                    }
                    if s < -r { break }
                }
                if ms < -r { continue }
                if ms >= 0 {
                    p -= mn * (ms + r)
                    n -= mn
                    hit = true
                    continue
                }
                _ = mi
                var bd = Float.infinity, bp = V2(0, 0)
                for k in 0..<q.count {
                    let (cp, _) = closestOnSeg(q[k], q[(k + 1) % q.count], p)
                    let d = dist(cp, p)
                    if d < bd {
                        bd = d
                        bp = cp
                    }
                }
                if bd < r, bd > 1e-5 {
                    let nn = (p - bp) / bd
                    p += nn * (r - bd)
                    n += nn
                    hit = true
                }
            } else if over < c.top {
                let cp = c.kind == 1 ? c.a : closestOnSeg(c.a, c.b, p).0
                let d = dist(cp, p)
                if d < r + c.r, d > 1e-5 {
                    let nn = (p - cp) / d
                    p += nn * (r + c.r - d)
                    n += nn
                    hit = true
                }
            }
        }
        return hit ? (p, norm(n)) : nil
    }
    /// fraction 0...1 of the first building hit. `any`: enough to know that there is one
    func raycast(_ a: V2, _ b: V2, y0 u0: Float? = nil, y1 u1: Float? = nil, any: Bool = false) -> Float {
        if let t = City.town { return t.ray(a, b, u0 ?? City.ground(a) + 1.5, u1 ?? City.ground(b) + 1.5) }
        let y0 = u0 ?? 1.5, y1 = u1 ?? 1.5
        var best: Float = 1, was = Int.min, known = SIMD16<Int32>(repeating: -1), slot = 0
        let d = b - a, n = Int(simd_length(d) / 7) + 1
        for s in 0...n {
            let key = City.key(a + d * (Float(s) / Float(n)), City.gs)
            if key == was { continue }
            was = key
            guard let ids = colGrid[key] else { continue }
            for i in ids where cols[i].kind == 0 {
                let mark = SIMD16<Int32>(repeating: Int32(truncatingIfNeeded: i))
                if Swift.any(known .== mark) { continue }
                known[slot & 15] = Int32(truncatingIfNeeded: i)
                slot += 1
                let t0 = polys[cols[i].poly].withUnsafeBufferPointer { q -> Float in
                    var t0: Float = 0, t1: Float = 1
                    let m = q.count
                    for k in 0..<m {
                        let nn = perp(q[k + 1 == m ? 0 : k + 1] - q[k])
                        let den = simd_dot(nn, d), num = simd_dot(nn, a - q[k])
                        if abs(den) < 1e-6 {
                            if num < 0 { return 2 }
                            continue
                        }
                        let t = -num / den
                        if den > 0 { t0 = max(t0, t) } else { t1 = min(t1, t) }
                        if t0 > t1 { return 2 }
                    }
                    return t0
                }
                if t0 < best && mix(y0, y1, t0) < polyTop[cols[i].poly] + g(polys[cols[i].poly][0]) {
                    best = t0
                    if any { return best }
                }
            }
        }
        return best
    }
    func insideBuilding(_ p: V2) -> Bool {
        if let t = City.town { return t.inside(p) }
        for i in colGrid[City.key(p, City.gs)] ?? [] where cols[i].kind == 0 { if polyContains(polys[cols[i].poly], p) { return true } }
        return false
    }

    // MARK: build
    var parts: [(String, Double)] = []
    func prepare() {
        let t0 = Town.clock
        let town = Town.wanted ? Town(self) : nil
        City.town = town
        Town.begun = Town.clock
        if town == nil { roads.build() }
        computeSetbacks()
        town?.beginSurvey()
        let t1 = Town.clock
        parts.append(("plan, roads", t1 - t0))
        kit = Kit(world)
        mTree = autoreleasepool { Tree.models().map { world.add($0) } }
        mLamp = [world.add(Kit.lampPost(false)), world.add(Kit.lampPost(true))]
        mBench = world.add(Kit.bench())
        mMorris = world.add(Craft.column())
        mFountain = world.add(Kit.fountain())
        mKiosk = world.add(Craft.kiosk())
        mMetro = world.add(Kit.metro())
        mGrate = world.add(Craft.grate())
        mHole = world.add(Craft.manhole())
        mBikes = world.add(Craft.parked())
        mSignal = world.add(Craft.signal())
        mBollard = world.add(Craft.bollard())
        parts.append(("shared kit", Town.clock - t1))
    }
    func build(_ early: Later<Void>? = nil) {
        if let early { early.value } else { prepare() }
        progress(0.2)
        var clock = Town.clock
        func lap(_ s: String) {
            let n = Town.clock
            parts.append((s, n - clock))
            clock = n
        }
        if let s = Scans.shared {
            if let m = s.compose(
                [Scans.Part(name: "pipe", at: V3(0, 0, 0.12), scale: V3(1, 3.15 / 3.10, 1))], dist: [12, 34, 95], shadow: 0)
            {
                kit.pipe = world.add(m)
            }
            if let m = s.compose([Scans.Part(name: "pipe_foot", at: V3(0, 0, 0.17))], dist: [12, 34, 60], shadow: 0) {
                kit.pipeFoot = world.add(m)
            }
            if let m = s.model("cabinet") { mCabinet = world.add(m) }
        }
        if let t = City.town {
            t.furnish()
            world.finish([], [])
            progress(0.9)
            return
        }
        planCrossings()
        Memory.mem("parts")
        row = Row(self)
        Memory.mem("house kit")
        lap("house kit")
        for (i, f) in roads.faces.enumerated() {
            switch f.kind {
            case .water: waterFace(i)
            case .block: blockFace(i)
            case .park(let k): openFace(i, park: k, monument: nil)
            case .monument(let k): openFace(i, park: nil, monument: k)
            case .void: break
            }
        }
        Carving.clear()
        Memory.mem("blocks")
        lap("blocks")
        Shops.finish(self)
        Memory.mem("shops")
        lap("shops")
        progress(0.45)
        ringRoad()
        markings()
        outskirts()
        Street.dress(self)
        edgeMap()
        Memory.mem("street")
        lap("street")
        progress(0.55)
        for (i, s) in slots.enumerated() { slotGrid[City.key(s.p, 40), default: []].append(i) }
        for (i, s) in props.enumerated() { propGrid[City.key(s.p, 40), default: []].append(i) }
        for (i, s) in spots.enumerated() { spotGrid[City.key(s.p, 40), default: []].append(i) }
        for (i, s) in signals.enumerated() { sigGrid[City.key(s.p, 40), default: []].append(i) }
        let total = Float(chunks.count)
        var k: Float = 0, all: [SInst] = []
        river()
        hillUnderlay()
        for c in chunks.keys.sorted().map({ chunks[$0]! }) {
            var rg: [Range<Int>] = []
            if let t = City.tap {
                t(c.base)
                t(c.ground)
                t(c.walk)
            }
            // The distant pictures cover real windows. Keep them after the last triangle seen by rays.
            let pictures = c.blds.compactMap(\.painted)
            if let geo = c.base.geo(fars: c.blds.map(\.far) + pictures, &rg) {
                var next = c.blds.count
                if !pictures.isEmpty { geo.rasterOnly = geo.extra.upperBound - rg[next].lowerBound }
                world.chunks.append(geo)
                for (i, b) in c.blds.enumerated() {
                    var runs: [Run] = []
                    for m in b.parts.keys.sorted() {
                        let a = b.parts[m]!
                        runs.append(Run(model: m, first: all.count, count: a.count))
                        all += a
                    }
                    var paint: Range<Int>?
                    if b.painted != nil {
                        paint = rg[next]
                        next += 1
                        for s in interiors where b.shops.contains(s.name) { s.host = world.blds.count }
                    }
                    world.blds.append(
                        Bld(
                            center: b.center, radius: b.radius, chunk: world.chunks.count - 1, far: rg[i], runs: runs, a: b.a, b: b.b,
                            top: b.top, hi: b.hi, painted: paint))
                }
            }
            if let geo = c.ground.geo() {
                geo.casts = 0
                world.chunks.append(geo)
            }
            if let geo = c.walk.geo() {
                geo.casts = 1
                geo.simple = c.walkFar.geo()
                world.chunks.append(geo)
            }
            if let geo = c.detail.geo() { world.details.append(geo) }
            c.blds = []
            k += 1
            progress(0.55 + 0.35 * k / total)
        }
        Memory.mem("sections")
        chunks = [:]
        world.shops = interiors
        world.finish(all, placed)
        placed = []
        Heap.tidy()
        lap("sections")
    }

    func computeSetbacks() {
        setback = roads.edges.map { _ in (0, 0) }
        for (i, e) in roads.edges.enumerated() where !e.dead {
            func at(_ n: Int, _ o: Int) -> Float {
                let d = norm(roads.nodes[o].p - roads.nodes[n].p)
                var s: Float = 0
                for j in roads.nodes[n].edges where j != i {
                    let d2 = norm(roads.nodes[roads.other(j, n)].p - roads.nodes[n].p)
                    let sn = abs(cross2(d, d2)), cs = simd_dot(d, d2)
                    if sn < 0.2 && cs < 0 { continue }
                    s = max(s, (roads.edges[j].w * 0.5 + e.w * 0.5 * max(cs, 0)) / max(sn, 0.35))
                }
                return min(s + 2.5, roads.edgeLen(i) * 0.4, 34)
            }
            setback[i] = (at(e.a, e.b), at(e.b, e.a))
        }
    }

    func style(_ c: V2) -> Int {
        if dist(c, City.hill) < 265 { return 2 }
        if c.x > 330 || c.y > 480 || (c.y < -640 && c.x > 60) { return 1 }
        if c.x > 60 && c.y < -60 && c.y > -420 { return 1 }
        if c.x < -760 && c.y > 150 { return 1 }
        return 0
    }

    /// blocks of which a side has no street in the table (for the test: there should be none)
    func lostSides() -> [String] {
        blocks.enumerated().flatMap { b, block -> [String] in
            let ns = roads.faces[block.face].n
            return ns.indices.filter { roads.edgeOf[Roads.key(ns[$0], ns[($0 + 1) % ns.count])] == nil }.map {
                "block \(b), face \(block.face), side \($0): nodes \(ns[$0]) and \(ns[($0 + 1) % ns.count])"
            }
        }
    }
    /// merged sides of a face: polygon + road class for each side
    func sides(_ f: Int) -> ([V2], [Int]) {
        let ns = roads.faces[f].n, n = ns.count
        var p: [V2] = [], c: [Int] = []
        // a side that no street of the table runs along counts as the smallest class
        func cls(_ i: Int) -> Int { roads.edgeOf[Roads.key(ns[i % n], ns[(i + 1) % n])].map { roads.edges[$0].cls } ?? 0 }
        for i in 0..<n {
            let a = roads.nodes[ns[(i + n - 1) % n]].p, b = roads.nodes[ns[i]].p, d = roads.nodes[ns[(i + 1) % n]].p
            let straight = abs(cross2(norm(b - a), norm(d - b))) < 0.05 && simd_dot(b - a, d - b) > 0
            if straight && cls(i) == cls(i + n - 1) { continue }
            p.append(b)
            c.append(cls(i))
        }
        return p.count >= 3 ? (p, c) : (roads.pts(roads.faces[f]), (0..<n).map(cls))
    }

    func strips(_ m: Mesh, _ quads: [(Int, V2, V2, V2, V2)], _ yo: Float, _ mat: M, _ col: V3 = V3(1, 1, 1), scale: Float) {
        for q in quads {
            let hilly = g(q.1) + g(q.2) + g(q.3) + g(q.4) > 0.02
            let n = hilly ? max(1, Int(max(dist(q.1, q.2), dist(q.3, q.4)) / 7)) : 1
            for i in 0..<n {
                let t0 = Float(i) / Float(n), t1 = Float(i + 1) / Float(n)
                let a = mix2(q.1, q.2, t0), b = mix2(q.1, q.2, t1), c = mix2(q.4, q.3, t1), d = mix2(q.4, q.3, t0)
                if hilly && yo == 0 {
                    drape(m, [a, b, c, d], 0, mat, col, scale: scale)
                    continue
                }
                m.flat(
                    a, b, c, d, (g(a) + yo, g(b) + yo, g(c) + yo, g(d) + yo), mat, col, scale: scale,
                    along: mat == .sidewalk ? norm(q.2 - q.1) : nil)
            }
        }
    }
    /// a flat shape laid over the hill, `y` above it. The carriageway (y = 0) is noted for the paint
    func drape(_ m: Mesh, _ p: [V2], _ y: Float, _ mat: M, _ col: V3 = V3(1, 1, 1), scale: Float, fan: Bool = false) {
        let c = fan ? polyCentroid(p) : p[0]
        for n in (fan ? 0 : 1)..<(fan ? p.count : p.count - 1) {
            let a = p[n], b = p[(n + 1) % p.count], z = cross2(a - c, b - c)
            if abs(z) < 1e-6 { continue }
            follow([c, a, b], [0, 0, 0]) { q, _ in
                if y == 0 { slope(q[0], q[1], q[2]) }
                let i = q.map { m.add(v3($0, g($0) + y), V3(0, 1, 0), $0 * scale, col) }
                if z > 0 { m.tri(i[0], i[2], i[1], mat) } else { m.tri(i[0], i[1], i[2], mat) }
            }
        }
    }
    /// is any part of a flat patch on the hill?
    func uphill(_ c: V2, _ u: V2, _ v: V2) -> Bool {
        for q in [c, c + u + v, c + u - v, c - u + v, c - u - v] where onto(q) > 0.002 { return true }
        return false
    }
    /// does the round hill leave the straight line between two points by more than a finger's breadth?
    func bent(_ a: V2, _ b: V2) -> Bool {
        if dist(a, b) < 1.2 { return false }
        let ha = g(a), hb = g(b)  // looked at in three places: a slope that turns over in the middle crosses the line just there
        for t in [Float(0.25), 0.5, 0.75] where abs(g(mix2(a, b, t)) - (ha + (hb - ha) * t)) > 0.010 { return true }
        return false
    }
    /// a triangle cut up until it lies on the hill. Whether a side is halved depends on that side alone, so pieces next to each other always fit together
    func follow(_ p: [V2], _ w: [Float], deep: Int = 0, _ out: ([V2], [Float]) -> Void) {
        var worst = -1, most: Float = 0
        for i in 0..<3 {
            let a = p[i], b = p[(i + 1) % 3]
            if bent(a, b) {
                let l = dist(a, b)
                if l > most {
                    most = l
                    worst = i
                }
            }
        }
        if worst < 0 || deep > 16 {
            out(p, w)
            return
        }
        let i = worst, j = (i + 1) % 3, k = (i + 2) % 3, m = (p[i] + p[j]) * 0.5, n = (w[i] + w[j]) * 0.5
        follow([p[i], m, p[k]], [w[i], n, w[k]], deep: deep + 1, out)
        follow([m, p[j], p[k]], [n, w[j], w[k]], deep: deep + 1, out)
    }
    /// the carriageway on the hill is made of flat pieces, the ground under it is round: what lies on the road is laid on the pieces
    func slope(_ a: V2, _ b: V2, _ c: V2) {
        let t = (v3(a, g(a)), v3(b, g(b)), v3(c, g(c))), lo = simd_min(a, simd_min(b, c)), hi = simd_max(a, simd_max(b, c)),
            i = slopes.count
        if abs(cross2(b - a, c - a)) < 1e-4 { return }
        slopes.append(t)
        for x in Int(floor(lo.x / 8))...Int(floor(hi.x / 8)) {
            for y in Int(floor(lo.y / 8))...Int(floor(hi.y / 8)) { slopeGrid[SIMD2(Int32(x), Int32(y)), default: []].append(i) }
        }
    }
    func onto(_ p: V2) -> Float {
        let h = g(p)
        var best: Float = -1e9
        for i in slopeGrid[SIMD2(Int32(floor(p.x / 8)), Int32(floor(p.y / 8)))] ?? [] {
            let t = slopes[i], a = V2(t.0.x, t.0.z), b = V2(t.1.x, t.1.z), c = V2(t.2.x, t.2.z), k = cross2(b - a, c - a),
                u = cross2(p - a, c - a) / k, v = cross2(b - a, p - a) / k
            if u < -0.002 || v < -0.002 || u + v > 1.002 { continue }
            best = max(best, t.0.y + (t.1.y - t.0.y) * u + (t.2.y - t.0.y) * v)
        }
        return best > h - 1.5 ? best : h
    }
    func curbWall(_ m: Mesh, _ p: [V2], _ h: Float) {
        for i in 0..<p.count {
            let a = p[i], b = p[(i + 1) % p.count], out = -perp(norm(b - a))
            let hilly = g(a) + g(b) > 0.02, n = hilly ? max(1, Int(dist(a, b) / 7)) : 1
            for k in 0..<n {
                let s = mix2(a, b, Float(k) / Float(n)), e = mix2(a, b, Float(k + 1) / Float(n))
                m.wall(s, e, g(s) - 0.3, g(e) - 0.3, g(s) + h, g(e) + h, out: out, .curb, V3(0.62, 0.61, 0.59))
            }
        }
    }

    /// shared start for every land face: lays the streets round it. returns kerb line, building line, class of every side and which sides are cut corners
    func frame(_ f: Int, _ base: Mesh, ground: M) -> (curb: LPoly, facade: LPoly, cls: [Int], cut: [Bool])? {
        let (S, sc) = sides(f), cen = polyCentroid(S), setts = ground == .pave
        let raw = insetConvex(S, sc.map { Roads.width[$0] * 0.5 })
        if raw.p.isEmpty || raw.area < 30 {
            if setts {
                strips(base, S.indices.map { ($0, S[$0], S[($0 + 1) % S.count], cen, cen) }, 0, ground, scale: 0.17)
            } else {
                roadway(base, S, sc, nil, cen)
                bed(base, roads.pts(roads.faces[f]), cls: 1)
            }
            return nil
        }
        var curb = chamfer(raw, 5.5)
        if curb.p.isEmpty { curb = raw }
        let hilly = S.contains { g($0) > 0.01 }
        if setts {
            if hilly {
                strips(base, ringQuads(S, raw), 0, ground, scale: 0.17)
                drape(base, raw.p, -0.05, ground, scale: 0.17, fan: true)
            } else {
                bed(base, roads.pts(roads.faces[f]), cls: 1, ground, scale: 0.17, low: 0)
            }
        } else {
            roadway(base, S, sc, raw, cen)
            bed(base, roads.pts(roads.faces[f]), cls: 1)
        }
        let cc = curb.e.map { sc[min($0 >= 1000 ? $0 - 1000 : $0, sc.count - 1)] }
        let sub = LPoly(p: curb.p, e: Array(0..<curb.p.count))
        let fac = insetConvex(sub.p, cc.map { Roads.walk[$0] })
        return (sub, fac, cc, curb.e.map { $0 >= 1000 })
    }

    func furniture(_ curb: [V2], _ cls: [Int], _ ch: Chunk, trees: Bool, facadeShops: Bool) {
        for i in 0..<curb.count {
            let a = curb[i], b = curb[(i + 1) % curb.count], L = dist(a, b)
            if L < 14 { continue }
            let d = (b - a) / L, inn = perp(d), c = cls[i]
            // lamps
            let sp: Float = c >= 2 ? 26 : 30
            let nL = max(1, Int(L / sp))
            for k in 0..<nL {
                let q = a + d * (L * (Float(k) + 0.5) / Float(nL)) + inn * 0.7
                if roads.onRoad(q) {
                    _ = look.f()
                    continue
                }
                lamp(q, headingOf(-inn), ch, big: c >= 2)
            }
            // trees
            var trunks: [Float] = []
            if trees && c >= 2 {
                let n = Int((L - 10) / 9.5)
                let limes = limeStreet(a + d * L * 0.5 - inn * 7)
                if n > 0 {
                    for k in 0..<n {
                        let s = 5 + (L - 10) * (Float(k) + 0.5) / Float(n)
                        let lampNear = (0..<nL).contains { abs(L * (Float($0) + 0.5) / Float(nL) - s) < 1.6 }
                        if lampNear || rng.chance(0.06) { continue }
                        trunks.append(s)
                        tree(a + d * s + inn * 1.7, ch, scale: rng.r(0.85, 1.15), grate: true, road: -inn, lime: limes)
                    }
                }
            }
            quiet = Street.side(a, b)
            defer { quiet = false }
            if c >= 1 && L > 24 {
                var s = look.r(6, 20)
                while s < L - 5 {
                    let q = a + d * s - inn * look.r(3.2, 5), yaw = look.r(0, 6), h = g(q)
                    place(mHole, v3(q, h + 0.004), yaw)
                    // At kerb height a cover several metres downhill can stand as high as a bumper.
                    if h > 0 && !quiet {
                        let z = headingVec(yaw) * 0.5, x = -perp(z), j = placed.count - 1
                        placed[j].inst.r1.x = g(q + x) - g(q - x)
                        placed[j].inst.r1.z = g(q + z) - g(q - z)
                    }
                    s += look.r(24, 50)
                }
            }
            if facadeShops && L > 34 && look.chance(0.30) {
                let s = look.r(7, L - 7)
                if !(0..<nL).contains(where: { abs(L * (Float($0) + 0.5) / Float(nL) - s) < 2.4 }) {
                    place(mBikes, v3(a + d * s + inn * 0.95, g(a + d * s) + 0.16), headingOf(inn))
                    addSeg(a + d * (s - 0.9) + inn * 0.95, a + d * (s + 0.9) + inn * 0.95, 0.35)
                }
            }
            if facadeShops && L > 16 {
                for e in [Float(1.2), 2.6, L - 2.6, L - 1.2] {
                    let q = a + d * e + inn * 0.42
                    if let r = rims.last, !polyContains(r, q) || !polyContains(r, q - inn * 0.2) {
                        _ = look.f()
                        continue
                    }
                    place(mBollard, v3(q, g(q) + 0.16), 0)
                    addCircle(q, 0.07)
                }
            }
            // parked cars
            if c <= 2 && L > 26 {
                var s: Float = 9
                while s < L - 9 {
                    if rng.chance(0.36) {
                        slots.append(Slot(p: a + d * s - inn * 1.2, h: headingOf(d) + rng.r(-0.03, 0.03), id: slots.count))
                    }
                    s += 6.4
                }
            }
            // street furniture
            if c >= 1 && L > 30 && facadeShops {
                let s = rng.r(8, L - 8), q = a + d * s + inn * 1.5
                switch rng.i(9) {
                case 0, 1: morris(q, ch)
                case 2: fountain(q, ch)
                case 3 where c >= 2:
                    var at: Float = L * 0.5 + 5
                    let want = at
                    func taken(_ s: Float) -> Bool { trunks.contains { abs($0 - s) < 3.3 } }
                    for k in 0..<36 where taken(at) { at = want + Float(k / 2) * 0.5 * (k % 2 == 0 ? 1 : -1) }
                    metro(a + d * at + inn * 2.6, headingOf(d), ch)  // between two trees, not round one
                case 4 where c >= 2: kiosk(q + inn * 0.1, headingOf(inn), ch)
                default: bench(q, headingOf(d), ch)
                }
                if mCabinet >= 0 && dress.chance(0.45) {
                    let s = dress.r(7, L - 7), q = a + d * s + inn * 0.62
                    if !(0..<nL).contains(where: { abs(L * (Float($0) + 0.5) / Float(nL) - s) < 1.4 }) && !roads.onRoad(q) {
                        place(mCabinet, v3(q, g(q) + 0.16), headingOf(inn))
                        addCircle(q, 0.30)
                    }
                }
                for _ in 0..<max(1, Int(L / 45)) {
                    let q = a + d * rng.r(6, L - 6) + inn * 0.9
                    if !quiet { prop(2, q, headingOf(inn)) }
                }
            }
        }
    }

    func blockFace(_ f: Int) {
        let cen = polyCentroid(roads.pts(roads.faces[f]))
        let ch = chunk(cen), st = style(cen)
        guard let fr = frame(f, ch.ground, ground: st == 2 ? .pave : .asphalt) else { return }
        let curb = fr.curb.p
        guard !fr.facade.p.isEmpty, fr.facade.area > 90 else {
            // tiny triangle: planted island
            for far in [false, true] {
                coarse = far
                pavement(far ? ch.walkFar : ch.walk, curb, fr.cut, [], .foot, gutter: st != 2, water: 0, fine: false)
            }
            coarse = false
            tree(polyCentroid(curb), ch, scale: 1)
            return
        }
        for far in [false, true] {
            coarse = far
            pavement(
                far ? ch.walkFar : ch.walk, curb, fr.cut, ringQuads(curb, fr.facade), paving(f, fr.cls), gutter: st != 2,
                water: f % 3 == 0 || Street.block(self, f) ? 1 : 0, fine: Street.block(self, f))
        }
        coarse = false
        let F = fr.facade.p, fc = fr.facade.e.map { fr.cls[min($0, fr.cls.count - 1)] }
        addPoly(F, top: 22)
        let loopP = insetConvex(curb, fr.cls.map { Roads.walk[$0] * 0.6 }).p
        blocks.append(Block(face: f, curb: curb, facade: F, loop: loopP.isEmpty ? curb : loopP, center: cen, style: st, kind: .block))
        furniture(curb, fr.cls, ch, trees: true, facadeShops: true)
        // perimeter buildings
        var inner = LPoly(p: [], e: [])
        for depth in [Float(12.5), 10, 8] {
            inner = insetConvex(F, F.map { _ in depth })
            if inner.area > 60 { break }
        }
        var quads: [(Int, V2, V2, V2, V2)]
        if inner.area > 60 {
            quads = ringQuads(F, inner)
            ch.base.flatPoly(inner.p, { self.g($0) + 0.1 }, .sidewalk, V3(0.8, 0.8, 0.78), scale: 0.25)
        } else {
            let c = polyCentroid(F)
            quads = F.indices.map { ($0, F[$0], F[($0 + 1) % F.count], c, c) }
        }
        let baseFloors = st == 0 ? (rng.chance(0.7) ? 5 : 4) : (st == 1 ? 3 + rng.i(3) : 2 + rng.i(2))
        lastTone = nil
        for q in quads {
            let A = q.1, B = q.2, B2 = q.3, A2 = q.4, L = dist(A, B)
            let n = max(1, Int((L / rng.r(12.5, 17)).rounded()))
            var hs: [Int] = []
            for k in 0..<n {
                hs.append(k == 0 || k == n - 1 || rng.chance(st == 0 ? 0.62 : 0.3) ? baseFloors : max(2, baseFloors + rng.i(3) - 1))
            }
            // the modelled street: the general houses are still rolled, into a chunk nobody draws, so that the dice of the rest of the city stay as they were
            let own = row.side(ch, A, B, B2, A2), dc = own ? Chunk() : ch, keep = (props, spots, shopGrid, doors, doorGrid, cafes, awnings)
            for k in 0..<n {
                let t0 = Float(k) / Float(n), t1 = Float(k + 1) / Float(n)
                building(
                    dc, mix2(A, B, t0), mix2(A, B, t1), mix2(A2, B2, t1), mix2(A2, B2, t0), floors: hs[k],
                    prev: k > 0 ? hs[k - 1] : Row.meets(A) ? 2 : baseFloors, next: k < n - 1 ? hs[k + 1] : Row.meets(B) ? 2 : baseFloors,
                    style: st, cls: fc[min(q.0, fc.count - 1)], walkW: Roads.walk[fc[min(q.0, fc.count - 1)]])
            }
            if own { (props, spots, shopGrid, doors, doorGrid, cafes, awnings) = keep }
        }
    }

    static let palH: [V3] = [
        V3(0.80, 0.79, 0.77), V3(0.74, 0.71, 0.66), V3(0.88, 0.86, 0.82), V3(0.70, 0.69, 0.68), V3(0.84, 0.79, 0.70), V3(0.78, 0.78, 0.79)
    ]
    static let palF: [V3] = [
        V3(0.82, 0.78, 0.68), V3(0.70, 0.60, 0.46), V3(0.88, 0.86, 0.80), V3(0.66, 0.48, 0.34), V3(0.58, 0.58, 0.56), V3(0.80, 0.68, 0.44)
    ]
    static let palM: [V3] = [
        V3(0.88, 0.83, 0.70), V3(0.82, 0.56, 0.40), V3(0.86, 0.72, 0.42), V3(0.62, 0.70, 0.70), V3(0.80, 0.60, 0.50), V3(0.92, 0.90, 0.85)
    ]
    static let awn: [V3] = [
        V3(0.30, 0.018, 0.018), V3(0.014, 0.085, 0.045), V3(0.016, 0.040, 0.13), V3(0.48, 0.24, 0.03), V3(0.11, 0.018, 0.05),
        V3(0.06, 0.06, 0.065)
    ]
    static let timber: [V3] = [
        V3(0.014, 0.050, 0.034), V3(0.095, 0.014, 0.014), V3(0.014, 0.026, 0.070), V3(0.016, 0.016, 0.017), V3(0.32, 0.29, 0.22),
        V3(0.055, 0.090, 0.095), V3(0.10, 0.050, 0.022), V3(0.20, 0.085, 0.018), V3(0.05, 0.075, 0.045), V3(0.24, 0.25, 0.26)
    ]

    /// one repeated part on a facade; `p` is on the wall line, `out` points to the street
    func put(_ s: Shell, _ model: Int, _ p: V2, _ out: V2, _ y: Float, _ sc: V3 = V3(1, 1, 1), _ tint: V3 = V3(1, 1, 1)) {
        s.parts[model, default: []].append(
            SInst.axes(V3(out.y, 0, -out.x) * sc.x, V3(0, sc.y, 0), V3(out.x, 0, out.y) * sc.z, v3(p, y), tint: tint, seed: look.f()))
    }
    func close(_ s: Shell, _ ch: Chunk, _ ps: [V2], _ y0: Float, _ y1: Float, solid: Float) {
        s.a = ps[0]
        s.b = ps[1]
        s.top = solid
        s.hi = y1 + 1
        let c = ps.reduce(V2(0, 0), +) / Float(ps.count)
        s.center = v3(c, (y0 + y1) * 0.5)
        s.radius = ps.map { simd_distance(v3($0, y1), s.center) }.max()! + 1
        ch.blds.append(s)
    }
    /// moulding swept along a wall from A to B; profile is (outward, height), bottom to top
    func sweep(_ m: Mesh, _ A: V2, _ B: V2, _ out: V2, _ y: Float, _ pr: [V2], _ mat: M, _ c: V3, caps: Bool = true) {
        let L = dist(A, B)
        for i in 0..<(pr.count - 1) {
            let a = pr[i], b = pr[i + 1], h = simd_distance(a, b)
            m.quad(
                v3(B + out * a.x, y + a.y), v3(A + out * a.x, y + a.y), v3(A + out * b.x, y + b.y), v3(B + out * b.x, y + b.y), mat, c,
                uv: (V2(0, h), V2(L, h), V2(L, 0), V2(0, 0)))
        }
        if caps {
            let my = pr.map(\.y).reduce(0, +) / Float(pr.count)
            for (P, f) in [(A, true), (B, false)] {
                for i in 0..<(pr.count - 1) {
                    let o = v3(P, y + my), a = v3(P + out * pr[i].x, y + pr[i].y), b = v3(P + out * pr[i + 1].x, y + pr[i + 1].y)
                    if f { m.triangle(o, a, b, mat, c) } else { m.triangle(o, b, a, mat, c) }
                }
            }
        }
    }

    /// a side of the building line too short for a house: plain wall and roof between its two neighbours, or one looks right through the block
    func sliver(_ ch: Chunk, _ A: V2, _ B: V2, _ B2: V2, _ A2: V2, floors: Int, style st: Int) {
        let W = dist(A, B)
        if W < 0.005 { return }
        let out = -perp((B - A) / W), m = ch.base, c = lastTone ?? [City.palH, City.palF, City.palM][st][0], lo = min(g(A), g(B)) - 0.5,
            y3 = max(g(A), g(B)) + 0.16 + (st == 2 ? 3.4 : 4.1) + Float(floors) * Kit.style[st].fh + 0.35
        m.wall(A, B, lo, lo, y3, y3, out: out, st == 0 ? .ashlar : .plaster, c, u1: W)
        for y in [y3 - 0.45, y3 - 0.35 - Float(floors) * Kit.style[st].fh] {
            sweep(
                m, A, B, out, y,
                st == 0 || y < y3 - 1
                    ? [V2(0, -0.20), V2(0.13, -0.08), V2(0.24, -0.03), V2(0.25, 0.05), V2(0, 0.10)]
                    : [V2(0, 0.05), V2(0.24, 0.20), V2(0.30, 0.38), V2(0, 0.42)], .plain, c * 1.05, caps: false)
        }
        // roof: over the short front it only has to meet the roofs of the neighbours
        let mans = st == 0 || st == 1 && lastMans, a = RoofEnd(simd_dot(A2 - A, -out), mans), b = RoofEnd(simd_dot(B2 - B, -out), mans),
            tone = V3(0.9, 0.9, 0.9)
        let Am = mix2(A, A2, a.f1), Bm = mix2(B, B2, b.f1), Ar = mix2(A, A2, a.f2), Br = mix2(B, B2, b.f2),
            uv = (V2(0, 5), V2(W, 5), V2(W, 0), V2(0, 0))
        if mans {
            m.quad(
                v3(B, y3), v3(A, y3), v3(Am, y3 + a.m), v3(Bm, y3 + b.m), .slate, V3(1, 1, 1),
                uv: (V2(0, 3.3), V2(W, 3.3), V2(W, 0), V2(0, 0)))
        }
        m.quad(v3(Am, y3 + a.m), v3(Bm, y3 + b.m), v3(Br, y3 + b.r), v3(Ar, y3 + a.r), .zinc, tone, uv: uv, n: V3(0, 1, 0))
        if dist(A2, B2) + dist(Ar, Br) > 0.02 {
            m.quad(v3(Ar, y3 + a.r), v3(Br, y3 + b.r), v3(B2, y3 + b.e), v3(A2, y3 + a.e), .zinc, tone, uv: uv, n: V3(0, 1, 0))
        }
        // on a slope the houses next door are higher or lower: both ends are closed, or one looks in under the zinc
        for (l, e, s) in [([A, Am, Ar, A2], a, Float(-1)), ([B, Bm, Br, B2], b, 1)] {
            if dist(l[0], l[3]) < 0.05 { continue }
            var o = perp(norm(l[3] - l[0]))
            if simd_dot(o, B - A) * s < 0 { o = -o }
            let h = [0, e.m, e.r, e.e]
            for k in 0..<3 where dist(l[k], l[k + 1]) > 0.01 {
                m.wall(l[k], l[k + 1], y3 - 2.5, y3 - 2.5, y3 + h[k], y3 + h[k + 1], out: o, .plaster, c * 0.8)
            }
        }
    }
    /// one end of a roof: where along the depth of the house it bends, and how high it is there (mansard edge, ridge, back edge)
    struct RoofEnd {
        var f1: Float, f2: Float, m: Float, r: Float, e: Float, k: Float
        init(_ depth: Float, _ mans: Bool) {
            let d = max(depth, 0.05)
            k = min(1, d / 3.2)
            f1 = mans ? min(1.35 / d, 0.45) : 0
            f2 = min(0.5, 6 / d)
            m = mans ? 3 * k : 0
            r = m + (mans ? 0.9 : 2.1) * k
            e = mans ? 1.5 * k : 0
        }
    }
    func building(
        _ ch: Chunk, _ A: V2, _ B: V2, _ B2: V2, _ A2: V2, floors: Int, prev: Int, next: Int, style st: Int, cls: Int, walkW: Float
    ) {
        let W = dist(A, B)
        if W < 0.4 {
            sliver(ch, A, B, B2, A2, floors: floors, style: st)
            return
        }
        let t = (B - A) / W, out = -perp(t), m = ch.base, S = Shell(), far = S.far, K = kit!, n3 = V3(out.x, 0, out.y)
        let colr = rng.pick(st == 0 ? City.palH : (st == 1 ? City.palF : City.palM)) * rng.r(0.90, 1.05),
            wallM: M = st == 0 ? .ashlar : .plaster, wi = st == 0 ? 0 : 1
        let lo = min(g(A), g(B), g(A2), g(B2)), y0 = max(g(A), g(B)) + 0.16
        lastTone = colr
        let gh: Float = st == 2 ? 3.4 : 4.1, fh = Kit.style[st].fh, gs = gh / 4.1
        let y1 = y0 + gh, y2 = y1 + Float(floors) * fh, trim = colr * 1.05, farK = City.farTone[st]
        if y0 - lo > 0.2 { m.wall(A, B, lo - 0.5, lo - 0.5, y0, y0, out: out, .plain, colr * 0.75) }
        // ground floor
        let nS = max(1, Int((W / 5.8).rounded())), cw = W / Float(nS)
        if cw < 2.4 {
            m.wall(A, B, y0, y0, y1, y1, out: out, wallM, colr)
        } else {
            for k in 0..<nS {
                let a = A + t * (cw * Float(k)), b = A + t * (cw * Float(k + 1)), mid = (a + b) * 0.5
                let shop = rng.chance(cls >= 2 ? 0.86 : (cls == 1 ? 0.6 : 0.24)), cell = shop ? rng.i(16) : 16 + rng.i(4),
                    sc = V3((cw - 0.52) / 5.28, gs, 1), tim = shop ? look.pick(City.timber) : colr
                far.wall(
                    a, b, y0, y0, y1, y1, out: out, .shop, shop ? tim * 1.0 : colr * farK, u0: shop ? 0 : 0.5, u1: shop ? 0.5 : 1, v0: 1,
                    v1: 0)
                if shop {
                    let sv = look.i(3), sm = K.shop[sv]
                    doors.append(
                        Door(
                            p: mid + V2(out.y, -out.x) * ([-1.70, 0, 1.70][sv] * sc.x) - out * 0.44, out: out, y: y0 + 0.10 * gs,
                            wide: sc.x, high: gs, paint: tim, cafe: cell == 1 || cell == 7 || cell == 10))
                    doorGrid[City.key(mid, 40), default: []].append(doors.count - 1)
                    put(S, sm, mid, out, y0, sc, tim)
                    shopGrid[City.key(mid, 40), default: []].append(
                        ShopGlow(p: v3(mid + out * 0.35, y0 + 1.7), out: out, seed: S.parts[sm]!.last!.tint.w, wide: sc.x))
                    put(S, K.sign[cell], mid, out, y0, V3(min(sc.x, 1), gs, 1))
                    if cls >= 1 { put(S, K.lantern, a + t * 0.26, out, y0 + 3.5 * gs) }
                } else {
                    put(S, K.door[wi][look.i(4)], mid, out, y0, sc, colr)
                }
                var shaded = false
                if shop && rng.chance(0.42) && W > 5 {
                    shaded = true
                    let c1 = look.pick(City.awn), striped = rng.chance(0.6)
                    put(S, K.awning[striped ? 1 : 0], mid, out, y0, V3(sc.x, gs, walkW > 3.4 ? 1 : 0.7), c1)
                    if walkW > 3.4 { awnings.append((mid, out)) }
                    let p = mid - t * (2.4 * sc.x), q = mid + t * (2.4 * sc.x)
                    far.quad(v3(q + out * 1.35, y0 + 2.4), v3(p + out * 1.35, y0 + 2.4), v3(p, y0 + 3), v3(q, y0 + 3), .canvas, c1)
                }
                if (cell == 1 || cell == 7 || cell == 10) && walkW > 3.4 && dist(a, b) > 4.4 {  // terrace
                    let s0 = spots.count
                    defer {
                        cafes.append(
                            Terrasse(
                                mid: mid, t: t, out: out, first: s0, last: spots.count, door: doors.count - 1, reach: shaded ? 1.42 : 0))
                    }
                    for s in 0..<3 {
                        let q = mid + t * (Float(s) - 1) * 1.75 + out * 1.0
                        props.append(Prop(kind: 0, p: q, yaw: 0, id: props.count))
                        spots.append(Spot(p: q + t * 0.62, h: headingOf(-t), scene: "sit", prop: props.count))
                        props.append(Prop(kind: 1, p: q + t * 0.62, yaw: headingOf(-t), id: props.count))
                        if s != 1 {
                            spots.append(Spot(p: q - t * 0.62, h: headingOf(t), scene: "sit", prop: props.count))
                            props.append(Prop(kind: 1, p: q - t * 0.62, yaw: headingOf(t), id: props.count))
                        }
                    }
                    if walkW > 5 && !shaded { props.append(Prop(kind: 3, p: mid + out * 1.95, yaw: 0, id: props.count)) }
                    if Scans.shared != nil { for s in [Float(-1), 1] { prop(5, mid + t * s * 1.30 + out * 2.05, headingOf(out)) } }
                } else if Scans.shared != nil && walkW > 2.6 && dist(a, b) > 3.6 {
                    let h = headingOf(out), e = cw * 0.5 - 0.42, dx = shop ? simd_dot(doors[doors.count - 1].p - mid, t) : 99,
                        // what stands about in front of a shop or a carriage door, but never before the door that opens
                        free = { (x: Float, w: Float) -> Bool in abs(x - dx) > w + 0.62 }
                    if shop && cell == 12 {
                        let s: Float = free(0.35 - e, 0.62) ? 1 : -1
                        if free(s * (0.65 - e), 0.62) {
                            prop(6, mid - t * (s * (e - 0.35)) + out * 0.42, h)
                            prop(6, mid - t * (s * (e - 0.95)) + out * 0.42, h + 0.06)
                        }
                        if free(s * (e - 0.2), 0.5) { prop(7, mid + t * (s * (e - 0.2)) + out * 0.42, h + 0.2) }
                    } else if shop {
                        if dress.chance(cell == 6 ? 1 : 0.34) {
                            for s in [Float(-1), 1] where cell == 6 || dress.chance(0.7) {
                                let y = dress.r(0, 6.28)
                                if free(s * e, 0.22) { prop(4, mid + t * s * e + out * 0.36, y) }
                            }
                        } else if dress.chance(0.16) {
                            let y = dress.r(-0.3, 0.3), s: Float = free(e, 0.55) ? 1 : -1
                            if free(s * e, 0.55) { prop(7, mid + t * (s * e) + out * 0.36, h + y) }
                        }
                    } else if dress.chance(0.30) {
                        prop(8, mid + t * (e - 0.1) + out * 0.40, h)
                    }
                    if dress.chance(0.16) {
                        let q = mid + t * dress.r(-1.2, 1.2) + out * 1.55, v = t * 0.46
                        spots.append(Spot(p: q - v, h: headingOf(t), scene: "talk", prop: -1))
                        spots.append(Spot(p: q + v, h: headingOf(-t), scene: "listen", prop: -1))
                    } else if dress.chance(0.10) {
                        spots.append(
                            Spot(p: mid + t * dress.r(-1.4, 1.4) + out * 0.75, h: h + dress.r(-0.5, 0.5), scene: "phone", prop: -1))
                    }
                }
            }
            for k in 0...nS {
                let s = clampf(cw * Float(k), 0.26, W - 0.26)
                put(S, K.pier[wi], A + t * s, out, y0, V3(1, gs, 1), colr)
            }
        }
        // upper floors: every bay is a modelled window, drawn flat from afar
        let bays = max(1, Int((W / 2.75).rounded())), bw = W / Float(bays), u0 = Float(rng.i(4)) / 4, vv = Float(rng.i(4)) / 4,
            sc = V3(bw / 2.75, 1, 1)
        if W < 1.5 {
            m.wall(A, B, y1, y1, y2, y2, out: out, wallM, colr)
        } else {
            far.wall(
                A, B, y1, y1, y2, y2, out: out, [M.facadeH, .facadeF, .facadeM][st], colr * farK, u0: u0, u1: u0 + Float(bays) / 4,
                v0: vv + Float(floors) / 4, v1: vv)
            let plain = look.chance(0.4) ? 1 : 0, sh = look.i(st == 1 ? 4 : 4), balc = st == 0 && W > 3, rich = look.chance(0.55),
                flowery = look.chance(0.3)
            for f in 0..<floors {
                let y = y1 + Float(f) * fh, hasB = balc && (f == 1 || f == 4 || (f == floors - 1 && f > 4))
                for k in 0..<bays {
                    let p = A + t * (bw * (Float(k) + 0.5))
                    let id: Int
                    if st == 0 {
                        id = hasB ? (f == 1 && rich ? K.noble : K.balconyDoor) : K.bay[0][f >= 3 ? 1 : plain]
                    } else {
                        id = K.bay[st][sh]
                    }
                    put(S, id, p, out, y, sc, colr)
                    if hasB { put(S, K.balcony, p, out, y + 0.02, sc, trim) }
                    if flowery && look.chance(0.4) {
                        put(S, K.flowers, p + out * (hasB ? 0.72 : 0.03), out, y + (hasB ? 0.62 : Kit.style[st].sill + 0.30))
                    }
                }
                if hasB {
                    put(S, K.balEnd, B, out, y + 0.02, V3(1, 1, 1), trim)
                    put(S, K.balEnd, A, out, y + 0.02, V3(-1, 1, 1), trim)
                    let a = A + out * 0.72, b = B + out * 0.72
                    far.wall(a, b, y, y, y + 0.9, y + 0.9, out: out, .iron, V3(0.10, 0.10, 0.10))
                    far.quad(v3(b, y), v3(a, y), v3(A, y), v3(B, y), .plain, colr * 0.7, n: V3(0, -1, 0))
                }
                if W > 7 && (look.chance(0.94) || K.pipeFoot >= 0) {
                    put(S, K.pipe, A + t * 0.12, out, y, V3(1, fh / 3.15, 1))
                    if f == 0 && K.pipeFoot >= 0 {
                        put(S, K.pipe, A + t * 0.12, out, y0 + 0.34, V3(1, (gh - 0.34) / 3.15, 1))
                        put(S, K.pipeFoot, A + t * 0.12, out, y0)
                    }
                }
            }
            if st < 2 && W > 6 && look.chance(0.6) {
                for s in [Float(0.34), W - 0.34] {
                    for f in 0..<floors { put(S, K.quoin[wi], A + t * s, out, y1 + Float(f) * fh, V3(0.8, fh / 3.15, 1), trim) }
                }
            }
            if st == 0 { for k in 0..<bays { put(S, K.modillion, A + t * (bw * (Float(k) + 0.5)), out, y2 + 0.06, sc, trim) } }
        }
        // cornice and string course
        sweep(
            m, A, B, out, y2 - 0.1,
            st == 0
                ? [V2(0, 0), V2(0.10, 0.02), V2(0.14, 0.12), V2(0.36, 0.16), V2(0.44, 0.24), V2(0.50, 0.34), V2(0.52, 0.42), V2(0, 0.47)]
                : [V2(0, 0.05), V2(0.10, 0.10), V2(0.24, 0.20), V2(0.30, 0.24), V2(0.30, 0.38), V2(0, 0.42)], .plain, trim)
        sweep(
            m, A, B, out, y1, [V2(0, -0.20), V2(0.08, -0.17), V2(0.13, -0.08), V2(0.24, -0.03), V2(0.25, 0.05), V2(0, 0.10)], .plain, trim)
        // roof
        let y3 = y2 + 0.35
        let mans = st == 0 || (st == 1 && rng.chance(0.55))
        let dep = max((dist(A, A2) + dist(B, B2)) * 0.5, 1)
        let mh: Float = mans ? 3.0 : 0
        // each end by its own depth: two houses that share a corner have the same roof line there, and where the house runs out in a point the roof comes down with it
        let a = RoofEnd(simd_dot(A2 - A, -out), mans), b = RoofEnd(simd_dot(B2 - B, -out), mans)
        lastMans = mans
        let Am = mix2(A, A2, a.f1), Bm = mix2(B, B2, b.f1), Ar = mix2(A, A2, a.f2), Br = mix2(B, B2, b.f2), aM = y3 + a.m, bM = y3 + b.m,
            aR = y3 + a.r, bR = y3 + b.r, aE = y3 + a.e, bE = y3 + b.e, full = min(a.k, b.k) > 0.97
        let slateRoof = look.chance(0.72), mm: M = slateRoof ? .slate : .zinc
        if mans {
            let us = look.r(0, 3)
            m.quad(
                v3(B, y3), v3(A, y3), v3(Am, aM), v3(Bm, bM), mm, V3(1, 1, 1) * look.r(0.85, 1.1),
                uv: (V2(us, 3.3), V2(us + W, 3.3), V2(us + W, 0), V2(us, 0)))
            if full {
                sweep(
                    m, Am, Bm, out, y3 + mh, [V2(-0.02, -0.10), V2(0.07, -0.09), V2(0.09, 0.03), V2(-0.10, 0.07)], .zinc,
                    V3(0.55, 0.56, 0.58))
            }
            sweep(m, A, B, out, y3, [V2(0.10, 0.02), V2(0.24, 0.04), V2(0.26, 0.14), V2(0.05, 0.16)], .zinc, V3(0.6, 0.61, 0.63))
            // at a sharp corner a dormer would come out through the other front
            func roomy(_ p: V2) -> Bool {
                if mix(a.k, b.k, simd_dot(p - A, t) / W) < 0.97 { return false }
                let q = polyArea([A, B, B2, A2]) >= 0 ? [A, B, B2, A2] : [A2, B2, B, A]
                return [V2(-0.75, 1.55), V2(0.75, 1.55), V2(-0.75, 0.1), V2(0.75, 0.1)].allSatisfy {
                    polyContains(q, p + t * $0.x - out * $0.y)
                }
            }
            if W > 3 {
                let every = look.chance(0.7) ? 1 : 2, dm = look.chance(0.55) ? K.dormer : K.dormer2, ds = V3(min(1, bw / 2.4), 1, 1)
                for k in stride(from: every == 2 ? look.i(2) : 0, to: bays, by: every) {
                    let p = A + t * (bw * (Float(k) + 0.5)) - out * 0.22
                    if !roomy(p) {
                        _ = look.f()
                        continue
                    }
                    put(S, dm, p, out, y3 + 0.1, ds, colr)
                    let q = p + out * 0.02, a = q - t * 0.6, b = q + t * 0.6, yb = y3 + 0.2, yt = y3 + 2.15, bk = -out * 1.25
                    far.wall(a, b, yb, yb, yt, yt, out: out, .plain, colr)
                    far.wall(
                        q - t * 0.42 + out * 0.03, q + t * 0.42 + out * 0.03, yb + 0.15, yb + 0.15, yt - 0.35, yt - 0.35, out: out,
                        .glassWin, V3(0.04, 0.045, 0.05))
                    far.quad(v3(b, yt), v3(a, yt), v3(a + bk, yt + 0.1), v3(b + bk, yt + 0.1), .zinc, V3(0.8, 0.8, 0.8))
                    far.triangle(v3(a, yb), v3(a, yt), v3(a + bk, yt), .zinc, V3(0.6, 0.6, 0.6))
                    far.triangle(v3(a, yb), v3(a + bk, yt), v3(a, yt), .zinc, V3(0.6, 0.6, 0.6))
                    far.triangle(v3(b, yb), v3(b, yt), v3(b + bk, yt), .zinc, V3(0.6, 0.6, 0.6))
                    far.triangle(v3(b, yb), v3(b + bk, yt), v3(b, yt), .zinc, V3(0.6, 0.6, 0.6))
                }
            }
        }
        let rm: M = mans || rng.chance(0.55) ? .zinc : .tile, rc = V3(1, 1, 1) * rng.r(0.80, 1.05)
        func up(_ a: V3, _ b: V3, _ c: V3, _ e: V3) {  // force upward normal
            var n = simd_cross(b - a, e - a)
            if simd_length(n) < 1e-5 { n = simd_cross(c - b, a - b) }
            let l = simd_length(n), h = simd_distance((a + b) * 0.5, (c + e) * 0.5)
            n = l > 1e-6 ? n / l : V3(0, 1, 0)
            let uvs = (V2(0, h), V2(W, h), V2(W, 0), V2(0, 0))
            if n.y >= 0 { m.quad(a, b, c, e, rm, rc, uv: uvs, n: n) } else { m.quad(b, a, e, c, rm, rc, uv: uvs, n: -n) }
        }
        up(v3(Am, aM), v3(Bm, bM), v3(Br, bR), v3(Ar, aR))
        up(v3(Ar, aR), v3(Br, bR), v3(B2, bE), v3(A2, aE))
        if W > 6 && dep > 5 {
            for _ in 0..<(1 + look.i(2)) {
                let u = look.r(0.2, 0.8), v = look.r(0.35, 0.7), p0 = mix3(v3(Am, aM), v3(Bm, bM), u), p1 = mix3(v3(Ar, aR), v3(Br, bR), u),
                    p = mix3(p0, p1, v)
                let zz = simd_normalize(p0 - p1), xx = V3(out.y, 0, -out.x), yy = simd_normalize(simd_cross(zz, xx))
                S.parts[K.skylight, default: []].append(SInst.axes(xx, yy, zz, p, tint: V3(1, 1, 1), seed: look.f()))
            }
        }
        if dist(A2, B2) > 0.5 { m.wall(A2, B2, lo, lo, aE, bE, out: perp(t), .plaster, colr * 0.82) }
        // party walls where a neighbour is lower
        func party(_ P: V2, _ Pm: V2, _ Pr: V2, _ P2: V2, _ o: V2, _ nb: Int, _ q: RoofEnd) {
            // the end of the roof is always closed: the house next door may have another roof, or stand at an angle
            let yb = y1 + Float(nb) * fh - 0.5, c = colr * 0.80
            if nb < floors { m.wall(P, P2, yb, yb, y3, y3, out: o, .plaster, c) }
            let yt = y3 + q.m, yr = y3 + q.r, b2 = y3 + q.e
            let n3 = V3(o.x, 0, o.y)
            for (p, q, r) in [
                (v3(P, y3), v3(P2, y3), v3(Pm, yt)), (v3(Pm, yt), v3(P2, y3), v3(Pr, yr)), (v3(Pr, yr), v3(P2, y3), v3(P2, b2))
            ] {
                let f = simd_dot(simd_cross(q - p, r - p), n3) >= 0
                let i0 = m.add(p, n3, .zero, c), i1 = m.add(q, n3, .zero, c), i2 = m.add(r, n3, .zero, c)
                if f { m.tri(i0, i1, i2, .plaster) } else { m.tri(i0, i2, i1, .plaster) }
            }
        }
        party(A, Am, Ar, A2, -t, prev, a)
        party(B, Bm, Br, B2, t, next, b)
        // chimneys on the party wall
        if W > 7 && rng.chance(0.85) && dep > 5 {
            let side = dist(A, A2), dir = norm(A2 - A), long = min(2.8, side * 0.62),
                at = min(4.2, dep * 0.4, max(side * 0.5 - long * 0.1, 0)), y = y3 + a.m - 0.2, hgt: Float = rng.r(1.8, 2.8)
            let c = A + dir * at + t * 0.35, yaw = headingOf(dir)
            // it stands on the roof under it: in a wedge-shaped house that is much lower than the mansard's edge
            func roof(_ d: Float) -> Float {
                let f = clampf(d / max(side, 0.1), 0, 1)
                return f < a.f1
                    ? mix(y3, aM, f / max(a.f1, 0.001))
                    : f < a.f2 ? mix(aM, aR, (f - a.f1) / max(a.f2 - a.f1, 0.001)) : mix(aR, aE, (f - a.f2) / max(1 - a.f2, 0.001))
            }
            let foot = min(y, roof(at - long / 2) - 0.2, roof(at + long / 2) - 0.2), kz = long / 2.8
            if long > 1.2 {
                m.box(v3(c, (foot + y + hgt) * 0.5), V3(0.55, y + hgt - foot, long), .plaster, colr * 0.8, yaw: yaw)
                m.box(v3(c, y + hgt + 0.05), V3(0.68, 0.12, long + 0.14), .plain, colr * 0.9, yaw: yaw)
                S.parts[K.pots, default: []].append(SInst.at(v3(c, y + hgt + 0.1), yaw: yaw, scale: V3(1, 1, kz)))
                far.box(v3(c, y + hgt + 0.35), V3(0.2, 0.5, 2.5 * kz), .flat, V3(0.36, 0.15, 0.08), yaw: yaw)
            }
        }
        _ = n3
        close(S, ch, [A, B], y0, y3 + mh, solid: y3)
    }

    // MARK: street objects
    func place(_ model: Int, _ p: V3, _ yaw: Float = 0, scale: V3 = V3(1, 1, 1), tint: V3 = V3(1, 1, 1)) {
        let seed = look.f()
        if quiet { return }
        placed.append(
            Placed(
                model: model, inst: SInst.at(p, yaw: yaw, scale: scale, tint: tint, seed: seed), p: p,
                r: world.models[model].radius * max(scale.x, scale.y)))
    }
    func lamp(_ p: V2, _ h: Float, _ ch: Chunk, big: Bool) {
        let y = g(p) + 0.1, H: Float = big ? 5.4 : 4.4
        place(mLamp[big ? 1 : 0], v3(p, y), h)
        addCircle(p, 0.16)
        lampGrid[City.key(p, 40), default: []].append(lamps.count)
        lamps.append(v3(p, y + H + 0.3))
    }
    /// one street, one species: planes on most boulevards, limes on every third street
    func limeStreet(_ p: V2) -> Bool {
        var b: (Float, String) = (1e9, "")
        for e in roads.edges where e.cls >= 2 {
            let u = roads.nodes[e.a].p, v = roads.nodes[e.b].p, d = v - u,
                t = clampf(simd_dot(p - u, d) / max(simd_length_squared(d), 1e-4), 0, 1), q = simd_distance_squared(p, u + d * t)
            if q < b.0 { b = (q, e.name) }
        }
        return b.1 != "Boulevard Saint-Germain" && b.1.utf8.reduce(7) { ($0 &* 31 &+ Int($1)) % 9973 } % 3 == 0
    }
    /// `road`: where the road lies, for a tree that grows along a street; neighbours are the same species but never the same tree
    func tree(_ p: V2, _ ch: Chunk, scale s: Float, height: Float = 0, grate: Bool = false, road: V2? = nil, lime: Bool? = nil) {
        let y = g(p) + 0.1 + height
        for _ in 0..<7 { _ = look.f() }
        var t = RNG(UInt64(bitPattern: Int64(p.x * 64) &* 73856093 ^ Int64(p.y * 64) &* 19349663))
        let li = lime ?? t.chance(0.35), free = (0..<6).filter { !lastTrees.contains($0) }, k = li ? 6 + t.i(2) : free[t.i(free.count)]
        if !li {
            lastTrees.append(k)
            if lastTrees.count > 2 { lastTrees.removeFirst() }
        }
        let young = t.f(), tone = V3(mix(0.94, 1.12, young), 1, mix(1.04, 0.90, young)) * t.r(0.93, 1.07)
        place(
            mTree[k], v3(p, y), road.map { headingOf($0) + t.r(-0.28, 0.28) } ?? t.r(0, 6.28), scale: V3(s, s * t.r(0.95, 1.06), s),
            tint: tone)
        if grate { place(mGrate, v3(p, g(p) + 0.162)) }
        addCircle(p, 0.28 * s)
    }
    func morris(_ p: V2, _ ch: Chunk) {
        place(mMorris, v3(p, g(p) + 0.16), look.r(0, 6))
        addCircle(p, 0.8)
    }
    func fountain(_ p: V2, _ ch: Chunk) {
        place(mFountain, v3(p, g(p) + 0.16))
        addCircle(p, 0.5)
    }
    func bench(_ p: V2, _ h: Float, _ ch: Chunk) {
        place(mBench, v3(p, g(p) + 0.16), h)
        let d = headingVec(h) * 0.9
        addSeg(p - d, p + d, 0.4, top: City.seat)
    }
    func kiosk(_ p: V2, _ h: Float, _ ch: Chunk) {
        stalls.append((p, h))
        place(mKiosk, v3(p, g(p) + 0.16), h)
        addPoly(rect(p, 3.3, 1.9, h), top: 3)
    }
    func metro(_ p: V2, _ h: Float, _ ch: Chunk) {
        place(mMetro, v3(p, g(p) + 0.16), h)
        addPoly(rect(p, 2.5, 5, h), top: 1.2)
    }

    /// hides hairline cracks between road strips on the Montmartre slopes
    func hillUnderlay() {
        let m = Mesh(), n = 60, s: Float = 10
        for i in 0..<n {
            for j in 0..<n {
                let o = City.hill + V2(Float(i - n / 2), Float(j - n / 2)) * s
                let q = [o, o + V2(s, 0), o + V2(s, s), o + V2(0, s)]
                if q.allSatisfy({ g($0) < 0.05 }) { continue }
                let h = q.map { self.g($0) - 0.35 }
                m.flat(q[0], q[1], q[2], q[3], (h[0], h[1], h[2], h[3]), .asphalt, scale: 0.17)
            }
        }
        City.tap?(m)
        if let geo = m.geo() { world.chunks.append(geo) }
    }

    // MARK: Seine
    func river() {
        let r = Roads.river
        let m = Mesh()
        var L: [V2] = [], R: [V2] = []
        for i in r.indices {
            let p = V2(r[i].0, r[i].1), a = i > 0 ? V2(r[i - 1].0, r[i - 1].1) : p, b = i < r.count - 1 ? V2(r[i + 1].0, r[i + 1].1) : p
            let d = norm(b - a), n = V2(d.y, -d.x), h = r[i].2 - 6
            if i == 0 {
                L.append(p - d * 500 + n * h)
                R.append(p - d * 500 - n * h)
            }
            L.append(p + n * h)
            R.append(p - n * h)
            if i == r.count - 1 {
                L.append(p + d * 500 + n * h)
                R.append(p + d * 500 - n * h)
            }
        }
        for i in 0..<(L.count - 1) { m.flat(L[i], L[i + 1], R[i + 1], R[i], (-5.2, -5.2, -5.2, -5.2), .water) }
        world.chunks.append(m.geo()!)
    }

    func waterFace(_ f: Int) {
        let ns = roads.faces[f].n, n = ns.count
        let p = ns.map { roads.nodes[$0].p }
        let es = (0..<n).map { roads.edgeOf[Roads.key(ns[$0], ns[($0 + 1) % n])]! }
        func off(_ extra: Float) -> [V2] {
            var r = (0..<n).map { (i: Int) -> V2 in
                let e0 = es[(i + n - 1) % n], e1 = es[i]
                let d0 = norm(p[i] - p[(i + n - 1) % n]), d1 = norm(p[(i + 1) % n] - p[i])
                let h0 = roads.edges[e0].w * 0.5 + extra, h1 = roads.edges[e1].w * 0.5 + extra
                let c = cross2(d0, d1)
                if abs(c) < 0.08 { return p[i] + perp(norm(d0 + d1)) * max(h0, h1) }
                let a = p[i] + perp(d0) * h0, b = p[i] + perp(d1) * h1
                return a + d0 * (cross2(b - a, d1) / c)
            }
            // a side too short for this depth has turned round: its neighbours meet without it
            for i in 0..<n {
                let j = (i + 1) % n, h = (i + n - 1) % n, k = (j + 1) % n
                if simd_dot(r[j] - r[i], p[j] - p[i]) >= 0 { continue }
                let d0 = norm(p[i] - p[h]), d1 = norm(p[k] - p[j]), a = p[i] + perp(d0) * (roads.edges[es[h]].w * 0.5 + extra),
                    b = p[j] + perp(d1) * (roads.edges[es[j]].w * 0.5 + extra), c = cross2(d0, d1)
                if abs(c) > 0.08 {
                    let x = a + d0 * (cross2(b - a, d1) / c)
                    if dist(x, p[i]) < 60 {
                        r[i] = x
                        r[j] = x
                    }
                }
            }
            return r
        }
        // kerb and parapet turn the corner in one piece
        let curb = off(0), edge = off(3.2), stone = off(City.stoneW), rail = [2.7, 2.8, 3.32].map { off($0) }
        for i in 0..<n {
            let j = (i + 1) % n, e = roads.edges[es[i]], ch = chunk((p[i] + p[j]) * 0.5), m = ch.base
            let d = norm(edge[j] - edge[i]), o = perp(d), st = V3(0.72, 0.68, 0.60)
            rims.append([curb[i], curb[j], edge[j], edge[i]])
            func parapet(_ m: Mesh) {
                let (a5, b5, a4, b4, a1, b1) = (rail[0][i], rail[0][j], rail[1][i], rail[1][j], rail[2][i], rail[2][j])
                stand([a5, b5, b1, a1], 0, 1.05)
                m.wall(a4, b4, 0, 0, 1.05, 1.05, out: -o, .plain, st)
                m.quad(v3(a5, 1.05), v3(b5, 1.05), v3(b1, 1.05), v3(a1, 1.05), .plain, st * 1.08, n: V3(0, 1, 0))
                m.wall(a5, b5, 0.92, 0.92, 1.05, 1.05, out: -o, .plain, st * 1.05)
                m.wall(a1, b1, 0.92, 0.92, 1.05, 1.05, out: o, .plain, st * 1.05)
                m.quad(v3(a5, 0.92), v3(b5, 0.92), v3(b4, 0.92), v3(a4, 0.92), .plain, st * 0.8, n: V3(0, -1, 0))
            }
            if dist(p[i], p[j]) < 1 || simd_dot(edge[j] - edge[i], norm(p[j] - p[i])) < 0.02 {
                m.ao = 0
                let k = Float(e.cls) * 512 + 4
                patch(m, p[i], p[j], curb[j], curb[i], (0, 0, 0, 0), .road, (V2(0, k), V2(0, k), V2(0, k), V2(0, k)))
                m.ao = 1
                patch(
                    m, curb[i], curb[j], edge[j], edge[i], (0.155, 0.155, 0.155, 0.155), .slabs,
                    (V2(0, 0.3), V2(1, 0.3), V2(1, 3.2), V2(0, 3.2)))
                if dist(edge[i], edge[j]) > 0.05 && simd_dot(edge[j] - edge[i], p[j] - p[i]) > 0 { parapet(m) }
                continue
            }
            let wd = e.w * 0.5, u0 = Float(e.cls) * 512, Lr = dist(p[i], p[j]), dc = norm(curb[j] - curb[i]), oc = perp(dc),
                Lk = dist(curb[i], curb[j]), nip = min(0.5, Lk * 0.3)
            func on(_ q: V2) -> V2 { V2(simd_dot(q - curb[i], dc), simd_dot(q - curb[i], oc)) }
            m.ao = 0.7
            patch(m, p[i], p[j], curb[j], curb[i], (0, 0, 0, 0), .road, (V2(0, u0), V2(0, u0 + Lr), V2(wd, u0 + Lr), V2(wd, u0)))
            m.ao = 1
            var rl = Rim([curb[i], curb[i] + dc * nip, curb[j] - dc * nip, curb[j]], closed: false)
            rl.n = [(stone[i] - curb[i]) / City.stoneW, oc, oc, (stone[j] - curb[j]) / City.stoneW]
            kerb(m, rl, closed: false, gutter: true, water: 0)
            patch(
                m, stone[i], stone[j], edge[j], edge[i], (0.158, 0.158, 0.158, 0.158), .slabs,
                (on(stone[i]), on(stone[j]), on(edge[j]), on(edge[i])))
            let L = dist(edge[i], edge[j]), A = edge[i], B = edge[j]
            parapet(m)
            addSeg(A - o * 0.2, B - o * 0.2, 0.3)
            if e.bridge {
                m.wall(A, B, -0.6, -0.6, 1.05, 1.05, out: o, .plain, st)
                let na = max(1, Int((L / 17).rounded()))
                for k in 0..<na {
                    let a = A + d * (L * Float(k) / Float(na) + 1.1), b = A + d * (L * Float(k + 1) / Float(na) - 1.1)
                    m.arch(v3(a, -4.6), v3(b, -4.6), rise: 3.3, top: 4.0, dir: v3(-o * 4, 0), .plain, st * 0.95)
                }
                for k in 0...na {
                    let c = A + d * (L * Float(k) / Float(na))
                    m.box(v3(c - o * 1.6, -3.2), V3(2.3, 5.4, 4.2), .plain, st * 0.88, yaw: headingOf(o))
                    if k > 0 && k < na { m.cyl(v3(c + o * 0.5, -6), 1.2, 4.4, 8, .plain, st * 0.88) }
                }
                let nl = max(1, Int(L / 18))
                for k in 0..<nl { lamp(A + d * (L * (Float(k) + 0.5) / Float(nl)) - o * 1.0, 0, ch, big: true) }
            } else {
                m.wall(A, B, -7, -7, 1.05, 1.05, out: o, .quay, st * 0.92, bottom: st * 0.45)
                m.wall(A + o * 0.10, B + o * 0.10, -0.12, -0.12, 0.10, 0.10, out: o, .plain, st)
                m.quad(v3(A + o * 0.10, 0.10), v3(B + o * 0.10, 0.10), v3(B, 0.10), v3(A, 0.10), .plain, st, n: V3(0, 1, 0))
                m.quad(v3(A + o * 0.10, -0.12), v3(B + o * 0.10, -0.12), v3(B, -0.12), v3(A, -0.12), .plain, st * 0.8, n: V3(0, -1, 0))
                var s: Float = 6
                while s < L - 4 {
                    if Int(s / 12) % 3 == 2 {
                        lamp(A + d * s - o * 2.5, 0, ch, big: true)
                    } else {
                        tree(A + d * s - o * 1.5, ch, scale: rng.r(0.9, 1.1))
                    }
                    s += 12
                }
            }
        }
    }

    // MARK: lane paint, crossings, lights
    static let white = V3(0.62, 0.62, 0.59), tar = V3(0.026, 0.026, 0.028)
    /// a strip of paint on a street: middle at s along and o across, l long and w wide. `worn` 0 fresh ... 1 nearly gone
    func paint(
        _ m: Mesh, _ i: Int, _ s: Float, _ o: Float, _ l: Float, _ w: Float, _ col: V3 = City.white, worn: Float = 0.3, y: Float = 0.006,
        turn: Float = 0
    ) {
        let e = roads.edges[i], a = roads.nodes[e.a].p, d = norm(roads.nodes[e.b].p - a), r = perp(d), k = Float(e.cls) * 512,
            ct = cos(turn), sn = sin(turn), keep = m.ao
        m.ao = 1 - worn
        defer { m.ao = keep }
        // on the hill in small pieces that follow the slope
        let hill = uphill(a + d * s + r * o, d * (l * 0.5), r * (w * 0.5)), nl = hill ? max(1, Int((l / 0.65).rounded(.up))) : 1,
            nw = hill ? max(1, Int((w / 0.65).rounded(.up))) : 1
        for il in 0..<nl {
            for iw in 0..<nw {
                let x0 = -l + 2 * l * Float(il) / Float(nl), x1 = -l + 2 * l * Float(il + 1) / Float(nl),
                    y0 = -w + 2 * w * Float(iw) / Float(nw), y1 = -w + 2 * w * Float(iw + 1) / Float(nw)
                let
                    q = [V2(x0, y0), V2(x1, y0), V2(x1, y1), V2(x0, y1)].map { x -> V2 in
                        V2(s, o) + V2(x.x * ct - x.y * sn, x.x * sn + x.y * ct) * 0.5
                    }, p = q.map { a + d * $0.x + r * $0.y }, h = p.map { self.onto($0) + y }, uv = q.map { V2($0.y, k + $0.x) }
                patch(m, p[0], p[1], p[2], p[3], (h[0], h[1], h[2], h[3]), .mark, (uv[0], uv[1], uv[2], uv[3]), col)
            }
        }
    }
    func markings() {
        var dice = RNG(909)
        for (i, e) in roads.edges.enumerated() where !e.dead {
            let a = roads.nodes[e.a].p, b = roads.nodes[e.b].p, L = dist(a, b), d = (b - a) / L, m = chunk((a + b) * 0.5).detail,
                hand = Street.owns(self, i)
            let s0 = setback[i].0 + 5.5, s1 = L - setback[i].1 - 5.5, age = dice.r(0.10, 0.62)
            if e.cls >= 1 && s1 > s0 && !hand {
                for o in e.cls == 3 ? [Float(0), 4.1, -4.1, 8.2, -8.2] : (e.cls == 2 ? [0, 3.7, -3.7] : [0]) {
                    var s = s0 + 1.5
                    while s < s1 {
                        let mid = o == 0 && e.cls != 4
                        paint(m, i, s, o, mid ? 3 : 1.5, 0.12, worn: age + dice.r(-0.1, 0.15))
                        s += mid ? 4.5 : 5
                    }
                }
            }
            if e.cls >= 1 && !hand {
                var s = dice.r(6, 26)
                while s < L - 6 {
                    let l = dice.r(1.4, 5), w = dice.r(0.8, 2.2), o = dice.r(-0.5, 0.5) * (e.w - 4.6)
                    mend(m, i, s, o, l, w, dice.chance(0.6) ? 0.70 : 1.22)
                    s += dice.r(16, 44)
                }
            }
            for n in [e.a, e.b] where roads.nodes[n].lights && L > 24 {  // approaching node n: right-hand kerb
                let dir = n == e.b ? d : -d, sb = n == e.b ? setback[i].1 : setback[i].0,
                    post = roads.nodes[n].p - dir * (sb + City.stopBack) + perp(dir) * (e.w * 0.5 + 0.62)
                // where streets meet at a sharp angle the pavement begins further back: the light stands at its tip, not in the carriageway
                var q = post, back: Float = 0
                let most: Float = min(30, L * 0.6 - 4)
                let
                    near = roads.faces.filter { $0.kind != .water }.map { roads.pts($0) }.filter { l in l.contains { dist($0, post) < 260 }
                    }, stones = rims.filter { r in r.contains { dist($0, post) < 50 } }
                func inRoad(_ q: V2) -> Bool {
                    let o: V2 = perp(dir) * 0.35, f: V2 = dir * 0.35
                    if roads.onRoad(q) || roads.onRoad(q + o) || roads.onRoad(q + f) || roads.onRoad(q - f) { return true }
                    if !near.contains(where: { polyContains($0, q) }) { return false }
                    return !stones.contains { r in [q, q + o, q - o, q + f, q - f].allSatisfy { polyContains(r, $0) } }
                }
                while back < most && inRoad(q) {
                    back += 0.5
                    q = post - dir * back
                }
                // no pavement on that side at all: the other one
                if inRoad(q) {
                    back = 0
                    repeat {
                        q = post - perp(dir) * (e.w + 1.24) - dir * back
                        back += 0.5
                    } while back < most && inRoad(q)
                }
                // nor there: the nearest there is
                if inRoad(q) {
                    search: for k in 1...50 {
                        for n in 0..<24 {
                            let t = post + headingVec(Float(n) * .pi / 12) * (Float(k) * 0.5)
                            if !inRoad(t) && !insideBuilding(t) {
                                q = t
                                break search
                            }
                        }
                    }
                }
                place(mSignal, v3(q, g(q)), headingOf(-dir))
                addCircle(q, 0.12)
                signals.append(Signal(node: n, edge: i, p: q - dir * 0.17, h: headingOf(-dir)))
                let s = n == e.b ? L - sb - City.stopBack : sb + City.stopBack, sg: Float = n == e.b ? 1 : -1
                var o: Float = 0.5
                while o < e.w * 0.5 - 0.5 {
                    paint(m, i, s, sg * o, 0.15, 0.5, worn: age)
                    o += 1
                }
            }
        }
        for c in crossings {
            let e = roads.edges[c.edge], a = roads.nodes[e.a].p, s = simd_dot(c.p - a, c.d),
                m = chunk((a + roads.nodes[e.b].p) * 0.5).detail, age = dice.r(0.10, 0.55)
            var o = -c.w * 0.5 + 0.75
            while o < c.w * 0.5 - 0.4 {
                paint(m, c.edge, s, o, c.half * 2, 0.5, worn: age + dice.r(-0.08, 0.12))
                o += 1.0
            }
        }
        slots.removeAll { t in
            crossings.contains { abs(simd_dot(t.p - $0.p, $0.d)) < $0.half + 2.9 && abs(simd_dot(t.p - $0.p, perp($0.d))) < $0.w * 0.5 + 1 }
        }
    }
    /// a mended piece of road with a seam of tar round it
    func mend(_ m: Mesh, _ i: Int, _ s: Float, _ o: Float, _ l: Float, _ w: Float, _ tone: Float, turn: Float = 0) {
        let e = roads.edges[i], a = roads.nodes[e.a].p, d = norm(roads.nodes[e.b].p - a), r = perp(d), k = Float(e.cls) * 512, keep = m.ao
        m.ao = 0.7
        // on the hill in small pieces, like the paint: one stiff piece would dip under the road and show only a dark corner
        let hill = uphill(a + d * s + r * o, d * (l * 0.5), r * (w * 0.5)), nl = hill ? max(1, Int((l / 0.65).rounded(.up))) : 1,
            nw = hill ? max(1, Int((w / 0.65).rounded(.up))) : 1
        for il in 0..<nl {
            for iw in 0..<nw {
                let x0 = s + l * (Float(il) / Float(nl) - 0.5), x1 = s + l * (Float(il + 1) / Float(nl) - 0.5),
                    y0 = o + w * (Float(iw) / Float(nw) - 0.5), y1 = o + w * (Float(iw + 1) / Float(nw) - 0.5)
                let q = [V2(x0, y0), V2(x1, y0), V2(x1, y1), V2(x0, y1)], p = q.map { a + d * $0.x + r * $0.y },
                    h = p.map { onto($0) + 0.003 }, uv = q.map { V2($0.y, k + $0.x) }
                patch(m, p[0], p[1], p[2], p[3], (h[0], h[1], h[2], h[3]), .road, (uv[0], uv[1], uv[2], uv[3]), V3(1, 1, 1) * tone)
            }
        }
        m.ao = keep
        for t in [Float(-1), 1] {
            paint(m, i, s, o + t * w / 2, l + 0.04, 0.035, City.tar, y: 0.005)
            paint(m, i, s + t * l / 2, o, 0.035, w, City.tar, y: 0.005)
        }
    }

    // MARK: beyond the ring road
    /// the outer half of the ring road; laid before the paint, which has to lie on it
    func ringRoad() {
        for (i, e) in roads.edges.enumerated() where !e.dead && roads.facesOfEdge[i].count == 1 {
            let f = roads.faces[roads.facesOfEdge[i][0]].n
            var a = roads.nodes[e.a].p, b = roads.nodes[e.b].p
            if let k = f.firstIndex(of: e.a), f[(k + 1) % f.count] != e.b { swap(&a, &b) }
            let d = norm(b - a), o = -perp(d), m = chunk((a + b) * 0.5 - o * 20).base, u = a - d * 2, v = b + d * 2
            drape(m, [u, v, v + o * 13, u + o * 13], 0, .road, scale: 0.17)
        }
    }
    func outskirts() {
        // the strips along the ring road leave a wedge open at every corner of the town: close it, or the sky shows through like a sheet of fog
        var into: [Int: (V2, Bool)] = [:], from: [Int: (V2, Bool)] = [:]
        for (i, e) in roads.edges.enumerated() where !e.dead && roads.facesOfEdge[i].count == 1 {
            let q = roads.faces[roads.facesOfEdge[i][0]], f = q.n
            var a = e.a, b = e.b
            if let k = f.firstIndex(of: a), f[(k + 1) % f.count] != b { swap(&a, &b) }
            let o = -perp(norm(roads.nodes[b].p - roads.nodes[a].p))
            from[a] = (o, q.kind == .water)
            into[b] = (o, q.kind == .water)
        }
        for (n, u) in into {
            guard let v = from[n] else { continue }
            let p = roads.nodes[n].p, m = chunk(p - (u.0 + v.0) * 10).base
            // where land meets the river there is a bank, seen from the water and from the land
            if u.1 != v.1 {
                let land = u.1 ? v.0 : u.0, t = u.1 ? -perp(land) : perp(land), s = p + t * 2.02
                for side in [t, -t] {
                    m.wall(s + land * 13, s + land * 420, -7, -7, -0.18, -0.18, out: side, .plain, V3(0.5, 0.47, 0.42))
                    if !(abs(cross2(u.0, v.0)) < 1e-3) {
                        let w = u.1 ? u.0 : v.0
                        m.wall(p + w * 13, p + w * 420, -7, -7, -0.15, -0.15, out: side, .plain, V3(0.5, 0.47, 0.42))
                    }
                }
            }
            if abs(cross2(u.0, v.0)) < 1e-3 { continue }
            let far: Float = 420, steps = max(1, Int(acosf(clampf(simd_dot(u.0, v.0), -1, 1)) / 0.3))
            func dir(_ k: Int) -> V2 { norm(mix2(u.0, v.0, Float(k) / Float(steps))) }
            for k in 0..<steps {
                let a = dir(k), b = dir(k + 1)
                drape(m, [p, p + a * 13, p + b * 13], -0.03, .road, scale: 0.17)
                m.flat(
                    p + a * 12, p + a * far, p + b * far, p + b * 12, (g(p) - 0.25, -0.25, -0.25, g(p) - 0.25), .grass, V3(0.8, 0.8, 0.8),
                    scale: 0.17)
                if !u.1 && !v.1 {
                    let wa = p + a * 13, wb = p + b * 13
                    m.wall(wa, wb, g(wa) - 0.3, g(wb) - 0.3, g(wa) + 3.2, g(wb) + 3.2, out: -norm(a + b), .plain, V3(0.63, 0.63, 0.6))
                    addSeg(wa, wb, 0.5)
                }
            }
        }
        for (i, e) in roads.edges.enumerated() where !e.dead && roads.facesOfEdge[i].count == 1 {
            let f = roads.faces[roads.facesOfEdge[i][0]].n
            var a = roads.nodes[e.a].p, b = roads.nodes[e.b].p
            if let k = f.firstIndex(of: e.a), f[(k + 1) % f.count] != e.b { swap(&a, &b) }
            let o = -perp(norm(b - a)), L = dist(a, b), d = (b - a) / L
            let ch = chunk((a + b) * 0.5 - o * 20), m = ch.base
            func strip(_ x0: Float, _ x1: Float, _ y: Float, _ mat: M, _ c: V3) {
                let ex: Float = 2
                let ea: V2 = a - d * ex, eb: V2 = b + d * ex, o0: V2 = o * x0, o1: V2 = o * x1
                let n =
                    g(ea + o0) + g(eb + o0) + g(mix2(ea, eb, 0.5) + o0) + g(ea + o1) + g(eb + o1) > 0.02 ? max(1, Int(dist(ea, eb) / 6)) : 1
                // on the hill the road follows the slope
                for k in 0..<n {
                    let p0 = mix2(ea, eb, Float(k) / Float(n)), p1 = mix2(ea, eb, Float(k + 1) / Float(n)),
                        q: [V2] = [p0 + o0, p1 + o0, p1 + o1, p0 + o1]
                    m.flat(q[0], q[1], q[2], q[3], (g(q[0]) + y, g(q[1]) + y, g(q[2]) + y, g(q[3]) + y), mat, c, scale: 0.17)
                }
            }
            let wa = a + o * 13 - d * 3, wb = b + o * 13 + d * 3
            let water = roads.faces[roads.facesOfEdge[i][0]].kind == .water
            m.wall(wa, wb, g(wa), g(wb), g(wa) + (water ? 1.1 : 3.2), g(wb) + (water ? 1.1 : 3.2), out: -o, .plain, V3(0.63, 0.63, 0.6))
            addSeg(wa, wb, 0.5)
            if water {
                m.flat(a - d * 2 + o * 8, b + d * 2 + o * 8, b + d * 2 + o * 420, a - d * 2 + o * 420, (-5.26, -5.26, -5.26, -5.26), .water)
                m.wall(wa + o * 0.3, wb + o * 0.3, -7, -7, 1.1, 1.1, out: o, .plain, V3(0.7, 0.67, 0.6))
                continue
            }
            strip(13, 420, -0.2, .grass, V3(0.8, 0.8, 0.8))
            var s: Float = 0
            while s < L {
                for row in 0..<3 where rng.chance(0.8) {
                    let h = rng.r(12, 26) + (rng.chance(0.12) ? rng.r(15, 45) : 0), w = rng.r(16, 30)
                    let c = a + d * (s + rng.r(0, 12)) + o * (34 + Float(row) * 48 + rng.r(0, 16)), dp = rng.r(12, 20)
                    let q = rect(c, dp, w, headingOf(d))
                    addPoly(q, top: h)
                    for k in 0..<4 {
                        let p0 = q[k], p1 = q[(k + 1) % 4]
                        let out = norm((p0 + p1) * 0.5 - c)
                        m.wall(
                            p0, p1, -1, -1, g(c) + h, g(c) + h, out: out, .facadeF, look.pick(City.palF) * 0.9, u0: 0,
                            u1: (dist(p0, p1) / 11).rounded(), v0: (h / 11.8), v1: 0)
                    }
                    m.flatPoly(q, { _ in self.g(c) + h }, .zinc, V3(0.6, 0.6, 0.6), scale: 1)
                }
                s += 34
            }
        }
    }
}

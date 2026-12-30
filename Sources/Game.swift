import AppKit
import Metal
import SpriteKit
import simd

final class Input {
    private let lock = NSLock()
    private var down = Set<UInt16>(), hits = Set<String>(), _mx: Float = 0, _my: Float = 0
    var mouseL = false, mouseR = false, shift = false
    var controller = false
    // gamepad
    var lx: Float = 0, ly: Float = 0, rx: Float = 0, ry: Float = 0, rt: Float = 0, lt: Float = 0, padA = false, padAim = false
    func key(_ c: UInt16, _ d: Bool) {
        lock.lock()
        if d { down.insert(c) } else { down.remove(c) }
        lock.unlock()
    }
    func hit(_ s: String) {
        lock.lock()
        hits.insert(s)
        lock.unlock()
    }
    func mouse(_ x: Float, _ y: Float) {
        lock.lock()
        _mx += x
        _my += y
        lock.unlock()
    }
    func clear() {
        lock.lock()
        down.removeAll()
        mouseL = false
        mouseR = false
        shift = false
        lock.unlock()
    }
    func isDown(_ c: UInt16...) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return c.contains { down.contains($0) }
    }
    func take() -> (Set<String>, Float, Float) {
        lock.lock()
        defer {
            hits.removeAll()
            _mx = 0
            _my = 0
            lock.unlock()
        }
        return (hits, _mx, _my)
    }
    // physical key positions: works on AZERTY and QWERTY alike
    var fwd: Bool { isDown(13, 126) }
    var back: Bool { isDown(1, 125) }
    var left: Bool { isDown(0, 123) }
    var right: Bool { isDown(2, 124) }
    var space: Bool { isDown(49) }
}

enum Weapon: Int {
    case fists, pistol
    var name: String { self == .fists ? L("Poings", "Fists") : L("Pistolet", "Pistol") }
}

final class Player {
    private(set) lazy var fig = Figure(Look.zelie)  // made on first use, once the scans are loaded
    var pos = V2(0, 0), y: Float = 0, vy: Float = 0, heading: Float = 0, velocity = V2(0, 0)
    var hp: Float = 100, money = 80, weapon: Weapon = .fists, ammo = 0, hasPistol = false
    var vehicle: Vehicle? = nil, gone = false, attackT: Float = 9, cool: Float = 0, sinceHurt: Float = 99, downT: Float = 0,
        onGround = true, aiming = false, struck = false
    /// what the body does on foot; `against` is how long somebody has been walking into a wall
    var drive = Drive(), against: Float = 0, fell: Float = 0, onBack = false, blows = 0, tumble: Tumble? = nil
    /// getting onto something: how the body stood before, in the vehicle's own space
    var mount: Change? = nil, going: Approach? = nil
    /// how fast somebody was when they first felt the wall in front of them, and for how long the hands stay on it
    // side: what the player rubs along, which way it faces and how long ago
    var rush: Float = 0, leant: Float = 0, held = false, side: (n: V2, t: Float)? = nil, along = false
}

// 0 ammo 1 cash 2 snail
struct Pickup {
    var kind: Int
    var p: V2
    var y: Float
    var node: Node
    var id: Int
    var life: Float
}
final class PropObj {
    let prop: Prop, node: Node
    var single = false, shape: Chassis.Outline?, still: Float = 0, last: Float = -1
    var p: V2, y: Float, v = V2(0, 0), vy: Float = 0, loose = false, t: Float = 0, w = V3(0, 0, 0),
        rot = simd_quatf(angle: 0, axis: V3(0, 1, 0))
    init(_ q: Prop, _ n: Node, _ city: City) {
        prop = q
        node = n
        p = q.p
        let u = city.under(q.p, 0)
        y = u.h + (u.kerb <= 0 ? u.up : 0)
        rot = simd_quatf(angle: q.yaw, axis: V3(0, 1, 0))
        n.simdPosition = v3(p, y)
        n.simdOrientation = rot
    }
}

/// a step of loading that runs beside the others; `value` waits for it
final class Later<T> {
    private let group = DispatchGroup()
    private var made: T?
    init(_ f: @escaping () -> T) { DispatchQueue.global(qos: .userInitiated).async(group: group) { autoreleasepool { self.made = f() } } }
    func meanwhile(_ f: () -> Void) {
        let until = DispatchTime.now() + 120
        while group.wait(timeout: .now() + 0.004) == .timedOut && DispatchTime.now() < until { f() }
    }
    var value: T {
        // the first start on a slow Mac: the system translates every program for its chip
        guard group.wait(timeout: .now() + 600) == .success else { GPU.stop("loading timed out") }
        defer { made = nil }
        return made!
    }
}

final class Game {
    let scene = Scene(), renderer: Renderer, city = City(), models: CarModels, audio: Audio, input = Input(), hud: HUD
    var sky: SkyMaps { renderer.sky }
    let player = Player()
    var shop: ShopFloor?
    var missions: Missions!
    let flock = Flock()
    let saving = TownSaving(), card = Card()
    var freeAfter = 0.0, freeIssue: FreeIssue?
    var errands: TownJobs?
    var story: Story?
    private var counterStaff = [Look]()
    var vehicles: [Vehicle] = [], peds: [Ped] = [], props: [Int: PropObj] = [:], pickups: [Pickup] = [], nearBlocks: [Int] = []
    let sight = LampSight(), riders = Riders()
    let fragments = Fragments()
    let bins = Bins()
    var showDamage = true
    weak var lastDriven: Vehicle?
    var savedCar: SavedCar?
    private(set) var reopening = false
    var rng = RNG(RNG.birth), time: Float = 0, dayRate: Float = 1.0 / 60
    // camera
    var yaw: Float = 0, pitch: Float = 0.12, camDist: Float = 5, camPos = V3(0, 60, 0), sinceMouse: Float = 9, shake: Float = 0,
        fov: Float = 62, camMode = 0, lookAt = V3(0, 0, 0)
    // law
    var heat: Float = 0, unseen: Float = 0, copTimer: Float = 0, patrolMiss = 0, known = V2(1e6, 1e6)
    var level: Int { heat < 1 ? 0 : (heat < 22 ? 1 : (heat < 46 ? 2 : (heat < 72 ? 3 : (heat < 96 ? 4 : 5)))) }
    enum Mode { case menu, play, paused, map, over }
    var settings = Settings.read(), page = SettingsPage(), menu = Menu()
    var mode: Mode = .menu, overT: Float = 0, overKind = 0
    // time not yet driven, see Drive.swift
    var stepLeft: Float = 0, around: [Vehicle] = [], reach: [V3] = [], cam = Chase(), astride: Astride?
    var carHeads = [Int](repeating: -1, count: 1024), carNext: [Int] = [], carOrder: [Int] = [], carList: [Vehicle] = [], widest: Float = 0
    var obstacles: [Obstacle] = [], touches: [Chassis.Hit] = []
    var popT: Float = 0, stats = (kills: 0, stolen: 0, km: Float(0)), snails = Set<Int>(), snailPos: [V2] = [], testing = false
    var looks: [Look] = [], pool: [Int: [Figure]] = [:]
    var signalNodes: [Int: Node] = [:], walkNodes: [Int: Node] = [:], walkGeo: [Geo] = [], sigGeo: Geo!, propGeo: [Geo] = [],
        pickGeo: [Geo] = [], flashes: [(p: V3, c: V3, r: Float, life: Float, t: Float)] = []
    // weather: long dry spells, then a shower that leaves the streets shining
    var rain: Float = 0, wet: Float = 0, nextRain: Float = 250, showers: Float = 0, fixedRain: Float? = nil
    var garages: [V2] = [V2(420, 30), V2(-600, 120), V2(-40, -700)]
    var respawnHospital = V2(40, -20), respawnPolice = V2(-120, -60), area = "", street = "", areaT: Float = 0
    var lastDt: Float = 0.016, slow: Float = 1, quality = 2

    init(silent: Bool, progress: @escaping (Float) -> Void) {
        var clock = CACurrentMediaTime()
        Game.laps = []
        func lap(_ s: String) {
            let n = CACurrentMediaTime()
            Startup.session?.step(s)
            Game.laps.append((s, n - clock))
            clock = n
        }
        var last = clock
        func stage(_ s: String) {
            let n = CACurrentMediaTime()
            Startup.session?.step(s)
            Game.stages.append((s, n - last))
            last = n
        }
        Game.stages = []
        if !Town.wanted { Carving.begin() }
        let early = Later { [city] in city.prepare() }
        let lib = Renderer.library(), mats = Materials(lib)
        Memory.mem("start")
        Scans.shared = Scans.open(mats.table.count)
        if Startup.release {
            if Scans.shared == nil { Startup.fail(.file("scans.pack")) }
            if Strides.shared == nil { Startup.fail(.file("strides.pack")) }
        }
        Cast.shared?.heads.enter()
        Cast.shared?.start(Cast.company)
        autoreleasepool { mats.build(Textures()) }
        Memory.mem("textures")
        stage("textures")
        let cars = Later {
            let a = Town.clock, m = CarModels(), b = Town.clock
            m.split()
            Chassis.Outline.learn(m)
            m.hang()
            return (m, b - a, Town.clock - b)
        }
        let own = mats.tex.count
        Scans.shared?.install(mats)
        Cast.shared?.heads.leave()
        mats.settle(own)
        Memory.mem("scans")
        progress(0.05)
        stage("scans")
        let drawing = Later { Renderer(lib, mats) }
        progress(0.1)
        city.progress = { progress(0.1 + $0 * 0.8) }
        let town = city
        autoreleasepool { town.build(early) }
        Memory.mem("city")
        stage("building")
        let map = Later { [city] in HUD.drawMap(city) }
        if City.town == nil { town.curbs = Curbs(town) }
        renderer = drawing.value
        Memory.mem("drawing")
        stage("curbs, renderer wait")
        renderer.world = city.world
        do {
            var seen = Set<Int>()
            let gs = (city.world.chunks + city.world.chunks.compactMap(\.simple)).filter { seen.insert($0.gid).inserted }
            DispatchQueue.concurrentPerform(iterations: gs.count) { gs[$0].grid(25) }
            let ms = (city.world.models.flatMap(\.lods) + city.doors.flatMap { $0.leaves.flatMap(\.geo) }).filter {
                seen.insert($0.gid).inserted
            }
            DispatchQueue.concurrentPerform(iterations: ms.count) { ms[$0].group() }
        }
        City.town?.renderer = renderer
        stage("grids, groups")
        lap("city")
        let first = City.town.map { Game.place($0) }
        func pump() { if let p = first { City.town?.early(p) } }
        pump()
        let solids = Later { [city] in
            let a = Town.clock
            city.solids.learn(city)
            return Town.clock - a
        }
        audio = Audio(silent: silent)
        audio.mixer.volume = Volume(settings)
        if first != nil { map.meanwhile(pump) }
        hud = HUD(city, map)
        stage("sound, map")
        if first != nil { cars.meanwhile(pump) }
        let (m, built, measured) = cars.value
        models = m
        Memory.mem("cars")
        stage("vehicles wait")
        Game.stages += [("vehicle models", built), ("mirrors, outlines", measured)] + city.parts
        city.rise(self)
        lap("vehicles, map")
        pump()
        scene.rootNode.addChildNode(city.root)
        for i in 0..<26 { looks.append(Scans.shared == nil ? Look.random(&city.rng) : Look.passer(i, &city.rng)) }
        // more faces, without disturbing the numbers the city is built from
        if Scans.shared != nil {
            var own = RNG(77)
            for i in 26..<Crowd.everyone.count { looks.append(Look.passer(i, &own)) }
        }
        if life.on || life.district {
            life.waiters = (life.on ? Crowd.waiters + Crowd.keepers : Crowd.waiters).map { w in
                var l = Look()
                l.person = w.body
                l.who = w
                return l
            }
        }
        if City.town?.rounds != nil {
            counterStaff = TownJobs.uniforms(looks)
        }
        let cast =
            looks + life.waiters + counterStaff + [.cop, .goon, .baron, Missions.gustave, Missions.vesper, .zelie]
            + Crowd.bus.map { Look(person: $0.body, who: $0) }
        let plain = cast.filter { !$0.scanned }
        if !plain.isEmpty { Figure.prepare(plain) }
        var hard: [Geo] = Scans.shared?.traced ?? []
        for d in city.doors where d.real {
            for leaf in d.leaves {
                leaf.geo[0].trace = leaf.geo[1]
                hard.append(leaf.geo[1])
            }
        }
        hard += city.world.chunks
        hard += city.world.models.compactMap(\.trace)
        hard += models.traced
        hard += plain.flatMap { Figure.shape($0).rt.map(\.1) }
        renderer.traceable(hard)
        if Memory.on {
            Memory.list("streets, houses", city.world.chunks)
            Memory.list("repeated things", city.world.models.compactMap(\.trace))
            Memory.list("vehicles", models.traced)
            Memory.list("scans", Scans.shared?.traced ?? [])
            Memory.mem("tracing")
        }
        lap("tracing")
        // build everything now, not during play
        Figure.prepare(cast.filter(\.scanned))
        Memory.mem("people")
        scene.rootNode.addChildNode(player.fig.node)
        scene.cut = true
        lap("people")
        pump()
        buildSmallModels()
        if let t = City.town, !t.bins.places.isEmpty { bins.prepare(t.bins) }
        for k in Loose.mass.indices { _ = Loose.of(k, propNode(k)) }
        _ = life.doors
        if life.on || life.district {
            Thing.prepare()
            Cyclists.prepare()
        }
        lap("small models")
        pump()
        Game.stages.append(("street solids", solids.value))
        // Both vehicle builders have taken their copy of the original shop fronts.
        for (i, geo) in city.shopFronts { city.world.models[i].lods[1] = geo }
        city.shopFronts = []
        lap("solids wait")
        var r = RNG(20)
        while City.town == nil && snailPos.count < 20 {
            let b = city.blocks[r.i(city.blocks.count)]
            if b.loop.count > 2, !snailPos.contains(where: { dist($0, b.loop[0]) < 260 }) { snailPos.append(b.loop[0]) }
        }
        garages = garages.map { roadSpot($0).0 }
        respawnHospital = walkSpot(V2(-10, -110))
        respawnPolice = walkSpot(V2(-100, -85))
        missions = Missions(self)
        Floor.use(city)
        player.pos = walkSpot(City.town?.start ?? Missions.bistro)
        player.heading = 2
        yaw = 2
        if let t = City.town, let rounds = t.rounds {
            errands = TownJobs(self, t, rounds.value)
            story = Story(self, t, errands!)
            t.rounds = nil
        }
        load()
        hud.game = self
        lap("places")
        if let t = City.town {
            flock.prepare()
            garages = []
            t.arrive(player.pos, share: 0.4)
            lap("first squares")
        }
        Simpler.all(self)
        lap("simpler versions")
        Heap.tidy()
        Folds.uploading.wait()
        progress(1)
    }

    // MARK: helpers
    func roadSpot(_ p: V2, lane: Int = 0) -> (V2, Float) {
        guard let n = city.roads.nearestEdge(p) else { return (p, 0) }
        let e = city.roads.edges[n.0], a = city.roads.nodes[e.a].p, b = city.roads.nodes[e.b].p, d = norm(b - a)
        let L = dist(a, b), s = clampf(simd_dot(n.1 - a, d), min(12, L * 0.5), max(L - 12, L * 0.5))
        return (a + d * s + perp(d) * (Driver.offs(e)[0] + e.shift), headingOf(d))
    }
    func walkSpot(_ p: V2) -> V2 {
        if let w = City.town?.walk { return w.spot(p) }
        var b = p, bd: Float = 1e9
        for k in city.blocks {
            for i in k.loop.indices {
                let q = closestOnSeg(k.loop[i], k.loop[(i + 1) % k.loop.count], p).0
                let d = dist(q, p)
                if d < bd {
                    bd = d
                    b = q
                }
            }
        }
        return b
    }
    /// where this street stands in the 24 seconds of its lights: whether it is the main one, and since when
    private func townPhase(_ n: Int, _ e: Int) -> (main: Bool, t: Float) {
        let R = city.roads, es = R.nodes[n].edges
        let main = es.max { R.edges[$0].cls < R.edges[$1].cls }!
        func d(_ x: Int) -> V2 { norm(R.nodes[R.other(x, n)].p - R.nodes[n].p) }
        let g0 = abs(simd_dot(R.nodes[n].group > 0 ? R.nodes[n].axis : d(main), d(e))) > 0.7
        return (g0, (time + R.nodes[n].phase).truncatingRemainder(dividingBy: 24))
    }
    func townLight(_ n: Int, _ e: Int) -> Int {
        let (main, t) = townPhase(n, e)
        if main { return t < 10 ? 0 : (t < 12 ? 1 : 2) } else { return t < 12 ? 2 : (t < 22 ? 0 : (t < 23.2 ? 1 : 2)) }
    }
    /// how many seconds the cars of this street still have red
    func townRed(_ n: Int, _ e: Int) -> Float {
        let (main, t) = townPhase(n, e)
        if main { return t < 12 ? 0 : 24 - t }
        return t < 12 ? 12 - t : (t < 23.2 ? 0 : 36 - t)
    }
    func curbHeight(_ p: V2) -> Float { city.raised(p) }
    /// nearest thing inside the driving corridor: gap, its speed along dir, lateral side, is it the player
    func obstacle(_ v: Vehicle, _ dir: V2, _ range: Float, pedsOnly: Bool) -> (Float, Float, Float, Bool)? {
        var best: (Float, Float, Float, Bool)? = nil
        let r = perp(dir)
        if !pedsOnly {
            for o in vehicles where o !== v {
                let d = o.pos - v.pos
                if simd_length_squared(d) > (range + 8) * (range + 8) { continue }
                let f = simd_dot(d, dir), l = simd_dot(d, r)
                let ext = abs(simd_dot(o.fwd, dir)) * o.hl + abs(simd_dot(perp(o.fwd), dir)) * o.hw,
                    wid = abs(simd_dot(o.fwd, r)) * o.hl + abs(simd_dot(perp(o.fwd), r)) * o.hw
                if f > 0.5, abs(l) < wid + v.hw + 0.12 {
                    let g = f - ext - v.hl
                    if g < range, best == nil || g < best!.0 { best = (g, simd_dot(o.vel, dir), l, o === player.vehicle) }
                }
            }
        }
        func body(_ p: V2, _ vel: V2, _ pl: Bool) {
            let d = p - v.pos, f = simd_dot(d, dir), l = simd_dot(d, r)
            if f > 0, f < range + v.hl, abs(l) < v.hw + 0.65 {
                let g = f - v.hl - 0.4
                if best == nil || g < best!.0 { best = (g, max(0, simd_dot(vel, dir)), l, pl) }
            }
        }
        for p in peds where p.state != .air && !p.removed {
            if simd_distance_squared(p.pos, v.pos) < 900 { body(p.pos, headingVec(p.heading) * p.speed, false) }
        }
        if player.vehicle == nil && !player.gone { body(player.pos, player.velocity, true) }
        return best
    }

    // MARK: spawning
    func figure(_ look: Int, _ l: Look) -> Figure {
        if var a = pool[look], let f = a.popLast() {
            pool[look] = a
            f.node.isHidden = false
            f.node.castsShadow = true
            f.node.reflects = true
            for c in f.node.children {
                c.glow = 0
                c.shop = 0
                c.shelter = 0
                c.palette = -10
                c.seen = -10
            }
            f.pose = Pose()
            f.scene = nil
            f.speed = 0
            f.scan?.settle()
            return f
        }
        return Figure(l)
    }
    /// which passer-by this is: whoever is seen in a vehicle is who gets out of it
    func number(_ w: Persona) -> Int? {
        looks.firstIndex { $0.persona?.name == w.name } ?? Crowd.bus.firstIndex { $0.name == w.name }.map { 110 + $0 }
    }
    /// a passer-by is whoever is furthest from being seen twice
    @discardableResult func spawnPed(_ role: Ped.Role, _ p: V2, _ h: Float, look: Look? = nil, who: Int? = nil, source: String = #function)
        -> Ped
    {
        var id: Int, l: Look
        switch role {
        case .cop:
            id = 100
            l = .cop
        case .goon:
            id = 101
            l = .goon
        case .boss:
            id = 102
            l = .baron
        default:
            var k = rng.i(looks.count)
            if let who {
                k = who
            } else if look == nil && life.on {
                k = freshLook(p)
            } else if look == nil {
                var best: Float = -1
                for _ in 0..<9 {
                    let c = rng.i(looks.count), d = peds.reduce(Float(1e6)) { $1.lookId == c ? min($0, dist($1.pos, p)) : $0 }
                    if d > best {
                        best = d
                        k = c
                    }
                    if d > 1e5 { break }
                }
            }
            id = look == nil ? k : -1
            if let who, Crowd.bus.indices.contains(who - 110) {
                let w = Crowd.bus[who - 110]
                l = Look(person: w.body, who: w)
            } else if let who, counterStaff.indices.contains(who - 300) {
                l = counterStaff[who - 300]
            } else if let who, who >= 200 {
                id = who
                l = life.waiters[(who - 200) % life.waiters.count]
            } else {
                l = look ?? looks[k]
            }
        }
        let q = Ped(figure(id, l), id, role, p, h)
        if timeTownLife { q.source = source }
        if role == .cop || role == .goon || role == .boss {
            q.state = .fight
            q.hp = role == .boss ? 320 : (role == .goon ? 90 : 100)
        }
        scene.rootNode.addChildNode(q.fig.node)
        peds.append(q)
        return q
    }
    func arm(_ p: Ped) {
        p.armed = true
        p.fig.hold(gunNode())
    }
    func gunNode() -> Node { Node(geometry: pickGeo[0]) }
    // nobody goes on talking to the air
    func leaveSpot(_ p: Ped) {
        if p.spot < 0 { return }
        let i = p.spot, sc = p.fig.scene
        usedSpots.remove(i)
        p.spot = -1
        p.fig.node.isHidden = false
        p.fig.node.castsShadow = true
        p.fig.node.reflects = true
        for c in p.fig.node.children {
            c.glow = 0
            c.shop = 0
            c.shelter = 0
            c.palette = -10
            c.seen = -10
        }
        if sc == "phone" { p.fig.hold(nil) }
        p.fig.scene = nil
        if !indoors(i), sc == "talk" || sc == "listen" && i > 0 && city.spots[i - 1].scene == "talk",
            let q = peds.first(where: { $0.spot == (sc == "talk" ? i + 1 : i - 1) }), q.state == .stand
        {
            q.state = .walk
        }
    }
    /// people at café tables, chatting on the pavement, looking at their phones
    func seat(_ c: V2, _ gx: Int, _ gy: Int, _ night: Float) {
        // those in the shops come on top of the others, see Customers.swift
        let S = city.staffed, most = life.on ? 30 : (City.town?.rim == nil ? 16 : 34)
        var at: [Int] = []
        for x in (gx - 1)...(gx + 1) {
            for y in (gy - 1)...(gy + 1) { at += (city.spotGrid[(x + 5000) * 20000 + y + 5000] ?? []).filter { $0 >= S } }
        }
        // a listener comes with whoever talks; the cafés fill their own chairs
        var others = usedSpots.reduce(0) { $0 + ($1 < S ? 0 : 1) } - (life.on ? life.cafes.held.count : 0)
        for i in at where !usedSpots.contains(i) {
            if others >= most || life.on && rain > 0.15 { return }
            if life.district && i < (city.cafes.last?.last ?? 0) { continue }
            let s = city.spots[i], two = s.scene == "talk", places = two ? [i, i + 1] : [i]
            if s.scene == "listen" && i > 0 && city.spots[i - 1].scene == "talk" || (life.on && s.scene == "sit") { continue }
            if (i &* 7919 &+ 13) % 100 >= (s.scene == "sit" ? (City.town?.street?.guests(sky.hour, rain) ?? (night > 0.5 ? 40 : 58)) : 80)
                || (two && (usedSpots.contains(i + 1) || others > most - 2)) || (s.prop >= 0 && broken.contains(s.prop))
            {
                continue
            }
            if places.contains(where: { j in
                let q = city.spots[j].p, d = dist(q, c)
                if life.district && (!arrived && seen(q, 1.2) || City.town?.what(q) == .road) { return true }
                return d > 60 || (!fresh && newHere == 0 && (d < 16 || (life.on ? seen(q, 1.2) : d < 40 && inView(q))))
                    || vehicles.contains { $0.contains(q, 0.5) }
            }) {
                continue
            }
            for j in places {
                let t = city.spots[j]
                usedSpots.insert(j)
                others += 1
                let q = spawnPed(.civ, t.p, t.h)
                q.settle(j, t, phone: Node(geometry: pickGeo[5]))
            }
            if !fresh && newHere == 0 { return }
        }
    }
    static var opened: Double { laps.reduce(0) { $0 + $1.1 } }
    static var laps: [(String, Double)] = [], stages: [(String, Double)] = []  // how long the parts of the start took
    var newHere = 0, pace: Float = 6
    private(set) lazy var life = Life(self)
    private(set) lazy var traffic = Traffic(self)
    var usedSpots = Set<Int>(), fresh = false, arrived = false, popAt = V2(1e6, 1e6), tickNo = 0, staffAt = V2(1e6, 1e6), staffing = false,
        cost = [Double](repeating: 0, count: 12)
    var timeTownLife = false, before: [Int: V2] = [:]
    var lifeCPU: UInt64 = 0
    /// time spent, only for tests: 0 people deciding, 1 their bodies, 2 drivers, 3 filling the street
    @inline(__always) func clocked(_ i: Int, _ f: () -> Void) {
        if !testing {
            f()
            return
        }
        if timeTownLife && (i == 0 || i == 8) {
            let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
            f()
            lifeCPU += clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start
            return
        }
        let a = CACurrentMediaTime()
        f()
        cost[i] += CACurrentMediaTime() - a
    }
    func removePed(_ p: Ped) {
        // twice would put one body into the pool twice, and two people would share it
        if p.removed { return }
        leaveSpot(p)
        life.forget(p)
        p.fig.clear()
        p.removed = true
        p.fig.node.removeFromParentNode()
        p.fig.hold(nil)
        if p.lookId >= 0 {
            p.fig.scan?.settle()
            pool[p.lookId, default: []].append(p.fig)
        }
    }
    @discardableResult func spawnCar(_ k: Kind, _ c: Int, _ p: V2, _ h: Float, parked: Bool = false) -> Vehicle {
        let v = Vehicle(k, c, p, h, models, parked: parked)
        v.land(city, wet)
        scene.rootNode.addChildNode(v.node)
        vehicles.append(v)
        return v
    }
    func removeCar(_ v: Vehicle) {
        v.node.removeFromParentNode()
        v.dead = v.dead || false
        vehicles.removeAll { $0 === v }
    }
    func inView(_ p: V2) -> Bool {
        let d = p - V2(camPos.x, camPos.z)
        return simd_dot(norm(d), headingVec(yaw)) > 0.45
    }

    var single = Driver.Single()
    func populate() {
        if fresh && life.on { life.errands.opened = time }
        let c = player.pos, night = sky.night
        // arrived: at the start and after a jump (hospital, police) what stands in the street is all there at once, seen or not
        arrived = fresh || dist(c, popAt) > 40
        popAt = c
        let street = City.town?.street
        if street != nil { newHere = arrived ? 14 : max(0, newHere - 1) }
        let arrive = newHere > 0
        nearBlocks = city.blocks.indices.filter { dist(city.blocks[$0].center, c) < 170 }
        // moving traffic
        vehicles.removeAll { v in
            if v === player.vehicle || v.mission { return false }
            if v.gone { return true }
            let d = dist(v.pos, c)
            if v.siren && d > 235 && patrolSeen(v.pos, v.fwd) { return false }
            if life.on {
                let parked = v.slot != nil && !v.awake
                if d > (parked ? 165 : 240)
                    || (d > (parked ? 88 : 195) && (parked || v.driver?.mode == .cruise || v.dead) && !seen(v.pos, 1)
                        && (!parked || !life.line(v.pos)))
                {
                    v.node.removeFromParentNode()
                    return true
                }
                return false
            }
            let far: Float = v.slot != nil && !v.awake ? 112 : 235
            if d > far || (d > 130 && v.driver?.mode == .cruise && !inView(v.pos)) || (v.dead && d > 70 && !inView(v.pos)) || hopeless(v) {
                v.node.removeFromParentNode()
                return true
            }
            return false
        }
        let moving = vehicles.filter { $0.driver?.mode == .cruise }, cruising = moving.count
        // nobody drives into a jam that need not
        var want = Int(mix(34, 20, night))
        if let s = story { want = Int(Float(want) * s.quiet) }
        if street != nil, cruising > 0 {
            pace = mix(pace, moving.reduce(0) { $0 + len($1.vel) } / Float(cruising), arrive ? 0 : 0.008)
            if arrive { pace = 6 }
            want = min(want, Int(mix(24, 34, clampf((pace - 2.4) / 1.6, 0, 1))))
        }
        if life.district && cruising < want {
            clocked(8) { want -= life.riders.fillTown(c, want - cruising) }
        }
        if life.on {
            traffic.fill(c)
        } else if street != nil && arrive && cruising < want {
            // who arrives in a real town finds its traffic there already: near by and in sight as well, most of it on the larger streets
            var put = 0
            for k in 0..<70 where put < 6 {
                let a = rng.r(0, 6.283), r = k < 40 ? rng.r(12, 95) : rng.r(60, 200), p = c + V2(cos(a), sin(a)) * r
                guard let n = city.roads.nearestEdge(p) else { continue }
                let e = city.roads.edges[n.0], L = city.roads.edgeLen(n.0)
                if rng.chance(e.cls == 0 ? 0.8 : (e.cls == 1 ? 0.45 : 0)) || L < (e.half > 0 ? 9 : 34)
                    || (e.stretch >= 0 && city.roads.inside[e.stretch] != [0, 0])
                {
                    continue
                }
                let to = e.oneway || rng.chance(0.5) ? e.b : e.a, from = city.roads.other(n.0, to), lane = rng.i(Driver.offs(e).count)
                if City.town?.rim != nil && city.roads.blind[n.0 * 2 + (to == e.b ? 0 : 1)] { continue }
                let q = Driver.lanePoint(city, n.0, from: from, L * rng.r(0.3, 0.7), lane), d = dist(q, c)
                if d < 11 || d > 205 || vehicles.contains(where: { dist($0.pos, q) < 9 }) || peds.contains(where: { dist($0.pos, q) < 4 }) {
                    continue
                }
                // buses and vans only where they fit
                let roll = rng.f()
                var kind: Kind =
                    roll < 0.36
                    ? .hatch
                    : (roll < 0.60
                        ? .sedan : (roll < 0.74 ? .van : (roll < 0.90 ? .taxi : (roll < 0.92 ? .sport : (e.cls >= 2 ? .bus : .hatch)))))
                if let x = city.roads.exits[kind], x[n.0 * 2 + (to == e.b ? 0 : 1)] != 0 { kind = .hatch }
                let at = City.town?.routes?.place(q, city.roads, n.0, from, lane, kind) ?? q
                if at != q {
                    let distance = dist(at, c)
                    if distance < 11 || distance > 205 || vehicles.contains(where: { dist($0.pos, at) < 9 })
                        || peds.contains(where: { dist($0.pos, at) < 4 })
                    {
                        continue
                    }
                }
                let v = spawnCar(kind, Spec.paint(kind, &rng), at, headingOf(city.roads.nodes[to].p - city.roads.nodes[from].p))
                v.driver = Driver(.cruise, seed: v.id)
                v.driver!.start(city, n.0, to: to, lane: lane, kind: kind)
                v.vel = v.fwd * 6
                put += 1
            }
        } else if cruising < want {
            for _ in 0..<(street == nil ? 5 : 9) {
                let a = rng.r(0, 6.283), r = rng.r(75, 205), p = c + V2(cos(a), sin(a)) * r
                if r < 135 && inView(p) { continue }
                guard let n = city.roads.nearestEdge(p) else { continue }
                let e = city.roads.edges[n.0]
                if e.cls == 0 && rng.chance(0.7) || street != nil && e.cls == 1 && rng.chance(0.4) { continue }
                let L = city.roads.edgeLen(n.0)
                if L < (e.half > 0 ? 7 : 34) || (e.stretch >= 0 && city.roads.inside[e.stretch] != [0, 0]) { continue }
                let to = e.oneway || rng.chance(0.5) ? e.b : e.a, from = city.roads.other(n.0, to), lane = rng.i(Driver.offs(e).count)
                if City.town?.rim != nil && city.roads.blind[n.0 * 2 + (to == e.b ? 0 : 1)] { continue }
                if e.stretch >= 0 {
                    single.look(self)
                    if !single.open(Driver.Single.key(e, e.a == from), time) { continue }
                }
                let q = Driver.lanePoint(city, n.0, from: from, L * 0.45, lane)
                if vehicles.contains(where: { dist($0.pos, q) < 11 }) || (dist(q, c) < 60) || (dist(q, c) < 120 && inView(q)) { continue }
                let roll = rng.f()
                let k: Kind =
                    roll < 0.36
                    ? .hatch
                    : (roll < 0.60
                        ? .sedan : (roll < 0.74 ? .van : (roll < 0.90 ? .taxi : (roll < 0.92 ? .sport : (e.cls >= 2 ? .bus : .hatch)))))
                if let exits = city.roads.exits[k], exits[n.0 * 2 + (e.a == from ? 0 : 1)] != 0 { continue }
                let at = City.town?.routes?.place(q, city.roads, n.0, from, lane, k) ?? q
                if at != q {
                    let distance = dist(at, c)
                    if distance < 60 || (distance < 120 && inView(at)) || vehicles.contains(where: { dist($0.pos, at) < 11 })
                        || peds.contains(where: { dist($0.pos, at) < 4 })
                    {
                        continue
                    }
                }
                if e.stretch >= 0 { single.take(Driver.Single.key(e, e.a == from), time) }
                let v = spawnCar(k, Spec.paint(k, &rng), at, headingOf(city.roads.nodes[to].p - city.roads.nodes[from].p))
                v.driver = Driver(.cruise, seed: v.id)
                v.driver!.start(city, n.0, to: to, lane: lane, kind: k)
                v.vel = v.fwd * 7
                break
            }
        }
        // parked cars
        var have = Set<Int>()
        for v in vehicles { if let s = v.slot { have.insert(s) } }
        let gx = Int(floor(c.x / 40)), gy = Int(floor(c.y / 40))
        var added = 0
        let wide = life.on ? 4 : 2
        outer: for x in (gx - wide)...(gx + wide) {
            for y in (gy - wide)...(gy + wide) {
                for i in city.slotGrid[(x + 5000) * 20000 + y + 5000] ?? [] where !have.contains(i) && !taken.contains(i) {
                    let s = city.slots[i], far = dist(s.p, c)
                    if life.on ? !life.stands(s.p, far, i, 150, 122) : far > 92 { continue }
                    let near: Float = City.town?.rim == nil ? 4.6 : (s.kind == 3 ? 0.7 : 1.9)
                    if vehicles.contains(where: { dist($0.pos, s.p) < ($0.slot == nil ? 4.6 : near) }) { continue }
                    var r = RNG(UInt64(i) &* 31 &+ 5)
                    let roll = r.f()
                    var k: Kind =
                        roll < 0.42
                        ? .hatch : (roll < 0.70 ? .sedan : (roll < 0.81 ? .van : (roll < 0.82 ? .sport : (roll < 0.94 ? .scooter : .taxi))))
                    // who may park there
                    if City.town?.rim != nil {
                        let q = r.f()
                        if s.kind == 1 && q < 0.45 || s.kind == 6 && q < 0.35 || s.kind == 3 && q < 0.15 || q < 0.06 {
                            taken.insert(i)
                            continue
                        }
                        k =
                            s.kind == 3
                            ? .scooter
                            : (s.kind == 6
                                ? .taxi
                                : (s.kind == 1 ? .van : (roll < 0.52 ? .hatch : (roll < 0.86 ? .sedan : (roll < 0.98 ? .van : .sport)))))
                    }
                    let v = spawnCar(k, Spec.paint(k, &r), s.p, s.h, parked: true)
                    v.slot = i
                    added += 1
                    if added > 2 { break outer }
                }
            }
        }
        // walkers
        func away(_ p: Ped, _ d: Float) -> Bool {
            if !indoors(p.spot) { return false }
            if d > 96 || (d > Game.shopReach + 8 && !inView(p.pos)) || !inShop(p.spot) && (p.fig.node.isHidden || d > 44) { removePed(p) }
            return true
        }
        if life.on {
            for p in peds where !p.mission && (p.role != .civ || p.spot >= 0) && !(p.spot >= 0 && life.cafes.held.contains(p.spot)) {
                let d = dist(p.pos, c)
                if away(p, d) || onDuty(p) { continue }
                if d > 125 || (d > 70 && !seen(p.pos, 1)) || (p.out && p.timer > 14 && !seen(p.pos, 0.5))
                    || (p.role == .cop && level == 0 && d > 50 && !seen(p.pos, 1))
                {
                    removePed(p)
                }
            }
            peds.removeAll { $0.removed }
            life.fill(c)
        } else {
            let garden = City.town?.file.wholeSixth == true ? City.town?.walk : nil
            let nearby = garden?.gardenNear(c) ?? []
            let visitors = TownWalk.visitors(nearby.count, sky.hour, rain)
            var inside = 0
            for p in peds where !p.mission {
                let d = dist(p.pos, c)
                if away(p, d) || onDuty(p) { continue }
                if life.district && (p.mind?.own == true || p.spot >= 0 && life.cafes.held.contains(p.spot)) { continue }
                if p.role == .civ, p.state == .walk, garden?.garden(p.way.0, p.way.1) == true {
                    if d > 90 || inside >= visitors && (visitors == 0 || !seen(p.pos, 1.2)) { removePed(p) } else { inside += 1 }
                    continue
                }
                if d > (street == nil ? 105 : 158) || (d > 62 && !inView(p.pos) && !(street != nil && p.role == .cop && level > 0))
                    || (p.out && p.timer > 14 && !inView(p.pos)) || (p.role == .cop && level == 0 && d > 50 && !inView(p.pos))
                {
                    removePed(p)
                }
            }
            peds.removeAll { $0.removed }
            // over a bridge people always walk
            let bridge = street != nil && City.town!.bridges.contains { $0.holds(c) },
                wantP =
                    (bridge ? 16 : 0)
                    + (street.map {
                        $0.crowd(
                            c, wide: (city.roads.nearestEdge(c)).map { city.roads.edges[$0.0].cls >= 2 && $0.2 < 30 } ?? false, sky.hour)
                    } ?? Int(mix(34, 17, night)))
            // Reserve part of the usual crowd for the paths, within the same street limit.
            let target = visitors > 0 ? max(wantP, visitors + 8) : wantP
            if life.district {
                clocked(8) { townCrowd(c, target, nearby, visitors - inside, bridge) }
            }
            var tries = 0
            while !life.district && peds.filter({ $0.role == .civ && $0.spot < 0 }).count < target
                && tries < (street == nil ? 4 : (arrive ? 40 : 9))
                && !nearBlocks.isEmpty
            {
                tries += 1
                let b = nearBlocks[rng.i(nearBlocks.count)], l = city.blocks[b].loop
                if l.count < 3 { continue }
                let k = rng.i(l.count), q = mix2(l[k], l[(k + 1) % l.count], rng.f()), d = dist(q, c)
                if d > 92 || d < 20 || (d < 48 && inView(q)) { continue }
                let p = spawnPed(.civ, q, 0)
                p.block = b
                p.dir = rng.chance(0.5) ? 1 : -1
                p.vert = p.dir > 0 ? (k + 1) % l.count : k
            }
        }
        staff(c)
        seat(c, gx, gy, night)
        // knockable things
        for (k, o) in props
        where life.on
            ? {
                let d = dist(o.p, c)
                return d > 125 || d > 102 && !life.line(o.p) || o.t > 12 && !seen(o.p, 0.4)
            }() : dist(o.p, c) > 75 || o.t > 12
        {
            if life.district && o.t <= 12 {
                if let i = street?.terraceOf[k] {
                    if life.cafes.isOpen(i) { continue }
                } else if o.prop.kind == 1 && dist(o.p, c) <= 92 {
                    continue
                }
            }
            o.node.removeFromParentNode()
            props[k] = nil
        }
        // whoever sits has a chair under them, always
        if life.on {
            for j in usedSpots {
                let i = city.spots[j].prop
                if i >= 0 && props[i] == nil && !broken.contains(i) && dist(city.props[i].p, c) < 124 {
                    let n = propNode(city.props[i].kind)
                    scene.rootNode.addChildNode(n)
                    props[i] = PropObj(city.props[i], n, city)
                }
            }
        }
        let far = life.on ? 3 : 1
        var fill = 0
        for x in (gx - far)...(gx + far) {
            for y in (gy - far)...(gy + far) {
                for i in city.propGrid[(x + 5000) * 20000 + y + 5000] ?? []
                where props[i] == nil && !broken.contains(i)
                    && (life.on
                        ? fill < 24 && life.stands(city.props[i].p, dist(city.props[i].p, c), i, 115, 96) : dist(city.props[i].p, c) < 58)
                {
                    fill += arrived ? 0 : 1
                    let n = propNode(city.props[i].kind)
                    scene.rootNode.addChildNode(n)
                    props[i] = PropObj(city.props[i], n, city)
                }
            }
        }
        // signals
        for (k, n) in signalNodes where dist(city.signals[k].p, c) > 130 {
            n.removeFromParentNode()
            signalNodes[k] = nil
        }
        for x in (gx - 3)...(gx + 3) {
            for y in (gy - 3)...(gy + 3) {
                for i in city.sigGrid[(x + 5000) * 20000 + y + 5000] ?? [] where signalNodes[i] == nil {
                    let n = Node(geometry: sigGeo), q = Node(geometry: sigGeo)
                    q.simdScale = V3(0.31, 0.31, 0.31)
                    q.castsShadow = false
                    n.addChildNode(q)
                    n.castsShadow = false
                    scene.rootNode.addChildNode(n)
                    signalNodes[i] = n
                }
            }
        }
        for (i, w) in city.walks.enumerated() {
            let near = dist(V2(w.p.x, w.p.z), c) < 70
            if near && walkNodes[i] == nil {
                let n = Node(geometry: walkGeo[0])
                n.castsShadow = false
                scene.rootNode.addChildNode(n)
                walkNodes[i] = n
            } else if !near, let n = walkNodes[i] {
                n.removeFromParentNode()
                walkNodes[i] = nil
            }
        }
        // snails
        for (i, p) in snailPos.enumerated()
        where !snails.contains(i) && dist(p, c) < 90 && !pickups.contains(where: { $0.kind == 2 && $0.id == i }) { addPickup(2, p, id: i) }
    }
    var taken = Set<Int>(), broken = Set<Int>()

    // MARK: main loop
    private var jobs: [() -> Void] = [], jobLock = NSLock()
    /// anything coming from the window thread that touches the world goes through here
    func later(_ f: @escaping () -> Void) {
        jobLock.lock()
        jobs.append(f)
        jobLock.unlock()
    }
    func tick(_ rawDt: Float) {
        jobLock.lock()
        let todo = jobs
        jobs = []
        jobLock.unlock()
        if !todo.isEmpty { timed("jobs \(todo.count)") { for f in todo { f() } } }
        let (keys, mx, my) = input.take()
        lastDt = rawDt
        if card.step(self, min(rawDt, 0.05), keys) { return hud.update(rawDt) }
        let hits = menuInput(keys)
        if saving.confirm(hits, paused: mode == .paused) { save(automatic: true) }
        if hits.contains("esc") { if mode == .play { mode = .paused } else if mode == .paused || mode == .map { mode = .play } }
        if hits.contains("map") || hits.contains("tab") { if mode == .play { mode = .map } else if mode == .map { mode = .play } }
        if hits.contains("return") && (mode == .menu || mode == .paused) {
            if mode == .menu { timed("begin") { begin() } }
            mode = .play
        }
        if City.town != nil {
            if (mode == .paused || saving.confirming) && saving.restart(hits, paused: mode == .paused) { newGame() }
        } else if mode == .paused && hits.contains("n") {
            newGame()
        }
        if mode == .paused || mode == .map {
            audio.hush()
            if mode == .map && City.town != nil {
                errands?.progress.welcome.mapped = true
                missions.navigate(rawDt)
                if hits.contains("cam") { hud.townMap?.recenter(player.pos) }
            }
            hud.update(rawDt)
            return
        }
        let dt = min(rawDt, 0.05) * slow
        time += dt
        if mode == .menu {
            menu(dt)
            audio.follow(self, dt)
            hud.update(rawDt)
            return
        }
        sky.hour += dt * dayRate
        if sky.hour >= 24 { sky.hour -= 24 }
        if let t = City.town { timed("town") { t.step(player.vehicle?.pos ?? player.pos, player.vehicle?.vel ?? player.velocity) } }
        popT -= dt
        if popT <= 0 {
            popT = 0.1
            timed("populate") { clocked(3) { populate() } }
            timed("police") { police() }
        }
        if let t = City.town { bins.stream(self, t) }
        look(mx, my, dt)
        if !player.gone {
            timed("control") { control(hits, dt) }
            if City.town != nil { comeBack(dt) }
        }
        timed("world") { world(dt) }
        timed("law") { law(dt) }
        timed("missions") {
            if City.town == nil { return missions.update(dt, hits) }
            story?.update(dt, hits)
            missions.navigate(dt)
        }
        // before the camera, which then shows the new place at once
        if mode == .over {
            overT += dt / slow
            if overT > 4.2 { respawn() }
        }
        timed("camera") { camera(dt) }
        errands?.update(dt, hits)
        timed("atmosphere") { atmosphere(dt) }
        timed("sound") { sound(dt) }
        saving.update(self, rawDt)
        timed("hud") { hud.update(rawDt) }
    }
    var slowest = ""
    func timed(_ n: String, _ f: () -> Void) {
        if !testing {
            f()
            return
        }
        let a = CACurrentMediaTime()
        f()
        let d = CACurrentMediaTime() - a
        if d > (time < 0.05 ? 0.001 : 0.008) { slowest += "\(n) \(Int(d * 1000)) " }
    }
    func begin() {
        renderer.paper.words = nil
        sky.hour = savedHour
        hud.banner(
            "PANAME",
            City.town != nil
                ? City.town!.greeting(player.pos, savedHour)
                : missions.index == 0
                    ? Game.trial
                        ? L("Boulevard Saint-Germain, 11 h", "Boulevard Saint-Germain, 11 am")
                        : L("Quartier Latin, 15 h 36", "Latin Quarter, 3:36 pm") : L("Bon retour, Zélie", "Welcome back, Zélie"), 3.2)
        if let p = stays(player.pos) {
            player.pos = p
        } else {
            player.pos = walkSpot(player.pos)
            if City.town != nil { player.y = City.ground(player.pos) }
        }
        if let t = City.town {
            t.arrive(player.pos)
            player.y = t.stand(player.pos, player.y)
        }
        audio.tune(0)
        savedCar?.restore(self)
        savedCar = nil
        if reopening, let t = City.town, t.rim != nil { ensureFooting(t) }
        reopening = false
        popT = 0
        fresh = true
        for _ in 0..<44 { populate() }
        fresh = false
        scene.cut = true
    }
    func menu(_ dt: Float) {
        // The name stands behind the roofs only while the title menu is visible.
        if page.open || menu.page != .list {
            renderer.paper.words = nil
        } else if renderer.paper.words == nil {
            renderer.paper.words = Words(lines: ["PANAME"], far: City.town == nil ? 95 : 260)
        }
        if let q = City.town {
            let t = time * 0.045, c = player.pos, p = c + V2(cos(t), sin(t)) * 120
            q.step(c, V2(0, 0))
            camPos = v3(p, City.ground(p) + 42)
            scene.cam.pos = camPos
            scene.cam.look = v3(c, City.ground(c) + 28)
            scene.cam.fieldOfView = 62
            sky.hour = 18.2
            atmosphere(dt)
            return
        }
        let t = time * 0.045, c = V2(-900, -60)
        let p = V3(c.x + cos(t + 0.9) * 165, 26 + sin(time * 0.1) * 8, c.y + sin(t + 0.9) * 165)
        camPos = p
        scene.cam.pos = p
        scene.cam.look = V3(-985, 74, -112)
        scene.cam.fieldOfView = 66
        sky.hour = 18.9
        atmosphere(dt)
    }

    func look(_ mx: Float, _ my: Float, _ dt: Float) {
        let (ax, ay) = settings.look(mx, my, input.rx, input.ry, dt, aiming: player.aiming)
        if abs(ax) + abs(ay) > 0.0004 { sinceMouse = 0 } else { sinceMouse += dt }
        yaw = wrapPi(yaw - ax)
        pitch = clampf(pitch + ay, -0.75, 1.15)
    }

    func control(_ hits: Set<String>, _ dt: Float) {
        let P = player
        P.cool -= dt
        P.attackT += dt * 2.7
        P.sinceHurt += dt
        if P.sinceHurt > 7 && P.hp < 100 { P.hp = min(100, P.hp + dt * 5) }
        shop = findShop()
        // nobody turns round half way through a door
        if leaving > 0 && time >= leaving { leaving = 0 }
        if (hits.contains("use") && errands?.interact() != true) || leaving > 0 {
            if P.mount != nil || P.fig.scan?.climbing ?? false {
            } else if P.vehicle != nil {
                exitCar()
            } else if P.going != nil {
                P.going!.hurry = true
            } else if insideShop == nil {
                enterCar()
            }
        }
        if hits.contains("cam") { camMode = (camMode + 1) % 3 }
        if hits.contains("job") && City.town == nil { missions.quickJob() }
        if let v = P.vehicle {
            var th: Float = (input.fwd ? 1 : 0) - (input.back ? 1 : 0), tu: Float = (input.right ? 1 : 0) - (input.left ? 1 : 0)
            th += input.rt - input.lt
            tu += input.lx
            v.throttle = clampf(th, -1, 1)
            v.turn = clampf(tu, -1, 1)
            v.hand = input.space || input.padA
            if missions.freeze {
                v.throttle = 0
                v.hand = true
            } else if leaving > 0 {
                let u = v.speed
                v.throttle = abs(u) < 0.5 ? 0 : (u > 0 ? -1 : 1)
                v.hand = abs(u) < 0.5
            }
            if let c = P.mount, c.slide != 0, c.u < 0.8 {
                v.throttle = 0
                v.turn = 0
            }
            autopilot?.drive(v, self, dt)
            // whoever is not in the way only starts and looks round
            if hits.contains("horn") {
                audio.oneShot(.horn, vol: 0.7)
                for p in peds where p.role == .civ && dist(p.pos, v.pos + v.fwd * 8) < 14 && p.state == .walk {
                    let d = p.pos - v.pos, l = len(d), way = simd_dot(d, v.fwd) > 0 && abs(d.x * v.fwd.y - d.y * v.fwd.x) < 1.9 && l < 13
                    if !way && p.fig.scene != "sit" {
                        p.fig.scan?.start(
                            v3(v.pos, v.y + 1.1), clampf(1.25 - l / 15, 0.25, 1), after: l * 0.006 + Float(p.serial % 7) * 0.02)
                        continue
                    }
                    if p.mind?.car?.kind == .taxi && p.fig.scene == "sit" {
                        life.startle(p, v.pos, 0.5)
                    } else {
                        p.state = .flee
                        p.threat = v.pos
                        p.timer = 2.5
                    }
                }
            }
            if hits.contains("radio") {
                audio.tune((audio.station + 1) % 4)
                hud.toast(Audio.names[audio.station])
            }
            P.pos = v.pos
            P.y = v.y
            P.velocity = v.vel
            P.heading = v.heading
            stats.km += len(v.vel) * dt / 1000
            if v.health <= 0 && !v.dead { v.burning += dt }
            return
        }
        // on foot
        lookRound()
        if hits.contains("1") { setWeapon(.fists) }
        if P.hasPistol && (hits.contains("2") || hits.contains("3")) { setWeapon(.pistol) }
        if hits.contains("next") { setWeapon(P.weapon == .fists && P.hasPistol ? .pistol : .fists) }
        P.aiming = (input.mouseR || input.padAim) && P.weapon == .pistol
        if P.tumble != nil {
            if P.going != nil { letGo() }
            P.fig.gaze = nil
            P.fig.speed = 0
            tumbling(dt)
            return
        }
        if P.downT > 0 {
            if P.going != nil { letGo() }
            if P.fell == 0 { P.onBack = simd_dot(P.velocity, headingVec(P.heading)) < 0 }
            P.fell += dt
            let v0 = len(P.velocity)
            if P.fell < 0.35 && v0 > 0.8 {
                P.heading += wrapPi(headingOf(P.onBack ? -P.velocity : P.velocity) - P.heading) * (1 - exp(-9 * dt))
            }
            let from = P.pos, left = P.downT - dt
            P.downT = P.fig.scan?.lays == true ? max(left, Pose.rising) : left
            P.velocity *= exp(-3 * dt)
            P.pos += P.velocity * dt
            let local = shop?.takesStep(from) == true
            if let r = local ? shopStep(from, P.pos) : city.resolve(P.pos, 0.3, y: P.y) {
                P.velocity -= r.1 * min(0, simd_dot(P.velocity, r.1)) * 1.25
                P.pos = r.0
            }
            if !local {
                if let b = P.fig.scan { P.pos = b.up(P.pos, city) }
                P.pos = room(P.pos, was: from, P.y, 0.24, wall: 0.28, body: Game.lying(P.heading)).0
            }
            held(from)
            P.y = shop?.floor(P.pos) ?? City.town?.stand(P.pos, P.y) ?? City.ground(P.pos) + curbHeight(P.pos)
            placePlayer()
            P.fig.gaze = nil
            P.fig.speed = 0
            P.fig.apply(.fall(P.fell, left: P.downT, back: P.onBack), dt, rate: 40)
            return
        }
        P.fell = 0
        let f = headingVec(yaw), r = perp(f)
        var d = f * ((input.fwd ? 1 : 0) - (input.back ? 1 : 0) + input.ly) + r * ((input.right ? 1 : 0) - (input.left ? 1 : 0) + input.lx)
        let m = min(1, len(d))
        if m > 0.05 { d = norm(d) } else { d = .zero }
        let load = errands?.load
        let sprint = input.shift && !P.aiming && load?.heavy != true
        let top: Float = P.aiming ? 1.7 : (insideShop != nil ? 2.1 : (sprint ? 7.4 : 3.9))
        let pace: Float = load?.heavy == true ? 1.85 : (load == nil ? top : top * 0.85)
        var push = m
        if let a = approach(d, m, dt) { (d, push) = a }
        if P.vehicle != nil { return }
        if simd_distance_squared(P.velocity, P.drive.v) > 1e-4 || abs(wrapPi(P.heading - P.drive.heading)) > 1e-3 {
            P.drive.place(P.heading, P.velocity)
        }  // something else moved them
        if P.onGround, m > 0.05, P.going == nil, !P.aiming, let s = P.side {
            (d, push, P.along) = Game.past(d, push, s.n, P.along)
        } else {
            P.along = false
        }
        P.drive.step(
            d * push, top: pace, face: P.going?.face ?? (P.aiming || P.weapon == .pistol && P.attackT < 1.6 ? yaw : nil),
            ground: P.onGround,
            dt)
        P.heading = P.drive.heading
        let wall = shop.map { shopReach($0, d) } ?? feel(dt), from = P.pos
        P.pos += P.drive.v * dt
        let to = P.pos
        var stone: V2? = nil
        if let q = shopStep(from, P.pos) {
            stone = q.1
            let into = simd_dot(P.drive.v, q.1)
            P.pos = q.0
            if into < 0 {
                P.drive.v -= q.1 * into
                if simd_dot(P.drive.wants ?? V2(0, 0), q.1) < -0.35 {
                    P.against += dt
                    if P.rush > 1.8 {
                        P.fig.scan?.motion?.shove(-q.1 * clampf(P.rush / 8, 0.25, 0.8))
                        P.rush = 0
                    }
                }
            }
        } else {
            P.against = max(0, P.against - 3 * dt)
        }
        P.velocity = P.drive.v  // along a wall, not into it
        impact()
        if shop?.takesStep(from) != true { P.pos = room(P.pos, was: from, P.y, 0.30, wall: 0.34, settled: true).0 }
        bins.foot(self, from)
        let off = P.pos - to
        if let n = stone ?? (len(off) > 0.0005 && len(off) < 0.3 ? norm(off) : nil) {
            P.side = (n, 0)
        } else if let s = P.side {
            P.side = s.t > 0.12 ? nil : (s.n, s.t + dt)
        }
        held(from)
        let ground = shop?.floor(P.pos) ?? City.town?.stand(P.pos, P.y) ?? Floor.high(P.pos)
        if (input.space || input.padA) && P.onGround && !P.aiming && shop == nil {
            P.vy = 5.4
            P.onGround = false
        }
        P.vy -= 15 * dt
        P.y += P.vy * dt
        if P.y <= ground {
            P.y = P.onGround ? damp(P.y, ground, 11, dt) : ground
            if P.y < ground - 0.3 { P.y = ground }
            P.vy = 0
            P.onGround = true
        } else if P.onGround && P.y < ground + 0.3 {
            P.y = damp(P.y, ground, 11, dt)
            P.vy = 0
        } else if P.y > ground + 0.3 {
            P.onGround = false
        }
        if P.onGround, let level = shop?.floor(P.pos) { P.y = level }
        // somebody who turns away from the wall is free at once
        if P.against > 0, let w = P.drive.wants, wall.map({ simd_dot(w, $0.n) > -0.35 }) ?? true { P.against = 0 }
        let sp = len(P.velocity), setsOff = P.drive.wants != nil && P.against < 0.15, m1 = P.fig.scan?.motion
        P.fig.phase += dt * Pose.cadence(sp)
        var pose = sp < 0.4 && !setsOff ? Pose.idle(time) : Pose.move(P.fig.phase, Pose.runs(sp), Pose.amp(sp))
        if !P.onGround {
            pose = .move(1.2, 0.8)
            pose.aL.z = 0.7
            pose.aR.z = -0.7
        }
        m1?.shop = shop
        m1?.told = P.drive
        m1?.fly = P.onGround ? nil : (P.vy, P.y - ground)
        // attack
        let trigger = input.mouseL || hits.contains("attack")
        if trigger && P.cool <= 0 { if P.weapon == .pistol { shoot() } else { melee() } }
        if P.weapon == .pistol && (P.aiming || P.attackT < 1.6) {
            pose = .sight(pose, -pitch * 0.8 + 0.05)
        } else if P.attackT < (sp < 1 ? 2.2 : 1.1) {
            pose = .blow(pose, P.attackT, left: P.blows % 2 == 0)
        }
        placePlayer()
        P.fig.scan?.press(wall.flatMap { P.leant > 0 && !P.fig.scan!.busy(pose) ? $0 : nil }, P.pos, P.y)
        P.fig.speed = sp
        P.fig.gaze = P.aiming ? nil : (P.drive.wants.map { v3(P.pos + $0 * 9, P.y + 1.5) } ?? lookAt)
        P.fig.apply(pose, dt, rate: P.attackT < 1 ? 45 : 15)
        pickup(dt)
    }
    /// who pushes at a slant against a wall, a car or a table turns along it, or the feet would have to go sideways. A touch of the way still points at it, so that it stays felt; nearly straight at it nobody turns. `n`: which way it faces
    static func past(_ d: V2, _ push: Float, _ n: V2, _ along: Bool) -> (V2, Float, Bool) {
        let into = simd_dot(d, n), t = d - n * into, c = len(t)
        if into > -0.05 || c < (along ? 0.2 : 0.3) { return (d, push, false) }
        return (norm(t / c - n * 0.12), push * (0.45 + 0.55 * c), true)
    }
    /// a wall ahead: nobody runs into it blindly. The last step gets shorter, both hands come up, and a little speed is left for the hands and the chest to take. Gives which way the wall faces and how far the body is from it
    func feel(_ dt: Float) -> (n: V2, room: Float)? {
        let P = player, sp = len(P.drive.v)
        P.leant = max(0, P.leant - dt)
        if P.drive.wants == nil { P.held = false }
        if !P.onGround || P.aiming {
            P.leant = 0
            P.held = false
            return nil
        }
        let way = sp > 0.4 ? P.drive.v / sp : (P.drive.wants ?? headingVec(P.heading)), far = min(1.4, sp * sp / 44 + 0.25)
        for q in 1...3 {
            let d = far * Float(q) / 3, a = P.pos + way * d
            guard let r = city.resolve(a, 0.34, y: P.y) else { continue }
            let into = -simd_dot(way, r.1)
            if into < 0.5 {
                P.held = false
                return nil
            }
            let room = max(0, d * into - simd_dot(r.0 - a, r.1)), v = sp * into,
                most = P.held ? (44 * max(0, room - 0.17)).squareRoot() : (44 * room + 0.8).squareRoot()
            if P.rush < v { P.rush = v }
            if v > most {
                P.drive.v += r.1 * (v - most)
                P.drive.goal = min(P.drive.goal, len(P.drive.v))
            }
            if v > 1.6, into > 0.75, room < 0.10 + v * 0.13 {
                let h = P.y + 1.35, o = P.pos + r.1 * 0.1
                if city.raycast(o, P.pos - r.1 * (room + 0.55), y0: h, y1: h) < 1 {
                    P.leant = 0.75
                    P.held = true
                }
            }
            // stopped by the hands, an arm's length away
            if P.held && room < 0.20 {
                P.against = max(P.against, 0.35)
                if P.rush > 1.8 {
                    P.fig.scan?.motion?.shove(-r.1 * clampf(P.rush / 8, 0.25, 0.8))
                    P.rush = 0
                }
            }
            return (r.1, room)
        }
        P.rush = 0
        P.held = false
        if P.leant < 0.5 { P.leant = 0 }
        return nil
    }
    func placePlayer() {
        player.fig.node.simdPosition = v3(player.pos, player.y)
        player.fig.node.simdOrientation = simd_quatf(angle: player.heading, axis: V3(0, 1, 0))
    }
    func setWeapon(_ w: Weapon) {
        player.weapon = w
        audio.oneShot(.tick)
        player.fig.hold(w == .fists ? nil : gunNode())
    }

    // MARK: vehicles in and out
    func enterCar() {
        let P = player
        if P.downT > 0 { return }
        guard
            let v = vehicles.filter({
                !$0.dead && !$0.locked && (City.town == nil || abs($0.y - P.y) < 1.6) && dist($0.pos, P.pos) < $0.hl + 2.4
                    && $0.contains(P.pos, 2.1) && len($0.vel) < 9
            }).min(by: { dist($0.pos, P.pos) < dist($1.pos, P.pos) })
        else { return }
        // a few steps to the door first; whoever presses again walks faster
        let side: Float = v.kind == .scooter ? 0 : free(v)
        if v.kind != .scooter, side == 0, !v.mission, CarDoor.of(v.kind, models) != nil {
            hud.toast(L("Pas de place pour ouvrir la portière.", "No room to open the door."))
            return
        }
        if v.kind != .scooter && (side != 0 || CarDoor.of(v.kind, models) == nil)
            || v.kind == .scooter && doorstep(v, side).map({ dist($0, P.pos) > 0.55 }) == true
        {
            let f = headingVec(yaw)
            P.going = Approach(
                v: v,
                dir: norm(
                    f * ((input.fwd ? 1 : 0) - (input.back ? 1 : 0) + input.ly) + perp(f)
                        * ((input.right ? 1 : 0) - (input.left ? 1 : 0) + input.lx) + V2(1e-6, 0)), side: side)
            return
        }
        if City.town != nil && v.kind == .scooter && doorstep(v, side) == nil { return }
        board(v, side)
    }
    /// into the vehicle: over the sill on this side, or on to the saddle. From the other side across to the wheel
    func board(_ v: Vehicle, _ from: Float? = nil) {
        let P = player, side = from ?? (v.kind == .scooter ? 0 : free(v)), r = perp(v.fwd)
        letGo()
        if let t = City.town, (abs(v.y - P.y) > 1.6 || t.ray(P.pos, v.pos, P.y + 0.5, v.y + 0.5) < 1) { return }
        v.wake()
        audio.oneShot(.door)
        let shut = !doors.contains { $0.v === v }
        if v.kind != .scooter && side != 0 {
            openDoor(v, side < 0 ? 0.95 : 0.80, side)
            if let d = doors.first(where: { $0.v === v && $0.cut.side == side }), let b = P.fig.scan, let p = Perch.of(v.kind) {
                P.mount = Change(
                    from: b.shot.into(v.shell.place), t: shut ? -0.16 : 0, dur: side < 0 ? 1.55 : 0.95, leg: side < 0 ? 0 : 1, duck: 0.95,
                    side: side, slide: side < 0 ? -2 * p.hip.x : 0, sill: d.cut.sill, lid: Change.lid(v.kind),
                    crown: b.stand?.out.crown ?? [])
            }
        }
        let there = v.driver != nil && !v.away, sat = there && side != 0 ? riders.driver(v)?.shot : nil, seated = riders.empty(v),
            own = seated.map(number)
        // its driver is out on the pavement, so nobody is pulled out of the seat
        if v.driver != nil && v.away {
            v.away = false
            crime(9, v.pos)
            stats.stolen += 1
        } else if let d = v.driver {
            let who = v.rider?.look ?? own.first ?? nil
            if let r = v.rider { life.riders.release(r) }
            let out = spawnPed(
                v.kind == .police ? .cop : .civ,
                v.pos + r * (side < 0 ? v.hw + 0.7 : -v.hw - 0.7) - v.fwd * (v.kind == .bus ? -BusCar.driver.z : (side < 0 ? 1.4 : 0)),
                v.heading, who: v.kind == .police ? nil : who)
            if let t = City.town {
                out.pos = wayOut(v, out.pos) ?? P.pos
                out.y = t.stand(out.pos, v.y)
            }
            out.knock(r * (side < 0 ? 3 : -3), 1.5, 5)
            out.hp = max(out.hp, 40)
            if let s = sat, let b = out.fig.scan, let cut = doors.first(where: { $0.v === v })?.cut {
                let m = v.shell.place
                b.turnTo = Change(
                    from: s, dur: side < 0 ? 0.58 : 0.34, leg: side < 0 ? 1 : 0, duck: 0.85, out: true, side: side,
                    slide: side < 0 ? -2 * (Perch.of(v.kind)?.hip.x ?? 0) : 0, axis: v3(-r, 0), sill: m.columns.3.y + cut.sill,
                    lid: Change.lid(v.kind, m), crown: b.stand?.out.crown ?? [])
            }
            _ = d
            crime(v.kind == .police ? 30 : 9, v.pos)
            stats.stolen += 1
            v.vel *= 0.2
            if out.role == .civ { audio.scene?.cry(out) }
        }
        // whoever sat beside gets out too
        if seated.count > (there ? 1 : 0) {
            let q = spawnPed(
                v.kind == .police ? .cop : .civ, v.pos + r * (v.hw + 0.7) - v.fwd * (side < 0 ? 2.2 : 0), v.heading, who: own.last ?? nil)
            if let t = City.town {
                q.pos = wayOut(v, q.pos) ?? P.pos
                q.y = t.stand(q.pos, v.y)
            }
            if q.role == .civ {
                q.state = .flee
                q.threat = P.pos
            } else if v.driver == nil {
                crime(30, v.pos)
            }
        }
        if v.driver == nil, v.slot != nil && v.kind != .scooter && !v.mission && rng.chance(0.3) { crime(5, v.pos) }
        if let s = v.slot {
            taken.insert(s)
            v.slot = nil
        }
        v.driver = nil
        v.siren = false
        P.vehicle = v
        lastDriven = v
        P.aiming = false
        if v.kind == .scooter && v.fallen { v.pickUp() }
        v.fallen = false
        if v.kind == .scooter {
            P.fig.hold(nil)
            if let b = P.fig.scan {
                let side = simd_dot(P.pos - v.pos, perp(v.fwd)), s = b.shot.into(v.shell.place)
                P.mount = Change(from: s, dur: 0.70 + clampf(abs(side) - 0.8, 0, 1) * 0.25, leg: side < 0 ? 1 : 0)
            }
            v.shell.addChildNode(P.fig.node)
            P.fig.node.simdPosition = V3(0, 0.10, -0.33)
            P.fig.node.simdOrientation = simd_quatf(angle: 0, axis: V3(0, 1, 0))
            astride = nil
            P.fig.apply(.ride, 1, rate: 60)
        } else {
            P.fig.node.isHidden = true
        }
        hud.vehicle(v.spec.name)
        cam = Chase(yaw: yaw, pitch: pitch, dist: camDist, fov: fov, y: v.y)
        sinceMouse = 9
        if !radioFound {
            radioFound = true
            audio.tune(1)
            hud.toast(Audio.names[1] + "  ·  R")
        }
    }
    func exitCar(force: Bool = false) {
        guard let v = player.vehicle else { return }
        if len(v.vel) > 9 && !force {
            leaving = 0
            hud.toast(L("Trop vite pour descendre !", "Too fast to get out!"))
            return
        }
        // out on the driver's side, or across and out on the other. No room on either: a word about it, and whoever insists squeezes out
        // first it is braked, see control: from a car that rolls on she would come out behind the door. Where it cannot be held still, slow is good enough after a while
        let car = v.kind != .scooter && !force, now = time
        if car && len(v.vel) > (leaving > 0 && now > leaving - 4 ? DoorSwing.slow : 0.8) {
            if leaving == 0 { leaving = now + 7 }
            return
        }
        var side: Float = car ? free(v) : 1
        let cut = car ? CarDoor.of(v.kind, models, side == 0 ? 1 : side) : nil
        if car && (cut == nil || doors.contains { $0.v === v && $0.cut.side != side && side != 0 }) {
            if leaving == 0 { leaving = now + 7 }
            return
        }
        leaving = 0
        if car && side == 0 && now - squeezed > 4 {
            squeezed = now
            hud.toast(L("Portière bloquée. Réessayez pour vous faufiler.", "Door blocked. Try again to squeeze out."))
            return
        }
        let r = perp(v.fwd)
        var q = v.pos - r * (v.hw + 0.75)
        if car, side != 0, let d = doorstep(v, side) {
            q = d - r * (side * 0.06)
        } else if city.insideBuilding(q) || city.resolve(q, 0.3, y: v.y) != nil {
            q = v.pos + r * (v.hw + 0.75)
        }
        // forced out with no way free: at the car, never at an unchecked place beyond a wall
        if let t = City.town {
            if let p = wayOut(v, q) {
                if dist(p, q) > 0.5 { side = 0 }
                q = p
            } else if !force {
                hud.toast(L("Pas de place pour descendre", "No room to get out"))
                return
            } else {
                q = v.pos
                if t.file.wholeSixth && t.tread(q, v.y) == nil {
                    let dry = good?.0 ?? walkSpot(q)
                    q = t.tread(dry, v.y) == nil ? t.start : dry
                }
                side = 0
            }
        }
        if let z = city.resolve(q, 0.34, y: v.y), City.town == nil || dist(z.0, q) < 0.5 {
            // A last push at a basin corner must not undo the dry landing chosen above.
            if let t = City.town, t.file.wholeSixth {
                if t.canExit(v, at: z.0) { q = z.0 }
            } else {
                q = z.0
            }
        }
        let sat = v.kind == .scooter ? player.fig.scan?.shot : (force || side == 0 ? nil : riders.driver(v)?.shot),
            left = simd_dot(q - v.pos, r) < 0
        player.vehicle = nil
        player.mount = nil
        astride = nil
        v.throttle = 0
        v.turn = 0
        v.hand = false
        player.pos = q
        player.y = City.town?.stand(q, v.y) ?? City.ground(q) + curbHeight(q)
        player.velocity = .zero
        player.heading = v.heading
        player.fig.node.removeFromParentNode()
        scene.rootNode.addChildNode(player.fig.node)
        player.fig.node.isHidden = false
        player.fig.pose = Pose()
        placePlayer()
        player.drive.place(player.heading)
        player.fig.scan?.settle()
        if let s = sat {
            player.fig.scan?.stand?.idle(1.6)
            player.fig.scan?.turnTo = Change(
                from: s, dur: force ? 0.3 : (v.kind == .scooter ? 0.65 : (side < 0 ? 1.45 : 0.95)),
                leg: force ? nil : (v.kind == .scooter ? (left ? 1 : 0) : (side < 0 ? 1 : 0)), duck: v.kind == .scooter ? 0 : 0.85,
                out: true, side: v.kind == .scooter ? 0 : side, slide: side < 0 ? -2 * (Perch.of(v.kind)?.hip.x ?? 0) : 0, axis: v3(-r, 0),
                sill: v.shell.place.columns.3.y + (cut?.sill ?? 0), lid: v.kind == .scooter ? nil : Change.lid(v.kind, v.shell.place),
                crown: player.fig.scan?.stand?.out.crown ?? [])
        }
        errands?.carry()
        if car && side != 0 { openDoor(v, side < 0 ? 1.0 : 0.95, side, late: side < 0 ? 0.40 : 0) }
        audio.oneShot(.door)
        setWeapon(player.weapon)
    }

    // MARK: fighting
    func melee() {
        let P = player
        P.cool = 0.38
        P.attackT = 0
        P.blows += 1
        audio.oneShot(.whoosh, vol: 0.6)
        let f = headingVec(P.heading), reach: Float = 1.6
        var hit = false
        for p in peds where !p.out && p.state != .down {
            let d = p.pos - P.pos
            if len(d) < reach && simd_dot(norm(d), f) > 0.35 {
                hit = true
                let dmg: Float = 20
                if p.hp - dmg <= 0 || rng.chance(0.22) {
                    p.knock(f * 4.5, 2.4, dmg)
                } else {
                    p.hp -= dmg
                    p.pos += f * 0.35
                    p.fig.scan?.motion?.shove(f * 1.8)
                }
                strike(p, melee: true)
                break
            }
        }
        if !hit && bins.kick(P.pos, P.y, f) { return }
        if !hit {
            for v in vehicles where v.contains(P.pos + f * 1.2, 0.2) {
                hit = true
                v.health -= 3
                fx(.spark, v3(P.pos + f * 1.1, P.y + 1))
                break
            }
        }
        if hit {
            audio.oneShot(.punch)
            audio.scene?.fightT = audio.scene!.t
            shake = max(shake, 0.12)
        }
    }
    func strike(_ p: Ped, melee: Bool) {
        p.fig.scan?.face?.hit()
        if p.role == .civ && !p.out {
            p.state = p.state == .air ? .air : .flee
            p.threat = player.pos
            p.timer = 0
            if rng.chance(0.5) { audio.scene?.cry(p) }
        }
        if p.hp <= 0 && !p.mission {
            stats.kills += 1
            if City.town == nil && rng.chance(0.6) { addPickup(1, p.pos + V2(0.6, 0.3), from: p.y, id: 5 + rng.i(30)) }
        }
        if p.role == .cop {
            crime(p.hp <= 0 ? 26 : 14, p.pos)
            if p.hp <= 0 && p.armed { addPickup(0, p.pos, from: p.y, id: 12) }
        } else if p.role == .civ {
            crime(p.hp <= 0 ? 13 : 5, p.pos)
        } else if p.role == .goon && p.hp <= 0 {
            addPickup(0, p.pos, from: p.y, id: 14)
        }
        panic(p.pos, 14)
    }
    func panic(_ at: V2, _ r: Float) {
        if life.on {
            life.alarm(at, r)
            return
        }
        for p in peds where p.role == .civ && (p.state == .walk || p.state == .stand) && dist(p.pos, at) < r {
            p.state = p.lookId % 9 == 0 || indoors(p.spot) ? .hands : .flee
            p.threat = at
            p.timer = p.state == .hands ? 5 : 0
        }
    }
    func shoot() {
        let P = player
        if P.ammo <= 0 {
            audio.scene?.empty()
            P.cool = 0.3
            return
        }
        P.ammo -= 1
        P.cool = 0.26
        P.attackT = 0
        audio.oneShot(.shot, vol: 0.8)
        shake = max(shake, 0.18)
        pitch -= 0.012
        let o = camPos, dir = simd_normalize(lookAt - camPos)
        var best: Float = 90, target: Ped? = nil, car: Vehicle? = nil
        let end = o + dir * 90, tw = city.raycast(V2(o.x, o.z), V2(end.x, end.z), y0: o.y, y1: end.y) * 90
        best = min(best, tw)
        if dir.y < -0.001 { best = min(best, (o.y - (City.town?.stand(P.pos, P.y) ?? City.ground(P.pos))) / -dir.y) }
        for p in peds where !p.out {  // capsule test
            let c = v3(p.pos, p.y + 0.95), t = simd_dot(c - o, dir)
            if t < 1.5 || t > best { continue }
            let q = o + dir * t, dh = len(V2(q.x - c.x, q.z - c.z))
            if dh < 0.42 && abs(q.y - c.y) < 0.98 {
                best = t
                target = p
            }
        }
        for v in vehicles where v !== P.vehicle {
            let t = simd_dot(v3(v.pos, v.y + 0.7) - o, dir)
            if t < 1 || t > best + 2 { continue }
            for k in stride(from: max(0.5, t - v.hl), through: min(best, t + v.hl), by: 0.3) {
                let q = o + dir * k
                if v.contains(V2(q.x, q.z)) && q.y < v.y + v.spec.H && q.y > v.y {
                    best = k
                    car = v
                    target = nil
                    break
                }
            }
        }
        let hit = o + dir * best, from = v3(P.pos, P.y + 1.42) + v3(headingVec(yaw) * 0.6 + perp(headingVec(yaw)) * 0.18, 0)
        tracer(from, hit)
        fx(.muzzle, from)
        if let p = target {
            p.hp -= hit.y > p.y + 1.45 ? 110 : 42
            let f = V2(dir.x, dir.z)
            if p.hp <= 0 {
                p.knock(f * 3, 1.6, 0)
            } else if p.role == .civ {
                p.knock(f * 2, 1, 0)
            } else {
                p.pos += f * 0.2
                p.cool += 0.35
            }
            strike(p, melee: false)
            fx(.dust, hit)
        } else if let v = car {
            v.health -= 9
            v.wake()
            fx(.spark, hit)
            // above the belt line there is mostly glass
            audio.scene?.bullet(hit.y > v.y + v.spec.H * 0.62 && rng.chance(0.7) ? 1 : 2, at: V2(hit.x, hit.z))
            if v.driver?.mode == .cruise { v.driver!.mode = .flee }
        } else {
            fx(.spark, hit)
            if best < 89, let s = audio.scene {
                // a wall is stone, the ground what one walks on
                let p = V2(hit.x, hit.z), soft = best < tw && [4, 5, 6].contains(s.tread(p, hit.y))
                s.bullet(soft ? 3 : 0, at: p)
            }
        }
        crime(3, P.pos)
        panic(P.pos, 38)
    }
    func enemyShot(_ p: Ped, hit: Bool, dmg: Float) {
        let a = v3(p.pos + headingVec(p.heading) * 0.6, p.y + 1.42)
        var b = v3(player.pos, player.y + 1.1)
        if !hit { b += V3(rng.r(-1.2, 1.2), rng.r(-0.3, 1), rng.r(-1.2, 1.2)) }
        tracer(a, b)
        fx(.muzzle, a)
        audio.oneShot(.shot, at: p.pos, vol: 0.75)
        panic(p.pos, 26)
        if hit {
            if let v = player.vehicle {
                v.health -= dmg * 0.55
                if v.kind == .scooter || rng.chance(0.35) { hurt(dmg * 0.6) }
                fx(.spark, b)
            } else {
                hurt(dmg)
            }
        } else {
            audio.scene?.play(.flyby, 0, V2(b.x, b.z), 78, echo: 0.2)
        }
    }
    var radioFound = false, lastHurt = "", autopilot: Driver? = nil
    func hurt(_ d: Float, _ f: String = #function, _ l: Int = #line) {
        if testing && d > 20 { lastHurt = "\(Int(d)) from \(f):\(l) at \(Int(time))" }
        if player.gone || testing && d < 0 { return }
        player.hp -= d
        player.sinceHurt = 0
        hud.flash()
        shake = max(shake, 0.2)
        if player.hp <= 0 {
            player.hp = 0
            over(1)
        }
    }
    func busted() {
        if player.gone || player.vehicle != nil && len(player.velocity) > 3 { return }
        over(0)
    }
    func over(_ k: Int) {
        if player.gone { return }
        if player.vehicle != nil { exitCar(force: true) }
        letGo()
        errands?.cancel()
        errands?.repair = nil
        player.gone = true
        mode = .over
        overT = 0
        overKind = k
        slow = 0.35
        missions.fail("")
        hud.banner(
            k == 0 ? L("ARRÊTÉE !", "ARRESTED!") : L("À L’HÔPITAL", "HOSPITAL"),
            k == 0
                ? L("Une nuit au dépôt, sans croissant", "A night in the cells, no croissant")
                : L("Direction l’Hôtel-Dieu, toutes sirènes dehors", "Off to the Hôtel-Dieu, sirens blaring"), 4.2, style: .over)
        if !audio.music.sting("failed") { audio.oneShot(.fail) }
    }
    func respawn() {
        slow = 1
        mode = .play
        player.gone = false
        heat = 0
        unseen = 0
        scene.cut = true
        for p in peds where p.role == .cop { removePed(p) }
        peds.removeAll { $0.removed }
        vehicles.removeAll { v in
            if v.kind == .police && !v.mission {
                v.node.removeFromParentNode()
                return true
            }
            return false
        }
        let cost = overKind == 0 ? max(50, player.money / 8) : 100
        let pay = min(cost, player.money)
        player.money -= pay
        if overKind == 0 { player.ammo = 0 }
        player.hp = 100
        player.pos = City.town != nil ? wakeSpot() : overKind == 0 ? respawnPolice : respawnHospital
        City.town?.arrive(player.pos)
        rest()
        popT = 0
        sky.hour = (sky.hour + 3).truncatingRemainder(dividingBy: 24)
        setWeapon(.fists)
        hud.toast(overKind == 0 ? L("Amende · \(pay) €", "Fine: €\(pay)") : L("Frais médicaux · \(pay) €", "Medical bill: €\(pay)"))
        save()
    }

    /// set down somewhere else: whatever the body was in the middle of is over
    func rest() {
        let P = player
        letGo()
        P.mount = nil
        leaving = 0
        squeezed = -99
        P.velocity = .zero
        P.vy = 0
        P.onGround = true
        P.downT = 0
        P.fell = 0
        P.tumble = nil
        P.y = City.ground(P.pos) + curbHeight(P.pos)
        P.fig.scan?.settle()
        placePlayer()
        P.fig.gaze = nil
        P.fig.speed = 0
        P.fig.apply(.idle(time), 1 / 60, rate: 60)
        focused = nil
        driftT = 1
        camDist = min(camDist, 6)
    }

    // MARK: simulation
    private func impact() {
        let P = player
        for i in nearby(P.pos, 0.5) {
            let v = around[i]
            if dist(v.pos, P.pos) < v.hl + 1 && P.y < v.top - 0.25 && (City.town == nil || P.y > v.y - 2) && len(v.vel) > 5,
                let s = v.out(P.pos, 0.34)
            {
                let sp = simd_dot(v.vel, norm(s))
                if sp > 5 {
                    hurt(
                        sp * 2.1,
                        testing
                            ? "\(v.spec.name) mission \(v.mission) driver \(v.driver.map { "\($0.mode)" } ?? "none") speed \(len(v.vel)) throttle \(v.throttle)"
                            : "")
                    letGo()
                    P.downT = 1.5
                    P.velocity = v.vel * 0.8
                    audio.scene?.body(at: P.pos, sp)
                    return
                }
            }
        }
    }
    func world(_ dt: Float) {
        flock.update(self, dt)
        for v in vehicles {
            v.wasHit -= dt
            if !v.awake { continue }
            if v.dead {
                v.throttle = 0
                v.hand = true
            } else if let d = v.driver {
                if d.mode == .chase { d.goal = player.pos + player.velocity * 0.35 }
                timed("drive-\(d.mode)-\(d.path.count)") { clocked(2) { d.drive(v, self, dt) } }
            } else if v !== player.vehicle {
                v.throttle = 0
                v.turn = 0
                v.hand = true
            }
        }
        traffic(dt, mirrors: false)
        if player.vehicle == nil && !player.gone && player.downT <= 0 { impact() }
        for v in vehicles where v.awake {
            let far = dist(v.pos, player.pos) > 90
            if v.skid > 0.4 && !far && rng.chance(0.5 * smooth(8, 14, len(v.vel))) {
                fx(
                    .tyre,
                    v3(v.pos + v.fwd * v.c.of.wheels.last!.y + perp(v.fwd) * v.c.of.wheels[0].x * (rng.chance(0.5) ? -1 : 1), v.y + 0.1))
            }
            if v.health < 32 && !v.dead && rng.chance(0.25) {
                fx(v.health < 10 ? .fire : .smoke, v3(v.pos + v.fwd * v.hl * 0.6, v.y + 0.85))
            }
            if v.health <= 0 && !v.dead {
                v.burning += dt * (v === player.vehicle ? 0 : 1)
                if v === player.vehicle && v.burning == 0 { hud.toast(L("Ça brûle ! Sortez !", "It's on fire! Get out!")) }
                if v.burning > 3.2 { explode(v) }
            } else if v.dead && v.burning < 14 {
                v.burning += dt
                if rng.chance(0.4) { fx(v.burning < 9 ? .fire : .smoke, v3(v.pos + V2(rng.r(-1, 1), rng.r(-1, 1)), v.y + 0.8)) }
            }
        }
        // cars against people and things
        // slower ones push, see Crowding
        for v in vehicles where v.awake {
            let s = len(v.vel)
            if s <= 3.8 { continue }
            let r = Chassis.Outline.reach(v.c) + 0.28
            for p in peds
            where !p.out && !p.removed && simd_distance_squared(p.pos, v.pos) < r * r && p.y < v.y + 1.6
                && (City.town == nil || p.y > v.y - 2) && p.mind?.car !== v && v.out(p.pos, 0.28) != nil
            {
                if p.state != .air {
                    let dir = norm(v.vel)
                    if timeTownLife { knocked(p, v) }
                    p.knock(dir * min(s * 0.85, 17) + perp(dir) * rng.r(-2, 2), min(2.2 + s * 0.17, 6.5), s * 4.2)
                    audio.scene?.body(at: p.pos, s)
                    v.vel *= 0.94
                    if City.town != nil, let d = v.driver, d.mode == .cruise { d.shock = 6 }
                    if v === player.vehicle {
                        strike(p, melee: false)
                        shake = max(shake, 0.25)
                        if p.role == .civ { crime(6, p.pos) }
                    } else {
                        panic(p.pos, 10)
                    }
                }
            }
        }
        // what has just driven must not stand in the player
        if player.vehicle == nil && player.tumble == nil && !player.gone && shop?.takesStep(player.pos) != true
            && vehicles.contains(where: { $0.awake && dist($0.pos, player.pos) < $0.hl + 1.5 && len($0.vel) > 0.01 })
        {
            let P = player, lies = P.downT > 0
            P.pos =
                room(P.pos, was: P.pos, P.y, lies ? 0.24 : 0.30, wall: lies ? 0.28 : 0.34, body: lies ? Game.lying(P.heading) : [V2(0, 0)])
                .0
            placePlayer()
        }
        // furniture is in the way; whoever is squeezed between it and a house, or runs, knocks it over
        if player.vehicle == nil && player.tumble == nil && !player.gone && insideShop == nil {
            for o in props.values where !o.loose && dist(o.p, player.pos) < 0.62 {
                let q = o.p + norm(player.pos - o.p) * 0.62
                if len(player.velocity) > 5 || city.tight(q, 0.34, y: player.y) > 0.03
                    || beside(q, player.y, 0.30).contains(where: { $0.out(q, 0.30) != nil })
                {
                    o.node.unpark()
                    o.loose = true
                    broken.insert(o.prop.id)
                    o.v = player.velocity * 0.8 - norm(player.pos - o.p) * 0.8
                    o.vy = 2
                    o.w = V3(rng.r(-5, 5), 2, rng.r(-5, 5))
                    audio.scene?.knock(o.prop.kind, at: o.p, 3)
                } else {
                    player.pos = q
                }
            }
        }
        // whoever was sent away a moment ago has given the body to somebody else
        tickNo &+= 1
        clocked(0) {
            life.sort()
            if life.on || !city.interiors.isEmpty { clocked(4) { life.doors.step(dt) } }
            if life.district { life.streets.step(dt) }
            if life.on {
                clocked(5) { life.cafes.step(dt) }
                clocked(6) { life.errands.step(dt) }
                clocked(7) {
                    life.riders.step(dt)
                    life.shopping(dt)
                }
            }
            if peds.contains(where: { $0.removed }) { peds.removeAll { $0.removed } }
            for p in peds where !p.removed {
                let inside = indoors(p.spot), t = (life.on || life.district) && !inside ? life.due(p, dt) : dt
                if t > 0 {
                    timed(testing ? "ped-\(p.role)-\(p.state)" : "") {
                        if inside {
                            tend(p, dt)
                        } else {
                            p.update(self, t)
                            if life.on { life.shine(p) }
                        }
                    }
                }
            }
        }
        clocked(1) {
            timed("bodies") {
                unstep()
                life.flush()
            }
        }
        if player.gone {
            player.fig.scan?.face?.cue = overKind == 1 ? .pain : .afraid
            player.fig.apply(overKind == 1 ? .down : .hands, dt, rate: 8)
            player.y = City.town?.stand(player.pos, player.y) ?? City.ground(player.pos) + curbHeight(player.pos)
            placePlayer()
        }
        for (k, n) in signalNodes {
            let s = city.signals[k], st = lightState(s.node, s.edge)
            let d = headingVec(s.h)
            n.tint = [V3(0.06, 1, 0.34), V3(1, 0.40, 0.02), V3(1, 0.012, 0.010)][st]
            n.simdPosition = v3(s.p + d * sigOut, (s.y ?? City.ground(s.p)) + [2.45, 2.75, 3.05][st])
            n.simdOrientation = simd_quatf(angle: s.h, axis: V3(0, 1, 0))
            if let q = n.children.first {
                q.tint = n.tint
                q.simdPosition = V3(0, [-0.985, -1.19, -1.395][st], -0.086)
            }
        }
        for (k, n) in walkNodes {
            let w = city.walks[k], go = green(w.node, w.edge)
            n.geometry = walkGeo[go ? 1 : 0]
            n.tint = go ? V3(0.06, 1, 0.34) : V3(1, 0.012, 0.010)
            n.simdPosition = w.p + V3(0, go ? 2.12 : 2.36, 0)
            n.simdOrientation = simd_quatf(angle: w.h, axis: V3(0, 1, 0))
        }
        for (n, s) in city.spinners { n.simdEulerAngles.z += s * dt }
        city.beacon?.isHidden = sin(time * 2.4) < 0.2
        for i in pickups.indices {
            pickups[i].life -= dt
            pickups[i].node.simdEulerAngles.y += dt * 2.2
            pickups[i].node.simdPosition.y = pickups[i].y + 0.75 + sin(time * 2.5 + Float(i)) * 0.1
        }
        pickups.removeAll {
            if $0.life < 0 {
                $0.node.removeFromParentNode()
                return true
            }
            return false
        }
        for i in flashes.indices { flashes[i].t += dt }
        flashes.removeAll { $0.t > $0.life }
        stepParticles(dt)
        fragments.step(self, dt)
        weather(dt)
        if let v = player.vehicle, !v.dead {
            for g in garages
            where dist(g, v.pos) < 6 && len(v.vel) < 6 && (heat > 0 || v.health < 95) && player.money >= 150 && !player.gone
                && v.kind != .police
            {
                player.money -= 150
                heat = 0
                v.health = 100
                v.fitDamage(nil)
                v.burning = 0
                hud.toast(L("Véhicule repeint et réparé  ·  −150 €", "Resprayed and repaired  ·  −€150"))
                audio.oneShot(.cash)
                if v.kind != .taxi && v.kind != .bus { v.respray(&rng) }
            }
        }
    }
    /// The same for riders.
    private func felled(_ v: Vehicle, _ h: Float, _ o: Vehicle?) {
        func tell(_ x: Vehicle) -> String {
            let u = before[x.id] ?? .zero
            return String(format: "%.1f m/s ahead %.1f aside", simd_dot(u, x.fwd), simd_dot(u, perp(x.fwd)))
                + " (\(x.driver.map { "\($0.mode), saw \($0.why)\($0.busy ? " in the junction" : "")" } ?? "nobody drives"))"
        }
        var s = String(format: "accident: rider %d at (%.1f, %.1f), blow %.1f, ", v.id, v.pos.x, v.pos.y, h) + tell(v)
        if let o {
            let q = o.pos - v.pos
            s +=
                " against \(o.kind) \(o.id) " + tell(o)
                + String(
                    format: ", it is %.1f ahead %.1f aside, turned %.2f", simd_dot(q, v.fwd), simd_dot(q, perp(v.fwd)),
                    simd_dot(o.fwd, v.fwd))
        } else {
            s += " against " + (City.town?.walls(v.pos, 1.4) ?? "a wall")
        }
        if let d = v.driver {
            func dots(_ l: [V2]) -> String { l.map { String(format: "%.1f,%.1f", $0.x, $0.y) }.joined(separator: " ") }
            s +=
                "; came " + dots(d.gone.suffix(5).map(\.p)) + " goes " + dots(d.path.prefix(6).map(\.p))
                + String(format: ", heading (%.2f, %.2f), shift %.2f", v.fwd.x, v.fwd.y, v.rider?.shift ?? 0)
        }
        SelfTest.log(s)
    }
    /// For the test of the streets: who ran into whom, and what each was doing.
    private func knocked(_ p: Ped, _ v: Vehicle) {
        let q = p.pos - v.pos, m = p.mind, l = m?.link
        let doing = m.map { "\($0.mode) then \($0.then)\($0.across ? ", crossing" : "")\($0.alarmed ? ", alarmed" : "")" } ?? "nobody"
        let r = (m?.friend ?? p).mind?.town
        let edge =
            r.map {
                "edge kind \($0.edge.kind) \($0.admitted ? "admitted" : "not admitted") after \($0.queued) s, light \($0.edge.node < 0 ? "none" : "red for \(townRed($0.edge.node, $0.edge.edge)) s")"
            } ?? ""
        let light = l.map { $0.lit ? "lights \(walkState($0.node, $0.edge))" : "no lights" } ?? "no crossing"
        SelfTest.log(
            "accident: \(v.kind)\(v.bike >= 0 ? " bicycle" : "") \(v.id) \(v.driver.map { "\($0.mode)" } ?? "no driver") "
                + String(
                    format: "%.1f m/s hits ped %d %.1f m/s, %.1f ahead %.1f aside, at (%.1f, %.1f): ", len(v.vel), p.serial, p.speed,
                    simd_dot(q, v.fwd), simd_dot(q, perp(v.fwd)), p.pos.x, p.pos.y)
                + "\(p.state) \(doing), \(light) \(edge), on \(City.town?.what(p.pos).map { "\($0)" } ?? "nothing"), saw \(v.driver?.why ?? "") \(v.driver?.busy == true ? "in the junction" : "")"
        )
    }
    func crash(_ v: Vehicle, _ h: Float, _ o: Vehicle?) {
        let mine = v === player.vehicle
        if mine && h > 4 { errands?.bump() }
        if h > 5.5 && v.rider != nil {
            if timeTownLife { felled(v, h, o) }
            let met = o.map { norm(v.pos - $0.pos) } ?? v.c.out
            life.riders.fall(v, v.vel - met * (h * v.given(o)), out: met)
            if v.bike >= 0 { return }
        }
        v.health -= max(0, h - 4) * (mine ? 0.85 : (o === player.vehicle && o != nil ? 2.6 : 0.8)) * (v.mission ? (mine ? 0.55 : 0.8) : 1)
        if h > 4 && dist(v.pos, player.pos) < 70 {
            if o == nil || v.id < o!.id {
                let q = v.c.near.blow
                audio.scene?.crash(at: q?.world ?? v.pos + v.fwd * v.hl * 0.6, h, wall: o == nil)
                // Keep the old particle count, culling and random draws.
                let first = scene.parts.count
                fx(.spark, v3(v.pos + v.fwd * v.hl, v.y + 0.6))
                if let q, first < scene.parts.count {
                    let p = v3(q.world, v.y + v.models.clearances[v.kind]!.height)
                    for i in first..<scene.parts.count { scene.parts[i].p = p }
                    flashes[flashes.count - 1].0 = p
                }
            }
        }
        if mine {
            shake = max(shake, clampf(h / 26, 0, 0.7))
            if h > 15 && v.kind != .scooter { hurt(min(42, (h - 15) * 0.8)) }
            // on two wheels: from 27 km/h head-on over the handlebars, with the speed of the scooter and a little more, and the scooter lies down; more slowly it dives, bucks and may tip over
            if v.kind == .scooter && !player.gone {
                let met = o.map { norm(v.pos - $0.pos) } ?? v.c.out, out = len(met) > 0.5 ? met : V2(0, 0) - v.fwd
                v.c.out = V2(0, 0)
                if h > 13 || h > 7.5 && simd_dot(v.fwd, out) < -0.45 {
                    hurt(min(45, 4 + (h - 7.5) * 2.6))
                    if !player.gone && player.vehicle === v { thrown(v, v.vel - out * (h * v.given(o)), out: out) }
                } else if !v.fallen {
                    v.c.jarred(h, out)
                }
            }
            if let q = o { if q.kind == .police { crime(7, v.pos) } else if q.driver != nil && h > 6 { crime(3, v.pos) } }
        }
        if o === player.vehicle, o != nil, let d = v.driver, d.mode == .cruise, h > 7 {
            d.mode = .flee
            d.ignore = 2
        }
    }
    func explode(_ v: Vehicle) {
        v.dead = true
        v.burning = 0
        v.driver = nil
        v.siren = false
        audio.oneShot(.boom, at: v.pos, vol: 1)
        fx(.boom, v3(v.pos, v.y + 0.8))
        bins.blast(v.pos)
        shake = max(shake, clampf(28 / max(6, dist(v.pos, player.pos)), 0, 1.2))
        doors.removeAll {
            if $0.v !== v { return false }
            $0.shut()
            return true
        }
        v.wreck()
        v.vy = 6
        v.y += 0.2
        v.yaw = rng.r(-2, 2)
        for p in peds where dist(p.pos, v.pos) < 8 {
            p.knock(norm(p.pos - v.pos) * 9, 5, 90)
            if v.wasHit > 0 || player.vehicle === v { strike(p, melee: false) }
        }
        for o in vehicles where o !== v && dist(o.pos, v.pos) < 8 {
            o.wake()
            o.health -= 45
            o.vel += norm(o.pos - v.pos) * 6
        }
        if player.vehicle === v {
            exitCar(force: true)
            hurt(200)
        } else if dist(player.pos, v.pos) < 7.5 && player.vehicle == nil {
            hurt(58)
            letGo()
            player.downT = 1.6
            player.velocity = norm(player.pos - v.pos) * 8
        }
        crime(16, v.pos)
        panic(v.pos, 45)
        missions.exploded(v)
    }

    // MARK: police
    func crime(_ a: Float, _ at: V2) {
        if missions.noHeat { return }
        let seen = heat > 0 || a >= 8 || peds.contains { ($0.role == .cop || $0.role == .civ) && !$0.out && dist($0.pos, at) < 32 }
        if !seen { return }
        let old = level
        heat = min(110, max(heat, 0) + a)
        if heat >= 1 && old == 0 && heat < 6 { heat = 6 }
        known = player.pos
        unseen = old == 0 ? -16 : min(unseen, 0)
        if level > old {
            hud.pulse()
            audio.oneShot(.ding, vol: 0.7)
        }
    }
    func police() {
        let cops = vehicles.filter { $0.kind == .police && !$0.dead && $0 !== player.vehicle }
        if level == 0 {
            patrolMiss = 0
            for v in cops { if v.driver?.mode == .chase { resume(v) } else if v.driver == nil { standDown(v) } }
            return
        }
        let want = [0, 1, 2, 4, 5, 6][level]
        for v in cops where v.driver?.mode == .cruise && dist(v.pos, player.pos) < 140 { chase(v) }
        let active = cops.filter { $0.driver?.mode == .chase }, foot = footArrest
        copTimer -= 0.1
        var stalled: Vehicle?
        for v in active where !v.mission && v.siren {
            if v.driver?.pursuit?.stalled(v.pos, time, visible: dist(v.pos, player.pos) <= (foot ? 60 : 19) || patrolSeen(v.pos, v.fwd))
                == true
            {
                stalled = v
            }
            // A car she has left behind does not take part any more: while they still know where she is, another one comes from ahead.
            let gap = player.pos - v.pos, behind = simd_dot(norm(gap), player.velocity) > 6
            if !foot && unseen < 5 && len(gap) > (behind ? 125 : 185) && !patrolSeen(v.pos, v.fwd) { stalled = v }
        }
        let far = foot && active.count == 1 && dist(active[0].pos, player.pos) > 60
        if copTimer <= 0 && (City.town?.rim == nil || cops.count < want + 3 || stalled != nil)
            && (active.count < want || stalled != nil || far)
            && !(foot
                && peds.contains {
                    $0.role == .cop && !$0.out && $0.state == .fight && dist($0.pos, player.pos) < (copTimer > -8 ? 65 : 12)
                })
        {
            if patrol(stalled != nil) {
                if let stalled { removeCar(stalled) }
                copTimer = 1.6
            } else {
                copTimer = 0.3
            }
        }
        // officers step out when close and slow, and from a little further when somebody stands in their way
        for v in active
        where Pursuit.leaveCar(dist(v.pos, player.pos), len(v.vel), foot) && len(player.velocity) < 5 && player.vehicle?.kind != .bus {
            if City.town != nil {
                dismount(v)
                continue
            }
            v.driver = nil
            v.siren = true
            riders.wait(v, level < 2)
            let r = perp(v.fwd)
            for s in level >= 2 ? [Float(-1), 1] : [Float(-1)] {
                let c = spawnPed(.cop, v.pos + r * s * (v.hw + 0.8), v.heading)
                c.homeCar = v
                if level >= 2 { arm(c) }
                c.cool = 1
            }
        }
        if City.town?.rim != nil { onFoot(active) }
        // back to the car if the player drives off
        for v in cops where v.driver == nil {
            let crew = self.crew(v)
            if crew.isEmpty { continue }
            if !v.mission { v.siren = true }
            if dist(v.pos, player.pos) > (level == 1 && player.vehicle == nil ? 64 : 34)
                && (City.town?.rim == nil || player.vehicle != nil || !crew.contains { dist($0.pos, player.pos) < 90 })
                && unwatched(v, crew)
            {
                for c in crew { removePed(c) }
                peds.removeAll { $0.removed }
                chase(v)
            }
        }
        for p in peds where p.role == .cop && level >= 2 && !p.armed && !p.out { arm(p) }
    }
    func chase(_ v: Vehicle) {
        riders.wait(v, false)
        v.driver = Driver(.chase, seed: v.id)
        v.driver!.pursuit = Pursuit()
        v.siren = true
        v.driver!.limit = [0, 17, 23, 29, 36, 42][max(1, level)]
    }
    /// Whoever stays where the police last knew them is looked for much longer: a patrol may be held up on its way.
    func law(_ dt: Float) {
        if heat <= 0 || player.gone { return }
        var seen = false
        for v in vehicles where v.kind == .police && v.siren && !v.dead && dist(v.pos, player.pos) < 85 {
            if spots(v.pos, v.y, player.pos, player.y) {
                seen = true
                break
            }
        }
        if !seen {
            for p in peds where p.role == .cop && !p.out && dist(p.pos, player.pos) < 60 {
                if spots(p.pos, p.y, player.pos, player.y) {
                    seen = true
                    break
                }
            }
        }
        if seen {
            known = player.pos
            unseen = max(0, min(unseen, 0))
        } else {
            unseen += dt * (dist(player.pos, known) < 45 && vehicles.contains { $0.kind == .police && $0.siren && !$0.dead } ? 0.33 : 1)
            if unseen > 9 + Float(level) * 4.5 {
                heat = 0
                unseen = 0
                hud.toast(L("Vous les avez semés !", "You lost them!"))
                audio.oneShot(.win, vol: 0.5)
            }
        }
    }

    // MARK: pickups
    /// from: how high the one stood who dropped it, down on the river bank too
    func addPickup(_ k: Int, _ p: V2, from y: Float? = nil, id: Int, life: Float = 90) {
        let g = y.flatMap { City.town?.stand(p, $0) } ?? City.ground(p)
        let n = Node(geometry: pickGeo[k == 0 ? 4 : k])
        n.simdPosition = v3(p, g + 0.8)
        if k < 2 { n.simdScale = V3(1.3, 1.3, 1.3) }
        scene.rootNode.addChildNode(n)
        pickups.append(Pickup(kind: k, p: p, y: g, node: n, id: id, life: k == 2 ? 1e9 : life))
    }
    func pickup(_ dt: Float) {
        for i in pickups.indices.reversed() where dist(pickups[i].p, player.pos) < 1.3 && abs(pickups[i].y - player.y) < 2 {
            let k = pickups[i]
            switch k.kind {
            case 0:
                player.ammo += k.id
                if !player.hasPistol {
                    player.hasPistol = true
                    setWeapon(.pistol)
                }
                hud.toast(L("Munitions", "Ammo") + " +\(k.id)")
                audio.oneShot(.tick)
            case 1:
                player.money += k.id
                audio.oneShot(.cash, vol: 0.6)
            case 2:
                snails.insert(k.id)
                player.money += 100
                hud.banner(L("ESCARGOT DORÉ", "GOLDEN SNAIL"), "\(snails.count) / \(snailPos.count)  ·  " + L("+100 €", "+€100"), 2.6)
                audio.oneShot(.win, vol: 0.7)
                save()
            default: break
            }
            k.node.removeFromParentNode()
            pickups.remove(at: i)
        }
    }
    /// car doors that stand open, and the camera's way between the street and the vehicle: where it began, as seen from her head, how much of it is done, and whether it leads over a vehicle
    var doors: [DoorSwing] = [], squeezed: Float = -99, leaving: Float = 0, drift = V3(0, 0, 0), over = false, driftT: Float = 1,
        focused: (eye: V3, head: V3, rides: Bool)? = nil

    // MARK: camera
    var camOver: Float = 0, veiled: [Node] = []
    private var detour = V2.zero
    /// Posts in the player's line of sight (side, distance along it, radius). Step aside, or shorten the view before the first post.
    static func around(_ posts: [V3], _ length: Float, _ last: Float, sides: Bool = true) -> V2 {
        if length <= 0.65 { return .zero }
        var near = length
        for p in posts where p.y > 0 && p.y < length + p.z {
            let half = max(0, 1 - p.y / length) * 0.21, x = abs(p.x)
            if p.z >= half * 0.55 && x <= p.z + (last == 0 ? -0.10 * half : 0.08) { near = min(near, max(0.65, p.y - p.z - 0.24)) }
        }
        if near == length { return .zero }
        if sides && length > 1.5 {
            var best: Float = 0, cost: Float = 2
            for x in [Float(0.32), -0.32, 0.55, -0.55, 0.82, -0.82] {
                let e = abs(x) + abs(x - last) * 0.45
                if e >= cost { continue }
                if !posts.contains(where: { p in
                    let t = clampf(p.y / length, 0, 1)
                    return p.y > 0 && p.y < length + p.z && abs(p.x - x * t) < p.z + 0.09 + 0.13 * (1 - t)
                }) {
                    best = x
                    cost = e
                }
            }
            if best != 0 { return V2(best, 0) }
        }
        return V2(0, 1 - near / length)
    }
    private func pastPosts(_ focus: V3, _ eye: V3, _ dt: Float) -> V3 {
        let p = player.pos, e = V2(eye.x, eye.z), d = e - p, L = len(d), u = norm(d), r = perp(-u), c = (p + e) / 2
        var posts: [V3] = []
        func see(_ q: V2, _ radius: Float) {
            let x = simd_dot(q - p, r)
            if radius >= 0.09 && radius <= 0.9 && abs(x) < radius + 1 { posts.append(V3(x, simd_dot(q - p, u), radius)) }
        }
        if let town = City.town {
            town.near(c, L / 2 + 1) { s, i in
                let a = s.shapes[i], h = s.span[i]
                if a.n == 1 && abs(h.x - self.player.y) < 1 {
                    see(a.c, a.r)
                } else if a.n > 2 && a.R < 0.9 && h.x < focus.y && h.y > focus.y {
                    see(a.c, a.R)
                }
            }
        } else {
            city.solids.near(c, L / 2 + 1) { _, a in if a.n == 1 { see(a.c, a.r) } }
        }
        if posts.isEmpty && detour == .zero { return eye }
        func free(_ x: Float) -> Bool {
            let b = e + r * x
            return city.raycast(e, b, y0: eye.y, y1: eye.y) == 1 && city.raycast(V2(focus.x, focus.z), b, y0: focus.y, y1: eye.y) == 1
                && Vehicle.sight(focus, v3(b, eye.y), vehicles) == 1
        }
        var q = Game.around(posts, L, detour.x)
        if q.x != 0 && !free(q.x) { q = Game.around(posts, L, detour.x, sides: false) }
        detour = mix2(detour, q, 1 - exp(-(q == .zero ? 5 : 10) * dt))
        if abs(detour.x) < 0.002 { detour.x = 0 }
        if detour.y < 0.001 { detour.y = 0 }
        if detour.x != 0 && !free(detour.x) { detour.x = 0 }
        return mix3(eye + v3(r * detour.x, 0), focus, detour.y)
    }
    func camera(_ dt: Float) {
        let P = player
        var focus: V3, want: Float
        if let v = P.vehicle, !P.gone {
            focus = chase(v, dt)
            want = camDist
        } else {
            want = P.aiming ? 1.9 : [4.0, 6.2, 2.7][camMode]
            focus = v3(P.pos, P.y + 1.62)
            if P.aiming { focus += v3(perp(headingVec(yaw)) * 0.62, 0.05) } else { focus += v3(perp(headingVec(yaw)) * 0.28, 0) }
            fov = damp(fov, P.aiming ? 46 : (len(P.velocity) > 5 ? 67 : 61), 8, dt)
            if P.gone {
                want = 6
                pitch = damp(pitch, 0.7, 1, dt)
                yaw += dt * 0.25
            }
        }
        if City.town?.rim != nil, P.vehicle == nil, !P.gone {
            let f = V2(focus.x, focus.z), r = perp(headingVec(yaw)), a = city.raycast(P.pos, P.pos + r * 5, y0: focus.y, y1: focus.y) * 5,
                b = city.raycast(P.pos, P.pos - r * 5, y0: focus.y, y1: focus.y) * 5
            tight = damp(tight, 1 - smooth(5, 8, a + b), 4, dt)
            lean = damp(lean, clampf((a - b) / 2.5, -1, 1), 3, dt)
            if !P.aiming {
                want = mix(want, min(want, 2.9), tight)
                let o = mix(0, 0.30, tight) * lean
                focus += v3(r * (o - (lean < 0 ? 0.28 * tight * -lean : 0)), 0)
            }
            let c = City.town!.shy(V2(focus.x, focus.z), 0.42)
            if dist(c, f) < 1.5 {
                focus.x = c.x
                focus.z = c.y
            }
        }
        let interior = P.vehicle == nil && !P.gone ? shop : nil
        let head = v3(P.pos, P.y + 1.62)
        if let s = interior {
            let local = s.local(P.pos)
            let approach = 1 - smooth(s.half, s.half + 0.34, abs(local.x - s.x))
            let blend = smooth(1.65, -0.22, local.y) * mix(approach, 1, smooth(0.45, 0, local.y))
            want = mix(want, P.aiming ? 1.05 : 1.58, blend)
            focus = mix3(head, focus, s.sight(head, focus))
        }
        let rides = P.vehicle != nil, pp = clampf(pitch, -0.7, 1.1), dir = V3(sin(yaw) * cos(pp), -sin(pp), cos(yaw) * cos(pp)),
            was = focused.flatMap { $0.rides != rides && simd_distance($0.head, focus) < 9 ? $0.eye : nil }
        camDist = was != nil && !rides ? want : damp(camDist, want, 7, dt)
        var end = focus - dir * camDist
        let t = interior == nil ? city.raycast(V2(focus.x, focus.z), V2(end.x, end.z), y0: focus.y, y1: end.y) : 1
        if t < 1 {
            camDist = max(0.7, camDist * t - 0.35)
            end = focus - dir * camDist
        }
        // nor does the eye look out from inside a bus
        if !rides {
            let t = Vehicle.sight(focus, end, vehicles)
            if t < 1 {
                camDist *= t
                end = focus - dir * camDist
            }
        }
        // getting in or out does not throw the picture about: the eye glides from where it was to where it belongs now, and over a bus that stands in between, not through it
        let r = v3(perp(headingVec(yaw)), 0), u = simd_cross(dir, r)
        if let e = was {
            let d = e - focus
            drift = V3(simd_dot(d, r), simd_dot(d, u), simd_dot(d, dir))
            driftT = 0
            over = Vehicle.sight(end, e, vehicles) < 1
        }
        if driftT < 1 {
            driftT += dt / (over ? 1.1 : 0.65)
            let x = min(driftT, 1)
            end = mix3(
                focus + r * drift.x + u * drift.y + dir * drift.z, end,
                !over ? smooth(0, 1, x) : rides ? smooth(0.3, 1, x) : smooth(0, 0.7, x))
            // along a wall, not through it
            if city.insideBuilding(V2(end.x, end.z)), let q = city.resolve(V2(end.x, end.z), 0.25) {
                end.x = q.0.x
                end.z = q.0.y
            }
            if over {
                let up = rides ? min(smooth(0, 0.35, x), 1 - smooth(0.8, 1, x)) : min(smooth(0, 0.2, x), 1 - smooth(0.65, 1, x))
                end.y = max(end.y, mix(end.y, Vehicle.crest(end, vehicles), up))
            }
        }
        if let t = City.town, t.rim != nil {
            let e = V2(end.x, end.z), c = t.shy(e, 0.55)
            if dist(c, e) < 0.8, city.raycast(V2(focus.x, focus.z), c, y0: focus.y, y1: end.y) > 0.999 {
                end.x = c.x
                end.z = c.y
            }
        }
        if !rides && !P.gone && driftT >= 1 && interior == nil { end = pastPosts(focus, end, dt) } else { detour = .zero }
        // with a wall close behind, look over the head instead of into the hair
        if City.town != nil && P.vehicle == nil && !P.aiming { end.y += 0.34 * clampf((1.9 - camDist) / 1.2, 0, 1) }
        if let s = interior {
            let limit = min(s.sight(head, end), s.sight(focus, end))
            if limit < 1 {
                camDist *= limit
                end = mix3(focus, end, limit)
            }
            // Lift the lens over hair when a wall leaves no room behind the shoulder.
            end.y += 0.47 * smooth(0.95, 0.2, camDist)
            end = mix3(head, end, s.sight(head, end))
        }
        let at = end + dir * (camDist + 30)
        // an eye that is lifted still looks at the same point
        end.y = max(end.y, (City.town?.stand(V2(end.x, end.z), P.vehicle?.y ?? P.y) ?? City.ground(V2(end.x, end.z))) + 0.35)
        if let v = P.vehicle, !P.gone {
            let up = over(end, v)
            camOver = up > camOver ? damp(camOver, up, 14, dt) : damp(camOver, up, 2.5, dt)
            end.y += camOver
        } else {
            camOver = 0
        }
        if let t = City.town {
            let hit = t.ray(V2(focus.x, focus.z), V2(end.x, end.z), focus.y, end.y)
            if hit < 1 { end = mix3(focus, end, max(0, hit - 0.25 / max(0.25, simd_distance(end, focus)))) }
        }
        focused = (end, focus, rides)
        unveil(end)
        shake = max(0, shake - dt * 1.4)
        let s = interior == nil ? settings.vibration(shake) : 0
        let jit = V3(sin(time * 71) * s, cos(time * 83) * s, sin(time * 57) * s)
        camPos = end
        Visage.eye = end
        lookAt = at
        scene.cam.pos = end + jit
        scene.cam.look = lookAt + jit * 3
        scene.cam.fieldOfView = fov
        scene.cam.roll =
            P.vehicle?.kind == .scooter && !P.gone
            ? cam.roll : (scene.cam.roll == 0 ? 0 : (abs(scene.cam.roll) < 0.002 ? 0 : scene.cam.roll * exp(-8 * dt)))
    }
    func atmosphere(_ dt: Float) {
        let n = max(sky.night, sky.lights * 0.8), c = V2(camPos.x, camPos.z)
        scene.lights.removeAll(keepingCapacity: true)
        let occupied = insideShop
        let lampRoom = city.interiors.first { $0.containsLens(scene.cam.pos) } ?? occupied
        scene.room = shop.flatMap { s in
            // it comes with the step through the door
            let share = player.vehicle == nil ? smooth(1.2, -0.4, s.local(player.pos).y) : 0
            if share <= 0 { return nil }
            let at = s.room.p, c = GLight.tone(s.room.seed) * mix(0.42, 0.50, sky.lights) * s.grid.glow.x * mix(0.95, 0.65, sky.lights)
            return (at, s.room.out, s.room.half, s.room.d, s.room.y, share, V4(c, clampf(s.grid.glow.y / max(s.grid.glow.x, 0.05), 0.8, 2)))
        }
        for k in city.keepers {
            let d = V2(k.p.x, k.p.z) + k.out * k.reach - c, l = len(d)
            let inside =
                lampRoom.map {
                    simd_distance_squared($0.room.p, V2(k.p.x, k.p.z) + k.out * k.reach) < $0.room.half * $0.room.half
                        && simd_dot(k.out, $0.room.out) > 0.99
                } ?? false
            if l < Game.lampReach && (inside || simd_dot(d, k.out) < 0.5) {
                scene.lights.append(
                    .indoors(
                        k.p, V3(1, 0.86, 0.66) * (mix(7.6, 5.2, n) * (1 - smooth(Game.lampReach - 6, Game.lampReach, l))), k.out, k.reach))
            }
        }
        if life.on {
            for d in life.within(c) {
                let p = d.p - d.out * (d.deep + 0.3)
                if !scene.lights.contains(where: { dist(V2($0.pos.x, $0.pos.z), p) < 2.2 }) {
                    scene.lights.append(.indoors(v3(p, d.y + 2.9), V3(1, 0.86, 0.66) * 4.6, d.out, d.deep + 0.3))
                }
            }
        }
        for f in flashes {
            let k = 1 - f.t / f.life
            scene.lights.append(.point(f.p, f.r, f.c * k * k))
        }
        for v in vehicles where v.kind == .police && v.siren && !v.dead && dist(v.pos, c) < 200 {
            let f = v.flash(time)
            if f < 0 { continue }
            let s = perp(v.fwd) * (f == 0 ? 0.4 : -0.4)
            scene.lights.append(.point(v3(v.pos + s, v.y + v.spec.H + 0.35), 24, V3(0.05, 0.20, 1.4) * mix(1.6, 4.2, n)))
        }
        for v in vehicles where v.burning > 0 && dist(v.pos, c) < 90 {
            scene.lights.append(
                .point(v3(v.pos + v.fwd * v.hl * 0.6, v.y + 1.4), 12, V3(1, 0.36, 0.07) * (9 + sin(time * 31 + Float(v.id)) * 2.5)))
        }
        models.arrive(vehicles, scene.cam.pos)
        for v in vehicles where v.awake {
            v.manned = v === player.vehicle
            v.shine(n > 0.04, time)
            v.wipe(rain, dt)
        }
        stepDoors(dt)
        if dt > 0 && mode != .menu { brush(dt) }
        riders.step(self, dt)
        if n > 0.04 {
            streetLights(n, c)
            for v in vehicles where v.awake && !v.dead && (v.driver != nil || v === player.vehicle) {
                let d = dist(v.pos, c)
                if d > 130 { continue }
                let mine = v === player.vehicle, one = v.kind == .scooter, bus = v.kind == .bus,
                    y = v.y + (v.kind == .bus || v.kind == .van ? 0.85 : 0.70), low = n * mix(0.35, 1, sky.night),
                    apart = one ? 0.02 : v.hw * 0.72
                if let light = v.surviving(
                    .pair(
                        v3(v.pos + v.fwd * (v.hl + (bus ? 0.13 : 0.05)), y), mine ? 58 : 42,
                        V3(1, 0.88, 0.70) * low * (one ? 22 : mine ? 46 : 36),
                        one && v.bike < 0
                            ? (v.node.simdOrientation * v.shell.simdOrientation * Scooter.turned(v.shownBars)).act(V3(0, 0, 1))
                            : V3(v.fwd.x, 0, v.fwd.y), apart: apart, back: false), back: false)
                {
                    scene.lights.append(light)
                }
                if bus && d < 75 {
                    for z in [Float(3.4), 0.8, -1.8, -4.4] {
                        scene.lights.append(.point(v3(v.pos + v.fwd * z, v.y + 2.18), 4.4, V3(1, 0.90, 0.74) * n * 2.3))
                    }
                    if d < 45 {
                        scene.lights.append(
                            .point(v3(v.pos + v.fwd * 4.62 - perp(v.fwd) * 0.50, v.y + 2.10), 1.7, V3(1, 0.90, 0.74) * n * 0.55))
                    }  // a small lamp over the driver's place
                    // its windows light the kerb and the road beside it. The inside lamps cannot: for them the panes are closed
                    if d < 45 {
                        for s in [Float(-1), 1] {
                            let o = perp(v.fwd) * -s
                            for z in s < 0 ? [Float(3.6), 0.2, -3.2] : [1.9, -1.9] {
                                scene.lights.append(
                                    .pane(
                                        v3(v.pos + v.fwd * z + o * 1.50, v.y + 1.95), 6.5, V3(1, 0.90, 0.74) * n * 11,
                                        simd_normalize(V3(o.x * 0.80, -0.62, o.y * 0.80))))
                            }
                        }
                    }
                }
                if d < 70 {
                    let stop = v.brakeNode?.isHidden == false
                    if let light = v.surviving(
                        .pair(
                            v3(v.pos - v.fwd * (v.hl + (bus ? 0.11 : 0.14)), v.y + 0.82), stop ? 7 : 4.5,
                            V3(1, 0.030, 0.012) * n * (stop ? 0.42 : 0.09), V3(-v.fwd.x, 0, -v.fwd.y), apart: apart, back: true), back: true
                    ) {
                        scene.lights.append(light)
                    }
                }
            }
            for (k, s) in signalNodes where dist(city.signals[k].p, c) < 90 {
                scene.lights.append(.point(s.simdPosition + v3(headingVec(city.signals[k].h + .pi) * 0.3, 0), 6, s.tint * n * 0.9))
            }
        }
        if let s = occupied {
            player.fig.skin.glow = 0.36 * smooth(0, 0.55, -s.local(player.pos).y)
            player.fig.skin.shop = s.room.seed
        } else if player.fig.skin.glow != 0 {
            player.fig.skin.glow = 0
        }
        player.fig.skin.shelter =
            wet > 0 && player.vehicle == nil
            ? max(Life.room(player.pos, city.rooms, camPos).shelter, City.town?.roofed(player.pos, player.y) == true ? 1 : 0) : 0
        renderer.wet = wet
        renderer.rain = rain
        Motion.rain = rain
        scene.hulls =
            wet > 0.01 && n > 0.04
            ? vehicles.filter { $0.node.parent != nil && dist($0.pos, c) < 45 }.sorted { dist($0.pos, c) < dist($1.pos, c) }.prefix(12)
                .flatMap { v in
                    [
                        V4(v.pos.x, v.pos.y, v.fwd.x, v.fwd.y),
                        V4(
                            v.hl + (v.kind == .bus ? -0.15 : -0.2), v.hw - 0.12, v.y + 0.25,
                            v.y + v.spec.H * (v.kind == .van || v.kind == .bus ? 0.95 : 0.74))
                    ]
                } : []
        if wet > 0.4 && dt > 0 {
            for v in vehicles where v.awake && v.speed > 4 && dist(v.pos, c) < 45 && Float.random(in: 0...1) < dt * 50 {
                v.spray(scene, wet)
            }
        }
        for v in vehicles where v !== player.vehicle && v.node.parent != nil {
            let d = dist(v.pos, c)
            v.node.castsShadow = d < 110
        }
    }
    func weather(_ dt: Float) {
        if let f = fixedRain {
            rain = f
            wet = f > 0 ? 1 : 0
            return
        }
        if showers > 0 {
            showers -= dt
            if showers <= 0 { nextRain = rng.r(260, 460) }
        } else {
            nextRain -= dt
            if nextRain <= 0 { showers = rng.r(80, 150) }
        }
        rain = clampf(rain + (showers > 0 ? dt : -dt) / 14, 0, 1) * (mode == .menu ? 0 : 1)
        wet = clampf(wet + (rain > 0.1 ? dt / 24 : -dt / 110), 0, 1)
    }
    func stepParticles(_ dt: Float) {
        var i = 0
        while i < scene.parts.count {
            scene.parts[i].age += dt
            let q = scene.parts[i]
            if q.age >= q.life {
                scene.parts.swapAt(i, scene.parts.count - 1)
                scene.parts.removeLast()
                continue
            }
            if q.drag >= 0 {
                var v = q.v
                v.y -= q.g * dt
                v *= exp(-q.drag * dt)
                var p = q.p + v * dt
                if q.type != 0 {
                    let gy = City.ground(V2(p.x, p.z)) + 0.02
                    if p.y < gy {
                        p.y = gy
                        v = q.type == 2 ? V3(v.x * 0.5, -v.y * 0.35, v.z * 0.5) : V3(0, 0, 0)
                    }
                }
                scene.parts[i].v = v
                scene.parts[i].p = p
            }
            i += 1
        }
    }
    func sound(_ dt: Float) {
        audio.follow(self, dt)
        areaT -= dt
        if areaT <= 0 {
            areaT = 1
            let a = Game.district(player.pos)
            if a != area {
                area = a
                hud.areaName(a)
            }
            if let n = city.roads.nearestEdge(player.pos) { street = city.roads.edges[n.0].name }
        }
    }
    static func district(_ p: V2) -> String {
        if let t = City.town {
            // Only surveyed streets have Paris quarter names.
            guard t.rim != nil else { return t.name }
            return t.districts.min { dist($0.1, p) < dist($1.1, p) }!.0
        }
        let ds: [(String, V2)] = [
            ("Île de la Cité", V2(-60, -40)), ("Le Marais", V2(200, -200)), ("Bastille", V2(400, 0)), ("République", V2(270, -400)),
            ("Montmartre", V2(-125, -950)), ("Pigalle", V2(-260, -790)), ("Opéra", V2(-330, -540)), ("Champs-Élysées", V2(-760, -470)),
            ("L'Étoile", V2(-1005, -578)), ("Tour Eiffel", V2(-990, -110)), ("Trocadéro", V2(-1140, -300)), ("Invalides", V2(-690, -80)),
            ("Saint-Germain", V2(-280, -20)), ("Quartier Latin", V2(-40, 190)), ("Montparnasse", V2(-500, 300)), ("Denfert", V2(-318, 530)),
            ("Place d'Italie", V2(105, 600)), ("Belleville", V2(520, -560)), ("Père-Lachaise", V2(700, -280)), ("Nation", V2(820, 128)),
            ("Bercy", V2(560, 380)), ("Louvre", V2(-240, -270)), ("Concorde", V2(-540, -390)), ("Batignolles", V2(-640, -920)),
            ("Gare du Nord", V2(120, -800)), ("Grenelle", V2(-1080, 180)), ("Passy", V2(-1300, -300)), ("La Villette", V2(480, -880)),
            ("Vaugirard", V2(-820, 380)), ("Tolbiac", V2(460, 640))
        ]
        return ds.min { dist($0.1, p) < dist($1.1, p) }!.0
    }

    // MARK: effects
    enum FX { case spark, smoke, fire, boom, tyre, muzzle, dust, confetti }
    func fx(_ k: FX, _ p: V3) {
        if simd_distance_squared(p, camPos) > 12000 || scene.parts.count > 3200 { return }
        func rnd(_ s: Float) -> V3 {
            var q = V3(0, 0, 0)
            repeat { q = V3(rng.r(-1, 1), rng.r(-1, 1), rng.r(-1, 1)) } while simd_length_squared(q) > 1
            return q * s
        }
        func emit(
            _ n: Int, _ type: Int, _ c: V3, _ a: Float, size: Float, grow: Float, life: Float, v: V3, spread: Float, at: Float = 0,
            g: Float = 0, drag: Float = 1
        ) {
            for _ in 0..<n {
                scene.parts.append(
                    Particle(
                        p: p + rnd(at), v: v + rnd(spread), col: c, alpha: a, size: size * rng.r(0.7, 1.35), grow: grow,
                        life: life * rng.r(0.65, 1.3), type: type, g: g, drag: drag))
            }
        }
        switch k {
        case .spark:
            emit(14, 2, V3(1, 0.52, 0.17), 1, size: 0.007, grow: 0, life: 0.42, v: V3(0, 1.6, 0), spread: 5.2, g: 9.8, drag: 0.5)
            flashes.append((p, V3(1, 0.6, 0.25) * 2.2, 4, 0.10, 0))
        case .smoke:
            emit(
                1, 0, V3(0.045, 0.044, 0.043), 0.42, size: 0.42, grow: 3.2, life: 2.6, v: V3(0.25, 1.5, 0.1), spread: 0.5, at: 0.2, g: -0.3,
                drag: 0.5)
        case .fire:
            emit(3, 1, V3(1, 1, 1), 0.85, size: 0.34, grow: 0.9, life: 0.62, v: V3(0, 1.9, 0), spread: 0.55, at: 0.32, g: -1.5, drag: 0.6)
            if rng.chance(0.3) {
                emit(
                    1, 2, V3(1, 0.42, 0.10), 0.8, size: 0.006, grow: 0, life: 0.9, v: V3(0.3, 2.6, 0), spread: 1.3, at: 0.3, g: -0.5,
                    drag: 0.4)
            }
        case .boom:
            emit(46, 1, V3(1, 1, 1), 1, size: 0.95, grow: 2.3, life: 0.95, v: V3(0, 3.6, 0), spread: 8.5, at: 0.7, g: -2, drag: 3.2)
            emit(
                26, 0, V3(0.028, 0.027, 0.026), 0.80, size: 1.2, grow: 3.4, life: 3.8, v: V3(0.4, 2.6, 0), spread: 3.4, at: 1.0, g: -0.35,
                drag: 1.1)
            emit(110, 2, V3(1, 0.46, 0.12), 1, size: 0.013, grow: 0, life: 1.3, v: V3(0, 6, 0), spread: 15, at: 0.4, g: 9.8, drag: 0.5)
            emit(34, 3, V3(0.02, 0.02, 0.02), 1, size: 0.055, grow: 0, life: 2.4, v: V3(0, 5, 0), spread: 8, at: 0.6, g: 9.8, drag: 0.3)
            flashes.append((p + V3(0, 1, 0), V3(1, 0.52, 0.18) * 620, 46, 0.55, 0))
        case .tyre:
            emit(
                1, 0, V3(0.55, 0.55, 0.56), 0.20, size: 0.24, grow: 4.2, life: 1.5, v: V3(0, 0.55, 0), spread: 0.45, at: 0.08, g: -0.1,
                drag: 0.8)
        case .muzzle:
            emit(2, 1, V3(1, 1, 1), 0.7, size: 0.075, grow: 0.8, life: 0.05, v: V3(0, 0, 0), spread: 0.3)
            emit(1, 0, V3(0.4, 0.4, 0.4), 0.16, size: 0.06, grow: 4, life: 0.7, v: V3(0, 0.4, 0), spread: 0.2)
            flashes.append((p, V3(1, 0.68, 0.32) * 26, 11, 0.07, 0))
        case .dust:
            emit(5, 0, V3(0.42, 0.39, 0.34), 0.40, size: 0.06, grow: 3.4, life: 0.75, v: V3(0, 0.8, 0), spread: 0.9, drag: 1.8)
            emit(5, 2, V3(1, 0.6, 0.25), 0.7, size: 0.004, grow: 0, life: 0.2, v: V3(0, 1, 0), spread: 3.2, g: 9.8)
        case .confetti:
            for _ in 0..<120 {
                let h = rng.i(5)
                scene.parts.append(
                    Particle(
                        p: p + rnd(0.3), v: V3(0, 5.2, 0) + rnd(3),
                        col: [V3(0.9, 0.62, 0.05), V3(0.75, 0.05, 0.05), V3(0.05, 0.2, 0.6), V3(0.8, 0.8, 0.8), V3(0.05, 0.45, 0.2)][h],
                        alpha: 1, size: 0.026, grow: 0, life: rng.r(1.8, 3.2), type: 3, g: 4, drag: 1.1))
            }
        }
    }
    func tracer(_ a: V3, _ b: V3) {
        let d = b - a, l = simd_length(d)
        if l < 0.5 { return }
        let s: Float = 0.010
        scene.parts.append(
            Particle(
                p: (a + b) * 0.5, v: d / l * ((l * 0.5 / s - 1) / 0.054), col: V3(1, 0.72, 0.38), alpha: 0.35, size: s, grow: 0, life: 0.07,
                type: 2, g: 0, drag: -1))
    }
    var sigOut: Float { 0.046 }
    private var realProps: [Int: Model] = [:], cups: Geo?
    func propNode(_ k: Int) -> Node {
        guard let m = realProps[k] else { return Node(geometry: propGeo[min(k, propGeo.count - 1)]) }
        let n = Node(geometry: m.lods[0])
        n.lods = Array(zip(m.dist, m.lods.dropFirst()))
        if k == 0 && !life.on && !life.district, let c = cups { n.addChildNode(Node(geometry: c)) }
        return n
    }
    private func scannedProps() {
        guard let s = Scans.shared else { return }
        typealias P = Scans.Part
        for (k, p) in [
            (0, [P(name: "cafe_table")]), (1, [P(name: "cafe_chair")]), (4, [P(name: "plant")]),
            (
                5,
                [
                    P(name: "planter"), P(name: "plant", at: V3(-0.24, 0.10, 0), yaw: 1, scale: V3(0.62, 0.62, 0.62)),
                    P(name: "plant", at: V3(0.23, 0.08, 0), yaw: 3.7, scale: V3(0.66, 0.58, 0.66))
                ]
            ),
            (
                6,
                [
                    P(name: "crate"), P(name: "crate", at: V3(0.012, 0.236, 0.01), yaw: 0.05),
                    P(name: "crate", at: V3(-0.01, 0.472, 0), yaw: -0.04)
                ]
            ),
            (
                7,
                [
                    P(name: "box"), P(name: "box", at: V3(0.02, 0.335, -0.02), yaw: 0.35, scale: V3(0.85, 0.8, 0.85)),
                    P(name: "box", at: V3(0.46, 0, 0.03), yaw: 1.4)
                ]
            ),
            (8, [P(name: "bin"), P(name: "bin_lid", at: V3(-0.42, 0, 0.05), yaw: 0.2), P(name: "bag", at: V3(0.60, 0, 0.02), yaw: 0.7)])
        ] { if let m = s.compose(p) { realProps[k] = m } }
    }
    func buildSmallModels() {
        func geo(_ f: (Mesh) -> Void) -> Geo {
            let m = Mesh()
            f(m)
            return m.geo()!
        }
        sigGeo = geo { m in
            m.tint = 1
            m.pill(V3(0, 0, 0), V3(0.098, 0.098, 0.022), .signal, V3(1, 1, 1), n: 2, seg: 16)
        }
        let cane = V3(0.30, 0.165, 0.060), g = V3(0.014, 0.060, 0.038), dark = V3(0.022, 0.022, 0.023), steel = V3(0.55, 0.55, 0.56)
        propGeo = [
            geo { m in
                m.lathe(
                    V3(0, 0, 0),
                    [
                        V2(0.235, 0), V2(0.235, 0.012), V2(0.20, 0.028), V2(0.05, 0.05), V2(0.028, 0.10), V2(0.026, 0.60), V2(0.05, 0.66),
                        V2(0.12, 0.695)
                    ], 20, .iron, dark)
                m.lathe(
                    V3(0, 0.695, 0), [V2(0.02, 0), V2(0.335, 0), V2(0.345, 0.010), V2(0.345, 0.024), V2(0.335, 0.032)], 32, .chrome,
                    V3(0.62, 0.55, 0.40))
                m.lathe(V3(0, 0.727, 0), [V2(0.336, 0), V2(0.001, 0.0006)], 32, .plain, V3(0.80, 0.78, 0.74))
                for (x, z) in [(Float(0.13), Float(0.06)), (-0.14, -0.05)] {
                    m.lathe(V3(x, 0.729, z), [V2(0.068, 0), V2(0.076, 0.010), V2(0.03, 0.007)], 18, .lens, V3(0.82, 0.81, 0.78))
                    m.lathe(
                        V3(x, 0.737, z),
                        [V2(0.022, 0), V2(0.035, 0.030), V2(0.041, 0.062), V2(0.038, 0.062), V2(0.031, 0.030), V2(0.001, 0.012)], 16, .lens,
                        V3(0.82, 0.81, 0.78))
                    m.lathe(V3(x, 0.787, z), [V2(0.0365, 0), V2(0.001, 0.0005)], 14, .lens, V3(0.035, 0.014, 0.006))
                    m.ring(V3(x + 0.050, 0.768, z), 0.015, 0.004, .lens, V3(0.82, 0.81, 0.78), seg: 10)
                }
                m.box(V3(-0.02, 0.733, 0.17), V3(0.10, 0.003, 0.14), .plain, V3(0.85, 0.83, 0.78), yaw: 0.4)
            },
            geo { m in  // bent cane bistro chair
                func tube(_ p: [V3], _ r: Float, _ c: V3) { for i in 0..<(p.count - 1) { m.beam(p[i], p[i + 1], r * 1.8, .wood, c) } }
                m.lathe(
                    V3(0, 0.435, 0), [V2(0.02, 0), V2(0.20, 0), V2(0.213, 0.012), V2(0.205, 0.026), V2(0.18, 0.030), V2(0.001, 0.026)], 24,
                    .wood, cane)
                for (x, z) in [(Float(-0.145), Float(-0.14)), (0.145, -0.14), (-0.15, 0.14), (0.15, 0.14)] {
                    tube([V3(x * 1.18, 0, z * 1.22), V3(x * 1.05, 0.24, z * 1.06), V3(x, 0.44, z)], 0.0135, cane * 0.8)
                }
                m.lathe(V3(0, 0.20, 0), [V2(0.150, 0), V2(0.163, 0.008), V2(0.150, 0.016)], 20, .wood, cane * 0.8)
                let arc = (0...12).map { i -> V3 in
                    let a = Float(i) / 12 * .pi
                    return V3(-cos(a) * 0.172, 0.46 + sin(a) * 0.46, -0.155 - sin(a) * 0.085)
                }
                tube(arc, 0.0140, cane * 0.85)
                let inn = (0...10).map { i -> V3 in
                    let a = Float(i) / 10 * .pi
                    return V3(-cos(a) * 0.115, 0.46 + sin(a) * 0.345, -0.155 - sin(a) * 0.070)
                }
                tube(inn, 0.0100, cane * 0.85)
                for k in 0..<6 {
                    let y = 0.53 + Float(k) * 0.045, w = 0.10 * (1 - pow(Float(k) / 6.6, 3))
                    m.box(V3(0, y, -0.205), V3(w * 2, 0.020, 0.006), .canvas, k % 2 == 0 ? V3(0.36, 0.035, 0.030) : V3(0.72, 0.66, 0.52))
                }
            },
            geo { m in
                m.cyl(V3(0, 0, 0), 0.030, 1.0, 10, .iron, g)
                m.lathe(
                    V3(0, 0.25, 0), [V2(0.17, 0), V2(0.19, 0.02), V2(0.245, 0.68), V2(0.262, 0.72), V2(0.262, 0.74)], 20, .canvas,
                    V3(0.10, 0.26, 0.17))
                m.lathe(V3(0, 0.95, 0), [V2(0.262, 0), V2(0.282, 0.012), V2(0.282, 0.042), V2(0.262, 0.052)], 24, .iron, g)
                m.lathe(V3(0, 0.24, 0), [V2(0.03, 0), V2(0.18, 0.01), V2(0.18, 0.03)], 16, .iron, g)
                for k in 0..<4 {
                    let a = Float(k) * .pi / 2
                    m.beam(V3(cos(a) * 0.19, 0.26, sin(a) * 0.19), V3(cos(a) * 0.272, 0.96, sin(a) * 0.272), 0.016, .iron, g)
                }
            },
            geo { m in
                m.lathe(
                    V3(0, 0, 0), [V2(0.27, 0), V2(0.27, 0.05), V2(0.24, 0.075), V2(0.05, 0.085), V2(0.035, 0.30)], 20, .plain,
                    V3(0.34, 0.33, 0.31))
                m.cyl(V3(0, 0.05, 0), 0.020, 2.52, 10, .wood, V3(0.42, 0.28, 0.14))
                m.lathe(V3(0, 2.56, 0), [V2(0.012, 0), V2(0.026, 0.02), V2(0.012, 0.06), V2(0.001, 0.09)], 10, .wood, V3(0.42, 0.28, 0.14))
                let R: Float = 1.38, cr = V3(0.36, 0.030, 0.026), wh = V3(0.74, 0.69, 0.58)
                for i in 0..<8 {
                    let a = Float(i) * .pi / 4, b = a + .pi / 4, c = i % 2 == 0 ? cr : wh
                    for k in 0..<5 {
                        let t0 = Float(k) / 5, t1 = Float(k + 1) / 5
                        func P(_ an: Float, _ t: Float) -> V3 { V3(cos(an) * R * t, 2.56 - 0.46 * pow(t, 1.35), sin(an) * R * t) }
                        m.quad(
                            P(a, t0), P(b, t0), P(b, t1), P(a, t1), .canvas, c,
                            n: V3(cos((a + b) / 2) * 0.35, 0.93, sin((a + b) / 2) * 0.35))
                        m.quad(
                            P(a, t0) - V3(0, 0.008, 0), P(b, t0) - V3(0, 0.008, 0), P(b, t1) - V3(0, 0.008, 0), P(a, t1) - V3(0, 0.008, 0),
                            .canvas, c * 0.7, n: V3(0, -1, 0))
                    }
                    let A = V3(cos(a) * R, 2.10, sin(a) * R), B = V3(cos(b) * R, 2.10, sin(b) * R),
                        n = V3(cos((a + b) / 2), 0, sin((a + b) / 2))
                    m.quad(A, B, B - V3(0, 0.17, 0), A - V3(0, 0.17, 0), .canvas, c, n: n)
                    m.quad(
                        A - n * 0.006, B - n * 0.006, B - n * 0.006 - V3(0, 0.17, 0), A - n * 0.006 - V3(0, 0.17, 0), .canvas, c * 0.7,
                        n: -n)
                    m.beam(V3(0, 2.15, 0), V3(cos(a) * R * 0.62, 2.30, sin(a) * R * 0.62), 0.014, .wood, V3(0.42, 0.28, 0.14))
                }
            }
        ]
        walkGeo = [Craft.figure(walking: false), Craft.figure(walking: true)]
        scannedProps()
        realProps[2] = Craft.binModel()
        realProps[3] = Craft.parasol()
        realProps[9] = Craft.cone()
        if realProps[0] != nil {
            cups = geo { m in
                for (x, z) in [(Float(0.13), Float(0.06)), (-0.14, -0.05)] {
                    m.lathe(V3(x, 0.735, z), [V2(0.068, 0), V2(0.076, 0.010), V2(0.03, 0.007)], 18, .lens, V3(0.82, 0.81, 0.78))
                    m.lathe(
                        V3(x, 0.743, z),
                        [V2(0.022, 0), V2(0.035, 0.030), V2(0.041, 0.062), V2(0.038, 0.062), V2(0.031, 0.030), V2(0.001, 0.012)], 16, .lens,
                        V3(0.82, 0.81, 0.78))
                    m.lathe(V3(x, 0.793, z), [V2(0.0365, 0), V2(0.001, 0.0005)], 14, .lens, V3(0.035, 0.014, 0.006))
                    m.ring(V3(x + 0.050, 0.774, z), 0.015, 0.004, .lens, V3(0.82, 0.81, 0.78), seg: 10)
                }
            }
        }
        let crust = V3(0.52, 0.205, 0.040), gold = V3(1, 0.60, 0.16)
        pickGeo = [
            geo { m in
                // a plain service pistol, muzzle towards -y, sights towards +z
                let steel = V3(0.040, 0.041, 0.045), dark = V3(0.020, 0.020, 0.022), grip = V3(0.026, 0.025, 0.024)
                m.pill(V3(0, -0.062, 0.0665), V3(0.0122, 0.094, 0.0128), .iron, steel, n: 9, seg: 16)
                m.pill(V3(0, -0.058, 0.0490), V3(0.0108, 0.078, 0.0080), .rubber, dark, n: 7, seg: 14)
                m.pill(V3(0, -0.1555, 0.0690), V3(0.0066, 0.0030, 0.0066), .chrome, V3(0.22, 0.22, 0.23), n: 2, seg: 14)
                m.pill(V3(0, -0.1580, 0.0690), V3(0.0043, 0.0012, 0.0043), .rubber, V3(0.004, 0.004, 0.004), n: 2, seg: 10)
                m.pill(V3(0.0112, -0.040, 0.0715), V3(0.0016, 0.021, 0.0062), .chrome, V3(0.16, 0.16, 0.17), n: 8, seg: 10)
                for s in [Float(1), -1] {
                    for i in 0..<8 {
                        m.pill(V3(s * 0.0121, 0.004 + Float(i) * 0.0032, 0.0660), V3(0.0007, 0.0009, 0.0095), .rubber, dark, n: 4, seg: 6)
                    }
                    m.pill(V3(s * 0.0128, 0.0125, -0.004), V3(0.0022, 0.0185, 0.034), .rubber, grip * 1.3, n: 4, pitch: -0.20, seg: 10)
                    for i in 0..<6 {
                        m.pill(
                            V3(s * 0.0150, 0.0055 + Float(i) * 0.0028, 0.016 - Float(i) * 0.0082), V3(0.0008, 0.0150, 0.0013), .rubber,
                            grip * 0.6, n: 3, seg: 6)
                    }
                    m.pill(V3(s * 0.0050, 0.026, 0.0810), V3(0.0026, 0.0028, 0.0026), .iron, dark, n: 6, seg: 8)
                }
                m.pill(V3(0, -0.148, 0.0808), V3(0.0015, 0.0036, 0.0024), .iron, dark, n: 6, seg: 8)
                m.pill(V3(0, 0.0345, 0.0600), V3(0.0030, 0.0050, 0.0062), .iron, dark, n: 3, seg: 8)
                m.pill(V3(0, 0.0120, 0.000), V3(0.0130, 0.0205, 0.0500), .rubber, grip, n: 4, pitch: -0.20, seg: 14)
                m.pill(V3(0, 0.0225, -0.0505), V3(0.0136, 0.0225, 0.0042), .rubber, dark, n: 5, pitch: -0.20, seg: 12)
                let g: [V3] = [
                    V3(0, -0.058, 0.044), V3(0, -0.062, 0.030), V3(0, -0.056, 0.0185), V3(0, -0.040, 0.0150), V3(0, -0.020, 0.0155),
                    V3(0, -0.006, 0.0190)
                ]
                for i in 0..<(g.count - 1) {
                    m.pill(
                        (g[i] + g[i + 1]) / 2, V3(0.0042, simd_distance(g[i], g[i + 1]) / 2 + 0.0015, 0.0018), .rubber, dark, n: 4,
                        pitch: atan2(g[i + 1].z - g[i].z, g[i + 1].y - g[i].y), seg: 8)
                }
                m.pill(V3(0, -0.0265, 0.0300), V3(0.0026, 0.0024, 0.0100), .iron, dark, n: 3, pitch: 0.25, seg: 8)
            },
            geo { m in
                for k in 0..<5 {
                    m.box(
                        V3(Float(k % 2) * 0.006, Float(k) * 0.024 - 0.05, Float(k % 3) * 0.004), V3(0.32, 0.021, 0.155), .plain,
                        V3(0.24, 0.46, 0.27), yaw: Float(k % 3) * 0.05)
                }
                m.box(V3(0, 0, 0), V3(0.055, 0.127, 0.165), .plain, V3(0.85, 0.80, 0.66))
            },
            geo { m in
                for i in 0..<26 {
                    let a = Float(i) * 0.46, k = 1 - Float(i) / 29
                    m.pill(
                        V3(cos(a) * 0.20 * k, 0.02 + sin(a) * 0.20 * k, 0), V3(0.085 * k + 0.012, 0.085 * k + 0.012, 0.105 * k + 0.012),
                        .gold, gold, n: 2, seg: 12)
                }
                for i in 0..<7 {
                    let t = Float(i) / 6
                    m.pill(
                        V3(mix(-0.20, 0.32, t), -0.205 + 0.05 * smooth(0.6, 1, t), 0), V3(0.075, 0.045 * (1 - abs(t - 0.6) * 0.5), 0.060),
                        .gold, gold, n: 2, seg: 12)
                }
                m.pill(V3(0.36, -0.10, 0), V3(0.055, 0.075, 0.048), .gold, gold, n: 2, seg: 12)
                for s in [Float(-1), 1] {
                    m.beam(V3(0.37, -0.06, s * 0.02), V3(0.43, 0.09, s * 0.055), 0.016, .gold, gold)
                    m.pill(V3(0.432, 0.095, s * 0.056), V3(0.018, 0.018, 0.018), .gold, gold, n: 2, seg: 8)
                }
            },
            geo { m in
                m.pill(V3(0, -0.36, 0.02), V3(0.036, 0.36, 0.034), .lens, crust * 0.9, n: 2.6, seg: 18)
                for i in 0..<6 {
                    m.pill(
                        V3(0.004, -0.10 - Float(i) * 0.105, 0.050), V3(0.024, 0.038, 0.008), .plain, V3(0.74, 0.50, 0.24), n: 2.2,
                        pitch: 0.12, seg: 8)
                }
            },
            geo { m in
                m.pill(V3(0, 0, 0), V3(0.13, 0.08, 0.08), .wood, V3(0.075, 0.095, 0.045), n: 9, seg: 20)
                m.box(V3(0, 0.022, 0), V3(0.262, 0.036, 0.162), .chrome, V3(0.72, 0.48, 0.18))
                m.box(V3(0, 0.030, 0.083), V3(0.04, 0.05, 0.012), .chrome, steel)
            },
            geo { m in m.pill(V3(0, 0, 0), V3(0.036, 0.074, 0.0045), .lens, V3(0.012, 0.012, 0.014), n: 7, seg: 12) }
        ]
    }

    // MARK: save
    struct Save: Codable {
        var money: Int, mission: Int, x: Float, y: Float, hour: Float, ammo: Int, pistol: Bool, snails: [Int], kills: Int, stolen: Int,
            km: Float, world: String? = nil, layout: Int? = nil, altitude: Float? = nil, car: SavedCar? = nil, progress: TownProgress? = nil
        // Raise this with every change of the fields, the map or its layout: an older game knows a newer file by this number alone.
        static let current = 1
        var version = current
    }  // world, layout: which town, nothing for the map that is built here
    static var saveOverride: URL? = nil
    /// the test edition (build.sh with EDITION=test) starts on Boulevard Saint-Germain in the morning and keeps its own saved game
    static let trial = Bundle.main.object(forInfoDictionaryKey: "PanameTrial") != nil, trialStart = V2(-57, 125), trialHour: Float = 11,
        trialNumber = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
    /// the released version for the title screen, such as "   v0.1.8"; nothing when the game runs outside an app
    static let version = (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String).map { "   v" + $0 } ?? ""
    static var seenInTest: String?
    static var trialSeen: String? {  // the last test edition whose game was saved
        get { Settings.isolated ? seenInTest : UserDefaults.standard.string(forKey: "trial") }
        set { if Settings.isolated { seenInTest = newValue } else { UserDefaults.standard.set(newValue, forKey: "trial") } }
    }
    private static let defaultSaveURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent(Town.wanted ? "Paname Town/save.json" : (trial ? "Paname Test/save.json" : "Paname/save.json"))
    static var saveURL: URL { saveOverride ?? defaultSaveURL }
    func save(automatic: Bool = false) {
        guard !testing, Game.canUseSave, !saving.protected else { return }
        if !automatic { errands?.cancel() }
        errands?.progress.health = min(100, max(1, player.hp))
        errands?.progress.story = story?.state
        let s = Save(
            money: player.money, mission: missions.index, x: player.pos.x, y: player.pos.y, hour: sky.hour, ammo: player.ammo,
            pistol: player.hasPistol, snails: Array(snails), kills: stats.kills, stolen: stats.stolen, km: stats.km,
            world: City.town?.file.name, layout: City.town?.file.layout, altitude: City.town == nil ? nil : player.y,
            car: SavedCar(player.vehicle ?? lastDriven, repaired: errands?.repaired), progress: errands?.progress)
        saving.write(s, to: Game.saveURL, automatic: automatic)
        if City.town == nil && Game.trial && !saving.failed { Game.trialSeen = Game.trialNumber }
    }

    private static var canUseSave: Bool { saveOverride != nil || !Settings.isolated }

    // Both surveys call their first layout 1.
    static let earlierLayouts: [String: Set<Int>] = ["Paris 1": [1]]

    static func accepts(_ s: Save, world: String?, layout: Int?) -> Bool {
        if s.world == world && s.layout == layout { return true }
        guard world == "Paris 6", let old = s.world, let number = s.layout else { return false }
        return earlierLayouts[old]?.contains(number) == true
    }

    private static func position(_ s: Save, _ t: Town) -> V2 {
        let p = V2(s.x, s.y)
        // The squares round a far place are not loaded yet, so the ground cannot be asked here. The start checks the footing.
        if s.world == t.file.name || t.ashore(p) { return p }
        let q = t.walk?.spot(p) ?? t.start
        return t.ashore(q) ? q : (t.walk?.spot(t.start) ?? t.start)
    }

    /// where a town will open: the saved place or its start
    static func place(_ t: Town) -> V2 {
        guard canUseSave, let s = TownSaving.preview(saveURL, world: t.file.name, layout: t.file.layout) else { return t.start }
        return position(s, t)
    }
    func load() {
        reopening = false
        guard Game.canUseSave, let s = saving.open(Game.saveURL, world: City.town?.file.name, layout: City.town?.file.layout) else {
            sky.hour = 15.6
            if Game.trial && City.town == nil {
                player.pos = walkSpot(Game.trialStart)
                savedHour = Game.trialHour
            }
            return
        }
        reopening = true
        player.money = s.money
        missions.index = s.mission
        if let town = City.town {
            errands?.reset(s.progress)
            story?.reset(s.progress?.story)
            if let hp = s.progress?.health { player.hp = clampf(hp, 1, 100) }
            player.pos = Game.position(s, town)
            player.y = player.pos == V2(s.x, s.y) ? s.altitude ?? City.ground(player.pos) : City.ground(player.pos)
        } else {
            player.pos = walkSpot(V2(s.x, s.y))
        }
        savedHour = s.hour
        savedCar = s.car
        player.ammo = s.ammo
        player.hasPistol = s.pistol
        snails = Set(s.snails)
        stats = (s.kills, s.stolen, s.km)
        // a new test edition opens where there is something new to see
        if City.town == nil && Game.trial && Game.trialSeen != Game.trialNumber {
            player.pos = walkSpot(Game.trialStart)
            savedHour = Game.trialHour
        }
    }
    var savedHour: Float = Town.wanted ? 14 : 15.6, good: (V2, Float)? = nil, goodT: Float = 0, lostT: Float = 0, tight: Float = 0,
        lean: Float = 0  // good: the last place in a real town where the player stood well
    func newGame() {
        bins.reset()
        reopening = false
        errands?.reset(TownProgress())
        story?.reset(nil)
        savedCar = nil
        lastDriven = nil
        missions.reset()
        player.money = 80
        player.ammo = 0
        player.hasPistol = false
        snails = []
        stats = (0, 0, 0)
        heat = 0
        player.hp = 100
        if player.vehicle != nil { exitCar(force: true) }
        player.pos = walkSpot(City.town?.start ?? (Game.trial ? Game.trialStart : Missions.bistro))
        savedHour = City.town != nil ? 14 : Game.trial ? Game.trialHour : 15.6
        setWeapon(.fists)
        begin()
        rest()
        mode = .play
        save()
    }
}

extension Game.Save {
    // The original files had no version. Keep the fields older games read at the top level.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 0
        money = try c.decode(Int.self, forKey: .money)
        x = try c.decode(Float.self, forKey: .x)
        y = try c.decode(Float.self, forKey: .y)
        world = try c.decodeIfPresent(String.self, forKey: .world)
        layout = try c.decodeIfPresent(Int.self, forKey: .layout) ?? (world == nil ? nil : 1)
        hour = try c.decodeIfPresent(Float.self, forKey: .hour) ?? 14
        altitude = try c.decodeIfPresent(Float.self, forKey: .altitude)
        mission = try c.decodeIfPresent(Int.self, forKey: .mission) ?? 0
        ammo = try c.decodeIfPresent(Int.self, forKey: .ammo) ?? 0
        pistol = try c.decodeIfPresent(Bool.self, forKey: .pistol) ?? false
        snails = try c.decodeIfPresent([Int].self, forKey: .snails) ?? []
        kills = try c.decodeIfPresent(Int.self, forKey: .kills) ?? 0
        stolen = try c.decodeIfPresent(Int.self, forKey: .stolen) ?? 0
        km = try c.decodeIfPresent(Float.self, forKey: .km) ?? 0
        progress = try c.decodeIfPresent(TownProgress.self, forKey: .progress)
        do {
            car = try c.decodeIfPresent(SavedCar.self, forKey: .car)
        } catch DecodingError.keyNotFound {
            car = nil
        }
        if let car {
            guard abs(car.heading) < 1e6, abs(car.seed) < 1e6,
                car.dents.allSatisfy({ d in
                    d.radius > 0 && d.radius < 100 && (0...10).contains(d.depth) && abs(d.slide) < 10_000
                        && [d.at, d.inward, d.transfer].allSatisfy { abs($0.x) < 100 && abs($0.y) < 100 && abs($0.z) < 100 }
                })
            else {
                throw DecodingError.dataCorruptedError(forKey: .car, in: c, debugDescription: "Invalid car damage")
            }
        }
        let counts = [money, mission, ammo, kills, stolen, progress?.completed ?? 0]
        guard version >= 0, abs(x) < 100_000, abs(y) < 100_000, abs(altitude ?? 0) < 10_000,
            (0..<24).contains(hour), (0...1e9).contains(km), counts.allSatisfy({ (0...Int(Int32.max)).contains($0) }),
            (progress?.welcome.stage ?? 0) >= 0
        else {
            throw DecodingError.dataCorruptedError(forKey: .version, in: c, debugDescription: "Invalid save values")
        }
    }
}

import Metal
import simd
import Foundation
import AppKit

/// Pictures of people only: portraits in sun, shade and lamp light, line-ups of passers-by, and strips of consecutive frames.
extension SelfTest {
    /// the pavement of the boulevard where people are judged, and which way they face
    static var stand: V2 { City.town == nil ? V2(-44, 126.6) : V2(610, 481) }  // the small map, or Boulevard Raspail in the 6th
    /// feet, legs and hems of everybody in the street, without a picture
    static func fitting() {
        let ws = Sketch.persons("all")
        Cast.shared?.prepare(ws)
        for r in Fitting.all(Crowd.everyone) + Fitting.stances(ws) + Fitting.hems(ws) + Fitting.balance(ws) + Fitting.tresses(ws)
            + Headroom.check() + Closet.check() + Paces.check() + [Paces.same()]
        { check(r.0, r.1) }
    }
    /// people at the wheel: `drivers hatch+taxi+scooter;sun+night;side+front+far;0.2`: kinds, lights, views, how far the wheel is turned. With `traffic` it also watches the boulevard for half a minute
    static func drivers(_ a: String) {
        let f = a.split(separator: ";").map(String.init), kinds = (f.first ?? "hatch").split(separator: "+").map(String.init),
            lights = (f.count > 1 ? f[1] : "sun").split(separator: "+").map(String.init),
            views = (f.count > 2 ? f[2] : "side+front").split(separator: "+").map(String.init), steer = f.count > 3 ? Float(f[3]) ?? 0 : 0
        begin()
        g.missions.lines = []
        noHud = true
        g.fixedRain = 0
        put(g.walkSpot(stand), 2)
        sim(0.5)
        let names: [String: Kind] = [
            "hatch": .hatch, "sedan": .sedan, "sport": .sport, "van": .van, "taxi": .taxi, "police": .police, "bus": .bus,
            "scooter": .scooter
        ]
        for (i, n) in kinds.enumerated() {
            guard let k = names[n] else { stop("unknown vehicle \(n)", unknown: true) }
            let s = g.roadSpot(stand + V2(6, 5))
            g.vehicles.removeAll { v in
                if dist(v.pos, s.0) < 16 {
                    v.node.removeFromParentNode()
                    return true
                }
                return false
            }
            for q in g.peds { g.removePed(q) }
            g.peds.removeAll()
            g.popT = 1e9
            let v = g.spawnCar(k, 1 + (i * 3) % 7, s.0, s.1)
            v.awake = true
            if k == .scooter {
                g.player.fig.node.isHidden = false
                v.mission = true
                g.player.pos = s.0 - perp(v.fwd) * (v.hw + 0.8)
                g.input.hit("use")
                sim(4, until: { g.player.vehicle === v && g.player.mount == nil })
                sim(0.6)
            } else {
                v.driver = Driver(.cruise, seed: v.id)
                g.player.fig.node.isHidden = true
            }
            let p = Perch.of(k), hip = p?.hip ?? V3(0, 0.9, -0.3), r = perp(v.fwd),
                at = v3(v.pos + v.fwd * hip.z - r * hip.x, v.y + hip.y + 0.40)
            for l in lights {
                light(l)
                for w in views {
                    v.steer = steer
                    if k == .scooter { v.vel = v.fwd * (w == "still" ? 0 : 6) }
                    let q: (Float, Float, Float, Float) =
                        [
                            "side": (0.2, -2.3, 0.10, 34), "front": (2.6, -1.1, 0.35, 34), "head": (3.0, 0.1, 0.30, 26),
                            "near": (0.9, -1.1, 0.20, 40), "far": (5.5, -5.5, 0.35, 34), "rear": (-3.0, -1.6, 0.45, 38),
                            "still": (1.2, -2.7, 0.0, 44)
                        ][w] ?? (0.2, -2.3, 0.1, 34)
                    let e = V2(at.x, at.z) + v.fwd * q.0 + r * q.1
                    aim(V3(e.x, at.y + q.2, e.y), at - V3(0, k == .scooter ? 0.25 : 0.08, 0), q.3)
                    for _ in 0..<50 {
                        v.steer = steer
                        g.time += 1 / 60
                        g.atmosphere(1 / 60)
                    }
                    if k != .scooter { check(g.riders.driver(v) != nil, "somebody sits at the wheel: \(n)") }
                    shot("\(n)_\(l)_\(w)")
                }
            }
            v.node.removeFromParentNode()
            g.vehicles.removeAll { $0 === v }
            if k == .scooter {
                g.exitCar(force: true)
                g.player.fig.node.isHidden = true
            }
        }
    }
    /// close-ups of people on bicycles and scooters, riding and at a halt: `cyclists 0+1+2+-1;sun;side+front`
    static func cyclists(_ a: String) {
        let f = a.split(separator: ";").map(String.init), which = (f.first ?? "0+1+2").split(separator: "+").compactMap { Int($0) },
            views = (f.count > 2 ? f[2] : "side+front").split(separator: "+").map(String.init)
        begin()
        g.missions.lines = []
        noHud = true
        g.fixedRain = 0
        put(g.walkSpot(stand), 2)
        sim(0.5)
        g.player.fig.node.isHidden = true
        log("\(g.life.riders.many) people may ride")
        light(f.count > 1 ? f[1] : "sun")
        for b in which {
            let s = g.roadSpot(stand + V2(6, 5))
            g.vehicles.removeAll { v in
                if dist(v.pos, s.0) < 16 {
                    v.node.removeFromParentNode()
                    return true
                }
                return false
            }
            for q in g.peds { g.removePed(q) }
            g.peds.removeAll()
            g.popT = 1e9
            let v = g.spawnCar(.scooter, 2, s.0, s.1)
            v.driver = Driver(.cruise, seed: v.id)
            g.life.riders.mount(v, bike: b)
            let r = perp(v.fwd)
            for w in views {
                for halt in [false, true] {
                    v.vel = v.fwd * (halt ? 0 : 5)
                    let (c, d): (Float, Float) = w == "front" ? (1.7, 0.9) : (0.4, 2.1)
                    let e: V2 = v.pos + v.fwd * c + r * d
                    aim(v3(e, v.y + 1.35), v3(v.pos, v.y + 0.95), 46)
                    for _ in 0..<60 {
                        g.time += 1 / 60
                        g.life.riders.step(1 / 60)
                        g.atmosphere(1 / 60)
                    }
                    shot("ride_\(b)_\(w)\(halt ? "_halt" : "")")
                }
            }
            v.node.removeFromParentNode()
            g.vehicles.removeAll { $0 === v }
            g.life.riders.step(0)
        }
    }
    /// the guests of the nearest terrace as they sit: `seated sun+night;3`
    static func seated(_ a: String) {
        let f = a.split(separator: ";").map(String.init), n = f.count > 1 ? Int(f[1]) ?? 3 : 3
        begin()
        g.missions.lines = []
        noHud = true
        let stand =
            g.city.spots.dropFirst(g.city.staffed).filter { $0.scene == "sit" }.min { dist($0.p, self.stand) < dist($1.p, self.stand) }?.p
            ?? self.stand
        put(g.walkSpot(stand), 1.57)
        g.sky.hour = 12
        g.fixedRain = 0
        sim(8)
        let all = g.peds.filter { (p: Ped) in p.fig.scene == "sit" && !p.fig.node.isHidden && !g.indoors(p.spot) }.sorted {
            dist($0.pos, stand) < dist($1.pos, stand)
        }
        log("\(all.count) people sit")
        g.player.fig.node.isHidden = true
        for (i, p) in all.prefix(n).enumerated() {
            put(p.pos + headingVec(p.heading) * 3, p.heading + .pi)
            g.player.fig.node.isHidden = true
            sim(1.5)
            let c = p.fig.node.simdPosition, d = v3(headingVec(p.heading), 0), r = V3(d.z, 0, -d.x)
            for l in (f.first ?? "sun").split(separator: "+").map(String.init) {
                light(l)
                let ways: [(String, V3)] = [("side", r * 1.9 + d * 0.3), ("front", d * 1.7 + r * 0.9)],
                    to: V3 = c + V3(0, 0.72, 0) + d * 0.15
                for (w, e) in ways {
                    let from: V3 = c + e + V3(0, 1.25, 0)
                    aim(from, to, 44)
                    shot("sit_\(i)_\(l)_\(w)")
                }
            }
        }
    }
    /// three times forty seconds in the street, or longer until enough cars came close: no car near the camera drives without somebody in it, and nobody sits in a parked one
    static func manned() {
        begin()
        g.missions.lines = []
        put(g.walkSpot(stand), 1.57)
        sim(2)
        var least: Float = 1e9, seen = 0, bare = 0, ghosts = 0, most = 0, on = [0, 0, 0], went = [0, 0, 0], turns: Float = 0
        for i in 0..<720 {
            let j = i / 80 % 3
            if i >= 240 && seen > 10 { break }
            if i % 80 == 0 {
                put(g.walkSpot([stand, V2(-60, 100), V2(255, -430)][j]), 1.57)
                turns += 1
            }
            sim(0.5)
            least = min(least, g.vehicles.filter { $0.driver != nil }.map { simd_distance(g.camPos, v3($0.pos, $0.y + 1)) }.min() ?? 1e9)
            for v in g.vehicles
            where v.awake && !v.dead && simd_distance(g.camPos, v3(v.pos, v.y + 1)) < Riders.near - 4 && Perch.of(v.kind) != nil {
                if v.driver != nil, !v.away {
                    seen += 1
                    if g.riders.driver(v) == nil { bare += 1 }
                } else if v !== g.player.vehicle, g.riders.driver(v) != nil {
                    ghosts += 1
                }
            }
            most = max(most, g.riders.count)
            for v in g.vehicles where v.driver != nil && !v.away && v.bike < 0 && dist(v.pos, g.player.pos) < 60 {
                on[j] += 1
                if v.speed > 1 { went[j] += 1 }
            }
        }
        log(
            "      cars with a driver within 60 m at the three places: "
                + (0..<3).map {
                    String(format: "%.1f, %.1f of them moving", Float(on[$0]) / 80 * 3 / turns, Float(went[$0]) / 80 * 3 / turns)
                }.joined(separator: " | "))
        check(
            seen > 10 && bare == 0 && ghosts == 0,
            "cars that drive have a driver: \(seen) looks, \(bare) without, \(ghosts) in parked cars, at most \(most) people at once, nearest car \(least) m"
        )
    }
    /// whoever is seen in a car is who gets out of it: a car with two people is taken over, and one officer of two steps out
    static func crew() {
        begin()
        g.missions.lines = []
        noHud = true
        g.fixedRain = 0
        put(g.walkSpot(stand), 2)
        sim(0.5)
        let s = g.roadSpot(stand + V2(6, 5))
        func clear() {
            g.vehicles.removeAll { v in
                if dist(v.pos, s.0) < 25 && v !== g.player.vehicle {
                    v.node.removeFromParentNode()
                    return true
                }
                return false
            }
            for q in g.peds { g.removePed(q) }
            g.peds.removeAll()
            g.popT = 1e9
        }
        clear()
        var v = g.spawnCar(.hatch, 1, s.0, s.1)
        while g.riders.crew(v).count < 2 {
            v.node.removeFromParentNode()
            g.vehicles.removeAll { $0 === v }
            v = g.spawnCar(.hatch, 1, s.0, s.1)
        }
        v.awake = true
        v.driver = Driver(.cruise, seed: v.id)
        g.player.pos = s.0 - perp(v.fwd) * (v.hw + 0.8)
        v.vel = .zero
        for _ in 0..<4 { g.riders.step(g, 1 / 60) }
        let belt = g.riders.driver(v)?.belt
        v.awake = false
        g.riders.step(g, 0)
        v.awake = true
        g.riders.step(g, 0)
        check(
            belt?.geometry != nil && g.riders.driver(v)?.belt !== belt && g.riders.driver(v)?.belt?.geometry === belt?.geometry,
            "boarding again reuses the belt mesh")
        let a = g.riders.crew(v).map(\.name), b = g.riders.driver(v)?.who.name
        check(a.first == b, "the driver is who belongs to the car: \(a)")
        aim(v3(v.pos - v.fwd * 1.5 - perp(v.fwd) * 4.5, v.y + 1.9), v3(v.pos, v.y + 0.9), 46)
        shot("crew_before")
        g.board(v, 1)
        let c = g.peds.compactMap { $0.fig.scan?.who.name }
        check(Set(a) == Set(c), "the same two stand beside it afterwards: \(c)")
        sim(1.2)
        aim(v3(v.pos - v.fwd * 2.5 - perp(v.fwd) * 5.5, v.y + 2.1), v3(v.pos, v.y + 0.7), 56)
        shot("crew_after")
        g.exitCar(force: true)
        clear()
        let w = g.spawnCar(.police, 0, s.0, s.1)
        w.awake = true
        g.heat = 12
        g.player.pos = s.0 - perp(w.fwd) * 9
        g.player.velocity = .zero
        g.chase(w)
        w.vel = .zero
        for _ in 0..<4 { g.riders.step(g, 1 / 60) }
        let n = g.riders.count
        g.police()
        sim(1.5)
        let out = g.peds.filter { $0.homeCar === w }.count
        check(
            n == 2 && (out == 1 ? g.riders.count == 1 : out == 2 && g.riders.count == 0),
            "two officers in the car, then \(out) beside it and \(g.riders.count) still inside")
        aim(v3(w.pos + w.fwd * 4.5 - perp(w.fwd) * 3, w.y + 1.7), v3(w.pos, w.y + 0.9), 46)
        shot("crew_police")
    }
    /// several of these tests in one go, each into its own folder: `lineup 0;sun/strip f3;walk;5;8`
    static func people(_ a: String) {
        let home = out
        for (i, j) in a.split(separator: "/").enumerated() {
            let q = j.split(separator: " ", maxSplits: 1).map(String.init), arg = q.count > 1 ? q[1] : ""
            out = home + "/\(i)"
            try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
            guard !q.isEmpty else { stop("empty people test", unknown: true) }
            let before = checks
            defer { requireChecks(after: before, name: q[0]) }
            switch q[0] {
            case "lineup": lineup(arg)
            case "strip": strip(arg)
            case "faces": faces(arg)
            case "portraits": portraits(arg)
            case "moods": moods()
            case "pair": pair(arg)
            case "poses": poses(arg)
            case "play": play(arg)
            case "fitting": fitting()
            case "stances":
                for r in Fitting.stances(Crowd.everyone, only: arg.isEmpty ? nil : arg.split(separator: ",").map(String.init)) {
                    check(r.0, r.1)
                }
            case "seams": for r in Seams.check(Crowd.everyone) { check(r.0, r.1) }
            case "tresses":
                Cast.shared?.prepare(Crowd.everyone)
                for r in Fitting.tresses(Crowd.everyone) { check(r.0, r.1) }
            case "drivers": drivers(arg)
            case "cyclists": cyclists(arg)
            case "manned": manned()
            case "crew": crew()
            case "skulls": Cast.shared?.measure()
            case "profile": faceCheck()
            case "seated": seated(arg)
            default: stop("unknown people scenario \(q[0])", unknown: true)
            }
        }
        out = home
    }
    /// clears the street around `c` and puts these people in a row across the view, `gap` apart, facing `h`
    static func row(_ looks: [Look], at c: V2, facing h: Float, gap: Float, scene: String? = nil) -> [Figure] {
        for q in g.peds { g.removePed(q) }
        g.peds.removeAll()
        for v in g.vehicles where dist(v.pos, c) < 14 { v.node.isHidden = true }
        g.player.fig.node.isHidden = true
        g.popT = 1e9
        let s = -perp(headingVec(h))
        return looks.enumerated().map { i, l in
            let f = Figure(l), p = c + s * (Float(i) - Float(looks.count - 1) / 2) * gap
            f.scene = scene
            f.node.simdPosition = v3(p, City.ground(p) + g.curbHeight(p))
            f.node.simdOrientation = simd_quatf(angle: h, axis: V3(0, 1, 0))
            g.scene.rootNode.addChildNode(f.node)
            return f
        }
    }
    /// what everybody looks at when LOOK is set: the camera
    private static var lens: V3? = nil
    static func act(_ fs: [Figure], look: V3? = nil, _ secs: Float, _ pose: (Float) -> Pose = { .idle($0) }, speed: Float = 0) {
        var t: Float = 0
        while t < secs {
            t += 1 / 60
            g.time += 1 / 60
            for (i, f) in fs.enumerated() {
                f.gaze = look ?? lens
                f.speed = speed
                f.apply(pose(t + Float(i) * 3), 1 / 60)
            }
        }
    }
    static func aim(_ e: V3, _ t: V3, _ fov: Float) {
        g.scene.cam.pos = e
        g.scene.cam.look = t
        g.scene.cam.fieldOfView = fov
        g.camPos = e
        Visage.eye = e
        g.atmosphere(0)
        g.scene.cut = true
    }
    static func light(_ n: String) {
        let hours: [String: Float] = [
            "sun": 11, "after": 15.5, "shade": 9.2, "low": 18.4, "night": 22.5,
            "rain": 14, "dusk": 20.3, "nightrain": 22.5
        ]
        guard let hour = hours[n] else { stop("unknown light \(n)", unknown: true) }
        g.sky.hour = hour
        g.fixedRain = n == "rain" ? 0.9 : (n == "nightrain" ? 1 : 0)
        g.sky.stale = true
    }
    static func cast(_ s: String) -> [Look] {
        s.split(separator: ",").compactMap { n in
            switch n {
            case "zelie": return .zelie
            case "cop": return .cop
            case "goon": return .goon
            case "baron": return .baron
            case "gustave": return Missions.gustave
            case "vesper": return Missions.vesper
            case "code", "codebald":
                var l = Look.zelie
                var w = Crowd.zelie
                w.name = String(n)
                w.coded = true
                if n == "codebald" {
                    w.style = .bald
                    w.outfit.removeAll { $0.kind == .scarf }
                }
                l.who = w
                return l
            case let q where q.hasPrefix("keeper") || q.hasPrefix("waiter"):
                guard let w = (Crowd.waiters + Crowd.keepers).first(where: { $0.name == q }) else {
                    stop("unknown person \(n)", unknown: true)
                }
                return Look(person: w.body, who: w)
            case "scanbald":
                var l = Look.zelie
                var w = Crowd.zelie
                w.name = String(n)
                w.style = .bald
                w.outfit.removeAll { $0.kind == .scarf }
                l.who = w
                return l
            default:
                if let i = Int(n) {
                    guard g.looks.indices.contains(i) else { stop("unknown look \(n)", unknown: true) }
                    return g.looks[i]
                }
                if let w = Crowd.everyone.first(where: { $0.name == String(n) }) {
                    var l = Look()
                    l.person = w.body
                    l.who = w
                    return l
                }
                var l = Look()
                let f = n.split(separator: ":").map(String.init)
                guard let body = f.first, Scans.shared?.info(body) != nil else { stop("unknown scan \(n)", unknown: true) }
                l.person = body
                if f.count > 1, var w = l.persona {
                    w.name = String(n)
                    w.dye[0] = nil
                    guard let style = Hair.Style.allCases.first(where: { "\($0)" == f[1] }) else {
                        stop("unknown hairstyle \(f[1])", unknown: true)
                    }
                    w.style = style
                    if f.count > 2 { w.beard = Float(f[2]) ?? 0 }
                    if f.count > 3 { w.outfit = dressed(f[3]) }
                    l.who = w
                }
                return l
            }
        }
    }

    /// one person several times side by side, everyone in another stance: `poses zelie;sun,dusk;back,front;loose,hand on hip,arms crossed`; `walk` and `run` too. Several people take the stances in turn
    static func poses(_ a: String) {
        let f = a.split(separator: ";").map(String.init), who = cast(f.first ?? "zelie"),
            ls = f.count > 1 ? f[1].split(separator: ",").map(String.init) : ["sun"],
            vs = f.count > 2 ? f[2].split(separator: ",").map(String.init) : ["back"],
            st =
                f.count > 3
                ? f[3].split(separator: ",").map(String.init) : ["loose", "hand on hip", "arms crossed", "hands in front", "hands behind"],
            n = max(st.count, who.count)
        begin()
        g.missions.lines = []
        noHud = true
        put(stand, 0)
        let h: Float = .pi * 1.25, fs = row((0..<n).map { who[$0 % who.count] }, at: stand, facing: h, gap: 0.86),
            c = v3(stand, City.ground(stand) + g.curbHeight(stand))
        for l in ls {
            light(l)
            sim(0.3)
            for v in vs {
                let turn: Float = ["quarter": 0.8, "side": 1.5, "left": -1.5, "back": .pi, "behind": 2.4][v] ?? 0
                for (i, q) in fs.enumerated() {
                    let s = st[i % st.count]
                    q.node.simdOrientation = simd_quatf(angle: h - turn, axis: V3(0, 1, 0))
                    q.scan?.settle()
                    Stand.only = s
                    if s != "walk" && s != "run" { q.apply(.idle(0), 1 / 60) }
                }
                Stand.only = nil
                var ph = [Float](repeating: 0, count: n)
                for z in 0..<100 {
                    g.time += 1 / 60
                    for (i, q) in fs.enumerated() {
                        let s = st[i % st.count], sp: Float = s == "walk" ? 1.35 : (s == "run" ? 3.4 : 0)
                        ph[i] += Pose.cadence(sp) / 60
                        q.speed = sp
                        q.apply(sp > 0 ? .move(ph[i] + Float(i), 0, Pose.amp(sp)) : .idle(Float(z) / 60), 1 / 60)
                    }
                }
                let w = max(Float(n) / 6, 0.4)
                aim(c + v3(headingVec(h), 0) * (4.9 * w + 0.6) + V3(0, 1.6, 0), c + V3(0, 0.98, 0), 38)
                shot("p_\(l)_\(v)", 30)
            }
        }
        for q in fs { q.node.removeFromParentNode() }
    }
    /// the game as it is played: she walks, runs and stops under the player's own keys, seen through the game's own camera: `play sun,dusk,nightrain;walk,run,stop,stand`
    static func play(_ a: String) {
        let f = a.split(separator: ";").map(String.init), ls = f.first.map { $0.split(separator: ",").map(String.init) } ?? ["sun"],
            ws = f.count > 1 ? f[1].split(separator: ",").map(String.init) : ["walk", "run", "stand"]
        begin()
        g.missions.lines = []
        noHud = true
        requireNames(ws, ["walk", "run", "stop", "stand"])
        for l in ls {
            light(l)
            g.player.fig.node.isHidden = false
            put(g.walkSpot(V2(-24, 124.2)), -.pi / 2)
            g.pitch = 0.10
            sim(3)
            for w in ws {
                switch w {
                case "walk":
                    sim(1.4, [13])
                    g.input.key(13, true)
                    sim(0.05)
                    shot("g_\(l)_walk", 20)
                    sim(0.25)
                    shot("g_\(l)_walk2", 20)
                    g.input.clear()
                case "run":
                    g.input.shift = true
                    g.input.key(13, true)
                    sim(1.3)
                    shot("g_\(l)_run", 20)
                    sim(0.17)
                    shot("g_\(l)_run2", 20)
                case "stop":
                    g.input.clear()
                    sim(0.4)
                    shot("g_\(l)_stop")
                default:
                    g.input.clear()
                    sim(4)
                    shot("g_\(l)_\(w)")
                }
            }
            g.input.clear()
        }
    }
    /// a few sets of clothes for tests
    static func dressed(_ s: String) -> [Wear] {
        s.split(separator: "+").compactMap { n in
            switch n {
            case "coat": return Wear(kind: .coat, col: V3(0.30, 0.19, 0.10), weave: 0, len: 0.6)
            case "coatopen": return Wear(kind: .coat, col: V3(0.05, 0.055, 0.075), weave: 8, len: 0.7, open: 0.5)
            case "puffer": return Wear(kind: .puffer, col: V3(0.10, 0.02, 0.03), weave: 4, len: 0.3)
            case "denim": return Wear(kind: .jacket, col: V3(0.05, 0.085, 0.16), weave: 1, len: 0.4, open: 0.5)
            case "leather": return Wear(kind: .jacket, col: V3(0.02, 0.018, 0.018), weave: 5, len: 0.4, open: 0.4)
            case "knit": return Wear(kind: .knit, col: V3(0.45, 0.40, 0.32), weave: 3, len: 0.5)
            case "skirt": return Wear(kind: .skirt, col: V3(0.18, 0.03, 0.04), weave: 9, len: 0.4)
            case "midi": return Wear(kind: .skirt, col: V3(0.04, 0.09, 0.07), weave: 13, len: 0.8, open: 0.6)
            case "scarf": return Wear(kind: .scarf, col: V3(0.04, 0.16, 0.13), weave: 3, open: 0.6)
            case "hood": return Wear(kind: .hood, col: V3(0.10, 0.02, 0.03), weave: 4, col2: V3(0.5, 0.42, 0.30))
            case "beret": return Wear(kind: .beret, col: V3(0.02, 0.02, 0.025), weave: 0)
            case "cap": return Wear(kind: .cap, col: V3(0.03, 0.05, 0.10), weave: 1)
            case "beanie": return Wear(kind: .beanie, col: V3(0.35, 0.12, 0.03), weave: 2)
            case "police": return Wear(kind: .police, col: V3(0.012, 0.017, 0.042), weave: 10)
            case "glasses": return Wear(kind: .glasses, col: V3(0.02, 0.015, 0.012), len: 0.8)
            case "shades": return Wear(kind: .shades, col: V3(0.02, 0.02, 0.02), len: 0.3, col2: V3(0.012, 0.012, 0.014))
            case "phones": return Wear(kind: .phones, col: V3(0.6, 0.6, 0.6))
            case "pack": return Wear(kind: .pack, col: V3(0.05, 0.06, 0.07), weave: 4)
            case "tote": return Wear(kind: .tote, col: V3(0.55, 0.50, 0.40), weave: 10)
            case "cross": return Wear(kind: .cross, col: V3(0.16, 0.06, 0.025), weave: 5)
            default: stop("unknown clothing \(n)", unknown: true)
            }
        }
    }
    // Check the whole camera corridor. A building ray misses trees and street furniture.
    // The nearest free piece wins, up to 100 m away: parked cars and terraces may have taken the usual one. The small map has it
    // on the road, the 6th on the pavement, away from its traffic.
    private static func portraitSite() -> (V2, Float)? {
        func clear(_ centre: V2, _ d: V2) -> Bool {
            for j in -1...9 {
                for i in -3...3 {
                    let p = centre + d * (Float(j) * 0.42) + perp(d) * (Float(i) * 0.42)
                    if g.city.resolve(p, 0.43) != nil { return false }
                }
            }
            return true
        }
        for ring in 0...10 {
            for side in 0..<(ring == 0 ? 1 : 8) {
                let near = stand + headingVec(Float(side) * .pi / 4) * (Float(ring) * 10)
                let (lane, bearing) = g.roadSpot(near), road = City.town == nil ? lane : g.walkSpot(near)
                for offset in [Float(0), 5, -5, 10, -10, 15, -15] {
                    let centre = road + headingVec(bearing) * offset
                    for h in [bearing, bearing + .pi, bearing + .pi / 2, bearing - .pi / 2] where clear(centre, headingVec(h)) {
                        return (centre, h)
                    }
                }
            }
        }
        return nil
    }

    static func moods() {
        portraits("f0,m3;sun;front", expressions: true)
    }

    /// Lists longer than four are split into successive groups with the same lens.
    static func portraits(_ a: String, expressions: Bool = false) {
        let f = a.split(separator: ";", omittingEmptySubsequences: false).map(String.init)
        let who = cast(f.first.flatMap { $0.isEmpty ? nil : $0 } ?? "zelie,0,1,2")
        let ls = f.count > 1 && !f[1].isEmpty ? f[1].split(separator: ",").map(String.init) : ["sun", "shade", "night"]
        let vs = f.count > 2 && !f[2].isEmpty ? f[2].split(separator: ",").map(String.init) : ["front", "quarter", "side"]
        begin()
        g.missions.lines = []
        noHud = true
        put(stand, 0)
        City.town?.arrive(stand, whole: true)
        guard let (site, h) = portraitSite() else { return check(false, "no clear portrait site") }
        let old = (Visage.hold, Stand.only)
        defer { (Visage.hold, Stand.only) = old }
        Visage.hold = 0
        Stand.only = "arms crossed"
        for l in ls {
            light(l)
            sim(0.3)
            for start in stride(from: 0, to: who.count, by: 4) {
                let group = Array(who[start..<min(start + 4, who.count)])
                let gap: Float = expressions ? 0.49 : 0.55
                let fs = row(group, at: site, facing: h, gap: gap)
                defer { for q in fs { q.node.removeFromParentNode() } }
                let width = Float(group.count - 1) * gap + 0.46
                let distance = 0.74 + width * 1.27
                let focus = v3(site, City.ground(site) + g.curbHeight(site) + 1.58)
                let eye = focus + v3(headingVec(h), 0) * distance
                let height = max(0.44, width * Float(tall) / Float(big))
                aim(eye, focus, 2 * atan(height * 0.5 / distance) * 180 / .pi)
                act(fs, 2)
                for (i, q) in fs.enumerated() {
                    guard let body = q.scan, let k = body.rig.index("Bip01 LEye") else { continue }
                    let rig = body.rig, y = rig.pivot[k]
                    let pt = rig.palette[rig.head] * V4(0, y.y, y.z, 1)
                    q.node.simdPosition.y = focus.y + 0.025 - pt.y * q.tall
                    let x = gap * (Float(i) - Float(fs.count - 1) * 0.5)
                    q.node.simdOrientation = simd_quatf(angle: h - atan2(x, distance), axis: V3(0, 1, 0))
                }
                if expressions {
                    for mood in Expression.allCases {
                        for q in fs { q.scan?.face?.portrait = mood }
                        act(fs, look: mood == .phone ? nil : eye, 1.6)
                        shot("moods_\(mood.rawValue)", 36)
                    }
                } else {
                    let tag = who.count > 4 ? "\(start / 4)_" : ""
                    let front = fs.map { $0.node.simdOrientation }
                    for v in vs {
                        let turn: Float = ["quarter": 0.7, "side": 1.45, "left": -0.7, "back": .pi][v] ?? 0
                        for (q, facing) in zip(fs, front) {
                            q.node.simdOrientation = facing * simd_quatf(angle: -turn, axis: V3(0, 1, 0))
                        }
                        shot("f_\(tag)\(l)_\(v)", 36)
                    }
                }
            }
        }
    }

    /// `who;light;view,view;body or metres` : one face at a time, seen from a little over a metre away or from the distance given. The camera goes by where the head really points; BLINK holds the lids (0 open, 1 shut), FOV sets the lens; the views half, shut and say close the lids or open the mouth
    /// several such lists with | between them are drawn in one go, their pictures numbered 0n_, 1n_ and so on; a fifth part sets the lens, and "heads" in the place of a list does the checks
    static func faces(_ a: String) {
        let l = a.split(separator: "|").map(String.init)
        begin()
        for (i, q) in l.enumerated() {
            if q == "heads" {
                heads()
                if let c = Cast.shared { hairCheck(c) }
                greys()
            } else {
                faces(q, l.count > 1 ? "\(i)" : "")
            }
        }
    }
    private static func faces(_ a: String, _ tag: String) {
        let f = a.split(separator: ";", omittingEmptySubsequences: false).map(String.init), who = cast(f.first ?? "zelie"),
            ls = f.count > 1 && !f[1].isEmpty ? f[1].split(separator: ",").map(String.init) : ["sun"],
            vs = f.count > 2 && !f[2].isEmpty ? f[2].split(separator: ",").map(String.init) : ["quarter"],
            body = f.count > 3 && f[3] == "body", far = f.count > 3 ? Float(f[3]) ?? 1.25 : 1.25
        func env(_ n: String) -> Float? { ProcessInfo.processInfo.environment[n].flatMap { Float($0) } }
        Visage.hold = env("BLINK") ?? 0
        Visage.say = env("MOUTH")
        defer {
            Visage.hold = nil
            Visage.say = nil
        }
        g.missions.lines = []
        noHud = true
        put(stand, 0)
        let c = v3(stand, City.ground(stand) + g.curbHeight(stand)), facing = env("FACING").map { $0 * .pi / 180 }
        for l in ls {
            light(l == "front" ? "sun" : l)
            sim(0.3)
            // The renderer normally updates the sun only after we have placed the camera.
            if l == "front" { g.sky.weather(wet: g.wet, rain: g.rain) }
            let h = facing ?? (l == "front" ? atan2(g.sky.sunDir.x, g.sky.sunDir.z) : .pi * 1.25), to = v3(headingVec(h), 0)
            for (i, q) in who.enumerated() {
                let fs = row([q], at: stand, facing: h, gap: 1), n = fs[0].node
                Visage.eye = c + to * far + V3(0, 1.6, 0)
                act(fs, env("WAIT") ?? 2)
                /// middle between the eyes, and which way the face points, as the bones stand now
                func head() -> (V3, V3) {
                    guard let b = fs[0].scan, let k = b.rig.index("Bip01 Head"), let e = b.rig.index("Bip01 LEye") else {
                        return (c + V3(0, 1.6, 0), n.simdOrientation.act(V3(0, 0, 1)))
                    }
                    let m = b.rig.palette[k], y = b.rig.pivot[e], p = m * V4(0, y.y, y.z, 1), z = m.columns.2
                    return (
                        n.simdPosition + n.simdOrientation.act(V3(p.x, p.y, p.z) * fs[0].tall),
                        simd_normalize(n.simdOrientation.act(V3(z.x, z.y, z.z)))
                    )
                }
                let turns: [String: Float] = [
                    "front": 0, "quarter": 0.7, "side": 1.45, "left": -0.7, "back": Float.pi, "behind": 2.4, "top": Float.pi, "say": 0.3,
                    "murmur": 0.3, "crown": Float.pi
                ]
                let d0 = head().1, own = atan2(d0.x, d0.z) - h
                for v in vs {
                    let lid: Float? = ["half": 0.5, "shut": 1][v], say: Float? = ["say": 1, "murmur": 0.16][v]
                    if lid != nil || say != nil {
                        Visage.hold = lid ?? 0
                        Visage.say = say
                        act(fs, 0.25)
                    }
                    defer {
                        if lid != nil || say != nil {
                            Visage.hold = env("BLINK") ?? 0
                            Visage.say = env("MOUTH")
                            act(fs, 0.25)
                        }
                    }
                    n.simdOrientation = simd_quatf(angle: h - (turns[v] ?? 0) - own, axis: V3(0, 1, 0))
                    let e = head().0
                    if env("LOOK") != nil && !body {
                        fs[0].scan?.settle()
                        lens = e + to * far + V3(0, 0.02, 0)
                        act(fs, 1)
                        lens = nil
                    }
                    if f.count > 3 && f[3] == "feet" {
                        aim(c + to * 1.5 + V3(0, 0.75, 0), c + V3(0, 0.12, 0), 24)
                    } else if f.count > 3 && f[3] == "hand" {
                        aim(c + to * 1.2 + V3(0, 1.10, 0), c + V3(0, 0.92, 0), 32)
                    } else if f.count > 3 && f[3] == "chest" {
                        aim(c + to * 1.7 + V3(0, 1.45, 0), c + V3(0, 1.18, 0), 26)
                    } else if body {
                        aim(c + to * 3.6 + V3(0, 1.45, 0), c + V3(0, 0.90, 0), 32)
                    } else {
                        aim(
                            e + to * far + V3(0, v == "top" ? 0.55 * far : 0.02, 0),
                            e - V3(0, v == "top" ? 0 : 0.045, 0) - to * (v == "back" ? -0.07 : 0.07),
                            f.count > 4 ? Float(f[4]) ?? 17 : env("FOV") ?? 17)
                    }
                    shot("\(tag)n_\(l)_\(i)_\(v)", 36)
                }
                n.removeFromParentNode()
            }
        }
    }

    /// twelve passers-by in two rows, whole figures, at street distance: `first;light,light[;front|side|back|quarter[;scene[;seconds]]]`; a list of names instead of a number shows those. No stance may be seen more than twice
    static func lineup(_ a: String) {
        begin()
        g.missions.lines = []
        noHud = true
        put(stand, 0)
        let h: Float = .pi * 1.25, f = a.split(separator: ";", omittingEmptySubsequences: false).map(String.init),
            first = f.first.flatMap { Int($0) } ?? 0, named = f.first.map { $0.contains(",") || Int($0) == nil ? cast($0) : [] } ?? [],
            ls = f.count > 1 && !f[1].isEmpty ? f[1].split(separator: ",").map(String.init) : ["sun"],
            view = f.count > 2 && !f[2].isEmpty ? f[2].split(separator: "+").map(String.init) : ["front"],
            sc = f.count > 3 && !f[3].isEmpty ? f[3].split(separator: ",").map(String.init) : [],
            secs = f.count > 4 ? Float(f[4]) ?? 2.5 : 2.5
        var seen: [String: Int] = [:]
        for l in ls {
            light(l)
            sim(0.3)
            for k in 0..<(named.isEmpty ? 2 : max(1, (named.count + 5) / 6)) {
                let who =
                    named.isEmpty
                    ? (0..<6).map { g.looks[(first + k * 6 + $0) % g.looks.count] } : Array(named[(k * 6)..<min(k * 6 + 6, named.count)])
                let fs = row(who, at: stand, facing: h, gap: 0.78)
                for (i, q) in fs.enumerated() where !sc.isEmpty { q.scene = sc[(k * 6 + i) % sc.count] }
                act(fs, secs)
                if l == ls[0] { for q in fs { seen[q.scan?.stance ?? "", default: 0] += 1 } }
                let c = v3(stand, City.ground(stand) + g.curbHeight(stand)), w = max(Float(fs.count) / 6, 0.45)
                for v in view {
                    let turn: Float = ["quarter": 0.8, "side": 1.5, "left": -1.5, "back": .pi][v] ?? 0
                    if turn != 0 {
                        for q in fs {
                            q.node.simdOrientation = simd_quatf(angle: h - turn, axis: V3(0, 1, 0))
                            q.scan?.settle()
                        }
                        act(fs, 0.5)
                    }
                    aim(c + v3(headingVec(h), 0) * (4.6 * w + (w < 1 ? 1.0 : 0)) + V3(0, 1.6, 0), c + V3(0, 0.93, 0), 38)
                    shot("l_\(l)_\(k)" + (v == "front" ? "" : "_\(v)"), 36)
                    if turn != 0 {
                        for q in fs {
                            q.node.simdOrientation = simd_quatf(angle: h, axis: V3(0, 1, 0))
                            q.scan?.settle()
                        }
                        act(fs, 0.3)
                    }
                }
                for q in fs { q.node.removeFromParentNode() }
            }
        }
        if sc.isEmpty && named.isEmpty {
            check(
                seen.values.max() ?? 9 <= 2,
                "no stance more than twice among twelve: "
                    + seen.sorted { $0.value > $1.value }.map { "\($0.key) \($0.value)" }.joined(separator: ", "))
        }
    }

    /// two people who really talk to each other: are both there, do they face one another, and four pictures half a second apart
    static func pair(_ a: String) {
        begin()
        g.missions.lines = []
        noHud = true
        light(a.isEmpty ? "after" : a)
        let all = g.city.spots.indices.filter { !g.indoors($0) && g.city.spots[$0].scene == "talk" && ($0 &* 7919 &+ 13) % 100 < 80 }.sorted
        { dist(g.city.spots[$0].p, stand) < dist(g.city.spots[$1].p, stand) }
        var both = 0, alone = 0, facing = 0
        for i in all.prefix(6) {
            let s = g.city.spots[i], t = g.city.spots[i + 1], m = (s.p + t.p) / 2
            g.fresh = true
            put(m + perp(headingVec(s.h)) * 7, s.h)
            g.fresh = false
            sim(1.5)
            let A = g.peds.first { $0.spot == i }, B = g.peds.first { $0.spot == i + 1 }
            if let A = A, let B = B {
                both += 1
                if simd_dot(headingVec(A.heading), norm(B.pos - A.pos)) > 0.8 && simd_dot(headingVec(B.heading), norm(A.pos - B.pos)) > 0.8
                {
                    facing += 1
                }
            } else if A != nil || B != nil {
                alone += 1
            }
            if both <= 2, A != nil, B != nil {
                let u = perp(headingVec(s.h)), f = g.city.raycast(m, m + u * 3) > 0.99 ? u : -u, e = m + f * 2.6
                for z in g.peds where z.spot < 0 && dist(z.pos, m) < 5 { g.removePed(z) }
                g.peds.removeAll { $0.removed }
                for k in 0..<4 {
                    sim(0.5)
                    aim(v3(e, City.ground(e) + 1.65), v3(m, City.ground(m) + 1.35), 40)
                    shot("t\(both - 1)_\(k)", 24)
                }
            }
        }
        check(alone == 0, "nobody talks alone (\(both) pairs, \(alone) alone)")
        check(facing == both && both > 0, "talkers face each other (\(facing) of \(both))")
    }

    /// consecutive frames of one person: `who;walk|turn|talk|stop|start;every nth frame;how many;metres a second;side|front|back|quarter`
    static func strip(_ a: String) {
        let f = a.split(separator: ";").map(String.init), who = cast(f.first ?? "zelie"), what = f.count > 1 ? f[1] : "walk",
            nth = f.count > 2 ? Int(f[2]) ?? 4 : 4, n = f.count > 3 ? Int(f[3]) ?? 8 : 8,
            pace: Float = f.count > 4 ? Float(f[4]) ?? 1.3 : 1.3,
            view: Float = ["side": 1.2, "front": 0.15, "back": 2.9, "quarter": 0.6][f.count > 5 ? f[5] : "side"] ?? 1.2
        requireNames([what], ["walk", "run", "talk", "turn", "stop", "start"])
        if f.count > 5 { requireNames([f[5]], ["side", "front", "back", "quarter"]) }
        guard n > 0, nth > 0 else { stop("strip needs a positive count and interval") }
        begin()
        g.missions.lines = []
        noHud = true
        put(stand, 0)
        light("sun")
        sim(0.3)
        let h: Float = .pi * 1.25, fs = row(Array(who.prefix(1)), at: stand, facing: h, gap: 1, scene: what == "talk" ? "talk" : nil)
        guard let q = fs.first else { return check(false, "no person for strip") }
        var p = stand, a = h, t: Float = 0, ph: Float = 0
        act(fs, 2)
        let w = big, hh = big * 5 / 8
        r.resize(w, hh, sharp)
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: hh, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]
        d.storageMode = .private
        let x = r.dev.makeTexture(descriptor: d)!
        for i in 0..<(30 + nth * n) {
            autoreleasepool {
                let dt: Float = 1 / 60
                t += dt
                g.time += dt
                var sp: Float = what == "talk" ? 0 : pace
                if what == "turn" { a += dt * 1.6 }
                if what == "stop" { sp = pace * smooth(0.9, 0.5, t) }
                if what == "start" { sp = pace * smooth(0.55, 0.95, t) }
                p += headingVec(a) * sp * dt
                ph += dt * Pose.cadence(sp)
                q.speed = sp
                q.node.simdPosition = v3(p, City.ground(p) + g.curbHeight(p))
                q.node.simdOrientation = simd_quatf(angle: a, axis: V3(0, 1, 0))
                q.apply(sp > 0.2 ? .move(ph, 0, Pose.amp(sp)) : .idle(t), dt)
                let c = v3(p, City.ground(p) + g.curbHeight(p))
                g.scene.cam.pos =
                    what == "talk"
                    ? c + v3(headingVec(h + 0.4), 0) * 1.5 + V3(0, 1.62, 0) : c + v3(headingVec(h + view), 0) * 3.4 + V3(0, 1.4, 0)
                g.scene.cam.look = c + V3(0, what == "talk" ? 1.5 : 0.95, 0)
                g.scene.cam.fieldOfView = what == "talk" ? 30 : 40
                g.camPos = g.scene.cam.pos
                Visage.eye = g.camPos
                g.atmosphere(0)
                if i >= 30 && (i - 30) % nth == 0 {
                    r.save(g.scene, time: g.time, hud: nil, to: out + "/s_\((i - 30) / nth).jpg", frames: 1)
                } else {
                    r.render(g.scene, time: g.time, dt: dt, hud: nil, target: x)
                }
            }
        }
        q.node.removeFromParentNode()
    }

    /// six people who stand one to three metres from the eye, as in a conversation; gives what has to happen after every step of the game
    static var guests: [Figure] = []
    static func company() -> () -> Void {
        for q in guests { q.node.removeFromParentNode() }
        let h: Float = .pi * 1.25, who = cast("zelie,f0,m2,m7,f4,m9"), fs = row(who, at: stand, facing: h, gap: 0.6), to = headingVec(h),
            side = perp(to),
            spots: [V2] = [V2(-0.30, 0), V2(0.34, 0.25), V2(-0.95, 0.55), V2(0.02, 0.95), V2(0.95, 0.95), V2(-0.62, 1.45)],
            y = City.ground(stand) + g.curbHeight(stand)
        var t: Float = 0
        for (i, f) in fs.enumerated() {
            let p = stand + side * spots[i].x - to * spots[i].y
            f.node.simdPosition = v3(p, City.ground(p) + g.curbHeight(p))
            if i == 1 || i == 4 { f.node.simdOrientation = simd_quatf(angle: h + 2.6, axis: V3(0, 1, 0)) }
        }
        guests = fs
        let e = v3(stand + to * 1.15, y + 1.62), l = v3(stand - to * 0.6, y + 1.52)
        return {
            t += 1 / 60
            for (i, f) in fs.enumerated() { f.apply(.idle(t + Float(i) * 3), 1 / 60) }
            g.player.fig.node.isHidden = true
            g.scene.cam.pos = e
            g.scene.cam.look = l
            g.scene.cam.fieldOfView = 45
            g.camPos = e
            Visage.eye = e
        }
    }

    /// the picture as numbers, 0...1, row by row
    static func grab(_ w: Int, _ frames: Int = 30) -> [V3] {
        let h = w * 5 / 8, d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]
        d.storageMode = .shared
        let x = r.dev.makeTexture(descriptor: d)!
        r.resize(w, h, 1)
        for i in 0..<frames {
            autoreleasepool { r.render(g.scene, time: g.time, dt: i < 10 ? 0.4 : 1 / 60, hud: nil, target: x, wait: i == frames - 1) }
        }
        var px = [UInt8](repeating: 0, count: w * h * 4)
        x.getBytes(&px, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        return (0..<(w * h)).map { V3(Float(px[$0 * 4 + 2]), Float(px[$0 * 4 + 1]), Float(px[$0 * 4])) / 255 }
    }
    /// white hair is white on the screen, from behind and on the chin: the same person is drawn with and without grey, and what differs is the hair. Leaves the street empty, so it comes last
    static func greys() {
        g.missions.lines = []
        noHud = true
        put(stand, 0)
        light("shade")
        sim(0.3)
        let h: Float = .pi * 1.25, c = v3(stand, City.ground(stand) + g.curbHeight(stand)), to = v3(headingVec(h), 0)
        for (w, back) in [
            (Crowd.vesper, true), (Crowd.gustave, false),
            (Crowd.everyone.filter { $0.grey > 0.8 && ![.bald, .scan].contains($0.style) }.max { $0.grey < $1.grey } ?? Crowd.baron, true)
        ] {
            var pics: [[V3]] = []
            // 0 as the person is, 1 without grey, 2 without grey once more: the last two must be the same picture, which shows how much the measure itself wavers
            let t0 = g.time, born = Body.count, was = Stand.only
            Stand.only = "arms crossed" /* else it depends on what the others are doing */
            for k in 0..<3 {
                g.time = t0
                Body.count = 40 /* the number of a body decides how it stands and where it looks: the same for all three */
                var p = w
                p.outfit.removeAll { [.beret, .cap, .beanie, .hood, .scarf].contains($0.kind) }
                p.name = w.name + ["~bare", "~young", "~young again"][k]
                if k > 0 { p.grey = 0 }
                var l = Look()
                l.person = p.body
                l.who = p
                let fs = row([l], at: stand, facing: h + (back ? .pi : 0), gap: 1)
                act(fs, 1)
                aim(c + to * 1.4 + V3(0, 1.60 * fs[0].tall, 0), c + V3(0, (back ? 1.62 : 1.50) * fs[0].tall, 0), 17)
                pics.append(grab(400))
                for f in fs { f.node.removeFromParentNode() }
            }
            Body.count = born + 3
            Stand.only = was
            func lum(_ q: V3) -> Float { simd_dot(q, V3(0.2126, 0.7152, 0.0722)) }
            func lighter(_ a: [V3], _ b: [V3]) -> Float {
                Float(
                    a.indices.reduce(0) {
                        let d = lum(a[$1]) - lum(b[$1])
                        return $0 + (d > 0.08 ? 1 : d < -0.08 ? -1 : 0)
                    }) / Float(a.count)
            }
            let up = pics[0].indices.filter { lum(pics[0][$0]) - lum(pics[1][$0]) > 0.08 },
                a = up.reduce(V3(0, 0, 0)) { $0 + pics[0][$1] } / Float(max(up.count, 1)), share = lighter(pics[0], pics[1]),
                waver = abs(lighter(pics[2], pics[1])),
                same =
                    Set(
                        ["~bare", "~young", "~young again"].map { n in
                            var p = w
                            p.name = w.name + n
                            return Cast.shared?.hair(p)?.outline ?? []
                        }
                    ).count == 1, sat = (max(a.x, a.y, a.z) - min(a.x, a.y, a.z)) / max(a.x, a.y, a.z, 1e-3)
            // to see what else changed
            if waver >= 0.005 {
                for (k, p) in pics.enumerated() {
                    var d = Data("P6 400 250 255\n".utf8)
                    for q in p { for v in [q.x, q.y, q.z] { d.append(UInt8(clampf(v, 0, 1) * 255)) } }
                    try? d.write(to: URL(fileURLWithPath: out + "/white \(w.name) \(k).ppm"))
                }
            }
            check(
                same && share > (back ? 0.05 : 0.03) && share > waver * 4 && waver < 0.005 && sat < 0.35,
                String(
                    format:
                        "white hair looks white on %@: %.1f %% of the picture lighter than without (the same person twice: %.2f %%, the same hair: %@), brightness %.2f there, colour %.2f",
                    w.name, share * 100, waver * 100, same ? "yes" : "no", lum(a), sat))
        }
        // a beard is made of strands close by and carried by the skin across a street, and one sees as much of it: the same man with and without, the head as large in both pictures
        func free(_ a: Float) -> Bool {
            for e in [Float(-0.03), 0, 0.03] {
                let to: V2 = stand + headingVec(a + e) * 22
                if g.city.raycast(stand, to) < 1 { return false }
            }
            return true
        }
        var way: Float = h
        for k in 0..<32 {
            let a: Float = h + Float(k) * .pi / 16
            if free(a) {
                way = a
                break
            }
        }
        let from = v3(headingVec(way), 0)
        for w in Crowd.everyone.filter({ $0.beard >= 0.5 && $0.grey < 0.2 }).prefix(3) {
            let born = Body.count, was = Stand.only, t0 = g.time
            Stand.only = "arms crossed"
            func seen(_ m: Float) -> (Float, Float) {
                var pics: [[V3]] = []
                for k in 0..<3 {
                    g.time = t0
                    Body.count = 40
                    var p = w
                    p.outfit.removeAll { [.beret, .cap, .beanie, .hood, .scarf].contains($0.kind) }
                    p.name = w.name + ["~beard", "~shaven", "~shaven again"][k]
                    if k > 0 { p.beard = 0 }
                    var l = Look()
                    l.person = p.body
                    l.who = p
                    let fs = row([l], at: stand, facing: way, gap: 1)
                    act(fs, 1)
                    aim(c + from * m + V3(0, 1.56 * fs[0].tall, 0), c + V3(0, 1.50 * fs[0].tall, 0), 2 * atan(0.21 / m) * 180 / .pi)
                    pics.append(grab(400))
                    for f in fs { f.node.removeFromParentNode() }
                }
                func darker(_ a: [V3], _ b: [V3]) -> Float {
                    var n = 0
                    for y in 50..<110 {
                        for x in 150..<250 {
                            let d = simd_dot(b[y * 400 + x] - a[y * 400 + x], V3(0.2126, 0.7152, 0.0722))
                            n += d > 0.035 ? 1 : d < -0.035 ? -1 : 0
                        }
                    }
                    return Float(n) / 6000 /* the lower half of the face */
                }
                let o = (darker(pics[0], pics[1]), abs(darker(pics[2], pics[1])))
                if o.0 <= 0.10 {
                    var d = Data("P6 400 250 255\n".utf8)
                    for q in pics[0] { for v in [q.x, q.y, q.z] { d.append(UInt8(clampf(v, 0, 1) * 255)) } }
                    try? d.write(to: URL(fileURLWithPath: out + "/beard \(w.name) \(Int(m)).ppm"))
                }
                return o
            }
            let near = seen(3), far = seen(10)
            Body.count = born + 3
            Stand.only = was
            check(
                near.0 > 0.10 && far.0 > near.0 * 0.6 && far.0 > far.1 * 4,
                String(
                    format:
                        "the beard of %@ is as plain across the street as close by: %.0f %% of the lower face darker than shaven at 3 m, %.0f %% at 10 m (wavers by %.1f %%)",
                    w.name, near.0 * 100, far.0 * 100, far.1 * 100))
        }
    }
    /// hair of everybody: beards still there across a street, nothing over the forehead, nobody with the same head of hair as somebody else
    static func manes(_ c: Cast) {
        let all = Crowd.everyone + [Crowd.zelie, Crowd.baron, Crowd.gustave, Crowd.vesper, Crowd.goon, Crowd.cop]
        c.prepare(all)
        let hair = all.map { ($0, c.hair($0)) }
        var thin: [String] = [], bearded = 0
        for (w, h) in hair where w.beard >= 0.3 {
            bearded += 1
            for (m, least) in [(Float(3), Float(0.70)), (5, 0.38)] {  // further off the skin carries them: see greys()
                let b = h?.batches.first { $0.kind == .beard }, p = b.flatMap { HairGeo.plan($0, m) },
                    left = p.map { Float($0.n) / Float(b!.cards) } ?? 0, cover = p.map { Float($0.n) * $0.wide / Float(b!.cards) } ?? 0
                if left < least || cover < 0.65 || p!.n < 400 {
                    thin.append(String(format: "%@ at %.0f m: %d hairs", w.name, m, p?.n ?? 0))
                }
            }
        }
        check(bearded > 5 && thin.isEmpty, "beards are made of strands at 3 and 5 m (\(bearded) men) " + thin.joined(separator: ", "))
        let over = hair.filter { ($0.1?.astray ?? 0) > 0 }
        check(over.isEmpty, "no hair hangs over a forehead " + over.map { "\($0.0.name): \($0.1!.astray)" }.joined(separator: ", "))
        let pale = Crowd.everyone.filter { $0.skin.x > 0.5 && [.afro, .afroShort, .locs].contains($0.style) }
        check(pale.isEmpty, "coils and locs only where they grow " + pale.map(\.name).joined(separator: ", "))
        // the outline alone, and only between people with the same cut: colour, or another cut, must not hide that two heads were grown alike. Buns lie on the skull, so they are left out. In centimetres: 0.98 is the closest pair, two bobs inside scarves; heads grown from one seed come to 0.18
        let long: [Hair.Style] = [.bob, .long, .wavy, .curly, .tail, .afro, .locs]
        var list: [(Float, String)] = []
        for i in 0..<48 {
            for j in 0..<i {
                let a = hair[i], b = hair[j]
                if a.0.style != b.0.style || a.0.female != b.0.female || !long.contains(a.0.style) { continue }
                guard let x = a.1?.outline, let y = b.1?.outline else { continue }
                var d: Float = 0
                for k in x.indices { d += (x[k] - y[k]) * (x[k] - y[k]) }
                list.append(((d / Float(x.count)).squareRoot(), "\(a.0.name) and \(b.0.name) (\(a.0.style))"))
            }
        }
        list.sort { $0.0 < $1.0 }
        let mid = list.isEmpty ? 0 : list[list.count / 2].0
        var f: UInt64 = 0
        for (_, h) in hair { for v in h?.outline ?? [] { f = (f ^ UInt64(v.bitPattern)) &* 1099511628211 } }
        log("mark of all hair: \(f)")  // must be the same number at every start
        log("hair outlines, same cut: " + list.map { String(format: "%@ %.2f", $0.1, $0.0) }.joined(separator: ", "))
        check(
            list.count > 5 && (list.first?.0 ?? 0) > 0.6,
            String(
                format: "nobody has the same hair as somebody with the same cut (closest: %@ %.2f, middle %.2f of %d pairs)",
                list.first?.1 ?? "", list.first?.0 ?? 0, mid, list.count))
    }
}

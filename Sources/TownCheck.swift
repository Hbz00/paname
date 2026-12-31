import Metal
import simd
import Foundation
import QuartzCore

/// More tests of the large town: a saved game opened through the title, the mark on the map, the edge of the town, far squares against near ones, what the memory is used for.
extension SelfTest {
    /// how much of the town is really there round a place: squares, front pieces, and what is under the feet
    static func there(_ t: Town, _ p: V2, _ r: Float = 300) -> (squares: (Int, Int), fronts: (Int, Int), feet: Bool, text: String) {
        var n = [(0, 0), (0, 0)]
        for (i, l) in t.loader.layers.enumerated() where i < 2 {
            let s = l.size, m = Int(r / Float(s)) + 1, cx = Int((Double(p.x) / s).rounded(.down)),
                cz = Int((Double(p.y) / s).rounded(.down))
            for z in (cz - m)...(cz + m) {
                for x in (cx - m)...(cx + m) {
                    let k = Loader.Key(layer: i, x: x, z: z)
                    if !t.loader.exists(x, z, s) || t.loader.away(k, Double(p.x), Double(p.y)) > Double(r) { continue }
                    n[i].1 += 1
                    if t.loader.pieces[k]?.state == .shown { n[i].0 += 1 }
                }
            }
        }
        let g = t.what(p)
        return (
            n[0], n[1], g != nil,
            "squares within \(Int(r)) m: \(n[0].0) of \(n[0].1), front pieces \(n[1].0) of \(n[1].1), under the feet: \(g.map { "\($0)" } ?? "NOTHING")"
        )
    }

    /// the scenes of this file; false when `what` is none of them
    static func townMore(_ t: Town, _ what: String) -> Bool {
        let P = what.split(separator: ":").map(String.init)
        if play(t, P) { return true }
        switch P.first ?? "" {
        case "jobs": townJobs(t)
        case "story": storyPlay(t, P)
        case "places": storyPlaces(t, P.count > 1 ? P[1] : "")
        case "counters":
            begin()
            bare()
            g.fixedRain = 0
            if let jobs = g.errands { checkArrivals(t, jobs) } else { check(false, "Deliveries are there") }
        case "garden": garden(t)
        case "bins": townBins(t)
        case "menu": title(t)
        case "look": looks(t, P.count > 1 ? P[1].split(separator: ",").map(String.init) : [])
        case "gps": marks(t)
        case "edge": border(t)
        case "roam": roam(t, P)
        case "lit": lit(t)
        case "pair": pairs(t)
        case "ahead": ahead(t)
        case "memory": budget(t)
        case "drives": drives(t, P)
        case "fronts": close(t)
        case "profile": profile(t, P)
        default: return false
        }
        return true
    }

    /// Where one walks without a lamp within 35 metres, street by street
    static func lit(_ t: Town) {
        guard let w = t.walk else { return check(false, "pavements loaded") }
        func open(_ p: V2) -> Bool { t.ashore(p) && t.rim?.outline?.contains(p) != false }
        var dark: [String: (Float, V2)] = [:], all: Float = 0, none: Float = 0
        for i in w.p.indices {
            for x in w.at[i] where x.kind == 0 && x.to > i && open(w.p[i]) && open(w.p[x.to]) {
                let c = (w.p[i] + w.p[x.to]) / 2, long = dist(w.p[i], w.p[x.to])
                all += long
                let near = (-1...1).contains { a in
                    (-1...1).contains { b in
                        (g.city.lampGrid[City.key(c + V2(Float(a), Float(b)) * 40, 40)] ?? []).contains {
                            let l = g.city.lamps[$0]
                            return dist(V2(l.x, l.z), c) < 35
                        }
                    }
                }
                if near { continue }
                none += long
                let name = x.garden ? "garden" : street(t, c)
                dark[name] = ((dark[name]?.0 ?? 0) + long, c)
            }
        }
        for (name, d) in dark.sorted(by: { $0.value.0 > $1.value.0 }).prefix(40) {
            log(String(format: "dark: %4.0f m  %@, around %.0f, %.0f", d.0, name, d.1.x, d.1.y))
        }
        log("\(t.added) street lamps added to those of the city")
        check(none < all * 0.01, String(format: "%.0f of %.0f m of pavement have no lamp within 35 m", none, all))
    }

    /// Pictures from places nobody chose: `roam:<seed>:<how many>:<hour>:<rain>`. Every stretch of pavement has the same chance per metre.
    static func roam(_ t: Town, _ P: [String]) {
        func number(_ i: Int, _ usual: Float) -> Float { P.count > i ? Float(P[i]) ?? usual : usual }
        guard let w = t.walk else { return check(false, "pavements loaded") }
        func open(_ p: V2) -> Bool { t.ashore(p) && t.rim?.outline?.contains(p) != false }
        var ways: [(a: V2, b: V2)] = [], metres: [Float] = [0]
        for i in w.p.indices {
            for x in w.at[i] where x.kind == 0 && x.to > i && open(w.p[i]) && open(w.p[x.to]) {
                ways.append((w.p[i], w.p[x.to]))
                metres.append(metres.last! + dist(w.p[i], w.p[x.to]))
            }
        }
        begin()
        noHud = true
        g.fixedRain = number(4, 0)
        g.sky.hour = number(3, 11)
        g.sky.stale = true
        var random = RNG(UInt64(number(1, 1)) &* 104_729)  // neighbouring seeds would give the same places, one step apart
        for k in 0..<Int(number(2, 12)) {
            let m = random.f() * metres.last!, i = max(0, (metres.firstIndex { $0 >= m } ?? 1) - 1), way = ways[i]
            let share = (m - metres[i]) / max(0.01, metres[i + 1] - metres[i]), along = random.f() < 0.5
            let p = way.a + (way.b - way.a) * share, d = norm(way.b - way.a) * (along ? 1 : -1)
            put(g.walkSpot(p), headingOf(d))
            t.arrive(p, whole: true)
            sim(5)
            g.scene.cut = true
            log(String(format: "roam %d: %.0f, %.0f, heading %.2f, %@", k, p.x, p.y, headingOf(d), street(t, p)))
            shot("roam_\(k)", 30)
        }
    }

    /// a saved game far from the middle: written, opened as at the start of the app, shown behind the title, begun with the return key
    static func title(_ t: Town) {
        noHud = true
        let keep = Game.saveOverride
        Game.saveOverride = URL(fileURLWithPath: out + "/save-title/save.json")
        try? FileManager.default.createDirectory(at: Game.saveURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        defer {
            Game.saveOverride = keep
            g.testing = true
        }
        for (i, (home, away)) in TownPlaces.of(t).homes.enumerated() {
            let tx = target(1280, 800)
            r.resize(1280, 800, sharp)
            t.arrive(away, whole: true)  // wherever one was before, it is far away
            let s = Game.Save(
                money: 4321, mission: 0, x: home.x, y: home.y, hour: 14, ammo: 7, pistol: true, snails: [], kills: 0, stolen: 0, km: 0,
                world: t.file.name, layout: t.file.layout)
            try! JSONEncoder().encode(s).write(to: Game.saveURL)
            g.testing = false
            g.load()
            g.testing = true
            check(
                g.errands?.progress.welcome.finished != false && g.player.money == 4321 && g.player.ammo == 7 && g.player.hasPistol,
                "Legacy saves retain inventory and skip the welcome")
            let w = t.arrive(g.player.pos)
            g.mode = .menu
            g.time = 0
            check(dist(g.player.pos, home) < 1, "the game saved at \(Int(home.x)), \(Int(home.y)) is opened")
            g.tick(1 / 60)
            var h = there(t, g.player.pos)
            log(String(format: "waited %.2f s; first picture of the title: ", w) + h.text)
            check(
                h.squares.0 == h.squares.1 && h.fronts.0 == h.fronts.1,
                "everything round the saved place is there in the first picture of the title")
            let c = g.scene.cam.pos
            check(dist(V2(c.x, c.z), home) < 200, "the title shows the saved place")
            g.scene.cut = true
            shot("title_\(i)_first", 6)
            r.resize(1280, 800, sharp)
            var worst = 1.0
            for k in 0..<240 {
                autoreleasepool {
                    g.tick(1 / 60)
                    r.render(g.scene, time: g.time, dt: 1 / 60, hud: nil, target: tx, wait: true)
                    let q = there(t, g.player.pos)
                    worst = min(worst, Double(q.squares.0) / Double(max(q.squares.1, 1)))
                    if k % 60 == 0 { usleep(2000) }
                }
            }
            check(worst == 1, "nothing goes missing while the title is shown")
            g.input.hit("return")
            let a = CACurrentMediaTime()
            g.tick(1 / 60)
            let ms = (CACurrentMediaTime() - a) * 1000
            g.missions.cooldown = 9999
            h = there(t, g.player.pos)
            log(String(format: "return: %.0f ms, %.0f m from the saved place, ", ms, dist(g.player.pos, home)) + h.text)
            check(
                g.mode == .play && h.squares.0 == h.squares.1 && h.fronts.0 == h.fronts.1 && h.feet
                    && abs(g.player.y - City.ground(g.player.pos)) < 0.4, "the first picture of the game stands in a finished street")
            shot("title_\(i)_play", 6)
            r.resize(1280, 800, sharp)
            var gone = 0
            for _ in 0..<120 {
                autoreleasepool {
                    g.tick(1 / 60)
                    r.render(g.scene, time: g.time, dt: 1 / 60, hud: nil, target: tx, wait: true)
                    if t.what(g.player.pos) == nil { gone += 1 }
                }
            }
            check(
                gone == 0 && abs(g.player.y - City.ground(g.player.pos)) < 0.4,
                String(
                    format: "two seconds later the player stands on the ground (%.2f m above it), %d vehicles and %d people about",
                    g.player.y - City.ground(g.player.pos), g.vehicles.count, g.peds.count))
            check(!t.inside(g.player.pos) && !g.vehicles.contains { t.inside($0.pos) }, "nobody is inside a house")
        }
    }

    /// a click on the large map, the same call as in the window: the way appears while the map is open, along streets, follows the player and goes when one arrives
    static func marks(_ t: Town) {
        begin()
        g.fixedRain = 0
        g.sky.hour = 14
        g.sky.stale = true
        noHud = false
        let f = TownGraph.Finder(t.graph), M = g.missions!
        g.player.hp = 1e6
        func long(_ q: [V2]) -> Float {
            var s: Float = 0
            for k in 1..<max(1, q.count) { s += dist(q[k - 1], q[k]) }
            return s
        }
        /// how far the drawn way strays from the middle of the nearest street, sampled every 5 m; its first and last piece lead to the street
        func stray(_ q: [V2]) -> Float {
            if q.count < 4 { return 0 }
            var w: Float = 0
            for k in 1..<(q.count - 2) {
                let n = max(1, Int(dist(q[k], q[k + 1]) / 5))
                for i in 0...n { w = max(w, t.graph.nearest(mix2(q[k], q[k + 1], Float(i) / Float(n)))?.2 ?? 99) }
            }
            return w
        }
        for (i, w) in TownPlaces.of(t).marks.enumerated() {
            let p = g.walkSpot(t.start)
            put(p, 0.6)
            g.mode = .map
            M.mark(w)
            let mark = M.waypoint!
            if i == 0 { check(M.route.isEmpty, "no line at all before the way is found") }
            var ms = 0
            while M.route.isEmpty && ms < 3000 {
                usleep(5000)
                ms += 5
                g.tick(1 / 60)
            }
            let true1 = f.way(g.player.pos, mark) ?? []
            log(
                String(
                    format:
                        "mark %.0f, %.0f set at %.0f, %.0f: way there after %d ms with the map open, %d points, %.0f m (%.0f m in a straight line), at most %.1f m beside the middle of a street",
                    w.x, w.y, mark.x, mark.y, ms, M.route.count, long(M.route), dist(g.player.pos, mark), stray(M.route)))
            check(ms < 1000 && abs(long(M.route) - long(true1)) < long(true1) * 0.02 + 5, "the map shows the real way within a second")
            check(stray(M.route) < 2.5, "it keeps to the streets")
            check(M.route.count < 3 || dist(M.route.last!, mark) < 1, "it ends at the mark")
            g.hud.update(Float(0.01))
            shot("marks_\(i)_map")
            g.mode = .play
            // along the way at 25 m/s, then a wrong turn
            let track = Track(M.route)
            var worst: Float = 0, empty = 0, s: Float = 0, trail: [V2] = []
            let far = min(track.length - 60, 900)
            t.arrive(p, whole: true)
            while s < far {
                s += 25 / 60
                let q = track.at(s).0
                g.player.pos = q
                g.tick(1 / 60)
                // parked cars on the way push her aside for a moment: the way starts where she was at its last look, four times a second
                trail = trail.suffix(17) + [g.player.pos]
                g.player.pos = q
                usleep(1000)
                if M.route.isEmpty { empty += 1 } else { worst = max(worst, trail.map { dist($0, M.route[0]) }.min()!) }
            }
            check(
                empty == 0 && worst < 2,
                String(
                    format: "it follows the player over %.0f m: begins at most %.1f m from where she just was, %d times none", s, worst,
                    empty))
            check(long(M.route) < track.length - s + 60, String(format: "and gets shorter: %.0f m left", long(M.route)))
            if i == 0 { shot("marks_play") }
            put(g.walkSpot(g.player.pos + V2(140, 140)), 0)
            for _ in 0..<60 {
                g.tick(1 / 60)
                usleep(3000)
            }
            check(
                !M.route.isEmpty && dist(M.route[0], g.player.pos) < 12 && stray(M.route) < 2.5,
                "after a wrong turn there is a new way from where one is")
            put(mark, 0)
            g.player.pos = mark
            for _ in 0..<30 { g.tick(1 / 60) }
            check(M.waypoint == nil && M.route.isEmpty, "arrived: mark and way are gone")
        }
        log(String(format: "%d searches, the longest %.1f ms on its own thread", t.lead.searches, t.lead.slowest))
    }

    /// against the wall on all four sides, running and at full throttle, and what one sees beyond it
    static func border(_ t: Town) {
        begin()
        g.fixedRain = 0
        g.sky.hour = 14
        g.sky.stale = true
        noHud = true
        let (a, b) = t.box
        g.player.hp = 1e6
        func out(_ p: V2) -> Float { max(a.x - p.x, a.y - p.y, p.x - b.x, p.y - b.y) }
        // the real district ends before its last squares do; what lies at their outer edge is the drawn far bank, which nobody reaches
        let m = t.invented ? V2(3300, 3300) : (a + b) * 0.5, m2 = t.invented ? Float(3000) : m.x
        if !t.invented {
            rim(t)
            log(t.summary)
            return
        }
        for (i, (p, h)) in [
            (V2(a.x + 60, m.y), -Float.pi / 2), (V2(m.x, a.y + 60), Float.pi), (V2(b.x - 60, m.y), Float.pi / 2),
            (V2(m2, b.y - 60), Float(0)), (V2(b.x - 60, b.y - 60), Float.pi / 4)
        ].enumerated() {
            let q = t.invented ? g.walkSpot(p) : p
            put(q, h)
            t.arrive(q, whole: i == 4)
            sim(1)
            shot("edge_\(i)_street", 20)
            let near =
                i == 4
                ? q
                : V2(abs(sin(h)) > 0.5 ? (h < 0 ? a.x + 22 : b.x - 22) : q.x, abs(cos(h)) > 0.5 ? (cos(h) < 0 ? a.y + 22 : b.y - 22) : q.y)
            if i < 4 {
                g.player.pos = near
                g.yaw = h
                sim(0.3)
            }
            var far: Float = -999, low: Float = 0
            g.input.shift = true
            sim(
                14, [13],
                each: {
                    far = max(far, out(g.player.pos))
                    low = max(low, abs(g.player.y - City.ground(g.player.pos)))
                    if i < 4 { g.yaw = h }
                })
            g.input.shift = false
            g.player.pos -= headingVec(h) * 5
            sim(0.5)
            g.scene.cut = true
            check(
                far > -2 && far < -TownEdge.thick,
                String(
                    format: "side %d on foot: comes to %.2f m before the edge and no further, at most %.2f m above or below the ground", i,
                    -far, low))
            shot("edge_\(i)_wall", 20)
            put(q, h)
            drop(.sport, q)
            guard let v = g.player.vehicle else {
                check(false, "gets into a car")
                continue
            }
            far = -999
            for w in g.vehicles where w !== v && dist(w.pos, v.pos) < 90 {
                w.node.removeFromParentNode()
                w.mission = false
            }
            g.vehicles.removeAll { $0 !== v && dist($0.pos, v.pos) < 90 }
            let c = V2(min(max(q.x, a.x + 95), b.x - 95), min(max(q.y, a.y + 95), b.y - 95))
            v.pos =
                i == 4
                ? c
                : V2(abs(sin(h)) > 0.5 ? (h < 0 ? a.x + 27 : b.x - 27) : q.x, abs(cos(h)) > 0.5 ? (cos(h) < 0 ? a.y + 27 : b.y - 27) : q.y)
            v.heading = h
            v.land(g.city, g.wet)
            v.vel = headingVec(h) * 40
            sim(
                5, [13],
                each: {
                    far = max(far, out(v.pos))
                    v.health = 100
                    g.player.hp = 1e6
                })
            check(far < 0, String(format: "side %d by car at 40 m/s and full throttle: its middle stays %.2f m inside", i, -far))
            g.exitCar(force: true)
            let e = v3(q, City.ground(q) + 38)
            g.camPos = e
            g.scene.cam.pos = e
            g.scene.cam.look = e + v3(headingVec(h) * 60, -12)
            g.scene.cam.fieldOfView = 62
            g.atmosphere(0)
            g.scene.cut = true
            shot("edge_\(i)_above", 40)
        }
        log(t.summary)
    }

    /// a town that ends before its last squares do: out of every street at the rim, straight on, running and by car. How far does one get beyond the last known ground, and what does it look like there?
    static func rim(_ t: Town) {
        var far: Float = 0
        for (i, (n, p, h)) in TownPlaces.of(t).rim.enumerated() {
            let q = g.walkSpot(p)
            put(q, h)
            t.arrive(q, whole: true)
            sim(0.5)
            g.scene.cut = true
            shot("rim_\(i)_end", 20)
            var lost: Float = 0, at: V2? = nil, on = Tally()
            g.input.shift = true
            sim(
                25, [13],
                each: {
                    g.yaw = h
                    let k = t.what(g.player.pos)
                    if at == nil && (k == Ground.none || k == nil || !t.known(g.player.pos)) { at = g.player.pos }
                    if let a = at {
                        on.add(word(k))
                        lost = max(lost, dist(a, g.player.pos))
                    }
                })
            g.input.shift = false
            g.scene.cut = true
            shot("rim_\(i)_beyond", 20)
            g.yaw = h + .pi
            sim(0.3)
            g.scene.cut = true
            shot("rim_\(i)_back", 20)
            put(q, h)
            drop(.sport, p)
            var car: Float = 0, from: V2? = nil
            if let v = g.player.vehicle {
                v.heading = h
                sim(
                    9, [13],
                    each: {
                        let k = t.what(v.pos)
                        if from == nil && (k == Ground.none || k == nil || !t.known(v.pos)) { from = v.pos }
                        if let a = from { car = max(car, dist(a, v.pos)) }
                    })
                g.exitCar(force: true)
            }
            if t.file.wholeSixth { check(at == nil && from == nil, "stayed inside the fence at " + n) }
            far = max(far, lost, car)
            log(
                String(format: "rim, %@: on foot %.0f m, by car %.0f m beyond the last known ground", n, lost, car)
                    + (on.sum > 0 ? " (on " + on.text + ")" : ""))
        }
        check(far < 3, String(format: "nobody gets out of the district: up to %.0f m beyond it", far))
    }

    /// one square at a time, drawn as near and as far piece from the same place: do they have the same colours?
    static func pairs(_ t: Town) {
        begin()
        g.fixedRain = 0
        g.sky.hour = 14
        g.sky.stale = true
        let W = 960, H = 600, tx = target(W, H), buf = r.dev.makeBuffer(length: W * H * 4, options: .storageModeShared)!
        r.resize(W, H, sharp)
        var all: [Double] = [], ms: [Double] = [], mb = 0
        func grab() -> [UInt8] {
            let q = GPU.queue.makeCommandBuffer()!, b = q.makeBlitCommandEncoder()!
            b.copy(
                from: tx, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(), sourceSize: MTLSize(width: W, height: H, depth: 1),
                to: buf, destinationOffset: 0, destinationBytesPerRow: W * 4, destinationBytesPerImage: W * H * 4)
            b.endEncoding()
            q.commit()
            q.waitUntilCompleted()
            return [UInt8](UnsafeRawBufferPointer(start: buf.contents(), count: W * H * 4))
        }
        for (n, x, z) in TownPlaces.of(t).squares {
            let c = V2(Float(x) + 0.5, Float(z) + 0.5) * 256
            t.arrive(c)
            guard let near = t.tiles[PlanFile.key(x, z)], let plan = t.file.wholeSixth ? t.ready[PlanFile.key(x, z)] : t.file.tile(x, z)
            else {
                check(false, "square \(x), \(z)")
                continue
            }
            let t0 = CACurrentMediaTime(), far = FarPiece(plan, extended: t.file.wholeSixth)
            ms.append((CACurrentMediaTime() - t0) * 1000)
            mb += far.bytes
            // all with the same opening of the eye, or the sky would count too
            for (what, up, back) in [("low", Float(45), Float(1000)), ("high", 420, 1050)] {
                let e = v3(c + V2(-0.6, 0.8) * back, City.ground(c) + up)
                var eye: Float = 0
                func draw(_ w: [World]) -> [UInt8] {
                    r.pieces = w
                    g.camPos = e
                    g.scene.cam.pos = e
                    g.scene.cam.look = v3(c, City.ground(c) + 8)
                    g.scene.cam.fieldOfView = 17
                    g.atmosphere(0)
                    g.scene.cut = true
                    for _ in 0..<36 {
                        autoreleasepool {
                            if eye > 0 { r.exposure = eye }
                            r.render(g.scene, time: 100, dt: eye > 0 ? 1e-6 : 1 / 60, hud: nil, target: tx, wait: true)
                        }
                        g.scene.cut = false
                    }
                    return grab()
                }
                _ = draw([near.world])
                eye = r.exposure
                let o = draw([]), a = draw([near.world]), b = draw([far.world])
                var sa = V3(0, 0, 0), sb = sa, k: Float = 0, ka = 0, kb = 0
                for i in stride(from: 0, to: o.count, by: 4) {
                    func off(_ q: [UInt8]) -> Bool {
                        abs(Int(q[i]) - Int(o[i])) + abs(Int(q[i + 1]) - Int(o[i + 1])) + abs(Int(q[i + 2]) - Int(o[i + 2])) > 12
                    }
                    let u = off(a), v = off(b)
                    if u { ka += 1 }
                    if v { kb += 1 }
                    if u || v {
                        k += 1
                        sa += V3(Float(a[i + 2]), Float(a[i + 1]), Float(a[i]))
                        sb += V3(Float(b[i + 2]), Float(b[i + 1]), Float(b[i]))
                    }
                }
                let d = (sb - sa) / max(k, 1), w = Double(max(abs(d.x), abs(d.y), abs(d.z)))
                all.append(w)
                log(
                    String(
                        format:
                            "%@, %@: near %.0f %.0f %.0f, far %.0f %.0f %.0f of 255, largest difference %.1f; covers %.1f %% and %.1f %% of the picture",
                        n, what, sa.x / k, sa.y / k, sa.z / k, sb.x / k, sb.y / k, sb.z / k, w, Double(ka) * 400 / Double(o.count),
                        Double(kb) * 400 / Double(o.count)))
                if x == 9 || x == 21 {
                    for (v, p) in [("near", a), ("far", b)] {
                        try? Data(p).write(to: URL(fileURLWithPath: out + "/pair_\(x)_\(what)_\(v)_\(W)x\(H).bgra"))
                    }
                }
            }
        }
        all.sort()
        ms.sort()
        log(
            String(
                format: "far squares: %.0f ms each in the middle, %.0f at most, %.2f MB", ms[ms.count / 2], ms.last!,
                Double(mb) / 1e6 / Double(ms.count)))
        check(
            all[all.count / 2] < 6 && all.last! < 12,
            String(
                format: "average colour of a square, near against far: %.1f of 255 apart in the middle, %.1f at worst", all[all.count / 2],
                all.last!))
        r.pieces = []
    }
    /// the same views with the pieces of a player who stands 300 m further back, and 300 m further on
    static func ahead(_ t: Town) {
        begin()
        g.fixedRain = 0
        g.sky.hour = 14
        g.sky.stale = true
        noHud = true
        for (i, (p, h)) in TownPlaces.of(t).ahead.enumerated() {
            let q = g.walkSpot(p)
            func view() {
                let e = v3(q, City.ground(q) + 45)
                g.scene.cam.pos = e
                g.scene.cam.look = e + v3(headingVec(h) * 60, -10)
                g.scene.cam.fieldOfView = 40
                g.camPos = e
                g.atmosphere(0)
            }
            put(q, h)
            sim(0.3)
            t.arrive(q - headingVec(h) * 300, whole: true)
            view()
            g.scene.cut = true
            shot("ahead_\(i)_a", 40)
            t.arrive(q + headingVec(h) * 300, whole: true)
            view()
            g.scene.cut = true
            shot("ahead_\(i)_b", 40)
        }
    }

    /// shop fronts seen from the pavement at an angle, where gaps would show
    static func close(_ t: Town) {
        begin()
        g.fixedRain = 0
        g.sky.hour = 11
        g.sky.stale = true
        noHud = true
        put(g.walkSpot(t.start), 0.6)
        t.arrive(g.player.pos, whole: true)
        sim(0.2)
        var n = 0
        for (_, w) in t.tiles.sorted(by: { $0.key < $1.key })
        where n < 6 && dist(V2(w.origin.x + 128, w.origin.z + 128), g.player.pos) < 260 {
            for (k, b) in w.world.blds.enumerated()
            where n < 6 && b.runs.contains(where: { g.city.kit.shop.contains($0.model) }) && k % 7 == 3 {
                n += 1
                let o = V2(w.origin.x, w.origin.z), m = (b.a + b.b) * 0.5 + o, u = norm(b.b - b.a), f = -perp(u), e = m + f * 3.2 - u * 2.2,
                    y = City.ground(m)
                g.camPos = v3(e, y + 1.7)
                g.scene.cam.pos = g.camPos
                g.scene.cam.look = v3(m + u * 0.4, y + 1.6)
                g.scene.cam.fieldOfView = 62
                g.atmosphere(0)
                g.scene.cut = true
                shot("front_\(n)", 30)
            }
        }
    }

    /// what all the memory is used for, in the middle of the town
    static func budget(_ t: Town) {
        begin()
        g.fixedRain = 0
        g.sky.hour = 14
        put(g.walkSpot(t.start), 0.6)
        t.arrive(g.player.pos, whole: true)
        let tx = target(2784, 1604)
        r.resize(2784, 1604, 0.5)
        for _ in 0..<240 {
            autoreleasepool {
                g.tick(1 / 60)
                r.render(g.scene, time: g.time, dt: 1 / 60, hud: g.hud, target: tx, wait: true)
            }
        }
        let chip = Double(GPU.dev.currentAllocatedSize), l = r.memory(), known = l.reduce(0) { $0 + $1.1 }
        for (n, b) in l.sorted(by: { $0.1 > $1.1 }) { log(String(format: "   %5.0f MB  %@", Double(b) / 1e6, n)) }
        log(String(format: "   %5.0f MB  everything else on the chip (upscaler, small buffers, programs)", (chip - Double(known)) / 1e6))
        let f = footprint(), s0 = memory()
        var m = malloc_statistics_t()
        malloc_zone_statistics(nil, &m)
        // part of the memory is there only while pictures are drawn: it is in none of our own lists and goes a moment after the last picture
        func rest() -> Double {
            let a = footprint()
            usleep(3_000_000)
            return a - footprint()
        }
        let work = rest()
        log(String(format: "   %5.0f MB  there only while pictures are drawn, gone 3 s after the last one; in none of our own lists", work))
        log(
            String(
                format: "   %5.0f MB  the program's own memory (people, map, streets, what malloc keeps): %.0f MB of it in use",
                f - chip / 1e6 - work, Double(m.size_in_use) / 1e6))
        log(s0 + "; " + t.summary)
        // a surface whose pictures Paris leaves out would show up white
        var seen = Set<Int>()
        func look(_ q: Geo) {
            let v = (q.vb.contents() + q.vo).assumingMemoryBound(to: PV.self)
            for i in 0..<q.vn { seen.insert(Int(v[i].aux & 255)) }
        }
        for w in r.pieces { for q in w.chunks + w.lit + w.details { look(q) } }
        let models = Set(r.pieces.flatMap { w in w.cells.flatMap { $0.2.map(\.model) } + w.blds.flatMap { $0.runs.map(\.model) } })
        for i in models { r.world.models[i].lods.forEach(look) }
        let bare = M.elsewhere.filter { seen.contains($0.rawValue) }
        check(!t.file.wholeSixth || bare.isEmpty, "no shape in Paris has a surface that is left out there (see M.elsewhere): \(bare)")
        let whole = r.pieces
        for w in ["everything", "without the town", "in a small window"] {
            r.pieces = w == "without the town" ? [] : whole
            let small = w == "in a small window", ty = small ? target(640, 400) : tx
            r.resize(small ? 640 : 2784, small ? 400 : 1604, 0.5)
            for _ in 0..<120 { autoreleasepool { r.render(g.scene, time: g.time, dt: 1 / 60, hud: g.hud, target: ty, wait: true) } }
            log(String(format: "   that memory, drawing %@: %.0f MB", w, rest()))
        }
        r.pieces = whole
        log(
            String(
                format: "the town itself: %.0f MB of pages and %.0f MB of tracing; all of the game: %.0f MB",
                Double(Pages.shared.held) / 1e6,
                t.tracing / 1e6, f))
    }

    private static let parts = [
        "everything", "trees to 300 m only", "trees to 100 m only", "no trees", "windows and doors to 75 m only", "without traced light",
        "without people and vehicles", "without the town", "sharpness 0.58"
    ]
    /// where the time of a picture goes, from the seat of a car: profile:<width>:<height>
    static func profile(_ t: Town, _ P: [String]) {
        begin()
        g.fixedRain = 0
        g.sky.hour = 14
        g.sky.stale = true
        noHud = true
        let W = P.count > 1 ? Int(P[1])! : 1920, H = P.count > 2 ? Int(P[2])! : 1200, tx = target(W, H)
        r.resize(W, H, sharp)
        let f = TownGraph.Finder(t.graph)
        var all: [Double] = []
        for (n, a, b, s) in TownPlaces.of(t).seat {
            let k = Track(f.way(a, b) ?? []), (p, d) = k.smooth(s), e = v3(p - d * 6, City.ground(p) + 2.4)
            put(p, headingOf(d))
            t.arrive(p, whole: true)
            sim(0.5)
            var gpu: [Double] = [], cpu: [Double] = []
            func look(_ i: Int) {
                g.camPos = e + v3(d, 0) * Float(i) * 0.05
                g.scene.cam.pos = g.camPos
                g.scene.cam.look = g.camPos + v3(d, -0.05) * 60
                g.scene.cam.fieldOfView = 62
                g.atmosphere(0)
            }
            for i in 0..<150 {
                autoreleasepool {
                    g.tick(1 / 60)
                    look(i)
                    let c = CACurrentMediaTime()
                    r.render(g.scene, time: g.time, dt: 1 / 60, hud: nil, target: tx, wait: true)
                    if i > 40 {
                        gpu.append(r.gpuMS)
                        cpu.append((CACurrentMediaTime() - c) * 1000 - r.gpuMS)
                    }
                }
            }
            gpu.sort()
            cpu.sort()
            all += gpu
            r.prof = true
            r.passMS = [:]
            r.tris = [:]
            for i in 150..<190 {
                autoreleasepool {
                    g.tick(1 / 60)
                    look(i)
                    r.render(g.scene, time: g.time, dt: 1 / 60, hud: nil, target: tx, wait: true)
                }
            }
            r.prof = false
            log(
                String(
                    format: "%@: chip middle %.1f, 95 %% %.1f ms; preparing %.1f ms; ", n, gpu[gpu.count / 2], gpu[gpu.count * 95 / 100],
                    cpu[cpu.count / 2]) + r.stats)
            log(
                "   "
                    + r.passMS.map { ($0.key, $0.value.sorted()[$0.value.count / 2]) }.sorted { $0.1 > $1.1 }.prefix(16).map {
                        "\($0.0) \(String(format: "%.2f", $0.1))"
                    }.joined(separator: ", "))
            for (k, v) in r.tris.sorted(by: { $0.key < $1.key }) { log("   triangles, \(k): \(v)") }
        }
        // what each part costs: the same place with and without it, turn and turn about
        for (n, a, b, s) in TownPlaces.of(t).parts {
            let k = Track(f.way(a, b) ?? []), (p, d) = k.smooth(s), e = v3(p - d * 6, City.ground(p) + 2.4)
            put(p, headingOf(d))
            t.arrive(p, whole: true)
            sim(0.5)
            var o: [String: [Double]] = [:]
            let whole = r.pieces, root = g.scene.rootNode,
                doors = r.world.models.indices.filter { !g.city.mTree.contains($0) }.map { ($0, r.world.models[$0].dist) }
            var phase = [[Double]](repeating: [], count: 8)
            for turn in 0..<4 {
                for w in turn % 2 == 0 ? parts : parts.reversed() {
                    r.pieces = w == "without the town" ? [] : whole
                    for m in g.city.mTree {
                        let k = w == "trees to 300 m only" ? Float(300) : (w == "trees to 100 m only" ? 100 : (w == "no trees" ? 0 : 750))
                        r.world.models[m].dist = [15, 40, 100, 750].map { min($0, k) }
                    }
                    for m in doors { r.world.models[m.0].dist = w == "windows and doors to 75 m only" ? m.1.map { min($0, 75) } : m.1 }
                    for p in whole where !p.models.isEmpty { p.models = r.world.models }
                    r.traceOn = w != "without traced light"
                    root.isHidden = w == "without people and vehicles"
                    r.resize(W, H, w == "sharpness 0.58" ? 0.58 : (w == "sharpness 0.5" ? 0.5 : sharp))
                    for i in 0..<48 {
                        autoreleasepool {
                            g.camPos = e + v3(d, 0) * Float(i) * 0.1
                            g.scene.cam.pos = g.camPos
                            g.scene.cam.look = g.camPos + v3(d, -0.05) * 60
                            g.scene.cam.fieldOfView = 62
                            g.atmosphere(0)
                            r.render(g.scene, time: g.time, dt: 1 / 60, hud: nil, target: tx, wait: true)
                            if i >= 16 {
                                o[w, default: []].append(r.gpuMS)
                                if w == parts[0] { phase[Int(r.frame - 1) % 8].append(r.gpuMS) }
                            }
                        }
                    }
                }
            }
            log(
                "   \(n), by turn of the shadow maps: "
                    + phase.enumerated().map {
                        let q = $0.1.sorted()
                        return String(format: "%d: %.1f", $0.0, q[q.count / 2])
                    }.joined(separator: ", "))
            for m in g.city.mTree { r.world.models[m].dist = [15, 40, 100, 750] }
            for m in doors { r.world.models[m.0].dist = m.1 }
            for p in whole where !p.models.isEmpty { p.models = r.world.models }
            r.pieces = whole
            r.traceOn = true
            root.isHidden = false
            r.resize(W, H, sharp)
            for w in parts {
                let q = o[w]!.sorted()
                log(String(format: "   %@, %@: chip middle %.2f ms, average %.2f", n, w, q[q.count / 2], q.reduce(0, +) / Double(q.count)))
            }
        }
        all.sort()
        log(String(format: "RESULT profile %dx%d: chip middle %.1f ms", W, H, all[all.count / 2]))
    }

    /// straight drives at 200 km/h: drives:<width>:<height>:<which, e.g. 03>:<own: with the sharpness the game would choose>
    static func drives(_ t: Town, _ P: [String]) {
        begin()
        g.fixedRain = 0
        g.sky.hour = 14
        g.sky.stale = true
        noHud = true
        let W = P.count > 1 ? Int(P[1])! : 1920, H = P.count > 2 ? Int(P[2])! : 1200, f = TownGraph.Finder(t.graph)
        for (i, (n, a, b)) in TownPlaces.of(t).fast.enumerated() where P.count < 4 || P[3].contains("\(i)") {
            let track = Track(f.way(a, b) ?? [])
            put(g.walkSpot(track.p[0]), 0)
            t.arrive(track.p[0], whole: true)
            t.forget()
            let o = fast(track, speed: 55.6, W: W, H: H, name: "\(n) \(W)x\(H)", own: P.count > 4 && P[4] == "own")
            log(
                String(
                    format: "   late squares in %d looks, late fronts in %d; loading step at most %.2f ms; ", t.lateSquares, t.lateFronts,
                    t.slowestStep) + t.summary)
            log("RESULT \(n) \(W)x\(H): \(o.over(16.7)) of \(o.work.count) pictures over 16.7 ms, \(o.over(25)) over 25 ms")
        }
    }
}

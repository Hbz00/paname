import Foundation
import QuartzCore
import simd

extension SelfTest {
    static func townJobs(_ t: Town) {
        guard let jobs = g.errands, let gate = jobs.district.garage else { return check(false, "Survey and carriage entrance loaded") }
        let district = jobs.district, p = g.player, old = Game.saveOverride
        Game.saveOverride = URL(fileURLWithPath: out + "/jobs/save.json")
        defer {
            g.testing = true
            Game.saveOverride = old
            g.autopilot = nil
        }
        begin()
        bare()
        g.fixedRain = 0
        g.testing = false
        g.hud.size = CGSize(width: 1280, height: 800)
        g.hud.update(Float(4))
        let previousProbe = probe
        var healthy = true, clear = true
        func inspect() {
            if healthy && (p.gone || p.hp < 100) {
                log("Health fell to \(p.hp) at \(p.pos) on tick \(ticks)")
                healthy = false
            }
            clear = clear && g.hud.promptsClear()
        }
        probe = inspect
        defer { probe = previousProbe }
        let all = district.counters.map { $0.0 } + district.doors + [gate]
        let home = district.paths.nearest(p.pos)
        guard let home else { return check(false, "Start joins connected pavements") }
        let next = district.paths.tree(home)
        let finder = TownGraph.Finder(t.graph)
        var drives = 0, walks = 0
        for d in all {
            let tree = district.paths.tree(district.paths.nearest(d.stand)!)
            for b in all where b.p != d.p {
                if finder.way(b.stand, d.stand) != nil { drives += 1 }
                if district.paths.way(b.stand, d.stand, tree) != nil { walks += 1 }
            }
        }
        let pairs = all.count * (all.count - 1)
        check(
            (5...7).contains(district.counters.count) && district.doors.count > 20 && drives == pairs && walks == pairs,
            "\(drives) directed car routes and \(walks) pavement routes between \(all.count) stops")
        check(
            Set(district.doors.map(\.address)).count == district.doors.count
                && district.doors.allSatisfy { $0.number > 0 && !$0.street.isEmpty }, "Unique numbered doors")
        let finds = district.finds
        let reachable = finds.filter { district.paths.way($0.view, p.pos, next) != nil && t.known($0.view) }
        let apart = finds.allSatisfy { a in finds.allSatisfy { a.id == $0.id || dist(a.view, $0.view) >= 60 } }
        check(
            finds.count == (t.file.wholeSixth ? 24 : 13) && reachable.count == finds.count && apart,
            "\(reachable.count) discoveries on connected public ground, at least 60 m apart")
        func hit(_ key: String) {
            g.input.hit(key)
            g.tick(1 / 60)
            inspect()
        }
        func place(_ point: V2, _ dir: V2) {
            t.arrive(point)
            p.pos = point
            p.heading = headingOf(dir)
            g.rest()
            g.yaw = p.heading
            g.pitch = 0.09
            g.sinceMouse = 0
            g.popT = 999
            g.scene.cut = true
            inspect()
        }
        func at(_ d: TownDoor) {
            place(d.stand + d.out * 1.02, -d.out)
            jobs.attend()
            sim(0.28)
        }
        func picture(_ name: String, _ eye: V3, _ target: V3) {
            g.scene.cam.pos = eye
            g.scene.cam.look = target
            g.scene.cam.fieldOfView = 51
            g.scene.cut = true
            shot("jobs_" + name)
        }
        func languages(_ context: String) {
            let lang = french
            for fr in [true, false] {
                french = fr
                jobs.line = jobs.prompt()
                g.hud.update(Float.zero)
                check(g.hud.promptsClear(), context + " clear, " + (fr ? "French" : "English"))
            }
            french = lang
            jobs.line = jobs.prompt()
            g.hud.update(Float.zero)
        }
        func offer(_ d: TownDoor) -> Delivery? {
            at(d)
            languages("Counter offer")
            hit("use")
            if let j = jobs.current { checkGrip(jobs, j.kind, "collection") }
            let until = Town.clock + 6
            while jobs.current != nil && g.missions.route.isEmpty && Town.clock < until {
                usleep(3000)
                g.tick(1 / 60)
                inspect()
            }
            check(
                jobs.current != nil && !g.missions.route.isEmpty && jobs.parcel?.parent === p.fig.node, "Collect and route from " + d.street
            )
            return jobs.current
        }
        let before = p.money
        var samples = [Double]()
        for _ in 0..<1000 {
            let start = Town.clock
            jobs.update(1 / 60, [])
            samples.append((Town.clock - start) * 1000)
        }
        samples.sort()
        check(
            samples[500] < 0.05 && samples.last! < 2,
            String(format: "Idle town activities, median %.4f ms, worst %.4f ms", samples[500], samples.last!))
        p.money = 0
        var cast = [Int: String]()
        for (i, c) in district.counters.enumerated() {
            let d = c.0
            for hour in [Float(13), 20.5] {
                g.sky.hour = hour
                g.sky.stale = true
                at(d)
                check(jobs.staff[i]?.state == .stand && jobs.close(d), "Staff and door at \(d.street), \(hour) h")
                if let q = jobs.staff[i], let name = q.fig.scan?.who.name.components(separatedBy: "-counter-").first {
                    check(q.spot >= 0 && (cast[i] ?? name) == name, "Same keeper at a reserved spot on " + d.street)
                    cast[i] = name
                } else {
                    check(false, "Shopkeeper missing on " + d.street)
                }
                var name = "\(c.1)_" + (hour < 18 ? "day" : "evening")
                if i >= 4 { name += "_second" }
                if i == 0 && hour < 18 {
                    place(d.stand + perp(d.out) * 2.85 + d.out * 0.8, -d.out)
                    jobs.progress.welcome = Welcome()
                    sim(1.25)
                    check(!jobs.welcome.isEmpty && jobs.line == jobs.welcome, "Welcome without freezing play")
                    name += "_welcome"
                    // the last hint stays until the first job, also for someone who looks around for minutes: first Gustave, later the shops
                    let kept = g.story?.state
                    for begun in g.story == nil ? [true] : [false, true] {
                        if begun { g.story?.state.done = [.service] }
                        for (ago, shown) in [(Float(5), true), (60, false), (185, true)] {
                            jobs.progress.welcome.stage = 4
                            jobs.progress.welcome.seconds = 400
                            jobs.progress.welcome.since = 400 - ago
                            sim(0.1)
                            check(
                                jobs.welcome.contains(begun ? "COURSES" : "Zinc Doré") == shown && (jobs.firstCounter != nil) == begun
                                    && (begun || g.story?.marks.isEmpty == false) && !jobs.progress.welcome.finished,
                                "What to do first still pointed out after \(Int(ago)) s: '\(jobs.welcome)'")
                        }
                    }
                    if let kept { g.story?.state = kept }
                    jobs.progress.welcome = Welcome()
                    sim(1.25)
                }
                let side = perp(d.out)
                let arms = c.1 == .cake && hour < 18
                if arms {
                    hit("use")
                    sim(0.4)
                    name += "_parcel_arms"
                }
                let eye = d.p + d.out * (arms ? 2.6 : 4.3) + side * (arms ? 2.75 : 1.45)
                picture(name, v3(eye, d.y + 1.62), v3(d.p + d.out * (arms ? 1.0 : 0.38), d.y + 1.34))
                if i == 0 && hour < 18 {
                    hit("job")
                    check(jobs.progress.welcome.finished, "One key skips the hints")
                }
                if arms { jobs.cancel() }
            }
        }
        check(Set(cast.values).count == 6, "Six distinct shopkeepers")
        g.sky.hour = 13
        g.sky.stale = true
        var pictures = false
        for kind in Parcel.allCases {
            let previous = Set(jobs.progress.recent.joined())
            guard let d = district.counters.first(where: { $0.1 == kind })?.0, let j = offer(d) else {
                check(false, "Find a counter for \(kind)")
                continue
            }
            check(
                j.kind == kind && j.stops.count == (kind == .letters ? 3 : 1) && j.stops.allSatisfy { !previous.contains($0.address) },
                "Fresh addresses for \(kind)")
            let initial = p.money, base = j.pay
            checkGrip(jobs, kind, "standing")
            languages("Destination")
            if kind == .crate {
                let calm = j.metres * 3.6 / 22 + 25 * Float(1 + j.stops.count)
                check(j.limit * 0.75 >= calm && j.tip == max(4, j.pay / 4), "Full tip at 22 km/h plus stops")
            }
            if kind.heavy {
                p.fig.scan?.clasp = [.free, .free]
                for k in 0..<2 { p.fig.reach(k, nil) }
                g.input.shift = true
                sim(0.42, [1])
                g.input.shift = false
                check(len(p.velocity) > 0.3 && len(p.velocity) < 2.05, "Walk with " + kind.title)
                checkGrip(jobs, kind, "walking")
                at(d)
                checkGrip(jobs, kind, "after placement")
            }
            if kind == .cake {
                p.downT = 0.2
                sim(0.3)
                check(j.pay < base && j.tip == 0, "Falling damages the cake and costs the tip")
            }
            if kind == .letters {
                hit("map")
                let start = Town.clock
                while let map = g.hud.townMap, map.shown != map.frame && Town.clock - start < 6 {
                    g.hud.update(Float.zero)
                    usleep(2000)
                }
                shot("jobs_map_route")
                hit("map")
            }
            for stop in j.stops {
                if kind == .crate {
                    guard let route = finder.way(d.stand, stop.stand) else { return check(false, "Car route") }
                    driveParcel(t, jobs, route)
                }
                guard let path = district.paths.way(p.pos, stop.stand, j.trees[j.index]) else { return check(false, "Last metres to door") }
                // There is no pedestrian autopilot. Follow the actual pavement vertices.
                for point in path {
                    p.pos = point
                    p.y = t.stand(point, p.y)
                    jobs.update(1 / 60, [])
                }
                at(stop)
                check(jobs.staff[-1]?.state == .stand && jobs.close(stop), "Receiver at " + stop.address)
                checkGrip(jobs, kind, "at " + stop.address)
                languages("Handover and destination")
                if kind == .crate || kind == .meal {
                    picture(
                        "receiver_\(kind)", v3(stop.p + stop.out * 2.2 + perp(stop.out) * 2.6, stop.y + 1.5),
                        v3(stop.stand + stop.out * 0.5, stop.y + 1.18))
                }
                if !pictures {
                    picture("receiver", v3(stop.p + stop.out * 3.4 + perp(stop.out) * 1.6, stop.y + 1.6), v3(stop.stand, stop.y + 1.4))
                    pictures = true
                }
                hit("use")
            }
            log(String(format: "%.1f m, %.1f of %.1f s used, %d knocks", j.metres, j.limit - j.left, j.limit, j.knocks))
            check(
                jobs.current == nil && jobs.parcel == nil && p.money == initial + j.pay + j.tip && (kind == .cake || j.tip > 0),
                "\(kind) paid \(p.money-initial) including \(j.tip) tip")
            jobs.cancel()
        }
        check(jobs.progress.completed == 4 && p.money > 0, "All four kinds starting with no money")
        guard let c = district.counters.first?.0 else { return check(false, "a counter for delivery tests") }
        let money = p.money
        if let j = offer(c) {
            j.left = 0.001
            sim(0.1)
            check(jobs.current == nil && p.money == money, "Timeout only costs the fare")
        }
        if offer(c) != nil {
            g.save()
            p.money = 0
            g.load()
            check(jobs.current == nil && jobs.parcel == nil && p.money == money && jobs.progress.completed == 4, "Mid-job save and load")
        }
        checkArrivals(t, jobs)
        p.money = before + 200
        checkTownMoney(t, jobs, gate)
        checkFinds(t, jobs, place, hit)
        check(healthy, "No health lost during jobs, garage or discoveries")
        check(clear, "Job and hint panels clear of all other HUD text")
        probe = previousProbe
        // These forced failures leave a banner and a bill. Photograph the ordinary round first.
        if offer(c) != nil {
            g.busted()
            check(jobs.current == nil && g.mode == .over, "Arrest returns the parcel")
            g.respawn()
            bare()
        }
        if offer(c) != nil {
            g.over(1)
            check(jobs.current == nil && jobs.parcel == nil, "Hospital returns the parcel")
            g.respawn()
            bare()
        }
        check(
            jobs.slowestSave < 4 && jobs.snapshots >= 10,
            String(format: "%d checkpoints, worst enqueue %.3f ms", jobs.snapshots, jobs.slowestSave))
    }

    private static func checkGrip(_ jobs: TownJobs, _ kind: Parcel, _ when: String) {
        guard let b = g.player.fig.scan, let q = b.stand, let parcel = jobs.parcel, parcel.parent === g.player.fig.node else {
            return check(false, "Parcel and hands " + when)
        }
        let transform = parcel.place.inverse * b.node.place
        var errors = [Float]()
        for k in 0..<2 where kind != .meal || k == 1 {
            let hand = transform * V4(q.palm(b.rig, k), 1)
            let p = V3(hand.x, hand.y, hand.z)
            let expected = kind.contact(q.limbs.arms[k].s)
            errors.append(simd_distance(p, expected))
        }
        check(
            errors.allSatisfy { $0 < 0.015 },
            "\(kind) palms \(when), mm " + errors.map { String(format: "%.2f", $0 * 1000) }.joined(separator: ", "))
    }

    private static func driveParcel(_ t: Town, _ jobs: TownJobs, _ route: [V2]) {
        let track = Track(Array(route.dropFirst().dropLast()))
        guard track.p.count >= 2 else { return check(false, "A driveable crate route") }
        let (a, d) = track.at(1)
        bare()
        let v = g.spawnCar(.hatch, 4, a, headingOf(d))
        v.mission = true
        g.player.pos = a - perp(d) * (v.hw + 0.75)
        g.rest()
        g.input.hit("use")
        sim(6, until: { g.player.vehicle === v && g.player.mount == nil })
        guard g.player.vehicle === v else { return check(false, "Board the hatchback") }
        check(jobs.parcel?.parent === v.shell, "Parcel travels with the car")
        guard let box = jobs.parcel else { return }
        func cabin(_ offset: V3) -> V3 {
            let p = box.place * V4(offset, 1)
            return V3(p.x, p.y, p.z)
        }
        g.scene.cam.pos = cabin(V3(0.32, 0.65, 0.33))
        g.scene.cam.look = cabin(V3(0, 0.12, 0))
        g.scene.cam.fieldOfView = 64
        g.scene.cut = true
        shot("jobs_parcel_car")
        let bot = Driver(.race, seed: 22)
        bot.limit = 8
        g.autopilot = bot
        var along: Float = 1
        sim(
            track.length / 3 + 25, until: { dist(v.pos, track.p.last!) < 12 || jobs.current == nil },
            each: {
                let start = along
                for i in 1...18 {
                    let q = min(track.length, start + Float(i) * 0.5)
                    if dist(v.pos, track.at(q).0) < dist(v.pos, track.at(along).0) { along = q }
                }
                bot.path = (1...12).map { k in
                    let s = along + Float(k) * 2
                    let turn = simd_dot(track.at(s - 5).1, track.at(s + 5).1)
                    return WP(p: track.at(s).0, v: turn < 0.8 ? 4 : 8)
                }
            })
        g.autopilot = nil
        sim(6, [49], until: { len(v.vel) < 0.3 })
        print(
            String(
                format: "crate car at %.1f, %.1f, %.1f m from the end of its route, %.1f m/s", v.pos.x, v.pos.y, dist(v.pos, track.p.last!),
                len(v.vel)))
        // The door is cut out in the background, by the clock; the test plays much faster.
        SelfTest.cut(v.kind)
        // Between parked cars the first press only says that no door opens; whoever insists within four seconds squeezes out.
        for wait in [Float(3), 6] where g.player.vehicle != nil {
            g.input.hit("use")
            sim(wait, until: { g.player.vehicle == nil && g.player.mount == nil })
        }
        checkGrip(jobs, .crate, "first frame out of car")
        check(g.player.vehicle == nil && dist(v.pos, track.p.last!) < 30, "Autopilot drove the crate to the delivery street")
        if g.player.vehicle != nil { g.exitCar(force: true) }
    }
}

extension SelfTest {
    /// Walks up to every counter as a player would, from several sides, by day and in the dead of night, and drives to the garage.
    static func checkArrivals(_ t: Town, _ jobs: TownJobs) {
        let p = g.player
        jobs.cancel()
        let language = french
        french = false
        defer { french = language }
        for (d, kind) in jobs.district.counters {
            for hour in [Float(15.6), 2.5] {
                g.sky.hour = hour
                g.sky.stale = true
                var tries = 0, offers = 0, notes = 0
                for a: Float in [-1.2, -0.6, 0, 0.6, 1.2] {
                    let r = perp(d.out), away = d.out * cos(a) + r * sin(a), from = d.stand + away * 5
                    guard jobs.district.paths.clear(d.stand, from), t.ray(from, d.stand, d.y + 1, d.y + 1) == 1 else { continue }
                    tries += 1
                    t.arrive(from)
                    p.pos = from
                    p.y = t.stand(from, d.y)
                    p.heading = headingOf(-away)
                    g.rest()
                    g.yaw = p.heading
                    g.popT = 999
                    sim(5, [13], until: { !jobs.prompt().isEmpty || !jobs.notice().isEmpty && !jobs.open(kind) })
                    if !jobs.prompt().isEmpty { offers += 1 }
                    if jobs.line.contains("Closed") || jobs.notice().contains("Closed") { notes += 1 }
                    if offers + notes < tries {
                        log("   nothing said at \(d.street) from \(a): \(p.pos), \(dist(p.pos, d.stand)) m away, line '\(jobs.line)'")
                    }
                }
                let right = jobs.open(kind) ? offers == tries : notes == tries && offers == 0
                check(tries > 0 && right, "On foot to \(d.street) at \(hour) h: \(offers) offers, \(notes) closed, \(tries) ways")
                g.hud.update(Float.zero)
                check(g.hud.promptsClear(), "Message fits on the screen in \(d.street): \(jobs.line)")
                if !jobs.open(kind) {
                    shot("counters_closed")
                    g.input.hit("use")
                    sim(0.1)
                    check(jobs.current == nil, "No job from a closed shop in \(d.street)")
                }
            }
        }
        guard let gate = jobs.district.garage else { return }
        g.sky.hour = 2.5
        p.pos = gate.stand + gate.out * 1.5
        p.y = t.stand(p.pos, gate.y)
        t.arrive(p.pos)
        g.rest()
        sim(0.2)
        g.hud.update(Float.zero)
        shot("counters_garage")
        check(jobs.line.contains("Garage"), "The garage says what it needs to someone on foot: \(jobs.line)")
        let road = t.graph.nearest(gate.stand, cars: true)!.1
        for along: Float in [-3, 0, 3] {
            bare()
            let v = set(.hatch, road + perp(gate.out) * along, headingOf(perp(gate.out)))
            v.wake()
            p.y = v.y
            v.health = 100
            sim(0.4)
            check(jobs.line.contains("Nothing to repair"), "Sound car \(along) m beside the garage: \(jobs.line)")
            v.health = 60
            sim(0.2)
            check(
                jobs.line.contains("Repair") || jobs.line.contains("€"),
                "Damaged car \(along) m beside the garage: \(jobs.line)")
            g.exitCar(force: true)
        }
        bare()
        g.sky.hour = 13
        g.sky.stale = true
    }

    private static func checkTownMoney(_ t: Town, _ jobs: TownJobs, _ gate: TownDoor) {
        let p = g.player
        bare()
        t.arrive(gate.p)
        let q = t.graph.nearest(gate.stand, cars: true)!
        let v = set(.hatch, q.1, headingOf(perp(gate.out)))
        v.wake()
        p.y = v.y
        let damage = Damage(v)
        damage.dents = [Dent(at: V3(0, 0.6, 1.9), radius: 0.4, inward: V3(0, 0, -1), depth: 0.10, transfer: .zero, slide: 0)]
        v.health = 99.9
        check(TownJobs.price(v) == 20, "Minor repairs cost €20")
        v.fitDamage(damage)
        check(TownJobs.price(v) > 20, "Dents enter the quote")
        v.health = 1
        check(TownJobs.price(v) == 150, "Major repairs capped at €150")
        v.health = 65
        sim(0.4)
        let price = TownJobs.price(v), cash = p.money
        g.scene.cam.pos = v3(gate.p + gate.out * 7 + perp(gate.out) * 3, gate.y + 2.35)
        g.scene.cam.look = v3(gate.p + gate.out * 1.6, gate.y + 1.25)
        g.scene.cam.fieldOfView = 60
        g.scene.cut = true
        shot("jobs_garage")
        g.input.hit("use")
        sim(3.3)
        check(p.money == cash - price && v.health == 100 && v.shell.damage == nil, "Garage returns the repaired car")
        g.exitCar(force: true)
        bare()
        guard
            let cafe = jobs.district.food.values.joined().first(where: { d in
                d.trade == 54 && t.known(d.stand) && t.street?.table(d.stand) == false && jobs.district.paths.nearest(d.stand, 3) != nil
            })
        else { return check(false, "A café on the pavement") }
        t.arrive(cafe.p)
        p.pos = cafe.stand
        g.rest()
        for food in TownJobs.Food.allCases {
            p.hp = 20
            p.sinceHurt = 0
            let before = p.money
            jobs.selection = food.rawValue + 1
            g.tick(1 / 60)
            check(jobs.quote?.1 == food.price, "Posted price for " + food.name)
            g.input.hit("use")
            g.tick(1 / 60)
            check(p.money == before - food.price && p.hp == 20 + food.healing, "Paid and healed for " + food.name)
        }
        p.hp = 100
        let before = p.money
        for _ in 0..<16 {
            let passer = g.spawnPed(.civ, p.pos + V2(4, 0), 0)
            passer.hp = 0
            g.strike(passer, melee: false)
            g.removePed(passer)
        }
        check(p.money == before && !g.pickups.contains { $0.kind == 1 }, "No cash from killing passers-by")
        g.heat = 0
        bare()
    }

    private static func checkFinds(_ t: Town, _ jobs: TownJobs, _ place: (V2, V2) -> Void, _ hit: (String) -> Void) {
        let p = g.player
        let before = p.money
        jobs.progress.found = []
        for (i, f) in jobs.district.finds.enumerated() {
            place(f.view, norm(f.target - f.view))
            let aim = f.aim(t)
            g.camPos = v3(p.pos - norm(f.target - f.view) * 2, p.y + 1.78)
            let eyes = [v3(p.pos, p.y + 1.54), g.camPos]
            check(eyes.allSatisfy { f.clear($0, aim) }, "Sight from player and camera at " + f.name)
            jobs.line = jobs.prompt()
            g.lookAt = g.camPos + (g.camPos - aim)
            for _ in 0..<130 { jobs.discover(1 / 60) }
            check(!jobs.progress.found.contains(f.id), "Facing away from " + f.name)
            g.lookAt = aim
            for _ in 0..<119 { jobs.discover(1 / 60) }
            check(!jobs.progress.found.contains(f.id), "Two seconds needed for " + f.name)
            for _ in 0..<130 { jobs.discover(1 / 60) }
            check(
                jobs.progress.found.contains(f.id) && p.money == before + 25 * ((i + 1) / 6), "First visit and no repeat bonus at " + f.name
            )
            if i == 2 {
                g.placePlayer()
                g.scene.cam.pos = g.camPos
                g.scene.cam.look = aim
                g.scene.cut = true
                shot("jobs_discovery_note")
                hit("esc")
                hit("job")
                shot("jobs_pause_list")
                hit("esc")
                hit("esc")
                check(g.mode == .play, "back from the page to the pause, and from the pause to the street")
            }
        }
        let found = jobs.progress.found
        g.save()
        jobs.progress.found = []
        g.load()
        check(found == jobs.progress.found && found.count == jobs.district.finds.count, "Saved discovery list")
    }
}

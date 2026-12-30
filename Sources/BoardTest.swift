import Foundation
import simd

/// Getting in and out, officers on foot, a new game: short scripted moments that once went wrong. `police gone,crew,patrol,fresh,down,roll,eye,rear,leaf,mixed` counts without pictures, `board ...` does the same in the lane for pictures.
extension SelfTest {
    static func boarding(_ a: String) {
        let want = a.split(separator: ",").map(String.init)
        requireNames(want, ["gone", "crew", "patrol", "fresh", "down", "roll", "eye", "rear", "leaf", "mixed"])
        func on(_ n: String) -> Bool { want.isEmpty || want.contains(n) }
        begin()
        g.missions.lines = []
        g.missions.cooldown = 1e9
        g.missions.waypoint = nil
        noHud = true
        g.dayRate = 0
        g.sky.hour = 11
        g.fixedRain = 0
        put(Street.at(100, 0), headingOf(Street.d))
        find()
        if on("gone") { gone() }
        if on("crew") { onDuty() }
        if on("patrol") { stranded() }
        if on("fresh") { afresh() }
        if on("down") { floored() }
        if on("roll") { rolling() }
        if on("eye") { eyes() }
        if on("rear") { behind() }
        if on("leaf") { leaves() }
        if on("mixed") { mixed() }
    }
    private static var C: V2 { Street.at(100, 0) }
    private static var H: Float { headingOf(Street.d) }
    private static var P: Player { g.player }
    /// nobody and nothing else about, on foot and at rest
    private static func bare(_ p: V2, _ h: Float) {
        if P.vehicle != nil { g.exitCar(force: true) }
        for d in g.doors { d.shut() }
        g.doors.removeAll()
        P.going = nil
        P.mount = nil
        P.downT = 0
        P.fell = 0
        P.hp = 100
        g.heat = 0
        g.unseen = 0
        g.leaving = 0
        g.squeezed = -99
        g.setWeapon(.fists)
        hold([])
        g.input.shift = false
        g.input.ly = 0
        g.popT = 1e9
        P.onGround = true
        P.vy = 0
        g.camMode = 0
        g.mode = .play
        here(p, h)
        for (i, o) in g.props where dist(o.p, p) < 14 {
            o.node.removeFromParentNode()
            g.props[i] = nil
            g.broken.insert(i)
        }
        sim(0.5)
    }
    private static func side(_ s: Float, _ along: Float) -> V2 { C - perp(Street.d) * s + Street.d * along }
    private static func use() { g.input.hit("use") }
    /// the doors of a kind are cut out in the background, and a test runs faster than the clock
    static func cut(_ k: Kind) {
        var i = 0
        while k != .scooter && (k != .bus && CarDoor.of(k, g.models) == nil || CarDoor.of(k, g.models, -1) == nil) && i < 3000 {
            usleep(20000)
            i += 1
        }
    }

    // MARK: 2 a car that is gone
    /// as if its doors were still being cut out
    private static func uncut(_ k: Kind) -> () -> Void {
        guard let l = g.models.bodies[k.rawValue * 2]?.lods else { return {} }
        g.models.cuts.drop(k)
        var jobs: [CarDoor.Cache.Job] = []
        for (i, s) in [(0, Float(1)), (1, 1), (0, -1), (1, -1)] {
            let j = CarDoor.Cache.Job(l[i])
            j.done.enter()
            jobs.append(j)
            g.models.cuts.jobs[CarDoor.Cache.key(k, s, i)] = j
        }
        return {
            g.models.cuts.drop(k)
            jobs.forEach { $0.done.leave() }
        }
    }
    private static func gone() {
        for (n, v0, driven, mine, inside) in [
            ("drives past at 7.5 m/s", Float(7.5), true, false, false), ("drives past at 5 m/s", 5, true, false, false),
            ("a mission's car at 7 m/s", 7, true, true, false), ("stands", 0, true, false, true),
            ("rolls at 1.5 m/s", 1.5, true, false, true), ("is empty", 0, false, false, true)
        ] {
            bare(side(1.7, 0.2), H)
            auto(.hatch, C, H)
            let v = car!
            v.mission = mine
            if driven {
                v.driver = Driver(.cruise, seed: 3)
                v.driver!.limit = 0
            }
            let end = uncut(.hatch)
            v.vel = v.fwd * v0
            use()
            var far: Float = 0, at: Float = -1, t: Float = 0
            sim(
                3.5,
                until: {
                    t += 1 / 60
                    if at < 0 { far = dist(v.pos, P.pos) }
                    if P.vehicle != nil && at < 0 { at = t }
                    return P.vehicle != nil
                }, each: { if v0 > 4 { v.vel = v.fwd * v0 } })
            end()
            check(
                (P.vehicle === v) == inside && (inside || P.going == nil),
                String(
                    format: "no door yet, the car %@: %@, %.1f m away", n,
                    at >= 0 ? String(format: "in it after %.1f s", at) : "still on foot", far))
        }
        // the way out for missions: doors there, but no room on either side
        for v0 in [Float(0), 7] {
            bare(side(1.7, 0.2), H)
            auto(.hatch, C, H)
            let v = car!, end = uncut(.hatch)
            v.vel = v.fwd * v0
            use()
            var t: Float = 0, far: Float = 0
            sim(
                3,
                until: {
                    t += 1 / 60
                    far = dist(v.pos, P.pos)
                    return P.vehicle != nil
                },
                each: {
                    v.vel = v.fwd * v0
                    if t > 1 && g.models.cuts.jobs[CarDoor.Cache.key(.hatch, 1, 0)] != nil && g.vehicles.count == 1 {
                        end()
                        cut(.hatch)
                        for s in [Float(-1), 1] {
                            let o = g.spawnCar(.van, 1, v.pos + perp(v.fwd) * s * 2.25, v.heading)
                            o.mission = true
                            if v0 > 0 {
                                o.driver = Driver(.race, seed: 1)
                                o.driver!.limit = 0
                            }
                        }
                    }
                    for o in g.vehicles where o !== v {
                        o.pos = v.pos + perp(v.fwd) * (simd_dot(o.pos - v.pos, perp(v.fwd)) > 0 ? 2.25 : -2.25)
                        o.vel = v.vel
                    }
                })
            check(
                (P.vehicle === v) == (v0 == 0),
                String(
                    format: "no room beside a mission's car at %.0f m/s: %@, %.1f m away", v0, P.vehicle != nil ? "in it" : "on foot", far))
        }
    }

    // MARK: 3 and 4 the police on foot
    /// what of the police comes and goes while the eye is on it
    struct Sight {
        var cops: [Int: (at: V2, seen: Bool)] = [:], cars: [Int: (at: V2, seen: Bool, crewed: Bool)] = [:], bad: [String] = []
        mutating func look() {
            cops = [:]
            cars = [:]
            for p in SelfTest.g.peds where p.role == .cop && !p.out && !p.removed {
                cops[p.serial] = (p.pos, SelfTest.g.seen(p.pos, 1) || SelfTest.g.seen(p.pos, 1.7))
            }
            for v in SelfTest.g.vehicles where v.kind == .police {
                cars[v.id] = (v.pos, SelfTest.g.patrolSeen(v.pos, v.fwd), v.driver != nil)
            }
        }
        mutating func compare() {
            let g = SelfTest.g!, P = g.player.pos, t = String(format: "%.1f s", g.time)
            if g.player.gone { return }
            let now = Set(g.peds.filter { $0.role == .cop && !$0.removed }.map(\.serial))
            for (i, c) in cops where c.seen && !now.contains(i) { bad.append("\(t): officer gone in sight, \(Int(dist(c.at, P))) m away") }
            for p in g.peds where p.role == .cop && cops[p.serial] == nil && !p.out && p.homeCar == nil && g.seen(p.pos, 1) {
                bad.append("\(t): officer out of nowhere, \(Int(dist(p.pos, P))) m away")
            }
            let there = Dictionary(uniqueKeysWithValues: g.vehicles.filter { $0.kind == .police }.map { ($0.id, $0) })
            for (i, c) in cars where c.seen {
                guard let v = there[i] else {
                    bad.append("\(t): patrol gone in sight, \(Int(dist(c.at, P))) m away")
                    continue
                }
                if !c.crewed && v.driver != nil && v !== g.player.vehicle {
                    bad.append("\(t): somebody at the patrol's wheel in sight, \(Int(dist(c.at, P))) m away")
                }
            }
            for (i, v) in there where cars[i] == nil && g.patrolSeen(v.pos, v.fwd) {
                bad.append("\(t): patrol out of nowhere, \(Int(dist(v.pos, P))) m away")
            }
        }
    }
    private static var eye = Sight()
    /// goes on for some seconds with the police deciding ten times a second as in the game; what they do in sight is written down
    private static func beat(_ secs: Float, until: @escaping () -> Bool = { false }, _ each: @escaping () -> Void = {}) {
        var n = 0
        sim(
            secs,
            until: {
                eye.compare()
                return until()
            },
            each: {
                each()
                eye.look()
                if g.popT > 1e6 {
                    n += 1
                    if n % 6 == 0 { g.police() }
                }
            })
    }
    /// a patrol 45 m down the street with its officer already on foot, both in the picture
    private static func onFoot(_ along: Float, _ officer: Float) -> (Vehicle, Ped) {
        let v = g.spawnCar(.police, 0, side(-2.1, along), H + .pi)
        v.wake()
        v.siren = true
        g.riders.wait(v, true)
        let o = g.spawnPed(.cop, side(1.2, officer), H + .pi)
        o.homeCar = v
        o.cool = 1
        return (v, o)
    }
    private static func onDuty() {
        for (n, before) in [("one gets into a parked car", { g.board(car!) }), ("the search gets worse", { g.heat = 30 })]
            as [(String, () -> Void)]
        {
            bare(side(1.7, 0), H)
            auto(.hatch, C, H)
            car.mission = false
            let (v, o) = onFoot(45, 6)
            g.heat = 10
            eye = Sight()
            beat(0.2)
            before()
            beat(2.5, until: { P.gone })
            check(
                eye.bad.isEmpty && (P.gone || !o.removed),
                "an officer 6 m away, \(n): " + (eye.bad.first ?? (P.gone ? "arrested" : "still after her, \(Int(dist(o.pos, P.pos))) m")))
            _ = v
            if P.gone {
                P.gone = false
                g.mode = .play
                g.slow = 1
            }
        }
        // whoever drives off is followed again, once nobody can see the change
        bare(side(1.7, 0), H)
        auto(.hatch, C, H)
        car.mission = false
        let (v, o) = onFoot(-40, -20)
        g.heat = 10
        eye = Sight()
        beat(0.2)
        g.board(car!)
        var t: Float = 0
        beat(
            14,
            until: {
                t += 1 / 60
                return v.driver != nil
            }
        ) { if t > 1 { g.input.rt = 1 } }
        g.input.rt = 0
        check(
            v.driver?.mode == .chase && o.removed && eye.bad.isEmpty,
            String(format: "she drives off: the patrol is after her again after %.1f s, %.0f m away. ", t, dist(v.pos, P.pos))
                + (eye.bad.first ?? "nothing changed in sight"))
    }
    private static func stranded() {
        func toCrew() -> Float { atan2(car.pos.x - P.pos.x, car.pos.y - P.pos.y) }
        func watch(_ o: Ped, _ v: Vehicle, _ n: String, _ aim: Bool = true) {
            var t: Float = 0, off: Float = -1
            eye = Sight()
            beat(
                25,
                until: {
                    t += 1 / 60
                    if off < 0 && !v.siren { off = t }
                    return false
                }
            ) {
                g.sinceMouse = 0
                if aim { g.yaw = headingOf(v.pos - P.pos) }
            }
            check(off >= 0 && off < 0.5, "\(n): the siren stops " + (off < 0 ? "never" : String(format: "after %.1f s", off)))
            let d = o.removed ? -1 : dist(o.pos, v.pos), close = v.contains(o.pos, 0.6), drives = v.driver != nil
            check(
                eye.bad.isEmpty && (drives || !o.removed && close),
                "\(n), watched for 25 s: "
                    + (eye.bad.first
                        ?? (drives
                            ? "drives on unseen"
                            : String(format: "the officer is %.1f m from the car, %@", d, close ? "close beside it" : "in the way")))
            )
            if drives { return }
            var u: Float = 0
            beat(
                12,
                until: {
                    u += 1 / 60
                    return v.driver != nil
                }
            ) {
                g.sinceMouse = 0
                g.yaw = headingOf(P.pos - v.pos)
            }
            check(
                v.driver?.mode == .cruise && !v.siren && o.removed && eye.bad.isEmpty,
                "\(n), nobody looks: " + (v.driver == nil ? "stands there still after 12 s" : String(format: "drives on after %.1f s", u)))
        }
        bare(side(1.7, 0), H)
        var (v, o) = onFoot(45, 12)
        car = v
        g.heat = 10
        beat(1)
        g.heat = 0
        watch(o, v, "lost her")
        // a garage, as it happens in the game
        let G = g.garages[0], s = g.roadSpot(G), f = headingVec(s.1)
        bare(s.0, s.1)
        auto(.hatch, s.0, s.1)
        car.mission = false
        let mine = car!
        g.board(mine)
        sim(2)
        P.money = 500
        v = g.spawnCar(.police, 0, s.0 + f * 26, s.1)
        v.wake()
        v.siren = true
        g.riders.wait(v, true)
        o = g.spawnPed(.cop, s.0 + f * 16 - perp(f) * 1.2, s.1)
        o.homeCar = v
        g.yaw = s.1
        g.heat = 10
        beat(0.3)
        check(g.heat == 0, "resprayed at the garage")
        watch(o, v, "at the garage")
        // and the next search while the officer is on the way back
        bare(side(1.7, 0), H)
        (v, o) = onFoot(45, 12)
        g.heat = 10
        beat(0.5)
        g.heat = 0
        beat(4)
        let quiet = !v.siren
        g.heat = 10
        eye = Sight()
        var u: Float = 0
        beat(
            14,
            until: {
                u += 1 / 60
                return P.gone
            })
        check(
            quiet && v.siren && P.gone && eye.bad.isEmpty,
            "searched again while the officer walks back: siren \(v.siren), "
                + (P.gone ? String(format: "arrested after %.1f s", u) : "not arrested") + (eye.bad.first.map { ", " + $0 } ?? ""))
        if P.gone { sim(6, until: { !P.gone }) }
        // with the street alive, the officer further off than those who are sent home
        bare(side(1.7, 0), H)
        (v, o) = onFoot(85, 58)
        g.heat = 10
        beat(0.3)
        g.heat = 0
        g.popT = 0
        eye = Sight()
        beat(
            15,
            {
                g.sinceMouse = 0
                g.yaw = H
            })
        check(eye.bad.isEmpty, "an officer 58 m off when the search ends: " + (eye.bad.first ?? "goes in peace"))
        g.popT = 1e9
    }

    // MARK: 5 a new game
    private static func again() {
        g.input.hit("esc")
        g.tick(1 / 60)
        g.input.hit("n")
        g.tick(1 / 60)
    }
    /// the body stands where the player is, at once
    private static func whole() -> String? {
        guard let b = P.fig.scan else { return "no body" }
        let h = b.shot.hip, d = dist(V2(h.x, h.z), P.pos), up = h.y - Floor.high(P.pos)
        if P.fig.node.isHidden { return "not drawn" }
        if d > 0.6 || up < 0.6 || up > 1.3 { return String(format: "hips %.1f m away, %.1f m up", d, up) }
        if b.turnTo != nil { return "still climbing out" }
        if P.going != nil || P.mount != nil || P.vehicle != nil || P.downT > 0 {
            return "going \(P.going != nil) mount \(P.mount != nil) vehicle \(P.vehicle != nil) down \(P.downT)"
        }
        let e = simd_distance(g.camPos, v3(P.pos, P.y + 1.6))
        return e > 8 ? String(format: "the eye is %.0f m away", e) : nil
    }
    private static func answers() -> Bool {
        let s = P.pos
        g.vehicles.removeAll {
            if dist($0.pos, s) < 7 {
                $0.node.removeFromParentNode()
                return true
            }
            return false
        }
        for i in 0..<8 {
            let h = P.heading + Float(i) * .pi / 4
            auto(.hatch, s + headingVec(h) * 2.6, h + .pi / 2)
            sim(0.15)
            if g.free(car) != 0 && car.contains(P.pos, 2) { break }
            g.removeCar(car)
        }
        use()
        sim(0.1)
        let ok = P.going != nil || P.vehicle != nil
        if !ok {
            log(
                String(
                    format: "  not answered: %.1f m from it, within reach %@, free side %.0f, mode %@, down %.1f, others near %d",
                    dist(car.pos, P.pos), "\(car.contains(P.pos, 2.1))", g.free(car), "\(g.mode)", P.downT,
                    g.vehicles.filter { dist($0.pos, P.pos) < 7 }.count))
        }
        g.removeCar(car)
        P.going = nil
        return ok
    }
    private static func afresh() {
        let start = g.walkSpot(Missions.bistro)
        bare(start, 0)
        auto(.hatch, start + V2(2.6, 0.5), 0)
        car.mission = false
        use()
        sim(0.2)
        let was = P.going != nil
        again()
        let kept = P.going != nil
        sim(6)
        check(
            was && !kept && P.vehicle == nil,
            "a new game on the way to a car: the way \(kept ? "goes on" : "is forgotten"), \(P.vehicle == nil ? "on foot" : "in the car") after 6 s"
        )
        func out(_ n: String, _ then: () -> Void, _ end: () -> Void) {
            then()
            end()
            let w = whole()
            sim(0.1)
            let w2 = whole(), a = answers()
            check(w == nil && w2 == nil && a, "\(n): " + (w ?? w2 ?? (a ? "stands there whole and answers" : "Use is not answered")))
        }
        func leave(_ k: Kind, _ other: Bool, _ secs: Float) {
            bare(side(1.7, 0), H)
            auto(k, C, H)
            g.board(car!)
            sim(2.5)
            if other {
                let o = g.spawnCar(.van, 1, car.pos - perp(car.fwd) * 2.25, H)
                o.mission = true
            }
            if secs > 0 {
                use()
                sim(secs)
            }
        }
        for (n, k, o, s) in [
            ("out on the driver's side", Kind.hatch, false, Float(0.25)), ("out on the other side", .hatch, true, 0.5),
            ("off the scooter", .scooter, false, 0.2), ("out of the bus", .bus, false, 0.5), ("at the wheel of a car", .hatch, false, 0),
            ("at the wheel of a bus", .bus, false, 0), ("on the scooter", .scooter, false, 0)
        ] { out("new game, \(n)", { leave(k, o, s) }, again) }
        out(
            "new game, half way into a car",
            {
                bare(side(1.7, 0), H)
                auto(.hatch, C, H)
                g.board(car!)
                sim(0.3)
            }, again)
        out(
            "new game, on the ground",
            {
                bare(side(1.7, 0), H)
                P.downT = 1.5
                P.velocity = Street.d * 4
                sim(0.4)
            }, again)
        out(
            "new game, high above",
            {
                bare(side(1.7, 0), H)
                P.y += 14
                P.onGround = false
            }, again)
        out(
            "new game, in a mission, on the scooter",
            {
                bare(side(1.7, 0), H)
                g.missions.index = 0
                g.missions.start(g.missions.list[0])
                leave(.scooter, false, 0)
            }, again)
        for (n, k, s) in [("on the way out", Kind.hatch, Float(0.25)), ("at the wheel of a bus", .bus, 0), ("on the scooter", .scooter, 0)]
        {
            for how in [0, 1] {
                out(
                    "\(how == 0 ? "arrested" : "in hospital"), \(n)", { leave(k, false, s) },
                    {
                        g.over(how)
                        sim(8, until: { !P.gone })
                    })
            }
        }
        out(
            "arrested on the way to a car",
            {
                bare(side(1.7, -1.5), H)
                auto(.hatch, C, H)
                use()
                sim(0.1)
            },
            {
                g.over(0)
                sim(8, until: { !P.gone })
            })
        g.missions.reset()
        g.missions.cooldown = 1e9
    }

    // MARK: 6 knocked down on the way
    private static func floored() {
        for d in [Float(0.35), 0.6] {
            bare(side(2.7, -2.4), H)
            auto(.hatch, C, H)
            let v = car!
            v.mission = false
            v.driver = Driver(.cruise, seed: 3)
            v.driver!.limit = 0
            let hit = g.spawnCar(.hatch, 2, side(2.7, -9), H)
            hit.mission = true
            use()
            let asked = { P.going != nil }
            g.tick(1 / 60)
            let was = asked()
            var down = false, n = 0
            sim(
                d * 10,
                until: {
                    if P.downT > 0 { down = true }
                    return down
                },
                each: {
                    n += 1
                    hit.pos.x = P.pos.x - Street.d.x * 0 + (hit.pos.x - P.pos.x)
                    hit.vel = norm(P.pos - hit.pos) * 9
                    v.vel = .zero
                })
            hit.vel = .zero
            g.removeCar(hit)
            P.hp = 100
            let l0 = dist(P.pos, v.pos), going = P.going != nil
            g.tick(1 / 60)
            sim(0.3)
            let held = v.driver?.why == "door"
            sim(6)
            check(
                was && down && !going && !held && P.vehicle == nil,
                String(
                    format: "knocked down on the way to a car, %.1f m from it: the way %@, its driver %@, afterwards %@", l0,
                    going ? "goes on" : "is over", held ? "still waits" : "is free", P.vehicle == nil ? "on foot" : "in the car"))
        }
    }

    // MARK: 7 out of a rolling car
    private static func rolling() {
        bare(side(1.7, 0), H)
        auto(.hatch, C, H)
        g.board(car!, 0)
        car.vel = car.fwd * 4
        g.exitCar()
        let due = g.time + 7
        g.mode = .paused
        g.tick(8)
        g.mode = .play
        g.tick(1 / 60)
        check(P.vehicle === car && g.leaving == due && due - g.time > 6.9, "a queued exit waits through a pause")
        for (k, s) in [(Kind.hatch, Float(1)), (.hatch, -1), (.van, 1), (.bus, -1)] {
            for v0 in [Float(0), 2, 3, 5, 8, -3] {
                bare(side(1.7, 0), H)
                auto(k, C, H)
                let v = car!
                cut(k)
                v.mission = false
                g.board(v)
                sim(2.6)
                if s < 0 && k != .bus {
                    let o = g.spawnCar(.van, 1, v.pos - perp(v.fwd) * 2.3, H)
                    o.mission = true
                }
                v.vel = v.fwd * v0
                use()
                var t: Float = 0, was: Float? = nil, bad = "", out: Float = -1, open: Float = 0, at: Float = -1
                sim(
                    3,
                    until: {
                        t += 1 / 60
                        if P.vehicle != nil { return false }
                        if out < 0 { out = t }
                        guard let b = P.fig.scan else { return true }
                        let h = b.shot.hip, q = V2(h.x, h.z) - v.pos, x = abs(simd_dot(q, perp(v.fwd))), z = simd_dot(q, v.fwd),
                            a = g.doors.first { $0.v === v }?.a.x ?? 0
                        open = max(open, a)
                        if let w = was, w < v.hw - 0.12, x >= v.hw - 0.12 {
                            at = t
                            let c = CarDoor.of(k, g.models, s), to = c.map { $0.hinge.z + 0.1 } ?? 0,
                                from = c.map { $0.hinge.z - $0.reach - 0.2 } ?? 0
                            if a < 0.45 {
                                bad = String(format: "through the shut door, open %.2f, %.1f m ahead of the middle", a, z)
                            } else if z < from || z > to {
                                bad = String(
                                    format: "through the side of it, %.1f m ahead of the middle, the door from %.1f to %.1f", z, from, to)
                            }
                        }
                        was = x
                        return t - out > 1.7
                    })
                if at < 0 && bad.isEmpty {
                    bad =
                        P.vehicle == nil
                        ? "not seen on the way through"
                        : "still in it, free side \(g.free(v)), leaving \(g.leaving > 0), doors cut \(CarDoor.of(k, g.models) != nil) \(CarDoor.of(k, g.models, -1) != nil), \(v.speed) m/s"
                }
                check(
                    bad.isEmpty && P.vehicle == nil,
                    String(format: "out of the %@ at %.0f m/s %@: on foot after %.2f s, ", "\(k)", v0, s > 0 ? "left" : "right", out)
                        + (bad.isEmpty ? (at >= 0 ? String(format: "through the door, %.2f open", open) : "at once") : bad))
            }
        }
    }

    // MARK: 8 the eye while one gets out
    private static func eyes() {
        func trial(_ k: Kind, _ p: V2, _ h: Float, _ yaw: Float, _ pitch: Float, _ mode: Int, into: Bool) -> (
            inside: Int, step: Float, wall: Int
        ) {
            bare(p + V2(0, 40), h)
            here(p - perp(headingVec(h)) * (k == .bus ? -2.2 : 1.8) + headingVec(h) * (k == .bus ? BusCar.driver.z : 0), h)
            auto(k, p, h)
            let v = car!
            cut(k)
            v.mission = false
            g.camMode = mode
            func fix() {
                g.sinceMouse = 0
                g.yaw = wrapPi(h + yaw)
                g.pitch = pitch
            }
            var was = g.camPos
            if !into {
                g.board(v, 0)
                sim(2.2, each: fix)
                use()
                sim(
                    3, until: { P.vehicle == nil },
                    each: {
                        fix()
                        was = g.camPos
                    })
                if P.vehicle != nil { return (99, 0, 0) }
            } else {
                sim(1.2, each: fix)
                was = g.camPos
                g.board(v, 0)
            }
            let home = g.city.insideBuilding(V2(was.x, was.z))
            var inside = 0, step: Float = 0, wall = 0
            sim(
                1.3,
                until: {
                    let c = g.camPos, q = V2(c.x, c.z)
                    let far = simd_distance(c, was)
                    if far > 0.9 {
                        log(
                            String(
                                format:
                                    "  jump of %.2f m: %@ yaw %.0f pitch %.2f mode %d, glide %.2f over %@, eye %.1f/%.1f/%.1f from %.1f/%.1f/%.1f, %.1f m from the head",
                                far, "\(k)", yaw * 57.3, pitch, mode, g.driftT, "\(g.over)", simd_dot(q - v.pos, perp(v.fwd)), c.y,
                                simd_dot(q - v.pos, v.fwd), simd_dot(V2(was.x, was.z) - v.pos, perp(v.fwd)), was.y,
                                simd_dot(V2(was.x, was.z) - v.pos, v.fwd), g.camDist))
                    }
                    step = max(step, far)
                    was = c
                    if v.contains(q, 0) && c.y > v.y && c.y < v.y + v.spec.H {
                        if inside == 0 {
                            log(
                                String(
                                    format:
                                        "  inside: %@ yaw %.0f pitch %.2f mode %d, glide %.2f over %@, eye %.1f/%.1f/%.1f, %.2f m from the head",
                                    "\(k)", yaw * 57.3, pitch, mode, g.driftT, "\(g.over)", simd_dot(q - v.pos, perp(v.fwd)), c.y,
                                    simd_dot(q - v.pos, v.fwd), g.camDist))
                        }
                        inside += 1
                    }
                    if g.city.insideBuilding(q) {
                        if wall == 0 {
                            log(
                                String(
                                    format:
                                        "  in a house: %@ yaw %.0f pitch %.2f mode %d, glide %.2f over %@, eye %.1f/%.1f/%.1f, %.2f m from the head",
                                    "\(k)", yaw * 57.3, pitch, mode, g.driftT, "\(g.over)", simd_dot(q - v.pos, perp(v.fwd)), c.y,
                                    simd_dot(q - v.pos, v.fwd), g.camDist))
                        }
                        wall += 1
                    }
                    return false
                }, each: fix)
            if home || g.city.insideBuilding(V2(g.camPos.x, g.camPos.z)) { wall = 0 }
            return (inside, step, wall)
        }
        // beside a wall on the right, where the bus's doors are
        let f = perp(wallN), left = simd_dot(perp(f), -wallN) > 0 ? f : -f, W = wallP + wallN * (Spec.all[.bus]!.W / 2 + 1.7)
        for (n, k, p, h, into) in [
            ("out of a bus in the open", Kind.bus, C, H, false), ("out of a bus beside a wall", .bus, W, headingOf(left), false),
            ("into a bus", .bus, C, H, true), ("out of a van", .van, C, H, false), ("out of a car", .hatch, C, H, false)
        ] {
            var bad = 0, all = 0, frames = 0, worst: Float = 0, note = "", jumps = 0, walls = 0
            for y in 0..<12 {
                for (i, q) in [Float(0.0), 0.12, 0.45, -0.25].enumerated() {
                    let m = (y + i) % 3, r = trial(k, p, h, Float(y) * .pi / 6, q, m, into: into)
                    all += 1
                    if r.inside > 0 {
                        bad += 1
                        frames += r.inside
                    }
                    if r.step > 0.9 { jumps += 1 }
                    walls += r.wall > 0 ? 1 : 0
                    if r.step > worst {
                        worst = r.step
                        note = "\(y * 30) degrees, \(q)"
                    }
                }
            }
            check(
                bad == 0 && jumps == 0 && walls == 0,
                String(
                    format:
                        "%@: the eye is inside it in %d of %d tries (%d pictures), jumps in %d, in a house in %d; the longest step from one picture to the next %.2f m (%@)",
                    n, bad, all, frames, jumps, walls, worst, note))
        }
    }

    // MARK: 9 to the bus from behind
    private static func behind() {
        var inn = 0, all = 0, long: Float = 0, bad: [String] = []
        let hl = Spec.all[.bus]!.L / 2
        var from: [(Float, Float)] = []
        for z in stride(from: -hl - 1, through: hl + 1, by: 1.5) { from += [(2.0, z), (-2.0, z)] }
        from += [(3.2, -5), (-3.2, -5), (1, -hl - 1.2), (-1, -hl - 1.2), (1, hl + 1.2)]
        for (x, z) in from {
            bare(side(x, z), H)
            auto(.bus, C, H)
            let v = car!
            v.mission = false
            if !v.contains(P.pos, 2.1) || dist(v.pos, P.pos) > v.hl + 2.4 { continue }
            use()
            all += 1
            var t: Float = 0
            sim(
                8,
                until: {
                    t += 1 / 60
                    return P.vehicle != nil || P.going == nil
                })
            if P.vehicle === v {
                inn += 1
                long = max(long, t)
            } else {
                bad.append(String(format: "%.1f/%.1f after %.1f s", x, z, t))
            }
        }
        check(
            inn == all && all > 14,
            String(format: "into a standing bus from %d of %d places round it, at most %.1f s", inn, all, long)
                + (bad.isEmpty ? "" : "; not from (left, ahead) " + bad.joined(separator: ", ")))
        for (x, z) in [(Float(-2), Float(-5)), (2, -5), (-2, 0)] {
            bare(side(x, z), H)
            auto(.bus, C, H)
            let v = car!
            v.mission = false
            v.driver = Driver(.race, seed: 1)
            use()
            var t: Float = 0
            sim(
                8,
                until: {
                    t += 1 / 60
                    return P.vehicle != nil || P.going == nil
                }, each: { v.vel = v.fwd * min(6, 2 + t * 2) })
            check(
                P.vehicle == nil && P.going == nil && t < 5 && t > 0.5,
                String(
                    format: "a bus that drives away: %@ after %.1f s, %.0f m away", P.going == nil ? "given up" : "still after it", t,
                    dist(v.pos, P.pos)))
        }
    }

    // MARK: 10 the front door of a bus at its stop
    static func halted(_ p: (V2, V2) -> V2) -> Vehicle? {
        guard let h = g.life.errands.halts.first else { return nil }
        let at = h.p - h.d * 5.8 - perp(h.d) * 2.55
        bareAt(p(at, h.d), headingOf(-perp(h.d)))
        auto(.bus, at, headingOf(h.d))
        let v = car!,
            k = Cruise(
                leg: .init(edge: h.edge, from: h.from, to: 0, lane: 0, x0: 0, x1: 1),
                next: .init(edge: h.edge, from: h.from, to: 0, lane: 0, x0: 0, x1: 1), x: 0, v0: 1, seed: 1)
        v.mission = false
        v.wake()
        v.driver = Driver(.cruise, seed: 1)
        v.driver!.limit = 0
        v.driver!.cruise = k
        k.stopped = 1
        g.life.errands.step(0.01)
        return v
    }
    private static func bareAt(_ p: V2, _ h: Float) { bare(p, h) }
    /// what shows at the front opening: the leaves that slide (how far open), and the one on hinges
    static func front(_ v: Vehicle) -> (slides: Float?, hinged: Float?) {
        let w = g.life.errands.wings[v.id], a = w?.leaves.first?.0, shown = a.map { $0.parent?.isHidden == false && !$0.isHidden } ?? false,
            d = g.doors.first { $0.v === v }
        return (shown ? w!.k : nil, d.flatMap { $0.node.isHidden ? nil : $0.a.x })
    }
    private static func leaves() {
        let E = g.life.errands
        for (n, wait, shut, late) in [
            ("doors open", Float(1.6), false, false), ("doors opening", 0.4, false, false),
            ("about to leave, doors closing", 1.6, true, false), ("doors shut", 0, false, false),
            ("the bus arrives while she pulls the door", 0, false, true)
        ] {
            guard let v = halted({ $0 + perp($1) * 2.9 + $1 * 4.0 }), let k = v.driver?.cruise else {
                check(false, "a bus stop")
                return
            }
            func stay() {
                if v.driver != nil {
                    v.vel = .zero
                    k.stopped = 1
                }
            }
            if wait > 0 {
                E.arrive(v, k)
                sim(wait, each: stay)
            }
            if shut {
                E.leave(v)
                sim(0.35, each: stay)
            }
            let first = front(v)
            use()
            var both = 0, blink = 0, t: Float = 0, inAt: Float = -1, most: Float = 0, was = first.slides ?? 0, called = false
            sim(
                8,
                until: {
                    t += 1 / 60
                    let f = front(v), wide = max(f.slides ?? 0, (f.hinged ?? 0) / 0.9)
                    if f.slides != nil && f.hinged != nil { both += 1 }
                    if was > 0.5 && wide < was - 0.3 { blink += 1 }
                    was = wide
                    most = max(most, wide)
                    if P.vehicle === v && inAt < 0 { inAt = t }
                    if late && !called && g.doors.contains(where: { $0.v === v }) {
                        called = true
                        E.arrive(v, k)
                    }
                    return inAt > 0 && t - inAt > 4
                }, each: stay)
            let end = front(v)
            check(
                both == 0 && blink == 0 && inAt > 0 && end.slides == nil && end.hinged == nil,
                String(
                    format: "taking the bus, %@: two doors at the front in %d pictures, sudden changes %d, in after %.1f s, afterwards %@",
                    n, both, blink, inAt, end.slides == nil && end.hinged == nil ? "shut" : "still open"))
            for p in g.peds { g.removePed(p) }
            g.peds.removeAll()
        }
    }

    // MARK: two of these at once
    /// a new game while officers are out, a fall beside an open bus, out of a rolling car beside a wall, a near version given back while a door stands open, taken away from an open bus, somebody close behind
    private static func mixed() {
        let E = g.life.errands
        for lv in [0, 2] {
            bare(side(1.7, 0), H)
            let (v, o) = onFoot(45, 20)
            g.heat = lv == 0 ? 10 : 30
            beat(0.6)
            if lv == 0 {
                g.heat = 0
                beat(1)
            }
            let out = g.onDuty(o) && !o.removed
            again()
            let w = whole()
            g.popT = 0
            sim(25)
            let left = !o.removed && v.driver == nil && !v.contains(o.pos, 0.6),
                loud = g.vehicles.contains { $0.kind == .police && $0.siren }
            check(
                out && w == nil && !left && !loud && !P.gone && P.hp == 100 && g.heat == 0,
                "a new game while an officer \(lv == 0 ? "walks back to his car" : "is after her"): \(w ?? "she stands there whole"), 25 s later the officer \(left ? "stands about" : "is back or gone"), siren \(loud), \(P.gone ? "arrested" : "free")"
            )
        }
        // knocked over between the open leaves of a bus
        if let v = halted({ $0 + perp($1) * 2.9 + $1 * 4.0 }), let k = v.driver?.cruise {
            func stay() {
                if v.driver != nil {
                    v.vel = .zero
                    k.stopped = 1
                }
            }
            E.arrive(v, k)
            sim(1.6, each: stay)
            use()
            sim(3, until: { g.doors.contains { $0.v === v } }, each: stay)
            let open = g.doors.contains { $0.v === v }
            P.downT = 1.5
            P.velocity = -Street.d * 2
            sim(5, each: stay)
            let still = P.vehicle == nil && P.going == nil
            use()
            var t: Float = 0
            sim(
                8,
                until: {
                    t += 1 / 60
                    return P.vehicle === v
                }, each: stay)
            let inn = P.vehicle === v
            sim(4)
            let end = front(v)
            check(
                open && still && inn && g.doors.isEmpty && end.slides == nil && end.hinged == nil,
                "knocked over at the open doors of a bus: \(still ? "she stays outside" : "she goes on by herself"), asked again \(inn ? String(format: "in it after %.1f s", t) : "not in it"), then \(g.doors.isEmpty && end.slides == nil ? "all doors shut" : "a door open")"
            )
        } else {
            check(false, "a bus stop")
        }
        // rolling along a wall: no room at the wheel, then none on either side
        let f = perp(wallN), hd = headingOf(simd_dot(-perp(f), -wallN) > 0 ? f : -f)
        let F = headingVec(hd), row: V2 = wallP + wallN * (Spec.all[.hatch]!.W / 2 + 0.50)
        var way: (Float, Float) = (0, 5)
        func open(_ a: Float, _ s: Float) -> Bool {
            for k in 0...32 {
                let p: V2 = row + F * (a + (Float(k) * 0.25 - 2) * s)
                if g.city.resolve(p, 1.25) != nil || g.city.raycast(p, p - wallN * 1.9) >= 1 { return false }
            }
            return true
        }
        // a stretch of wall with nothing in the way
        search: for i in 0..<64 {
            let a = Float(i / 2) * 0.5 * (i % 2 == 0 ? 1 : -1)
            for s in [Float(1), -1] where open(a, s) {
                way = (a, s * 5)
                break search
            }
        }
        for both in [false, true] {
            let at = row + F * way.0
            bare(at + wallN * 1.7, hd)
            auto(.hatch, at, hd)
            let v = car!
            cut(.hatch)
            g.board(v, 0)
            sim(2.2)
            if both {
                for i in 0..<3 {
                    let o = g.spawnCar(.van, 1, at + wallN * 2.35 + F * (Float(i) * 5.4 - 5.4), hd)
                    o.mission = true
                }
            }
            v.vel = v.fwd * way.1
            let rolled = v.pos, side = g.free(v)
            use()
            var t: Float = 0, asked = 0, step: Float = 0, was = g.camPos, house = 0
            sim(
                9,
                until: {
                    step = max(step, simd_distance(g.camPos, was))
                    was = g.camPos
                    if g.city.insideBuilding(V2(was.x, was.z)) { house += 1 }
                    t += 1 / 60
                    if P.vehicle == nil { return true }
                    if len(v.vel) < 0.3 && g.leaving == 0 && asked == 0 {
                        asked = 1
                        use()
                    }
                    return false
                })
            let on = P.vehicle == nil, wall = simd_dot(P.pos - v.pos, wallN) < 0
            sim(
                1.5,
                until: {
                    step = max(step, simd_distance(g.camPos, was))
                    was = g.camPos
                    if g.city.insideBuilding(V2(was.x, was.z)) { house += 1 }
                    return false
                })
            let stuck =
                g.city.insideBuilding(P.pos) || g.city.resolve(P.pos, 0.30) != nil || g.vehicles.contains { $0.out(P.pos, 0.15) != nil }
            let far = dist(v.pos, rolled)
            check(
                on && !stuck && !wall && house == 0 && step < 0.9 && far > 0.8,
                String(
                    format:
                        "out of a car that rolls along a wall%@: %@ after %.1f s, %@, the eye in the house in %d pictures, its longest step %.2f m",
                    both ? " with vans on the other side" : "", on ? "out" : "still in it", t,
                    stuck ? "stuck" : (wall ? "between car and wall" : "clear of wall and cars"), house, step))
            log(
                String(
                    format: "  it rolled %.1f m from %.1f, free side at first %.0f, %.2f m off the wall", far, way.0, side,
                    simd_dot(v.pos - wallP, wallN)))
        }
        // the finest body goes while its door stands open
        do {
            bare(side(1.7, 0), H)
            auto(.hatch, C, H)
            let v = car!
            v.mission = false
            v.driver = Driver(.cruise, seed: 3)
            v.driver!.limit = 0
            var others: [Vehicle] = []
            for (i, k) in [Kind.sedan, .van, .sport, .bus, .police].enumerated() {
                let o = g.spawnCar(k, 2, C + Street.d * Float(12 + i * 13), H)
                o.mission = true
                others.append(o)
            }
            func eye(_ o: Vehicle) -> V3 { v3(o.pos, o.y + 1.5) }
            for o in others { g.models.settle([o], eye(o)) }
            g.models.settle([v], eye(v))
            cut(.hatch)
            use()
            sim(4, until: { g.doors.first { $0.v === v }?.a.x ?? 0 > 0.4 })
            let open = g.doors.first { $0.v === v } != nil, full = v.models.bodies[Kind.hatch.rawValue * 2]!
            let n0 = g.models.nearSize
            var given = false
            for i in 0..<(CarModels.patience + 60 * 30) {
                autoreleasepool { g.models.arrive([others[i % others.count]], eye(others[i % others.count])) }
                if full.lods[0].version == full.lods[1].version {
                    given = true
                    break
                }
            }
            sim(4) { if v.driver != nil { v.vel = .zero } }
            func intact() -> Bool {
                v.swing == nil && v.shell.lodSource == nil && v.shell.geometry === full.lods[0] && v.shell.lods.count == full.lods.count - 1
                    && v.mirrors.isEmpty && !g.doors.contains { $0.v === v }
            }
            let whole1 = intact()
            if P.vehicle == nil {
                cut(.hatch)
                use()
                sim(6, until: { P.vehicle === v }, each: { if v.driver != nil { v.vel = .zero } })
            }
            let a = P.vehicle === v
            sim(3)
            cut(.hatch)
            use()
            sim(2.5, until: { P.vehicle == nil })
            let b = P.vehicle == nil && g.doors.contains { $0.v === v }
            sim(3)
            let whole2 = intact()
            check(
                open && given && a && whole1 && b && whole2,
                "the finest body is given back while its door is open (\(n0 >> 20) MB of them): open \(open), given back \(given), car whole once it is shut \(whole1); in it \(a), out by the door again \(b), car whole \(whole2)"
            )
        }
        // taken away from a bus whose doors are still open: neither the door nor the bus may stay for ever
        weak var lost: Vehicle?
        do {
            if let v = halted({ $0 + perp($1) * 2.9 + $1 * 4.0 }), let k = v.driver?.cruise {
                E.arrive(v, k)
                sim(1.6) {
                    v.vel = .zero
                    k.stopped = 1
                }
                use()
                sim(
                    5, until: { P.vehicle === v },
                    each: {
                        if v.driver != nil {
                            v.vel = .zero
                            k.stopped = 1
                        }
                    })
                lost = v
            }
        }
        let had = lost != nil && P.vehicle === lost && !g.doors.isEmpty
        g.exitCar(force: true)
        for v in g.vehicles where v === lost { g.removeCar(v) }
        car = nil
        sim(8)
        check(
            had && g.doors.isEmpty && lost == nil,
            "a bus that is taken away with its doors open: doors kept \(g.doors.count), the bus \(lost == nil ? "is gone" : "is kept")")
        // out of a car with a van close behind, over which the eye was lifted
        for (n, y) in [("ahead", Float(0)), ("aside", 0.5)] {
            bare(side(1.8, 0), H)
            auto(.hatch, C, H)
            let v = car!
            let o = g.spawnCar(.van, 1, C - Street.d * (v.hl + Spec.all[.van]!.L / 2 + 1.2), H)
            o.mission = true
            cut(.hatch)
            func fix() {
                g.sinceMouse = 0
                g.yaw = wrapPi(H + y)
                g.pitch = 0.08
            }
            g.board(v, 0)
            sim(2.5, each: fix)
            let up = g.camOver
            use()
            var was = g.camPos
            sim(
                3, until: { P.vehicle == nil },
                each: {
                    fix()
                    was = g.camPos
                })
            var step = simd_distance(g.camPos, was), first = step
            was = g.camPos
            if P.vehicle != nil { first = 99 }
            sim(
                1.3,
                until: {
                    step = max(step, simd_distance(g.camPos, was))
                    was = g.camPos
                    return false
                }, each: fix)
            check(
                first < 0.3 && step < 0.9,
                String(
                    format:
                        "out of a car with a van behind it, looking %@: the eye was lifted by %.2f m, its first step %.2f m, the longest %.2f m",
                    n, up, first, step))
        }
        // where the eye is held off the ground it still looks at the same point
        bare(side(1.7, 0), H)
        var off: Float = 0
        for p in [Float(-0.7), -0.4, 0, 0.6] {
            sim(1.2) {
                g.sinceMouse = 0
                g.yaw = H
                g.pitch = p
            }
            let q = clampf(p, -0.7, 1.1), d = V3(sin(H) * cos(q), -sin(q), cos(H) * cos(q)),
                to = v3(P.pos, P.y + 1.62) + v3(perp(headingVec(H)) * 0.28, 0) + d * 30
            off = max(off, simd_distance(g.lookAt, to))
        }
        check(off < 0.01, String(format: "the look from the street, up and down: at most %.2f m off the old aim, 30 m away", off))
    }

    // MARK: the same as film strips, for `step pics:`
    static func doorTries() -> [Try] {
        func sd(_ s: Float, _ b: Float) -> V2 { C - perp(Street.d) * s + Street.d * b }
        func use(_ x: Float, _ at: [Float]) { for a in at where moment(x, a) { g.input.hit("use") } }
        var t: [Try] = []
        for (nm, yaw, p) in [
            ("busback", Float(0), Float(0.12)), ("busright", -.pi / 2, 0), ("busleft", .pi / 2, 0), ("busfront", .pi, 0.12),
            ("busslant", -0.8, 0.05)
        ] {
            t.append(
                Try(
                    name: nm,
                    set: {
                        here(sd(-2.2, 3.5), H)
                        auto(.bus, C, H)
                    },
                    keys: { x in
                        if moment(x, 0.1) { g.board(car, 0) }
                        g.sinceMouse = 0
                        g.yaw = wrapPi(H + yaw)
                        g.pitch = p
                        use(x, [2.4])
                    }, end: 4, from: 2.4, every: 0.075, count: 14, side: -1, wide: 50, far: 6))
        }
        for (nm, yaw) in [("buswallback", Float(0)), ("buswallright", -Float.pi / 2), ("buswallleft", .pi / 2)] {
            t.append(
                Try(
                    name: nm,
                    set: {
                        let f = perp(wallN), d = simd_dot(perp(f), -wallN) > 0 ? f : -f, p = wallP + wallN * (Spec.all[.bus]!.W / 2 + 1.7)
                        here(p + perp(d) * 2.2 + d * 3.5, headingOf(d))
                        auto(.bus, p, headingOf(d))
                    },
                    keys: { x in
                        if moment(x, 0.1) { g.board(car, 0) }
                        g.sinceMouse = 0
                        g.yaw = wrapPi(car.heading + yaw)
                        g.pitch = 0.06
                        use(x, [2.4])
                    }, end: 4, from: 2.4, every: 0.075, count: 14, side: -1, wide: 50, far: 6))
        }
        for (nm, v0) in [("rollout3", Float(3)), ("rollout5", 5), ("rollout8", 8)] {
            t.append(
                Try(
                    name: nm,
                    set: {
                        here(sd(1.7, -0.6), H)
                        auto(.hatch, C, H)
                    },
                    keys: { x in
                        if moment(x, 0.1) { g.board(car) }
                        if moment(x, 2.4) { car.vel = car.fwd * v0 }
                        use(x, [2.4])
                    }, end: 4, from: 2.4, every: 0.08, count: 14, wide: 50, far: 5))
        }
        for (nm, w) in [("busstop", Float(1.6)), ("busopening", 0.4)] {
            t.append(
                Try(
                    name: nm, set: { _ = halted { $0 + perp($1) * 2.9 + $1 * 4.0 } },
                    keys: { x in
                        if let k = car.driver?.cruise {
                            car.vel = .zero
                            k.stopped = 1
                            if moment(x, 0.1) { g.life.errands.arrive(car, k) }
                        }
                        use(x, [0.1 + w])
                    }, end: w + 4, from: w, every: 0.17, count: 16, side: -1, wide: 46, far: 7))
        }
        return t
    }
}

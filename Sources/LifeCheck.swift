import AppKit
import simd

/// Repeatable traffic checks. For example, use `--test <folder> traffic "block;1;13"`.
extension SelfTest {
    static func cpuMain() -> Double {
        var t = timespec()
        clock_gettime(CLOCK_THREAD_CPUTIME_ID, &t)
        return Double(t.tv_sec) + Double(t.tv_nsec) * 1e-9
    }
    static func cpuAll() -> Double {
        var t = timespec()
        clock_gettime(CLOCK_PROCESS_CPUTIME_ID, &t)
        return Double(t.tv_sec) + Double(t.tv_nsec) * 1e-9
    }
    static func scene2(_ p: V2, _ h: Float, _ hour: Float, _ rain: Float, _ seed: Int) {
        g.rng = RNG(UInt64(seed))
        g.missions.lines = []
        g.missions.cooldown = 1e9
        g.missions.waypoint = nil
        g.sky.hour = hour
        g.dayRate = 0
        g.fixedRain = rain
        g.sky.stale = true
        noHud = true
        for q in g.peds where !q.mission { g.removePed(q) }
        g.peds.removeAll { $0.removed }
        g.vehicles.removeAll {
            $0.node.removeFromParentNode()
            return true
        }
        g.fresh = true
        g.player.pos = p
        g.player.y = City.ground(p) + g.curbHeight(p)
        g.player.heading = h
        g.yaw = h
        g.pitch = 0.05
        g.sinceMouse = 9
        g.popT = 0
        for _ in 0..<60 { g.populate() }
        g.fresh = false
        g.life.cafes.anew()
        g.player.hp = 1e6
        sim(0.2)
    }
    final class Pops {
        var people = Set<ObjectIdentifier>(), cars = Set<Int>(), props = Set<Int>(), first = true, t: Float = 0, n = 0, hold: [Ped] = []
        var ped: [Float] = [], car: [Float] = [], parked: [Float] = [], prop: [Float] = [], notes: [String] = [], gonePed = 0, goneCar = 0,
            visPed: [ObjectIdentifier: Bool] = [:], visCar: [Int: (Bool, V2)] = [:], where0: [ObjectIdentifier: V2] = [:]
        var seats: [Int: (Int, Int, Int)] = [:]
        func step(_ dt: Float) {
            t += dt
            if t < 0.0999 { return }
            t = 0
            n += 1
            let cam = V2(g.camPos.x, g.camPos.z)
            var now = Set<ObjectIdentifier>(), nv: [ObjectIdentifier: Bool] = [:], nw: [ObjectIdentifier: V2] = [:]
            for p in g.peds where p.role == .civ && !p.mission && !p.fig.node.isHidden {
                let i = ObjectIdentifier(p), vis = Probe.seen(p.pos, 1.2)
                now.insert(i)
                nv[i] = vis
                nw[i] = p.pos
                if !first && !people.contains(i) {
                    hold.append(p)
                    if vis && !g.vehicles.contains(where: { $0.contains(p.pos, 0.6) })
                        && !g.city.doors.contains(where: { dist($0.p, p.pos) < 1.3 })
                    {
                        let d = dist(p.pos, cam)
                        ped.append(d)
                        if notes.count < 10 { notes.append(String(format: "person %.0f m%@", d, p.spot >= 0 ? " seated/chatting" : "")) }
                    }
                }
            }
            for (i, v) in visPed where v && !now.contains(i) {
                let q = where0[i]!
                if !g.vehicles.contains(where: { $0.contains(q, 0.6) }) && !g.city.doors.contains(where: { dist($0.p, q) < 1.3 }) {
                    gonePed += 1
                }
            }
            people = now
            visPed = nv
            where0 = nw
            var nc = Set<Int>(), nvc: [Int: (Bool, V2)] = [:]
            for v in g.vehicles {
                let vis = Probe.seen(v.pos, 0.8)
                nc.insert(v.id)
                nvc[v.id] = (vis, v.pos)
                if !first && !cars.contains(v.id) && vis {
                    let d = dist(v.pos, cam)
                    if v.slot != nil {
                        parked.append(d)
                    } else {
                        car.append(d)
                        if notes.count < 10 { notes.append(String(format: "%@ %.0f m", v.spec.name, d)) }
                    }
                }
            }
            for (i, v) in visCar where v.0 && !nc.contains(i) { goneCar += 1 }
            cars = nc
            visCar = nvc
            var np = Set<Int>()
            for (k, o) in g.props {
                np.insert(k)
                if !first && !props.contains(k) && Probe.seen(o.p, 0.5) { prop.append(dist(o.p, cam)) }
            }
            props = np
            for T in g.city.cafes where dist(T.mid, cam) < 150 && Probe.seen(T.mid + T.out, 1.2) {
                let d = dist(T.mid, cam), b = d < 25 ? 0 : (d < 50 ? 1 : (d < 74 ? 2 : (d < 100 ? 3 : 4))),
                    on = (T.first..<T.last).filter { g.usedSpots.contains($0) }.count
                let o = seats[b] ?? (0, 0, 0)
                seats[b] = (o.0 + on, o.1 + T.last - T.first, o.2 + (on == 0 ? 1 : 0))
            }
            first = false
        }
        func band(_ a: [Float]) -> String {
            "\(a.count) (under 40 m \(a.filter { $0 < 40 }.count), 40-80 m \(a.filter { $0 >= 40 && $0 < 80 }.count), beyond \(a.filter { $0 >= 80 }.count), nearest \(Int(a.min() ?? -1)))"
        }
        func report(_ s: String) {
            log(
                "\(s): \(n / 10) s; appeared in view: people \(band(ped)); moving vehicles \(band(car)); parked \(band(parked)); objects \(band(prop)); vanished in view: people \(gonePed), vehicles \(goneCar)"
            )
            log("   " + notes.joined(separator: "; "))
            log(
                "   chairs taken at cafés in view, by distance: "
                    + (0..<5).compactMap { b in
                        seats[b].map {
                            "\(["<25", "25-50", "50-74", "74-100", "100-150"][b]) m \(Int(Float($0.0) / Float(max($0.1, 1)) * 100))%"
                        }
                    }.joined(separator: ", "))
        }
    }
    /// walks (or runs) along a pavement, round the whole block
    static func roam(_ secs: Float, _ run: Bool) {
        guard let w0 = g.life.adoptWay(g.player.pos) else {
            check(false, "no pavement")
            return
        }
        let w = w0
        var u: Float = 0, last = g.player.pos, slow: Float = 0
        let ps = Pops()
        var len0: Float = 0
        g.input.shift = run
        sim(
            secs, [13],
            each: {
                let p = g.player.pos
                if let (a, _) = w.project(p) {
                    let r = w.room(a + 3, u, false)
                    let x = clampf(u, r?.0 ?? 0, r?.1 ?? 0)
                    g.yaw = headingOf(w.at(a + 3, x) - p)
                    g.sinceMouse = 0
                }
                let m = dist(p, last)
                len0 += m
                if m < 0.01 {
                    slow += 1 / 60
                    if slow > 0.6 {
                        u = u > 0 ? -1.2 : 1.2
                        slow = 0
                    }
                } else {
                    slow = 0
                }
                last = p
                ps.step(1 / 60)
            })
        g.input.shift = false
        ps.report(String(format: "%@ round the block, %.0f m", run ? "running" : "walking", len0))
    }
    /// carried along by an ordinary driver
    static func ride(_ secs: Float) {
        let P = g.player
        guard
            let v = g.vehicles.filter({ $0.driver?.mode == .cruise && $0.kind == .hatch || $0.kind == .sedan && $0.driver != nil }).min(
                by: { dist($0.pos, P.pos) < dist($1.pos, P.pos) })
        else {
            check(false, "no car")
            return
        }
        let d = v.driver
        v.driver = nil
        P.vehicle = v
        P.fig.node.isHidden = true
        g.autopilot = d
        let ps = Pops()
        var km: Float = 0, whys: [String: Float] = [:]
        sim(1)
        sim(
            secs,
            each: {
                km += v.speed / 60
                if v.speed < 0.25, let d { whys[d.why, default: 0] += 1 / 60 }
                g.yaw = v.heading
                ps.step(1 / 60)
            })
        ps.report(String(format: "in a car, %.0f m", km))
        log(
            "   the driver stood for: " + whys.sorted { $0.value > $1.value }.map { "\($0.key) \(Int($0.value)) s" }.joined(separator: ", ")
        )
        g.autopilot = nil
        P.vehicle = nil
    }

    static func roadway(_ a: String) {
        let f = a.split(separator: ";", omittingEmptySubsequences: false).map(String.init), what = f[0],
            v = f.dropFirst().map { Float($0) ?? 0 }, seed = v.count > 0 ? Int(v[0]) : 1, hour = v.count > 1 && v[1] > 0 ? v[1] : 13
        begin()
        let start = Street.at(75, -11)
        switch what {
        case "roam":
            scene2(start, headingOf(Street.d), hour, 0, seed)
            sim(10)
            roam(75, false)
            scene2(start, headingOf(Street.d), hour, 0, seed + 1)
            sim(10)
            roam(45, true)
            scene2(start, headingOf(Street.d), hour, 0, seed + 2)
            sim(5)
            ride(75)
        case "rain":
            scene2(start, headingOf(Street.d), hour, 0, seed)
            sim(20)
            func tell(_ s: String) {
                let q = g.peds.filter { $0.role == .civ && !$0.mission && !$0.fig.node.isHidden },
                    w = q.filter { $0.spot < 0 && ($0.state == .walk) && !($0.mind?.own ?? false) },
                    near = w.filter { dist($0.pos, g.player.pos) < 60 }
                func um(_ p: Ped) -> Bool {
                    !(p.fig.scan?.level[1].children.isEmpty ?? true) && p.fig.scan?.reach[1] != nil && p.mind?.errand != .smoke
                }
                log(
                    "\(s): umbrellas \(near.filter(um).count) of \(near.count) on foot within 60 m; at café tables \(q.filter { $0.fig.scene == "sit" }.count); sheltering \(q.filter { $0.mind?.errand == .shelter }.count) (standing \(q.filter { $0.mind?.errand == .shelter && $0.mind?.mode == .rest }.count))"
                )
            }
            tell("dry")
            g.fixedRain = 0.9
            for k in [2, 10, 18, 30, 30, 30, 60] {
                sim(Float(k))
                tell("rain, \(k) s more")
            }
            g.fixedRain = 0
            for k in [2, 28, 30, 60] {
                sim(Float(k))
                tell("dry again, \(k) s more")
            }
        case "errand":
            scene2(start, headingOf(Street.d), hour, 0, seed)
            sim(20)
            var n = 0, none = 0, by: [String: Int] = [:], road = 0, off = 0, hero = 0, heroSit = 0, heroWalk = 0, heroStand = 0, frames = 0,
                where1: [String: Int] = [:]
            var loops: [ObjectIdentifier: (Ped, Float)] = [:]
            for _ in 0..<1200 {
                sim(0.1)
                frames += 1
                for p in g.peds where p.role == .civ && !p.mission && !p.fig.node.isHidden {
                    let s = Street.s(p.pos), y = Street.n(p.pos)
                    if s > 0 && s < 151 && abs(y) < 14.5 {
                        hero += 1
                        if p.spot >= 0 || p.fig.scene == "sit" {
                            if p.fig.scene == "sit" { heroSit += 1 } else { heroStand += 1 }
                        } else if p.speed > 0.3 {
                            heroWalk += 1
                        } else {
                            heroStand += 1
                        }
                    }
                    if p.state != .walk || p.spot >= 0 { continue }
                    guard let m = p.mind, !m.own else { continue }
                    let lead = m.friend?.mind ?? m
                    n += 1
                    let e =
                        lead.errand == .none
                        ? (lead.trip.map { "on the way to \($0.kind == .none ? "another street" : $0.name)" }
                            ?? (lead.link != nil ? "crossing the road" : "nothing")) : "\(lead.errand)"
                    by[e, default: 0] += 1
                    if e == "nothing" { none += 1 }
                    loops[ObjectIdentifier(p), default: (p, 0)].1 += 0.1
                    if g.city.roads.onRoad(p.pos) {
                        road += 1
                        let ok = g.life.links.contains { l in
                            let q = p.pos - l.p, r = norm(l.b - l.a)
                            return abs(simd_dot(q, l.d)) < l.half + 0.35 && abs(simd_dot(q, r)) < l.w * 0.5 + 0.4
                        }
                        if !ok {
                            off += 1
                            where1[
                                "\(m.mode)\(m.across ? " across" : "")\(m.friend != nil ? " friend" : "") s \(Int(s / 10) * 10) n \(Int(y / 5) * 5)\(m.way?.project(p.pos).map { q in String(format: " kerb %.1f", m.way.kerb[Int(q.0) % m.way.N] - q.1) } ?? "")",
                                default: 0] += 1
                        }
                    }
                }
            }
            log(
                "what walkers have in mind, share of time: "
                    + by.sorted { $0.value > $1.value }.map { "\($0.key) \(Int((Float($0.value) / Float(max(n, 1)) * 100).rounded()))%" }
                    .joined(separator: ", "))
            log(
                String(
                    format: "on the boulevard on average: %.1f people, seated %.1f, standing %.1f, walking %.1f",
                    Float(hero) / Float(frames), Float(heroSit) / Float(frames), Float(heroStand) / Float(frames),
                    Float(heroWalk) / Float(frames)))
            log(
                String(format: "on a roadway: %d samples, outside every crossing %.1f%%: ", road, Float(off) / Float(max(road, 1)) * 100)
                    + where1.sorted { $0.value > $1.value }.prefix(16).map { "\($0.key) \($0.value)" }.joined(separator: ", "))
            log("what they do there: " + g.life.did.sorted { $0.value > $1.value }.map { "\($0.key) \($0.value)" }.joined(separator: ", "))
            log(
                "longest anybody was followed on foot: "
                    + loops.values.map { Int($0.1) }.sorted(by: >).prefix(8).map { "\($0) s" }.joined(separator: ", "))
        case "ram":
            scene2(start, headingOf(Street.d), hour, 0, seed)
            sim(15)
            var free = 0, tried = 0, notes: [String] = []
            for round in 0..<4 {
                let c = g.vehicles.filter {
                    $0.driver?.mode == .cruise && !$0.mission && $0.kind != .bus && $0.kind != .scooter && dist($0.pos, g.player.pos) < 120
                        && $0.speed > 2
                }.sorted { $0.id < $1.id }.prefix(4)
                var tr: [(Vehicle, V2)] = []
                for v in c {
                    v.heading += round % 2 == 0 ? 1.35 : -1.35
                    v.vel = v.fwd * 9
                    tr.append((v, v.pos))
                }
                sim(3)
                let from = tr.map { $0.0.pos }
                sim(25)
                for (k, x) in tr.enumerated() {
                    let v = x.0
                    if v.node.parent == nil || v.dead { continue }
                    tried += 1
                    let m = dist(v.pos, from[k])
                    if m > 8 {
                        free += 1
                    } else {
                        notes.append(
                            String(
                                format: "%@ moved %.1f m, now %.1f m/s, throttle %.2f, '%@', on road %@", v.spec.name, m, v.speed,
                                v.throttle, v.driver?.why ?? "none", g.city.roads.onRoad(v.pos) ? "yes" : "no"))
                    }
                }
            }
            log("cars knocked out of their lane into the kerb side: \(free) of \(tried) drive on within 28 s")
            for s in notes.prefix(8) { log("   " + s) }
        case "cost":
            scene2(start, headingOf(Street.d), hour, 0, seed)
            sim(15)
            var a: [Double] = [], b = cpuAll(), n = 0
            g.cost = [Double](repeating: 0, count: 12)
            let N = 60 * 90
            for _ in 0..<N {
                let t = cpuMain()
                g.tick(1 / 60)
                a.append(cpuMain() - t)
                n += 1
            }
            b = cpuAll() - b
            a.sort()
            log(
                String(
                    format:
                        "life %@, seed %d, %.0f h: game step, processor time of the main thread: mean %.2f ms, median %.2f, 95%% %.2f, 99%% %.2f, largest %.1f, over 8 ms %d of %d; all threads together %.2f ms a step",
                    g.life.on ? "new" : "old", seed, hour, a.reduce(0, +) / Double(n) * 1000, a[n / 2] * 1000, a[n * 95 / 100] * 1000,
                    a[n * 99 / 100] * 1000, a[n - 1] * 1000, a.filter { $0 > 0.008 }.count, n, b / Double(n) * 1000))
            log(
                String(
                    format:
                        "   deciding %.3f, bodies %.3f, drivers %.3f, filling %.3f ms; doors %.3f, cafes %.3f, errands %.3f, cyclists %.3f; %d people (%d sitting), %d vehicles awake",
                    g.cost[0] / Double(n) * 1000, g.cost[1] / Double(n) * 1000, g.cost[2] / Double(n) * 1000, g.cost[3] / Double(n) * 1000,
                    g.cost[4] / Double(n) * 1000, g.cost[5] / Double(n) * 1000, g.cost[6] / Double(n) * 1000, g.cost[7] / Double(n) * 1000,
                    g.peds.count, g.peds.filter { $0.fig.scene == "sit" }.count, g.vehicles.filter { $0.awake }.count))
        case "siren":
            let h = headingOf(Street.d)
            scene2(Street.at(185, 0), h, hour, 0, seed)
            empty()
            g.popT = 30
            g.heat = 12
            g.unseen = 0
            var queue: [Vehicle] = []
            for i in 0..<8 {
                let v = g.spawnCar(.sedan, i, Street.at(86 + Float(i) * 6.4, 2.1), h)
                v.driver = Driver(.cruise, seed: v.id)
                queue.append(v)
            }
            let car = g.spawnCar(.police, 0, Street.at(70, 2.1), h)
            g.chase(car)
            car.vel = Street.d * 8
            var t: Float = 0, passed = false, hit = false, moved = Set<Int>()
            sim(
                25,
                until: {
                    t += 1 / 60
                    hit = hit || car.wasHit > 0 || queue.contains { $0.wasHit > 0 }
                    for v in queue where (v.driver?.cruise?.yieldUntil ?? 0) > g.time && Street.n(v.pos) > 2.35 { moved.insert(v.id) }
                    passed = queue.allSatisfy { Street.s(car.pos) - car.hl > Street.s($0.pos) + $0.hl }
                    return passed
                })
            log(
                String(
                    format: "   patrol %@ eight cars in %.2f s, %d moved right over 25 cm, contacts %@", passed ? "past" : "still behind",
                    t, moved.count, hit ? "yes" : "no"))
            check(passed && !hit && !moved.isEmpty, "the queue makes way and the patrol gets through cleanly")
            g.heat = 0
            g.popT = 0
        case "else":
            check(
                Probe.unexplained("?", Probe.unexplained("red light", 23, 0.1), 0.1) == 0.1,
                "a missing reason only counts for its own stretch")
            let climb = Traffic.grade(0.21)
            check(
                Traffic.grade(0) == 0 && climb == 0.21 * Chassis.g && Traffic.grade(-0.21) == -climb,
                "traffic allows for gravity both ways without charging a hill as a bump")
            check(
                g.city.world.cells.lazy.flatMap { $0.2 }.allSatisfy {
                    $0.model != g.city.mHole || abs($0.p.y - City.ground(V2($0.p.x, $0.p.z))) < 0.05
                }, "manhole covers lie on the road")
            let steep = g.city.world.cells.lazy.flatMap { $0.2 }.filter { $0.model == g.city.mHole }.map { c -> (Float, V2) in
                let q = V2(c.p.x, c.p.z)
                return (
                    len(V2(City.ground(q + V2(1, 0)) - City.ground(q - V2(1, 0)), City.ground(q + V2(0, 1)) - City.ground(q - V2(0, 1))))
                        / 2, q
                )
            }.sorted { $0.0 > $1.0 }.prefix(3)
            for c in steep { log(String(format: "steepest cover: %.0f %% at x %.1f z %.1f", c.0 * 100, c.1.x, c.1.y)) }
            let f = Chassis.Frame.all[.bus]!
            check(
                Traffic.jamGap(f.spec, 0) > Traffic.parkedGap(f.spec) + 0.35, "a bus stopped short for the swing still sees the obstruction"
            )
            let rolling = Traffic.entryGap(2, 2.5, 2, 0), stopped = Traffic.entryGap(2, 0, 2, 0.5)
            check(
                rolling >= 3 && rolling < stopped && stopped <= 4 && Traffic.entryGap(2, 0, 6, 0.5) > 5,
                "a rolling car fits a shorter gap than a stopped car or a bus")
            let car = Chassis.Outline.of(.sedan).half, bus = f.shape.half, u = V2(0, 1), side = V2(3.4, 0)
            check(
                !Traffic.overlap(side, u, car, u, bus) && Traffic.overlap(side, u, car, norm(V2(1, 3)), bus),
                "a turning bus needs more than the lane beside a car")
            func leg(_ e: Int) -> Cruise.Leg { Cruise.Leg(edge: e, from: e, to: e + 1, lane: 0, x0: 4, x1: 5) }
            let a = Cruise(leg: leg(0), next: leg(1), x: 0, v0: 8, seed: 1), b = Cruise(leg: leg(4), next: leg(2), x: 0, v0: 8, seed: 2)
            check(
                Traffic.conflict(10, 5, a, 10, 5, b) != nil && Traffic.conflict(22, 5, a, 10, 5, b) == nil
                    && Traffic.conflict(10, 5, a, 22, 5, b) == nil, "the same crossing is clear if either car gets through in time")
            check(Traffic.conflict(19, 5, a, 10, 5, b) != nil, "allow half a second between cars")
            b.a = 1.6
            check(
                Traffic.conflict(19, 5, a, 10, 5, b) == nil && Traffic.conflict(19, 5, a, 0, 0, b) != nil,
                "a car pulling away can clear the crossing, a stopped one still occupies it")
            a.climb(0.21, 1, 1 / 60)
            a.climb(0.21, 1.02, 1 / 60)
            let extra = a.extra
            a.climb(0, 1, 1 / 60)
            check(extra > 0 && extra <= climb * 0.5 && a.extra == 0, "surplus pull eases the throttle only on the climb")
            b.leg.to = 2
            b.crosses = [Cruise.Cross(nodes: [2], line: 5, end: 10, edge: 4, lane: 0, out: 2, bend: 1.4, light: nil, merge: (7, -2, 0))]
            a.legs.append(leg(4))
            check(Traffic.letsIn(a, b, 2, 4, 2.4), "a first exit on a short ring leg leaves room for the opposing entry")
            check(
                Traffic.letsIn(a, b, -0.2, 0, 2.4) && Traffic.letsIn(a, b, 12, 4, 2.4) && !Traffic.letsIn(a, b, 22, 4, 2.4),
                "a first exit clears the stopped nose and leaves braking room on approach")
            b.crosses[0].merge = (7, 2, 0)
            b.curves = [5..<10]
            b.pts = (0...10).map { u * Float($0) }
            b.tan = b.pts.map { _ in u }
            check(
                b.joined(8, u * 11, u) && !b.joined(8, u * 9, u) && !b.joined(8, u * 11, perp(u)),
                "join beyond a tight turn only once facing down the ring")
            for (n, p) in [
                ("Champs", V2(-800, -505)), ("Bastille", V2(362, -60)), ("Latin Quarter", V2(-60, 175)), ("Montmartre", V2(-125, -890))
            ] {
                scene2(g.walkSpot(p), 0, hour, 0, seed)
                var approach: [Int: (Int, Float)] = [:], waits: [Int: [Float]] = [:]
                func entries(_ count: Bool) {
                    for v in g.vehicles where !v.mission {
                        guard let k = v.driver?.cruise else { continue }
                        if g.city.roads.edges[k.leg.edge].cls == 4 {
                            if let (node, t) = approach.removeValue(forKey: v.id), count && node == k.leg.from {
                                waits[node, default: []].append(t)
                            }
                        } else if g.city.roads.edges[k.next.edge].cls == 4 {
                            let t = approach[v.id]?.1 ?? 0
                            approach[v.id] = (k.leg.to, t + (k.enter - k.s - v.hl < 18 && v.speed < 1 ? 1 / 60 : 0))
                        } else {
                            approach[v.id] = nil
                        }
                    }
                }
                sim(15, each: { entries(false) })
                let pr = Probe()
                sim(
                    45,
                    each: {
                        pr.step(1 / 60)
                        entries(true)
                    })
                log("=== \(n)")
                pr.report()
                let all = waits.values.flatMap { $0 }, pending = g.vehicles.filter { (approach[$0.id]?.1 ?? 0) > 6 }.count
                log(
                    String(
                        format: "   ring: %d entries, %.1f/min, median wait %.1f s, %d still waiting over 6 s; median by entry: ",
                        all.count, Float(all.count) * 60 / 45, pr.q(all, 0.5), pending)
                        + waits.keys.sorted().map { String(format: "%d %.1f s", $0, pr.q(waits[$0]!, 0.5)) }.joined(separator: ", "))
                for v in g.vehicles
                where v.driver?.cruise != nil && v.speed < 0.2 && ["giving way", "zebra"].contains(v.driver!.why)
                    && dist(v.pos, g.player.pos) < 130
                { log("      waits: \(v.id) " + g.traffic.tell(v)) }
                if n == "Bastille" {
                    for v in g.vehicles
                    where v.driver?.cruise != nil && dist(v.pos, g.player.pos) < 130
                        && g.city.roads.edges[v.driver!.cruise!.leg.edge].cls == 4
                    { log("      on the ring: \(v.id) " + g.traffic.tell(v)) }
                }
                log(
                    "   ways \(g.life.ways.count), stands within 60 m: \(g.peds.filter { dist($0.pos, g.player.pos) < 60 }.count) people, \(g.vehicles.filter { $0.driver != nil && dist($0.pos, g.player.pos) < 80 }.count) moving vehicles"
                )
            }
        case "ride":
            for k in 0..<3 {
                scene2(start, headingOf(Street.d), hour, 0, seed + k)
                sim(5)
                ride(75)
            }
        case "chairs":
            for (nm, sp) in [("walking", Float(1.5)), ("driving, 50 km/h", 14), ("driving, 90 km/h", 25)] {
                scene2(Street.at(-330, 3), headingOf(Street.d), hour, 0, seed)
                sim(2)
                var x: Float = sp < 5 ? -80 : -330, n = 0, bare = 0, floating = 0, sat = 0, worst = 0
                if sp < 5 {
                    scene2(Street.at(x, 3), headingOf(Street.d), hour, 0, seed)
                    sim(2)
                }
                while x < 150 {
                    sim(0.1)
                    x += sp * 0.1
                    let p = Street.at(x, 3)
                    g.player.pos = p
                    g.player.velocity = Street.d * sp
                    g.yaw = headingOf(Street.d)
                    g.sinceMouse = 0
                    n += 1
                    let m = g.city.props.indices.filter { dist(g.city.props[$0].p, p) < 45 && g.props[$0] == nil && !g.broken.contains($0) }
                        .count
                    bare += m
                    worst = max(worst, m)
                    for q in g.peds where q.spot >= 0 && !q.removed && dist(q.pos, p) < 60 {
                        let k = g.city.spots[q.spot].prop
                        if k < 0 { continue }
                        sat += 1
                        if g.props[k] == nil { floating += 1 }
                    }
                }
                log(
                    String(
                        format:
                            "%@: of the things within 45 m %.1f missing on average, %d at worst; people on chairs that are not there: %d of %d looks",
                        nm, Float(bare) / Float(max(n, 1)), worst, floating, sat))
                check(floating == 0 && worst <= 1, "\(nm): everything stands in its place and nobody sits on air")
            }
        case "approach":
            for (nm, sp) in [("on foot, 3.9 m/s", Float(3.9)), ("at 9 m/s, as by car", 9)] {
                for (s0, s1, y) in [(Float(-75), Float(150), Float(-11)), (225, 0, 11)] {
                    let dir: Float = s1 > s0 ? 1 : -1
                    scene2(Street.at(s0, y), headingOf(Street.d * dir), hour, 0, seed)
                    sim(3)
                    var x = s0, met: [Int: [String]] = [:], marks: [Int: Set<Int>] = [:]
                    while (s1 - x) * dir > 0 {
                        sim(1 / 60)
                        x += sp * dir / 60
                        g.player.pos = Street.at(x, y)
                        g.player.velocity = Street.d * (dir * sp)
                        g.yaw = headingOf(Street.d * dir)
                        g.sinceMouse = 0
                        for (i, T) in g.city.cafes.enumerated()
                        where abs(Street.n(T.mid)) < 16 && Street.s(T.mid) > 5 && Street.s(T.mid) < 146 {
                            let d = (Street.s(T.mid) - x) * dir
                            for m in [100, 70, 40, 20, 8]
                            where d > 0 && d <= Float(m) && d > Float(m) - 3 && !(marks[i]?.contains(m) ?? false) {
                                marks[i, default: []].insert(m)
                                met[i, default: []].append(
                                    "\(m) m: \((T.first..<T.last).filter { g.usedSpots.contains($0) }.count)/\(T.last - T.first)")
                            }
                        }
                    }
                    log("\(nm), \(dir > 0 ? "eastwards" : "westwards"), guests by distance ahead")
                    for (i, l) in met.sorted(by: { $0.key < $1.key }) {
                        log(
                            String(format: "   café at s %.0f n %.0f: ", Street.s(g.city.cafes[i].mid), Street.n(g.city.cafes[i].mid))
                                + l.joined(separator: ", "))
                    }
                }
            }
        case "wall":
            scene2(start, headingOf(Street.d), hour, 0, seed)
            sim(15)
            let c = g.vehicles.filter {
                $0.driver?.mode == .cruise && !$0.mission && ($0.kind == .hatch || $0.kind == .sedan || $0.kind == .taxi)
            }.sorted { $0.id < $1.id }.prefix(4)
            var tr: [(Vehicle, V2)] = []
            func wedged(_ v: Vehicle) -> Bool {
                v.circles.contains { g.city.resolve(v.pos + v.fwd * $0.0, $0.1) != nil }
                    || g.vehicles.contains { w in
                        w !== v
                            && (w.corners().contains { v.contains($0, 0.1) } || v.corners().contains { w.contains($0, 0.1) }
                                || w.contains(v.pos))
                    }
            }
            for (k, v) in c.enumerated() {
                v.vel = V2(0, 0)
                v.heading = headingOf(Street.r * (k % 2 == 0 ? -1 : 1))
                var q = V2(0, 0)
                for t in 0..<24 {
                    q = Street.at([Float(35), 60, 95, 122][k] + Float((t + 1) / 2) * (t % 2 == 0 ? 0.8 : -0.8), k % 2 == 0 ? -9.5 : 9.5)
                    v.pos = q
                    if !wedged(v) { break }
                }
                tr.append((v, q))
                let bad = v.circles.filter { g.city.resolve(q + v.fwd * $0.0, $0.1) != nil }.count,
                    over = g.vehicles.filter { $0 !== v && $0.contains(q + v.fwd * v.hl) || $0 !== v && $0.contains(q) }.count
                if bad + over > 0 {
                    log(
                        "   the test itself puts \(v.spec.name) at s \(Int(Street.s(q))) into \(bad > 1 ? "something solid on both ends" : (bad > 0 ? "something solid" : ""))\(over > 0 ? " a parked car" : "")"
                    )
                }
            }
            for t in [5, 15, 30, 40] {
                sim(Float(t))
                log(
                    "life \(g.life.on ? "new" : "old"), \(t) s more: "
                        + tr.map { x in
                            String(
                                format: "%@ %.1f m from there, %.1f m/s, throttle %.2f '%@'%@", x.0.spec.name, dist(x.0.pos, x.1),
                                x.0.speed, x.0.throttle, x.0.driver?.why ?? "none", g.vehicles.contains { $0 === x.0 } ? "" : " (gone)")
                        }.joined(separator: " | "))
            }
            for x in tr where dist(x.0.pos, x.1) < 6 { log("      " + g.traffic.tell(x.0)) }
        case "block":
            scene2(start, headingOf(Street.d), hour, 0, seed)
            sim(10)
            let b = g.spawnCar(.van, 3, Street.at(100, 3.9), headingOf(Street.d) + 0.95)
            b.mission = false
            b.driver = nil
            g.player.pos = Street.at(80, -11)
            for t in [30, 30, 30, 30, 30] {
                sim(Float(t))
                let q = g.vehicles.filter {
                    $0 !== b && $0.driver?.mode == .cruise && $0.speed < 0.25 && abs(Street.n($0.pos)) < 8.5 && Street.s($0.pos) > 30
                        && Street.s($0.pos) < 170
                }
                log(
                    "life \(g.life.on ? "new" : "old"), player's van across the lanes, \(t) s more: \(q.count) standing near it: "
                        + q.map {
                            String(
                                format: "%@ s %.0f n %.0f '%@' %.0f s", $0.spec.name, Street.s($0.pos), Street.n($0.pos), $0.driver!.why,
                                $0.driver!.cruise?.still ?? -1)
                        }.joined(separator: "; "))
                for v in q where v.driver!.why != "red light" { log("      " + g.traffic.tell(v)) }
            }
            log("   " + g.traffic.log.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", "))
        case "queue":
            scene2(start, headingOf(Street.d), hour, 0, seed)
            sim(10)
            let b = g.spawnCar(.van, 3, Street.at(100, 3.9), headingOf(Street.d) + 0.95)
            b.mission = false
            b.driver = nil
            g.player.pos = Street.at(80, -11)
            let from = v.count > 2 ? v[2] : 60
            sim(from)
            for k in 0..<45 {
                sim(2)
                log("t \(Int(from) + 2 * k + 2)")
                for q in g.vehicles
                where q !== b && q.driver?.mode == .cruise && abs(Street.n(q.pos)) < 8.5 && Street.s(q.pos) > 70 && Street.s(q.pos) < 112 {
                    log("   \(q.id) " + g.traffic.tell(q))
                }
            }
        case "pics":
            scene2(Street.at(-75, -11), headingOf(Street.d), hour, 0, seed)
            sim(3)
            var x: Float = -75, done = Set<Int>()
            while x < 58 {
                sim(1 / 60)
                x += 3.9 / 60
                g.player.pos = Street.at(x, -11)
                g.player.velocity = Street.d * 3.9
                g.yaw = headingOf(Street.d)
                g.sinceMouse = 0
                for (k, at) in [(0, Float(20)), (1, 44)] where x >= at && !done.contains(k) {
                    done.insert(k)
                    shot("ap\(k)")
                }
            }
            func seats() -> String {
                g.city.cafes.filter { abs(Street.n($0.mid)) < 16 && Street.s($0.mid) > 5 && Street.s($0.mid) < 146 }.map { T in
                    String(
                        format: "s %.0f n %.0f %d/%d", Street.s(T.mid), Street.n(T.mid),
                        (T.first..<T.last).filter { g.usedSpots.contains($0) }.count, T.last - T.first)
                }.joined(separator: ", ")
            }
            let over = norm(Street.at(84, 14) - Street.at(58, -11))
            g.player.velocity = V2(0, 0)
            sim(
                1.0,
                each: {
                    g.yaw = headingOf(over)
                    g.sinceMouse = 0
                })
            log("looking at the café across the street: " + seats())
            shot("look1")
            sim(
                1.5,
                each: {
                    g.yaw = headingOf(-over)
                    g.sinceMouse = 0
                })
            log("after looking behind for 1.5 s: " + seats())
            sim(
                1.0,
                each: {
                    g.yaw = headingOf(over)
                    g.sinceMouse = 0
                })
            log("looking at it again: " + seats())
            shot("look2")
            roadway("rainpics;\(seed);\(hour)")
        case "glances":
            for k in 0..<4 {
                scene2(Street.at(-75, -11), headingOf(Street.d), hour, 0, seed + k)
                sim(3)
                var x: Float = -75
                while x < 58 {
                    sim(1 / 60)
                    x += 3.9 / 60
                    g.player.pos = Street.at(x, -11)
                    g.player.velocity = Street.d * 3.9
                    g.yaw = headingOf(Street.d)
                    g.sinceMouse = 0
                }
                func seats() -> [Int] {
                    g.city.cafes.filter { abs(Street.n($0.mid)) < 16 && Street.s($0.mid) > 5 && Street.s($0.mid) < 146 }.map { T in
                        (T.first..<T.last).filter { g.usedSpots.contains($0) }.count
                    }
                }
                g.player.velocity = V2(0, 0)
                for (nm, s1, n1) in [("across", Float(84), Float(14)), ("ahead", 114, -14)] {
                    let over = norm(Street.at(s1, n1) - Street.at(58, -11))
                    sim(
                        1.0,
                        each: {
                            g.yaw = headingOf(over)
                            g.sinceMouse = 0
                        })
                    let a = seats()
                    sim(
                        1.5,
                        each: {
                            g.yaw = headingOf(-over)
                            g.sinceMouse = 0
                        })
                    let b = seats()
                    sim(
                        0.3,
                        each: {
                            g.yaw = headingOf(over)
                            g.sinceMouse = 0
                        })
                    log(
                        "seed \(seed + k), \(nm): chairs taken at the five cafés \(a), after 1.5 s with the back turned \(b), looking again \(seats())"
                    )
                }
            }
        case "rainpics":
            scene2(start, headingOf(Street.d), hour, 0, seed)
            sim(15)
            g.fixedRain = 0.9
            sim(60)
            shot("r60")
            g.yaw = headingOf(-Street.d)
            sim(1)
            shot("r61")
        case "knots":
            var at: [V2] = []
            for t in f.dropFirst(3) {
                let q = t.split(separator: ",").compactMap { Float($0) }
                if q.count == 2 { at.append(Street.at(q[0], q[1])) }
            }
            for q in at {
                scene2(g.walkSpot(q), 0, hour, 0, seed)
                sim(1)
                log(String(format: "=== s %.0f n %.0f, world %.0f %.0f", Street.s(q), Street.n(q), q.x, q.y))
                grid(q)
            }
        default:
            stop("unknown road scenario \(what)", unknown: true)
        }
    }
    /// the measured pavement round a place, a line for every metre along it, from the houses to the kerb: # blocked, . tight, o free, P somebody
    static func grid(_ q: V2) {
        for w in g.life.ways.values {
            guard let (a, u) = w.project(q), dist(w.at(a, u), q) < 1, u > -7, u < 9 else { continue }
            log("block \(w.block), \(w.N) m, here a \(a) u \(u), wall \(w.wall[Int(a)]), kerb \(w.kerb[Int(a)])")
            let who = g.peds.compactMap { p in w.project(p.pos).map { ($0.0, $0.1) } }
            for i in -14...14 {
                let b = w.wrap(floor(a) + Float(i))
                var l = ""
                for k in 0..<Way.wide {
                    let x = Way.low + Float(k) * Way.cell, t = min(w.tier(b, x, false), w.tier(b, x, true))
                    l +=
                        x < -w.wall[Int(b)] || x > w.kerb[Int(b)]
                        ? " " : (who.contains { abs(w.gap($0.0, b)) < 0.5 && abs($0.1 - x) < 0.11 } ? "P" : ["#", ".", "o"][Int(t)])
                }
                let p = w.at(b, 0)
                log(String(format: "%4.0f s %5.0f n %4.0f |", b, Street.s(p), Street.n(p)) + l)
            }
        }
    }
}
extension Life {
    func adoptWay(_ p: V2) -> Way? {
        ways.values.compactMap { w in w.project(p).map { (w, abs($0.1) + dist(w.at($0.0, $0.1), p)) } }.min { $0.1 < $1.1 }?.0
    }
}

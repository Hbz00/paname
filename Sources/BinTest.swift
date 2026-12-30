import Foundation
import simd

extension SelfTest {
    private struct BinStreet: BinGround {
        var wall: Float = .infinity, kerb: Float = .infinity, water: Float = .infinity
        func floorOfBin(_ p: V2) -> Float? { p.y >= water ? nil : (p.y > kerb ? -0.15 : 0) }
        func wallAtBin(_ p: V2, _ r: Float, _ y: Float) -> V2? {
            p.y + r > wall ? V2(p.x, wall - r) : nil
        }
    }

    #if FRONT_CHECK
        /// The plan and the unbuffered meshes can also be checked without a device.
        static func binSurvey() {
            guard Town.source != nil else { stop("set PANAME_PLAN to a survey") }
            let city = City(), town = Town(city)
            City.town = town
            city.computeSetbacks()
            town.survey(binsOnly: true)
            binPlaces(town, city)
        }
    #endif

    private static func binPlaces(_ t: Town, _ city: City) {
        let plan = t.bins
        guard let walk = t.walk, plan.places.count >= 40 else { return check(false, "need a surveyed town with at least 40 bins") }
        let space = BinPlan.Space(t, city, TownClearance(t)), again = BinPlan.make(space)
        check(plan.places == again.places && plan.groups == again.groups, "same places, grips and lids on a second survey")
        var skew = 0, failed = 0, gap = Float.infinity, line = Float.infinity, spacing: Float = 0
        var counts = [0, 0, 0, 0]
        for (i, a) in plan.groups.enumerated() {
            for b in plan.groups.prefix(i) {
                for j in a.places {
                    for k in b.places { gap = min(gap, dist(plan.places[j].p, plan.places[k].p)) }
                }
            }
            if !(1...3).contains(a.places.count) {
                failed += 1
                continue
            }
            counts[a.places.count] += 1
            var odd = 0
            for j in a.places {
                let q = plan.places[j], angle = abs(wrapPi(q.heading - headingOf(-a.road)))
                if angle > 0.01 { odd += 1 }
                if angle > 0.18 || !space.clear(q.p, a.road) || !space.room(q.p) { failed += 1 }
                line = min(line, dist(q.p, walk.spot(q.p)))
                if j > a.places.lowerBound { spacing = max(spacing, abs(dist(q.p, plan.places[j - 1].p) - 0.62)) }
            }
            if odd > 1 { failed += 1 }
            skew += odd
        }
        let n = plan.groups.count, every = plan.metres / Float(n), yellow = plan.places.filter(\.yellow).count
        check(
            abs(every - 70) < 12,
            String(
                format: "%d groups (%d single, %d double, %d triple) on %.0f m of wide kerb, one per %.1f m", n, counts[1], counts[2],
                counts[3], plan.metres, every))
        check(
            failed == 0 && spacing < 0.001 && gap >= 25 && line >= 1.76,
            String(
                format: "%d bad sites or grips, %.4f m spacing error, %.2f m between groups, %.2f m to walking line", failed, spacing, gap,
                line))
        check(
            abs(Float(yellow) / Float(plan.places.count) - 1 / 3) < 0.07 && abs(Float(skew) / Float(n) - 0.2) < 0.07,
            "\(yellow) yellow lids among \(plan.places.count), \(skew) groups with one askew")
        let faces = (0...2).map { BinModel.mesh(false, $0).faces }
        check(faces[0] > faces[1] && faces[1] > faces[2] && faces[2] < 30, "bin triangles \(faces)")

        if let group = plan.groups.first(where: { $0.places.count == 3 }) {
            log(String(format: "Triple at %.2f, %.2f, road bearing %.3f rad", group.p.x, group.p.y, headingOf(group.road)))
        }
    }

    static func townBins(_ t: Town) {
        binPlaces(t, g.city)
        let plan = t.bins
        guard plan.places.count >= 40 else { return }
        let bins = g.bins, root = Node(), player = g.player, saved = (player.pos, player.velocity, player.drive, player.y, player.onGround)
        defer {
            bins.reset()
            (player.pos, player.velocity, player.drive, player.y, player.onGround) = saved
            bins.stream(g, t)
        }
        func putBin(_ p: V2 = .zero, _ y: Float = 0) -> StreetBin {
            let b = StreetBin(bins.near.count, .init(p: p, heading: 0, yellow: false), y)
            bins.add(b, root)
            bins.index()
            return b
        }
        func valid(_ b: StreetBin, _ street: BinStreet) -> Bool {
            guard b.p.x.isFinite, b.p.y.isFinite, b.y.isFinite, len(b.v).isFinite, b.up.isFinite, b.spin.isFinite,
                b.roll.isFinite, b.tilt.isFinite, simd_length(b.rotation.vector).isFinite, let h = b.support(street)
            else { return false }
            return b.y >= h - 0.001 && b.p.y + b.radius <= street.wall + 0.003
        }
        func flat(_ b: StreetBin) -> Bool {
            !b.awake && b.v == .zero && b.up == 0 && b.tilt == b.flat && abs(b.rotation.act(V3(0, 1, 0)).y) < 0.12
        }
        let street = BinStreet(), forward = V2(0, 1)
        func drive(_ kind: Kind, _ speed: Int, _ hz: Int) {
            bins.reset()
            let b = putBin(), car = Vehicle(kind, 0, V2(0, -Spec.all[kind]!.L / 2 - 0.6), 0, g.models)
            car.y = 0
            let initial = Float(speed) / 3.6, cars = [car]
            car.vel = forward * initial
            var seen = false, jolt = false, rest = 0, peak: Float = 0, safe = true
            for _ in 0..<(hz * 6) {
                for _ in 0..<(120 / hz) {
                    car.pos += car.vel * Chassis.h
                    bins.step(g, cars, street)
                    if !valid(b, street) || b.overlap(car) != nil {
                        safe = false
                        break
                    }
                    seen = seen || b.down
                    jolt = jolt || car.c.daze > 0
                    peak = max(peak, abs(b.v.x))
                    if b.awake { rest += 1 }
                }
                if !safe { break }
            }
            let loss = 1 - car.speed / initial
            let vehicle = kind == .scooter ? (speed > 40 ? car.fallen : jolt && !car.fallen) : loss > 0 && loss < 0.02
            check(
                safe && seen && vehicle && peak > 0.15 && b.p.y > 0.5 && flat(b),
                String(
                    format: "%@ %d km/h at %d Hz, loss %.2f%%, sideways %.2f m/s, rest %.2f s, clear and finite", String(describing: kind),
                    speed, hz, loss * 100, peak, Float(rest) / 120))
        }
        for hz in [30, 60, 120] {
            for speed in [10, 30, 60, 100] { drive(.hatch, speed, hz) }
        }
        drive(.scooter, 40, 60)
        drive(.scooter, 41, 60)
        drive(.bus, 50, 60)

        func finish(_ street: BinStreet = BinStreet()) -> Bool {
            for _ in 0..<720 {
                bins.step(g, [], street)
                if !bins.near.allSatisfy({ valid($0, street) }) { return false }
            }
            return bins.near.allSatisfy(flat)
        }
        bins.reset()
        let first = putBin(), second = putBin(V2(0, 1.65))
        first.throwBin(forward, 6, 0.7)
        check(finish() && second.p.y > 2 && first.meet(second) == nil, "one bin knocks down another, separate and at rest in six seconds")
        for (name, ground) in [("wall", BinStreet(wall: 2)), ("kerb", BinStreet(kerb: 1)), ("river", BinStreet(water: 2))] {
            bins.reset()
            let b = putBin()
            b.throwBin(forward, 7, 1)
            let done = finish(ground)
            let end = name == "kerb" ? b.p.y > 1.7 && abs(b.y - b.height + 0.15) < 0.005 : b.p.y < 1.7
            check(done && end, "\(name) contact, supported and at rest in six seconds")
        }
        bins.reset()
        let kicked = putBin()
        check(bins.kick(-forward, 0, forward) && finish() && kicked.p.y > 0.5, "kick")
        bins.reset()
        let thrown = putBin()
        bins.blast(-forward)
        check(thrown.up > 3 && finish() && thrown.p.y > 2, "explosion")
        for speed: Float in [1.4, 4.5] {
            bins.reset()
            let q = plan.places[0].p, h = t.stand(q, .infinity), b = putBin(q, h)
            player.pos = q - forward * 0.58
            player.y = h
            player.onGround = true
            player.velocity = forward * speed
            bins.foot(g, q - forward * 0.63)
            b.y = StreetBin.half  // back on the level test street
            let pushed = len(b.v) > 0 && len(b.v) < 0.6 && !b.down
            check(speed < 2 ? pushed && len(player.velocity) < 0.01 : b.down && finish(), "on foot at \(speed) m/s")
        }

        streamBins(plan, t)
        bins.reset()
        for i in 0..<40 { _ = putBin(V2(Float(i % 8) * 12, Float(i / 8) * 12)) }
        let cars = (0..<48).map { i -> Vehicle in
            let v = Vehicle(.hatch, 0, V2(Float(i % 8) * 12 + 4, Float(i / 8) * 12), 0, g.models)
            v.y = 0
            return v
        }
        let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        for _ in 0..<4000 {
            bins.step(g, cars, street)
            bins.step(g, cars, street)
            bins.foot(g, player.pos)
        }
        let ms = Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start) / 4e9
        check(ms < 0.05 && bins.near.allSatisfy({ !$0.moved }), String(format: "40 sleeping bins, 48 cars, 60 Hz, %.4f ms/frame", ms))
        begin()
        binCrash(plan)
    }

    /// She comes off the road and drives through a group of three in the finished town.
    private static func binCrash(_ plan: BinPlan) {
        let groups = plan.groups.filter { $0.places.count == 3 }
        for (n, kmh) in [(0, Float(35)), (groups.count / 2, 60)] {
            let a = groups[n], along = perp(a.road)
            let start = a.p - along * 9 + a.road * 2.6, way = norm(along * 9 - a.road * 2)
            put(start, headingOf(way))
            let v = set(.hatch, start, headingOf(way))
            v.y = City.ground(v.pos)
            v.land(g.city, g.wet)
            v.vel = way * kmh / 3.6
            sim(0.1)
            let mine = g.bins.near.filter { a.places.contains($0.id) }
            sim(0.9)
            sim(5, [1])
            // Now and then a bin is still rolling, or another car pushes it on (2 of 120 crashes); a second look comes when all lie still.
            sim(6, until: { mine.allSatisfy { !$0.awake } })
            let down = mine.filter(\.down).count, still = mine.allSatisfy { !$0.awake }
            log("at (\(a.p.x), \(a.p.y)) \(kmh) km/h: \(down) of \(mine.count) down, the car now \(len(v.vel) * 3.6) km/h")
            check(mine.count == 3 && down >= 2 && still, "a car through three bins in the street, all at rest")
            g.scene.cam.pos = v3(a.p + a.road * 4.5 - along * 3, City.ground(a.p) + 1.9)
            g.scene.cam.look = v3((mine.reduce(a.p) { $0 + $1.p }) / Float(mine.count + 1), City.ground(a.p) + 0.4)
            g.scene.cam.fieldOfView = 58
            g.scene.cut = true
            noHud = true
            shot("bins_\(Int(kmh))")
            noHud = false
        }
    }

    private static func streamBins(_ plan: BinPlan, _ t: Town) {
        let bins = g.bins, eye = g.scene.cam.pos
        guard let group = plan.groups.first(where: { dist($0.p, V2(eye.x, eye.z)) > 420 }) else {
            return check(false, "a group out of sight")
        }
        let id = group.places.lowerBound, home = plan.places[id].p
        func visit(_ d: Float) -> StreetBin? {
            g.player.pos = home + V2(d, 0)
            bins.stream(g, t)
            return bins.near.first { $0.id == id }
        }
        bins.reset()
        guard let b = visit(0) else { return check(false, "a bin at arrival") }
        check(visit(118) === b && visit(126) == nil && visit(116) == nil, "loading and unloading have separate distances")
        guard let moved = visit(100) else { return check(false, "bin back at 100 m") }
        moved.moved = true
        moved.p += V2(0, 1)
        check(visit(129) === moved && visit(136) == nil && visit(100)?.p == home, "a displaced bin resets beyond 130 m out of sight")
        var peak = 0
        for a in plan.groups {
            g.player.pos = a.p
            bins.stream(g, t)
            peak = max(peak, bins.near.count)
        }
        check(peak > 0 && peak <= 60, "at most 60 live bins, peak \(peak) on the tour")
    }
}

import Foundation
import simd

/// Repeat Ped's flight and landing with an empty street. Only the scooter path passes flying to contact.
@main enum Impacts {
    static let dt: Float = 1 / 60

    static func main() {
        setvbuf(stdout, nil, _IOLBF, 0)
        Scans.shared = Scans.open(M.count)!
        let city = City(), town = Town(city)
        City.town = town
        city.computeSetbacks()
        Floor.use(city)
        town.offline()
        _ = TownGarden(town, city.world)
        let sites = FallCheck.sites(town)
        let people = [0, 1, 8, 13, 20, 29, 36, 45].map { Crowd.everyone[$0] }
        Cast.shared?.prepare(people)
        precondition(sites.prefix(4).map(\.name) == ["road", "kerb", "stairs", "wall"])
        var failures = 0
        var heads = [Set<Int>(), Set<Int>()], arms = heads
        let speeds: [Float] = [2, 5, 9, 17]
        for site in sites {
            print("site", site.name, site.p)
            var misses = 0
            for trial in 0..<64 {
                let i = trial % 32
                RNG.dice = RNG(UInt64(813 + i))
                Body.count = i
                let fig = Figure(Look(who: people[i % people.count]))
                let back = i % 2 == (i < 16 ? 1 : 0)
                let facing = site.name == "wall" ? perp(site.d) : site.d
                let start = site.p - site.d * (site.name == "wall" ? 0.62 : 0.35)
                let ped = Ped(fig, i, .civ, start, headingOf(back ? -facing : facing) + Float(i % 3 - 1) * 0.3)
                let angle = Float(i % 8) * .pi / 4
                let speed = trial < 32 ? Float(2 + i % 4) + (i >= 8 ? 0.5 : 0) : speeds[i / 8]
                let impulse = (site.d * cos(angle) + perp(site.d) * sin(angle)) * speed
                let audit = FallAudit()
                if !run(ped, city, site, facing * 1.6, impulse, trial, audit) { misses += 1 }
                for k in 0..<2 {
                    heads[k].formUnion(audit.heads[k])
                    arms[k].formUnion(audit.arms[k])
                }
            }
            print(site.name, misses, "failed of 64")
            failures += misses
        }
        if !(heads + arms).allSatisfy({ $0.count >= 4 }) {
            print("FAIL variation, heads", heads.map(\.count), "arms", arms.map(\.count))
            failures += 1
        }
        failures += facades(town, city, sites[3], people)
        if failures > 0 { exit(1) }
    }

    static func run(_ p: Ped, _ city: City, _ site: FallCheck.Site, _ first: V2, _ second: V2, _ id: Int, _ audit: FallAudit) -> Bool {
        let fig = p.fig, n = fig.node, b = fig.scan!, g = b.rig, limbs = b.limbs!
        let floor = FallGround(), skin = FallSkin(b, complete: true)
        let wall = site.name == "wall"
        p.y = Floor.high(p.pos)
        n.simdPosition = v3(p.pos, p.y)
        Visage.eye = n.simdPosition + V3(1, 1, 2)
        fig.apply(.idle(0), 1, rate: 60)
        var slide = V2.zero
        func step() {
            let from = p.pos, ground = Floor.high(from)
            p.timer += dt
            p.fell += dt
            if p.state == .air {
                p.vy -= 15 * dt
                p.y += p.vy * dt
                p.pos += p.vel * dt
                if let r = city.resolve(p.pos, 0.3, y: p.y) {
                    p.pos = r.0
                    p.vel -= r.1 * min(0, simd_dot(p.vel, r.1)) * 1.3
                }
                p.heading += p.tumble * dt
                if p.y <= ground && p.vy < 0 {
                    p.y = ground
                    p.vy = 0
                    p.vel *= exp(-6 * dt)
                    if len(p.vel) < 0.6 || p.timer > 2.5 {
                        p.state = .down
                        p.timer = 0
                    }
                }
            } else {
                p.y = ground
                p.pos = b.up(p.pos, city)
            }
            if p.state == .down {
                for x in Game.lying(p.heading) {
                    if let r = city.resolve(p.pos + x, 0.26, y: p.y) { p.pos = r.0 - x }
                }
            }
            n.simdPosition = v3(p.pos, p.y)
            n.simdOrientation = simd_quatf(angle: p.heading, axis: V3(0, 1, 0))
            let f = headingVec(p.heading)
            slide = mix2(slide, (p.pos - from) / dt, 1 - exp(-9 * dt))
            var pose = Pose.fall(p.fell, left: 99, back: p.onBack)
            pose.trail(p.fell, V2(-simd_dot(slide, perp(f)), simd_dot(slide, f)), back: p.onBack)
            fig.apply(pose, dt, rate: 40)
        }
        p.knock(first, 0.7, 0)
        for _ in 0..<90 { step() }
        precondition(p.state == .down && p.fell > 0.8)
        let name = "\(site.name) #\(id)"
        audit.start(g, limbs, name)
        FallSurface.audit = audit
        defer { FallSurface.audit = nil }
        var previous = b.shot, depth: Float = 0, inset: Float = 0, reach: Float = 0, stepSize: Float = 0, turn: Float = 0
        var atRest = 0, balanced = false, distance: Float = 0
        let start = p.pos
        p.knock(second, len(second) / 3, 0)
        precondition(p.state == .air && p.fell > 0.8)
        for tick in 0..<240 {
            step()
            if p.state == .down { atRest += 1 }
            let m = b.node.place, palette = g.palette, current = b.shot
            let hip = current.hip, travel = hip - previous.hip
            for i in current.joints.indices {
                reach = max(reach, simd_length(current.joints[i] - previous.joints[i] - travel))
                let dot = abs(simd_dot(current.q[i], previous.q[i]))
                turn = max(turn, 2 * acos(min(1, dot)))
            }
            stepSize = max(stepSize, simd_length(travel))
            previous = current
            // Allow the same 0.8 s as a first landing, then watch for drift.
            let rest = atRest > 48
            audit.check(b, tick, rest: rest)
            var load = FallLoad(), balance = FallBalance(b, limbs)
            floor.prepare(p.pos)
            for v in skin.points {
                let x = m * v.at(palette), q = V2(x.x, x.z)
                let gap = x.y - floor.high(q)
                depth = max(depth, -gap)
                if wall { inset = max(inset, simd_dot(q - site.p, site.d)) }
                if atRest == 78 {
                    load.sample(v, gap, g, limbs)
                    if gap <= 0.015 { balance.touch(v, q, b, limbs, p.onBack) }
                }
            }
            if rest { distance = max(distance, dist(V2(hip.x, hip.z), p.pos)) }
            if atRest == 78 {
                balanced = balance.balanced
                audit.load(b, limbs, load, true, -1, p.onBack)
                break
            }
        }
        let kick = b.surface!.kick, gap = audit.limp.map(\.value).max()!
        // Use Recovery's lying reach and turn limits. Allow for world-coordinate rounding.
        let ok =
            balanced && gap <= 0.015 && distance <= 0.25 && depth <= 0.01 && inset <= 0.02 && kick <= 0.6
            && audit.motion.value <= 0.002 && audit.reversals.value <= 6 && audit.joint.value <= 0.01
            && audit.leg.value <= 0.005 && audit.arm.value <= 0.005 && audit.hipBack.value <= 20.01 && audit.hipForward.value <= 110.01
            && audit.knee.value <= 140.01 && audit.elbow.value <= 145.01 && audit.spine.value <= 12.01 && audit.neck.value <= 40.01
            && turn <= min(12.4 * dt, 0.42) && reach <= 3.5 * dt + 0.0002 && stepSize <= max(3.5, len(second)) * dt + 0.0002
        print(
            ok ? "pass" : "FAIL", name, "moved", dist(start, p.pos), "offset", distance, "depth", depth, "wall", inset,
            "kick", kick, "reach", reach, "step", stepSize, "gap", gap, "balance", balanced, "joint", audit.joint.value,
            "motion", audit.motion.value, "turn", turn)
        return ok
    }

    // Run a kerb into the surveyed facade at different angles. In trial 402 the
    // last depth correction used to move the skin across the wall.
    static func facades(_ town: Town, _ city: City, _ site: FallCheck.Site, _ people: [Persona]) -> Int {
        let normal = site.d, along = perp(normal)
        let (lay, local) = town.lay(site.p)!
        let original = lay.terrace
        defer { lay.terrace = original }
        var edge = along, offset: Float = 0
        lay.terrace = { p, _, _, _ in 33 + (simd_dot(p - local, edge) > offset ? 0.15 : 0) }
        var failed = 0, worst: Float = 0
        for i in 380..<420 {
            var random = RNG(UInt64(i + 564))
            RNG.dice = RNG(UInt64(813 + i))
            Body.count = i
            let fig = Figure(Look(who: people[i % people.count])), n = fig.node
            let b = fig.scan!, skin = FallSkin(b, complete: true)
            let angle = random.r(0, .pi)
            edge = along * cos(angle) - normal * sin(angle)
            offset = random.r(0.1, 1.0)
            var heading = headingOf(normal) + random.r(-1.57, 1.57)
            var pos = site.p - normal * random.r(0.36, 0.96)
            let v = random.r(1, 7) * normal
            var inset: Float = 0, depth: Float = 0
            let ground = FallGround()
            func place() {
                n.simdPosition = v3(pos, Floor.high(pos))
                n.simdOrientation = simd_quatf(angle: heading, axis: V3(0, 1, 0))
                Visage.eye = n.simdPosition + V3(1, 1, 2)
            }
            func measure() {
                ground.prepare(pos)
                let m = b.node.place, palette = b.rig.palette
                for point in skin.points {
                    let p = m * point.at(palette), q = V2(p.x, p.z)
                    inset = max(inset, simd_dot(q - site.p, normal))
                    depth = max(depth, ground.high(q) - p.y)
                }
            }
            place()
            fig.apply(.idle(0), 1, rate: 60)
            let a = Astride(b, tall: fig.tall)!, at = V3(0, 0.10, -0.33)
            n.simdPosition += n.simdOrientation.act(at)
            fig.pose = .ride
            b.saddle(.ride, a, at, matrix_identity_float4x4, nil, dt)
            let spin = v3(along * random.r(-5, 5) + normal * random.r(-3, 3), random.r(-1, 1))
            let t = Tumble(b.shot, b, v3(headingVec(heading) * len(v), random.r(0, 0.8)), spin: spin, bike: nil)
            b.settle()
            var ticks = 0
            while !t.rests && ticks < 425 {
                ticks += 1
                t.step(dt, city: city, vehicles: [])
                pos = V2(t.hip.x, t.hip.z)
                place()
                b.tumble(t, n, dt)
                measure()
            }
            guard t.rests else {
                print("FAIL never stopped", i, t.t, inset, depth)
                failed += 1
                continue
            }
            let supine: Bool
            (heading, supine) = Tumble.lies(t)
            b.turnTo = Tumble.down(b)
            place()
            b.tumble(t, n, 0)
            measure()
            let flying = depth
            depth = 0
            for tick in 1...49 {
                place()
                let pose = Pose.fall(Tumble.flat + dt * Float(tick), left: 99, back: supine)
                fig.apply(pose, dt, rate: 40)
                measure()
            }
            if inset > 0.02 || flying > 0.025 || depth > 0.01 || b.surface!.kick > 0.6 {
                print("FAIL facade", i, "wall", inset, "flight", flying, "lie", depth, "kick", b.surface!.kick)
                failed += 1
            }
            worst = max(worst, inset)
        }
        print("facade at kerb", failed, "failed of 40, worst wall depth", worst)
        return failed
    }
}

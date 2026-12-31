import Foundation
import simd

enum FallCheck {
    struct Site {
        let name: String, p: V2, d: V2
    }
    // Keep the original route for replay. The second batch visits separated edges and flights.
    static let seed = Int(ProcessInfo.processInfo.environment["PANAME_FALL_SEED"] ?? "0") ?? 0

    static func sites(_ town: Town) -> [Site] {
        var road: Site?, kerb: Site?, stairs: Site?, wall: Site?, ramp: Site?
        var edges = [(Float, Site)](), flights = edges
        var slope: Float = 0, width: Float = 0, level: Float = 1
        for key in town.lays.keys.sorted() {
            let lay = town.lays[key]!, l = lay.top, o = V2(Float(lay.x), Float(lay.z)) * 256
            for i in 0..<l.count {
                let a = l.p(i, 0), b = l.p(i, 1), c = l.p(i, 2), p = o + (a + b + c) / 3
                let d = perp(norm(b - a)), q = o + (a + b) / 2
                switch l.kind[i] {
                case .stairs:
                    let score = abs(cross2(b - a, c - a))
                    if lay.stepped(l, i) {
                        let n = simd_cross(v3(b - a, l.y[3 * i + 1] - l.y[3 * i]), v3(c - a, l.y[3 * i + 2] - l.y[3 * i]))
                        flights.append((score, Site(name: "stairs", p: p, d: norm(V2(n.x, n.z)))))
                    }
                case .road:
                    if abs(cross2(b - a, c - a)) > 40 && level > 0 {
                        let h = Floor.high(p)
                        let e = [V2(3, 0), V2(-3, 0), V2(0, 3), V2(0, -3)].map { abs(Floor.high(p + $0) - h) }.max()!
                        if e < level {
                            road = Site(name: "road", p: p, d: norm(b - a))
                            level = e
                        }
                    }
                case .walk:
                    let j = Int(l.nb[i * 3])
                    if j >= 0 && l.kind[j] == .road && dist(a, b) > 2 && Floor.high(q + d * 0.2) - Floor.high(q - d * 0.2) > 0.08 {
                        edges.append((dist(a, b), Site(name: "kerb", p: q, d: d)))
                    }
                default: break
                }
            }
            for h in town.ready[key]!.houses where h.home {
                for ring in h.rings {
                    func local(_ x: MM) -> V2 { V2(Float(x.x) / 1000, Float(x.y) / 1000) }
                    for i in ring.indices {
                        let a = local(ring[i]), b = local(ring[(i + 1) % ring.count]), d = perp(norm(b - a)), p = (a + b) / 2
                        guard dist(a, b) > width, town.what(p + d * 0.1) == .house, town.what(p - d * 0.4) == .walk,
                            town.what(p - d * 1.8) == .walk
                        else { continue }
                        width = dist(a, b)
                        wall = Site(name: "wall", p: p, d: d)
                    }
                }
            }
        }
        for b in town.bridges {
            for s in stride(from: Float(3), to: b.long - 2, by: 2) {
                let p = b.a + b.d * s, dy = Floor.high(p + b.d * 2) - Floor.high(p - b.d * 2)
                if abs(dy) > slope && abs(dy) < 0.45 {
                    slope = abs(dy)
                    ramp = Site(name: "ramp", p: p, d: dy > 0 ? b.d : -b.d)
                }
            }
        }
        func separated(_ list: [(Float, Site)]) -> [Site] {
            var sites = [Site]()
            for (_, site) in list.sorted(by: { $0.0 > $1.0 }) where sites.allSatisfy({ dist($0.p, site.p) > 12 }) {
                sites.append(site)
                if sites.count == 4 { break }
            }
            return sites
        }
        let walks = separated(edges), steps = separated(flights)
        kerb = walks.first
        stairs = steps.first
        var route = [road, kerb, stairs, wall, ramp].compactMap { $0 }
        if seed != 0 && route.count == 5 {
            route += walks.dropFirst()
            route += steps.dropFirst()
        }
        return route
    }

    struct Row {
        var count = 0, worst: Float = 0, at = "-", failures = 0
    }
    static func run(_ city: City, _ sites: [Site], _ visit: (Site) -> Void, _ picture: (Figure, Site, String) -> Void) {
        guard sites.count >= 5 else {
            SelfTest.check(false, "Missing fall sites")
            return
        }
        let old = RNG.dice, eye = Visage.eye, born = Body.count
        // How many people the town made before the test depends on the loading. The number of a body decides how it falls.
        let bodies = 1000 * abs(seed)
        defer {
            RNG.dice = old
            Visage.eye = eye
            Body.count = born
        }
        let people = [Crowd.zelie] + [0, 1, 8, 13, 20, 29, 36, 45].map { Crowd.everyone[$0] }
        Cast.shared?.prepare(people)
        let parts = FallSkin.Part.allCases, stride = parts.count + 1
        var rows = [Row](repeating: Row(), count: 4 * stride)
        let phases = ["fall", "lie", "rise", "after"], limits: [Float] = [0.025, 0.01, 0.015, 0.015]
        let floor = FallGround()
        var cpu = [Double](), skins = [String: FallSkin]()
        var kick: Float = 0
        let audit = FallAudit()
        FallSurface.audit = audit
        defer { FallSurface.audit = nil }
        var unbalanced = 0
        SelfTest.log("fall seed \(seed)")
        var gaps = [Float](repeating: 0, count: 5)
        var slides = [Float](repeating: 0, count: 4)
        var floating = [Int](repeating: 0, count: 5)
        var slip = [Int](repeating: 0, count: 4)
        var times = [[Double]](repeating: [], count: 4)
        var supported = SIMD3<Float>.zero
        var supineTrials = 0
        var settled = 0
        // Count each trial once per part. The probe and pictures are outside the timed tick.
        let dt: Float = 1 / 60
        for (s, first) in sites.prefix(5).enumerated() {
            let choices = sites.filter { $0.name == first.name }
            var site = first
            let startSite = cpu.count
            for trial in 0..<40 {
                let next = choices[trial * choices.count / 40]
                if trial == 0 || next.p != site.p {
                    site = next
                    visit(site)
                    SelfTest.log("fall site \(site.name) \(site.p) \(site.d) \((-3...3).map{Floor.high(site.p+site.d*Float($0)*0.4)})")
                }
                let id = s * 40 + trial, ride = trial % 2 == 1, who = people[(trial / 2) % people.count], player = who.name == "zelie"
                RNG.dice = RNG(UInt64(truncatingIfNeeded: seed &+ 813 &+ id))
                Body.count = bodies + id
                var random = RNG(UInt64(truncatingIfNeeded: seed &+ 717 &+ id))
                let fig = Figure(Look(who: who)), n = fig.node
                guard let b = fig.scan else {
                    SelfTest.check(false, "Missing scan \(who.name)")
                    return
                }
                if skins[who.name] == nil {
                    skins[who.name] = FallSkin(b, complete: true)
                    let groups = Set(skins[who.name]!.points.map { $0.part })
                    guard groups.count == parts.count else {
                        SelfTest.check(false, "Missing body part for \(who.name)")
                        return
                    }
                    SelfTest.log("\(who.name) \(who.body) \(skins[who.name]!.points.count) points")
                }
                let skin = skins[who.name]!
                var deep = [Float](repeating: 0, count: rows.count), frames = [Int](repeating: 0, count: rows.count), tick = 0
                let name = "\(site.name)/\(who.name)/\(ride ? "scooter" : "foot") #\(id)"
                guard let limbs = b.limbs else {
                    SelfTest.check(false, "Missing limbs for \(name)")
                    return
                }
                audit.start(b.rig, limbs, name)
                var seated = false
                var landmarks = SIMD3<Float>(repeating: 1)
                var gap = [Float](repeating: 0, count: 5)
                var slide = [Float](repeating: 0, count: 4)
                var locked = [V2?](repeating: nil, count: 4)
                func measure(_ phase: Int, _ start: UInt64) {
                    cpu.append(Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start) * 1e-6)
                    times[phase].append(cpu.last!)
                    var clearance = [Float](repeating: 10, count: 7)
                    let m = b.node.place, palette = b.rig.palette, base = phase * stride
                    floor.prepare()
                    let rest = phase == 1 && !b.lays
                    audit.check(b, tick, rest: rest)
                    let final = rest && left <= Pose.rising + dt
                    var hit = FallLoad()
                    var balance = final ? FallBalance(b, limbs) : nil
                    let onBack = final && supine
                    if onBack { landmarks = SIMD3<Float>(repeating: 1) }
                    for point in skin.points {
                        let p = m * point.at(palette), q = V2(p.x, p.z)
                        let i = base + point.part.rawValue, d = floor.high(q) - p.y
                        if phase == 1 || phase == 2 {
                            var k = 0
                            switch point.part {
                            case .hips: k = 1
                            case .torso, .back: k = 2
                            case .shoe: k = 3 + point.side
                            case .hand: k = 5 + point.side
                            default: break
                            }
                            clearance[k] = min(clearance[k], -d)
                        }
                        if final || phase == 2 { hit.sample(point, -d, b.rig, limbs) }
                        if final && d >= -0.015 { balance?.touch(point, q, b, limbs, supine) }
                        if onBack {
                            if point.part == .back { landmarks.x = min(landmarks.x, -d) }
                            if point.part == .upperArm || point.part == .back || point.part == .torso {
                                let y = b.rig.pivot[limbs.arms[point.side].upper].y
                                if abs(point.p.y - y) < 0.10 && abs(point.p.x) > 0.08 { landmarks.y = min(landmarks.y, -d) }
                            }
                            if point.part == .shoe && point.p.z < b.rig.pivot[limbs.legs[point.side].foot].z + 0.045 {
                                landmarks.z = min(landmarks.z, -d)
                            }
                        }
                        if d > deep[i] {
                            deep[i] = d
                            frames[i] = tick
                        }
                        if site.name == "wall" {
                            let w = simd_dot(q - site.p, site.d), j = base + parts.count
                            if w > deep[j] {
                                deep[j] = w
                                frames[j] = tick
                            }
                        }
                    }
                    if final || phase == 2 { audit.load(b, limbs, hit, final, Pose.rising - left, supine) }
                    if let balance {
                        if !balance.balanced {
                            unbalanced += 1
                            SelfTest.log(
                                "unbalanced \(name) frame \(tick) groups \(balance.groups) span \(balance.lo) \(balance.hi)"
                            )
                        }
                        seated = true
                        gap[0] = clearance[1]
                        gap[1] = clearance[2]
                        gap[2] = min(clearance[3], clearance[4])
                    }
                    if phase == 2 {
                        for j in 0..<4 {
                            let side = j % 2
                            guard (j < 2 ? b.bed.toe[side] : b.bed.hand[side]) != nil else {
                                locked[j] = nil
                                continue
                            }
                            let bone = j < 2 ? limbs.legs[side].toe : limbs.arms[side].hand
                            let w = m * V4(b.rig.spot(bone), 1), x = V2(w.x, w.z)
                            if let a = locked[j] { slide[j] = max(slide[j], dist(a, x)) } else { locked[j] = x }
                            let k = j < 2 ? 3 : 4
                            gap[k] = max(gap[k], clearance[3 + j])
                        }
                    }
                    tick += 1
                }
                let back = trial % 4 >= 2, d = site.d, angle = random.r(-0.55, 0.55)
                let speed = random.r(1.4, 3.1)
                var pos = site.p + perp(d) * random.r(-0.45, 0.45) - d * (site.name == "wall" ? 0.72 : (ride ? 1.05 : 0.34))
                var heading = headingOf(ride || !back ? d : -d) + angle, supine = back
                func place() {
                    n.simdPosition = v3(pos, Floor.high(pos))
                    n.simdOrientation = simd_quatf(angle: heading, axis: V3(0, 1, 0))
                    Visage.eye = n.simdPosition + V3(1, 1, 2)
                }
                place()
                fig.apply(.idle(0), 1, rate: 60)
                var fell: Float = 0, left: Float = player ? 2.1 : 2.6, vel = d * speed
                if ride {
                    let a = Astride(b, tall: fig.tall)!, at = V3(0, 0.10, -0.33)
                    n.simdPosition += n.simdOrientation.act(at)
                    fig.pose = .ride
                    b.saddle(.ride, a, at, matrix_identity_float4x4, nil, dt)
                    let spin = v3(perp(d) * random.r(-5, 5) + d * random.r(-3, 3), random.r(-1, 1))
                    let t = Tumble(b.shot, b, v3(headingVec(heading) * speed, random.r(0, 0.8)), spin: spin, bike: nil)
                    b.settle()
                    while !t.rests && tick < 425 {
                        let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
                        t.step(dt, city: city, vehicles: [])
                        pos = V2(t.hip.x, t.hip.z)
                        place()
                        b.tumble(t, n, dt)
                        measure(0, start)
                    }
                    guard t.rests else {
                        SelfTest.check(false, "Fall \(id) never came to rest")
                        return
                    }
                    (heading, supine) = Tumble.lies(t)
                    vel = .zero
                    fell = Tumble.flat
                    left = Pose.rising + Tumble.pause
                    b.turnTo = Tumble.down(b)
                    place()
                    b.tumble(t, n, 0)
                    audit.check(b, tick, rest: false)
                    SelfTest.log("rest \(id) \(t.t) \(heading) \(supine) \(pos)")
                }
                var after = 0
                while after < 60 && tick < 800 {
                    let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
                    if left > 0 {
                        fell += dt
                        left = b.lays ? max(left - dt, Pose.rising) : left - dt
                        vel *= exp(-3 * dt)
                        pos += vel * dt
                        pos = b.up(pos, city)
                        for x in Game.lying(heading) {
                            if let w = city.resolve(pos + x, player ? 0.28 : 0.26, y: n.simdPosition.y) { pos = w.0 - x }
                        }
                        place()
                        var pose = Pose.fall(fell, left: left, back: supine)
                        if !player { pose.trail(fell, V2(0, supine ? -len(vel) : len(vel)), back: supine) }
                        fig.apply(pose, dt, rate: 40)
                        let phase = pose.rise >= 0 ? 2 : fell < 0.8 ? 0 : 1
                        measure(phase, start)
                        if trial == 0 && ((left > Pose.rising && left <= Pose.rising + dt) || (pose.rise >= 0.42 && pose.rise < 0.42 + dt))
                        {
                            picture(fig, site, phase == 1 ? "lie" : "rise")
                        }
                    } else {
                        after += 1
                        fig.apply(.idle(Float(after) * dt), dt)
                        measure(3, start)
                    }
                }
                guard after == 60, b.surface != nil else {
                    SelfTest.check(false, "Incomplete recovery \(id)")
                    return
                }
                if seated { settled += 1 }
                if supine {
                    supported = simd_max(supported, landmarks)
                    supineTrials += 1
                }
                if let surf = b.surface {
                    kick = max(kick, surf.kick)
                    if gap[3...].max()! > 0.015 || slide.max()! > 0.03 || surf.kick > 0.6 {
                        SelfTest.log("trial \(id) gaps (m) \(gap), slide (m) \(slide), upward correction (m/s) \(surf.kick)")
                    }
                }
                for j in gap.indices {
                    if gap[j] > 0.015 { floating[j] += 1 }
                    gaps[j] = max(gaps[j], gap[j])
                }
                for j in slide.indices {
                    if slide[j] > 0.03 { slip[j] += 1 }
                    slides[j] = max(slides[j], slide[j])
                }
                for i in rows.indices {
                    let d = deep[i]
                    if d > 0.02 { rows[i].count += 1 }
                    if d > (i % stride == parts.count ? 0.02 : limits[i / stride]) { rows[i].failures += 1 }
                    if d > rows[i].worst {
                        rows[i].worst = d
                        rows[i].at = "\(name) frame \(frames[i])"
                    }
                }
            }
            let cost = cpu[startSite...]
            SelfTest.log(String(format: "%@ CPU ms mean %.4f worst %.4f", first.name, cost.reduce(0, +) / Double(cost.count), cost.max()!))
        }
        SelfTest.log("200 trials at 60 Hz. The wall row tests the 40 facade trials and uses the same denominator.")
        SelfTest.log("phase part >2cm worst(cm) failures location")
        for (i, r) in rows.enumerated() {
            let j = i % stride, name = j == parts.count ? "wall" : String(describing: parts[j])
            SelfTest.log(
                "\(phases[i/stride]) \(name) "
                    + String(format: "%.1f%% %.2f %d ", Float(r.count) * 100 / Float(200), 100 * r.worst, r.failures) + r.at)
        }
        SelfTest.log(String(format: "Peak upward correction %.4f m/s", kick))
        for (name, peak) in [("leg", audit.leg), ("arm", audit.arm), ("attachment", audit.joint), ("rest motion", audit.motion)] {
            SelfTest.log(String(format: "%@ error %.4f cm at %@", name, peak.value * 100, peak.at))
        }
        SelfTest.log("rest reversals \(audit.reversals.value) per second at \(audit.reversals.at)")
        for (i, part) in ["resting hips", "resting trunk", "resting shoe", "loaded shoe", "loaded hand"].enumerated() {
            let reason = i < 3 ? "above 1.5 cm (diagnostic)" : "over limit"
            SelfTest.log(String(format: "%@ gap %.2f cm, %d %@", part, abs(100 * gaps[i]), floating[i], reason))
        }
        for (i, part) in ["left shoe", "right shoe", "left hand", "right hand"].enumerated() {
            SelfTest.log(String(format: "%@ slide %.2f cm, %d over limit", part, 100 * slides[i], slip[i]))
        }
        SelfTest.log(
            String(
                format: "%d supine trials, gaps in cm for back %.2f, shoulder %.2f, heel %.2f", supineTrials, abs(supported.x) * 100,
                abs(supported.y) * 100, abs(supported.z) * 100))
        for (phase, ms) in zip(phases, times) where !ms.isEmpty {
            SelfTest.log(
                String(
                    format: "%@ CPU ms mean %.4f p99 %.4f worst %.4f", phase, ms.reduce(0, +) / Double(ms.count),
                    ms.sorted()[ms.count * 99 / 100], ms.max()!))
        }
        cpu.sort()
        SelfTest.log("thread ms mean \(cpu.reduce(0,+)/Double(cpu.count)) p99 \(cpu[cpu.count*99/100]) max \(cpu.last!)")
        let target = cpu.reduce(0, +) / Double(cpu.count) <= 0.2 && cpu[cpu.count * 99 / 100] <= 0.6 && cpu.last! <= 1
        SelfTest.log("Offline CPU target of 0.20 / 0.60 / 1.00 ms \(target ? "met" : "missed")")
        audit.report()
        SelfTest.check(settled == 200, "all 200 falls reached a lying pose")
        SelfTest.check(unbalanced == 0, "two supports within 1.5 cm bracketing the mass, \(unbalanced) unbalanced")
        SelfTest.check(audit.leg.value <= 0.005 && audit.arm.value <= 0.005, "limb lengths within 0.5 cm")
        SelfTest.check(audit.joint.value <= 0.01, "hip, shoulder, waist and neck attachments within 1 cm")
        SelfTest.check(audit.motion.value <= 0.002 && audit.reversals.value <= 6, "rest motion within 2 mm and six reversals per second")
        SelfTest.check(gaps[3...].max()! <= 0.015, "loaded contacts within 1.5 cm")
        SelfTest.check(slides.max()! <= 0.03, "loaded feet and hands within 3 cm of their plants")
        SelfTest.check(kick <= 0.6, "upward correction within 0.6 m/s")
        // A few frames in a hundred thousand try several ways of kneeling. They may cost more, but never what a player could see.
        SelfTest.check(
            cpu.reduce(0, +) / Double(cpu.count) < 0.45 && cpu[cpu.count * 99 / 100] < 1.2 && cpu.last! < 4,
            "mean under 0.45 ms, 99 of 100 frames under 1.2 ms, none over 4 ms")
        SelfTest.check(rows.allSatisfy { $0.failures == 0 }, "skinned fall depths")
    }
}

extension SelfTest {
    /// `town falls`: whoever falls meets the ground of the survey, and a hard push costs no more than any other fall, though the body then lies metres from where it was hit
    static func townFalls(_ t: Town) {
        begin()
        let floor = FallGround(), places = spots(t, 400, 77, 30).prefix(90), people = [0, 1, 8, 13, 20, 29].map { Crowd.everyone[$0] },
            dt: Float = 1 / 60
        floor.prepare()
        var rng = RNG(9), off = 0, n = 0, most = 0.0, long = 0
        for p in places {
            for _ in 0..<2000 {
                let q = p + V2(rng.r(-12, 12), rng.r(-12, 12))
                if floor.high(q) != Floor.high(q) { off += 1 }
                n += 1
            }
        }
        check(off == 0, "the ground of a fall is that of the survey: \(off) of \(n) places differ")
        Cast.shared?.prepare(people)
        for (i, p) in places.enumerated() {
            let fig = Figure(Look(who: people[i % people.count]))
            guard fig.scan != nil else { return check(false, "missing scan") }
            var pos = g.walkSpot(p), v = headingVec(Float(i)) * 14, worst = 0.0
            for k in 0..<130 {
                if k > 35 { v *= exp(-6 * dt) }
                pos += v * dt
                let y = t.stand(pos, City.ground(pos))
                if let wall = g.city.resolve(pos, 0.3, y: y) {
                    pos = wall.0
                    v -= wall.1 * min(0, simd_dot(v, wall.1)) * 1.3
                }
                fig.node.simdPosition = v3(pos, y)
                let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
                fig.apply(.fall(Float(k) * dt, left: 99, back: i % 2 == 0), dt, rate: 40)
                worst = max(worst, Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start) / 1e6)
            }
            most = max(most, worst)
            if worst >= 4 {
                log(String(format: "   %.1f ms at %.0f, %.0f", worst, pos.x, pos.y))
                long += 1
            }
        }
        check(
            long == 0,
            String(format: "none of \(places.count) falls after a push of 50 km/h needs 4 ms for a picture: \(long) do, at most %.1f", most)
        )
    }
    static func fallPictures() {
        let sites: [FallCheck.Site]
        if let town = City.town, !town.invented {
            sites = FallCheck.sites(town)
            begin()
        } else {
            falls()
            guard let (x, s, e) = stone(clear: true), let (wall, out) = facade() else {
                check(false, "No clear kerb or wall")
                return
            }
            sites = [
                .init(name: "road", p: Street.at(50, 0), d: Street.d),
                .init(name: "kerb", p: Street.at(x, s * e), d: Street.r * s),
                .init(name: "stairs", p: V2(-125, -891), d: V2(0, -1)),
                .init(name: "wall", p: wall, d: -out),
                .init(name: "hill", p: V2(-125, -800), d: V2(0, -1))
            ]
        }
        guard sites.count >= 5 else {
            check(false, "Missing fall sites on this plan")
            return
        }
        g.sky.hour = 13
        g.fixedRain = 0
        g.rain = 0
        g.wet = 0
        noHud = true
        g.player.fig.node.isHidden = true
        for p in g.peds { p.fig.node.isHidden = true }
        for v in g.vehicles { v.node.isHidden = true }
        var shots = 0
        FallCheck.run(
            g.city, sites,
            { site in
                City.town?.arrive(site.p)
            }
        ) { fig, site, phase in
            guard ["road", "kerb", "stairs"].contains(site.name) else { return }
            let n = fig.node, center = n.simdPosition, dir = n.simdOrientation.act(V3(1, 0, 0))
            g.scene.rootNode.addChildNode(n)
            defer { n.removeFromParentNode() }
            let p = V2(center.x, center.z), side = V2(dir.x, dir.z)
            let camera = Floor.high(p + side * 2.5) < Floor.high(p - side * 2.5) ? p + side * 2.5 : p - side * 2.5
            g.scene.cam.pos = v3(camera, Floor.high(camera) + 0.6)
            g.scene.cam.look = center + V3(0, phase == "lie" ? 0.22 : 0.43, 0)
            g.scene.cam.fieldOfView = 44
            g.camPos = g.scene.cam.pos
            g.scene.cut = true
            shot("falls-\(site.name)-\(phase)")
            shots += 1
        }
        check(shots == 6, "six views of lying and rising")
    }
}

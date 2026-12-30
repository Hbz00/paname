import Foundation
import simd

/// People on two wheels: scooters, and bicycles whose riders pedal, coast, and put a foot down when they stop.
/// For the traffic a bicycle is a slow, light scooter; only what you see is different, and nobody can take it.
final class Cyclists {
    final class Rider {
        let v: Vehicle, fig: Figure, look: Int, from: V2
        var shift: Float = 0, lagPose: Float = 0
        var seatPose: Perch?
        lazy var draw: () -> Void = { [weak self] in
            guard let r = self, let p = r.seatPose, let b = r.fig.scan, r.v.rider === r else { return }
            let v = r.v, d2 = simd_distance_squared(v.node.simdPosition, Visage.eye)
            b.ride(
                p.from(Cyclists.at), &r.seat, steer: v.steer, speed: v.speed, slow: v.throttle < -0.1 && v.speed > 0.5 ? 1 : 0,
                lean: v.lean, near: d2 < Visage.far * Visage.far, r.lagPose)
        }
        var crank = Float.random(in: 0...6), foot: Float = 0, lag: Float = 0, wheels: [Node] = [], cranks: Node? = nil, seat = Body.Saddle()
        init(_ v: Vehicle, _ f: Figure, _ l: Int) {
            self.v = v
            from = v.pos
            fig = f
            look = l
        }
    }
    unowned let g: Game
    private(set) var all: [Rider] = []
    private var frame = 0
    private lazy var short: [Int] = g.looks.indices.filter { i in
        guard i < Crowd.everyone.count else { return false }
        let p = Crowd.everyone[i]
        return p.age < 0.6 && !p.outfit.contains { $0.hat || [.skirt, .phones, .hood, .coat, .tote, .pack, .cross].contains($0.kind) }
            && [.buzz, .crop, .part, .quiff, .swept, .sides, .curlyShort, .afroShort, .pixie, .bald, .bob, .tail].contains(p.style)
    }
    init(_ g: Game) { self.g = g }
    var many: Int { short.count }
    /// a helmet, and the hair pressed under it
    static func wear(_ f: Figure, _ jet: Bool, _ c: V3) {
        let h = Thing.node(jet ? .helmet : .cycleHelmet)
        h.tint = c
        f.scan?.top.addChildNode(h)
        f.scan?.node.shell = jet ? 2 : 1
    }
    /// whoever may be seen in a helmet
    var wearers: [Int] { short }

    // MARK: the machine
    private static var frames: [Model] = [], spokes: Model! = nil, arms: Model! = nil
    static let axle: [V3] = [V3(0, 0.340, 0.525), V3(0, 0.340, -0.525)], bottom = V3(0, 0.275, -0.085), saddle = V3(0, 0.915, -0.275)
    private static var cycles: [Chassis.Frame] = []
    static func prepare() {
        if !frames.isEmpty { return }
        let st = V3(0.58, 0.58, 0.58), blk = V3(0.016, 0.016, 0.017)
        frames = (0..<3).map { k in Kit.craft([8, 24, 70], shadow: 35) { Craft.bicycle($0, $1, k, go: true) } }
        cycles = frames.enumerated().map { k, m in
            let a = Chassis.Frame(.scooter, axle), q = m.lods[0].corners.map { V3(-$0.px, $0.py, $0.pz) }
            a.flank = k == 2 ? 0.0125 : 0.018
            a.crown = (0...29).map { a.flank * (1 - cos(Float($0) * 0.05)) }
            a.shape = Chassis.Outline(q.filter { $0.y > 0.12 && $0.y < 1.12 }.map { V2($0.x, $0.z) })
            var p = Chassis.Outline.parts[.scooter]!
            p.body = Chassis.Outline.rind(q)
            p.fork = []
            a.cycle = p
            return a
        }
        spokes = Kit.craft([9, 26], shadow: 0) { m, l in
            let n = l == 0 ? 28 : 12
            m.tube([V3(-0.030, 0, 0), V3(0.030, 0, 0)], 0.016, .chrome, st, seg: 8)
            for i in 0..<n {
                let a = Float(i) / Float(n) * 2 * .pi, h = a + (i % 2 == 0 ? 0.45 : -0.45), x: Float = i % 4 < 2 ? 0.024 : -0.024
                m.tube(
                    [V3(x, sin(h) * 0.018, cos(h) * 0.018), V3(0, sin(a) * 0.295, cos(a) * 0.295)], l == 0 ? 0.0011 : 0.0016, .chrome, st,
                    seg: 3)
            }
        }
        arms = Kit.craft([10, 30], shadow: 0) { m, l in
            for (x, a) in [(Float(0.066), Float(0)), (-0.060, .pi)] {
                let e = V3(x, sin(a) * 0.168, cos(a) * 0.168)
                m.tube([V3(x, 0, 0), e], 0.0085, .chrome, st, seg: l == 0 ? 8 : 4)
            }
            for k in 0..<5 {
                let a = Float(k) / 5 * 2 * .pi
                m.tube([V3(0.052, 0, 0), V3(0.052, sin(a) * 0.078, cos(a) * 0.078)], 0.005, .chrome, st * 0.8, seg: 4)
            }
            _ = blk
        }
        for m in frames + [spokes!, arms!] { for g in m.lods { g.group() } }
    }
    private func node(_ m: Model) -> Node {
        let n = Node(geometry: m.lods[0])
        n.lods = Array(zip(m.dist, m.lods.dropFirst()))
        n.castsShadow = false
        return n
    }

    /// somebody gets on. bike: which bicycle, or -1 for the scooter it already is
    func mount(_ v: Vehicle, bike: Int) {
        v.wake()
        var far = [Int: Float]()
        for i in short { far[i] = 300 }
        for p in g.peds where far[p.lookId] != nil { far[p.lookId] = min(far[p.lookId]!, dist(p.pos, v.pos)) }
        for r in all where far[r.look] != nil { far[r.look] = min(far[r.look]!, dist(r.v.pos, v.pos)) }
        let top = far.values.max() ?? 0, k = g.rng.pick(short.filter { far[$0]! >= min(top, 120) - 0.01 }), f = g.figure(k, g.looks[k]),
            r = Rider(v, f, k)
        v.rider = r
        all.append(r)
        if bike >= 0 {
            Cyclists.prepare()
            v.c.of = Cyclists.cycles[bike]
            v.old = v.c
            v.bike = bike
            v.locked = true
            v.health = 1e6
            let m = Cyclists.frames[bike]
            v.shell.geometry = m.lods[0]
            v.shell.lods = Array(zip(m.dist, m.lods.dropFirst()))
            v.shell.tint = V3(1, 1, 1)
            for c in v.shell.children { c.removeFromParentNode() }
            for c in v.node.children where c !== v.shell { c.removeFromParentNode() }
            v.lampNode = nil
            v.brakeNode = nil
            v.turnNodes = [nil, nil]
            v.fork = nil
            v.legs = nil
            v.beam = nil
            v.prop = nil
            v.load = nil
            v.wheels = []
            for a in Cyclists.axle {
                let n = node(Cyclists.spokes)
                n.simdPosition = a
                v.shell.addChildNode(n)
                r.wheels.append(n)
            }
            let c = node(Cyclists.arms)
            c.simdPosition = Cyclists.bottom
            v.shell.addChildNode(c)
            r.cranks = c
        }
        if bike < 0 || g.rng.chance(0.55) {
            Cyclists.wear(
                f, bike < 0,
                g.rng.pick([
                    V3(0.62, 0.62, 0.60), V3(0.02, 0.02, 0.023), V3(0.15, 0.16, 0.17), V3(0.03, 0.05, 0.11), V3(0.30, 0.03, 0.03),
                    V3(0.03, 0.075, 0.06)
                ]))
        }
        f.pose = .ride
        g.scene.rootNode.addChildNode(f.node)
        show(r, 1, first: true)
    }
    /// back to being nobody in particular
    func release(_ r: Rider) {
        guard all.contains(where: { $0 === r }) else { return }
        all.removeAll { $0 === r }
        r.v.rider = nil
        r.fig.clear()
        r.fig.pose = Pose()
        r.fig.scan?.settle()
        r.fig.node.removeFromParentNode()
        if r.look >= 0 { g.pool[r.look, default: []].append(r.fig) }
    }
    /// Thrown off by a crash: out of the saddle, with the speed the machine had, and in the helmet they wore. Nobody watches the limbs of whoever falls far away: they fall as people on foot do
    @discardableResult func fall(_ v: Vehicle, _ before: V2, out: V2) -> Ped? {
        guard let r = v.rider else { return nil }
        let seen = simd_distance(v.node.simdPosition, Visage.eye) < Cyclists.watched, body = r.fig.scan,
            t = seen && body?.limbs != nil ? g.launch(body!, v, before, out: out, tips: 0, up: 0) : nil,
            helmet = r.fig.scan?.top.children.first, shell = r.fig.scan?.node.shell ?? 0
        release(r)
        v.driver = nil
        v.c.topple()
        let p = g.spawnPed(.civ, v.pos, v.heading, who: r.look)
        if g.timeTownLife { p.fellFrom = v.id }
        if let h = helmet {
            p.fig.scan?.top.addChildNode(h)
            p.fig.scan?.node.shell = shell
        }
        if let t { p.thrown(t, 18) } else { p.knock(before * 0.6 + out * 2, 2.4, 18) }
        g.audio.oneShot(.punch, at: v.pos, vol: 0.7)
        return p
    }
    private static let watched: Float = 60

    // MARK: every step
    func step(_ dt: Float) {
        frame += 1
        for r in all {
            let v = r.v
            if v.node.parent == nil || v.driver == nil || v.dead || r.fig.node.parent == nil {
                release(r)
                continue
            }
            let sp = v.speed
            for w in r.wheels { w.simdOrientation = simd_quatf(angle: v.spin, axis: V3(1, 0, 0)) }
            if v.bike >= 0 {
                if (v.driver?.cruise?.a ?? 0) > -0.35 && sp > 0.5 { r.crank += sp / 0.34 / 2.7 * dt }
                r.cranks?.simdOrientation = simd_quatf(angle: r.crank, axis: V3(1, 0, 0))
            }
            r.foot = clampf(r.foot + (sp < 0.5 ? dt * 3 : -dt * 2.4), 0, 1)
            r.lag += dt
            let d2 = simd_distance_squared(v.node.simdPosition, Visage.eye), every = g.life.often(v.node.simdPosition, d2)
            place(r)
            if (frame + v.id) % every == 0 {
                show(r, min(r.lag, 0.2))
                r.lag = 0
            }
        }
    }
    /// where the rider's own space begins, seen from the machine
    private static let at = V3(0, 0.10, -0.30)
    private func place(_ r: Rider) {
        let v = r.v, q = v.node.simdOrientation * v.shell.simdOrientation
        r.fig.node.simdOrientation = q
        r.fig.node.simdPosition = v.node.simdPosition + v.node.simdOrientation.act(v.shell.simdPosition) + q.act(Cyclists.at)
    }
    /// seated by the same hand as whoever drives a car: hips on the saddle, palms on the grips, soles on the pedals, and a foot down at a halt
    private func show(_ r: Rider, _ dt: Float, first: Bool = false) {
        if first {
            place(r)
            r.seat = Body.Saddle()
        }
        let v = r.v
        guard let b = r.fig.scan else {
            r.fig.apply(.ride, dt, rate: first ? 60 : 12)
            return
        }
        r.seatPose =
            v.bike >= 0
            ? Perch.bicycle(r.crank, racer: v.bike == 2, down: smooth(0, 1, r.foot), b.node.simdScale.x) : Perch.scooter(v.shownBars)
        r.lagPose = dt
        if first { r.draw() } else { g.life.more.append((r.fig, r.draw)) }
    }  // with everybody else's bodies, on several threads
}

extension Cyclists {
    /// Use part of the existing traffic allowance. TownDrive still owns junctions and lights.
    func fillTown(_ c: V2, _ room: Int) -> Int {
        let before = all.count
        guard let town = City.town, !short.isEmpty else { return 0 }
        let day = g.sky.hour >= 7 && g.sky.hour < 21.5
        var left = min(room, (day ? (g.rain > 0.3 ? 6 : 9) : 3) - all.reduce(0) { $0 + ($1.v.node.parent != nil ? 1 : 0) })
        if left <= 0 { return 0 }
        let roads = g.city.roads
        for _ in 0..<(g.arrived ? 52 : (g.newHere > 0 ? 26 : 12)) {
            let p = c + headingVec(g.rng.r(0, 6.283)) * g.rng.r(20, 125)
            guard let (i, _, _) = roads.nearestEdge(p) else { continue }
            let e = roads.edges[i], length = roads.edgeLen(i)
            guard !e.dead, e.half > 1.65, e.stretch < 0, length > 14 else { continue }
            let from = e.oneway || g.rng.chance(0.5) ? e.a : e.b, to = roads.other(i, from)
            if roads.blind[i * 2 + (to == e.b ? 0 : 1)] { continue }
            let lane = Driver.offs(e).count - 1, d = norm(roads.nodes[to].p - roads.nodes[from].p)
            let s0 = Driver.sb(g.city, i, from) + 3, s1 = length - Driver.sb(g.city, i, to) - 9
            if s1 <= s0 || Driver.inner(g.city, i, 4.5) { continue }
            let raw = Driver.lanePoint(roads, i, from: from, g.rng.r(s0, s1), lane)
            let q = town.routes?.place(raw, roads, i, from, lane, .scooter) ?? raw
            guard dist(q, c) > 13, dist(q, c) < 128, town.here(q), town.what(q) == .road,
                g.arrived || (!g.seen(q, 1.2) && !g.seen(q + d * 0.6, 1.2)),
                !g.vehicles.contains(where: { ($0.awake ? dist($0.pos, q) < 11 : $0.contains(q, 0.92)) }),
                !g.peds.contains(where: { dist($0.pos, q) < 3 }), town.push(q, 0.52) == nil
            else { continue }
            let bike = g.rng.chance(0.65), v = g.spawnCar(.scooter, Spec.paint(.scooter, &g.rng), q, headingOf(d))
            v.driver = Driver(.cruise, seed: v.id)
            v.driver!.keepRight = true
            v.driver!.start(g.city, i, to: to, lane: lane, kind: .scooter)
            v.vel = d * 4
            mount(v, bike: bike ? g.rng.i(3) : -1)
            left -= 1
            if left <= 0 || !g.arrived { return all.count - before }
        }
        return all.count - before
    }
}
extension Cyclists.Rider {
    /// Only pull out on a clear straight, leaving a bicycle's width alongside the slower rider.
    func lane(_ g: Game, _ dt: Float, _ target: inout V2, _ speed: inout Float) {
        if v.bike >= 0 { speed = min(speed, 4.4 + Float(v.id % 6) * 0.26) }
        guard let town = City.town, let driver = v.driver else { return }
        let d = norm(target - v.pos), side = perp(d)
        // The look-ahead starts at the rider. Count the sideways distance already covered.
        let a = driver.gone.last?.p ?? from, b = driver.path.first?.p ?? target
        // Beyond the next point of the way the look-ahead lies on the way itself.
        let far = dist(v.pos, b), rest = far > 0.1 ? max(0, 1 - dist(v.pos, target) / far) : 0
        let got = dist(a, b) > 4 ? clampf(simd_dot(v.pos - a, perp(norm(b - a))), -1.3, 1.3) * rest : 0
        var offset: Float = 0
        if simd_dot(d, v.fwd) > 0.97 && !driver.busy {
            // The surveyed way already includes the ordinary riding offset.
            let included: Float = town.routes == nil ? 0 : 0.43
            offset = 0.43 - included
            for o in g.vehicles where o !== v && o.rider != nil && o.speed + 0.6 < speed {
                let q = o.pos - v.pos, along = simd_dot(d, q)
                if along > 0 && along < 11 && abs(simd_dot(q, side)) < 1.3 && simd_dot(d, o.fwd) > 0.95 { offset = -1.16 - included }
            }
            let q = target + side * (offset - got)
            for k in 0...2 {
                let a = q + d * Float(k * 3)
                if town.what(a) != .road || g.vehicles.contains(where: { $0 !== v && $0.contains(a, 0.86) }) {
                    offset = 0
                    break
                }
            }
        }
        shift = damp(shift, offset, 3, dt)
        if offset != 0 || abs(shift) > 0.01 { target += side * (shift - got) }
    }
}

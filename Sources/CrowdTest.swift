import Foundation
import simd

/// `drive people`: nobody on foot is ever inside a vehicle or a wall: people passing a car on the pavement, cars creeping up to somebody who stands, a car that presses the player against a house, a rider thrown into a parked car, people knocked down beside one. No pictures
extension SelfTest {
    /// how far a point is inside a vehicle, 0 when it is outside
    static func within(_ p: V2, _ v: Vehicle) -> Float {
        let q = p - v.pos
        return max(0, Chassis.Outline.now(v.c).inside(V2(simd_dot(q, perp(v.fwd)), simd_dot(q, v.fwd))))
    }
    static func people() {
        let c: City = g.city
        begin()
        sim(8, until: { !g.player.gone })
        g.missions.clean()
        var r = RNG(3)
        let dt: Float = 1 / 60
        func fresh(_ p: V2) {
            g.input.clear()
            if g.player.vehicle != nil { g.exitCar(force: true) }
            empty()
            g.taken = []
            g.player.downT = 0
            g.player.gone = false
            g.mode = .play
            put(p, 0)
            calm()
        }
        func calm() {
            g.heat = 0
            g.player.hp = 1e6
            g.copTimer = 1e6
        }
        func car(_ k: Kind, _ p: V2, _ h: Float) -> Vehicle {
            let v = g.spawnCar(k, 4, p, h)
            v.wake()
            v.mission = true
            return v
        }
        g.input.clear()
        if g.player.vehicle != nil { g.exitCar(force: true) }
        empty()
        furnish(nil)
        find()
        let P = g.player, nose = Chassis.Outline.of(.hatch).p.map(\.y).max()!
        // the nose arrives between control and the second correction, or already touches at the first
        // a wall that somebody can stand against and a car can reach: nothing else may hold it up
        var spot: (V2, V2)? = nil
        for m in stride(from: Float(-60), to: 300, by: 2) where spot == nil {
            for side in [Float(1), -1] where spot == nil {
                let out = Street.r * -side, a = Street.at(m, 7 * side), b = Street.at(m, 40 * side), t = c.raycast(a, b)
                if t >= 1 { continue }
                let q = a + (b - a) * t + out * 0.34
                if c.resolve(q - out * 0.03, 0.34) == nil || c.resolve(q + out * 0.03, 0.34) != nil { continue }
                empty()
                let v = car(.hatch, q + out * (nose + 0.36), headingOf(-out))
                var k = v.c, clear = c.hits(k).isEmpty
                for _ in 0..<4 {
                    k.pos -= out * 0.08
                    clear = clear && c.hits(k).isEmpty
                }
                if clear { spot = (q, -out) }
            }
        }
        check(spot != nil, "a wall with a free way to it")
        let (wallAt, inward) = spot ?? (wallP + wallN * 0.34, -wallN)
        for hz in [30, 60] {
            for who in ["player", "walker", "already touching"] {
                empty()
                let t = 1 / Float(hz), d = inward, p = wallAt, early = who == "already touching", other = who == "walker"
                let gap: Float = early ? 0.32 : 0.36, v = car(.hatch, p - d * (nose + gap), headingOf(d))
                v.vel = d * 6
                v.manned = true
                P.pos = other ? p - d * 12 : p
                P.hp = 100
                g.rest()
                let w = other ? g.spawnPed(.civ, p, 0) : nil
                w?.mission = true
                w?.state = .stand
                let ready = c.resolve(p + d * 0.03, 0.34) != nil && (v.out(p, 0.34) != nil) == early
                let from = v.pos
                for _ in 0..<2 {
                    g.control([], t)
                    g.world(t)
                }
                let harm = 100 - (w?.hp ?? P.hp)
                check(
                    ready && (other ? w?.state == .air && abs(harm - 25.2) < 2 : P.downT > 0 && abs(harm - 12.6) < 1),
                    "\(who) against the wall at \(hz) Hz, one blow: \(harm)"
                        + String(
                            format: " (ready %@, %@ m from the car at first, the car drove %.2f m and does %.1f m/s, held by %@)",
                            "\(ready)", "\(gap)", dist(from, v.pos), len(v.vel),
                            {
                                var k = v.c
                                let old = k
                                return "\(k.free(c, old, old.pos)) stands in \(c.hits(k).count)"
                            }()))
            }
        }
        P.pos = Street.at(60, 2)
        g.rest()
        for k in [Kind.scooter, .hatch] {
            empty()
            let v = car(k, Street.at(80, 2), 0), bike = k == .scooter
            v.vel = v.fwd * 7
            v.lean = bike ? -0.55 : 0
            let x: Float = bike ? 0.8 : v.hw + 0.26, z: Float = bike ? -0.22 : v.hl + 0.26, q = v.pos + perp(v.fwd) * x + v.fwd * z,
                w = g.spawnPed(.civ, q, 0)
            w.mission = true
            w.state = .stand
            let ready = v.contains(q, 0.28) != bike && (v.out(q, 0.28) != nil) == bike
            g.world(0.001)
            check(
                ready && !w.removed && (bike ? w.hp < 100 && w.state == .air : w.hp == 100),
                "fast \(k): a leaning rider hits, an empty corner misses")
        }
        // a car left across a pavement
        do {
            var near = Set<ObjectIdentifier>(), through: [ObjectIdentifier: Float] = [:], passed = 0, side: [ObjectIdentifier: Float] = [:]
            for _ in 0..<7 {
                let B = r.i(c.blocks.count), b = c.blocks[B].loop
                if b.count < 3 { continue }
                let i = r.i(b.count), e = b[(i + 1) % b.count], p = mix2(b[i], e, 0.5), d = norm(e - b[i])
                fresh(p)
                let v = car(.hatch, p, headingOf(perp(d)))
                g.player.vehicle = v
                g.player.fig.node.isHidden = true
                for k in 0..<3 {
                    let s = p - d * (5 + Float(k) * 2.5)
                    if dist(b[i], p) < 4 || c.insideBuilding(s) { continue }
                    let q = g.spawnPed(.civ, s, headingOf(d))
                    q.block = B
                    q.vert = (i + 1) % b.count
                    q.dir = 1
                    q.mission = true
                }
                sim(
                    25,
                    each: {
                        calm()
                        for q in g.peds where !q.out && dist(q.pos, v.pos) < 6 {
                            let id = ObjectIdentifier(q), w = within(q.pos, v)
                            near.insert(id)
                            if w > 0.05 { through[id] = max(through[id] ?? 0, w) }
                            let s = simd_dot(q.pos - v.pos, d)
                            if let o = side[id], o * s < 0 { passed += 1 }
                            side[id] = s
                        }
                    })
            }
            check(
                near.count > 5 && through.isEmpty,
                String(
                    format: "%d people come past a car across the pavement, %d of them walk through it, up to %.2f m deep; %d get round it",
                    near.count, through.count, through.values.max() ?? 0, passed))
        }
        // creeping up to somebody
        do {
            var worst: Float = 0, at: Float = 0, met = 0
            for sp in [Float(0.6), 1.0, 2.5, 3.5] {
                let q = Street.at(60, 2), h = headingOf(Street.d)
                fresh(q)
                let v = car(.hatch, q, h)
                g.player.vehicle = v
                for x in g.vehicles where x !== v { x.node.removeFromParentNode() }
                g.vehicles = [v]
                let w = g.spawnPed(.civ, q + headingVec(h) * 5, 0)
                w.mission = true
                w.state = .stand
                w.timer = 99
                let start = w.pos
                sim(
                    8 / sp,
                    each: {
                        calm()
                        g.vehicles.removeAll { $0 !== v }
                        v.vel = v.fwd * sp
                        let i = within(w.pos, v)
                        if i > worst && w.state != .air {
                            worst = i
                            at = sp
                        }
                    })
                if !w.removed && dist(w.pos, start) > 0.1 { met += 1 }
            }
            check(
                met == 4 && worst < 0.05,
                String(format: "a creeping car pushes somebody aside: %.2f m inside it at worst, at %.1f m/s", worst, at))
        }
        // pressed against a house
        do {
            var bad = 0, n = 0, deep: Float = 0, leap: Float = 0
            for _ in 0..<110 {
                let b = c.blocks[r.i(c.blocks.count)].loop
                if b.count < 3 { continue }
                let i = r.i(b.count), e = b[(i + 1) % b.count], m = mix2(b[i], e, r.r(0.2, 0.8))
                var d = perp(norm(e - b[i]))
                if !c.insideBuilding(m + d * 6) { d = -d }
                var p = m
                for _ in 0..<200 {
                    if c.resolve(p + d * 0.05, 0.34) != nil { break }
                    p += d * 0.05
                }
                if dist(p, m) > 9 || !c.insideBuilding(p + d * 1.5) { continue }
                let q = p - d * 5
                var z = Chassis(Chassis.Frame.all[.hatch]!)
                z.pos = q
                z.heading = headingOf(d)
                if !c.hits(z).isEmpty || c.solids.depth(p).0 < 0.2 { continue }
                fresh(p)
                g.player.pos = p
                let v = car(.hatch, q, headingOf(d))
                v.manned = true
                n += 1
                var worst: Float = 0, was = p, far: Float = 0
                sim(
                    4,
                    each: {
                        calm()
                        g.player.downT = 0
                        v.vel = v.fwd * min(1.2, max(0.3, dist(v.pos, p) - 1))
                        worst = max(worst, within(g.player.pos, v), -c.solids.depth(g.player.pos).0)
                        let step = dist(g.player.pos, was)
                        far = max(far, step)
                        was = g.player.pos
                    })
                if worst > 0.04 || far > 0.25 {
                    log(
                        String(
                            format: "   at %.1f, %.1f: %.2f m in the car, %.2f m in the wall, greatest step %.2f m", p.x, p.y,
                            within(g.player.pos, v), -c.solids.depth(g.player.pos).0, far))
                }
                if worst > 0.04 { bad += 1 }
                deep = max(deep, worst)
                leap = max(leap, far)
            }
            check(
                n > 40 && bad * 50 <= n,
                String(
                    format:
                        "a slow car that presses the player against a house: in it or in the wall %d of %d times, %.2f m at worst, greatest step in a picture %.2f m",
                    bad, n, deep, leap))
        }
        // on the ground
        do {
            var falls = 0, bad = 0, deep: Float = 0, tail = ""
            func lies(_ p: V2, _ h: Float, _ v: Vehicle) -> Float { Game.lying(h).map { within(p + $0, v) }.max()! }
            for n in 0..<40 {
                let s = c.slots[r.i(c.slots.count)]
                fresh(s.p)
                for o in g.props.values { o.node.removeFromParentNode() }
                g.props = [:]
                let o = car([Kind.hatch, .sedan, .van, .taxi][n % 4], s.p, s.h), h = r.chance(0.5) ? s.h + .pi / 2 : s.h,
                    from = s.p - headingVec(h) * 16
                var z = Chassis(Chassis.Frame.all[.scooter]!)
                z.pos = from
                z.heading = h
                if !c.hits(z).isEmpty || c.insideBuilding(from) || c.raycast(from, s.p) < 0.98 { continue }
                let v = car(.scooter, from, h)
                g.player.pos = from - perp(v.fwd) * 0.70
                g.placePlayer()
                g.board(v)
                sim(1.2, until: { g.player.mount == nil })
                guard g.player.vehicle === v else { continue }
                v.heading = h
                v.pos = from
                v.vel = v.fwd * 22
                var worst: Float = 0, time: Float = 0, seen = false
                g.input.key(13, true)
                sim(
                    3.7,
                    each: {
                        calm()
                        for q in g.peds { g.removePed(q) }
                        g.peds = []
                        if g.player.vehicle == nil {
                            g.input.clear()
                            if g.player.downT > 0 {
                                seen = true
                                let w = lies(g.player.pos, g.player.heading, o)
                                if w > 0.05 { time += dt }
                                worst = max(worst, w)
                            }
                        }
                    })
                g.input.clear()
                if !seen || g.player.vehicle != nil { continue }
                falls += 1
                if time > 0.2 {
                    bad += 1
                    tail = "rider at \(s.p)"
                }
                deep = max(deep, worst)
            }
            for n in 0..<24 {
                let s = c.slots[r.i(c.slots.count)]
                fresh(s.p)
                let o = car([Kind.hatch, .sedan, .van, .bus][n % 4], s.p, s.h), a = Float(n) * 0.9, p = s.p + headingVec(a) * (o.hl + 1.5)
                if c.insideBuilding(p) { continue }
                let q = g.spawnPed(.civ, p, a)
                q.mission = true
                q.knock(-headingVec(a) * r.r(3, 12), r.r(2, 5), 20)
                var worst: Float = 0, time: Float = 0, seen = false
                sim(
                    3.5,
                    each: {
                        calm()
                        if q.state == .down {
                            seen = true
                            let w = lies(q.pos, q.heading, o)
                            if w > 0.05 { time += dt }
                            worst = max(worst, w)
                        }
                    })
                if !seen { continue }
                falls += 1
                if time > 0.2 {
                    bad += 1
                    tail = "somebody at \(s.p)"
                }
                deep = max(deep, worst)
            }
            check(
                falls > 30 && bad == 0,
                String(format: "who falls beside a parked car does not lie in it: %d of %d, %.2f m at worst \(tail)", bad, falls, deep))
        }
        fresh(V2(-700, -455))
    }
}

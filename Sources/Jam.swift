import Foundation
import simd

/// When the way is shut: a car left across the lanes, a knock that put the nose to a wall. An ordinary driver then does what people do: passes on the
/// side that has room, goes back a little to get the nose round, takes another street, or turns about.
extension Traffic {
    // Follow only fresh stops back to ourselves. A bumper (nil) can close the circle but cannot give way.
    struct Waits {
        private var held: [Int: (to: Int, inside: Bool?, at: Float)] = [:], sweep: Float = 0
        mutating func add(_ i: Int, _ j: Int, _ inside: Bool?, _ now: Float) {
            if now > sweep {
                held = held.filter { now - $0.value.at < 0.3 }
                sweep = now + 3
            }
            held[i] = (j, inside, now)
        }
        func first(_ i: Int, _ j: Int, _ inside: Bool, _ now: Float) -> Bool {
            var k = j
            for _ in 0..<held.count {
                guard let w = held[k], now - w.at < 0.3 else { return false }
                if let b = w.inside, b != inside ? b : k < i { return false }
                k = w.to
                if k == i { return true }
            }
            return false
        }
    }

    /// a few metres forwards or backwards with a heading in mind
    struct Shunt {
        var way: Float, left: Float, aim: Float, t: Float, free: Float = 9, held: Float = 0, on = false, about = false, n = 0, push = false
        /// a two-wheeler has no reverse gear: the rider walks it back with the feet, slowly and only this far, in metres
        static let paddle: Float = 1.2
    }

    /// what a vehicle covers, measured along a line from `a` in direction `u` and across it
    func box(_ o: Vehicle, _ a: V2, _ u: V2) -> (Float, Float, Float, Float) {
        let r = perp(u), q = o.pos - a, y = simd_dot(q, u), z = simd_dot(q, r), c = abs(simd_dot(o.fwd, u)), s = abs(simd_dot(o.fwd, r)),
            ey = c * o.hl + s * o.hw, ez = s * o.hl + c * o.hw
        return (y - ey, y + ey, z - ez, z + ez)
    }
    /// how many metres are free in front (1) or behind (-1), as wide as the car is
    func room(_ v: Vehicle, _ way: Float, _ most: Float, push: Bool = false) -> Float {
        let f = v.fwd * way, r = perp(f), w = v.hw + 0.06
        var best = most
        for o in g.vehicles
        where o !== v && (City.town == nil || abs(o.y - v.y) < 2) && !(push && o.slot != nil && o.driver == nil)
            && simd_distance_squared(o.pos, v.pos) < (most + 14) * (most + 14)
        {
            let q = o.corners().map { V2(simd_dot($0 - v.pos, f), simd_dot($0 - v.pos, r)) }
            for i in 0..<4 {
                var a = q[i], b = q[(i + 1) % 4]
                if a.y > b.y { swap(&a, &b) }
                if b.y < -w || a.y > w { continue }
                let e = max(b.y - a.y, 1e-4), x0 = a.x + (b.x - a.x) * clampf((-w - a.y) / e, 0, 1),
                    x1 = a.x + (b.x - a.x) * clampf((w - a.y) / e, 0, 1), x = min(x0, x1)
                if x > v.hl * 0.55 { best = min(best, max(0, x - v.hl)) }
            }
        }
        func body(_ p: V2) {
            let q = p - v.pos, x = simd_dot(q, f)
            if x > v.hl * 0.7 && abs(simd_dot(q, r)) < v.hw + 0.4 { best = min(best, max(0, x - v.hl - 0.45)) }
        }
        for p in g.peds where !p.removed && p.state != .air && (City.town == nil || abs(p.y - v.y) < 2) { body(p.pos) }
        if g.player.vehicle == nil && (City.town == nil || abs(g.player.y - v.y) < 2) { body(g.player.pos) }
        let rad = v.hw * 0.92, on = c.roads.onRoad(v.pos + f * v.hl)
        var d: Float = 0
        while d < best {
            let p = v.pos + f * (v.hl - rad + d + 0.25)
            if c.resolve(p, rad, y: v.y) != nil || on && City.town == nil && !c.roads.onRoad(p + f * rad) {
                best = d
                break
            }
            d += 0.25
        }
        return best
    }
    /// is the strip from x0 to x1 at w metres to the right of the middle free, and will it stay so for as long as it takes to drive along it?
    private func strip(_ k: Cruise, _ v: Vehicle, _ a: V2, _ u: V2, _ x: Float, _ x0: Float, _ x1: Float, _ w: Float, _ sp: Float) -> Bool {
        let lo = w - v.hw - 0.26, hi = w + v.hw + 0.26, need = (x1 - x) / 3.6 + 1.6
        for o in g.vehicles where o !== v && simd_distance_squared(o.pos, v.pos) < 8100 {
            let b = box(o, a, u)
            if b.3 < lo || b.2 > hi { continue }
            let al = simd_dot(o.vel, u)
            if o.speed < 0.6 {
                if b.1 > x0 - v.hl && b.0 < x1 + v.hl { return false }
            } else if al < -0.5 {
                if b.1 > x - v.hl && b.0 + al * need < x1 + v.hl {  // after a while somebody lets the other side through
                    if k.still < 3.5 && k.jam < 3.5 { return false }
                    guard let c = o.driver?.cruise, o.driver!.mode == .cruise, !o.mission else { return false }
                    let q = b.0 - x1 - v.hl - 1.5
                    if c.give?.who === v && c.give!.t > 3 && (al > -5 || q > al * al / 3) { continue }
                    if c.give == nil && q > al * al / 3.6 + 2 {
                        c.give = Cruise.Give(at: a + u * (x1 + v.hl + 1.2), who: v, t: 14)
                        note("asked to let by")
                    }
                    return false
                }
            } else if al > 0.5 {
                if b.1 < x - v.hl {
                    if x - v.hl - b.1 < 2 + al + 1.6 * max(0, al - sp) { return false }
                } else if b.0 < x + v.hl {
                    return false
                }
            }
        }
        var y = x0
        while y <= x1 {
            if c.resolve(a + u * y + perp(u) * w, v.hw * 0.95) != nil { return false }
            y += 1
        }
        return true
    }

    enum Round { case going, tight(Float, Float), shut }
    /// a way round whatever stands in front, on the nearer side first, over the oncoming lanes if nobody comes. `tight`: how many metres are missing to swing out, and to which side
    func round(_ k: Cruise, _ v: Vehicle, _ b: (Float, Float, Float, Float), _ sp: Float, _ who: Vehicle?) -> Round {
        let e = c.roads.edges[k.leg.edge], (a, u) = unit(k.leg), r = perp(u), x = simd_dot(v.pos - a, u), now = simd_dot(v.pos - a, r),
            half = e.w * 0.5 - v.hw - 0.12
        if b.1 < x - v.hl { return .shut }
        let still = g.vehicles.filter {
            $0 !== v && $0 !== who && $0.speed < 0.4 && ($0.awake || $0.driver != nil)
                && ($0.driver == nil || $0.dead || $0.driver!.cruise?.stop != nil || simd_dot($0.fwd, u) < -0.5)
                && simd_distance_squared($0.pos, v.pos) < 1600
        }.map { box($0, a, u) }
        var sides: [(Float, Float, Float)] = []
        for s in [Float(-1), 1] {
            var w = s < 0 ? b.2 - v.hw - 0.36 : b.3 + v.hw + 0.36, y0 = b.0, y1 = b.1
            if s < 0 && w > now || s > 0 && w < now { w = now }
            var more = true, n = 0
            while more && n < 5 {
                more = false
                n += 1
                for q in still where q.0 < y1 + v.hl * 2 + 3 && q.1 > y0 - 1 && q.3 > w - v.hw - 0.3 && q.2 < w + v.hw + 0.3 {
                    w = s < 0 ? q.2 - v.hw - 0.36 : q.3 + v.hw + 0.36
                    y0 = min(y0, max(q.0, x + v.hl))
                    y1 = max(y1, q.1)
                    more = true
                }
            }
            if abs(w) <= half && y1 - y0 < 45 { sides.append((w, y0, y1)) }
        }
        if sides.isEmpty { return .shut }
        sides.sort { abs($0.0 - now) + ($0.0 < 0 ? 0.8 : 0) < abs($1.0 - now) + ($1.0 < 0 ? 0.8 : 0) }
        var miss: (Float, Float)? = nil
        let turn = v.spec.base / tan(v.spec.steer) * 1.3
        for (w, y0, y1) in sides {
            let dw = abs(w - now), have = y0 - v.hl - x - 0.2, need = (6 * dw * turn).squareRoot() * 0.82
            if have < need - 0.6 {
                k.swing = max(k.swing, need)
                if miss == nil { miss = (need - have, w < now ? -1 : 1) }
                continue
            }
            let out = y1 + v.hl + 0.9, len = min(max(need, sp * 1.8), max(have, need)),
                from = max(x + 0.2, y0 - v.hl - 0.2 - max(len, min(have, len + 3)))
            if !strip(k, v, a, u, x, from, out, w, sp) { continue }
            let home = line(k.leg.edge, k.leg.lane, v), back = max(9, (6 * abs(home - w) * turn).squareRoot() * 1.15)
            k.shape = [(from, now), (from + len, w), (out, w), (out + back, home)]
            if out + back > k.leg.x1 { k.shape = [(from, now), (from + len, w), (max(out, k.leg.x1), w)] }
            if from + len > k.leg.x1 { k.shape = [(from, now), (max(from + 1, k.leg.x1), w)] }
            k.passing = who?.id
            k.passed = y1
            k.v0 = min(k.v0, 4.4, (turn * min(8.8, v.spec.grip) * 0.92 * (1 - (1 - City.wetGrip) * g.wet)).squareRoot())
            k.cue = w < now ? 1 : 2
            k.cueT = 1.6
            k.jam = 0
            k.beg = 0
            k.s = x - k.x
            lay(k, v)
            note("round it")
            return .going
        }
        if let m = miss { return .tight(m.0, m.1) }
        return .shut
    }

    static func jamGap(_ s: Spec, _ swing: Float) -> Float { max(14, swing + 6, parkedGap(s) + 1) }
    /// ten times a second: does this car get on? If not for a while, something has to be done about it
    func unjam(_ d: Driver, _ k: Cruise, _ v: Vehicle, _ sp: Float) {
        guard let t = k.tangent else { return }  // lanes may have laid a shorter route
        if k.stop != nil && k.stopped > 0 {
            k.jam = 0
            return
        }
        let (a, u) = unit(k.leg), x = simd_dot(v.pos - a, u), off = wrapPi(headingOf(t) - v.heading), still = abs(sp) < 0.25
        if k.jam > 0 { _ = linger(v) } else { spot[v.id] = nil }
        if !still {
            k.jam = max(0, k.jam - (sp > 1 ? 1 : 0.1))
            k.press = 0
            if sp > 2.5 { k.tries = 0 }
            return
        }
        // whoever is in front needs room to go back
        if let l = k.lead, let b = l.driver?.cruise, b.beg > 0, k.gap < 5, l.speed < 0.2, k.shunt == nil {
            let re = room(v, -1, b.beg + 1)
            if re > 1.2 {
                k.beg = 0
                shunt(k, Shunt(way: -1, left: min(re - 0.5, b.beg + 0.4), aim: headingOf(t), t: 9))
                return
            }
            k.beg = b.beg
        } else if !(dead0(k) && k.jam > 0) {
            k.beg = 0
        }
        // the nose against something: gas, and nothing happens
        k.press = k.a > 0.25 && abs(sp) < 0.12 && k.react <= 0 ? k.press + 0.1 : 0
        let l = k.lead, dead = l.map { ($0.driver == nil || $0.dead) && $0.speed < 0.4 && k.gap < Traffic.jamGap(v.spec, k.swing) } ?? false
        let head = l.map { $0.driver != nil && simd_dot($0.fwd, v.fwd) < -0.2 && $0.speed < 0.3 && k.gap < 7 } ?? false,
            askew = abs(off) > 0.5, person = d.why == "person" && k.body < 3.5
        if dead || head || person || askew && k.gap < 4 || k.press > 1.4 {
            k.jam += 0.1
        } else if d.why == "junction full" && k.still > 16 && g.time >= k.detoured && k.jam < 100 {
            k.jam += 0.1
            if k.jam > 1 {
                k.jam = 0
                k.detoured = g.time + 16
                detour(d, k, v)
            }
            return
        } else {
            if k.jam > 0 { k.jam = max(0, k.jam - 0.05) }
            hidden(k, v)
            return
        }
        if Int(k.jam * 10) % 5 != 0 { return }
        let along = headingOf(u)
        if k.press > 1.4 || askew && k.jam > 1.2 {
            let boxed = k.jam > 9 || linger(v) > 20, fr = room(v, 1, 5, push: boxed), re = room(v, -1, 6, push: boxed),
                w: Float = re >= fr ? -1 : 1, m = max(re, fr)
            if m > 0.6 { shunt(k, Shunt(way: w, left: min(m - 0.3, 5), aim: along, t: 9, push: boxed)) } else { hidden(k, v) }
            k.press = 0
            return
        }
        if x < k.leg.x1 - 3, x > k.leg.x0 - 6, !askew {
            var b: (Float, Float, Float, Float)? = nil
            if dead || head, let l {
                b = box(l, a, u)
            } else if person && k.jam > 7 {
                let y = x + v.hl + k.body + 0.3, z = simd_dot(v.pos - a, perp(u))
                b = (y - 0.4, y + 0.4, z - 0.5, z + 0.5)
            }
            if let b, !(head && k.jam < Float(2 + v.id % 5)) {
                switch round(k, v, b, sp, l) {
                case .going: return
                case .tight(let m, let s):
                    if k.jam > 1, k.tries < 9 {
                        let re = room(v, -1, m + 1.5)
                        k.beg = re < m + 0.5 ? m + 1 - re : 0
                        if re > 1 && (re > m * 0.7 || k.jam > 5) {
                            k.tries += 1
                            shunt(k, Shunt(way: -1, left: min(re - 0.4, m + 0.8), aim: along - s * (v.kind == .bus ? 0.16 : 0.34), t: 9))
                            return
                        }
                    }
                case .shut: break
                }
            }
        }
        // at the end of the street there is no lane left to pass in: back a little with the nose away from it, and past
        if dead, x >= k.leg.x1 - 3, k.jam > 2.5, k.tries < 6, let l {
            let re = room(v, -1, 5)
            if re > 1 {
                k.tries += 1
                let side: Float = simd_dot(l.pos - v.pos, perp(v.fwd)) > 0 ? 1 : -1
                shunt(k, Shunt(way: -1, left: min(re - 0.4, 4), aim: v.heading + side * 0.55, t: 9, on: true))
                return
            }
        }
        if (dead || head) && k.jam > (head ? 9 : 15) + Float(v.id % 6) {
            if x > k.enter + k.x - 2 || dist(v.pos, c.roads.nodes[k.leg.to].p) < 9 || !turnable(k, v) {
                let re = room(v, -1, 5)
                if head && re > 1.5 && k.tries < 7 {
                    k.tries += 1
                    k.jam = 3
                    shunt(k, Shunt(way: -1, left: re - 0.4, aim: along, t: 9))
                } else {
                    hidden(k, v)
                }
            } else {
                note("turns about")
                shunt(k, Shunt(way: 1, left: 30, aim: headingOf(-u), t: 12, about: true))
            }
            return
        }
        hidden(k, v)
    }
    /// for the tests: what a driver who stands there has tried
    func tell(_ v: Vehicle) -> String {
        guard let k = v.driver?.cruise else { return "no plan" }
        let (a, u) = unit(k.leg)
        return String(
            format:
                "%@ s %.0f n %.1f heading off by %.2f '%@' %.0f s, jam %.1f tries %d press %.1f, lead %@ at %.1f, room %.1f ahead %.1f behind, wait %.1f, x %.0f of %.0f..%.0f off %.1f lane %.1f%@%@",
            v.spec.name, Street.s(v.pos), Street.n(v.pos), wrapPi(v.heading - headingOf(u)), v.driver!.why, k.still, k.jam, k.tries,
            k.press, k.lead.map { "\($0.spec.name)\($0.driver == nil ? ($0.slot == nil ? " left there" : " parked") : "")" } ?? "none",
            min(k.gap, 99), room(v, 1, 9), room(v, -1, 9), min(k.wait, 99), simd_dot(v.pos - a, u), k.leg.x0, k.leg.x1,
            simd_dot(v.pos - a, perp(u)), line(k.leg.edge, k.leg.lane, v), k.passing != nil ? " passing" : "",
            k.shunt != nil ? " shunting" : "")
            + (["giving way", "junction full"].contains(v.driver!.why)
                ? String(format: " to %d %@ at %.1f m/s", k.blame.0, k.blame.1 ? "inside" : "coming", k.blame.2) : "")
    }
    private func dead0(_ k: Cruise) -> Bool { k.lead.map { $0.driver == nil || $0.dead } ?? false }
    /// after a long wait, when nobody looks, whoever stands there is gone: the last way out
    private func hidden(_ k: Cruise, _ v: Vehicle) {
        if k.jam < 32 && linger(v) < 40 || dist(v.pos, g.player.pos) < 22 || g.seen(v.pos, 1.2) || v === g.player.vehicle || v.mission {
            return
        }
        note("gone unseen")
        v.node.removeFromParentNode()
        v.gone = true
    }
    /// the street behind the junction stays full: another one will do
    private func detour(_ d: Driver, _ k: Cruise, _ v: Vehicle) {
        let was = k.next.edge
        k.shun = was
        for _ in 0..<4 {
            replan(k, &d.rng)
            if k.next.edge != was { break }
        }
        k.shun = -1
        lay(k, v)
        note(k.next.edge == was ? "no other way" : "another way")
    }
    /// how long it has been in the same place, a car's length more or less
    func linger(_ v: Vehicle) -> Float {
        if let q = spot[v.id], dist(q.0, v.pos) < 4 { return g.time - q.1 }
        spot[v.id] = (v.pos, g.time)
        return 0
    }
    /// may one turn round here: both directions open to traffic, and nobody coming
    private func turnable(_ k: Cruise, _ v: Vehicle) -> Bool {
        let e = c.roads.edges[k.leg.edge]
        if e.oneway || v.kind == .bus || e.cls == 4 { return false }
        let (a, u) = unit(k.leg), x = simd_dot(v.pos - a, u)
        for o in g.vehicles where o !== v && simd_distance_squared(o.pos, v.pos) < 3600 {
            let al = simd_dot(o.vel, u), y = simd_dot(o.pos - a, u) - x, z = simd_dot(o.pos - a, perp(u))
            if abs(z) < e.w * 0.5 && al < -1 && y > -8 && y < -al * 6 + 8 { return false }
        }
        return true
    }
    private func shunt(_ k: Cruise, _ m: Shunt) {
        k.shunt = m
        k.think = 0
        note(m.way < 0 ? "goes back" : "goes on")
    }

    /// drives such a manoeuvre, at walking pace, and never into anything. False once there is none
    func manoeuvre(_ d: Driver, _ k: Cruise, _ v: Vehicle, _ dt: Float) -> Bool {
        guard var m = k.shunt else { return false }
        let paddles = v.kind == .scooter && m.way < 0
        if paddles { m.left = min(m.left, Shunt.paddle) }
        let sp = v.speed, go = sp * m.way, e = wrapPi(m.aim - v.heading)
        m.t -= dt
        m.left -= max(0, go) * dt
        k.think -= dt
        if k.think <= 0 {
            k.think = 0.1
            m.free = room(v, m.way, 7, push: m.push)
        } else {
            m.free -= max(0, go) * dt
        }
        let left = min(m.left, m.free - 0.35),
            end = m.t <= 0 || left < 0.05 || abs(e) < (m.about ? 0.12 : 0.04) && m.n > 0 || m.about && abs(e) < 0.12
        d.why = m.about ? "turning about" : "manoeuvring"
        v.hand = false
        k.still = 0
        v.cue = m.about ? 1 : (m.way < 0 ? 3 : k.cue)
        if end {
            v.throttle = 0
            v.vel *= exp(-7 * dt)
            v.stopLamp = true
            v.turn = 0
            if abs(sp) > 0.12 {
                k.shunt = m
                return true
            }
            k.shunt = nil
            if linger(v) > 40 { hidden(k, v) }
            if m.on, m.way < 0 {
                let fr = room(v, 1, 7)
                if fr > 2.5 {
                    k.shunt = Shunt(way: 1, left: min(fr - 0.4, 6), aim: v.heading, t: 8)
                    return true
                }
            }
            if m.about {
                if abs(e) > 0.7 && m.n < 8 {
                    m.n += 1
                    m.way = -m.way
                    m.left = 30
                    m.t = 9
                    k.think = 0
                    m.free = room(v, m.way, 7, push: m.push)
                    if m.free < 0.6 { m.n += 1 }
                    k.shunt = m
                    return true
                }
                d.edge = -1
                d.cruise = nil
                return true
            }
            let kept = (k.tries, k.jam)
            d.cruise = begin(d, v)
            if let n = d.cruise {
                n.tries = kept.0
                n.swing = k.swing
                n.still = 4
                n.jam = max(0, kept.1 - 0.6)
            }
            return true
        }
        let want = min(paddles ? 0.7 : m.about ? 2.3 : 1.7, (2 * 1.1 * max(left, 0)).squareRoot() + 0.12)
        if go > want {
            v.throttle = 0.001 * m.way
            v.vel -= v.fwd * (m.way * min(go - want, 2.4 * dt))
        } else {
            m.held = abs(sp) < 0.12 && left > 0.3 ? m.held + dt : 0
            let q = clampf((want - go) * 1.3, 0, 1.3) + 0.45 + clampf((m.held - 0.7) * 2.5, 0, 4)
            v.throttle = m.way > 0 ? min(1, q / v.spec.acc) : -min(1, q / 6)
        }
        v.stopLamp = go > want + 0.1
        v.turn = clampf(-m.way * e * 2.6, -1, 1)
        k.shunt = m
        return true
    }
}

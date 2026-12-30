import Foundation
import simd

/// An ordinary driver: follows a lane metre by metre, keeps a distance measured in seconds, stops for lights, people and full junctions,
/// changes lanes with the indicator on, and lets others go first where they should.
final class Cruise {
    /// a stretch of street between two junctions, as this car drives it
    struct Leg {
        var edge: Int, from: Int, to: Int, lane: Int
        // x: metres from `from`; the straight part runs from x0 to x1
        var x0: Float, x1: Float
    }
    /// junctions so close together that no car fits between them count as one: one line to wait at, one light
    struct Cross {
        var nodes: [Int], line: Float, end: Float, edge: Int, lane: Int, out: Int, bend: Float, light: (Int, Int)?
        var merge: (at: Float, along: Float, lane: Int)? = nil
    }
    var leg: Leg, legs: [Leg], bends: [Float] = []  // the legs after this one, and how sharp the turn into each is, right positive
    var pts: [V2] = [], tan: [V2] = [], x: Float, curves: [Range<Int>] = [], crosses: [Cross] = [], zebras: [(Float, Link)] = [],
        inside: [Int] = []  // pts: a point a metre, x: the leg's x of the first point
    var tangent: V2? { tan.isEmpty ? nil : tan[min(max(Int(s), 0), tan.count - 1)] }
    var bend: Float { bends[0] }
    var ang: Float { abs(bends[0]) }
    var curve: Range<Int> { curves[0] }
    var enter: Float { crosses[0].line }
    var next: Leg {
        get { legs[0] }
        set { legs[0] = newValue }
    }
    var s: Float = 0, shape: [(Float, Float)] = [], v0: Float, a: Float = 0, react: Float = 0, quick: Float, think: Float, plan = -1,
        planT: Float = 0, cueT: Float = 0, cue = 0, slow: Float = 0
    // Take back only the part of the uphill allowance the engine already supplies.
    var expected: Float?, extra: Float = 0
    func climb(_ slope: Float, _ sp: Float, _ dt: Float) {
        if slope > 0, let u = expected { extra = clampf(extra + (sp - u) * 12, 0, min(slope, 0.4) * Chassis.g * 0.5) } else { extra = 0 }
        expected = slope > 0 && (sp >= 0.2 || a > 0) ? sp + a * dt : nil
    }
    // At a tight entry the start of the ring lane can be behind the turn. Once alongside it, follow that lane.
    func joined(_ i: Int, _ p: V2, _ f: V2) -> Bool {
        guard let m = crosses.first?.merge, m.along > 0, curve.contains(i), curve.upperBound < pts.count else { return false }
        let j = curve.upperBound, u = tan[j]
        return simd_dot(f, u) > 0.7 && simd_dot(p - pts[j], u) > 0
    }
    weak var lead: Vehicle?
    var gap: Float = 1e9, leadV: Float = 0, body: Float = 1e9, bodyV: Float = 0, wait: Float = 1e9, waitWhy = "", ease = false,
        still: Float = 0, held: Float = 0, passing: Int? = nil
    /// a place to stop at on purpose: where, how far to the right, and which lamps blink meanwhile
    var stop: (x: Float, off: Float, cue: Int)? = nil, stopped: Float = 0, between = false, big = false
    /// no way on: for how long, how long the nose has pressed against something, how often it was tried, a street to avoid, and the manoeuvre going on
    var jam: Float = 0, beg: Float = 0, press: Float = 0, tries = 0, shun = -1, passed: Float = 0, shunt: Traffic.Shunt? = nil
    var detoured: Float = 0, clearing: Float = 0
    /// somebody who has to come over to this side is let through: where to wait, for whom, how much longer; and how much room this one needs to swing out itself
    struct Give {
        var at: V2
        weak var who: Vehicle?
        var t: Float
    }
    var yieldUntil: Float = 0, pull: Float = 0, pullLeft: Float = 0, pullSpan: Float = 0, give: Give? = nil, swing: Float = 0,
        blame: (Int, Bool, Float) = (-1, false, 0)
    init(leg: Leg, next: Leg, x: Float, v0: Float, seed: Int) {
        self.leg = leg
        legs = [next]
        self.x = x
        self.v0 = v0
        var r = RNG(UInt64(seed) &* 31 &+ 7)
        quick = r.r(0.45, 0.95)
        think = r.r(0, 0.1)
    }
    /// how far to the right of the street's middle, at x metres along the leg
    func off(_ x: Float) -> Float {
        if shape.isEmpty { return 0 }
        if x <= shape[0].0 { return shape[0].1 }
        for i in 1..<max(shape.count, 1) where x < shape[i].0 {
            return mix(shape[i - 1].1, shape[i].1, smooth(shape[i - 1].0, shape[i].0, x))
        }
        return shape[shape.count - 1].1
    }
}

final class Traffic {
    var waits = Waits()
    unowned let g: Game
    var c: City { g.city }
    private var byEdge: [Int: [Link]] = [:], byNode: [Int: [Link]] = [:]
    var spot: [Int: (V2, Float)] = [:], eager = false
    private var hornT: Float = 0, lineT: Float = 20
    static let speeds: [Float] = [6.8, 8.6, 10.6, 13, 8]
    init(_ g: Game) {
        self.g = g
        for l in g.life.links {
            byEdge[l.edge, default: []].append(l)
            if l.painted { byNode[l.node, default: []].append(l) }
        }
    }

    // MARK: route
    /// the line a vehicle keeps to: wide ones leave more room to the parked cars
    func line(_ e: Int, _ lane: Int, _ v: Vehicle) -> Float {
        let ed = c.roads.edges[e], o = Driver.offs(ed), x = o[min(max(lane, 0), o.count - 1)]
        if v.bike >= 0 { return x + 0.42 }
        return ed.cls == 2 && !ed.oneway && lane > 0 ? min(x, 6.02 - v.hw) : x
    }
    /// how fast this one likes to go on such a street
    func top(_ cls: Int, _ v: Vehicle) -> Float {
        let k = 0.88 + 0.24 * Float(v.id % 7) / 7
        return v.bike >= 0 ? min(Traffic.speeds[cls], 4.9) * k : Traffic.speeds[cls] * k
    }
    func unit(_ l: Cruise.Leg) -> (V2, V2) {
        let a = c.roads.nodes[l.from].p
        return (a, norm(c.roads.nodes[l.to].p - a))
    }
    /// where to turn next: mostly straight on, and only what this lane allows once it is too late to change
    private func choose(_ e: Int, _ n: Int, _ lane: Int, strict: Bool, main: Bool = false, shun: Int = -1, _ r: inout RNG) -> (Int, Float) {
        let R = c.roads, dIn = norm(R.nodes[n].p - R.nodes[R.other(e, n)].p), many = Driver.offs(R.edges[e]).count
        var best = -1, bw: Float = -1, bt: Float = 0
        for k in R.nodes[n].edges where k != e {
            let ed = R.edges[k]
            if ed.dead || (ed.oneway && ed.a != n) { continue }
            let d = norm(R.nodes[R.other(k, n)].p - R.nodes[n].p), al = simd_dot(d, dIn), cr = cross2(dIn, d)
            let roll = r.r(0.15, 1)
            // A radial exit must compete with a nearly straight class 4 road.
            var w = roll * (1 + Float(ed.cls) * 1.1) * (al > 0.7 ? 2.2 : (al < -0.55 ? 0.08 : 0.8))
            if R.edges[e].cls == 4 && ed.cls != 4 {
                w = roll * (7.2 + 1.4 * Float(ed.cls)) * (main && ed.cls < 2 ? 0.02 : 1)
            } else if main && R.edges[e].cls != 4 {
                w *= ed.cls >= 2 ? (al > 0.8 ? 40 : 1) : 0.02
            }
            if R.nodes[R.other(k, n)].edges.count < 2 { w *= 0.03 }
            if k == shun { w *= 1e-4 }
            if R.edges[e].cls != 4, let q = views[k], q > 0.4 { w *= 1.5 }
            if strict && many > 1 && al < 0.7 && (cr > 0 ? lane != many - 1 : lane != 0) { w *= 0.01 }
            if w > bw {
                bw = w
                best = k
                bt = acos(clampf(al, -1, 1)) * (cr >= 0 ? 1 : -1)
            }
        }
        return best < 0 ? (e, .pi) : (best, bt)
    }
    private func makeLeg(_ e: Int, _ from: Int, _ lane: Int) -> Cruise.Leg {
        let R = c.roads, n = R.other(e, from), L = R.edgeLen(e), a = Driver.sb(c, e, from), b = Driver.sb(c, e, n)
        return Cruise.Leg(edge: e, from: from, to: n, lane: lane, x0: min(a + 0.5, L * 0.5), x1: max(L - b - 0.5, L * 0.5))
    }
    /// chooses the streets ahead, as many as it takes to reach one with room to stand in
    private func pick(_ k: Cruise, strict: Bool, keep: Bool = false, _ r: inout RNG) {
        var from = k.leg
        if !keep {
            k.legs = []
            k.bends = []
        }
        for l in k.legs { from = l }
        while k.legs.isEmpty || k.legs.count < (c.roads.edges[from.edge].cls == 4 ? 6 : 4) && from.x1 - from.x0 < 26 {
            let (e, t) = choose(from.edge, from.to, from.lane, strict: strict || !k.legs.isEmpty, main: k.big, shun: k.shun, &r),
                many = Driver.offs(c.roads.edges[e]).count, was = Driver.offs(c.roads.edges[from.edge]).count
            from = makeLeg(e, from.to, abs(t) < 0.45 ? min(was == 1 ? many - 1 : from.lane, many - 1) : (t > 0 ? many - 1 : 0))
            k.legs.append(from)
            k.bends.append(t)
        }
    }
    func replan(_ k: Cruise, _ r: inout RNG) { pick(k, strict: false, &r) }
    func begin(_ d: Driver, _ v: Vehicle) -> Cruise? {
        if d.edge < 0 {
            guard let n = c.roads.nearestEdge(v.pos) else { return nil }
            let e = c.roads.edges[n.0], f = c.roads.nodes[e.b].p - c.roads.nodes[e.a].p
            d.edge = n.0
            d.to = e.oneway || simd_dot(f, v.fwd) > 0 ? e.b : e.a
            d.lane = 0
            let o = simd_dot(v.pos - c.roads.nodes[c.roads.other(n.0, d.to)].p, perp(norm(f) * (d.to == e.b ? 1 : -1))), q = Driver.offs(e)
            d.lane = q.indices.min { abs(q[$0] - o) < abs(q[$1] - o) } ?? 0
        }
        let R = c.roads
        var e = d.edge, to = d.to
        if let n = R.nearestEdge(v.pos), n.0 != e,
            n.2 + 3 < dist(closestOnSeg(R.nodes[R.edges[e].a].p, R.nodes[R.edges[e].b].p, v.pos).0, v.pos)
        {
            e = n.0
            let f = R.nodes[R.edges[e].b].p - R.nodes[R.edges[e].a].p
            to = R.edges[e].oneway || simd_dot(f, v.fwd) > 0 ? R.edges[e].b : R.edges[e].a
            d.lane = 0
        }
        let l = makeLeg(e, R.other(e, to), d.lane), (a, u) = unit(l), x = simd_dot(v.pos - a, u), cls = R.edges[e].cls,
            k = Cruise(leg: l, next: l, x: x, v0: top(cls, v), seed: v.id)
        k.big = v.kind == .bus
        let o = simd_dot(v.pos - a, perp(u)), w = line(e, l.lane, v)
        k.shape = abs(o - w) < 0.05 ? [(x, w)] : [(x + 1, o), (x + 1 + max(8, abs(o - w) * 6), w)]
        pick(k, strict: l.x1 - x < 30, &d.rng)
        if k.shape.count == 1 { business(k, v, d) }
        lay(k, v)
        if let j = k.crosses.first, k.s > j.line + 1 { k.inside = j.nodes }
        return k
    }
    /// puts the points of the way ahead: the rest of this leg, and every turn and street after it that is known
    /// the bus stop on this stretch, for a bus that is to serve it
    private func bay(_ l: Cruise.Leg, _ v: Vehicle) -> Errands.Halt? {
        v.kind == .bus && !v.mission ? g.life.errands.halts.first { $0.edge == l.edge && $0.from == l.from } : nil
    }
    func lay(_ k: Cruise, _ v: Vehicle) {
        let R = c.roads, x = k.x + k.s, (a, u) = unit(k.leg), r = perp(u)
        k.pts.removeAll(keepingCapacity: true)
        k.curves = []
        k.crosses = []
        k.zebras = []
        k.x = min(x, k.leg.x1 - 0.5) - v.hl - 1
        k.s = x - k.x
        var y = k.x
        while y < k.leg.x1 {
            k.pts.append(a + u * y + r * k.off(y))
            y += 1
        }
        var E = a + u * k.leg.x1 + r * k.off(k.leg.x1), was = u, from = k.leg, start = 0
        /// the crossings on one street that these points go over
        func stripes(_ l: Cruise.Leg, _ i0: Int, _ line: Float?) -> Float? {
            var line = line
            let (o, along) = unit(l)
            for z in (byEdge[l.edge] ?? [])
                + (byNode[l.to] ?? []).filter({
                    $0.edge != l.edge && abs(simd_dot($0.d, along)) > 0.75 && simd_dot($0.p - o, along) < l.x1 + 1
                })
            {
                var bi = -1, bd: Float = 0.8
                for i in i0..<k.pts.count {
                    let q = k.pts[i] - z.p, d = abs(simd_dot(q, z.d))
                    if d < bd && abs(simd_dot(q, perp(z.d))) < z.w * 0.5 + 1 {
                        bd = d
                        bi = i
                    }
                }
                if bi < 0 { continue }
                let s = Float(bi) - z.half - 1.0
                k.zebras.append((s, z))
                if let e = line, z.node == l.to, s < e, s > e - 18 { line = s }
            }
            return line
        }
        for (j, l) in k.legs.enumerated() {
            let (b, w) = unit(l), q = perp(w), o2 = bay(l, v).map { $0.off - 0.4 } ?? line(l.edge, l.lane, v), S = b + w * l.x0 + q * o2,
                n0 = k.pts.count, stop = stripes(from, start, Float(n0)) ?? Float(n0)
            // the turn: two arms and a curve between them
            let den = cross2(was, w)
            var ctl = (E + S) * 0.5
            if abs(den) > 0.2 {
                let t = cross2(S - E, w) / den
                if t > 0 && t < 60 { ctl = E + was * t }
            }
            var prev = k.pts.last ?? E, left: Float = 1
            for i in 1...40 {
                let t = Float(i) / 40, p = mix2(mix2(E, ctl, t), mix2(ctl, S, t), t)
                var d = dist(prev, p)
                while d >= left && d > 1e-4 {
                    prev = mix2(prev, p, left / d)
                    k.pts.append(prev)
                    d -= left
                    left = 1
                }
                left -= d
                prev = p
            }
            if k.pts.count == n0 { k.pts.append(S) }
            k.curves.append(n0..<k.pts.count)
            start = max(0, k.pts.count - 1)
            y = l.x0 + max(0, left - 0.5)
            while y < l.x1 {
                k.pts.append(b + w * y + q * o2)
                y += 1
            }
            // too close to the junction before? then it belongs to it
            let end = Float(k.curves[j].upperBound), light = R.nodes[from.to].lights ? (from.to, from.edge) : nil
            if let p = k.crosses.last, p.merge == nil, !(R.edges[from.edge].cls != 4 && R.edges[l.edge].cls == 4),
                stop - p.end < v.hl * 2 + 1.5
            {
                k.crosses[k.crosses.count - 1].nodes.append(from.to)
                k.crosses[k.crosses.count - 1].end = end
                k.crosses[k.crosses.count - 1].out = l.edge
                if p.light == nil { k.crosses[k.crosses.count - 1].light = light }
                if abs(k.bends[j]) > abs(p.bend) { k.crosses[k.crosses.count - 1].bend = k.bends[j] }
            } else {
                k.crosses.append(
                    Cruise.Cross(
                        nodes: [from.to], line: stop, end: end, edge: from.edge, lane: from.lane, out: l.edge, bend: k.bends[j],
                        light: light))
                // Give way just short of the circulating lane. The zebra has its own stop, often several metres earlier.
                if R.edges[from.edge].cls != 4 && R.edges[l.edge].cls == 4 {
                    var i = Int(end) - 1
                    while i > n0 && abs(cross2(w, k.pts[i - 1] - S)) < v.hw + 1.4 { i -= 1 }
                    let h = k.crosses.count - 1
                    k.crosses[h].line = max(stop, Float(i) - 2)
                    k.crosses[h].merge = (Float(i), simd_dot(k.pts[i] - S, w), l.lane)
                }
            }
            E = b + w * l.x1 + q * o2
            was = w
            from = l
        }
        _ = stripes(from, start, nil)
        k.tan = k.pts.indices.map { i in norm(k.pts[min(i + 1, k.pts.count - 1)] - k.pts[max(i - 1, 0)]) }
    }

    // MARK: stops
    /// for the tests: how often a stop was thought of, and what came of it
    var log: [String: Int] = [:]
    func note(_ s: String) { log[s, default: 0] += 1 }
    /// a passenger to let out, goods to deliver, a bus stop: is there something to do in this street, and room to do it?
    private func business(_ k: Cruise, _ v: Vehicle, _ d: Driver) {
        k.stop = nil
        k.stopped = 0
        if v.kind != .bus && v.kind != .taxi && v.kind != .van || v.mission || g.fresh { return }
        let l = k.leg, e = c.roads.edges[l.edge], (a, u) = unit(l), r = perp(u), x = k.x + k.s
        if v.kind == .bus {
            guard let h = bay(l, v), h.x > x + 2 else { return }
            let w = line(l.edge, Driver.offs(e).count - 1, v)
            k.leg.lane = Driver.offs(e).count - 1
            d.lane = k.leg.lane
            k.stop = (h.x, h.off, 2)
            note("bus stops")
            k.shape = [(max(x, h.x - 13), h.x - x < 9 ? h.off - 0.4 : k.off(x)), (h.x - 1, h.off), (h.x + 2.5, h.off), (h.x + 17, w)]
            return
        }
        let hour = g.sky.hour
        let last = Driver.offs(e).count - 1
        if e.cls < 1 || e.cls > 3 || last < 1 {
            note("street")
            return
        }
        if l.lane != last {
            note("lane")
            return
        }
        if dist(v.pos, g.player.pos) > 130 {
            note("far")
            return
        }
        if !eager && !d.rng.chance(v.kind == .taxi ? 0.30 : (hour > 6.5 && hour < 18 ? 0.45 : 0)) { return }
        if g.vehicles.contains(where: { $0 !== v && $0.driver?.cruise?.stop != nil && dist($0.pos, v.pos) < 150 }) {
            note("another")
            return
        }
        for _ in 0..<7 {
            let lo = max(l.x0 + v.hl + 4, x + 22), hi = l.x1 - v.hl - 5
            if hi <= lo {
                note("short")
                return
            }
            let y = d.rng.r(lo, hi), p = a + u * y + r * line(l.edge, last, v)
            if (byEdge[l.edge] ?? []).contains(where: { abs(simd_dot($0.p - a, u) - y) < 12 }) { continue }
            if v.kind == .van ? g.life.errands.plan(p, u, v) == nil : !g.life.errands.free(p - u * 0.55 + r * (v.hw + 0.5), v) { continue }
            k.stop = (y, line(l.edge, last, v), 3)
            note("stop")
            return
        }
        note("no room")
    }
    /// slows down for it with the indicator on, stands with the hazard lights on until all is done, and pulls out when there is a gap
    private func halt(
        _ d: Driver, _ k: Cruise, _ v: Vehicle, _ st: (x: Float, off: Float, cue: Int), _ sp: Float, _ hold: (Float, String) -> Void
    ) {
        let q = st.x - k.x - k.s, at = k.s + v.hl
        if k.stopped <= 0 {
            if q < -2.5 || k.passing != nil {
                note("missed by \(v.kind) \(Int(q)) \(k.passing != nil)")
                k.stop = nil
                return
            }
            hold(at + max(q, 0), "own stop")
            if q < 30 {
                k.cue = st.cue == 3 && q < 8 ? 3 : 2
                k.cueT = 0.4
            }
            if sp < 0.12 && q < 1.0 {
                k.stopped = 0.1
                g.life.errands.arrive(v, k)
            }
            return
        }
        k.stopped += 0.1
        k.cue = st.cue
        k.cueT = 0.4
        if g.life.errands.finished(v) {
            k.cue = 1
            if clear(k, v, line(k.leg.edge, k.leg.lane, v), 0.5) {
                g.life.errands.leave(v)
                k.stop = nil
                k.stopped = 0
                k.cueT = 2.2
                return
            }
        }
        hold(at, "own stop")
    }
    /// two wheels do not queue: between the lanes and up to the front, slowly
    private func filter(_ k: Cruise, _ v: Vehicle, _ sp: Float, _ e: RoadEdge) -> Bool {
        if v.kind != .scooter || e.cls != 2 || e.oneway { return false }
        let x = k.x + k.s, left = k.enter - k.s - v.hl
        if k.between {
            if k.lead == nil || k.leadV > 3.5 || left < 2 {
                let w = line(k.leg.edge, k.leg.lane, v)
                if clear(k, v, w, sp, pad: 0.3) && left > 6 {
                    k.shape = [(x + 1, k.off(x)), (x + 9, w)]
                    k.between = false
                    k.v0 = top(e.cls, v)
                    lay(k, v)
                }
            }
            return true
        }
        guard let b = k.lead, b.driver != nil, k.leadV < 1.3, k.gap < 12, left > 5, clear(k, v, 3.7, sp, pad: 0.14) else { return false }
        if simd_dot(b.pos - v.pos, v.fwd) - b.hl - v.hl < 1.6 { return false }
        k.between = true
        k.v0 = 3.4
        k.plan = -1
        k.shape = [(x + 0.3, k.off(x)), (x + 0.3 + max(2.4, min(k.gap, 6)), 3.7)]
        k.cue = 1
        k.cueT = 1.2
        lay(k, v)
        return true
    }

    // MARK: one step
    static func parkedGap(_ s: Spec) -> Float { 2 + s.base / tan(s.steer) * 1.2 * 1.3 }
    /// Chassis.step charges gravity once. Only bumps above the slope cost more.
    static func grade(_ slope: Float) -> Float { slope * Chassis.g }
    static func following(_ sp: Float, _ lim: Float, _ gap: Float, _ vl: Float, _ rest: Float, _ T: Float) -> Float {
        let star = rest + max(0, sp * T + sp * (sp - vl) / (2 * (1.6 * 2.0 as Float).squareRoot()))
        var b = 1.6 * (1 - pow(max(sp, 0) / lim, 4) - pow(star / max(gap, 0.25), 2))
        if vl < 0.4 && gap < rest + 0.35 && sp < 0.6 { b = min(b, -1.5) }
        let need = sp > vl ? (sp - vl) * (sp - vl) / (2 * max(gap - rest * 0.6, 0.15)) : 0
        b = max(b, need > 3 ? -min(need * 1.1, 8) : -3)
        return b
    }
    func drive(_ d: Driver, _ v: Vehicle, _ dt: Float) {
        if d.cruise == nil { d.cruise = begin(d, v) }
        guard let k = d.cruise else {
            v.throttle = 0
            return
        }
        v.hand = false
        if manoeuvre(d, k, v, dt) { return }
        // where are we
        var i = Int(k.s)
        if k.pts.isEmpty { return }
        i = min(max(i, 0), k.pts.count - 1)
        while i < k.pts.count - 1 && simd_dot(v.pos - k.pts[i + 1], k.tan[i + 1]) > 0 { i += 1 }
        while i > 0 && simd_dot(v.pos - k.pts[i], k.tan[i]) < 0 { i -= 1 }
        k.s = Float(i) + clampf(simd_dot(v.pos - k.pts[i], k.tan[i]), 0, 1)
        if k.crosses[0].merge != nil && k.joined(i, v.pos, v.fwd) {
            i = k.curve.upperBound
            k.s = Float(i)
        }
        if i >= k.curve.upperBound {
            let e = k.next
            d.edge = e.edge
            d.to = e.to
            d.lane = e.lane
            let x = e.x0 + k.s - Float(k.curve.upperBound)
            k.leg = e
            k.legs.removeFirst()
            k.bends.removeFirst()
            k.shape = [(x, line(e.edge, e.lane, v))]
            k.x = x
            k.s = 0
            k.v0 = top(c.roads.edges[e.edge].cls, v)
            k.passing = nil
            k.between = false
            pick(k, strict: e.x1 - e.x0 < 40, keep: true, &d.rng)
            business(k, v, d)
            lay(k, v)
            i = min(Int(k.s), k.pts.count - 1)
        }
        // thrown off course: start again from here
        if dist(v.pos, k.pts[i]) > 7 {
            d.edge = -1
            d.cruise = nil
            return
        }
        let sp = v.speed
        k.think -= dt
        if k.think <= 0 {
            k.think += 0.1
            if k.think < 0 { k.think = 0.1 }
            look(d, k, v, i, sp)
        } else {
            k.gap -= max(0, sp - k.leadV) * dt
            k.body -= max(0, sp - k.bodyV) * dt
            k.wait -= max(0, sp) * dt
        }
        // how hard to press: free road, the bend ahead, whoever is in front, and what there is to wait for
        let yielding = k.yieldUntil > g.time
        if yielding {
            k.pullLeft = max(0, k.pullLeft - max(0, sp) * dt)
        } else if k.pull > 0 {
            if k.pullLeft > 0 {
                let j = min(i, k.pts.count - 1)
                k.pull = min(k.pull, max(0, cross2(k.tan[j], v.pos - k.pts[j])))
                k.pullLeft = 0
            }
            k.pull = max(0, k.pull - max(0, sp) * dt * 0.22)
        }
        let lim = k.clearing > g.time ? min(k.v0, 2.2) : (yielding ? min(k.v0, 5) : k.v0)
        var a = sp < lim ? 1.6 * (1 - pow(max(sp, 0) / lim, 4)) : -min(2, (sp - lim) * 0.9), why = ""
        for (j, q) in k.curves.enumerated() where abs(k.bends[j]) > 0.35 {
            let turnV = clampf(10.2 - 3.4 * abs(k.bends[j]), 3.6, 9), to = Float(q.lowerBound) + 1 - k.s
            if to <= 2 && k.s < Float(q.upperBound) {
                a = min(a, (turnV - sp) * 1.5)
            } else if to > 0 && sp > turnV {
                let need = (sp * sp - turnV * turnV) / (2 * max(to, 0.8))
                if need > 1.1 { a = min(a, -need) }
            }
        }
        func behind(_ gap: Float, _ vl: Float, _ rest: Float, _ T: Float, _ w: String) {
            let b = Traffic.following(sp, lim, gap, vl, rest, T)
            if b < a {
                a = b
                if b < 0.3 { why = w }
            }
        }
        if let l = k.lead {
            behind(
                k.gap, max(k.leadV, 0),
                l.driver == nil && k.passing == nil && l.speed < 0.4
                    ? max(Traffic.parkedGap(v.spec), min(k.swing + 0.8, 20)) : (yielding && l.driver != nil ? 1 : 2.0), 1.25,
                l.driver == nil ? "parked car" : (l.speed < 0.3 ? "queue" : "car ahead"))
        }
        if k.body < 60 { behind(k.body, k.bodyV, 1.7, 0.9, "person") }
        if k.wait < 80 { behind(k.wait, 0, 0.25, 0.35, k.waitWhy) }
        if k.ease && sp > 1 { a = min(a, -0.6) }
        // pulling away takes a moment
        if sp < 0.15 {
            if a <= 0.02 {
                k.react = k.crosses[0].merge != nil && why == "giving way" ? k.quick * 0.5 : k.quick
                k.still += dt
            } else {
                k.react -= dt
                if k.react > 0 { a = -1 } else { k.still += dt }
            }
        } else {
            k.still = 0
        }
        if a > 0 && sp < 0.3 && k.still > 0 { a = max(a, 0.5) }
        k.a = a > k.a ? min(a, k.a + 3.2 * dt) : max(a, k.a - 9 * dt)
        if sp < 0.15 && a > 0 && k.a < 0 { k.a = 0 }
        d.why = sp < 0.25 ? (why.isEmpty ? (k.react > 0 || a > 0 || k.a > 0 ? "pulling away" : "?") : why) : ""
        k.climb(v.c.slope.y, sp, dt)
        let S = v.spec
        if sp < 0.2 && k.a <= 0 {
            v.throttle = 0
            v.vel *= exp(-9 * dt)
        } else {
            let q = k.a + 0.025 * sp + (sp > 0.05 ? 0.45 : 0) + Traffic.grade(v.c.slope.y) - k.extra
            v.throttle = q > 0 ? min(1, q / (S.acc * max(0.1, 1 - pow(max(sp, 0) / S.vmax, 2)))) : q / (sp > 0.6 ? 15 : 6)
            if sp < 0.6 && v.throttle < 0 && sp < 0.05 { v.throttle = 0 }
            if abs(v.throttle) < 0.001 { v.throttle = 0.001 }
        }
        v.stopLamp = k.a < -0.45 || sp < 0.2
        // steering: aim at a point ahead on the line
        let ahead = k.s + 2.6 + S.base * 0.35 + max(sp, 0) * (v.kind == .scooter ? 0.40 + 0.28 * smooth(8, 13, sp) : 0.40),
            j = min(Int(ahead), k.pts.count - 1), t = k.pts[j] + (j < k.pts.count - 1 ? k.tan[j] * (ahead - Float(j)) : V2(0, 0))
        let aim = k.pull == 0 ? t : t + perp(k.tan[j]) * (k.pull * smooth(0, k.pullSpan, k.pullSpan - k.pullLeft + ahead - k.s)),
            back = v.pos - v.fwd * S.base * 0.18, e = wrapPi(headingOf(aim - back) - v.heading),
            delta = atan(2 * S.base * sin(clampf(e, -1.5, 1.5)) / max(dist(aim, back), 2))
        v.turn = clampf(-delta / v.lock, -1, 1)
        // indicators: before a turn and before and during a change of lane
        k.cueT -= dt
        let turn = k.bends.firstIndex { abs($0) > 0.45 }
        v.cue =
            k.cueT > 0
            ? k.cue : (turn.map { Float(k.curves[$0].lowerBound) - k.s < max(24, sp * 3.2) ? (k.bends[$0] > 0 ? 2 : 1) : 0 } ?? 0)
        // hooting: rarely, and only at something that has no business being there
        if (why == "person" || why == "parked car") && sp < 0.5 { k.held += dt } else { k.held = max(0, k.held - dt * 2) }
        if k.held > 6 && g.time > hornT && dist(v.pos, g.player.pos) < 90 {
            hornT = g.time + 40
            k.held = -9
            g.audio.oneShot(.horn, at: v.pos, vol: 0.5)
        }
    }

    /// ten times a second: who and what is in the way, and is it time to change lanes
    private func look(_ d: Driver, _ k: Cruise, _ v: Vehicle, _ i: Int, _ sp: Float) {
        let reach = min(
            k.pts.count - 1, i + Int(max(10 + max(sp, 0) * 3.4, v.kind == .bus || k.jam > 0 || k.tries > 0 || k.swing > 0 ? 22 : 0) + v.hl))
        k.lead = nil
        k.gap = 1e9
        k.leadV = 0
        k.body = 1e9
        k.bodyV = 0
        k.ease = false
        if reach <= i {
            k.wait = 1e9
            return
        }
        let mid = k.pts[(i + reach) / 2], rad = dist(k.pts[i], k.pts[reach]) * 0.5 + 9
        func hit(_ p: V2, _ wide: Float, _ from: Int) -> (Float, Float)? {
            var bd: Float = 1e9, bj = -1
            var j = max(from, i)
            while j <= reach {
                let e = simd_distance_squared(k.pts[j], p)
                if e < bd {
                    bd = e
                    bj = j
                }
                j += e > 100 ? 4 : 1
            }
            if bj < 0 { return nil }
            let t = k.tan[bj], q = p - k.pts[bj], al = simd_dot(q, t)
            if bj == reach && al > 1 || bj == i && al < -0.5 { return nil }
            let side = cross2(t, q)
            return side > -wide && side < wide + k.pull ? (Float(bj) + al, side) : nil
        }
        for o in g.vehicles where o !== v && simd_distance_squared(o.pos, mid) < (rad + o.hl) * (rad + o.hl) {
            let ti = k.tan[min(reach, i + max(0, Int(dist(o.pos, v.pos))))], al = abs(simd_dot(o.fwd, ti)),
                cr = (1 - min(al * al, 1)).squareRoot(),
                side = v.hw + o.hw * al + (k.passing != nil && o.speed < 0.3 ? 0.06 : (o.awake ? 0.22 : 0.14))
            // Two noses abreast at the same merge can each see the other as the head of the queue.
            if sp < 1 && o.speed < 0.3 && o.driver?.cruise?.lead === v && simd_dot(v.fwd, o.fwd) > 0 {
                let d = simd_dot(o.pos - v.pos, v.fwd + o.fwd)
                if d < 0 || d == 0 && o.id > v.id { continue }
            }
            for z in [Float(-1), -0.5, 0, 0.5, 1] {
                let p = o.pos + o.fwd * (o.hl * z)
                guard let (at, _) = hit(p, side, i) else { continue }
                let gap = at - k.s - v.hl - o.hw * cr
                if at < k.s + v.hl * 0.5 && simd_dot(p - v.pos, v.fwd) < v.hl * 0.6 { continue }
                if gap < k.gap {
                    k.gap = max(gap, 0.02)
                    k.lead = o
                    k.leadV = simd_dot(o.vel, k.tan[min(max(Int(at), i), reach)])
                }
            }
        }
        // two lanes that become one behind the junction: whoever is further back falls in behind the other
        if sp > 2, k.enter - k.s - v.hl < 30 {
            let mine = k.x + k.s
            for o in g.vehicles where o !== v && o.speed > 2 && simd_distance_squared(o.pos, v.pos) < 400 {
                guard let c = o.driver?.cruise, c.leg.edge == k.leg.edge, c.leg.from == k.leg.from, c.leg.lane != k.leg.lane,
                    c.next.edge == k.next.edge, c.next.lane == k.next.lane
                else { continue }
                let d = c.x + c.s - mine
                if d > 0 || d == 0 && o.id < v.id {
                    let gap = max(d - v.hl - o.hl, 1.2)
                    if gap < k.gap {
                        k.gap = gap
                        k.lead = o
                        k.leadV = o.speed
                    }
                }
            }
        }
        func person(_ p: V2, _ vel: V2) {
            if simd_distance_squared(p, mid) > rad * rad { return }
            guard let (at, _) = hit(p, v.hw + 0.62, i) else { return }
            let gap = at - k.s - v.hl - 0.3
            if gap < k.body && gap > -v.hl {
                k.body = max(gap, 0.02)
                k.bodyV = max(0, simd_dot(vel, k.tan[min(max(Int(at), i), reach)]))
            }
        }
        for p in g.peds where p.state != .air && !p.removed && simd_distance_squared(p.pos, v.pos) < 2500 {
            person(p.pos, p.mind?.vel ?? headingVec(p.heading) * p.speed)
        }
        if g.player.vehicle == nil && !g.player.gone { person(g.player.pos, g.player.velocity) }
        // somebody who runs across the road is seen before they are in the way: where will they be when this car gets there?
        func runs(_ p: V2, _ u: V2) {
            let l = len(u)
            if l < 2 || simd_distance_squared(p, v.pos) > 2500 || g.curbHeight(p) > 0.05 { return }
            for t in [Float(0.35), 0.7, 1.05, 1.4] {
                let q = p + u * t
                guard let (at, _) = hit(q, v.hw + 0.7, i) else { continue }
                let gap = at - k.s - v.hl - 0.3
                if gap > 0 && gap < k.body && gap / max(sp, 1) < t + 1.6 {
                    k.body = gap
                    k.bodyV = 0
                }
            }
        }
        if g.player.vehicle == nil && !g.player.gone { runs(g.player.pos, g.player.velocity) }
        for p in g.peds where p.state == .flee && !p.removed { runs(p.pos, p.mind?.vel ?? headingVec(p.heading) * p.speed) }
        // lights, crossings, junctions
        k.wait = 1e9
        k.waitWhy = ""
        k.blame.0 = -1
        func hold(_ s: Float, _ w: String) {
            let q = s - k.s - v.hl
            if q < k.wait {
                k.wait = max(q, 0.02)
                k.waitWhy = w
            }
        }
        for m in k.zebras {
            let q = m.0 - k.s - v.hl
            if q < 60 && q > -2.2 && busy(m.1, k, m.0, q, sp) { hold(m.0, "zebra") }
        }
        if !k.inside.isEmpty {
            let tail = v.pos - v.fwd * v.hl
            k.inside.removeAll { n in !k.crosses.contains { $0.nodes.contains(n) } && dist(tail, c.roads.nodes[n].p) > 12 }
        }
        if !(k.crosses[0].merge != nil && k.inside.contains(k.leg.to)), let m = k.crosses.first(where: { !k.inside.contains($0.nodes[0]) })
        {
            let q = m.line - k.s - v.hl
            if q < -0.9 {
                k.inside += m.nodes
            } else if q < 75 {
                let st = m.light.map { g.lightState($0.0, $0.1) } ?? 0
                if st == 2 ? sp * sp / 12 < max(q, 0.5) + 0.8 : (st == 1 && sp * sp / (2 * 2.5) < q) {
                    hold(m.line, "red light")
                } else if q < 18 {
                    if full(k, m, v) { hold(m.line, "junction full") } else if yields(k, m, v, hold) { hold(m.line, "giving way") }
                }
            }
        }
        if let st = k.stop {
            halt(d, k, v, st, sp, hold)
        } else if v.kind == .bus, let l = k.legs.first, let cu = k.curves.first, let h = bay(l, v) {
            let at = Float(cu.upperBound) + h.x - l.x0 + v.hl
            hold(at, "own stop")
            if at - k.s - v.hl < 32 {
                k.cue = 2
                k.cueT = 0.4
            }
        }
        if let q = k.give {
            let on = q.who?.driver?.cruise?.passing != nil
            if q.t < -15 {
                k.give = nil
            } else {
                k.give!.t -= 0.1
                if q.t > 0 { if q.t < 10.5 && !on { k.give!.t = 0 } else if let (at, _) = hit(q.at, 7, i) { hold(at, "letting by") } }
            }
        }
        if k.wait > 60 && k.lead == nil { k.slow = 0 }
        if g.heat > 0 && !v.siren && k.stopped == 0 { siren(k, v, sp, hold) }
        if k.yieldUntil > g.time {
            hold(k.s + v.hl + k.pullLeft, "siren")
            k.cue = 2
            k.cueT = 0.3
            return
        }
        if k.still > 5 && len(v.vel) < 0.2 && k.body > 2.05 && (k.wait >= 0.6 || k.waitWhy == "giving way" || k.waitWhy == "junction full")
        {
            if k.gap < 2.35, let l = k.lead {
                waits.add(v.id, l.id, nil, g.time)
            } else if k.wait < 0.6 && k.blame.0 >= 0 {
                waits.add(v.id, k.blame.0, !k.inside.isEmpty, g.time)
            }
        }
        if k.pull == 0 { lanes(d, k, v, sp) }
        unjam(d, k, v, sp)
    }
    private func siren(_ k: Cruise, _ v: Vehicle, _ sp: Float, _ hold: (Float, String) -> Void) {
        let left = k.enter - k.s - v.hl
        for o in g.vehicles where o.siren && o.driver?.mode == .chase && simd_distance_squared(o.pos, v.pos) < 3025 {
            let q = v.pos - o.pos, u = o.fwd, ahead = simd_dot(q, u), side = cross2(u, q), along = simd_dot(u, v.fwd)
            if ahead < -v.hl - o.hl || c.raycast(o.pos, v.pos, any: true) < 0.99 { continue }
            let ring = c.roads.edges[k.leg.edge].cls == 4, around = ring && simd_dot(q, v.fwd) > 0 && abs(cross2(norm(u + v.fwd), q)) < 9
            if !around && (abs(along) < 0.72 || abs(side) > 9) {
                let to = c.roads.nodes[k.leg.to].p - o.pos
                if left > 0 && left < 24 && simd_dot(to, u) > 0 && abs(cross2(u, to)) < 9 && dist(o.pos, v.pos) < max(14, o.speed * 2.5) {
                    hold(k.enter, "siren")
                }
                continue
            }
            if k.yieldUntil > g.time {
                k.yieldUntil = g.time + 0.6
                return
            }
            // Count down a fixed stopping distance, even when the ring changes leg. Keep the ordinary line for the way back.
            k.yieldUntil = g.time + 0.6
            k.plan = -1
            k.pullSpan = max(8, sp * 1.45, (6 * 2.4 * v.spec.base / tan(v.spec.steer)).squareRoot())
            k.pullLeft = max(k.pullSpan, sp * sp / 5 + sp * 0.4)
            k.pull = 0
            let (a, d) = unit(k.leg), home = simd_dot(v.pos - a, perp(d)), half = c.roads.edges[k.leg.edge].w * 0.5 - v.hw - 0.5
            if k.passing == nil && !k.between && (left > 0 || ring) {
                for shift in [Float(2.4), 1.2, 0.55] {
                    let z = min(shift, half - home)
                    if z < 0.3 || !clear(k, v, home + z, sp, pad: 0.25) { continue }
                    let last = min(k.pts.count - 1, Int(k.s + k.pullLeft + v.hl + 1))
                    var ok = true
                    for i in stride(from: Int(k.s), through: last, by: 2) {
                        let r = perp(k.tan[i]), p = k.pts[i] + r * z
                        if !c.roads.onRoad(p + r * (v.hw + 0.4)) || c.resolve(p, v.hw + 0.35) != nil {
                            ok = false
                            break
                        }
                    }
                    if ok {
                        k.pull = z
                        break
                    }
                }
            }
            if k.pull == 0 { k.pullLeft = max(0, sp * sp / 5 + sp * 0.4) }
            return
        }
    }
    /// is somebody on this crossing in our way, or waiting where there is no light?
    private func busy(_ l: Link, _ k: Cruise, _ s: Float, _ q: Float, _ sp: Float) -> Bool {
        let i = min(max(Int(s + 1 + l.half), 0), k.pts.count - 1), at = k.pts[i], r = norm(l.b - l.a),
            can = sp * sp / (2 * 3.4) < q + 0.4 || sp < 1
        if !can && q > 0 { return false }
        for p in l.on {
            let x = simd_dot(p.pos - at, r), vx = simd_dot(p.mind?.vel ?? V2(0, 0), r), away = abs(x)
            if away < 2.1 || (x * vx < 0 && away < 4.2 + abs(vx) * max(0.6, min(q / max(sp, 1.5), 3))) { return true }
        }
        if g.player.vehicle == nil {
            let z = g.player.pos - l.p, x = simd_dot(g.player.pos - at, r)
            if abs(simd_dot(z, l.d)) < l.half + 0.4 && abs(simd_dot(z, r)) < l.w * 0.5 + 0.2 && abs(x) < 4.5 { return true }
        }
        if !l.lit && l.painted && q > 0.5 && sp * sp / (2 * 2.1) < q {
            for e in l.rows { for p in e { if let p, p.mind?.mode == .wait { return true } } }
        }
        return false
    }
    private func holds(_ k: Cruise, _ v: Vehicle, _ o: Vehicle, _ there: Bool) -> Bool {
        if (k.still > 8 || k.clearing > g.time) && k.gap >= 2.35 && k.body > 2.05 && len(o.vel) < 0.2
            && waits.first(v.id, o.id, !k.inside.isEmpty, g.time)
        {
            if k.still > 8 { k.clearing = g.time + 3 }
            return false
        }
        k.blame = (o.id, there, o.speed)
        return true
    }
    /// no room on the far side: better not to stop in the middle
    private func full(_ k: Cruise, _ m: Cruise.Cross, _ v: Vehicle) -> Bool {
        if m.merge != nil {
            let need = m.end + 2 * v.hl + 1
            if min(k.wait, k.body) + k.s + v.hl < need { return true }
            if k.leadV < 1.2 && k.gap + k.s + v.hl < need, let l = k.lead, holds(k, v, l, true) { return true }
        }
        let e = min(Int(m.end), k.pts.count - 1), n = min(k.pts.count - 1, e + Int(v.hl * 2 + 2.5))
        if e >= n { return false }
        let a = k.pts[e], b = k.pts[n]
        for o in g.vehicles where o !== v && o.speed < 1.2 && o.awake {
            let (p, _) = closestOnSeg(a, b, o.pos - o.fwd * o.hl)
            if dist(p, o.pos - o.fwd * o.hl) < 1.3 && simd_dot(o.fwd, b - a) > 0 {
                if k.still > 5 && (o.driver == nil || o.driver!.cruise?.stop != nil && o.kind != .bus) { continue }
                if holds(k, v, o, false) { return true }
            }
        }
        return false
    }
    static func entryGap(_ dx: Float, _ sp: Float, _ hl: Float, _ react: Float) -> Float {
        let past = dx + 2 * hl
        return max(3.2 - 0.7 * smooth(2.5, 5, sp), ((sp * sp + 3 * past).squareRoot() - sp) / 1.5 + react + 0.65, past / 5 + 0.65)
    }
    // A first exit may need the opposing lane before the steering can unwind.
    static func firstExit(_ k: Cruise, _ c: Cruise, _ base: Float) -> Bool {
        k.legs.count > 1 && k.next.to == c.leg.to && k.legs[1].edge == c.leg.edge && k.next.x1 - k.next.x0 < base * 2
            && (c.leg.lane == 0 || k.big || c.big)
    }
    static func letsIn(_ k: Cruise, _ c: Cruise, _ distance: Float, _ speed: Float, _ base: Float) -> Bool {
        distance >= -0.9 && distance < 8 + max(0, speed) * 2 && firstExit(k, c, base)
    }
    static func sweep(_ half: V2, _ bend: Float) -> V2 {
        let t = max(0, abs(bend) - 0.65)
        return V2(half.x + max(0, half.y - 3) * 0.06 + half.y * min(1, t * t * 0.65), half.y)
    }
    // Project the turning bodies onto both pairs of axes. Leave room for the corners between samples.
    static func overlap(_ d: V2, _ u: V2, _ a: V2, _ w: V2, _ b: V2) -> Bool {
        let c = abs(simd_dot(u, w)), s = abs(cross2(u, w))
        return abs(cross2(u, d)) < a.x + b.x * c + b.y * s + 0.35 && abs(cross2(w, d)) < b.x + a.x * c + a.y * s + 0.35
            && abs(simd_dot(u, d)) < a.y + b.y * c + b.x * s + 0.35 && abs(simd_dot(w, d)) < b.y + a.y * c + a.x * s + 0.35
    }
    // Allow half a second of braking. From rest estimate how soon the car could pull away.
    static func arrival(_ d: Float, _ v: Float, _ a: Float) -> Float {
        if d <= 0 { return 0 }
        let u = max(0, v + min(a, 0) * 0.5), pull = clampf(a, max(0, 1.4 - u * 0.4), 1.6)
        return 2 * d / (u + (u * u + 2 * pull * d).squareRoot())
    }
    // Each overlapping pose stands for two metres of travel. A stopped car still occupies its current pose.
    static func conflict(_ s: Float, _ sp: Float, _ k: Cruise, _ t: Float, _ speed: Float, _ c: Cruise) -> Float? {
        let late = arrival(t + 1, speed, c.a) + max(0, c.react)
        if (speed >= 1 || t > 1) && arrival(s - 1, sp, 1.6) > late + 0.5 { return nil }
        return arrival(t - 1, speed, 1.6) <= arrival(s + 1, sp, k.a) + max(0, k.react) + 0.5 ? late : nil
    }
    /// lets others through whose way crosses ours: those already in the junction, and those who come from the main street or go straight on
    private func yields(_ k: Cruise, _ m: Cruise.Cross, _ v: Vehicle, _ hold: (Float, String) -> Void) -> Bool {
        let R = c.roads
        if m.nodes.count == 1 && R.nodes[m.nodes[0]].edges.count < 3 { return false }
        let a0 = max(Int(m.line), 0), a1 = min(k.pts.count - 1, Int(m.end) + 8)
        if a1 <= a0 { return false }
        func rank(_ m: Cruise.Cross) -> Float {
            (m.light != nil ? 0 : Float(R.edges[m.edge].cls) * 4) + (abs(m.bend) < 0.45 ? 3 : (m.bend > 0 ? 2 : 1))
        }
        let mine = rank(m) + min(k.still / 14, 2.5), centre = m.nodes.count == 1 ? R.nodes[m.nodes[0]].p : k.pts[(a0 + a1) / 2],
            wish = 3.4 - 1.7 * smooth(5, 16, k.still)
        let dx = max((m.merge?.at ?? 0) - k.s - v.hl, 0), sp = max(v.speed, 0),
            need = m.merge == nil ? 0 : Traffic.entryGap(dx, sp, v.hl, max(k.react, 0))
        let entry = m.merge == nil ? nil : k.legs.firstIndex { $0.edge == m.out }
        cars: for o in g.vehicles where o !== v && o.awake && simd_distance_squared(o.pos, centre) < 3600 {
            if let c = o.driver?.cruise {
                if o.speed < 1 && c.lead === v || c.leg.edge == k.leg.edge && c.leg.from == k.leg.from && c.leg.lane == k.leg.lane {
                    continue
                }
                if let entry, let other = c.crosses.first {
                    if other.merge != nil && Traffic.letsIn(k, c, other.line - c.s - o.hl, o.speed, v.spec.base) {
                        if holds(k, v, o, false) { return true }
                        continue
                    }
                    // Keep the mouth clear through both turns, including the change of leg between them.
                    if other.merge != nil
                        ? c.s + o.hl > other.line + 0.9 && Traffic.firstExit(c, k, o.spec.base)
                        : c.next.edge == m.edge && c.leg.to == k.leg.to && c.inside.contains(c.leg.from)
                            && c.leg.x1 - c.leg.x0 < o.spec.base * 2 && (m.lane == 0 || k.big || c.big)
                    {
                        if !holds(k, v, o, true) { continue }
                        hold(Float(k.curves[entry].lowerBound) - 5, "giving way")
                        return true
                    }
                }
                if let merge = m.merge {
                    guard let j = c.legs.firstIndex(where: { $0.edge == m.out && $0.lane == merge.lane }) else { continue }
                    if R.edges[c.leg.edge].cls != 4 && (c.crosses.first?.merge == nil || c.s + o.hl <= c.enter + 0.9) {
                        if j != 0 || c.crosses.first?.merge == nil { continue }
                        let d = c.enter - c.s - o.hl, mine = m.line - k.s - v.hl
                        if d > mine || d == mine && o.id > v.id || c.waitWhy == "zebra" && c.wait < d { continue }
                    } else {
                        let off = Float(c.curves[j].upperBound) + merge.along - c.s - o.hl
                        if off > max(o.speed, min(c.v0, max(0, o.speed) + 0.8 * need)) * need + 1 { continue }
                        if o.speed > 1 && (off + 2 * o.hl) / o.speed + 0.45 < Traffic.arrival(dx, sp, max(1, k.a)) { continue }
                    }
                    if holds(k, v, o, j == 0) { return true }
                    continue
                }
                let there = c.inside.contains { m.nodes.contains($0) }, its = c.crosses.first { $0.nodes.contains { m.nodes.contains($0) } }
                if !there && its == nil { continue }
                let i = Int(c.s)
                // For a car waiting behind a bumper, a person or a light, keep checking its present footprint.
                let stopped = there && c.still > 10 && len(o.vel) < 0.2 && (c.gap < 2.35 || c.body < 2.05 || c.wait < 0.6 && c.blame.0 < 0)
                if !there {
                    let x = its!
                    if let l = x.light, g.lightState(l.0, l.1) != 0 { continue }
                    let eta = (x.line - c.s - o.hl) / max(o.speed, 1.5), theirs = rank(x) + min(c.still / 14, 2.5)
                    if x.merge != nil && c.s + o.hl <= x.line + 0.9 || o.speed < 0.4 && min(c.wait, c.gap, c.body) < 3 || eta > wish
                        || theirs < mine
                    {
                        continue
                    }
                    if theirs == mine {
                        let d = m.line - k.s - v.hl, e = x.line - c.s - o.hl
                        if e > d || e == d && o.id > v.id { continue }
                    }
                }
                let b0 = max(i, 0),
                    b1 = min(
                        c.pts.count - 1, stopped ? i : max(its.map { Int($0.end) } ?? i, i) + 12, i + Int(8 + o.hl + max(o.speed, 3) * wish)
                    )
                if b1 < b0 { continue }
                let a = Traffic.sweep(v.c.of.shape.half, m.bend), b = Traffic.sweep(o.c.of.shape.half, its?.bend ?? 0),
                    r = len(a) + len(b) + 0.35
                var x = max(Int(k.s), a0 - Int(v.hl) - 2)
                while x <= a1 {
                    var y = b0
                    let p = k.pts[x]
                    while y <= b1 {
                        let d = (y == i ? o.pos : c.pts[y]) - p, e = simd_length_squared(d)
                        if e < r * r && Traffic.overlap(d, k.tan[x], a, y == i ? o.fwd : c.tan[y], b) {
                            let s = Float(x) - k.s
                            if let late = Traffic.conflict(s, sp, k, Float(y) - c.s, o.speed, c) {
                                if sp > 1 && o.speed > 1 && m.line - k.s - v.hl > sp * sp / 5 + sp * 0.5 && late < s / sp {
                                    k.ease = true
                                } else {
                                    if holds(k, v, o, there) { return true }
                                    continue cars
                                }
                            }
                        }
                        y += e > 400 ? 7 : 2
                    }
                    x += 2
                }
            } else if o.speed > 2 || o === g.player.vehicle {
                let s = max(o.speed, 0)
                var x = a0
                while x <= a1 {
                    for t in [Float(0), 0.6, 1.2, 1.8, 2.4] {
                        if simd_distance_squared(k.pts[x], o.pos + o.fwd * (o.hl * 0.5) + o.vel * t) < 5 && s > 0.5 {
                            if g.testing { k.blame = (o.id, true, o.speed) }
                            return true
                        }
                    }
                    x += 2
                }
            }
        }
        return false
    }

    // MARK: lanes
    private func lanes(_ d: Driver, _ k: Cruise, _ v: Vehicle, _ sp: Float) {
        let e = c.roads.edges[k.leg.edge], o = Driver.offs(e), x = k.x + k.s, left = k.enter - k.s - v.hl
        if k.shape.count > 1, let z = k.shape.last, x > z.0 + 1 {
            k.shape = [(x, z.1)]
            if k.passing != nil {
                k.passing = nil
                k.swing = 0
                k.v0 = top(e.cls, v)
                let w = line(k.leg.edge, k.leg.lane, v)
                if abs(z.1 - w) > 0.1 && x < k.leg.x1 - 12 {
                    k.shape = [(x, z.1), (x + 11, w)]
                    lay(k, v)
                }
            }
        }
        if k.shape.count > 1 && !(k.between && k.shape.count == 2 && x > k.shape[1].0) { return }
        if filter(k, v, sp, e) { return }
        let stuck =
            k.lead.map {
                ($0.driver == nil || $0.dead || ($0.driver?.cruise?.stop != nil && $0.speed < 0.3)) && k.gap < 26 && k.leadV < 0.5
            } ?? false
        if stuck, let b = k.lead, let last = Optional(k.leg.x1), x < last - 4 {
            squeeze(k, v, b, sp)
            return
        }
        if o.count < 2 || k.stop != nil || v.bike >= 0 { return }
        if k.plan >= 0 && left < 8 { k.plan = -1 }
        var to = -1
        if k.ang > 0.45 {
            let w = k.bend > 0 ? o.count - 1 : 0
            if w != k.leg.lane {
                if left < 16 {
                    if k.crosses[0].merge != nil { return }
                    pick(k, strict: true, &d.rng)
                    lay(k, v)
                } else if left < 90 {
                    to = w > k.leg.lane ? k.leg.lane + 1 : k.leg.lane - 1
                }
            }
        } else if let b = k.lead, k.gap < 24, left > 45 {
            k.slow = b.speed < k.v0 - 2.6 && k.wait > 40 ? k.slow + 0.1 : 0
            if k.slow > 2.5 { to = k.leg.lane > 0 ? k.leg.lane - 1 : 1 }
        } else {
            k.slow = 0
        }
        if to < 0 || to >= o.count {
            k.plan = -1
            return
        }
        if k.plan != to {
            k.plan = to
            k.planT = 1.2
        }
        k.planT -= 0.1
        k.cue = to > k.leg.lane ? 2 : 1
        k.cueT = 0.3
        if k.planT > 0 || sp < 2 && left > 25 && k.lead != nil { return }
        let w = line(k.leg.edge, to, v)
        if clear(k, v, w, sp) {
            let len = clampf(sp * 3, 9, 30)
            k.shape = [(x + 1.5, k.off(x)), (x + 1.5 + min(len, max(left, 6)), w)]
            k.leg.lane = to
            d.lane = to
            k.cueT = 2.6
            k.plan = -1
            k.slow = 0
            for j in k.legs.indices {
                if abs(k.bends[j]) > 0.45 { break }
                k.legs[j].lane = min(to, Driver.offs(c.roads.edges[k.legs[j].edge]).count - 1)
            }
            lay(k, v)
        }
    }
    /// is there a gap beside us at this distance from the middle of the street?
    private func clear(_ k: Cruise, _ v: Vehicle, _ w: Float, _ sp: Float, pad: Float = 0.5) -> Bool {
        let (a, u) = unit(k.leg), r = perp(u), x = simd_dot(v.pos - a, u)
        for o in g.vehicles where o !== v && simd_distance_squared(o.pos, v.pos) < 3600 {
            let q = o.pos - a, y = simd_dot(q, u) - x, z = simd_dot(q, r)
            if abs(z - w) > v.hw + o.hw + pad { continue }
            let along = simd_dot(o.vel, u), room = abs(y) - v.hl - o.hl
            if room < 1.5 { return false }
            if y > 0 {
                if along < -1 ? room < 45 : room < 2 + 1.3 * max(0, sp - along) + 0.4 * sp { return false }
            } else if along > 0.5 && room < 2 + 1.0 * along + 1.6 * max(0, along - sp) {
                return false
            }
        }
        return true
    }
    private func squeeze(_ k: Cruise, _ v: Vehicle, _ b: Vehicle, _ sp: Float) {
        k.cue = 1
        k.cueT = 0.4
        let (a, u) = unit(k.leg)
        _ = round(k, v, box(b, a, u), sp, b)
    }

    // MARK: filling the streets
    static func cars(_ h: Float) -> Float {
        let t: [(Float, Float)] = [
            (0, 16), (3, 9), (6, 16), (8.5, 44), (11, 42), (13, 42), (17, 46), (19, 44), (21, 30), (23, 22), (24, 16)
        ]
        var k = 0
        while k < t.count - 2 && h > t[k + 1].0 { k += 1 }
        return mix(t[k].1, t[k + 1].1, clampf((h - t[k].0) / (t[k + 1].0 - t[k].0), 0, 1))
    }
    /// the bus that serves the stop comes by every now and then, from somewhere out of sight
    func bus(_ near: [Int], _ p: V2, anywhere: Bool = false) -> Bool {
        let R = c.roads
        let all = g.life.errands.halts.filter { dist($0.p, p) < 110 }
        guard let h = all.isEmpty ? nil : all[g.rng.i(all.count)], g.sky.hour > 5.5 || g.sky.hour < 1 else { return false }
        if g.vehicles.contains(where: {
            $0.kind == .bus && $0.driver?.cruise != nil && dist($0.pos, h.p) < 215 && simd_dot($0.fwd, h.d) > 0.3
                && simd_dot($0.pos - h.p, h.d) < 4
        }) {
            return false
        }
        for i in near {
            let e = R.edges[i], t = norm(R.nodes[e.b].p - R.nodes[e.a].p), al = simd_dot(t, h.d)
            if e.cls < 2 || e.cls > 3 || abs(al) < 0.8 || e.oneway && al < 0 { continue }
            let to = al > 0 ? e.b : e.a, from = R.other(i, to), L = R.edgeLen(i), s0 = Driver.sb(c, i, from) + 7,
                s1 = L - Driver.sb(c, i, to) - 9
            if s1 <= s0 { continue }
            for _ in 0..<6 {
                let q = Driver.lanePoint(c, i, from: from, g.rng.r(s0, s1), Driver.offs(e).count - 1), dd = dist(q, p), o = q - h.p
                if simd_dot(o, h.d) > -32 || abs(cross2(h.d, o)) > 36 || !anywhere && (dd < 60 || dd > 190 || dd < 172 && g.seen(q, 1.5))
                    || g.vehicles.contains(where: { ($0.awake || $0.hw > 0.9) && dist($0.pos, q) < ($0.awake ? 13 : 3) })
                {
                    continue
                }
                let v = g.spawnCar(.bus, 0, q, headingOf(R.nodes[to].p - R.nodes[from].p))
                v.driver = Driver(.cruise, seed: v.id)
                v.driver!.edge = i
                v.driver!.to = to
                v.driver!.lane = Driver.offs(e).count - 1
                v.vel = v.fwd * 5
                note("bus sent")
                return true
            }
        }
        return false
    }
    private var views: [Int: Float] = [:], viewAt = V2(1e9, 1e9)
    /// how much of this street can be seen from where the player stands, nought to one
    private func open(_ i: Int, _ p: V2) -> Float {
        if dist(p, viewAt) > 12 {
            views = [:]
            viewAt = p
        }
        if let q = views[i] { return q }
        let e = c.roads.edges[i], a = c.roads.nodes[e.a].p, b = c.roads.nodes[e.b].p
        var n: Float = 0
        for t in [Float(0.15), 0.38, 0.62, 0.85] {
            let q = mix2(a, b, t)
            if dist(p, q) < 200 && c.raycast(p, q, any: true) > 0.99 { n += 0.25 }
        }
        views[i] = n
        return n
    }
    func fill(_ p: V2) {
        let R = c.roads
        var n = 0
        for v in g.vehicles where v.driver?.mode == .cruise && !v.mission { n += 1 }
        let want = Int(Traffic.cars(g.sky.hour))
        lineT -= 0.1
        if n >= want && lineT > 0 { return }
        var near: [(Int, Float)] = [], tot: Float = 0
        for (i, e) in R.edges.enumerated() where !e.dead {
            let q = closestOnSeg(R.nodes[e.a].p, R.nodes[e.b].p, p).0
            if simd_distance_squared(p, q) < 42000 && R.edgeLen(i) > 24 {
                let w = [Float(0.25), 1, 4.6, 4, 1.5][e.cls] * R.edgeLen(i)
                let k = w * (0.45 + 2.4 * open(i, p))
                near.append((i, k))
                tot += k
            }
        }
        if near.isEmpty { return }
        if lineT < 0 && !g.fresh {
            lineT = 4
            if bus(near.map { $0.0 }, p) { lineT = 80 }
        }
        for _ in 0..<(g.fresh ? 40 : 8) {
            if n >= want { return }
            var x = g.rng.f() * tot, j = 0
            while j < near.count - 1 && x > near[j].1 {
                x -= near[j].1
                j += 1
            }
            let i = near[j].0, e = R.edges[i],
                to =
                    e.oneway
                        || g.rng.chance(
                            simd_dot(R.nodes[e.b].p - R.nodes[e.a].p, p - R.nodes[e.a].p) > simd_length_squared(
                                R.nodes[e.b].p - R.nodes[e.a].p) * 0.5 ? 0.76 : 0.24)
                    ? e.b : e.a, from = R.other(i, to), lanes = Driver.offs(e).count, roll = g.rng.f()
            let bike = roll > 0.90 && g.rain < 0.3 && g.sky.hour > 6.5 && g.sky.hour < 23,
                k: Kind =
                    roll < 0.30
                    ? .hatch
                    : (roll < 0.50
                        ? .sedan
                        : (roll < 0.62
                            ? .van
                            : (roll < 0.77
                                ? .taxi
                                : (roll < 0.785
                                    ? .sport
                                    : (roll < 0.805 ? (e.cls >= 2 ? .bus : .hatch) : (roll < 0.90 || bike ? .scooter : .hatch)))))),
                lane = k == .bus || bike ? lanes - 1 : g.rng.i(lanes), L = R.edgeLen(i), s0 = Driver.sb(c, i, from) + 3,
                s1 = L - Driver.sb(c, i, to) - 12
            if s1 <= s0 { continue }
            let q = Driver.lanePoint(c, i, from: from, g.rng.r(s0, s1), lane), dd = dist(q, p)
            if dd > 192 || dd < (g.fresh ? 7 : 45) || (!g.fresh && dd < 168 && g.seen(q, 1))
                || g.vehicles.contains(where: { ($0.awake || $0.hw > 0.9 && lane > 0) && dist($0.pos, q) < ($0.awake ? 16 : 2) })
            {
                continue
            }
            let v = g.spawnCar(k, Spec.paint(k, &g.rng), q, headingOf(R.nodes[to].p - R.nodes[from].p))
            v.driver = Driver(.cruise, seed: v.id)
            v.driver!.edge = i
            v.driver!.to = to
            v.driver!.lane = lane
            v.vel = v.fwd * min(Traffic.speeds[e.cls] * 0.7, bike ? 4 : 99)
            if k == .scooter { g.life.riders.mount(v, bike: bike ? g.rng.i(3) : -1) }
            n += 1
            if !g.fresh { return }
        }
    }
}

import AppKit
import SpriteKit
import simd

struct WP {
    var p: V2
    var signal = -1
    var node = -1
    var v: Float = 99
    // out: here the street of this number begins; entry and last mark the reserved way through a junction
    var out = -1, single = 0
    var last = false, entry = false
}

/// Drives a vehicle: obeys lanes and lights when cruising, hunts or races otherwise.
final class Driver {
    enum Mode { case cruise, chase, race, flee }
    var mode: Mode, pursuit: Pursuit? = nil
    var path: [WP] = [], edge = -1, to = -1, lane = 0
    var stuck: Float = 0, reverse: Float = 0, repath: Float = 0, ignore: Float = 0, honk: Float = 0
    var limit: Float = 99, goal: V2? = nil, rng: RNG, steerBias: Float = 0, done = false
    // in a real town, see TownDrive: whether a junction is taken, how long the car has hardly moved and from where, the way it came, the way back, who stands in front
    var busy = false, busyT: Float = 0, idle: Float = 0, mark = V2(1e9, 0), trail: [V2] = [], back: [V2] = [], gone: [WP] = [],
        best: Float = 1e9, stall: Float = 0, dodged: Float = 0, untied: Float = 0, forced: Float = 0, came = V2(0, 0), caught = V2(1e9, 0),
        times = 0, shock: Float = 0
    weak var blocker: Vehicle?
    static var tell = false
    var real: Bool { City.town?.rim != nil }
    var keepRight = false
    private var large: Kind?
    var waiting = false, kerb: V2?
    var asks: Asks?
    var giving: Give?
    var facing = -1, faced: Float = 0, search: Float = 0, retry = Retry()
    init(_ m: Mode, seed: Int) {
        mode = m
        rng = RNG(UInt64(seed) &* 7919 &+ 13)
    }

    static let speeds: [Float] = [7.5, 9.5, 12.5, 15, 8.5]
    static func offs(_ e: RoadEdge) -> [Float] {
        if e.half > 0 {
            if e.oneway { return e.half < 2.9 ? [0] : [-e.half / 2, e.half / 2] }
            if e.half < 2.4 { return [0] }
            let n = e.lanes > 0 ? e.lanes : max(1, min(3, Int(e.half / 2.9)))
            return (0..<n).map { e.half * (Float($0) + 0.5) / Float(n) }
        }
        if e.wide > 0 {
            let half = e.wide / 2 - (e.wide >= 6.5 ? 2.2 : 0.3)  // real widths: parked cars take 2.2 m at each kerb
            if e.oneway { return half < 2.9 ? [0] : [-half / 2, half / 2] }
            if half < 2.4 { return [max(half - 1.15, 0.3)] }
            let n = max(1, min(3, Int(half / 3.0)))
            return (0..<n).map { half * (Float($0) + 0.5) / Float(n) }
        }
        if e.oneway { return [-3.2, 3.0] }
        switch e.cls {
        case 0: return [1.9]
        case 1: return [2.3]
        case 2: return [2.1, 5.3]
        default: return [2.1, 6.1, 10.1]
        }
    }
    static func lanePoint(_ c: City, _ e: Int, from: Int, _ s: Float, _ lane: Int) -> V2 {
        lanePoint(c.roads, e, from: from, s, lane)
    }
    static func lanePoint(_ R: Roads, _ e: Int, from: Int, _ s: Float, _ lane: Int) -> V2 {
        let ed = R.edges[e], a = R.nodes[from].p, b = R.nodes[R.other(e, from)].p, d = norm(b - a)
        let o = offs(ed)
        return a + d * s + perp(d) * (o[min(lane, o.count - 1)] + (from == ed.a ? ed.shift : -ed.shift))
    }
    /// every lane of a street as it lies to the right of the line a -> b
    static func tracks(_ e: RoadEdge) -> [Float] {
        (e.oneway ? offs(e) : offs(e).flatMap { $0 == 0 ? [0] : [$0, -$0] }).map { $0 + e.shift }
    }
    static func sb(_ c: City, _ e: Int, _ n: Int) -> Float { c.roads.edges[e].a == n ? c.setback[e].0 : c.setback[e].1 }

    /// start cruising from a place on an edge
    func start(_ c: City, _ e: Int, to n: Int, lane l: Int, kind: Kind? = nil) {
        if real && kind == .scooter { keepRight = true }
        large = real && (kind == .bus || kind == .van) ? kind : nil
        edge = e
        to = n
        lane = l
        path = []
        busy = false
        gone = []
        enter(c.roads, e, c.roads.other(e, n))
        extend(c)
        extend(c)
    }
    /// narrow stretches this car is in or bound for, and how many pieces ago it left them
    private var held: [(Int, Int, Int)] = []
    private weak var roads: Roads?
    private func enter(_ R: Roads, _ e: Int, _ from: Int) {
        roads = R
        let E = R.edges[e]
        for i in held.indices where held[i].0 != E.stretch { held[i].2 += 1 }
        for h in held where h.2 > 2 { R.inside[h.0][h.1] -= 1 }
        held.removeAll { $0.2 > 2 }
        if E.stretch >= 0 && !held.contains(where: { $0.0 == E.stretch }) {
            let k = (E.a == from) == E.along ? 0 : 1
            R.inside[E.stretch][k] += 1
            held.append((E.stretch, k, 0))
        }
    }
    deinit { if let R = roads { for h in held { R.inside[h.0][h.1] -= 1 } } }
    func extend(_ c: City) {
        let R = c.roads, from = R.other(edge, to), L = R.edgeLen(edge), n = to
        let routes = City.town?.routes
        let size: TownRoutes.Size = keepRight ? .rider : TownRoutes.Size(large)
        let incoming = TownRoutes.Lane(edge: edge, from: from, number: lane, size: size)
        let end = routes?.streets[incoming]?.last ?? Driver.lanePoint(c, edge, from: from, L - Driver.sb(c, edge, n) - 1.5, lane)
        func turn(_ e: Int, _ l: Int) -> TownRoutes.Turn {
            .init(incoming: incoming, outgoing: .init(edge: e, from: n, number: l, size: size))
        }
        path.append(
            WP(p: end, signal: R.nodes[n].lights && (R.nodes[n].group == 0 || R.nodes[n].group != R.nodes[from].group) ? edge : -1, node: n)
        )
        let dIn = norm(R.nodes[n].p - R.nodes[from].p)
        // which way it was going before the short pieces inside a junction
        if real { if !Driver.inner(c, edge, 4.5) || came == V2(0, 0) { came = dIn } }
        var best = -1, bw: Float = -1, escape = Float.infinity, tight = large
        // a bus takes streets it fits into; where there is none it goes on as well as it can, because one that stops for good closes the street to everybody
        for _ in 0..<(large == nil ? 1 : 2) where best < 0 {
            defer { tight = nil }
            for e in R.nodes[n].edges where e != edge {
                let ed = R.edges[e]
                if ed.oneway && ed.a != n { continue }
                if let routes, !routes.refused.isEmpty, Driver.offs(ed).indices.allSatisfy({ routes.refused.contains(turn(e, $0)) }) {
                    continue
                }
                if let k = tight, let cost = R.exits[k] {
                    let x = cost[e * 2 + (ed.a == n ? 0 : 1)]
                    if x > escape || !x.isFinite || !Driver.corner(R, edge, n, e, k) { continue }
                    if x < escape {
                        escape = x
                        bw = -1
                    }
                }
                let d = norm(R.nodes[R.other(e, n)].p - R.nodes[n].p), al = simd_dot(d, dIn)
                var w = rng.f() * (1 + Float(ed.cls)) * (al > 0.7 ? 1.9 : (al < -0.55 ? 0.12 : 0.9))
                if R.edges[edge].cls == 4 && ed.cls != 4 { w *= 0.75 }
                if R.nodes[R.other(e, n)].edges.count < 2 { w *= 0.05 }
                if real, mode == .cruise,
                    min(al, simd_dot(d, came)) < -0.5 || Driver.inner(c, e, 4.5) && simd_dot(Driver.beyond(R, e, n), came) < -0.7
                {
                    w *= 0.02
                }  // no turning round in a junction, nor by a slip that leads back
                if real, mode == .cruise, R.blind[e * 2 + (ed.a == n ? 0 : 1)] { w *= 0.002 }  // no way out at the other end
                if mode == .flee, al > 0.2 { w *= 2 }
                if ed.stretch >= 0, ed.stretch != R.edges[edge].stretch, R.inside[ed.stretch][(ed.a == n) == ed.along ? 1 : 0] > 0 {
                    w *= 0.01
                }  // somebody is coming the other way
                if let k = large, tight == nil, !Driver.fits(ed, k) || !Driver.corner(R, edge, n, e, k) { w *= 0.05 }
                if w > bw {
                    bw = w
                    best = e
                }
            }
        }
        if best < 0 { best = edge }
        enter(R, best, n)
        let nl = Driver.offs(R.edges[best]).count
        // in a real town a street has many bends, and nobody changes lanes at each
        if lane >= nl || (!real || R.nodes[n].edges.count > 2) && rng.chance(0.3) { lane = rng.i(nl) }
        if keepRight { lane = nl - 1 }
        if let routes, routes.refused.contains(turn(best, lane)),
            let other = (0..<nl).last(where: { !routes.refused.contains(turn(best, $0)) })
        {
            lane = other
        }
        let first = path.count - 1
        let key = turn(best, lane)
        let st = routes?.streets[key.outgoing]?.first ?? Driver.lanePoint(c, best, from: n, Driver.sb(c, best, n) + 1.5, lane)
        let dOut = norm(R.nodes[R.other(best, n)].p - R.nodes[n].p), ang = acos(clampf(simd_dot(dIn, dOut), -1, 1))
        let v = ang < 0.35 ? 99 : clampf(11.5 - 3.6 * ang, 4.2, 11)
        let curve = routes?.turns[key] ?? TownRoutes.curve(end, st, TownRoutes.control(end, st, dIn, dOut))
        for point in curve.dropFirst().dropLast() { path.append(WP(p: point, v: v)) }
        path.append(WP(p: st, v: ang < 0.35 ? 99 : v + 2, out: best))
        let E = R.edges[best]
        if E.stretch >= 0 && E.stretch != R.edges[edge].stretch {
            var line = first
            while line > 0, path[line - 1].out >= 0, Driver.inner(c, path[line - 1].out, 4.5),
                let j = path[..<line].lastIndex(where: { $0.node >= 0 }), path[j].single == 0
            { line = j }
            for i in line..<path.count where path[i].single == 0 { path[i].single = Single.key(E, E.a == n) }
        }
        edge = best
        to = R.other(best, n)
    }
    func follow(_ pts: [V2]) {
        path = []
        for i in pts.indices {
            var v: Float = 99
            if i > 0 && i < pts.count - 1 {
                let a = pts[i] - pts[i - 1], b = pts[i + 1] - pts[i]
                if len(a) > 1 && len(b) > 1 {
                    let ang = acos(clampf(simd_dot(norm(a), norm(b)), -1, 1))
                    if ang > 0.2 { v = clampf(27 - 15 * ang, 7, 40) }
                }
            }
            path.append(WP(p: pts[i], v: v))
        }
    }

    func drive(_ v: Vehicle, _ g: Game, _ dt: Float) {
        // whoever drives this one is out on the pavement
        if v.away && (mode != .cruise || cruise == nil) {
            v.throttle = 0
            v.hand = true
            return
        }
        // somebody pulls at a door: whoever sits at the wheel keeps the foot on the brake
        if mode != .race && abs(v.speed) < 4
            && (g.player.going.map { $0.v === v && dist(v.pos, g.player.pos) < v.hl + 1.6 } ?? false
                || g.doors.contains { $0.v === v && $0.want > 0 })
        {
            let sp = v.speed
            why = "door"
            v.stopLamp = true
            v.throttle = sp > 0.6 ? -0.55 : 0
            if sp <= 0.6 { v.vel *= exp(-9 * dt) }
            cruise?.a = 0
            return
        }
        if mode == .cruise && !v.mission && g.life.on {
            g.traffic.drive(self, v, dt)
            return
        }
        if cruise != nil {
            cruise = nil
            path = []
            v.cue = 0
            v.stopLamp = false
        }
        let sp = v.speed
        if real && retreat(v, g, dt) { return }
        if reverse > 0, let q = pursuit, !q.back(v, g, dt) { reverse = 0 }
        if reverse > 0 {
            reverse -= dt
            v.throttle = -1
            v.turn = steerBias
            v.hand = false
            return
        }
        v.hand = false
        var want: Float = 99, target = v.pos + v.fwd * 10
        if mode == .chase, let goal = goal {
            let d = dist(goal, v.pos)
            let clear = d < 60 && g.city.raycast(v.pos, goal) >= 0.999 && (!real || d < 22 || open(v.pos, goal))
            if clear {
                target = goal
                path = []
                want = limit
                if d < 14 { want = min(want, max(7, len(g.player.velocity) + 9)) }
            } else {
                repath -= dt
                if path.isEmpty || repath <= 0 {
                    if real { lanes(g.city, v.pos, goal) } else { follow(g.city.roads.route(v.pos, goal)) }
                    repath = 1.6
                }
            }
        }
        if mode == .cruise || mode == .flee {
            // was racing or chasing: join the traffic again
            if edge < 0 || real && large == nil && (v.kind == .bus || v.kind == .van), let n = g.city.roads.nearestEdge(v.pos) {
                let e = g.city.roads.edges[n.0], ab = g.city.roads.nodes[e.b].p - g.city.roads.nodes[e.a].p
                start(g.city, n.0, to: e.oneway || simd_dot(ab, v.fwd) > 0 ? e.b : e.a, lane: 0, kind: v.kind)
            }
            if path.count < 9 && edge >= 0 { extend(g.city) }
        }
        // walk along the path
        if !path.isEmpty {
            while path.count > 1 {
                let p = path[0].p
                let passed = simd_dot(path[1].p - p, v.pos - p) > 0
                if dist(p, v.pos) < (mode == .cruise ? 2.2 : 6) || (passed && dist(p, v.pos) < 22) {
                    if path[0].last { busy = false }
                    if real {
                        gone.append(path[0])
                        if gone.count > 8 { gone.removeFirst() }
                    }
                    path.removeFirst()
                } else {
                    break
                }
            }
            var
                look: Float =
                    (real && tries > 0 ? 2.4 : (mode == .cruise ? 3.6 : 5)) + abs(sp) * (mode == .cruise ? (real ? 0.26 : 0.36) : 0.6),
                a = v.pos
            target = path[0].p
            for w in path {
                let s = dist(a, w.p)
                if s >= look {
                    target = mix2(a, w.p, look / max(s, 0.01))
                    break
                }
                look -= s
                a = w.p
                target = w.p
            }
            // speed for bends ahead
            var s: Float = 0
            a = v.pos
            let R = v.c.of.ride, road = 1 - (1 - City.wetGrip) * g.wet, bk = mode == .cruise ? 4.5 * road : R.brake * 0.85 * road,
                bend = (R.mu * road).squareRoot()  // what the tyres can do: later braking or faster bends end in a wall
            for w in path.prefix(14) {
                s += dist(a, w.p)
                a = w.p
                if s > 110 { break }
                let vv = mode == .cruise ? w.v : min(w.v * bend * (mode == .flee ? 1.2 : 1), 60)
                if vv < 90 { want = min(want, (vv * vv + 2 * bk * max(0, s - 3)).squareRoot()) }
                if mode == .cruise, w.signal >= 0, g.lightState(w.node, w.signal) != 0 {
                    let s = s - City.stopBack + 1  // stop at the line, before the crossing; once over it, clear the junction
                    if s < -1 {
                    } else if s < 2.6 || sp * sp / (2 * 6) + 1.5 < s || g.lightState(w.node, w.signal) == 2 {
                        want = min(want, s < 2.6 ? 0 : (2 * 3.2 * max(0, s - 2.2)).squareRoot())
                    }
                }
            }
            if mode == .race && path.count == 1 && dist(path[0].p, v.pos) < 9 {
                done = true
                want = 0
            }
        }
        let eCls = edge >= 0 ? g.city.roads.edges[edge].cls : 2
        want = min(
            want, mode == .cruise ? Driver.speeds[eCls] * (0.88 + 0.24 * Float(v.id % 7) / 7) : (mode == .flee ? min(limit, 23) : limit))
        if real && v.bike >= 0 { want = min(want, 7) }
        // others in front
        let dir = norm(target - v.pos)
        if ignore > 0 { ignore -= dt }
        let range = 5 + sp * sp / 11 + v.hl
        if v.siren, let q = pursuit {
            q.drive(self, v, g, dt, &target, &want)
        } else if mode == .chase, dist(goal ?? v.pos, v.pos) > 20,
            let o = g.obstacle(v, v.fwd, 7 + max(sp, 0) * 0.9 + v.hl, pedsOnly: false), !o.3, o.1 < sp + 3
        {
            target += perp(dir) * (o.2 > 0 ? -3.2 : 3.2)
        }  // round the traffic, never round the one it is after
        if real && mode == .cruise {
            if let rider = v.rider { g.clocked(8) { rider.lane(g, dt, &target, &want) } }
            want = min(want, among(v, g, sp, dt, want))
            if tries > 0 { want = min(want, 3) }
        } else if mode == .cruise || mode == .race || mode == .flee {
            if let o = g.obstacle(v, simd_dot(dir, v.fwd) > 0.2 ? norm(dir + v.fwd) : v.fwd, range, pedsOnly: ignore > 0) {
                let gap = max(0, o.0 - (mode == .cruise ? 2.4 : 1))
                let vo = max(0, o.1)
                // step aside no harder than the tyres can, brake when that is too late
                if mode == .cruise {
                    want = min(want, gap < 0.4 ? min(vo, 1.5) * 0.6 : (vo * vo + 2 * 4.5 * gap).squareRoot())
                } else {
                    let l = max(3, dist(target, v.pos)), side = min(3.4, 0.8 * v.spec.grip * l * l / (2 * max(sp * sp, 1)))
                    target += perp(dir) * (o.2 > 0 ? -side : side)
                    if sp - vo > 4 { want = min(want, vo + max(4, gap / 0.6)) }
                }
                if mode == .cruise && o.3 && sp < 1.5 {
                    honk += dt
                    if honk > 2.4 {
                        honk = -Float(rng.r(1, 4))
                        g.audio.oneShot(.horn, at: v.pos, vol: 0.5)
                    }
                }
            }
        }
        let ang = wrapPi(headingOf(target - v.pos) - v.heading)
        let ld = max(dist(target, v.pos), 3)
        let delta = atan(2 * v.spec.base * sin(clampf(ang, -1.5, 1.5)) / ld)
        let maxS = v.lock
        v.turn = clampf(-delta / maxS, -1, 1)
        if mode != .cruise && abs(ang) > 0.9 { want = min(want, 9) }
        if mode != .cruise, abs(ang) > 0.03 {
            want = min(
                want, max(7, (0.9 * v.spec.grip * (1 - (1 - City.wetGrip) * g.wet) * ld / (2 * sin(min(abs(ang), 1.5)))).squareRoot()))
        }  // no faster than the tyres can take it round
        v.holding = want < 0.35
        if want < 0.35 {
            v.throttle = sp > 0.5 ? -0.9 : 0
            if abs(sp) < 0.7 { v.vel *= exp(-8 * dt) }
        } else {
            let e = want - sp
            v.throttle = e > 0 ? clampf(e * 0.45, 0.12, 1) : (e < -1 ? clampf(e * 0.25, -1, 0) : 0)
        }
        if real {
            v.stopLamp = v.throttle < -0.03 || sp < 0.2
            progress(v, g, want, dt)
            return
        }
        // unstick
        free += dt
        if (want > 2 || pursuit?.boxed == true) && abs(sp) < (mode == .chase ? 2.2 : 0.8) {
            stuck += dt
        } else {
            stuck = max(0, stuck - dt * 2)
        }
        // stuck in the same place again: further back, and the other way round
        if stuck > (mode == .cruise ? 4.5 : 1.3) {
            stuck = 0
            tries = free < 12 ? tries + 1 : 0
            free = 0
            reverse = rng.r(0.8, 1.5) * (1 + 0.5 * Float(min(tries, 4)))
            steerBias = (v.turn > 0) == (tries % 2 == 0) ? -1 : 1
            ignore = 2.5
            repath = 0
        }
        if mode == .cruise && want < 0.4 {
            ignoreTimer += dt
            if ignoreTimer > 13 {
                ignoreTimer = 0
                ignore = 3
            }
        } else {
            ignoreTimer = 0
        }
    }
    var ignoreTimer: Float = 0, free: Float = 99, tries = 0, why = "?", cruise: Cruise? = nil  // why it stands, for tests
}

final class Ped {
    var wait: Float = 0, shown = false, lit = false  // in a shop: time since the last step, and whether there was a first one
    var spot = -1  // the café chair or street corner this person belongs to
    enum Role { case civ, cop, goon, boss, friend }
    enum State { case walk, stand, flee, air, down, fight, hands }
    let fig: Figure, role: Role, lookId: Int
    var pos: V2, y: Float, vy: Float = 0, vel = V2(0, 0), heading: Float
    var state: State = .walk {
        didSet {
            if oldValue == .walk && state != .walk { outside() }
            if oldValue == .fight && state != .fight { arrest = 0 }
        }
    }
    var hp: Float = 100, timer: Float = 0, cool: Float = 0, speed: Float = 0, block = -1, vert = 0, dir = 1, crossing: V2? = nil
    var threat = V2(0, 0), out = false, armed = false, attackT: Float = 9, homeCar: Vehicle? = nil, tumble: Float = 0, fell: Float = 0,
        onBack = false, pace: Float, mission = false, talk: Float = 0, removed = false, arrest: Float = 0
    /// how much lower than the ground says somebody is drawn: whoever sits in a taxi, so that the head stays under the roof
    var sink: Float = 0
    /// a fright on its way: from where, how bad, and in how many seconds; how afraid they are, and until when nobody else can frighten them
    var scare: (V2, Float, Float)? = nil, fear: Float = 1, dread: Float = 20, calm: Float = 0, think: Float = 0, turnTo: Float = 0
    init(_ f: Figure, _ id: Int, _ r: Role, _ p: V2, _ h: Float) {
        Ped.born += 1
        serial = Ped.born
        fig = f
        lookId = id
        role = r
        pos = p
        y = City.ground(p) + 0.16
        heading = h
        // the old take their time
        pace = (1.15 + Float(id % 7) * 0.09) * (r == .civ && Crowd.everyone.indices.contains(id) ? 1 - 0.24 * Crowd.everyone[id].age : 1)
        f.node.simdOrientation = simd_quatf(angle: h, axis: V3(0, 1, 0))
        f.node.simdPosition = v3(p, y)
        f.phase = Float(id) * 1.7
    }
    /// sits, chats or waits at a fixed place until something frightens them
    func settle(_ i: Int, _ s: Spot, phone: Node?) {
        spot = i
        state = .stand
        pos = s.p
        heading = s.h
        fig.scene = s.scene.isEmpty ? nil : s.scene
        if s.scene == "phone", let n = phone { fig.hold(n) }
    }
    /// A script can end more than one walking step inside the body.
    func outside() {
        guard let m = mind, let v = m.car else { return }
        m.car = nil
        fig.scene = nil
        fig.node.isHidden = false
        if let d = v.out(pos, 0.30) { pos += d * 1.001 }
    }
    private var slide = V2.zero
    var roll: Tumble? = nil
    func knock(_ impulse: V2, _ up: Float, _ dmg: Float) {
        // who lies there already is pushed along, the fall does not begin again on the feet
        roll = nil
        let flat = state == .down && fell > 0.8 && (hp <= 0 || out || 2.6 - timer > Pose.rising)
        hp -= dmg
        vel = impulse
        vy = flat ? min(up, 1.2) : up
        state = .air
        timer = 0
        if !flat {
            slide = .zero
            fell = 0
            onBack = simd_dot(impulse, headingVec(heading)) < 0
        }
        tumble = RNG.dice.r(-1.2, 1.2) * min(1, simd_length(impulse) / 6)
    }

    func update(_ g: Game, _ dt: Float) {
        if let t = roll {
            rolling(t, g, dt)
            return
        }
        let ground = City.town?.stand(pos, y) ?? g.city.indoor(pos) ?? City.ground(pos) + g.curbHeight(pos)
        cool -= dt
        attackT += dt * 2.6
        talk -= dt
        if var s = scare {
            s.2 -= dt
            if state != .walk && state != .stand { scare = nil } else if s.2 <= 0 { g.life.startle(self, s.0, s.1) } else { scare = s }
        }
        var pose = Pose.idle(g.time + Float(lookId))
        let from = pos
        switch state {
        case .air:
            timer += dt
            vy -= 15 * dt
            y += vy * dt
            pos += vel * dt
            g.tumble(&pos, &y, &vel, &vy, dt)
            if let r = g.city.resolve(pos, 0.3, y: y) {
                pos = r.0
                vel -= r.1 * min(0, simd_dot(vel, r.1)) * 1.3
            }
            fell += dt
            if fell < 0.35 && len(vel) > 0.8 { heading += wrapPi(headingOf(onBack ? -vel : vel) - heading) * (1 - exp(-9 * dt)) }
            heading += tumble * dt
            pose = .fall(fell, left: 99, back: onBack)
            if y <= ground && vy < 0 {
                if vy < -1 { g.audio.scene?.thud(at: pos, -vy + len(vel) * 0.4) }
                y = ground
                vy = 0
                vel *= exp(-6 * dt)
                if len(vel) < 0.6 || timer > 2.5 {
                    state = .down
                    timer = 0
                }
            }
        case .down:
            timer = fig.scan?.lays == true ? min(timer + dt, 2.6 - Pose.rising) : timer + dt
            fell += dt
            y = ground
            vel = .zero
            if let b = fig.scan { pos = b.up(pos, g.city) }
            pose = .fall(fell, left: hp <= 0 || out ? 99 : 2.6 - timer, back: onBack)
            if hp <= 0 {
                out = true
            } else if timer > 2.6 {
                state = role == .civ ? .flee : .fight
                threat = g.player.pos
                timer = 0
            }
        case .stand:
            y = damp(y, ground, 12, dt)
            if mission && speed > 0.2 && g.errands?.posts.contains(spot) == true {
                fig.phase += dt * Pose.cadence(speed)
                pose = .move(fig.phase, 0, Pose.amp(speed))
            }
        case .hands:
            pose = .hands
            timer -= dt
            if timer < 0 && g.indoors(spot) {
                state = .stand
                timer = 0
            } else if timer < 0 && City.town?.rim != nil && dist(pos, g.player.pos) > 18 {
                state = .walk
                block = -1
                timer = 0
            } else if timer < 0 {
                state = .flee
                threat = g.player.pos
                timer = 0
            }
        case .walk:
            if role == .civ && !mission && (g.life.on || mind?.town != nil || g.life.district && City.town?.deep(pos, y) == false) {
                pose = g.life.walk(self, dt)
            } else {
                stroll(g, dt)
                pose = speed > 0.2 ? .move(fig.phase, 0, Pose.amp(speed)) : pose
            }
            y = damp(y, ground, 14, dt)
        case .flee where g.life.on && role == .civ && !mission:
            pose = g.life.run(self, dt)
            y = damp(y, ground, 14, dt)
        // on real ground one runs where there is room, not on the spot against a bench or at the water's edge; who is cornered puts the hands up, and in the end everybody calms down
        case .flee where City.town?.rim != nil:
            timer += dt
            y = damp(y, ground, 14, dt)
            if var d = escape(g, City.town!, dt) {
                for o in g.peds where o !== self && simd_distance_squared(o.pos, pos) < 0.7 {
                    d = norm(d + (dist(o.pos, pos) > 0.03 ? norm(pos - o.pos) : headingVec(Float(serial))) * 0.8)
                }
                move(d, 5.2, g, dt)
                pose = .move(fig.phase, Pose.runs(speed), Pose.amp(speed))
                if timer > 9 && (dist(pos, threat) > 28 || timer > 22) {
                    state = .walk
                    block = -1
                    timer = 0
                }
            } else {
                state = .hands
                timer = 3
                speed = 0
                pose = .hands
            }
        case .flee:
            timer += dt
            var d = norm(pos - threat)
            let ahead = pos + d * 4
            if g.city.insideBuilding(ahead) {
                let a = perp(d), b = -a
                d = g.city.insideBuilding(pos + a * 4) ? b : a
            }
            move(d, 5.2, g, dt)
            pose = .move(fig.phase, Pose.runs(speed), Pose.amp(speed))
            y = damp(y, ground, 14, dt)
            if timer > 9 && dist(pos, threat) > 28 {
                state = .walk
                block = -1
                timer = 0
            }
        case .fight:
            pose = fight(g, dt)
            y = damp(y, ground, 14, dt)
        }
        if removed { return }
        if role == .civ && (state == .walk || state == .stand) && attackT < 1 { pose = .blow(pose, attackT, left: serial % 2 == 0) }
        // not inside a vehicle, whether it stands or creeps; what drives fast enough knocks people over, see Game.world
        if state != .air {
            let (p, v) = g.room(
                pos, was: from, y, state == .down ? 0.24 : 0.27, wall: state == .down ? 0.26 : 0.32,
                body: state == .down ? Game.lying(heading) : [V2(0, 0)], settled: state != .down, except: mind?.car)
            if let v {
                if g.timeTownLife { pushedAt = g.time }
                if let m = mind { g.life.shift(self, m, p - pos) } else { pos = p }
                if v.awake && state != .down && len(v.vel) > 0.25 {
                    let q = pos + perp(v.fwd) * (simd_dot(pos - v.pos, perp(v.fwd)) > 0 ? 1 : -1) * 0.9 * dt
                    pos = g.room(q, was: pos, y, 0.27, wall: 0.32, except: mind?.car).0
                    if role == .civ && !mission {
                        state = .flee
                        threat = v.pos
                        timer = 5
                    }
                }
            } else if state == .down {
                pos = p
            }
        }
        if spot >= 0 && state != .stand && !(state == .hands && g.indoors(spot)) { g.leaveSpot(self) }
        if mind != nil && state != .walk { g.life.forget(self) }
        if sink > 0 && fig.scene != "sit" { sink = sink < 0.003 ? 0 : damp(sink, 0, 9, dt) }
        fig.node.simdPosition = v3(pos, y - sink)
        // placed first: planted feet need to know where the ground went
        fig.node.simdOrientation = simd_quatf(angle: heading, axis: V3(0, 1, 0))
        if pose.act == .down && pose.rise < 0 && dt > 0 {
            let f = headingVec(heading), v = (pos - from) / dt
            slide = mix2(slide, v, 1 - exp(-9 * dt))
            pose.trail(fell, V2(-simd_dot(slide, perp(f)), simd_dot(slide, f)), back: onBack)
        }
        g.life.show(self, pose, dt, state == .air || state == .down ? 40 : (attackT < 1 ? 40 : 13))
    }
    func move(_ d: V2, _ v: Float, _ g: Game, _ dt: Float) {
        speed = damp(speed, v, 6, dt)
        let d = g.detour(pos, d, y)
        heading += clampf(wrapPi(headingOf(d) - heading), -7 * dt, 7 * dt)
        pos += headingVec(heading) * speed * dt
        if let r = g.city.resolve(pos, 0.32, y: y) { pos = r.0 }
        fig.phase += dt * Pose.cadence(speed)
    }
    // in a real town: from which place of the walking map to which, on which side, how close it got and since when
    var way = (-1, -1), aside = Float.random(in: -1...1), near: (Float, Float) = (1e9, 0)
    func stroll(_ g: Game, _ dt: Float) {
        if let t = City.town, let w = t.walk {
            (t.deep(pos, y) ? t.shore?.walk ?? w : w).stroll(self, g, dt)
            return
        }
        if block < 0 {
            var bd: Float = 1e9
            for i in g.nearBlocks where !g.city.blocks[i].loop.isEmpty {
                let l = g.city.blocks[i].loop
                for k in l.indices {
                    let q = closestOnSeg(l[k], l[(k + 1) % l.count], pos).0
                    let d = dist(q, pos)
                    if d < bd {
                        bd = d
                        block = i
                        vert = dir > 0 ? (k + 1) % l.count : k
                    }
                }
            }
            if block < 0 {
                state = .stand
                return
            }
        }
        let loop = g.city.blocks[block].loop
        let tgt = crossing ?? loop[vert % loop.count]
        if dist(pos, tgt) < 0.9 {
            if crossing != nil {
                crossing = nil
            } else {
                vert = (vert + dir + loop.count) % loop.count
                if g.rng.chance(0.3) {  // cross the street to a neighbouring block
                    for i in g.nearBlocks.shuffled(using: &RNG.dice) where i != block {
                        let l = g.city.blocks[i].loop
                        if let k = l.indices.first(where: { dist(l[$0], pos) < 19 && dist(l[$0], pos) > 4 }),
                            g.city.raycast(pos, l[k]) > 0.99
                        {
                            crossing = l[k]
                            block = i
                            vert = (k + dir + l.count) % l.count
                            break
                        }
                    }
                }
            }
        }
        // keep off cars that are moving across our path
        var v = pace
        if crossing != nil {
            for c in g.vehicles
            where dist(c.pos, pos) < 9 && len(c.vel) > 2.5 && simd_dot(c.vel, pos - c.pos) > 0 && dist(pos, crossing!) > 3 { v = 0 }
        }
        if v == 0 {
            speed = damp(speed, 0, 10, dt)
            return
        }
        var d = norm(tgt - pos)
        for o in g.peds where o !== self && simd_distance_squared(o.pos, pos) < 1.2 {
            d = norm(d + norm(pos - o.pos) * 0.8 + perp(d) * 0.35)
        }
        move(d, v, g, dt)
    }
    func fight(_ g: Game, _ dt: Float) -> Pose {
        let home = role == .cop && g.level == 0, time = arrest
        arrest = 0
        if home != returning {
            returning = home
            snag = 0
            nav = 0
            navPath = []
            held = (pos, 0)
        }
        if !home, role == .cop, let s = g.insideShop {
            let watch = s.world(V2(s.x, 1.65)), d = dist(pos, watch)
            if d > 2.1 {
                move(way(watch, s.room.y, g.spots(pos, y, watch, s.room.y), g, dt), 4.5, g, dt)
                return .move(fig.phase, Pose.runs(speed), Pose.amp(speed))
            }
            speed = damp(speed, 0, 10, dt)
            heading += clampf(wrapPi(headingOf(s.world(V2(s.x, 0)) - pos) - heading), -5 * dt, 5 * dt)
            return .idle(g.time)
        }
        // apart: one of the two is on a bridge or in the street, the other on the river bank below: no arm reaches there, and the way leads round
        let tp = home ? homeCar?.pos ?? g.player.pos : g.player.pos, ty = home ? homeCar?.y ?? y : g.player.y, d = dist(pos, tp),
            apart = City.town?.rim != nil && abs(ty - y) > 2
        let see = (home || d < 55) && g.spots(pos, y, tp, ty)
        if see && snag >= 3 && g.city.raycast(pos, tp, y0: y + 0.35, y1: (City.town?.stand(tp, y) ?? City.ground(tp)) + 0.35) > 0.995 {
            snag = 0
        }
        let lethal = role != .cop || g.level >= 2
        if home {
            if g.onDuty(self), let c = homeCar {
                if c.contains(pos, 0.55) && !apart {
                    speed = damp(speed, 0, 10, dt)
                    return .idle(g.time)
                }
                move(way(c.pos, c.y, see && !apart, g, dt), 2.4, g, dt)
                return .move(fig.phase, Pose.runs(speed), Pose.amp(speed))
            }
            state = .walk
            block = -1
            return Pose()
        }
        // with nothing but a low wall in between, an arrest works across it
        let range: Float = armed && lethal ? (role == .cop ? 17 : 15) : (role == .cop ? (snag >= 3 && see ? 3.2 : 1.7) : 1.35)
        if g.player.gone {
            speed = 0
            return .idle(g.time)
        }
        if d > range || !see || apart && !(armed && lethal) {
            var dir = way(tp, ty, see && !apart, g, dt)
            for o in g.peds where o !== self && simd_distance_squared(o.pos, pos) < 1.4 { dir = norm(dir + norm(pos - o.pos)) }
            move(dir, role == .cop && g.footArrest ? 5.8 : 5.0, g, dt)
            return .move(fig.phase, Pose.runs(speed), Pose.amp(speed))
        }
        speed = damp(speed, 0, 10, dt)
        heading += clampf(wrapPi(headingOf(tp - pos) - heading), -8 * dt, 8 * dt)
        if armed && lethal {
            if cool <= 0 {
                cool = role == .cop ? RNG.dice.r(0.9, 1.7) : RNG.dice.r(0.8, 1.5)
                let sp = len(g.player.velocity), hit = RNG.dice.r(0, 1) < clampf(0.62 - d * 0.017 - sp * 0.022, 0.10, 0.7)
                g.enemyShot(self, hit: hit, dmg: role == .cop ? 7 : 8)
            }
            return .sight(.idle(g.time), 0)
        }
        if role == .cop && d < max(range, 1.7) {
            arrest = time + dt
            if arrest > 1.3 { g.busted() }
            return .sight(.idle(g.time), 0)
        }
        if cool <= 0 && d < 1.7 {
            cool = RNG.dice.r(0.9, 1.5)
            attackT = 0
            if g.player.vehicle == nil {
                g.hurt(role == .boss ? 13 : 8)
                g.player.fig.scan?.motion?.shove(norm(tp - pos) * 1.6)
                g.audio.oneShot(.punch, at: pos, vol: 0.9)
            }
        }
        return d < 3 ? .blow(.idle(g.time), attackT, left: serial % 2 == 0) : .idle(g.time)
    }
    /// straight there, or by the streets while a house is in between. Eyes look over a low wall, a bench or a row of bicycles, legs do not get past: feel for the way at the height of the knees, step round what is there, and after a few vain seconds go by the streets as well
    private func way(_ to: V2, _ ty: Float, _ see: Bool, _ g: Game, _ dt: Float) -> V2 {
        // caught in a corner: no metre gained in two seconds, so back out of it the freest way for a moment
        if dist(pos, held.0) > 1 { held = (pos, 0) } else { held.1 += dt }
        if held.1 > 2 {
            held.1 = -1.2
            round = -round
            var far: Float = 0
            for k in 0..<12 {
                let e = headingVec(Float(k) * .pi / 6), f = g.city.raycast(pos, pos + e * 4, y0: y + 0.35, y1: y + 0.35)
                if f > far {
                    far = f
                    free = e
                }
            }
        }
        if held.1 < 0 { return free }
        func open(_ want: V2, _ l: Float) -> Bool {
            let e = g.detour(pos, want, y), s = perp(e) * 0.28
            return g.city.raycast(pos + s, pos + s + e * l, y0: y + 0.35, y1: y + 0.35) > 0.995
                && g.city.raycast(pos - s, pos - s + e * l, y0: y + 0.35, y1: y + 0.35) > 0.995
        }
        var goal = to
        if !see || snag >= 3 {
            nav -= dt
            if nav <= 0 || navPath.isEmpty {
                navPath = City.town?.rim == nil ? g.city.roads.route(pos, to) : Array(City.town!.walkway(pos, y, to, ty).dropFirst())
                nav = 2
            }
            // on ramps and stairs step by step
            func near() -> Float {
                if let t = City.town, t.rim != nil, t.deep(pos, y) || t.deep(navPath[0], y) || t.deep(navPath[1], y) { return 0.9 }
                return 4
            }
            while navPath.count > 1 && dist(navPath[0], pos) < near() { navPath.removeFirst() }
            goal = navPath.first ?? to
        }
        let l = dist(goal, pos)
        if l < 0.01 { return headingVec(heading) }
        let d = (goal - pos) / l
        if l < 0.7 || open(d, min(l, 2.2)) {
            if snag < 3 { snag = max(0, snag - dt) }
            return d
        }
        if snag < 3 && see {
            snag += dt
            if snag >= 3 { nav = 0 }
        }
        for k in 1...6 {
            for s in [round, -round] {
                let a = Float(k) * 0.32 * s, e = d * cos(a) + perp(d) * sin(a)
                if open(e, 1.5) {
                    round = s
                    return e
                }
            }
        }
        return d
    }
    var returning = false, nav: Float = 0, navPath: [V2] = [], snag: Float = 0, round: Float = 1, held: (V2, Float) = (V2(1e9, 1e9), 0),
        free = V2(0, 1)
    /// for tests: stands still on purpose, has somewhere to go
    var rests: Bool { mind.map { $0.mode == .wait || $0.mode == .rest || $0.friend != nil } ?? false }
    var aim: Bool { mind != nil || crossing != nil }
    var mind: Mind? = nil, lag: Float = 0, skip: Float = 0
    let serial: Int
    var fellFrom: Int?, pushedAt: Float = -10, source = ""
    private static var born = 0
}

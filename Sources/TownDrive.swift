import simd
import Foundation

/// Traffic in a real town. Streets are narrow and junctions close together, so a car looks along its own way instead of straight ahead, takes a junction only when it can leave it again,
/// and one that is wedged goes back the way it came.
extension Driver {
    /// streets one cannot get out of again, for either direction (2e: a to b, 2e + 1: b to a)
    static func blind(_ R: Roads) -> [Bool] {
        var dead = [Bool](repeating: false, count: R.edges.count * 2), more = true
        while more {
            more = false
            for (e, E) in R.edges.enumerated() {
                for k in 0..<2 where !dead[e * 2 + k] {
                    let n = k == 0 ? E.b : E.a
                    if !R.nodes[n].edges.contains(where: {
                        $0 != e && (!R.edges[$0].oneway || R.edges[$0].a == n) && !dead[$0 * 2 + (R.edges[$0].a == n ? 0 : 1)]
                    }) {
                        dead[e * 2 + k] = true
                        more = true
                    }
                }
            }
        }
        return dead
    }
    static func fits(_ e: RoadEdge, _ k: Kind) -> Bool {
        let w = Spec.all[k]!.W
        return !e.dead && (e.oneway ? e.half * 2 >= w + 0.4 : e.half >= max(2.4, w + 0.2))
    }
    static func corner(_ R: Roads, _ i: Int, _ n: Int, _ j: Int, _ k: Kind) -> Bool {
        let p = R.nodes[n].p, a = p - R.nodes[R.other(i, n)].p, b = R.nodes[R.other(j, n)].p - p, h = simd_dot(norm(a), norm(b))
        if h > 0.98 { return true }
        if h < -0.55 { return false }
        // At full lock the outside front corner sweeps a larger circle than the rear wheel.
        let s = Spec.all[k]!, r = s.base / tan(s.steer), x = r + s.W / 2, y = (s.L + s.base) / 2
        let swing = ((x * x + y * y).squareRoot() - x) * min(1, 1 - h)
        let width = fits(R.edges[i], k) ? min(R.edges[i].half, R.edges[j].half) : R.edges[j].half
        return min(len(a), len(b)) >= r * ((1 - h) / (1 + h)).squareRoot() && 2 * width >= s.W + 0.4 + swing
    }
    /// Zero in directions one can keep driving. Else metres to the nearest such road, including this piece.
    static func exits(_ R: Roads, _ k: Kind) -> [Float] {
        var cost = [Float](repeating: .infinity, count: R.edges.count * 2), left = [Int](repeating: 0, count: cost.count), trim: [Int] = []
        func before(_ u: Int, _ visit: (Int, Int) -> Void) {
            let e = R.edges[u / 2], n = u % 2 == 0 ? e.a : e.b
            for j in R.nodes[n].edges where j != u / 2 {
                let q = R.edges[j]
                if !q.dead && (!q.oneway || q.b == n) { visit(j * 2 + (q.b == n ? 0 : 1), n) }
            }
        }
        for (i, e) in R.edges.enumerated() where fits(e, k) {
            cost[i * 2] = 0
            if !e.oneway { cost[i * 2 + 1] = 0 }
        }
        for u in cost.indices where cost[u] == 0 { before(u) { v, n in if cost[v] == 0 && corner(R, v / 2, n, u / 2, k) { left[v] += 1 } } }
        for u in cost.indices where cost[u] == 0 && left[u] == 0 { trim.append(u) }
        while let u = trim.popLast() {
            cost[u] = .infinity
            before(u) { v, n in
                if left[v] > 0 && corner(R, v / 2, n, u / 2, k) {
                    left[v] -= 1
                    if left[v] == 0 { trim.append(v) }
                }
            }
        }
        var heap = Heap()
        func spread(_ u: Int) {
            before(u) { v, n in
                if cost[v] <= cost[u] || R.edges[v / 2].half * 2 < Spec.all[k]!.W { return }
                let d = cost[u] + R.edgeLen(v / 2)
                if d < cost[v] && corner(R, v / 2, n, u / 2, k) {
                    cost[v] = d
                    heap.push(d, v)
                }
            }
        }
        for u in cost.indices where cost[u] == 0 { spread(u) }
        while let u = heap.pop() { spread(u) }
        return cost
    }
    static func junction(_ R: Roads, _ n: Int) -> Bool { R.nodes[n].group > 0 || R.nodes[n].edges.count > 2 }
    /// a piece of street inside one large junction, or too short to wait in
    static func inner(_ c: City, _ e: Int, _ long: Float) -> Bool {
        let R = c.roads, E = R.edges[e]
        return R.nodes[E.a].group > 0 && R.nodes[E.a].group == R.nodes[E.b].group
            || (Driver.junction(R, E.a) && Driver.junction(R, E.b) && R.edgeLen(e) - Driver.sb(c, e, E.a) - Driver.sb(c, e, E.b) < long + 2)
    }
    /// which way a street leads in the end when it begins with a few bends
    static func beyond(_ R: Roads, _ e: Int, _ n: Int) -> V2 {
        var e = e, at = R.other(e, n), L = R.edgeLen(e)
        while L < 20, R.nodes[at].edges.count == 2, let x = R.nodes[at].edges.first(where: { $0 != e }) {
            e = x
            L += R.edgeLen(x)
            at = R.other(x, at)
        }
        return norm(R.nodes[at].p - R.nodes[n].p)
    }
    /// a point of the way, moved off walls and posts by the width of a car
    func clear(_ p: V2) -> V2 {
        guard let z = City.town?.push(p, 1.15) else { return p }
        return dist(z.0, p) < 1.6 ? z.0 : p
    }
    /// nothing but roadway between two places
    func open(_ a: V2, _ b: V2) -> Bool {
        guard let t = City.town else { return true }
        let n = max(1, Int(dist(a, b) / 2))
        return !(1..<max(n, 2)).contains { k in !(t.what(mix2(a, b, Float(k) / Float(n))).map { TownLay.drive.contains($0) } ?? false) }
    }

    /// the way to a goal in its lanes, with round corners: for those in a hurry
    func lanes(_ c: City, _ a: V2, _ b: V2) {
        let q = c.roads.route(a, b), R = c.roads
        busy = false
        gone = []
        if q.count < 4 {
            follow(q)
            return
        }
        path = []
        struct Piece { var a: V2, b: V2, d: V2, L: Float }
        var s: [Piece] = []
        for i in 0..<(q.count - 2) {
            let L = dist(q[i], q[i + 1])
            if L < 0.5 { continue }
            let d = (q[i + 1] - q[i]) / L, m = (q[i] + q[i + 1]) / 2
            var o: Float = 1.2
            if let n = R.nearestEdge(m), n.2 < 2 {
                let e = R.edges[n.0], along = simd_dot(R.nodes[e.b].p - R.nodes[e.a].p, d) > 0
                o = Driver.offs(e)[0] * (e.oneway && Driver.offs(e).count > 1 ? 0 : 1) + (along ? e.shift : -e.shift)
            }
            s.append(Piece(a: q[i] + perp(d) * o, b: q[i + 1] + perp(d) * o, d: d, L: L))
        }
        for (i, p) in s.enumerated() {
            let cut = min(6, p.L * 0.4)
            if i > 0 { path.append(WP(p: clear(p.a + p.d * cut))) } else { path.append(WP(p: p.a + p.d * min(2, cut))) }
            guard i + 1 < s.count else { break }
            let n = s[i + 1], end = p.b - p.d * cut, st = n.a + n.d * min(6, n.L * 0.4), ang = acos(clampf(simd_dot(p.d, n.d), -1, 1)),
                den = cross2(p.d, n.d)
            var ctl = (end + st) * 0.5
            if abs(den) > 0.25 {
                let t = cross2(st - end, n.d) / den
                if t > 0 && t < 30 { ctl = end + p.d * t }
            }
            let v: Float = ang > 0.2 ? clampf(24 - 13 * ang, 6, 40) : 99
            path.append(WP(p: end, v: v))
            let turn = turning(
                [end]
                    + (ang > 0.25
                        ? (1...3).map {
                            let t = Float($0) / 4
                            return clear(mix2(mix2(end, ctl, t), mix2(ctl, st, t), t))
                        } : []) + [st])
            for q in turn.dropFirst().dropLast() { path.append(WP(p: q, v: v)) }
        }
        path.append(WP(p: q[q.count - 2]))
    }

    /// Sign gives the direction through the whole stretch. Only a car actually going in claims the turn.
    struct Single {
        private var until: [Int: Float] = [:], next = -Float.infinity
        static func key(_ e: RoadEdge, _ along: Bool) -> Int { (e.stretch + 1) * (along == e.along ? 1 : -1) }
        func open(_ k: Int, _ now: Float) -> Bool { (until[-k] ?? -.infinity) <= now }
        mutating func take(_ k: Int, _ now: Float) { until[k] = now + 0.45 }
        mutating func see(_ R: Roads, _ i: Int, _ p: V2, _ f: V2, _ player: Bool, _ moving: Bool, _ now: Float) {
            let e = R.edges[i]
            guard e.stretch >= 0, player || moving else { return }
            let a = R.nodes[e.a].p, b = R.nodes[e.b].p, d = norm(b - a), h = simd_dot(d, f)
            if abs(simd_dot(p - a, perp(d)) - e.shift) > e.half + 0.4 || simd_dot(p - a, d) < 0 || simd_dot(p - b, d) > 0 { return }
            let k = Single.key(e, h >= 0)
            take(k, now)
            if player && abs(h) < 0.4 { take(-k, now) }
        }
        mutating func look(_ g: Game) {
            guard g.time >= next, let t = City.town else { return }
            next = g.time + 0.2
            until = until.filter { $0.value > g.time }
            for o in g.vehicles
            where !o.gone && (o === g.player.vehicle || o.awake && !o.dead && o.driver != nil && o.driver?.waiting != true && o.speed > 0.2)
            {
                if let q = t.graph.nearest(o.pos, cars: true, reach: 1) {
                    see(g.city.roads, q.0, o.pos, o.fwd, o === g.player.vehicle, o.speed > 0.2, g.time)
                }
            }
        }
    }

    /// how fast one may go for all the others: those on one's own way, and those in the next junction
    func among(_ v: Vehicle, _ g: Game, _ sp: Float, _ dt: Float, _ limit: Float) -> Float {
        var want: Float = 99
        blocker = nil
        // nobody drives on after hitting somebody
        if shock > 0 {
            shock -= dt
            return 0
        }
        if path.isEmpty { return want }
        // the way of the bumper, a point every 0.7 m
        let range = 5 + sp * sp / 9, hw = v.hw
        var w: [(V2, V2)] = [], a = v.pos, d = v.fwd, left: Float = 0, s: Float = 0
        for q in path {
            var L = dist(a, q.p)
            if L < 0.3 { continue }
            let e = (q.p - a) / L
            if w.isEmpty && s == 0 && L < 2 && simd_dot(e, v.fwd) < 0.7 { continue }
            d = e
            while L > left {
                a += e * left
                L -= left
                s += left
                left = 0.7
                if s >= v.hl { w.append((a, d)) }
                if s > v.hl + range { break }
            }
            if s > v.hl + range { break }
            a = q.p
            left -= L
            s += L
        }
        if w.isEmpty { w = [(v.pos + v.fwd * v.hl, v.fwd)] }
        let reach = range + v.hl
        // how tight the way bends over four metres, whatever number of short pieces it is made of: the hairpin round an island is no row of gentle corners
        var bow: Float = 99
        for k in -3..<w.count {
            let e = w[min(k + 6, w.count - 1)].1, b = k < 0 ? v.fwd : w[k].1, ang = acos(clampf(simd_dot(b, e), -1, 1))
            if ang > 0.16 { bow = min(bow, (5.5 * 4.2 / ang + 9 * max(0, Float(k) * 0.7 - 0.7)).squareRoot()) }
        }
        var gap: Float = 1e9, pace: Float = 0, mine = false, inWay: V2? = nil
        let slip: Float = idle > 9 ? -0.12 : 0.12  // in a knot one squeezes past
        for o in g.vehicles where o !== v && abs(o.y - v.y) < 2 {
            let q = o.pos - v.pos, R = reach + o.hl + 1, l = simd_length_squared(q)
            if l > max(R * R, 1600) || simd_dot(q, v.fwd) < -v.hl { continue }
            if let other = o.driver, other.mode == .cruise {
                // A short approach can lose its junction point before either bumper is in the other's way.
                let den = cross2(v.fwd, o.fwd), speed = o.speed
                if sp > 1 && abs(den) > 0.35 && speed > 1 && (!busy || other.busy) {
                    let x = cross2(q, o.fwd) / den, y = cross2(q, v.fwd) / den, a = x / sp, b = y / speed
                    let nose = x - v.hl - o.hw / abs(den), clear = (y + o.hl + v.hw / abs(den)) / speed
                    if clear > 0 && x > 0 && a < 2.6 && (a > b || a == b && v.id > o.id) && nose / sp < clear + 0.25 {
                        let node = path[0].node
                        if node < 0 || other.path.first?.node != node || !Driver.junction(g.city.roads, node) {
                            want = min(want, max(0, nose - 0.5) / (clear + 0.4))
                        }
                    }
                }
                if sp < 1 && other.blocker === v && abs(speed) < 0.4 && simd_dot(v.fwd, o.fwd) > 0.7 {
                    let d = simd_dot(q, v.fwd + o.fwd)
                    if d < 0 || d == 0 && o.id > v.id { continue }
                }
            }
            if l > R * R
                || (ignore > 0 && o !== g.player.vehicle
                    && (abs(o.speed) < 0.4
                        && (o.driver == nil || o.driver?.giving == nil && (-0.8..<0.8).contains(simd_dot(o.fwd, v.fwd)))))
            {
                continue
            }
            for (k, x) in w.enumerated() {
                let z = Float(k) * 0.7
                if z >= gap { break }
                let r = perp(x.1) * (hw + slip)
                // a bicycle or scooter fits between the middle and the edge
                if o.contains(x.0, 0.12) || o.contains(x.0 + r, max(slip, 0)) || o.contains(x.0 - r, max(slip, 0))
                    || o.hw < 0.55 && (o.contains(x.0 + r * 0.5, 0.12) || o.contains(x.0 - r * 0.5, 0.12))
                {
                    gap = z
                    pace = max(0, simd_dot(o.vel, x.1))
                    blocker = o
                    mine = o === g.player.vehicle
                    break
                }
            }
        }
        func body(_ p: V2, _ u: V2, _ player: Bool, ahead: Float = 0) {
            let q = p - v.pos
            if simd_length_squared(q) > (reach + 2) * (reach + 2) || simd_dot(q, v.fwd) < v.hl * 0.5 { return }
            // straight before the bumper too: in a bend the front leaves the way of the wheels
            let nose = simd_dot(q, v.fwd) - v.hl
            if ahead == 0 && sp > 1.5 && nose < sp * sp / 11 && nose < gap && abs(simd_dot(q, perp(v.fwd))) < hw + 0.34 {
                gap = max(0, nose)
                pace = max(0, simd_dot(u, v.fwd))
                blocker = nil
                mine = player
            }
            for (k, x) in w.enumerated() {
                let z = Float(k) * 0.7 - 0.4
                if z >= gap { break }
                let e = p + u * min(ahead, max(0, z) / max(sp, 1)) - x.0
                if abs(simd_dot(e, x.1)) < 0.6 && abs(simd_dot(e, perp(x.1))) < hw + (len(u) > 0.4 ? 0.5 : (idle > 4 ? 0.12 : 0.34)) {
                    if len(u) < 0.4 && gap > z { inWay = p }
                    gap = z
                    pace = max(0, simd_dot(u, x.1))
                    blocker = nil
                    mine = player
                    break
                }
            }
        }
        for p in g.peds where p.state != .air && !p.removed && !p.out && p.spot < 0 && abs(p.y - v.y) < 2 {
            let u = headingVec(p.heading) * p.speed
            body(p.pos, u, false)
            // whoever is crossing or running: also where they will be when the car gets there
            if sp > 1 && (p.state == .flee || p.overRoad) { body(p.pos, u, false, ahead: 2) }
        }
        if g.player.vehicle == nil && !g.player.gone && abs(g.player.y - v.y) < 2 { body(g.player.pos, g.player.velocity, true) }
        if Driver.tell { why = gap < 1e8 ? String(format: "gap %.1f ", gap) + (blocker.map { "car \($0.id)" } ?? "person") : "" }
        if gap < 1e8 {
            let a = Traffic.following(sp, max(limit, 0.5), gap, pace, blocker == nil ? 1.7 : 2, blocker == nil ? 0.9 : 1.25)
            want = min(want, max(0, sp + a))
            if mine && sp < 1.5 {
                honk += dt
                if honk > 2.4 {
                    honk = -Float(rng.r(1, 4))
                    g.audio.oneShot(.horn, at: v.pos, vol: 0.5)
                }
            }
        }
        // somebody simply stands there: after a moment the car goes round them
        dodged -= dt
        if inWay != nil, gap < 2.6, idle > 2.5, dodged <= 0, blocker == nil, back.isEmpty {
            dodged = 0.8
            stuck = 0
            back = Array(trail.reversed().drop { dist($0, v.pos) < 0.7 }.prefix { dist($0, v.pos) < 5 })
            if back.isEmpty { back = [v.pos - v.fwd * 4.5] }
            return 0
        }
        if let p = inWay, gap < 7, idle > 2.5, dodged <= 0, blocker == nil {
            dodged = 5
            let l = simd_dot(p - v.pos, perp(v.fwd)), near = path.prefix { dist($0.p, v.pos) < 13 && $0.signal < 0 && $0.single == 0 }.count
            for side in l > 0 ? [Float(-1), 1] : [1, -1] {
                let by = v.hw + 0.7 - side * -l, off = perp(v.fwd) * side * by, m = p + perp(v.fwd) * side * (v.hw + 0.7)
                if by < 0.1 || by > 3.4 || !open(v.pos, m) || dist(clear(m), m) > 0.35 { continue }
                let end = v.pos + v.fwd * (gap + v.hl + 6)
                path.removeFirst(min(near, path.count - 1))
                path.insert(WP(p: clear(end + off * 0.4), v: 4), at: 0)
                path.insert(WP(p: m + v.fwd * (v.hl + 0.5), v: 3), at: 0)
                path.insert(WP(p: m - v.fwd * (v.hl * 0.4), v: 3), at: 0)
                break
            }
        }
        let stopped = idle > 5 && limit >= 0.35 && len(v.vel) < 0.2 && v !== g.player.vehicle && back.isEmpty
        if stopped && want < 0.35, let o = blocker { g.traffic.waits.add(v.id, o.id, nil, g.time) }
        if let p = kerb {
            if dist(p, v.pos) > v.hl * 2 + 4 && City.town?.what(v.pos) != .walk { kerb = nil } else { want = min(want, 1.4) }
        }
        waiting = false
        var key = 0, ahead: Float = 0, stop: Float = 99
        a = v.pos
        for q in path {
            ahead += dist(a, q.p)
            a = q.p
            if ahead > max(9, sp * sp / 4 + v.hl + 4) { break }
            if q.single == 0 { continue }
            key = q.single
            g.single.look(g)
            if q.node >= 0 && !g.single.open(key, g.time) {
                let left = ahead - max(2.3, v.hl) - 0.8
                if left >= -0.6 {
                    waiting = true
                    key = 0
                    if Driver.tell { why += " | oncoming traffic" }
                    stop = left < 0.4 ? 0 : (4.8 * left).squareRoot()
                }
            }
            break
        }
        if waiting && path.first(where: { $0.node >= 0 })?.single != 0 {
            busy = false
            return min(want, bow, stop)
        }
        want = min(want, bow, stop, gate(v, g, sp, dt, stopped && want >= 0.35))
        if key != 0 && min(want, limit) >= 0.35 { g.single.take(key, g.time) }
        return want
    }

    /// the way through a junction, from where the car is to where it leaves
    var through: [V2] {
        var o: [V2] = []
        for q in path {
            o.append(q.p)
            if q.last { break }
        }
        return o
    }
    static func meet(_ a: [V2], _ b: [V2], _ near: Float) -> Bool {
        for i in 0..<max(a.count - 1, 0) {
            for j in 0..<max(b.count - 1, 0) {
                let p = a[i], q = a[i + 1], r = b[j], s = b[j + 1]
                let d1 = cross2(q - p, r - p), d2 = cross2(q - p, s - p), d3 = cross2(s - r, p - r), d4 = cross2(s - r, q - r)
                if d1 * d2 < 0 && d3 * d4 < 0 { return true }
                if min(
                    dist(closestOnSeg(p, q, r).0, r), dist(closestOnSeg(p, q, s).0, s), dist(closestOnSeg(r, s, p).0, p),
                    dist(closestOnSeg(r, s, q).0, q)) < near
                {
                    return true
                }
            }
        }
        return false
    }
    /// drives ahead on the same way and leaves it at the same place
    static func leads(_ way: [V2], _ p: V2, _ f: V2, _ end: V2?) -> Bool {
        guard let end, let last = way.last, dist(end, last) < 1.2 else { return false }
        return (1..<way.count).contains { i in
            let d = way[i] - way[i - 1]
            return len(d) > 0.01 && simd_dot(norm(d), f) > 0.5 && dist(closestOnSeg(way[i - 1], way[i], p).0, p) < 1.3
        }
    }
    /// Stands at the line on green, and only those who cross keep it there: which light, which way, for how long, seen when. After five seconds the others let it go first, or nobody would ever turn left through a stream
    struct Asks { var node: Int, light: Int, way: [V2], t: Float, at: Float }
    /// the next junction: 99 when it may be driven into, else how fast one may still go. It is taken as a whole, when there is room behind it and nobody is in it whose way crosses this one
    private func gate(_ v: Vehicle, _ g: Game, _ sp: Float, _ dt: Float, _ stopped: Bool) -> Float {
        let c = g.city, R = c.roads
        if ignore > 0 { return 2.2 }
        if busy {
            busyT += dt
            // A green taken on approach may have changed before we got there. Leave the crossing to the other street.
            let entry = sp < 0.4 || busyT > 25 ? path.firstIndex { $0.entry || $0.last } : nil
            if busyT > 25 || entry.map({ path[$0].entry && dist(path[$0].p, v.pos) > v.hl + 0.7 }) == true {
                busy = false
                if let entry { path[entry].entry = false }
                if let i = path.firstIndex(where: { $0.last }) { path[i].last = false }
            }
            if busy { return 99 }
        }
        var s: Float = 0, a = v.pos, k = -1
        for (i, q) in path.enumerated() {
            s += dist(a, q.p)
            a = q.p
            if s > 34 { return 99 }
            if q.node >= 0 && Driver.junction(R, q.node) {
                k = i
                break
            }
        }
        let S = s - v.hl - 0.2
        if k < 0 || S > max(4, sp * sp / 5 + 2) { return 99 }
        var j = -1
        for _ in 0..<6 {
            j = path.indices.first { $0 > k && path[$0].out >= 0 && !Driver.inner(c, path[$0].out, v.hl * 2) } ?? -1
            if j >= 0 || path.count > 48 { break }
            extend(c)
        }
        if j < 0 { j = path.count - 1 }
        if j <= k { return 0 }
        let q = path[k]
        if asks != nil && asks?.node != q.node { asks = nil }
        // the light has its say elsewhere
        if q.signal >= 0 && g.lightState(q.node, q.signal) != 0 && S > -1 {
            asks?.at = g.time
            return 99
        }
        let way = path[k...j].map(\.p), last = way[way.count - 1], d = norm(last - way[way.count - 2])
        var free = true
        func holds(_ o: Vehicle) -> Bool {
            if stopped && S >= -2.5 && S < 0.4 && len(o.vel) < 0.2 {
                if idle > 8 && g.traffic.waits.first(v.id, o.id, false, g.time) { return false }
                g.traffic.waits.add(v.id, o.id, false, g.time)
            }
            return true
        }
        // on green one drives in behind the others, as long as there is room for all of them where they leave
        var row: [Vehicle] = [], more: Float = 0
        if q.signal >= 0 {
            for o in g.vehicles where o !== v && o.awake && abs(o.y - v.y) < 2 && simd_distance_squared(o.pos, v.pos) < 3600 {
                if let D = o.driver, D.busy, Driver.leads([v.pos] + way, o.pos, o.fwd, D.through.last) {
                    row.append(o)
                    more += o.hl * 2 + 2
                }
            }
        }
        var cross = false
        for o in g.vehicles where o !== v && o.awake && abs(o.y - v.y) < 2 {
            let e = o.pos - last
            if simd_length_squared(e) < (14 + more) * (14 + more) && len(o.vel) < 1.5 {
                let f = simd_dot(e, d), l = abs(simd_dot(e, perp(d))), x = abs(simd_dot(o.fwd, d)), y = abs(simd_dot(o.fwd, perp(d))),
                    along = x * o.hl + y * o.hw, wide = y * o.hl + x * o.hw
                if f + along > 0 && f - along < v.hl * 2 + 1 + more && l < wide + v.hw {
                    if !holds(o) { continue }
                    free = false
                    cross = false
                    if Driver.tell { why += " | no room behind the junction: car \(o.id)" }
                    break
                }
            }
            if cross { continue }
            if let D = o.driver, D.busy, D !== self, !row.contains(where: { $0 === o }), simd_distance_squared(o.pos, v.pos) < 3600,
                simd_dot(o.pos - v.pos, v.fwd) > 0 || simd_dot(o.fwd, v.fwd) < 0.7,
                Driver.meet(way, [o.pos] + D.through, v.hw + o.hw + 0.25), holds(o)
            {
                free = false
                cross = true
                if Driver.tell { why += String(format: " | car %d is in the junction (%.0f s)", o.id, D.busyT) }
                continue
            }
            if q.signal >= 0, S > -1, let D = o.driver, let a = D.asks, a.t > 5, g.time - a.at < 0.3, a.t > asks?.t ?? 0,
                R.nodes[a.node].group == R.nodes[q.node].group, g.lightState(a.node, a.light) == 0,
                Driver.meet(way, a.way, v.hw + o.hw + 0.25), holds(o)
            {
                free = false
                cross = true
                if Driver.tell { why += " | lets car \(o.id) go first" }
            }
        }
        if cross && q.signal >= 0 && S < 0.6 { asks = Asks(node: q.node, light: q.signal, way: way, t: (asks?.t ?? 0) + dt, at: g.time) }
        if free || S < -2.5 {
            asks = nil
            if sp >= 0.4 || S <= 0.5 {
                path[k].entry = true
                path[j].last = true
                busy = true
                busyT = 0
            }
            return 99
        }
        return S < 0.4 ? 0 : (2 * 3 * (S - 0.3)).squareRoot()
    }

    /// The edge in extend is already several pieces ahead. Pick the lane under the end of the trail, then follow incoming streets with the rear axle.
    static func behind(_ R: Roads, _ near: [Int], _ p: V2, _ f: V2, _ axle: Float, _ radius: Float) -> [[(V2, V2)]] {
        var edge = -1, from = -1, lane = 0, best: Float = 7
        for i in near where !R.edges[i].dead {
            let e = R.edges[i], a = R.nodes[e.a].p, b = R.nodes[e.b].p, h = simd_dot(norm(b - a), f), n = h > 0 ? e.a : e.b
            if abs(h) < 0.55 || e.oneway && n != e.a { continue }
            let x = dist(closestOnSeg(a, b, p).0, R.nodes[n].p)
            for l in offs(e).indices {
                let d = dist(p, lanePoint(R, i, from: n, x, l)) + 5 * (1 - abs(h))
                if d < best {
                    best = d
                    edge = i
                    from = n
                    lane = l
                }
            }
        }
        guard edge >= 0 else { return [] }
        var ways: [[(V2, V2)]] = []
        func follow(_ e: Int, _ n: Int, _ seen: [Int], _ way: [(V2, V2)], _ fork: Bool) {
            let a = lanePoint(R, e, from: n, 0, lane), u = norm(R.nodes[R.other(e, n)].p - R.nodes[n].p)
            var w = way, d = w.last?.1 ?? f, rear = (w.last?.0 ?? p) - d * axle
            var next: [(Int, Float)] = []
            for i in R.nodes[n].edges where i != e && !R.edges[i].dead && (!R.edges[i].oneway || R.edges[i].b == n) && !seen.contains(i) {
                let h = simd_dot(norm(R.nodes[n].p - R.nodes[R.other(i, n)].p), u)
                if h > -0.55 { next.append((i, h)) }
            }
            while w.count < 70 {
                let x = simd_dot(rear - a, u)
                if x < radius && !next.isEmpty && seen.count < 24 {
                    for (i, _) in next.sorted(by: { $0.1 > $1.1 }).prefix(fork ? 3 : 1) {
                        follow(i, R.other(i, n), seen + [e], w, fork && next.count == 1)
                    }
                    return
                }
                if x < 0 { break }
                let aim = a + u * (x - radius * 0.7) - rear,
                    k = clampf(2 * simd_dot(aim, perp(d)) / max(1, simd_length_squared(aim)), -1 / radius, 1 / radius)
                let s = k * 0.4, mid = d * (1 - s * s).squareRoot() - perp(d) * s
                rear -= mid * 0.8
                d = norm(mid * (2 * simd_dot(mid, d)) - d)
                w.append((rear + d * axle, d))
            }
            ways.append(w)
        }
        follow(edge, from, [], [], true)
        return ways
    }

    /// Rear axle positions in reverse, ending parallel to a clear way past the whole car. A single free spot could be just the space between two bumpers.
    struct Bay {
        var way: [V2], f: V2, metres: Float, join: V2, track: [(V2, V2, Float, Int)], partial = false
        func reached(_ rear: V2, _ left: Int) -> Int {
            let end = min(way.count - 1, way.count - left)
            return (max(0, end - 5)...end).min { dist(way[$0], rear) < dist(way[$1], rear) }!
        }
        func shorter(_ limit: Float, _ axle: Float) -> Bay? {
            let t = Array(track.prefix { $0.2 <= limit })
            guard let q = t.last, q.2 >= 2 else { return nil }
            return Bay(way: t.map { $0.0 - $0.1 * axle }, f: q.1, metres: q.2, join: q.0, track: t, partial: true)
        }
    }
    static func bay(
        _ p: V2, _ f: V2, _ trail: [V2], _ l: Float, _ w: Float, _ axle: Float, _ other: V2, _ least: Float, _ lane: (V2, V2) -> Float,
        partial: Bool = false, radius: Float, road: (V2, V2, Float) -> [[(V2, V2)]], _ free: (V2, V2, Float, Bool) -> Bool
    ) -> Bay? {
        var a = p, d = f, s: Float = 0, i = trail.count, track = [(p, f, s, i)], short: Bay?
        func strip(_ q: V2, _ u: V2, _ r: Float, _ half: Float) -> Bool {
            let n = Int(ceil(half / r))
            for k in -n...n where !free(q + u * (half * Float(k) / Float(n)), u, r, false) { return false }
            return true
        }
        var ways: [[(V2, V2)]] = [], stem = 0, j = 0
        while true {
            while i > 0 && (dist(a, trail[i - 1]) < 0.55 || simd_dot(a - trail[i - 1], d) <= 0) { i -= 1 }
            let own = i > 0 && dist(a, trail[i - 1]) < 1.6
            var b = a
            if own {
                b = trail[i - 1]
                d = norm(a - b)
            } else {
                i = 0
                if stem == 0 {
                    stem = track.count
                    ways = road(a, d, radius).reversed()
                }
                if let way = ways.last, j < way.count {
                    (b, d) = way[j]
                    j += 1
                }
            }
            let step = dist(a, b)
            if step < 0.01 || s + step > 55 || !free(b - d * (l - w), d, w, own) || !own && !free(b + d * (l - w * 0.7), d, w, false) {
                if partial && s >= 2 && s > (short?.metres ?? 0) {
                    short = Bay(way: track.map { $0.0 - $0.1 * axle }, f: track.last!.1, metres: s, join: a, track: track, partial: true)
                }
                if ways.count < 2 { return short }
                ways.removeLast()
                j = 0
                track.removeLast(track.count - stem)
                (a, d, s, _) = track.last!
                continue
            }
            s += step
            a = b
            track.append((a, d, s, i))
            if s < max(least, 6) { continue }
            let right = perp(d), line = lane(a, d), gap = w + other.y + 0.46
            for side: Float in [1, -1] {
                let off = side * max(0, gap + side * line), q = a + right * off
                if !free(q, d, w, false) || !strip(q, d, w, l - w * 0.7) || !strip(a + right * line, d, other.y, l + other.x * 2) {
                    continue
                }
                for k: Float in [27, 42] {
                    let run = max(4, (abs(off) * axle * k).squareRoot()), start = s - run - 1
                    if start < 0 { break }
                    var way: [V2] = [], join = p, ok = true
                    for (b, u, x, _) in track {
                        let rear = b - u * axle + right * (off * smooth(0, run, x - start))
                        if x <= start {
                            join = b
                        } else if let prev = way.last {
                            let h = norm(prev - rear)
                            if stem > 0 && way.count > stem {
                                let v = way[way.count - 2] - prev
                                if len(h - norm(v)) * radius > (len(v) + dist(prev, rear)) * 0.5 + 0.002 {
                                    ok = false
                                    break
                                }
                            }
                            if !strip(rear + h * axle, h, w, l - w * 0.7) {
                                ok = false
                                break
                            }
                        }
                        way.append(rear)
                    }
                    if ok { return Bay(way: way, f: d, metres: s, join: join, track: track) }
                }
            }
        }
    }
    struct Retry {
        var at: Float = 0, a = V2.zero, b = V2.zero
        mutating func ready(_ now: Float, _ p: V2, _ q: V2) -> Bool {
            if now < at && dist(p, a) <= 3 && dist(q, b) <= 3 { return false }
            at = now + 1.5
            a = p
            b = q
            return true
        }
    }
    static func firstBack(_ a: Float?, _ i: Int, _ b: Float?, _ j: Int, rows: (Int, Int) = (1, 1), partial: (Bool, Bool) = (false, false))
        -> Bool
    {
        guard let a else { return false }
        guard let b else { return true }
        if partial.0 != partial.1 { return partial.1 }
        if rows.0 != rows.1 { return rows.0 < rows.1 }
        return a == b ? i > j : (partial.0 ? a > b : a < b)
    }

    static func follows(_ q: V2, _ f: V2, _ d: V2, _ speed: Float, _ l: Float, _ w: Float) -> Bool {
        speed <= 3 && simd_dot(f, d) >= 0.8 && simd_dot(q, f) > l && abs(simd_dot(q, perp(f))) < w
    }
    private func follows(_ b: Vehicle, _ a: Vehicle, _ g: Game) -> Bool {
        b !== g.player.vehicle && b.driver?.mode == .cruise && b.driver?.giving == nil && b.driver?.back.isEmpty == true && b.awake
            && !b.dead && Driver.follows(a.pos - b.pos, a.fwd, b.fwd, len(b.vel), a.hl, a.hw + b.hw)
    }

    /// A queue must have somewhere to go too. Decide for the whole row before asking anyone to move.
    private func bays(_ v: Vehicle, _ o: Vehicle, _ g: Game, least start: Float = 0, walk: Bool = false) -> [(Vehicle, Bay)] {
        guard let t = City.town else { return [] }
        var row = [v], plans: [(Vehicle, Bay)] = [], least = start, gaps: [Float] = []
        while let a = row.last, a !== g.player.vehicle, let driver = a.driver, driver.back.isEmpty {
            let f = a.fwd, axle = -a.c.of.wheels.last!.y
            let near = g.vehicles.filter { b in
                b !== o && !row.contains(where: { $0 === b }) && abs(b.y - a.y) < 2 && simd_distance_squared(a.pos, b.pos) < 4900
            }
            let behind = near.filter { follows($0, a, g) }
            // A crossing car will have gone. room still stops us until it actually has.
            let cars = near.filter { b in
                !behind.contains { $0 === b }
                    && !(b !== g.player.vehicle && b.driver != nil && len(b.vel) >= 1 && abs(simd_dot(f, b.fwd)) < 0.8)
            }
            let people = g.peds.filter {
                !$0.removed && $0.state != .air && abs($0.y - a.y) < 2 && simd_distance_squared(a.pos, $0.pos) < 4900
            }.map(\.pos)
            func ground(_ p: V2) -> Bool {
                guard let k = t.what(p) else { return false }
                return TownLay.drive.contains(k) || walk && k == .walk
            }
            func free(_ p: V2, _ d: V2, _ w: Float, _ own: Bool) -> Bool {
                if cars.contains(where: { simd_distance_squared(p, $0.pos) < 64 && $0.contains(p, w + 0.1) })
                    || people.contains(where: { dist(p, $0) < w + 0.4 })
                    || g.player.vehicle == nil && abs(g.player.y - a.y) < 2 && dist(p, g.player.pos) < w + 0.4
                {
                    return false
                }
                let e = perp(d) * max(0, w - 0.17)
                return t.here(p) && (own || ground(p) && ground(p + e) && ground(p - e)) && t.push(p, w + 0.08, y: a.y) == nil
            }
            func lane(_ p: V2, _ d: V2) -> Float {
                guard let (i, q, _) = t.graph.nearest(p, cars: true, reach: 1) else { return 0 }
                let R = g.city.roads, e = R.edges[i], u = norm(R.nodes[e.b].p - R.nodes[e.a].p), h = simd_dot(u, d)
                if abs(h) < 0.9 || e.oneway { return 0 }
                return clampf(simd_dot(q - p, perp(d)) + e.shift * h - Driver.offs(e)[0], -3, 3)
            }
            func road(_ p: V2, _ d: V2, _ r: Float) -> [[(V2, V2)]] { Driver.behind(g.city.roads, t.graph.near(p, 8), p, d, axle, r) }
            func find(_ trail: [V2]) -> Bay? {
                Driver.bay(
                    a.pos, f, trail, a.hl, a.hw, axle, V2(o.hl, o.hw), least, lane, partial: true, radius: a.spec.base / tan(a.lock),
                    road: road, free)
            }
            var best = find(driver.trail)
            // The recorded track can go straight past the last usable side street.
            if walk && best?.partial != false && !driver.trail.isEmpty, let turn = find([]),
                !turn.partial || turn.metres > (best?.metres ?? 0)
            {
                best = turn
            }
            guard let bay = best else { break }
            plans.append((a, bay))
            guard let b = behind.min(by: { dist(a.pos, $0.pos) < dist(a.pos, $1.pos) }) else { break }
            let gap = simd_dot(a.pos - b.pos, f) - a.hl - b.hl
            if gap - bay.metres > o.hl * 2 + 1 { break }
            gaps.append(gap)
            least = 1.5 + bay.metres - gap
            row.append(b)
        }
        // Where the tail cannot go far enough, leave room for it all the way up the row.
        for i in gaps.indices.reversed() {
            let limit = gaps[i] - 1.5 + (i + 1 < plans.count ? plans[i + 1].1.metres : 0)
            if limit + 0.01 < plans[i].1.metres {
                guard let b = plans[i].1.shorter(limit, -plans[i].0.c.of.wheels.last!.y) else {
                    plans.removeSubrange(i...)
                    continue
                }
                plans[i].1 = b
            }
        }
        return plans
    }

    final class Give {
        weak var who: Vehicle?, tail: Vehicle?
        var bay: Bay, until: Float, walk = false
        init(_ o: Vehicle, _ b: Bay, _ now: Float) {
            who = o
            bay = b
            until = now + b.metres + 6
        }
    }
    private func sendBack(_ row: [(Vehicle, Bay)], _ o: Vehicle, _ now: Float, _ walk: Bool) {
        var tail: Vehicle?
        for (v, b) in row.reversed() {
            guard let d = v.driver else { continue }
            d.give(o, b, now)
            d.giving?.tail = tail
            d.giving?.walk = walk
            tail = v
        }
    }
    private func give(_ o: Vehicle, _ b: Bay, _ now: Float) {
        giving = Give(o, b, now)
        waiting = false
        back = b.way
        blocker = nil
        ignore = 0
        stuck = 0
        idle = 0
        faced = 0
        busy = false
        busyT = 0
        for i in path.indices {
            path[i].entry = false
            path[i].last = false
        }
        for i in gone.indices {
            gone[i].entry = false
            gone[i].last = false
        }
    }

    private func nose(_ v: Vehicle, _ o: Vehicle, _ g: Game, _ dt: Float) -> Bool {
        let player = o === g.player.vehicle, d = o.driver
        guard simd_dot(o.fwd, v.fwd) < -0.8, player || d?.mode == .cruise && d?.blocker === v && d?.giving == nil, len(v.vel) < 1.2,
            len(o.vel) < 1.2, simd_dot(o.pos - v.pos, v.fwd) > 0, dist(v.pos, o.pos) < v.hl + o.hl + 4
        else {
            faced = 0
            return false
        }
        if v === g.player.vehicle { return true }
        if facing != o.id {
            facing = o.id
            faced = 0
            retry = Retry()
        }
        faced += dt
        if faced < 2 || !player && v.id < o.id || !retry.ready(g.time, v.pos, o.pos) { return true }
        decide(v, o, g, walk: faced > 3, both: !player)
        return true
    }
    private func decide(_ v: Vehicle, _ o: Vehicle, _ g: Game, walk: Bool, both: Bool) {
        let a = bays(v, o, g, walk: walk), b = both ? bays(o, v, g, walk: walk) : []
        let partial = (a.contains { $0.1.partial }, b.contains { $0.1.partial })
        if Driver.firstBack(a.first?.1.metres, v.id, b.first?.1.metres, o.id, rows: (a.count, b.count), partial: partial) {
            if walk || !partial.0 { sendBack(a, o, g.time, walk) }
        } else if walk || !partial.1 {
            sendBack(b, v, g.time, walk)
        }
    }

    private func retraced(_ v: Vehicle, _ b: Bay) {
        let i = b.reached(v.pos + v.fwd * v.c.of.wheels.last!.y, back.count)
        trail = Array(trail.prefix(b.track[i].3))
        back = []
        while let w = gone.last, simd_dot(w.p - v.pos, v.fwd) > 1.2 {
            path.insert(w, at: 0)
            gone.removeLast()
        }
        // Beyond the recorded way there may be a whole turn missing from the way forward.
        if b.track[i].3 == 0 && b.track[...i].contains(where: { simd_dot($0.1, v.fwd) < 0.94 }) {
            var q = b.track[0].0
            for (p, _, _, _) in b.track[...i] {
                if dist(p, q) > 3 && dist(p, v.pos) > 3 {
                    path.insert(WP(p: p, v: 3), at: 0)
                    q = p
                }
                if p == b.join { break }
            }
        }
        let s = simd_dot(b.join - v.pos, v.fwd)
        if s > 3, let w = path.first, simd_dot(w.p - v.pos, v.fwd) > s { path.insert(WP(p: b.join, v: 3), at: 0) }
    }

    private func aside(_ v: Vehicle, _ g: Game, _ dt: Float, _ b: Give) -> Bool {
        guard mode == .cruise, let o = b.who, !o.gone, g.time < b.until,
            simd_dot(o.pos - v.pos, back.isEmpty ? b.bay.f : v.fwd) > -v.hl - o.hl - 0.6
        else { return false }
        func stop() {
            reverse = 0
            v.throttle = 0
            v.turn = 0
            v.hand = true
            v.holding = true
            v.vel *= exp(-10 * dt)
        }
        guard let end = back.last else {
            stop()
            if b.bay.partial && retry.ready(g.time, v.pos, o.pos) {
                if o.driver?.giving?.who === v { return false }
                decide(
                    v, o, g, walk: true,
                    both: o !== g.player.vehicle && o.driver?.mode == .cruise && o.driver?.blocker === v && len(o.vel) < 1.2)
            }
            return true
        }
        if let tail = b.tail, let d = tail.driver, let t = d.giving, !d.back.isEmpty, dist(t.bay.track[0].0, tail.pos) < 0.6 {
            stop()
            return true
        }
        b.tail = nil
        if v.speed > 0.15 {
            stop()
            return true
        }
        let f = v.fwd, rear = v.pos + f * v.c.of.wheels.last!.y, left = back.count > 5 ? dist(rear, end) : simd_dot(rear - end, b.bay.f)
        if left < 0.18 {
            retraced(v, b.bay)
            b.until = g.time + 16
            stop()
            return true
        }
        var room = g.traffic.room(v, -1, 1.4)
        // room looks straight behind. In a turn the nose swings out on the other side.
        if abs(v.steer) > 0.05 {
            let h = headingVec(v.heading + 0.4 * tan(v.steer) / v.spec.base),
                nose = rear - f * 0.4 + h * (v.hl - v.hw * 0.7 - v.c.of.wheels.last!.y)
            if g.city.resolve(nose, v.hw, y: v.y) != nil
                || g.player.vehicle == nil && abs(g.player.y - v.y) < 2 && dist(nose, g.player.pos) < v.hw + 0.4
                || g.beside(nose, v.y, v.hw, v).contains(where: { $0.contains(nose, v.hw) })
                || g.peds.contains(where: { !$0.removed && $0.state != .air && abs($0.y - v.y) < 2 && dist(nose, $0.pos) < v.hw + 0.4 })
            {
                room = 0
            }
        }
        if room < 0.45 || abs(v.speed) < 0.15 { stuck += dt } else { stuck = 0 }
        if stuck > 1 && room < 0.45 && g.time >= search {
            search = g.time + 1
            if let a = g.vehicles.filter({ abs($0.y - v.y) < 2 && dist($0.pos, v.pos) < v.hl + $0.hl + 1.5 && follows($0, v, g) }).min(by: {
                dist($0.pos, v.pos) < dist($1.pos, v.pos)
            }) {
                let plans = bays(a, o, g, least: left + 1.5, walk: true)
                if !plans.isEmpty {
                    sendBack(plans, o, g.time, true)
                    stuck = 0
                }
            }
        }
        if stuck > 3 {
            if dist(rear, b.bay.way[0]) > 1 {
                retraced(v, b.bay)
                b.bay.partial = true
                b.until = g.time + 16
                stop()
                return true
            }
            return false
        }
        if room < 0.45 {
            stop()
            return true
        }
        while let q = back.first, back.count > 1 && (dist(q, rear) < 1.8 || simd_dot(q - rear, f) > 0) { back.removeFirst() }
        let aim = back[0] - b.bay.f * max(0, 1.8 - left) - rear,
            delta = atan(2 * v.spec.base * simd_dot(aim, perp(f)) / max(1, simd_length_squared(aim)))
        reverse = 0.05
        v.turn = clampf(delta / v.lock, -1, 1)
        v.hand = false
        v.holding = false
        let speed: Float = min(b.walk ? 1.4 : 1.9, (4 * min(room - 0.35, left)).squareRoot())
        v.throttle = -v.speed < speed ? -0.55 : (-v.speed > speed + 0.2 ? 0.6 : 0)
        return true
    }

    /// goes back along its own track; true while it does
    func retreat(_ v: Vehicle, _ g: Game, _ dt: Float) -> Bool {
        if let b = giving {
            if aside(v, g, dt, b) { return true }
            if b.walk && (City.town?.what(v.pos) == .walk || v.corners().contains { City.town?.what($0) == .walk }) { kerb = v.pos }
            if !back.isEmpty { retraced(v, b.bay) }
            giving = nil
            idle = 0
            mark = v.pos
            stuck = 0
            reverse = 0
            v.hand = false
            return false
        } else if back.isEmpty {
            return false
        }
        reverse = 0.05
        busyT = 0
        v.hand = false
        let full = g.traffic.room(v, -1, 1) < 0.5
        stuck += dt
        while let q = back.first, dist(q, v.pos) < 0.8 || simd_dot(q - v.pos, v.fwd) > 0 { back.removeFirst() }
        guard let q = back.first, !full, stuck < 5 else {
            back = []
            reverse = 0
            stuck = 0
            while let w = gone.last, simd_dot(w.p - v.pos, v.fwd) > 1.2 {
                path.insert(w, at: 0)
                gone.removeLast()
            }
            return false
        }
        let ang = wrapPi(headingOf(q - v.pos) - v.heading - .pi),
            delta = atan(2 * v.spec.base * sin(clampf(ang, -1.2, 1.2)) / max(dist(q, v.pos), 2))
        v.turn = clampf(delta / v.lock, -1, 1)
        v.throttle = v.speed > -2.4 ? -0.6 : 0
        return true
    }

    /// a way between two places close together that a car so wide can take: round posts and corners of houses, on the roadway where that is possible. nil: there is none
    static func thread(_ a: V2, _ b: V2, _ wide: Float, cars: [Vehicle] = []) -> [V2]? {
        guard let t = City.town, dist(a, b) > 0.8, dist(a, b) < 42 else { return nil }
        let h: Float = 0.6, lo = simd_min(a, b) - 7, n = simd_max(a, b) + 7 - lo, W = Int(n.x / h) + 1, H = Int(n.y / h) + 1
        if W * H > 12_000 { return nil }
        func at(_ i: Int) -> V2 { lo + V2(Float(i % W), Float(i / W)) * h }
        func cell(_ p: V2) -> Int {
            let q = (p - lo) / h
            return min(max(Int(q.y.rounded()), 0), H - 1) * W + min(max(Int(q.x.rounded()), 0), W - 1)
        }
        func hard(_ p: V2, _ r: Float) -> Bool { t.push(p, r).map { dist($0.0, p) > 0.03 } ?? false || cars.contains { $0.contains(p, r) } }
        var cost = [Float](repeating: 0, count: W * H)
        func price(_ i: Int) -> Float {
            if cost[i] != 0 { return cost[i] }
            let p = at(i), k = t.what(p)
            var c: Float =
                k.map { TownLay.drive.contains($0) } ?? false
                ? 1 : ([.walk, .square, .isle, .cross, .yard].contains(k ?? .none) ? 3.5 : -1)
            if c > 0 { if hard(p, wide) { c = -1 } else if hard(p, wide + 0.45) { c += 1.2 } }
            cost[i] = c
            return c
        }
        let s = cell(a), e = cell(b)
        var g = [Float](repeating: .infinity, count: W * H), from = [Int32](repeating: -1, count: W * H),
            done = [Bool](repeating: false, count: W * H), heap = Heap()
        g[s] = 0
        heap.push(dist(a, b), s)
        var seen = 0
        while let i = heap.pop() {
            if done[i] { continue }
            done[i] = true
            seen += 1
            if i == e || seen > 5000 { break }
            let x = i % W, y = i / W
            for dy in -1...1 {
                for dx in -1...1 where dx != 0 || dy != 0 {
                    let u = x + dx, v = y + dy
                    if u < 0 || v < 0 || u >= W || v >= H { continue }
                    let k = v * W + u
                    if done[k] { continue }
                    var c = price(k)
                    if c < 0 { if dist(at(k), a) < 1.3 || dist(at(k), b) < 1.3 { c = 6 } else { continue } }
                    let w = g[i] + c * h * (dx != 0 && dy != 0 ? 1.414 : 1)
                    if w < g[k] {
                        g[k] = w
                        from[k] = Int32(i)
                        heap.push(w + dist(at(k), b), k)
                    }
                }
            }
        }
        if !done[e] { return nil }
        var o = [b], i = Int(from[e])
        while i >= 0 && i != s {
            o.append(at(i))
            i = Int(from[i])
        }
        o.append(a)
        o.reverse()
        // pull it straight wherever that costs nothing
        func free(_ p: V2, _ q: V2) -> Bool {
            let n = max(1, Int(dist(p, q) / 0.5))
            return (0...n).allSatisfy {
                let m = mix2(p, q, Float($0) / Float(n))
                return dist(m, a) < 1 || dist(m, b) < 1 || price(cell(m)) == 1
            }
        }
        var r: [V2] = [], k = 0
        while k < o.count - 1 {
            var m = min(k + 12, o.count - 1)
            while m > k + 1 && !free(o[k], o[m]) { m -= 1 }
            k = m
            r.append(o[k])
        }
        return r
    }
    private struct Heap {
        var a: [(Float, Int)] = []
        mutating func push(_ f: Float, _ i: Int) {
            a.append((f, i))
            var k = a.count - 1
            while k > 0 && a[(k - 1) / 2].0 > a[k].0 {
                a.swapAt(k, (k - 1) / 2)
                k = (k - 1) / 2
            }
        }
        mutating func pop() -> Int? {
            if a.isEmpty { return nil }
            let r = a[0].1
            a.swapAt(0, a.count - 1)
            a.removeLast()
            var k = 0
            while true {
                var m = k
                for c in [2 * k + 1, 2 * k + 2] where c < a.count && a[c].0 < a[m].0 { m = c }
                if m == k { return r }
                a.swapAt(k, m)
                k = m
            }
        }
    }
    private static var turns: [SIMD4<Int32>: [V2]] = [:]
    /// the turn from one street into the next, as drawn or, where posts or a corner stand in it, round them
    func turning(_ q: [V2]) -> [V2] {
        guard let t = City.town, let a = q.first, let b = q.last else { return q }
        let k = SIMD4(Int32(a.x * 4), Int32(a.y * 4), Int32(b.x * 4), Int32(b.y * 4))
        if let w = Driver.turns[k] { return w }
        if !t.here(a) || !t.here(b) { return q }
        var bad = false
        for i in 1..<q.count {
            let n = max(1, Int(dist(q[i - 1], q[i]) / 0.6))
            for j in 0...n where !bad {
                let p = mix2(q[i - 1], q[i], Float(j) / Float(n))
                if let z = t.push(p, 1.0), dist(z.0, p) > 0.05 { bad = true }
            }
        }
        var o = q
        if bad, let w = Driver.thread(a, b, 1.02) ?? Driver.thread(a, b, 0.94) { o = [a] + w }
        if Driver.turns.count > 6000 { Driver.turns = [:] }
        Driver.turns[k] = o
        return o
    }

    /// caught at a corner or a post: a new way for the next metres, from where it will have backed off to
    func bend(_ v: Vehicle, _ g: Game) {
        var k = -1, s: Float = 0, a = v.pos
        for (i, q) in path.enumerated() {
            s += dist(a, q.p)
            a = q.p
            if s > 9 {
                k = i
                break
            }
        }
        if k < 0 { k = path.count - 1 }
        if k < 0 { return }
        let still = g.vehicles.filter { $0 !== v && $0.driver == nil && $0 !== g.player.vehicle && dist($0.pos, v.pos) < 20 },
            from = back.last ?? v.pos, to = path[k].p
        guard
            let w = Driver.thread(from, to, v.hw + 0.14, cars: still) ?? Driver.thread(from, to, v.hw + 0.14)
                ?? Driver.thread(from, to, v.hw + 0.04)
        else { return }
        var n = w.map { WP(p: $0, v: 3) }
        for q in path[0...k] where q.signal >= 0 || q.node >= 0 || q.out >= 0 || q.last {
            let i = q.p == path[k].p ? n.count - 1 : n.indices.min { dist(n[$0].p, q.p) < dist(n[$1].p, q.p) }!
            if q.node >= 0 {
                n[i].node = q.node
                n[i].signal = q.signal
            }
            if q.out >= 0 { n[i].out = q.out }
            if q.single != 0 { n[i].single = q.single }
            n[i].entry = n[i].entry || q.entry
            n[i].last = n[i].last || q.last
        }
        path.replaceSubrange(0...k, with: n)
        gone = []
        repath = 7
    }

    /// notices when a car gets no further, and what helps
    func progress(_ v: Vehicle, _ g: Game, _ want: Float, _ dt: Float) {
        if back.isEmpty && (trail.isEmpty || dist(trail.last!, v.pos) > 0.7) {
            trail.append(v.pos)
            if trail.count > 28 { trail.removeFirst() }
        }
        let red = path.prefix(8).contains { $0.signal >= 0 && g.lightState($0.node, $0.signal) != 0 }
        if dist(mark, v.pos) > 5 {
            mark = v.pos
            idle = 0
            tries = 0
        } else if !(red && want < 0.4) {
            idle += dt
        }
        if want < 1.5, mode == .cruise, back.isEmpty, let o = blocker {
            if nose(v, o, g, dt) || o.driver?.giving?.who === v {
                stuck = 0
                return
            }
        } else {
            faced = 0
        }
        if waiting && mode == .cruise && blocker == nil {
            idle = 0
            stuck = 0
            return
        }
        if (want > 1.5 || pursuit?.boxed == true) && abs(v.speed) < (mode == .chase ? 2.2 : 0.8) {
            stuck += dt
        } else {
            stuck = max(0, stuck - dt * 2)
        }
        // against something solid: back, a little further each time, also when it is the same corner again after a few metres
        if stuck > (mode == .cruise ? 2.2 : 1.1) {
            stuck = 0
            tries = min(tries + 1, 4)
            if dist(caught, v.pos) < 9 {
                times += 1
            } else {
                times = 1
                caught = v.pos
            }
            let far = Float(max(tries, min(times, 7))) * 2.2
            back = Array(trail.reversed().drop { dist($0, v.pos) < 0.7 }.prefix { dist($0, v.pos) < far })
            if back.isEmpty { back = [v.pos - v.fwd * far] }
            repath = 0
            trail.removeLast(min(trail.count, back.count + 1))
            bend(v, g)
        }
        if mode == .cruise, idle > 12, back.isEmpty, blocker?.driver?.mode == .cruise || blocker == nil, idle - untied > Float(9 + v.id % 7)
        {
            untied = idle
            back = Array(trail.reversed().drop { dist($0, v.pos) < 0.7 }.prefix { dist($0, v.pos) < 5 })
            tries = min(tries, 2)
        }
        if idle < 1 {
            untied = 0
            forced = 0
        }
        // a car without a driver stands in the way and will never move: back a little and try beside it, and if that does not help past it at walking pace, pushing it aside
        if mode == .cruise, idle > 8, back.isEmpty, let o = blocker, o.driver == nil, o !== g.player.vehicle, idle - untied > 8 {
            untied = idle
            if dist(caught, v.pos) < 9 {
                times += 1
            } else {
                times = 1
                caught = v.pos
            }
            if times % 2 == 1 {
                back = Array(trail.reversed().drop { dist($0, v.pos) < 0.7 }.prefix { dist($0, v.pos) < 5 })
                bend(v, g)
            } else {
                ignore = 5
            }
        }
        // a closed circle of cars that all wait for each other: every so often one of them pushes through at walking pace
        if mode == .cruise, idle > 13, let o = blocker, o !== g.player.vehicle, simd_dot(o.fwd, v.fwd) < 0.8, (o.driver?.idle ?? 0) > 5,
            idle - forced > Float(7 + v.id % 5)
        {
            forced = idle
            ignore = 2.6
            back = []
        }
        if mode == .cruise, idle > 4, let o = blocker, let d = o.driver, d.blocker === v, simd_dot(o.fwd, v.fwd) >= -0.8, v.id > o.id,
            d.idle > 3, tries < 3
        {
            tries += 1
            idle = 4
            stuck = 0
            back = Array(trail.reversed().drop { dist($0, v.pos) < 0.7 }.prefix { dist($0, v.pos) < 7 })
        }
    }
}

extension Game {
    /// is this place seen by the player? Houses hide a lot in a real town
    func seen(_ p: V2) -> Bool {
        let c = V2(camPos.x, camPos.z)
        return inView(p) && city.raycast(c, p, y0: camPos.y, y1: City.ground(p) + 1.2) > 0.99
    }
    /// a car of the traffic that has stood without a reason for too long and that nobody would miss
    func hopeless(_ v: Vehicle) -> Bool {
        guard City.town?.rim != nil, let d = v.driver, d.mode == .cruise, d.idle > 8 else { return false }
        let nose = d.blocker?.driver?.blocker === v
        return d.idle > (nose ? 8 : 13) && !seen(v.pos)
    }
}

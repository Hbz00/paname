import Foundation
import simd

/// Work at the kerb: vans that are unloaded, taxis that let somebody out, and the bus with those who wait for it.
final class Errands {
    unowned let g: Game
    init(_ g: Game) {
        self.g = g
        let c = Street.at(51.2, 0), R = g.city.roads
        if let e = R.nearestEdge(c), Street.owns(g.city, e.0) {
            let E = R.edges[e.0], f = simd_dot(R.nodes[E.b].p - R.nodes[E.a].p, Street.d) > 0 ? E.a : E.b
            stop(e.0, f, simd_dot(c - R.nodes[f].p, Street.d), [5.8, 5.4, 6.2, 3.0, 2.4])
        }
        // and the main streets of the rest of the town: about every 260 m, now on one side, now on the other
        for (i, e) in R.edges.enumerated() where !e.dead && (e.cls == 2 || e.cls == 3) && !e.oneway && R.edgeLen(i) > 62 {
            for from in (i % 2 == 0 ? [e.a, e.b] : [e.b, e.a]) {
                let L = R.edgeLen(i), to = R.other(i, from), lo = Driver.sb(g.city, i, from) + 19, hi = L - Driver.sb(g.city, i, to) - 17
                if hi < lo { continue }
                let d = norm(R.nodes[to].p - R.nodes[from].p), q = R.nodes[from].p + d * hi
                if halts.contains(where: { dist($0.p, q) < (simd_dot($0.d, d) > 0.3 ? 260 : 45) }) { continue }
                stop(i, from, mix(lo, hi, 0.72), [5.8, 5.2, 6.4, 4.4, 7])
            }
        }
    }
    /// a place where the bus halts: kept free of parked cars, with a post where there is room for one
    private func stop(_ i: Int, _ from: Int, _ x: Float, _ along: [Float]) {
        let R = g.city.roads, e = R.edges[i], a = R.nodes[from].p, u = norm(R.nodes[R.other(i, from)].p - a), r = perp(u), w = e.w * 0.5
        guard
            let s = along.first(where: {
                let q = a + u * (x + $0) + r * (w + 0.8)
                return g.city.resolve(q, 0.42) == nil && !R.onRoad(q)
            })
        else { return }
        let pole = a + u * (x + s) + r * (w + 0.8)
        if (byEdge[i] ?? []).contains(where: { abs(simd_dot($0 - a, u) - x) < 9 }) { return }
        halts.append(Halt(edge: i, from: from, x: x, off: w - 1.75, p: pole, d: u))
        for (k, s) in g.city.slots.enumerated() {
            let q = s.p - a, y = simd_dot(q, u), z = simd_dot(q, r)
            if y > x - 18.2 && y < x + 9 && z > w - 3.5 && z < w + 0.5 { g.taken.insert(k) }
        }
        g.city.addCircle(pole, 0.08)
        let n = Thing.node(.post)
        n.castsShadow = true
        n.simdPosition = v3(pole, City.ground(pole) + 0.16)
        n.simdOrientation = simd_quatf(angle: headingOf(u), axis: V3(0, 1, 0))
        g.scene.rootNode.addChildNode(n)
    }
    private lazy var byEdge: [Int: [V2]] = {
        var o: [Int: [V2]] = [:]
        for c in g.city.crossings { o[c.edge, default: []].append(c.p) }
        return o
    }()
    var rng: RNG {
        get { g.rng }
        set { g.rng = newValue }
    }

    // MARK: ways on foot
    private func side(_ p: V2) -> (Way, Float, Float)? {
        var best: (Way, Float, Float)? = nil, bd: Float = 7
        for w in g.life.ways.values {
            if dist(g.city.blocks[w.block].center, p) > 190 { continue }
            if let (a, u) = w.project(p) {
                let d = dist(w.at(a, clampf(u, -w.wall[Int(a) % w.N], w.kerb[Int(a) % w.N])), p)
                if d < bd {
                    bd = d
                    best = (w, a, u)
                }
            }
        }
        return best
    }
    /// along the pavement in steps of three metres, where there is room
    private func trail(_ w: Way, _ a: Float, _ b: Float) -> [V2] {
        let d = w.gap(a, b), n = Int(abs(d) / 3)
        return n < 1
            ? []
            : (1...n).compactMap { i in
                let x = a + d * Float(i) / Float(n + 1)
                return w.room(x, 0.4, d < 0).map { w.at(x, clampf(0.4, $0.0, $0.1)) }
            }
    }
    /// can somebody get between the parked cars here, from the roadway to the kerb?
    private func gap(_ p: V2, _ k: V2, but v: Vehicle?) -> Bool {
        let n = max(2, Int(dist(p, k) / 0.5))
        for i in 0...n {
            let q = mix2(p, k, Float(i) / Float(n))
            if g.vehicles.contains(where: { $0 !== v && dist($0.pos, q) < 8 && $0.contains(q, 0.42) })
                || i > 0 && i < n && g.city.resolve(q, 0.27) != nil
            {
                return false
            }
        }
        return true
    }
    /// is there a way from beside this place to the pavement?
    func free(_ out: V2, _ v: Vehicle) -> Bool {
        guard let s = side(out + perp(v.fwd) * 2), let k = kerb(s) else { return false }
        return dist(k, out) < 5 && gap(out, k, but: v)
    }
    private func kerb(_ s: (Way, Float, Float)) -> V2? { s.0.room(s.1, 9, false).map { s.0.at(s.1, $0.1 - 0.1) } }

    // MARK: vans
    final class Job {
        let v: Vehicle, who: Ped, w: Way, a0: Float, a1: Float, door: Int, rear: V2, kerb: V2, parked: Bool
        var step = 0, left: Int, t: Float = 0, open: Float, done = false, fled = false, back = Node(), leaves: [Node] = [],
            load: [Node] = []
        init(_ v: Vehicle, _ p: Ped, _ w: Way, _ a0: Float, _ a1: Float, _ d: Int, _ r: V2, _ k: V2, parked: Bool, left: Int) {
            self.v = v
            who = p
            self.w = w
            self.a0 = a0
            self.a1 = a1
            door = d
            rear = r
            kerb = k
            self.parked = parked
            self.left = left
            open = parked ? 1 : 0
        }
    }
    private(set) var jobs: [Job] = []
    private var beat: Float = 0
    /// is there a shop to deliver to, and a way there from behind this van?
    func plan(_ at: V2, _ fwd: V2, _ v: Vehicle?) -> (Way, Float, Float, Int, V2, V2)? {
        let rear = at - fwd * (2.55 + 0.75)
        guard let s = side(rear), let k = kerb(s), dist(k, rear) < 5.5, gap(rear, k, but: v) else { return nil }
        guard
            let d = s.0.doors.filter({
                let q = abs(s.0.gap(s.1, $0.0))
                return q > 3 && q < 30 && !g.city.doors[$0.1].cafe && g.life.trades($0.1, 1)
            }).min(by: { abs(s.0.gap(s.1, $0.0)) < abs(s.0.gap(s.1, $1.0)) })
        else { return nil }
        return (s.0, s.1, d.0, d.1, rear, k)
    }
    private func begin(_ v: Vehicle, _ s: (Way, Float, Float, Int, V2, V2), parked: Bool) {
        let seat = v.pos + v.fwd * 0.57 - perp(v.fwd) * 0.44,
            p = g.spawnPed(
                .civ, parked ? s.4 : seat, parked ? headingOf(v.fwd) : v.heading,
                who: parked ? nil : g.riders.crew(v).first.flatMap(g.number))
        guard let m = g.life.adopt(p, any: true) else {
            g.removePed(p)
            return
        }
        p.fig.clear()
        m.own = true
        m.thru = true
        m.pace = 1.32
        m.errand = .none
        m.legs = []
        m.mode = .post
        m.face = p.heading
        let j = Job(v, p, s.0, s.1, s.2, s.3, s.4, s.5, parked: parked, left: parked ? rng.i(3) + 2 : rng.i(2) + 1)
        let dk = Thing.node(.dark)
        dk.simdOrientation = simd_quatf(angle: .pi, axis: V3(0, 1, 0))
        dk.simdPosition = V3(0.78, 0.64, -v.hl - 0.012)
        dk.simdScale = V3(1.56 / 0.84, 1.40 / 2.06, 1)
        dk.castsShadow = false
        j.back.addChildNode(dk)
        for x in [Float(1), -1] {
            let n = Thing.node(.tail)
            n.simdPosition = V3(x * 0.80, 0.63, -v.hl - 0.035)
            n.tint = v.shell.tint
            j.back.addChildNode(n)
            j.leaves.append(n)
        }
        let much = min(j.left + (parked ? 1 : 0), 4)
        for i in 0..<much {
            let n = Thing.node(.crate)
            n.simdPosition = V3(
                [Float(-0.50), 0.02, 0.51, -0.26][i], 0.645 + 0.133 + (i == 3 ? 0.235 : 0), -v.hl + [Float(0.02), 0.06, 0.03, 0.05][i])
            n.simdOrientation = simd_quatf(angle: [Float(0.05), -0.07, 0.03, 0.10][i], axis: V3(0, 1, 0))
            j.back.addChildNode(n)
            j.load.append(n)
        }
        swing(j)
        v.shell.addChildNode(j.back)
        jobs.append(j)
        if !parked {
            v.away = true
            m.car = v
            p.fig.scene = "sit"
            p.y += 0.4
            m.ease = (seat, v.heading, v.pos + v.fwd * 0.57 - perp(v.fwd) * (v.hw + 0.42), v.heading - 0.5, 0, 1.3)
            m.mode = .ease
            m.done = { [unowned self] p in
                p.outside()
                guard let m = p.mind else { return }
                self.go(m, p, [v.pos - v.fwd * (v.hl + 0.5) - perp(v.fwd) * (v.hw + 0.45), s.4], headingOf(v.fwd))
            }
        } else if g.time < opened + 1.5 {
            j.step = 1
        } else {
            let D = g.city.doors[s.3]
            j.open = 0
            swing(j)
            p.pos = D.browse ?? (D.p - D.out * D.deep)
            p.heading = headingOf(D.out)
            m.face = p.heading
            p.fig.node.isHidden = true
            j.left += 1
            j.step = 3
            j.t = 0
        }
    }
    /// when the player arrived in this part of town: until then work may already be going on
    var opened: Float = 0
    private func swing(_ j: Job) {
        j.v.node.unpark()
        let k = smooth(0, 1, j.open)
        for (i, n) in j.leaves.enumerated() {
            let x: Float = i == 0 ? 1 : -1
            n.simdOrientation = simd_quatf(angle: .pi * (i == 0 ? 1 : 0) - x * 1.95 * k, axis: V3(0, 1, 0))
        }
        j.back.isHidden = j.open <= 0
    }
    private func go(_ m: Mind, _ p: Ped, _ to: [V2], _ face: Float) {
        m.legs = to
        m.then = .act
        m.halts = true
        m.mode = .legs
        m.turnTo = p.heading
        m.face = face
        m.arrived = false
        m.done = { p in
            p.mind?.mode = .post
            p.mind?.arrived = true
        }
    }
    /// the driver was frightened off or knocked over: his van stands open and waits. Once he has calmed down he comes back, shuts it and drives on
    private func missing(_ j: Job) -> Bool {
        let p = j.who
        if j.parked || p.removed || p.out || j.v.dead || g.player.vehicle === j.v || p.state == .walk && p.mind?.own == true && !j.fled {
            return false
        }
        if !j.fled {
            j.fled = true
            p.fig.clear()
        }
        if p.state != .walk { return true }
        g.life.forget(p)
        guard let m = g.life.adopt(p, any: true) else { return true }
        j.fled = false
        m.own = true
        m.thru = true
        m.legs = []
        m.pace = 1.45
        var way: [V2] = []
        if let s = side(p.pos), let (a, _) = s.0.project(j.rear) {
            way = trail(s.0, s.1, a)
            if s.0 === j.w { way.append(j.kerb) }
        }
        go(m, p, way + [j.rear], headingOf(j.v.fwd))
        j.left = 1
        j.step = 4
        j.t = 0
        return true
    }
    /// a van whose driver will not come back, or not soon, gets another one when nobody looks
    private func relieve() {
        for v in g.vehicles where v.away && v !== g.player.vehicle && !g.seen(v.pos, 1.3, reach: 200) {
            if let j = jobs.first(where: { $0.v === v }) {
                if calls[v.id]?.0 ?? 999 < 170 || !j.who.removed && !j.who.fig.node.isHidden && g.seen(j.who.pos, 1, reach: 200) {
                    continue
                }
                g.removePed(j.who)
                j.done = true
            }
            v.away = false
        }
    }
    private func work(_ j: Job, _ dt: Float) {
        j.t += dt
        if missing(j) { return }
        let p = j.who
        guard !p.removed, p.state == .walk, let m = p.mind, m.own, !j.v.dead, !(g.player.vehicle === j.v), !j.parked || !j.v.awake else {
            if !p.removed, let m = p.mind, m.own {
                m.own = false
                p.fig.clear()
                g.life.land(p, m)
            }
            j.open = max(0, j.open - dt)
            swing(j)
            if j.open <= 0 { j.done = true }
            return
        }
        let D = g.city.doors[j.door], fw = headingOf(j.v.fwd), k = 1 / p.fig.tall
        m.thru = dist(p.pos, D.p) < 1.5 || dist(p.pos, j.rear) < 1.8 || !j.parked && dist(p.pos, j.v.pos) < 4.5
        switch j.step {
        case 0:
            if m.arrived {
                j.step = 1
                j.t = 0
            }
        case 1:
            j.open = min(1, j.open + dt * 1.3)
            swing(j)
            if j.t > 0.7 && j.t < 1.7 {
                p.fig.scan?.clasp = [.sill, .sill]
                for h in 0..<2 { p.fig.reach(h, V3(h == 0 ? 0.20 : -0.20, 1.05, 0.50) * k) }
            }
            if j.t > 1.7 {
                j.load.popLast()?.removeFromParentNode()
                let c = Thing.node(.crate)
                c.simdPosition = V3(0, 1.055, 0.375) * p.fig.tall
                p.fig.node.addChildNode(c)
                p.fig.scan?.clasp = [.parcel, .parcel]
                for h in 0..<2 { p.fig.reach(h, V3((h == 0 ? 0.200 : -0.200) * k, 1.055 - 0.136 * k, 0.365)) }
                m.pace = 1.12
                var way: [V2] = [j.kerb]
                way += trail(j.w, j.a0, j.a1)
                way += [D.p + D.out * 1.50, D.p + D.out * 0.25, D.p - D.out * D.deep]
                if let stop = D.browse { way.append(stop) }
                go(m, p, way, headingOf(-D.out))
                j.step = 2
            }
        case 2:
            if dist(p.pos, D.p) < 1.7 { g.life.doors.hold(j.door, 0.5) }
            if m.arrived {
                p.fig.clear()
                p.fig.node.isHidden = !D.real
                j.step = 3
                j.t = 0
            }
        case 3:
            if j.t > 6 {
                if j.t - dt <= 6 { g.life.doors.hold(j.door, D.real ? 1.2 + D.deep : 1.5) }
                if j.t > 6.6 {
                    p.fig.node.isHidden = false
                    m.pace = 1.36
                    var way: [V2] = [D.p + D.out * 1.50]
                    if D.browse != nil { way.insert(D.p - D.out * D.deep, at: 0) }
                    way += trail(j.w, j.a1, j.a0)
                    way += [j.kerb, j.rear]
                    go(m, p, way, fw)
                    j.step = 4
                }
            }
        case 4:
            if dist(p.pos, D.p) < 1.3 { g.life.doors.hold(j.door, 0.4) }
            if m.arrived {
                j.left -= 1
                j.t = 0
                j.step = j.left > 0 && g.life.trades(j.door, 0.7) ? 1 : 5
            }
        case 5:
            j.open = max(0, j.open - dt * 0.9)
            swing(j)
            p.fig.scan?.clasp[1] = .sill
            p.fig.reach(1, j.open > 0.3 ? V3(-0.25, 1.25, 0.45) * k : nil)
            if j.open <= 0 {
                p.fig.reach(1, nil)
                if j.parked {
                    m.own = false
                    g.life.land(p, m)
                    j.done = true
                } else {
                    j.step = 6
                    go(
                        m, p,
                        [
                            j.v.pos - j.v.fwd * (j.v.hl + 0.5) - perp(j.v.fwd) * (j.v.hw + 0.45),
                            j.v.pos + j.v.fwd * 0.55 - perp(j.v.fwd) * (j.v.hw + 0.45)
                        ], fw)
                }
            }
        case 6:
            if m.arrived {
                j.step = 7
                m.car = j.v
                p.fig.scene = "sit"
                m.ease = (p.pos, p.heading, j.v.pos + j.v.fwd * 0.57 - perp(j.v.fwd) * 0.44, j.v.heading, 0, 1.2)
                m.mode = .ease
                m.done = { [unowned self] p in
                    j.done = true
                    j.v.away = false
                    self.g.removePed(p)
                }
            }
        default: break
        }
    }

    // MARK: vehicles that stop in the road
    private var calls: [Int: (Float, Vehicle)] = [:]  // seconds since it stopped, and who stopped
    /// a vehicle has come to a halt where it meant to
    func arrive(_ v: Vehicle, _ k: Cruise) {
        calls[v.id] = (0, v)
        if v.kind == .van {
            if let s = plan(v.pos, v.fwd, v) { begin(v, s, parked: false) }
            return
        }
        let r = perp(v.fwd)
        if v.kind == .taxi {
            let q = v.pos - v.fwd * 0.55, out = q + r * (v.hw + 0.50)
            guard let s = side(out + r * 2), let kb = kerb(s), gap(out, kb, but: v) else { return }
            let p = g.spawnPed(.civ, q + r * 0.40, v.heading)
            guard let m = g.life.adopt(p, any: true, empty: true) else {
                g.removePed(p)
                return
            }
            p.fig.scene = "sit"
            m.own = true
            m.thru = true
            m.legs = []
            m.mode = .post
            m.face = v.heading
            m.pause = 0
            m.car = v
            m.lapse = nil
            exits.append((p, 3.2, q + r * 0.40, out, [kb], s, headingOf(r) - 0.6, v, -1))
            return
        }
        // the bus: those who get off come out of the middle door, those who wait get in at the front
        guard v.kind == .bus else { return }
        let h = halts.first { $0.edge == k.leg.edge && $0.from == k.leg.from }
        if h == nil { return }
        doors(v)
        wings[v.id]?.open = true
        let mid = v.pos + v.fwd * BusCar.doors[1].mid, out = mid + r * (v.hw + 0.55)
        if let s = side(out + r * 1.5), let kb = kerb(s) {
            for i in 0..<(1 + rng.i(3)) {
                let p = g.spawnPed(.civ, mid + r * 0.2, headingOf(r))
                guard let m = g.life.adopt(p, any: true, empty: true) else {
                    g.removePed(p)
                    continue
                }
                m.own = true
                m.thru = true
                m.legs = []
                m.mode = .post
                m.face = headingOf(r)
                m.car = v
                p.fig.node.isHidden = true
                exits.append((p, 1.4 + Float(i) * 1.25, mid + r * 0.2, out, [kb], s, headingOf(r), v, i))
            }
        }
        var i = 0
        let inn = v.pos + v.fwd * BusCar.doors[0].mid, near = inn + r * (v.hw + 0.6)
        for p in g.peds {
            guard let m = p.mind, m.errand == .bus, !m.own, m.mode == .rest || m.mode == .legs && dist(p.pos, m.goal) < 7, p.state == .walk,
                dist(p.pos, inn) < 26
            else { continue }
            p.fig.clear()
            m.scene = nil
            p.fig.hold(nil)
            m.own = true
            m.car = v
            m.errand = .none
            m.legs = [near, inn]
            m.then = .act
            m.halts = false
            m.thru = true
            m.mode = .legs
            m.turnTo = p.heading
            m.pause = 1.6 + Float(i) * 1.3
            m.done = { [unowned self] p in
                self.g.life.did["got on the bus", default: 0] += 1
                self.g.removePed(p)
            }
            i += 1
        }
        board[v.id] = 2 + Float(i) * 1.6
    }
    /// a bus and its two doors on the right: leaves that swing out a little and slide along the side
    final class Wings {
        let v: Vehicle
        var leaves: [(Node, Float)] = [], bays: [Node] = [], k: Float = 0, open = false, cut = false
        init(_ v: Vehicle) { self.v = v }
    }
    private(set) var wings: [Int: Wings] = [:]
    private func doors(_ v: Vehicle) {
        if wings[v.id] != nil { return }
        let W = Wings(v)
        wings[v.id] = W
        for door in BusCar.doors.prefix(2) {
            let n = Node()
            n.simdPosition = V3(-v.hw - 0.016, BusCar.doorY.0, door.mid)
            n.simdOrientation = simd_quatf(angle: -.pi / 2, axis: V3(0, 1, 0))
            n.simdScale = V3((door.b - door.a) / 1.08, (BusCar.doorY.1 - BusCar.doorY.0) / 2, 1)
            let d = Thing.node(.bay)
            d.castsShadow = false
            n.addChildNode(d)
            W.bays.append(d)
            for s in [Float(-1), 1] {
                let l = Thing.node(.wing)
                l.tint = v.shell.tint
                l.castsShadow = false
                n.addChildNode(l)
                W.leaves.append((l, s))
            }
            v.shell.addChildNode(n)
        }
        slide(W)
    }
    private func slide(_ W: Wings) {
        W.v.node.unpark()
        let a = smooth(0, 0.35, W.k), b = smooth(0.2, 1, W.k)
        for (n, s) in W.leaves {
            n.parent?.isHidden = W.k == 0 || W.v.dead
            n.simdPosition = V3(s * (0.266 + 0.50 * b), 0.02, 0.020 + 0.060 * a)
        }
    }
    private(set) var exits: [(Ped, Float, V2, V2, [V2], (Way, Float, Float), Float, Vehicle, Int)] = [], board: [Int: Float] = [:]
    /// tall people, hair and hats: sits so deep that nothing comes through the roof of the taxi, and bends down under the edge over the door before getting out in t seconds
    private func duck(_ p: Ped, _ v: Vehicle, _ t: Float) {
        guard let b = p.fig.scan else { return }
        p.sink = clampf(p.y + b.crown * max(b.node.simdScale.x, 0.1) - v.y - 1.355 + 0.09 * smooth(0.6, 0.05, t), 0.004, 0.8)
    }
    /// may it drive on?
    func finished(_ v: Vehicle) -> Bool {
        guard let c = calls[v.id] else { return true }
        if v.kind == .van { return !v.away && (!jobs.contains { $0.v === v } && c.0 > 6 || c.0 > 170) }
        if exits.contains(where: { $0.7 === v }) { return c.0 > 40 }
        let t = v.kind == .taxi ? 6.5 : max(10, (board[v.id] ?? 0) + 5)
        if v.kind == .bus && c.0 > t - 1.3 { wings[v.id]?.open = false }
        return c.0 > t
    }
    func leave(_ v: Vehicle) {
        calls[v.id] = nil
        board[v.id] = nil
        wings[v.id]?.open = false
        for p in g.peds where p.mind?.car === v {
            if let m = p.mind {
                m.pause = 0
                g.life.land(p, m)
            }
        }
    }

    // MARK: the bus stop
    struct Halt { let edge: Int, from: Int, x: Float, off: Float, p: V2, d: V2 }
    private(set) var halts: [Halt] = []
    /// somebody is nearly always waiting for the bus: of those who come along, one or two have that in mind
    private func gather() {
        guard let h = halts.filter({ dist($0.p, g.player.pos) < 140 }).min(by: { dist($0.p, g.player.pos) < dist($1.p, g.player.pos) }),
            g.sky.hour > 5.5 || g.sky.hour < 1, rng.chance(0.25)
        else { return }
        let n = g.peds.reduce(0) { $0 + ($1.mind?.errand == .bus ? 1 : 0) }, night = g.sky.hour > 21 || g.sky.hour < 7
        if n >= (night ? 1 : 3) { return }
        for p in g.peds where p.state == .walk && dist(p.pos, h.p) < 90 {
            guard let m = p.mind, m.mode == .way, m.errand == .none, m.friend == nil, !m.led, !m.own, m.lapse == nil, m.link == nil,
                let w = m.way, let q = queue(w, m)
            else { continue }
            m.errand = .bus
            m.goalA = q.0
            m.goal = q.1
            m.face = q.2
            m.rest = rng.r(120, 260)
            m.part = rng.i(3)
            return
        }
    }
    /// a free place to wait at the stop, for somebody on this pavement
    func queue(_ w: Way, _ m: Mind) -> (Float, V2, Float)? {
        for h in halts {
            guard let (a, _) = w.project(h.p), dist(w.at(a, 0), h.p) < 7 else { continue }
            let d = w.gap(m.a, a) * m.dir
            if d < 4 || d > 130 { continue }
            let n = g.peds.reduce(0) { $0 + ($1.mind?.errand == .bus ? 1 : 0) }
            if n > 4 { return nil }
            let r = perp(h.d)
            for i in 0..<7 {
                let q = h.p - h.d * (0.8 + Float(i) * 0.85) + r * (0.35 + 0.35 * Float((i * 5) % 3))
                if g.city.resolve(q, 0.28) == nil
                    && !g.peds.contains(where: { dist($0.pos, q) < 0.6 || $0.mind?.errand == .bus && dist($0.mind!.goal, q) < 0.6 }),
                    let (b, _) = w.project(q)
                {
                    return (b, q, headingOf(-r + h.d * -0.35))
                }
            }
        }
        return nil
    }

    /// for the tests: what is going on at the kerb, and why nothing is
    func tell() -> String {
        var why: [String: Int] = [:]
        for v in g.vehicles where v.kind == .van && !v.awake && v.slot != nil && dist(v.pos, g.player.pos) < 85 {
            let rear = v.pos - v.fwd * (v.hl + 0.75), n: String
            if v.served {
                n = "served"
            } else if let s = side(rear) {
                if let k = kerb(s) {
                    n =
                        dist(k, rear) >= 5.5
                        ? "far from the kerb" : (!gap(rear, k, but: v) ? "no gap" : (plan(v.pos, v.fwd, v) == nil ? "no door" : "possible"))
                } else {
                    n = "no kerb"
                }
            } else {
                n = "no pavement"
            }
            why[n, default: 0] += 1
        }
        let bus = g.vehicles.filter { $0.kind == .bus && $0.awake }.map {
            String(format: "s %.0f n %.0f%@", Street.s($0.pos), Street.n($0.pos), $0.driver?.cruise?.stop != nil ? " to stop" : "")
        }.joined(separator: ", ")
        return
            "jobs \(jobs.count), parked vans \(why.map { "\($0.key) \($0.value)" }.joined(separator: ", ")); called \(calls.count), stops \(halts.count), buses \(bus.isEmpty ? "none" : bus), waiting \(g.peds.filter { $0.mind?.errand == .bus }.count)"
    }
    func step(_ dt: Float) {
        for (i, c) in calls {
            if c.1.node.parent == nil || c.1.dead || c.1 === g.player.vehicle || (c.1.driver?.cruise?.stopped ?? 0) <= 0 {
                leave(c.1)
            } else {
                calls[i] = (c.0 + dt, c.1)
            }
        }
        for v in g.vehicles where v.kind == .bus && v.awake && wings[v.id] == nil { doors(v) }
        for (i, w) in wings {
            if w.v.node.parent == nil {
                wings[i] = nil
                continue
            }
            // at the front there is one door only: while one on hinges is open there the leaves wait, and where they are open already the player goes in between them, through the real opening instead of the painted one
            let hers = g.doors.first { $0.v === w.v }, cut = hers?.wings != nil,
                to: Float = !w.v.dead && (cut ? w.open || hers!.want > 0 : w.open && hers == nil) ? 1 : 0
            if w.cut != cut {
                w.cut = cut
                w.bays[0].isHidden = cut
            }
            if w.k != to {
                if w.open && !w.v.dead && w.k == 0 && dt > 0 { g.audio.scene?.play(.busdoor, 0, w.v.pos + perp(w.v.fwd) * 1.2, 66) }
                w.k = to > w.k ? min(1, w.k + dt / 1.1) : max(0, w.k - dt / 1.1)
                slide(w)
            }
        }
        beat -= dt
        if beat < 0 || g.fresh {
            beat = 0.5
            gather()
            relieve()
            if jobs.filter({ $0.parked }).count < 2 && g.sky.hour > 6.5 && g.sky.hour < 18.5 {
                for v in g.vehicles where v.kind == .van && !v.awake && v.slot != nil && !v.served && dist(v.pos, g.player.pos) < 85 {
                    if dist(v.pos, g.player.pos) < 9 { continue }
                    if let s = plan(v.pos, v.fwd, v) {
                        let D = g.city.doors[s.3]
                        if D.real && g.time >= opened + 1.5 && g.seen(D.p + D.out * 0.25, 1) { continue }
                        v.served = true
                        begin(v, s, parked: true)
                        break
                    }
                    v.served = true
                }
            }
        }
        for j in jobs {
            work(j, dt)
            if j.done || j.v.node.parent == nil {
                j.back.removeFromParentNode()
                if j.who.removed || j.v.node.parent == nil || g.player.vehicle === j.v { j.v.away = false }
                if j.parked || j.v.node.parent == nil, !j.who.removed, let m = j.who.mind, m.own {
                    m.own = false
                    j.who.fig.clear()
                    g.life.land(j.who, m)
                }
                jobs.removeAll { $0 === j }
            }
        }
        for (i, x) in exits.enumerated().reversed() {
            exits[i].1 -= dt
            let (p, t, a, b, to, s, h, v, n) = x
            guard !p.removed, p.state == .walk, let m = p.mind, m.car === v else {
                exits.remove(at: i)
                continue
            }
            if n < 0 { duck(p, v, m.alarmed ? 0 : t - dt) }
            if t - dt > 0 && !m.alarmed { continue }
            exits.remove(at: i)
            p.fig.node.isHidden = false
            func off(_ p: Ped) {
                guard let m = p.mind else { return }
                p.outside()
                if m.alarmed {
                    self.g.life.startle(p, p.threat, p.fear)
                    return
                }
                m.legs = to + [s.0.at(s.1, 0)]
                m.then = .act
                m.halts = false
                m.mode = .legs
                m.turnTo = p.heading
                m.done = { [unowned self] p in
                    guard let m = p.mind else { return }
                    m.own = false
                    m.thru = false
                    m.way = s.0
                    if self.g.rain > 0.12 { m.wetAt = self.rng.r(0.4, 2.5) }
                    m.dir = self.rng.chance(0.5) ? 1 : -1
                    self.g.life.land(p, m)
                }
            }
            // out of a taxi: sitting until past the door, and only there somebody stands up
            if n < 0 {
                let r = perp(v.fwd), c = v.pos - v.fwd * 0.55 + r * (v.hw + 0.30)
                m.ease = (a, v.heading, c, headingOf(r), 0, 0.75)
                m.mode = .ease
                m.done = { p in
                    guard let m = p.mind else { return }
                    if m.alarmed {
                        off(p)
                        return
                    }
                    p.fig.scene = nil
                    m.ease = (c, headingOf(r), b, h, 0, 1.1)
                    m.mode = .ease
                    m.done = { p in off(p) }
                }
            } else {
                m.legs = [b]
                m.then = .act
                m.halts = false
                m.mode = .legs
                m.turnTo = p.heading
                m.done = off
            }
        }
    }
}

import Foundation
import simd
import QuartzCore

/// What a passer-by has in mind: where they are going, on which pavement, how fast, and what they stop for.
final class Mind {
    var town: TownRoute?
    enum Mode { case way, legs, wait, rest, ease, post }
    enum Then { case join, kerb, wait, rest, act }
    enum Errand { case none, window, phone, smoke, pause, stall, door, seat, watch, bus, shelter }
    var mode = Mode.way, way: Way! = nil, a: Float = 0, u: Float = 0, du: Float = 0, dir: Float = 1, taste: Float = 0, pace: Float = 1.35,
        v: Float = 0, want: Float = 0, wantV: Float = 1, off = V2(0, 0), press = V2(0, 0), go = V2(0, 0), vel = V2(0, 0), course = V2(0, 1)
    var car: Vehicle?, alarmed = false
    var legs: [V2] = [], then = Then.join, turnTo: Float = 0, think: Float = 0, delay: Float = -1, stuck: Float = 0
    var link: Link? = nil, end = 0, slot = -1, seen: [Int] = [], across = false
    /// own: looked after by somebody else (a café, a delivery); thru: walks through doors and between tables; lapse: tidies up when plans change
    var lit = false, own = false, thru = false, halts = false, arrived = false, pause: Float = 0, route: [V2] = [],
        begin: (() -> Void)? = nil, done: ((Ped) -> Void)? = nil, lapse: (() -> Void)? = nil,
        ease: (V2, Float, V2, Float, Float, Float) = (.zero, 0, .zero, 0, 0, 1), door = -1, led = false
    var errand = Errand.none, goal = V2(0, 0), goalA: Float = 0, face: Float = 0, rest: Float = 0, scene: String? = nil
    weak var friend: Ped? = nil
    var close = false, side: Float = 1, apart: Float = 0.64, hidden: Float = 0, bumped: Float = 0, glance: Float = 0, cross: Float = 0,
        grump: Float = 0, crush: Float = 0, lost: Float = 0, part = 0
    /// where they are going; the umbrella; when they notice that the weather has changed
    var trip: Trip? = nil, idle: Float = 0, brolly: Life.Brolly? = nil, wetAt: Float = -1, hurry = false
}

/// Everyday life on the pavements: fills the streets, and moves everybody who has nothing worse to do.
final class Life {
    static let active = !Town.wanted && ProcessInfo.processInfo.environment["LIFE"] != "old"
    unowned let g: Game
    let on = Life.active
    var district: Bool { City.town?.walk != nil }
    lazy var streets = TownRoutine(self)
    private var neighbours: [(V2, V2, Float)] = [], nearby: [(V2, V2)] = []
    private(set) var ways: [Int: Way] = [:]
    private var asked = Set<Int>(), ready: [Way] = []
    private let lock = NSLock(), work = DispatchQueue(label: "pavements", qos: .utility)
    private(set) lazy var doors = Doorways(g)
    private(set) lazy var cafes = Cafes(g)
    private(set) lazy var errands = Errands(g)
    private(set) lazy var riders = Cyclists(g)
    var waiters: [Look] = []
    let links: [Link]
    private var beat = 0, frame = 0, wants: [Int: (Float, Way)] = [:]
    var rng: RNG {
        get { g.rng }
        set { g.rng = newValue }
    }
    var net: Net? = nil, order: [Way] = [], raining = false, roofs: [Int: [V2]]? = nil
    init(_ g: Game) {
        self.g = g
        links = City.town == nil ? Link.all(g.city) : []
    }

    // MARK: pavements
    /// has the pavements near the player measured, off the main thread unless the player has just arrived there
    func survey(_ now: Bool) {
        // the bus stops put posts into the town: that has to be over before other threads begin to read it
        if asked.isEmpty {
            _ = errands
            g.city.sealed = true
        }
        lock.lock()
        let done = ready
        ready = []
        lock.unlock()
        for w in done { take(w) }
        if !done.isEmpty || now { net = nil }
        if beat % 5 == 0 || now || order.isEmpty { order = g.nearBlocks.compactMap { ways[$0] } }
        let miss = g.nearBlocks.filter { !asked.contains($0) }
        if miss.isEmpty { return }
        asked.formUnion(miss)
        let c = g.city
        if now {
            var out = [Way?](repeating: nil, count: miss.count)
            out.withUnsafeMutableBufferPointer { b in
                let q = UncheckedBox(b)
                DispatchQueue.concurrentPerform(iterations: miss.count) { q.v[$0] = Way(c, miss[$0]) }
            }
            for w in out { if let w { take(w) } }
        } else {
            for i in miss {
                work.async { [weak self] in
                    if let w = Way(c, i), let s = self {
                        s.lock.lock()
                        s.ready.append(w)
                        s.lock.unlock()
                    }
                }
            }
        }
    }
    private func take(_ w: Way) {
        let c = g.city.blocks[w.block], r = c.curb.reduce(Float(0)) { max($0, dist($1, c.center)) } + 4
        for l in links {
            for e in 0..<2 where l.ways[e] == nil && dist(l.kerb(e), c.center) < r {
                if let (a, u) = w.project(l.kerb(e)), abs(u - w.kerb[Int(a) % w.N]) < 3.2 {
                    l.ways[e] = (w.block, a)
                    net = nil
                    w.gates.append(Way.Gate(a: a, link: l, end: e))
                }
            }
        }
        ways[w.block] = w
    }

    /// can the player look at this place, whichever way the camera turns?
    func line(_ p: V2) -> Bool { g.city.raycast(g.player.pos, p, any: true) >= 0.995 }
    /// should something that stands here be put down now? Near ones always, far ones along the streets one can look into, and only where nobody watches or from very far
    func stands(_ p: V2, _ d: Float, _ i: Int, _ far: Float, _ open: Float) -> Bool {
        if d > far { return false }
        if !g.arrived && d > open && len(g.player.velocity) < 6 && (i &+ beat) % 5 != 0 { return false }
        if d > open && !line(p) { return false }
        return g.arrived || d > open || !g.seen(p, 0.6)
    }

    // MARK: who is near whom
    private var heads = [Int32](repeating: -1, count: 2048), next: [Int32] = [], list: [Ped] = []
    @inline(__always) private func slot(_ x: Int, _ y: Int) -> Int { (x &* 73856093 ^ y &* 19349663) & 2047 }
    func sort() {
        list = g.peds
        for i in heads.indices { heads[i] = -1 }
        if next.count < list.count { next = [Int32](repeating: -1, count: max(128, list.count)) }
        for (i, p) in list.enumerated() where !p.removed {
            let k = slot(Int(floor(p.pos.x / 4)), Int(floor(p.pos.y / 4)))
            next[i] = heads[k]
            heads[k] = Int32(i)
        }
    }
    @inline(__always) func near(_ q: V2, _ r: Float, _ f: (Ped) -> Void) {
        let x0 = Int(floor((q.x - r) / 4)), x1 = Int(floor((q.x + r) / 4)), y0 = Int(floor((q.y - r) / 4)), y1 = Int(floor((q.y + r) / 4)),
            r2 = r * r
        for x in x0...x1 {
            for y in y0...y1 {
                var i = heads[slot(x, y)]
                while i >= 0 {
                    let p = list[Int(i)]
                    if !p.removed && Int(floor(p.pos.x / 4)) == x && Int(floor(p.pos.y / 4)) == y && simd_distance_squared(p.pos, q) < r2 {
                        f(p)
                    }
                    i = next[Int(i)]
                }
            }
        }
    }

    // MARK: rhythm of the day
    /// people on a metre of one pavement of a large street
    static func crowd(_ hour: Float, _ rain: Float) -> Float {
        let t: [(Float, Float)] = [
            (0, 0.07), (3, 0.03), (6, 0.05), (7, 0.10), (8.5, 0.22), (11, 0.18), (13, 0.28), (16, 0.20), (19, 0.24), (21, 0.17), (23, 0.10),
            (24, 0.07)
        ]
        var k = 0
        while k < t.count - 2 && hour > t[k + 1].0 { k += 1 }
        return mix(t[k].1, t[k + 1].1, clampf((hour - t[k].0) / (t[k + 1].0 - t[k].0), 0, 1)) * (1 - 0.4 * clampf(rain * 1.6, 0, 1))
    }
    static let most = 110

    /// brings people in and lets them go, always where nobody sees it
    func fill(_ c: V2) {
        beat += 1
        survey(g.fresh)
        sort()
        let hour = g.sky.hour, dens = Life.crowd(hour, g.rain)
        if beat % 5 == 1 || g.fresh {
            wants.removeAll(keepingCapacity: true)
            for b in g.nearBlocks {
                guard let w = ways[b] else { continue }
                var s: Float = 0
                for i in stride(from: 0, to: w.N, by: 4) {
                    let d = dist(w.p[i], c)
                    if d < 160 { s += 4 * w.busy[i] * (d < 55 ? 1 : (line(w.p[i]) ? (d < 115 ? 1 : 0.6) : (d < 100 ? 0.34 : 0.16))) }
                }
                if s > 0 { wants[b] = (s * w.step * dens, w) }
            }
            let all = wants.values.reduce(0) { $0 + $1.0 }
            if all > Float(Life.most) {
                let k = Float(Life.most) / all
                for b in wants.keys { wants[b]!.0 *= k }
            }
        }
        var have: [Int: Float] = [:], total = 0
        for p in g.peds where p.role == .civ && !p.mission && p.spot < 0 && !(p.mind?.own ?? false) {
            let d = dist(p.pos, c), seen = d < 178 && g.seen(p.pos, 1.2)
            let m = p.mind
            if let m { m.hidden = seen ? 0 : m.hidden + 0.1 }
            if d > 178 || (!seen && (d > 100 || (p.out && p.timer > 45)) && (m?.hidden ?? 9) > 2) {
                g.removePed(p)
                continue
            }
            if m?.friend == nil || p.state != .walk {
                let b = m?.way?.block ?? -1
                have[b, default: 0] += 1
                total += 1
            } else {
                have[m!.friend!.mind?.way?.block ?? -1, default: 0] += 1
                total += 1
            }
        }
        // too many: somebody unseen goes home
        if !g.fresh {
            for (b, n) in have where b >= 0 && n > (wants[b]?.0 ?? 0) * 1.3 + 2 {
                if let p = g.peds.first(where: {
                    !$0.removed && $0.role == .civ && !$0.mission && $0.spot < 0 && $0.mind?.way?.block == b && $0.mind!.hidden > 2
                        && $0.mind!.friend == nil && !$0.mind!.own && $0.mind!.lapse == nil && !$0.mind!.across && dist($0.pos, c) > 30
                }) {
                    for q in g.peds where q.mind?.friend === p { g.removePed(q) }
                    g.removePed(p)
                }
            }
        }
        // two of a kind close to each other: one of them turns into somebody else while nobody looks
        if !g.fresh && beat % 3 == 0 { unlike() }
        g.peds.removeAll { $0.removed }
        aftermath()
        weather(0.1)
        closing()
        uproar()
        // too few: somebody comes round a corner or from far away
        var tries = 0, made = 0
        if !g.fresh && total < Life.most, let w = wants.values.max(by: { $0.0 - (have[$0.1.block] ?? 0) < $1.0 - (have[$1.1.block] ?? 0) }),
            w.0 > have[w.1.block] ?? 0, rng.chance(0.35), Life.trade(hour), comeOut(w.1, c)
        {
            made = 1
            total += 1
        }
        let order = wants.map { ($0.key, $0.value.0 - (have[$0.key] ?? 0), $0.value.1) }.filter { $0.1 > 0.5 }.sorted { $0.1 > $1.1 }
        for (_, lack, w) in order where total < Life.most && made < (g.fresh ? 12 : 2) {
            let tot = w.busy.reduce(0, +)
            var left = g.fresh ? lack : 1
            for _ in 0..<(g.fresh ? 60 : 10) where left > 0.5 && tries < 400 {
                tries += 1
                var x = rng.f() * tot, i = 0
                while i < w.N - 1 && x > w.busy[i] {
                    x -= w.busy[i]
                    i += 1
                }
                let a = Float(i) + rng.f(), d = dist(w.at(a, 0), c)
                if d > 170 || d < 12 && !g.fresh || d < 3 { continue }
                let dir: Float = rng.chance(0.5) ? 1 : -1
                guard let r = w.room(a, rng.r(-2, 2), dir < 0, 2) else { continue }
                let u = r.1 - r.0 < 0.4 ? (r.0 + r.1) / 2 : rng.r(r.0, r.1), q = w.at(a, u)
                if !g.fresh && d < 160 && g.seen(q, 1.2) { continue }
                var free = true
                near(q, 1.6) { _ in free = false }
                if !free || made > 0 && g.peds.suffix(made + 2).contains(where: { dist($0.pos, q) < 1.6 }) { continue }
                let n = enter(w, a, u, dir)
                made += n
                total += n
                left -= Float(n)
            }
        }
    }
    /// somebody else goes on in place of this person, with the same thing in mind
    func become(_ p: Ped) {
        let m = p.mind!, q = g.spawnPed(.civ, p.pos, p.heading)
        if let b = m.brolly {
            q.fig.carry(b.hang, 1, .umbrella)
        } else if let z = p.fig.scan?.level[0].children.first {
            q.fig.carry(z, 0, .free)
        }
        q.speed = p.speed
        q.mind = m
        p.mind = nil
        for o in g.peds where o.mind?.friend === p { o.mind!.friend = q }
        if let l = m.link {
            if m.slot >= 0 && l.rows[m.end][m.slot] === p { l.rows[m.end][m.slot] = q }
            for i in l.on.indices where l.on[i] === p { l.on[i] = q }
        }
        g.removePed(p)
        if let b = m.brolly { hold(q, b) }
    }
    /// one, two or three people start walking here
    @discardableResult func enter(_ w: Way, _ a: Float, _ u: Float, _ dir: Float) -> Int {
        let p = g.spawnPed(.civ, w.at(a, u), headingOf(w.along(a) * dir)), m = start(p, w, a, u, dir)
        p.speed = m.pace
        m.v = m.pace
        var n = 1
        let roll = rng.f(), more = roll < 0.05 ? 2 : (roll < 0.27 ? 1 : 0)
        for k in 0..<more {
            let s: Float = k == 0 ? (rng.chance(0.5) ? 1 : -1) : 0, last = g.peds.last!,
                q = g.spawnPed(.civ, p.pos + perp(headingVec(p.heading)) * (s == 0 ? -(last.mind?.side ?? 1) : s) * 0.64, p.heading),
                f = start(q, w, a, u, dir)
            f.friend = p
            f.side = s == 0 ? -(last.mind?.side ?? 1) : s
            if more == 1, let a = p.fig.scan?.who, let b = q.fig.scan?.who, b.female || a.female && b.age > 0.5,
                (p.serial &* 37 &+ q.serial) % 100 < 45
            {
                f.close = true
                f.apart = 0.47
            }
            f.pace = m.pace
            q.speed = m.pace
            f.vel = headingVec(p.heading) * m.pace
            f.go = f.vel
            n += 1
        }
        if more > 0 {
            m.pace = min(m.pace, 1.32)
            m.led = true
            aim(m, group: more)
            if m.errand != .window && m.errand != .none { m.errand = .none }
        }
        return n
    }
    func start(_ p: Ped, _ w: Way, _ a: Float, _ u: Float, _ dir: Float, empty: Bool = false) -> Mind {
        let m = Mind()
        m.way = w
        m.a = w.wrap(a)
        m.u = u
        m.want = u
        m.dir = dir
        m.taste = (rng.r(-1, 1) + rng.r(-1, 1)) * 0.5
        m.think = rng.r(0, 0.1)
        pace(p, m)
        if g.rain > 0.15 { m.pace *= 1.13 }
        m.course = w.along(a) * dir
        p.mind = m
        plan(p, m)
        if empty { return m }
        if g.rain > 0.15 && m.errand != .shelter && rng.chance(0.62) { shield(p, open: true) } else if rng.chance(0.13) { shop(p) }
        return m
    }
    func pace(_ p: Ped, _ m: Mind) {
        let age = p.lookId >= 0 && p.lookId < Crowd.everyone.count ? Crowd.everyone[p.lookId].age : 0
        m.pace = age > 0.55 ? rng.r(0.88, 1.08) : clampf(1.36 + (rng.f() + rng.f() - 1) * 0.30, 1.04, 1.62)
    }
    /// what they came for: somewhere to go, and perhaps something to do on the way
    private func plan(_ p: Ped, _ m: Mind) {
        m.errand = .none
        aim(m)
        let r = rng.f()
        // caught in the rain: under the next awning until it eases off, or patience does
        if g.rain > 0.2 {
            if r < 0.16 { _ = seekCover(m) }
            return
        }
        pause(p, m, r)
    }
    /// a shop window, a message, a cigarette
    private func pause(_ p: Ped, _ m: Mind, _ r: Float) {
        if r < 0.07 {
            let c = m.way.panes.filter {
                let d = m.way.gap(m.a, $0.a) * m.dir
                return d > 6 && d < 70
            }
            if !c.isEmpty {
                let k = c[rng.i(c.count)]
                m.errand = .window
                m.goalA = k.a
                let t = perp(k.out) * rng.r(-0.9, 0.9)
                m.goal = k.p + k.out * rng.r(0.38, 0.62) + t
                m.face = headingOf(-k.out + perp(k.out) * rng.r(-0.35, 0.35))
                m.rest = rng.r(6, 19)
            }
        } else if r < 0.15 {
            let a = m.a + m.dir * rng.r(8, 60)
            if let q = m.way.room(a, 9, m.dir < 0, 1), let z = Optional(rng.chance(0.5)) {
                m.errand = r < 0.11 ? .phone : (r < 0.135 ? .smoke : .pause)
                m.goalA = m.way.wrap(a)
                let u = z ? q.1 : (m.way.room(a, -9, m.dir < 0, 1)?.0 ?? q.1)
                m.goal = m.way.at(a, u)
                m.face = headingOf(m.way.across(a) * (z ? -1 : 1)) + rng.r(-0.7, 0.7)
                m.rest = rng.r(9, 30)
            }
        }
        // not past the place they are going to
        if m.errand != .none, let t = m.trip {
            let b: Float? = t.via.first.flatMap { links[$0.0].ways[$0.1].map { $0.1 } } ?? (t.block == m.way.block ? t.a : nil)
            if let b {
                let d = m.way.gap(m.a, b) * m.dir
                if d > 0 && d < m.way.gap(m.a, m.goalA) * m.dir + 6 { m.errand = .none }
            }
        }
    }
    static func trade(_ h: Float) -> Bool { h > 7.8 && h < 20.5 }
    private func shop(_ p: Ped) { p.fig.carry(rng.chance(0.6) ? .bag : .bagWhite, 0) }
    /// somebody leaves a shop
    private(set) var visits: [(p: Ped, door: Int, way: Way, a: Float, t: Float)] = []
    /// somebody is in this small shop already, or on the way there
    func busy(_ k: Int) -> Bool {
        g.city.doors[k].real
            && (!trades(k) || visits.contains { $0.door == k } || errands.jobs.contains { $0.door == k }
                || g.peds.contains { !$0.removed && $0.mind?.door == k })
    }
    /// From the side one can see somebody through the glass even with the door out of the picture.
    func watched(_ D: Door, _ p: V2) -> Bool {
        let q = D.p + D.out * 0.25
        if g.seen(q, 1) { return true }
        let e = g.scene.cam.pos, v = V2(e.x, e.z) - p, d = simd_dot(v, D.out)
        return d > 0 && g.seen(p + v * clampf(simd_dot(q - p, D.out) / d, 0, 1), 1)
    }
    /// gone through a door. In a shop one can look into nobody vanishes: they have a look round and come out again
    func browse(_ p: Ped, _ k: (Float, Int)) {
        let D = g.city.doors[k.1]
        guard D.real, let m = p.mind, watched(D, p.pos) else {
            g.removePed(p)
            return
        }
        m.trip = nil
        m.own = true
        m.errand = .none
        m.door = -1
        m.mode = .post
        m.v = 0
        m.face = headingOf(-D.out) + rng.r(-0.8, 0.8)
        visits.append((p, k.1, m.way, k.0, rng.r(9, 26)))
    }
    func shopping(_ dt: Float) {
        for i in visits.indices.reversed() {
            visits[i].t -= dt
            let v = visits[i], D = g.city.doors[v.door]
            guard !v.p.removed, v.p.state == .walk, let m = v.p.mind, m.own else {
                visits.remove(at: i)
                continue
            }
            if D.deep < 1.1 { doors.hold(v.door, 0.3) }
            if v.t > 0 {
                if Int(v.t / 5) != Int((v.t + dt) / 5) { m.face = headingOf(-D.out) + rng.r(-1.3, 1.3) }
                continue
            }
            if !watched(D, v.p.pos) {
                visits.remove(at: i)
                g.removePed(v.p)
                continue
            }
            var free = true
            near(D.p + D.out * 0.6, 1.0) { _ in free = false }
            guard free, let r = v.way.room(v.a + m.dir * 1.8, -1.5, m.dir < 0) else {
                visits[i].t = 1.5
                continue
            }
            visits.remove(at: i)
            m.own = false
            if !D.cafe && rng.chance(0.5) { shop(v.p) }
            m.thru = true
            m.halts = false
            m.way = v.way
            m.legs = [D.p + D.out * 0.30, D.p + D.out * 1.50, v.way.at(v.a + m.dir * 1.8, clampf(-1.2, r.0, r.1))]
            if D.browse != nil { m.legs.insert(D.p - D.out * D.deep, at: 0) }
            m.then = .join
            m.mode = .legs
            m.turnTo = v.p.heading
            m.door = v.door
            m.pause = 0.4
        }
    }
    func within(_ c: V2) -> [Door] {
        g.city.doors.filter { d in
            if !d.real || dist(d.p, c) > 45 { return false }
            var some = false
            near(d.p - d.out * d.deep, 1.3) { if !g.indoors($0.spot) && !$0.fig.node.isHidden { some = true } }
            return some
        }
    }
    /// a visitor in a shop takes the same light as those who are always there: the shop's own lamp close by, a glow further off (see `Game.tend`)
    static func room(_ pos: V2, _ rooms: [Parlour], _ eye: V3) -> (glow: Float, seed: Float, shelter: Float) {
        for r in rooms {
            let q = pos - r.p, z = simd_dot(q, r.out)
            if z < 0 && z > -r.d && abs(simd_dot(q, r.t)) < r.half {
                let k = smooth(0, 0.7, -z)
                return (Game.glow(dist(V2(eye.x, eye.z), r.p)) * k, r.seed, k)
            }
        }
        return (0, 0, 0)
    }
    func shine(_ p: Ped) {
        let r = Life.room(p.pos, g.city.rooms, g.camPos), c = p.fig.skin
        if p.spot < 0 {
            c.shelter = p.mind?.car?.contains(p.pos) == true || (p.mind?.errand == .shelter && p.mind?.mode == .rest) ? 1 : r.shelter
        }
        if r.glow > 0 || p.lit {
            p.lit = r.glow > 0
            c.glow = r.glow
            c.shop = r.seed
        }
    }
    func canComeOut(_ i: Int) -> Bool {
        let D = g.city.doors[i]
        if D.real && (busy(i) || watched(D, D.p - D.out * D.deep)) { return false }
        var free = true
        near(D.p + D.out * 0.6, 1.7) { _ in free = false }
        return free
    }
    private func comeOut(_ w: Way, _ c: V2) -> Bool {
        let f = w.doors.filter {
            let d = dist(g.city.doors[$0.1].p, c)
            return d > 5 && d < 110
        }
        if f.isEmpty { return false }
        let k = f[rng.i(f.count)], D = g.city.doors[k.1]
        if !canComeOut(k.1) { return false }
        let dir: Float = rng.chance(0.5) ? 1 : -1
        guard let r = w.room(k.0 + dir * 1.8, -1.5, dir < 0) else { return false }
        let p = g.spawnPed(.civ, D.p - D.out * (D.real ? D.deep : 0.75), headingOf(D.out)), m = start(p, w, k.0, r.0, dir)
        if rng.chance(0.4) { shop(p) }
        if m.trip?.ref == k.1 && m.trip?.kind == .door { aim(m, but: k.1) }
        m.thru = true
        m.legs = [D.p + D.out * 1.50, w.at(k.0 + dir * 1.8, clampf(-1.2, r.0, r.1))]
        m.then = .join
        m.mode = .legs
        m.turnTo = p.heading
        m.door = k.1
        m.pause = 0.55
        doors.hold(k.1, 1.6)
        return true
    }
    /// shortly before a shop shuts its last visitors go
    func closing() { for i in visits.indices where visits[i].t > 0 && !trades(visits[i].door, 0.12) { visits[i].t = 0 } }
    func forget(_ p: Ped) {
        guard let m = p.mind else { return }
        m.car = nil
        m.lapse?()
        m.lapse = nil
        p.fig.clear()
        if let l = m.link {
            if m.slot >= 0 && l.rows[m.end][m.slot] === p { l.rows[m.end][m.slot] = nil }
            l.on.removeAll { $0 === p }
        }
        if m.scene != nil {
            p.fig.scene = nil
            p.fig.hold(nil)
        }
        p.mind = nil
        for q in g.peds where q.mind?.friend === p {
            q.mind!.friend = nil
            q.mind!.off = V2(0, 0)
            land(q, q.mind!)
        }
    }

    // MARK: one step
    func walk(_ p: Ped, _ dt: Float) -> Pose {
        guard let m = p.mind ?? adopt(p) else {
            p.speed = damp(p.speed, 0, 6, dt)
            return .idle(g.time + Float(p.lookId))
        }
        let old = p.pos
        m.think -= dt
        m.glance -= dt
        m.bumped = max(0, m.bumped - dt)
        if let f = m.friend, !f.removed, let fm = f.mind {
            follow(p, m, f, fm, dt)
        } else {
            if m.friend != nil {
                m.friend = nil
                land(p, m)
            }
            if m.grump > 0 {
                sulk(p, m, dt)
            } else {
                switch m.mode {
                case .way:
                    if let route = m.town {
                        streets.walk(p, m, route, dt)
                        break
                    }
                    if m.think <= 0 {
                        let e = Visage.eye, far = simd_distance_squared(p.pos, V2(e.x, e.z)) > 2700
                        m.think += far ? 0.2 : 0.1
                        if m.think < 0 { m.think = 0.1 }
                        decide(p, m)
                    }
                    if m.mode == .way { glide(p, m, m.way!, dt) }
                case .legs: legs(p, m, dt)
                case .wait: wait(p, m, dt)
                case .rest: rest(p, m, dt)
                case .post:
                    m.v = 0
                    turn(p, m.face, 2.2, dt)
                case .ease:
                    m.v = 0
                    m.ease.4 = min(1, m.ease.4 + dt / m.ease.5)
                    let k = smooth(0, 1, m.ease.4), e = m.ease
                    p.pos = mix2(e.0, e.2, k)
                    p.heading = e.1 + wrapPi(e.3 - e.1) * k
                    if e.4 >= 1 {
                        let f = m.done
                        m.done = nil
                        f?(p)
                        if p.mind == nil || p.removed {
                            p.speed = 0
                            return .idle(g.time)
                        }
                    }
                }
            }
        }
        if m.town != nil && p.removed { return .idle(g.time) }
        // whoever is pushed gives way, never the other way round
        if g.player.vehicle == nil && !g.player.gone {
            let d = p.pos - g.player.pos, l = len(d)
            if l < 0.56 && l > 0.001 {
                shift(p, m, d / l * min(0.56 - l, 0.25))
                if len(g.player.velocity) > 1.2 {
                    if m.bumped < 0.9 {
                        let k = min(len(g.player.velocity) / 3.5, 1.5)
                        p.fig.scan?.motion?.shove(d / l * k)
                        g.player.fig.scan?.motion?.shove(d / l * (-0.7 * k))
                    }
                    m.bumped = 1.2
                    if g.time > m.cross && m.mode == .way {
                        m.cross = g.time + 8
                        m.grump = 2.1
                        if d2(p) { g.audio.scene?.grumble(p) }
                    }
                }
            }
        }
        if simd_length_squared(m.press) > 1e-6 { shift(p, m, m.press * dt) }
        if m.town != nil {
            g.bins.around(p.pos, 1) { b in
                let gap = dist(p.pos, b.p), room = b.radius + 0.25
                if gap < room && abs(p.y - b.y) < 1.5 {
                    shift(p, m, norm(p.pos - b.p) * min(room - gap, dt * 2))
                }
            }
        }
        if let route = m.town {
            streets.keep(p, m, route, old, dt)
        } else if m.mode != .way && m.mode != .ease && !m.thru || m.friend != nil, let r = g.city.resolve(p.pos, 0.26) {
            let d = r.0 - p.pos, l = len(d)
            p.pos += l > 0.025 && l < 1.6 ? d * (0.025 / l) : d
        }
        m.vel = (p.pos - old) / max(dt, 1e-4)
        let v = min(len(m.vel), 3)
        p.speed = damp(p.speed, v, 12, dt)
        if p.speed < 0.12 && v < 0.05 { p.speed = 0 }
        p.fig.phase += dt * Pose.cadence(p.speed)
        if m.errand == .watch && m.part == 0 && m.mode == .rest { return .kneel }
        return p.speed > 0.2 && !(p.sink > 0 && p.fig.scene == "sit")
            ? .move(p.fig.phase, Pose.runs(p.speed), Pose.amp(p.speed)) : .idle(g.time + Float(p.lookId))
    }
    private func d2(_ p: Ped) -> Bool { p.serial % 3 == 0 }
    /// pushed about: stops, turns round and says what they think of it
    private func sulk(_ p: Ped, _ m: Mind, _ dt: Float) {
        m.grump -= dt
        m.v = 0
        turn(p, headingOf(g.player.pos - p.pos), 3.2, dt)
        p.fig.scan?.speaks = m.grump > 0.3
        if m.grump > 0.25 {
            if p.fig.scene == nil {
                p.fig.scene = "talk"
                m.scene = "talk"
            }
        } else if m.scene == "talk" {
            p.fig.scene = nil
            m.scene = nil
        }
        if m.grump <= 0 {
            p.fig.scan?.speaks = false
            m.think = 0
        }
    }
    func shift(_ p: Ped, _ m: Mind, _ d: V2) {
        if m.mode == .way && m.friend == nil && m.town == nil {
            let n = m.way.across(m.a)
            m.u += simd_dot(d, n)
            m.a = m.way.wrap(m.a + simd_dot(d, m.way.along(m.a)) / m.way.step)
        }
        p.pos += d
    }
    /// joins the pavement nearest to where somebody stands
    func adopt(_ p: Ped, any: Bool = false, empty: Bool = false) -> Mind? {
        if district { return streets.adopt(p) }
        var best: (Way, Float, Float)? = nil, bd: Float = 1e9
        for b in g.nearBlocks {
            guard let w = ways[b] else { continue }
            if dist(g.city.blocks[b].center, p.pos) > 160 { continue }
            if let (a, u) = w.project(p.pos) {
                let d = abs(u) + dist(w.at(a, u), p.pos)
                if d < bd {
                    bd = d
                    best = (w, a, u)
                }
            }
        }
        guard let (w, a, u) = best ?? (any ? ways.values.first.map { ($0, 0, 0) } : nil) else { return nil }
        let d: Float = simd_dot(w.along(a), headingVec(p.heading)) >= 0 ? 1 : -1, m = start(p, w, a, u, d, empty: empty)
        m.errand = .none
        if u > w.kerb[Int(a) % w.N] - 0.2 || w.tier(a, u, false) == 0 {
            let r = w.room(a, u, d < 0)
            m.legs = [w.at(a, r.map { u > $0.1 ? $0.1 - 0.2 : $0.0 + 0.2 } ?? 0)]
            m.then = .join
            m.mode = .legs
            m.turnTo = p.heading
        }
        return m
    }
    /// back on the pavement from wherever they are
    func land(_ p: Ped, _ m: Mind) {
        if m.car != nil {
            p.outside()
            m.own = false
        }
        m.thru = false
        m.halts = false
        m.door = -1
        m.route = []
        m.begin = nil
        m.done = nil
        m.lapse?()
        m.lapse = nil
        if m.own {
            m.mode = .post
            return
        }
        if let route = m.town {
            streets.rejoin(p, m, route)
            return
        }
        var w = m.way!
        if let l = m.link, let x = l.ways[1 - m.end], m.across, let z = ways[x.0] { w = z }
        // on the other side: go on in the direction they came for, or along whichever way they were heading
        if let (a, u) = w.project(p.pos) {
            let t = w.along(a), h = headingVec(p.heading)
            if w !== m.way {
                let k = abs(simd_dot(t, h)) > 0.55 ? simd_dot(t, h) : simd_dot(t, m.course) + rng.r(-0.45, 0.45)
                m.dir = k >= 0 ? 1 : -1
            } else if m.errand == .none && abs(simd_dot(t, h)) > 0.8 && m.mode == .legs && m.rest <= 0 {
                m.dir = simd_dot(t, h) >= 0 ? 1 : -1
            }
            m.way = w
            m.a = a
            m.u = u
            m.off = p.pos - w.at(a, u)
            m.want = u
            m.du = 0
            if m.errand == .none { head(m, turn: true) }
            m.course = t * m.dir
        }
        if let l = m.link {
            l.on.removeAll { $0 === p }
            if m.slot >= 0 && l.rows[m.end][m.slot] === p { l.rows[m.end][m.slot] = nil }
        }
        m.slot = -1
        m.link = nil
        m.across = false
        m.mode = .way
        m.v = min(p.speed, m.pace)
        m.think = 0
    }

    // MARK: along the pavement
    /// ten times a second: look a few metres ahead and choose where to walk and how fast
    private func decide(_ p: Ped, _ m: Mind) {
        let w = m.way!, back = m.dir < 0, t = w.along(m.a) * m.dir, n = w.across(m.a), right: Float = simd_dot(perp(t), n) > 0 ? 1 : -1
        guard let r = w.room(m.a + m.dir, m.u, back) else {
            about(p, m)
            return
        }
        // crossings and errands ahead
        if m.link == nil && m.errand == .none { pursue(p, m) }
        if let l = m.link {
            let d = w.gap(m.a, m.goalA) * m.dir, k = simd_dot(l.over(m.end), t) > 0.62 ? 1.0 : 2.4
            if Double(d) < k + 1.0 {
                toKerb(p, m, l)
                return
            }
        } else if m.errand != .none {
            let d = w.gap(m.a, m.goalA) * m.dir
            if d < 1.6 && d > -2 {
                m.legs = m.route.isEmpty ? [m.goal] : m.route
                m.then = m.route.isEmpty ? .rest : .act
                m.halts = m.errand == .seat
                if m.errand == .door { m.thru = true }
                m.mode = .legs
                m.turnTo = p.heading
                m.begin?()
                m.begin = nil
                return
            }
            if d < -2 && d > -40 {
                m.errand = .none
                m.door = -1
                if m.trip?.via.isEmpty ?? false { m.trip = nil }
                m.lapse?()
                m.lapse = nil
                m.begin = nil
                m.done = nil
                m.route = []
            }
        }
        steer(p, m, w, t, n, right, back, r)
    }

    func steer<W: Pavement>(_ p: Ped, _ m: Mind, _ w: W, _ t: V2, _ n: V2, _ right: Float, _ back: Bool, _ r: (Float, Float)) {
        let mid = (r.0 + r.1) * 0.5, wide = r.1 - r.0,
            pref =
                wide < 0.5
                ? mid
                : clampf(
                    mid + right * (0.17 * wide) + m.taste * min(0.44 * wide, 1.7), r.0 + (m.led && wide > 2.2 ? 0.8 : 0.1),
                    r.1 - (m.led && wide > 2.2 ? 0.8 : 0.1))
        // who else is about
        let step: Float = m.stuck > 0.5 ? 0.75 : 0  // face to face: a step to the side, even without going forward
        let tight: Float = m.stuck > 4 ? 0.12 : (m.stuck > 1.6 ? 0.34 : (m.stuck > 0.6 ? 0.50 : 0.70)),
            room: Float = m.stuck > 4 ? 0.2 : (m.stuck > 1.6 ? 0.36 : 0.52)
        neighbours.removeAll(keepingCapacity: true)
        m.press = V2(0, 0)
        near(p.pos, 5) { o in
            if o === p || o.mind?.friend === p || o.state == .air || o.spot >= 0 && o.state == .stand { return }
            let q = o.pos - p.pos, l = len(q)
            if l < room && l > 0.001 { m.press -= q / l * (room - l) * 2.2 }
            if simd_dot(q, t) > -0.35 {
                let wet = (m.town?.still ?? 1) < 0.7 && m.brolly?.up == true && o.mind?.brolly?.up == true
                let gap: Float = wet ? 1.28 : tight
                neighbours.append((q, o.mind?.vel ?? headingVec(o.heading) * o.speed, gap))
            }
        }
        let l = len(m.press)
        if l > 0.3 { m.press *= 0.3 / l }
        if g.player.vehicle == nil && !g.player.gone {
            let q = g.player.pos - p.pos
            if simd_length_squared(q) < 30 && simd_dot(q, t) > -0.3 { neighbours.append((q, g.player.velocity, max(tight + 0.16, 0.58))) }
            // nor does anybody walk through the eye, least of all with an umbrella
            let e = V2(g.camPos.x, g.camPos.z) - p.pos
            if simd_length_squared(e) < 30 && simd_dot(e, t) > -0.3 {
                neighbours.append((e, g.player.velocity, tight + (m.brolly?.up ?? false ? 0.42 : 0.05)))
            }
        }
        g.bins.around(p.pos, 5) { b in
            if abs(b.y - p.y) < 1.7 { neighbours.append((b.p - p.pos, b.v, b.radius + 0.32)) }
        }
        let pace = m.pace, around = g.detour(p.pos, t, p.y)
        var best: Float = 1e9, bu = m.u, bs: Float = 0
        for c in 0..<8 {
            let to = c == 7 ? m.u + clampf(pref - m.u, -1.2, 1.2) : m.u + [Float(0), 0.35, -0.35, 0.7, -0.7, 1.15, -1.15][c]
            var base = abs(to - pref) * 0.55 + abs(to - m.want) * 0.30
            if around != t { base += abs(to - m.u - simd_dot(around, n) * 1.6) * 2 }
            for j in 1...5 {
                let x = m.u + clampf(to - m.u, -0.27 * Float(j), 0.27 * Float(j)), k = w.tier(m.a + m.dir * Float(j), x, back)
                base += k == 0 ? 7 / Float(j) : (k == 1 ? 0.5 / Float(j) : 0)
            }
            if base > best { continue }
            let side = clampf((to - m.u) / 1.1, -0.35, 0.35)
            for s in [Float(1), 0.72, 0.4, 0] {
                var cost = base + (1 - s) * 1.15
                if cost >= best { break }
                let mine = t * (pace * s) + n * (side * max(min(1, s * 1.5), step))
                for o in neighbours {
                    let rv = o.1 - mine, a2 = simd_length_squared(rv), tt = a2 < 1e-4 ? 0 : clampf(-simd_dot(o.0, rv) / a2, 0, 3.2),
                        dm = len(o.0 + rv * tt)
                    if dm < o.2 && tt > 0 { cost += (1.15 - dm / o.2) * 3.4 / (tt + 0.45) }
                }
                if cost < best {
                    best = cost
                    bu = to
                    bs = s
                }
            }
        }
        m.want = bu
        m.wantV = pace * bs
        if bs < 0.1 {
            m.stuck += 0.1
            if m.town == nil && m.stuck > 14 { about(p, m) }
        } else {
            m.stuck = max(0, m.stuck - 0.2)
        }
    }
    /// no way through: turns round and goes back
    private func about(_ p: Ped, _ m: Mind) {
        m.stuck = 0
        m.link = nil
        m.errand = .none
        m.trip = nil
        m.idle = -4
        m.dir = -m.dir
        let a = m.a + m.dir * 2.2, r = m.way.room(a, m.u - 0.5, m.dir < 0)
        m.legs = [m.way.at(a, r.map { clampf(m.u - 0.5, $0.0, $0.1) } ?? m.u)]
        m.then = .join
        m.mode = .legs
        m.turnTo = p.heading
    }
    func glide<W: Pavement>(_ p: Ped, _ m: Mind, _ w: W, _ dt: Float) {
        m.v += clampf(m.wantV - m.v, -2.6 * dt, 1.4 * dt)
        let lim = max(min(0.33, m.v * 0.30), m.stuck > 0.5 ? 0.24 : 0)
        m.du += (6.2 * (m.want - m.u) - 5 * m.du) * dt
        m.du = clampf(m.du, -lim, lim)
        m.u += m.du * dt
        let k = clampf(dist(w.at(m.a + 0.5, m.u), w.at(m.a - 0.5, m.u)), 0.35, 2.2),
            bend = abs(cross2(w.across(m.a - 0.6), w.across(m.a + 0.6))) / 1.2
        var da = m.dir * min(m.v / k, 1.7 / max(bend, 0.01)) * dt
        m.off *= exp(-1.6 * dt)
        var d = w.at(m.a + da, m.u) + m.off - p.pos
        let l = len(d), top = max(m.v, 0.3) * 1.12 * dt
        if l > top {
            da *= top / l
            d = w.at(m.a + da, m.u) + m.off - p.pos
            let e = len(d)
            if e > top * 1.5 {
                d *= top * 1.5 / e
                m.off += p.pos + d - w.at(m.a + da, m.u) - m.off
            }
        }
        m.a = w.wrap(m.a + da)
        p.pos += d
        if m.v > 0.25 { turn(p, headingOf(d), 2.4, dt) }
    }
    @inline(__always) func turn(_ p: Ped, _ to: Float, _ rate: Float, _ dt: Float) {
        let e = wrapPi(to - p.heading)
        p.heading += clampf(e * min(1, 11 * dt), -rate * dt, rate * dt)
    }

    // MARK: to a place, a kerb, a window
    /// walks freely from point to point, round whoever is in the way
    private func legs(_ p: Ped, _ m: Mind, _ dt: Float) {
        if m.pause > 0 {
            m.pause -= dt
            m.v = 0
            return
        }
        guard let goal = m.legs.first else {
            arrive(p, m)
            return
        }
        if m.door >= 0 {
            let D = g.city.doors[m.door].p, e = dist(p.pos, D)
            if e < 1.25 {
                doors.hold(m.door, 0.35)
            } else if m.then == .join && simd_dot(p.pos - D, g.city.doors[m.door].out) > 0 {
                m.door = -1
                m.thru = false
            }
        }
        let d = goal - p.pos, l = len(d), last = m.legs.count == 1,
            stops = last && (m.halts || m.then == .wait || m.then == .rest || m.then == .kerb && m.wantV < 0)
        if l < (stops ? 0.12 : 0.3) || (l < 0.9 && simd_dot(d, headingVec(p.heading)) < -0.05 && !stops) {
            m.legs.removeFirst()
            if m.legs.isEmpty { arrive(p, m) }
            return
        }
        var top = m.pace
        if m.across, let k = m.link, k.lit {
            let s = g.walkState(k.node, k.edge)
            if s.0 != 0 && s.1 < (l + 0.6) / m.pace { top = 2.05 }
        }
        if stops { top = min(top, (2 * 0.9 * l).squareRoot() + 0.12) }
        if m.think <= 0 {
            m.think = 0.1
            let h = headingOf(l < 0.6 || m.thru ? d : g.detour(p.pos, d / l, p.y))
            var best: Float = 1e9
            m.press = V2(0, 0)
            nearby.removeAll(keepingCapacity: true)
            near(p.pos, 3.5) { o in
                if o === p || o.mind?.friend === p || o.spot >= 0 && o.state == .stand { return }
                let q = o.pos - p.pos, e = len(q)
                if e < 0.5 && e > 0.001 { m.press -= q / e * (0.5 - e) * 2 }
                if e < l + 0.3 { nearby.append((q, o.mind?.vel ?? V2(0, 0))) }
            }
            if g.player.vehicle == nil {
                let q = g.player.pos - p.pos
                if len(q) < 3.5 { nearby.append((q, g.player.velocity)) }
            }
            g.bins.around(p.pos, 3.5) { b in
                if abs(b.y - p.y) < 1.7 {
                    nearby.append((b.p - p.pos, b.v))
                    if b.down {
                        let end = (b.width > b.depth ? perp(b.f) : b.f) * 0.3
                        nearby.append((b.p - p.pos + end, b.v))
                        nearby.append((b.p - p.pos - end, b.v))
                    }
                }
            }
            let e = len(m.press)
            if e > 0.3 { m.press *= 0.3 / e }
            for a in [Float(0), 0.3, -0.3, 0.65, -0.65, 1.05, -1.05] {
                for s in [Float(1), 0.55, 0.05] {
                    var c = abs(a) * 1.3 + (1 - s) * 1.1 + abs(wrapPi(h + a - m.turnTo)) * 0.2
                    let mine = headingVec(h + a) * (top * s)
                    for o in nearby {
                        let rv = o.1 - mine, a2 = simd_length_squared(rv), tt = a2 < 1e-4 ? 0 : clampf(-simd_dot(o.0, rv) / a2, 0, 2.2),
                            dm = len(o.0 + rv * tt)
                        if dm < 0.62 && tt > 0 { c += (1.15 - dm / 0.62) * 3 / (tt + 0.45) }
                    }
                    if c < best {
                        best = c
                        m.turnTo = h + a
                        m.wantV = max(0.05, s)
                    }
                }
            }
            m.stuck = m.wantV < 0.1 ? m.stuck + 0.1 : 0
            if m.stuck > 5 {
                m.stuck = 0
                m.wantV = 1
            }
            m.lost = len(m.vel) < 0.25 && m.then == .join && !m.across && !m.own ? m.lost + 0.1 : 0
            if m.lost > 3.5 || m.lost > 0.7 && m.legs.count == 1 && onWalk(p, m) {
                m.lost = 0
                m.legs = []
                land(p, m)
                return
            }
            if m.then == .wait && last && l < 2.6 && len(m.vel) < 0.2 {
                m.crush += 0.1
                if m.crush > 0.8 {
                    m.crush = 0
                    m.legs = []
                    arrive(p, m)
                    return
                }
            }
        }
        let miss = abs(wrapPi(m.turnTo - p.heading))
        turn(p, m.turnTo, 2.45, dt)
        let go = top * max(m.wantV, 0.05) * clampf(1.25 - miss * 0.85, 0.12, 1)
        m.v += clampf(go - m.v, -3 * dt, 1.5 * dt)
        p.pos += headingVec(p.heading) * m.v * dt
    }
    /// already where people can walk?
    private func onWalk(_ p: Ped, _ m: Mind) -> Bool {
        m.town != nil ? false : m.way.project(p.pos).map { m.way.tier($0.0, $0.1, m.dir < 0) > 0 } ?? false
    }
    private func arrive(_ p: Ped, _ m: Mind) {
        switch m.then {
        case .join:
            if m.across, let l = m.link {
                l.on.removeAll { $0 === p }
                if let x = l.ways[1 - m.end], let w = ways[x.0], let (a, u) = w.project(p.pos) {  // over the road: turn into the pavement
                    let t = w.along(a), h = headingVec(p.heading),
                        k = abs(simd_dot(t, h)) > 0.55 ? simd_dot(t, h) : simd_dot(t, m.course) + rng.r(-0.45, 0.45)
                    m.dir = k >= 0 ? 1 : -1
                    m.link = nil
                    m.across = false
                    m.slot = -1
                    m.way = w
                    m.a = a
                    head(m, turn: true)
                    let b = a + m.dir * 2.6
                    if let r = w.room(b, u, m.dir < 0) {
                        let mid = (r.0 + r.1) / 2
                        m.legs = [w.at(b, clampf(mix(u, mid, 0.55), r.0, r.1))]
                        m.course = t * m.dir
                        return
                    }
                }
            }
            land(p, m)
        case .kerb:
            guard let l = m.link else {
                land(p, m)
                return
            }
            if open(l, m.end, len(l.b - l.a) / m.pace) {
                cross(p, m, l)
            } else {
                m.mode = .wait
                m.face = headingOf(l.over(m.end))
                m.delay = -1
            }
        case .wait:
            m.mode = .wait
            m.delay = -1
            if let l = m.link { m.face = headingOf(l.over(m.end)) }
        case .rest:
            m.mode = .rest
            if m.town != nil { streets.begin(p, m) }
            if m.errand == .watch {
                m.halts = false
                if m.part == 0 {
                    p.fig.scene = nil
                } else if m.part == 1 {
                    p.fig.scene = "phone"
                    m.scene = "phone"
                    p.fig.hold(Node(geometry: g.pickGeo[5]))
                } else if m.part == 3 {
                    p.fig.carry(.mobile, 1)
                    p.fig.reach(1, V3(-0.05, 1.42, 0.36) / p.fig.tall)
                    p.fig.reach(0, V3(0.05, 1.38, 0.34) / p.fig.tall)
                } else if m.part > 3 {
                    p.fig.scene = m.part == 4 ? "talk" : "listen"
                    m.scene = p.fig.scene
                }
            }
            if m.errand == .phone || (m.errand == .bus || m.errand == .shelter) && m.part == 0 {
                p.fig.scene = "phone"
                m.scene = "phone"
                if m.town == nil || m.brolly == nil { p.fig.hold(Node(geometry: g.pickGeo[5])) }
            }
        case .act:
            let f = m.done
            m.done = nil
            f?(p)
            if m.mode == .legs && m.legs.isEmpty && !p.removed && p.mind === m { land(p, m) }
        }
    }
    /// stops at a window or with a phone, then goes on
    private func rest(_ p: Ped, _ m: Mind, _ dt: Float) {
        m.v = 0
        turn(p, m.face, 2.2, dt)
        m.rest -= dt
        if let q = m.town?.destination, !q.open(g.sky.hour) || q.prop >= 0 && g.broken.contains(q.prop) {
            m.rest = min(0.6, m.rest)
        }
        if m.errand == .smoke, !m.lit {
            m.lit = true
            p.fig.scene = "smoke"
            m.scene = "smoke"
        }
        if m.rest < 0.7 && m.scene != nil {
            p.fig.scene = nil
            p.fig.hold(nil)
            m.scene = nil
        }
        if m.rest <= 0 {
            if let route = m.town {
                streets.finish(p, m, route)
                return
            }
            if m.errand == .watch {
                p.fig.carry(nil, 1)
                p.fig.reach(0, nil)
                p.fig.reach(1, nil)
            }
            if m.errand == .bus || m.errand == .stall { m.trip = nil }
            m.errand = .none
            if let r = m.way.room(m.goalA + m.dir * 2.5, m.u, m.dir < 0) {
                m.legs = [m.way.at(m.goalA + m.dir * 2.5, clampf(0, r.0, r.1))]
                m.then = .join
                m.mode = .legs
                m.rest = 0.01
                m.turnTo = p.heading
            } else {
                land(p, m)
            }
        }
    }
    /// two or three abreast: the others keep beside whoever leads, or fall in behind where it is narrow
    private func follow(_ p: Ped, _ m: Mind, _ f: Ped, _ fm: Mind, _ dt: Float) {
        let h = headingVec(f.heading), r = perp(h)
        var to = f.pos + r * m.side * m.apart
        m.way = fm.way
        let idle = f.speed < 0.15
        if let route = fm.town {
            p.way = f.way
            let gap: Float = m.brolly?.up == true || fm.brolly?.up == true ? 1.32 : m.apart
            to = f.pos + r * m.side * gap
            if route.tier(fm.a, fm.u + m.side * gap, false) == 0 || fm.mode != .way {
                to = f.pos - h * (m.side > 0 ? gap + 0.25 : 2 * gap + 0.36)
            }
        } else if fm.mode == .way && fm.way.tier(fm.a, fm.u + simd_dot(r, fm.way.across(fm.a)) * m.side * m.apart, fm.dir < 0) == 0
            || fm.mode == .legs && fm.then != .join && !fm.across
        {
            to = f.pos - h * 0.86 + r * m.side * 0.22
        }
        if idle && fm.town == nil { to = f.pos + r * m.side * 0.72 + h * 0.12 }
        if fm.town == nil && g.city.resolve(to, 0.30) != nil { to = f.pos - h * 0.86 }
        if m.think <= 0 {
            m.think = 0.1
            m.press = V2(0, 0)
            near(p.pos, 1.2) { o in
                if o === p { return }
                let q = o.pos - p.pos, l = len(q), k: Float = m.close && o === f ? 0.42 : 0.52
                if l < k && l > 0.001 { m.press -= q / l * (k - l) * 2.2 }
            }
        }
        let d = to - p.pos, l = len(d)
        var v = fm.vel + d * 1.5
        let top = max(m.pace * 1.35, len(fm.vel) + 0.4)
        if len(v) > top { v *= top / len(v) }
        if idle && l < 0.18 { v = V2(0, 0) }
        let fw = headingVec(p.heading), rt = perp(fw), away = l > 1.6 ? 1.5 : 1 as Float
        m.go += (v - m.go) * (1 - exp(-4.5 * dt))
        var ahead = clampf(simd_dot(m.go, fw), idle ? -0.3 : 0, m.pace * 1.35 * away), aside = clampf(simd_dot(m.go, rt), -0.3, 0.3)
        if idle && l > 0.5 { ahead = max(ahead, 0.35) } else if !idle && ahead < 0.3 && len(m.go) > 0.6 { ahead = 0.3 }
        if ahead < 0.3 { aside *= 0.6 }
        p.pos += (fw * ahead + rt * aside) * dt
        m.v = max(ahead, abs(aside))
        if len(m.go) > 0.35 && !(idle && l < 0.5) {
            turn(p, headingOf(m.go), 2.4, dt)
        } else if idle {
            turn(p, headingOf(f.pos - p.pos) + m.side * 0.5, 1.8, dt)
            if p.fig.scene == nil && f.speed < 0.05 && m.v < 0.1 && f.fig.scene == nil {
                p.fig.scene = "listen"
                m.scene = "listen"
                f.fig.scene = "talk"
                fm.scene = "talk"
            }
        }
        if m.scene == "listen" && fm.scene == "talk" { Visage.converse(p, f, g.time) }
        if m.close {
            p.fig.scan?.link(
                f.fig.scan, side: -m.side, from: p.fig.node, to: f.fig.node,
                !idle && l < 0.30 && m.v > 0.5 && m.brolly == nil && fm.brolly == nil)
        }
        if !idle && m.scene != nil {
            m.scene = nil
            p.fig.scene = nil
            if fm.scene == "talk" {
                fm.scene = nil
                f.fig.scene = nil
            }
        }
    }

    // MARK: crossing
    private func toKerb(_ p: Ped, _ m: Mind, _ l: Link) {
        let o = l.over(m.end), r = perp(o), far = dist(p.pos, l.kerb(m.end)),
            x = rng.r(p.serial % 3 == 0 ? -0.75 : 0.05, 0.9) * (l.half - 0.1)
        m.turnTo = p.heading
        m.mode = .legs
        m.across = false
        if open(l, m.end, far / m.pace + l.w / m.pace) {
            m.legs = [l.kerb(m.end) - o * 0.45 + r * x]
            m.then = .kerb
            return
        }
        let k = l.rows[m.end].firstIndex { $0 == nil } ?? 9
        if l.rows[m.end][k] == nil {
            l.rows[m.end][k] = p
            m.slot = k
        }
        m.legs = [l.place(m.end, k)]
        m.then = .wait
    }
    /// may somebody step off this kerb now, needing so many seconds to be across?
    func open(_ l: Link, _ e: Int, _ need: Float) -> Bool {
        if l.lit {
            let s = g.walkState(l.node, l.edge)
            return s.0 == 0 && s.1 > need - 1.5
        }
        let time = l.w / 1.3 + 0.8
        for v in g.vehicles where v.awake {
            let q = l.p - v.pos, along = simd_dot(q, v.fwd), off = abs(simd_dot(q, perp(v.fwd)))
            if along < -v.hl - 1 || along > 45 || off > l.w * 0.5 + 1.5 || abs(simd_dot(v.fwd, l.d)) < 0.5 && dist(v.pos, l.p) > 9 {
                continue
            }
            if v.speed > 0.6 && (along - v.hl) / v.speed < time * (l.cls >= 2 ? 0.75 : 1) && (along - v.hl) / v.speed > -0.5 {
                return false
            }
            if along - v.hl < l.half + 0.6 && along > -v.hl - l.half { return false }
        }
        return true
    }
    private func cross(_ p: Ped, _ m: Mind, _ l: Link) {
        if m.slot >= 0 && l.rows[m.end][m.slot] === p { l.rows[m.end][m.slot] = nil }
        m.slot = -1
        let o = l.over(m.end), r = perp(o), x = clampf(simd_dot(p.pos - l.kerb(m.end), r) + rng.r(-0.3, 0.3), 0.15 - l.half, l.half - 0.15)
        m.across = true
        m.mode = .legs
        m.then = .join
        m.legs = [l.kerb(1 - m.end) + o * 0.9 + r * x]
        m.turnTo = p.heading
        m.wantV = 1
        m.think = 0
        l.on.append(p)
    }
    private func wait(_ p: Ped, _ m: Mind, _ dt: Float) {
        guard let l = m.link else {
            land(p, m)
            return
        }
        m.v = 0
        turn(p, m.face, 2.2, dt)
        if m.delay >= 0 {
            m.delay -= dt
            if m.delay < 0 { if open(l, m.end, l.w / 1.6) { cross(p, m, l) } }
        } else if m.think <= 0 {
            m.think = 0.12
            if open(l, m.end, l.w / m.pace) { m.delay = rng.r(0.15, 0.75) + (m.slot > 4 ? 0.45 : 0) }
        }
    }

    // MARK: fear
    /// a shot, a crash, a scream: those close by run at once, those further off a moment later and not so far
    func alarm(_ at: V2, _ r: Float) {
        for p in g.peds where p.role == .civ && (p.state == .walk || p.state == .stand) && !p.fig.node.isHidden {
            let d = dist(p.pos, at)
            if d < r, d < 12 || g.city.raycast(at, p.pos) > 0.97 {
                p.dread = r * 1.15
                let k = d / r, s = (at, 1 - 0.5 * k * k, k < 0.2 ? 0 : k * 0.45 + rng.r(0, 0.25))
                if s.2 <= 0 { startle(p, s.0, s.1) } else if p.scare == nil || p.scare!.1 < s.1 { p.scare = s }
            }
        }
    }
    func startle(_ p: Ped, _ at: V2, _ much: Float) {
        p.scare = nil
        p.fear = much
        p.threat = at
        g.audio.scene?.fright(p, much)
        if let m = p.mind, m.car?.kind == .taxi && p.fig.scene == "sit" {
            m.alarmed = true
            return
        }
        p.state = g.indoors(p.spot) || p.lookId % 9 == 0 && much > 0.6 ? .hands : .flee
        p.timer = p.state == .hands ? 5 : 0
        p.think = 0
    }
    /// runs away along whatever is open, rather not across the road, and frightens others on the way
    func run(_ p: Ped, _ dt: Float) -> Pose {
        if let q = penned(p) { return q }
        p.timer += dt
        p.think -= dt
        let away = p.pos - p.threat, d = len(away)
        if p.think <= 0 {
            p.think = 0.17
            let h0 = headingOf(d > 0.1 ? away : headingVec(p.heading))
            var best: Float = -1e9
            for k in -4...4 {
                let h = h0 + Float(k) * 0.42, u = headingVec(h)
                var s = cos(Float(k) * 0.42) - abs(wrapPi(h - p.turnTo)) * 0.12 - (1 - g.city.raycast(p.pos, p.pos + u * 5)) * 2.4
                if g.curbHeight(p.pos + u * 2.6) < 0.03 { s -= 0.5 }
                near(p.pos + u * 1.3, 0.75) { o in if o !== p { s -= 0.55 } }
                if s > best {
                    best = s
                    p.turnTo = h
                }
            }
            if p.fear > 0.5 && p.timer < 2 && d < p.dread {
                let k = p.fear * 0.7
                near(p.pos, 6) { o in
                    if o !== p && o.role == .civ && !o.mission && (o.state == .walk || o.state == .stand) && o.scare == nil
                        && g.time > o.calm && !o.fig.node.isHidden && dist(o.pos, p.threat) < p.dread
                    {
                        o.dread = p.dread
                        o.scare = (p.threat, k, 0.2 + 0.4 * Float(o.serial % 7) / 7)
                    }
                }
            }
        }
        p.move(headingVec(p.turnTo), mix(2.7, 5.3, smooth(0.3, 0.9, p.fear)) * min(1, p.pace / 1.15), g, dt)
        if p.timer > mix(3.5, 9, p.fear) && d > mix(13, 28, p.fear) || p.timer > 30 {
            p.state = .walk
            p.block = -1
            p.timer = 0
            p.calm = g.time + 14
        }
        return .move(p.fig.phase, Pose.runs(p.speed), Pose.amp(p.speed))
    }

    // MARK: after an accident
    var flown = Set<Int>()  // furniture that has already frightened somebody, see Fright.swift
    struct Trouble {
        let at: V2, who: Ped, want: Int
        var t: Float = 0, side: Float? = nil, by = [Ped?](repeating: nil, count: 6), late = [Float](repeating: 0, count: 6)
    }
    var troubles: [Trouble] = [], did: [String: Int] = [:]
    // MARK: bodies
    private var jobs: [(Ped, Pose, Float, Float, V3?)] = []
    /// riders, whose place their vehicle gives
    var more: [(Figure, () -> Void)] = []
    /// every how many steps a body at this place needs a new pose
    func often(_ p: V3, _ d2: Float) -> Int {
        let c = g.scene.cam, z = simd_dot(simd_normalize(c.look - Visage.eye), p - Visage.eye)
        if z < -1.5 || d2 > 9 && z < 0.35 * d2.squareRoot() { return d2 > 100 ? 8 : 4 }
        return d2 < 225 ? 1 : (d2 < 1600 ? 2 : (d2 < 6400 ? 4 : 8))
    }
    /// how a body moves is worked out for every picture up close, less often far away, and on several threads
    func show(_ p: Ped, _ pose: Pose, _ dt: Float, _ rate: Float) {
        p.lag += dt
        let e = Visage.eye, d2 = simd_distance_squared(p.fig.node.simdPosition, e),
            hot = p.state == .air || p.state == .down && !(p.out && p.timer > 1) || p.state == .fight
        let f = simd_normalize(g.scene.cam.look - e), q = p.fig.node.simdPosition - e,
            away = simd_dot(q, f) < -1.5 || d2 > 9 && simd_dot(q, f) < 0.35 * d2.squareRoot()
        let
            every =
                hot || d2 < 225 && !away
                ? 1 : (d2 < 1225 && !away ? 2 : (away && d2 > 100 ? 8 : (p.fig.scene == "sit" && p.speed < 0.1 || d2 > 6400 ? 8 : 4))),
            hid = d2 > 144 && !hot && (p.mind?.hidden ?? 0) > 0.25
        if !g.indoors(p.spot) && (frame + p.serial) % (hid ? 16 : every) != 0 { return }
        let keeper = g.indoors(p.spot) && (p.spot == 0 || g.city.whose[p.spot - 1] != g.city.whose[p.spot])
        let greet = keeper && g.insideShop?.room.p == g.city.rooms[g.city.whose[p.spot]].p && dist(p.pos, g.player.pos) < 4.5
        var gaze = greet ? v3(g.player.pos, g.player.y + 1.55) : (d2 < 280 ? g.gaze(p) : nil)
        if d2 < Visage.distant * Visage.distant, let face = p.fig.scan?.face { gaze = face.attend(p, g, gaze) }
        jobs.append((p, pose, min(p.lag, 0.2), rate, gaze))
        p.lag = 0
    }
    /// far away a step in two or in four is enough: how much time has passed for this one, nought if it is not their turn
    func due(_ p: Ped, _ dt: Float) -> Float {
        p.skip += dt
        if p.role == .civ && !p.mission && (p.state == .walk || p.state == .stand) && p.scare == nil {
            let e = Visage.eye, d = simd_distance_squared(p.pos, V2(e.x, e.z)), n = d > 7200 ? 4 : (d > 1900 ? 2 : 1)
            if n > 1 && (frame + p.serial) % n != 0 { return 0 }
        }
        let t = min(p.skip, 0.1)
        p.skip = 0
        return t
    }
    func flush() {
        frame += 1
        defer {
            jobs.removeAll(keepingCapacity: true)
            more.removeAll(keepingCapacity: true)
        }
        let j = jobs, r = more
        let all = j.count + r.count
        if all == 0 { return }
        let n = (all + 5) / 6
        func one(_ k: Int) {
            for i in (k * 6)..<min(k * 6 + 6, all) {
                if i >= j.count {
                    let x = r[i - j.count]
                    if x.0.node.parent != nil { x.1() }
                    continue
                }
                let x = j[i], f = x.0.fig
                if x.0.removed { continue }
                f.speed = x.0.speed
                f.gaze = x.4
                if let m = x.0.mind, m.town != nil, let b = m.brolly, b.up || b.k > 0.3, let stand = f.scan?.stand {
                    stand.rain = f.scene == "phone" ? "rainPhone" : "rain"
                    f.apply(x.1, x.2, rate: x.3)
                    stand.rain = nil
                } else {
                    f.apply(x.1, x.2, rate: x.3)
                }
            }
        }
        if n == 1 { one(0) } else { DispatchQueue.concurrentPerform(iterations: n, execute: one) }
    }
}

extension Game {
    /// would somebody appearing here be noticed? True inside the picture with no house in between
    func seen(_ p: V2, _ h: Float, reach: Float = 400) -> Bool {
        let c = scene.cam, e = c.pos, y = City.ground(p) + h, d = v3(p, y) - e, l = simd_length(d)
        if l > reach { return false }
        let f = simd_normalize(c.look - e), half = tan((c.fieldOfView * 0.5 + 5) * .pi / 180), z = simd_dot(d, f)
        if z < -0.5 { return false }
        let r = simd_normalize(simd_cross(f, V3(0, 1, 0))), u = simd_cross(r, f),
            wide = max(1.78, Float(renderer.OW) / Float(max(renderer.OH, 1)))
        if abs(simd_dot(d, r)) > max(z, 0.5) * half * wide + 1 || abs(simd_dot(d, u)) > max(z, 0.5) * half + 2 { return false }
        return city.raycast(V2(e.x, e.z), p, y0: e.y, y1: y, any: true) > 0.995
    }
    /// the look furthest from being seen twice
    func freshLook(_ p: V2) -> Int {
        var far = [Float](repeating: 200, count: looks.count)
        for q in peds where q.lookId >= 0 && q.lookId < far.count && !q.removed { far[q.lookId] = min(far[q.lookId], dist(q.pos, p)) }
        if life.chair(p) { for i in far.indices where Life.packed(i) { far[i] = -1 } }
        let top = far.max() ?? 0, c = far.indices.filter { far[$0] >= min(top, 90) - 0.01 }
        return c[rng.i(c.count)]
    }
}

import Foundation
import simd

/// Doors that open for people, and the life at café tables: guests who come, order, drink and leave, and a waiter who looks after them.
final class Doorways {
    unowned let g: Game
    private final class Ajar {
        let dark = Thing.node(.dark), leaf = Thing.node(.leaf)
        var hold: Float = 0, open: Float = 0
    }
    private var ajar: [Int: Ajar] = [:], leaves: [Int: [Node]] = [:]
    private var floors: [Int: ShopFloor] = [:], signs: [Int: Node] = [:]
    private var lastHour = -1
    init(_ g: Game) {
        self.g = g
        for (i, d) in g.city.doors.enumerated() where d.real {
            leaves[i] = d.leaves.map { l in
                let n = Node(geometry: l.geo[0])
                n.lods = [(9, l.geo[1])]
                n.simdPosition = l.at
                n.simdOrientation = simd_quatf(angle: l.yaw, axis: V3(0, 1, 0))
                g.scene.rootNode.addChildNode(n)
                return n
            }
        }
        guard !g.city.interiors.isEmpty else { return }
        let card = Mesh()
        card.bx(-0.19, 0.19, 1.39, 1.57, -0.005, 0.005, .wood, V3(0.27, 0.18, 0.12), back: true)
        let uv = Print.paper.uv(1), mid = (uv.0.y + uv.3.y) / 2
        for front in [true, false] {
            let a: Float = front ? 0.19 : -0.19, z: Float = front ? 0.006 : -0.006
            let lo = front ? mid - 0.001 : uv.0.y, hi = front ? uv.3.y : mid + 0.001
            card.quad(
                V3(-a, 1.39, z), V3(a, 1.39, z), V3(a, 1.57, z), V3(-a, 1.57, z), .wares,
                uv: (V2(uv.0.x, lo), V2(uv.1.x, lo), V2(uv.1.x, hi), V2(uv.0.x, hi)))
        }
        let geo = card.geo()
        for s in g.city.interiors {
            floors[s.door] = s
            guard let node = leaves[s.door]?.first, let hinge = s.hinges.first else { continue }
            let sign = Node(geometry: geo)
            sign.simdPosition = V3(hinge.span / 2, 0, -0.02)
            sign.castsShadow = false
            node.addChildNode(sign)
            signs[s.door] = sign
        }
        hours()
    }

    func signFacing(_ id: Int) -> Float { signs[id]?.simdOrientation.act(V3(0, 0, 1)).z ?? 0 }
    func closedSign(_ id: Int) -> Bool { signFacing(id) < 0 }

    private func hours() {
        let h = Int(g.sky.hour * 2)
        if h == lastHour { return }
        lastHour = h
        for (id, sign) in signs {
            sign.simdOrientation = simd_quatf(angle: floors[id]!.trades(g.sky.hour) ? 0 : .pi, axis: V3(0, 1, 0))
        }
    }

    func approach(_ s: ShopFloor, _ dir: V2) {
        let p = s.local(g.player.pos)
        let outside = p.y > s.plane
        if outside && !s.trades(g.sky.hour) { return }
        let into = simd_dot(dir, s.room.out)
        if abs(p.x - s.x) < s.half + 0.10 && abs(p.y - s.plane) < (outside ? 1.23 : 1.65)
            && (outside ? into < -0.15 : into > 0.15)
        {
            hold(s.door, 0.6, player: true)
        }
    }

    /// keeps a door open for a moment
    func hold(_ i: Int, _ t: Float = 0.7, player: Bool = false) {
        if g.life.district { return }
        let d = g.city.doors[i]
        if let a = ajar[i] {
            a.hold = max(a.hold, t)
            return
        }
        if d.real {
            let a = Ajar()
            a.hold = t
            ajar[i] = a
            if player, let s = floors[i] {
                g.audio.scene?.shopBell(s)
            } else if dist(d.p, g.player.pos) < 22 {
                g.audio.oneShot(.door, at: d.p)
            }
            return
        }
        let a = Ajar(), h = headingOf(d.out), side = V2(d.out.y, -d.out.x) * (-0.42 * d.wide), s = V3(d.wide, d.high, 1)
        a.hold = t
        a.dark.simdPosition = v3(d.p + side + d.out * 0.008, d.y)
        a.dark.simdOrientation = simd_quatf(angle: h, axis: V3(0, 1, 0))
        a.dark.simdScale = s
        a.dark.castsShadow = false
        a.leaf.simdPosition = v3(d.p + side + d.out * 0.030, d.y)
        a.leaf.simdScale = s
        a.leaf.tint = d.paint
        ajar[i] = a
        g.scene.rootNode.addChildNode(a.dark)
        g.scene.rootNode.addChildNode(a.leaf)
        if dist(d.p, g.player.pos) < 22 { g.audio.oneShot(.door, at: d.p) }
    }
    func step(_ dt: Float) {
        if !signs.isEmpty { hours() }
        for (i, a) in ajar {
            a.hold -= dt
            let s = floors[i]
            let next = clampf(a.open + (a.hold > 0 ? dt * (s == nil ? 2.2 : 3.6) : -dt * 1.6), 0, 1)
            let k = smooth(0, 1, next), h = headingOf(g.city.doors[i].out)
            if let s, let L = leaves[i] {
                if g.player.vehicle == nil {
                    let p = s.local(g.player.pos)
                    // Hold the whole swing clear, including a person who stops just inside the jamb.
                    if next < a.open && abs(p.x - s.x) < s.half + 0.35 && p.y < 0.43 && p.y > (s.sliding ? -0.42 : s.plane - 1.35) {
                        continue
                    }
                    if s.leafDistance(p, k) < ShopFloor.radius || s.leafDistance(p, (s.opening + k) / 2) < ShopFloor.radius { continue }
                }
                s.opening = k
                for (n, l) in zip(L, g.city.doors[i].leaves) {
                    if s.sliding {
                        let d = s.slide(k)
                        n.simdPosition = l.at + v3(s.room.t * d.x + s.room.out * d.y, 0)
                    } else {
                        n.simdOrientation = simd_quatf(angle: l.yaw + (l.flip ? -1 : 1) * .pi / 2 * k, axis: V3(0, 1, 0))
                    }
                }
            }
            a.open = next
            a.leaf.simdOrientation = simd_quatf(angle: h - 1.36 * k, axis: V3(0, 1, 0))
            if a.open <= 0 && a.hold < 0 {
                a.dark.removeFromParentNode()
                a.leaf.removeFromParentNode()
                ajar[i] = nil
            }
        }
    }
}

final class Cafes {
    unowned let g: Game
    // state: 0 has not ordered, 1 ordered, 2 served
    final class Guest {
        let ped: Ped, spot: Int
        var here: Float = 0, stay: Float, state = 0, next: Float, sip: Float = -1, sips = 0, flee: Float = -1
        init(_ p: Ped, _ s: Int, _ stay: Float, _ next: Float) {
            ped = p
            spot = s
            self.stay = stay
            self.next = next
        }
    }
    final class Cafe {
        let i: Int
        var guests: [Int: Guest] = [:], coming = Set<Int>(), cups: [Int: Node] = [:], waiter: Ped?, job = 0, at = -1, t: Float = 0,
            rest: Float = 3, arrive: Float = 2, lost: Float = 0, last: Float = -1, full = false, dry: [Bool] = []
        init(_ i: Int) { self.i = i }
    }
    private var open: [Int: Cafe] = [:], beat: Float = 0, turn = 0, step4 = 0
    private(set) var held = Set<Int>()  // the chairs of guests: the cafés look after them, nobody else
    static let most = 64
    init(_ g: Game) { self.g = g }
    static func share(_ h: Float, _ rain: Float) -> Float {
        let t: [(Float, Float)] = [
            (0, 0.12), (1, 0), (7, 0.05), (8, 0.35), (10.5, 0.42), (13, 0.85), (15, 0.55), (17, 0.60), (19, 0.78), (21, 0.60), (23, 0.32),
            (24, 0.12)
        ]
        var k = 0
        while k < t.count - 2 && h > t[k + 1].0 { k += 1 }
        return mix(t[k].1, t[k + 1].1, clampf((h - t[k].0) / (t[k + 1].0 - t[k].0), 0, 1))
    }
    /// chair i: beside it on the street side, and where its cup stands
    private func table(_ s: Spot) -> V2 { s.p + headingVec(s.h) * 0.62 }
    private func x(_ T: Terrasse, _ p: V2) -> Float { simd_dot(p - T.mid, T.t) }
    /// how far from the wall; a second row begins at 1.7 m
    private func z(_ T: Terrasse, _ p: V2) -> Float { simd_dot(p - T.mid, T.out) }
    /// just outside the door
    private func porch(_ T: Terrasse) -> V2 {
        if g.life.district { return home(T).0 }
        return T.mid + T.t * x(T, g.city.doors[T.door].p) + T.out * 0.36
    }
    // Both kinds of terrace place each table immediately before its one or two chairs.
    private func missing(_ s: Spot) -> Bool {
        let i = s.prop
        if i <= 0 || g.broken.isEmpty { return false }
        return g.broken.contains(i) || g.broken.contains(g.city.props[i - 1].kind == 0 ? i - 1 : i - 2)
    }
    private func free(_ c: Cafe) -> [Int] {
        let T = g.city.cafes[c.i]
        return (T.first..<T.last).filter {
            let s = g.city.spots[$0]
            return !g.usedSpots.contains($0) && !c.coming.contains($0) && (g.rain < 0.12 || c.dry[$0 - T.first]) && !missing(s)
        }
    }
    private func partner(_ i: Int, _ T: Terrasse) -> Int? {
        let q = table(g.city.spots[i])
        return (T.first..<T.last).first { $0 != i && dist(table(g.city.spots[$0]), q) < 0.25 }
    }
    /// the way in from the pavement: between planters and parasol to the street side of a chair
    private func route(_ T: Terrasse, _ i: Int) -> [V2] {
        let s = g.city.spots[i], x = self.x(T, s.p), far = (T.first..<T.last).contains { z(T, g.city.spots[$0].p) > 1.7 }
        if g.life.district {
            let depth = row(T)
            let end: Float = x < 0 ? -1 : 1
            let side = end * ((T.first..<T.last).reduce(Float(0)) { max($0, abs(self.x(T, g.city.spots[$1].p))) } + 0.57)
            let outside = T.mid + T.out * (depth + 0.76)
            let beside = s.p + T.out * 0.69
            if z(T, s.p) > depth - 0.1 { return [outside + T.t * x, beside] }
            return [outside + T.t * side, beside + T.t * (side - x), beside]
        }
        if far {
            return z(T, s.p) > 1.7
                ? [s.p + T.out * 1.15, s.p + T.out * 0.60]
                : [
                    T.mid + T.t * (x > 0 ? 0.36 : -0.36) + T.out * 2.75, T.mid + T.t * (x > 0 ? 0.50 : -0.50) + T.out * 1.68,
                    s.p + T.out * 0.60
                ]
        }
        let gap = abs(x) > 1.9 ? x + (x > 0 ? 0.25 : -0.25) : (x > 0 ? 0.62 : -0.62) as Float
        return [T.mid + T.t * gap + T.out * 2.75, T.mid + T.t * gap + T.out * 1.60, s.p + T.out * 0.60]
    }

    private func row(_ t: Terrasse) -> Float {
        (t.first..<t.last).reduce(Float(0)) { max($0, z(t, g.city.spots[$1].p)) }
    }
    /// If the aisle stays blocked, put the order back. Never serve from across the terrace.
    func retry(_ p: Ped, _ m: Mind) {
        guard let c = open.values.first(where: { $0.waiter === p }) else { return }
        for q in c.guests.values where q.state == 1 { q.state = 0 }
        p.fig.carry(nil, 0)
        p.fig.reach(0, nil)
        m.mode = .post
        m.press = .zero
        m.done = nil
        c.job = 0
        c.t = 0
        c.rest = 2
    }
    func welcome(_ i: Int) -> Bool {
        guard g.usedSpots.count < 34, let c = open[i], g.life.trades(g.city.cafes[i].door) else { return false }
        return c.guests.count + c.coming.count < wanted(c, g.city.cafes[i], Cafes.share(g.sky.hour, g.rain))
    }
    func join(_ i: Int, _ p: Ped, _ m: Mind) -> Bool {
        guard welcome(i), let c = open[i], let k = free(c).first(where: { g.props[g.city.spots[$0].prop] != nil && c.cups[$0] == nil })
        else { return false }
        c.coming.insert(k)
        m.lapse = { [weak c] in c?.coming.remove(k) }
        m.mode = .legs
        m.legs = route(g.city.cafes[i], k)
        m.errand = .seat
        m.then = .act
        m.halts = true
        m.turnTo = p.heading
        p.near = (1e9, 0)
        m.done = { [unowned self, weak c] p in
            guard let c, self.g.life.trades(self.g.city.cafes[i].door) else {
                self.home(p)
                return
            }
            self.sit(c, p, k)
        }
        return true
    }

    func isOpen(_ i: Int) -> Bool { open[i] != nil }
    // Only terraces within the range of the loose chairs may be occupied.
    private var closing: [Int] = []
    private func district(_ fresh: Bool, _ dt: Float) {
        let p = g.player.pos
        closing.removeAll(keepingCapacity: true)
        for (i, c) in open {
            let t = g.city.cafes[i]
            if fresh || dist(t.mid, p) > 67 || !g.life.trades(t.door) && c.guests.isEmpty { closing.append(i) }
        }
        for i in closing { close(i, fresh: fresh || dist(g.city.cafes[i].mid, p) > 120) }
        let share = Cafes.share(g.sky.hour, g.rain)
        if fresh || turn % 4 == 0 {
            for dx in -1...1 {
                for dy in -1...1 {
                    let key = TownPaths.key(p + V2(Float(dx), Float(dy)) * 256)
                    guard let town = City.town, town.tiles[key] != nil else { continue }
                    for i in town.street?.terracesByTile[key] ?? [] where open[i] == nil {
                        let t = g.city.cafes[i]
                        guard dist(t.mid, p) < 54, g.life.trades(t.door) else { continue }
                        let c = Cafe(i)
                        c.dry = (t.first..<t.last).map { dry(t, $0) }
                        open[i] = c
                    }
                }
            }
        }
        var room = min(34 - g.usedSpots.count, g.life.streets.vacancies)
        for (i, c) in open {
            let t = g.city.cafes[i]
            let d = dist(t.mid, p)
            if !c.full && room > 0 && d < 54 && (fresh || (turn + i) % 3 == 0) {
                let before = c.guests.count
                if fresh || d > 44 || !(t.first..<t.last).contains(where: { g.seen(g.city.spots[$0].p, 1.2) }) {
                    stock(c, t, share, limit: before + min(room, g.life.streets.vacancies))
                    room -= c.guests.count - before
                }
                c.full = d <= 44 || c.guests.count + c.coming.count >= wanted(c, t, share) || free(c).isEmpty
            }
            run(c, t, share, d, dt, fresh)
        }
    }
    func step(_ dt: Float) {
        beat -= dt
        if beat <= 0 || g.fresh {
            beat = 0.1
            manage(0.1)
        }
        step4 += 1
        let e = Visage.eye
        for c in open.values {
            let far = dist(g.city.cafes[c.i].mid, V2(e.x, e.z)) > 48
            if !far {
                for q in c.guests.values { drink(c, q, dt) }
            } else if (step4 + c.i) % 6 == 0 {
                for q in c.guests.values { drink(c, q, dt * 6) }
            }
            if let w = c.waiter { serve(c, w, dt) }
        }
    }
    /// can the player look at this place from here, or from a few steps further on?
    private func near(_ q: V2) -> Bool {
        let p = g.player.pos, v = g.player.vehicle?.vel ?? g.player.velocity
        if g.city.raycast(p, q) >= 0.99 { return true }
        for o in [V2(9, 0), V2(-9, 0), V2(0, 9), V2(0, -9), v * 1.6]
        where g.city.raycast(p, p + o) >= 0.999 && g.city.raycast(p + o, q) >= 0.99 { return true }
        return false
    }
    private var was = V2(1e9, 1e9), view: [Int: (near: Bool, seen: Bool, at: Float)] = [:]
    /// a terrace has its guests before anybody can see it, from as far away as one sees people at all; from then on they come and go on foot. The nearest ones that can be looked at count, up to so many guests in all
    /// for the tests: everybody was taken away, start again
    func anew() { was = V2(1e9, 1e9) }
    private func manage(_ dt: Float) {
        // fresh: just arrived, by whatever means
        let C = g.city, p = g.player.pos, share = Cafes.share(g.sky.hour, g.rain), fresh = g.fresh || dist(p, was) > 40
        turn += 1
        was = p
        if g.life.district {
            district(fresh, dt)
            return
        }
        if fresh {
            for i in Array(open.keys) { close(i, fresh: true) }
            view = [:]
        }
        for (i, T) in C.cafes.enumerated() where fresh || (i + turn) % 3 == 0 {
            let d = dist(T.mid, p)
            if d > 182 {
                view[i] = nil
                continue
            }
            let q = T.mid + T.out * 1.4, s = g.seen(q, 1.2)
            if s, let c = open[i] { c.last = g.time }
            view[i] = (s || d < 45 || near(q), s, d)
        }
        if fresh || turn % 3 == 0 {
            var sum = 0, keep = Set<Int>()
            for (i, w) in view.sorted(by: {
                ($0.value.seen && open[$0.key] != nil ? 0 : 1, $0.value.at, $0.key) < (
                    $1.value.seen && open[$1.key] != nil ? 0 : 1, $1.value.at, $1.key
                )
            }) where w.near && w.at < 170 || open[i] != nil && w.at < 178 {
                let T = C.cafes[i], n = Int(Float(T.last - T.first) * share)
                if sum + n > Cafes.most && !(w.seen && open[i] != nil) { continue }
                let c =
                    open[i]
                    ?? {
                        let c = Cafe(i)
                        c.dry = (T.first..<T.last).map { dry(T, $0) }
                        open[i] = c
                        return c
                    }()
                c.lost = w.near ? 0 : c.lost + 0.3
                if c.lost > 5 { continue }
                keep.insert(i)
                sum += n
                if !c.full
                    && (fresh
                        || !w.seen && (c.last < 0 || g.time - c.last > 25)
                            && !(T.first..<T.last).contains { g.seen(C.spots[$0].p, 1) || g.seen(C.spots[$0].p, 1.3) })
                {
                    stock(c, T, share)
                    c.full = true
                } else if w.seen {
                    c.full = true
                }
            }
            for i in Array(open.keys) where !keep.contains(i) { close(i) }
        }
        for (i, c) in open { run(c, C.cafes[i], share, dist(C.cafes[i].mid, p), dt, fresh) }
        held.removeAll(keepingCapacity: true)
        for c in open.values { for k in c.guests.keys { held.insert(k) } }
    }
    private func close(_ i: Int, fresh: Bool = false) {
        guard let c = open[i] else { return }
        if !fresh && c.guests.values.contains(where: { !$0.ped.removed && $0.ped.spot == $0.spot && g.seen($0.ped.pos, 1) }) { return }
        if let w = c.waiter, !w.removed, w.mind?.own == true {
            let D = g.city.doors[g.city.cafes[i].door]
            if !fresh && !w.fig.node.isHidden && (g.seen(w.pos, 1) || D.real && g.life.watched(D, w.pos)) { return }
            g.removePed(w)
        }
        for n in c.cups.values { n.removeFromParentNode() }
        if g.life.district { for k in c.guests.keys { held.remove(k) } }
        for q in c.guests.values where q.ped.spot == q.spot && !q.ped.removed { g.removePed(q.ped) }
        open[i] = nil
    }
    func dry(_ T: Terrasse, _ i: Int) -> Bool {
        let s = g.city.spots[i]
        if g.life.district {
            if City.town?.tiles[TownPaths.key(T.mid)]?.paths?.under.contains(i) == true { return true }
            return (g.city.propGrid[City.key(s.p, 40)] ?? []).contains { g.city.props[$0].kind == 3 && dist(g.city.props[$0].p, s.p) < 1.4 }
        }
        return z(T, s.p) <= T.reach || g.city.props.indices.contains(s.prop) && covered(s.p, T)
    }
    private func covered(_ s: V2, _ T: Terrasse) -> Bool {
        let q = T.mid + T.out * 1.95
        return dist(s, q) < 1.5
            && (g.city.propGrid[City.key(q, 40)] ?? []).contains { g.city.props[$0].kind == 3 && dist(g.city.props[$0].p, q) < 0.2 }
    }
    private func wanted(_ c: Cafe, _ T: Terrasse, _ share: Float) -> Int {
        if g.life.district {
            if !g.life.trades(T.door) { return 0 }
            let f = Float(City.town!.street!.guests(g.sky.hour, g.rain)) / 100
            return max(0, Int((f * Float(T.last - T.first)).rounded()))
        }
        let mood: Float = 0.85 + 0.03 * Float((c.i &* 7919) % 10)
        return g.rain > 0.12
            ? Int((Float(c.dry.filter { $0 }.count) * share * 0.5).rounded()) : Int((Float(T.last - T.first) * share * mood).rounded())
    }
    private func stock(_ c: Cafe, _ T: Terrasse, _ share: Float, limit: Int = .max) {
        let want = min(limit, wanted(c, T, share))
        for _ in 0..<12 where c.guests.count < want {
            let f = free(c).filter { k in
                (!g.life.district || g.props[g.city.spots[k].prop] != nil) && !g.vehicles.contains { $0.contains(g.city.spots[k].p, 0.5) }
            }
            if f.isEmpty { return }
            let k = f[g.rng.i(f.count)]
            seat(c, k, here: g.rng.r(5, 150))
            if c.guests.count < want, let m = partner(k, T), f.contains(m), g.rng.chance(0.72) { seat(c, m, here: g.rng.r(5, 150)) }
        }
        for k in c.guests.keys { held.insert(k) }
    }
    private func run(_ c: Cafe, _ T: Terrasse, _ share: Float, _ d: Float, _ dt: Float, _ fresh: Bool) {
        for (k, q) in c.guests where q.ped.spot != k || q.ped.removed {
            if !q.ped.removed { q.ped.fig.clear() }
            c.guests[k] = nil
            if g.life.district { held.remove(k) }
        }
        if !g.broken.isEmpty {
            for (k, q) in c.guests where missing(g.city.spots[k]) { leave(c, q, T) }
            for k in c.cups.keys where missing(g.city.spots[k]) { c.cups.removeValue(forKey: k)?.removeFromParentNode() }
        }
        let want = wanted(c, T, share), all = c.guests.count + c.coming.count, wet = g.rain > 0.12
        if g.life.district && want < all {
            if let q = c.guests.values.max(by: { $0.here < $1.here }) { q.stay = min(q.stay, q.here + 2) }
        }
        if g.life.district && want == 0 {
            for q in c.guests.values { q.stay = min(q.stay, q.here + 0.5) }
        }
        if !g.life.district && all < want && d < 110 {
            c.arrive -= dt
            if c.arrive < 0 {
                c.arrive = invite(c, T) ? g.rng.r(4, 11) : (d < 80 && g.rng.chance(0.3) && fromInside(c, T) ? g.rng.r(5, 14) : 0.8)
            }
        }
        // it rains: whoever sits in the open gets up, some go inside, the others make off
        for q in c.guests.values where wet && !c.dry[q.spot - T.first] {
            if q.flee < 0 { q.flee = g.rng.r(1.5, 16) }
            q.flee -= dt
            if q.flee <= 0 && q.sip < 0 {
                q.flee = 0
                if !g.life.district && g.rng.chance(0.55) && T.door >= 0
                    && (!g.city.doors[T.door].real || c.job != 3 && c.job != 4 && !g.life.busy(T.door))
                {
                    goIn(c, q, T)
                } else {
                    leave(c, q, T)
                }
            }
        }
        if !wet {
            for q in c.guests.values { q.flee = -1 }
        } else if c.guests.count > want, g.rng.chance(0.012),
            let q = c.guests.values.filter({ $0.state == 2 }).min(by: { $0.spot < $1.spot })
        {
            q.stay = min(q.stay, q.here + 0.5)
        }
        // enough of the afternoon spent: pay and go
        for q in c.guests.values where d < 85 {
            q.here += dt
            if q.here > q.stay && q.sip < 0 && q.state == 2 || q.here > q.stay + 60 {
                if !clear(T, q.spot) {
                    q.stay = q.here + 1.5
                    continue
                }
                leave(c, q, T)
                if let m = partner(q.spot, T), let o = c.guests[m] { o.stay = min(o.stay, o.here + 0.8) }
            }
        }
        // somebody has to work here
        if c.waiter == nil || c.waiter!.removed || c.waiter!.mind == nil || !c.waiter!.mind!.own {
            c.waiter = nil
            if g.life.district && (c.guests.isEmpty && c.cups.isEmpty || !g.life.trades(T.door)) { return }
            if (share > 0.04 || !c.guests.isEmpty) && (d < 60 || fresh && d < 90) && T.door >= 0 {
                c.rest -= dt
                if fresh || c.rest < 0 { hire(c, T, fresh) }
            }
        }
    }
    /// nobody gets up into the middle of a crowd
    private func clear(_ T: Terrasse, _ k: Int) -> Bool {
        let q = route(T, k)[0]
        var n = 0
        g.life.near(q, 1.5) { o in if o.spot < 0 { n += 1 } }
        return n < 2
    }
    private func seated(_ c: Cafe, _ p: Ped, _ k: Int) {
        if g.life.district { held.insert(k) }
        p.settle(k, g.city.spots[k], phone: nil)
        p.fig.scan?.served = true
        p.fig.skin.shelter = c.dry[k - g.city.cafes[c.i].first] ? 1 : 0
    }
    private func seat(_ c: Cafe, _ k: Int, here: Float) {
        let s = g.city.spots[k]
        g.usedSpots.insert(k)
        let q = g.spawnPed(.civ, s.p, s.h)
        seated(c, q, k)
        let n = Guest(q, k, g.rng.r(110, 260), g.rng.r(2, 24))
        n.here = here
        if g.life.district && c.guests.isEmpty {
            c.guests[k] = n
            held.insert(k)
            return
        }
        n.state = 2
        c.guests[k] = n
        put(c, k)
    }
    private func put(_ c: Cafe, _ k: Int) {
        if c.cups[k] != nil || missing(g.city.spots[k]) { return }
        let s = g.city.spots[k], q = table(s) - headingVec(s.h) * 0.17 - perp(headingVec(s.h)) * -0.05, n = Thing.node(.pot)
        n.simdPosition = v3(q, (City.town?.stand(q, .infinity) ?? (City.ground(q) + 0.16)) + 0.737)
        n.simdOrientation = simd_quatf(angle: s.h + 2.4, axis: V3(0, 1, 0))
        g.scene.rootNode.addChildNode(n)
        c.cups[k] = n
    }

    /// for tests
    func tell(_ i: Int) -> String {
        guard let c = open[i] else { return "closed" }
        return "guests "
            + c.guests.values.sorted { $0.spot < $1.spot }.map {
                "\($0.spot):\($0.state) \(Int($0.here))/\(Int($0.stay)) s, \($0.sips) sips"
            }.joined(separator: ", ")
            + "; coming \(c.coming.count); cups \(c.cups.count); waiter \(c.waiter.map { w in "job \(c.job) at \(c.at) \(w.mind.map { "\($0.mode)" } ?? "-")" } ?? "none")"
    }

    // MARK: guests
    /// somebody who walks this way decides to have a coffee
    private func invite(_ c: Cafe, _ T: Terrasse) -> Bool {
        let L = g.life
        for pass in 0..<2 {
            for p in g.peds where !p.removed && ((p.mind?.trip?.kind == .seat) == (pass == 0)) {
                guard p.state == .walk, !Life.packed(p.lookId), let m = p.mind, m.mode == .way, m.friend == nil, m.link == nil, !m.own,
                    m.errand == .none || m.errand == .window, pass == 0 || c.guests.isEmpty || p.serial % 3 == 0,
                    let (a, _) = m.way.project(T.mid + T.out * 2.75)
                else { continue }
                let d = m.way.gap(m.a, a) * m.dir
                if d < 4 || d > 26 || dist(m.way.at(a, 0), T.mid) > 7 { continue }
                let f = free(c)
                guard !f.isEmpty else { return false }
                let mates = g.peds.filter { $0.mind?.friend === p }
                if mates.count > 1 || mates.contains(where: { Life.packed($0.lookId) }) { continue }
                var k = f[g.rng.i(f.count)]
                var other = -1
                if !mates.isEmpty {
                    guard let z = f.first(where: { q in partner(q, T).map { f.contains($0) } ?? false }) else { continue }
                    k = z
                    other = partner(z, T)!
                } else if let z = f.first(where: { q in partner(q, T).map { g.usedSpots.contains($0) } ?? true }) {
                    k = z
                }
                m.trip = nil
                c.coming.insert(k)
                if other >= 0 { c.coming.insert(other) }
                let r = route(T, k)
                if let (b, _) = m.way.project(r[0]) { m.goalA = b }
                m.errand = .seat
                m.route = r
                m.lapse = { [weak c] in
                    c?.coming.remove(k)
                    if other >= 0 { c?.coming.remove(other) }
                }
                m.done = { [unowned self, weak c] p in
                    guard let c else {
                        self.home(p)
                        return
                    }
                    self.sit(c, p, k)
                }
                if let q = mates.first {
                    m.begin = { [unowned self, weak c, weak q, weak m] in
                        guard let c, let m else { return }
                        m.lapse = { [weak c] in c?.coming.remove(k) }
                        guard let q, let n = q.mind, !q.removed, n.friend?.mind === m else {
                            c.coming.remove(other)
                            return
                        }
                        n.friend = nil
                        n.legs = self.route(T, other)
                        n.then = .act
                        n.mode = .legs
                        n.halts = true
                        n.pause = 1.1
                        n.turnTo = q.heading
                        n.lapse = { [weak c] in c?.coming.remove(other) }
                        n.done = { [unowned self, weak c] p in
                            guard let c else {
                                self.home(p)
                                return
                            }
                            self.sit(c, p, other)
                        }
                    }
                }
                _ = L
                return true
            }
        }
        return false
    }
    /// between the tables and the house, as the waiter goes
    private func lane(_ T: Terrasse, _ k: Int) -> V2 { T.mid + T.t * x(T, g.city.spots[k].p) + T.out * 0.36 }
    /// somebody who sat inside comes out with their cup in mind for a free chair
    private func fromInside(_ c: Cafe, _ T: Terrasse) -> Bool {
        let f = free(c)
        if f.isEmpty || T.door < 0 { return false }
        let D = g.city.doors[T.door], k = f[g.rng.i(f.count)]
        var clear = true
        if D.real {
            clear = c.job != 3 && c.job != 4 && g.life.canComeOut(T.door)
        } else {
            g.life.near(D.p + D.out * 0.5, 1.2) { _ in clear = false }
        }
        if !clear || c.waiter.map({ dist($0.pos, D.p) < 1.6 }) ?? false { return false }
        let p = g.spawnPed(.civ, D.p - D.out * (D.real ? D.deep : 0.7), headingOf(D.out))
        guard let m = g.life.adopt(p, any: true, empty: D.real) else {
            g.removePed(p)
            return false
        }
        m.trip = nil
        m.errand = .none
        m.own = true
        m.thru = true
        m.legs = [D.p + D.out * 0.80, lane(T, k)]
        m.then = .act
        m.halts = true
        m.mode = .legs
        m.turnTo = p.heading
        m.pause = 0.5
        m.door = T.door
        c.coming.insert(k)
        g.life.doors.hold(T.door, D.real ? 0.8 + D.deep : 1.6)
        m.lapse = { [weak c] in c?.coming.remove(k) }
        m.done = { [unowned self, weak c] p in
            guard let c else {
                self.home(p)
                return
            }
            self.sit(c, p, k)
        }
        return true
    }
    /// gets up and goes inside
    private func goIn(_ c: Cafe, _ q: Guest, _ T: Terrasse) {
        let p = q.ped, s = g.city.spots[q.spot], D = g.city.doors[T.door], k = q.spot
        c.guests[k] = nil
        g.usedSpots.remove(k)
        p.spot = -1
        p.fig.clear()
        p.state = .walk
        guard let m = g.life.adopt(p, empty: D.real) else { return }
        m.trip = nil
        m.errand = .none
        m.door = T.door
        m.own = true
        m.thru = true
        let a = lane(T, k)
        m.ease = (s.p, s.h, mix2(s.p, a, 0.9), headingOf(-T.out), 0, 1.0)
        m.mode = .ease
        m.done = { [unowned self] p in
            guard let m = p.mind else { return }
            m.legs = [D.p + D.out * 0.80, D.p + D.out * 0.2, D.p - D.out * (D.real ? D.deep : 0.85)]
            m.then = .act
            m.halts = false
            m.mode = .legs
            m.pace = 1.5
            m.turnTo = p.heading
            let a = m.way.project(D.p)?.0 ?? m.a
            m.done = { [unowned self] p in self.g.life.browse(p, (a, T.door)) }
        }
    }
    func sit(_ c: Cafe, _ p: Ped, _ k: Int) {
        guard let m = p.mind else { return }
        let s = g.city.spots[k]
        guard !missing(s), !g.life.district || g.usedSpots.count < 34, g.usedSpots.insert(k).inserted else {
            home(p)
            return
        }
        let previous = m.lapse
        m.lapse = { [weak g = self.g] in
            previous?()
            g?.usedSpots.remove(k)
        }
        p.fig.scan?.served = true
        m.brolly = nil
        p.fig.scene = "sit"
        for h in 0..<2 {
            p.fig.carry(nil, h)
            p.fig.reach(h, nil)
        }
        m.ease = (p.pos, p.heading, s.p, s.h, 0, 1.0)
        m.mode = .ease
        m.done = { [unowned self, weak c] p in
            guard let c, !self.missing(s) else {
                self.home(p)
                return
            }
            c.coming.remove(k)
            p.mind?.lapse = nil
            p.mind = nil
            p.speed = 0
            self.seated(c, p, k)
            self.g.life.did["sat down at a café", default: 0] += 1
            c.guests[k] = Guest(p, k, self.g.rng.r(100, 230), self.g.rng.r(3, 9))
        }
    }
    /// the terrace has gone while somebody was on the way to a chair: they walk on
    private func home(_ p: Ped) {
        p.fig.clear()
        guard let m = p.mind else { return }
        m.own = false
        m.errand = .none
        g.life.land(p, m)
    }
    private func leave(_ c: Cafe, _ q: Guest, _ T: Terrasse) {
        let p = q.ped, s = g.city.spots[q.spot]
        c.guests[q.spot] = nil
        if g.life.district { held.remove(q.spot) }
        g.usedSpots.remove(q.spot)
        p.spot = -1
        p.fig.clear()
        guard let m = g.life.adopt(p) else {
            p.state = .walk
            return
        }
        p.state = .walk
        m.ease = (s.p, s.h, s.p + T.out * 0.55 - headingVec(s.h) * 0.05, headingOf(T.out), 0, 1.15)
        m.mode = .ease
        let r = Array(route(T, q.spot).reversed().dropFirst())
        m.done = { [unowned self] p in
            guard let m = p.mind else { return }
            m.legs = r
            m.thru = true
            m.then = .join
            m.mode = .legs
            m.halts = false
            m.turnTo = p.heading
            if self.g.rain > 0.12 { m.wetAt = self.g.rng.r(0.4, 2.5) }
        }
    }
    /// lifts the cup, drinks, puts it back
    private func drink(_ c: Cafe, _ q: Guest, _ dt: Float) {
        let p = q.ped
        if p.spot != q.spot || p.removed || p.state != .stand { return }
        let mate = partner(q.spot, g.city.cafes[c.i]).flatMap { c.guests[$0] }
        if let mate, q.sip < 0, mate.sip < 0, c.job != 2 || c.at != q.spot && c.at != mate.spot {
            Visage.converse(p, mate.ped, g.time)
        }
        let k = g.time * 0.21 + Float(q.spot) * 0.5
        p.fig.scan?.speaks = mate != nil && q.sip < 0 && k - floor(k) < 0.42
        if q.sip < 0 {
            q.next -= dt
            if q.next < 0 && q.state == 2 && c.cups[q.spot] != nil { q.sip = 0 }
            return
        }
        let was = q.sip
        q.sip += dt
        let t = q.sip, k2 = 1 / p.fig.tall, cup = V3(-0.055, 0.815, 0.44) * k2
        if t < 0.55 {
            p.fig.reach(1, cup)
        } else if t < 2.7 {
            if was < 0.55 {
                p.fig.carry(.cup, 1)
                c.cups[q.spot]?.isHidden = true
            }
            if t > 0.9 && t < 2.35 {
                p.fig.sup(1, V3(-0.004, -0.030 - 0.012 * smooth(0.9, 1.5, t), 0.036))
            } else {
                p.fig.reach(1, V3(-0.045, 0.98, 0.32) * k2)
            }
            let q = smooth(1.15, 1.5, t) * smooth(2.35, 2.05, t)
            p.fig.scan?.level[1].simdOrientation = simd_quatf(angle: -0.75 * q, axis: V3(1, 0, 0))
        } else if t < 3.6 {
            p.fig.scan?.level[1].simdOrientation = simd_quatf(angle: 0, axis: V3(1, 0, 0))
            p.fig.reach(1, cup)
        } else {
            p.fig.carry(nil, 1)
            p.fig.reach(1, nil)
            c.cups[q.spot]?.isHidden = false
            q.sip = -1
            q.sips += 1
            q.next = g.rng.r(11, 34)
        }
    }

    // MARK: the waiter
    private func home(_ T: Terrasse) -> (V2, Float) {
        if g.life.district {
            return (T.mid + T.out * (row(T) + 0.79), headingOf(-T.out))
        }
        let e = x(T, g.city.doors[T.door].p), s: Float = e > 0.5 ? -1 : 1
        return (T.mid + T.t * (e + s * 0.88) + T.out * 0.42, headingOf(T.out))
    }
    private func hire(_ c: Cafe, _ T: Terrasse, _ fresh: Bool) {
        let (h, a) = home(T), D = g.city.doors[T.door], out = fresh || !g.seen(h, 1.2)
        if g.life.district && (!out || g.life.streets.vacancies <= 0 || !g.life.streets.free(h, 0.61)) {
            c.rest = 1.2
            return
        }
        var start = out ? h : D.p - D.out * (D.real ? D.deep : 0.6), path: [V2] = []
        if !out && D.real && !g.life.canComeOut(T.door) {
            path = approach(D)
            guard let q = path.popLast() else {
                c.rest = 3
                return
            }
            start = q
            path.reverse()
        }
        let p = g.spawnPed(.civ, start, a, who: 200 + c.i % 3)
        guard let m = g.life.adopt(p, any: true, empty: true) else {
            g.removePed(p)
            return
        }
        p.fig.clear()
        m.own = true
        m.thru = true
        m.pace = 1.45
        m.errand = .none
        m.legs = []
        m.mode = .post
        m.face = a
        c.waiter = p
        c.job = 0
        c.rest = 6
        if !out {
            go(m, p, path + [D.p + D.out * 0.9, h], a)
            if path.isEmpty {
                m.door = T.door
                g.life.doors.hold(T.door, D.real ? 0.8 + D.deep : 2)
            }
        }
    }
    /// When even the back of the doorway is watched, walk in from out of sight along the pavement.
    private func approach(_ D: Door) -> [V2] {
        let q = D.p + D.out * 3.3
        for w in g.life.order {
            guard let (a, u) = w.project(q), abs(u) < 3, dist(w.at(a, u), q) < 1, simd_dot(w.across(a), D.out) > 0.8 else { continue }
            for s in [Float(1), -1] {
                var path = [q]
                for i in 1...10 {
                    let b = a + Float(i * 3) * s
                    guard let r = w.room(b, u, s > 0) else { break }
                    let p = w.at(b, clampf(u, r.0, r.1))
                    path.append(p)
                    if !g.seen(p, 1.2) { return path }
                }
            }
        }
        return []
    }
    private func go(_ m: Mind, _ p: Ped, _ to: [V2], _ face: Float) {
        if m.town != nil {
            p.near = (1e9, 0)
            m.press = .zero
        }
        m.legs = to
        m.then = .act
        m.halts = true
        m.mode = .legs
        m.turnTo = p.heading
        m.face = face
        m.arrived = false
        m.done = { p in
            if p.mind?.town != nil { p.mind?.press = .zero }
            p.mind?.mode = .post
            p.mind?.door = -1
            p.mind?.arrived = true
        }
    }
    /// job: 0 waits by the door, 1 on the way to take an order, 2 listens, 3 goes in, 4 inside, 5 brings the tray, 6 puts the cup down, 7 back to the door, 8 clears a table
    private func serve(_ c: Cafe, _ p: Ped, _ dt: Float) {
        guard let m = p.mind, m.own, !p.removed else { return }
        let T = g.city.cafes[c.i], D = g.city.doors[T.door], k = 1 / p.fig.tall
        c.t += dt
        func beside(_ i: Int) -> (V2, Float) {
            if g.life.district {
                let q = table(g.city.spots[i])
                return (q + T.out * 0.71, headingOf(-T.out))
            }
            let q = table(g.city.spots[i]), a = T.mid + T.t * x(T, q) + T.out * (z(T, q) > 1.7 ? z(T, q) - 0.66 : 0.36)
            return (a, headingOf(q - a))
        }
        /// the second row is reached through the gap before the door
        func way(_ b: V2) -> [V2] {
            if g.life.district {
                let lane = row(T) + 0.71
                let side = (T.first..<T.last).reduce(Float(0)) { max($0, abs(x(T, g.city.spots[$1].p))) } + 0.58
                if abs(z(T, p.pos) - z(T, b)) < 0.2 { return [b] }
                let end = T.mid + T.t * (x(T, b == porch(T) ? p.pos : b) < 0 ? -side : side)
                return [end + T.out * min(lane, z(T, p.pos)), end + T.out * z(T, b), b]
            }
            let e = x(T, D.p), here = z(T, p.pos) > 1.2, there = z(T, b) > 1.2
            if !here && !there { return [b] }
            let a = T.mid + T.t * e + T.out * 1.62, i = T.mid + T.t * e + T.out * 0.45
            return here && there ? [b] : (there ? [i, a, b] : [a, i, b])
        }
        func lift(_ on: Bool) {
            p.fig.carry(on ? .tray : nil, 0)
            p.fig.reach(0, on ? V3(0.235, 1.175, 0.265) * k : nil)
        }
        switch c.job {
        case 0:
            if !m.arrived && m.mode == .legs { return }
            if c.t < c.rest { return }
            if let q = c.guests.values.lazy.filter({ $0.state == 0 && $0.here > 2.5 }).max(by: { $0.here < $1.here }) {
                c.at = q.spot
                let b = beside(q.spot)
                go(m, p, g.life.district ? way(b.0) : [porch(T)] + way(b.0), b.1)
                c.job = 1
            } else if let k = c.cups.keys.first(where: { c.guests[$0] == nil && !c.coming.contains($0) }) {
                c.at = k
                let b = beside(k)
                go(m, p, way(b.0), b.1)
                c.job = 8
                c.t = 0
            }
        case 1:
            if m.arrived {
                c.job = 2
                c.t = 0
            }
        case 2:
            if let q = c.guests[c.at]?.ped {
                Visage.converse(q, p, g.time)
                q.fig.scan?.speaks = c.t > 0.5 && c.t < 3
                p.fig.scan?.speaks = c.t < 0.7
            }
            if c.t > 3.4 {
                p.fig.scan?.speaks = false
                if let q = c.guests[c.at] {
                    q.state = 1
                    if let o = partner(c.at, T).flatMap({ c.guests[$0] }), o.state == 0 { o.state = 1 }
                }
                let path = way(porch(T))
                go(m, p, g.life.district ? path : path + [D.p - D.out * (D.real ? D.deep : 0.85)], headingOf(-D.out))
                c.job = 3
            }
        case 3:
            if dist(p.pos, D.p) < 1.3 { g.life.doors.hold(T.door) }
            if m.arrived {
                p.fig.node.isHidden = !D.real && !g.life.district
                c.job = 4
                c.t = 0
                c.rest = g.rng.r(5, 11)
            }
        case 4:
            if c.t > c.rest {
                p.fig.node.isHidden = false
                if let q = c.guests.values.first(where: { $0.state == 1 }) {
                    c.at = q.spot
                    let b = beside(q.spot)
                    lift(true)
                    go(m, p, [porch(T)] + way(b.0), b.1)
                    c.job = 5
                } else {
                    let h = home(T)
                    go(m, p, [porch(T), h.0], h.1)
                    c.job = 7
                }
                g.life.doors.hold(T.door, D.real ? 0.8 + D.deep : 1.6)
            }
        case 5:
            if dist(p.pos, D.p) < 1.1 { g.life.doors.hold(T.door) }
            if m.arrived {
                c.job = 6
                c.t = 0
            }
        case 6:
            let was = c.t - dt
            if c.t < 0.8 {
                p.fig.reach(1, V3(-0.10, 0.86, 0.44) * k)
            } else if was < 0.8 {
                if let q = c.guests[c.at] {
                    if g.life.district {
                        let other = partner(c.at, T).flatMap { c.guests[$0] }
                        if other?.state != 1 { g.life.streets.served += 1 }
                    }
                    put(c, c.at)
                    q.state = 2
                    q.next = g.rng.r(3, 9)
                }
                p.fig.reach(1, nil)
            } else if c.t > 1.7 {
                if let o = partner(c.at, T), let q = c.guests[o], q.state == 1 {
                    c.at = o
                    c.t = 0
                } else if let q = c.guests.values.first(where: { $0.state == 1 }) {
                    c.at = q.spot
                    let b = beside(q.spot)
                    go(m, p, way(b.0), b.1)
                    c.job = 5
                } else {
                    lift(false)
                    let h = home(T)
                    go(m, p, way(porch(T)) + [h.0], h.1)
                    c.job = 7
                }
            }
        case 7:
            if m.arrived {
                c.job = 0
                c.t = 0
                c.rest = g.rng.r(1, 6)
            }
        default:
            if !m.arrived {
                c.t = 0
                return
            }
            let was = c.t - dt
            if c.t < 0.8 {
                p.fig.reach(1, V3(-0.10, 0.86, 0.44) * k)
            } else if was < 0.8 {
                c.cups[c.at]?.removeFromParentNode()
                c.cups[c.at] = nil
                p.fig.reach(1, nil)
            } else if c.t > 1.3 {
                let h = home(T)
                go(m, p, way(h.0), h.1)
                c.job = 7
            }
        }
    }
}

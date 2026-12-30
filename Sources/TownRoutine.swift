import Foundation
import simd

/// Trips on the loaded part of the walking graph. The next vertex is at the end of nodes.
final class TownRoutine {
    unowned let life: Life, g: Game, town: Town, w: TownWalk
    private var queue = [Int](repeating: 0, count: 96), parent: [Int], distance: [Float]
    private var budget = 0
    var begun = 0, finished = 0, served = 0, entrances = 0, exits = 0
    init(_ life: Life) {
        self.life = life
        g = life.g
        town = City.town!
        w = town.walk!
        parent = Array(repeating: -1, count: w.p.count)
        distance = Array(repeating: 0, count: w.p.count)
    }
    func step(_ dt: Float) {
        budget = 2
        life.cafes.step(dt)
        life.riders.step(dt)
    }
    // At most 74 walkers, the bridge allowance and the former 34 occupied seats.
    var vacancies: Int {
        124 - g.peds.reduce(0) { $0 + ($1.role == .civ && !$1.removed ? 1 : 0) }
    }
    func free(_ q: V2, _ gap: Float = 1.1) -> Bool {
        guard town.here(q), safe(q), town.street?.blocked(q) == false, town.push(q, 0.32) == nil else { return false }
        return !g.peds.contains(where: { dist($0.pos, q) < gap }) && !g.vehicles.contains(where: { $0.contains(q, 0.36) })
    }
    func safe(_ q: V2) -> Bool {
        guard let k = town.what(q) else { return false }
        switch k {
        case .road, .house, .hedge, .water, .open, .none: return false
        default: return true
        }
    }
    private func beginEdge(_ p: Ped, _ m: Mind, _ r: TownRoute, _ a: Int, _ b: Int) {
        guard let e = w.way(a, b) else { return }
        p.block = 0
        p.way = (a, b)
        r.edge = e
        r.start = w.p[a]
        r.d = norm(w.p[b] - r.start)
        r.length = dist(w.p[b], r.start)
        r.masks = town.tiles[TownPaths.key(r.start)]?.paths?.widths[a * w.p.count + b] ?? []
        r.crossing = e.kind == 1
        r.admitted = r.crossing && town.what(r.start) == .road  // no stop halfway
        r.queued = 0
        m.course = r.d
        m.think = 0
        m.stuck = 0
        m.press = .zero
        m.du = 0
        project(p, m, r)
        m.want = m.u
        p.near = (1e9, 0)
    }
    private func project(_ p: Ped, _ m: Mind, _ r: TownRoute) {
        m.a = simd_dot(p.pos - r.start, r.d)
        m.u = simd_dot(p.pos - r.start, perp(r.d))
        p.aside = m.u
    }
    // After a fright the nearest garden path can be several cells away.
    private func pavement(_ p: Ped, _ m: Mind, _ r: TownRoute) -> Bool {
        let near = w.nearest(p.pos, limit: 28)
        guard let edge = near ?? w.nearest(w.spot(p.pos), limit: 1) else { return false }
        let forward = simd_dot(headingVec(p.heading), w.p[edge.b] - w.p[edge.a]) > 0
        beginEdge(p, m, r, forward ? edge.a : edge.b, forward ? edge.b : edge.a)
        if !safe(p.pos) || near == nil || dist(p.pos, edge.foot) > 3 {
            // Allow for the last step stopping just short of the kerb.
            let beyond = edge.foot + norm(edge.foot - p.pos) * 0.35
            var goal = safe(beyond) && town.street?.blocked(beyond) == false ? beyond : edge.foot
            if !safe(goal) {
                for d: Float in [0.6, -0.6, 1.2, -1.2] {
                    let q = edge.foot + perp(r.d) * d
                    if safe(q) && town.street?.blocked(q) == false {
                        goal = q
                        break
                    }
                }
            }
            m.legs = [goal]
            m.then = .join
            m.mode = .legs
            m.halts = true
            m.turnTo = p.heading
        }
        return true
    }
    @discardableResult func adopt(_ p: Ped) -> Mind? {
        let m = Mind(), r = TownRoute()
        if p.block < 0 || w.way(p.way.0, p.way.1) == nil || !safe(p.pos) {
            guard pavement(p, m, r) else { return nil }
        } else {
            beginEdge(p, m, r, p.way.0, p.way.1)
        }
        p.mind = m
        m.town = r
        m.taste = (g.rng.f() + g.rng.f() - 1) * 0.78
        life.pace(p, m)
        if g.rain > 0.12 { m.wetAt = g.rng.r(0.15, 3) }
        m.think = g.rng.r(0, 0.1)
        m.v = p.speed
        return m
    }

    // A new arrival can take a step before the next picture.
    func hidden(_ q: V2, _ d: V2) -> Bool {
        !g.seen(q, 1.2) && !g.seen(q + norm(d) * 0.25, 1.2)
    }
    func enter(_ q: V2, _ i: Int, _ j: Int, _ room: Int, group: Bool = true) -> Int {
        let p = g.spawnPed(.civ, q, headingOf(w.p[j] - w.p[i]))
        p.way = (i, j)
        p.block = 0
        guard let m = adopt(p), let r = m.town else { return 1 }
        m.v = m.pace
        let roll = g.rng.f(), count = min(room, group ? (roll < 0.05 ? 3 : (roll < 0.30 ? 2 : 1)) : 1)
        if count <= 1 { return 1 }
        var made = 1, side: Float = g.rng.chance(0.5) ? 1 : -1
        for _ in 1...2 where made < count {
            let at = q + perp(r.d) * side * 0.77
            defer { side = -side }
            guard r.tier(m.a, side * 0.77, false) > 0, free(at, 0.72), g.arrived || hidden(at, r.d) else { continue }
            let f = g.spawnPed(.civ, at, p.heading)
            f.block = 0
            f.way = p.way
            guard let n = adopt(f) else { continue }
            n.friend = p
            n.side = side
            n.apart = 0.77
            m.led = true
            m.pace = min(m.pace, 1.32)
            n.pace = m.pace
            n.go = r.d * m.pace
            made += 1
        }
        return made
    }
    func comeOut(_ c: V2) -> Bool {
        let k = TownPaths.key(c + V2(g.rng.r(-60, 60), g.rng.r(-60, 60)))
        guard let doors = town.tiles[k]?.paths?.doors, !doors.isEmpty else { return false }
        let a = doors[g.rng.i(doors.count)], q = a.point
        guard dist(q, c) < 96, dist(q, c) > 5, a.open(g.sky.hour), hidden(q, headingVec(a.face + .pi)), free(q) else { return false }
        let p = g.spawnPed(.civ, q, a.face + .pi)
        p.way = (a.from, a.to)
        p.block = 0
        guard let m = adopt(p) else { return false }
        m.legs = [a.foot]
        m.mode = .legs
        m.turnTo = p.heading
        if a.trade != 0 && g.rng.chance(0.4) { p.fig.carry(.bag, 0) }
        exits += 1
        return true
    }
    // Search a bounded neighbourhood, at most twice per picture. Reset only the vertices visited.
    private func plan(_ p: Ped, _ m: Mind, _ r: TownRoute) {
        budget -= 1
        let root = p.way.1, wet = g.rain > 0.12, roll = g.rng.f(), hour = g.sky.hour
        let wantsSeat = !m.led && !Life.packed(p.lookId) && !wet
        let requested: Mind.Errand =
            r.cover ? .shelter : (roll < 0.3 ? .door : (roll < 0.57 ? .seat : (roll < 0.73 ? .bus : (roll < 0.86 ? .window : .stall))))
        var best: Float = 0, place: TownPlace?, end = root, far: Float = 0, count = 1, i = 0
        parent[root] = root
        distance[root] = 0
        queue[0] = root
        while i < count {
            let a = queue[i], d = distance[a]
            i += 1
            guard let map = town.tiles[TownPaths.key(w.p[a])]?.paths else { continue }
            if !m.led || requested == .window {
                for q in map.places[a] ?? [] where q.open(hour) {
                    if r.cover != (q.kind == .shelter) || m.led && q.kind != .window || q.kind == .seat && !wantsSeat { continue }
                    if q.prop >= 0 && g.broken.contains(q.prop) || q.cafe >= 0 && !life.cafes.welcome(q.cafe) { continue }
                    if q.to == parent[a] || d > (r.cover ? 55 : 115) { continue }
                    let value = g.rng.r(0.18, 1) * (q.kind == requested ? 3 : 1) / (1 + abs(d - 24) / 35)
                    if value > best {
                        best = value
                        end = a
                        place = q
                    }
                }
            }
            if d > 115 { continue }
            for edge in w.at[a] where count < queue.count && parent[edge.to] < 0 && edge.kind != 2 {
                if edge.garden && !TownWalk.openGarden(hour) || edge.to == p.way.0 && a == root && w.at[a].count > 1 { continue }
                let b = edge.to, length = d + dist(w.p[a], w.p[b])
                parent[b] = a
                distance[b] = length
                queue[count] = b
                count += 1
                if edge.kind == 0 && place == nil {
                    let value = min(75, length) * g.rng.r(0.55, 1)
                    if value > far {
                        far = value
                        end = b
                    }
                }
            }
        }
        r.nodes.removeAll(keepingCapacity: true)
        if r.cover && place == nil {
            m.hurry = true
            m.pace = min(1.95, m.pace * 1.32)
        }
        r.cover = false
        if let place { r.nodes.append(place.to) }
        var j = end
        while j != root {
            r.nodes.append(j)
            j = parent[j]
        }
        for k in 0..<count { parent[queue[k]] = -1 }
        r.destination = place
        m.trip = Trip(
            kind: place?.kind ?? .none, name: place?.name ?? (r.edge.garden ? "garden" : "further on"), block: end, a: distance[end],
            ref: place?.cafe ?? -1)
    }

    func rejoin(_ p: Ped, _ m: Mind, _ r: TownRoute) {
        m.mode = .way
        m.errand = .none
        m.think = 0
        m.lost = 0
        m.halts = false
        m.thru = false
        m.trip = nil
        r.nodes.removeAll(keepingCapacity: true)
        r.destination = nil
        _ = pavement(p, m, r)
    }
    /// how many metres until the next pavement
    private func over(_ r: TownRoute, _ b: Int) -> Float {
        var s = r.length, a = b
        for n in r.nodes.reversed() {
            guard let e = w.way(a, n), e.kind == 1, town.what(w.p[a]) == .road else { break }
            s += dist(w.p[a], w.p[n])
            a = n
        }
        return s
    }
    func walk(_ p: Ped, _ m: Mind, _ r: TownRoute, _ dt: Float) {
        project(p, m, r)
        if m.trip == nil && budget > 0 { plan(p, m, r) }
        let (a, b) = p.way
        if r.crossing && !r.admitted {
            r.queued += dt
            if m.think <= 0 {
                m.think = 0.15
                m.wantV = m.pace
                let e = r.edge, mid = (w.p[a] + w.p[b]) * 0.5
                let patient = e.node < 0 && r.queued >= 5
                r.admitted =
                    (e.node < 0 || g.townRed(e.node, e.edge) > min(over(r, b) / 1.5, 11))
                    && !g.vehicles.contains { v in
                        guard v.awake && simd_length_squared(v.vel) > 0.25 else { return false }
                        // after a while they go, and whoever can still stop has to
                        if patient && dist(mid, v.pos) > simd_length_squared(v.vel) / 5 + v.hl + 3 { return false }
                        let q = mid - v.pos, t = clampf(simd_dot(q, v.vel) / max(0.1, simd_length_squared(v.vel)), 0, 2.8)
                        return dist(closestOnSeg(w.p[a], w.p[b], v.pos + v.vel * t).0, v.pos + v.vel * t) < v.hl + 0.55
                    }
            }
            if !r.admitted {
                m.v = 0
                life.turn(p, headingOf(r.d) + sin(g.time * 2.2) * 0.92, 2.4, dt)
                return
            }
        }
        if r.nodes.isEmpty, let q = r.destination, q.from == a && q.to == b && m.a >= simd_dot(q.foot - r.start, r.d) - 0.38 {
            visit(p, m, r, q)
            return
        }
        if m.a >= r.length - min(0.16, r.length * 0.3) {
            if m.trip == nil { return }
            if let next = r.nodes.popLast() {
                beginEdge(p, m, r, b, next)
            } else {
                m.trip = nil
                let onward = w.at[b].first { $0.to != a && $0.kind == 0 && (!$0.garden || TownWalk.openGarden(g.sky.hour)) }
                beginEdge(p, m, r, b, onward?.to ?? a)
            }
            return
        }
        if m.think <= 0 {
            m.think = 0.1
            let space = r.room(m.a + 1, m.u, false, 1) ?? (-0.12, 0.12)
            life.steer(p, m, r, r.d, perp(r.d), 1, false, space)
            if r.crossing { m.wantV = max(1.5, m.wantV) }
            if !r.crossing && !m.led && !m.hurry && g.rain < 0.1 && m.brolly == nil && r.length - m.a > 2 && g.rng.chance(0.00085) {
                let smoke = g.rng.chance(0.32)
                visit(
                    p, m, r,
                    TownPlace(
                        kind: smoke ? .smoke : .phone, name: smoke ? "smoke" : "phone", point: r.at(m.a + 0.6, space.1),
                        face: headingOf(-perp(r.d))))
                return
            }
        }
        life.glide(p, m, r, dt)
    }
    func keep(_ p: Ped, _ m: Mind, _ r: TownRoute, _ old: V2, _ dt: Float) {
        if m.mode == .ease || m.mode == .rest && m.errand == .seat { return }
        if let f = m.friend {
            let delta = p.pos - f.pos
            if len(delta) < 0.54 {
                let out = len(delta) < 0.01 ? perp(headingVec(f.heading)) * m.side : norm(delta)
                p.pos = f.pos + out * 0.54
            }
        }
        if p.pos != old {
            if let z = town.push(p.pos, 0.29, y: p.y) { p.pos = z.0 }
            let route = m.friend?.mind?.town ?? r
            func allowed(_ q: V2) -> Bool {
                if !safe(q) {
                    guard route.crossing && route.admitted, town.what(q) == .road else { return false }
                    let foot = closestOnSeg(route.start, w.p[route.edge.to], q).0
                    if dist(q, foot) > route.edge.wide / 2 + 0.35 { return false }
                }
                return town.street?.blocked(q) != true
                    && !g.vehicles.contains { !$0.awake && simd_distance_squared($0.pos, q) < 64 && $0.contains(q, 0.26) }
            }
            if !allowed(p.pos) {
                if allowed(old) {
                    p.pos = old
                } else if m.mode == .way && !route.crossing && !safe(old) {
                    m.friend = nil
                    life.land(p, m)
                    return
                }
            }
        }
        // A companion at the kerb may have nowhere to step back.
        if m.led && p.pos != old {
            life.near(p.pos, 0.52) { o in
                if o.mind?.friend === p && dist(o.pos, p.pos) < dist(o.pos, old) { p.pos = old }
            }
        }
        if let f = m.friend {
            if dist(f.pos, p.pos) > 3.6 || f.mind == nil {
                m.friend = nil
                life.land(p, m)
            }
            return
        }
        if m.mode != .way && m.mode != .legs || r.crossing && !r.admitted {
            r.still = 0
            return
        }
        // Tiny bridge segments can change the target every step without anybody getting past.
        if dist(p.pos, r.anchor) > 0.65 {
            r.anchor = p.pos
            r.still = 0
        } else if m.mode == .way && !r.crossing && !m.own {
            r.still += dt
            if r.still > 1.7 + Float(p.serial % 7) * 0.12 {
                r.still -= 0.6
                var count = 0
                life.near(p.pos, 2.25) { o in
                    if o !== p && o.speed < 0.45 { count += 1 }
                }
                if count >= 2 {
                    r.still = 0
                    spread(p, m, r)
                    return
                }
            }
        }
        let d = m.mode == .way ? r.length - m.a : dist(p.pos, m.legs.first ?? p.pos)
        if d < p.near.0 - 0.15 { p.near = (d, 0) } else { p.near.1 += dt }
        if p.near.1 > 4.5 {
            if m.own {
                life.cafes.retry(p, m)
                p.near = (1e9, 0)
            } else {
                life.land(p, m)
                if m.mode == .way && p.way.0 >= 0 { beginEdge(p, m, r, p.way.1, p.way.0) }
            }
        }
    }
    private func spread(_ p: Ped, _ m: Mind, _ r: TownRoute) {
        if m.led {
            for q in g.peds where q.mind?.friend === p {
                if let follower = q.mind {
                    follower.friend = nil
                    life.land(q, follower)
                }
            }
            m.led = false
        }
        let d = r.d
        for angle: Float in [0, 0.8, -0.8, 1.57, -1.57, 3.14, 2.35, -2.35] {
            let step = (d * cos(angle) + perp(d) * sin(angle)) * 0.65
            guard free(p.pos + step, 0.51), free(p.pos + step * 2, 0.65), free(p.pos + step * 3, 0.8) else { continue }
            life.land(p, m)
            m.legs = [p.pos + step * 3]
            m.mode = .legs
            m.then = .join
            m.turnTo = headingOf(step)
            return
        }
        m.trip = nil
        beginEdge(p, m, r, p.way.1, p.way.0)
        // No clear side step. Pass single file with less space between umbrellas.
        r.still = 0.8
        m.stuck = 2
    }
    private func visit(_ p: Ped, _ m: Mind, _ r: TownRoute, _ q: TownPlace) {
        guard q.open(g.sky.hour), q.prop < 0 || !g.broken.contains(q.prop),
            !g.peds.contains(where: { $0 !== p && dist($0.pos, q.point) < 0.62 })
        else {
            rejoin(p, m, r)
            return
        }
        if q.kind != .bus && q.kind != .seat {
            var waiting = 0
            life.near(q.point, 1.5) { o in
                if o !== p && o.mind?.mode == .rest { waiting += 1 }
            }
            if waiting >= 2 {
                rejoin(p, m, r)
                return
            }
        }
        if q.cafe >= 0 {
            if !life.cafes.join(q.cafe, p, m) { rejoin(p, m, r) }
            return
        }
        r.destination = q
        m.press = .zero
        m.errand = q.kind
        m.goal = q.point
        m.face = q.face
        m.rest = g.rng.r(6, 19)
        if q.kind == .shelter || q.kind == .bus {
            m.part = g.rng.i(3)
            m.rest = g.rng.r(24, 65)
        }
        if q.kind == .door { m.rest = g.rng.r(1, 3) }
        m.mode = .legs
        m.then = .rest
        m.legs = [q.point]
        m.turnTo = p.heading
        m.lit = false
        m.think = 0
        p.near = (1e9, 0)
    }
    func begin(_ p: Ped, _ m: Mind) {
        m.press = .zero
        begun += 1
        guard let q = m.town?.destination, let seat = q.seat else { return }
        if g.rain > 0.12 || !safe(seat) || q.prop >= 0 && g.props[q.prop] == nil
            || g.peds.contains(where: { $0 !== p && dist($0.pos, seat) < 0.65 }) || g.vehicles.contains(where: { $0.contains(seat, 0.35) })
        {
            m.rest = 0
            return
        }
        m.mode = .ease
        m.rest = g.rng.r(18, 46)
        m.ease = (p.pos, p.heading, seat, q.face, 0, 1)
        p.fig.scene = "sit"
        m.done = { p in p.mind?.mode = .rest }
    }
    func finish(_ p: Ped, _ m: Mind, _ r: TownRoute) {
        finished += 1
        if m.errand == .door, r.destination?.open(g.sky.hour) == true, !g.seen(p.pos, 1.2) {
            entrances += 1
            g.removePed(p)
            return
        }
        if p.fig.scene == "sit" {
            p.fig.scene = nil
            m.mode = .ease
            m.ease = (p.pos, p.heading, m.goal, m.face, 0, 1)
            m.done = { [unowned self] p in
                if let m = p.mind { self.life.land(p, m) }
            }
            if g.rain > 0.12 { m.wetAt = 1.4 }
            return
        }
        life.land(p, m)
    }
}

import Foundation
import simd

extension Game {
    /// A nose or a tail sticking out from behind a house counts too.
    func patrolSeen(_ p: V2, _ u: V2) -> Bool {
        if seen(p, 1.7) { return true }
        let a = u * 2.6, b = perp(u) * 1.1
        return seen(p + a + b, 1.7) || seen(p + a - b, 1.7) || seen(p - a + b, 1.7) || seen(p - a - b, 1.7)
    }
    /// who got out of this patrol and can still walk
    func crew(_ v: Vehicle) -> [Ped] { peds.filter { $0.homeCar === v && !$0.out && !$0.removed } }
    /// an officer whose car stands there and waits: only `police` takes care of the two
    func onDuty(_ p: Ped) -> Bool {
        p.role == .cop && !p.out
            && p.homeCar.map { !$0.dead && $0.driver == nil && $0 !== player.vehicle && $0.node.parent != nil } ?? false
    }
    /// On foot now and at the wheel a moment later, that must happen where nobody sees either of the two, nor just behind the player's back.
    func unwatched(_ v: Vehicle, _ crew: [Ped]) -> Bool {
        !patrolSeen(v.pos, v.fwd)
            && crew.allSatisfy { (dist($0.pos, v.pos) < 4.5 || dist($0.pos, player.pos) > 20) && !seen($0.pos, 1) && !seen($0.pos, 1.7) }
    }
    /// The search is over while somebody is still out on foot: the siren stops, the crew walks back, and once nobody looks they drive on.
    func standDown(_ v: Vehicle) {
        if v.mission { return }
        v.siren = false
        let c = crew(v)
        if c.isEmpty || !unwatched(v, c) { return }
        for p in c { removePed(p) }
        peds.removeAll { $0.removed }
        riders.wait(v, false)
        v.wake()
        resume(v)
    }
    /// an ordinary patrol again, part of the traffic
    func resume(_ v: Vehicle) {
        v.siren = false
        if let n = city.roads.nearestEdge(v.pos) {
            let e = city.roads.edges[n.0]
            let to = simd_dot(v.fwd, city.roads.nodes[e.b].p - city.roads.nodes[e.a].p) > 0 || e.oneway ? e.b : e.a
            v.driver = Driver(.cruise, seed: v.id)
            v.driver!.start(city, n.0, to: to, lane: 0)
        }
    }
    var footArrest: Bool { level == 1 && player.vehicle == nil && simd_length_squared(player.velocity) < 0.25 }
    /// The junctions a fleeing car comes to if she keeps straight on, and how far away each is.
    private func junctionsAhead(_ reach: Float) -> [(node: Int, from: Int, away: Float)] {
        let R = city.roads
        guard let near = R.nearestEdge(player.pos), near.2 < 12 else { return [] }
        var edge = near.0, d = len(player.velocity) > 2 ? norm(player.velocity) : headingVec(player.heading),
            r: [(node: Int, from: Int, away: Float)] = []
        var node = simd_dot(R.nodes[R.edges[edge].b].p - R.nodes[R.edges[edge].a].p, d) > 0 ? R.edges[edge].b : R.edges[edge].a
        var away = dist(player.pos, R.nodes[node].p)
        while away < reach && r.count < 12 {
            r.append((node, edge, away))
            d = norm(R.nodes[node].p - R.nodes[R.other(edge, node)].p)
            let next = R.nodes[node].edges.filter { $0 != edge && !R.edges[$0].dead }
                .map { ($0, simd_dot(norm(R.nodes[R.other($0, node)].p - R.nodes[node].p), d)) }.max { $0.1 < $1.1 }
            guard let next, next.1 > 0.6 else { break }
            edge = next.0
            node = R.other(edge, node)
            away += R.edgeLen(edge)
        }
        return r
    }
    /// A place in a side street ahead of her, out of sight, from where a patrol comes out before she is past: the nearest one it can still make.
    private func ambush(_ free: (V2, V2) -> Bool) -> (q: V2, u: V2)? {
        let R = city.roads, speed = len(player.velocity)
        let ways = junctionsAhead(280)
        for (i, j) in ways.enumerated() where j.away > max(55, speed * 3) {
            let c = R.nodes[j.node].p, onward = i + 1 < ways.count ? ways[i + 1].from : -1
            for k in R.nodes[j.node].edges where k != j.from && k != onward {
                let e = R.edges[k], out = norm(R.nodes[R.other(k, j.node)].p - c), L = R.edgeLen(k)
                if e.dead || L < 30 || e.oneway && e.b != j.node { continue }
                let u = -out, side = perp(u) * (Driver.offs(e)[0] + (e.b == j.node ? e.shift : -e.shift))
                for back in stride(from: Float(18), to: min(L - 8, 46), by: 7) where free(c + out * back + side, u) {
                    return (c + out * back + side, u)
                }
            }
        }
        return nil
    }
    func patrol(_ replacing: Bool) -> Bool {
        let near = footArrest && patrolMiss < 10
        let R = city.roads, P = player.pos, moving = len(player.velocity) > 5,
            f = moving ? norm(player.velocity) : headingVec(player.heading)
        // By road it can be much further than through the air, above all at the river: of the places found the one with the shortest drive.
        var best: (way: Float, q: V2, u: V2)?, found = 0
        func free(_ q: V2, _ u: V2) -> Bool {
            if vehicles.contains(where: { o in
                let b = o.pos - q
                return simd_length_squared(b) < 64 || abs(simd_dot(b, perp(u))) < o.hw + 1.3 && abs(simd_dot(b, u) - 6) < o.hl + 9
            }) || peds.contains(where: { dist($0.pos, q) < 5 }) {
                return false
            }
            return !patrolSeen(q, u)
        }
        if City.town != nil && player.vehicle != nil, let a = ambush({ free($0, $1) && city.resolve($0, 1) == nil }) {
            best = (0, a.q, a.u)
        }
        for i in 0..<(City.town == nil || near ? 12 : 24) where best?.way != 0 {
            let cut = !near && (replacing || moving && i < 8), a = rng.r(-1.57, cut ? 1.57 : 4.71),
                p = P + (f * cos(a) + perp(f) * sin(a)) * (near ? rng.r(36, 60) : rng.r(95, 165))
            guard let n = R.nearestEdge(p), R.edgeLen(n.0) > (City.town?.rim == nil ? 30 : 16) else { continue }
            let e = R.edges[n.0], A = R.nodes[e.a].p, B = R.nodes[e.b].p, d = norm(B - A)
            let u = e.oneway || simd_dot(d, P - n.1) > 0 ? d : -d,
                q =
                    A + d * clampf(simd_dot(n.1 - A, d), min(12, dist(A, B) / 2), max(dist(A, B) - 12, dist(A, B) / 2)) + perp(u)
                    * (Driver.offs(e)[0] + (u == d ? e.shift : -e.shift))
            if dist(q, P) < (near ? 32 : 70) || dist(q, P) > (near ? 58 : 175) || cut && simd_dot(q - P, f) < 0 || !free(q, u) {
                continue
            }
            if City.town != nil && (e.dead || city.resolve(q, 1) != nil || !leads(q)) { continue }
            // Even if traffic stops the patrol here, the officer must be within running distance.
            if near && city.raycast(q, P, any: true) < 0.995 {
                let path = R.route(q, P)
                if zip(path, path.dropFirst()).reduce(Float(0), { $0 + dist($1.0, $1.1) }) > 80 { continue }
            }
            if City.town == nil || near {
                best = (0, q, u)
                break
            }
            let path = R.route(q, P + player.velocity * 4)  // where she will be: whoever starts behind her never catches up in the corners
            if path.count < 3 { continue }
            let way = zip(path, path.dropFirst()).reduce(Float(0)) { $0 + dist($1.0, $1.1) }
            if way < best?.way ?? .infinity { best = (way, q, u) }
            found += 1
            if found == 5 || way < 190 { break }
        }
        // Far round by road they only sit in traffic. For two seconds look for something closer.
        if let best, near || City.town == nil || best.way < 200 || patrolMiss > 6 {
            let v = spawnCar(.police, 0, best.q, headingOf(best.u))
            chase(v)
            v.vel = best.u * (near ? 8 : 12)
            patrolMiss = 0
            return true
        }
        patrolMiss = near || best != nil ? patrolMiss + 1 : 0
        return false
    }
}

final class Pursuit {
    static func leaveCar(_ distance: Float, _ speed: Float, _ foot: Bool) -> Bool {
        speed < 10 && distance < (foot && speed < 4 ? 60 : (speed < 1 ? 32 : 19))
    }
    private var anchor = V2(1e9, 1e9), since: Float = 0
    /// Reversing and coming back to the same bumper is no progress.
    func stalled(_ p: V2, _ t: Float, visible: @autoclosure () -> Bool) -> Bool {
        if dist(p, anchor) > 10 {
            anchor = p
            since = t
        }
        if t - since < 1 { return false }
        if visible() {
            since = t
            return false
        }
        return t - since >= 4
    }

    /// The interval in which the two lengths overlap. Check both widths throughout the move across and the run alongside.
    struct Block {
        var x0, x1, y0, y1, along, across: Float
        var why: String
        func hits(_ side: Float, _ speed: Float, _ end: Float, _ span: Float = 1) -> Bool {
            let closing = speed - along
            var a: Float = 0, b = end
            if abs(closing) < 0.01 {
                if x0 > 0 || x1 < 0 { return false }
            } else {
                let l = x0 / closing, h = x1 / closing
                a = max(0, min(l, h))
                b = min(end, max(l, h))
                if a > b { return false }
            }
            func y(_ t: Float) -> Float { side * min(t / span, 1) - across * t }
            let l = y(a), h = y(b), m = y(clampf(span, a, b))
            return min(l, h, m) <= y1 && max(l, h, m) >= y0
        }
    }
    var boxed = false
    private var blocks: [Block] = [], think: Float = 0, cap: Float = 99, aim: V2? = nil, reason = "", backing = false
    func back(_ v: Vehicle, _ g: Game, _ dt: Float) -> Bool {
        if !backing {
            think = 0
            backing = true
        }
        think -= dt
        if think > 0 { return true }
        think = 0.1
        let need = 0.6 + max(0, -v.speed) * 0.5
        return g.traffic.room(v, -1, need) >= need
    }
    func drive(_ d: Driver, _ v: Vehicle, _ g: Game, _ dt: Float, _ target: inout V2, _ want: inout Float) {
        if backing {
            think = 0
            backing = false
        }
        think -= dt
        let brake = v.c.of.ride.brake * 0.85 * (1 - (1 - City.wetGrip) * g.wet)
        if think <= 0 {
            think += 0.1
            look(v, g, target, brake)
        }
        if let aim { target = aim }
        want = min(want, cap)
        let distance = dist(v.pos, g.player.pos)
        if distance < 60 && g.footArrest {
            want = min(want, (2 * brake * max(0, distance - 38)).squareRoot())
        } else if len(g.player.velocity) < 5 && g.player.vehicle?.kind != .bus {
            want = min(want, (49 + 2 * brake * max(0, distance - 19)).squareRoot())
        }
        if v.speed < -0.6 { want = max(2, want) }
        if g.testing {
            d.why =
                !reason.isEmpty ? reason : (abs(v.speed) < 1 && v.throttle > 0 ? "blocked" : (want < d.limit ? "approach/turn" : "clear"))
        }
    }

    private func look(_ v: Vehicle, _ g: Game, _ target: V2, _ brake: Float) {
        boxed = false
        aim = nil
        cap = 99
        reason = ""
        blocks.removeAll(keepingCapacity: true)
        let R = g.city.roads, p = v.pos, f = v.fwd, sp = max(v.speed, 8), look = 5 + sp * 0.36, dir = norm(target - p)
        var u = f, now: Float = 0, half: Float = 0, lanes: [Float] = []
        if let n = R.nearestEdge(p) {
            let e = R.edges[n.0], a = R.nodes[e.a].p, b = R.nodes[e.b].p, t = norm(b - a), way = simd_dot(f, t) > 0 ? t : -t
            if simd_dot(f, way) > 0.84 && simd_dot(dir, way) > 0.75 {
                u = way
                now = simd_dot(p - n.1, perp(u))
                half = e.w * 0.5 - v.hw - 0.6
                if e.cls == 4 || simd_dot((way == t ? b : a) - p, u) > look + 0.18 * sp + v.hl { lanes = Driver.offs(e) }
            }
        }
        let r = perp(u), w = v.hw + 0.44, end = max(1.6, sp / (2 * brake) + 0.35), range = max(120, sp * end + 18)
        for o in g.vehicles where o !== v && o !== g.player.vehicle && simd_distance_squared(p, o.pos) < range * range {
            let b = g.traffic.box(o, p, u), along = simd_dot(o.vel, u),
                pad = (o.driver?.cruise?.yieldUntil ?? 0) > g.time && sp < 10 ? v.hw + 0.18 : w
            if b.1 < -v.hl - 1 && along < sp || b.0 > v.hl + (sp - along) * end && b.0 > v.hl { continue }
            var why =
                o.driver == nil
                ? "parked"
                : (o.away || (o.driver?.cruise?.stopped ?? 0) > 0
                    ? "delivery/stop" : (along < -1 ? "oncoming" : (o.speed < 0.5 ? "queue" : "traffic")))
            if g.testing && why == "queue", let d = o.driver, !d.why.isEmpty && d.cruise != nil { why += " (" + d.why + ")" }
            blocks.append(
                Block(x0: b.0 - v.hl, x1: b.1 + v.hl, y0: b.2 - pad, y1: b.3 + pad, along: along, across: simd_dot(o.vel, r), why: why))
        }
        for o in g.peds where !o.removed && o.state != .air && simd_distance_squared(p, o.pos) < range * range {
            let q = o.pos - p, x = simd_dot(q, u), y = simd_dot(q, r)
            if x < -v.hl || x > sp * end + 18 || abs(y) > 22 { continue }
            let vel = o.mind?.vel ?? headingVec(o.heading) * o.speed
            blocks.append(
                Block(
                    x0: x - v.hl - 0.5, x1: x + v.hl + 0.5, y0: y - w - 0.5, y1: y + w + 0.5, along: simd_dot(vel, u),
                    across: simd_dot(vel, r), why: "person"))
        }
        let side = simd_dot(dir, r) * min(look, dist(target, p)), home = half > 0 ? clampf(now + side, -half, half) - now : 0
        func road(_ s: Float, _ t: Float = 1) -> Bool {
            let a = p + u * ((look + 0.18 * sp) * t + v.hl) + r * s
            return R.onRoad(a + r * w) && R.onRoad(a - r * w) && g.city.resolve(a, w) == nil
        }
        if !lanes.isEmpty && abs(home - side) > 0.01 { aim = p + u * look + r * home }
        if simd_dot(f, dir) < 0 {
            aim = p + dir * 5
            cap = 8
            reason = "turning"
        }
        var first = -1, near = Float.greatestFiniteMagnitude  // an index: an optional Block here breaks the optimiser of Swift 6.1
        for (i, b) in blocks.enumerated() where b.x0 < near && b.x1 > 0 && b.hits(home, sp, end) {
            first = i
            near = b.x0
        }
        if first >= 0 {
            let b = blocks[first]
            if half > 0 && (!lanes.isEmpty || b.why != "person") {
                let l = min(look + 0.18 * sp, max(6, b.x0)), t = l / (look + 0.18 * sp)
                func clear(_ s: Float) -> Bool {
                    let drift = simd_dot(v.vel, r) * (s < 0 ? -1 : 1), span = clampf(abs(s) / max(0.1, abs(s) + drift), 0.35, 1.5)
                    let time = max(span, (4 * abs(s) / brake).squareRoot())
                    return abs(now + s) <= half && abs(s) <= 4.8 && !blocks.contains { $0.hits(s, sp, end, time) } && road(s, t)
                        && road(s * 0.5, t * 0.5)
                }
                var best: Float? = nil, cost = Float.infinity
                for offset in [now, Float(0), now + b.y0 - 0.55, now + b.y1 + 0.55] + lanes + lanes.map({ -$0 }) {
                    let s = offset - now
                    let price = abs(s) + (s > 0 ? 0.6 : 0)
                    if price < cost && clear(s) {
                        best = s
                        cost = price
                    }
                }
                if let best {
                    aim = p + u * l + r * best
                    reason = "passing"
                    cap = min((brake * l * l / max(2 * abs(best), 0.1)).squareRoot(), sp < 10 ? 9 : sp)
                    return
                }
            }
            if b.x0 < 10 && half > 0 && b.why != "person" && road(0) { aim = p + u * look }
            let lead = max(0, b.along), gap = max(0, b.x0 - (lead < 1 ? (b.why == "person" ? 6 : 10) : 1.5) - sp * 0.12)
            cap = min(cap, (lead * lead + 2 * brake * gap).squareRoot())
            reason = b.why
            boxed = gap == 0 && lead < 1 && b.why != "person"
        }
        if !road(home) {
            let nose = p + f * (v.hl + 3), edge = perp(f) * v.hw
            if !R.onRoad(nose + edge) || !R.onRoad(nose - edge) {
                if let n = R.nearestEdge(nose) { aim = n.1 }
                cap = min(cap, 4)
            } else {
                cap = min(cap, 9)
            }
            if reason.isEmpty { reason = "kerb" }
        }
    }
}

import QuartzCore
import simd
import Foundation

/// What the game asks of a real town so that nobody ends up where nobody can be: getting out of cars, waking up, coming back from the river, police on foot.
extension Town {
    /// surveyed ground that holds a person: not the river, not a house, not the land beyond the fence
    func ashore(_ p: V2) -> Bool {
        guard let (l, q) = lay(p), let k = l.what(q), k != .none, k != .hedge, k != .water else { return false }
        if k == .house { return l.covered(q) != nil }
        if k == .open {
            if file.wholeSixth {
                guard let i = l.low.find(q) else { return false }
                let a = Int(l.low.area[i])
                if !l.real.indices.contains(a) || !l.real[a] { return false }
            }
            return l.deep(q).map { $0 != .water && $0 != .none } ?? false
        }
        return invented || known(p)
    }
    // Check the ground at the height of the car, including below a bridge.
    func canExit(_ v: Vehicle, at p: V2) -> Bool {
        let y: Float
        if file.wholeSixth {
            guard let h = tread(p, v.y) else { return false }
            y = h
        } else {
            y = stand(p, v.y)
        }
        return abs(y - v.y) <= 1.2 && ray(v.pos, p, v.y + 0.3, y + 0.3) >= 0.999
    }
    /// a way for people on foot, along any street
    func walkway(_ a: V2, _ b: V2) -> [V2] { foot(a, b) ?? [a, b] }
}
extension Game {
    func townCrowd(_ c: V2, _ target: Int, _ cells: [Int], _ visitors: Int, _ bridge: Bool) {
        guard let t = City.town, let w = t.walk, let street = t.street else { return }
        let crowd = life.streets
        life.weather(0.1)
        var room = target
        for p in peds where p.role == .civ && p.spot < 0 { room -= 1 }
        if room < 0,
            let p = peds.first(where: {
                $0.role == .civ && !$0.mission && $0.state == .walk && $0.mind?.own == false && !w.garden($0.way.0, $0.way.1)
                    && !inView($0.pos) && dist($0.pos, c) > 30
            })
        {
            removePed(p)
        }
        if room <= 0 { return }
        let arriving = newHere > 0
        var left = min(room, visitors)
        if left > 0 {
            for _ in 0..<(arriving ? 40 : 12) {
                if left <= 0 { break }
                let (q, i, j) = w.inGarden(cells, &rng), d = dist(c, q)
                guard d > (arriving ? 6 : 20), d < 82, arrived || crowd.hidden(q, w.p[j] - w.p[i]), crowd.free(q, 1.6) else { continue }
                let n = crowd.enter(q, i, j, left)
                room -= n
                left -= n
            }
        }
        room -= max(0, left)
        if room > 0 && rng.chance(0.45) && crowd.comeOut(c) { room -= 1 }
        var made = 0
        for _ in 0..<(arriving ? 40 : 12) {
            if room <= 0 || made >= (arriving ? 12 : 2) { break }
            let a = rng.r(0, 6.283)
            guard let (q, i, j) = w.any(c + headingVec(a) * rng.r(arriving ? 6 : 20, 112), &rng),
                !w.garden(i, j)
            else { continue }
            let d = dist(q, c)
            guard d > (arriving ? 6 : 20), d < 135,
                arrived || crowd.hidden(q, w.p[j] - w.p[i]), d < 65 || inView(q),
                rng.chance(max(street.lively(q), bridge && t.bridges.contains { $0.holds(q) } ? 0.8 : 0)),
                crowd.free(q)
            else { continue }
            let n = crowd.enter(q, i, j, room)
            made += n
            room -= n
        }
    }

    /// a place beside a vehicle where one can stand and that no wall, fence or parapet cuts off: the driver's side first, then the other side, behind, in front
    func wayOut(_ v: Vehicle, _ prefer: V2? = nil) -> V2? {
        guard let t = City.town else { return nil }
        let r = perp(v.fwd), a = v.hw + 0.75, b = v.hl + 0.7
        let c: V2 = v.fwd * (v.hl * 0.6), s: V2 = r * a, e: V2 = v.fwd * b, all: [V2] = [-s, s, -s - c, s - c, c - s, s + c, -e, e]
        for d in (prefer.map { [$0 - v.pos] } ?? []) + all {
            let q0 = v.pos + d
            var q = q0
            for _ in 0..<3 { if let z = city.resolve(q, 0.34, y: v.y) { q = z.0 } }
            if dist(q, q0) > 0.5 || (!t.invented && !t.ashore(q)) || v.out(q, 0.23) != nil
                || peds.contains(where: { $0.homeCar === v && dist($0.pos, q) < 0.65 })
                || vehicles.contains(where: { $0 !== v && abs($0.y - v.y) < 2 && dist($0.pos, q) < 8 && $0.contains(q, 0.2) })
            {
                continue
            }
            if !t.canExit(v, at: q) { continue }
            if let z = city.resolve(q, 0.34, y: v.y), dist(z.0, q) > 0.1 { continue }
            return q
        }
        return nil
    }
    /// nothing one does in one picture carries one over a wall
    func held(_ from: V2) {
        let P = player
        guard let t = City.town, from != P.pos, dist(from, P.pos) < 4 else { return }
        if city.raycast(from, P.pos, y0: t.stand(from, P.y) + 0.3, y1: t.stand(P.pos, P.y) + 0.3) < 0.999 {
            P.pos = from
            P.velocity = .zero
        }
    }
    /// whoever got into the river, into a wall or beyond the fence stands again where all was well
    func comeBack(_ dt: Float) {
        guard let t = City.town, t.rim != nil, mode == .play else { return }
        let P = player, p = P.vehicle?.pos ?? P.pos
        if t.ashore(p) || t.tread(p, P.vehicle?.y ?? P.y) != nil {
            lostT = 0
            goodT += dt
            if goodT > 0.4 && P.onGround || good == nil {
                goodT = 0
                if city.resolve(p, P.vehicle == nil ? 0.33 : 1.2, y: P.y) == nil { good = (p, P.vehicle?.heading ?? P.heading) }
            }
            return
        }
        lostT += dt
        if lostT < 0.8 { return }
        lostT = 0
        var q = good ?? (walkSpot(p), P.heading)
        if dist(q.0, p) > 60 || !t.ashore(q.0) { q.0 = walkSpot(p) }
        if let v = P.vehicle {
            v.pos = q.0
            v.heading = q.1
            v.vel = .zero
            v.yaw = 0
            v.y = t.stand(q.0, v.y)
            v.land(city, wet)
        } else {
            P.velocity = .zero
            P.vy = 0
        }
        P.pos = q.0
        P.y = t.stand(q.0, P.y)
        placePlayer()
    }
    /// can one go on where the saved game ended? Down on the river bank too
    func stays(_ p: V2) -> V2? {
        guard let t = City.town, t.rim != nil, t.ashore(p) else { return nil }
        t.arrive(p)
        let q = city.resolve(p, 0.34, y: player.y)?.0 ?? p
        return dist(p, q) < 1 && t.ashore(q)
            && (t.what(q) == .open || t.stand(q, player.y) < t.height(q) - 1.6 || TownLay.raised.contains(t.what(q)!)) ? q : nil
    }
    /// where one wakes after a night in the cells or in hospital: a pavement of the district a short walk away, each time in another direction
    func wakeSpot() -> V2 {
        guard let t = City.town, let w = t.walk else { return walkSpot(player.pos + V2(170, 110)) }
        let c = player.pos
        for k in 0..<120 {
            let a = rng.r(0, 6.283), r = k < 80 ? rng.r(100, 200) : rng.r(40, 320)
            guard let (q, _, _) = w.any(c + V2(cos(a), sin(a)) * r, &rng), k >= 80 || dist(q, c) > 90 && dist(q, c) < 215, t.ashore(q),
                t.what(q) == .walk || t.what(q) == .square, city.resolve(q, 0.45) == nil
            else { continue }
            return q
        }
        return walkSpot(c)
    }
    /// into how many parts the way of a vehicle in one picture is cut, so that nothing jumps over a thin wall
    func pieces(_ v: Vehicle, _ dt: Float, _ far: Bool) -> Int {
        let n = far ? 1 : 2
        if City.town?.rim == nil || (far && v !== player.vehicle) { return n }
        let step: Float = v.kind == .scooter ? 0.2 : 0.35
        return max(n, Int((max(dt * 60 - 0.01, len(v.vel) * dt / step)).rounded(.up)))
    }

    // MARK: police
    /// does a street lead from here to the player that is not much longer than need be?
    func leads(_ p: V2) -> Bool {
        guard let t = City.town, t.rim != nil else { return true }
        let w = t.way(p, player.pos)
        if w.count < 4 { return false }
        return zip(w, w.dropFirst()).reduce(0) { $0 + dist($1.0, $1.1) } < 330
    }
    /// where cars cannot get any closer the officers run the rest of the way
    func onFoot(_ cars: [Vehicle]) {
        if player.vehicle != nil && len(player.velocity) > 3 { return }
        let end = city.roads.nearestEdge(player.pos)?.1 ?? player.pos
        // wedged or going in circles: another car comes another way
        for v in cars {
            guard let d = v.driver else { continue }
            let q = dist(v.pos, player.pos)
            if q < d.best - 2 {
                d.best = q
                d.stall = 0
            } else {
                d.stall += 0.1
            }
            if d.stall > 15 && q > 40 && !v.mission && !patrolSeen(v.pos, v.fwd) {
                removeCar(v)
                continue
            }
            if q > 130 || q < 19 || len(v.vel) > 7 || !(dist(v.pos, end) < 13 || (d.stall > 6 && len(v.vel) < 3)) { continue }
            dismount(v)
        }
    }
    func dismount(_ v: Vehicle) {
        var n = 0
        for s in level >= 2 ? [Float(-1), 1] : [Float(-1)] {
            guard let p = wayOut(v, v.pos + perp(v.fwd) * s * (v.hw + 0.8)) else { continue }
            let c = spawnPed(.cop, p, v.heading)
            c.y = City.town!.stand(p, v.y)
            c.homeCar = v
            if level >= 2 { arm(c) }
            c.cool = 1
            n += 1
        }
        if n > 0 {
            v.driver = nil
            v.throttle = 0
            v.siren = true
            riders.wait(v, n == 1)
        }
    }
}

extension Game {
    enum FreeIssue {
        case wanted, wait, blocked
        var message: String {
            switch self {
            case .wanted: return L("Semez d’abord la police.", "Lose the police first.")
            case .wait: return L("Attendez 30 secondes entre deux demandes.", "Wait 30 seconds between uses.")
            case .blocked: return L("Aucun trottoir libre à moins de 60 m.", "There’s no clear pavement within 60 m.")
            }
        }
    }

    private func clearFooting(_ t: Town, _ q: V2, _ y: Float, pavement: Bool, clearance: Float) -> Float? {
        guard t.here(q), let h = t.tread(q, y), abs(h - y) < 0.4,
            !pavement || t.what(q) == .walk || t.what(q) == .square,
            city.resolve(q, clearance, y: h) == nil,
            !vehicles.contains(where: { abs($0.y - h) < 2 && $0.contains(q, 0.45) }),
            !props.values.contains(where: { abs($0.y - h) < 2 && dist($0.p, q) < 0.7 }),
            !peds.contains(where: { !$0.out && abs($0.y - h) < 2 && dist($0.pos, q) < 0.7 })
        else { return nil }
        return h
    }

    // How far the camera can stand back, up to four metres.
    private func viewRoom(_ t: Town, _ p: V2, _ y: Float, _ heading: Float) -> Int {
        let step = headingVec(heading) * -0.5
        for j in 1...8 {
            let q = p + step * Float(j)
            if t.ray(q - step, q, y + 1.6, y + 1.6) < 0.999 || vehicles.contains(where: { abs($0.y - y) < 2 && $0.contains(q, 0.3) }) {
                return j - 1
            }
        }
        return 8
    }

    // Face the longest clear stretch, with at least two metres to walk. Between equal ones the camera decides.
    private func openSide(_ t: Town, _ p: V2, _ y: Float, pavement: Bool, clearance: Float = 0.4, room: Int = 0) -> Float? {
        guard clearFooting(t, p, y, pavement: pavement, clearance: clearance) != nil else { return nil }
        var best = (steps: 4, view: 9), heading: Float?
        for i in 0..<16 {
            let angle = Float(i) * .pi / 8, step = headingVec(angle) * 0.4
            var h = y, steps = 0
            for j in 1...12 {
                let q = p + step * Float(j)
                guard let next = clearFooting(t, q, h, pavement: pavement, clearance: clearance),
                    t.ray(q - step, q, h + 0.4, next + 0.4) >= 0.999
                else { break }
                h = next
                steps = j
            }
            if steps < best.steps { continue }
            let view = viewRoom(t, p, y, angle)
            if view >= room && (steps, view) > best {
                best = (steps, view)
                heading = angle
            }
        }
        return heading
    }

    private func pavement(_ t: Town, near p: V2) -> (V2, Float)? {
        guard let walk = t.walk else { return nil }
        // Right behind a parked car the eye would have no place. Take such a spot only if there is no other.
        let spots = walk.nearbyPavements(p, within: 60)
        for room in [6, 0] {
            for q in spots {
                if let heading = openSide(t, q, t.stand(q, .infinity), pavement: true, room: room) { return (q, heading) }
            }
        }
        return nil
    }

    // Recheck after restoring the car, which can move the player to the other side of a wall.
    func ensureFooting(_ t: Town) {
        // One can walk up to a wall as close as 0.34 m. That is no reason to be taken elsewhere: a small step off it is enough.
        let nudged = city.resolve(player.pos, 0.36, y: player.y)?.0
        let p = nudged.map { dist($0, player.pos) < 0.3 ? $0 : player.pos } ?? player.pos
        let y = t.stand(p, player.y), ground = t.what(p)
        let below = ground == .open || t.roofed(p, y)
        let traffic = !below && (ground.map { [.road, .cross, .setts].contains($0) } ?? true)
        if !traffic, let heading = openSide(t, p, y, pavement: false, clearance: 0.34) {
            player.pos = p
            player.y = y
            player.heading = heading
            yaw = heading
            return
        }
        var spot = pavement(t, near: p)
        if spot == nil {
            t.arrive(t.start)
            spot = pavement(t, near: t.start)
        }
        if let (q, heading) = spot {
            player.pos = q
            player.y = t.stand(q, .infinity)
            player.heading = heading
            yaw = heading
        }
    }

    func freeMe(now: Double = CACurrentMediaTime()) -> FreeIssue? {
        guard heat <= 0 else { return .wanted }
        guard now >= freeAfter else { return .wait }
        guard let t = City.town, let (q, heading) = pavement(t, near: player.vehicle?.pos ?? player.pos) else { return .blocked }
        if let v = player.vehicle {
            // Left at speed, the car could run her over where she is put down.
            v.vel = .zero
            v.yaw = 0
            exitCar(force: true)
        }
        player.pos = q
        player.heading = heading
        yaw = heading
        pitch = 0.12
        camDist = 4  // not still as close as in the corner she comes from
        rest()
        player.y = t.stand(q, .infinity)
        player.against = 0
        player.held = false
        player.side = nil
        player.drive.place(heading)
        placePlayer()
        scene.cut = true
        lostT = 0
        good = (q, heading)
        freeAfter = now + 30
        return nil
    }
}

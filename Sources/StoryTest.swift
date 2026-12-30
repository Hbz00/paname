import Foundation
import simd

/// `town places:<street>;<street>…`: where a street runs, which doors it has, and how far one is from a street and from the pavement at given places (`x,z`)
extension SelfTest {
    static func storyPlaces(_ t: Town, _ list: String) {
        begin()
        let G = t.graph
        for name in list.split(separator: ";").map(String.init) {
            let q = name.split(separator: ",").compactMap { Float($0) }
            if q.count == 4 {  // from x,z to x,z: the ground as seen from above, and the way for cars
                let a = V2(q[0], q[1]), b = V2(q[2], q[3])
                if b.x - a.x < 200, b.y - a.y < 200, b.x > a.x, b.y > a.y {
                    t.arrive((a + b) / 2)
                    var z = a.y
                    while z <= b.y {
                        var row = "", x = a.x
                        while x <= b.x {
                            let p = V2(x, z), w = t.what(p)
                            let solid = g.city.resolve(p, 0.9) != nil
                            row += solid ? "#" : (w.map { TownLay.drive.contains($0) } ?? false ? "." : (w == .cross ? "=" : "w"))
                            x += 3
                        }
                        log(String(format: "%5.0f ", z) + row)
                        z += 3
                    }
                    for e in g.city.roads.edges {
                        let u = g.city.roads.nodes[e.a].p, v = g.city.roads.nodes[e.b].p, m = (u + v) / 2
                        if m.x > a.x && m.y > a.y && m.x < b.x && m.y < b.y {
                            log(
                                "   edge \(Int(u.x)),\(Int(u.y)) - \(Int(v.x)),\(Int(v.y)) \(e.name) \(e.oneway ? "one way" : "") half \(e.half) dead \(e.dead)"
                            )
                        }
                    }
                }
                let w = g.city.roads.route(a, b)
                log("way \(a) to \(b): \(w.count) points, \(Int(zip(w, w.dropFirst()).reduce(Float(0)) { $0 + dist($1.0, $1.1) })) m")
                continue
            }
            if q.count == 2 {
                let p = V2(q[0], q[1]), w = g.walkSpot(p), e = G.nearest(p, cars: true, reach: 3)
                log("\(p): pavement \(w) \(dist(w, p)) m away, road \(e.map { "\($0.1) \(G.names[Int(G.edges[$0.0].name)])" } ?? "none")")
                continue
            }
            guard let i = G.names.firstIndex(where: { $0.lowercased() == name.lowercased() }) else {
                log(
                    "no street \(name); near it: \(G.names.filter { $0.lowercased().contains(name.lowercased().split(separator: " ").last!) }.prefix(6))"
                )
                continue
            }
            var points: [V2] = []
            for e in G.edges where Int(e.name) == i && e.cars {
                let m = (G.p[Int(e.a)] + G.p[Int(e.b)]) / 2
                if points.allSatisfy({ dist($0, m) > 45 }) { points.append(m) }
            }
            log("\(name): " + points.sorted { $0.x < $1.x }.map { "(\(Int($0.x)),\(Int($0.y)))" }.joined(separator: " "))
            guard let d = g.errands?.district else { continue }
            let doors = (d.counters.map(\.0) + d.doors + Array(d.food.values.joined())).filter { $0.street == G.names[i] }
            for q in doors.prefix(14) { log("   door \(q.address) at \(q.stand) facing \(q.out), trade \(q.trade)") }
        }
        check(true, "looked")
    }
}

/// `town story:<chapter>[:second]`: plays a chapter from the giver to the last word, as a player would, with the long ways cut short. `second` takes the second way out at every choice.
extension SelfTest {
    /// where the line of the race leaves the roadway, or passes something solid
    static func lapGround(_ t: Town, _ line: [V2]) {
        for i in 1..<line.count {
            t.arrive(line[i])
            let a = line[i - 1], b = line[i], n = max(1, Int(dist(a, b) / 2)), side = perp(norm(b - a))
            var bad: [String] = []
            for k in 0...n {
                let q = mix2(a, b, Float(k) / Float(n))
                for o: Float in [-2, 0, 2] {
                    let r = q + side * o
                    let ground = t.what(r), solid = g.city.resolve(r, 0.8) != nil
                    if solid || !(ground.map { TownLay.drive.contains($0) } ?? false) {
                        bad.append("\(Int(r.x)),\(Int(r.y)) \(ground.map { "\($0)" } ?? "nothing")\(solid ? " solid" : "")")
                    }
                }
            }
            if !bad.isEmpty { log("   line \(i): " + bad.prefix(7).joined(separator: " | ") + "  (\(bad.count))") }
        }
        t.arrive(g.player.pos)
    }

    static func storyPlay(_ t: Town, _ P: [String]) {
        guard let s = g.story, let c = Chapter(rawValue: P.count > 1 ? P[1] : "service") else { return check(false, "the story is there") }
        let second = P.contains("second"), M = g.missions!, p = g.player
        begin()
        g.fixedRain = 0
        s.reset(nil)
        if c == .service {
            s.ring()
            sim(0.4)
            check(M.lines.count == 3 && M.lines[0].1.contains("Zinc Doré") && s.marks.count == 1, "Gustave phones, one star on the map")
            shot("story_call")
            sim(16)
            check(M.lines.isEmpty, "and hangs up")
            s.ring()
            check(M.lines.isEmpty, "he rings once")
        }
        func need(_ c: Chapter) {
            for n in c.needs where !s.state.done.contains(n) {
                need(n)
                s.state.done.append(n)
            }
        }
        need(c)
        check(s.state.open.contains(c), "\(c) is open after \(s.state.done.map(\.rawValue))")
        func hop(_ q: V2, _ look: V2) {
            if p.vehicle != nil { g.exitCar(force: true) }
            put(q, headingOf(look - q))
            g.rest()
            g.scene.cut = true
        }
        /// the car she sits in, set down on the way to a place, so many metres before it
        func haul(_ v: Vehicle, _ to: V2, _ before: Float) {
            let way = g.city.roads.route(v.pos, to)
            var left = before, at = to, i = way.count - 1
            while i > 0, left > 0 {
                let l = dist(way[i], way[i - 1])
                at = l >= left ? mix2(way[i], way[i - 1], left / max(l, 0.01)) : way[i - 1]
                left -= l
                i -= 1
            }
            let q = g.roadSpot(at)
            t.arrive(q.0)
            v.pos = q.0
            v.heading = i < way.count - 1 && dist(way[i + 1], at) > 1 ? headingOf(way[i + 1] - at) : q.1
            v.vel = .zero
            v.land(g.city, g.wet)
            p.pos = v.pos
            g.popT = 0
            g.scene.cut = true
        }
        func pilot(_ way: [V2], _ limit: Float) {
            let b = Driver(.race, seed: 3)
            b.limit = limit
            b.follow(way)
            g.autopilot = b
        }
        func talk() -> Bool {
            let (w, d) = s.giver(c), at = s.post(d)
            hop(at + d.out * 1.2, at)
            sim(0.7)
            let line = g.errands!.line
            log("   \(w) at \(d.address) \(Int(at.x)),\(Int(at.y)): \"\(line)\"")
            check(line.hasSuffix(Story.talk(w)), "\(w) offers the mission")
            shot("story_\(c.rawValue)_giver")
            g.input.hit("use")
            sim(0.1)
            return s.now == c
        }
        guard talk() else { return check(false, "the mission begins") }
        check(M.lines.count >= 2, "\(M.lines.count) lines are said")
        shot("story_\(c.rawValue)_start")
        // fail once and try again
        M.fail("test")
        sim(0.2)
        check(s.now == nil && s.again == c && s.objective.contains("J"), "after a failure: \"\(s.objective)\"")
        check(s.objective.hasSuffix(" · 0:45"), "45 seconds to try again")
        sim(10)
        check(s.again == c && s.objective.hasSuffix(" · 0:35"), "ten seconds later: \"\(s.objective)\"")
        shot("story_\(c.rawValue)_again")
        p.pos = p.pos + V2(3, 3)
        g.input.hit("job")
        sim(0.2)
        guard s.now == c else { return check(false, "J begins it again") }
        check(dist(p.pos, s.giver(c).1.stand) < 3, "and brings her back to the beginning")
        var last = -1, pictures = 0, since: Float = 0, rest = V2(0, 0), lost = 0
        let began = g.time, wall = Town.clock
        while s.now == c, g.time - began < 420, Town.clock - wall < 150 {
            p.hp = 100
            if M.step != last {
                last = M.step
                since = g.time
                log(String(format: "%5.0f s  step %d: %@ (%@)", g.time - began, last, s.objective, g.street))
            }
            if s.offer != nil {
                if pictures < 5 {
                    sim(0.3)
                    shot("story_\(c.rawValue)_\(M.step)")
                    pictures += 1
                }
                log("        \(g.errands!.line)")
                g.input.hit(second && s.other != nil ? "job" : "use")
                sim(0.15)
                continue
            }
            let text = s.objective, foes = M.actors.filter { ($0.role == .goon || $0.role == .boss) && $0.hp > 0 }
            if let q = foes.first, c == .bill || c == .closing || foes.contains(where: { $0.armed }) {
                sim(2.5)
                if pictures < 5 {
                    shot("story_\(c.rawValue)_\(M.step)_fight")
                    pictures += 1
                }
                log("        \(foes.count) against her, the first \(Int(dist(q.pos, p.pos))) m away, health \(Int(p.hp))")
                q.knock(V2(1, 0), 2, 1000)
                sim(0.4)
                continue
            }
            if g.heat > 0 && M.target == nil {
                sim(2)
                check(g.level > 0, "the police are after her, level \(g.level)")
                g.heat = 0
                sim(0.2)
                continue
            }
            if c == .race, last == 2, let v = p.vehicle {
                if g.autopilot == nil { pilot(s.lapLine(), 25) }
                if M.place.isEmpty { lapGround(t, s.lapLine()) }
                sim(4)
                if s.now == nil, s.again == c, lost < 1 {
                    // lost: the test driver may have had bad luck. Once more
                    lost += 1
                    log("        lost at \(M.place), once more")
                    g.autopilot = nil
                    sim(1)
                    g.input.hit("job")
                    sim(0.3)
                    last = -1
                    continue
                }
                // wedged between parked cars; a player would back out
                if dist(rest, v.pos) < 1.5, let q = g.city.roads.nearestEdge(v.pos) {
                    log("        wedged at \(Int(v.pos.x)),\(Int(v.pos.y)), back to the middle of the road")
                    v.pos = q.1
                    let line = s.lapLine(), i = line.indices.min { dist(line[$0], q.1) < dist(line[$1], q.1) } ?? 0
                    if i > line.count / 2 { pilot([q.1] + line[min(i + 1, line.count - 1)...], 14) }
                }
                rest = v.pos
                if Int(g.time - since) % 12 < 4 {
                    log(
                        "        \(M.place) at \(Int(v.pos.x)),\(Int(v.pos.y)) \(Int(v.speed * 3.6)) km/h, rivals "
                            + M.cars.filter { $0 !== v }.map { "\(Int($0.pos.x)),\(Int($0.pos.y)) \(Int($0.speed * 3.6))" }.joined(
                                separator: " | "))
                }
                if pictures < 5 {
                    shot("story_race_\(pictures)")
                    pictures += 1
                }
                continue
            }
            if let v = p.vehicle, let hunter = M.cars.first(where: { $0.driver?.mode == .chase }) {
                let was = dist(hunter.pos, v.pos), from = hunter.pos
                sim(6)
                log("        followed: \(Int(was)) m, 6 s later \(Int(dist(hunter.pos, v.pos))) m, moved \(Int(dist(from, hunter.pos))) m")
                check(dist(from, hunter.pos) > 5 || was < 15, "whoever follows her drives")
                haul(v, V2(v.pos.x + 260, v.pos.y + 200), 0)
                sim(4)
                continue
            }
            if c == .closing || c == .bill, let v = M.cars.first(where: { $0.driver?.mode == .race }) {
                let from = v.pos
                var gone: Float = 0, old = v.pos, lap = 0
                sim(
                    14, until: { s.now != c },
                    each: {
                        gone += dist(old, v.pos)
                        old = v.pos
                        lap += 1
                        if lap % 180 == 0 {
                            log(
                                "          \(Int(v.pos.x)),\(Int(v.pos.y)) \(Int(v.speed * 3.6)) km/h, to \(v.driver?.path.first.map { "\(Int($0.p.x)),\(Int($0.p.y))" } ?? "-") of \(v.driver?.path.count ?? 0), ahead: \(g.vehicles.filter { $0 !== v && dist($0.pos, v.pos) < 12 }.map { "\($0.kind) \(Int(dist($0.pos, v.pos))) m" })"
                            )
                        }
                    })
                log("        the car drove \(Int(gone)) m in 14 s, from \(Int(from.x)),\(Int(from.y)) to \(Int(v.pos.x)),\(Int(v.pos.y))")
                check(gone > 45, "the car gets on: \(Int(gone)) m in 14 s")
                if s.now != c { continue }
                let side = v.pos + perp(v.fwd) * 5
                hop(g.walkSpot(side), v.pos)
                v.health = 30
                sim(0.3)
                if pictures < 5 {
                    shot("story_\(c.rawValue)_\(M.step)_stop")
                    pictures += 1
                }
                continue
            }
            if c == .debt, last == 3, p.vehicle == nil {
                shot("story_debt_men")
                log("        \(foes.count) men, \(foes.map { Int(dist($0.pos, p.pos)) }) m away")
                drop(.hatch, p.pos)
                sim(0.5)
                continue
            }
            guard let to = M.target else {
                sim(0.5)
                continue
            }
            if let v = M.cars.first(where: { dist($0.pos, to) < 1 && $0 !== p.vehicle }), !v.dead {
                if dist(p.pos, v.pos) > v.hw + 1.3 { hop(v.pos - perp(v.fwd) * (v.hw + 0.9), v.pos) }
                sim(0.4)
                g.input.hit("use")
                sim(9, until: { p.vehicle === v })
                check(p.vehicle === v, "she gets into the \(v.spec.name) at \(Int(v.pos.x)),\(Int(v.pos.y))")
                if p.vehicle == nil { hop(v.pos + perp(v.fwd) * (v.hw + 1), v.pos) }
                continue
            }
            if let v = p.vehicle, dist(v.pos, to) > 14 {
                if dist(v.pos, to) > 110 { haul(v, to, 90) }
                let way = g.city.roads.route(v.pos, to)
                pilot(way, 11)
                let old = M.step
                sim(16, until: { s.now != c || M.step != old || dist(v.pos, to) < 14 && v.speed < 0.5 })
                g.autopilot = nil
                if s.now != c { continue }
                log("        drove to \(Int(v.pos.x)),\(Int(v.pos.y)), \(Int(dist(v.pos, to))) m from the place")
                if M.step == old && dist(v.pos, to) > 14 && g.time - since > 25 {
                    hop(g.walkSpot(to), to)
                    sim(0.3)
                }
                continue
            }
            if g.time - since > 25 {
                check(false, "step \(last) does not end: \(text), she is at \(p.pos), it is at \(to)")
                break
            }
            if p.vehicle != nil { g.exitCar(force: true) }
            hop(dist(p.pos, to) > 1 ? to + norm(p.pos - to) * 0.7 : p.pos, to)
            sim(0.5)
        }
        g.autopilot = nil
        check(s.state.done.contains(c), "\(c) is done, debt \(s.state.debt)\(s.state.ending.map { ", ending \($0)" } ?? "")")
        check(M.actors.isEmpty && M.cars.isEmpty && !M.active && s.load == nil, "nothing of it is left behind")
        sim(1)
        shot("story_\(c.rawValue)_end")
        let lang = french
        for fr in [true, false] {
            french = fr
            g.hud.update(Float.zero)
            check(g.hud.promptsClear(), "the display is clear, \(fr ? "French" : "English")")
        }
        french = lang
        // saved and read back
        let keep = Game.saveOverride
        Game.saveOverride = URL(fileURLWithPath: out + "/story/save.json")
        g.testing = false
        g.save()
        let before = s.state
        s.reset(nil)
        g.load()
        g.testing = true
        Game.saveOverride = keep
        check(s.state.done == before.done && s.state.ending == before.ending, "saved and read back: \(s.state.done.count) chapters")
    }
}

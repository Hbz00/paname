import simd
import Foundation

/// District checks. Run town faults:sky, faults:hunt, faults:shore, faults:bank or faults:slots.
extension SelfTest {
    static func faults(_ t: Town, _ what: String) {
        begin()
        let P = g.player
        P.hp = 1e6
        g.fixedRain = 0
        g.sky.hour = 14
        g.sky.stale = true
        func officers() -> [Ped] { g.peds.filter { $0.role == .cop && !$0.removed && !$0.out } }
        /// she stands at p, at height y, and people and cars are there
        func stand(_ p: V2, _ y: Float) {
            bare()
            t.arrive(p, whole: true)
            g.mode = .play
            P.gone = false
            P.money = 1000
            let q = g.city.resolve(p, 0.5, y: y)?.0 ?? p
            P.pos = q
            P.y = t.stand(q, y)
            P.velocity = .zero
            P.downT = 0
            P.hp = 100
            g.heat = 0
            g.copTimer = 0
            g.popAt = V2(1e5, 1e5)
            g.popT = 0
            for _ in 0..<20 { g.populate() }
            sim(1)
            P.hp = 100
        }
        /// a place for an officer up on the deck, right over somebody
        func above(_ p: V2, _ deck: Float) -> V2? {
            for k in 0..<64 {
                let a = Float(k), q: V2 = p + headingVec(a * 0.4) * (5 + a * 0.12)
                if t.stand(q, deck + 0.2) > P.y + 3 && g.city.resolve(q, 0.4, y: City.ground(q)) == nil { return q }
            }
            return nil
        }
        func low(_ p: V2) -> Float { t.lay(p).flatMap { l, q in l.low.find(q).map { l.low.level(l.low.y, $0, q) } } ?? City.ground(p) }
        requireNames([what], ["sky", "hunt", "shore", "ways", "text", "bank", "slots"])
        switch what {
        case "sky":
            let s = TownSky.shown
            check(
                s.wrong == 0 && s.kinds > 100,
                "the chip reads the map of the visible sky: \(s.wrong) numbers differ from it, \(s.kinds) different values")
            let q = [t.start, V2(1700, 170), V2(1871, 288)].map { TownSky.share(g.walkSpot($0), 1.5) }
            log("   share of sky at the start, in a lane, at Saint-Michel: " + q.map { String(format: "%.2f", $0) }.joined(separator: ", "))
        case "hunt":
            whole(t)
            var over = 0, taken = 0, n = 0  // under bridges, with an officer put on the bridge right above
            for p in [V2(1590, -294), V2(1676, -122), V2(1888, -186), V2(1734, -244), V2(1372, -186)] {
                for lv in [Float(10), 30] {
                    stand(p, low(p) + 0.3)
                    let deck = City.ground(p)
                    guard deck > P.y + 3, let q = above(p, deck) else {
                        log("   no place above \(p)")
                        continue
                    }
                    n += 1
                    g.heat = lv
                    let o = g.spawnPed(.cop, q, 0)
                    o.y = City.ground(q)
                    if lv > 20 { g.arm(o) }
                    var T: Float = 0, last: Float = 100, hits = 0, bad = false
                    let near = { officers().contains { $0.y < P.y + 1.8 && dist($0.pos, P.pos) < 45 } }
                    sim(
                        20, until: { P.gone },
                        each: {
                            T += 1 / 60
                            g.popT = 9
                            g.heat = max(g.heat, lv)
                            if P.hp < last - 0.5 {
                                hits += 1
                                if !near() { bad = true }
                            }
                            last = P.hp
                            if P.gone && !near() { bad = true }
                        })
                    if bad { over += 1 }
                    if P.gone { taken += 1 }
                    log(
                        String(
                            format: "   under the bridge at %.0f, %.0f, %.1f m below it, level %d: hit %d times, ", p.x, p.y, deck - P.y,
                            g.level, hits)
                            + (P.gone ? String(format: "%@ after %.0f s", g.overKind == 0 ? "arrested" : "killed", T) : "free after 20 s")
                            + (bad ? " THROUGH THE BRIDGE" : "")
                            + String(format: "; officer %.1f m away, %.1f m higher", dist(o.pos, P.pos), o.y - P.y))
                    g.heat = 0
                    if P.gone { sim(6, until: { !P.gone }) }
                    P.hp = 100
                }
            }
            check(
                n > 6 && over == 0,
                "nobody is arrested or shot through a bridge: \(over) of \(n) times; taken by officers who came down \(taken)")
        case "shore":
            whole(t)
            var got = 0, down = 0, n = 0
            log(t.shore?.tale ?? "no way map of the bank")
            for p in [V2(1669, -49), V2(1077.6, -268.8), V2(1726, -241.5), V2(903.9, -338.4)] {
                for lv in [Float(10), 30] {
                    stand(p, low(p) + 0.3)
                    n += 1
                    g.crime(lv, P.pos)
                    g.heat = lv
                    var T: Float = 0, foot = 0, first: Float = -1, below: Float = -1, near: Float = 1e9, who = "", trace = "",
                        told: Float = 0
                    do {
                        let e = g.city.roads.nearestEdge(P.pos)
                        log(
                            String(
                                format: "   nearest street %.0f m away at %.0f,%.0f ", e.map { dist($0.1, P.pos) } ?? -1, e?.1.x ?? 0,
                                e?.1.y ?? 0) + (e.map { g.city.roads.edges[$0.0].name } ?? "") + "; roads to it from around: "
                                + (0..<12).map { k in
                                    let q = P.pos + headingVec(Float(k) * 0.52) * 130
                                    guard let n = g.city.roads.nearestEdge(q) else { return "-" }
                                    let w = t.way(n.1, P.pos)
                                    return String(format: "%.0f", zip(w, w.dropFirst()).reduce(Float(0)) { $0 + dist($1.0, $1.1) })
                                }.joined(separator: " "))
                    }
                    sim(
                        110, until: { P.gone },
                        each: {
                            T += 1 / 60
                            g.heat = max(g.heat, lv)
                            let c = officers()
                            foot = max(foot, c.count)
                            if first < 0 && !c.isEmpty { first = T }
                            if below < 0 && c.contains(where: { $0.y < P.y + 1.5 && t.deep($0.pos, $0.y) }) { below = T }
                            if let o = c.min(by: { dist($0.pos, P.pos) < dist($1.pos, P.pos) }) {
                                near = min(near, dist(o.pos, P.pos))
                                who =
                                    String(format: "%.0f,%.0f y %.1f %.1f m/s way %d", o.pos.x, o.pos.y, o.y, o.speed, o.navPath.count)
                                    + (o.navPath.first.map { String(format: " next %.1f,%.1f", $0.x, $0.y) } ?? "")
                                if T - told > 8 {
                                    told = T
                                    trace += "\n         \(Int(T)) s: " + who
                                }
                            }
                            if c.isEmpty && T - told > 12 {
                                told = T
                                trace +=
                                    "\n         \(Int(T)) s: cars "
                                    + g.vehicles.filter { $0.kind == .police && !$0.dead }.map { v in
                                        String(
                                            format: "%.0f,%.0f %.1f m/s stall %.0f%@", v.pos.x, v.pos.y, len(v.vel), v.driver?.stall ?? -1,
                                            v.driver == nil ? " empty" : "")
                                    }.joined(separator: " | ")
                            }
                        })
                    if P.gone { got += 1 }
                    if below >= 0 { down += 1 }
                    log(
                        String(
                            format:
                                "   bank at %.0f, %.0f (y %.1f), level %d: first officer on foot after %.0f s, up to %d, first one down after %.0f s, nearest %.1f m; ",
                            P.pos.x, P.pos.y, P.y, g.level, first, foot, below, near)
                            + (P.gone
                                ? String(format: "%@ after %.0f s", g.overKind == 0 ? "arrested" : "killed", T)
                                : "free after 110 s, last seen " + who) + trace)
                    g.heat = 0
                    if P.gone { sim(6, until: { !P.gone }) }
                    P.hp = 100
                }
            }
            check(down >= n * 3 / 4, "the police come down to the river: \(down) of \(n) times, taken \(got)")
        case "ways":
            var got = 0, n = 0
            let S = t.shore!
            log(S.tale)  // one officer at the top of every way down, she 20 to 40 m along the bank from its foot
            for l in S.links {
                t.arrive(l.top, whole: true)
                guard
                    let e = S.p.indices.filter({
                        !S.at[$0].isEmpty && (18...45).contains(dist(S.p[$0], l.top)) && S.y[$0] < City.ground(l.top) - 3
                            && t.tread(S.p[$0], S.y[$0]) != nil && g.city.resolve(S.p[$0], 0.4, y: S.y[$0]) == nil
                    }).min(by: { dist(S.p[$0], l.top) < dist(S.p[$1], l.top) })
                else {
                    log(String(format: "   way down at %.0f, %.0f: no bank below it near by", l.top.x, l.top.y))
                    continue
                }
                n += 1
                stand(S.p[e], S.y[e] + 0.2)
                P.hp = 1e6
                g.heat = 10
                let o = g.spawnPed(.cop, t.walk!.spot(l.top), 0)
                o.y = City.ground(o.pos)
                var T: Float = 0
                let far = t.walkway(o.pos, o.y, P.pos, P.y), m = zip(far, far.dropFirst()).reduce(Float(0)) { $0 + dist($1.0, $1.1) }
                sim(
                    20 + m / 4, until: { P.gone },
                    each: {
                        T += 1 / 60
                        g.heat = 10
                        g.copTimer = 9
                        g.popT = 9
                        for q in officers() where q !== o { q.removed = true }
                    })
                if P.gone { got += 1 }
                log(
                    String(
                        format: "   way down at %.0f, %.0f, she at %.0f, %.0f (y %.1f), %.0f m to go: ", l.top.x, l.top.y, P.pos.x, P.pos.y,
                        P.y, m)
                        + (P.gone
                            ? String(format: "there after %.0f s", T)
                            : String(format: "NOT there, he is at %.1f, %.1f y %.1f, next ", o.pos.x, o.pos.y, o.y)
                                + (o.navPath.first.map { String(format: "%.1f, %.1f", $0.x, $0.y) } ?? "-")))
                g.heat = 0
                if P.gone { sim(6, until: { !P.gone }) }
                P.hp = 100
                P.gone = false
                g.mode = .play
            }
            check(got == n && n > 3, "officers find the way down to the river: \(got) of \(n) ways")
        // what is written on the screen before one plays
        case "text":
            noHud = false
            let was = Paname.L("fr", "en")
            for (n, m) in [("menu", Game.Mode.menu), ("pause", .paused)] {
                put(t.start, 0.6)
                g.mode = m
                g.tick(1 / 60)
                g.hud.update(0.02)
                shot("text_\(n)_\(was)", 8)
            }
            g.mode = .menu
            g.tick(1 / 60)
            g.input.hit("return")
            g.tick(1 / 60)
            sim(1.6)
            shot("text_first_\(was)", 8)
            check(g.mode == .play, "return starts the game")
        case "bank":
            whole(t)
            var stuck = 0, wet = 0, all = 0, melt = 0, still = 0  // a fright on the bank, and what becomes of the people there
            for p in [V2(1524, -297), V2(1077.6, -268.8), V2(1770.2, -226.0)] {
                stand(p, low(p) + 0.3)
                P.hp = 1e6
                let who = g.peds.filter { !$0.removed && t.deep($0.pos, $0.y) }
                g.panic(P.pos, 60)
                var at: [ObjectIdentifier: (V2, Float)] = [:], spot = Set<ObjectIdentifier>(), pair = 0, water = Set<ObjectIdentifier>()
                sim(
                    24,
                    each: {
                        g.popT = 9
                        for o in who where !o.removed && o.state == .flee {
                            let k = ObjectIdentifier(o), a = at[k] ?? (o.pos, g.time)
                            if dist(a.0, o.pos) > 0.8 {
                                at[k] = (o.pos, g.time)
                            } else {
                                at[k] = a
                                if g.time - a.1 > 3, spot.insert(k).inserted {
                                    log(
                                        String(
                                            format: "      on the spot at %.1f, %.1f, y %.1f, ground %.1f, held %.1f: ", o.pos.x, o.pos.y,
                                            o.y, t.stand(o.pos, o.y), o.held.1) + t.walls(o.pos, 1))
                                }
                            }
                            if t.tread(o.pos, o.y) == nil, water.insert(k).inserted {
                                log(
                                    String(
                                        format: "      over the water at %.1f, %.1f, y %.1f, came from %.1f, %.1f: ", o.pos.x, o.pos.y, o.y,
                                        a.0.x, a.0.y) + word(t.what(o.pos)) + " " + word(t.lay(o.pos).flatMap { $0.0.deep($0.1) }))
                            }
                            for x in who where x !== o && !x.removed && x.state == .flee && x.serial > o.serial && dist(x.pos, o.pos) < 0.25
                            { pair += 1 }
                        }
                    })
                let mid = who.map { $0.pos }
                sim(30, each: { g.popT = 9 })
                let calm = who.filter { !$0.removed && $0.state == .walk },
                    slow = who.enumerated().filter {
                        !$0.element.removed && $0.element.state == .walk && dist($0.element.pos, mid[$0.offset]) < 3
                    }.map { $0.element }
                for o in slow {
                    log(
                        String(
                            format: "      gets nowhere at %.1f, %.1f, y %.1f, %.1f m/s, deep %d: ", o.pos.x, o.pos.y, o.y, o.speed,
                            t.deep(o.pos, o.y) ? 1 : 0) + (t.shore?.walk.tell(o) ?? "") + " solid " + t.walls(o.pos, 0.8))
                }
                all += who.count
                stuck += spot.count
                wet += water.count
                melt += pair
                still += slow.count
                log(
                    String(
                        format:
                            "   bank at %.0f, %.0f: %d people, %d ran more than 3 s on the spot, %d over the water, %.1f s two in one place; half a minute later %d walk, %d of them without getting on; ",
                        p.x, p.y, who.count, spot.count, water.count, Float(pair) / 60, calm.count, slow.count)
                        + Tally(n: Dictionary(who.map { ($0.removed ? "gone" : "\($0.state)", 1) }, uniquingKeysWith: +)).text)
            }
            check(
                all > 5 && stuck * 10 <= all && wet == 0,
                "frightened people on the bank get away: \(stuck) of \(all) run on the spot, \(wet) over the water, \(melt / 60) s two in one place, \(still) walk without getting on"
            )
        default:
            whole(t)
            let S = g.city.slots.filter { $0.kind != 3 }
            guard !S.isEmpty else { return check(false, "parking places to test") }
            var tilt = 0, off = 0, wall = 0, pairs = 0, at: [String] = []
            func box(_ s: Slot) -> [V2] {
                let f = headingVec(s.h) * 2.3, r = perp(headingVec(s.h)) * 0.92
                return [s.p + f + r, s.p + f - r, s.p - f - r, s.p - f + r]
            }
            func into(_ q: V2, _ s: Slot) -> Bool {
                let e = q - s.p, f = headingVec(s.h)
                return abs(simd_dot(e, f)) < 2.2 && abs(simd_dot(e, perp(f))) < 0.82
            }
            for s in S {
                let c = box(s), y = City.ground(s.p), h = c.map { City.ground($0) }
                var w: [String] = []
                if h.max()! - h.min()! > 0.6 {
                    tilt += 1
                    w.append("tilted")
                }
                if c.contains(where: { !t.known($0) }) {
                    off += 1
                    w.append("a corner outside")
                }
                if c.contains(where: { t.ray(s.p, $0, y + 0.6, y + 0.6) < 1 }) {
                    wall += 1
                    w.append("something solid")
                }
                if !w.isEmpty { at.append(String(format: "%.1f,%.1f ", s.p.x, s.p.y) + w.joined(separator: ", ")) }
            }
            for i in S.indices {
                for j in (i + 1)..<max(S.count, i + 1)
                where dist(S[i].p, S[j].p) < 4.6 && (box(S[i]).contains { into($0, S[j]) } || box(S[j]).contains { into($0, S[i]) }) {
                    pairs += 1
                    at.append(String(format: "two in one at %.1f,%.1f", S[i].p.x, S[i].p.y))
                }
            }
            check(
                tilt + off + pairs == 0,
                "parking places are level, inside the district and one car each: \(S.count) places, \(tilt) tilted, \(off) reach outside, \(pairs) overlap, \(wall) with something solid: "
                    + at.prefix(12).joined(separator: "; "))
        }
    }
}

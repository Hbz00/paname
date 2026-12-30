import Foundation
import simd

/// `--test <folder> joined [names]`: what only shows once people, shops, traffic and sound are in one game.
extension SelfTest {
    static func joined(_ names: String) {
        let want = names.split(separator: ",").map(String.init)
        requireNames(
            want,
            [
                "guests", "room", "door", "bump", "knock", "van", "taxi", "upright", "arrive", "soles", "shell", "strap", "metal",
                "passengers"
            ])
        func on(_ n: String) -> Bool { want.isEmpty || want.contains(n) }
        let c = g.city, n = c.staffed
        check(
            c.whose.count == n && c.whose.allSatisfy(c.rooms.indices.contains)
                && c.cafes.allSatisfy { n <= $0.first && $0.first <= $0.last && $0.last <= c.spots.count }, "shop places and outdoor tables"
        )
        check(
            c.shopGrid.values.reduce(0) { $0 + $1.filter(\.door).count } == c.doors.count,
            "one simulated door per shop excluded from ambient bells")
        check(
            c.spots.indices.allSatisfy { i in
                c.spots[i].scene != "talk" || i + 1 < c.spots.count && c.spots[i + 1].scene == "listen" && i + 1 != n
            }, "each speaker has a listener on the same side of the shop window")
        begin()
        g.audio.filled.wait()
        if names == "passengers" {
            let b = blind
            blind = true
            van()
            fare()
            blind = b
            return
        }
        if on("guests") { cups() }
        if on("room") { passage() }
        if on("door") { hinges() }
        if on("bump") { bump() }
        if on("knock") { knocking() }
        if on("van") { van() }
        if on("taxi") { fare() }
        if on("upright") { upright() }
        if on("arrive") { arrive() }
        if on("soles") { sunk() }
        if on("shell") { shells() }
        if on("strap") { straps() }
        if on("metal") {
            stage(11, 0)
            sim(1)
            frame("metal1", V3(65.6, -7.4, 1.5), V3(64.6, -9.2, 0.75), 40)
            frame("metal2", V3(61.6, -10.6, 1.3), V3(60.2, -12.6, 0.4), 40)
        }
        let live = g.peds.filter { !$0.removed }, seats = live.map(\.spot).filter { $0 >= 0 },
            bodies = (live.map(\.fig) + g.pool.values.flatMap { $0 }).map(ObjectIdentifier.init)
        check(g.city.sealed && g.city.late == 0, "nothing was added to the town while other threads read it")
        check(Set(seats).count == seats.count && Set(bodies).count == bodies.count, "one person per place, one owner per body")
    }
    private static var ear: SoundScene { g.audio.scene! }
    /// whoever is up and about but does not hold the trunk upright, with what they are doing
    static func crooked(_ when: String) -> [(Ped, String)] {
        g.peds.compactMap { p in
            guard !p.removed, !p.fig.node.isHidden, p.state == .walk || p.state == .stand, p.speed < 3, let b = p.fig.scan, b.full < 0.05,
                b.stance != "winded"  // out of breath: leans on both knees on purpose
            else { return nil }
            let N = p.fig.node.simdOrientation, h = b.rig.spot(1), up = N.act(simd_normalize(b.rig.spot(b.headBone) - h))
            if up.y > (p.fig.scene == "sit" ? 0.72 : 0.86) { return nil }
            return (
                p,
                String(
                    format: "%@: %@ %@ s %.1f n %.1f, up %.2f, y %.2f, hips %.2f, stance %@ scene %@, ", when, b.who.name, "\(p.state)",
                    Street.s(p.pos), Street.n(p.pos), up.y, p.y - City.ground(p.pos), h.y, b.stance, p.fig.scene ?? "-")
                    + (p.mind.map { "\($0.errand) \($0.mode) own \($0.own) scene \($0.scene ?? "-") friend \($0.friend != nil)" }
                        ?? "no mind, spot \(p.spot)")
            )
        }
    }
    /// whoever walks or runs, also in the rain, comes down on the pavement (shops have their own, higher floor): only a run has short moments with both feet in the air
    static func sunk() {
        for (hour, rain) in [(Float(14), Float(0.9)), (11, 0)] {
            stage(hour, rain)
            sim(2)
            var up: [Int: Float] = [:], worst: [Int: (Float, String)] = [:], seen = Set<Int>(), hung = Set<Int>()
            for k in 0..<900 {
                sim(1 / 15)
                for p in g.peds
                where !p.removed && !p.fig.node.isHidden && !g.indoors(p.spot)
                    && (p.state == .walk || p.state == .flee || p.state == .stand && p.fig.scene != "sit") && dist(p.pos, g.player.pos) < 22
                {
                    guard let b = p.fig.scan, b.full < 0.05 else { continue }
                    seen.insert(p.serial)
                    if g.city.rooms.contains(where: {
                        let d = p.pos - $0.p, o = simd_dot(d, $0.out)
                        return abs(simd_dot(d, $0.t)) < $0.half + 0.6 && o < 1.0 && o > -$0.d - 0.5
                    }) {
                        up[p.serial] = 0
                        continue
                    }
                    let h = b.sole(p.fig.node) - City.ground(p.pos) - g.curbHeight(p.pos)
                    if h > 0.05 { up[p.serial, default: 0] += 1 / 15 } else { up[p.serial] = 0 }
                    let t = up[p.serial]!
                    if t > (worst[p.serial]?.0 ?? 0) {
                        worst[p.serial] = (
                            t,
                            String(
                                format:
                                    "%@ %@ %.1f m/s, soles %.0f cm up, body %.0f cm, stance %@ scene %@, s %.1f n %.1f, dip %.0f cm, at step %d, sink %.2f, ",
                                b.who.name, "\(p.state)", p.speed, h * 100, (p.y - City.ground(p.pos) - g.curbHeight(p.pos)) * 100,
                                b.stance, p.fig.scene ?? "-", Street.s(p.pos), Street.n(p.pos), (0.16 - g.curbHeight(p.pos)) * 100, k,
                                p.sink) + (p.mind.map { "\($0.errand) \($0.mode)" } ?? "no mind")
                        )
                    }
                    if t > 0.5 && !hung.contains(p.serial) {
                        hung.insert(p.serial)
                        if hung.count < 4 {
                            let s = Street.s(p.pos), n = Street.n(p.pos)
                            frame("hang\(Int(hour))_\(k)_\(b.who.name)", V3(s + 2.6, n + 1.6, 1.2), V3(s, n, 0.7), 50)
                        }
                    }
                }
            }
            for w in worst.values.sorted(by: { $0.0 > $1.0 }).prefix(4) { log(String(format: "      %.2f s in the air: ", w.0) + w.1) }
            check(
                hung.isEmpty && seen.count > 5,
                String(
                    format: "%.0f h, rain %.1f: %d of %d people walk with their feet off the ground for more than half a second", hour,
                    rain, hung.count, seen.count))
        }
    }
    /// after a jump to another place (hospital, police) chairs, tables, bins and planters stand there at once, although one looks straight at them, and nobody sits without a chair
    static func arrive() {
        stage(11, 0)
        for (i, T) in g.city.cafes.sorted(by: { dist($0.mid, g.player.pos) < dist($1.mid, g.player.pos) }).prefix(4).enumerated() {
            put(g.walkSpot(T.mid + T.t * (i % 2 == 0 ? 90 : -90) + T.out * 6), 0)
            sim(1)
            let far = dist(g.player.pos, T.mid)
            put(g.walkSpot(T.mid + T.out * 7), headingOf(-T.out))
            sim(1)
            let near = g.city.props.indices.filter { dist(g.city.props[$0].p, g.player.pos) < 40 && !g.broken.contains($0) },
                lack = near.filter { g.props[$0] == nil }.count,
                sit = g.peds.filter {
                    $0.state == .stand && $0.fig.scene == "sit" && $0.spot >= g.city.staffed && dist($0.pos, T.mid) < 12
                },
                air = sit.filter {
                    let k = g.city.spots[$0.spot].prop
                    return k >= 0 && g.props[k] == nil
                }.count
            check(
                far > 40 && !near.isEmpty && lack == 0 && air == 0,
                String(
                    format: "arriving at a café from %.0f m away: %d of %d things missing in the street, %d of %d guests without a chair",
                    far, lack, near.count, air, sit.count))
            if i == 0 {
                frame("arrive", V3(Street.s(g.player.pos), Street.n(g.player.pos), 1.6), V3(Street.s(T.mid), Street.n(T.mid), 0.9), 60)
            }
        }
    }
    /// nobody hangs in the air or stands bent over: the street is watched for two minutes, with somebody knocked down and a cyclist off his bicycle on the way
    static func upright() {
        stage(11, 0)
        var bad: [String: String] = [:], n = 0, last = Set<String>()
        for k in 0..<480 {
            sim(0.25)
            n += g.peds.count
            var now = Set<String>()
            for (p, x) in crooked(String(format: "%.0f s", Float(k) * 0.25)) {
                let key = String(p.serial)
                now.insert(key)
                // twice in a row: in the step in which somebody gets a body it is still in its old pose
                if bad[key] == nil && last.contains(key) {
                    bad[key] = x
                    if bad.count < 9 {
                        log("      " + x)
                        bones(p.fig.scan!)
                        let s = Street.s(p.pos), n = Street.n(p.pos)
                        frame("up\(k)", V3(s + 2.6, n + 1.6, 1.6), V3(s, n, 1.0), 50)
                    }
                }
            }
            last = now
            if k == 60 || k == 240,
                let p = g.peds.first(where: {
                    $0.state == .walk && $0.mind?.mode == .way && dist($0.pos, g.player.pos) < 35 && dist($0.pos, g.player.pos) > 8
                })
            {
                p.knock(Street.d * 3, 2, 60)
                g.panic(p.pos, 10)
            }
            if k == 120, let r = g.life.riders.all.first(where: { $0.v.bike >= 0 }) {
                g.life.riders.fall(r.v, r.v.vel, out: V2(0, 0) - r.v.fwd)
            }
        }
        check(bad.isEmpty, "nobody bent over in the air: \(bad.count) of \(n / 480) people in two minutes")
    }
    private static func bones(_ b: Body) {
        log(
            "         stoop \(b.who.stoop), layers "
                + b.rig.layers.map {
                    String(
                        format: "%@ w %.2f share %.2f t %.2f of %.2f target %.0f", $0.clip.name, $0.weight, $0.share, $0.time,
                        $0.clip.length, $0.target)
                }.joined(separator: "; ") + " on \(b.stand.map { $0.on } ?? -1)")
        for i in 0..<9 {
            log(
                String(
                    format: "         %@ from %.2f up %.2f to the next, extra %.2f, bend %.2f", b.rig.bones[i].name, b.rig.spot(i).y,
                    simd_normalize(b.rig.spot(i + 1) - b.rig.spot(i)).y, b.rig.extra[i]?.angle ?? 0, b.rig.bendW[i]))
        }
    }
    /// guests who sit there when the player arrives have their cup on the table, so nothing else is in the hand that lifts it
    static func cups() {
        stage(13, 0)
        sim(2)
        let C = g.city.cafes, sat = g.peds.filter { p in p.fig.scene == "sit" && C.contains { p.spot >= $0.first && p.spot < $0.last } },
            bare = sat.filter { $0.fig.scan?.served != true }, two = sat.filter { $0.fig.scan?.hands.contains(.cup) == true }
        check(g.peds.contains { !$0.removed && $0.lookId >= 200 && $0.mind?.own == true }, "a waiter already at work when the street fills")
        if let t = C.first(where: { $0.last - $0.first > 7 }) {
            let seats = t.first..<t.last
            check(
                seats.allSatisfy { g.life.cafes.dry(t, $0) == (simd_dot(g.city.spots[$0].p - t.mid, t.out) < 1.7) },
                "only the inner row under the awning at Au Chat Gris")
        } else {
            check(false, "two rows of café tables")
        }
        log(
            "      \(sat.count) guests, in their hands: "
                + Dictionary(grouping: sat.flatMap { p in p.fig.scan?.hands.map { "\($0)" } ?? [] }) { $0 }.map {
                    "\($0.key) \($0.value.count)"
                }.sorted().joined(separator: ", "))
        check(
            sat.count > 7 && bare.isEmpty && two.isEmpty,
            "café guests on arrival: \(bare.count) of \(sat.count) do not know of the cup on their table, \(two.count) hold a second one")
        if let p = two.first ?? sat.first {
            let s = Street.s(p.pos), n = Street.n(p.pos), f = headingVec(p.heading),
                q = p.pos + f * 1.9 + (Street.n(p.pos) < 0 ? 1 : -1) * Street.r * 1.0
            frame("guest", V3(Street.s(q), Street.n(q), 1.45), V3(s, n, 0.95), 46)
        }
        if let p = sat.first, let i = C.firstIndex(where: { p.spot >= $0.first && p.spot < $0.last }) {
            let k = p.spot, c = Cafes.Cafe(i)
            g.leaveSpot(p)
            p.state = .walk
            p.mind = Mind()
            c.coming.insert(k)
            p.mind?.lapse = { c.coming.remove(k) }
            g.life.cafes.sit(c, p, k)
            let held = g.usedSpots.contains(k)
            g.removePed(p)
            check(
                held && !g.usedSpots.contains(k) && c.coming.isEmpty, "a guest interrupted while sitting frees the chair and the invitation"
            )
            let q = g.spawnPed(.civ, p.pos, p.heading)
            if let m = g.life.adopt(q, any: true) {
                m.own = true
                g.life.cafes.sit(Cafes.Cafe(i), q, k)
                let done = m.done
                m.done = nil
                done?(q)
                check(!m.own && m.mode == .way && !g.usedSpots.contains(k), "a terrace closes while a guest sits down")
            }
            g.removePed(q)
        }
    }

    /// hair under helmets: everybody who may ride, in both kinds, from behind and from the side; and how far the hair would stand out if nothing held it down
    static func shells() {
        stage(11, 0)
        g.player.fig.node.isHidden = true
        let all = g.life.riders.wearers, h: Float = .pi * 1.25
        for jet in [false, true] {
            var worst: [(Float, String)] = []
            for i in all {
                let w = Crowd.everyone[i]
                guard let h = Cast.shared!.hair(w) else { continue }
                var far: Float = 0
                for b in h.batches where b.kind != .beard {
                    let r = (b.row.0.contents() + b.row.1).bindMemory(to: HairGeo.Row.self, capacity: b.rows * b.cards)
                    for i in 0..<(b.rows * b.cards) {
                        far = max(far, Thing.through(jet, h.c - h.head + V3(Float(r[i].x), Float(r[i].y), Float(r[i].z))))
                    }
                }
                worst.append((far * 1000, "\(w.name) \(w.style)"))
            }
            worst.sort { $0.0 > $1.0 }
            log(
                "      hair that a \(jet ? "scooter" : "bicycle") helmet has to hold down: "
                    + worst.map { String(format: "%@ %.0f mm", $0.1, $0.0) }.joined(separator: ", "))
            for k in stride(from: 0, to: all.count, by: 5) {
                let fs = row(all[k..<min(k + 5, all.count)].map { g.looks[$0] }, at: stand, facing: h, gap: 0.46)
                for f in fs { Cyclists.wear(f, jet, V3(0.62, 0.62, 0.60)) }
                act(fs, 0.6)
                let c = v3(stand, City.ground(stand) + g.curbHeight(stand))
                for (n, a) in [("back", Float.pi * 0.86), ("side", 1.15)] {
                    aim(c + v3(headingVec(h + a), 0) * 3.4 + V3(0, 1.75, 0), c + V3(0, 1.58, 0), 36)
                    shot("shell_\(jet ? "jet" : "bike")_\(k / 5)_\(n)", 24)
                }
                for f in fs { f.node.removeFromParentNode() }
            }
        }
    }
    /// helmets close up, to look at: the strap has to follow the jaw
    static func straps() {
        stage(11, 0)
        var n = 0, bare = 0
        for _ in 0..<60 where n < 6 {
            sim(2)
            for r in g.life.riders.all where n < 6 && dist(r.v.pos, g.player.pos) < 70 {
                guard let b = r.fig.scan, !b.top.children.isEmpty, !seen.contains(r.look) else { continue }
                bare += b.node.shell == (r.v.bike < 0 ? 2 : 1) ? 0 : 1
                seen.insert(r.look)
                n += 1
                let
                    h =
                        r.fig.node.simdPosition
                        + r.fig.node.simdOrientation.act(b.node.simdPosition + b.top.simdPosition * b.node.simdScale.x), c = V2(h.x, h.z),
                    f = headingVec(r.v.heading), q = c + f * 1.5 + perp(f) * (n % 2 == 0 ? 1.1 : -1.1), e = City.ground(c)
                frame("strap\(n)", V3(Street.s(q), Street.n(q), h.y - e - 0.02), V3(Street.s(c), Street.n(c), h.y - e + 0.05), 14, 12)
                log("      strap\(n) \(g.looks[r.look].persona?.name ?? "?") \(r.v.bike < 0 ? "scooter" : "bicycle")")
            }
        }
        check(n > 0 && bare == 0, "\(n) helmets to look at, hair not held down under \(bare)")
    }
    private static var seen = Set<Int>()

    /// how much room is left between the last chair of a terrace and what stands at the kerb
    static func passage() {
        stage(11, 0)
        for (i, T) in g.city.cafes.enumerated() where Street.s(T.mid) > 5 && Street.s(T.mid) < 146 && abs(Street.n(T.mid)) < 16 {
            guard
                let w = g.life.ways.values.compactMap({ w in w.project(T.mid + T.out * 2.6).map { (w, $0.0, abs($0.1)) } }).filter({
                    dist($0.0.at($0.1, 0), T.mid) < 9
                }).min(by: { $0.2 < $1.2 })
            else { continue }
            var least: Float = 99, at = V2(0, 0), all: [String] = []
            for k in -6...6 {
                let a = w.1 + Float(k), i = Int(w.0.wrap(a).rounded()) % w.0.N
                var run = 0, best = 0
                for c in 0..<Way.wide {
                    let u = Way.low + Float(c) * Way.cell
                    if min(w.0.tier(Float(i), u, false), w.0.tier(Float(i), u, true)) > 0 {
                        run += 1
                        best = max(best, run)
                    } else {
                        run = 0
                    }
                }
                let f = Float(best) * Way.cell
                all.append(String(format: "%.0f:%.1f", Street.s(w.0.at(Float(i), 0)), f))
                if f < least {
                    least = f
                    at = w.0.at(Float(i), 0)
                }
            }
            check(
                least >= 1.0,
                String(
                    format: "café %d (s %.1f n %.1f, %d chairs): %.1f m for the middle of whoever passes, at s %.1f; %@", i,
                    Street.s(T.mid), Street.n(T.mid), T.last - T.first, least, Street.s(at), all.joined(separator: " ")))
            if T.last - T.first > 7 {
                let x = Street.s(T.mid), y = Street.n(T.mid), d: Float = y < 0 ? 1 : -1
                sim(8)
                frame("room\(i)", V3(x + 9.5, y + d * 3.1, 1.7), V3(x, y + d * 2.6, 1.0), 60)
                frame("room\(i)road", V3(x + 6, y + d * 13, 1.7), V3(x + 2, y, 1.4), 55)
            }
        }
    }

    /// a shop door that somebody opens is heard
    static func hinges() {
        stage(11, 0)
        guard
            let i = g.city.doors.indices.filter({ g.city.doors[$0].real }).min(by: {
                dist(g.city.doors[$0].p, g.player.pos) < dist(g.city.doors[$1].p, g.player.pos)
            })
        else {
            check(false, "a real door")
            return
        }
        let D = g.city.doors[i]
        put(D.p + D.out * 4, headingOf(-D.out))
        sim(3)
        let S = ear
        S.record = true
        S.heard = [:]
        let n0 = S.log.count
        g.life.doors.hold(i, 0.8)
        sim(1.9)
        let h = S.heard["shopdoor"] ?? (0, 0), own = S.log[n0...].filter { $0.1 == "shop door" }.count
        check(
            h.0 - own >= 1 && h.1 > 38 && h.1 < 62,
            String(format: "a shop door opens four metres away: heard %d times, %.0f dB(A) at the ear", h.0 - own, h.1))
        let L = g.life
        check(!L.canComeOut(i), "nobody appears inside a watched doorway")
        let p = g.spawnPed(.civ, D.p - D.out * D.deep, headingOf(-D.out))
        defer { g.removePed(p) }
        guard let m = L.adopt(p) else {
            check(false, "pavement by the shop")
            return
        }
        m.trip = Trip(kind: .door, name: "a shop", block: m.way.block, a: m.a, ref: i)
        L.browse(p, (m.a, i))
        check(!p.removed && m.own && m.trip == nil && m.mode == .post, "a watched shopper stays inside with the trip finished")
    }

    /// whoever is bumped into grumbles; nobody screams
    static func bump() {
        stage(11, 0)
        let S = ear
        var n = 0, loud: [Float] = [], said = 0
        for _ in 0..<40 {
            sim(1)
            guard n < 4,
                let p = g.peds.first(where: { p in
                    guard p.serial % 3 == 0, p.state == .walk, let m = p.mind, m.mode == .way, m.friend == nil, !m.own, m.grump <= 0,
                        g.time > m.cross
                    else { return false }
                    return dist(p.pos, g.player.pos) < 40
                })
            else { continue }
            n += 1
            S.record = true
            S.heard = [:]
            let l0 = S.log.count
            for _ in 0..<4 {
                g.player.pos = p.pos + perp(headingVec(p.heading)) * 0.35
                g.player.velocity = headingVec(p.heading) * 2.4
                sim(1 / 60)
            }
            if n == 1 {
                sim(0.5)
                let s = Street.s(p.pos), y = Street.n(p.pos)
                frame("bump", V3(s + 2.2, y + (y < 0 ? 1.6 : -1.6), 1.6), V3(s, y, 1.1), 50)
            } else {
                sim(0.4)
            }
            if let q = S.heard["shout"] { loud.append(q.1) }
            said += S.log[l0...].contains { $0.1 == "grumble" } ? 1 : 0
            g.player.velocity = .zero
            g.player.pos = Street.at(75, -11)
        }
        check(
            n > 1 && loud.isEmpty && said == n,
            "\(n) people bumped into: \(said) grumble, \(loud.count) scream"
                + (loud.isEmpty ? "" : String(format: " at %.0f dB(A)", loud.max()!)))
    }

    /// the soft knock of a crossing belongs to the green man
    static func knocking() {
        stage(11, 0)
        guard
            let w = g.city.walks.filter({ abs(Street.n(V2($0.p.x, $0.p.z))) < 16 && g.city.roads.nodes[$0.node].lights }).min(by: {
                abs(Street.s(V2($0.p.x, $0.p.z)) - 75) < abs(Street.s(V2($1.p.x, $1.p.z)) - 75)
            })
        else {
            check(false, "a crossing with lights")
            return
        }
        let p = V2(w.p.x, w.p.z)
        put(p + V2(0.7, 0.4), 0)
        sim(1)
        let S = ear
        S.record = true
        S.heard = [:]
        var red = 0, green = 0, old = 0, still = 0, tact: Float = 0
        sim(
            53,
            each: {
                let l = g.walkNodes.keys.map { g.city.walks[$0] }.filter { dist(V2($0.p.x, $0.p.z), S.ear) < 9 },
                    go = l.filter { g.walkState($0.node, $0.edge).0 == 0 }.count, now = S.heard["knock"]?.0 ?? 0
                tact += 1 / 60
                if go > 0 && now == old { still += 1 }
                if now > old {
                    if go == 0 {
                        red += now - old
                    } else if now - old > go {
                        red += now - old - go
                        green += go
                    } else {
                        green += now - old
                    }
                }
                old = now
            })
        log(
            "      lights within hearing: "
                + g.walkNodes.keys.map { g.city.walks[$0] }.filter { dist(V2($0.p.x, $0.p.z), S.ear) < 9 }.map {
                    "node \($0.node) street \($0.edge)"
                }.joined(separator: ", "))
        check(green > 8 && red < 2, "at the crossing: \(green) knocks while a green man shows, \(red) while none does")
    }

    /// a delivery van whose driver is frightened away neither drives on by itself nor stands there for ever
    static func van() {
        stage(11, 0)
        let R = g.city.roads, E = g.life.errands
        g.vehicles.removeAll { v in
            if v.slot != nil || dist(v.pos, g.player.pos) < 90 {
                v.node.removeFromParentNode()
                return true
            }
            return false
        }
        var v: Vehicle?
        for (i, e) in R.edges.enumerated()
        where v == nil && !e.dead && e.cls == 2 && !e.oneway
            && dist(closestOnSeg(R.nodes[e.a].p, R.nodes[e.b].p, g.player.pos).0, g.player.pos) < 100
        {
            for to in [e.a, e.b] where v == nil {
                let from = R.other(i, to), a = R.nodes[from].p, u = norm(R.nodes[to].p - a), r = perp(u), L = R.edgeLen(i),
                    s0 = Driver.sb(g.city, i, from) + 4
                if L - s0 < 40 { continue }
                let x = g.spawnCar(.van, 1, Driver.lanePoint(g.city, i, from: from, s0, 1), headingOf(u))
                x.driver = Driver(.cruise, seed: x.id)
                x.driver!.edge = i
                x.driver!.to = to
                x.driver!.lane = 1
                x.vel = u * 4
                g.popT = 1e9
                sim(0.1)
                let off = g.traffic.line(i, 1, x)
                if let k = x.driver?.cruise, k.leg.edge == i,
                    let q = stride(from: s0 + 20, to: L - 14, by: 1).first(where: { E.plan(a + u * $0 + r * off, u, x) != nil })
                {
                    k.stop = (q, off, 3)
                    v = x
                    log(
                        String(
                            format: "      stops in street %d at %.0f m of %.0f, s %.0f n %.0f", i, q, L, Street.s(a + u * q),
                            Street.n(a + u * q + r * off)))
                } else {
                    log(
                        "      street \(i) of \(L) m to \(to): leg \(x.driver?.cruise?.leg.edge ?? -1), off \(off), \(stride(from: s0 + 20, to: L - 14, by: 1).filter { E.free(a + u * $0 + r * (off + 1.6), x) }.count) places free"
                    )
                    g.removeCar(x)
                }
            }
        }
        guard let v else {
            check(false, "a van that could deliver something")
            return
        }
        var t: Float = 0
        while t < 60 && !E.jobs.contains(where: { $0.v === v }) {
            sim(0.25)
            t += 0.25
        }
        guard let j = E.jobs.first(where: { $0.v === v }) else {
            check(false, "the van stops and is unloaded")
            return
        }
        g.player.pos = v.pos - perp(v.fwd) * 9
        g.player.y = City.ground(g.player.pos)
        let seated = j.who.mind?.car === v && v.contains(j.who.pos)
        sim(2)
        check(
            seated && !j.who.removed && j.who.mind?.car == nil && v.out(j.who.pos, 0.27) == nil, "the delivery driver gets out of the van")
        sim(3)
        log(String(format: "      van %d at s %.0f n %.0f, step %d", v.id, Street.s(v.pos), Street.n(v.pos), j.step))
        let s = Street.s(j.who.pos), n = Street.n(j.who.pos)
        g.life.startle(j.who, v.pos + v.fwd * 1.5, 0.75)
        var ghost: Float = 0, away: Float = 0, back: Float = -1, moved: Float = -1
        t = 0
        let p0 = v.pos
        while t < 150 {
            sim(0.25)
            t += 0.25
            if t == 8 {
                frame(
                    "van", V3(Street.s(v.pos) + 5, Street.n(v.pos) + (Street.n(v.pos) > 0 ? -5 : 5), 1.7),
                    V3(Street.s(v.pos), Street.n(v.pos), 1.2), 55)
            }
            if v.node.parent == nil || !g.vehicles.contains(where: { $0 === v }) { break }
            if v.away {
                away += 0.25
                if v.speed > 0.5 { ghost += 0.25 }
            } else if back < 0 {
                back = t
            }
            if moved < 0 && dist(v.pos, p0) > 3 { moved = t }
            if moved >= 0 && back >= 0 { break }
        }
        log(
            String(
                format:
                    "      frightened at s %.0f n %.0f; nobody at the wheel for %.0f s, somebody again after %.0f s, on its way after %.0f s; %@",
                s, n, away, back, moved,
                j.who.removed ? "the man is gone" : String(format: "the man is %.0f m away, %@", dist(j.who.pos, v.pos), "\(j.who.state)")))
        check(
            away > 0 && ghost == 0 && back >= 0 && moved >= 0,
            String(
                format: "van without its driver: drives %.1f s with nobody at the wheel, %@", ghost,
                back < 0 ? "stays empty" : "is driven again"))
    }

    /// passengers of a taxi stay under its roof while they sit there
    static func fare() {
        stage(11, 0)
        sim(0.5)
        empty()
        g.popT = 1e9
        defer { g.popT = 0 }
        let E = g.life.errands,
            k = Cruise(
                leg: .init(edge: 0, from: 0, to: 0, lane: 0, x0: 0, x1: 1), next: .init(edge: 0, from: 0, to: 0, lane: 0, x0: 0, x1: 1),
                x: 0, v0: 1, seed: 1)
        var worst: [(Float, String)] = [], n = 0, shaken: Ped?, loaded = 0, measured = 0, left = 0
        for i in 0..<60 where n < 16 {
            let q = Street.at(26 + Float(i) * 1.7, i % 2 == 0 ? 5.2 : -5.2)
            g.vehicles.removeAll { v in
                if dist(v.pos, q) < 7 {
                    v.node.removeFromParentNode()
                    return true
                }
                return false
            }
            let v = g.spawnCar(.taxi, i % 5, q, headingOf(Street.d * (i % 2 == 0 ? 1 : -1)), parked: true)
            v.driver = Driver(.cruise, seed: 1)
            v.driver?.cruise = k
            k.stopped = 1
            let n0 = E.exits.count
            if !E.free(q - v.fwd * 0.55 + perp(v.fwd) * (v.hw + 0.5), v) {
                g.removeCar(v)
                continue
            }
            g.rain = n < 4 ? 0 : 0.9
            E.arrive(v, k)
            g.rain = 0
            guard E.exits.count > n0, let x = E.exits.last else {
                g.removeCar(v)
                continue
            }
            n += 1
            let p = x.0
            if p.mind?.brolly != nil || p.fig.scan?.level[0].children.isEmpty == false { loaded += 1 }
            var top = -Float.infinity, seat = 0
            var at = (0, Float(0)), course = ""
            for f in 0..<340 {
                if n == 5 && f == 3 {
                    g.life.startle(p, v.pos + v.fwd * 3, 1)
                    shaken = p
                }
                if n < 4 && (f == 60 || f == 208 || f == 224) {
                    let s = Street.s(v.pos), y = Street.n(v.pos), o: Float = f > 100 ? (y > 0 ? 1 : -1) : (y > 0 ? -1 : 1)
                    frame("taxi\(n)_\(f)", V3(s - 0.8, y + o * (f > 100 ? 4.6 : 4.0), 1.75), V3(s, y, 1.15), 42, 12)
                }
                sim(1 / 60)
                let x = abs(simd_dot(p.pos - v.pos, perp(v.fwd)))
                if p.removed || x < v.hw && p.fig.scene != "sit" { break }
                if p.mind?.car == nil {
                    if v.out(p.pos, 0.27) == nil && (p !== shaken || p.state != .walk) { left += 1 }
                    break
                }
                if f > 1, x <= 0.62, let b = p.fig.scan {
                    if p.fig.scene == "sit" && dist(p.pos, v.pos - v.fwd * 0.55 + perp(v.fwd) * 0.4) < 0.10 { seat += 1 }
                    let c = clampf(x * 10, 0, 6.99), i = Int(c)
                    let over =
                        p.fig.node.simdPosition.y + b.crown * b.node.simdScale.x - v.y - 1.403 + mix(fall[i], fall[i + 1], c - Float(i))
                    if f < 40 {
                        course += String(
                            format: "%d: head %.3f sink %.3f over %.3f %@ | ", f, b.crown * b.node.simdScale.x, p.sink, over, b.stance)
                    }
                    if over > top {
                        top = over
                        at = (f, x)
                    }
                }
            }
            if seat >= 60 && top.isFinite { measured += 1 }
            if top > 0 { log("      " + course) }
            if top.isFinite {
                worst.append(
                    (
                        top,
                        (p.fig.scan?.who.name ?? "?") + (shaken === p ? ", frightened" : "")
                            + String(format: " (picture %d, %.2f m out)", at.0, at.1)
                    ))
            }
            if !p.removed { g.removePed(p) }
            E.leave(v)
            g.removeCar(v)
            g.peds.removeAll { $0.removed }
            if n < 3 {
                for (p, x) in crooked("taxi \(n)") where p.fig.scene != "sit" {
                    log("      " + x)
                    bones(p.fig.scan!)
                }
            }
        }
        check(n > 4 && loaded == 0, "taxi passengers with umbrellas or bags in dry weather and rain: \(loaded) of \(n)")
        check(left == n && shaken != nil, "\(left) of \(n) get clear of the taxi, including the frightened passenger")
        worst.sort { $0.0 > $1.0 }
        check(
            n == 16 && measured >= 8 && (worst.first?.0 ?? 1) < 0,
            "\(measured) of \(n) measured for a second, passengers of a taxi, highest point against the roof: "
                + worst.prefix(8).map { String(format: "%.0f mm %@", $0.0 * 1000, $0.1) }.joined(separator: ", "))
        guard let h = E.halts.first else {
            check(false, "a bus stop")
            return
        }
        empty()
        let v = g.spawnCar(.bus, 0, h.p - h.d * 5.8 - perp(h.d) * 2.55, headingOf(h.d)), S = ear
        v.driver = Driver(.cruise, seed: 1)
        v.driver?.cruise = k
        k.leg.edge = h.edge
        k.leg.from = h.from
        k.stopped = 1
        let inn = v.pos + v.fwd * BusCar.doors[0].mid, wait = g.spawnPed(.civ, inn + perp(v.fwd) * 2.2, headingOf(-perp(v.fwd))),
            before = g.life.did["got on the bus", default: 0]
        guard let m = g.life.adopt(wait, any: true, empty: true) else {
            check(false, "somebody at the bus stop")
            return
        }
        m.errand = .bus
        m.mode = .rest
        S.record = true
        S.heard = [:]
        g.rain = 0.9
        E.arrive(v, k)
        E.step(0.1)
        E.step(0.1)
        g.rain = 0
        let off = E.exits.filter { $0.7 === v }
        check(S.heard["busdoor"]?.0 == 1, "the sliding bus doors sound once as they start opening")
        check(
            !off.isEmpty && off.allSatisfy { $0.0.mind?.brolly == nil && $0.0.fig.scan?.level[0].children.isEmpty != false },
            "bus passengers have empty hands in rain")
        let inside = !off.isEmpty && off.allSatisfy { $0.0.mind?.car === v && v.contains($0.0.pos) }
        g.lookRound()
        for _ in 0..<540 {
            E.step(1 / 60)
            g.life.sort()
            for p in g.peds where !p.removed { p.update(g, 1 / 60) }
            g.life.flush()
        }
        check(
            wait.removed && dist(wait.pos, inn) < 0.9 && g.life.did["got on the bus", default: 0] == before + 1,
            "the waiting passenger reaches the inside of the bus")
        check(
            inside && off.allSatisfy { !$0.0.removed && $0.0.mind?.car == nil && v.out($0.0.pos, 0.27) == nil },
            "everybody getting off is clear of the bus")
        for x in off { g.removePed(x.0) }
        E.leave(v)
        g.removeCar(v)
    }
    /// how far the lining of the roof falls away to the side, every 10 cm; in the middle, over the passenger, it is 1.403 m high
    private static let fall: [Float] = [0, 0.001, 0.003, 0.008, 0.014, 0.027, 0.070, 0.235]
}

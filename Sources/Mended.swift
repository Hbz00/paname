import Foundation
import simd

/// Run `--test <folder> mended [names]` to check for old street faults.
extension SelfTest {
    static func mended(_ names: String) {
        if names.hasPrefix("wearers") {
            wearers(names)
            return
        }
        let want = names.split(separator: ",").map(String.init)
        requireNames(
            want,
            [
                "sitting", "skirts", "closing", "late", "last", "fear", "within", "ring", "packs", "uproar", "thrown", "eye", "behind",
                "tangles", "siege", "chairs"
            ])
        func on(_ n: String) -> Bool { want.isEmpty || want.contains(n) }
        if on("sitting") { sitting() }
        if on("skirts") { alone() }
        begin()
        g.audio.filled.wait()
        noHud = true
        if on("closing") { closing() }
        if on("late") {
            late(8.3)
            late(20.1)
        }
        if on("last") { last() }
        if on("fear") { fear() }
        if on("within") { trapped() }
        if on("ring") { skirtRing() }
        if on("packs") { packs() }
        if want.contains("chairs") { chairs() }
        if on("uproar") { uproar() }
        if on("thrown") { thrown() }
        if on("eye") { eye(17) }
        if on("behind") { behind(21) }
        if on("tangles") { tangles() }
        if on("skirts") { skirts() }
        if on("siege") { siege() }
    }
    private static var within: [Ped] { g.peds.filter { !$0.removed && g.indoors($0.spot) } }
    private static func room(_ p: V2) -> Bool {
        g.city.rooms.contains {
            let d = p - $0.p, z = simd_dot(d, $0.out)
            return z < 0.15 && z > -$0.d - 0.3 && abs(simd_dot(d, $0.t)) < $0.half + 0.3
        }
    }
    private static func snap(_ n: String, _ from: V2, _ h: Float, _ to: V2, _ k: Float, _ fov: Float = 50) {
        frame(n, V3(Street.s(from), Street.n(from), h), V3(Street.s(to), Street.n(to), k), fov)
    }
    /// a shop that closes at half past seven, with people in it, near the modelled street
    static func early() -> Int? {
        g.city.rooms.indices.filter { i in g.city.rooms[i].times.to < 20 && g.city.whose.contains(i) }.min {
            dist(g.city.rooms[$0].p, Street.at(75, 0)) < dist(g.city.rooms[$1].p, Street.at(75, 0))
        }
    }
    /// the shops close while the player is 50 to 60 m away and looks the other way; who is still in there when he comes back?
    static func closing() {
        stage(19.2, 0)
        guard let k = early() else {
            check(false, "a shop that closes early")
            return
        }
        let R = g.city.rooms[k]
        put(g.walkSpot(R.p + R.out * 8), headingOf(-R.out))
        sim(4)
        let shut = { within.filter { !g.inShop($0.spot) } }
        log(
            String(
                format: "      19:12, player %.0f m from the shop: %d people in shops, %d of them in closed ones", dist(g.player.pos, R.p),
                within.count, shut().count))
        g.sky.hour = 20.2
        g.sky.stale = true
        sim(10)
        log("      20:12 after 10 s in front of it: \(within.count) in shops, \(shut().count) in closed ones")
        var far = R.p + R.out * 8
        for s in [Float(1), -1] {
            let q = g.walkSpot(R.p + R.t * 56 * s + R.out * 3)
            if dist(q, R.p) > 48 && dist(q, R.p) < 66 { far = q }
        }
        let l = dist(far, R.p)
        g.player.pos = far
        g.player.y = City.ground(far)
        g.player.heading = headingOf(far - R.p)
        g.yaw = g.player.heading
        sim(40)
        let own = { shut().filter { g.city.whose[$0.spot] == k }.count }
        log(String(format: "      after 40 s %.0f m away, looking away: %d in closed shops, %d in this one", l, shut().count, own()))
        let near = shut().filter {
            let d = dist($0.pos, g.player.pos)
            return d > 44 && d < 70
        }.count
        g.player.pos = g.walkSpot(R.p + R.out * 6)
        g.player.y = City.ground(g.player.pos)
        g.player.heading = headingOf(-R.out)
        g.yaw = g.player.heading
        sim(3)
        let s = Street.s(R.p), n = Street.n(R.p)
        frame("closed", V3(s, n + (n < 0 ? 5.5 : -5.5), 1.6), V3(s, n, 1.4), 60)
        check(
            near == 0 && own() == 0,
            "closed shops: \(near) people still inside 44 to 70 m away after 40 s, \(own()) in the shop when the player comes back (it closed at \(R.times.to))"
        )
    }
    /// a shot in front of a shop window: those inside put their hands up and stay in the shop
    static func fear() {
        stage(14, 0)
        var out = 0, ran = 0, all = 0, hands = 0
        for k in g.city.rooms.indices.filter({ g.city.whose.contains($0) }).sorted(by: {
            dist(g.city.rooms[$0].p, Street.at(75, 0)) < dist(g.city.rooms[$1].p, Street.at(75, 0))
        }).prefix(6) {
            let R = g.city.rooms[k]
            put(g.walkSpot(R.p + R.out * 5), headingOf(-R.out))
            sim(3)
            let own = within.filter { g.city.whose[$0.spot] == k && ($0.state == .stand || $0.state == .walk) }
            if own.isEmpty { continue }
            g.panic(R.p + R.out * 2, 14)
            sim(0.6)
            let a = own.filter { $0.state == .flee }.count, b = own.filter { $0.state == .hands }.count
            var left = Set<Int>()
            sim(5, each: { for p in own where !p.removed && !room(p.pos) { left.insert(p.serial) } })
            all += own.count
            ran += a
            hands += b
            out += left.count
            log(
                "      room \(k): \(own.count) people, after 0.6 s \(a) run, \(b) with their hands up; in the 5 s after it \(left.count) of them were outside the room"
            )
            if a > 0 {
                let s = Street.s(R.p), n = Street.n(R.p)
                frame("fear\(k)", V3(s + 3, n + (n < 0 ? 6 : -6), 1.6), V3(s, n, 1.2), 60)
            }
        }
        check(
            all > 4 && ran == 0 && out == 0,
            "a shot in front of a shop: \(ran) of \(all) people inside run, \(hands) raise their hands, \(out) got through walls or glass")
    }
    /// standing still: nobody in a shop is made and put away again
    static func skirtRing() {
        stage(14, 0)
        var best = (0, V2(0, 0))
        for s in stride(from: Float(-60), to: 220, by: 2) {
            for n in [Float(-11), 11] {
                let q = Street.at(s, n)
                if g.city.insideBuilding(q) { continue }
                let c = (0..<g.city.staffed).filter {
                    let d = dist(g.city.spots[$0].p, q)
                    return d > 70.5 && d < 73.5
                }.count
                if c > best.0 { best = (c, q) }
            }
        }
        let q = best.1,
            mid =
                (0..<g.city.staffed).filter {
                    let d = dist(g.city.spots[$0].p, q)
                    return d > 70 && d < 74
                }.reduce(V2(0, 0)) { $0 + g.city.spots[$1].p } / Float(max(1, best.0))
        put(q, headingOf(q - mid))
        sim(12)
        var seen = Set(within.map(\.serial)), made = 0, spots: [Int: Int] = [:]
        g.player.pos = q
        sim(
            30,
            each: {
                for p in within where !seen.contains(p.serial) {
                    seen.insert(p.serial)
                    made += 1
                    spots[p.spot, default: 0] += 1
                }
            })
        check(
            made <= 4,
            String(
                format:
                    "standing still for 30 s at s %.0f n %.0f with %d places in shops 70 to 74 m away: %d people made anew inside shops, %d places filled more than once (most often %d times)",
                Street.s(q), Street.n(q), best.0, made, spots.values.filter { $0 > 1 }.count, spots.values.max() ?? 0))
    }
    /// before a shop opens and after it has closed nobody goes in or comes out of it
    static func late(_ hour: Float) {
        stage(hour, 0)
        let D = g.city.doors,
            real = D.indices.filter { i in
                D[i].real
                    && g.city.rooms.contains { r in
                        dist(r.p, D[i].p) < 6 && simd_dot(r.out, D[i].out) > 0.9 && abs(simd_dot(D[i].p - r.p, r.t)) < r.half + 0.2
                    }
            },
            shut = Set(
                real.filter { i in
                    let r = g.city.rooms.min { dist($0.p, D[i].p) < dist($1.p, D[i].p) }!
                    return ![hour, hour + 24].contains { $0 > r.times.from && $0 < r.times.to }
                })
        var went: [Int: Set<Int>] = [:], shown = false
        sim(
            150,
            each: {
                for p in g.peds where !p.removed && p.spot < 0 && p.role == .civ {
                    for i in shut
                    where dist(D[i].p, p.pos) < 2.6 && simd_dot(p.pos - D[i].p, D[i].out) < -0.5
                        && abs(simd_dot(p.pos - D[i].p, perp(D[i].out))) < 1.5
                    {
                        if went[i, default: []].insert(p.serial).inserted && !shown && dist(D[i].p, g.player.pos) < 60 {
                            shown = true
                            let q = D[i].p + D[i].out * 4.5
                            frame("late\(Int(hour))", V3(Street.s(q), Street.n(q), 1.6), V3(Street.s(D[i].p), Street.n(D[i].p), 1.3), 50)
                        }
                    }
                }
            })
        let n = went.values.reduce(0) { $0 + $1.count }
        check(
            n == 0,
            String(
                format: "%.1f h: %d of %d shops with a door to walk through are closed, %d people were inside %d of them in 150 s", hour,
                shut.count, real.count, n, went.count))
    }
    /// the last visitors leave shortly before a shop shuts
    static func last() {
        stage(18.8, 0)
        var ins = [Int]()
        for _ in 0..<60 where ins.isEmpty {
            sim(2)
            ins = g.life.visits.filter { g.city.doors[$0.door].times.to < 19.6 && $0.t > 0 }.map(\.door)
        }
        if ins.isEmpty {
            check(false, "nobody went into a shop that shuts at half past seven, two minutes long")
            return
        }
        g.sky.hour = 19.42
        sim(30)
        let late = g.life.visits.filter { ins.contains($0.door) }.count
        check(late == 0, "\(ins.count) visitors shortly before closing time, \(late) of them still in there when the shop is shut")
    }
    /// visitors who walked in, and not only the staff: frightened they put their hands up, and leave by the door
    static func trapped() {
        stage(14, 0)
        var out: [Int: (V2, Bool)] = [:], wall = 0, all = 0, hands = 0
        let R = g.city.rooms.indices.filter { g.city.whose.contains($0) }.sorted {
            dist(g.city.rooms[$0].p, Street.at(75, 0)) < dist(g.city.rooms[$1].p, Street.at(75, 0))
        }.prefix(5)
        for k in R {
            let r = g.city.rooms[k]
            guard let D = g.city.doors.first(where: { $0.real && dist($0.p, r.p) < r.half + 1 && simd_dot($0.out, r.out) > 0.9 }) else {
                continue
            }
            put(g.walkSpot(r.p + r.out * 6), headingOf(-r.out))
            sim(2)
            out = [:]
            var mine: [Ped] = []
            for i in 0..<2 {
                let p = g.spawnPed(.civ, D.p - D.out * (0.7 + Float(i) * 0.6), headingOf(-D.out))
                guard g.life.adopt(p, any: true) != nil else { continue }
                p.fear = 0.9
                p.threat = r.p + r.out * 2
                p.state = .flee
                mine.append(p)
                out[p.serial] = (p.pos, false)
            }
            all += mine.count
            var up = Set<Int>()
            sim(
                16,
                each: {
                    for p in mine where !p.removed {
                        if p.state == .hands { up.insert(p.serial) }
                        let (was, gone) = out[p.serial]!
                        let z0 = simd_dot(was - r.p, r.out), z1 = simd_dot(p.pos - r.p, r.out)
                        if !gone && z0 <= 0 && z1 > 0 {
                            let side = abs(simd_dot(p.pos - D.p, r.t))
                            if side > 0.75 { wall += 1 }
                            out[p.serial]!.1 = true
                        }
                        out[p.serial]!.0 = p.pos
                    }
                })
            hands += up.count
            log(
                "      room \(k): \(mine.count) visitors, \(up.count) raised their hands, \(out.values.filter(\.1).count) came out within 16 s"
            )
        }
        check(
            all >= 6 && hands == all && wall == 0,
            "frightened visitors in shops: \(hands) of \(all) raise their hands, \(wall) go out beside the door")
    }
    /// pictures: eight people on chairs nearest to the player, outside and in the shops
    static func chairs() {
        stage(13, 0)
        sim(30)
        let S = g.peds.filter { !$0.removed && !$0.fig.node.isHidden && $0.fig.scene == "sit" }.sorted {
            dist($0.pos, g.player.pos) < dist($1.pos, g.player.pos)
        }
        for (z, l) in [("out", S.filter { !g.indoors($0.spot) }), ("in", S.filter { g.indoors($0.spot) })] {
            for (n, p) in l.prefix(6).enumerated() {
                let h = headingVec(p.heading)
                snap("chair_\(z)\(n)", p.pos + h * 1.7 + perp(h) * 0.7, 1.35, p.pos, 0.85, 50)
                log("      chair_\(z)\(n): " + (p.fig.scan?.who.name ?? "") + " " + (p.fig.scan?.stance ?? ""))
            }
        }
    }
    /// nobody sits with a rucksack on
    static func packs() {
        var bad = 0, sat = 0
        for s in [Float(75), 20, 130] {
            for h in [Float(9), 13] {
                stage(h, 0, s: s)
                sim(25)
                let q = g.peds.filter { !$0.removed && $0.fig.scene == "sit" }
                sat += q.count
                for p in q where Life.packed(p.lookId) {
                    bad += 1
                    log(
                        "      with a rucksack: \(p.fig.scan?.who.name ?? "") spot \(p.spot) indoors \(g.indoors(p.spot)) sink \(p.sink) "
                            + (p.mind.map { "\($0.errand) \($0.mode) own \($0.own)" } ?? "no mind")
                            + String(format: " s %.0f n %.0f", Street.s(p.pos), Street.n(p.pos)))
                }
            }
        }
        check(sat > 20 && bad == 0, "\(sat) people on chairs, \(bad) of them with a rucksack")
    }
    /// a chair flies, or the police shoot: those who sit or talk close by get up
    static func uproar() {
        stage(13, 0)
        let T = g.city.cafes.filter { c in g.city.spots[c.first..<c.last].contains { $0.prop >= 0 } }.min {
            dist($0.mid, Street.at(75, -11)) < dist($1.mid, Street.at(75, -11))
        }!
        func calm() -> [Ped] {
            g.peds.filter {
                !$0.removed && $0.role == .civ && ($0.state == .stand || $0.state == .walk) && !g.indoors($0.spot)
                    && ($0.fig.scene == "sit" || $0.state == .stand) && dist($0.pos, T.mid) < 9
            }
        }
        for (n, what) in ["a chair flies", "the police shoot"].enumerated() {
            put(g.walkSpot(T.mid + T.out * 7), headingOf(-T.out))
            sim(25)
            let was = calm()
            let at = was.first?.pos ?? T.mid, near = was.filter { dist($0.pos, at) < 4 }
            if n == 0 {
                guard let o = g.props.values.filter({ !$0.loose }).min(by: { dist($0.p, at) < dist($1.p, at) }) else {
                    check(false, "a chair to throw")
                    return
                }
                o.loose = true
                g.broken.insert(o.prop.id)
                o.v = T.t * 9 + T.out * 4
                o.vy = 3
            } else {
                let c = g.spawnPed(.cop, g.walkSpot(at + T.out * 5), headingOf(-T.out))
                c.mission = true
                g.enemyShot(c, hit: false, dmg: 0)
            }
            sim(2.5)
            let up = near.filter { $0.removed || $0.state == .flee || $0.state == .hands || $0.fig.scene != "sit" && $0.speed > 0.5 }.count
            snap("uproar\(n)", T.mid + T.out * 7 + T.t * 3, 1.7, T.mid, 0.9, 60)
            check(
                near.count > 0 && up == near.count, "\(what): \(up) of \(near.count) people who sit or stand within 4 m react within 2.5 s")
            for p in g.peds where p.role == .cop { g.removePed(p) }
            g.heat = 0
            stage(13, 0)
        }
    }
    /// thrown bodies come down beside vehicles and not in them
    /// somebody who lies there and is touched again stays down
    static func lying() {
        stage(11, 0)
        let q = g.walkSpot(Street.at(75, -11))
        put(g.walkSpot(q + V2(6, 0)), 0)
        let p = g.spawnPed(.civ, q, 0)
        p.mission = true
        p.knock(V2(3, 0), 2, 5)
        var n = 0
        while !(p.state == .down && p.fell > 0.9) && n < 240 {
            sim(1 / 60)
            n += 1
        }
        let back = p.onBack, low = p.fell
        p.knock(V2(-3, 1), 3, 5)
        sim(1 / 60)
        check(
            n < 240 && p.fell > low && p.onBack == back,
            "somebody lying on the ground is pushed along and does not start to fall from the feet again")
        g.removePed(p)
    }
    static func thrown() {
        lying()
        stage(11, 0)
        let v = g.spawnCar(.van, 3, g.roadSpot(Street.at(75, 0)).0, g.roadSpot(Street.at(75, 0)).1),
            w = g.spawnCar(.sedan, 5, v.pos + v.fwd * 9, v.heading)
        v.mission = true
        w.mission = true
        for x in [v, w] { x.vel = .zero }
        put(g.walkSpot(v.pos + perp(v.fwd) * 8), 0)
        var inside = 0, seen = 0, deep: Float = 0
        for (n, x) in [v, w].enumerated() {
            for k in 0..<8 {
                let a = Float(k) * .pi / 4, d = V2(sin(a), cos(a))
                let p = g.spawnPed(.civ, x.pos + d * (x.hl + 1.6), headingOf(-d))
                p.mission = true
                p.knock(-d * 6, k % 2 == 0 ? 2 : 3.6, 5)
                sim(2.6)
                if p.removed || p.state != .down { continue }
                seen += 1
                let h = headingVec(p.heading)
                var bad = false
                for t in [Float(-0.7), 0, 0.7] {
                    let q = p.pos + h * t - x.pos, e = min(x.hl - abs(simd_dot(q, x.fwd)), x.hw - abs(simd_dot(q, perp(x.fwd))))
                    if e > 0.08 && p.y < x.y + 1 {
                        bad = true
                        deep = max(deep, e)
                    }
                }
                if bad { inside += 1 }
                if k == 1 { snap("thrown\(n)", p.pos + d * 3.5, 1.7, p.pos, 0.3, 55) }
                g.removePed(p)
                g.peds.removeAll { $0.removed }
            }
        }
        check(
            seen >= 12 && inside == 0,
            String(format: "%d bodies thrown against a van and a car, %d of them lie in it, at worst %.0f cm", seen, inside, deep * 100))
    }
    /// at the wheel with the police close behind: the eye is not in their car
    static func behind(_ hour: Float) {
        stage(hour, 0)
        let s = g.roadSpot(Street.at(75, 0))
        drop(.sedan, s.0)
        sim(1.5)
        guard let v = g.player.vehicle else {
            check(false, "at the wheel")
            return
        }
        g.sinceMouse = 9
        sim(1.5)
        let e0 = V2(g.camPos.x, g.camPos.z)
        let was = g.camPos.y
        var worst = -Float.infinity, n = 0
        for k in [Kind.police, .van] {
            let c = g.spawnCar(k, 1, e0 + v.fwd * 0.3, v.heading)
            c.mission = true
            for _ in 0..<90 {
                c.pos = e0 + v.fwd * 0.3
                c.vel = .zero
                v.vel = .zero
                sim(1 / 60)
                n += 1
            }
            let top = c.y + c.spec.H, q = V2(g.camPos.x, g.camPos.z)
            if c.contains(q, 0.2) { worst = max(worst, top - g.camPos.y) }
            if c.contains(q, 0) || dist(q, c.pos) < 3 { shot("behind_\(k)") }
            log(
                String(
                    format: "      %@: eye %.2f m high (alone %.2f), roof %.2f, %.1f m from its middle", "\(k)", g.camPos.y, was, top,
                    dist(q, c.pos)))
            c.node.removeFromParentNode()
            g.vehicles.removeAll { $0 === c }
        }
        check(
            worst.isFinite && worst < -0.1, String(format: "a vehicle where the driving eye was: the eye is %.2f m above its roof", -worst))
    }
    /// in the rain on a full pavement: how often an umbrella or somebody's head is closer to the eye than 60 cm
    static func eye(_ hour: Float) {
        stage(hour, 0.9)
        sim(20)
        var way: Float = 1, sid: Float = 1
        var n = 0, brolly = 0, body = 0, shown = 0, near: Float = 9
        sim(
            90,
            each: {
                n += 1
                let s = Street.s(g.player.pos)
                if s > 150 { way = -1 }
                if s < 20 { way = 1 }
                if n % 900 == 0 { sid = -sid }
                let to = Street.at(s + way * 0.02, -11 + sid * 0.8)
                g.player.pos += (to - g.player.pos) * 1
                g.yaw = headingOf(Street.d * way)
                g.player.heading = g.yaw
                let e = V2(g.camPos.x, g.camPos.z)
                var a = false, b = false
                for p in g.peds where !p.removed && !p.fig.node.isHidden && dist(p.pos, e) < 1.7 {
                    if let u = p.mind?.brolly, u.k > 0.5, !u.hang.isHidden {
                        let d = dist(p.pos, e)
                        near = min(near, d)
                        if d < 1.15 { a = true }
                    }
                    if dist(p.pos, e) < 0.45, let x = p.fig.scan?.node, !x.isHidden { b = true }
                }
                if a { brolly += 1 }
                if b { body += 1 }
                if !g.veiled.isEmpty { shown += 1 }
            })
        check(
            brolly == 0 && body == 0,
            String(
                format:
                    "walking along the pavement in the rain for 90 s: an umbrella drawn in front of the eye in %.1f %% of the pictures, a body in %.1f %%; something was left out in %.1f %%; nearest umbrella drawn %.2f m",
                Float(brolly) / Float(n) * 100, Float(body) / Float(n) * 100, Float(shown) / Float(n) * 100, near))
        shot("rain_eye")
    }
    /// everybody in every way of sitting: the elbows stay below the shoulders and are not folded behind the back
    static func sitting() {
        guard let cast = Cast.shared else { return check(false, "a cast is loaded") }
        cast.prepare(Crowd.everyone)
        Visage.eye = V3(0, 1.5, 3)
        var high: [(Float, String)] = [], back: [(Float, String)] = []
        let lock = NSLock()
        for n in 0..<16 {
            Stand.only = "sit \(n % 8)"
            let made = Crowd.everyone.map { Body($0) }
            DispatchQueue.concurrentPerform(iterations: made.count) { i in
                let w = Crowd.everyone[i]
                guard let b = made[i], let l = b.limbs else { return }
                let base = Node()
                b.node.simdScale = V3(1, 1, 1) * w.tall
                base.addChildNode(b.node)
                b.served = n > 7
                for t in 0..<150 {
                    b.apply(.idle(Float(t) / 60), .idle(Float(t) / 60), speed: 0, scene: "sit", 1 / 60, 13, gaze: nil, at: base)
                }
                for (k, a) in l.arms.enumerated() {
                    let u = b.rig.spot(a.upper), e = b.rig.spot(a.fore)
                    lock.lock()
                    let who = "\(w.name) sit \(n % 8)\(n > 7 ? " with a cup" : "") \(k == 0 ? "left" : "right")"
                    high.append((e.y - u.y, who))
                    back.append((u.z - e.z, who))
                    lock.unlock()
                }
            }
        }
        Stand.only = nil
        func say(_ q: [(Float, String)]) -> String {
            q.sorted { $0.0 > $1.0 }.prefix(6).map { String(format: "%.0f cm ", $0.0 * 100) + $0.1 }.joined(separator: ", ")
        }
        let h = high.map(\.0).max() ?? 9, z = back.map(\.0).max() ?? 9
        check(high.count > 200 && h < -0.03, "\(high.count) arms of people on chairs, elbow against the shoulder in height: " + say(high))
        check(z < 0.20, "and behind it by at most " + say(back))
    }
    /// how far the rows of a skirt stand off compared with the way it was sewn: 1 = as sewn
    private static func rows(_ b: Body, _ k: Int, _ f: Flap) -> [Float] {
        let p = b.cloth(k)
        if p.count < f.rows * f.cols { return [] }
        func mean(_ q: [V3], _ r: Int) -> Float {
            var c = V2(0, 0)
            for i in 0..<f.cols {
                let x = q[r * f.cols + i]
                c += V2(x.x, x.z)
            }
            c /= Float(f.cols)
            var s: Float = 0
            for i in 0..<f.cols {
                let x = q[r * f.cols + i]
                s += simd_length(V2(x.x, x.z) - c)
            }
            return s / Float(f.cols)
        }
        return (0..<f.rows).map { mean(p, $0) / max(mean(f.p, $0), 0.01) }
    }
    /// how far neighbours in a row have moved apart: 1 = as sewn, 3 and more = the rows have crossed over
    private static func apart(_ b: Body, _ k: Int, _ f: Flap) -> Float {
        let p = b.cloth(k), C = f.cols
        if p.count < f.rows * C { return 0 }
        var worst: Float = 0
        for r in 1..<f.rows {
            var s: Float = 0, n: Float = 0
            for i in 0..<(f.loop ? C : C - 1) {
                let x = r * C + i, y = r * C + (i + 1) % C
                s += simd_distance(p[x], p[y])
                n += simd_distance(f.p[x], f.p[y])
            }
            worst = max(worst, s / max(n, 0.01))
        }
        return worst
    }
    /// everybody near the player in a skirt or a coat, for two minutes: does the cloth keep the way it was sewn? Who walks by is chance: when too few came in a skirt, it goes on watching, up to three times as long
    static func tangles() {
        guard let cast = Cast.shared else { return check(false, "a cast is loaded") }
        var shown = 0, near = [0, 0], n = [0, 0], bad = [0, 0], who = [[String: Float](), [:]]
        let day = [(Float(11), Float(0)), (Float(20.2), Float(0)), (Float(15), Float(0.9))]
        for (turn, (hr, rain)) in (day + day + day).enumerated() {
            if turn >= day.count && min(n[0], n[1]) > 100 { break }
            stage(hr, rain, s: 60)
            var i = 0
            sim(
                60,
                each: {
                    i += 1
                    if i % 10 != 0 { return }
                    for q in g.peds
                    where !q.removed && q.lookId >= 0 && q.lookId < Crowd.everyone.count && q.state == .walk
                        && dist(q.pos, g.player.pos) < 20
                    {
                        let w = Crowd.everyone[q.lookId]
                        guard let b = q.fig.scan, q.fig.scene != "sit", let k = cast.flaps(w).firstIndex(where: { $0.kind != .scarf })
                        else { continue }
                        let f = cast.flaps(w)[k], c = f.kind == .skirt ? 0 : 1, a = apart(b, k, f)
                        n[c] += 1
                        let far = simd_distance(Visage.eye, v3(q.pos, q.y + 1))
                        if a > 2.6 {
                            bad[c] += 1
                            near[far < 10 ? 0 : 1] += 1
                            if c == 0 && shown < 4 {
                                shown += 1
                                let h = headingVec(q.heading)
                                log(
                                    String(format: "      %@ %.1f apart, %.0f m from the eye, %.2f m/s, rows ", w.name, a, far, q.speed)
                                        + rows(b, k, f).map { String(format: "%.2f", $0) }.joined(separator: " "))
                                snap("tangle\(shown)", q.pos - h * 0.4 + perp(h) * 2.6, 1.2, q.pos, 0.75, 40)
                            }
                        }
                        who[c][w.name] = max(who[c][w.name] ?? 0, a)
                    }
                })
        }
        log("      of these \(near[0]) nearer than 10 m to the eye, \(near[1]) further away")
        for (c, t) in ["skirts", "coats"].enumerated() {
            let l = who[c].sorted { $0.value > $1.value }.prefix(5).map { String(format: "%@ %.1f", $0.key, $0.value) }.joined(
                separator: ", ")
            check(
                n[c] > 100 && Float(bad[c]) / Float(max(n[c], 1)) < 0.005,
                String(
                    format: "\(t) crossed over themselves in %.1f %% of %d looks at people walking by; most apart: ",
                    Float(bad[c]) / Float(max(n[c], 1)) * 100, n[c]) + l)
        }
    }
    /// skirts on a flat floor, one by one
    static func alone() {
        guard let cast = Cast.shared else { return check(false, "a cast is loaded") }
        cast.prepare(Crowd.everyone)
        var worst: (Float, String) = (0, ""), n = 0, sum: Float = 0, leg: (Float, String) = (0, "")
        for w in Crowd.everyone {
            guard let k = cast.flaps(w).firstIndex(where: { $0.kind == .skirt }), let b = Body(w) else { continue }
            let f = cast.flaps(w)[k], base = Node()
            b.node.simdScale = V3(1, 1, 1) * w.tall
            base.addChildNode(b.node)
            n += 1
            var m: Float = 0, c: Float = 0
            Visage.eye = V3(3, 1.6, 3)
            for turn in [Float(0), 0.9, -1.6] {
                Fitting.walk(b, base, 6, { _ in 1.35 }, turn: turn) { i, _ in
                    if i < 90 { return }
                    if let x = rows(b, k, f).max() {
                        m += x
                        c += 1
                        if x > worst.0 { worst = (x, w.name + " turning \(turn)") }
                    }
                }
            }
            sum += m / max(c, 1)
            for v in [Float(1.35), 3.4] {
                if let t = Fitting.through(w, v) {
                    log(
                        String(
                            format: "      %@ at %.1f m/s: %.2f %% of the leg above the hem outside the skirt, at worst %.0f mm", w.name, v,
                            t.share * 100, t.worst * 1000))
                    if t.share > leg.0 { leg = (t.share, w.name) }
                }
            }
        }
        check(
            n > 0 && worst.0 < 1.6,
            String(
                format: "%d skirts at a walk on a flat floor: the widest row is %.2f of its sewn width on average, at most %.2f (%@)", n,
                sum / Float(max(n, 1)), worst.0, worst.1))
        check(
            leg.0 < 0.04,
            String(format: "legs through a skirt at a walk and at a run: at most %.1f %% of what it covers (", leg.0 * 100) + leg.1 + ")")
    }
    /// and in the street, where wind and turns come in
    static func skirts() {
        guard let cast = Cast.shared else { return check(false, "a cast is loaded") }
        var shown = false, all = 0, wide = 0, peak: (Float, String) = (0, "")
        for (hn, hr) in [("day", Float(11)), ("dusk", 20.2)] {
            stage(hr, 0, s: 60)
            sim(4)
            var seen = Set<Int>()
            for _ in 0..<60 where seen.count < 4 {
                guard
                    let q = g.peds.first(where: { q in
                        q.role == .civ && q.state == .walk && q.speed > 0.7 && q.spot < 0 && q.lookId >= 0
                            && q.lookId < Crowd.everyone.count && !seen.contains(q.lookId) && dist(q.pos, g.player.pos) < 90
                            && !g.city.insideBuilding(q.pos) && cast.flaps(Crowd.everyone[q.lookId]).contains { $0.kind == .skirt }
                    }), let b = q.fig.scan
                else {
                    sim(1)
                    continue
                }
                seen.insert(q.lookId)
                let w = Crowd.everyone[q.lookId], k = cast.flaps(w).firstIndex { $0.kind == .skirt }!, f = cast.flaps(w)[k]
                var m: Float = 0, c: Float = 0, top: Float = 0
                for i in 0..<1200 {
                    let h = headingVec(q.heading)
                    g.player.pos = q.pos - h * 3 + perp(h) * 2
                    sim(1 / 60)
                    if i < 60 || q.removed || q.state != .walk { continue }
                    if let x = rows(b, k, f).max() {
                        m += x
                        c += 1
                        all += 1
                        if x > 1.5 {
                            wide += 1
                            if !shown && top > 1.5 {
                                shown = true
                                let h = headingVec(q.heading)
                                snap("skirt_widest", q.pos - h * 0.6 + perp(h) * 2.2, 1.1, q.pos, 0.75, 40)
                            }
                        }
                        top = max(top, x)
                    }
                }
                if top > peak.0 { peak = (top, w.name + " " + hn) }
                log(
                    String(
                        format: "      %@ %@ %.2f m/s: widest row %.2f of its sewn width on average, at most %.2f", hn, w.name, q.speed,
                        m / max(c, 1), top))
                if seen.count <= 2 {
                    let h = headingVec(q.heading)
                    snap("skirt_\(hn)\(seen.count)", q.pos - h * 2.2 + perp(h) * 1.6, 1.3, q.pos + h * 0.3, 0.7, 45)
                }
            }
        }
        check(
            all > 500 && Float(wide) / Float(max(all, 1)) < 0.01,
            String(
                format: "skirts in the street: wider than one and a half times their cut in %.1f %% of %d pictures, at most %.2f (%@)",
                Float(wide) / Float(max(all, 1)) * 100, all, peak.0, peak.1))
    }
    /// the fullest place with the police after the player, for every wanted level: whoever does not fit into the list of bones is not drawn at all
    static func siege() {
        var lost = 0, most = 0
        for (lv, heat) in [(0, Float(0)), (3, 65), (4, 90), (5, 110)] {
            stage(13, 0)
            let q = g.walkSpot(V2(-120, 132))
            put(q, 0.6)
            sim(8)
            var top = 0, gone = 0, cops = 0, ppl = 0
            for _ in 0..<10 {
                g.heat = heat
                g.player.hp = 1e6
                if !g.player.gone { g.player.pos = q }
                sim(3)
                r.resize(640, 400, sharp)
                shot("siege", 1)
                let on = g.peds.filter { !$0.removed && !$0.fig.node.isHidden }
                var bones = 0, miss = 0
                for p in on {
                    for c in p.fig.node.children where c.rig != nil && !c.isHidden {
                        if c.palette < Int(r.frame) - 1 { miss += 1 } else { bones += c.rig!.palette.count * 2 }
                    }
                }
                top = max(top, bones)
                gone = max(gone, miss)
                cops = max(cops, on.filter { $0.role == .cop }.count)
                ppl = max(ppl, on.count)
            }
            log(
                String(
                    format: "      wanted level %d: %d people, %d officers, at most %d of %d bones; not drawn at most %d bodies", lv, ppl,
                    cops, top, Renderer.boneMax, gone))
            lost += gone
            most = max(most, top)
            g.heat = 0
            g.player.hp = 100
        }
        check(
            lost == 0,
            "with the police there everybody has room in the list of bones: at most \(most) of \(Renderer.boneMax), \(lost) bodies left out"
        )
    }
}

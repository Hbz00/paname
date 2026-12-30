import Foundation
import Metal
import QuartzCore
import simd

/// `town trailer:<file>`: films the real game, picture by picture, together with what is heard. One line of the file is one shot:
/// `name at=x,z h=heading hour=16 rain=0 warm=4 secs=6 [walk=1|run=1|car=sport] [seed=3] [turn=radians a second] [cam=...] [hud=1]`
/// press=13@0-9,2@1.2-2.6 presses keys by their number from second to second instead of the traffic's driver, kmh=40 is the speed it begins with.
/// to=x,z has her race there (limit=metres a second), stars=60 keeps the police after her with so much heat, colour= paints the car;
/// lang=fr writes the display (hud=1) in French, otherwise it is English.
/// story=race begins that chapter with its giver and, when it is the race, puts her on the line. talk=1 stays with the giver.
/// cam=play is the player's own camera; cam=giver,right,ahead,up,look up,field of view looks at whoever gives the mission; cam=ride,right,ahead,up,look right,look ahead,look up,field of view goes along with her or her vehicle;
/// cam=path,x,z,h,look x,look z,look h,metres a second ahead,up,right,field of view glides through the street.
/// words=THE_STREET/IS_OPEN lays two lines of cut letters into the picture (_ is a space, / begins a new line). People nearer than
/// wordsfar=40 metres walk in front of them; with cover=all everything nearer does, walls and trees too. wordsat=left,top,width says where they stand, in shares of the picture's width (0.044,0.046,0.9125),
/// paper=FF9DB0 sets the colour, dark=0.3 darkens the street behind the lettering, from=1 and until=4 the
/// seconds between which they are there. card=1 opens the shot (with story=) with the chapter card.
/// The pictures go into `<name>.raw`, four bytes a pixel. Make that file or a named pipe before the run. The sound goes into `<name>.wav`.
extension SelfTest {
    private struct FilmShot {
        let name: String
        private let said: [String: String]
        init(_ line: Substring) {
            let w = line.split(separator: " ").map(String.init)
            name = w[0]
            said = Dictionary(
                w.dropFirst().compactMap { q in
                    let p = q.split(separator: "=", maxSplits: 1).map(String.init)
                    return p.count == 2 ? (p[0], p[1]) : nil
                }, uniquingKeysWith: { $1 })
        }
        func text(_ k: String) -> String? { said[k] }
        func all(_ k: String) -> [Float] { said[k].map { $0.split(separator: ",").compactMap { Float($0) } } ?? [] }
        func one(_ k: String, _ other: Float) -> Float { all(k).first ?? other }
    }

    static func trailer(_ t: Town, _ file: String) {
        guard let text = try? String(contentsOfFile: file, encoding: .utf8) else { return check(false, "the list of shots") }
        begin()
        g.missions.lines = []
        for line in text.split(separator: "\n") where !line.hasPrefix("#") && !line.trimmingCharacters(in: .whitespaces).isEmpty {
            film(t, FilmShot(line))
        }
    }

    private static func film(_ t: Town, _ s: FilmShot) {
        let at = s.all("at"), W = big, H = tall, secs = s.one("secs", 6), warm = s.one("warm", 4)
        guard at.count == 2 else { return check(false, "\(s.name): a place") }
        french = s.text("lang") == "fr"
        let heading = s.one("h", 0), spot = V2(at[0], at[1])
        place(s.text("car") == nil ? g.walkSpot(spot) : spot, heading, s.one("hour", 15), s.one("rain", 0))
        g.sky.stale = true
        g.player.hp = 1e6
        var keys: [UInt16] = []
        if let kind = s.text("car") {
            guard let k = Kind.allCases.first(where: { "\($0)" == kind }), drop(k, spot, Int(s.one("colour", 4))), let v = g.player.vehicle
            else {
                return check(false, "\(s.name): at the wheel")
            }
            // the driver of the traffic takes the wheel, into the direction asked for
            if cos(v.heading - heading) < 0 { v.heading = wrapPi(v.heading + .pi) }
            let bot = Driver(.cruise, seed: Int(s.one("seed", 5))), R = g.city.roads
            if let e = t.graph.nearest(v.pos, cars: true, reach: 1) {
                let E = R.edges[e.0]
                bot.edge = e.0
                bot.to = E.oneway || simd_dot(R.nodes[E.b].p - R.nodes[E.a].p, v.fwd) >= 0 ? E.b : E.a
            }
            if s.text("press") == nil { g.autopilot = bot }
            if s.all("to").count == 2 {
                let b = Driver(.race, seed: Int(s.one("seed", 5)))
                b.limit = s.one("limit", 20)
                b.follow(g.city.roads.route(v.pos, V2(s.all("to")[0], s.all("to")[1])))
                g.autopilot = b
            }
        } else if s.one("walk", 0) + s.one("run", 0) > 0 {
            keys = s.one("run", 0) > 0 ? [13, 56] : [13]
        }
        var giver: (V2, V2)?
        if let c = s.text("story").flatMap(Chapter.init(rawValue:)), let st = g.story {
            giver = begin(t, st, c, s.one("talk", 0) > 0)
            if s.one("talk", 0) <= 0 {
                let b = Driver(.race, seed: 3)
                b.limit = s.one("limit", 25)
                b.follow(st.lapLine())
                g.autopilot = b
            }
        }
        let turn = s.one("turn", 0), cam = s.text("cam") ?? "play", c = s.all("cam"), hud = s.one("hud", 0) > 0
        var on = false, frames = 0, eye = V3(0, 0, 0), facing = heading
        let tx = Measure.screen(W, H, true)
        var row = [UInt8](repeating: 0, count: W * H * 4)
        let pipe = FileHandle(forWritingAtPath: out + "/\(s.name).raw")
        check(pipe != nil, "\(s.name): a pipe for the pictures")
        g.hud.size = CGSize(width: 1280, height: 720)
        r.reset = true
        r.exposure = 0.3
        func step(_ now: Float) {
            if keys.count > 0 && turn != 0 { g.yaw = wrapPi(g.yaw + turn / 60) }
            g.heat = s.one("stars", 0)
            if let q = giver, cam.hasPrefix("giver") {
                let f = q.1, side = perp(f), y = City.ground(q.0)
                aim(v3(q.0 + side * c[0] + f * c[1], y + c[2]), v3(q.0, y + c[3]), c[4])
            }
            if cam.hasPrefix("ride") {
                let who = g.player.vehicle, h = who?.heading ?? g.player.heading
                facing = wrapPi(facing + wrapPi(h - facing) * 0.06)
                let f = V2(sin(facing), cos(facing)), q = perp(f), p = who?.pos ?? g.player.pos, y = City.ground(p)
                eye = v3(p + q * c[0] + f * c[1], y + c[2])
                aim(eye, v3(p + q * c[3] + f * c[4], y + c[5]), c[6])
            } else if cam.hasPrefix("path") {
                let e = v3(V2(c[0], c[1]), City.ground(V2(c[0], c[1])) + c[2]), l = v3(V2(c[3], c[4]), City.ground(V2(c[3], c[4])) + c[5])
                let f = simd_normalize(V3(l.x - e.x, 0, l.z - e.z)), q = V3(-f.z, 0, f.x), k = max(0, now)
                let move = f * (c[6] * k) + V3(0, c[7] * k, 0) + q * (c[8] * k)
                aim(e + move, l + move, c[9])
            }
        }
        func aim(_ e: V3, _ l: V3, _ field: Float) {
            g.camPos = e
            g.scene.cam.pos = e
            g.scene.cam.look = l
            g.scene.cam.fieldOfView = field
        }
        var carded = false
        let lines = s.text("words")?.replacingOccurrences(of: "_", with: " ").components(separatedBy: "/"), from = s.one("from", -0.4),
            until = s.one("until", 1000), box = s.all("wordsat").map(Double.init)
        func picture(_ now: Float) {
            step(now)
            if s.one("card", 0) > 0, now >= 0, !carded, let st = g.story, let m = g.missions.current {
                carded = true
                Card.wanted = true
                g.heat = 0
                _ = st.card(m)
                Card.wanted = nil
            }
            _ = g.card.step(g, Float(1) / 60, [])
            if let lines {
                var w = Words(lines: lines, place: .init(), far: s.one("wordsfar", 40), people: s.text("cover") != "all")
                w.dark = s.one("dark", 0)
                if box.count == 3 { w.place = .init(left: box[0], top: box[1], wide: box[2]) }
                if let p = s.text("paper").flatMap({ Int($0, radix: 16) }) { w.paper = p }
                r.paper.words = now >= from && now < until ? w : nil
            }
            g.atmosphere(0)
            g.models.settle(g.vehicles, g.scene.cam.pos)
            if hud { g.hud.update(Float(1) / 60) }
            r.render(g.scene, time: g.time, dt: now < -warm + 0.5 ? 0.4 : 1 / 60, hud: hud ? g.hud : nil, target: tx, wait: true)
            guard on else { return }
            tx.getBytes(&row, bytesPerRow: W * 4, from: MTLRegionMake2D(0, 0, W, H), mipmapLevel: 0)
            row.withUnsafeBytes { try? pipe?.write(contentsOf: $0) }
            frames += 1
        }
        if giver == nil { t.arrive(spot, whole: true) }
        sim(warm, keys, each: { step(-warm) })
        // the picture needs a moment to settle, as after every jump
        for _ in 0..<40 { autoreleasepool { picture(-warm) } }
        on = true
        let press = (s.text("press") ?? "").split(separator: ",").compactMap { q -> (UInt16, Float, Float)? in
            let p = q.split(whereSeparator: { $0 == "@" || $0 == "-" }).compactMap { Float($0) }
            return p.count == 3 ? (UInt16(p[0]), p[1], p[2]) : nil
        }
        if let v = g.player.vehicle, let k = s.all("kmh").first { v.vel = v.fwd * k / 3.6 }
        let (sound, _) = record(secs, keys: keys, solo: false) { now in
            for k in Set(press.map(\.0)) { g.input.key(k, press.contains { $0.0 == k && now >= $0.1 && now < $0.2 }) }
            if now > 0 { autoreleasepool { picture(now) } }
        }
        r.paper.words = nil
        for k in Set(press.map(\.0)) { g.input.key(k, false) }
        try? pipe?.close()
        sound.write(out + "/\(s.name).wav")
        g.autopilot = nil
        g.heat = 0
        if giver != nil { g.missions.fail("film") }
        g.missions.lines = []
        log(
            "\(s.name): \(frames) pictures of \(W)x\(H); she is at \(g.player.pos), " + street(t, g.player.pos)
                + (g.player.vehicle.map { String(format: ", %.0f km/h", len($0.vel) * 3.6) } ?? "")
                + ", police cars "
                + g.vehicles.filter { $0.kind == .police }.map { "\(Int(dist($0.pos, g.player.pos)))" }.joined(separator: " "))
        check(frames > Int(secs * 60) - 3, "\(s.name): filmed to the end")
    }

    /// Begins a chapter as the player would, with the giver, and hands back where the giver stands and which way the door looks.
    private static func begin(_ t: Town, _ s: Story, _ c: Chapter, _ talk: Bool) -> (V2, V2) {
        s.reset(nil)
        func need(_ c: Chapter) {
            for n in c.needs where !s.state.done.contains(n) {
                need(n)
                s.state.done.append(n)
            }
        }
        need(c)
        let d = s.giver(c).1, at = s.post(d)
        if g.player.vehicle != nil { g.exitCar(force: true) }
        put(at + d.out * 1.2, headingOf(d.out * -1))
        g.rest()
        t.arrive(at, whole: true)
        sim(0.7)
        g.input.hit("use")
        sim(0.1)
        check(s.now == c, "\(c) begins for the film")
        if !talk, let v = g.missions.cars.first {
            put(v.pos - perp(v.fwd) * (v.hw + 0.9), v.heading)
            t.arrive(v.pos, whole: true)
            sim(0.4)
            g.input.hit("use")
            sim(9, until: { g.player.vehicle === v })
        }
        return (at, d.out)
    }
}

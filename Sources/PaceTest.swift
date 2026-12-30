import Metal
import AppKit
import simd

/// Graphics time while the camera moves along the boulevard. A picture on the move costs more than one from a fixed spot: near shadows, distance versions and gathered light all have to follow.
enum Pace {
    static var g: Game { SelfTest.g }
    static var r: Renderer { SelfTest.r }
    /// how the camera goes: from where along the street, on which line across it, how fast (metres a second), and how many pictures are timed
    struct Move { var name: String, x: Float, z: Float, speed: Float, n: Int }
    static let moves = [
        Move(name: "still", x: -57, z: 127, speed: 0, n: 90), Move(name: "walk", x: -60, z: 127, speed: 1.5, n: 180),
        Move(name: "drive", x: -70, z: 137, speed: 14, n: 380)
    ]
    /// one picture `k` steps along the way
    static func one(_ m: Move, _ k: Int, _ tx: MTLTexture) {
        autoreleasepool {
            g.tick(1 / 60)
            let x = m.x + m.speed * Float(k) / 60, p = V3(x, City.ground(V2(x, m.z)) + 1.7, m.z)
            g.camPos = p
            g.scene.cam.pos = p
            g.scene.cam.look = p + V3(sin(1.45), 0, cos(1.45)) * 30
            g.scene.cam.fieldOfView = 62
            g.atmosphere(0)
            r.render(g.scene, time: g.time, dt: 1 / 60, hud: g.hud, target: tx, wait: true)
        }
    }
    static func at(_ v: [Double], _ q: Double) -> Double {
        let s = v.sorted()
        return s.isEmpty ? 0 : s[min(s.count - 1, Int(Double(s.count) * q))]
    }
    /// Time a walk and a drive in the same street by day and on a rainy night.
    static func perf(_ at0: String, _ tx: MTLTexture) {
        for m in moves where m.speed > 0 {
            for k in 0..<20 { one(m, k - 20, tx) }
            var ms: [Double] = []
            for k in 0..<m.n {
                one(m, k, tx)
                ms.append(r.gpuMS)
                usleep(500)
            }
            SelfTest.log(
                String(
                    format: "%@ %@: game 0, prepare 0, gpu quarter %.1f median %.1f p95 %.1f ms, %d of %d over 16.7", at0, m.name,
                    at(ms, 0.25), at(ms, 0.5), at(ms, 0.95), ms.filter { $0 > 16.7 }.count, ms.count))
        }
    }
    /// "all,none,3": the time of each way of drawing, taken in turn. AT=day,night MOVES=still,walk,drive ROUNDS=4, PROF=1 for the time of each pass, LINE=1 for when each begins and ends
    static func study(_ a: String) {
        SelfTest.begin()
        let tx = Measure.screen(2784, 1604, false), ways = Measure.parse(a.isEmpty ? "all,none" : a),
            rounds = Measure.env("ROUNDS").flatMap { Int($0) } ?? 4,
            want = (Measure.env("MOVES") ?? "still,walk,drive").split(separator: ",").map(String.init)
        for (n, hr, w) in [
            ("day", Float(11), Float(0)), ("low", 18.6, 0), ("night", 22.5, 1), ("dusk", 20.4, 0), ("clear", 22.5, 0), ("shower", 11, 1),
            ("dawn", 6, 0)
        ] where (Measure.env("AT") ?? "day,night").split(separator: ",").map(String.init).contains(n) {
            g.fixedRain = w
            g.sky.hour = hr
            SelfTest.put(g.walkSpot(V2(-57, 125)), 1.4)
            SelfTest.sim(0.5)
            for m in moves where want.contains(m.name) {
                var ms: [[Double]] = ways.map { _ in [] }, cp = ms
                let len = max(m.n / 4, 60)
                // each round goes over another stretch of the way, and every way of drawing sees the same stretches
                for q in 0..<rounds {
                    let from = (q % 4) * len
                    for j in ways.indices {
                        let i = (j + q) % ways.count
                        Renderer.cfg = ways[i].1
                        for k in 0..<(len + 40) {
                            let t0 = CACurrentMediaTime()
                            one(m, from + k - 40, tx)
                            if k >= 40 {
                                ms[i].append(r.lastMS)
                                cp[i].append((CACurrentMediaTime() - t0) * 1000 - r.lastMS)
                            }
                        }
                    }
                }
                for (i, w) in ways.enumerated() {
                    SelfTest.log(
                        String(
                            format: "%@ %@ %@: quarter %.2f median %.2f p95 %.2f, tenth %.2f, processor %.2f", n, m.name, w.0,
                            at(ms[i], 0.25), at(ms[i], 0.5), at(ms[i], 0.95), at(ms[i], 0.1), at(cp[i], 0.5)))
                }
                if Measure.env("PROF") != nil {
                    for w in ways {
                        Renderer.cfg = w.1
                        for k in 0..<10 { one(m, k, tx) }
                        r.prof = true
                        r.passMS = [:]
                        r.tris = [:]
                        for k in 10..<50 { one(m, k, tx) }
                        r.prof = false
                        for (k, v) in r.tris.sorted(by: { $0.key < $1.key }) { SelfTest.log("   \(w.0) \(k) \(v)") }
                        SelfTest.log(
                            "   \(w.0): "
                                + r.passMS.map { ($0.key, at($0.value, 0.25)) }.sorted { $0.1 > $1.1 }.filter { $0.1 > 0.02 }.map {
                                    "\($0.0) \(String(format: "%.2f", $0.1))"
                                }.joined(separator: ", ")
                                + "; rays \(r.paneRays.0 / 1000)k panes, \(r.paneRays.1 / 1000)k bounced, \(r.paneRays.2 / 1000)k mirrors")
                    }
                }
                if Measure.env("LINE") != nil {
                    for w in ways {
                        Renderer.cfg = w.1
                        for k in 0..<10 { one(m, k, tx) }
                        r.line = true
                        r.times = [:]
                        for k in 10..<50 { one(m, k, tx) }
                        r.line = false
                        SelfTest.log("   \(w.0) line: " + r.plan())
                    }
                }
            }
        }
        Renderer.cfg = ~0
    }
    /// the time of a picture over the whole evening and the early morning, dry and in the rain, walking and driving along the boulevard: which moment of the day is the worst. A little over a minute. HOURS=20,20.5 WET=0,1 MOVES=walk,drive ROUNDS=1 WAYS=all,none N=48
    static func sweep() {
        SelfTest.begin()
        g.missions.lines = []
        g.missions.cooldown = 1e9
        let tx = Measure.screen(2784, 1604, false), n = Measure.env("N").flatMap { Int($0) } ?? 48,
            rounds = Measure.env("ROUNDS").flatMap { Int($0) } ?? 1, ways = Measure.parse(Measure.env("WAYS") ?? "all"),
            want = (Measure.env("MOVES") ?? "walk,drive").split(separator: ",").map(String.init)
        let
            hours =
                Measure.env("HOURS")?.split(separator: ",").compactMap { Float($0) } ?? [
                    6, 6.5, 7, 7.5, 8, 17, 17.5, 18, 18.5, 19, 19.5, 20, 20.5, 21, 21.5, 22, 22.5
                ], wets = (Measure.env("WET") ?? "0,1").split(separator: ",").compactMap { Float($0) }
        SelfTest.put(g.walkSpot(V2(-57, 125)), 1.4)
        SelfTest.sim(0.5)
        var all: [String: [Double]] = [:], leap: [String: Double] = [:]
        func name4(_ h: Float, _ w: Float, _ m: String, _ c: String) -> String { "\(h) \(w) \(m) \(c)" }
        var floor = 1e9, again = 0
        // a stretch far slower than the best so far was disturbed by another program: it is driven once more, PATIENCE=8 times in all
        let most = Measure.env("PATIENCE").flatMap { Int($0) } ?? 8
        func stretch(_ m: Move, _ from: Int, _ h: Float) -> [Double] {
            var best: [Double] = [], low = 1e9
            for _ in 0..<8 {
                g.sky.hour = h
                var ms: [Double] = []
                for k in 0..<(n + 14) {
                    one(m, from + k - 14, tx)
                    if k >= 14 { ms.append(r.lastMS) }
                }
                let q = at(ms, 0.25)
                if q < low {
                    low = q
                    best = ms
                }
                floor = min(floor, q)
                if q < floor * 1.4 || again >= most { break }
                again += 1
                usleep(900_000)
            }
            return best
        }
        for q in 0..<rounds {
            for h in hours {
                for w in wets {
                    g.fixedRain = w
                    g.sky.hour = h
                    g.sky.stale = true
                    for m in moves where want.contains(m.name) {
                        for (name, c) in ways {
                            Renderer.cfg = c
                            let ms = stretch(m, q * n, h), key = name4(h, w, m.name, name)
                            all[key, default: []] += ms
                            leap[key] = max(leap[key] ?? 0, Pace.leap(ms, key))
                        }
                    }
                }
            }
        }
        func cell(_ h: Float, _ w: Float, _ m: String, _ c: String) -> String {
            let k = name4(h, w, m, c), v = all[k] ?? []
            return String(format: "%5.1f %5.1f %5.1f %4.1f", at(v, 0.25), at(v, 0.5), at(v, 0.95), leap[k] ?? 0)
        }
        SelfTest.log("SWEEP each: quarter, median, p95, the furthest a picture stands above its neighbours")
        for (name, _) in ways {
            var top: [String] = []
            for w in wets {
                for m in want { top.append((m + (w > 0 ? " in the rain" : " dry")).padding(toLength: 22, withPad: " ", startingAt: 0)) }
            }
            SelfTest.log("SWEEP \(name)  hour | " + top.joined(separator: " | "))
            for h in hours {
                var row: [String] = []
                for w in wets { for m in want { row.append(cell(h, w, m, name)) } }
                SelfTest.log("SWEEP \(name) " + String(format: "%5.2f | ", h) + row.joined(separator: " | "))
            }
        }
        Renderer.cfg = ~0
    }
    /// how far a picture stands above the middle of the four around it, at the most; with a place it names the pictures that leap by 2.5 ms or more. WAYS=all,all,all drives the same stretch again: a leap that never comes back at the same picture is another program on the chip
    static func leap(_ v: [Double], _ place: String? = nil) -> Double {
        var top = 0.0
        if v.count > 4 {
            for i in 2..<(v.count - 2) {
                let near = [v[i - 2], v[i - 1], v[i + 1], v[i + 2]].sorted()[2]
                top = max(top, v[i] - near)
                if let place = place, v[i] >= near + 2.5 {
                    SelfTest.log("LEAP \(place) picture \(i): " + String(format: "%.1f ms, around it %.1f", v[i], near))
                }
            }
        }
        return top
    }
}

extension Paces {
    /// Sixteen-centimetre kerbs at three intervals so that the heel meets the edge at different phases.
    static let kerbs: [Course] = {
        func course(_ n: String, _ seconds: Float, _ speed: Float, _ period: Float, _ lip: Float) -> Course {
            Course(
                name: n, seconds: seconds, speed: { clampf(($0 - 0.5) * 3, 0, 1) * speed },
                floor: { $0.y.truncatingRemainder(dividingBy: period) > lip ? 0.16 : 0 })
        }
        return [course("kerbs", 12, 1.35, 5.3, 2.9), course("kerbs2", 40, 1.36, 7.13, 3.47), course("kerbs3", 40, 1.2, 6.71, 3.11)]
    }()

    /// Final bone turns from the first picture, including the change from a distant pose and the waiter's actual reaches.
    static func hands() -> [(Bool, String)] {
        Floor.ground = { _ in 0 }
        Floor.high = Floor.ground
        Swing.gust = .zero
        let waiters = Crowd.waiters.map { w -> Look in
            var l = Look.zelie
            l.who = w
            l.person = w.body
            return l
        }
        let groups = [("service", waiters), ("stop, phone and restart", Array(looks([]).dropFirst())), ("first steps", [Look.zelie])]
        Figure.prepare(waiters + looks([]))
        return groups.map { title, cast in
            var worst: Float = 0, arm: Float = 0, foot: Float = 0, far: Float = 0, at = "", count = 0
            for l in cast {
                let f = Figure(l), dt: Float = 1 / 60
                guard let b = f.scan, let limbs = b.limbs else { continue }
                let bones = limbs.arms.flatMap { [$0.fore, $0.hand] } + limbs.legs.map(\.foot)
                var old: [simd_quatf] = [], wrist: [V3] = [], drive = Drive(), p = V2.zero, ph: Float = 0
                for i in 0..<360 {
                    let t = Float(i) * dt, hero = b.who.name == "zelie", serves = b.who.name.hasPrefix("waiter")
                    var v = quick.speed(t), h: Float = 0
                    if hero {
                        if i == 1 { b.settle() }
                        let d: V2 = i == 0 || i % 100 >= 68 ? .zero : (i >= 200 ? V2(1, 0) : V2(0, 1))
                        drive.step(d, top: i < 100 ? 1.4 : 3.9, face: i >= 200 ? 0 : nil, ground: true, dt)
                        if i > 0 { b.motion?.told = drive }
                        p += drive.v * dt
                        v = len(drive.v)
                        h = drive.heading
                    } else {
                        p.y += v * dt
                        if serves {
                            if i == 45 {
                                f.carry(Node(), 0, .tray)
                                f.reach(0, V3(0.235, 1.175, 0.265) / f.tall)
                            }
                            if i == 157 { f.reach(1, V3(-0.10, 0.86, 0.44) / f.tall) }
                            if i == 205 { f.reach(1, nil) }
                            if i == 233 {
                                f.carry(nil, 0, .free)
                                f.reach(0, nil)
                            }
                        } else {
                            f.scene = (145..<192).contains(i) ? "phone" : ((192..<254).contains(i) ? "call" : nil)
                        }
                    }
                    f.node.simdPosition = v3(p, 0)
                    f.node.simdOrientation = simd_quatf(angle: h, axis: V3(0, 1, 0))
                    let distant = !hero && (88..<112).contains(i)
                    Visage.eye = v3(p, 1.5) + V3(i == 0 ? 30 : (distant ? 17 : (i >= 110 ? 9.7 : 3)), 0, 0)
                    ph += dt * Pose.cadence(v)
                    f.phase = ph
                    f.speed = v
                    if distant && i % 8 != 7 { continue }
                    f.apply(
                        v > 0.2 ? .move(ph, Pose.runs(v), Pose.amp(v)) : .idle(t), distant ? 8 * dt : dt,
                        rate: hero ? (i == 0 ? 60 : 15) : 14)
                    let now = bones.map { b.rig.turn($0) }, hands = limbs.arms.map { b.rig.spot($0.hand) * f.tall }
                    if !old.isEmpty && !distant {
                        for k in now.indices {
                            let turn = 2 * acos(min(1, abs(simd_dot(now[k].vector, old[k].vector)))) * 180 / Float.pi
                            if k < 4 { arm = max(arm, turn) } else { foot = max(foot, turn) }
                            if turn > worst {
                                worst = turn
                                at = "\(b.who.name) \(b.rig.bones[bones[k]].name) frame \(i)"
                            }
                        }
                        for k in hands.indices { far = max(far, simd_distance(hands[k], wrist[k])) }
                    }
                    old = now
                    wrist = hands
                }
                count += 1
            }
            return (
                count == cast.count && count > 0 && worst <= 25,
                String(
                    format: "%@, %d people within 10 m, arms %.2f, feet %.2f degrees per picture (at most 25), wrist %.1f cm, ", title,
                    count, arm, foot, far * 100) + at
            )
        }
    }
}

import Foundation
import simd
import os

/// Checks of the sound engine alone, without town, window or loudspeaker: `Paname --sound <folder> [names]`.
enum SoundTest {
    static var bad = 0, all = 0
    /// checks that need more than the game has, from tools/sound
    static var more: [(name: String, run: (String) -> Void)] = []
    static func check(_ ok: Bool, _ m: String) {
        all += 1
        if !ok { bad += 1 }
        print((ok ? "PASS " : "FAIL ") + m)
    }
    static func f(_ x: Float, _ d: Int = 1) -> String { String(format: "%.\(d)f", x) }
    /// lets a tone or noise sound at a place through the paths of short sounds
    static func tone(_ hz: Float, _ secs: Float) -> Snip {
        let n = Int(secs * SR), p = UnsafeMutablePointer<Int16>.allocate(capacity: n)
        for i in 0..<n { p[i] = Int16(sinf(2 * .pi * hz * Float(i) / SR) * 16000) }
        return Snip(p: UnsafePointer(p), n: Int32(n), rate: 1, gain: 1 / 16000)
    }
    static func hiss(_ secs: Float) -> Snip {
        var r = Noise(s: 5)
        let n = Int(secs * SR), p = UnsafeMutablePointer<Int16>.allocate(capacity: n)
        for i in 0..<n { p[i] = Int16(r.f() * 16000) }
        return Snip(p: UnsafePointer(p), n: Int32(n), rate: 1, gain: 1 / 16000)
    }
    static func put(_ g: Bench, _ c: Snip, _ p: V2, _ gain: Float = 0.1, occ: Float = 0, cls: Int32 = 1) {
        g.mx.add(Hit(clip: c.p, n: c.n, rate: c.rate, gain: c.gain * gain, placed: true, p: p, occ: occ, echo: 0, cls: cls))
    }
    /// how much later the right side hears it, in milliseconds (positive: source on the left)
    static func lag(_ s: Sound) -> Float {
        var best: Float = -2, at = 0
        let n = min(20000, s.l.count - 200)
        for k in -60...60 {
            let c = Sound.corr(s.l[(100)..<(100 + n)], s.r[(100 + k)..<(100 + k + n)])
            if c > best {
                best = c
                at = k
            }
        }
        return Float(at) / SR * 1000
    }
    static func pitch(_ x: ArraySlice<Float>) -> Float {
        let a = Array(x)
        var z: [Float] = []
        for i in 1..<a.count where a[i - 1] < 0 && a[i] >= 0 { z.append(Float(i - 1) + a[i - 1] / (a[i - 1] - a[i])) }
        return z.count < 3 ? 0 : Float(z.count - 1) / (z.last! - z.first!) * SR
    }

    static func run(_ out: String, _ only: [String]) {
        if let f = only.first(where: { $0.hasPrefix("tape:") }) {
            return tape(out, String(f.dropFirst(5)).split(separator: ",").map(String.init))
        }
        let groups = ["space", "engines", "bank", "echo", "cabin", "mix", "cost", "weather"] + more.map(\.name)
        if let name = only.first(where: { !groups.contains($0) }) {
            print("Unknown sound check \(name)")
            exit(2)
        }
        let on = { (n: String) in only.isEmpty || only.contains(n) }
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        let t0 = Date()
        _ = Bench.levels
        let t1 = Date()
        _ = Bench.store
        let t2 = Date()
        print(
            String(
                format: "levels %.2f s   bank %.2f s, %d sounds, %.1f MB", t1.timeIntervalSince(t0), t2.timeIntervalSince(t1),
                Bench.store.count, Float(Bench.store.bytes) / 1e6))
        if on("space") { space() }
        if on("engines") {
            engines(out)
            kinds()
        }
        if on("bank") { bank(out) }
        if on("echo") { echo(out) }
        if on("cabin") { cabin(out) }
        if on("mix") {
            mixing(out)
            after()
            moving()
            dial()
        }
        if on("cost") { cost() }
        if on("weather") { weather(out) }
        for m in more where on(m.name) { m.run(out) }
        print("\(all - bad) of \(all) sound checks pass")
        if bad > 0 || all == 0 { exit(1) }
    }

    static func space() {
        print("-- space")
        let h = hiss(1.2)
        func at(_ p: V2, _ occ: Float = 0) -> Sound {
            let g = Bench()
            g.mx.only = 8
            _ = g.run(0.1)
            put(g, h, p, 0.5, occ: occ)
            return g.run(1).cut(0.2, 0.9)
        }
        let front = at(V2(0, -5)), right = at(V2(5, 0)), left = at(V2(-5, 0)), back = at(V2(0, 5))
        _ = front
        // yaw 0 looks towards +y; the driver's right is -x there
        let F = at(V2(0, 5)), B = at(V2(0, -5)), R = at(V2(-5, 0)), L = at(V2(5, 0))
        _ = (right, left, back)
        let itd = abs(lag(R)), hi = R.band2(2800, 5600), lo = R.band2(180, 355)
        check(itd > 0.58 && itd < 0.72, "from the right the left ear hears it \(f(itd, 2)) ms later (0.60-0.70)")
        check(lag(R) < 0 && lag(L) > 0, "sides are the right way round")
        check(
            hi.1 - hi.0 > 8 && hi.1 - hi.0 < 16,
            "and \(f(hi.1 - hi.0)) dB weaker at 4 kHz (8-15), \(f(lo.1 - lo.0)) dB at 250 Hz (under 4.5)")
        check(abs(lag(F)) < 0.03 && abs(F.band2(500, 8000).0 - F.band2(500, 8000).1) < 0.5, "from the front both ears hear the same")
        let dull = (F.band(6000, 14000) - F.band(200, 1000)) - (B.band(6000, 14000) - B.band(200, 1000))
        check(dull > 1.2 && dull < 6, "behind the head \(f(dull)) dB duller above 6 kHz")
        let hl = L.band2(2800, 5600)
        check(abs((hl.0 - hl.1) - (hi.1 - hi.0)) < 0.5, "left is the mirror image of right (\(f(hl.0 - hl.1)) / \(f(hi.1 - hi.0)))")
        let n2 = at(V2(0, 2)), n20 = at(V2(0, 20)), n25 = at(V2(0, 25)), n100 = at(V2(0, 100))
        check(
            abs(n2.band(300, 3000) - n20.band(300, 3000) - 20) < 1.5, "2 to 20 m: \(f(n20.band(300, 3000) - n2.band(300, 3000))) dB (-20)")
        check(abs(n25.band(100, 700) - n100.band(100, 700) - 9) < 2, "25 to 100 m: \(f(n100.band(100, 700) - n25.band(100, 700))) dB (-9)")
        let hid = at(V2(0, 20), 1)
        let d1 = n20.band(100, 800) - hid.band(100, 800), d2 = n20.band(2000, 9000) - hid.band(2000, 9000)
        check(d1 > 8 && d1 < 18 && d2 > 20, "behind a house \(f(d1)) dB weaker below 800 Hz, \(f(d2)) dB above 2 kHz")
        // a horn driving past at 40 km/h
        do {
            let g = Bench()
            g.mx.only = 1
            let v: Float = 11.11
            let s = g.run(8) { t in
                g.mx.frame.pointee.slots = 1
                g.mx.slot[0] = Emitter(id: 3, kind: .siren, p: V2(-44 + v * t, 3), v: V2(v, 0), gain: 0.4, tone: 435)
            }
            let a = pitch(Sound.only(s.mono, 435, 0.04)[Int(1.2 * SR)..<Int(2.2 * SR)]),
                b = pitch(Sound.only(s.mono, 435, 0.04)[Int(5.8 * SR)..<Int(6.8 * SR)])
            check(
                abs(a / 435 - 1.0335) < 0.003 && abs(b / 435 - 0.9686) < 0.003,
                "passing at 40 km/h the pitch goes from \(f(a / 435 * 1000)) to \(f(b / 435 * 1000)) (1033.5 / 968.6)")
            check(s.clicks() == 0, "no clicks in the passing")
        }
        do {
            let g = Bench()
            g.mx.only = 1
            let s = g.run(3) { t in
                g.mx.frame.pointee.slots = 1
                g.mx.slot[0] = Emitter(id: 3, kind: .siren, p: V2(t > 1.5 ? 24 : 4, 3), gain: 0.4, tone: 435)
            }
            check(s.clicks() == 0, "a jump of 20 m makes no click")
        }
    }

    static let names = ["hatch", "saloon", "sport", "van", "taxi", "police", "bus", "scooter"],
        idles: [Float] = [820, 780, 900, 780, 760, 800, 600, 1800]
    static func motor(_ k: Int, _ rpm: Float, _ load: Float, _ secs: Float = 8, speed: Float = 0, _ d: Float = 2, seed: Int32 = 5) -> Sound
    {
        let g = Bench(seed: UInt32(k + 1))
        g.mx.only = 1
        return g.run(secs) { _ in
            g.mx.frame.pointee.slots = 1
            g.mx.slot[0] = Emitter(id: Int32(k) + seed, kind: .car, p: V2(0, d), motor: Int32(k), rpm: rpm, load: load, speed: speed)
        }.cut(0.8, secs)
    }
    static func engines(_ out: String) {
        print("-- engines")
        var shapes: [[Float]] = []
        for k in 0..<8 {
            let i = motor(k, idles[k], 0), p = motor(k, idles[k] * 4, 1), c = motor(k, idles[k] * 4, 0)
            i.write(out + "/engine_\(names[k])_idle.wav")
            p.write(out + "/engine_\(names[k])_pull.wav")
            let a = i.again(0.5, 6), b = p.again(0.5, 6)
            shapes.append(i.octaves)
            check(
                a.0 < (k == 7 ? 0.9 : 0.80),
                "\(names[k]): idle repeats itself \(f(a.0, 2)), under load \(f(b.0, 2)); \(f(i.lufs)) and \(f(p.lufs)) LUFS at 2 m; pulling \(f(p.lufs - c.lufs)) dB above rolling | \(i.shape)"
            )
        }
        var near: Float = 99, who = ""
        for a in 0..<8 {
            for b in 0..<a {
                let ma = shapes[a][1...8].reduce(0, +) / 8, mb = shapes[b][1...8].reduce(0, +) / 8
                let d =
                    ((1...8).map {
                        let q = shapes[a][$0] - ma - shapes[b][$0] + mb
                        return q * q
                    }.reduce(0, +) / 8).squareRoot()
                if d < near {
                    near = d
                    who = "\(names[a]) and \(names[b])"
                }
            }
        }
        check(near > 1.5, "the most alike at idle are \(who): \(f(near)) dB apart")
        // a car at 50 km/h, 7.5 m away: known roadside values
        let s = motor(1, 1900, 0.3, 10, speed: 13.9, 7.5), l = s.lufs + 93, o = s.octaves
        let raw = (l - Balance.ratio * Balance.press) / (1 - Balance.ratio)
        check(abs(raw - 70) < 4, "saloon at 50 km/h, 7.5 m: \(f(raw)) dB(A) (70 +-3), pressed to \(f(l)) (see Balance)")
        let want: [Float] = [5, 2, 0, 0, -4, -9], got = (2...7).map { o[$0] - o[5] }
        check(
            zip(want, got).allSatisfy { abs($0 - $1) < 6 },
            "its octaves 125-4000 Hz: \(got.map { f($0, 0) }.joined(separator: " ")) (5 2 0 0 -4 -9)")
        s.write(out + "/car_50.wav")
        let w = Bench()
        w.mx.only = 1
        let ws = w.run(6) { _ in
            w.mx.frame.pointee.slots = 1
            w.mx.slot[0] = Emitter(id: 6, kind: .car, p: V2(0, 7.5), motor: 1, rpm: 1900, load: 0.3, speed: 13.9, wet: 1)
        }.cut(1, 6)
        check(ws.band(3000, 9000) - s.band(3000, 9000) > 4, "wet road: \(f(ws.band(3000, 9000) - s.band(3000, 9000))) dB more hiss")
        ws.write(out + "/car_50_wet.wav")
    }

    static func bank(_ out: String) {
        print("-- short sounds")
        let b = Bench.store
        var worst: Float = 0, who = ""
        for (s, sub, n) in [
            (Snd.step, 1, "step_slab_leather"), (.walk, 0, "walk_slab"), (.run, 0, "run_slab"), (.run, 1, "run_asphalt"),
            (.murmur, 0, "murmur"), (.step, 4, "step_asphalt"), (.step, 7, "step_cobble"), (.step, 10, "step_grate"),
            (.step, 13, "step_gravel"), (.splash, 0, "splash"), (.man, 0, "man"), (.woman, 1, "woman"), (.laugh, 1, "laugh"),
            (.shout, 0, "shout"), (.cup, 0, "cup"), (.glass, 0, "glass"), (.cutlery, 0, "cutlery"), (.spoon, 0, "spoon"),
            (.chair, 0, "chair"), (.coo, 0, "coo"), (.wings, 0, "wings"), (.chirp, 0, "chirp"), (.note, 0, "blackbird"), (.bell, 0, "bell"),
            (.airbrake, 0, "airbrake"), (.busdoor, 0, "busdoor"), (.squeal, 0, "squeal"), (.horn, 1, "horn"), (.horn, 17, "horn_scooter"),
            (.shopdoor, 0, "shopdoor"), (.shutter, 0, "shutter"), (.door, 0, "door_close"), (.door, 1, "door_open"),
            (.starter, 0, "starter"), (.tick, 0, "tick"), (.kerb, 0, "kerb"), (.hole, 0, "manhole"), (.crash, 0, "crash_3"),
            (.crash, 1, "crash_6"), (.crash, 2, "crash_12"), (.crash, 3, "crash_24"), (.shards, 0, "shards"), (.prop, 0, "table"),
            (.prop, 4, "pot"), (.prop, 6, "crate"), (.shot, 0, "shot"), (.boom, 0, "boom"), (.punch, 0, "punch"), (.knock, 0, "knock"),
            (.relay, 0, "relay")
        ] as [(Snd, Int, String)] {
            let l = b.all(s, sub)
            var o = Sound(), t: Float = 0, line = ""
            for c in l {
                let g = Bench()
                g.mx.only = 8
                g.mx.add(Hit(clip: c.p, n: c.n, rate: c.rate, gain: c.gain * 0.1, placed: true, p: V2(0, 1), echo: 0, cls: 1))
                let d = Float(c.n) / c.rate / SR, w = g.run(d + 0.12)
                o.l += w.l
                o.r += w.r
                t += d
            }
            // how long it rings: until 30 dB below its loudest 5 ms
            let c0 = o.cut(0, Float(l[0].n) / l[0].rate / SR + 0.1).curve(hop: 220), top = c0.max() ?? 0
            let ring = Float((c0.lastIndex { $0 > top - 30 } ?? 0) - (c0.firstIndex { $0 > top - 6 } ?? 0)) * 5
            let m = Sound.mean(o.mono.count >= Sound.N ? o.mono : o.mono + [Float](repeating: 0, count: Sound.N))
            var a: Float = 0, e: Float = 0
            for i in 1..<m.count {
                a += m[i] * Float(i)
                e += m[i]
            }
            let mid = a / max(e, 1e-20) * SR / Float(Sound.N)
            line =
                "\(n): \(l.count) versions, \(f(t / Float(max(1, l.count)) * 1000, 0)) ms, rings \(f(ring, 0)) ms, middle \(f(mid, 0)) Hz, crest \(f(o.crest))"
            print("   " + line)
            o.write(out + "/s_\(n).wav")
            if s == .step || s == .walk || s == .run {
                for i in 0..<l.count {
                    for j in 0..<i {
                        let n = Int(min(l[i].n, l[j].n))
                        let x = (0..<n).map { Float(l[i].p[$0]) }, y = (0..<n).map { Float(l[j].p[$0]) }
                        let c = Sound.corr(x[...], y[...])
                        if c > worst {
                            worst = c
                            who = n.description
                        }
                    }
                }
            }
        }
        check(worst < 0.9, "no two steps alike (closest match \(f(worst, 2)) in \(who))")
        check(Bench.store.bytes < 48_000_000, "store of sounds \(f(Float(Bench.store.bytes) / 1e6)) MB (48)")
        // speech moves at the rate of syllables
        do {
            let g = Bench()
            g.mx.only = 8
            var u: Float = 0
            let s = g.run(30) { t in
                while u < t + 0.5 {
                    if let c = g.bank.pick(Int(u * 7) % 2 == 0 ? .man : .woman, Int(u) % 4) {
                        g.mx.add(
                            Hit(
                                clip: c.p, n: c.n, rate: c.rate, gain: c.gain * loud(65), placed: true, p: V2(0, 1.5), echo: 0, cls: 3,
                                wait: u - t))
                        u += Float(c.n) / c.rate / SR + 0.15
                    } else {
                        u += 1
                    }
                }
            }.cut(1, 30)
            let a = s.moves(3, 7), b = s.moves(0.7, 2), c = s.moves(9, 14)
            let F = g.mx.fate
            check(F.1 == 0 && F.0 > 14, "voices: \(F.0) phrases sounded, \(F.1) left out")
            s.write(out + "/talk.wav")
            check(a > c, "voices: movement at 3-7 Hz \(f(a, 2)), at 9-14 Hz \(f(c, 2)), at 1-2 Hz \(f(b, 2))")
            let o = s.octaves
            print(
                "   voices octaves against 500 Hz: \((2...8).map { f(o[$0] - o[4], 0) }.joined(separator: " ")) (speech outdoors 125..8000: -8 -1 0 -7 -13 -17 -22)"
            )
        }
    }

    /// echo: a crack of 5 ms and the time in which it dies away
    /// buses, electric cars and scooters against an ordinary car, seen from the pavement
    static func kinds() {
        func pass(_ m: Int32, _ kmh: Float, _ rpm: Float, _ load: Float, wet: Float = 0) -> Sound {
            let g = Bench()
            g.mx.frame.pointee.slots = 1
            let v = kmh / 3.6
            return g.run(6) { t in
                g.mx.slot[0] = Emitter(
                    id: 9, kind: .car, p: V2((t - 3) * v, 7.5), v: V2(v, 0), motor: m, rpm: rpm, load: load, speed: v, wet: wet)
            }
        }
        let car = pass(1, 50, 1970, 0.3).top, bus = pass(6, 50, 1300, 0.4).top, moped = pass(7, 45, 6500, 0.7).top,
            a = pass(1, 15, 1700, 0.3).top, e = pass(8, 15, 0, 0.3).top
        check(
            bus - car > 2.5 && bus - car < 8,
            "a bus is \(f(bus - car)) dB louder than a car (3-7: 5-10 in reality, but what is close is pressed together, see Balance)")
        check(
            e - a < -2 && e - a > -15, "an electric car with its warning hum at 15 km/h is \(f(e - a)) dB against a petrol one (below -2)")
        print("   scooter at 45 km/h: \(f(moped - car)) dB against a car at 50")
    }

    static func echo(_ out: String) {
        print("-- echo")
        for (n, rt, lv, damp, wall, want) in [
            ("narrow", Float(1.7), Float(0.32), Float(0.45), SIMD4<Float>(4, 4, 60, 60), 1.4...2.1),
            ("boulevard", 1.4, 0.16, 0.42, SIMD4<Float>(9, 21, 60, 60), 1.0...1.8),
            ("yard", 1.9, 0.40, 0.40, SIMD4<Float>(7, 7, 9, 8), 1.5...2.3),
            ("quay", 0.7, 0.05, 0.6, SIMD4<Float>(60, 60, 60, 60), 0.3...0.95)
        ] as [(String, Float, Float, Float, SIMD4<Float>, ClosedRange<Float>)] {
            let g = Bench()
            g.mx.only = 8 | 128
            g.mx.frame.pointee.room = Room(rt: rt, level: lv, damp: damp, wall: wall)
            _ = g.run(0.5)
            g.hit(.shot, 0, V2(0, 2), dB: 100, echo: 1, wall: 1, cls: 1)
            let s = g.run(3.2)
            s.write(out + "/echo_\(n).wav")
            let m = s.mono
            var e: [Float] = [Float](repeating: 0, count: m.count + 1)
            for i in stride(from: m.count - 1, through: 0, by: -1) { e[i] = e[i + 1] + m[i] * m[i] }
            let i0 = m.firstIndex { abs($0) > 0.02 } ?? 0, d0 = i0 + Int(0.10 * SR), late = 10 * log10(e[d0] / e[i0])
            let ref = e[d0]
            var a = 0, b = 0
            for i in d0..<m.count {
                if a == 0 && e[i] < ref * 0.316 { a = i }
                if b == 0 && e[i] < ref * 0.0316 {
                    b = i
                    break
                }
            }
            let t = a > 0 && b > 0 ? Float(b - a) / SR * 6 : 0
            check(want.contains(t), "echo \(n): dies away in \(f(t, 2)) s, \(f(late)) dB after 0.1 s")
        }
    }

    static func mixing(_ out: String) {
        print("-- mixing")
        var c = Core(1), lock = os_unfair_lock()
        let a = buf(1), b = UnsafeMutablePointer<Int16>.allocate(capacity: 1)
        withUnsafeMutablePointer(to: &lock) {
            c.lock = $0
            c.nextLoops[1] = Loop(gain: 0.5)
            c.nextTracks[2] = Track(l: b, r: b, n: 1)
            c.nextNorm = a
            c.changed = true
            c.render(a, a, 0)
        }
        check(
            c.loops[1].gain == 0.5 && c.tracks[2].l == UnsafePointer(b) && c.norm == a && !c.changed,
            "recordings and levels arrive without a new picture")
        do {
            let g = Bench()
            g.mx.frame.pointee.bed = SIMD4(repeating: loud(58))
            let a = g.run(3).cut(1, 3)
            g.hit(.crash, 3, V2(3, 3), dB: 108, cls: 1)
            _ = g.run(0.2)
            let d0 = 20 * log10(g.mx.duck)
            _ = g.run(1.3)
            let d1 = 20 * log10(g.mx.duck)
            check(
                d0 < -2.5 && d0 > -7 && d1 > -1,
                "bed \(f(a.lufs)) LUFS; a crash 4 m away takes the town down by \(f(d0)) dB, \(f(d1)) dB are left after 1.5 s")
        }
        do {
            let g = Bench()
            var n = 0
            let s = g.run(8) { t in
                g.mx.frame.pointee.slots = 20
                for i in 0..<20 {
                    let a = Float(i) * 0.7 + t * 0.4
                    g.mx.slot[i] = Emitter(
                        id: Int32(i + 1), kind: .car, p: V2(cos(a), sin(a)) * (3 + Float(i)), v: V2(-sin(a), cos(a)) * 0.4 * (3 + Float(i)),
                        motor: Int32(i % 8), rpm: 3500, load: 1, speed: 14, horn: i < 2 ? loud(112) * 0.4 : 0, tone: 580)
                }
                g.mx.frame.pointee.rain = loud(62)
                g.mx.frame.pointee.drops = 400
                g.mx.frame.pointee.dropGain = loud(50)
                g.mx.frame.pointee.bed = SIMD4(repeating: loud(66))
                g.mx.frame.pointee.room.level = 0.3
                for _ in 0..<2 {
                    n += 1
                    g.hit(
                        [.crash, .shot, .boom, .shards][n % 4], n % 4 == 0 ? 3 : 0, V2(sin(Float(n)) * 6, cos(Float(n)) * 6), dB: 105,
                        wall: 0.5, cls: 1)
                }
            }
            s.write(out + "/worst_case.wav")
            check(s.finite, "worst case stays finite")
            check(20 * log10(s.truePeak) <= -1, "worst case peaks at \(f(20 * log10(s.truePeak))) dBFS between samples (-1.0)")
            print("   worst case \(f(s.lufs)) LUFS, voices and grains \(g.mx.busy)")
        }
        do {
            let g = Bench()
            g.mx.frame.pointee.bed = SIMD4(repeating: loud(54))
            _ = g.run(1)
            var k = 0
            let s = g.run(5) { _ in
                for _ in 0..<4 {
                    k += 1
                    g.hit([.step, .cup, .relay][k % 3], k % 3 == 0 ? 1 : 0, V2(sin(Float(k)) * 5, cos(Float(k)) * 5), dB: 60)
                }
            }
            print("   240 sounds a second: \(s.clicks()) sharp edges (steps and cups have them), peak \(f(20 * log10(s.peak)))")
        }
        do {
            let g = Bench()
            let s = g.run(6) { t in
                let q = Int(t * 20)
                g.mx.frame.pointee.slots = 8
                for i in 0..<8 {
                    g.mx.slot[i] = Emitter(
                        id: Int32((q + i) % 24 + 1), kind: .car, p: V2(Float(i) * 3 - 12, 5), motor: 1, rpm: 1400, load: 0.3, speed: 8)
                }
            }
            check(s.clicks() == 0, "160 changes of voices a second without a click (\(s.clicks()))")
        }
    }

    /// one loud sound of one's own must not send the town away: with the slow hand on the volume working as in the game
    static func after() {
        print("-- after something loud")
        for (n, k) in [
            ("own horn", 0), ("one shot", 1), ("four shots in two seconds", 2), ("a crash 4 m away", 3), ("an explosion 20 m away", 4),
            ("somebody's horn 6 m away, leaned on twice", 5)
        ] {
            let g = Bench(free: true)
            g.mx.frame.pointee.bed = SIMD4(repeating: loud(50))
            g.mx.frame.pointee.room = Room()
            g.mx.frame.pointee.room.level = 0.15
            _ = g.run(25)
            let a = g.run(6), h0 = 20 * log10f(g.mx.hand)
            func one(_ w: Int) {
                switch w {
                case 0: g.hit(.horn, 1, V2(0, 1.6), dB: 89.7, echo: 0.8, wall: 0.8, cls: 2)
                case 1, 2: g.hit(.shot, 0, V2(0, 0.6), dB: 98.5, echo: 1, wall: 1, cls: 1, stun: true)
                case 3: g.hit(.crash, 3, V2(3, 3), dB: 98, echo: 0.7, wall: 0.5, cls: 1)
                case 4: g.hit(.boom, 0, V2(0, 20), dB: 105, echo: 1, wall: 0.7, cls: 1, stun: true)
                default: g.hit(.horn, 0, V2(0, 6), dB: 90.8, echo: 0.8, wall: 0.8, brief: true)
                }
            }
            var m = Sound()
            one(k)
            if k == 2 {
                for _ in 0..<3 {
                    m = g.run(0.5)
                    one(2)
                }
            } else if k == 5 {
                m = g.run(0.7)
                one(5)
            }
            let long: Float = k == 0 ? 0.62 : (k == 3 ? 1 : (k == 4 ? 3.2 : 0.2))
            m = g.run(long)
            let b = g.run(12)
            if k == 1 { print("   peak of the shot \(f(20 * log10(m.peak))) dBFS") }
            let p = b.power, d = (1..<12).map { i in Sound.lu(p[(i * 10)..<(i * 10 + 10)].reduce(0, +) / 10) - a.lufs },
                h1 = 20 * log10f(g.mx.hand)
            check(
                // after a shot or an explosion the ears take three seconds longer
                d.enumerated().allSatisfy { abs($0.1) < 2 || (k == 1 || k == 2 || k == 4) && $0.0 < 3 && $0.1 < 0 && $0.1 > -6 },
                "\(n): from one second after its end on, four after a shot, the town is within 2 dB of before (\(d.map { f($0) }.joined(separator: " "))); hand \(f(h0)) to \(f(h1)) dB"
            )
        }
        // what lasts does move it
        let g = Bench(free: true)
        g.mx.frame.pointee.bed = SIMD4(repeating: loud(50))
        _ = g.run(20)
        let h0 = 20 * log10f(g.mx.hand)
        g.mx.frame.pointee.bed = SIMD4(repeating: loud(72))
        _ = g.run(12)
        let h1 = 20 * log10f(g.mx.hand)
        check(h1 < h0 - 3, "a street that stays loud is turned down (\(f(h0)) to \(f(h1)) dB)")
    }
    /// rain on the roof one sits under, at every speed; and a source that has been there for minutes stays clean
    static func moving() {
        print("-- what moves along")
        var l: [Float] = []
        for v in [Float(0), 2, 8.3, 13.9, 22.2] {
            let g = Bench()
            g.mx.only = 512
            var x: Float = 0
            let s = g.run(6) { _ in
                let k = g.mx.frame
                k.pointee.cabin = 0.55
                k.pointee.slots = 1
                k.pointee.ear = V2(x - 1.8, 0)
                k.pointee.vel = V2(v, 0)
                g.mx.slot[0] = Emitter(id: 44, kind: .roof, own: true, p: V2(x, 0), v: V2(v, 0), gain: loud(56), move: 0.8)
                x += v / 60
            }.cut(1, 6)
            l.append(s.lufs + 93)
        }
        check(
            (l.max()! - l.min()!) < 1.5 && l[0] > 44,
            "rain on the own roof at 0, 7, 30, 50 and 80 km/h: \(l.map { f($0) }.joined(separator: " ")) dB(A)")
        let g = Bench()
        g.mx.only = 1
        func q(_ t0: Float) -> Float {
            let s = g.run(3) { t in
                g.mx.frame.pointee.slots = 1
                g.mx.slot[0] = Emitter(
                    id: 3, kind: .siren, p: V2(4, 30 + sin((t0 + t) * 0.5)), v: V2(0, cos((t0 + t) * 0.5) * 0.5), gain: 1, tone: 435)
            }
            return s.band(9000, 16000) - s.band(300, 900)
        }
        let a = q(0)
        var t: Float = 3
        while t < 110 {
            _ = q(t)
            t += 3
        }
        let b = q(t)
        check(b < a + 2, "after two minutes a moving tone is as clean as at the start (noise above 9 kHz \(f(a)) and \(f(b)) dB)")
        // a siren from far off: no step anywhere
        let k = Bench()
        k.mx.only = 1
        var at: Float = 500
        let s = k.run(30) { _ in
            at -= 15 / 60
            k.mx.frame.pointee.slots = 1
            k.mx.slot[0] = Emitter(
                id: 5, kind: .car, p: V2(3, at), v: V2(0, -15), gain: smooth(150, 110, at), motor: 5, rpm: 2200, load: 0.4, speed: 15,
                horn: pressed(112), tone: 580)
        }.cut(1, 30)
        let c = s.power.map { Sound.lu($0) }, e = (0..<(c.count - 11) / 11).map { i in c[(i * 11)..<(i * 11 + 11)].reduce(0, +) / 11 }
        var step: Float = 0
        for i in 1..<e.count { step = max(step, abs(e[i] - e[i - 1])) }
        check(
            step < 2.5 && e.last! > e[0] + 5,
            "a siren from 500 to 65 m: \(f(e[0] + 93)) to \(f(e.last! + 93)) dB(A), largest step in a second \(f(step)) dB")
        check(s.clicks() == 0, "and no clicks")
    }
    /// one's own car from the inside, at a steady speed: standing, in town, on a fast road
    static func cabin(_ out: String) {
        print("-- in one's own car")
        for (k, n) in [(1, "saloon"), (0, "hatchback"), (2, "sports car"), (3, "van"), (8, "electric car")] {
            var l: [Float] = [], line = ""
            for v in [Float(0), 8.3, 13.9, 22.2] {
                let (rpm, load) = k > 7 ? (0, SoundScene.roll(v)) : SoundScene.steady(k, v), g = Bench()
                g.mx.only = 16
                var y: Float = 0
                let s = g.run(7) { _ in
                    let q = g.mx.frame
                    q.pointee.cabin = 0.55
                    q.pointee.slots = 1
                    q.pointee.rush = v > 2 ? loud(57 + 60 * log10f(v / 22)) : 0
                    q.pointee.ear = V2(0, y - 1.9)
                    q.pointee.vel = V2(0, v)
                    g.mx.slot[0] = Emitter(
                        id: 9, kind: .car, own: true, p: V2(0, y), v: V2(0, v), motor: Int32(k), rpm: rpm, load: load, speed: v)
                    y += v / 60
                }.cut(1.5, 7)
                l.append(s.lufs + 93)
                line += " \(f(s.lufs + 93)) at \(Int(rpm))/min"
                if k == 1 { s.write(out + "/cabin_\(Int(v * 3.6)).wav") }
            }
            if k == 1 {
                check(l[0] < 50 && l[1] - l[0] > 5 && l[2] - l[1] > 2 && l[3] - l[2] > 3, "\(n) at 0, 30, 50 and 80 km/h:\(line)")
            } else {
                print("   \(n):\(line)")
            }
        }
    }
    /// changing the station while it plays
    static func dial() {
        let n = 200000, a = UnsafeMutablePointer<Int16>.allocate(capacity: n), m = Mixer()
        m.hand = 1
        for i in 0..<n { a[i] = Int16(sinf(Float(i) * 0.03) * 16000) }
        for k in 0..<3 { m.station(k, a, a, n) }
        m.frame.pointee.radio = 0.289
        var o = Sound()
        let l = buf(1024), r = buf(1024)
        for i in 0..<600 {
            m.frame.pointee.station = Int32(i / 37 % 4)
            m.commit()
            m.render(l, r, 735)
            o.l.append(contentsOf: UnsafeBufferPointer(start: l, count: 735))
            o.r.append(contentsOf: UnsafeBufferPointer(start: r, count: 735))
        }
        check(o.clicks() == 0 && o.peak > 0.1, "turning the radio dial 16 times: \(o.clicks()) clicks")
    }
    /// a recorded walk through the game, mixed anew: how often near life stands out, and how loud everything is
    static func tape(_ out: String, _ files: [String]) {
        _ = Bench.store
        for q in files {
            Tape.list(q)
            let ms = [UInt32(0xFFFF_FFFF), 256, ~264, 1, 2, 4, 32].map { o -> Mixer in
                let b = Bench(free: o == 0xFFFF_FFFF)
                b.mx.only = o
                return b.mx
            }
            let s = Tape.play(q, Bench.store, ms).map { $0.cut(6, 999) }
            if s.isEmpty { continue }
            let n = (q as NSString).lastPathComponent
            s[0].write(out + "/\(n).wav")
            let sp = s[0].spread
            print(
                "\(n): \(f(s[0].lufs)) LUFS (hand \(f(20 * log10f(ms[0].hand))), place \(f(ms[0].sense.0)) need \(f(ms[0].sense.1, 2))), L10-L90 \(f(sp.0 - sp.1)), peak \(f(20 * log10(s[0].truePeak))); near life stands out of the town \(f(s[1].stands(over: s[2]), 0)) % (6 dB under), \(f(s[1].stands(over: s[2], 0), 0)) % (as loud); dB(A): life \(f(s[1].lufs + 93)), rest \(f(s[2].lufs + 93)), traffic \(f(s[3].lufs + 93)), town \(f(s[4].lufs + 93)), rain \(f(s[5].lufs + 93)), leaves \(f(s[6].lufs + 93))"
            )
        }
    }

    static func load(_ g: Bench, _ t: Float) {
        g.mx.frame.pointee.slots = 20
        for i in 0..<20 {
            let a = Float(i) * 0.7 + t * 0.1
            g.mx.slot[i] = Emitter(
                id: Int32(i + 1), kind: i < 12 ? .car : [.leaves, .drum, .crown, .gutter][i % 4],
                p: V2(cos(a), sin(a)) * (4 + Float(i) * 2), gain: loud(50), motor: Int32(i % 8), rpm: 1800, load: 0.5, speed: 10, wet: 0.5,
                move: 0.5)
        }
        g.mx.frame.pointee.bed = SIMD4(repeating: loud(56))
        g.mx.frame.pointee.rain = loud(56)
        g.mx.frame.pointee.drops = 200
        g.mx.frame.pointee.dropGain = loud(46)
        g.mx.frame.pointee.room.level = 0.2
        if Int(t * 60) % 3 == 0 {
            g.hit(.man, Int(t) % 4, V2(4, 3), dB: 58)
            g.hit(.cup, 0, V2(-3, 3), dB: 60)
        }
    }
    static func cost() {
        print("-- cost")
        let g = Bench()
        _ = g.run(10) { load(g, $0) }
        let c = g.cost.sorted(), m = c.reduce(0, +) / Double(c.count)
        check(
            m < 1740,
            String(
                format:
                    "full street with rain: %.0f us for 512 samples on average, %.0f at worst of 100 (11610 are available: %.1f %% of one core); voices and grains \(g.mx.busy)",
                m, c[c.count * 99 / 100], m / 116.1))
    }

    static func weather(_ out: String) {
        print("-- weather and town")
        do {
            let g = Bench()
            g.mx.only = 2
            let s = g.run(40) { _ in g.mx.frame.pointee.bed = SIMD4(repeating: loud(56)) }.cut(1, 40)
            s.write(out + "/bed.wav")
            let o = s.octaves, w: [Float] = [5.5, 2.3, 0, 0, -4, -9]
            let d = (2...7).map { o[$0] - o[5] }
            print("   bed: \(f(s.lufs + 93)) dB(A) for 62 " + s.line)
            check(
                zip(d, w).allSatisfy { abs($0 - $1) < 4.5 },
                "bed octaves 125-4000 Hz \(d.map { f($0, 0) }.joined(separator: " ")) (6 2 0 0 -4 -9)")
            check(
                s.match(60, 200) > 0.5 && s.match(1000, 6000) < 0.55,
                "bed: left and right agree \(f(s.match(60, 200), 2)) below 200 Hz, \(f(s.match(1000, 6000), 2)) above 1 kHz")
            check(s.again(1, 30).0 < 0.3, "bed never repeats (best match \(f(s.again(1, 30).0, 2)))")
            let q = Bench()
            q.mx.only = 2
            q.mx.frame.pointee.bed = SIMD4(0, loud(60), 0, 0)
            let a = q.run(6).cut(1, 6)
            q.mx.frame.pointee.yaw = .pi
            let b = q.run(6).cut(1, 6)
            let x = a.band2(800, 6000), y = b.band2(800, 6000)
            check((x.0 - x.1) * (y.0 - y.1) < 0, "turning round swaps the sides of the bed (\(f(x.0 - x.1)) / \(f(y.0 - y.1)) dB)")
        }
        do {
            let g = Bench()
            g.mx.only = 4
            let s = g.run(15) { _ in
                g.mx.frame.pointee.rain = loud(56)
                g.mx.frame.pointee.drops = 260
                g.mx.frame.pointee.dropGain = loud(50)
                g.mx.frame.pointee.dropHard = 0.3
            }.cut(1, 15)
            s.write(out + "/rain.wav")
            print("   rain " + s.line)
            check(s.slope > -1 && s.slope < 4 && s.crest > 11, "rain: \(f(s.slope)) dB an octave, crest \(f(s.crest)) dB")
        }
        for (k, n) in [
            (Emitter.Kind.leaves, "leaves"), (.drum, "parasol"), (.roof, "car_roof"), (.crown, "tree_rain"), (.gutter, "gutter"),
            (.river, "river")
        ] {
            let g = Bench()
            let s = g.run(12) { _ in
                g.mx.frame.pointee.slots = 1
                g.mx.slot[0] = Emitter(id: 77, kind: k, p: V2(0, 2), gain: loud(60), move: 0.6)
            }.cut(1, 12)
            s.write(out + "/w_\(n).wav")
            print("   \(n): \(f(s.lufs + 93)) dB(A) for 54 " + s.line)
        }
    }
}
extension Sound {
    /// both sides of one band
    func band2(_ lo: Float, _ hi: Float) -> (Float, Float) {
        (Sound.dB(Sound.sum(Sound.mean(l), lo, hi)), Sound.dB(Sound.sum(Sound.mean(r), lo, hi)))
    }
    static func only(_ x: [Float], _ hz: Float, _ w: Float) -> [Float] {
        var y = x
        pass(&y, hz * (1 - w), hz * (1 + w))
        return y
    }
}

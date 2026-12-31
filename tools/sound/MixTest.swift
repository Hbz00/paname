import Foundation
import simd

/// Checks of the mixer with recordings: what goes round, long recordings in the town, the hum of a place, the volume, music.
enum MixTest {
    static func check(_ ok: Bool, _ m: String) { SoundTest.check(ok, m) }
    static func f(_ x: Float, _ d: Int = 1) -> String { SoundTest.f(x, d) }
    /// a bench that reads long recordings
    static func bench(free: Bool = false) -> Bench {
        let g = Bench(free: free), s = Streams(PackTest.pack)
        s.straight = true
        g.mx.bank = Bench.store
        g.mx.streams = s
        g.mx.pump = true
        return g
    }
    static func reel(_ n: String) -> Int32 { PackTest.pack.reel(n) }

    static func run(_ out: String) {
        PackTest.prepare(out)
        _ = PackTest.pack
        lasting()
        strikes()
        bed(out)
        hand()
        shot()
        music(out)
        cost()
    }

    static func lasting() {
        print("-- what goes on sounding")
        for (n, kind, key, wide) in [
            ("a loop of the bank", Emitter.Kind.loop, Int32(Bank.key(.water, 1)), Float(0)),
            ("a reel from one spot", .reel, reel("water.jet"), 0),
            ("a reel from all round", .reel, reel("city.boulevard.day"), 1), ("half and half", .reel, reel("city.boulevard.day"), 0.5)
        ] {
            let g = bench()
            let s = g.run(12) { _ in
                g.mx.frame.pointee.slots = 1
                g.mx.slot[0] = Emitter(id: 9, kind: kind, p: V2(0, 1), gain: loud(70), key: key, wide: wide)
            }.cut(1, 12)
            check(
                abs(s.lufs + 25) < 2 && s.clicks() == 0, "\(n): 70 dB(A) one metre ahead give \(f(s.lufs)) LUFS (-25), \(s.clicks()) clicks"
            )
        }
        // the recording is fixed to the world: who turns round hears the other side
        func side(_ yaw: Float) -> Float {
            let g = bench()
            g.mx.frame.pointee.yaw = yaw
            let s = g.run(6) { _ in
                g.mx.frame.pointee.slots = 1
                g.mx.slot[0] = Emitter(id: 9, kind: .reel, p: V2(0, 1.5), gain: loud(70), key: reel("city.boulevard.day"), wide: 1)
            }.cut(1, 6)
            let src = try! Builder.load(PackTest.url("raw/street/sound.wav"), 0, 13)
            // the reel begins a few milliseconds after the first picture, so every delay up to 70 ms is tried
            func like(_ x: [Float], _ y: [Float]) -> Float {
                var a = x, b = y
                Sound.pass(&a, 200, 8000)
                Sound.pass(&b, 200, 8000)
                let n = Int(2 * SR), at = Int(SR)
                return (0..<3000).map { Sound.corr(a[at..<(at + n)], b[(at + 44100 - $0)..<(at + 44100 - $0 + n)]) }.max()!
            }
            return like(s.l, src[0]) - like(s.l, src[1])
        }
        let a = side(0), b = side(.pi)
        check(
            a > 0.4 && b < -0.4, "the left ear hears the left side of it, and the right side after turning round (\(f(a, 2)), \(f(b, 2)))")
        // forty at once
        let g = bench()
        let s = g.run(4) { _ in
            g.mx.frame.pointee.slots = Int32(Mixer.slots)
            for i in 0..<Mixer.slots {
                g.mx.slot[i] = Emitter(
                    id: Int32(i + 1), kind: .loop, p: V2(Float(i % 8) * 4 - 14, Float(i / 8) * 4 + 2), gain: loud(60),
                    key: Int32(Bank.key(i % 2 == 0 ? .water : .fire, 0)))
            }
        }
        check(g.mx.busy.0 == 40 && s.finite, "\(g.mx.busy.0) lasting sources at once (40)")
        // a wheel that spins faster sounds higher
        func tone(_ pace: Float) -> Float {
            let g = bench()
            return g.run(3) { _ in
                g.mx.frame.pointee.slots = 1
                g.mx.slot[0] = Emitter(id: 2, kind: .loop, p: V2(0, 1), gain: loud(70), key: Int32(Bank.key(.alarm, 0)), pace: pace)
            }.moves(1.2, 8)
        }
        check(tone(1) > 0.05 && tone(2) > 0.02, "loops can be played at another pace")
    }

    static func strikes() {
        print("-- the moment of the strike")
        let n = 12000, lead = 3000, p = UnsafeMutablePointer<Int16>.allocate(capacity: n)
        for i in 0..<n { p[i] = i < lead ? Int16(12 * (i % 2)) : Int16(20000 * expf(-Float(i - lead) / 900) * cosf(Float(i - lead) * 0.2)) }
        for (wait, rate) in [(Float(0.2), Float(1)), (0.2, 1.05), (0, 1), (0.03, 0.97)] {
            let g = Bench()
            _ = g.run(0.1)
            g.mx.add(Hit(clip: p, n: Int32(n), rate: rate, gain: 0.3 / 32768, echo: 0, cls: 1, wait: wait, level: 0.3, lead: Int32(lead)))
            let s = g.run(0.5), at = Float(s.l.firstIndex { abs($0) > 0.05 } ?? 0) / SR
            // the limiter looks two milliseconds ahead
            check(
                abs(at - wait - 0.002) < 0.003,
                "68 ms of background before the strike, wanted after \(f(wait * 1000, 0)) ms, heard after \(f(at * 1000)) ms")
        }
        // between the samples: a high tone, a little faster, stays a tone
        let t = SoundTest.tone(5000, 1.5), g = Bench()
        g.mx.add(Hit(clip: t.p, n: t.n, rate: 1.03, gain: t.gain * 0.3, echo: 0, cls: 1, level: 0.3))
        let s = g.run(1.2).cut(0.2, 1.1), clean = s.band(5000, 5300) - max(s.band(500, 4700), s.band(5600, 18000))
        check(clean > 45, "a tone of 5 kHz played 3 % faster: everything else is \(f(clean)) dB below (45)")
    }

    static func bed(_ out: String) {
        print("-- the hum of a place")
        func town(_ names: [(String, Float)], _ secs: Float = 12, yaw: Float = 0, level: Float = 54, only: UInt32 = 2) -> Sound {
            let g = bench()
            g.mx.only = only
            g.mx.frame.pointee.yaw = yaw
            return g.run(secs + 2) { _ in
                g.mx.frame.pointee.bed = SIMD4(repeating: loud(level))
                for (i, n) in names.enumerated() { g.mx.frame.pointee.feeds[i] = Feed(reel: reel(n.0), level: n.1) }
            }.cut(2, secs + 2)
        }
        let noise = town([]), rec = town([("city.boulevard.day", 1)])
        check(abs(rec.lufs - noise.lufs) < 1.5, "a recording is as loud as the noise it replaces: \(f(rec.lufs)) and \(f(noise.lufs)) LUFS")
        check(rec.clicks() == 0 && abs(rec.match(300, 5000)) < 0.6, "no clicks, wide (left-right \(f(rec.match(300, 5000), 2)))")
        rec.write(out + "/bed_recording.wav")
        // from one place to the next in four seconds
        let g = bench()
        g.mx.only = 2
        let s = g.run(16) { t in
            let x = max(0, min(1, (t - 6) / 4)) * .pi / 2
            g.mx.frame.pointee.bed = SIMD4(repeating: loud(54))
            g.mx.frame.pointee.feeds[0] = Feed(reel: x < 1.57 ? reel("city.boulevard.day") : -1, level: cosf(x))
            g.mx.frame.pointee.feeds[1] = Feed(reel: x > 0 ? reel("city.street.night") : -1, level: sinf(x))
        }.cut(2, 16)
        let p = s.evened(9).map { Sound.lu($0) }, m = p.reduce(0, +) / Float(p.count)
        check(
            s.clicks() == 0 && p.allSatisfy { abs($0 - m) < 4 },
            "from one place to the next: no click, level within \(f(p.map { abs($0 - m) }.max()!)) dB")
        // a reel that is not there, or cannot be read: the noise stays as loud as ever
        let none = town([("city.nowhere", 1)])
        check(abs(none.lufs - noise.lufs) < 0.3, "a recording that is missing: today's sound stays (\(f(none.lufs)) LUFS)")
        let h = bench()
        h.mx.only = 4
        let r = h.run(10) { t in
            h.mx.frame.pointee.rain = loud(56)
            h.mx.frame.pointee.feeds[Feeds.rain] = Feed(reel: t > 5 ? reel("city.street.night") : -1, level: 1)
        }
        check(
            abs(r.cut(1, 4.5).lufs - r.cut(7, 10).lufs) < 2 && r.clicks() == 0,
            "rain as a recording: \(f(r.cut(1, 4.5).lufs)) and \(f(r.cut(7, 10).lufs)) LUFS")
    }

    /// the slow hand on the volume, as in the game
    static func hand() {
        print("-- quiet places stay quiet")
        func place(_ dBA: Float, mood: Mood = .town, secs: Float = 40) -> (Float, Float) {
            let g = Bench(free: true)
            let s = g.run(secs) { _ in
                g.mx.frame.pointee.bed = SIMD4(repeating: loud(dBA - 6))
                g.mx.frame.pointee.focus = 1
                g.mx.frame.pointee.mood = mood
            }.cut(secs - 10, secs)
            return (s.lufs, 20 * log10f(g.mx.hand))
        }
        let day = place(56), side = place(46), yard = place(38)
        check(
            day.0 - side.0 >= 12,
            "boulevard at noon \(f(day.0)) LUFS (hand \(f(day.1))), side street at night \(f(side.0)) (\(f(side.1))): 12 dB or more between them"
        )
        check(
            side.0 - yard.0 > 4 && yard.0 > -50,
            "a courtyard at night \(f(yard.0)) LUFS (\(f(yard.1))): quieter still, but to be heard (-50)")
        // in a fight it holds still, in a scene it lets go
        let g = Bench(free: true), fr = g.mx.frame
        fr.pointee.focus = 1
        func go(_ dBA: Float, _ m: Mood, _ secs: Float) -> Float {
            _ = g.run(secs) { _ in
                fr.pointee.bed = SIMD4(repeating: loud(dBA - 6))
                fr.pointee.mood = m
            }
            return 20 * log10f(g.mx.hand)
        }
        let a = go(50, .town, 30), b = go(60, .action, 10), c = go(60, .town, 20), d = go(60, .story, 5), e = go(44, .story, 10)
        check(abs(a - b) < 0.1 && abs(b - c) > 0.5, "in a fight it does not move (\(f(a)) to \(f(b)) dB), afterwards it does (\(f(c)))")
        check(abs(d - 6) < 0.2 && abs(e - 6) < 0.2, "in a scene of the story it stands at \(f(d)) and \(f(e)) dB, loud or quiet (6)")
    }

    static func shot() {
        print("-- after a shot")
        let g = Bench()
        g.mx.only = 2
        func town(_ secs: Float) -> Sound { g.run(secs) { _ in g.mx.frame.pointee.bed = SIMD4(repeating: loud(54)) } }
        _ = town(3)
        let a = town(3).lufs
        g.mx.add(
            Hit(
                clip: Bench.store.all(.shot, 0)[0].p, n: 20000, gain: 1e-5, placed: true, p: V2(0, 0.6), cls: 1, level: loud(98.5),
                stun: true))
        let s = town(6), p = s.power, one = Sound.lu(p[0..<10].reduce(0, +) / 10), late = Sound.lu(p[40..<60].reduce(0, +) / 20)
        check(one < a - 10, "for one second the far town is \(f(a - one)) dB down (10)")
        check(abs(late - a) < 1, "four seconds later it is back (\(f(late - a)) dB)")
        check(s.clicks() == 0, "without a click")
        // two streets away it does nothing
        g.mx.add(
            Hit(
                clip: Bench.store.all(.shot, 0)[0].p, n: 20000, gain: 1e-5, placed: true, p: V2(0, 90), cls: 1, level: loud(98.5),
                stun: true))
        _ = town(0.5)
        check(g.mx.numb > 0.95, "a shot 90 m away leaves the ear alone")
    }

    static func music(_ out: String) {
        print("-- music")
        let g = bench(), m = Music(g.mx)
        func go(_ secs: Float) -> Sound { g.run(secs) { _ in m.step() } }
        check(!m.play("nothing") && m.theme == nil && !m.sting("nothing"), "what the pack does not have is refused, and the game knows")
        check(m.play("walk"), "a piece that exists begins")
        let a = go(6).cut(1, 6)
        func has(_ s: Sound, _ hz: Float) -> Float { s.band(hz * 0.97, hz * 1.03) }
        check(has(a, 220) - has(a, 330) > 40, "at first only the first layer is heard")
        m.level(1, 1)
        m.level(3, 0.5)
        let b = go(6), l = b.cut(2, 6)
        check(
            abs(has(l, 330) - has(l, 220)) < 2 && has(l, 440) < has(l, 220) - 40 && abs(has(l, 550) - has(l, 220) + 6) < 2,
            "the second comes in, the fourth at half, the third stays silent")
        check(b.clicks() == 0 && g.mx.streams!.faults == 0, "without a click or a gap")
        // the same beat: in the recordings each layer has its strongest moment at the full second
        for i in 0..<4 { m.level(i, 1) }
        let c = go(8).cut(2, 8)
        func beat(_ hz: Float) -> Int {
            var x = c.mono
            Sound.pass(&x, hz * 0.9, hz * 1.1)
            let e = Sound(l: x, r: x).curve(hop: 441)
            var sum = [Float](repeating: 0, count: 100)
            for (i, x) in e.enumerated() { sum[i % 100] += x }
            return sum.firstIndex(of: sum.max()!)!
        }
        let at = [Float(220), 330, 440, 550].map(beat)
        check(at.max()! - at.min()! <= 2, "all four strike together: \(at.map { "\($0 * 10)" }.joined(separator: " ")) ms after the second")
        c.write(out + "/music.wav")
        // a new piece begins on the bar of the old one
        let before = g.mx.songs
        m.play(nil)
        _ = go(3)
        check(!g.mx.songs[0].on && !g.mx.songs[1].on, "stopped, it is gone after three seconds (was at \(before[0].at / 44100) s)")
        m.play("walk")
        _ = go(1.3)
        m.play("run")
        var start = -1, old = 0
        for _ in 0..<120 where start < 0 {
            _ = go(1 / 60)
            let s = g.mx.songs, k = s[0].on && s[1].on ? (s[0].at < s[1].at ? 0 : 1) : -1
            if k >= 0 { (start, old) = (s[k].at, s[1 - k].at) }
        }
        check(
            start >= 0 && (old - start) % 44100 == 0,
            "a new piece begins on the bar: \(old - start) samples after the old one (whole bars of 44100)")
        let d = go(4)
        check(g.mx.songs.filter(\.on).count == 1 && d.clicks() == 0, "the old one fades out")
        check(m.sting("win"), "a short piece over it")
        let e = go(3)
        check(has(e, 660) > has(d, 660) + 25 && e.clicks() == 0, "it is heard once")
        _ = go(2)
        check(has(go(2), 660) < has(e, 660) - 25, "and only once")
        check(g.mx.streams!.busy <= 5, "\(g.mx.streams!.busy) reels are open at the end (5)")
    }

    static func cost() {
        print("-- cost with recordings")
        /// ten seconds of a full street, always the same
        func street() -> Bench {
            let g = bench()
            let m = Music(g.mx)
            m.play("walk", levels: [1, 1, 1, 1])
            _ = g.run(10) { t in
                m.step()
                let q = g.mx.frame
                q.pointee.slots = 40
                for i in 0..<12 {
                    let y = Float(i) * 9 - 50 + t * 6
                    g.mx.slot[i] = Emitter(
                        id: Int32(i + 1), kind: .car, p: V2(6, y), v: V2(0, 6), motor: Int32(i % 8), rpm: 1800, load: 0.4, speed: 8)
                }
                for i in 12..<40 {
                    let k = i % 4
                    g.mx.slot[i] = Emitter(
                        id: Int32(i + 1), kind: i < 18 ? .reel : (k == 0 ? .leaves : .loop), p: V2(Float(i) - 25, 8), gain: loud(50),
                        key: i < 18 ? reel("water.jet") : Int32(Bank.key(k == 1 ? .water : .fire, 0)), wide: i < 15 ? 0.5 : 0)
                }
                q.pointee.bed = SIMD4(repeating: loud(52))
                q.pointee.rain = loud(52)
                q.pointee.drops = 300
                q.pointee.dropGain = loud(48)
                q.pointee.feeds[0] = Feed(reel: reel("city.boulevard.day"), level: 0.7)
                q.pointee.feeds[1] = Feed(reel: reel("city.street.night"), level: 0.7)
                for i in 0..<2 { g.hit([.walk, .cup][i], 0, V2(Float(i) * 3 + 1, 2), dB: 60) }
            }
            return g
        }
        // A machine that is busy with other things takes longer now and then, each time for another block. So three times the same, and the best of each block: what is slow by itself stays slow
        let runs = (0..<3).map { _ in street() }, g = runs[2],
            c = g.cost.indices.map { i in runs.map { $0.cost[i] }.min()! }.sorted(), mean = Float(c.reduce(0, +) / Double(c.count)),
            top = Float(c[c.count * 99 / 100])
        check(
            top < 1740,
            "40 lasting sources, 14 long recordings, rain and steps: \(f(mean, 0)) us for 512 samples on average, \(f(top, 0)) at worst of 100 (1740)"
        )
        let s = g.mx.streams!
        check(s.faults == 0 && s.refused == 0, "\(s.busy) reels at once, no gaps")
        check(Bench.store.bytes + s.bytes < 120_000_000, "bank and rings \(f(Float(Bench.store.bytes + s.bytes) / 1e6)) MB (120)")
    }
}

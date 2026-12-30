import Foundation
import simd

/// All short sounds of the town: steps, voices without words, cups, birds, doors, crashes. They come from recordings (`SoundPack`);
/// what the pack does not have is made in code after the start of the game. Each comes in several versions, never the same one twice in a row.
enum Snd: Int, CaseIterable {
    case step, walk, run, splash, scuff, cloth, land, man, woman, laugh, cup, spoon, glass, cutlery, chair, steam, coo, wings, chirp, note,
        bell, airbrake, busdoor, thump, squeal, horn, shopdoor, chime, shutter, relay, knock, door, starter, tick, tock, kerb, hole, crash,
        shards, debris, scrape, crunch, body, prop, fall, shot, boom, punch, whoosh, shout, drip, murmur
    // an empty pistol, bullets that hit something, and what goes round: water, fire, a car alarm, the freewheel of a bicycle
    case empty, impact, water, fire, alarm, freewheel
    // only as recordings: as long as the pack has none, nothing is heard (signals keep the tones of `Audio`)
    case signal, gasp, scream, pain, effort, breath, order, casing, flyby, draw, bikebell, bikebrake, cooling, thud
    /// by the name that recipes use
    static let named = Dictionary(uniqueKeysWithValues: allCases.map { ("\($0)", $0) })
    /// How many kinds of it there are; the game asks for the numbers below this one. What they mean stands in sounds/README.md
    var subs: Int {
        switch self {
        case .step: return Bank.grounds * 3
        case .walk, .run: return Bank.grounds
        case .man, .woman, .prop, .fall: return 9
        case .horn: return 18
        case .door: return 6
        case .signal: return 5
        case .crash, .impact: return 4
        case .laugh, .shout, .note, .bell, .kerb, .shot, .murmur, .water, .gasp, .scream, .pain, .effort, .breath, .order: return 2
        default: return 1
        }
    }
    /// is there a sound made in code for it?
    var made: Bool { rawValue < Snd.signal.rawValue }
    /// it goes on for as long as its source does
    var lasting: Bool { [.water, .fire, .alarm, .freewheel].contains(self) }
}
/// A sound ready to play. gain: what brings the stored numbers to 0 LUFS; lead: samples before the strike; from, to: where it goes round, if `to` is not 0
/// sway: how much the pitch may change each time, as a part of it; below 0: as the game does it for sounds of this name
struct Snip {
    var p: UnsafePointer<Int16>, n: Int32, rate: Float, gain: Float, lead: Int32 = 0, from: Int32 = 0, to: Int32 = 0, sway: Float = -1
}

/// One sound while it is being made: decaying tones, bursts of coloured noise and little helpers.
struct Take {
    var a: [Float], sr: Float, r: RNG
    init(_ secs: Float, _ seed: Int, sr: Float = 44100) {
        a = [Float](repeating: 0, count: Int(secs * sr))
        self.sr = sr
        r = RNG(UInt64(seed) &* 7349 &+ 17)
    }
    var secs: Float { Float(a.count) / sr }
    /// a tone that dies away; tau in seconds, bend: change of pitch over tau
    mutating func ring(_ t0: Float, _ f: Float, _ tau: Float, _ amp: Float, bend: Float = 0, attack: Float = 0.0004) {
        if f > sr * 0.47 { return }
        let s = max(0, Int(t0 * sr)), c = min(a.count - s, Int(tau * 7 * sr))
        if c <= 0 { return }
        var ph = r.f() * 0.15
        for i in 0..<c {
            let t = Float(i) / sr
            ph += f * (1 + bend * expf(-t / tau)) / sr
            a[s + i] += sinf(2 * .pi * ph) * expf(-t / tau) * min(1, t / attack) * amp
        }
    }
    /// noise between two frequencies with a sharp start and an even decay
    mutating func burst(_ t0: Float, _ tau: Float, _ amp: Float, _ lo: Float, _ hi: Float, attack: Float = 0.0005, hold: Float = 0) {
        let s = max(0, Int(t0 * sr)), c = min(a.count - s, Int((tau * 7 + hold + attack) * sr))
        if c <= 0 { return }
        var h = Filter(lo, 0.7, sr), l = Filter(min(hi, sr * 0.45), 0.7, sr)
        for i in 0..<c {
            let t = Float(i) / sr, e = t < attack ? t / attack : (t < attack + hold ? 1 : expf(-(t - attack - hold) / tau))
            a[s + i] += l.low(h.high(r.r(-1, 1))) * e * amp
        }
    }
    /// anything, sample by sample; f gets the time since t0
    mutating func add(_ t0: Float, _ dur: Float, _ f: (Float, inout RNG) -> Float) {
        let s = max(0, Int(t0 * sr)), c = min(a.count - s, Int(dur * sr))
        if c <= 0 { return }
        for i in 0..<c { a[s + i] += f(Float(i) / sr, &r) }
    }
    mutating func cut(low f: Float) {
        var l = Filter(f, 0.7, sr)
        for i in a.indices { a[i] = l.low(a[i]) }
    }
    mutating func cut(high f: Float) {
        var l = Filter(f, 0.7, sr)
        for i in a.indices { a[i] = l.high(a[i]) }
    }
    mutating func press(_ k: Float) {
        let m = a.map { abs($0) }.max() ?? 1
        if m > 0 { for i in a.indices { a[i] = tanhf(a[i] / m * k) } }
    }
    struct Filter {
        var a: Float = 0, b: Float = 0, g: Float, k: Float, h: Float
        init(_ f: Float, _ q: Float, _ sr: Float) {
            g = tanf(.pi * min(f / sr, 0.46))
            k = 1 / q
            h = 1 / (1 + g * (g + k))
        }
        mutating func tune(_ f: Float, _ q: Float, _ sr: Float) {
            g = tanf(.pi * min(f / sr, 0.46))
            k = 1 / q
            h = 1 / (1 + g * (g + k))
        }
        mutating func run(_ x: Float) -> (Float, Float) {
            let v3 = x - b, v1 = h * (a + g * v3), v2 = b + g * v1
            a = 2 * v1 - a
            b = 2 * v2 - b
            return (v2, v1)
        }
        mutating func low(_ x: Float) -> Float { run(x).0 }
        mutating func high(_ x: Float) -> Float {
            let q = run(x)
            return x - k * q.1 - q.0
        }
        mutating func band(_ x: Float) -> Float { run(x).1 * k }
    }
}

final class Bank {
    private var clips: [Int: [Snip]] = [:], last: [Int: [Int]] = [:], dice = RNG(31)
    private let gate = NSLock()
    private(set) var bytes = 0, count = 0, done = false
    /// kinds of ground, see `step`
    static let grounds = 8
    /// keeps the recordings in memory for as long as the bank lives
    private var opened: SoundPack?
    /// the recordings, as soon as they are there
    var pack: SoundPack? {
        gate.lock()
        defer { gate.unlock() }
        return opened
    }
    /// what recordings cover: nothing is made in code for it
    private var recorded = Set<Int>(), deep = Set<Int>()
    static func key(_ s: Snd, _ sub: Int, _ layer: Int = 0) -> Int { layer << 12 + s.rawValue * 32 + sub }
    /// From this many metres on, recordings made for the distance are taken, where there are any. A shot has a number of its own for that.
    static let afar: Float = 40
    private static let farKey = 1 << 20
    /// Recordings take the place of what is made in code. Call it before `fill`.
    func load(_ p: SoundPack?) {
        guard let p else { return }
        gate.lock()
        defer { gate.unlock() }
        opened = p
        for (i, t) in p.index.takes.enumerated() {
            guard let s = Snd.named[t.sound], t.sub < s.subs else {
                NSLog("PANAME: sounds.pack has a sound this version does not know: %@ %d", t.sound, t.sub)
                continue
            }
            let far = t.far == true, k = Bank.key(s, t.sub, t.layer) + (far ? Bank.farKey : 0)
            clips[k, default: []].append(
                Snip(
                    p: p.samples[i], n: Int32(t.count), rate: 1, gain: t.gain / 32768, lead: Int32(t.lead), from: Int32(t.loop.first ?? 0),
                    to: Int32(t.loop.last ?? 0), sway: t.pitch.map { powf(2, $0 / 12) - 1 } ?? -1))
            recorded.insert(k)
            if t.layer > 0 && !far { deep.insert(Bank.key(s, t.sub)) }
            count += 1
        }
        bytes += p.bytes
    }
    /// has it more than one layer?
    func isDeep(_ s: Snd, _ sub: Int) -> Bool {
        gate.lock()
        defer { gate.unlock() }
        return deep.contains(Bank.key(s, sub))
    }
    func isRecorded(_ s: Snd, _ sub: Int = 0) -> Bool {
        gate.lock()
        defer { gate.unlock() }
        return recorded.contains(Bank.key(s, sub))
    }
    /// A version that has not been heard for a while: the last two thirds of them stay out. Nil until it has been made.
    func pick(_ s: Snd, _ sub: Int = 0, layer: Int = 0, away d: Float = 0) -> Snip? {
        var k = Bank.key(s, sub, layer)
        gate.lock()
        defer { gate.unlock() }
        if d > Bank.afar && recorded.contains(k + Bank.farKey) { k += Bank.farKey }
        guard let l = clips[k], !l.isEmpty else { return nil }
        if l.count == 1 { return l[0] }
        var old = last[k] ?? []
        let free = l.indices.filter { !old.contains($0) }, i = free[dice.i(free.count)]
        old.append(i)
        let keep = max(1, l.count * 2 / 3)
        if old.count > keep { old.removeFirst(old.count - keep) }
        last[k] = old
        return l[i]
    }
    func all(_ s: Snd, _ sub: Int = 0) -> [Snip] {
        gate.lock()
        defer { gate.unlock() }
        return clips[Bank.key(s, sub)] ?? []
    }
    /// The factor that brings the loudest moment (an eighth of a second) of a sound to 0 LUFS; its numbers count as 1 at 32700. half: it is stored at half the rate
    static func level(_ p: UnsafePointer<Int16>, _ n: Int, half: Bool = false) -> Float {
        var w = Weight(), m: Float = 0, best: Float = 1e-12, pv: Float = 0
        let k: Float = 1 / (0.125 * 44100)
        for i in 0..<n {
            let x = Float(p[i]) / 32700
            if half {
                let y = w.f((x + pv) * 0.5)
                m += (y * y - m) * k
                pv = x
            }
            let y = w.f(x)
            m += (y * y - m) * k
            best = max(best, m)
        }
        return 0.7655 / best.squareRoot() / 32700
    }
    /// stores a sound made in code, unless there are recordings of it: then it is not even made
    func keep(_ s: Snd, _ sub: Int, _ make: @autoclosure () -> Take) {
        if isRecorded(s, sub) { return }
        let t = make(), ring = s == .murmur || s.lasting
        var pk: Float = 1e-9
        for x in t.a { pk = max(pk, abs(x)) }
        let n = t.a.count, p = UnsafeMutablePointer<Int16>.allocate(capacity: n), edge = min(60, n / 8)
        for i in 0..<n {
            let e = i > n - edge && !ring ? Float(n - i) / Float(edge) : 1
            p[i] = Int16(max(-1, min(1, t.a[i] / pk * e)) * 32700)
        }
        let c = Snip(
            p: UnsafePointer(p), n: Int32(n), rate: t.sr / 44100, gain: Bank.level(p, n, half: t.sr < 30000), to: ring ? Int32(n) : 0)
        gate.lock()
        clips[Bank.key(s, sub), default: []].append(c)
        bytes += n * 2
        count += 1
        gate.unlock()
    }
    /// the same sound under a second number, higher or lower, as long as there is no recording of its own
    private func share(_ s: Snd, _ sub: Int, from k: Int, rate: Float = 1) {
        if isRecorded(s, sub) { return }
        gate.lock()
        clips[Bank.key(s, sub)] = (clips[Bank.key(s, k)] ?? []).map { c in
            var d = c
            d.rate *= rate
            return d
        }
        gate.unlock()
    }

    /// makes everything, the most needed things first. Runs beside the game on one slow core.
    func fill() {
        typealias M = Bank
        for v in 0..<10 {
            for g in 0..<Bank.grounds {
                keep(.walk, g, M.step(g, 1, 3000 + v * 100 + g * 10))
                keep(.run, g, M.step(g, 1, 6000 + v * 100 + g * 10, run: true))
                if v < 7 { for s in 0..<3 { keep(.step, g * 3 + s, M.step(g, s, v * 100 + g * 10 + s)) } }
            }
        }
        for v in 0..<6 {
            keep(.splash, 0, M.splash(v))
            keep(.scuff, 0, M.scuff(v))
            keep(.cloth, 0, M.cloth(v))
        }
        for v in 0..<3 { keep(.land, 0, M.land(v)) }
        for v in 0..<3 { for k in 0..<3 { for o in 0..<2 { keep(.door, k * 2 + o, M.door(k, o, v)) } } }
        for v in 0..<2 {
            keep(.starter, 0, M.starter(v))
            keep(.tick, 0, M.relay(v, 2100))
            keep(.tock, 0, M.relay(v + 7, 1500))
            keep(.whoosh, 0, M.whoosh(v))
            keep(.whoosh, 0, M.whoosh(v + 9))
        }
        for v in 0..<4 {
            for h in 0..<4 { keep(.crash, h, M.crash(h, v)) }
            keep(.punch, 0, M.punch(v))
            keep(.body, 0, M.body(v))
            keep(.shards, 0, M.shards(v))
            keep(.debris, 0, M.debris(v))
            keep(.kerb, 0, M.kerb(v))
            keep(.kerb, 1, M.kerb(v + 30))
            for k in 0..<4 { keep(.impact, k, M.impact(k, v)) }
            keep(.hole, 0, M.hole(v))
            keep(.scrape, 0, M.scrape(v))
            keep(.crunch, 0, M.crunch(v))
        }
        for v in 0..<3 {
            keep(.shot, 0, M.shot(v))
            keep(.empty, 0, M.empty(v))
            for k in 0..<9 {
                keep(.prop, k, M.prop(k, v, false))
                keep(.fall, k, M.prop(k, v, true))
            }
        }
        share(.shot, 1, from: 0)
        keep(.alarm, 0, M.alarm())
        keep(.fire, 0, M.fire())
        keep(.freewheel, 0, M.freewheel())
        for k in 0..<2 { keep(.water, k, M.water(k)) }
        for v in 0..<2 { keep(.boom, 0, M.boom(v)) }
        for k in 0..<9 {
            keep(.horn, k * 2, M.horn(k, 0))
            keep(.horn, k * 2 + 1, M.horn(k, 1))
        }
        // the voices are most of the work: a dozen at a time on several cores, put away in order
        for q in 0..<2 * Voices.speakers {
            let v0 = q / 2 * 12, w = q % 2 == 1
            if (0..<12).allSatisfy({ isRecorded(w ? .woman : .man, (v0 + $0) % Voices.speakers) }) { continue }
            var t = [Take?](repeating: nil, count: 12)
            t.withUnsafeMutableBufferPointer { b in
                let p = b.baseAddress!
                DispatchQueue.concurrentPerform(iterations: 12) { p[$0] = Voices.phrase(v0 + $0, woman: w) }
            }
            for i in 0..<12 { keep(w ? .woman : .man, (v0 + i) % Voices.speakers, t[i]!) }
        }
        for v in 0..<4 {
            keep(.laugh, 0, Voices.laugh(v, woman: false))
            keep(.laugh, 1, Voices.laugh(v, woman: true))
            keep(.shout, 0, Voices.shout(v, woman: false))
            keep(.shout, 1, Voices.shout(v, woman: true))
        }
        for v in 0..<24 {
            keep(.cup, 0, M.cup(v))
            keep(.cutlery, 0, M.cutlery(v))
            if v < 14 {
                keep(.glass, 0, M.glass(v))
                if v < 9 {
                    keep(.spoon, 0, M.spoon(v))
                    keep(.chair, 0, M.chair(v))
                }
            }
            if v < 3 { keep(.steam, 0, M.steam(v)) }
        }
        for v in 0..<16 {
            keep(.chirp, 0, M.chirp(v))
            if v < 6 {
                keep(.coo, 0, M.coo(v))
                keep(.wings, 0, M.wings(v))
                keep(.drip, 0, M.drip(v))
            }
        }
        for v in 0..<26 { keep(.note, v < 19 ? 0 : 1, M.note(v)) }
        for v in 0..<3 {
            keep(.airbrake, 0, M.air(v))
            keep(.busdoor, 0, M.busdoor(v))
            keep(.thump, 0, M.thump(v))
            keep(.squeal, 0, M.squeal(v))
            keep(.shopdoor, 0, M.shopdoor(v))
            keep(.chime, 0, M.chime(v))
            keep(.relay, 0, M.relay(v + 20, 900))
            keep(.knock, 0, M.knock(v))
            if v < 2 { keep(.shutter, 0, M.shutter(v)) }
        }
        keep(.bell, 0, M.bell())
        share(.bell, 1, from: 0, rate: 0.78)
        keep(.murmur, 0, murmur(29, 5))
        keep(.murmur, 1, murmur(37, 6))
        done = true
    }
    /// A full café from inside: a dozen people at once, laid over one another in a ring, so that the end runs into the beginning. Two rings of different length sound together.
    private func murmur(_ secs: Int, _ seed: UInt64) -> Take {
        var t = Take(Float(secs), Int(seed), sr: 22050), r = RNG(seed &* 977 &+ 3)
        let n = t.a.count
        for k in 0..<(secs * 4) {
            guard let c = pick(k % 2 == 0 ? .man : .woman, r.i(Voices.speakers)) else { continue }
            let s = r.i(n), v = r.r(0.92, 1.08) * c.rate * 2, a = r.r(0.25, 1) * c.gain * 6000, m = Int(Float(c.n - 2) / v)
            for i in 0..<m {
                let x = Float(i) * v, j = Int(x), f = x - Float(j)
                t.a[(s + i) % n] += (Float(c.p[j]) + (Float(c.p[j + 1]) - Float(c.p[j])) * f) * a
            }
        }
        return t
    }
    /// a sound that goes round, by its `key`; the same source always gets the same version
    func lasting(_ k: Int, _ who: Int) -> Snip? {
        gate.lock()
        defer { gate.unlock() }
        guard let l = clips[k], !l.isEmpty else { return nil }
        let c = l[abs(who % l.count)]
        return c.to > 0 ? c : nil
    }
    /// where a recording belongs, for tests
    func whose(_ p: UnsafePointer<Int16>) -> (Int, Int)? {
        gate.lock()
        defer { gate.unlock() }
        for (k, l) in clips { if let i = l.firstIndex(where: { $0.p == p }) { return (k, i) } }
        return nil
    }
    func clip(_ k: Int, _ i: Int) -> Snip? {
        gate.lock()
        defer { gate.unlock() }
        guard let l = clips[k], i < l.count else { return nil }
        return l[i]
    }

    // MARK: steps
    /// ground: 0 stone slabs, 1 asphalt, 2 cobbles, 3 iron grating, 4 gravel, 5 grass and earth, 6 wooden boards, 7 the tiles of a shop; shoe: 0 trainer, 1 leather, 2 heel
    /// run: the whole weight lands at once on the middle of the foot, deeper and duller, and the toes push off with a scrape
    static func step(_ g: Int, _ shoe: Int, _ v: Int, run: Bool = false) -> Take {
        var t = Take(g == 3 ? 0.42 : (g == 4 || run ? 0.34 : 0.26), 900 + v)
        let hard = [Float(0.22), 0.62, 1][shoe] * (run ? t.r.r(0.45, 0.8) : 1),
            gap = run ? t.r.r(0.012, 0.030) : t.r.r(0.070, 0.105) * (shoe == 2 ? 0.75 : 1), z = t.r.r(0.93, 1.07) * (run ? 0.88 : 1),
            deep = run ? t.r.r(0.72, 1.42) : 1, long = run ? t.r.r(0.7, 1.45) : 1, mass = run ? t.r.r(0.55, 0.95) : 1
        func strike(_ t0: Float, _ amp: Float, _ heel: Bool) {
            let th: Float = (heel ? 1 : 0.6) * amp
            t.ring(
                t0, (heel ? 118 : 150) * z * deep, (run ? 0.017 : 0.013) * long, th * (run ? 0.62 * mass : 0.42 - 0.14 * hard),
                bend: run ? 0.3 + 0.5 * mass : 0.6)  // weight of the foot
            switch g {
            case 0:
                t.burst(t0, 0.0022, amp * (0.25 + 1.5 * hard), 1300, 9000)
                t.ring(t0, 930 * z, 0.0065, amp * 0.55 * hard)
                t.ring(t0, 2120 * z, 0.0045, amp * 0.50 * hard)
                t.ring(t0, 3480 * z, 0.003, amp * 0.35 * hard)
                t.burst(t0, 0.009, amp * 0.34, 500, 4200)
            case 1:
                t.burst(t0, 0.0026, amp * (0.20 + 0.85 * hard), 700, 3000)
                t.ring(t0, 610 * z, 0.005, amp * 0.35 * hard)
                t.burst(t0, 0.010, amp * 0.42, 260, 1900)
            case 2:
                t.burst(t0, 0.0024, amp * (0.25 + 1.2 * hard), 900, 6500)
                t.ring(t0, 760 * z, 0.007, amp * 0.5 * hard)
                t.ring(t0, 1610 * z, 0.005, amp * 0.4 * hard)
                t.burst(t0, 0.012, amp * 0.45, 350, 2800)
            case 3:
                t.burst(t0, 0.002, amp * (0.3 + hard), 900, 9000)
                for (f, d, a) in [
                    (Float(420), Float(0.055), Float(0.42)), (1150, 0.046, 0.30), (2300, 0.034, 0.20), (3900, 0.024, 0.12),
                    (655, 0.05, 0.22)
                ] { t.ring(t0, f * z * t.r.r(0.985, 1.015), d, a * amp * (0.45 + 0.55 * hard) * t.r.r(0.6, 1.3)) }
            case 5:
                // a dull tread, and blades that give way one after the other
                t.burst(t0, 0.014, amp * 0.30, 90, 700, attack: 0.003)
                for _ in 0..<(heel ? 9 : 13) {
                    t.burst(t0 + t.r.f() * 0.09, t.r.r(0.002, 0.007), amp * t.r.r(0.03, 0.16), 1500, 7000, attack: 0.0015)
                }
            case 6:
                // the board rings, and the room under it
                t.burst(t0, 0.0024, amp * (0.2 + 0.9 * hard), 600, 5200)
                for (f, d, a) in [(Float(172), Float(0.045), Float(0.75)), (318, 0.030, 0.55), (545, 0.018, 0.40), (980, 0.009, 0.25)] {
                    t.ring(t0, f * z * t.r.r(0.95, 1.05), d, a * amp * (0.55 + 0.35 * hard) * t.r.r(0.7, 1.2))
                }
                t.burst(t0, 0.010, amp * 0.25, 300, 2400)
            case 7:
                t.burst(t0, 0.0016, amp * (0.18 + 1.2 * hard), 1500, 8000)
                t.ring(t0, 1240 * z, 0.0055, amp * 0.55 * hard)
                t.ring(t0, 2750 * z, 0.0035, amp * 0.40 * hard)
                t.burst(t0, 0.007, amp * 0.30, 400, 3200)
            default:
                for _ in 0..<(heel ? 24 : 34) {
                    let u = t0 + t.r.f() * t.r.f() * 0.11
                    t.burst(u, t.r.r(0.0006, 0.0022), amp * t.r.r(0.05, 0.42), 1100, 8500)
                    if t.r.chance(0.2) { t.ring(u, t.r.r(1800, 5200), 0.0018, amp * 0.2) }
                }
            }
        }
        strike(0.002, 1, true)
        if g == 2 { strike(0.002 + t.r.r(0.018, 0.035), 0.55, false) }
        strike(0.002 + gap, g == 4 ? 0.7 : t.r.r(0.38, 0.58) * (run ? 1.4 : 1), false)
        // the sole rolls off: a soft scrape
        let a0 = run ? t.r.r(0.085, 0.13) : gap * 0.6, d: Float = run ? t.r.r(0.05, 0.10) : 0.055,
            lv: Float = [0.13, 0.05, 0.10, 0.07, 0.20, 0.16, 0.08, 0.10][g] * (shoe == 0 ? 1.25 : 0.8) * (run ? 2.2 : 1),
            hi: Float = [5200, 2300, 3600, 4200, 7000, 5600, 2600, 4800][g]
        var f = Take.Filter(hi * 0.45, 0.7, 44100)
        t.add(a0, d) { u, r in f.band(r.r(-1, 1)) * sinf(.pi * u / d) * lv * (0.6 + 0.4 * r.f()) }
        if g == 1 { t.cut(low: 3600) }
        if g == 5 { t.cut(low: 5000) }
        return t
    }
    static func splash(_ v: Int) -> Take {
        var t = Take(0.22, 1500 + v)
        t.burst(0.001, 0.012, 0.8, 1400, 7500, attack: 0.002)
        for _ in 0..<26 {
            let u = 0.008 + t.r.f() * t.r.f() * 0.12
            t.burst(u, t.r.r(0.0008, 0.003), t.r.r(0.05, 0.4), 2600, 11000)
            if t.r.chance(0.35) { t.ring(u, t.r.r(1400, 4200), 0.004, 0.12, bend: -0.15, attack: 0.001) }
        }
        return t
    }
    static func scuff(_ v: Int) -> Take {
        var t = Take(0.24, 1600 + v)
        let d = t.r.r(0.10, 0.19), a = t.r.r(1200, 2000)
        var f = Take.Filter(a, 0.8, 44100), w = Wander(), n = Noise(s: UInt32(v + 9))
        t.add(0.002, d) { u, r in f.band(r.r(-1, 1)) * sinf(.pi * powf(u / d, 0.7)) * (0.55 + 0.45 * w.go(&n, 90, 1 / 44100)) }
        return t
    }
    static func cloth(_ v: Int) -> Take {
        var t = Take(0.20, 1700 + v)
        let d = t.r.r(0.10, 0.17)
        var f = Take.Filter(t.r.r(1700, 2800), 0.6, 44100)
        t.add(0, d) { u, r in f.band(r.r(-1, 1)) * powf(sinf(.pi * u / d), 2) }
        return t
    }
    static func land(_ v: Int) -> Take {
        var t = Take(0.4, 1750 + v)
        for (u, k) in [(Float(0.002), Float(1)), (0.030, 0.8)] {
            t.ring(u, 92, 0.028, k, bend: 0.8)
            t.burst(u, 0.010, k * 0.7, 300, 3500)
            t.burst(u, 0.03, k * 0.2, 1200, 6000)
        }
        return t
    }

    // MARK: café
    static func modes(_ t: inout Take, _ t0: Float, _ f: [Float], _ tau: [Float], _ amp: Float, _ z: Float) {
        for i in f.indices {
            t.ring(
                t0, f[i] * z * t.r.r(0.992, 1.008), tau[i] * t.r.r(0.75, 1.2), amp * t.r.r(0.35, 1.1) / (1 + Float(i) * 0.35),
                attack: 0.0002)
        }
    }
    static func cup(_ v: Int) -> Take {
        var t = Take(0.34, 2000 + v)
        let z = t.r.r(0.86, 1.22)
        var u: Float = 0.002, k: Float = 1
        for i in 0..<(1 + t.r.i(3)) {
            modes(&t, u, [1820, 3420, 5230, 7100, 9300], [0.030, 0.026, 0.018, 0.012, 0.008], k, z)
            modes(&t, u, [2560, 4310, 6480], [0.045, 0.026, 0.016], k * 0.5, z * 1.07)
            t.burst(u, 0.0014, k * 0.6, 1800, 12000)
            t.ring(u, 320, 0.006, k * 0.4)
            u += t.r.r(0.025, 0.085) / Float(i + 1)
            k *= t.r.r(0.25, 0.6)
        }
        return t
    }
    static func spoon(_ v: Int) -> Take {
        var t = Take(1.5, 2100 + v)
        let z = t.r.r(0.9, 1.15), p = t.r.r(0.20, 0.27)
        var u: Float = 0.01
        for _ in 0..<(3 + t.r.i(3)) {
            let k = t.r.r(0.35, 1)
            modes(&t, u, [2250, 4120, 6230, 8700], [0.034, 0.022, 0.014, 0.008], k, z)
            u += p * t.r.r(0.42, 0.58)
            if t.r.chance(0.75) { modes(&t, u, [2410, 4350, 6400], [0.026, 0.018, 0.010], k * 0.5, z) }
            u += p * 0.5
        }
        return t
    }
    static func glass(_ v: Int) -> Take {
        var t = Take(0.6, 2200 + v)
        let z = t.r.r(0.85, 1.25)
        modes(&t, 0.002, [2150, 4480, 7250, 10400], [0.095, 0.060, 0.034, 0.018], 1, z)
        t.burst(0.002, 0.001, 0.5, 3000, 14000)
        if t.r.chance(0.5) { modes(&t, t.r.r(0.05, 0.14), [2380, 4900, 7900], [0.08, 0.045, 0.025], 0.55, z) }
        t.ring(0.002, 260, 0.008, 0.35)
        return t
    }
    static func cutlery(_ v: Int) -> Take {
        var t = Take(0.4, 2300 + v)
        var u: Float = 0.002
        for _ in 0..<(1 + t.r.i(4)) {
            let k = t.r.r(0.3, 1), z = t.r.r(0.85, 1.2)
            modes(&t, u, [1480, 2930, 4650, 6900], [0.022, 0.016, 0.011, 0.008], k, z)
            modes(&t, u, [3650, 5480, 8300], [0.05, 0.034, 0.020], k * 0.30, z)
            t.burst(u, 0.001, k * 0.5, 2500, 13000)
            u += t.r.r(0.035, 0.12)
        }
        return t
    }
    static func chair(_ v: Int) -> Take {
        var t = Take(0.6, 2400 + v)
        let d = t.r.r(0.18, 0.42), f0 = t.r.r(320, 560)
        var a = Take.Filter(f0, 5, 44100), b = Take.Filter(f0 * 2.7, 4, 44100), e: Float = 0, c: Float = 0
        t.add(0.004, d) { u, r in
            c -= 1
            if c < 0 {
                c = 44100 / r.r(70, 170)
                e = r.r(0.4, 1)
            }
            e *= 0.9975
            let x = r.r(-1, 1) * e
            return (a.band(x) * 1.5 + b.band(x) + x * 0.15) * min(1, u * 30) * min(1, (d - u) * 25)
        }
        t.ring(d + 0.02, 210, 0.012, 0.3)
        t.burst(d + 0.02, 0.004, 0.4, 500, 4000)
        return t
    }
    static func steam(_ v: Int) -> Take {
        var t = Take(2.6, 2500 + v, sr: 22050)
        let d = t.r.r(1.4, 2.3)
        var f = Take.Filter(3300, 0.7, 22050), g = Take.Filter(900, 2.5, 22050), w = Wander(), n = Noise(s: 71)
        t.add(0.02, d) { u, r in
            let x = r.r(-1, 1)
            return (f.band(x) + g.band(x) * 0.7 * (0.5 + 0.5 * w.go(&n, 30, 1 / 22050))) * min(1, u * 9) * min(1, (d - u) * 5)
                * (0.75 + 0.25 * sinf(u * 11))
        }
        return t
    }

    // MARK: birds
    static func coo(_ v: Int) -> Take {
        var t = Take(2.1, 2600 + v, sr: 22050)
        let z = t.r.r(0.88, 1.12)
        var u: Float = 0.03, ph: Float = 0
        for (d, f, k) in [(Float(0.26), Float(330), Float(0.55)), (0.20, 372, 0.8), (0.52, 415, 1.0), (0.24, 352, 0.7), (0.34, 322, 0.6)] {
            t.add(u, d) { x, r in
                let e = powf(sinf(.pi * min(1, x / d)), 0.7)
                ph += f * z * (1 + 0.05 * sinf(.pi * x / d)) / 22050
                let roll = 0.62 + 0.38 * sinf(2 * .pi * 25 * x)
                return (sinf(2 * .pi * ph) + 0.22 * sinf(4 * .pi * ph) + 0.05 * sinf(6 * .pi * ph) + r.r(-0.05, 0.05)) * e * roll * k
            }
            u += d + t.r.r(0.03, 0.07)
        }
        return t
    }
    /// claps of the wings at the beat of the picture (48 radians a second), fading as the bird gets away
    static func wings(_ v: Int) -> Take {
        var t = Take(1.7, 2700 + v)
        let p: Float = 2 * .pi / 48
        var u: Float = 0.004, i = 0
        while u < 1.35 {
            let k = expf(-u * 1.5) * t.r.r(0.7, 1.1)
            if i < 4 { t.burst(u, 0.0035, k * 0.9, 700, 5200) }
            t.burst(u, 0.016, k * 0.75, 260, 2300, attack: 0.004)
            t.burst(u + p * 0.48, 0.020, k * 0.42, 500, 3600, attack: 0.012)
            t.ring(u, 150, 0.010, k * 0.5)
            u += p * t.r.r(0.985, 1.015)
            i += 1
        }
        return t
    }
    static func chirp(_ v: Int) -> Take {
        var t = Take(0.14, 2800 + v)
        let d = t.r.r(0.055, 0.115), f0 = t.r.r(3000, 3800), f1 = t.r.r(4300, 5600), f2 = t.r.r(2900, 3900), m = t.r.r(0.2, 0.55),
            bz = t.r.r(0, 0.4), bf = t.r.r(110, 260)
        var ph: Float = 0
        t.add(0.002, d) { u, _ in
            let x = u / d, f = x < m ? mix(f0, f1, sinf(x / m * .pi / 2)) : mix(f1, f2, (x - m) / (1 - m))
            ph += f / 44100
            return (sinf(2 * .pi * ph) + 0.18 * sinf(4 * .pi * ph)) * powf(sinf(.pi * x), 0.8)
                * (1 - bz * (0.5 + 0.5 * sinf(2 * .pi * bf * u)))
        }
        if t.r.chance(0.3) { t.burst(0.002, 0.004, 0.2, 5000, 10000) }
        return t
    }
    /// single whistles of a blackbird; the song is put together from them while it sings. The last ones are its thin twitter.
    static func note(_ v: Int) -> Take {
        let high = v >= 19
        var t = Take(high ? 0.12 : 0.34, 2900 + v)
        let d = high ? t.r.r(0.04, 0.09) : t.r.r(0.09, 0.30), f = high ? t.r.r(4200, 6800) : t.r.r(1750, 3000), up = t.r.r(-0.16, 0.16),
            vb = t.r.chance(0.4) ? t.r.r(0.01, 0.05) : 0, vr = t.r.r(14, 32)
        var ph: Float = 0
        t.add(0.002, d) { u, _ in
            let x = u / d
            ph += f * (1 + up * (x - 0.5) + vb * sinf(2 * .pi * vr * u) + (high ? 0.12 * sinf(2 * .pi * 60 * u) : 0)) / 44100
            return (sinf(2 * .pi * ph) + 0.06 * sinf(4 * .pi * ph)) * powf(sinf(.pi * x), 0.55)
        }
        return t
    }

    // MARK: town
    static func bell() -> Take {
        var t = Take(8.5, 3000, sr: 22050)
        let f: Float = 247
        for (m, d, a) in [
            (Float(0.5), Float(3.2), Float(0.55)), (1, 1.9, 0.8), (1.004, 2.1, 0.4), (1.2, 1.6, 0.7), (1.5, 1.0, 0.35), (2, 1.25, 1.0),
            (2.007, 1.1, 0.5), (2.51, 0.7, 0.35), (3.0, 0.6, 0.45), (4.03, 0.42, 0.35), (5.4, 0.25, 0.2), (6.7, 0.16, 0.12)
        ] { t.ring(0.003, f * m, d, a, attack: 0.002) }
        t.burst(0.002, 0.012, 0.8, 500, 5000)
        return t
    }
    static func air(_ v: Int) -> Take {
        var t = Take(1.0, 3100 + v)
        t.burst(0.004, t.r.r(0.10, 0.20), 1, 1500, 11000, attack: 0.006, hold: t.r.r(0.03, 0.14))
        t.burst(0.004, 0.03, 0.6, 300, 1800)
        t.ring(0.004, 120, 0.02, 0.4)
        return t
    }
    static func busdoor(_ v: Int) -> Take {
        var t = Take(2.0, 3200 + v)
        t.burst(0.01, 0.12, 0.8, 1800, 9500, attack: 0.02, hold: 0.35)
        var ph: Float = 0
        t.add(0.1, 1.25) { u, r in
            ph += (150 + 40 * sinf(u * 3)) / 44100
            return (sinf(2 * .pi * ph) * 0.16 + r.r(-0.10, 0.10)) * min(1, u * 6) * min(1, (1.25 - u) * 6)
        }
        for (u, k) in [(Float(1.34), Float(1)), (1.40, 0.6)] {
            t.ring(u, 88, 0.035, k * 1.1)
            t.burst(u, 0.008, k * 0.9, 300, 3500)
            t.ring(u, 540, 0.012, k * 0.3)
        }
        t.burst(1.5, 0.05, 0.35, 1800, 9000)
        t.cut(low: 9000)
        return t
    }
    static func thump(_ v: Int) -> Take {
        var t = Take(0.35, 3300 + v)
        t.ring(0.002, 78, 0.04, 1)
        t.burst(0.002, 0.01, 0.6, 200, 2500)
        t.ring(0.002, 430, 0.02, 0.2)
        return t
    }
    static func squeal(_ v: Int) -> Take {
        var t = Take(1.3, 3400 + v)
        let f = t.r.r(1500, 2600), d = t.r.r(0.5, 1.1)
        var ph: Float = 0, w = Wander(), n = Noise(s: UInt32(v * 5 + 3))
        t.add(0.01, d) { u, r in
            ph += f * (1 - 0.10 * u / d + 0.012 * w.go(&n, 40, 1 / 44100)) / 44100
            let e = min(1, u * 9) * min(1, (d - u) * 14)
            return (sinf(2 * .pi * ph) + 0.4 * sinf(4 * .pi * ph) + 0.15 * sinf(6 * .pi * ph) + r.r(-0.25, 0.25)) * e
                * (0.7 + 0.3 * sinf(2 * .pi * 23 * u))
        }
        return t
    }
    /// pairs of notes, one pair to a car; 8 is the thin horn of a scooter. long: 0 a tap, 1 leaned on
    static func horn(_ k: Int, _ long: Int) -> Take {
        let d: Float = long == 1 ? 0.62 : 0.17
        var t = Take(d + 0.12, 3500 + k * 2 + long)
        let f0: Float = [349, 392, 415, 370, 440, 330, 466, 210, 520][k], f1: Float = [440, 494, 523, 466, 554, 415, 587, 262, 0][k]
        var a: Float = 0, b: Float = 0, h = Take.Filter(2100, 0.8, 44100), g = Take.Filter(900, 0.7, 44100)
        t.add(0.004, d + 0.05) { u, r in
            let e = min(1, u * 80) * (u > d ? expf(-(u - d) * 90) : 1), bend = 1 - 0.03 * expf(-u * 60)
            a += f0 * bend / 44100
            b += f1 * bend / 44100
            func reed(_ p: Float) -> Float {
                let q = p - floorf(p)
                return tanhf(3.2 * sinf(2 * .pi * p) + 1.1 * sinf(4 * .pi * p)) * 0.6 + (q < 0.12 ? 0.5 : 0)
            }
            let x = reed(a) + (f1 > 0 ? reed(b) : 0) + r.r(-0.02, 0.02)
            return (h.band(x) * 1.0 + g.band(x) * 0.8 + x * 0.12) * e
        }
        return t
    }
    static func shopdoor(_ v: Int) -> Take {
        var t = Take(1.9, 3600 + v)
        t.burst(0.004, 0.003, 0.7, 1200, 7000)
        t.ring(0.004, 1750, 0.008, 0.35)
        t.burst(0.05, 0.10, 0.13, 300, 2500, attack: 0.08, hold: 0.4)
        let u = t.r.r(1.1, 1.35)
        t.ring(u, 95, 0.03, 1)
        t.burst(u, 0.009, 0.7, 250, 3000)
        t.ring(u, 330, 0.02, 0.4)
        t.burst(u + 0.03, 0.003, 0.5, 1500, 7000)
        for f in [Float(210), 385, 640] { t.ring(u, f * t.r.r(0.95, 1.05), 0.05, 0.16) }
        return t
    }
    static func chime(_ v: Int) -> Take {
        var t = Take(1.4, 3700 + v)
        let f = t.r.r(1850, 2700)
        var u: Float = 0.003, k: Float = 1
        for _ in 0..<(3 + t.r.i(3)) {
            modes(&t, u, [f, f * 2.41, f * 3.9, f * 5.2], [0.26, 0.15, 0.08, 0.04], k, 1)
            u += t.r.r(0.07, 0.18)
            k *= t.r.r(0.5, 0.85)
        }
        return t
    }
    static func shutter(_ v: Int) -> Take {
        let d: Float = 4.6 + Float(v) * 1.1
        var t = Take(d + 0.6, 3800 + v, sr: 22050)
        var u: Float = 0.03
        while u < d {
            let k = t.r.r(0.5, 1), z = t.r.r(0.96, 1.04)
            t.burst(u, 0.005, k * 0.8, 500, 7000)
            t.ring(u, 640 * z, 0.016, k * 0.30)
            t.ring(u, 1420 * z, 0.012, k * 0.24)
            t.ring(u, 2750 * z, 0.008, k * 0.16)
            u += 1 / t.r.r(14, 18.5)
        }
        var f = Take.Filter(700, 0.6, 22050)
        t.add(0, d) { u, r in f.band(r.r(-1, 1)) * 0.10 * min(1, u * 4) }
        t.ring(d + 0.02, 96, 0.05, 1.4)
        t.burst(d + 0.02, 0.03, 1.2, 200, 5000)
        return t
    }
    static func relay(_ v: Int, _ f: Float) -> Take {
        var t = Take(0.06, 3900 + v)
        t.burst(0.001, 0.0011, 1, 1200, 9000)
        t.ring(0.001, f * t.r.r(0.97, 1.03), 0.004, 0.8)
        t.ring(0.001, f * 2.3, 0.0025, 0.4)
        t.ring(0.001, 260, 0.005, 0.3)
        if v > 6 { t.burst(0.007, 0.0008, 0.3, 1500, 8000) }
        return t
    }
    static func knock(_ v: Int) -> Take {
        var t = Take(0.06, 4000 + v)
        t.ring(0.001, 880, 0.006, 1)
        t.ring(0.001, 1760, 0.003, 0.3)
        t.burst(0.001, 0.001, 0.2, 800, 4000)
        return t
    }
    static func drip(_ v: Int) -> Take {
        var t = Take(0.12, 4100 + v)
        let f = t.r.r(900, 2400)
        t.burst(0.001, 0.0012, 0.5, 1800, 9000)
        t.ring(0.006, f, 0.012, 1, bend: -0.22, attack: 0.002)
        if t.r.chance(0.5) { t.ring(0.022, f * 1.4, 0.007, 0.4, bend: -0.2, attack: 0.002) }
        return t
    }

    // MARK: vehicles and blows
    /// size: 0 car, 1 van and bus, 2 sports car; open 0 closes, 1 opens
    static func door(_ k: Int, _ open: Int, _ v: Int) -> Take {
        var t = Take(open == 1 ? 0.45 : 0.5, 4200 + k * 20 + open * 10 + v)
        let z: Float = [1, 0.78, 1.1][k]
        if open == 1 {
            t.burst(0.002, 0.0018, 0.9, 1300, 8000)
            t.ring(0.002, 1350, 0.006, 0.5)
            t.burst(0.030, 0.002, 0.7, 900, 6000)
            t.ring(0.030, 420 * z, 0.016, 0.4)
            t.ring(0.030, 110 * z, 0.02, 0.4)
            t.burst(0.06, 0.05, 0.08, 400, 2600, attack: 0.05, hold: 0.12)
        } else {
            t.ring(0.003, 72 * z, 0.045, 1.3, bend: 0.4)
            t.ring(0.003, 148 * z, 0.026, 0.7)
            t.burst(0.003, 0.012, 0.7, 180, 2200)
            t.burst(0.010, 0.0022, 0.55, 1400, 7500)
            t.ring(0.010, 960, 0.007, 0.25)
            for _ in 0..<5 {
                let u = t.r.r(0.02, 0.10)
                t.burst(u, 0.002, t.r.r(0.05, k == 1 ? 0.4 : 0.16), 900, 6000)
            }
            if k == 1 {
                t.ring(0.004, 265, 0.06, 0.35)
                t.ring(0.004, 412, 0.045, 0.22)
            }
        }
        return t
    }
    static func starter(_ v: Int) -> Take {
        var t = Take(0.75, 4400 + v)
        let d: Float = 0.52 + Float(v) * 0.09
        var a: Float = 0, f = Take.Filter(1500, 1.2, 44100)
        t.ring(0.003, 240, 0.01, 0.8)
        t.burst(0.003, 0.004, 0.8, 700, 5000)
        t.add(0.02, d) { u, r in
            let comp = 0.5 + 0.5 * sinf(2 * .pi * 9.5 * u)
            a += (225 + 50 * comp) * min(1, u * 14 + 0.3) / 44100
            let s = a - floorf(a) - 0.5
            return (s * 0.55 + sinf(2 * .pi * a * 2) * 0.3 + f.band(r.r(-1, 1)) * 0.5) * (0.55 + 0.45 * (1 - comp)) * min(1, u * 60)
                * min(1, (d - u) * 22)
        }
        t.cut(low: 5200)
        return t
    }
    static func kerb(_ v: Int) -> Take {
        var t = Take(0.4, 4500 + v)
        t.ring(0.002, 62, 0.040, 1.4, bend: 0.5)
        t.ring(0.002, 128, 0.022, 0.7)
        t.burst(0.002, 0.010, 0.55, 160, 1700)
        for _ in 0..<4 { t.burst(t.r.r(0.02, 0.12), 0.003, t.r.r(0.05, 0.18), 700, 4500) }
        return t
    }
    static func hole(_ v: Int) -> Take {
        var t = Take(0.4, 4600 + v)
        for (u, k) in [(Float(0.002), Float(1)), (t.r.r(0.028, 0.045), 0.6)] {
            t.ring(u, 96, 0.022, k * 0.9)
            for f in [Float(385), 710, 1230, 2080] { t.ring(u, f * t.r.r(0.97, 1.03), 0.030, k * 0.30 * t.r.r(0.5, 1.2)) }
            t.burst(u, 0.004, k * 0.6, 400, 5000)
        }
        return t
    }
    /// h 0...3: 3, 6, 12 and 24 metres a second
    static func crash(_ h: Int, _ v: Int) -> Take {
        let s = Float([3, 6, 12, 24][h]), d = (0.040 + 0.012 * s)
        var t = Take(0.35 + d * 2.6 + (h == 3 ? 0.5 : 0), 4700 + h * 10 + v)
        t.ring(0.003, 82 - Float(h) * 8, 0.04 + 0.022 * Float(h), 1.5, bend: 0.7)
        t.burst(0.003, 0.012 + 0.006 * Float(h), 1.0, 120, 900 + 500 * Float(h))
        for i in 0..<Int(4 + 3 * s) {
            let u = i < 3 ? 0.003 + Float(i) * 0.004 : 0.003 + d * powf(t.r.f(), 1.4), k = expf(-u / d * 1.3) * t.r.r(0.2, 0.9),
                f = t.r.r(210, 1500 + 200 * Float(h))
            t.burst(u, t.r.r(0.003, 0.012), k * 0.85, 350, 2800 + 1900 * Float(h))
            t.ring(u, f, t.r.r(0.010, 0.035), k * 0.35)
            t.ring(u, f * t.r.r(2.1, 2.9), 0.010, k * 0.18)
        }
        if h < 2 { for _ in 0..<(3 + h * 2) { t.burst(0.004 + t.r.f() * 0.06, 0.0016, t.r.r(0.3, 0.9), 1100, 6500) } } else { t.press(1.8) }
        return t
    }
    static func shards(_ v: Int) -> Take {
        var t = Take(1.1, 4800 + v)
        t.burst(0.002, 0.02, 0.9, 2500, 14000)
        for _ in 0..<(70 + t.r.i(40)) {
            let u = 0.004 + 0.62 * powf(t.r.f(), 1.8), f = t.r.r(2900, 9500)
            t.ring(u, f, t.r.r(0.003, 0.018), t.r.r(0.05, 0.4) * expf(-u * 2))
        }
        return t
    }
    static func debris(_ v: Int) -> Take {
        var t = Take(1.4, 4900 + v)
        var u: Float = 0.01
        for _ in 0..<(7 + t.r.i(6)) {
            u += t.r.r(0.02, 0.18)
            let k = expf(-u * 1.6) * t.r.r(0.3, 1), f = t.r.r(480, 2600)
            for m in [Float(1), 1.47, 2.09, 2.83, 3.91] {
                t.ring(u, f * m * t.r.r(0.95, 1.05), t.r.r(0.004, 0.016) / m.squareRoot(), k * t.r.r(0.1, 0.34))
            }
            t.burst(u, 0.003, k * 0.9, 700, 7000)
            t.burst(u, 0.012, k * 0.35, 400, 3000)
        }
        return t
    }
    static func scrape(_ v: Int) -> Take {
        var t = Take(0.9, 5000 + v)
        let d = t.r.r(0.45, 0.8)
        var a = Take.Filter(1100, 2, 44100), b = Take.Filter(2700, 3, 44100), c = Take.Filter(430, 2, 44100), w = Wander(),
            n = Noise(s: UInt32(v + 3))
        t.add(0.002, d) { u, r in
            let x = r.r(-1, 1) * (0.45 + 0.55 * abs(w.go(&n, 60, 1 / 44100)))
            return (a.band(x) + b.band(x) * 0.8 + c.band(x) * 0.9) * min(1, u * 80) * powf(1 - u / d, 0.6)
        }
        return t
    }
    static func crunch(_ v: Int) -> Take {
        var t = Take(0.6, 5100 + v)
        for _ in 0..<40 {
            let u = 0.002 + 0.28 * powf(t.r.f(), 2)
            t.burst(u, t.r.r(0.001, 0.006), t.r.r(0.1, 0.8) * expf(-u * 6), 500, 7500)
        }
        t.ring(0.002, 70, 0.05, 0.9)
        return t
    }
    static func body(_ v: Int) -> Take {
        var t = Take(0.35, 5200 + v)
        t.ring(0.002, 74, 0.035, 1.4, bend: 0.5)
        t.burst(0.002, 0.020, 0.55, 120, 1100)
        t.burst(0.020, 0.03, 0.18, 500, 3200, attack: 0.01)
        return t
    }
    static func punch(_ v: Int) -> Take {
        var t = Take(0.22, 5300 + v)
        t.ring(0.002, t.r.r(105, 135), 0.022, 1.1, bend: 0.8)
        t.burst(0.002, 0.007, 0.8, 260, 2400)
        t.burst(0.004, 0.015, 0.2, 900, 5000)
        return t
    }
    static func whoosh(_ v: Int) -> Take {
        var t = Take(0.30, 5400 + v)
        let d = t.r.r(0.20, 0.28)
        var f = Take.Filter(700, 1.1, 44100)
        t.add(0, d) { u, r in
            let x = u / d
            f.tune(500 + 1500 * sinf(.pi * x), 1.1, 44100)
            return f.band(r.r(-1, 1)) * powf(sinf(.pi * x), 1.6)
        }
        return t
    }
    /// what stands about: 0 iron table, 1 cane chair, 2 bin, 3 parasol, 4 flower pot, 5 planter, 6 crates, 7 cardboard, 8 bin with a bag; down: when it lands again
    static func prop(_ k: Int, _ v: Int, _ down: Bool) -> Take {
        var t = Take([Float(0.7), 0.4, 0.6, 0.6, 0.6, 0.6, 0.45, 0.3, 0.5][k], 5500 + k * 10 + v + (down ? 5 : 0))
        var u: Float = 0.002, a: Float = down ? 0.7 : 1
        let z = t.r.r(0.92, 1.08)
        for _ in 0..<(down ? 2 + t.r.i(2) : 1 + t.r.i(2)) {
            switch k {
            case 0:
                for (f, d, g) in [
                    (Float(265), Float(0.09), Float(0.9)), (590, 0.10, 0.8), (1130, 0.075, 0.6), (1890, 0.05, 0.4), (3240, 0.03, 0.25)
                ] { t.ring(u, f * z, d, g * a * t.r.r(0.5, 1.2)) }
                t.burst(u, 0.004, a, 500, 7000)
            case 1:
                for (f, d) in [(Float(340), Float(0.016)), (720, 0.012), (1420, 0.008)] { t.ring(u, f * z * t.r.r(0.95, 1.05), d, a * 0.8) }
                t.burst(u, 0.004, a * 0.8, 500, 4500)
            case 2, 8:
                t.ring(u, 118 * z, 0.045, a)
                for (f, d) in [(Float(245), Float(0.05)), (470, 0.035), (980, 0.02)] { t.ring(u, f * z, d, a * (k == 2 ? 0.7 : 0.35)) }
                t.burst(u, 0.012, a * 0.7, 200, k == 2 ? 4500 : 2200)
                if k == 8 { for _ in 0..<14 { t.burst(u + t.r.f() * 0.16, 0.002, t.r.r(0.05, 0.35), 1800, 8000) } }
            case 3:
                t.ring(u, 210 * z, 0.03, a * 0.7)
                t.ring(u, 640 * z, 0.014, a * 0.5)
                t.burst(u + 0.01, 0.06, a * 0.45, 300, 3000, attack: 0.02)
                t.burst(u, 0.005, a * 0.4, 400, 3500)
            case 4, 5:
                for (f, d) in [(Float(520), Float(0.018)), (1180, 0.014), (2350, 0.010)] {
                    t.ring(u, f * z * (k == 5 ? 0.6 : 1), d, a * 0.7)
                }
                t.burst(u, 0.006, a, 400, 6000)
                for _ in 0..<(k == 4 ? 16 : 8) {
                    let q = u + 0.01 + t.r.f() * 0.16
                    t.burst(q, 0.0014, t.r.r(0.1, 0.5) * a, 1500, 9000)
                    t.ring(q, t.r.r(1400, 4200), 0.006, 0.12 * a)
                }
                t.ring(u, 95, 0.03, a * (k == 5 ? 1.2 : 0.5))
            case 6:
                for (f, d) in [(Float(190), Float(0.025)), (430, 0.018), (870, 0.012), (1650, 0.007)] {
                    t.ring(u, f * z * t.r.r(0.94, 1.06), d, a * 0.8)
                }
                t.burst(u, 0.005, a * 0.9, 350, 4200)
            default:
                t.ring(u, 132 * z, 0.018, a)
                t.burst(u, 0.014, a * 0.6, 180, 1500)
            }
            u += t.r.r(0.06, 0.16)
            a *= 0.55
        }
        return t
    }
    static func shot(_ v: Int) -> Take {
        var t = Take(0.6, 5700 + v)
        t.add(0.001, 0.0022) { u, _ in (1 - u / 0.0008) * expf(-u / 0.0006) * 2.2 }
        t.burst(0.001, 0.007, 1.6, 500, 15000, attack: 0.0002)
        t.burst(0.003, 0.05, 0.35, 180, 2600)
        t.ring(0.001, 128, 0.018, 1.0, bend: 1)
        return t
    }
    /// the hammer falls on nothing: two small pieces of steel, no spring of a menu
    static func empty(_ v: Int) -> Take {
        var t = Take(0.12, 5750 + v)
        for (u, k) in [(Float(0.002), Float(0.5)), (0.021 + 0.003 * Float(v), 1)] {
            t.burst(u, 0.0010, k, 1600, 11000)
            for (f, d) in [(Float(2380), Float(0.007)), (3910, 0.005), (5640, 0.003)] { t.ring(u, f * t.r.r(0.97, 1.03), d, k * 0.45) }
            t.ring(u, 510, 0.006, k * 0.5)
        }
        return t
    }
    /// a bullet hits: 0 stone and plaster, 1 glass, 2 sheet metal, 3 earth or wood
    static func impact(_ k: Int, _ v: Int) -> Take {
        var t = Take([Float(0.5), 0.7, 0.45, 0.2][k], 5760 + k * 10 + v)
        switch k {
        case 0:
            t.burst(0.002, 0.0016, 1.6, 900, 13000)
            t.ring(0.002, 420 * t.r.r(0.9, 1.1), 0.007, 0.7)
            for _ in 0..<16 { t.burst(0.012 + 0.34 * powf(t.r.f(), 1.7), t.r.r(0.0008, 0.003), t.r.r(0.04, 0.28), 1200, 8000) }
            t.burst(0.004, 0.05, 0.10, 500, 4000, attack: 0.01)
        case 1:
            t.burst(0.002, 0.0012, 1.4, 2500, 15000)
            for _ in 0..<34 {
                let u = 0.003 + 0.45 * powf(t.r.f(), 2)
                t.ring(u, t.r.r(2800, 9800), t.r.r(0.003, 0.02), t.r.r(0.05, 0.35) * expf(-u * 3))
            }
        case 2:
            t.burst(0.002, 0.0012, 1.3, 1200, 12000)
            for (f, d, a) in [
                (Float(610), Float(0.035), Float(0.6)), (1370, 0.030, 0.5), (2240, 0.022, 0.4), (3680, 0.014, 0.3), (160, 0.03, 0.8)
            ] { t.ring(0.002, f * t.r.r(0.93, 1.07), d, a) }
        default:
            t.ring(0.002, 140, 0.016, 1.2, bend: 0.8)
            t.burst(0.002, 0.008, 0.9, 200, 1900)
            t.burst(0.006, 0.03, 0.12, 700, 3500, attack: 0.008)
        }
        return t
    }

    // MARK: what goes round
    /// Many small events in a ring: whatever runs over the end goes on at the beginning.
    private static func around(_ secs: Float, _ seed: Int, sr: Float = 22050, _ make: (inout Take) -> Void) -> Take {
        var long = Take(secs * 1.5, seed, sr: sr)
        make(&long)
        var t = Take(secs, seed, sr: sr)
        for i in long.a.indices { t.a[i % t.a.count] += long.a[i] }
        return t
    }
    /// 0 a jet that falls into a basin, 1 a whole fountain with its bowls
    static func water(_ k: Int) -> Take {
        around(4.6 + Float(k) * 0.9, 5900 + k) { t in
            let d = t.secs / 1.5
            for _ in 0..<Int(d * (k == 0 ? 90 : 210)) {
                let u = t.r.f() * d, f = t.r.r(420, 3400) * (k == 0 ? 1 : 0.8)
                t.ring(u, f, t.r.r(0.002, 0.012), t.r.r(0.05, 0.4) * powf(700 / f, 0.35), bend: -t.r.r(0.05, 0.3), attack: 0.0015)
            }
            for _ in 0..<Int(d * 26) {
                t.burst(
                    t.r.f() * d, t.r.r(0.02, 0.09), t.r.r(0.05, k == 0 ? 0.13 : 0.22), t.r.r(300, 1200), t.r.r(2500, 9000), attack: 0.02)
            }
        }
    }
    static func fire() -> Take {
        around(5.2, 5910) { t in
            let d = t.secs / 1.5
            for _ in 0..<Int(d * 15) {
                let u = t.r.f() * d
                t.burst(u, t.r.r(0.0008, 0.006), t.r.r(0.05, 1) * t.r.f(), 900, 9000)
                if t.r.chance(0.3) { t.ring(u, t.r.r(500, 2600), 0.005, 0.2) }
            }
            for _ in 0..<Int(d * 11) { t.burst(t.r.f() * d, t.r.r(0.06, 0.2), t.r.r(0.12, 0.34), 60, t.r.r(300, 900), attack: 0.06) }
        }
    }
    /// the siren of a parked car: six rising calls, then the same again
    static func alarm() -> Take {
        var t = Take(2.4, 5920, sr: 22050), a: Float = 0
        t.add(0, 2.4) { u, _ in
            let x = u / 0.4 - floorf(u / 0.4)
            a += (1050 + 1650 * x) / 22050
            a -= floorf(a)
            return (tanhf(sinf(2 * .pi * a) * 2.2) + 0.25 * sinf(4 * .pi * a)) * min(1, x * 40) * min(1, (1 - x) * 14)
        }
        return t
    }
    /// thirty pawls a second; the speed of the wheel sets how fast it is played
    static func freewheel() -> Take {
        around(1.5, 5930, sr: 44100) { t in
            for i in 0..<45 {
                let u = Float(i) / 30 + t.r.r(0, 0.0015), k = t.r.r(0.7, 1) * (i % 3 == 0 ? 1.15 : 1)
                t.burst(u, 0.0006, k * 0.8, 2500, 11000)
                t.ring(u, 3150, 0.0022, k * 0.5)
                t.ring(u, 5400, 0.0014, k * 0.3)
            }
        }
    }
    static func boom(_ v: Int) -> Take {
        var t = Take(3.4, 5800 + v, sr: 22050)
        t.ring(0.003, 39, 0.34, 1.5, bend: 1.2)
        t.ring(0.003, 66, 0.16, 0.9, bend: 0.8)
        t.burst(0.003, 0.05, 1.8, 60, 5000)
        var f = Take.Filter(900, 0.6, 22050)
        t.add(0.003, 3.2) { u, r in
            f.tune(120 + 2600 * expf(-u * 3.4), 0.6, 22050)
            return f.low(r.r(-1, 1)) * expf(-u * 1.7) * 1.7
        }
        for _ in 0..<26 {
            let u = 0.35 + 2.1 * t.r.f()
            t.burst(u, t.r.r(0.003, 0.02), t.r.r(0.04, 0.22), 400, 6000)
            t.ring(u, t.r.r(300, 1900), 0.02, 0.06)
        }
        t.press(2.4)
        return t
    }
}

/// People heard but not understood: a throat, a mouth that glides between French-sounding vowels, and consonants made of noise and small silences. No words.
enum Voices {
    static let speakers = 9
    /// first three resonances of i e è a o-open o ou u eu an in on
    private static let vow: [(Float, Float, Float, Float)] = [
        (285, 2250, 3050, 0), (390, 2080, 2650, 0), (540, 1860, 2520, 0), (730, 1330, 2500, 0), (560, 1040, 2420, 0), (400, 800, 2350, 0),
        (305, 770, 2300, 0), (285, 1820, 2180, 0), (400, 1450, 2320, 0), (620, 1000, 2550, 1), (600, 1480, 2500, 1), (430, 820, 2450, 1)
    ]
    private struct Reso {
        var y1: Float = 0, y2: Float = 0
        mutating func go(_ x: Float, _ f: Float, _ bw: Float, _ sr: Float) -> Float {
            let r = expf(-.pi * bw / sr), b = 2 * r * cosf(2 * .pi * f / sr), c = -r * r, a = 1 - b - c
            let y = a * x + b * y1 + c * y2
            y2 = y1
            y1 = y
            return y
        }
    }
    static func phrase(_ v: Int, woman: Bool) -> Take {
        speak(
            7000 + v * 2 + (woman ? 1 : 0), woman, syl: 3 + (v * 7 + v / speakers * 3) % 10, pitch: 1,
            force: 0.30 + 0.4 * Float((v / speakers + v) % 4) / 3, speaker: v % speakers)
    }
    /// a cry: few syllables, high and pressed
    static func shout(_ v: Int, woman: Bool) -> Take {
        speak(7400 + v * 2 + (woman ? 1 : 0), woman, syl: 1 + v % 2, pitch: 2.05, force: 1, speaker: v % 4, long: 1.9)
    }
    static func laugh(_ v: Int, woman: Bool) -> Take {
        speak(7600 + v * 2 + (woman ? 1 : 0), woman, syl: 5 + v % 4, pitch: 1.5, force: 0.5, speaker: v % 4, ha: true)
    }
    private static func speak(
        _ seed: Int, _ woman: Bool, syl: Int, pitch: Float, force: Float, speaker: Int, long: Float = 1, ha: Bool = false
    ) -> Take {
        let sr: Float = 22050
        var t = Take(Float(syl) * 0.29 * long + 0.35, seed, sr: sr), r = RNG(UInt64(seed) * 91 + 5),
            id = RNG(UInt64(speaker * 2 + (woman ? 1 : 0)) + 400)
        let own = Float((speaker * 4) % speakers) / Float(speakers - 1),
            base = (woman ? 168 + 74 * own : 88 + 62 * own) * id.r(0.97, 1.03) * pitch,
            tract = (woman ? id.r(1.09, 1.22) : id.r(0.93, 1.06)), breath = id.r(0.02, 0.11) * (ha ? 2.5 : 1), rate = id.r(0.84, 1.18)
        var u: Float = 0.02, F = (Float(500), Float(1500), Float(2500)), ph: Float = 0, nas: Float = 0, tilt: Float = 0, w = Wander(),
            nn = Noise(s: UInt32(seed) | 1), r1 = Reso(), r2 = Reso(), r3 = Reso(), r4 = Reso(), rn = Reso(), prev: Float = 0,
            amp: Float = 0
        let end = Float(syl) * 0.20
        for k in 0..<syl {
            let last = k == syl - 1, group = k % 4 == 3, z = vow[ha ? 3 : r.i(vow.count)],
                d = (ha ? r.r(0.075, 0.10) : r.r(0.075, 0.150)) * rate * long * (last ? 1.7 : (group ? 1.35 : 1)), kind = ha ? 9 : r.i(10)
            // consonant in front
            if kind < 2 {
                let f: Float = [5200, 3100][kind], c: Float = r.r(0.055, 0.095)
                var q = Take.Filter(f * (woman ? 1.1 : 1), 0.9, sr)
                t.add(u, c) { x, g in q.band(g.r(-1, 1)) * sinf(.pi * x / c) * 0.17 * (0.6 + force) }
                u += c * 0.85
            } else if kind < 6 {
                let c = r.r(0.028, 0.052)
                u += c
                t.burst(u, 0.004, 0.10 + 0.10 * force, 900, [2200, 5200, 3600, 1500][kind - 2])
                u += 0.006
            } else if kind == 9 && ha {
                var q = Take.Filter(1500, 0.6, sr)
                t.add(u, 0.07) { x, g in q.band(g.r(-1, 1)) * sinf(.pi * x / 0.07) * 0.16 }
                u += 0.075
            }
            let f1 = z.0 * tract, f2 = z.1 * tract, f3 = z.2 * tract, soft: Float = kind >= 6 ? 0.030 : 0.012,
                p0 =
                    base
                    * (ha
                        ? 1.15 - 0.45 * Float(k) / Float(syl)
                        : (1 + 0.16 * sinf(Float(k) * 1.9 + Float(seed % 7)) + (group && !last ? 0.20 : 0) - 0.18 * u / max(end, 0.3))),
                p1 = p0 * (last ? (seed % 3 == 0 ? 1.28 : 0.76) : r.r(0.94, 1.08)), lv = (0.55 + 0.45 * r.f()) * (last ? 0.8 : 1)
            t.add(u, d + 0.035) { x, g in
                let m = min(1, x * 28 / (1 + soft * 20))
                F.0 += (f1 - F.0) * 0.0045 * (0.4 + m)
                F.1 += (f2 - F.1) * 0.0040 * (0.4 + m)
                F.2 += (f3 - F.2) * 0.0040
                nas += (z.3 - nas) * 0.004
                let hz = mix(p0, p1, min(1, x / d)) * (1 + 0.012 * w.go(&nn, 14, 1 / sr) + 0.012 * sinf(x * 33))
                ph += hz / sr * (1 + g.r(-0.01, 0.01))
                if ph >= 1 { ph -= 1 }
                let e = min(1, x / soft) * (x > d - 0.02 ? max(0, (d + 0.035 - x) / 0.055) : 1)
                amp += (e * lv - amp) * 0.02
                // flow through the vocal folds: opens slowly, shuts fast; the harder the voice, the harder it shuts
                let oq: Float = 0.68 - 0.18 * force,
                    fl =
                        ph < oq * 0.68
                        ? 0.5 - 0.5 * cosf(.pi * ph / (oq * 0.68)) : (ph < oq ? cosf(.pi / 2 * (ph - oq * 0.68) / (oq * 0.32)) : 0),
                    df = fl - prev
                prev = fl
                tilt += (df - tilt) * (0.30 + 0.5 * force)
                let src = (tilt * 9 + g.r(-1, 1) * breath * (0.35 + fl)) * amp
                let a = r1.go(src, F.0 * (1 + 0.03 * fl), 70 + 60 * nas, sr), b = r2.go(a, F.1, 95 + 60 * nas, sr),
                    c = r3.go(b, F.2, 150, sr), q = r4.go(c, 3500 * tract, 260, sr)
                let y = q + rn.go(src, 260, 90, sr) * nas * 0.8
                return y * 1.4
            }
            u += d + (ha ? r.r(0.05, 0.08) : (group && !last ? r.r(0.05, 0.16) : 0.012))
        }
        // the mouth sends less of the low tones outwards
        let n = min(t.a.count, Int((u + 0.05) * sr))
        t.a = Array(t.a[0..<n])
        t.cut(high: 130)
        var h = Take.Filter(1150, 0.6, sr)
        for i in t.a.indices { t.a[i] += h.high(t.a[i]) * 3.2 }
        return t
    }
}

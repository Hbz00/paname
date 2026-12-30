import Foundation
import simd
import os

// Everything in this file runs on the audio thread. No memory is asked for, nothing waits, no objects are touched:
// all state lies in raw memory laid out before the first sample. Work is done in pieces of at most 128 samples.

typealias Buf = UnsafeMutablePointer<Float>
let SR: Float = 44100
func buf(_ n: Int) -> Buf {
    let p = Buf.allocate(capacity: n)
    p.initialize(repeating: 0, count: n)
    return p
}
/// decibels to a factor
@inline(__always) func db(_ x: Float) -> Float { expf(x * 0.115129255) }
/// Level table of the game: how loud something is in dB(A) at one metre. 70 dB(A) at the ear come out at -23 LUFS; every sound maker below gives 0 LUFS at a factor of 1.
@inline(__always) func loud(_ dBA: Float) -> Float { db(dBA - 93) }
/// very loud things are pressed together, as ears do, so that a crash does not need a hundred times the room of a voice
@inline(__always) func pressed(_ dBA: Float) -> Float { loud(dBA < 82 ? dBA : 82 + (dBA - 82) * 0.55) }

// MARK: what the game hands over

/// which slider of the settings a sound belongs to
enum Group: Int32 { case surroundings, vehicles, voices }
/// a placed source that goes on sounding: a vehicle, a tree in the wind, rain on an awning, the voices from inside a café, a fountain
struct Emitter {
    /// loop: a sound of the bank that goes round; reel: a long recording from the disk
    enum Kind: Int32 { case car, leaves, drum, roof, crown, gutter, river, siren, murmur, loop, reel }
    var id: Int32 = 0, kind = Kind.car, own = false, p = V2(0, 0), v = V2(0, 0)
    // gain: factor at one metre (cars know their own levels and take 1, less where they fade out of hearing); occ: 0 in sight ... 1 behind houses
    var gain: Float = 1, occ: Float = 0
    var motor: Int32 = 0, rpm: Float = 0, load: Float = 0, speed: Float = 0, wet: Float = 0, stone: Float = 0, skid: Float = 0,
        horn: Float = 0, tone: Float = 580, move: Float = 0
    /// For loop and reel. key: `Bank.key` of the sound, or number of the reel; pace: how fast a loop is played; wide: 0 sounds from one spot, 1 from all round, turned with the world;
    /// dull: what lies above is lost on the way, as behind a shop window
    var key: Int32 = -1, group = Group.surroundings, pace: Float = 1, wide: Float = 0, dull: Float = 20000
    /// where the sound lies in memory; filled in by `Mixer.commit`
    var clip: UnsafePointer<Int16>? = nil, from: Int32 = 0, to: Int32 = 0, full: Float = 1, ring: Int32 = -1, play: Int32 = 0
}
/// A long recording that belongs to no place: the hum of the town, rain, radio, music. level: how loud, 1 = 0 LUFS; turn: another number starts it again.
struct Feed {
    var reel: Int32 = -1, turn: Int32 = 0, whole = false, level: Float = 0
    /// filled in by `Mixer.commit`
    var ring: Int32 = -1, play: Int32 = 0, full: Float = 1, bar: Int32 = 0
}
/// One row of feeds: two for the town (from one place to the next), rain, radio, two pieces of music with four layers each, two short pieces.
struct Feeds {
    static let town = 0, rain = 2, radio = 3, songs = 4, stings = 12, count = 14
    private var all = (
        Feed(), Feed(), Feed(), Feed(), Feed(), Feed(), Feed(), Feed(), Feed(), Feed(), Feed(), Feed(), Feed(), Feed()
    )
    subscript(_ i: Int) -> Feed {
        get { withUnsafeBytes(of: all) { $0.load(fromByteOffset: i * MemoryLayout<Feed>.stride, as: Feed.self) } }
        set { withUnsafeMutableBytes(of: &all) { $0.storeBytes(of: newValue, toByteOffset: i * MemoryLayout<Feed>.stride, as: Feed.self) } }
    }
}
/// What the slow hand on the volume does. town: it follows the place, and leaves a quiet one quiet; action: it holds still, so that a shot is a shot; story: it lets go, a scene sounds the same everywhere
enum Mood: Int32 { case town, action, story }
/// These gains travel with the street through the mixer's existing lock.
struct Volume {
    var total: Float, surroundings: Float, vehicles: Float, voices: Float, music: Float, interface: Float
    init(_ s: Settings = Settings()) {
        total = Float(s.total) / 10
        surroundings = Float(s.surroundings) / 10
        vehicles = Float(s.vehicles) / 10
        voices = Float(s.voices) / 10
        music = Float(s.music) / 10
        interface = Float(s.interface) / 10
    }
    func gain(_ e: Emitter) -> Float {
        if e.kind != .loop && e.kind != .reel { return gain(e.kind) }
        return e.group == .vehicles ? vehicles : (e.group == .voices ? voices : surroundings)
    }
    func gain(_ kind: Emitter.Kind) -> Float {
        switch kind {
        case .car, .siren: return vehicles
        case .murmur: return voices
        default: return surroundings
        }
    }
    func gain(_ sound: Snd) -> Float {
        switch sound {
        case .step, .walk, .run, .splash, .scuff, .cloth, .land, .man, .woman, .laugh, .shout, .murmur, .gasp, .scream, .pain, .effort,
            .breath, .order:
            return voices
        case .airbrake, .busdoor, .thump, .squeal, .horn, .door, .starter, .tick, .tock, .kerb, .hole, .crash, .shards, .debris,
            .scrape, .crunch, .body, .prop, .alarm, .fire, .freewheel, .bikebell, .bikebrake, .cooling:
            return vehicles
        case .signal: return interface
        default: return surroundings
        }
    }
}

/// one short sound out of the bank
struct Hit {
    var clip: UnsafePointer<Int16>? = nil, n: Int32 = 0, rate: Float = 1, gain: Float = 0
    var placed = false, p = V2(0, 0), occ: Float = 0, dull: Float = 20000, echo: Float = 0.3, wall: Float = 0, cls: Int32 = 3,
        wait: Float = 0
    /// `gain` without the scale of the stored numbers: how loud it is at one metre, 1 = 0 LUFS. Everything that compares loudness uses this one.
    var level: Float = 0
    /// where it is going; near life (steps, voices, cups, birds) stands out of the traffic; a short loud sound never moves the volume of the whole town
    var v = V2(0, 0), life = false, brief = false
    /// samples of the recording before the strike: it begins that much earlier, so that the strike comes when it should
    var lead: Int32 = 0
    /// a shot or an explosion: for a second the far town is hardly heard, and comes back slowly
    var stun = false
    var event: Bool { cls <= 2 || brief }
}
/// How the street is balanced, after the levels of real things: what is close and alive comes forward, what is far and mechanical steps back, as attention does it.
enum Balance {
    /// people, tables and birds: decibels more within eight metres, none from 24 on
    static let lift: Float = 9
    /// vehicles further than this lose more than distance alone takes: rows of parked cars, trees and people stand between
    static let clear: Float = 12, thin: Float = 0.9
    /// a vehicle close by is pressed together above this level at the ear
    static let press: Float = 58, ratio: Float = 0.45
    /// how far the town steps back while someone close can be heard
    static let step: Float = 6
    @inline(__always) static func far(_ d: Float) -> Float { d < clear ? 1 : powf(clear / d, thin) }
    @inline(__always) static func near(_ d: Float) -> Float {
        let x = max(0, min(1, (24 - d) / 16))
        return x * x * (3 - 2 * x)
    }
}
/// the room round the ear: echo time, how much of it, how fast the high tones go, and the four walls (left, right, front, back) in metres
struct Room { var rt: Float = 1.4, level: Float = 0, damp: Float = 0.45, wall = SIMD4<Float>(20, 20, 60, 60) }
struct Frame {
    var ear = V2(0, 0), vel = V2(0, 0), yaw: Float = 0, room = Room()
    // hum of the city from north, east, south, west (factors) and how far away it is
    var bed = SIMD4<Float>(0, 0, 0, 0), far = SIMD4<Float>(0.5, 0.5, 0.5, 0.5), wind: Float = 0
    var rain: Float = 0, drops: Float = 0, dropGain: Float = 0, dropHard: Float = 0
    var cabin: Float = 0, rush: Float = 0, boom: Float = 0, pause = false, radio: Float = 0, station: Int32 = 0, slots: Int32 = 0,
        hits: Int32 = 0, still = false
    /// 1 on foot in the street, 0 in a car: how much attention goes to what is close
    var focus: Float = 0
    var mood = Mood.town
    /// long recordings, and which of the two pieces of music leads (-1: none)
    var feeds = Feeds(), front: Int32 = -1
}

// MARK: building blocks

struct Noise {
    var s: UInt32 = 77, p = SIMD4<Float>(repeating: 0)
    init(s: UInt32) { self.s = s }
    /// noise with the same strength in every octave, as streets, wind and water have it
    @inline(__always) mutating func pink() -> Float {
        let w = f()
        p = p * SIMD4(0.99765, 0.963, 0.57, 0) + w * SIMD4(0.0990460, 0.2965164, 1.0526913, 0.1848)
        return p.sum() * 0.42
    }
    @inline(__always) mutating func f() -> Float {
        s ^= s << 13
        s ^= s >> 17
        s ^= s << 5
        return Float(Int32(bitPattern: s)) * (1 / 2147483648)
    }
    @inline(__always) mutating func u() -> Float { f() * 0.5 + 0.5 }
}
/// state-variable filter: stays calm when its frequency moves
struct SVF {
    var a: Float = 0, b: Float = 0, g: Float = 0.1, k: Float = 1, h: Float = 0.9
    @inline(__always) mutating func set(_ f: Float, _ q: Float) {
        g = tanf(.pi * min(max(f, 5), 19000) / SR)
        k = 1 / q
        h = 1 / (1 + g * (g + k))
    }
    @inline(__always) mutating func low(_ x: Float) -> Float {
        let v3 = x - b, v1 = h * (a + g * v3), v2 = b + g * v1
        a = 2 * v1 - a
        b = 2 * v2 - b
        return v2
    }
    /// peak of 1 at its frequency, whatever the sharpness
    @inline(__always) mutating func band(_ x: Float) -> Float {
        let v3 = x - b, v1 = h * (a + g * v3), v2 = b + g * v1
        a = 2 * v1 - a
        b = 2 * v2 - b
        return v1 * k
    }
    @inline(__always) mutating func high(_ x: Float) -> Float {
        let v3 = x - b, v1 = h * (a + g * v3), v2 = b + g * v1
        a = 2 * v1 - a
        b = 2 * v2 - b
        return x - k * v1 - v2
    }
}
@inline(__always) func pole(_ f: Float) -> Float { 1 - expf(-2 * .pi * min(f, 20000) / SR) }
/// between the samples of a recording that goes round, as smooth as its neighbours allow
@inline(__always) func cubic(_ p: UnsafePointer<Int16>, _ x: Double, _ from: Int, _ to: Int) -> Float {
    let i = Int(x), t = Float(x - Double(i)), n = to - from
    @inline(__always) func at(_ k: Int) -> Float { Float(p[k < from ? k + n : (k >= to ? k - n : k)]) }
    let y0 = at(i - 1), y1 = at(i), y2 = at(i + 1), y3 = at(i + 2)
    let c1 = 0.5 * (y2 - y0), c2 = y0 - 2.5 * y1 + 2 * y2 - 0.5 * y3, c3 = 0.5 * (y3 - y0) + 1.5 * (y1 - y2)
    return ((c3 * t + c2) * t + c1) * t + y1
}
/// a value that wanders slowly between about -1 and 1
struct Wander {
    var v: Float = 0, t: Float = 0
    @inline(__always) mutating func go(_ n: inout Noise, _ rate: Float, _ dt: Float) -> Float {
        if n.u() < rate * dt { t = n.f() }
        v += (t - v) * min(1, rate * 1.6 * dt)
        return v
    }
}
/// polynomial sine of a phase in turns: cheap enough to use in rows
@inline(__always) func wave(_ p: Float) -> Float {
    let x = (p - floorf(p)) * 2 - 1, y = 4 * x * (1 - abs(x))
    return -(0.225 * (y * abs(y) - y) + y)
}

// MARK: engines

/// what makes one engine different from another
struct Motor {
    var cyl: Int32, uneven: Float, pipe: Float, muff: Float, open: Float, f1: Float, g1: Float, f2: Float, g2: Float, knock: Float,
        valve: Float, air: Float, rasp: Float, roar: Float
    /// level at one metre: at idle, for 6000 turns more, for full load
    var l0: Float, lr: Float, ll: Float
    /// 0 hatchback, 1 saloon, 2 sport, 3 van, 4 taxi, 5 police, 6 bus, 7 scooter; 8 electric car and 9 electric bus have no engine of this kind
    static let all: [Motor] = [
        Motor(
            cyl: 4, uneven: 0.030, pipe: 0.0062, muff: 340, open: 2300, f1: 112, g1: 0.55, f2: 262, g2: 0.7, knock: 0.05, valve: 0.62,
            air: 0.40, rasp: 0.30, roar: 0.80, l0: 60, lr: 22, ll: 8),
        Motor(
            cyl: 4, uneven: 0.018, pipe: 0.0081, muff: 260, open: 1700, f1: 84, g1: 0.75, f2: 188, g2: 0.8, knock: 0.10, valve: 0.30,
            air: 0.30, rasp: 0.18, roar: 0.62, l0: 58, lr: 21, ll: 8),
        Motor(
            cyl: 6, uneven: 0.040, pipe: 0.0052, muff: 520, open: 3600, f1: 142, g1: 0.9, f2: 390, g2: 1.2, knock: 0.02, valve: 0.22,
            air: 0.75, rasp: 0.55, roar: 0.40, l0: 66, lr: 23, ll: 9),
        Motor(
            cyl: 4, uneven: 0.022, pipe: 0.0090, muff: 300, open: 1200, f1: 72, g1: 1.0, f2: 156, g2: 1.0, knock: 1.00, valve: 0.55,
            air: 0.30, rasp: 0.10, roar: 0.70, l0: 66, lr: 24, ll: 7),
        Motor(
            cyl: 4, uneven: 0.020, pipe: 0.0074, muff: 280, open: 1500, f1: 92, g1: 0.8, f2: 210, g2: 0.8, knock: 0.42, valve: 0.35,
            air: 0.30, rasp: 0.14, roar: 0.60, l0: 61, lr: 22, ll: 8),
        Motor(
            cyl: 4, uneven: 0.026, pipe: 0.0058, muff: 380, open: 2600, f1: 124, g1: 0.8, f2: 300, g2: 0.9, knock: 0.04, valve: 0.28,
            air: 0.60, rasp: 0.34, roar: 0.60, l0: 62, lr: 23, ll: 9),
        Motor(
            cyl: 6, uneven: 0.012, pipe: 0.0120, muff: 240, open: 900, f1: 56, g1: 1.4, f2: 128, g2: 1.4, knock: 0.70, valve: 0.40,
            air: 0.55, rasp: 0.06, roar: 1.10, l0: 70, lr: 32, ll: 7),
        Motor(
            cyl: 1, uneven: 0.0, pipe: 0.0034, muff: 620, open: 2600, f1: 205, g1: 0.9, f2: 560, g2: 1.0, knock: 0.0, valve: 0.50,
            air: 0.60, rasp: 0.70, roar: 0.55, l0: 64, lr: 16, ll: 8)
    ]
    /// where every engine is measured once by `Mixer.tune`, so that all come out equally loud
    static let rpms: [Float] = [600, 800, 1050, 1400, 1850, 2450, 3250, 4300, 5700, 7500]
}
/// One pulse for every firing, never two alike: gas noise rides on it, it runs up and down the exhaust pipe and through the silencer; valves, belts, intake and the knock of a diesel come on top.
struct Engine {
    var m: Motor, kind = 0, line = buf(1024), trim = buf(6), w = 0, ph: Float = 0, half = false, k = 0, gap: Float = 1, n = Noise(s: 77),
        rpm: Float = 0, load: Float = 0
    var press: Float = 0, body: Float = 0, body2: Float = 0, back: Float = 0, tick: Float = 0, kn: Float = 0, suck: Float = 0,
        fan: Float = 0, slow = Wander(), heave = Wander(), mouth: Float = 0
    var hp = SVF(), muff = SVF(), f1 = SVF(), f2 = SVF(), k1 = SVF(), k2 = SVF(), v1 = SVF(), v2 = SVF(), box = SVF(), roar = SVF(),
        first = true
    init() { m = Motor.all[0] }
    mutating func fit(_ i: Int, _ kinds: UnsafePointer<Motor>, seed: UInt32) {
        kind = i
        m = kinds[i]
        n = Noise(s: seed &* 2654435761 | 1)
        for j in 0..<6 { trim[j] = 1 + n.f() * (0.05 + m.uneven * 3) }
        first = true
        for j in 0..<1024 { line[j] = 0 }
        k1.set(1050 + n.f() * 150, 1.3)
        k2.set(2050 + n.f() * 250, 1.6)
        v1.set(1500 + n.f() * 250, 1.4)
        v2.set(3300 + n.f() * 300, 1.4)
        hp.set(kind == 6 ? 34 : 48, 0.7)
    }
    mutating func block(_ o: Buf, _ c: Int, rpm r1: Float, load l1: Float, gain g0: Float, _ g1: Float) {
        if first {
            first = false
            rpm = r1
            load = l1
        }
        let inv = 1 / Float(c), dr = (r1 - rpm) * inv, dl = (l1 - load) * inv, dg = (g1 - g0) * inv, dt = Float(c) / SR
        var g = g0
        let turn = max(rpm, 300) / 60, tau: Float = 0.0011 + 0.075 / turn / (m.cyl == 1 ? 3 : 1), fall = 1 - expf(-1 / (SR * tau)),
            rise = 1 - expf(-1 / (SR * (0.00055 - 0.00035 * l1)))
        muff.set(m.muff + (m.open * l1 + m.open * 0.18) * min(r1 / 5000, 1.2), 0.75)
        f1.set(m.f1, 1.7)
        f2.set(m.f2 + r1 * 0.012, 1.5)
        box.set(260 + r1 * 0.05, 1.7)
        roar.set(520 + r1 * 0.13, 0.5)
        let wob = 1 + slow.go(&n, 1.6, dt) * (r1 < 1100 ? 0.030 : 0.006), hv = 1 + heave.go(&n, 5, dt) * (r1 < 1100 ? 0.28 : 0.16),
            step = 1 / 120 / SR * Float(m.cyl) * wob, D = min(1000, Int(m.pipe * SR)), hot = (0.30 + 0.70 * l1) * hv,
            mech = m.valve * powf(max(r1, 400) / 2500, 0.8), flow = 0.20 + 0.34 * l1, fanF = r1 / 60 * 13.3 / SR, open = pole(260),
            hum = m.roar * powf(max(r1, 400) / 2500, 0.9) * (0.55 + 0.45 * l1)
        for i in 0..<c {
            rpm += dr
            load += dl
            g += dg
            ph += rpm * step * gap
            if ph >= 1 {
                ph -= 1
                half = false
                k = (k + 1) % Int(m.cyl)
                let s = trim[k] * (1 + n.f() * 0.20) * hot
                press += s
                gap = 1 + n.f() * 0.022 + (trim[(k + 1) % Int(m.cyl)] - trim[k]) * 0.18
                tick += (0.65 + 0.40 * n.f()) * mech
                kn += (0.75 + 0.55 * n.f()) * m.knock * (1.15 - 0.5 * load)
            } else if ph > 0.5 && !half {
                half = true
                tick += (0.35 + 0.30 * n.f()) * mech
                suck += 0.6 + 0.4 * n.f()
            }
            press -= press * fall
            body += (press - body) * rise
            body2 += (body - body2) * rise
            tick -= tick * 0.020
            kn -= kn * 0.0095
            suck -= suck * 0.004
            let z = n.f(), gas = body2 * (1 + z * flow)
            let r = line[(w &- D) & 1023]
            back += (r - back) * 0.42
            let y = gas - back * 0.50
            line[w] = y
            w = (w &+ 1) & 1023
            // the open end of a pipe sends out little of the deepest tones
            let h = hp.high(y)
            mouth += (h - mouth) * open
            let e = h - mouth * 0.90, q = muff.low(e)
            fan += fanF
            if fan > 1 { fan -= 1 }
            var s = (q * 0.62 + f1.band(q) * m.g1 + f2.band(q) * m.g2 + (e - q) * m.rasp * load * 0.5) * 0.62
            s += (k1.band(z * kn) * 1.5 + k2.band(z * kn) * 1.0 + kn * kn * z * 0.03) * 0.60
            s += (v1.band(z * tick) * 0.75 + v2.band(z * tick) * 0.34) * 0.42 + wave(fan) * 0.0028 * mech
            s += roar.band(z) * hum * (0.045 + 0.10 * body2)
            s += box.band(suck * (0.25 + z * 0.75)) * m.air * load * 0.40
            o[i] += s * g
        }
    }
}
/// Motors on batteries: two thin tones that climb with speed, and the soft hum such cars must make when they crawl.
struct Electric {
    var a: Float = 0, b: Float = 0, c: Float = 0, d: Float = 0, n = Noise(s: 5), f = SVF()
    mutating func block(_ o: Buf, _ c0: Int, v: Float, load: Float, gain g: Float) {
        f.set(1900, 0.8)
        let k = 34 * v / SR, hum = v < 0.4 ? 0 : (v < 5.6 ? 1 : max(0, 1 - (v - 5.6) / 2.7)), t1 = min(v / 8, 1) * (0.35 + 0.65 * load),
            up = 1 + v * 0.035
        for i in 0..<c0 {
            a += k
            b += k * 2.91
            c += 311 * up / SR
            d += 466 * up / SR
            if a > 1 { a -= 1 }
            if b > 1 { b -= 1 }
            if c > 1 { c -= 1 }
            if d > 1 { d -= 1 }
            o[i] += (wave(a) * 0.45 * t1 + wave(b) * 0.30 * t1 + (wave(c) * 0.5 + wave(d) * 0.36 + f.band(n.f()) * 0.25) * hum) * g
        }
    }
}
/// Tyres: the wide roar round 1 kHz, the hiss above, the rumble below, the hum of the tread; water and cobbles change all of it.
struct Tyre {
    var a = SVF(), b = SVF(), lo = SVF(), hs = SVF(), st = SVF(), n = Noise(s: 991), g: Float = 0, ph: Float = 0, wh: Float = 0,
        jolt: Float = 0, th: Float = 0, sw = Wander(), dry: Float = 0
    mutating func block(_ o: Buf, _ c: Int, v: Float, wet: Float, stone: Float, gain g1: Float, tread: Float) {
        a.set(760 + v * 11, 0.62)
        b.set(3000 + v * 25, 0.55)
        lo.set(120 + v * 3, 0.6)
        hs.set(5200, 0.5)
        st.set(190, 1.1)
        let inv = 1 / Float(c), dg = (g1 * (1 + sw.go(&n, 5, Float(c) / SR) * 0.16) - g) * inv, hum = v / 0.031 / SR, roll = v / 2.0 / SR,
            cob = v / 0.13 / SR, w = wet * 0.85, s = stone
        for i in 0..<c {
            g += dg
            let x = n.pink()
            ph += hum * (1 + x * 0.22)
            if ph > 1 { ph -= 1 }
            wh += roll
            if wh > 1 { wh -= 1 }
            if s > 0 {
                th += cob * (1 + n.f() * 0.6)
                if th > 1 {
                    th -= 1
                    jolt += 0.6 + 0.5 * n.f()
                }
                jolt -= jolt * 0.006
            }
            let m = a.band(x), hiss = b.band(x)
            dry += (m - dry) * 0.38
            var y =
                dry * (1.0 - 0.25 * w) + hiss * (0.07 + 0.68 * w) + lo.band(x) * 0.95 + wave(ph) * tread * (0.8 + 0.2 * wave(wh)) * (1 - w)
            if w > 0.01 { y += hs.band(n.f()) * w * 0.80 }
            if s > 0 { y = y * (1 + s * (jolt * 1.3 - 0.35)) + st.band(x * 2 + 1) * jolt * s * 1.6 }
            o[i] += y * g
        }
    }
}
/// Rubber that slips and catches.
struct Skid {
    var f = (SVF(), SVF(), SVF()), n = Noise(s: 313), g: Float = 0, grab: Float = 0, t: Float = 0, lp = Wander()
    mutating func block(_ o: Buf, _ c: Int, skid: Float, speed: Float, wet: Float, gain: Float) {
        let b = 640 + 330 * skid + min(speed, 25) * 9 + lp.go(&n, 7, Float(c) / SR) * 70, q: Float = 13 - 9 * wet
        f.0.set(b, q)
        f.1.set(b * 1.53, q)
        f.2.set(b * 2.36, q * 0.7)
        let dg = (gain * skid * (1 - 0.45 * wet) - g) / Float(c)
        for i in 0..<c {
            g += dg
            t -= 1
            if t <= 0 {
                t = SR / (24 + 34 * n.u())
                grab = 0.35 + 0.65 * n.u()
            }
            grab -= grab * 0.0011
            let x = n.f() * (0.35 + grab)
            o[i] += (f.0.band(x) * 2.6 + f.1.band(x) * 1.7 + f.2.band(x) * 0.9 + x * 0.06) * g
        }
    }
}
/// The two notes of a siren through a small horn.
struct Wail {
    var t: Float = 0, p: Float = 0, f: Float = 435, g: Float = 0, h = SVF()
    mutating func block(_ o: Buf, _ c: Int, tone: Float, gain: Float, bend: Float = 1) {
        h.set(1500, 0.7)
        let q = bend / SR, dg = (gain - g) / Float(c)
        for i in 0..<c {
            g += dg
            t += 1 / SR
            if t > 1.1 { t -= 1.1 }
            f += ((t < 0.55 ? 435 : tone) - f) * 0.006
            p += f * q
            if p > 1 { p -= 1 }
            let s = wave(p) + 0.42 * wave(p * 2) + 0.36 * wave(p * 3) + 0.2 * wave(p * 5) + 0.12 * wave(p * 7)
            o[i] += (s * 0.35 + h.band(s) * 0.75) * g
        }
    }
}
/// Leaves in the wind, rain drumming on cloth, metal or a tree, water in a drain, waves against a wall.
struct Rustle {
    var a = SVF(), b = SVF(), m = (SVF(), SVF(), SVF(), SVF()), n = Noise(s: 1), g: Float = 0, e: Float = 0, e2: Float = 0, sh = Wander(),
        sh2 = Wander(), f: Float = 0, p: Float = 0, amp: Float = 0, dec: Float = 0.99
    /// brings all of them to the level table
    static func trim(_ k: Emitter.Kind) -> Float {
        switch k {
        case .leaves: return 1.4
        case .drum: return 4.8
        case .roof: return 7.6
        case .crown: return 2.6
        case .gutter: return 2.9
        default: return 3.6
        }
    }
    mutating func block(_ o: Buf, _ c: Int, _ k: Emitter.Kind, move: Float, gain: Float) {
        let dt = Float(c) / SR, dg = (gain - g) / Float(c)
        switch k {
        case .leaves:
            a.set(2400 + 1500 * move, 0.5)
            b.set(5600, 0.6)
            let q = max(0.12, 0.62 + 0.5 * sh.go(&n, 9, dt) + 0.2 * sh2.go(&n, 30, dt)), d2 = (q - e) / Float(c)
            for i in 0..<c {
                g += dg
                e += d2
                let x = n.pink()
                if n.u() < 0.0012 { e2 = 1 }
                e2 -= e2 * 0.01
                let q = b.band(x)
                o[i] += (a.band(x) + q * 0.8 + q * e2 * 0.9) * e * g
            }
        case .drum:
            m.0.set(172, 2.6)
            m.1.set(318, 2.2)
            a.set(900, 0.5)
            let r = (20 + 260 * move) / SR
            for i in 0..<c {
                g += dg
                let x = n.f()
                if n.u() < r {
                    let s = 0.25 + n.u() * n.u() * 1.6
                    e += s
                }
                e -= e * 0.028
                e2 += (e - e2) * 0.13
                o[i] += (m.0.band(e2 * (0.6 + x)) * 2.6 + m.1.band(e2 * (0.4 + x)) * 2.2 + a.band(e2 * x) * 1.3) * g
            }
        case .roof:
            m.0.set(214, 9)
            m.1.set(396, 11)
            m.2.set(733, 13)
            m.3.set(1340, 12)
            a.set(4200, 0.6)
            let r = (15 + 190 * move) / SR
            for i in 0..<c {
                g += dg
                let x = n.f()
                if n.u() < r { e += 0.2 + n.u() * n.u() * 1.8 }
                e -= e * 0.07
                e2 += (e - e2) * 0.13
                let y = e2 * (0.4 + x * 0.9)
                o[i] += (m.0.band(y) * 5 + m.1.band(y) * 6 + m.2.band(y) * 6 + m.3.band(y) * 5 + a.band(e2 * x) * 1.4) * g
            }
        case .crown:
            a.set(2600, 0.5)
            b.set(5200, 0.8)
            let r = (60 + 500 * move) / SR
            for i in 0..<c {
                g += dg
                let x = n.f()
                if n.u() < r { e += 0.2 + n.u() * n.u() * 1.5 }
                e -= e * 0.022
                e2 += (e - e2) * 0.13
                o[i] += (b.band(e2 * x) * 1.1 + a.band(n.pink()) * 0.55) * g
            }
        case .gutter:
            a.set(700, 0.7)
            b.set(2300, 0.6)
            let r = (6 + 34 * move) / SR
            for i in 0..<c {
                g += dg
                if n.u() < r {
                    f = (480 + 1900 * n.u() * n.u()) / SR
                    amp = 0.35 + 0.65 * n.u()
                    dec = 1 - f * 0.055
                }
                f *= 1.00016
                p += f
                if p > 1 { p -= 1 }
                amp *= dec
                e2 += (amp - e2) * 0.03
                let x = n.pink()
                o[i] += (wave(p) * e2 * 0.9 + a.band(x) * 0.26 + b.band(x) * 0.24) * g
            }
        case .river:
            a.set(260, 0.6)
            b.set(900, 0.6)
            let l0 = 0.4 + 0.6 * abs(sh.go(&n, 0.7, dt)), l1 = 0.15 + 0.9 * max(0, sh2.go(&n, 1.3, dt))
            for i in 0..<c {
                g += dg
                e += (l0 - e) * 0.0004
                e2 += (l1 - e2) * 0.0006
                let x = n.pink()
                o[i] += (a.band(x) * e * 0.9 + b.band(x) * e2 * 0.9) * g
            }
        default: break
        }
    }
}

// MARK: space

/// One moving source in the open: its sound travels (so it shifts in pitch as it passes), reaches both ears at different times and strengths, bounces once off the ground, and goes dull with distance, behind the head and behind houses.
struct Space {
    static let N = 16384
    /// Metres of delay for a distance. The line is 127 m long: beyond 90 m the way grows ever slower and ends at 120. What the pitch loses by that, a siren adds itself (`bend`).
    @inline(__always) static func way(_ d: Float) -> Float { d < 90 ? d : 90 + 30 * (1 - expf((90 - d) / 30)) }
    @inline(__always) static func bend(_ d: Float, _ away: Float) -> Float {
        d < 90 ? 1 : 1 / (1 + max(-60, min(60, away)) * (1 - expf((90 - d) / 30)) / 343)
    }
    var line = buf(Space.N), w = 0, dl: Float = 0, dr: Float = 0, dg: Float = 0, gl: Float = 0, gr: Float = 0, gg: Float = 0, cl: Float = 0,
        cr: Float = 0, a1: Float = 0, a2: Float = 0, b1: Float = 0, b2: Float = 0, gs: Float = 0, first = true, wide: Float = 0
    @inline(__always) func tap(_ d: Float) -> Float {
        let q = Float(w) - d, f = floorf(q), i = Int(f), t = q - f, m = Space.N - 1
        let y0 = line[(i &- 1) & m], y1 = line[i & m], y2 = line[(i &+ 1) & m], y3 = line[(i &+ 2) & m]
        let c1 = 0.5 * (y2 - y0), c2 = y0 - 2.5 * y1 + 2 * y2 - 0.5 * y3, c3 = 0.5 * (y3 - y0) + 1.5 * (y1 - y2)
        return ((c3 * t + c2) * t + c1) * t + y1
    }
    /// how loud something is at distance d: open air up to 25 m, less beyond because house fronts keep sound in the street
    @inline(__always) static func fall(_ d: Float) -> Float { d < 1 ? 1 : (d < 25 ? 1 / d : 0.04 * powf(25 / d, 0.75)) }
    /// delays, strengths and brightness for the two ears; `front` and `side` in metres
    @inline(__always) static func ears(_ side: Float, _ front: Float, _ occ: Float, _ dull: Float) -> (
        d: Float, tl: Float, tr: Float, gl: Float, gr: Float, fl: Float, fr: Float
    ) {
        let d2 = side * side + front * front, d = (d2 + 0.5).squareRoot(),
            s = max(-1, min(1, side / max(d2.squareRoot(), 0.4))) * min(1, d2 * 2), as1 = asinf(s), itd = 0.0875 / 343 * SR * (as1 + s)
        let g = fall(d) * db(-10 * occ), top = min(20000 / (1 + d / 90), dull) * expf(-2.8 * occ) * (front < 0 ? 1 + 0.62 * front / d : 1),
            sh: Float = 0.86
        let l = max(0, s), r = max(0, -s)
        return (d, max(0, itd), max(0, -itd), g * (1 - 0.37 * l), g * (1 - 0.37 * r), top * (1 - sh * l), top * (1 - sh * r))
    }
    mutating func block(
        _ x: Buf, _ L: Buf, _ R: Buf, _ S: Buf, _ c: Int, side: Float, front: Float, gain: Float, occ: Float, send: Float, high: Float,
        floor: Float
    ) {
        let e = Space.ears(side, front, occ, 20000), base = Space.way(e.d) / 343 * SR + 4, tl = base + e.tl, tr = base + e.tr,
            cL = pole(e.fl), cR = pole(e.fr), gL = e.gl * gain, gR = e.gr * gain
        let G = (e.d * e.d + 4 * 1.5 * high).squareRoot(), gG = Space.fall(G) * gain * floor * (1 - occ), tG = Space.way(G) / 343 * SR + 4,
            gS = Space.fall(e.d) * e.d.squareRoot() * gain * send * 0.5 * (1 - 0.35 * occ)
        if first {
            first = false
            dl = tl
            dr = tr
            dg = tG
            gl = gL
            gr = gR
            gg = gG
            cl = cL
            cr = cR
            gs = gS
        }
        let k = 1 / Float(c), ia = (tl - dl) * k, ib = (tr - dr) * k, ie = (tG - dg) * k, jf = (gL - gl) * k, jh = (gR - gr) * k,
            jq = (gG - gg) * k, u = (cL - cl) * k, v = (cR - cr) * k, js = (gS - gs) * k
        for i in 0..<c {
            line[w & (Space.N - 1)] = x[i]
            dl += ia
            dr += ib
            dg += ie
            gl += jf
            gr += jh
            gg += jq
            cl += u
            cr += v
            gs += js
            let gd = tap(dg) * gg, p = tap(dl), q = tap(dr)
            a1 += (p * gl + gd - a1) * cl
            b1 += (q * gr + gd - b1) * cr
            a2 += (a1 - a2) * min(1, cl * 1.35)
            b2 += (b1 - b2) * min(1, cr * 1.35)
            L[i] += a2
            R[i] += b2
            S[i] += p * gs
            w &+= 1
        }
        if w >= 2 * Space.N { w -= Space.N }
    }  // stays small, so that the fraction of a sample keeps its precision
    /// silence for a new source at distance d. Only what is read before its own sound has got that far is wiped, not the whole line.
    mutating func clear(_ d: Float) {
        let n = min(Space.N - 8, Int(Space.way(d) / 343 * SR) + 900), m = Space.N - 1
        w &= m
        w += Space.N
        for i in -4..<n { line[(w &- i) & m] = 0 }
        a1 = 0
        a2 = 0
        b1 = 0
        b2 = 0
        first = true
    }
}
/// The echo of the place: eight delay lines that feed one another, wet only.
struct Hall {
    static let N = 4096
    var b = buf(8 * Hall.N), w = 0, lp = SIMD8<Float>(repeating: 0), gain = SIMD8<Float>(repeating: 0), damp: Float = 0.4,
        n = SIMD8<Int32>(1031, 1327, 1523, 1871, 2053, 2311, 2633, 2999), rt: Float = 0, hp = SVF(), lv: Float = 0, ph: Float = 0
    mutating func set(_ t: Float, _ hf: Float) {
        if abs(t - rt) > 0.004 {
            rt = t
            for i in 0..<8 { gain[i] = powf(10, -3 * Float(n[i]) / SR / t) }
        }
        damp = hf
        hp.set(120, 0.6)
    }
    mutating func block(_ x: Buf, _ L: Buf, _ R: Buf, _ c: Int, _ level: Float) {
        let m = Hall.N - 1, dv = (level - lv) / Float(c)
        ph += Float(c) / SR * 0.31
        if ph > 1 { ph -= 1 }
        let q0 = Int(wave(ph) * 6), n0 = Int(n[0]), n1 = Int(n[1]), n2 = Int(n[2]) + q0, n3 = Int(n[3]), n4 = Int(n[4]),
            n5 = Int(n[5]) - q0, n6 = Int(n[6]), n7 = Int(n[7])
        _ = q0
        let b0 = b, b1 = b + Hall.N, b2 = b + 2 * Hall.N, b3 = b + 3 * Hall.N, b4 = b + 4 * Hall.N, b5 = b + 5 * Hall.N,
            b6 = b + 6 * Hall.N, b7 = b + 7 * Hall.N
        for i in 0..<c {
            lv += dv
            let v = SIMD8<Float>(
                b0[(w &- n0) & m], b1[(w &- n1) & m], b2[(w &- n2) & m], b3[(w &- n3) & m], b4[(w &- n4) & m], b5[(w &- n5) & m],
                b6[(w &- n6) & m], b7[(w &- n7) & m])
            lp += (v - lp) * damp
            let q = lp * gain
            L[i] += (q[0] - q[2] + q[4] - q[6]) * lv
            R[i] += (q[1] - q[3] + q[5] - q[7]) * lv
            let s = q.lowHalf + q.highHalf, d = q.lowHalf - q.highHalf, s2 = SIMD4(s.x + s.z, s.y + s.w, s.x - s.z, s.y - s.w),
                d2 = SIMD4(d.x + d.z, d.y + d.w, d.x - d.z, d.y - d.w)
            let y = hp.high(x[i]) * 0.35, k: Float = 0.35355339
            b0[w & m] = (s2.x + s2.y) * k + y
            b1[w & m] = (s2.x - s2.y) * k + y
            b2[w & m] = (s2.z + s2.w) * k - y
            b3[w & m] = (s2.z - s2.w) * k + y
            b4[w & m] = (d2.x + d2.y) * k + y
            b5[w & m] = (d2.x - d2.y) * k - y
            b6[w & m] = (d2.z + d2.w) * k + y
            b7[w & m] = (d2.z - d2.w) * k - y
            w &+= 1
        }
        if w > 1 << 24 { w -= 1 << 24 }
    }
}
/// The first echoes, one from each wall, each at the time and from the side where the wall really is.
struct Walls {
    static let N = 16384
    var b = buf(Walls.N), w = 0, d = SIMD4<Float>(repeating: 4000), g = SIMD4<Float>(repeating: 0), lp = SIMD4<Float>(repeating: 0),
        first = true
    mutating func block(_ x: Buf, _ L: Buf, _ R: Buf, _ c: Int, _ wall: SIMD4<Float>) {
        let m = Walls.N - 1, t = SIMD4<Float>(repeating: 2 / 343 * SR) * simd_min(wall, SIMD4(repeating: 62))
        var q = SIMD4<Float>(repeating: 0)
        for i in 0..<4 { q[i] = wall[i] > 59 ? 0 : min(0.7 / (2 * max(wall[i], 1)), 0.22) }
        if first {
            first = false
            d = t
            g = q
        }
        let k = 1 / Float(c), sd = simd_clamp((t - d) * k, SIMD4(repeating: -0.02), SIMD4(repeating: 0.02)), sg = (q - g) * k,
            cf = pole(3000)
        for i in 0..<c {
            b[w & m] = x[i]
            d += sd
            g += sg
            var v = SIMD4<Float>(repeating: 0)
            for j in 0..<4 {
                let p = Float(w) - d[j], f = floorf(p), a = b[Int(f) & m]
                v[j] = a + (b[(Int(f) &+ 1) & m] - a) * (p - f)
            }
            lp += (v * g - lp) * cf
            L[i] += lp[0] + lp[1] * 0.45 + (lp[2] + lp[3]) * 0.72
            R[i] += lp[1] + lp[0] * 0.45 + (lp[2] + lp[3]) * 0.72
            w &+= 1
        }
        if w >= 2 * Walls.N { w -= Walls.N }
    }
}

// MARK: voices

struct Voice {
    var id: Int32 = 0, s = Emitter(), p = V2(0, 0), age: Float = 0, fade: Float = 0, live = false, seen = false, jump: Float = 1,
        eng = Engine(), el = Electric(), ty = Tyre(), sk = Skid(), wail = Wail(), ru = Rustle(), sp = Space(), ge: Float = 0,
        motor: Int32 = -1, low = SVF(), occ: Float = 0, heard: Float = 0, at: (Double, Double) = (0, 0)
    // for loop and reel: how fast it runs, how far it has read, and the four ways from both sides of a wide recording to both ears
    var pace: Float = 1, head = Head(), wide = SIMD4<Float>(repeating: 0), dim = SIMD4<Float>(repeating: 0)
    var bodyF = (SVF(), SVF(), SVF())
}
struct Grain {
    var h = Hit(), pos: Double = 0, end: Double = 0, rise: Float = 1, fade: Float = 1, dying = false, live = false, first = true,
        gl: Float = 0, gr: Float = 0,
        tl: Float = 0, tr: Float = 0, cl: Float = 1, cr: Float = 1, a1: Float = 0, a2: Float = 0, b1: Float = 0, b2: Float = 0,
        heard: Float = 0
}

/// a long recording that goes round: the voices of a full café
struct Loop {
    var p: UnsafePointer<Int16>? = nil, n = 0, gain: Float = 0
    @inline(__always) func at(_ x: Double) -> Float {
        let i = Int(x), f = Float(x - Double(i)), a = Float(p![i])
        return (a + (Float(p![i + 1 < n ? i + 1 : 0]) - a) * f) * gain
    }
}

/// Hum of the city from one side: noise in four bands, each of which wanders on its own.
struct Side {
    var n = Noise(s: 1), n2 = Noise(s: 2), e = SVF(), a = SVF(), b = SVF(), c = SVF(), d = SVF(),
        w = (Wander(), Wander(), Wander(), Wander()), g = SIMD4<Float>(repeating: 0), line = buf(64), k = 0, gl: Float = 0, gr: Float = 0,
        sl: Float = 0, sr: Float = 0, tl: Float = 0, tr: Float = 0, cl: Float = 0.5, cr: Float = 0.5, level: Float = 0
}

final class Mixer {
    static let piece = 128, voices = 40, grains = 64, hits = 64, slots = 40
    private let core: UnsafeMutablePointer<Core>
    /// the game writes here, then calls `commit`
    let frame = UnsafeMutablePointer<Frame>.allocate(capacity: 1), slot = UnsafeMutablePointer<Emitter>.allocate(capacity: Mixer.slots),
        hit = UnsafeMutablePointer<Hit>.allocate(capacity: Mixer.hits)
    private let lock = UnsafeMutablePointer<os_unfair_lock>.allocate(capacity: 1)
    /// for tests: mixers that hear the same street and play one group of it
    var twins: [Mixer] = [] { didSet { for m in twins { (m.bank, m.streams, m.follows) = (bank, streams, true) } } }
    private var follows = false
    /// where loops come from
    var bank: Bank?
    /// where long recordings come from; without it none is heard
    var streams: Streams? {
        didSet {
            os_unfair_lock_lock(lock)
            core.pointee.nextRings = streams?.rings
            core.pointee.changed = true
            os_unfair_lock_unlock(lock)
        }
    }
    /// for tests, which run faster than time: the disk is read in `commit`, not by a thread of its own
    var pump = false
    var volume = Volume()
    var levels: UnsafeMutablePointer<Float>? {
        os_unfair_lock_lock(lock)
        defer { os_unfair_lock_unlock(lock) }
        return core.pointee.nextNorm
    }
    init(seed: UInt32 = 1) {
        lock.initialize(to: os_unfair_lock())
        frame.initialize(to: Frame())
        slot.initialize(repeating: Emitter(), count: Mixer.slots)
        hit.initialize(repeating: Hit(), count: Mixer.hits)
        core = .allocate(capacity: 1)
        core.initialize(to: Core(seed))
        core.pointee.lock = lock
    }
    /// one more short sound for the next frame. When the list is full the least important one gives way.
    func add(_ h: Hit) {
        let n = Int(frame.pointee.hits)
        if n < Mixer.hits {
            hit[n] = h
            frame.pointee.hits += 1
            return
        }
        var w = 0
        for i in 1..<n where hit[i].cls > hit[w].cls || (hit[i].cls == hit[w].cls && hit[i].gain < hit[w].gain) { w = i }
        if h.cls < hit[w].cls || (h.cls == hit[w].cls && h.gain > hit[w].gain) { hit[w] = h }
    }
    /// hands everything over. Hits that the audio thread has not fetched yet stay in the list.
    func commit() {
        tape?(self)
        // names become places in memory
        var now = frame.pointee
        for i in 0..<Feeds.count {
            var f = now.feeds[i]
            if f.reel < 0 { continue }
            fetch(&f, Int32(-100 - i))
            now.feeds[i] = f
        }
        for i in 0..<Int(now.slots) where slot[i].kind.rawValue >= Emitter.Kind.loop.rawValue { fetch(&slot[i]) }
        if !follows { streams?.turn() }
        for m in twins {
            m.frame.pointee = frame.pointee
            for i in 0..<Mixer.slots { m.slot[i] = slot[i] }
            for i in 0..<Mixer.hits { m.hit[i] = hit[i] }
            m.commit()
        }
        os_unfair_lock_lock(lock)
        let c = core
        if c.pointee.taken {
            c.pointee.nextHits = 0
            c.pointee.taken = false
        }
        c.pointee.nextVolume = volume
        c.pointee.next = now
        for i in 0..<Int(frame.pointee.slots) { c.pointee.nextSlot[i] = slot[i] }
        for i in 0..<Int(frame.pointee.hits) where c.pointee.nextHits < Mixer.hits {
            c.pointee.nextHit[c.pointee.nextHits] = hit[i]
            c.pointee.nextHits += 1
        }
        c.pointee.fresh = true
        os_unfair_lock_unlock(lock)
        frame.pointee.hits = 0
        if pump && !follows { streams?.fill() }
    }
    private func fetch(_ f: inout Feed, _ who: Int32) {
        guard let s = streams, Int(f.reel) < s.pack.index.reels.count else { return }
        let r = s.pack.index.reels[Int(f.reel)]
        (f.ring, f.play) = s.want(who, f.reel, turn: f.turn, whole: f.whole)
        f.full = r.gain
        f.bar = Int32(r.bar)
    }
    private func fetch(_ e: inout Emitter) {
        if e.kind == .reel {
            var f = Feed(reel: e.key)
            if e.key >= 0 { fetch(&f, e.id) }
            (e.ring, e.play, e.full) = (f.ring, f.play, f.full)
        } else if let c = bank?.lasting(Int(e.key), Int(e.id)) {
            (e.clip, e.from, e.to, e.full, e.pace) = (c.p, c.from, c.to, c.gain, e.pace * c.rate)
        }
    }
    func render(_ L: Buf, _ R: Buf, _ n: Int) { core.pointee.render(L, R, n) }
    /// voices from inside a café: two long recordings of different length, so that together they do not repeat for a quarter of an hour
    func crowd(_ k: Int, _ c: Snip) {
        os_unfair_lock_lock(lock)
        core.pointee.nextLoops[k] = Loop(p: c.p, n: Int(c.n), gain: c.gain)
        core.pointee.changed = true
        os_unfair_lock_unlock(lock)
    }
    /// for tests: sees every picture before it goes to the audio thread
    var tape: ((Mixer) -> Void)?
    /// music for the radio: finished tracks that stay for good
    func station(_ k: Int, _ l: UnsafePointer<Int16>, _ r: UnsafePointer<Int16>, _ n: Int) {
        os_unfair_lock_lock(lock)
        core.pointee.nextTracks[k] = Track(l: l, r: r, n: n)
        core.pointee.changed = true
        os_unfair_lock_unlock(lock)
    }
    /// levels at the outputs of the groups, for tests: squares of traffic, bed, short sounds, own car, echo
    var meter: UnsafeMutablePointer<Float> { core.pointee.meter }
    /// for tests: which groups sound (all by default), and what the last picture looked like
    /// what the mixer makes of the place: how busy in dB(A), how far near life is brought forward, how far the town has stepped back
    var sense: (Float, Float, Float) { (core.pointee.place, core.pointee.need, core.pointee.heed) }
    var only: UInt32 {
        get { core.pointee.only }
        set { core.pointee.only = newValue }
    }
    var hand: Float {
        get { core.pointee.hand }
        set {
            core.pointee.hand = newValue
            core.pointee.fixed = true
        }
    }
    var squeeze: Float { core.pointee.lim.least }
    var busy: (Int, Int) {
        var v = 0, g = 0
        for i in 0..<Mixer.voices where core.pointee.voice[i].live { v += 1 }
        for i in 0..<Mixer.grains where core.pointee.grain[i].live { g += 1 }
        return (v, g)
    }
    /// short sounds that began, and those left out because something 26 dB louder was there
    var fate: (Int, Int) { (core.pointee.begun, core.pointee.drowned) }
    var duck: Float { core.pointee.duck }
    /// how much of the far town is left after a shot
    var numb: Float { core.pointee.numb }
    /// which of the two pieces of music sound, and how many samples each has played
    var songs: [(on: Bool, at: Int)] { (0..<2).map { (core.pointee.songOn[$0], core.pointee.songAt[$0]) } }
    /// measures every engine and tyre once, so that the level table is the only place where loudness is set. About 60 ms; done beside the game.
    static func tune() -> UnsafeMutablePointer<Float> {
        let out = buf(8 * 10 * 2 + 8), x = buf(128)
        let kinds = UnsafeMutablePointer<Motor>.allocate(capacity: 8)
        for i in 0..<8 { kinds[i] = Motor.all[i] }
        for k in 0..<8 {
            for (j, r) in Motor.rpms.enumerated() {
                for l in 0..<2 {
                    var e = Engine()
                    e.fit(k, kinds, seed: 7)
                    var kw = Weight(), s: Float = 0
                    for b in 0..<75 {
                        for i in 0..<128 { x[i] = 0 }
                        e.block(x, 128, rpm: r, load: Float(l), gain: 1, 1)
                        let q = kw.block(x, 128)
                        if b >= 15 { s += q }
                    }
                    out[(k * 10 + j) * 2 + l] = 0.7655 / max((s / 60).squareRoot(), 1e-5)
                    e.line.deallocate()
                    e.trim.deallocate()
                }
            }
        }
        do {
            var t = Tyre(), kw = Weight(), s: Float = 0
            for b in 0..<130 {
                for i in 0..<128 { x[i] = 0 }
                t.block(x, 128, v: 12, wet: 0, stone: 0, gain: 1, tread: 0.1)
                let q = kw.block(x, 128)
                if b >= 30 { s += q }
            }
            out[160] = 0.7655 / (s / 100).squareRoot()
        }
        kinds.deallocate()
        x.deallocate()
        return out
    }
    func tuned(_ t: UnsafeMutablePointer<Float>) {
        os_unfair_lock_lock(lock)
        core.pointee.nextNorm = t
        core.pointee.changed = true
        os_unfair_lock_unlock(lock)
    }
}
struct Track { var l: UnsafePointer<Int16>? = nil, r: UnsafePointer<Int16>? = nil, n = 0 }
/// weighting of loudness meters (ITU-R BS.1770) for one channel; `block` gives the mean square
struct Weight {
    var a1: Float = 0, a2: Float = 0, b1: Float = 0, b2: Float = 0
    @inline(__always) mutating func f(_ x: Float) -> Float {  // two biquads at 44.1 kHz, transposed form
        let y = 1.5308412300503478 * x + a1
        a1 = -2.6509799951547297 * x + 1.6636551132560204 * y + a2
        a2 = 1.1690790799215869 * x - 0.7125954280732254 * y
        let z = y + b1
        b1 = -2 * y + 1.9891696736297957 * z + b2
        b2 = y - 0.9891990357870394 * z
        return z
    }
    @inline(__always) mutating func block(_ x: Buf, _ c: Int) -> Float {
        var s: Float = 0
        for i in 0..<c {
            let y = f(x[i])
            s += y * y
        }
        return s / Float(c)
    }
}
/// Looks two milliseconds ahead and turns both sides down together before a peak arrives.
struct Limiter {
    static let W = 88
    var l = buf(128), r = buf(128), need = buf(128), q = UnsafeMutablePointer<Int>.allocate(capacity: 128), head = 0, tail = 0, w = 0,
        env: Float = 1, box = buf(128), sum: Float = 88, least: Float = 1, top: Float = 0.785
    init() {
        q.initialize(repeating: 0, count: 128)
        for i in 0..<128 {
            box[i] = 1
            need[i] = 1
        }
    }
    mutating func block(_ L: Buf, _ R: Buf, _ c: Int) {
        let m = 127, W = Limiter.W
        least = 1
        var t: Float = 0
        for i in 0..<W { t += box[(w &- 1 &- i) & m] }
        sum = t
        for i in 0..<c {
            let p = max(abs(L[i]), abs(R[i])), g = p > top ? top / p : 1
            need[w & m] = g
            while tail > head && need[q[(tail - 1) & m] & m] >= g { tail -= 1 }
            q[tail & m] = w
            tail += 1
            while q[head & m] <= w - W { head += 1 }
            let lo = need[q[head & m] & m]
            env = min(lo, env + (1.0005 - env) * 0.00028)
            let e = min(env, 1)
            sum += e - box[(w &- W) & m]
            box[w & m] = e
            let a = min(sum / Float(W), 1)
            least = min(least, a)
            l[w & m] = L[i]
            r[w & m] = R[i]
            let k = (w &- W &+ 1) & m
            L[i] = max(-0.83, min(0.83, l[k] * a))
            R[i] = max(-0.83, min(0.83, r[k] * a))
            w += 1
        }
        if head > 1 << 20 {
            let d = head & ~m
            head -= d
            tail -= d
        }
    }
}

struct SIMD2Bool {
    private var a = false, b = false
    subscript(_ i: Int) -> Bool {
        get { i == 0 ? a : b }
        set { if i == 0 { a = newValue } else { b = newValue } }
    }
}
/// All state of the audio thread.
struct Core {
    var volume = Volume(), nextVolume = Volume()
    var lock: UnsafeMutablePointer<os_unfair_lock>! = nil, next = Frame(),
        nextSlot = UnsafeMutablePointer<Emitter>.allocate(capacity: Mixer.slots),
        nextHit = UnsafeMutablePointer<Hit>.allocate(capacity: Mixer.hits), nextHits = 0, fresh = false, taken = false
    let nextTracks = UnsafeMutablePointer<Track>.allocate(capacity: 3), nextLoops = UnsafeMutablePointer<Loop>.allocate(capacity: 2)
    var nextNorm: UnsafeMutablePointer<Float>? = nil, changed = false
    // long recordings: the rings they arrive in, and how far each feed has read
    var nextRings: UnsafeMutablePointer<UnsafeMutablePointer<Ring>?>? = nil, rings: UnsafeMutablePointer<UnsafeMutablePointer<Ring>?>? = nil
    let heads = UnsafeMutablePointer<Head>.allocate(capacity: Feeds.count), feedLevel = buf(Feeds.count), PL = buf(128), PR = buf(128),
        QL = buf(128), QR = buf(128), beds = buf(4 * 128)
    var covered: Float = 0, numb: Float = 1, struck: Float = 99, tint = SIMD4<Float>(repeating: 0)
    var songTurn = SIMD2<Int32>(0, 0), songOn = SIMD2Bool(), songAt = SIMD2<Int>(0, 0), songVol = SIMD2<Float>(0, 0)
    var now = Frame(), nowSlot = UnsafeMutablePointer<Emitter>.allocate(capacity: Mixer.slots),
        nowHit = UnsafeMutablePointer<Hit>.allocate(capacity: Mixer.hits), age: Float = 0, started = false
    let voice = UnsafeMutablePointer<Voice>.allocate(capacity: Mixer.voices),
        grain = UnsafeMutablePointer<Grain>.allocate(capacity: Mixer.grains), side = UnsafeMutablePointer<Side>.allocate(capacity: 4),
        kinds = UnsafeMutablePointer<Motor>.allocate(capacity: 8), tracks = UnsafeMutablePointer<Track>.allocate(capacity: 3),
        loops = UnsafeMutablePointer<Loop>.allocate(capacity: 2), meter = buf(8), rev = buf(10)
    var norm: UnsafeMutablePointer<Float>? = nil, hall = Hall(), walls = Walls(), lim = Limiter()
    let x = buf(128), S = buf(128), E = buf(128), WL = buf(128), WR = buf(128), NL = buf(128), NR = buf(128), FL = buf(128), FR = buf(128),
        T = buf(128)
    var ear = V2(0, 0), yaw: Float = 0, rt: Float = 1.4, lev: Float = 0, damp: Float = 0.45, wall = SIMD4<Float>(20, 20, 60, 60),
        n = Noise(s: 4711), only: UInt32 = 0xFFFF_FFFF
    // rain: a store of single drops and a ring into which they fall
    let drop = buf(48 * 512), ring = buf(8192), ringR = buf(8192)
    var ringW = 0, rl = (SVF(), SVF(), SVF()), rr = (SVF(), SVF(), SVF()), nr = Noise(s: 99), nr2 = Noise(s: 177), rg: Float = 0,
        wetness: Float = 0
    var cab: Float = 0, n3 = Noise(s: 555), cl = (SVF(), SVF()), cr = (SVF(), SVF()), wind = (SVF(), SVF(), SVF(), SVF()),
        air = (SVF(), SVF()), rush: Float = 0, gust = Wander(), gust2 = Wander(), hush: Float = 0, pl = SVF(), pr = SVF(), rw: Float = 0
    var hand: Float = 1, fixed = false, k = (Weight(), Weight()), power: Float = 0.0025, duck: Float = 1, danger: Float = 0,
        sign: Float = 0, duck0: Float = 1, momentary: Float = 0, begun = 0, drowned = 0, own0: Float = 0, own1: Float = 0, own2: Float = 0,
        evp: Float = 0, tail: Float = 0, hold: Float = 0, lasting: Float = 0.0025, life: Float = 0, heed: Float = 0, need: Float = 0,
        place: Float = -1, stay: Float = 1
    var song: Float = 0, at = 0, tuned: Int32 = 0, dc = (SVF(), SVF()), eng = (SVF(), SVF(), SVF()), tyr = SVF()
    init(_ seed: UInt32) {
        nextSlot.initialize(repeating: Emitter(), count: Mixer.slots)
        nowSlot.initialize(repeating: Emitter(), count: Mixer.slots)
        nextHit.initialize(repeating: Hit(), count: Mixer.hits)
        nowHit.initialize(repeating: Hit(), count: Mixer.hits)
        grain.initialize(repeating: Grain(), count: Mixer.grains)
        heads.initialize(repeating: Head(), count: Feeds.count)
        for p in [tracks, nextTracks] { p.initialize(repeating: Track(), count: 3) }
        for p in [loops, nextLoops] { p.initialize(repeating: Loop(), count: 2) }
        for i in 0..<Mixer.voices { (voice + i).initialize(to: Voice()) }
        for i in 0..<4 {
            (side + i).initialize(to: Side())
            side[i].n = Noise(s: (seed &+ UInt32(i) * 7 &+ 3) &* 2654435761 | 1)
            side[i].n2 = Noise(s: (seed &+ UInt32(i) * 5 &+ 91) &* 40503 | 1)
        }
        for i in 0..<8 { kinds[i] = Motor.all[i] }
        for i in 0..<10 { rev[i] = Motor.rpms[i] }
        n = Noise(s: seed &* 48271 | 1)
        nr = Noise(s: seed &* 69621 | 3)
        // drops: 24 that hit bare stone, 24 that fall into a film of water and leave a bubble singing for a moment
        for k in 0..<48 {
            let p = drop + k * 512, hard = k < 24
            var f = SVF(), g = SVF(), ph: Float = 0
            f.set(hard ? 2600 + 5200 * n.u() : 1700 + 3300 * n.u(), 0.7)
            g.set(900 + 900 * n.u(), 0.7)
            let tau = hard ? 0.0007 + 0.0011 * n.u() : 0.0009 + 0.0016 * n.u(), hz = 1500 + 5200 * n.u() * n.u(),
                sing: Float = hard ? 0 : (n.u() < 0.45 ? 0.55 : 0.12)
            var e: Float = 0
            for i in 0..<512 {
                let t = Float(i) / SR, z = n.f(), a = expf(-t / tau) * min(1, Float(i) / 6)
                ph += hz * (1 + t * 14) / SR
                let y =
                    (f.band(z) * 1.2 + g.band(z) * 0.5) * a + wave(ph) * sing * expf(-t / (0.0016 + 6 / hz)) * min(1, t * 2500)
                    * (i > 30 ? 1 : 0)
                p[i] = y * min(1, Float(512 - i) / 60)
                e += y * y
            }
            let s = 1 / max(e.squareRoot(), 1e-6)
            for i in 0..<512 { p[i] *= s }
        }
    }

    mutating func render(_ L: Buf, _ R: Buf, _ n: Int) {
        if os_unfair_lock_trylock(lock) {
            if changed {
                for i in 0..<3 { tracks[i] = nextTracks[i] }
                for i in 0..<2 { loops[i] = nextLoops[i] }
                norm = nextNorm
                rings = nextRings
                changed = false
            }
            if fresh {
                volume = nextVolume
                now = next
                for i in 0..<Int(next.slots) { nowSlot[i] = nextSlot[i] }
                let h = taken ? 0 : nextHits
                for i in 0..<h { nowHit[i] = nextHit[i] }
                now.hits = Int32(h)
                taken = true
                fresh = false
                age = 0
                os_unfair_lock_unlock(lock)
                take()
            } else {
                os_unfair_lock_unlock(lock)
            }
        }
        var i = 0
        while i < n {
            let c = min(Mixer.piece, n - i)
            piece(L + i, R + i, c)
            i += c
        }
    }
    /// sorts the new frame into voices and grains
    mutating func take() {
        if !started {
            started = true
            ear = now.ear
            yaw = now.yaw
            rt = now.room.rt
            lev = now.room.level
            wall = now.room.wall
            cab = now.cabin
        }
        if simd_distance(ear, now.ear) > 6 {
            ear = now.ear
            place = -1
            for i in 0..<Mixer.voices where voice[i].live { voice[i].jump = -1 }
        }
        for i in 0..<Mixer.voices { voice[i].seen = false }
        for j in 0..<Int(now.slots) {
            let s = nowSlot[j]
            var at = -1, empty = -1
            for i in 0..<Mixer.voices {
                if voice[i].live && voice[i].id == s.id {
                    at = i
                    break
                }
                if !voice[i].live && empty < 0 { empty = i }
            }
            if at < 0 {
                if empty < 0 { continue }
                at = empty
                let v = voice + at
                v.pointee.live = true
                v.pointee.id = s.id
                v.pointee.p = s.p
                v.pointee.fade = 0
                v.pointee.jump = 1
                v.pointee.sp.clear(simd_distance(s.p, ear))
                v.pointee.motor = -1
                let z = UInt32(bitPattern: s.id) &* 2654435761
                v.pointee.at = (Double(z & 0xFFFF) / 65536 * Double(loops[0].n), Double(z >> 16) / 65536 * Double(loops[1].n))
                v.pointee.ru.n = Noise(s: UInt32(bitPattern: s.id) &* 2654435761 | 1)
                v.pointee.ty.n = Noise(s: UInt32(bitPattern: s.id) &* 40503 | 1)
                v.pointee.head = Head()
                v.pointee.pace = s.pace
                v.pointee.wide = .zero
                if s.kind == .loop { v.pointee.at.0 = Double(s.from) + Double(z & 0xFFFF) / 65536 * Double(max(0, s.to - s.from - 1)) }
                v.pointee.ge = 0
                v.pointee.ty.g = 0
                v.pointee.sk.g = 0
                v.pointee.ru.g = 0
                v.pointee.wail.g = 0
                v.pointee.occ = s.occ
            }
            let v = voice + at
            v.pointee.seen = true
            if simd_distance(v.pointee.p, s.p) > 3 + simd_length(s.v) * 0.25 { v.pointee.jump = min(v.pointee.jump, 0) }
            v.pointee.s = s
            if s.kind == .car && s.motor < 8 && v.pointee.motor != s.motor {
                v.pointee.motor = s.motor
                v.pointee.eng.fit(Int(s.motor), kinds, seed: UInt32(bitPattern: s.id) &+ 11)
            } else if s.kind == .car {
                v.pointee.motor = s.motor
            }
        }
        noise()
        for j in 0..<Int(now.hits) { start(nowHit[j]) }
        now.hits = 0
    }
    mutating func start(_ h: Hit) {
        guard h.clip != nil, h.n > 1 else { return }
        var free = -1, count = 0, weak = -1
        for i in 0..<Mixer.grains {
            if !grain[i].live {
                if free < 0 { free = i }
            } else if !grain[i].dying {
                count += 1
                if weak < 0 || grain[i].h.cls > grain[weak].h.cls
                    || (grain[i].h.cls == grain[weak].h.cls && grain[i].heard < grain[weak].heard)
                {
                    weak = i
                }
            }
        }
        // drowned by what is already there
        let level = h.level > 0 ? h.level : h.gain * 32700 * 0.2
        var est = level
        if h.placed {
            let d = simd_distance(h.p, ear)
            est *= Space.fall(d)
            if h.life { est *= 1 + (db(Balance.lift) - 1) * Balance.near(d) * need }
        }
        if h.cls >= 3 && est * est * 0.586 < momentary * 0.0025 {
            drowned += 1
            return
        }
        if count >= 48 && weak >= 0 {
            if h.cls > grain[weak].h.cls || (h.cls == grain[weak].h.cls && est < grain[weak].heard) { return }
            grain[weak].dying = true
            if free < 0 { free = weak }
        }
        if free < 0 { return }
        begun += 1
        grain[free] = Grain()
        grain[free].h = h
        grain[free].h.level = level
        if h.event && h.placed {
            let top = est * hand
            if top > 0.35 { grain[free].h.gain *= powf(0.35 / top, 0.65) }
        }
        grain[free].live = true
        // The strike comes at its time: the recording begins before it. What there is no time for any more is left out, softly
        let early = Double(h.wait * SR) - Double(h.lead) / Double(max(h.rate, 0.01))
        grain[free].pos = early >= 0 || h.lead == 0 ? -max(early, 0) : -early * Double(h.rate)
        if early < 0 && h.lead > 0 { grain[free].rise = 0 }
        if h.stun && est > loud(78) { struck = min(struck, -h.wait) }
        grain[free].end = Double(h.n - 2)
        grain[free].heard = est
    }

    /// how loud a vehicle is, engine and tyres at one metre; far ones lose more than distance takes, close ones are pressed together (`set`); the last number is what is left at the ear
    func vehicle(_ s: Emitter, _ dist: Float, _ occ: Float) -> (Float, Float, Float, Float, Float) {
        let kmh = max(s.speed * 3.6, 0.5), ext: Float = s.motor == 3 ? 2 : (s.motor == 6 || s.motor == 9 ? 5 : (s.motor == 7 ? -6 : 0)),
            lt = loud(85.5 + 32 * log10f(kmh / 50) + ext + 2 * s.wet + 5 * s.stone), (le, q) = power(s)
        let h = (le * le + lt * lt).squareRoot() * Space.fall(dist) * (1 - 0.6 * occ), limit = loud(Balance.press),
            set = s.own ? 1 : s.gain * Balance.far(dist) * (h > limit ? powf(limit / h, Balance.ratio) : 1)
        return (le, q, lt, set, h * set)
    }
    /// How noisy the street is right now, from what is known of every vehicle, the hum and the rain: only where people would drown are they brought forward. And how busy the place is as such, over half a minute.
    mutating func noise() {
        var d = now.rain * now.rain
        for i in 0..<4 {
            let b = now.bed[i] * (1 - 0.45 * now.far[i])
            d += b * b
        }
        for j in 0..<Int(now.slots) where nowSlot[j].kind == .car && !nowSlot[j].own {
            let e = vehicle(nowSlot[j], simd_distance(nowSlot[j].p, ear), nowSlot[j].occ).4 * (1 - 0.8 * nowSlot[j].occ)
            d += e * e
        }
        // at a new place the average starts afresh
        let b = 93 + 10 * log10f(max(d, 1e-9)), x = max(0, min(1, (b - 45) / 8)), want = x * x * (3 - 2 * x) * now.focus
        if place < 0 {
            need = want
            place = b
            stay = 1
        } else {
            need += (want - need) * 0.02
            stay += 1
            place += (b - place) * max(0.0006, 1 / stay)
        }
    }
    /// level of an engine at one metre as a factor, and what brings it to equal loudness first
    func power(_ s: Emitter) -> (Float, Float) {
        let k = Int(s.motor)
        if k > 7 { return (loud(56 + 10 * min(s.speed / 14, 1) + 5 * s.load + (k == 9 ? 6 : 0)), 1) }
        var j = 0
        while j < 8 && s.rpm > rev[j + 1] { j += 1 }
        let t = max(0, min(1, (s.rpm - rev[j]) / (rev[j + 1] - rev[j]))), m = kinds[k]
        var q: Float = 1
        if let z = norm {
            let a = z + (k * 10 + j) * 2
            q = (a[0] * (1 - s.load) + a[1] * s.load) * (1 - t) + (a[2] * (1 - s.load) + a[3] * s.load) * t
        }
        return (loud(m.l0 + m.lr * s.rpm / 6000 + m.ll * s.load), q)
    }

    mutating func piece(_ L: Buf, _ R: Buf, _ c: Int) {
        let dt = Float(c) / SR
        age = min(age + dt, 0.12)
        for i in 0..<c {
            S[i] = 0
            E[i] = 0
            WL[i] = 0
            WR[i] = 0
            NL[i] = 0
            NR[i] = 0
            FL[i] = 0
            FR[i] = 0
        }
        // the ear glides; places arrive only as often as there are pictures
        let still: Float = now.pause ? 0 : 1, pull = 1 - expf(-dt / 0.06)
        ear += now.vel * (dt * still)
        ear += (now.ear + now.vel * (age * still) - ear) * pull
        var dy = now.yaw - yaw
        dy -= (dy / (2 * .pi)).rounded() * 2 * .pi
        yaw += dy * (1 - expf(-dt / 0.03))
        let f = V2(sinf(yaw), cosf(yaw)), r = V2(-f.y, f.x)
        rt += (now.room.rt - rt) * min(1, dt / 0.6)
        lev += (now.room.level - lev) * min(1, dt / 0.6)
        damp += (now.room.damp - damp) * min(1, dt / 0.6)
        wall += (now.room.wall - wall) * min(1, dt / 0.25)
        cab += (now.cabin - cab) * min(1, dt / 0.12)
        danger *= expf(-dt / 0.35)
        sign *= expf(-dt / 0.30)
        var threat: Float = 0
        let dk = max(db(-6), 1 - danger), k0 = 1 - 0.29 * min(sign, 1)
        duck += (dk - duck) * (1 - expf(-dt / (dk < duck ? 0.03 : 0.35)))
        duck0 += (k0 - duck0) * (1 - expf(-dt / (k0 < duck0 ? 0.03 : 0.3)))
        // attention: as long as someone close can be heard, the town takes a step back; slowly, so that nothing pumps
        let want0 = min(1, max(0, life * life * 0.586 / max(momentary, 1e-9) - 0.01) / 0.08) * need
        heed += (want0 - heed) * (1 - expf(-dt / (want0 > heed ? 0.12 : 1.8)))
        life = 0
        let back = 1 - (1 - db(-Balance.step)) * heed
        // After a shot the ear is shut for a second: the far town goes down by 13 dB, most of it comes back at once, the rest over seconds
        struck = min(struck + dt, 99)
        let shut: Float =
            struck < 0 ? 0 : (struck < 1.02 ? -13 : (struck < 1.3 ? -13 + (struck - 1.02) * 38 : -2.36 * expf((1.3 - struck) / 1.3)))
        numb += (db(shut) - numb) * (1 - expf(-dt / 0.012))
        // vehicles and other lasting sources
        var mCar: Float = 0
        evp = 0
        for i in 0..<Mixer.voices {
            let v = voice + i
            if !v.pointee.live { continue }
            let s = v.pointee.s
            if v.pointee.jump <= 0 {
                v.pointee.fade = max(0, v.pointee.fade - dt / 0.022)
                if v.pointee.fade <= 0 {
                    v.pointee.p = s.p
                    v.pointee.sp.clear(simd_distance(s.p, ear))
                    v.pointee.jump = 1
                }
            } else {
                let up: Float = v.pointee.seen && !(now.pause && s.own) ? 1 : 0
                v.pointee.fade = max(0, min(1, v.pointee.fade + (up > 0 ? dt / 0.3 : -dt / 0.4)))
                if v.pointee.fade <= 0 && !v.pointee.seen {
                    v.pointee.live = false
                    continue
                }
                v.pointee.p += s.v * (dt * still)
                v.pointee.p += (s.p + s.v * (age * still) - v.pointee.p) * pull
            }
            let rel = v.pointee.p - ear, dist = simd_length(rel), sd = simd_dot(rel, r), fr = simd_dot(rel, f),
                fd = v.pointee.fade * v.pointee.fade * (3 - 2 * v.pointee.fade)
            v.pointee.occ += (s.occ - v.pointee.occ) * min(1, dt / 0.15)
            for i in 0..<c { x[i] = 0 }
            var
                dg =
                    duck * duck0
                    * (s.own ? 1 : (1 - (1 - back) * max(0, min(1, (dist - 5) / 8))) * (1 - (1 - numb) * max(0, min(1, (dist - 12) / 13)))),
                send: Float = 0.5, high: Float = 0.5, spread: Float = 0
            switch s.kind {
            case .car:
                if only & 1 == 0 && !s.own || only & 16 == 0 && s.own { break }
                let (le, q, lt, set, _) = vehicle(s, dist, v.pointee.occ),
                    // from inside: calm at idle, awake from 2000 turns on; a sports car is louder than a saloon, not three times as loud
                    calm =
                        s.own && s.motor < 8
                        ? 1 + (db(-5 * (1 - max(0, min(1, (s.rpm - 850) / 1100)))) * powf(min(1, loud(67) / max(le, 1e-9)), 0.4) - 1)
                            * min(1, cab * 1.8) : 1, g1 = le * q * set * calm
                if v.pointee.ge == 0 { v.pointee.ge = g1 }
                if s.rpm > 0 || s.motor > 7 {
                    if s.motor < 8 {
                        v.pointee.eng.block(x, c, rpm: s.rpm, load: s.load, gain: v.pointee.ge, g1)
                    } else {
                        v.pointee.el.block(x, c, v: s.speed, load: s.load, gain: g1)
                    }
                }
                v.pointee.ge = g1
                if s.own {
                    inside(x, c, s, fd, engine: true)
                    if cab > 0.02 {
                        let q = pole(mix(9000, 1500, min(1, cab * 1.15)))
                        for i in 0..<c {
                            own0 += (x[i] - own0) * q
                            own1 += (own0 - own1) * q
                            x[i] = own1
                        }
                    }
                }
                let gt = (norm?[160] ?? 1) * lt * set
                if s.own {
                    for i in 0..<c { T[i] = 0 }
                    v.pointee.ty.block(T, c, v: s.speed, wet: s.wet, stone: s.stone, gain: gt, tread: 0.10)
                    if s.skid > 0.01 || v.pointee.sk.g > 1e-4 {
                        v.pointee.sk.block(T, c, skid: s.skid, speed: s.speed, wet: s.wet, gain: loud(88))
                    }
                    inside(T, c, s, fd, engine: false)
                    let out = max(0.10, 1 - 1.64 * cab)
                    for i in 0..<c { x[i] += T[i] * out }
                } else {
                    v.pointee.ty.block(
                        x, c, v: s.speed, wet: s.wet, stone: s.stone, gain: gt, tread: s.motor == 6 || s.motor == 3 ? 0.16 : 0.09)
                    if s.skid > 0.01 || v.pointee.sk.g > 1e-4 {
                        v.pointee.sk.block(x, c, skid: s.skid, speed: s.speed, wet: s.wet, gain: loud(90) * set)
                    }
                }
                if s.horn > 0 || v.pointee.wail.g > 1e-5 {
                    v.pointee.wail.block(
                        x, c, tone: s.tone, gain: s.horn, bend: Space.bend(dist, simd_dot(s.v - now.vel, rel) / max(dist, 1)))
                    let near = s.horn * Space.fall(dist) * (1 - 0.6 * s.occ)
                    threat = max(threat, min(1, max(0, near - 0.012) * 7))
                    dg = duck0
                }
                if s.own { dg = duck0 }
                send = 0.45
            case .siren:
                if only & 1 == 0 { break }
                v.pointee.wail.block(x, c, tone: s.tone, gain: s.gain, bend: Space.bend(dist, simd_dot(s.v - now.vel, rel) / max(dist, 1)))
                send = 1
            case .murmur:
                if only & 264 == 0 { break }
                let a = loops[0], b = loops[1]
                if a.n < 2 || b.n < 2 { break }
                v.pointee.low.set(3000, 0.6)
                let dl = (s.gain - v.pointee.ru.g) / Float(c)
                for i in 0..<c {
                    v.pointee.ru.g += dl
                    x[i] = v.pointee.low.low((a.at(v.pointee.at.0) + b.at(v.pointee.at.1)) * 0.7) * v.pointee.ru.g
                    v.pointee.at.0 += 0.5
                    if v.pointee.at.0 >= Double(a.n) { v.pointee.at.0 -= Double(a.n) }
                    v.pointee.at.1 += 0.5
                    if v.pointee.at.1 >= Double(b.n) { v.pointee.at.1 -= Double(b.n) }
                }
                send = 0.6
                high = 1.5
            case .loop:
                if only & (s.group == .vehicles ? 1 : (s.group == .voices ? 264 : 2)) == 0 { break }
                guard let p = s.clip, s.to - s.from > 8 else { break }
                v.pointee.pace += (s.pace - v.pointee.pace) * min(1, dt / 0.06)
                var q = v.pointee.at.0
                if q < Double(s.from) || q >= Double(s.to) { q = Double(s.from) }
                let step = Double(max(0.02, v.pointee.pace)), round = Double(s.to - s.from),
                    dl = (s.gain * s.full - v.pointee.ru.g) / Float(c)
                for i in 0..<c {
                    v.pointee.ru.g += dl
                    x[i] = cubic(p, q, Int(s.from), Int(s.to)) * v.pointee.ru.g
                    q += step
                    if q >= Double(s.to) { q -= round }
                }
                v.pointee.at.0 = q
                send = 0.45
                high = 1
            case .reel:
                if only & (s.group == .vehicles ? 1 : (s.group == .voices ? 264 : 2)) == 0 { break }
                guard s.ring >= 0, let ring = rings?[Int(s.ring)] else { break }
                v.pointee.head.meet(ring, s.play)
                let waiting = !v.pointee.head.begun
                guard v.pointee.head.pull(ring, c, PL, PR) else { break }
                if waiting { v.pointee.fade = 0 }  // it may have come late from the disk
                spread = max(0, min(1, s.wide))
                let dl = (s.gain * s.full - v.pointee.ru.g) / Float(c), spot = (1 - spread).squareRoot() * 0.5
                for i in 0..<c {
                    v.pointee.ru.g += dl
                    PL[i] *= v.pointee.ru.g
                    PR[i] *= v.pointee.ru.g
                    x[i] = (PL[i] + PR[i]) * spot
                }
                send = 0.4
                high = 1.5
            case .roof where s.own:
                if only & 512 == 0 { break }
                v.pointee.ru.block(x, c, .roof, move: s.move, gain: s.gain * Rustle.trim(.roof))
                dg = duck0
                send = 0  // over one's own head: heard inside, not through the bodywork
                if cab > 0.02 {
                    let q = pole(5200)
                    for i in 0..<c {
                        own2 += (x[i] - own2) * q
                        x[i] = own2
                    }
                }
            default:
                if only & (s.kind == .leaves ? 32 : (s.kind == .river ? 2 : 4)) == 0 { break }
                v.pointee.ru.block(x, c, s.kind, move: s.move, gain: s.gain * Rustle.trim(s.kind))
                high = 3
                send = 0.25
            }
            if s.dull < 19000 {
                v.pointee.low.set(s.dull, 0.6)
                for j in 0..<c { x[j] = v.pointee.low.low(x[j]) }
            }
            let gain = volume.gain(s)
            if gain != 1 { for j in 0..<c { x[j] *= gain } }
            let g = fd * dg * (s.own && s.kind == .car ? 0.9 - 0.4 * cab : 1)
            v.pointee.sp.block(
                x, s.own ? NL : WL, s.own ? NR : WR, S, c, side: sd, front: fr, gain: g, occ: v.pointee.occ, send: send, high: high,
                floor: s.own ? 0 : 0.45)
            if s.own && s.kind == .car { for i in 0..<c { E[i] += x[i] * 0.5 * (1 - cab) } }
            if spread > 0 {
                // the two sides of the recording stand to the left and right of the place, seen from here; close by they are all round
                let u = dist > 0.5 ? rel / dist : V2(0, -1), turned = V2(-u.y, u.x), k = spread * .pi / 2,
                    a = u * cosf(k) - turned * sinf(k), b = u * cosf(k) + turned * sinf(k)
                surround(
                    &v.pointee.wide, &v.pointee.dim, PL, PR, c, a, b, f, r,
                    g * gain * Space.fall(dist) * db(-10 * v.pointee.occ) * spread.squareRoot(),
                    min(s.dull, 16000 * expf(-2.8 * v.pointee.occ)))
            }
        }
        if threat > 0 { danger = max(danger, 0.5 * threat) }
        for i in 0..<c { mCar += WL[i] * WL[i] + WR[i] * WR[i] }
        meter[0] = mCar / Float(c)
        // short sounds
        for i in 0..<Mixer.grains where grain[i].live {
            let g = grain + i
            if g.pointee.pos < 0 {
                let left = -g.pointee.pos
                if left >= Double(c) {
                    g.pointee.pos += Double(c)
                    continue
                }
            }
            if g.pointee.h.cls <= 1 && g.pointee.first {
                if g.pointee.h.cls == 0 { sign = 1 } else { danger = max(danger, min(0.5, g.pointee.heard * 5)) }
            }
            grainBlock(g, c, f, r)
        }
        // the city, the wind, the rain
        bed(c, f, r, dt, back)
        if now.rain > 0.001 || rg > 1e-5 || now.drops > 0 { rainfall(c, dt, back) } else { quietRing(c) }
        // the echo of the place
        hall.set(rt, damp)
        hall.block(S, WL, WR, c, only & 128 == 0 ? 0 : lev * 2.2)
        if only & 128 != 0 { walls.block(E, WL, WR, c, wall) }
        // through the bodywork when sitting in a car
        if cab > 0.004 {
            cl.0.set(560, 0.6)
            cr.0.set(560, 0.6)
            let lo = db(-8 * cab), hi = db(-23 * cab)
            for i in 0..<c {
                let a = cl.0.low(WL[i]), b = cr.0.low(WR[i])
                WL[i] = a * lo + (WL[i] - a) * hi
                WR[i] = b * lo + (WR[i] - b) * hi
            }
        }
        if (now.rush > 0.001 || rush > 1e-5) && only & 16 != 0 { blow(c, dt) }
        for i in 0..<c {
            WL[i] += NL[i]
            WR[i] += NR[i]
        }
        // in the pause menu the town is still there, behind a door
        let hu: Float = now.pause ? 1 : 0
        if hush > 0.001 || hu > 0 {
            let a = hush
            hush += (hu - hush) * (1 - expf(-dt / 0.05))
            let cut = 20000 * powf(0.03, hush)
            pl.set(cut, 0.7)
            pr.set(cut, 0.7)
            var g = 1 - 0.75 * a
            let dg = (1 - 0.75 * hush - g) / Float(c)
            for i in 0..<c {
                g += dg
                WL[i] = pl.low(WL[i]) * g
                WR[i] = pr.low(WR[i]) * g
            }
        }
        // A slow hand on the volume. Loud places it takes down half the way to the wanted loudness; quiet ones it hardly lifts, and the less the quieter they are as such,
        // so that a courtyard at night is a courtyard at night; a single car that comes by does not change that. In a fight it holds still, in a scene of the story it lets go (see `Mood`).
        // Only what lasts moves it. While a horn, a shot or a crash sounds, and its echo, the hand holds still; those are for the limiter and the short step back of the town.
        let p = k.0.block(WL, c) + k.1.block(WR, c)
        momentary += (p - momentary) * min(1, dt / 0.4)
        evp /= Float(c)
        tail = max(evp, tail * expf(-13.8 * dt / max(rt, 0.3)))
        if evp + tail * min(0.5, lev * lev * 5) > 0.08 * power || numb < 0.9 { hold = max(hold, 0.25) }
        hold = max(0, hold - dt)
        if hold <= 0 && !now.pause {
            lasting += (p - lasting) * min(1, dt / 1.5)
            if danger < 0.1 { power += (p - power) * min(1, dt / 6) }
        }
        let was = hand
        if !fixed {
            let l = -0.691 + 10 * log10f(max(power, 1e-9)), share: Float = 0.58 - 0.41 * min(cab, 0.55),
                out = max(-1, min(11.5, 11.5 + (place - 52.6) * 1.25)),
                calm = out + (max(2, 7 - max(0, -31 - l) * 0.6) - out) * min(1, cab * 1.8), rule = max(-8, min(calm, (-16.5 - l) * share)),
                // what would sink below the hum of the listener's own room comes half the way back up
                want = min(11.5, rule + max(0, -38 - l - rule) * 0.5),
                h = 20 * log10f(hand), free = now.mood == .story ? max(-6 * dt, min(6 * dt, 6 - h)) : 0,
                go = now.mood == .town ? max(-dt, min(dt, want - h)) : free, over = -0.691 + 10 * log10f(max(lasting, 1e-9)) + h + 15.5
            if over > 0 && hold <= 0 { hand = db(h - min(over, 9 * dt)) } else if danger < 0.1 { hand = db(h + go) }
        }
        radio(c, dt)
        music(c, dt)
        dc.0.set(33, 0.7)
        dc.1.set(33, 0.7)
        let dh = (hand - was) / Float(c)
        var h = was
        for i in 0..<c {
            h += dh
            L[i] = dc.0.high(WL[i]) * h + FL[i]
            R[i] = dc.1.high(WR[i]) * h + FR[i]
        }
        lim.block(L, R, c)
        if volume.total != 1 {
            for i in 0..<c {
                L[i] *= volume.total
                R[i] *= volume.total
            }
        }
    }
    /// what reaches the driver through the bodywork
    mutating func inside(_ x: Buf, _ c: Int, _ s: Emitter, _ fd: Float, engine: Bool) {
        if cab < 0.01 { return }
        let g = cab * fd * duck0 * volume.vehicles
        if engine {
            eng.0.set(620, 0.7)
            eng.1.set(56, 1.6)
            eng.2.set(124, 1.8)
            for i in 0..<c {
                let a = eng.0.low(x[i]), y = (a * 0.115 + eng.1.band(a) * 0.17 + eng.2.band(a) * 0.12) * g
                NL[i] += y
                NR[i] += y
            }
        } else {
            tyr.set(420 + 500 * s.wet, 0.7)
            let k = g * 0.085
            for i in 0..<c {
                let y = tyr.low(x[i]) * k + x[i] * k * 0.03
                NL[i] += y
                NR[i] += y
            }
        }
    }
    /// air along the windows, different on either side
    mutating func blow(_ c: Int, _ dt: Float) {
        let g1 = now.rush * volume.vehicles * (1 + 0.35 * gust.go(&n, 1.4, dt)), d = (g1 - rush) / Float(c),
            t = 1 + 0.25 * gust2.go(&n, 2.2, dt)
        wind.0.set(330 * t, 0.5)
        wind.1.set(330 * t, 0.5)
        wind.2.set(1500 * t, 0.5)
        wind.3.set(1500 * t, 0.5)
        for i in 0..<c {
            rush += d
            let m = n.pink() * 0.5, a = n.pink() + m, b = n3.pink() + m
            NL[i] += (wind.0.band(a) * 1.5 + wind.2.band(a) * 0.36) * rush
            NR[i] += (wind.1.band(b) * 1.5 + wind.3.band(b) * 0.36) * rush
        }
    }
    mutating func radio(_ c: Int, _ dt: Float) {
        if now.station != tuned && rw < 0.002 {
            tuned = now.station
            at = 0
            song = 0
            rw = 0
        }
        let want = now.pause || now.station != tuned ? 0 : now.radio * volume.music, a = rw * duck0
        rw += (want - rw) * (1 - expf(-dt / 0.02))
        // a station that comes from the disk
        let own = hear(Feeds.radio, c, PL, PR)
        if tuned == 0 || (rw < 1e-4 && want == 0) { return }
        if now.feeds[Feeds.radio].reel >= 0 {
            if !own { return }
            let k = db(-15) * (1 - 0.37 * min(1, danger * 2)), g0 = a * k, g1 = (rw * duck0 * k - g0) / Float(c)
            for i in 0..<c {
                FL[i] += PL[i] * (g0 + g1 * Float(i))
                FR[i] += PR[i] * (g0 + g1 * Float(i))
            }
            return
        }
        let t = tracks[Int(tuned) - 1]
        guard let l = t.l, let r = t.r, t.n > 0 else { return }
        var g = a / 32767
        let dg = (rw * duck0 * (1 - 0.37 * min(1, danger * 2)) - a) / 32767 / Float(c)
        for i in 0..<c {
            g += dg
            FL[i] += Float(l[at]) * g
            FR[i] += Float(r[at]) * g
            at += 1
            if at >= t.n { at = 0 }
        }
    }

    /// The next piece of a feed, brought to 0 LUFS. False while there is nothing to hear.
    mutating func hear(_ k: Int, _ c: Int, _ l: Buf, _ r: Buf, old: (Buf, Buf)? = nil) -> Bool {
        let d = now.feeds[k]
        guard d.reel >= 0, d.ring >= 0, let ring = rings?[Int(d.ring)] else { return false }
        heads[k].meet(ring, d.play)
        guard heads[k].pull(ring, c, l, r, old: old) else { return false }
        for i in 0..<c {
            l[i] *= d.full
            r[i] *= d.full
        }
        if let old {
            for i in 0..<c {
                old.0[i] *= d.full
                old.1[i] *= d.full
            }
        }
        return true
    }
    /// Music: the layers of a piece begin together and stay together, each with its own level. A new piece begins on the next bar of the old one, which then fades.
    mutating func music(_ c: Int, _ dt: Float) {
        let still = now.pause, k = db(-24) * volume.music * duck0
        for d in 0..<2 {
            let base = Feeds.songs + d * 4, turn = now.feeds[base].turn, o = 1 - d
            if turn != songTurn[d] {
                songTurn[d] = turn
                songOn[d] = false
                songVol[d] = 0
                songAt[d] = 0
            }
            var from = 0
            if !songOn[d] {
                if Int(now.front) != d || still { continue }
                var ready = true, any = false
                for j in base..<(base + 4) where now.feeds[j].reel >= 0 {
                    let q = now.feeds[j]
                    guard q.ring >= 0, let ring = rings?[Int(q.ring)] else { continue }
                    heads[j].meet(ring, q.play)
                    ready = ready && heads[j].ready && !heads[j].over
                    any = true
                }
                if !ready || !any { continue }
                let bar = Int(now.feeds[Feeds.songs + o * 4].bar)
                if songOn[o] && bar > 0 && songVol[o] > 0.01 {
                    // where the old piece is at the beginning of this block; it may have been played already
                    let at = songAt[o] - (o < d ? c : 0), left = (bar - at % bar) % bar
                    if left >= c { continue }
                    from = left
                }
                songOn[d] = true
                songVol[d] = 1
                for j in 0..<4 { feedLevel[base + j] = now.feeds[base + j].level }
            } else if Int(now.front) != d && (now.front < 0 || songOn[o]) {
                songVol[d] = max(0, songVol[d] - dt / 1.6)
                if songVol[d] == 0 {
                    songOn[d] = false
                    continue
                }
            }
            if still { continue }
            var over = true
            for j in base..<(base + 4) where now.feeds[j].reel >= 0 {
                let l0 = feedLevel[j]
                feedLevel[j] += (now.feeds[j].level - l0) * (1 - expf(-dt / 0.45))
                if !hear(j, c - from, PL, PR) { continue }
                if !heads[j].over { over = false }
                let v = songVol[d] * songVol[d] * k, g = (feedLevel[j] - l0) / Float(c)
                for i in 0..<(c - from) {
                    let q = (l0 + g * Float(i)) * v
                    FL[from + i] += PL[i] * q
                    FR[from + i] += PR[i] * q
                }
            }
            songAt[d] += c - from
            if over && heads[base].over { songOn[d] = false }
        }
        for j in Feeds.stings..<(Feeds.stings + 2) where now.feeds[j].reel >= 0 && !still {
            if !hear(j, c, PL, PR) { continue }
            let g = now.feeds[j].level * db(-20) * volume.music
            for i in 0..<c {
                FL[i] += PL[i] * g
                FR[i] += PR[i] * g
            }
        }
    }
    /// Both sides of a recording from two directions of the world: strengths and brightness for either ear, no delays, because the recording has its own.
    mutating func surround(
        _ g: inout SIMD4<Float>, _ dim: inout SIMD4<Float>, _ l: Buf, _ r: Buf, _ c: Int, _ a: V2, _ b: V2, _ f: V2, _ right: V2,
        _ gain: Float,
        _ top: Float
    ) {
        let sa = simd_dot(a, right), sb = simd_dot(b, right), behind = max(0, -simd_dot(a + b, f)) * 0.25
        let want = SIMD4<Float>(1 - 0.75 * max(0, sa), 1 - 0.75 * max(0, sb), 1 - 0.75 * max(0, -sa), 1 - 0.75 * max(0, -sb)) * gain * 0.80
        let k0 = pole(top * (1 - behind)), dg = (want - g) / Float(c)
        for i in 0..<c {
            g += dg
            let x = SIMD4<Float>(l[i], r[i], l[i], r[i])
            dim += (x - dim) * k0
            let y = dim * g
            WL[i] += y.x + y.y
            WR[i] += y.z + y.w
        }
    }

    mutating func grainBlock(_ g: UnsafeMutablePointer<Grain>, _ c: Int, _ f: V2, _ r: V2) {
        var q = g.pointee
        let h = q.h, from = q.pos < 0 ? Int(-q.pos) : 0
        if q.pos < 0 { q.pos = 0 }
        // recordings may begin in the middle of their background
        let climb: Float = 1 / 88
        let clip = h.clip!, flat = !h.placed, on = only & (h.life ? 264 : 1032) != 0 || h.cls <= 0
        var gl = h.gain, gr = h.gain, tl: Float = 0, tr: Float = 0, cl: Float = 1, cr: Float = 1, dist: Float = 1
        if flat {
            if h.dull < 19000 {
                cl = pole(h.dull)
                cr = cl
            }
        } else {
            let rel = h.p - ear, e = Space.ears(simd_dot(rel, r), simd_dot(rel, f), h.occ, h.dull),
                k =
                    (h.cls >= 3 ? duck * duck0 : (h.cls == 0 ? 1 : duck0))
                    * (h.life ? 1 + (db(Balance.lift) - 1) * Balance.near(e.d) * need : 1)
            dist = e.d
            q.h.p += h.v * (Float(c) / SR)
            gl = e.gl * h.gain * k
            gr = e.gr * h.gain * k
            tl = e.tl * h.rate
            tr = e.tr * h.rate
            cl = pole(e.fl)
            cr = pole(e.fr)
        }
        q.heard = max(gl, gr) * h.level / max(h.gain, 1e-12)
        if h.life && dist < 20 && need > 0 { life = max(life, q.heard) }
        if q.first {
            q.first = false
            q.gl = gl
            q.gr = gr
            q.tl = tl
            q.tr = tr
            q.cl = cl
            q.cr = cr
        }
        let k = 1 / Float(c), jl = (gl - q.gl) * k, jr = (gr - q.gr) * k, il = (tl - q.tl) * k, ir = (tr - q.tr) * k, ul = (cl - q.cl) * k,
            ur = (cr - q.cr) * k, out: Float = 1 / (0.005 * SR), last = Int(h.n) - 2
        let A = flat ? FL : (h.cls == 2 ? NL : WL), B = flat ? FR : (h.cls == 2 ? NR : WR),
            snd = flat ? 0 : h.gain * h.echo * Space.fall(dist) * dist.squareRoot() * 0.7 * (1 - 0.35 * h.occ),
            wl = flat ? 0 : h.gain * h.wall * Space.fall(max(dist, 2)) * 1.6
        @inline(__always) func at(_ p: Double) -> Float {
            if p < 0 { return 0 }
            let i = Int(p)
            if i > last { return 0 }
            let t = Float(p - Double(i)), y1 = Float(clip[i])
            if t == 0 { return y1 }
            let y0 = i > 0 ? Float(clip[i - 1]) : 0, y2 = Float(clip[i + 1]), y3 = i < last ? Float(clip[i + 2]) : 0
            let c1 = 0.5 * (y2 - y0), c2 = y0 - 2.5 * y1 + 2 * y2 - 0.5 * y3, c3 = 0.5 * (y3 - y0) + 1.5 * (y1 - y2)
            return ((c3 * t + c2) * t + c1) * t + y1
        }
        var e2: Float = 0
        for i in from..<c {
            q.gl += jl
            q.gr += jr
            q.tl += il
            q.tr += ir
            q.cl += ul
            q.cr += ur
            if q.dying {
                q.fade -= out
                if q.fade <= 0 { break }
            }
            if q.rise < 1 { q.rise = min(1, q.rise + climb) }
            let e = q.fade * q.rise, a = at(q.pos - Double(q.tl)) * e, b = at(q.pos - Double(q.tr)) * e
            q.a1 += (a * q.gl - q.a1) * q.cl
            q.b1 += (b * q.gr - q.b1) * q.cr
            q.a2 += (q.a1 - q.a2) * min(1, q.cl * 1.35)
            q.b2 += (q.b1 - q.b2) * min(1, q.cr * 1.35)
            if on {
                A[i] += q.a2
                B[i] += q.b2
                if snd > 0 {
                    S[i] += a * snd
                    E[i] += a * wl
                }
            }
            e2 += q.a2 * q.a2 + q.b2 * q.b2
            q.pos += Double(h.rate)
        }
        if h.event && !flat { evp += e2 }
        if q.pos >= q.end + 34 || q.fade <= 0 { q.live = false }
        g.pointee = q
    }

    /// brings a recording that is stored at 0 LUFS to the loudness of the noise it replaces
    static let bedTrim: Float = 1.27
    /// The hum of the city: four far sources fixed to the world, so the busy street stays where it is when you turn round.
    mutating func bed(_ c: Int, _ f: V2, _ r: V2, _ dt: Float, _ back: Float) {
        if only & 2 == 0 { return }
        // Recordings of the place take over as soon as they arrive; the noise stays 12 dB below, so that no seam and no gap is ever heard
        var filled: Float = 0
        for i in 0..<(4 * c) { beds[i] = 0 }
        for k in Feeds.town..<(Feeds.town + 2) {
            let l0 = feedLevel[k], d = now.feeds[k]
            feedLevel[k] += ((d.reel < 0 ? 0 : d.level) - l0) * min(1, dt / 0.25)
            if d.reel < 0 || (l0 < 1e-5 && d.level <= 0) { continue }
            if !hear(k, c, PL, PR, old: (QL, QR)) {
                feedLevel[k] = 0
                continue
            }
            // left from the north, right from the east; south and west hear the same a second later: four sides out of two, none like the other
            let g = (feedLevel[k] - l0) / Float(c)
            for i in 0..<c {
                let m = l0 + g * Float(i)
                beds[i] += PL[i] * m
                beds[c + i] += PR[i] * m
                beds[2 * c + i] += QL[i] * m
                beds[3 * c + i] += QR[i] * m
            }
            filled += feedLevel[k] * feedLevel[k]
        }
        covered += (min(1, filled) - covered) * min(1, dt / 0.25)
        let glue = 1 - (1 - db(-12)) * covered, some = covered > 1e-4
        for i in 0..<4 {
            let q = side + i, dir = i == 0 ? V2(0, -1) : (i == 1 ? V2(1, 0) : (i == 2 ? V2(0, 1) : V2(-1, 0))), sd = simd_dot(dir, r),
                fr = simd_dot(dir, f), far = now.far[i]
            q.pointee.level += (now.bed[i] - q.pointee.level) * min(1, dt / 0.25)
            let lv = q.pointee.level * duck * duck0 * volume.surroundings * numb
            if lv < 1e-6 { continue }
            let rec = lv * back * Core.bedTrim, dim = pole(15000 * expf(-1.1 * far)), y0 = beds + i * c
            q.pointee.a.set(70, 0.5)
            q.pointee.b.set(230, 0.45)
            q.pointee.c.set(850, 0.45)
            q.pointee.d.set(2600, 0.5)
            q.pointee.e.set(1700, 0.35)
            // slow life in every band, then the ears: what comes from the right is late and dull on the left
            let w0 = db(3.2 * q.pointee.w.0.go(&q.pointee.n, 0.25, dt)), w1 = db(3.6 * q.pointee.w.1.go(&q.pointee.n, 0.35, dt)),
                w2 = db(4.2 * q.pointee.w.2.go(&q.pointee.n, 0.5, dt)), w3 = db(5 * q.pointee.w.3.go(&q.pointee.n, 0.6, dt))
            let
                want =
                    SIMD4<Float>(1.75 * w0, 1.25 * w1, 0.90 * w2 * (1.12 - 0.3 * far), 0.20 * w3 * (1.35 - 0.95 * far))
                    * SIMD4(back.squareRoot(), back, back * back.squareRoot(), back * back.squareRoot()) * lv * 0.83 * glue,
                dg = (want - q.pointee.g) / Float(c)
            let l = max(0, sd), rr = max(0, -sd), itd = 0.0875 / 343 * SR * (asinf(max(-1, min(1, sd))) + sd),
                top: Float = 12000 * (fr < 0 ? 1 + 0.25 * fr : 1), c0 = pole(top * (1 - 0.88 * l)), c1 = pole(top * (1 - 0.88 * rr)),
                h0 = 1 - 0.40 * l, h1 = 1 - 0.40 * rr
            q.pointee.cl += (c0 - q.pointee.cl) * 0.3
            q.pointee.cr += (c1 - q.pointee.cr) * 0.3
            let e0 = (max(0, itd) - q.pointee.tl) / Float(c), e1 = (max(0, -itd) - q.pointee.tr) / Float(c),
                a0 = (h0 - q.pointee.gl) / Float(c), a1 = (h1 - q.pointee.gr) / Float(c)
            for j in 0..<c {
                q.pointee.g += dg
                q.pointee.tl += e0
                q.pointee.tr += e1
                q.pointee.gl += a0
                q.pointee.gr += a1
                let z = q.pointee.n.pink(), g = q.pointee.g, u = q.pointee.e.band(q.pointee.n2.pink()) * (g.z + g.w) * 0.62
                var y = q.pointee.a.band(z) * g.x + q.pointee.b.band(z) * g.y + q.pointee.c.band(z) * g.z + q.pointee.d.band(z) * g.w
                if some {
                    tint[i] += (y0[j] - tint[i]) * dim
                    y += tint[i] * rec
                }
                q.pointee.line[q.pointee.k & 63] = y
                @inline(__always) func t(_ e: Float) -> Float {
                    let p = Float(q.pointee.k) - e, b = floorf(p), a = q.pointee.line[Int(b) & 63]
                    return a + (q.pointee.line[(Int(b) + 1) & 63] - a) * (p - b)
                }
                let a = e0 == 0 && q.pointee.tl == 0 ? y : t(q.pointee.tl), b = e1 == 0 && q.pointee.tr == 0 ? y : t(q.pointee.tr)
                q.pointee.k &+= 1
                q.pointee.sl += ((a + u) * q.pointee.gl - q.pointee.sl) * q.pointee.cl
                q.pointee.sr += ((b - u) * q.pointee.gr - q.pointee.sr) * q.pointee.cr
                WL[j] += q.pointee.sl
                WR[j] += q.pointee.sr
            }
            if q.pointee.k > 4096 { q.pointee.k -= 4096 }
        }
        if now.wind > 0.0001 {
            let g = now.wind * volume.surroundings * (1 + 0.6 * gust.go(&n, 0.35, dt)) * duck * numb
            air.0.set(190, 0.5)
            air.1.set(190, 0.5)
            for i in 0..<c {
                WL[i] += air.0.band(n.pink()) * g
                WR[i] += air.1.band(n.pink()) * g
            }
        }
    }

    mutating func rainfall(_ c: Int, _ dt: Float, _ back: Float) {
        if only & 4 == 0 { return }
        let rec = hear(Feeds.rain, c, PL, PR)
        wetness += ((rec ? 1 : 0) - wetness) * min(1, dt / 0.8)
        let r0 = rg * wetness * 0.9, d = (now.rain * duck * back * volume.surroundings - rg) / Float(c), thin = 1 - 0.72 * wetness
        if rec {
            for i in 0..<c {
                WL[i] += PL[i] * r0
                WR[i] += PR[i] * r0
            }
        }
        rl.0.set(620, 0.45)
        rr.0.set(620, 0.45)
        rl.1.set(1900, 0.45)
        rr.1.set(1900, 0.45)
        rl.2.set(5200, 0.5)
        rr.2.set(5200, 0.5)
        for i in 0..<c {
            rg += d
            let m = nr.f() * 0.35, a = nr.pink() + m, b = nr2.pink() + m
            WL[i] += (rl.0.band(a) * 0.42 + rl.1.band(a) * 0.62 + rl.2.band(a) * 0.50) * rg * thin
            WR[i] += (rr.0.band(b) * 0.42 + rr.1.band(b) * 0.62 + rr.2.band(b) * 0.50) * rg * thin
        }
        // single drops within six metres
        var due = now.drops * dt
        while due > 0 {
            if nr.u() > due { break }
            due -= 1
            let q = 0.5 + 5.5 * nr.u().squareRoot(), sd = nr.f(), z = nr.u(), g = now.dropGain * (0.25 + 1.9 * z * z * z) / max(q, 0.8) * 9,
                k = Int(nr.u() * 23.9) + (nr.u() < now.dropHard ? 0 : 24), p = drop + k * 512, at = ringW + Int(nr.u() * Float(c)),
                itd = Int(sd * 28), gl = g * (1 - 0.55 * max(0, sd)), gr = g * (1 + 0.55 * min(0, sd))
            let a = at + max(0, itd), b = at + max(0, -itd)
            for i in 0..<512 {
                ring[(a + i) & 8191] += p[i] * gl
                ringR[(b + i) & 8191] += p[i] * gr
            }
        }
        quietRing(c)
    }
    mutating func quietRing(_ c: Int) {
        for i in 0..<c {
            let k = (ringW + i) & 8191
            WL[i] += ring[k] * duck * volume.surroundings
            WR[i] += ringR[k] * duck * volume.surroundings
            ring[k] = 0
            ringR[k] = 0
        }
        ringW += c
        if ringW > 1 << 24 { ringW -= 1 << 24 }
    }
}

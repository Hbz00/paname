import Foundation
import Accelerate
import simd

/// Measures sound, because the tests must never play any: loudness, spectrum, clicks, repetition, stereo picture, echo.
struct Sound {
    var l: [Float] = [], r: [Float] = []
    var secs: Float { Float(l.count) / SR }
    var mono: [Float] {
        var o = [Float](repeating: 0, count: l.count)
        vDSP_vadd(l, 1, r, 1, &o, 1, vDSP_Length(l.count))
        var k: Float = 0.5
        vDSP_vsmul(o, 1, &k, &o, 1, vDSP_Length(o.count))
        return o
    }
    func cut(_ a: Float, _ b: Float) -> Sound {
        let i = max(0, Int(a * SR)), j = min(l.count, Int(b * SR))
        return i < j ? Sound(l: Array(l[i..<j]), r: Array(r[i..<j])) : Sound()
    }
    func write(_ path: String) {
        var d = Data(capacity: 44 + l.count * 4)
        func u32(_ v: Int) { withUnsafeBytes(of: UInt32(v).littleEndian) { d.append(contentsOf: $0) } }
        func u16(_ v: Int) { withUnsafeBytes(of: UInt16(v).littleEndian) { d.append(contentsOf: $0) } }
        d.append("RIFF".data(using: .ascii)!)
        u32(36 + l.count * 4)
        d.append("WAVEfmt ".data(using: .ascii)!)
        u32(16)
        u16(1)
        u16(2)
        u32(44100)
        u32(176400)
        u16(4)
        u16(16)
        d.append("data".data(using: .ascii)!)
        u32(l.count * 4)
        var q = [Int16](repeating: 0, count: l.count * 2)
        for i in l.indices {
            q[i * 2] = Int16(max(-1, min(1, l[i])) * 32767)
            q[i * 2 + 1] = Int16(max(-1, min(1, r[i])) * 32767)
        }
        q.withUnsafeBytes { d.append(contentsOf: $0) }
        try? d.write(to: URL(fileURLWithPath: path))
    }

    // MARK: loudness
    /// mean square after the loudness weighting in pieces of 0.1 s, both sides added
    var power: [Float] {
        var a = Weight(), b = Weight(), o: [Float] = [], s: Float = 0, n = 0
        for i in l.indices {
            let x = a.f(l[i]), y = b.f(r[i])
            s += x * x + y * y
            n += 1
            if n == 4410 {
                o.append(s / 4410)
                s = 0
                n = 0
            }
        }
        return o
    }
    /// the same, evened out over n pieces to either side
    func evened(_ n: Int) -> [Float] {
        let p = power
        var o: [Float] = []
        for i in p.indices {
            let a = max(0, i - n), b = min(p.count - 1, i + n)
            var s: Float = 0
            for j in a...b { s += p[j] }
            o.append(s / Float(b - a + 1))
        }
        return o
    }
    static func lu(_ p: Float) -> Float { -0.691 + 10 * log10(max(p, 1e-12)) }
    /// integrated loudness with the two gates of the standard
    private static func fours(_ p: [Float]) -> [Float] {
        if p.count < 4 { return p }
        return (0...(p.count - 4)).map { (i: Int) -> Float in
            let s: Float = p[i] + p[i + 1] + p[i + 2] + p[i + 3]
            return s / 4
        }
    }
    var lufs: Float {
        let b = Sound.fours(power).filter { Sound.lu($0) > -70 }
        if b.isEmpty { return -99 }
        let g = Sound.lu(b.reduce(0, +) / Float(b.count)) - 10, c = b.filter { Sound.lu($0) > g }
        return Sound.lu(c.reduce(0, +) / Float(max(1, c.count)))
    }
    /// loudest 0.4 s
    var top: Float { Sound.lu(Sound.fours(power).max() ?? 0) }
    /// levels of whole seconds that are exceeded 10 and 90 percent of the time
    var spread: (Float, Float) {
        let p = power
        let s = stride(from: 0, to: p.count - 9, by: 10).map { i in Sound.lu(p[i..<i + 10].reduce(0, +) / 10) }.sorted()
        return s.isEmpty ? (0, 0) : (s[min(s.count - 1, Int(Float(s.count) * 0.9))], s[Int(Float(s.count) * 0.1)])
    }
    var peak: Float {
        var a: Float = 0, b: Float = 0
        vDSP_maxmgv(l, 1, &a, vDSP_Length(l.count))
        vDSP_maxmgv(r, 1, &b, vDSP_Length(r.count))
        return max(a, b)
    }
    /// peak between the samples, four times finer
    var truePeak: Float {
        var m: Float = 0
        for x in [l, r] {
            for i in 3..<max(3, x.count - 4) where abs(x[i]) > 0.3 {
                m = max(m, abs(x[i]))
                for f in [Float(0.25), 0.5, 0.75] {
                    var s: Float = 0, w: Float = 0
                    for k in -3...4 {
                        let t = f - Float(k), q = abs(t) < 1e-5 ? 1 : sin(.pi * t) / (.pi * t) * cos(.pi * t / 9)
                        s += x[i + k] * q
                        w += q
                    }
                    m = max(m, abs(s / w))
                }
            }
        }
        return max(m, peak)
    }
    var finite: Bool { l.allSatisfy(\.isFinite) && r.allSatisfy(\.isFinite) }

    // MARK: spectrum
    static let N = 8192, fft = vDSP_create_fftsetup(13, 2)!
    static func spec(_ x: ArraySlice<Float>) -> [Float] {
        let n = vDSP_Length(N)
        var w = [Float](repeating: 0, count: N)
        vDSP_hann_window(&w, n, 0)
        var y = [Float](repeating: 0, count: N)
        vDSP_vmul(Array(x), 1, w, 1, &y, 1, n)
        var re = [Float](repeating: 0, count: N / 2), im = re, m = re
        re.withUnsafeMutableBufferPointer { a in
            im.withUnsafeMutableBufferPointer { b in
                var s = DSPSplitComplex(realp: a.baseAddress!, imagp: b.baseAddress!)
                y.withUnsafeBytes { vDSP_ctoz($0.bindMemory(to: DSPComplex.self).baseAddress!, 2, &s, 1, n / 2) }
                vDSP_fft_zrip(fft, &s, 1, 13, FFTDirection(FFT_FORWARD))
                s.imagp[0] = 0
                vDSP_zvmags(&s, 1, &m, 1, n / 2)
            }
        }
        return m
    }
    static func dB(_ x: Float) -> Float { 10 * log10(max(x, 1e-14)) }
    static func mean(_ x: [Float]) -> [Float] {
        var o = [Float](repeating: 0, count: N / 2), c: Float = 0
        for i in stride(from: 0, through: x.count - N, by: N / 2) {
            let s = spec(x[i..<i + N])
            vDSP_vadd(o, 1, s, 1, &o, 1, vDSP_Length(N / 2))
            c += 1
        }
        let k = 2 / Float(N) / Float(N) * 2.667 / max(c, 1)
        return o.map { $0 * k }
    }
    static let bands: [Float] = [31.5, 63, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]
    static func sum(_ s: [Float], _ lo: Float, _ hi: Float) -> Float {
        let a = max(1, Int(lo * Float(N) / SR)), b = min(N / 2, max(a + 1, Int(hi * Float(N) / SR)))
        return s[a..<b].reduce(0, +)
    }
    /// octave bands from 31.5 Hz to 16 kHz in dB
    var octaves: [Float] {
        let s = Sound.mean(mono)
        return Sound.bands.map { Sound.dB(Sound.sum(s, $0 / 1.414, $0 * 1.414)) }
    }
    func band(_ lo: Float, _ hi: Float) -> Float { Sound.dB(Sound.sum(Sound.mean(mono), lo, hi)) }
    /// dB an octave from 125 to 4000 Hz
    var slope: Float {
        let o = octaves[2...7].map { $0 }, m = o.reduce(0, +) / 6
        return (0..<6).map { (Float($0) - 2.5) * (o[$0] - m) }.reduce(0, +) / 17.5
    }
    var shape: String {
        let o = octaves
        return o.map { String(format: "%.0f", $0 - o[5]) }.joined(separator: " ")
    }

    /// Share of the tenths of a second in which this sound comes within `under` dB of another one, or above it, in at least one octave over 500 Hz: how often it can be made out.
    func stands(over o: Sound, _ under: Float = 6) -> Float {
        let n = min(l.count, o.l.count) / 4410
        if n == 0 { return 0 }
        var hit = [Bool](repeating: false, count: n)
        for lo in [Float(500), 1000, 2000, 4000] {
            func e(_ x: Sound) -> [Float] {
                var m = x.mono
                Sound.pass(&m, lo, lo * 2)
                return (0..<n).map {
                    var q: Float = 0
                    vDSP_svesq(Array(m[($0 * 4410)..<($0 * 4410 + 4410)]), 1, &q, 4410)
                    return q
                }
            }
            let a = e(self), b = e(o)
            for i in 0..<n where 10 * log10(max(a[i], 1e-12) / max(b[i], 1e-12)) > -under { hit[i] = true }
        }
        return Float(hit.filter { $0 }.count) / Float(n) * 100
    }

    // MARK: movement, clicks, repetition
    static func corr(_ a: ArraySlice<Float>, _ b: ArraySlice<Float>) -> Float {
        var ab: Float = 0, aa: Float = 0, bb: Float = 0
        let n = vDSP_Length(min(a.count, b.count))
        a.withUnsafeBufferPointer { p in
            b.withUnsafeBufferPointer { q in
                vDSP_dotpr(p.baseAddress!, 1, q.baseAddress!, 1, &ab, n)
                vDSP_svesq(p.baseAddress!, 1, &aa, n)
                vDSP_svesq(q.baseAddress!, 1, &bb, n)
            }
        }
        return ab / max((aa * bb).squareRoot(), 1e-20)
    }
    /// loudness curve, 200 values a second, in dB
    func curve(_ x: [Float]? = nil, hop: Int = 220) -> [Float] {
        let m = x ?? mono
        return stride(from: 0, to: m.count - hop, by: hop).map { i in
            var e: Float = 0
            m.withUnsafeBufferPointer { vDSP_rmsqv($0.baseAddress! + i, 1, &e, vDSP_Length(hop)) }
            return 20 * log10(e + 1e-6)
        }
    }
    /// how well the loudness curve matches itself later on: best match and its time
    func again(_ from: Float = 0.5, _ to: Float = 12) -> (Float, Float) {
        let c = curve(), m = c.reduce(0, +) / Float(max(1, c.count)), z = c.map { $0 - m }
        var best: Float = 0, at = 0
        for lag in stride(from: Int(from * 200.45), to: min(Int(to * 200.45), z.count * 2 / 3), by: 1) {
            let k = Sound.corr(z[0..<(z.count - lag)], z[lag...])
            if k > best {
                best = k
                at = lag
            }
        }
        return (best, Float(at) / 200.45)
    }
    /// strength of the movement of loudness between two rates (Hz)
    func moves(_ lo: Float, _ hi: Float, _ x: [Float]? = nil) -> Float {
        let c = curve(x).map { powf(10, $0 / 20) }, m = c.reduce(0, +) / Float(c.count)
        var s: Float = 0
        var f = lo
        while f < hi {
            var a: Float = 0, b: Float = 0
            for i in c.indices {
                let p = 2 * .pi * f * Float(i) / 200.45
                a += (c[i] / m - 1) * cos(p)
                b += (c[i] / m - 1) * sin(p)
            }
            s += (a * a + b * b) / Float(c.count * c.count) * 4
            f += 1 / secs
        }
        return s.squareRoot()
    }
    /// places where the wave jumps by much more than its surroundings do
    func clicks(_ k: Float = 8) -> Int {
        var n = 0
        for x in [l, r] {
            let w = 882
            var i = w
            while i < x.count - w {
                var s: Float = 0, m: Float = 0, at = i
                for j in (i - w / 2)..<(i + w / 2) {
                    let d = x[j] - x[j - 1]
                    s += d * d
                    if abs(d) > m {
                        m = abs(d)
                        at = j
                    }
                }
                let sd = (s / Float(w)).squareRoot()
                if m > k * sd && m > 0.004 && at >= i - w / 4 && at < i + w / 4 { n += 1 }
                i += w / 2
            }
        }
        return n
    }
    var match: Float { Sound.corr(l[...], r[...]) }
    func match(_ lo: Float, _ hi: Float) -> Float {
        var a = l, b = r
        Sound.pass(&a, lo, hi)
        Sound.pass(&b, lo, hi)
        return Sound.corr(a[...], b[...])
    }
    static func pass(_ x: inout [Float], _ lo: Float, _ hi: Float) {
        for _ in 0..<2 {
            var h = SVF(), g = SVF()
            h.set(lo, 0.7)
            g.set(hi, 0.7)
            for i in x.indices { x[i] = g.low(h.high(x[i])) }
        }
    }
    var crest: Float {
        let m = mono
        var e: Float = 0, p: Float = 0
        vDSP_rmsqv(m, 1, &e, vDSP_Length(m.count))
        vDSP_maxmgv(m, 1, &p, vDSP_Length(m.count))
        return 20 * log10(max(p, 1e-9) / max(e, 1e-9))
    }
    var line: String {
        let s = spread, a = again()
        return String(
            format:
                "%6.1f LUFS  top %6.1f  peak %5.1f dB  L10-L90 %4.1f  crest %4.1f  slope %5.1f  repeats %.2f at %.1f s  left-right %.2f  clicks %d\n      octaves 31..16k against 1k: %@",
            lufs, top, 20 * log10(peak), s.0 - s.1, crest, slope, a.0, a.1, match, clicks(), shape)
    }
}

/// The game's mixer without the game: time runs as fast as the processor allows, sixty pictures a second.
final class Bench {
    let mx: Mixer, bank: Bank
    var t: Float = 0, cost: [Double] = []
    let l = buf(1024), r = buf(1024)
    static let
        store: Bank = {
            let b = Bank()
            b.fill()
            return b
        }(),
        levels = Mixer.tune()
    /// free: the slow hand on the volume works as in the game
    init(seed: UInt32 = 1, free: Bool = false) {
        mx = Mixer(seed: seed)
        bank = Bench.store
        mx.tuned(Bench.levels)
        if !free { mx.hand = 1 }
        for k in 0..<2 { if let c = bank.all(.murmur, k).first { mx.crowd(k, c) } }
        mx.frame.pointee.room.level = 0
    }
    func run(_ secs: Float, _ step: (Float) -> Void = { _ in }) -> Sound {
        var o = Sound()
        o.l.reserveCapacity(Int(secs * SR))
        o.r.reserveCapacity(Int(secs * SR))
        var u: Float = 0
        while u < secs {
            step(u)
            mx.commit()
            let a = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
            mx.render(l, r, 735)
            cost.append(Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - a) / 1000 * 512 / 735)
            o.l.append(contentsOf: UnsafeBufferPointer(start: l, count: 735))
            o.r.append(contentsOf: UnsafeBufferPointer(start: r, count: 735))
            u += 1 / 60
            t += 1 / 60
        }
        return o
    }
    func hit(
        _ s: Snd, _ sub: Int = 0, _ p: V2? = nil, dB: Float = 70, echo: Float = 0.3, wall: Float = 0, cls: Int32 = 3, brief: Bool = false,
        stun: Bool = false
    ) {
        guard let c = bank.pick(s, sub) else { return }
        mx.add(
            Hit(
                clip: c.p, n: c.n, rate: c.rate, gain: c.gain * loud(dB), placed: p != nil, p: p ?? .zero, echo: echo, wall: wall, cls: cls,
                level: loud(dB), brief: brief, lead: c.lead, stun: stun))
    }
}

/// Everything the game told the mixer, picture by picture, in a file: the balance can then be worked on without the game (`--sound <folder> tape:<file>`).
final class Tape {
    static let F = MemoryLayout<Frame>.stride, E = MemoryLayout<Emitter>.stride, H = MemoryLayout<Hit>.stride
    var d = Data()
    let bank: Bank
    private var known: [UnsafePointer<Int16>: (Int, Int)] = [:]
    init(_ b: Bank) { bank = b }
    func take(_ m: Mixer) {
        withUnsafeBytes(of: m.frame.pointee) { d.append(contentsOf: $0) }
        d.append(Data(count: Tape.F - MemoryLayout<Frame>.size))
        let f = m.frame.pointee
        d.append(UnsafeBufferPointer(start: m.slot, count: Int(f.slots)).withMemoryRebound(to: UInt8.self) { Data($0) })
        for i in 0..<Int(f.hits) {
            var h = m.hit[i], w: (Int32, Int32) = (-1, 0)
            if let c = h.clip {
                if known[c] == nil { known[c] = bank.whose(c) ?? (-1, 0) }
                w = (Int32(known[c]!.0), Int32(known[c]!.1))
            }
            h.clip = nil
            withUnsafeBytes(of: w) { d.append(contentsOf: $0) }
            withUnsafeBytes(of: h) { d.append(contentsOf: $0) }
            d.append(Data(count: Tape.H - MemoryLayout<Hit>.size))
        }
    }
    /// what was asked for: how often, from how far, how loud at the ear
    static func list(_ path: String) {
        guard let d = try? Data(contentsOf: URL(fileURLWithPath: path)) else { return }
        var at = 0, t: Float = 0, q: [String: (Int, Int, Float, Float)] = [:], busy = Set<Int>()
        d.withUnsafeBytes { p in
            while at + F <= d.count {
                let f = p.loadUnaligned(fromByteOffset: at, as: Frame.self)
                at += F + Int(f.slots) * E
                for _ in 0..<Int(f.hits) {
                    let w = p.loadUnaligned(fromByteOffset: at, as: (Int32, Int32).self),
                        h = p.loadUnaligned(fromByteOffset: at + 8, as: Hit.self)
                    at += 8 + H
                    if w.0 < 0 { continue }
                    let r = h.placed ? simd_distance(h.p, f.ear) : 0,
                        L = 20 * log10f(max(h.level * Space.fall(max(r, 1)) * (1 - 0.7 * h.occ), 1e-9)) + 93,
                        n = "\(Snd(rawValue: (Int(w.0) & 4095) / 32)!)"
                    var o = q[n] ?? (0, 0, 0, -99)
                    o.0 += 1
                    if r < 12 {
                        o.1 += 1
                        if h.life { busy.insert(Int(t * 2)) }
                    }
                    o.2 += r
                    o.3 = max(o.3, L)
                    q[n] = o
                }
                t += 1 / 60
            }
        }
        print(
            "   \((path as NSString).lastPathComponent) \(Int(t)) s; half seconds with near life within 12 m: \(busy.count * 50 / max(1, Int(t))) %; "
                + q.sorted { $0.value.0 > $1.value.0 }.map {
                    "\($0.key) \($0.value.0) (\($0.value.1) near, middle \(Int($0.value.2 / Float($0.value.0))) m, top \(Int($0.value.3)) dB)"
                }.joined(separator: ", "))
    }
    /// plays a file through mixers; each gives a sound
    static func play(_ path: String, _ bank: Bank, _ ms: [Mixer]) -> [Sound] {
        guard let d = try? Data(contentsOf: URL(fileURLWithPath: path)) else {
            print("no tape \(path)")
            return []
        }
        var o = [Sound](repeating: Sound(), count: ms.count), at = 0
        let l = buf(1024), r = buf(1024)
        d.withUnsafeBytes { p in
            while at + F <= d.count {
                let f = p.loadUnaligned(fromByteOffset: at, as: Frame.self)
                at += F
                let e = (0..<Int(f.slots)).map { p.loadUnaligned(fromByteOffset: at + $0 * E, as: Emitter.self) }
                at += e.count * E
                var hs: [Hit] = []
                for _ in 0..<Int(f.hits) {
                    let w = p.loadUnaligned(fromByteOffset: at, as: (Int32, Int32).self)
                    var h = p.loadUnaligned(fromByteOffset: at + 8, as: Hit.self)
                    at += 8 + H
                    if h.cls <= 2 { h.life = false }
                    if w.0 >= 0, let c = bank.clip(Int(w.0), Int(w.1)) {
                        h.clip = c.p
                        hs.append(h)
                    }
                }
                for (i, m) in ms.enumerated() {
                    m.frame.pointee = f
                    for (k, x) in e.enumerated() { m.slot[k] = x }
                    for (k, x) in hs.enumerated() { m.hit[k] = x }
                    m.frame.pointee.hits = Int32(hs.count)
                    m.commit()
                    m.render(l, r, 735)
                    o[i].l.append(contentsOf: UnsafeBufferPointer(start: l, count: 735))
                    o[i].r.append(contentsOf: UnsafeBufferPointer(start: r, count: 735))
                }
            }
        }
        return o
    }
}

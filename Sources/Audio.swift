import Foundation
import AVFoundation
import simd

/// What you hear comes from recordings (`SoundPack`), and where there is none it is made in code. This class stands between the game and the `Mixer`, which does the work on the audio thread:
/// it opens the loudspeaker, keeps the store of short sounds, the music and the radio, and turns wishes of the game ("a door, there") into placed sounds.
/// `SoundScene` tells the mixer sixty times a second what is going on in the street.
final class Audio {
    enum S: CaseIterable { case horn, crash, punch, shot, ding, cash, boom, whoosh, door, fail, win, step, shout, tick }
    let engine = AVAudioEngine()
    let fmt = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!
    let mixer = Mixer(seed: 75), bank = Bank()
    private(set) lazy var music = Music(mixer)
    /// the three stations of the radio, made in code; one that the pack has as a recording is left out
    private(set) var stations: [Station?] = [nil, nil, nil]
    static var names: [String] {
        [L("Radio éteinte", "Radio off"), "Radio Zinc 88.2 · valse musette", "Nuit Filtrée 94.1 · house", "Trottoir FM 101.7 · lo-fi"]
    }
    var station = 0, enabled = true
    private(set) var scene: SoundScene?
    private var signs: [S: Snip] = [:]
    /// the pack has been looked for; every short sound is there
    let opened = DispatchGroup(), filled = DispatchGroup()

    /// silent: everything runs, but no device is opened; memory: the whole way to the loudspeaker, only that the last step writes into memory. Both for tests.
    init(silent: Bool, memory: Bool = false) {
        enabled = !silent
        // the plain signals of the game keep their old sound and loudness
        for s in [S.ding, .cash, .fail, .win, .tick] {
            let b = effect(s), n = Int(b.frameLength), p = UnsafeMutablePointer<Int16>.allocate(capacity: n)
            for i in 0..<n { p[i] = Int16(max(-1, min(1, b.floatChannelData![0][i])) * 32700) }
            signs[s] = Snip(p: UnsafePointer(p), n: Int32(n), rate: 1, gain: 1 / 32700)
        }
        mixer.bank = bank
        filled.enter()
        opened.enter()
        DispatchQueue.global(qos: .utility).async { [mixer, bank, filled, opened] in
            bank.load(SoundPack.open())
            opened.leave()
            mixer.tuned(Mixer.tune())
            bank.fill()
            for k in 0..<2 { if let c = bank.all(.murmur, k).first { mixer.crowd(k, c) } }
            filled.leave()
        }
        if silent { return }
        let src = Audio.source(mixer, fmt)
        engine.attach(src)
        engine.connect(src, to: engine.mainMixerNode, format: fmt)
        if memory { try? engine.enableManualRenderingMode(.offline, format: fmt, maximumFrameCount: 1024) }
        resume()
        // macOS stops the engine when headphones are plugged in or the output changes; the new output may want another sample rate, so it is connected anew
        NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            guard let self, !self.engine.isRunning else { return }
            self.engine.connect(self.engine.mainMixerNode, to: self.engine.outputNode, format: nil)
            self.changes += 1
            self.resume()
        }
        if !memory { broadcast() }
    }
    /// starts the sound system; replaced in a test that makes it fail
    lazy var ignite: () throws -> Void = { [engine] in try engine.start() }
    /// what went wrong with the loudspeaker, also in the system log
    private(set) var trouble: [String] = [], tries = 0, changes = 0
    /// composes the three stations beside the game
    func broadcast(_ done: @escaping () -> Void = {}) {
        DispatchQueue.global(qos: .utility).async { [weak self, opened, bank] in
            opened.wait()
            for k in 0..<3 where bank.pack.map({ $0.reel("radio.\(k)") < 0 }) ?? true {
                guard let b = self?.compose(k) else { return }
                let s = Station(b)
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.stations[k] = s
                    self.mixer.station(k, s.l, s.r, s.n)
                }
            }
            DispatchQueue.main.async(execute: done)
        }
    }
    /// a finished piece in 16 bit, which takes half the memory
    struct Station {
        let l: UnsafePointer<Int16>, r: UnsafePointer<Int16>, n: Int
        init(_ b: AVAudioPCMBuffer) {
            n = Int(b.frameLength)
            func short(_ x: UnsafePointer<Float>, _ n: Int) -> UnsafePointer<Int16> {
                let p = UnsafeMutablePointer<Int16>.allocate(capacity: n)
                for i in 0..<n { p[i] = Int16(max(-1, min(1, x[i])) * 32767) }
                return UnsafePointer(p)
            }
            l = short(b.floatChannelData![0], n)
            r = short(b.floatChannelData![1], n)
        }
    }
    /// Long recordings can be asked for as soon as the pack is open; that happens beside the game. Tests without a loudspeaker run faster than time, so there the disk is read in between.
    private func thread() {
        guard mixer.streams == nil, let p = bank.pack else { return }
        let s = Streams(p)
        mixer.pump = !enabled
        mixer.streams = s
        if enabled { s.start() }
    }
    func render(_ dur: Float, _ f: (Float, inout RNG) -> Float) -> AVAudioPCMBuffer {
        let n = Int(dur * 44100), b = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(n))!
        b.frameLength = AVAudioFrameCount(n)
        var r = RNG(UInt64(n))
        let L = b.floatChannelData![0], R = b.floatChannelData![1]
        for i in 0..<n {
            let v = tanhf(f(Float(i) / 44100, &r)) * 0.96
            L[i] = v
            R[i] = v
        }
        return b
    }
    func effect(_ s: S) -> AVAudioPCMBuffer {
        func sn(_ f: Float, _ t: Float) -> Float { sin(2 * .pi * f * t) }
        var a: Float = 0
        switch s {
        case .horn:
            return render(0.5) { t, _ in (sn(392, t) + sn(494, t) + 0.4 * sn(784, t)) * 0.22 * min(1, t * 60) * min(1, (0.5 - t) * 20) }
        case .crash:
            return render(0.7) { t, r in
                a += (r.r(-1, 1) - a) * 0.42
                return
                    (a * exp(-t * 7) + sn(90 - 40 * t, t) * exp(-t * 12) + sn(1730, t) * 0.12 * exp(-t * 16) + sn(2410, t) * 0.08
                    * exp(-t * 11)) * 0.9
            }
        case .punch:
            return render(0.2) { t, r in
                a += (r.r(-1, 1) - a) * 0.2
                return (sn(130 - 280 * t, t) + a) * exp(-t * 26) * 0.9
            }
        case .shot:
            return render(0.55) { t, r in
                a += (r.r(-1, 1) - a) * (0.75 * exp(-t * 14) + 0.06)
                return (a * 1.5 * exp(-t * 10) + sn(110, t) * exp(-t * 30)) * 0.85
            }
        case .ding: return render(0.7) { t, _ in (sn(1046, t) + (t > 0.09 ? sn(1568, t - 0.09) : 0)) * 0.2 * exp(-t * 6) }
        case .cash:
            return render(0.6) { t, r in
                (sn(2093, t) * exp(-t * 9) + (t > 0.08 ? sn(2637, t) * exp(-(t - 0.08) * 8) : 0)) * 0.2 + (t < 0.05 ? r.r(-0.15, 0.15) : 0)
            }
        case .boom:
            return render(1.9) { t, r in
                a += (r.r(-1, 1) - a) * (0.30 * exp(-t * 3) + 0.015)
                return (a * 2.2 * exp(-t * 2.4) + sn(48 - 12 * t, t) * exp(-t * 3)) * 0.95
            }
        case .whoosh:
            return render(0.28) { t, r in
                a += (r.r(-1, 1) - a) * 0.3
                return a * sin(.pi * t / 0.28) * 0.35
            }
        case .door:
            return render(0.25) { t, r in
                a += (r.r(-1, 1) - a) * 0.22
                return (a * exp(-t * 32) + sn(85, t) * exp(-t * 24)) * 0.8
            }
        case .fail:
            return render(1.6) { t, _ in
                let n = [Float(330), 311, 294, 262][min(3, Int(t / 0.32))]
                let u = t.truncatingRemainder(dividingBy: 0.32)
                return (sn(n, t) + 0.3 * sn(n * 2, t) + 0.3 * sn(n * 0.5, t)) * 0.2 * exp(-(t < 1.28 ? u * 3 : 0)) * min(1, (1.6 - t) * 5)
            }
        case .win:
            return render(1.9) { t, _ in
                let ns: [Float] = [392, 494, 587, 784, 740, 784]
                let k = min(5, Int(t / 0.16))
                return (sn(ns[k], t) + 0.4 * sn(ns[k] * 2, t) + 0.3 * sn(ns[k] * 1.5, t)) * 0.2 * min(1, (1.9 - t) * 1.6)
            }
        case .step:
            return render(0.07) { t, r in
                a += (r.r(-1, 1) - a) * 0.25
                return a * exp(-t * 60) * 0.35
            }
        case .shout:
            return render(0.32) { t, _ in
                let f = 420 + 260 * sin(t * 9)
                return (sn(f, t) + 0.5 * sn(f * 2, t) + 0.35 * sn(f * 3, t)) * 0.13 * sin(.pi * t / 0.32)
            }
        case .tick: return render(0.05) { t, _ in sn(1200, t) * exp(-t * 90) * 0.3 }
        }
    }
    /// the mixer as a node of the sound system; the block runs on the audio thread
    static func source(_ mixer: Mixer, _ fmt: AVAudioFormat) -> AVAudioSourceNode {
        AVAudioSourceNode(format: fmt) { _, _, n, list -> OSStatus in
            let bl = UnsafeMutableAudioBufferListPointer(list), L = bl[0].mData!.assumingMemoryBound(to: Float.self),
                R = bl.count > 1 ? bl[1].mData!.assumingMemoryBound(to: Float.self) : L
            mixer.render(L, R, Int(n))
            return noErr
        }
    }
    /// what happens in the street this moment; once per picture
    func follow(_ g: Game, _ dt: Float) {
        thread()
        if scene == nil { scene = SoundScene(g, self) }
        music.open(g.mode == .menu)
        music.step()
        scene!.update(dt)
    }
    /// menus: the town goes on behind a closed door
    func hush() {
        mixer.frame.pointee.pause = true
        mixer.frame.pointee.radio = 0
        mixer.commit()
    }
    /// Simple wishes of the game. Signals sound plainly in both ears, everything else has its place in the street.
    func oneShot(_ s: S, at p: V2? = nil, vol: Float = 1) {
        if let c = signs[s] {
            let k = [S.ding, .cash, .fail, .win, .tick].firstIndex(of: s)!, own = mixer.volume.interface
            if let r = bank.pick(.signal, k) {
                // as loud as the tones it replaces
                let L = db(-15) * vol * own
                mixer.add(Hit(clip: r.p, n: r.n, rate: r.rate, gain: r.gain * L, cls: 0, level: L, lead: r.lead))
            } else {
                mixer.add(Hit(clip: c.p, n: c.n, rate: c.rate, gain: c.gain * vol * 0.85 * own, cls: 0))
            }
            return
        }
        guard let w = scene else { return }
        let q = p ?? w.front
        switch s {
        case .horn: w.horn(at: q, own: p == nil)
        case .crash: w.crash(at: q, vol * 16, glass: false)
        case .punch: w.play(.punch, 0, q, 60 + 16 * vol, cls: p == nil ? 2 : 3)
        case .shot: w.shot(at: q)
        case .boom:
            w.play(.boom, 0, q, 124, echo: 1, wall: 0.7, cls: 1, pressed: true, stun: true)
            w.play(.shards, 0, q, 92, cls: 1, wait: 0.05)
        case .whoosh: w.play(.whoosh, 0, q, 56, cls: 2)
        case .shout: w.play(.shout, w.rng.i(2), q, 84 + 20 * log10f(max(vol, 0.01)), cls: 3)
        case .door: if let p { w.enter(p) }  // a shop door somebody goes through; the doors of the player's own car are heard by themselves
        default: break
        }
    }
    func tune(_ k: Int) {
        station = k
        mixer.frame.pointee.station = Int32(k)
    }
    /// Starts the sound, at the beginning and after headphones came or went. If that fails the log says so, and it tries again for a while.
    func resume() {
        guard enabled, !engine.isRunning else { return }
        do {
            try ignite()
            if tries > 0 { NSLog("PANAME: sound is back after %d attempts", tries + 1) }
            tries = 0
        } catch {
            tries += 1
            let m = "PANAME: the sound does not start (attempt \(tries)): \(error.localizedDescription)"
            trouble.append(m)
            NSLog("%@", m)
            if tries < 8 { DispatchQueue.main.asyncAfter(deadline: .now() + 0.4 * Double(tries)) { [weak self] in self?.resume() } }
        }
    }
    func shutdown() { if enabled { engine.stop() } }

    /// Generates an original loop: chords chosen from a small progression, melody from a seeded walk on the scale.
    func compose(_ k: Int) -> AVAudioPCMBuffer {
        let sr: Float = 44100
        var r = RNG(UInt64(4100 + k * 77))
        let bpm: Float = [168, 122, 78][k], beat = 60 / bpm, bars = [32, 16, 16][k], bpb = [3, 4, 4][k]
        let n = Int(Float(bars * bpb) * beat * sr)
        var L = [Float](repeating: 0, count: n), R = L
        func hz(_ m: Float) -> Float { 440 * pow(2, (m - 69) / 12) }
        func add(_ t0: Float, _ dur: Float, _ pan: Float, _ f: (Float) -> Float) {
            let s = Int(t0 * sr), c = Int(dur * sr), gl = 1 - max(0, pan), gr = 1 + min(0, pan)
            for i in 0..<c {
                let v = f(Float(i) / sr)
                let j = (s + i) % n
                L[j] += v * gl
                R[j] += v * gr
            }
        }
        func env(_ t: Float, _ a: Float, _ d: Float, _ dur: Float) -> Float { min(1, t / a) * exp(-t * d) * min(1, max(0, (dur - t) * 40)) }
        func saw(_ f: Float, _ t: Float, _ h: Int) -> Float {
            var s: Float = 0
            for i in 1...h { s += sin(2 * .pi * f * Float(i) * t) / Float(i) }
            return s
        }
        func reed(_ m: Float, _ t0: Float, _ dur: Float, _ g: Float, _ pan: Float) {  // detuned free reeds = accordion
            let f = hz(m)
            add(t0, dur, pan) { t in
                (saw(f, t, 7) + saw(f * 1.006, t, 6) * 0.8) * g * min(1, t * 30) * min(1, max(0, (dur - t) * 22)) * (1 + 0.08 * sin(t * 34))
            }
        }
        func kick(_ t: Float, _ g: Float) {
            add(t, 0.28, 0) { (u: Float) -> Float in
                let ph: Float = 48 * u + 7 * (1 - exp(-u * 32))
                return sin(2 * Float.pi * ph) * exp(-u * 11) * g
            }
        }
        func hat(_ t: Float, _ g: Float, _ d: Float) {
            var h = RNG(UInt64(t * 1000) + 5), pv: Float = 0
            add(t, 0.12, 0.2) { u in
                let x = h.r(-1, 1)
                let y = x - pv
                pv = x
                return y * exp(-u * d) * g
            }
        }
        func snare(_ t: Float, _ g: Float) {
            var h = RNG(UInt64(t * 999) + 9)
            add(t, 0.22, -0.05) { u in (h.r(-1, 1) * 0.7 + sin(2 * .pi * 185 * u) * 0.5) * exp(-u * 19) * g }
        }
        if k == 0 {  // waltz in A minor
            let prog: [[Float]] = [
                [57, 60, 64], [57, 60, 64], [62, 65, 69], [57, 60, 64], [64, 68, 71], [64, 68, 71], [57, 60, 64], [64, 68, 74]
            ]
            let scale: [Float] = [57, 59, 60, 62, 64, 65, 68, 69, 71, 72, 74, 76, 77, 80, 81]
            var ix = 7
            for b in 0..<bars {
                let c = prog[b % 8], t0 = Float(b * 3) * beat
                add(t0, beat, 0) { t in
                    (sin(2 * .pi * hz(c[0] - 24) * t) + 0.3 * sin(4 * .pi * hz(c[0] - 24) * t)) * env(t, 0.006, 3, beat) * 0.34
                }
                for q in 1...2 { for m in c { reed(m, t0 + Float(q) * beat, beat * 0.42, 0.028, -0.3) } }
                var s: Float = 0
                let pat: [Float] = [[1, 0.5, 0.5, 1], [0.5, 0.5, 0.5, 0.5, 1], [2, 1], [1.5, 0.5, 1]][r.i(4)]
                for d in pat {
                    ix = min(scale.count - 1, max(3, ix + r.i(5) - 2))
                    var m = scale[ix]
                    if s == 0 {
                        m = scale.min { abs($0 - (c[r.i(3)] + 12)) < abs($1 - (c[r.i(3)] + 12)) }!
                        ix = scale.firstIndex(of: m)!
                    }
                    reed(m + (b >= 16 ? 12 : 0), t0 + s * beat, d * beat * 0.92, 0.055, 0.15)
                    s += d
                }
            }
        } else if k == 1 {  // filtered house
            let prog: [[Float]] = [[53, 56, 60, 63], [58, 61, 65, 68], [51, 55, 58, 62], [56, 60, 63, 67]]
            for b in 0..<bars {
                let c = prog[(b / 1) % 4], t0 = Float(b * 4) * beat, cut = 0.5 + 0.5 * sin(Float(b) / Float(bars) * 2 * .pi)
                for q in 0..<4 {
                    kick(t0 + Float(q) * beat, 0.75)
                    hat(t0 + (Float(q) + 0.5) * beat, 0.16, 38)
                    if q % 2 == 1 { snare(t0 + Float(q) * beat, 0.24) }
                }
                for s in [0.5, 1.25, 2.5, 3.25] as [Float] {
                    for m in c {
                        let f = hz(m), h = 3 + Int(cut * 9)
                        add(t0 + s * beat, beat * 0.42, m == c[0] ? -0.3 : 0.25) { t in saw(f, t, h) * env(t, 0.004, 7, beat * 0.42) * 0.075
                        }
                    }
                }
                for s in 0..<8 where s % 2 == 1 || r.chance(0.35) {
                    let m = c[0] - 24 + (r.chance(0.25) ? 12 : 0), f = hz(m)
                    add(t0 + Float(s) * beat / 2, beat * 0.45, 0) { t in
                        (sin(2 * .pi * f * t) + 0.35 * saw(f, t, 4)) * env(t, 0.005, 5, beat * 0.45) * 0.26
                    }
                }
            }
        } else {  // lo-fi
            let prog: [[Float]] = [[50, 57, 60, 64, 65], [55, 59, 62, 65, 69], [48, 55, 59, 62, 64], [57, 60, 64, 67, 71]]
            let sc: [Float] = [69, 72, 74, 76, 79, 81]
            var ix = 2
            for b in 0..<bars {
                let c = prog[b % 4], t0 = Float(b * 4) * beat
                kick(t0, 0.6)
                kick(t0 + 2.62 * beat, 0.42)
                snare(t0 + beat, 0.2)
                snare(t0 + 3 * beat, 0.2)
                for q in 0..<8 { hat(t0 + (Float(q) + (q % 2 == 1 ? 0.16 : 0)) * beat / 2, 0.05, 55) }
                for (i, m) in c.enumerated() {
                    let f = hz(m)
                    add(t0 + Float(i) * 0.018, beat * 3.8, Float(i) * 0.12 - 0.25) { (t: Float) -> Float in
                        let w: Float = 2 * Float.pi * f * t, md: Float = 0.9 * sin(w * 2) * exp(-t * 4)
                        let x: Float = sin(w + md) + 0.25 * sin(w * 0.998)
                        return x * env(t, 0.008, 1.1, beat * 3.8) * 0.085
                    }
                }
                for s in 0..<4 where r.chance(0.55) {
                    ix = min(5, max(0, ix + r.i(3) - 1))
                    let f = hz(sc[ix])
                    add(t0 + (Float(s) + (r.chance(0.4) ? 0.5 : 0)) * beat, beat, 0.3) { (t: Float) -> Float in
                        let w: Float = 2 * Float.pi * f * t, md: Float = 0.5 * sin(w * 3) * exp(-t * 9)
                        return sin(w + md) * env(t, 0.005, 4, beat) * 0.10
                    }
                }
            }
        }
        let b = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(n))!
        b.frameLength = AVAudioFrameCount(n)
        for i in 0..<n {
            b.floatChannelData![0][i] = tanh(L[i]) * 0.85
            b.floatChannelData![1][i] = tanh(R[i]) * 0.85
        }
        return b
    }
}

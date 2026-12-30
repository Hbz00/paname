import Foundation
import simd

/// Checks of everything that has to do with recordings: the file, the builder that makes it, long recordings from the disk.
/// The recordings used here are made in code, so nothing has to be fetched.
enum PackTest {
    static func check(_ ok: Bool, _ m: String) { SoundTest.check(ok, m) }
    static func f(_ x: Float, _ d: Int = 1) -> String { SoundTest.f(x, d) }
    static var folder = URL(fileURLWithPath: ".")
    static func url(_ s: String) -> URL { folder.appendingPathComponent(s) }

    // MARK: recordings made in code
    /// where the steps of the first recording strike, in seconds
    static let strikes: [Float] = (0..<8).map { (k: Int) -> Float in 0.5 + Float(k) * 0.9 + Float(k % 3) * 0.013 }
    static func write(_ name: String, _ s: Sound) {
        let u = url("raw/" + name + "/sound.wav")
        try! FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        s.write(u.path)
    }
    static func recordings() {
        var r = RNG(5), n = Noise(s: 9)
        // eight steps with a quiet background, and a constant offset as cheap recorders have it
        var a = [Float](repeating: 0, count: Int(8.2 * SR))
        for (k, t) in strikes.enumerated() {
            let i0 = Int(t * SR), loud = 0.25 + 0.06 * Float(k % 4)
            for i in 0..<9000 {
                let u = Float(i) / SR
                a[i0 + i] += (n.f() * expf(-u / 0.006) + 0.6 * sinf(2 * .pi * (150 + 9 * Float(k)) * u) * expf(-u / 0.02)) * loud
                if i > 3500 { a[i0 + i] += n.f() * expf(-(u - 0.08) / 0.008) * loud * 0.4 }
            }
        }
        for i in a.indices { a[i] += n.f() * 0.0004 + 0.02 }
        write("steps", Sound(l: a, r: a))
        // a street: every second has its own colour, so that one knows where one is; left and right are different
        func street(_ secs: Float, _ seed: UInt32) -> [Float] {
            var m = Noise(s: seed), b = SVF(), w: [Float] = []
            for i in 0..<Int(secs * SR) {
                if i % 4410 == 0 { b.set(300 + 1700 * r.f(), 1.2) }
                w.append((m.pink() * 0.5 + b.band(m.f()) * 0.7) * 0.2)
            }
            return w
        }
        write("street", Sound(l: street(14, 3), r: street(14, 4)))
        write("night", Sound(l: street(11, 13), r: street(11, 14)))
        // music that fits together: 4 s, four bars, whole waves
        for (k, hz) in [Float(220), 330, 440, 550].enumerated() {
            var x: [Float] = []
            for i in 0..<Int(4 * SR) {
                let u = Float(i) / SR, beat = u - floorf(u)
                x.append(sinf(2 * .pi * hz * u) * 0.25 * (0.6 + 0.4 * expf(-beat * 5)))
            }
            write("tune\(k)", Sound(l: x, r: x))
        }
        write("ring", Sound(l: (0..<Int(2 * SR)).map { sinf(2 * .pi * 660 * Float($0) / SR) * 0.3 }, r: []).both)
    }
    static let terms = ["title": "Test", "author": "Nobody", "page": "https://example.org/1", "licence": "CC BY 4.0"]
    static func source(_ name: String, _ more: [String: String?] = [:]) -> [String: String] {
        var s = terms
        s["file"] = name + "/sound.wav"
        for (k, v) in more { s[k] = v }
        return s
    }
    static let cuts = strikes.map { [Double($0) - 0.03, Double($0) + 0.25] }
    static func recipe(_ sources: [String: [String: String]], _ entries: [[String: Any]]) -> [String: Any] {
        ["about": "for tests", "sources": sources, "entries": entries]
    }
    static var full: [String: Any] {
        let names = ["steps", "street", "night", "ring"] + (0..<4).map { "tune\($0)" }
        func tune(_ name: String, _ n: Int) -> [[String: Any]] {
            (0..<n).map {
                ["from": "tune\($0)", "reel": "music.\(name).\($0)", "start": 0, "end": 4, "cross": 0, "bar": 1, "gain": "group"]
            }
        }
        return recipe(
            Dictionary(uniqueKeysWithValues: names.map { ($0, source($0)) }),
            [
                ["from": "steps", "sound": "walk", "sub": 0, "cuts": cuts], ["from": "steps", "sound": "step", "sub": 1, "cuts": cuts],
                ["from": "steps", "sound": "step", "sub": 1, "layer": 1, "cuts": Array(cuts[0..<3]), "highpass": 900, "trim": -6],
                ["from": "ring", "sound": "water", "sub": 0, "start": 0.1, "end": 1.6, "loop": true],
                ["from": "street", "reel": "city.boulevard.day", "start": 0, "end": 13],
                ["from": "night", "reel": "city.street.night", "start": 0, "end": 10],
                ["from": "street", "reel": "water.jet", "start": 2, "end": 9, "mono": true],
                ["from": "ring", "reel": "sting.win", "start": 0, "end": 2, "loop": false]
            ] + tune("walk", 4) + tune("run", 2))
    }
    /// builds a pack from one recipe; the text is what stopped it
    static func build(_ r: [String: Any], _ name: String) -> (Builder?, String) {
        let u = url(name + ".json")
        try! JSONSerialization.data(withJSONObject: r).write(to: u)
        var b = try! Builder(raw: url("raw"))
        defer { b.clean() }
        do {
            try b.add(u)
            try b.write(url(name + ".pack"))
            return (b, "")
        } catch { return (nil, "\(error)") }
    }
    /// the pack the other checks use
    static let pack: SoundPack = {
        recordings()
        let (b, why) = build(full, "full")
        guard let b, let p = try? SoundPack(url("full.pack")) else {
            check(false, "the test pack can be built: \(why)")
            exit(1)
        }
        print(b.lines.map { "   " + $0 }.joined(separator: "\n"))
        try! b.credits.write(to: url("credits.txt"), atomically: true, encoding: .utf8)
        return p
    }()

    static func run(_ out: String) {
        prepare(out)
        file()
        builder()
        reels()
        stored(out)
    }
    static func prepare(_ out: String) {
        folder = URL(fileURLWithPath: out).appendingPathComponent("pack")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    // MARK: the file
    static func file() {
        print("-- sounds.pack")
        let p = pack, whole = try! Data(contentsOf: url("full.pack")),
            long = Int(whole.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 8, as: UInt64.self) })
        check(p.samples.count == 20 && p.index.reels.count == 10, "20 short and 10 long recordings")
        check(
            p.index.takes.allSatisfy { !p.index.sources[$0.source].licence.isEmpty }
                && p.index.reels.allSatisfy { $0.off % SoundIndex.page == 0 },
            "each has a source with a licence, each reel begins on a page")
        /// what the game says to a file with these bytes
        func says(_ d: Data) -> String {
            let u = url("bad.pack")
            try! d.write(to: u)
            do {
                _ = try SoundPack(u)
                return "fine"
            } catch { return "\(error)" }
        }
        func changed(_ f: (inout SoundIndex) -> Void) -> Data {
            var x = p.index
            f(&x)
            let j = try! JSONEncoder().encode(x)
            var n = UInt64(j.count), d = SoundIndex.magic
            d.append(Data(bytes: &n, count: 8))
            d.append(j)
            d.append(Data(count: SoundIndex.base(j.count) - d.count))
            d.append(whole[SoundIndex.base(long)...])
            return d
        }
        check(says(changed { _ in }) == "fine", "the same content is accepted")
        var bit = whole
        bit[SoundIndex.base(long) + 5001] ^= 4
        var magic = whole
        magic[3] = 0
        var huge = whole
        huge[14] = 0x7F
        let bad: [(String, Data)] = [
            ("cut by one byte", whole.dropLast()), ("cut in half", whole.prefix(whole.count / 2)),
            ("cut within the header", whole.prefix(200)),
            ("empty", Data()), ("ten bytes", whole.prefix(10)), ("another magic", magic), ("a header of many gigabytes", huge),
            ("one changed bit", bit), ("a take beyond the end", changed { $0.takes[3].off = $0.data - 10 }),
            ("a take before the beginning", changed { $0.takes[3].off = -4 }), ("a huge count", changed { $0.takes[0].count = .max / 4 }),
            ("a lead outside", changed { $0.takes[1].lead = 999_999 }), ("a level of zero", changed { $0.takes[1].gain = 0 }),
            ("a loop outside", changed { $0.takes[1].loop = [0, 1 << 30] }), ("no source", changed { $0.takes[2].source = 99 }),
            ("a source without a licence", changed { $0.sources[0].licence = " " }),
            ("a reel beyond the end", changed { $0.reels[7].off += 1 << 40 }),
            ("a cross longer than the reel", changed { $0.reels[0].cross = $0.reels[0].frames }),
            ("the same reel twice", changed { $0.reels[1] = $0.reels[0] })
        ]
        let got = bad.map { ($0.0, says($0.1)) }
        check(
            got.allSatisfy { $0.1 != "fine" },
            "\(bad.count) damaged files are refused\(got.filter { $0.1 == "fine" }.map { ", but not: " + $0.0 }.joined())")
        for g in got.prefix(4) { print("   \(g.0): \(g.1)") }
        // anything at all in the header, and in the compressed reels: never a crash
        var r = RNG(8), open = 0
        for k in 0..<400 {
            var d = whole
            let end = k < 300 ? 16 + long : d.count
            for _ in 0..<(1 + r.i(3)) {
                d[
                    k < 300
                        ? r.i(end)
                        : SoundIndex.base(long) + p.index.reels[0].off + r.i(d.count - SoundIndex.base(long) - p.index.reels[0].off)] =
                    UInt8(r.i(256))
            }
            let u = url("bad.pack")
            try! d.write(to: u)
            if let q = try? SoundPack(u) {
                open += 1
                if k >= 300 {
                    let s = Streams(q)
                    s.straight = true
                    for i in 0..<Int32(q.index.reels.count) { _ = s.want(i, i) }
                    s.fill()
                }
            }
        }
        check(true, "400 files with random damage: \(open) could still be opened, none brought the program down")
        setenv("PANAME_SOUNDS", "off", 1)
        check(SoundPack.open() == nil, "PANAME_SOUNDS=off: no pack")
        setenv("PANAME_SOUNDS", url("bad.pack").path, 1)
        try! whole.prefix(5000).write(to: url("bad.pack"))
        check(SoundPack.open() == nil, "a broken pack: the game goes on without")
        setenv("PANAME_SOUNDS", url("full.pack").path, 1)
        check(SoundPack.open()?.samples.count == 20, "PANAME_SOUNDS=<file>: that one")
        unsetenv("PANAME_SOUNDS")
    }

    // MARK: the builder
    static func builder() {
        print("-- the builder")
        let one: [String: Any] = ["from": "steps", "sound": "walk", "sub": 0, "cuts": cuts]
        func why(_ s: [String: String?], _ e: [String: Any]? = nil) -> String {
            build(recipe(["steps": source("steps", s)], [e ?? one]), "bad").1
        }
        func with(_ k: String, _ v: Any) -> [String: Any] { one.merging([k: v]) { $1 } }
        let bad: [(String, String, String)] = [
            ("no author", why(["author": nil]), "author"), ("an empty author", why(["author": "  "]), "author"),
            ("no page", why(["page": nil]), "page"), ("no licence", why(["licence": nil]), "licence"),
            ("a licence that forbids selling", why(["licence": "CC BY-NC 4.0"]), "licence"),
            ("the same as an address", why(["licence": "https://creativecommons.org/licenses/by-nc/4.0/"]), "licence"),
            ("a file outside the folder", why(["file": "../../../../etc/hosts"]), "outside"),
            ("no such file", why(["file": "nothing.wav"]), "no file"),
            ("an unknown sound", why([:], with("sound", "walks")), "no sound"), ("a number too high", why([:], with("sub", 31)), "numbers"),
            ("a misspelt word", why([:], with("higpass", 100)), "higpass"),
            ("a cut beyond the end", why([:], with("cuts", [[3, 900]])), "long"),
            ("a cut of silence", why([:], with("cuts", [[3]])), "cut"), ("too long for memory", why([:], with("cuts", [[0, 7]])), "reel")
        ]
        check(
            bad.allSatisfy { $0.1.contains($0.2) },
            "\(bad.count) wrong recipes stop it\(bad.filter { !$0.1.contains($0.2) }.map { ", but \($0.0): '\($0.1)'" }.joined())")
        print("   for example: \(bad[3].1)")
        // the note that was made when the recording was fetched has the last word
        let note = url("raw/steps/source.json")
        try! Data("{\"licence\": \"https://creativecommons.org/licenses/by-nc-nd/4.0/\"}".utf8).write(to: note)
        check(why([:]).contains("another licence"), "a note beside the recording that states another licence stops it")
        try! FileManager.default.removeItem(at: note)

        let p = pack, walk = p.index.takes.indices.filter { p.index.takes[$0].sound == "walk" }
        var late: Float = 0, dc: Float = 0, top: Float = 0
        for (k, i) in walk.enumerated() {
            let t = p.index.takes[i], x = (0..<t.count).map { Float(p.samples[i][$0]) / 32768 }
            late = max(late, abs(Float(t.lead) / SR - (strikes[k] - Float(cuts[k][0]))))
            dc = max(dc, abs(x.reduce(0, +) / Float(x.count)))
            top = max(top, x.reduce(0) { max($0, abs($1)) })
        }
        check(late < 0.005, "the strike lies where the recipe finds it, at most \(f(late * 1000)) ms off (5)")
        check(dc < 0.001 && top < 0.999, "no constant offset (\(f(dc, 5))), no clipping (\(f(top, 3)))")
        let L = walk.map { i -> Float in
            let g = Bench(), t = p.index.takes[i]
            g.mx.only = 8
            g.mx.add(Hit(clip: p.samples[i], n: Int32(t.count), gain: t.gain / 32768 * 0.1, echo: 0, cls: 1))
            return g.run(0.4).evened(0).map { Sound.lu($0) }.max()! + 20
        }
        check(
            L.max()! - L.min()! < 8 && L.max()! - L.min()! > 0.5 && abs(L.sorted()[4]) < 4,
            "a group keeps its differences: \(L.map { f($0) }.joined(separator: " ")) LU")
        // one cut for several kinds, a strike given by hand, and the background taken away; two recordings under one name
        let marked = cuts.map { $0 + [$0[0] + 0.05] }
        let (_, fault) = build(
            recipe(
                ["steps": source("steps"), "street": source("street"), "night": source("night")],
                [
                    ["from": "steps", "sound": "walk", "sub": [0, 2, 7], "cuts": marked],
                    ["from": "steps", "sound": "run", "sub": 0, "cuts": cuts, "clean": true],
                    ["from": "street", "reel": "cafe.inside", "start": 0, "end": 5, "mono": true],
                    ["from": "night", "reel": "cafe.inside.2", "start": 0, "end": 5, "mono": true]
                ]), "several")
        if let q = try? SoundPack(url("several.pack")) {
            let t = q.index.takes
            check(
                [0, 2, 7].allSatisfy { k in t.filter { $0.sound == "walk" && $0.sub == k }.count == 8 }
                    && t.filter { $0.sound == "walk" }.allSatisfy { abs($0.lead - 2205) < 3 },
                "one cut for three kinds, its strike given by hand")
            /// the end of a step against its peak, before the fade
            func behind(_ p: SoundPack, _ i: Int) -> Float {
                let c = p.index.takes[i].count, x = (0..<c).map { Float(p.samples[i][$0]) / 32700 }
                return 20 * log10f(x[(c - 2600)..<(c - 1400)].reduce(0) { max($0, abs($1)) } + 1e-6)
            }
            let run = t.indices.filter { t[$0].sound == "run" }, a = behind(p, walk[0]), b = behind(q, run[0])
            check(
                b < a - 15 && t[run[0]].lead == p.index.takes[walk[0]].lead,
                "'clean' takes the background from \(f(a)) to \(f(b)) dB, the strike stays")
            let r = (0..<4).map { q.reel("cafe.inside", $0) }
            check(
                r[0] == r[2] && r[1] == r[3] && r[0] != r[1] && r[0] >= 0 && q.reel("cafe.terrace", 1) == -1,
                "two recordings under one name, each place keeps its own")
        } else {
            check(false, "a pack with several kinds: \(fault)")
        }
        let text = (try? String(contentsOf: url("credits.txt"), encoding: .utf8)) ?? ""
        check(
            text.contains("Nobody") && text.contains("licenses/by/4.0") && text.contains("https://example.org/1"),
            "the credits name author, licence and page")
        let found = (try? Builder.look(url("raw/steps/sound.wav"), 0, 8)) ?? []
        let near = zip(found, strikes).allSatisfy { (c: (Double, Double, Float), t: Float) -> Bool in
            abs(Float(c.0) - t) < 0.03 && c.1 > c.0 + 0.03
        }
        check(
            found.count == 8 && near,
            "'look' finds the \(found.count) steps of 8 in a recording")
    }

    // MARK: long recordings
    /// reads one reel as the audio thread does, in pieces of 128
    final class Ear {
        let s: Streams, reel: Int32
        var h = Head(), use: (ring: Int32, play: Int32) = (-1, 0), a = Sound(), old = Sound(), silent = 0
        private let L = buf(128), R = buf(128), M = buf(128), N = buf(128)
        init(_ s: Streams, _ name: String, whole: Bool = false) {
            self.s = s
            reel = s.pack.reel(name)
            use = s.want(1, reel, whole: whole)
        }
        /// so many seconds; work: does the worker come round once per picture?
        func hear(_ secs: Float, work: Bool = true, keep: Bool = true) {
            var n = 0
            while n < Int(secs * SR) {
                if n % 768 == 0 {
                    use = s.want(1, reel, whole: true)
                    s.turn()
                    if work { s.fill() }
                }
                guard let r = s.rings[Int(use.ring)] else { return }
                h.meet(r, use.play)
                let ok = h.pull(r, 128, L, R, old: (M, N))
                if !ok { silent += 128 }
                if keep {
                    for i in 0..<128 {
                        a.l.append(ok ? L[i] : 0)
                        a.r.append(ok ? R[i] : 0)
                        old.l.append(ok ? M[i] : 0)
                    }
                }
                n += 128
            }
        }
    }
    static func reels() {
        print("-- long recordings")
        let p = pack
        func fresh() -> Streams {
            let s = Streams(p)
            s.straight = true
            return s
        }
        // what comes out is what went in
        let e = Ear(fresh(), "city.boulevard.day")
        e.hear(36)
        let k = p.index.reels[Int(e.reel)], round = Float(k.frames - k.cross) / SR
        var w = [Float](), src = try! Builder.load(url("raw/street/sound.wav"), 0, 13)
        w = src[0]
        /// compared from 100 Hz on, because the builder takes out what lies below hearing
        func same(_ at: Float, _ from: Float, _ x: [Float], in y: Sound? = nil) -> Float {
            var a = Array((y ?? e.a).l[Int(at * SR)..<Int((at + 1) * SR)]), b = Array(x[Int(from * SR)..<Int((from + 1) * SR)])
            Sound.pass(&a, 100, 12000)
            Sound.pass(&b, 100, 12000)
            return Sound.corr(a[...], b[...])
        }
        check(same(4, 4, w) > 0.97, "unpacked from the disk it is the same recording (match \(f(same(4, 4, w), 3)))")
        check(
            same(round + 4, 4, w) > 0.97 && same(2 * round + 5, 5, w) > 0.97,
            "and again in the second and third round, to the sample (\(f(same(2 * round + 5, 5, w), 3)))")
        check(abs(e.a.match) < 0.2, "left and right stay apart (match \(f(e.a.match, 2)))")
        let late = Ring.kept - 1024, m = Int(3 * SR)
        check(
            Sound.corr(e.old.l[(late + m)..<(late + 2 * m)], e.a.l[m..<(2 * m)]) > 0.999,
            "the sides behind hear the same \(f(Float(late) / SR, 2)) s later")
        // the seams of three rounds
        let c = e.a.curve(hop: 4410), seam = (1...2).map { Int(Float($0) * round * 10) }
        let mid = c[20..<100].reduce(0, +) / 80, dip = seam.flatMap { s in c[(s - 1)..<(s + 22)] }.map { abs($0 - mid) }.max()!
        check(e.a.clicks() == 0 && dip < 4, "it goes round three times without a click, level within \(f(dip)) dB across the seams")
        check(e.s.faults == 0 && e.silent < 256, "no gap")
        e.a.cut(round - 2, round + 4).write(url("seam.wav").path)
        src = []
        // music goes round on the sample
        let u = Ear(fresh(), "music.walk.0", whole: true)
        u.hear(13)
        check(
            p.index.reels[Int(u.reel)].frames == 4 * 44100 && u.a.clicks() == 0,
            "music of 4 s is exactly 4 s long and joins without a click")
        check(
            Sound.corr(u.a.l[22050..<66150], u.a.l[(22050 + 8 * 44100)..<(66150 + 8 * 44100)]) > 0.995,
            "its third round lies exactly on the first")
        // what does not go round comes to an end
        let o = Ear(fresh(), "sting.win", whole: true)
        o.hear(3)
        check(
            o.h.over && o.s.over(1, o.reel) && o.s.faults == 0 && o.a.clicks() == 0,
            "a reel that does not go round ends, and that is no fault")

        // ten minutes with twenty reels, and a worker that is held up for a second
        let s = fresh()
        var ears = (0..<Ring.count).map { _ in Head() }, uses = [(ring: Int32, play: Int32)](repeating: (-1, 0), count: Ring.count)
        let L = buf(1024), R = buf(1024), t0 = Date()
        for pic in 0..<36000 {
            for i in 0..<Ring.count { uses[i] = s.want(Int32(i), Int32(i % 3 + 4)) }
            s.turn()
            // every ten seconds the disk is busy for one second
            if pic % 600 > 60 || pic < 60 { s.fill() }
            for i in 0..<Ring.count {
                let r = s.rings[Int(uses[i].ring)]!
                ears[i].meet(r, uses[i].play)
                for _ in 0..<7 { _ = ears[i].pull(r, 105, L, R) }
            }
        }
        check(
            s.faults == 0 && s.refused == 0,
            "ten minutes, \(Ring.count) reels at once, the worker away for one second in ten: \(s.faults) gaps (\(f(Float(-t0.timeIntervalSinceNow))) s of work, \(f(Float(s.bytes) / 1e6)) MB)"
        )
        check(s.want(99, 0).ring < 0 && s.refused == 1, "a twenty-first is refused, not a crash")
        // away for longer than the ring lasts: it fades, waits, and comes back at the right place
        let d = Ear(fresh(), "city.boulevard.day")
        d.hear(3)
        d.hear(4, work: false)
        d.hear(5)
        check(d.s.faults == 1 && d.a.clicks() == 0, "the worker away for 4 s: one gap counted, faded without a click")
        check(same(9.5, 9.5, w, in: d.a) > 0.97, "and it comes back where it would have been (match \(f(same(9.5, 9.5, w, in: d.a), 3)))")
        // the thread of the game, in real time
        let live = fresh()
        live.start()
        var h = Head(), gone = 0
        for _ in 0..<150 {
            let q = live.want(5, 5)
            live.turn()
            if let r = live.rings[Int(q.ring)] {
                h.meet(r, q.play)
                for _ in 0..<7 { if !h.pull(r, 105, L, R) { gone += 105 } }
            }
            usleep(16000)
        }
        live.stop()
        check(live.faults == 0 && gone < 8820, "with its own thread: begins after \(gone * 1000 / 44100) ms, \(live.faults) gaps")
    }

    // MARK: a finished pack
    /// Does anything in it come back later, as in a recording that was copied together? Slow swelling, as of rain, does not count.
    static func round(_ s: Sound) -> (Float, Float) {
        let c = s.curve(), w = 200
        var sum: [Float] = [0]
        for x in c { sum.append(sum.last! + x) }
        let z = c.indices.map { i -> Float in
            let a = max(0, i - w), b = min(c.count, i + w)
            return c[i] - (sum[b] - sum[a]) / Float(b - a)
        }
        var best: (Float, Float) = (0, 0)
        for lag in stride(from: 1000, to: min(12000, z.count * 2 / 3), by: 1) {
            let k = Sound.corr(z[0..<(z.count - lag)], z[lag...])
            if k > best.0 { best = (k, Float(lag) / 200.45) }
        }
        return best
    }
    /// Rules three to five for the recordings themselves: `tools/check.sh` does it if `sounds/sounds.pack` is there.
    static func real(_ path: String) {
        print("-- \(path)")
        let p: SoundPack
        do { p = try SoundPack(URL(fileURLWithPath: path)) } catch {
            check(false, "the pack can be read: \(error)")
            exit(1)
        }
        let groups = Dictionary(grouping: p.index.takes.indices) { i in
            let t = p.index.takes[i]
            return "\(t.sound) \(t.sub)\(t.layer > 0 ? " layer \(t.layer)" : "")\(t.far == true ? " far" : "")"
        }
        var few: [String] = [], alike: [String] = [], uneven: [String] = [], offset: [String] = [], late: Float = 0
        for (n, l) in groups.sorted(by: { $0.key < $1.key }) {
            let sound = l.map { i in (0..<p.index.takes[i].count).map { Float(p.samples[i][$0]) } }
            let first = p.index.takes[l[0]]
            if first.loop.isEmpty && l.count < Builder.enough(first.sound) { few.append("\(n): \(l.count)") }
            for (a, x) in sound.enumerated() {
                let mean = x.reduce(0, +) / Float(x.count), top = x.reduce(0) { max($0, abs($1)) }, t = p.index.takes[l[a]]
                if abs(mean) > top * 0.02 { offset.append(n) }
                late = max(late, Float(t.lead) / SR)
                for b in 0..<a {
                    // laid on one another at the strike
                    let u = p.index.takes[l[b]], before = min(t.lead, u.lead), long = min(t.count - t.lead, u.count - u.lead, 8820) + before
                    if long > 882,
                        Sound.corr(x[(t.lead - before)..<(t.lead - before + long)], sound[b][(u.lead - before)..<(u.lead - before + long)])
                            > 0.9
                    {
                        alike.append(n)
                    }
                }
            }
            // how loud each one is in the game
            let loud = l.enumerated().map { a, i in 20 * log10f(p.index.takes[i].gain / Bank.level(p.samples[i], sound[a].count)) },
                wide = loud.max()! - loud.min()!
            if wide > 8.1 { uneven.append("\(n): \(f(wide)) dB") }
        }
        check(
            few.isEmpty,
            "\(groups.count) kinds of short sounds, each with enough versions\(few.isEmpty ? "" : ", but not: " + few.joined(separator: ", "))"
        )
        check(alike.isEmpty, "no two versions alike\(alike.isEmpty ? "" : ", but in: " + Set(alike).sorted().joined(separator: ", "))")
        check(uneven.isEmpty, "the versions of one kind within 8 dB\(uneven.isEmpty ? "" : ", but not: " + uneven.joined(separator: ", "))")
        check(
            offset.isEmpty,
            "none lies beside the zero line\(offset.isEmpty ? "" : ", but: " + Set(offset).sorted().joined(separator: ", "))")
        check(late < 0.3, "the longest way to a strike takes \(f(late * 1000, 0)) ms")
        for (i, r) in p.index.reels.enumerated() {
            guard let q = ReelReader(p, i) else {
                check(false, "\(r.name) can be decoded")
                continue
            }
            var x = [Int16](repeating: 0, count: r.frames * r.channels)
            let got = x.withUnsafeMutableBufferPointer { q.read($0.baseAddress!, r.frames) }
            let side = { (c: Int) in (0..<r.frames).map { Float(x[$0 * r.channels + c]) / 32768 * r.gain } }
            let s = Sound(l: side(0), r: side(r.channels - 1)), l = s.lufs
            let pw = s.power,
                pieces = stride(from: 0, to: pw.count - 10, by: 10).map { Sound.lu(pw[$0..<($0 + 10)].reduce(0, +) / 10) }.sorted()
            let high = pieces.isEmpty ? 0 : pieces.last! - pieces[pieces.count / 2],
                low = pieces.isEmpty ? 0 : pieces[pieces.count / 2] - pieces[pieces.count / 20],
                back = r.loop ? round(s) : (0, 0)
            let line =
                "\(r.name): \(f(Float(r.frames) / SR, 0)) s, \(f(l)) LUFS, loudest second \(f(high)) dB above the middle, quiet ones \(f(low)) below"
            check(
                got == r.frames && s.finite && (!r.loop || back.0 < 0.3),
                line + (r.loop ? ", like itself \(f(back.0, 2)) after \(f(back.1)) s" : ""))
        }
        print(
            "\(p.index.takes.count) short sounds with \(f(Float(p.bytes) / 1e6)) MB in memory, \(p.index.reels.count) reels, \(p.index.sources.count) sources"
        )
        print("\(SoundTest.all - SoundTest.bad) of \(SoundTest.all) checks of the pack pass")
        exit(SoundTest.bad == 0 ? 0 : 1)
    }

    // MARK: the bank
    static func stored(_ out: String) {
        print("-- every sound the game may ask for")
        func holes(_ b: Bank) -> [String] {
            Snd.allCases.filter(\.made).flatMap { s in (0..<s.subs).filter { b.all(s, $0).isEmpty }.map { "\(s) \($0)" } }
        }
        let a = holes(Bench.store)
        check(a.isEmpty, "without a pack each has a sound\(a.isEmpty ? "" : ", but not: " + a.joined(separator: ", "))")
        let b = Bank()
        b.load(pack)
        b.fill()
        let c = holes(b)
        check(c.isEmpty, "and with one\(c.isEmpty ? "" : ", but not: " + c.joined(separator: ", "))")
        check(
            b.all(.walk, 0).count == 8 && b.isRecorded(.walk, 0) && !b.isRecorded(.walk, 1) && b.all(.walk, 0)[0].lead > 1000
                && b.pick(.step, 1, layer: 1) != nil
                && b.pick(.step, 1, layer: 2) == nil, "recordings take the place of what is made in code, layers beside them")
        let names = Bank(), empty = Snd.allCases.filter { $0.made && names.all($0).isEmpty }.count
        check(empty == Snd.allCases.filter(\.made).count, "nothing is there before it is made")
        for (n, s, k) in [
            ("grass", Snd.walk, 5), ("wood", .walk, 6), ("shop", .walk, 7), ("empty", .empty, 0), ("hit_stone", .impact, 0),
            ("hit_glass", .impact, 1),
            ("hit_metal", .impact, 2), ("hit_wood", .impact, 3), ("water", .water, 0), ("fountain", .water, 1), ("fire", .fire, 0),
            ("alarm", .alarm, 0),
            ("freewheel", .freewheel, 0), ("kerb_rear", .kerb, 1)
        ] {
            var o: [Float] = []
            for q in Bench.store.all(s, k) {
                let g = Bench()
                g.mx.only = 8
                g.mx.add(Hit(clip: q.p, n: q.n, rate: q.rate, gain: q.gain * 0.1, echo: 0, cls: 1))
                o += g.run(Float(q.n) / q.rate / SR + 0.1).l
            }
            Sound(l: o, r: o).write(out + "/s_\(n).wav")
        }
        for (s, k) in [(Snd.water, 0), (.water, 1), (.fire, 0), (.alarm, 0), (.freewheel, 0)] {
            let q = Bench.store.all(s, k)[0], x = (0..<Int(q.n) * 3).map { Float(q.p[$0 % Int(q.n)]) / 32768 }, y = Sound(l: x, r: x)
            let n = Int(q.n), j = (1...2).map { abs(x[n * $0] - x[n * $0 - 1]) }.max()!,
                usual = (1..<n).map { abs(x[$0] - x[$0 - 1]) }.sorted()[n * 99 / 100]
            check(
                j <= max(usual, 0.02) && y.finite,
                "\(s) \(k) goes round without a seam (\(f(j, 3)) at the join, up to \(f(usual, 3)) elsewhere)")
        }
    }
}
extension Sound {
    /// one side on both
    var both: Sound { Sound(l: l, r: l) }
}

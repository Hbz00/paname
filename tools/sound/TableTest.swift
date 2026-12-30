import Foundation

/// Checks of the table for finished sounds, and of what it can say that a recipe cannot: sounds for the distance, spread of pitch, the breaks of the radio.
enum TableTest {
    static func check(_ ok: Bool, _ m: String) { SoundTest.check(ok, m) }
    static func f(_ x: Float, _ d: Int = 1) -> String { SoundTest.f(x, d) }
    static var made: URL { PackTest.url("made") }

    /// a finished sound: silence, a blow that dies away, silence
    static func blow(_ name: String, _ hz: Float, _ level: Float, _ secs: Float = 0.3) {
        let x = (0..<Int((secs + 1) * SR)).map { i -> Float in
            let u = Float(i) / SR - 0.5
            return u < 0 || u > secs ? 0 : sinf(2 * .pi * hz * u) * expf(-u * 9) * level
        }
        Sound(l: x, r: x).write(made.appendingPathComponent(name).path)
    }
    static func tone(_ name: String, _ hz: Float, _ secs: Float) {
        let x = (0..<Int(secs * SR)).map { sinf(2 * .pi * hz * Float($0) / SR) * 0.2 }
        Sound(l: x, r: x).write(made.appendingPathComponent(name).path)
    }
    /// what stopped it, or the pack; with recipes: the ones of `PackTest.full`
    static func build(_ text: String, recipes: Bool = false) -> (SoundPack?, Table?, String) {
        do {
            try text.write(to: made.appendingPathComponent("table.csv"), atomically: true, encoding: .utf8)
            let t = try Table(made)
            var b = try Builder(raw: PackTest.url("raw"))
            defer { b.clean() }
            b.filled = t.filled
            if recipes { try b.add(PackTest.url("full.json")) }
            try b.add(t, in: made)
            try b.write(PackTest.url("made.pack"))
            return (try SoundPack(PackTest.url("made.pack")), t, "")
        } catch { return (nil, nil, "\(error)") }
    }

    static func run(_ out: String) {
        PackTest.prepare(out)
        _ = PackTest.pack
        print("-- finished sounds and their table")
        try? FileManager.default.removeItem(at: made)
        try! FileManager.default.createDirectory(at: made.appendingPathComponent("steps"), withIntermediateDirectories: true)
        for k in 0..<4 { blow("steps/slab \(k + 1).wav", 300 + 40 * Float(k), 0.1 + 0.2 * Float(k)) }
        blow("crash near.wav", 200, 0.9, 1.5)
        blow("crash far.wav", 80, 0.9, 1.5)
        tone("quay.wav", 220, 6)
        tone("fire.wav", 330, 3)
        for (n, hz, secs) in [("song", Float(440), Float(3)), ("jingle", 660, 2), ("speaker", 880, 3)] { tone(n + ".wav", hz, secs) }
        let head = "name,files,loudness,distance,loop,pitch,author,licence,page,note\n*,,,,,,Somebody,Made for PANAME,made for this test,\n"
        let (p, t, why) = build(
            head + """
                walk.0,steps/slab*.wav,,,,2,,,,"four steps, on stone"
                crash.2,crash near.wav,-6
                crash.2,crash far.wav,,far
                fire,fire.wav
                city.quay.day,quay.wav
                radio.0,song.wav,,,exact
                radio.0.jingle,jingle.wav
                radio.0.speaker,speaker.wav
                cup,cup*.wav
                man.3,
                """, recipes: true)
        guard let p, let t else { return check(false, "a table makes a pack: \(why)") }
        func takes(_ s: String, _ k: Int) -> [SoundIndex.Take] { p.index.takes.filter { $0.sound == s && $0.sub == k } }
        let walk = takes("walk", 0), step = takes("step", 1)
        check(
            walk.count == 4 && step.count == 11 && p.reel("music.walk.2") >= 0,
            "four files take the place of the recipe for walk.0 (\(walk.count)), the other recipes stay (\(step.count))")
        check(
            walk.allSatisfy { $0.count < Int(0.45 * SR) && $0.lead < Int(0.03 * SR) },
            "silence before and after is cut off: \(walk.map { f(Float($0.count) / SR, 2) }.joined(separator: " ")) s instead of 1.30")
        let levels = walk.enumerated().map { k, t -> Float in
            let i = p.index.takes.firstIndex(of: t)!
            return 20 * log10f(t.gain / 32768 / Bank.level(p.samples[i], t.count))
        }
        check(
            levels.allSatisfy { abs($0) < 0.3 },
            "files of different loudness come out alike: \(levels.map { f($0) }.joined(separator: " ")) dB")
        let crash = takes("crash", 2),
            low = crash.first { $0.far == nil }.map { t in
                20 * log10f(t.gain / 32768 / Bank.level(p.samples[p.index.takes.firstIndex(of: t)!], t.count))
            }
        check(crash.count == 2 && abs((low ?? 0) + 6) < 0.3, "loudness -6 changes it by \(f(low ?? 0)) dB")
        check(
            takes("fire", 0).first?.loop.isEmpty == false && walk[0].loop.isEmpty,
            "what goes on sounding goes round by itself, a step does not")
        let quay = p.reel("city.quay.day"), jingle = p.reel("radio.0.jingle")
        check(
            quay >= 0 && jingle >= 0 && p.index.reels[Int(quay)].loop && !p.index.reels[Int(jingle)].loop
                && p.index.reels[Int(quay)].channels == 2,
            "long ones: the quay goes round in stereo, a jingle is played once")
        check(t.empty == ["cup.0", "man.3"], "names without a file keep today's sound: \(t.empty.joined(separator: ", "))")

        // the bank
        let b = Bank()
        b.load(p)
        b.keep(.cup, 0, Take(0.1, 1))
        let near = b.pick(.crash, 2, away: 10), far = b.pick(.crash, 2, away: 90)
        check(
            near != nil && far != nil && near!.p != far!.p && b.pick(.walk, 0, away: 90) != nil && b.pick(.cup, 0) != nil,
            "beyond \(Int(Bank.afar)) m the crash from afar is taken; a step has none and stays the same")
        check(
            abs(b.pick(.walk, 0)!.sway - 0.1225) < 0.001 && b.pick(.crash, 2)!.sway < 0,
            "a pitch of 2 semitones is a spread of \(f(b.pick(.walk, 0)!.sway * 100)) %, without one the game decides")

        // the radio
        let g = Bench(free: true), s = Streams(p)
        s.straight = true
        g.mx.bank = b
        g.mx.streams = s
        g.mx.pump = true
        var talk = RadioBreak(), heard: [(Float, String)] = []
        let x = g.run(RadioBreak.first + 12) { t in
            let e = talk.feed(0, s, 1 / 60) ?? Feed(reel: p.reel("radio.0"), turn: 1, level: 1), n = p.index.reels[Int(e.reel)].name
            if heard.last?.1 != n { heard.append((t, n)) }
            g.mx.frame.pointee.station = 1
            g.mx.frame.pointee.radio = 0.3
            g.mx.frame.pointee.feeds[Feeds.radio] = e
        }
        let gap = heard.count == 4 ? (heard[2].0 - heard[1].0, heard[3].0 - heard[2].0) : (0, 0)
        check(
            heard.map(\.1) == ["radio.0", "radio.0.jingle", "radio.0.speaker", "radio.0"] && abs(gap.0 - 2) < 0.4 && abs(gap.1 - 3) < 0.4,
            "after \(f(heard.count > 1 ? heard[1].0 : 0)) s of music a jingle (\(f(gap.0)) s), somebody speaks (\(f(gap.1)) s), and the music goes on"
        )
        check(x.clicks() == 0, "\(x.clicks()) clicks in between")

        // what is wrong stops it, with the line
        let bad: [(String, String, String)] = [
            ("an unknown name", "walks.0,quay.wav", "no sound"), ("a number too high", "walk.9,quay.wav", "no sound"),
            ("an unknown place", "city.beach.day,quay.wav", "no sound"), ("the same name twice", "cup,quay.wav\ncup.0,quay.wav", "twice"),
            ("loudness in words", "fire,fire.wav,loud", "number"), ("a file outside", "cup,../raw/steps/sound.wav", "outside"),
            ("too long for a short sound", "cup,quay.wav\nwalk.1,song.wav\nthunder,quay.wav\nhorn.0,long.wav", "longer than 6 s"),
            ("distance for a long one", "thunder,quay.wav,,far", "short sounds"), ("a wrong word", "fire,fire.wav,,,maybe", "loop is")
        ]
        tone("long.wav", 200, 8)
        let said = bad.map { build(head + $0.1).2 }
        check(
            zip(bad, said).allSatisfy { $1.contains($0.2) && $1.contains("line") },
            "\(bad.count) wrong tables stop it" + zip(bad, said).filter { !$1.contains($0.2) }.map { ", but \($0.0): '\($1)'" }.joined())
        print("   for example: \(said[1])")
        let none = build("name,files\ncup,crash near.wav")
        check(none.2.contains("author"), "without author, page and licence nothing goes in: \(none.2)")
        // the table that comes with the project
        if let u = ["sounds/made/table.csv"].map({ URL(fileURLWithPath: $0) }).first(where: {
            FileManager.default.fileExists(atPath: $0.path)
        }) {
            do {
                let t = try Table(u.deletingLastPathComponent()), there = Set(t.empty + t.rows.map(\.name))
                let gone = Table.names.filter { !there.contains($0) }
                check(
                    gone.isEmpty, "sounds/made/table.csv has all \(Table.names.count) names\(gone.isEmpty ? "" : ", but \(gone.prefix(6))")"
                )
            } catch { check(false, "sounds/made/table.csv: \(error)") }
        }
    }
}

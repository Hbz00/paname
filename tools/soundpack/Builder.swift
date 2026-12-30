import AudioToolbox
import Foundation

/// One recipe file: where its recordings come from, and what is cut out of them. Explained in sounds/README.md
struct Recipe: Decodable {
    struct Source: Decodable { var file: String, title: String?, author: String?, page: String?, licence: String? }
    struct Entry: Decodable {
        var from: String
        /// what it becomes: a short sound of the game with its number and layer, or a reel with a name
        var sound: String?, sub: Numbers?, layer: Int?, reel: String?
        /// seconds in the source; `cuts` for several at once
        var start: Double?, end: Double?, cuts: [[Double]]?, strike: Double?
        var gain: String?, trim: Double?, highpass: Double?, lowpass: Double?, fade: [Double]?, loop: Bool?, cross: Double?, side: String?,
            mono: Bool?, bar: Double?, clean: Bool?
        /// taken from afar, for the same sound further away; how much the pitch may change from one time to the next, in semitones
        var far: Bool?, pitch: Double?
        /// what it becomes, by its name in the game
        init(_ from: String) { self.from = from }
    }
    /// one number, or several in brackets
    struct Numbers: Decodable {
        var all: [Int]
        init(_ l: [Int]) { all = l }
        init(from d: Decoder) throws {
            let c = try d.singleValueContainer()
            if let one = try? c.decode(Int.self) { all = [one] } else { all = try c.decode([Int].self) }
        }
    }
    var sources: [String: Source], entries: [Entry]
    static let words: (file: Set<String>, source: Set<String>, entry: Set<String>) = (
        ["about", "sources", "entries"], ["file", "title", "author", "page", "licence", "note"],
        [
            "from", "sound", "sub", "layer", "reel", "start", "end", "cuts", "strike", "gain", "trim", "highpass", "lowpass", "fade",
            "loop",
            "cross", "side", "mono", "bar", "clean", "far", "pitch", "note"
        ]
    )
}

struct Fault: Error, CustomStringConvertible {
    var description: String
    init(_ s: String) { description = s }
}

/// Cuts recordings, levels them and writes `sounds.pack` with its credits. Whatever is not clear stops it: nothing is guessed.
struct Builder {
    private var raw: URL
    /// what it did, line by line, and what somebody should listen to again
    private(set) var lines: [String] = [], warnings: [String] = []
    /// how far the background lies below the peak, for each sound and each source
    private var noise: [String: [(back: Float, at: Double)]] = [:]
    private var index = SoundIndex(), sources: [String: Int] = [:], used: [Int: Set<String>] = [:]
    private struct Piece {
        var take: SoundIndex.Take, a: [Int16], natural: Float, own: Float, group: String, from: String, each: Bool, trim: Float
    }
    private struct Long { var reel: SoundIndex.Reel, data: URL, natural: Float, own: Float, group: String, each: Bool, trim: Float }
    private var pieces: [Piece] = [], longs: [Long] = []
    private let work: URL

    /// names that the table fills (see Table.swift): `walk.0`, `cafe.inside`; what recipes say about them is passed over
    var filled = Set<String>()

    init(raw: URL) throws {
        self.raw = raw.standardizedFileURL.resolvingSymlinksInPath()
        work = FileManager.default.temporaryDirectory.appendingPathComponent("soundpack-\(getpid())-\(UInt32.random(in: 0 ... .max))")
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
    }
    func clean() { try? FileManager.default.removeItem(at: work) }

    /// from now on files are looked for in another folder
    mutating func look(in f: URL) { raw = f.standardizedFileURL.resolvingSymlinksInPath() }

    // MARK: licences
    /// The only terms under which a recording may go into the file: everybody may pass it on, also changed, also in something that is sold.
    static let licences = [
        "CC0 1.0", "Public domain", "CC BY 1.0", "CC BY 2.0", "CC BY 2.5", "CC BY 3.0", "CC BY 4.0", "Made for PANAME"
    ]
    /// the name of a licence given by its address, as sources state it
    static func licence(_ s: String) -> String? {
        let t = s.trimmingCharacters(in: .whitespaces)
        if let l = licences.first(where: { $0.lowercased() == t.lowercased() }) { return l }
        let u = t.lowercased()
        guard u.hasPrefix("http"), u.contains("creativecommons.org/") else { return nil }
        if u.contains("/publicdomain/zero/") { return "CC0 1.0" }
        if u.contains("/publicdomain/mark/") { return "Public domain" }
        for v in ["1.0", "2.0", "2.5", "3.0", "4.0"] where u.contains("/licenses/by/\(v)") { return "CC BY \(v)" }
        return nil
    }

    /// how many versions a sound needs; a horn, a bell or a signal is the same each time in reality too
    static func enough(_ sound: String) -> Int {
        ["walk", "run", "step"].contains(sound) ? 10 : (["horn", "bell", "signal"].contains(sound) ? 1 : 3)
    }
    /// cafe.inside.2 is another recording for cafe.inside
    static func plain(reel n: String) -> String {
        var p = n.split(separator: ".").map(String.init)
        if p.count > (p[0] == "radio" ? 3 : 1), let k = p.last, "2"..."9" ~= k, k.count == 1, p[0] != "music" { p.removeLast() }
        return p.joined(separator: ".")
    }
    /// the names of reels that the game plays, as in the table of sounds/README.md
    static func known(reel n: String) -> Bool {
        let p = plain(reel: n).split(separator: ".").map(String.init), last = p.last ?? ""
        switch (p.first ?? "", p.count) {
        case ("city", 2...3):
            return ["boulevard", "street", "square", "quay", "garden", "courtyard"].contains(p[1])
                && (p.count == 2 || ["day", "noon", "evening", "night"].contains(last))
        case ("rain", 2): return ["street", "awning"].contains(last)
        case ("thunder", 1): return true
        case ("birds", 2): return last == "sparrows"
        case ("water", 2): return ["jet", "fountain", "river"].contains(last)
        case ("metro", 2): return ["grating", "entrance"].contains(last)
        case ("cafe", 2): return ["terrace", "inside"].contains(last)
        case ("cafe", 3): return p[1] == "terrace" && last == "evening"
        case ("bells", 2): return ["light", "heavy"].contains(last)
        case ("radio", 2): return ["0", "1", "2"].contains(last)
        case ("radio", 3): return ["0", "1", "2"].contains(p[1]) && ["jingle", "speaker"].contains(last)
        case ("music", 3): return ["0", "1", "2", "3"].contains(last)
        case ("sting", 2): return true
        default: return false
        }
    }

    // MARK: recipes
    mutating func add(_ url: URL) throws {
        let name = url.lastPathComponent, data = try Data(contentsOf: url)
        guard let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw Fault("\(name) is not valid JSON") }
        // a misspelt word would be passed over in silence, and nobody would know why the sound is wrong
        func known(_ d: Any?, _ w: Set<String>, _ at: String) throws {
            for k in (d as? [String: Any] ?? [:]).keys.sorted() where !w.contains(k) { throw Fault("\(name), \(at): unknown word '\(k)'") }
        }
        try known(j, Recipe.words.file, "at the top")
        for (k, s) in j["sources"] as? [String: Any] ?? [:] { try known(s, Recipe.words.source, "source '\(k)'") }
        for (i, e) in (j["entries"] as? [Any] ?? []).enumerated() { try known(e, Recipe.words.entry, "entry \(i + 1)") }
        let r: Recipe
        do { r = try JSONDecoder().decode(Recipe.self, from: data) } catch let DecodingError.typeMismatch(_, c) {
            throw Fault("\(name), \(c.codingPath.map(\.stringValue).joined(separator: " ")): \(c.debugDescription)")
        } catch let DecodingError.keyNotFound(k, c) {
            throw Fault("\(name), \(c.codingPath.map(\.stringValue).joined(separator: " ")): '\(k.stringValue)' is missing")
        }
        for (i, e) in r.entries.enumerated() {
            do { try autoreleasepool { try add(e, r, name) } } catch let f as Fault { throw Fault("\(name), entry \(i + 1): \(f)") }
        }
    }
    /// checks where it comes from; gives its place in the list of sources and the file
    private mutating func source(_ k: String, _ r: Recipe) throws -> (Int, URL) {
        guard let s = r.sources[k] else { throw Fault("there is no source '\(k)'") }
        func need(_ x: String?, _ what: String) throws -> String {
            guard let y = x?.trimmingCharacters(in: .whitespacesAndNewlines), !y.isEmpty else {
                throw Fault("source '\(k)' has no \(what)")
            }
            return y
        }
        let author = try need(s.author, "author"), page = try need(s.page, "source page"), said = try need(s.licence, "licence")
        guard let l = Builder.licence(said) else {
            throw Fault("licence '\(said)' of source '\(k)' is not one of: \(Builder.licences.joined(separator: ", "))")
        }
        guard page.hasPrefix("https://") || page.hasPrefix("http://") || l == "Made for PANAME" else {
            throw Fault("the source page of '\(k)' is not a web address")
        }
        let file = raw.appendingPathComponent(s.file).standardizedFileURL.resolvingSymlinksInPath()
        guard file.path.hasPrefix(raw.path + "/") else { throw Fault("'\(s.file)' lies outside the folder of recordings") }
        guard FileManager.default.fileExists(atPath: file.path) else { throw Fault("there is no file '\(s.file)'") }
        // what was noted down when it was fetched must say the same
        if let d = try? Data(contentsOf: file.deletingLastPathComponent().appendingPathComponent("source.json")),
            let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let note = j["licence"] as? String
        {
            guard Builder.licence(note) == l else { throw Fault("the note beside '\(s.file)' states another licence: \(note.prefix(120))") }
        }
        let x = SoundIndex.Source(title: s.title ?? k, author: author, page: page, licence: l)
        if let i = index.sources.firstIndex(of: x) { return (i, file) }
        index.sources.append(x)
        return (index.sources.count - 1, file)
    }
    mutating func add(_ entry: Recipe.Entry, _ r: Recipe, _ recipe: String) throws {
        var e = entry
        if let n = e.reel, filled.contains(Builder.plain(reel: n)) { return }
        if let s = e.sound, !filled.isEmpty {
            let left = (e.sub?.all ?? [0]).filter { !filled.contains("\(s).\($0)") }
            if left.isEmpty { return }
            e.sub = Recipe.Numbers(left)
        }
        let (src, file) = try source(e.from, r)
        var cuts = e.cuts ?? []
        if let a = e.start, let b = e.end {
            cuts.append([a, b])
        } else if e.start != nil || e.end != nil {
            throw Fault("needs both start and end")
        }
        guard !cuts.isEmpty else { throw Fault("needs start and end, or cuts") }
        guard cuts.allSatisfy({ (2...3).contains($0.count) && $0[0] >= 0 && $0[1] > $0[0] && ($0.count == 2 || $0[0]..<$0[1] ~= $0[2]) })
        else { throw Fault("a cut must be [start, end] in seconds, or [start, end, strike]") }
        guard ["group", "each", nil].contains(e.gain) else { throw Fault("gain is 'group' or 'each', not '\(e.gain!)'") }
        guard ["left", "right", "both", nil].contains(e.side) else { throw Fault("side is 'left', 'right' or 'both'") }
        guard e.fade == nil || e.fade!.count == 2 && e.fade!.allSatisfy({ $0 >= 0 }) else {
            throw Fault("fade must be [in, out] in seconds")
        }
        guard abs(e.trim ?? 0) <= 24 else { throw Fault("trim is in decibels, at most 24") }
        guard (0...12).contains(e.pitch ?? 0) else { throw Fault("pitch is in semitones, 0 to 12") }
        if e.reel != nil && (e.far != nil || e.pitch != nil) { throw Fault("far and pitch are for short sounds only") }
        switch (e.sound, e.reel) {
        case (let s?, nil):
            guard let k = Snd.named[s] else { throw Fault("the game has no sound '\(s)'") }
            let subs = e.sub?.all ?? [0], layer = e.layer ?? 0
            guard !subs.isEmpty, Set(subs).count == subs.count else { throw Fault("sub names a number twice, or none") }
            if let sub = subs.first(where: { !(0..<k.subs).contains($0) }) {
                throw Fault("'\(s)' has the numbers 0 to \(k.subs - 1), not \(sub)")
            }
            guard (0..<SoundPack.layers).contains(layer) else { throw Fault("layer is 0 to \(SoundPack.layers - 1)") }
            guard e.strike == nil || cuts.count == 1 else { throw Fault("strike can only be given for a single cut") }
            for c in cuts { for sub in subs { try take(e, c, file, src, s, sub, layer) } }
        case (nil, let name?):
            guard name.range(of: "^[a-z0-9]+(\\.[a-z0-9]+)*$", options: .regularExpression) != nil else {
                throw Fault("the name of a reel has small letters, digits and dots")
            }
            guard !longs.contains(where: { $0.reel.name == name }) else { throw Fault("there is already a reel '\(name)'") }
            guard cuts.count == 1 else { throw Fault("a reel is one piece") }
            if !Builder.known(reel: name) { warnings.append("the game never asks for a reel '\(name)'; see the table in sounds/README.md") }
            try reel(e, cuts[0], file, src, name)
        default: throw Fault("needs either 'sound' or 'reel'")
        }
    }

    // MARK: reading
    /// part of a recording at 44.1 kHz, one list per channel; most: to the end, if it ends before b
    static func load(_ url: URL, _ a: Double, _ end: Double, most: Bool = false) throws -> [[Float]] {
        if ["ogg", "oga", "opus"].contains(url.pathExtension.lowercased()) {
            throw Fault("the Mac cannot read \(url.lastPathComponent); turn it into WAV first: ffmpeg -i sound.ogg sound.wav")
        }
        var f: ExtAudioFileRef?
        guard ExtAudioFileOpenURL(url as CFURL, &f) == noErr, let f else { throw Fault("\(url.lastPathComponent) cannot be read") }
        defer { ExtAudioFileDispose(f) }
        var d = AudioStreamBasicDescription(), size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size), frames: Int64 = 0,
            z = UInt32(MemoryLayout<Int64>.size)
        guard ExtAudioFileGetProperty(f, kExtAudioFileProperty_FileDataFormat, &size, &d) == noErr, d.mSampleRate > 0,
            (1...8).contains(d.mChannelsPerFrame), ExtAudioFileGetProperty(f, kExtAudioFileProperty_FileLengthFrames, &z, &frames) == noErr
        else { throw Fault("\(url.lastPathComponent) has an unknown format") }
        let long = Double(frames) / d.mSampleRate, ch = Int(d.mChannelsPerFrame), b = most ? min(end, long) : end
        guard b > a else { throw Fault(String(format: "there is nothing after %.2f s", a)) }
        guard b <= long + 0.05 else { throw Fault(String(format: "ends at %.2f s, but the recording is only %.2f s long", b, long)) }
        var c = AudioStreamBasicDescription(
            mSampleRate: 44100, mFormatID: kAudioFormatLinearPCM, mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
            mBytesPerPacket: UInt32(ch * 4), mFramesPerPacket: 1, mBytesPerFrame: UInt32(ch * 4), mChannelsPerFrame: UInt32(ch),
            mBitsPerChannel: 32, mReserved: 0)
        guard ExtAudioFileSetProperty(f, kExtAudioFileProperty_ClientDataFormat, size, &c) == noErr else {
            throw Fault("cannot be converted")
        }
        guard ExtAudioFileSeek(f, Int64(a * d.mSampleRate)) == noErr else { throw Fault("cannot be read from \(a) s") }
        let n = Int((b - a) * 44100)
        var x = [Float](repeating: 0, count: n * ch), at = 0
        try x.withUnsafeMutableBufferPointer { p in
            while at < n {
                var k = UInt32(min(n - at, 65536)),
                    l = AudioBufferList(
                        mNumberBuffers: 1,
                        mBuffers: AudioBuffer(
                            mNumberChannels: UInt32(ch), mDataByteSize: k * UInt32(ch * 4), mData: p.baseAddress! + at * ch))
                guard ExtAudioFileRead(f, &k, &l) == noErr else { throw Fault("\(url.lastPathComponent) is damaged") }
                if k == 0 { break }
                at += Int(k)
            }
        }
        guard at > n - 4410 else { throw Fault("\(url.lastPathComponent) is shorter than it says") }
        return (0..<ch).map { s in (0..<at).map { x[$0 * ch + s] } }
    }
    private func shaped(_ e: Recipe.Entry, _ x: [Float], _ low: Double) -> [Float] {
        var a = x
        // twice, so that rumble is really gone; turned round for the second time, so that the strike stays where it is
        func pass(_ f: Float, high: Bool) {
            for _ in 0..<2 {
                var s = Take.Filter(f, 0.707, 44100)
                for i in a.indices { a[i] = high ? s.high(a[i]) : s.low(a[i]) }
                a.reverse()
            }
        }
        let m = a.reduce(0, +) / Float(max(a.count, 1))
        for i in a.indices { a[i] -= m }
        pass(Float(e.highpass ?? low), high: true)
        if let l = e.lowpass { pass(Float(l), high: false) }
        return a
    }
    private static func fade(_ a: inout [Float], _ f: [Double]) {
        let n = a.count, i0 = min(n / 2, Int(f[0] * 44100)), i1 = min(n / 2, Int(f[1] * 44100))
        for i in 0..<i0 { a[i] *= 0.5 - 0.5 * cosf(.pi * (Float(i) + 0.5) / Float(i0)) }
        for i in 0..<i1 { a[n - 1 - i] *= 0.5 - 0.5 * cosf(.pi * (Float(i) + 0.5) / Float(i1)) }
    }
    /// lays the end over the beginning, so that it can go round without a seam
    private static func round(_ a: [Float], _ k: Int) -> [Float] {
        var b = Array(a[0..<(a.count - k)])
        for i in 0..<k {
            let x = (Float(i) + 0.5) / Float(k) * .pi / 2
            b[i] = a[i] * sinf(x) + a[a.count - k + i] * cosf(x)
        }
        return b
    }
    private static func decibels(_ x: Float) -> Float { 20 * log10f(max(x, 1e-9)) }

    // MARK: short sounds
    /// The sample where it strikes: the first that comes within 12 dB of the loudest.
    static func strike(_ a: [Float]) -> Int {
        let top = a.reduce(0) { max($0, abs($1)) }
        return a.firstIndex { abs($0) >= top * 0.25 } ?? 0
    }
    /// how far the quietest 20 ms lie below the peak, in decibels
    static func quiet(_ a: [Float]) -> Float {
        let w = 882, top = a.reduce(0) { max($0, abs($1)) }
        if a.count < 3 * w { return 99 }
        // the fades at both ends would hide what lies behind
        let e = stride(from: w / 2, to: a.count - w * 3 / 2, by: w / 2).map { s in
            (a[s..<(s + w)].reduce(0) { $0 + $1 * $1 } / Float(w)).squareRoot()
        }
        return decibels(top) - decibels(e.min() ?? 0)
    }
    /// Turns down what is hardly louder than the background, at most by 22 dB: the end of a step goes out into silence, not into the hiss of the recorder.
    static func clean(_ a: inout [Float]) {
        let w = 441, n = a.count / w
        if n < 6 { return }
        let e = (0..<n).map { i in (a[(i * w)..<(i * w + w)].reduce(0) { $0 + $1 * $1 } / Float(w)).squareRoot() }
        // the background: the middle of the quietest fifth
        let floor = max(e.sorted()[n / 10], 1e-7)
        let open = e.map { x in max(0.08, min(1, powf(max(0, x / floor - 1) / 3, 1.5))) }
        // a moment ahead of the strike it is open already, and it closes slowly
        var g = (0..<n).map { i in open[max(0, i - 1)...min(n - 1, i + 1)].max()! }
        for i in 1..<n { g[i] = max(g[i], g[i - 1] * 0.75) }
        for i in a.indices {
            let x = max(0, min(Float(n - 1), Float(i) / Float(w) - 0.5)), k = min(n - 2, Int(x)), f = x - Float(k)
            a[i] *= g[k] + (g[k + 1] - g[k]) * f
        }
    }
    private mutating func take(_ e: Recipe.Entry, _ c: [Double], _ file: URL, _ src: Int, _ s: String, _ sub: Int, _ layer: Int) throws {
        let ch = try Builder.load(file, c[0], c[1])
        var a: [Float]
        switch e.side ?? "both" {
        case "left": a = ch[0]
        case "right": a = ch[ch.count - 1]
        default: a = (0..<ch[0].count).map { i in ch.reduce(0) { $0 + $1[i] } / Float(ch.count) }
        }
        a = shaped(e, a, 30)
        if e.clean ?? false { Builder.clean(&a) }
        let loop = e.loop ?? false, w = "\(s) \(sub)"
        if loop {
            let k = Int((e.cross ?? 0.1) * 44100)
            guard k >= 0, k * 2 < a.count - 882 else { throw Fault("is too short to go round with a cross of \(e.cross ?? 0.1) s") }
            a = Builder.round(a, k)
        }
        let back = Builder.quiet(a)
        if !loop { Builder.fade(&a, e.fade ?? [0.002, 0.03]) } else if let f = e.fade, f != [0, 0] { throw Fault("a loop has no fades") }
        let most = SoundPack.longest(s)
        guard a.count <= most else { throw Fault("is longer than \(most / 44100) s; make it a reel") }
        let pk = a.reduce(0) { max($0, abs($1)) }
        guard pk > 1e-5, a.count >= 441 else { throw Fault(String(format: "there is nothing to hear from %.2f to %.2f s", c[0], c[1])) }
        let lead = loop ? 0 : (c.count > 2 ? c[2] : e.strike).map { Int(($0 - c[0]) * 44100) } ?? Builder.strike(a)
        guard a.indices.contains(lead) else { throw Fault("the strike lies outside the cut") }
        let q = a.map { Int16(max(-1, min(1, $0 / pk)) * 32700) }
        // what brings the stored numbers to 0 LUFS, and how loud it was in the recording
        let own = Bank.level(q, q.count), natural = Builder.decibels(pk) - Builder.decibels(own * 32700)
        let t = SoundIndex.Take(
            sound: s, sub: sub, layer: layer, off: 0, count: q.count, lead: lead, loop: loop ? [0, q.count] : [], gain: 1, sum: 0,
            source: src, far: e.far == true ? true : nil, pitch: e.pitch.map { Float($0) })
        pieces.append(
            Piece(
                take: t, a: q, natural: natural, own: own * 32768, group: "\(s) \(sub) \(layer)\(e.far == true ? " far" : "")",
                from: e.from, each: e.gain == "each",
                trim: Float(e.trim ?? 0)))
        used[src, default: []].insert(w)
        lines.append(
            String(
                format: "  %@ %d.%d  %.2f s, strikes after %.0f ms, background %.0f dB below",
                s.padding(toLength: 10, withPad: " ", startingAt: 0),
                sub, layer, Float(q.count) / 44100, Float(lead) / 44.1, back))
        if !loop && a.count > 8820 {
            noise["\(s) from \(e.from)", default: []].append((back, c[0]))
        }
    }

    // MARK: long recordings
    private mutating func reel(_ e: Recipe.Entry, _ c: [Double], _ file: URL, _ src: Int, _ name: String) throws {
        guard c[1] - c[0] >= 1, c[1] - c[0] <= 1800 else { throw Fault("a reel is 1 s to 30 min long") }
        var ch = try Builder.load(file, c[0], c[1])
        if ch.count > 2 { ch = Array(ch[0..<2]) }
        switch e.side ?? "both" {
        case "left": ch = [ch[0]]
        case "right": ch = [ch[ch.count - 1]]
        default: break
        }
        if e.mono ?? false, ch.count == 2 { ch = [zip(ch[0], ch[1]).map { ($0 + $1) / 2 }] }
        for i in ch.indices { ch[i] = shaped(e, ch[i], 20) }
        let loop = e.loop ?? true, n = ch[0].count, cross = loop ? Int((e.cross ?? 2) * 44100) : 0
        guard cross >= 0, cross <= n / 2 else { throw Fault("the cross is longer than half of the recording") }
        for i in ch.indices {
            if !loop {
                Builder.fade(&ch[i], e.fade ?? [0.005, 0.5])
            } else if let f = e.fade, f != [0, 0] {
                throw Fault("a loop has no fades")
            }
        }
        let bar = Int(((e.bar ?? 0) * 44100).rounded())
        guard bar >= 0, bar <= n else { throw Fault("a bar is longer than the recording") }
        let pk = ch.reduce(0) { $1.reduce($0) { max($0, abs($1)) } }
        guard pk > 1e-5 else { throw Fault("there is nothing to hear") }
        // room above the peak, because packing moves peaks a little
        let k = 0.8 / pk
        var m: Float = 0
        for x in ch {
            var w = Weight(), s: Double = 0
            for y in x {
                let z = w.f(y * k)
                s += Double(z * z)
            }
            m += Float(s / Double(n)) / Float(ch.count)
        }
        let own = 0.7655 / max(m, 1e-12).squareRoot(), out = work.appendingPathComponent("\(longs.count).caf")
        try Builder.encode(ch, k, out)
        let got = try Builder.length(out)
        guard abs(got - n) <= 0 else { throw Fault("packing changed its length from \(n) to \(got)") }
        let size = try FileManager.default.attributesOfItem(atPath: out.path)[.size] as! Int
        longs.append(
            Long(
                reel: SoundIndex.Reel(
                    name: name, off: 0, bytes: size, frames: n, channels: ch.count, loop: loop, cross: cross, bar: bar, gain: 1, source: src
                ),
                data: out, natural: Builder.decibels(pk) - Builder.decibels(own * 0.8), own: own,
                group: String(name[..<(name.lastIndex(of: ".") ?? name.endIndex)]), each: e.gain != "group", trim: Float(e.trim ?? 0)))
        used[src, default: []].insert(name)
        lines.append(
            String(
                format: "  %@  %.1f s, %@, %.1f MB", name.padding(toLength: 26, withPad: " ", startingAt: 0), Float(n) / 44100,
                ch.count == 2 ? "stereo" : "mono", Float(size) / 1e6))
    }
    /// AAC in a CAF file: 256 kbit/s for two channels, 128 for one
    static func encode(_ ch: [[Float]], _ k: Float, _ url: URL) throws {
        let c = ch.count, n = ch[0].count
        var out = AudioStreamBasicDescription(), size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        out.mFormatID = kAudioFormatMPEG4AAC
        out.mSampleRate = 44100
        out.mChannelsPerFrame = UInt32(c)
        guard AudioFormatGetProperty(kAudioFormatProperty_FormatInfo, 0, nil, &size, &out) == noErr else { throw Fault("no AAC here") }
        var f: ExtAudioFileRef?
        guard ExtAudioFileCreateWithURL(url as CFURL, kAudioFileCAFType, &out, nil, AudioFileFlags.eraseFile.rawValue, &f) == noErr, let f
        else {
            throw Fault("cannot write \(url.path)")
        }
        defer { ExtAudioFileDispose(f) }
        var inside = ReelReader.format(c)
        guard ExtAudioFileSetProperty(f, kExtAudioFileProperty_ClientDataFormat, size, &inside) == noErr else { throw Fault("cannot pack") }
        var conv: AudioConverterRef?, z = UInt32(MemoryLayout<AudioConverterRef?>.size)
        guard ExtAudioFileGetProperty(f, kExtAudioFileProperty_AudioConverter, &z, &conv) == noErr, let conv else {
            throw Fault("cannot pack")
        }
        var rate = UInt32(128_000 * c), none: CFArray?
        guard AudioConverterSetProperty(conv, kAudioConverterEncodeBitRate, 4, &rate) == noErr,
            ExtAudioFileSetProperty(f, kExtAudioFileProperty_ConverterConfig, UInt32(MemoryLayout<CFArray?>.size), &none) == noErr
        else { throw Fault("cannot pack at \(rate) bits a second") }
        var at = 0, p = [Int16](repeating: 0, count: 65536 * c)
        while at < n {
            let m = min(65536, n - at)
            for s in 0..<c { for i in 0..<m { p[i * c + s] = Int16(max(-1, min(1, ch[s][at + i] * k)) * 32767) } }
            let ok = p.withUnsafeMutableBytes { q -> OSStatus in
                var l = AudioBufferList(
                    mNumberBuffers: 1,
                    mBuffers: AudioBuffer(mNumberChannels: UInt32(c), mDataByteSize: UInt32(m * c * 2), mData: q.baseAddress))
                return ExtAudioFileWrite(f, UInt32(m), &l)
            }
            guard ok == noErr else { throw Fault("cannot pack (\(ok))") }
            at += m
        }
    }
    private static func length(_ url: URL) throws -> Int {
        var f: ExtAudioFileRef?, n: Int64 = 0, z = UInt32(MemoryLayout<Int64>.size)
        guard ExtAudioFileOpenURL(url as CFURL, &f) == noErr, let f else { throw Fault("cannot read back what was packed") }
        defer { ExtAudioFileDispose(f) }
        guard ExtAudioFileGetProperty(f, kExtAudioFileProperty_FileLengthFrames, &z, &n) == noErr else { throw Fault("has no length") }
        return Int(n)
    }

    // MARK: the file
    /// Levels of a group: its middle comes to 0 LUFS. Each keeps its own difference as it was in the recording, at most 4 dB,
    /// so that steps are not all alike. Recordings from different places are never compared with one another.
    private static func levels(_ l: [(natural: Float, group: String, each: Bool)]) -> [Float] {
        l.map { x in
            if x.each { return 0 }
            let g = l.filter { !$0.each && $0.group == x.group }.map(\.natural).sorted(), mid = g[g.count / 2]
            return max(-4, min(4, x.natural - (g.count % 2 == 0 ? (mid + g[g.count / 2 - 1]) / 2 : mid)))
        }
    }
    mutating func write(_ out: URL) throws {
        guard !pieces.isEmpty || !longs.isEmpty else { throw Fault("the recipes ask for nothing") }
        pieces = pieces.enumerated().sorted { a, b in
            a.element.group == b.element.group ? a.offset < b.offset : a.element.group < b.element.group
        }.map(\.element)
        let d = Builder.levels(pieces.map { ($0.natural, $0.group + $0.from, $0.each) }),
            e = Builder.levels(longs.map { ($0.natural, $0.group, $0.each) })
        var at = 0
        index.takes = []
        index.reels = []
        for (i, p) in pieces.enumerated() {
            var t = p.take
            t.off = at
            t.gain = p.own * powf(10, (d[i] + p.trim) / 20)
            t.sum = p.a.withUnsafeBufferPointer { SoundPack.sum($0.baseAddress!, $0.count) }
            index.takes.append(t)
            at += p.a.count * 2
        }
        func page(_ x: Int) -> Int { (x + SoundIndex.page - 1) / SoundIndex.page * SoundIndex.page }
        for (i, l) in longs.enumerated() {
            at = page(at)
            var r = l.reel
            r.off = at
            r.gain = l.own * powf(10, (e[i] + l.trim) / 20)
            index.reels.append(r)
            at += r.bytes
        }
        index.data = at
        try SoundPack.check(index)
        let j = JSONEncoder()
        j.outputFormatting = .sortedKeys
        let head = try j.encode(index), tmp = out.appendingPathExtension("part")
        guard FileManager.default.createFile(atPath: tmp.path, contents: nil) else { throw Fault("cannot write \(tmp.path)") }
        let f = try FileHandle(forWritingTo: tmp)
        var long = UInt64(head.count).littleEndian
        try f.write(contentsOf: SoundIndex.magic + Data(bytes: &long, count: 8) + head)
        let b = SoundIndex.base(head.count)
        for (t, p) in zip(index.takes, pieces) {
            try f.seek(toOffset: UInt64(b + t.off))
            try p.a.withUnsafeBytes { try f.write(contentsOf: $0) }
        }
        for (r, l) in zip(index.reels, longs) {
            try f.seek(toOffset: UInt64(b + r.off))
            try f.write(contentsOf: Data(contentsOf: l.data, options: .alwaysMapped))
        }
        try f.close()
        _ = try SoundPack(tmp)  // the game must be able to read it
        guard rename(tmp.path, out.path) == 0 else { throw Fault("cannot write \(out.path)") }
        for (g, l) in Dictionary(grouping: pieces, by: \.group) where l.count < Builder.enough(l[0].take.sound) && l[0].take.loop.isEmpty {
            warnings.append("\(g): only \(l.count) version\(l.count == 1 ? "" : "s"); it will be heard again and again")
        }
        for (n, l) in noise {
            let bad = Set(l.filter { $0.back < 45 }.map(\.at)).count, of = Set(l.map(\.at)).count, low = l.map(\.back).min()!
            if bad > 0 {
                warnings.append(
                    String(
                        format: "%@: in %d of %d cuts the background is less than 45 dB below the peak, at worst %.0f dB", n, bad, of, low))
            }
        }
        warnings.sort()
        lines.append(
            String(
                format: "%d short sounds (%.1f MB in memory), %d reels, %d sources, %.1f MB", pieces.count,
                Float(index.takes.reduce(0) { $0 + $1.count * 2 }) / 1e6, longs.count, index.sources.count, Float(b + at) / 1e6))
    }
    /// what the game has to say about its recordings
    var credits: String {
        var s = "Recordings in PANAME\n\nAll of them were cut, filtered and levelled for the game.\n"
        for i in index.sources.indices.sorted(by: { index.sources[$0].author.lowercased() < index.sources[$1].author.lowercased() }) {
            guard let u = used[i] else { continue }
            let x = index.sources[i]
            s +=
                "\n\(x.title) - \(x.author)\n\(x.licence)\(Builder.address(x.licence))\n\(x.page)\nUsed for: \(u.sorted().joined(separator: ", "))\n"
        }
        return s
    }
    private static func address(_ l: String) -> String {
        if l.hasPrefix("CC BY ") { return ", https://creativecommons.org/licenses/by/\(l.dropFirst(6))/" }
        return l.hasPrefix("CC0") ? ", https://creativecommons.org/publicdomain/zero/1.0/" : ""
    }

    // MARK: help with cutting
    /// Finds single sounds in a long recording: where the level jumps 12 dB above what lies behind it. Start and end in seconds, as `cuts` wants them.
    static func look(_ url: URL, _ from: Double, _ to: Double) throws -> [(Double, Double, Float)] {
        let ch = try load(url, from, to, most: true), n = ch[0].count, w = 220
        var f = Take.Filter(120, 0.7, 44100)
        let a = (0..<n).map { i in f.high(ch.reduce(0) { $0 + $1[i] } / Float(ch.count)) }
        let e = stride(from: 0, to: n - w, by: w).map { s in decibels((a[s..<(s + w)].reduce(0) { $0 + $1 * $1 } / Float(w)).squareRoot()) }
        if e.count < 50 { return [] }
        let floor = e.sorted()[e.count / 5]
        var out: [(Double, Double, Float)] = [], i = 2
        while i < e.count {
            guard e[i] > floor + 12, e[i] > e[i - 2] + 8 else {
                i += 1
                continue
            }
            var top = e[i], j = i
            while j + 1 < e.count, e[j + 1] > max(floor + 4, top - 40), j - i < 300 {
                j += 1
                top = max(top, e[j])
                if j > i + 24 && e[j] > e[j - 2] + 10 && e[j] > floor + 12 { break }  // the next one
            }
            out.append((from + Double(max(0, i - 3) * w) / 44100, from + Double(j * w) / 44100, top - floor))
            i = j + 1
        }
        return out
    }
}

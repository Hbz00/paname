import AudioToolbox
import Foundation
import os

/// Layout of `sounds.pack`: magic, length of the header (8 bytes), JSON header, then the data, which begins on the next page of 16 KB.
/// Written by tools/soundpack, read by `SoundPack`. Places in the data are counted in bytes from its beginning.
struct SoundIndex: Codable {
    static let magic = Data("PANSOUN1".utf8), page = 16384
    static func base(_ header: Int) -> Int { (16 + header + page - 1) / page * page }
    /// where a recording comes from. Nothing gets into the file without all four.
    struct Source: Codable, Equatable { var title: String, author: String, page: String, licence: String }
    /// A short mono recording, 16 bit at 44.1 kHz, which takes the place of a sound made in code (see `Snd`).
    /// count, lead and loop in samples; lead: how much there is before the strike; loop: empty, or first sample and the one after the last;
    /// gain: factor that brings it to 0 LUFS; sum: see `SoundPack.sum`
    struct Take: Codable, Equatable {
        var sound: String, sub: Int, layer: Int, off: Int, count: Int, lead: Int, loop: [Int], gain: Float, sum: UInt32, source: Int
        /// the same sound from further away, see `Bank.afar`; how far the pitch may change each time, in semitones; left out: as the game does it
        var far: Bool? = nil, pitch: Float? = nil
    }
    /// A long recording, compressed (AAC in a CAF file of its own), read from the disk while it plays.
    /// cross: frames of the end that are laid over the beginning when it goes round; bar: frames of one bar, for music, else 0
    struct Reel: Codable, Equatable {
        var name: String, off: Int, bytes: Int, frames: Int, channels: Int, loop: Bool, cross: Int, bar: Int, gain: Float, source: Int
    }
    /// length of the data, so that a file cut short is found out before it is used
    var data = 0
    var takes: [Take] = [], reels: [Reel] = [], sources: [Source] = []
}

/// Recordings from one file. Opening it checks every number in the header and copies the short recordings into memory,
/// because a page read from the disk on the audio thread would be a gap in the sound.
final class SoundPack {
    struct Broken: Error, CustomStringConvertible {
        var description: String
        init(_ s: String) { description = s }
    }
    static let layers = 4, most = 70 << 20
    /// how many samples a short sound may have: a bell rings for long, and what goes round should not come round too soon
    static func longest(_ sound: String) -> Int {
        guard let s = Snd.named[sound] else { return 0 }
        return (s == .bell || s == .shutter || s.lasting ? 14 : 6) * 44100
    }
    let index: SoundIndex, base: Int
    /// the samples of every take, in the order of the header
    let samples: [UnsafePointer<Int16>]
    private let file: Int32, block: UnsafeMutablePointer<Int16>
    private(set) var names: [String: Int32] = [:]
    /// several recordings for one name: `cafe.inside`, `cafe.inside.2`, `cafe.inside.3` …
    private var others: [String: [Int32]] = [:]
    /// memory of the short recordings in bytes
    let bytes: Int

    /// The file of the app, or the one that PANAME_SOUNDS names. `PANAME_SOUNDS=off`: only sounds made in code.
    static func open() -> SoundPack? {
        let wish = ProcessInfo.processInfo.environment["PANAME_SOUNDS"]
        if wish == "off" { return nil }
        guard let u = wish.map({ URL(fileURLWithPath: $0) }) ?? Bundle.main.url(forResource: "sounds", withExtension: "pack") else {
            return nil
        }
        do {
            let p = try SoundPack(u)
            NSLog("PANAME: %d short and %d long recordings, %.1f MB in memory", p.samples.count, p.index.reels.count, Float(p.bytes) / 1e6)
            return p
        } catch {
            NSLog("PANAME: sounds.pack is not used, every sound is made in code: %@", "\(error)")
            return nil
        }
    }

    init(_ url: URL) throws {
        let f = Darwin.open(url.path, O_RDONLY)
        if f < 0 { throw Broken("cannot be opened") }
        var keep = false
        defer { if !keep { close(f) } }
        var st = stat()
        guard fstat(f, &st) == 0, st.st_mode & S_IFMT == S_IFREG else { throw Broken("is not a file") }
        let size = Int(st.st_size)
        guard size > 16, let head = SoundPack.read(f, 0, 16), head.prefix(8) == SoundIndex.magic else {
            throw Broken("has the wrong magic")
        }
        let long = head.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 8, as: UInt64.self) }
        guard long > 1, long <= UInt64(min(size - 16, 64 << 20)) else { throw Broken("has a header of \(long) bytes") }
        guard let json = SoundPack.read(f, 16, Int(long)), let x = try? JSONDecoder().decode(SoundIndex.self, from: json) else {
            throw Broken("has a header that cannot be read")
        }
        let b = SoundIndex.base(Int(long))
        guard x.data >= 0, x.data <= size, b + x.data == size else {
            throw Broken("is \(size) bytes long, not the \(b) + \(x.data) of its header")
        }
        try SoundPack.check(x)
        // one block for all short recordings
        let n = x.takes.reduce(0) { $0 + $1.count }
        let m = UnsafeMutablePointer<Int16>.allocate(capacity: max(n, 1))
        defer { if !keep { m.deallocate() } }
        var at = 0, list: [UnsafePointer<Int16>] = []
        for t in x.takes {
            guard SoundPack.read(f, b + t.off, t.count * 2, into: m + at) else { throw Broken("cannot be read at \(t.sound) \(t.sub)") }
            guard SoundPack.sum(m + at, t.count) == t.sum else { throw Broken("is damaged at \(t.sound) \(t.sub)") }
            list.append(UnsafePointer(m + at))
            at += t.count
        }
        keep = true
        file = f
        block = m
        samples = list
        bytes = n * 2
        index = x
        base = b
        for (i, r) in x.reels.enumerated() { names[r.name] = Int32(i) }
        for n in names.keys {
            others[n] = [names[n]!] + (2...9).prefix { names["\(n).\($0)"] != nil }.map { names["\(n).\($0)"]! }
        }
    }
    deinit {
        close(file)
        block.deallocate()
    }

    /// every place, length and level of the header, before anything is read
    static func check(_ x: SoundIndex) throws {
        func inside(_ off: Int, _ bytes: Int) -> Bool { off >= 0 && bytes > 0 && bytes <= x.data && off <= x.data - bytes }
        func sane(_ g: Float) -> Bool { g.isFinite && g > 0 && g < 1e4 }
        for (i, s) in x.sources.enumerated() {
            guard [s.title, s.author, s.page, s.licence].allSatisfy({ !$0.trimmingCharacters(in: .whitespaces).isEmpty }) else {
                throw Broken("has no author, page or licence for source \(i)")
            }
        }
        var total = 0
        for (i, t) in x.takes.enumerated() {
            let w = "take \(i) (\(t.sound) \(t.sub))"
            guard t.count >= 2, t.count <= longest(t.sound), t.off % 2 == 0, inside(t.off, t.count * 2) else {
                throw Broken("has a wrong place for \(w)")
            }
            guard (0..<32).contains(t.sub), (0..<layers).contains(t.layer) else { throw Broken("has a wrong number in \(w)") }
            guard (0..<t.count).contains(t.lead), sane(t.gain) else { throw Broken("has a wrong lead or level in \(w)") }
            if !t.loop.isEmpty {
                guard t.loop.count == 2, t.loop[0] >= 0, t.loop[1] <= t.count, t.loop[1] - t.loop[0] >= 441 else {
                    throw Broken("has a wrong loop in \(w)")
                }
            }
            guard (0...12).contains(t.pitch ?? 0) else { throw Broken("has a wrong pitch in \(w)") }
            guard x.sources.indices.contains(t.source) else { throw Broken("has no source for \(w)") }
            total += t.count * 2
        }
        guard total <= most else { throw Broken("holds \(total >> 20) MB of short recordings, \(most >> 20) are allowed") }
        var seen = Set<String>()
        for r in x.reels {
            guard !r.name.isEmpty, seen.insert(r.name).inserted else { throw Broken("names a reel twice or not at all: '\(r.name)'") }
            guard inside(r.off, r.bytes), (1...2).contains(r.channels), (4410...44100 * 7200).contains(r.frames), sane(r.gain) else {
                throw Broken("has wrong numbers for reel \(r.name)")
            }
            guard r.cross >= 0, r.cross <= r.frames / 2, (0...r.frames).contains(r.bar) else {
                throw Broken("has a wrong loop for reel \(r.name)")
            }
            guard x.sources.indices.contains(r.source) else { throw Broken("has no source for reel \(r.name)") }
        }
    }
    /// a number that changes when a sample changes or two change places
    static func sum(_ p: UnsafePointer<Int16>, _ n: Int) -> UInt32 {
        var a: UInt32 = 1, b: UInt32 = 0
        for i in 0..<n {
            a = a &+ UInt32(UInt16(bitPattern: p[i]))
            b = b &+ a
        }
        return a ^ (b << 16 | b >> 16)
    }

    private static func read(_ f: Int32, _ off: Int, _ n: Int, into p: UnsafeMutableRawPointer) -> Bool {
        var at = 0
        while at < n {
            let k = pread(f, p + at, n - at, off_t(off + at))
            if k < 0 && errno == EINTR { continue }
            if k <= 0 { return false }
            at += k
        }
        return true
    }
    private static func read(_ f: Int32, _ off: Int, _ n: Int) -> Data? {
        var d = Data(count: n)
        return d.withUnsafeMutableBytes { read(f, off, n, into: $0.baseAddress!) } ? d : nil
    }
    /// bytes of one reel, as many as there are; for the decoder
    fileprivate func bytes(of r: SoundIndex.Reel, _ off: Int, _ n: Int, _ p: UnsafeMutableRawPointer) -> Int {
        let k = max(0, min(n, r.bytes - off))
        return off >= 0 && k > 0 && SoundPack.read(file, base + r.off + off, k, into: p) ? k : 0
    }
    /// the number of a reel, -1 if there is none of this name
    func reel(_ name: String) -> Int32 { names[name] ?? -1 }
    /// one of the recordings of this name; the same `who` always gets the same one
    func reel(_ name: String, _ who: Int) -> Int32 {
        guard let l = others[name] else { return -1 }
        return l[Int(who.magnitude % UInt(l.count))]
    }
}

/// Decodes one reel with the Mac's own AudioToolbox, from anywhere in it, 16 bit at 44.1 kHz, both sides beside each other.
final class ReelReader {
    private final class Part {
        let pack: SoundPack, reel: SoundIndex.Reel
        init(_ p: SoundPack, _ r: SoundIndex.Reel) {
            pack = p
            reel = r
        }
    }
    private let part: Part
    private var file: AudioFileID?, ext: ExtAudioFileRef?
    let channels: Int, frames: Int
    init?(_ pack: SoundPack, _ k: Int) {
        guard pack.index.reels.indices.contains(k) else { return nil }
        part = Part(pack, pack.index.reels[k])
        channels = part.reel.channels
        let ok = AudioFileOpenWithCallbacks(
            Unmanaged.passUnretained(part).toOpaque(),
            { who, at, n, out, got in
                let q = Unmanaged<Part>.fromOpaque(who).takeUnretainedValue()
                got.pointee = UInt32(q.pack.bytes(of: q.reel, Int(at), Int(n), out))
                return noErr
            }, nil, { who in Int64(Unmanaged<Part>.fromOpaque(who).takeUnretainedValue().reel.bytes) }, nil, kAudioFileCAFType, &file)
        frames = part.reel.frames
        guard ok == noErr, let file, ExtAudioFileWrapAudioFileID(file, false, &ext) == noErr, let ext else { return nil }
        var inside = AudioStreamBasicDescription(), size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        guard ExtAudioFileGetProperty(ext, kExtAudioFileProperty_FileDataFormat, &size, &inside) == noErr,
            Int(inside.mChannelsPerFrame) == channels
        else { return nil }
        var f = ReelReader.format(channels)
        guard ExtAudioFileSetProperty(ext, kExtAudioFileProperty_ClientDataFormat, size, &f) == noErr else { return nil }
    }
    deinit {
        if let ext { ExtAudioFileDispose(ext) }
        if let file { AudioFileClose(file) }
    }
    static func format(_ channels: Int) -> AudioStreamBasicDescription {
        let b = UInt32(channels * 2)
        return AudioStreamBasicDescription(
            mSampleRate: 44100, mFormatID: kAudioFormatLinearPCM, mFormatFlags: kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked,
            mBytesPerPacket: b, mFramesPerPacket: 1, mBytesPerFrame: b, mChannelsPerFrame: UInt32(channels), mBitsPerChannel: 16,
            mReserved: 0)
    }
    func seek(_ frame: Int) -> Bool { ExtAudioFileSeek(ext!, Int64(frame)) == noErr }
    /// fills as much as there is; fewer frames than asked for mean the end, or a damaged file
    func read(_ p: UnsafeMutablePointer<Int16>, _ n: Int) -> Int {
        var at = 0
        while at < n {
            var k = UInt32(n - at),
                l = AudioBufferList(
                    mNumberBuffers: 1,
                    mBuffers: AudioBuffer(
                        mNumberChannels: UInt32(channels), mDataByteSize: UInt32((n - at) * channels * 2), mData: p + at * channels))
            guard ExtAudioFileRead(ext!, &k, &l) == noErr, k > 0 else { break }
            at += Int(k)
        }
        return at
    }
}

/// Three seconds of a reel on their way to the audio thread. The worker writes, the audio thread reads; the numbers under `lock` tell each other how far.
/// The lock is only held to copy these numbers. The audio thread never waits for it: if it is taken, it goes on with what it knew.
struct Ring {
    /// frames of the ring, how many of those already heard stay in it (the sides of the bed that run behind still need them), and how many a new reel needs before it may begin
    static let size = 131072, kept = 48000, start = 11025, count = 20
    let p = UnsafeMutablePointer<Int16>.allocate(capacity: Ring.size * 2), lock = UnsafeMutablePointer<os_unfair_lock>.allocate(capacity: 1)
    /// play: goes up with every new use of the ring; written, read: frames since that use began; end: total length, -1 while it is not known or endless
    var play: Int32 = 0, written = 0, read = 0, end = -1, open = false
    /// times that it ran dry
    var faults = 0
    init() {
        lock.initialize(to: os_unfair_lock())
        p.initialize(repeating: 0, count: Ring.size * 2)
    }
}

/// Reads long recordings ahead of the audio thread: up to twenty at a time. The game says what it wants once per picture (`want`),
/// one worker thread keeps the rings full (`fill`). Tests have no worker and call `fill` themselves.
final class Streams {
    let pack: SoundPack
    /// one place for each ring; the rings themselves are made when they are first needed and stay
    let rings = UnsafeMutablePointer<UnsafeMutablePointer<Ring>?>.allocate(capacity: Ring.count)
    /// who plays it and which reel it is; `turn` starts the same one again from the beginning
    private struct Use {
        var who: Int32, reel: Int32, turn: Int32, play: Int32, seen: Int
    }
    private var uses = [Use?](repeating: nil, count: Ring.count), plays: Int32 = 0, pictures = 0
    private struct Order { var k: Int, play: Int32, reel: Int, from: Int }
    private var orders: [Order] = []
    private let gate = NSLock(), bell = DispatchSemaphore(value: 0)
    private var going = false, ended = false
    /// reels that did not find a free ring, and reels that could not be decoded
    private(set) var refused = 0, broken = 0
    /// for tests: always begin at the beginning
    var straight = false
    private var dice: UInt64 = 88172645463325252

    init(_ p: SoundPack) {
        pack = p
        rings.initialize(repeating: nil, count: Ring.count)
    }

    // MARK: the side of the game
    /// The ring in which a reel arrives, and the number of this use. Ask again in every picture for as long as it should sound.
    /// A reel that goes round begins somewhere in the middle, so that a place does not always start with the same bird; whole: from the beginning
    func want(_ who: Int32, _ reel: Int32, turn: Int32 = 0, whole: Bool = false) -> (ring: Int32, play: Int32) {
        guard pack.index.reels.indices.contains(Int(reel)) else { return (-1, 0) }
        var free = -1
        for k in 0..<Ring.count {
            guard let u = uses[k] else {
                if free < 0 { free = k }
                continue
            }
            if u.who == who && u.reel == reel && u.turn == turn {
                uses[k]!.seen = pictures
                return (Int32(k), u.play)
            }
        }
        if free < 0 {
            refused += 1
            return (-1, 0)
        }
        plays &+= 1
        let r = pack.index.reels[Int(reel)], round = r.frames - r.cross
        dice ^= dice << 13
        dice ^= dice >> 7
        dice ^= dice << 17
        uses[free] = Use(who: who, reel: reel, turn: turn, play: plays, seen: pictures)
        gate.lock()
        if rings[free] == nil {
            rings[free] = .allocate(capacity: 1)
            rings[free]!.initialize(to: Ring())
        }
        orders.append(Order(k: free, play: plays, reel: Int(reel), from: r.loop && !whole && !straight ? Int(dice % UInt64(round)) : 0))
        gate.unlock()
        if going { bell.signal() }
        return (Int32(free), plays)
    }
    /// Once per picture, after everything has been asked for. A ring is only used again two seconds after its last use, when its sound has long faded out.
    func turn() {
        pictures += 1
        for k in 0..<Ring.count {
            if let u = uses[k], pictures - u.seen > 120 {
                uses[k] = nil
                gate.lock()
                orders.append(Order(k: k, play: 0, reel: -1, from: 0))
                gate.unlock()
            }
        }
    }
    /// a reel that does not go round has been heard to its end
    func over(_ who: Int32, _ reel: Int32, turn: Int32 = 0) -> Bool {
        guard let k = uses.firstIndex(where: { $0?.who == who && $0?.reel == reel && $0?.turn == turn }), let r = rings[k] else {
            return false
        }
        os_unfair_lock_lock(r.pointee.lock)
        defer { os_unfair_lock_unlock(r.pointee.lock) }
        return r.pointee.play == uses[k]!.play && r.pointee.end >= 0 && r.pointee.read >= r.pointee.end
    }
    var faults: Int { (0..<Ring.count).reduce(0) { $0 + (rings[$1]?.pointee.faults ?? 0) } }
    var busy: Int { uses.reduce(0) { $0 + ($1 == nil ? 0 : 1) } }
    /// memory of the rings in bytes
    var bytes: Int { (0..<Ring.count).reduce(0) { $0 + (rings[$1] == nil ? 0 : Ring.size * 4) } }

    // MARK: the worker
    private final class Job {
        let k: Int, play: Int32, reel: SoundIndex.Reel
        /// two heads: the one that reads, and the one that finishes the round before while they cross
        var main: ReelReader, tail: ReelReader?, at: Int, written = 0, crossing = false, done = false
        init(_ o: Order, _ r: SoundIndex.Reel, _ m: ReelReader) {
            k = o.k
            play = o.play
            reel = r
            main = m
            at = o.from
        }
    }
    private var jobs = [Job?](repeating: nil, count: Ring.count)
    private static let chunk = 8192
    private let a = UnsafeMutablePointer<Int16>.allocate(capacity: Streams.chunk * 2),
        b = UnsafeMutablePointer<Int16>.allocate(capacity: Streams.chunk * 2)

    /// begins to work beside the game
    func start() {
        if going { return }
        going = true
        let t = Thread { [weak self] in
            while true {
                guard let s = self, !s.ended else { return }
                // nothing to do: sleep until somebody wants something
                if s.fill() { _ = s.bell.wait(timeout: .now() + 0.12) } else { s.bell.wait() }
            }
        }
        t.name = "long recordings"
        t.qualityOfService = .userInitiated
        t.start()
    }
    func stop() {
        ended = true
        bell.signal()
    }
    /// One round: takes the orders, then fills whichever ring has least left, piece by piece, until all are full. False if no reel plays.
    @discardableResult func fill() -> Bool {
        gate.lock()
        let list = orders
        orders = []
        gate.unlock()
        for o in list { begin(o) }
        while let j = jobs.compactMap({ $0 }).filter({ !$0.done }).map({ ($0, room($0)) }).filter({ $0.1 >= Streams.chunk })
            .max(by: { $0.1 < $1.1 })?.0
        {
            piece(j)
        }
        return jobs.contains { $0 != nil }
    }
    private func begin(_ o: Order) {
        jobs[o.k] = nil
        guard let r = rings[o.k] else { return }
        os_unfair_lock_lock(r.pointee.lock)
        r.pointee.play = o.play
        r.pointee.written = 0
        r.pointee.read = 0
        r.pointee.end = -1
        r.pointee.open = false
        os_unfair_lock_unlock(r.pointee.lock)
        if o.reel < 0 { return }
        guard let m = ReelReader(pack, o.reel), m.seek(o.from) else {
            broken += 1
            NSLog("PANAME: the recording %@ cannot be played", pack.index.reels[o.reel].name)
            return
        }
        jobs[o.k] = Job(o, pack.index.reels[o.reel], m)
    }
    /// how many frames may be written now without touching what is still needed
    private func room(_ j: Job) -> Int {
        let r = rings[j.k]!
        os_unfair_lock_lock(r.pointee.lock)
        let read = r.pointee.read
        os_unfair_lock_unlock(r.pointee.lock)
        if read > j.written && !j.done {
            // it ran dry and the audio thread went on without: skip what nobody can hear any more, so that music stays on its beat
            skip(j, read + 512 - j.written)
        }
        return Ring.size - Ring.kept - (j.written - read)
    }
    private func skip(_ j: Job, _ n: Int) {
        let round = j.reel.frames - (j.reel.loop ? j.reel.cross : 0)
        j.written += n
        j.at += n
        j.crossing = false
        if j.reel.loop { j.at %= round }
        if j.at >= round || !j.main.seek(j.at) { finish(j) }
    }
    private func finish(_ j: Job) {
        j.done = true
        let r = rings[j.k]!
        os_unfair_lock_lock(r.pointee.lock)
        r.pointee.end = j.written
        r.pointee.open = true
        os_unfair_lock_unlock(r.pointee.lock)
    }
    /// decodes one piece into the ring
    private func piece(_ j: Job) {
        let R = j.reel, round = R.frames - (R.loop ? R.cross : 0)
        if j.at >= round {
            // the end: the second head takes over from the beginning while the first one fades out
            if !R.loop {
                finish(j)
                return
            }
            guard let other = j.tail ?? ReelReader(pack, Int(pack.reel(R.name))), other.seek(0) else {
                finish(j)
                return
            }
            j.tail = j.main
            j.main = other
            j.at = 0
            j.crossing = R.cross > 0
        }
        if j.crossing && j.at >= R.cross { j.crossing = false }
        let n = min(Streams.chunk, (j.crossing ? R.cross : round) - j.at), c = R.channels
        let got = j.main.read(a, n)
        if got < n {
            // shorter than its header says, or damaged: a loop goes round, everything else ends
            for i in (got * c)..<(n * c) { a[i] = 0 }
            if got == 0 && j.at == 0 {
                broken += 1
                finish(j)
                return
            }
        }
        if j.crossing, let t = j.tail {
            let k = t.read(b, n)
            for i in (k * c)..<(n * c) { b[i] = 0 }
            for i in 0..<n {
                // the two ends have nothing in common, so their powers add up to one, not their heights
                let x = (Float(j.at + i) + 0.5) / Float(R.cross) * .pi / 2, up = sinf(x), down = cosf(x)
                for s in 0..<c {
                    let y = Float(a[i * c + s]) * up + Float(b[i * c + s]) * down
                    a[i * c + s] = Int16(max(-32767, min(32767, y)))
                }
            }
        }
        let r = rings[j.k]!, p = r.pointee.p, m = Ring.size - 1
        for i in 0..<n {
            let q = (j.written + i) & m
            p[q * 2] = a[i * c]
            p[q * 2 + 1] = a[i * c + c - 1]
        }
        j.at += n
        j.written += n
        os_unfair_lock_lock(r.pointee.lock)
        r.pointee.written = j.written
        if j.written >= Ring.start { r.pointee.open = true }
        os_unfair_lock_unlock(r.pointee.lock)
        if !R.loop && j.at >= round { finish(j) }
    }
}

/// What the audio thread knows of one ring, and how it reads on in it.
struct Head {
    /// frames it takes to fade when the ring runs dry (20 ms), and how much must have come before it fades in again
    static let fade = 882, again = 22050
    var play: Int32 = 0, at = 0, written = 0, end = -1, open = false, gain: Float = 1, dry = false, begun = false
    /// Hands over how far it has read and learns how far the worker is. Never waits.
    mutating func meet(_ r: UnsafeMutablePointer<Ring>, _ use: Int32) {
        if play != use { self = Head(play: use) }
        guard os_unfair_lock_trylock(r.pointee.lock) else { return }
        if r.pointee.play == use {
            written = r.pointee.written
            end = r.pointee.end
            open = r.pointee.open
            r.pointee.read = at
        }
        os_unfair_lock_unlock(r.pointee.lock)
    }
    /// may it begin?
    var ready: Bool { open && play != 0 }
    var over: Bool { end >= 0 && at >= end }
    /// The next c frames of both sides, and if asked for the same `Ring.kept - 1024` frames earlier. False if there is nothing to hear.
    mutating func pull(
        _ r: UnsafeMutablePointer<Ring>, _ c: Int, _ L: UnsafeMutablePointer<Float>, _ R: UnsafeMutablePointer<Float>,
        old: (UnsafeMutablePointer<Float>, UnsafeMutablePointer<Float>)? = nil
    ) -> Bool {
        if !begun {
            if !ready { return false }
            begun = true
        }
        let left = written - at, finite = end >= 0 && written >= end
        if !dry && !finite && left < Head.fade + 2 * c {
            dry = true
            r.pointee.faults += 1
        } else if dry && (left >= Head.again || finite && left > 0) {
            dry = false
        }
        let to: Float = dry ? 0 : 1, step = (dry ? -1 : 1) / Float(Head.fade), p = r.pointee.p, m = Ring.size - 1
        if left <= 0 || (dry && gain <= 0) {
            gain = 0
            at += c
            return false
        }
        for i in 0..<c {
            if gain != to { gain = max(0, min(1, gain + step)) }
            let k = gain * (1 / 32768), q = ((at + i) & m) * 2, on = i < left
            L[i] = on ? Float(p[q]) * k : 0
            R[i] = on ? Float(p[q + 1]) * k : 0
            if let old {
                let e = at + i - (Ring.kept - 1024), z = (e & m) * 2
                let soft = k * max(0, min(1, Float(e) / 8820))
                old.0[i] = e >= 0 && on ? Float(p[z]) * soft : 0
                old.1[i] = e >= 0 && on ? Float(p[z + 1]) * soft : 0
            }
        }
        at += c
        return true
    }
}

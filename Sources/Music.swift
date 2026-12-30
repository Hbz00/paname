import Foundation

/// Music for the rest of the game, three words long:
///
///     music.play("walk")        the piece `music.walk.0` to `music.walk.3` of the pack; nil stops
///     music.level(2, 0.5)       how loud its third layer is, 0 to 1
///     music.sting("win")        a short piece over everything, once
///
/// The layers of a piece run together on the same beat, whether they are heard or not, so that one can come in at any time. A new piece begins on the next bar of the old one.
/// Without recordings nothing sounds, and `play` and `sting` say so.
final class Music {
    private struct Piece {
        var name = "", reels: [Int32] = [], levels: [Float] = [], turn: Int32 = 0
    }
    private struct Sting { var reel: Int32 = -1, turn: Int32 = 0, level: Float = 0, since = 0 }
    private unowned let mixer: Mixer
    private var decks = [Piece(), Piece()], front = -1, next: Piece?, turns: Int32 = 0, stings = [Sting(), Sting()], pictures = 0
    /// what plays, or is about to
    private(set) var theme: String?
    init(_ m: Mixer) { mixer = m }

    func has(_ name: String) -> Bool { mixer.streams.map { s in (0..<4).contains { s.pack.reel("music.\(name).\($0)") >= 0 } } ?? false }
    /// levels: how loud the four layers are at the beginning
    @discardableResult func play(_ name: String?, levels: [Float] = [1, 0, 0, 0]) -> Bool {
        if name == theme { return true }
        guard let name else {
            theme = nil
            next = nil
            front = -1
            return true
        }
        guard has(name), let s = mixer.streams else { return false }
        theme = name
        turns &+= 1
        next = Piece(
            name: name, reels: (0..<4).map { s.pack.reel("music.\(name).\($0)") },
            levels: (0..<4).map { $0 < levels.count ? levels[$0] : 0 }, turn: turns)
        return true
    }
    /// takes half a second to get there
    func level(_ layer: Int, _ value: Float) {
        guard (0..<4).contains(layer), theme != nil else { return }
        let v = max(0, min(1, value))
        if next != nil { next!.levels[layer] = v } else { decks[front].levels[layer] = v }
    }
    @discardableResult func sting(_ name: String, _ level: Float = 1) -> Bool {
        guard let r = mixer.streams?.pack.reel("sting.\(name)", Int(turns)), r >= 0 else { return false }
        turns &+= 1
        let k = stings[0].reel < 0 ? 0 : (stings[1].reel < 0 ? 1 : (stings[0].since < stings[1].since ? 0 : 1))
        stings[k] = Sting(reel: r, turn: turns, level: level, since: pictures)
        return true
    }
    /// The piece that opens the game, `sting.opening`: once, as soon as the pack is there and the first page is on the screen.
    func open(_ first: Bool) {
        if opened || mixer.streams == nil { return }
        opened = true
        if first { sting("opening") }
    }
    private var opened = false
    /// once per picture, before `Mixer.commit`
    func step() {
        guard let s = mixer.streams else { return }
        pictures += 1
        let on = mixer.songs.map(\.on)
        if let n = next {
            // the place of a piece that is still fading is not free yet
            let k = front >= 0 ? 1 - front : (on[0] ? 1 : 0)
            if !on[k] {
                decks[k] = n
                front = k
                next = nil
            }
        }
        for k in 0..<2 where k != front && !on[k] && !decks[k].reels.isEmpty { decks[k] = Piece() }
        let f = mixer.frame
        f.pointee.front = Int32(front)
        for k in 0..<2 {
            for i in 0..<4 {
                let d = decks[k]
                f.pointee.feeds[Feeds.songs + k * 4 + i] =
                    d.reels.isEmpty ? Feed(turn: d.turn) : Feed(reel: d.reels[i], turn: d.turn, whole: true, level: d.levels[i])
            }
            let j = Feeds.stings + k, q = stings[k]
            if q.reel >= 0 && (s.over(Int32(-100 - j), q.reel, turn: q.turn) || pictures - q.since > 60 * 60) { stings[k].reel = -1 }
            f.pointee.feeds[j] = Feed(reel: stings[k].reel, turn: q.turn, whole: true, level: q.level)
        }
    }
}

/// Between the songs: a jingle of the station and somebody who speaks, `radio.0.jingle` and `radio.0.speaker`. Without recordings the music simply goes on.
struct RadioBreak {
    private var parts: [Int32] = [], station = -1, wait: Float = 0, turn: Int32 = 1000, times = 0
    /// how long the music plays between two breaks, in seconds
    static let first: Float = 50, next: Float = 130
    /// who asks for the ring, as `Mixer.commit` does it for the radio
    static let who = Int32(-100 - Feeds.radio)

    /// Once per picture while the radio plays: what is on the air instead of the song, or nil.
    mutating func feed(_ k: Int, _ s: Streams?, _ dt: Float) -> Feed? {
        guard let s else { return nil }
        if k != station {
            station = k
            parts = []
            wait = RadioBreak.first
        }
        if let r = parts.first {
            if !s.over(RadioBreak.who, r, turn: turn) { return Feed(reel: r, turn: turn, whole: true, level: 1) }
            parts.removeFirst()
            turn &+= 1
            if let r = parts.first { return Feed(reel: r, turn: turn, whole: true, level: 1) }
            wait = RadioBreak.next
            return nil
        }
        wait -= dt
        if wait > 0 { return nil }
        times += 1
        turn &+= 1
        parts = ["jingle", "speaker"].map { s.pack.reel("radio.\(k).\($0)", times) }.filter { $0 >= 0 }
        wait = RadioBreak.next
        return parts.first.map { Feed(reel: $0, turn: turn, whole: true, level: 1) }
    }
}

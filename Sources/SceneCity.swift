import Foundation
import simd

/// Which recording of the town is heard where. Place and hour choose one of the reels named `city.<place>.<time>` (see sounds/README.md);
/// from one to the next it takes four seconds. What the pack does not have stays the hum made in code. How loud the town is, `SoundScene` decides as before.
struct CityBed {
    enum Place: String, CaseIterable { case boulevard, street, square, quay, garden, courtyard }
    enum Time: String, CaseIterable { case day, noon, evening, night }

    /// what is known about the spot where the listener stands
    struct Spot {
        enum Ground { case street, square, garden, yard, quay }
        var ground = Ground.street
        /// the nearest road: its class (see `Roads`), how wide it is and how far away its middle
        var road = 1, wide: Float = 10, away: Float = 6
        /// how far it is to the Seine
        var river: Float = 1e6
        /// from house to house, and how much of the view is open, 0 to 1
        var width: Float = 14, open: Float = 0.2
    }
    static func place(_ s: Spot) -> Place {
        switch s.ground {
        case .garden where s.away > s.wide / 2 + 12: return .garden
        case .quay: return .quay
        case .yard where s.open < 0.2: return .courtyard
        default: break
        }
        if s.river < 40 { return .quay }
        if s.ground == .square && s.away > s.wide / 2 + 9 { return .square }
        let busy = s.road >= 3 || s.road == 2 && s.wide >= 12
        if busy && s.away < s.wide / 2 + 12 { return .boulevard }
        return s.ground == .square || s.width > 45 && s.open > 0.3 ? .square : .street
    }
    /// noon is there for the bells: an hour and a half of the game, a minute and a half on the clock
    static func time(_ hour: Float) -> Time {
        if hour >= 11.95 && hour < 13.45 { return .noon }
        return hour >= 7 && hour < 19.5 ? .day : (hour >= 19.5 && hour < 23 ? .evening : .night)
    }
    /// what is looked for, one after the other
    static func names(_ p: Place, _ t: Time) -> [String] {
        ["city.\(p.rawValue).\(t.rawValue)"] + (t == .noon ? ["city.\(p.rawValue).day"] : []) + ["city.\(p.rawValue)"]
    }

    private(set) var place: Place?
    private var rival: Place?, since: Float = 0
    /// counts the changes of place, so that another side street may have another recording
    private var visit = 0
    /// the two feeds: which reel each has, which of them leads, and how far the change has got
    private var reels = (Int32(-1), Int32(-1)), second = false, change: Float = 1
    static let patience: Float = 2, fade: Float = 4

    /// The listener is somewhere else at once, as after a trip by metro.
    mutating func jump() { place = nil }
    /// Once per picture. `find` gives the number of a reel in the pack, or -1; of several with one name the one for this visit.
    mutating func step(_ s: Spot, hour: Float, _ dt: Float, _ find: (String, Int) -> Int32) -> (Feed, Feed) {
        // a doorway or a crossing does not make a new place
        let here = CityBed.place(s)
        if here == place || place == nil {
            place = here
            rival = nil
        } else if here != rival {
            rival = here
            since = 0
        } else {
            since += dt
            if since >= CityBed.patience {
                place = here
                visit += 1
            }
        }
        var want: Int32 = -1
        for n in CityBed.names(place!, CityBed.time(hour)) where want < 0 { want = find(n, visit) }
        change = min(1, change + dt / CityBed.fade)
        if change >= 1 && want != (second ? reels.1 : reels.0) {
            second.toggle()
            if second { reels.1 = want } else { reels.0 = want }
            change = 0
        }
        let a = change * .pi / 2, on = sinf(a), off = change >= 1 ? 0 : cosf(a)
        // the one that has faded out gives its place on the disk back
        if change >= 1 { if second { reels.0 = -1 } else { reels.1 = -1 } }
        return (Feed(reel: reels.0, level: second ? off : on), Feed(reel: reels.1, level: second ? on : off))
    }
}

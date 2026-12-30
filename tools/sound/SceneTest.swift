import Foundation
import simd

/// Checks of the choice between the recordings of the town: which place is heard where, and how one gives way to the next.
enum SceneTest {
    static func check(_ ok: Bool, _ m: String) { SoundTest.check(ok, m) }
    static func run(_ out: String) {
        print("-- which hum is heard where")
        typealias S = CityBed.Spot
        let table: [(String, S, CityBed.Place)] = [
            ("pavement of the boulevard Saint-Germain", S(road: 3, wide: 16, away: 11, width: 30, open: 0.2), .boulevard),
            ("rue de Rennes", S(road: 2, wide: 14, away: 9, width: 20, open: 0.15), .boulevard),
            ("rue de Seine", S(road: 1, wide: 6, away: 4, width: 11, open: 0.1), .street),
            ("a lane without cars", S(road: 0, wide: 4, away: 1, width: 7, open: 0.1), .street),
            ("a side street 40 m from the boulevard", S(road: 1, wide: 6, away: 3, width: 12, open: 0.15), .street),
            ("middle of the place Saint-Sulpice", S(ground: .square, road: 1, wide: 9, away: 40, width: 90, open: 0.5), .square),
            ("edge of the square, at the roadway", S(ground: .square, road: 1, wide: 9, away: 7, width: 60, open: 0.2), .square),
            ("Luxembourg, by the basin", S(ground: .garden, road: 1, wide: 8, away: 180, width: 120, open: 1), .garden),
            (
                "behind the fence of the garden, at the road", S(ground: .garden, road: 3, wide: 14, away: 12, width: 60, open: 0.5),
                .boulevard
            ),
            ("yard of a house", S(ground: .yard, road: 1, wide: 6, away: 25, width: 12, open: 0), .courtyard),
            ("a yard open to the street", S(ground: .yard, road: 1, wide: 6, away: 12, width: 20, open: 0.3), .street),
            ("quai de Conti, at the parapet", S(road: 3, wide: 13, away: 12, river: 18, width: 100, open: 0.6), .quay),
            ("on the bank below", S(ground: .quay, road: 0, wide: 4, away: 25, river: 5, width: 120, open: 0.6), .quay)
        ]
        for (n, s, p) in table { check(CityBed.place(s) == p, "\(n): \(CityBed.place(s)) (\(p))") }
        check(
            [Float(0), 6.9, 7, 11.9, 12, 13.4, 13.5, 19.4, 19.5, 22.9, 23].map(CityBed.time) == [
                .night, .night, .day, .day, .noon, .noon, .day, .day, .evening, .evening, .night
            ],
            "day from 7, noon for an hour and a half, evening from 19:30, night from 23")

        // from one place to the next
        let have: [String: Int32] = [
            "city.boulevard.day": 1, "city.street": 2, "city.garden.day": 3, "city.street.night": 4, "city.boulevard.night": 5,
            "city.garden.noon": 6
        ]
        let a = table[0].1, b = table[2].1
        var q = CityBed(), last = (Feed(), Feed()), jump: Float = 0, low: Float = 9, high: Float = 0, asked = Set<String>(),
            visits: [Int] = [], back = false
        /// secs of standing at s; watches the levels
        func go(_ s: S, _ hour: Float, _ secs: Float) {
            for _ in 0..<Int(secs * 60) {
                let l = q.step(s, hour: hour, 1 / 60) { n, visit in
                    asked.insert(n)
                    if let v = visits.last, v > visit { back = true }
                    if visits.last != visit { visits.append(visit) }
                    return have[n] ?? -1
                }
                for (x, y) in [(l.0, last.0), (l.1, last.1)] {
                    jump = max(jump, abs((x.reel < 0 ? 0 : x.level) - (y.reel < 0 ? 0 : y.level)))
                }
                let e = (l.0.reel < 0 ? 0 : l.0.level * l.0.level) + (l.1.reel < 0 ? 0 : l.1.level * l.1.level)
                (low, high) = (min(low, e), max(high, e))
                last = l
            }
        }
        func now() -> [Int32] { [last.0, last.1].filter { $0.reel >= 0 && $0.level > 0.99 }.map(\.reel) }
        go(a, 12, 6)
        check(now() == [1], "a boulevard at noon")
        (jump, low, high) = (0, 9, 0)
        go(b, 12, 1.5)
        go(a, 12, 3)
        check(now() == [1] && jump == 0, "a second and a half in a side street change nothing")
        go(b, 12, CityBed.patience + CityBed.fade + 0.2)
        check(
            now() == [2],
            "the side street comes after \(CityBed.patience) s, over \(CityBed.fade) s; without one for the day the plain one is taken")
        check(jump < 0.03 && low > 0.98 && high < 1.02, "no step, and always equally loud together (\(low) to \(high))")
        go(b, 23.5, 5)
        check(now() == [4], "the night has a recording of its own")
        go(table[9].1, 23.5, 7)
        check(now().isEmpty && last.0.reel < 0 && last.1.reel < 0, "a courtyard has none here: the hum made in code comes back")
        go(a, 12, 0.5)
        go(b, 12, 0.5)
        q.jump()
        go(table[7].1, 12, 5)
        check(now() == [6], "after a trip by metro the garden is there at once, with the bells of noon")
        go(table[7].1, 14, 5)
        check(now() == [3], "in the afternoon without them")
        check(visits.count == 3 && !back, "each new place counts as a visit, for the choice among several recordings (\(visits))")
        // whoever walks to and fro on the border hears no flutter
        go(a, 12, 7)
        var turns = 0, was: Int32 = 1
        for i in 0..<60 {
            go(i % 2 == 0 ? a : b, 12, 1)
            if let n = now().first, n != was { (was, turns) = (n, turns + 1) }
        }
        check(turns <= 1, "a minute on the border: \(turns) changes")
        check(asked.allSatisfy { Builder.known(reel: $0) }, "every name it asks for is one a recipe may use (\(asked.count))")
    }
}

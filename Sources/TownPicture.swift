import Foundation
import simd

extension SelfTest {
    // Feed one row to the same camera as a town at: file. Coordinates are metres east and south.
    static func pictureRow(_ t: Town) -> String {
        let env = ProcessInfo.processInfo.environment
        guard !t.invented, let name = env["PANAME_VIEW"], let hour = env["PANAME_HOUR"].flatMap(Float.init),
            let rain = env["PANAME_RAIN"].flatMap(Float.init), (0..<24).contains(hour), (0...1).contains(rain)
        else { stop("picture needs the Paris plan, a place, hour and rain") }

        func row(_ p: V2, _ heading: Float, _ up: Float, _ drop: Float = 0) -> String {
            "view \(p.x) \(p.y) \(heading) \(up) \(hour) \(rain) \(drop)"
        }
        let places = TownPlaces.of(t)
        let views = places.stills + places.speed + places.views
        if let view = views.first(where: { $0.0.localizedCaseInsensitiveCompare(name) == .orderedSame }) {
            return row(view.1, view.2, view.3, view.3 > 10 ? 12 : 0)
        }
        if let district = t.districts.first(where: { $0.0.localizedCaseInsensitiveCompare(name) == .orderedSame }) {
            return row(district.1, 0, 45, 35)
        }
        let fields = name.split(separator: " ")
        if fields.count == 2, let x = Float(fields[0]), let z = Float(fields[1]) {
            let p = V2(x, z)
            guard abs(x) < 10000, abs(z) < 10000, t.known(p) else { stop("coordinates outside the district") }
            return row(p, 0, 1.7)
        }
        // A fitted shop gives a repeatable camera even after a rename.
        if name.hasPrefix("shop-"), let trade = Int(name.dropFirst(5)), !Trade.of(trade).words.isEmpty {
            for tile in t.tiles.values.sorted(by: { ($0.x, $0.z) < ($1.x, $1.z) }) {
                let base = V2(tile.origin.x, tile.origin.z)
                for front in tile.plans {
                    for item in front.plan.items where item.kind == .shop && item.trade == trade && item.w > 3 {
                        let target = base + front.run.at(item.s)
                        let eye = base + front.run.at(item.s, 5)
                        if t.known(eye) && !t.inside(eye) {
                            return row(eye, headingOf(target - eye), 2.1, -7)
                        }
                    }
                }
            }
            stop("no open viewpoint for \(name) near the start")
        }
        stop("unknown place '\(name)'. Try shop-9, x z or " + views.map { $0.0 }.joined(separator: ", "), unknown: true)
    }
}

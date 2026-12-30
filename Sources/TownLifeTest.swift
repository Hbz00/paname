import Foundation
import simd

extension SelfTest {
    private static func roadReason(_ p: Ped, _ w: TownWalk) -> String {
        if p.state != .walk { return p.fellFrom == nil ? "\(p.state)" : "fallen rider \(p.state)" }
        if g.time - p.pushedAt < 0.5 || (p.mind?.bumped ?? 0) > 0 { return "pushed" }
        guard let m = p.mind else { return w.kind(p) }
        if m.own { return "waiter" }
        if m.friend != nil { return "friend, \(w.kind(p))" }
        if m.mode == .legs { return "legs \(m.then) \(m.errand)" }
        if let r = m.town, r.edge.kind != 0 { return "crossing kind \(r.edge.kind), \(w.kind(p))" }
        if abs(m.du) > 0.1 || len(m.press) > 0.01 { return "stepping aside" }
        return "\(m.mode) \(w.kind(p))"
    }
    /// A shower starts in the same street, with the same crowd, twenty seconds before the second photograph.
    static func townLife(_ town: Town, _ parts: [String]) {
        let hours: [Float] = [9, 13, 18.5, 22]
        let part = parts.dropFirst().first.flatMap(Int.init)
        guard parts.count == 1 || parts.count == 2 && hours.indices.contains(part ?? -1) else {
            return check(false, "use life or life:0 through life:3")
        }
        guard let w = town.walk, town.street != nil else { return check(false, "town life needs a surveyed plan") }
        begin()
        g.timeTownLife = true
        Driver.tell = true
        defer {
            g.timeTownLife = false
            Driver.tell = false
        }
        let life = g.life.streets
        g.dayRate = 0
        g.player.hp = 1e6
        var places = [V2(1160, 263), V2(1471, 414), V2(1073, 588), V2(1233, 43), V2(1871, 288)]
        if town.file.wholeSixth { places.append(V2(1327, 1047)) }
        places.append(V2(1690, -110))
        for (index, hour) in hours.enumerated() where part == nil || part == index {
            for (i, at) in places.enumerated() {
                g.sky.hour = hour
                g.fixedRain = 0
                g.rain = 0
                g.life.cafes.anew()
                let spot = w.spot(at)
                town.arrive(spot)
                let focus = g.city.cafes.filter { dist($0.mid, spot) < 32 && dist($0.mid, spot) > 3 && g.city.raycast(spot, $0.mid) > 0.98 }
                    .min { dist($0.mid, spot) < dist($1.mid, spot) }
                put(spot, focus.map { headingOf($0.mid - spot) } ?? Float(i) * 1.17)
                sim(1)  // Exclude the first second after arrival, including the initial fill.
                var known = Set(g.peds.map(\.serial)), riders = Set(g.life.riders.all.map { $0.v.id })
                var waiting = Set<Int>()
                for wet in [false, true] {
                    let name = "town_life_\(Int(at.x))_\(Int(at.y))_\(Int(hour*10))_" + (wet ? "rain" : "dry")
                    let started = life.begun, finished = life.finished, served = life.served, entries = life.entrances, exits = life.exits
                    var hurt: [Int: Int] = [:]
                    var came = 0, red = 0, road = 0, wall = 0, table = 0, car = 0, looks = 0, pairs = 0, overlap = 0
                    var reasons: [String: (count: Int, at: V2)] = [:]
                    var times = [Double]()
                    var aims = 0, walkers = 0, bikes = 0, scooters = 0
                    var umbrella = 0, exposed = 0, crowd = 0
                    g.fixedRain = wet ? 1 : 0
                    let steps = wet ? 1200 : 2160
                    times.reserveCapacity(steps)
                    func arrival(_ who: String, _ q: V2, _ source: String, _ tick: Int) {
                        came += 1
                        let at = String(format: "%.1f m at (%.2f, %.2f)", dist(q, g.player.pos), q.x, q.y)
                        log("\(name) tick \(tick) appeared in sight \(who) \(at) from \(source)")
                    }
                    for tick in 1...steps {
                        g.lifeCPU = 0
                        g.tick(1 / 60)
                        times.append(Double(g.lifeCPU) / 1e6)
                        for p in g.peds where !p.removed && p.role == .civ && known.insert(p.serial).inserted && g.seen(p.pos, 1.2) {
                            if let id = p.fellFrom, riders.contains(id) {
                                log("\(name) tick \(tick) rider \(id) fell in sight at \(dist(p.pos, g.player.pos)) m from \(p.source)")
                                continue
                            }
                            let guest = p.spot >= 0 && g.life.cafes.held.contains(p.spot)
                            let who = p.fellFrom != nil ? "rider" : p.mind?.own == true ? "waiter" : guest ? "guest" : "walker"
                            arrival("\(who) \(p.serial)", p.pos, p.source, tick)
                        }
                        for r in g.life.riders.all where riders.insert(r.v.id).inserted && g.seen(r.v.pos, 1.2) {
                            arrival("rider \(r.v.id)", r.v.pos, "fillTown at \(r.from)", tick)
                        }
                        if tick % 15 != 0 { continue }
                        for r in g.life.riders.all {
                            let v = r.v
                            if v.bike >= 0 { bikes += 1 } else { scooters += 1 }
                            if abs(v.speed) < 0.4, let d = v.driver,
                                d.path.prefix(4).contains(where: {
                                    $0.signal >= 0 && dist($0.p, v.pos) < 14 && g.lightState($0.node, $0.signal) == 2
                                })
                            {
                                if waiting.insert(v.id).inserted { red += 1 }
                            } else if abs(v.speed) > 1 {
                                waiting.remove(v.id)
                            }
                        }
                        for p in g.peds where !p.removed && p.role == .civ && !p.out && !p.fig.node.isHidden {
                            looks += 1
                            let k = town.what(p.pos)
                            if k == .house { wall += 1 }
                            if k == .road && w.kind(p) != "beside the stripes" {
                                // Whoever fell or runs from an accident may be there, but not for long.
                                if p.state == .walk { road += 1 } else { hurt[p.serial, default: 0] += 1 }
                                reasons[roadReason(p, w), default: (0, p.pos)].count += 1
                            }
                            if g.vehicles.contains(where: { abs($0.y - p.y) < 1.6 && $0.contains(p.pos, 0.03) }) { car += 1 }
                            if g.props.values.contains(where: { $0.prop.kind == 0 && !$0.loose && dist($0.p, p.pos) < 0.45 }) { table += 1 }
                            if let f = p.mind?.friend {
                                pairs += 1
                                if dist(f.pos, p.pos) < 0.46 { overlap += 1 }
                            }
                            if p.state != .walk || p.mind?.own == true { continue }
                            walkers += 1
                            if p.mind?.trip != nil || p.mind?.friend?.mind?.trip != nil { aims += 1 }
                            if tick == steps && p.fig.scene != "sit" {
                                exposed += 1
                                if (p.mind?.brolly?.k ?? 0) > 0.9 { umbrella += 1 }
                            }
                        }
                        crowd += 1
                    }
                    let samples = Double(crowd)
                    log(
                        name
                            + String(
                                format: " mean walkers %.1f with aim %.1f, bikes %.1f, scooters %.1f",
                                Double(walkers) / samples, Double(aims) / samples, Double(bikes) / samples, Double(scooters) / samples))
                    log("errands began \(life.begun-started), finished \(life.finished-finished)")
                    log("through doors in \(life.entrances-entries) out \(life.exits-exits)")
                    log("tables served \(life.served-served), umbrellas \(umbrella)/\(exposed), red stops \(red)")
                    log("looks \(looks), walls \(wall), cars \(car), tables \(table), road \(road), after an accident \(hurt.count)")
                    log("overlapping pairs \(overlap)/\(pairs), appeared in sight \(came)")
                    for (reason, info) in reasons.sorted(by: { ($0.value.count, $1.key) > ($1.value.count, $0.key) }).prefix(3) {
                        log("road \(info.count) \(reason)" + String(format: " at (%.2f, %.2f)", info.at.x, info.at.y))
                    }
                    times.sort()
                    let mean = times.reduce(0, +) / Double(steps), p99 = times[(steps * 99 - 1) / 100], peak = times[steps - 1]
                    log(String(format: "people and crowd fill, ms/tick CPU mean %.3f p99 %.3f max %.3f", mean, p99, peak))
                    check(mean < 1 && peak < 2.5, "people and crowd fill CPU at \(name)")
                    check(
                        (looks > 0 || town.file.wholeSixth && i == 5 && !TownWalk.openGarden(hour)) && wall == 0 && road * 200 <= looks,
                        "on foot at \(name)")
                    let longest = Float(hurt.values.max() ?? 0) / 4
                    check(longest <= 15, String(format: "off the roadway %.1f s after an accident at %@", longest, name))
                    check(came == 0, "no arrivals in view at \(name)")
                    shot(name)
                }
            }
        }
    }
}

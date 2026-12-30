import Foundation
import QuartzCore
import simd

/// Looks for the places where the graphics chip has most to do: crossings all over the town, looked at in four directions.
extension SelfTest {
    private struct Heavy {
        var ms: Double, at: V2, heading: Float, street: String
    }

    /// heavy:<width>:<height>:<metres between two places>:<hour>:<rain 0...1>
    static func heavy(_ t: Town, _ P: [String]) {
        begin()
        func number(_ i: Int, _ other: Double) -> Double { P.count > i ? Double(P[i]) ?? other : other }
        let W = Int(number(1, 2784)), H = Int(number(2, 1604)), apart = Float(number(3, 150)), hour = Float(number(4, 22.5)),
            rain = Float(number(5, 1)), tx = target(W, H)
        noHud = false
        r.resize(W, H, sharp)
        // Crossings with traffic lights are the widest, so they are chosen first.
        var spots = [V2]()
        for lights in [true, false] {
            for n in t.file.nodes where n.lights == lights && n.level == 0 {
                let p = TownMend.m(n.p)
                guard spots.allSatisfy({ dist($0, p) > apart }), let e = t.graph.nearest(p, cars: true, reach: 1), e.2 < 6 else { continue }
                spots.append(p)
            }
        }
        // Neighbours follow each other, so that few squares have to be loaded anew.
        var order = [V2](), at = t.start
        while let i = spots.indices.min(by: { dist(spots[$0], at) < dist(spots[$1], at) }) {
            at = spots.remove(at: i)
            order.append(at)
        }
        g.sky.hour = hour
        g.fixedRain = rain
        g.sky.stale = true
        var all = [Heavy]()
        // PLACES=x,z,heading;...: only the steps at these places
        let only = (ProcessInfo.processInfo.environment["PLACES"] ?? "").split(separator: ";").map {
            $0.split(separator: ",").compactMap { Float($0) }
        }
        for q in only where q.count == 3 { all.append(Heavy(ms: 0, at: V2(q[0], q[1]), heading: q[2], street: "")) }
        for p in order where only.isEmpty {
            let q = g.walkSpot(p)
            guard dist(p, q) < 40 else { continue }
            put(q, 0)
            t.arrive(q, whole: true)
            sim(0.4)
            let e = t.graph.nearest(q, reach: 3), name = e.map { Int(t.graph.edges[$0.0].name) } ?? 0
            for side in 0..<4 {
                let h = Float(side) * .pi / 2 + 0.4
                var times = [Double]()
                for f in 0..<26 {
                    autoreleasepool {
                        g.yaw = h + Float(f) * 0.004
                        g.tick(1 / 60)
                        r.render(g.scene, time: g.time, dt: 1 / 60, hud: g.hud, target: tx, wait: true)
                        if f > 11 { times.append(r.gpuMS) }
                    }
                }
                times.sort()
                all.append(
                    Heavy(
                        ms: times[times.count / 4], at: q, heading: h,
                        street: name > 0 && t.graph.names.indices.contains(name) ? t.graph.names[name] : ""))
            }
        }
        all.sort { $0.ms > $1.ms }
        guard !all.isEmpty else { return check(false, "places to measure") }
        let over = all.filter { $0.ms > 16.7 }.count
        log(
            String(
                format:
                    "heavy %dx%d at %.3f, %.1f h, rain %.1f: %d views at %d places; best quarter: middle %.1f, 90%% %.1f, most %.1f ms; %d views over 16.7 ms",
                W, H, sharp, hour, rain, all.count, all.count / 4, all[all.count / 2].ms, all[all.count / 10].ms, all[0].ms, over))
        for v in all.prefix(24) {
            log(String(format: "   %.2f ms  %.0f, %.0f  heading %.2f  ", v.ms, v.at.x, v.at.y, v.heading) + v.street)
        }
        // What the chip does there, step by step. Twice at each place, so that a disturbance shows.
        var told = [V2]()
        for v in all where told.count < 6 && !told.contains(v.at) {
            told.append(v.at)
            put(v.at, v.heading)
            t.arrive(v.at, whole: true)
            sim(0.4)
            for _ in 0..<2 {
                var times = [Double]()
                func look(_ n: Int, _ done: () -> Void) {
                    for f in 0..<n {
                        autoreleasepool {
                            g.yaw = v.heading + Float(f % 26) * 0.004
                            g.tick(1 / 60)
                            r.render(g.scene, time: g.time, dt: 1 / 60, hud: g.hud, target: tx, wait: true)
                            done()
                        }
                    }
                }
                // OFF=bit,bit: the same picture with and without these speed-ups, in turns
                for bit in (ProcessInfo.processInfo.environment["OFF"] ?? "").split(separator: ",").compactMap({ Int($0) }) {
                    let was = Renderer.cfg
                    var with = [Double](), without = [Double]()
                    for turn in 0..<12 {
                        Renderer.cfg = turn % 2 == 0 ? was : was & ~(1 << bit)
                        look(6) {}
                        look(16) { if turn % 2 == 0 { with.append(r.gpuMS) } else { without.append(r.gpuMS) } }
                    }
                    Renderer.cfg = was
                    with.sort()
                    without.sort()
                    let q = with.count / 4, h = with.count / 2
                    log(
                        String(
                            format: "speed-up %d at %.0f, %.0f: best quarter %.2f with, %.2f without; middle %.2f, %.2f ms", bit, v.at.x,
                            v.at.y, with[q], without[q], with[h], without[h]))
                }
                look(12) {}
                look(24) { times.append(r.gpuMS) }
                times.sort()
                r.prof = true
                r.passMS = [:]
                r.tris = [:]
                look(20) {}
                r.prof = false
                let steps = r.passMS.map { ($0.key, $0.value.sorted()[$0.value.count / 2]) }.sorted { $0.1 > $1.1 }
                log(
                    String(format: "steps at %.0f, %.0f heading %.2f, %@: %.2f ms; ", v.at.x, v.at.y, v.heading, v.street, times[6])
                        + steps.prefix(14).map { "\($0.0) \(String(format: "%.2f", $0.1))" }.joined(separator: ", "))
            }
            for (k, n) in r.tris.sorted(by: { $0.key < $1.key }) where k.contains("main") || k == "fineness" {
                log("      " + k + " " + n.prefix(900))
            }
        }
        check(over * 50 <= all.count, "At most one view in fifty needs more than a sixtieth of a second")
        log(memory() + "; " + t.summary)
    }
}

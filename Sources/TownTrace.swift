import simd
import Foundation

/// Writes down what the traffic does at one place while any test of a real town runs, for tools/trace.py to draw: TRACE=x,z,radius. ground.txt: the ground and the streets there; cars.txt: every car, twice a second
extension SelfTest {
    static func trace(_ t: Town) {
        guard let q = ProcessInfo.processInfo.environment["TRACE"]?.split(separator: ",").compactMap({ Float($0) }), q.count == 3 else {
            return
        }
        let c = V2(q[0], q[1]), far = q[2], R = g.city.roads,
            k: [Ground: String] = [
                .road: ".", .cross: "=", .setts: ":", .walk: "w", .isle: "i", .square: "q", .house: "H", .mixed: "m", .open: "o",
                .yard: "y", .lawn: "l", .sand: "s", .stairs: "/", .water: "~", .quay: "u", .none: "?", .hedge: "h", .flowerBed: "f",
                .sport: "r", .cemetery: "c", .gardenSteps: "S"
            ]
        var text = "", next: Float = -1
        func ground() {
            for z in stride(from: c.y - far, through: c.y + far, by: 0.5) {
                text += "g "
                for x in stride(from: c.x - far, through: c.x + far, by: 0.5) {
                    let p = V2(x, z)
                    text += t.push(p, 0.2).map { dist($0.0, p) > 0.01 } ?? false ? "#" : (t.what(p).flatMap { k[$0] } ?? "?")
                }
                text += "\n"
            }
            for (i, e) in R.edges.enumerated() where !e.dead {
                let a = R.nodes[e.a].p, b = R.nodes[e.b].p
                if dist(closestOnSeg(a, b, c).0, c) > far { continue }
                text += String(
                    format: "e %d %d %d %d %d %.2f %.2f %.2f %.2f %.2f %.2f %.2f %d %@\n", i, e.a, e.b, e.cls, e.oneway ? 1 : 0, a.x, a.y,
                    b.x, b.y, e.half, e.shift, g.city.setback[i].0, e.stretch,
                    String(format: "%.2f ", g.city.setback[i].1) + Driver.offs(e).map { String(format: "%.2f", $0) }.joined(separator: ",")
                        + " " + e.name)
            }
            for (i, n) in R.nodes.enumerated() where dist(n.p, c) < far {
                text += String(
                    format: "n %d %.2f %.2f %d %d %.1f %.2f %.2f %d\n", i, n.p.x, n.p.y, n.lights ? 1 : 0, n.group, n.phase, n.axis.x,
                    n.axis.y, Driver.junction(R, i) ? 1 : 0)
            }
            try? text.write(toFile: out + "/ground.txt", atomically: true, encoding: .utf8)
            text = ""
        }
        var laid = false
        let file = out + "/cars.txt"
        FileManager.default.createFile(atPath: file, contents: nil)
        let h = FileHandle(forWritingAtPath: file)
        probe = {
            if g.time < next { return }
            next = g.time + 0.5
            if !laid {
                if dist(g.player.pos, c) > 150 { return }
                laid = true
                ground()
            }
            let me = g.player.vehicle
            for v in g.vehicles where dist(v.pos, c) < far {
                let d = v === me ? g.autopilot : v.driver
                var s =
                    String(
                        format: "%.1f %d %@ %.2f %.2f %.3f %.2f %.2f %.2f ", g.time, v.id, "\(v.kind)", v.pos.x, v.pos.y, v.heading,
                        v.speed, v.hl, v.hw) + (v === me ? "me" : d == nil ? "parked" : d!.mode == .cruise ? "cruise" : "other")
                if let d {
                    s +=
                        String(
                            format: " %d %.1f %.1f %d %d %d %d %d %d %d", d.edge, d.idle, d.stuck, d.tries, d.busy ? 1 : 0, d.back.count,
                            d.waiting ? 1 : 0, d.blocker?.id ?? -1, d.giving?.who?.id ?? -1, d.lane) + String(format: " %.1f ", d.ignore)
                        + (d.path.prefix(9).map {
                            String(
                                format: "%.1f,%.1f,%d,%d,%d,%d,%d", $0.p.x, $0.p.y, $0.node, $0.signal, $0.out, $0.entry ? 1 : 0,
                                $0.last ? 1 : 0)
                        }.joined(separator: ";")) + " |" + d.why
                }
                text += s + "\n"
            }
            h?.write(Data(text.utf8))
            text = ""
        }
    }
}

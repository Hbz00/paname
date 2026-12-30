import Metal
import simd
import Foundation
import QuartzCore

/// What each part of a picture costs in the town: one moment stands still, the camera turns as in `speed`, and every way of drawing it takes its turn over the same few pictures.
/// town ways:<part of a place's name>:<way>,<way>,...[:moments]   a way: "all", "-37" (without the speed-up of bit 37 of `Renderer.cfg`), "-34.35"
extension SelfTest {
    /// "all" or "-37" or "-34.35": every speed-up, or all but these
    private static func way(_ q: String) -> (String, Int) {
        var c = ~0
        if q.hasPrefix("-") { for b in q.dropFirst().split(separator: ".") { c &= ~(1 << Int(b)!) } }
        return (q, c)
    }
    /// town same:<list of places as for `at`>:<way>,<way>,...   one moment that stands still, drawn in every way (height 0: behind her, more: free camera, less: at the nearest vehicle from that many metres): with the camera at rest and, with "_turn", while it swings round. Picture n of a place is way n
    static func same(_ t: Town, _ P: [String]) {
        let
            list = ((try? String(contentsOfFile: P[1], encoding: .utf8)) ?? "").split(separator: "\n").map {
                $0.split(separator: " ").map(String.init)
            }.filter { $0.count >= 7 }, ways = P[2].split(separator: ",").map { way(String($0)) }, tx = target(big, tall)
        begin()
        noHud = true
        for f in list {
            let n = f.dropFirst().map { Float($0) ?? 0 }, up = n[3], h = n[2]
            g.sky.hour = n[4]
            g.fixedRain = n[5]
            g.sky.stale = true
            let q = up > 0 ? V2(n[0], n[1]) : g.walkSpot(V2(n[0], n[1]))
            put(q, h)
            t.arrive(q, whole: true)
            sim(1.5)
            g.player.fig.node.isHidden = up != 0
            if up > 0 {
                let e = v3(q, City.ground(q) + up)
                g.scene.cam.pos = e
                g.scene.cam.look = e + v3(headingVec(h) * 60, n.count > 6 ? -n[6] : 0)
                g.scene.cam.fieldOfView = 62
                g.camPos = e
                g.atmosphere(0)
            }
            // height -9: the nearest vehicle from nine metres away, obliquely from the front or from wherever the view is free
            if up < 0, let v = g.vehicles.filter({ $0.kind != .scooter }).min(by: { dist($0.pos, q) < dist($1.pos, q) }) {
                let c = v.node.simdPosition + V3(0, 0.7, 0),
                    e =
                        (0..<12).map { v.pos + headingVec(v.heading + 0.6 + Float($0) * .pi / 6) * -up }.first { e in
                            !t.inside(e) && g.city.raycast(v.pos, e, y0: c.y, y1: c.y + 0.9) > 0.99
                                && !g.vehicles.contains { $0 !== v && dist($0.pos, e) < 3 }
                        } ?? q
                g.scene.cam.pos = v3(e, c.y + 0.9)
                g.scene.cam.look = c
                g.scene.cam.fieldOfView = 50
                g.camPos = g.scene.cam.pos
                g.atmosphere(0)
                log("\(f[0]): \(v.kind), eye \(-up) m from its middle")
            }
            for (k, w) in ways.enumerated() {
                Renderer.cfg = w.1
                g.scene.cut = true
                shot("\(f[0])_\(k)", 30)
                let at = g.scene.cam.pos, to = g.scene.cam.look - at
                for i in 0...30 {
                    let a = Float(i - 30) * 0.02, c = cos(a), s = sin(a)
                    g.scene.cam.look = at + V3(to.x * c - to.z * s, to.y, to.x * s + to.z * c)
                    if i < 30 {
                        autoreleasepool { r.render(g.scene, time: g.time, dt: 1 / 60, hud: nil, target: tx, wait: true) }
                    } else {
                        g.scene.cam.look = at + to
                        r.save(g.scene, time: g.time, hud: nil, to: out + "/\(f[0])_turn_\(k).jpg", frames: 1)
                    }
                }
            }
            Renderer.cfg = ~0
        }
    }
    static func ways(_ t: Town, _ all: TownPlaces, _ P: [String]) {
        begin()
        let W = 2784, H = 1604, tx = target(W, H)
        noHud = false
        r.resize(W, H, sharp)
        let places = all.speed.filter { $0.0.contains(P[1]) }, moments = P.count > 3 ? Int(P[3])! : 3
        let ways = P[2].split(separator: ",").map { way(String($0)) }
        for (name, p, h, _, hr, wet) in places {
            var sum = [Double](repeating: 0, count: ways.count), parts = [[String: Double]](repeating: [:], count: ways.count),
                whole = [[Double]](repeating: [], count: ways.count)
            for m in 0..<moments {
                g.sky.hour = hr
                g.fixedRain = wet
                g.sky.stale = true
                let q = g.walkSpot(p)
                put(q, h)
                t.arrive(q, whole: true)
                sim(0.5)
                for f in 0..<30 {
                    autoreleasepool {
                        g.yaw = h + Float(f) * 0.01
                        g.tick(1 / 60)
                        r.render(g.scene, time: g.time, dt: 1 / 60, hud: g.hud, target: tx, wait: true)
                    }
                }
                let block = 6, blocks = 14, sweeps = 3
                var best = [[Double]](repeating: [Double](repeating: 1e9, count: block * blocks), count: ways.count), now = g.time
                var spent = 0.0, cpu = [[Double]](repeating: [], count: ways.count)
                func one(_ f: Int) {
                    let t0 = CACurrentMediaTime()
                    defer { spent = (CACurrentMediaTime() - t0) * 1000 - r.lastMS - 0.3 }
                    autoreleasepool {
                        g.yaw = h + Float(f) * 0.01
                        g.sinceMouse = 0
                        g.camera(1 / 60)
                        now += 1 / 60
                        r.render(g.scene, time: now, dt: 1 / 60, hud: g.hud, target: tx, wait: true)
                        usleep(300)
                    }
                }
                for s in 0..<(sweeps * ways.count) {
                    Renderer.cfg = ~0
                    for f in 0..<20 { one(f) }
                    for b in 0..<blocks {
                        let w = (b + s) % ways.count
                        Renderer.cfg = ways[w].1
                        one(20 + b * block)
                        for i in 0..<block {
                            one(20 + b * block + i)
                            best[w][b * block + i] = min(best[w][b * block + i], r.lastMS)
                            cpu[w].append(spent)
                        }
                    }
                }
                log(
                    "   preparing: "
                        + ways.enumerated().map {
                            let v = cpu[$0].sorted()
                            return String(format: "%@ %.2f", $1.0, v[v.count / 2])
                        }.joined(separator: ", "))
                for i in ways.indices {
                    let v = best[i].filter { $0 < 1e8 }.sorted()
                    sum[i] += v.reduce(0, +) / Double(v.count) / Double(moments)
                    whole[i].append(v[v.count / 4])
                }
                for (i, w) in ways.enumerated() {
                    Renderer.cfg = w.1
                    for f in 0..<8 { one(40 + f) }
                    r.prof = true
                    r.passMS = [:]
                    r.tris = [:]
                    for f in 0..<20 { one(48 + f) }
                    r.prof = false
                    if m == 0 { log("   rays \(w.0): panes, bounced, mirrored \(r.paneRays); main \((r.tris["main"] ?? "").prefix(60))") }
                    for (k, v) in r.passMS { parts[i][k, default: 0] += v.sorted()[v.count / 4] / Double(moments) }
                    if m == 0 && i == 0 { for (n, x) in r.tris.sorted(by: { $0.key < $1.key }) { log("      " + n + " " + x) } }
                }
                if m == 0 {
                    for w in ways {
                        Renderer.cfg = w.1
                        for f in 0..<6 { one(24 + f) }
                        r.line = true
                        r.times = [:]
                        for f in 0..<24 { one(30 + f) }
                        r.line = false
                        log("   when \(w.0): " + r.plan())
                    }
                    // several pictures on their way at a time, as in play: how fast they really follow each other
                    var wall = [Double](repeating: 1e9, count: ways.count)
                    for _ in 0..<3 {
                        for (i, w) in ways.enumerated() {
                            Renderer.cfg = w.1
                            var t0 = 0.0
                            for f in 0..<100 {
                                if f == 20 { t0 = CACurrentMediaTime() }
                                autoreleasepool {
                                    g.yaw = h + Float(20 + f * 84 / 100) * 0.01
                                    g.camera(1 / 60)
                                    now += 1 / 60
                                    r.render(g.scene, time: now, dt: 1 / 60, hud: g.hud, target: tx, wait: false)
                                }
                            }
                            wall[i] = min(wall[i], (CACurrentMediaTime() - t0) * 1000 / 80)
                            r.render(g.scene, time: now, dt: 1 / 60, hud: g.hud, target: tx, wait: true)
                        }
                    }
                    log("   in a row: " + ways.enumerated().map { String(format: "%@ %.2f", $1.0, wall[$0]) }.joined(separator: ", "))
                }
            }
            Renderer.cfg = ~0
            for (i, w) in ways.enumerated() {
                log(
                    String(format: "%@ %@: mean %.2f (%+.2f), quarters ", name, w.0, sum[i], sum[i] - sum[0])
                        + whole[i].map { String(format: "%.2f", $0) }.joined(separator: " "))
                let d = parts[i].map { ($0.key, $0.value, $0.value - (parts[0][$0.key] ?? 0)) }
                log(
                    "   "
                        + (i == 0
                        ? d.sorted { $0.1 > $1.1 }.filter { $0.1 > 0.02 }.map { String(format: "%@ %.2f", $0.0, $0.1) }
                        : d.sorted { abs($0.2) > abs($1.2) }.filter { abs($0.2) > 0.03 }.map {
                            String(format: "%@ %.2f (%+.2f)", $0.0, $0.1, $0.2)
                        }).joined(separator: ", "))
            }
        }
    }
}

import AppKit
import simd
import Foundation

/// pictures for a check by eye, no part of the regular tests: people in coats and skirts in the real street and its light, one after the other.
/// `mended wearers:f2+f16:walk+run+flee+turn+stop+kerbwalk:side+back+front` or `mended wearers:street`
extension SelfTest {
    static func wearers(_ a: String) {
        if a.contains("street") {
            passing()
            return
        }
        let f = a.split(separator: ":").map(String.init), who = f[1].split(separator: "+").map(String.init),
            what = f[2].split(separator: "+").map(String.init), views = f[3].split(separator: "+").map(String.init),
            hour = f.count > 4 ? f[4] : "sun", away: Float = f.count > 5 ? Float(f[5]) ?? 3.4 : 3.4
        begin()
        noHud = true
        stage(11, 0, s: 60)
        light(hour)
        g.popT = 1e9
        let kerb = takes().first { $0.name == "kerbup" }!
        g.player.pos = Street.at(60, -11)
        sim(1.5)
        func clear(_ c: V2) {
            for q in g.peds { g.removePed(q) }
            g.peds.removeAll()
            for v in g.vehicles { v.node.removeFromParentNode() }
            g.vehicles.removeAll()
            for (i, o) in g.props where dist(o.p, c) < 26 {
                o.node.removeFromParentNode()
                g.props[i] = nil
                g.broken.insert(i)
            }
            g.player.fig.node.isHidden = true
        }
        var warm = true
        for n in who {
            let w: Persona? =
                n == "baron" ? Look.baron.persona : (n == "vesper" ? Missions.vesper.persona : Crowd.everyone.first { $0.name == n })
            guard let w else {
                check(false, "no \(n)")
                continue
            }
            var l = Look.zelie
            l.who = w
            l.person = w.body
            for c in what {
                let kb = c.hasPrefix("kerb"), run = c.hasSuffix("run") || c == "flee"
                let home = kb ? kerb.at - headingVec(kerb.face) * (run ? 5 : 1.0) : Street.at(40, -11),
                    h = kb ? kerb.face : headingOf(Street.d)
                clear(home)
                let q = Figure(l)
                g.scene.rootNode.addChildNode(q.node)
                defer { q.node.removeFromParentNode() }
                let v0: Float = c == "flee" ? 5 : (run ? 3.4 : (c == "stroll" ? 0.9 : 1.35))
                var p = home, a = h, t: Float = 0, ph: Float = 0, y = Floor.high(p), at = Visage.eye
                let lead: Int = kb ? (run ? 70 : 60) : 100, every = run ? 5 : (c == "stop" ? 12 : (c == "turn" ? 14 : 9)), count = 7
                var strips: [[(CGImage, String)]] = Array(repeating: [], count: views.count)
                for i in 0..<(lead + every * count) {
                    let dt: Float = 1 / 60
                    t += dt
                    g.time += dt
                    let k = Float(i - lead) / 60
                    var sp = v0
                    if c == "stop" { sp = v0 * smooth(0.45, 0.05, k) }
                    if c == "turn" { a += dt * 2.4 * (k > 0 && k < 1.2 ? 1 : 0) }
                    if c == "stand" { sp = 0 }
                    p += headingVec(a) * sp * dt
                    y = i == 0 ? Floor.high(p) : damp(y, Floor.high(p), 10, dt)
                    ph += dt * Pose.cadence(sp)
                    q.speed = sp
                    q.node.simdPosition = v3(p, y)
                    q.node.simdOrientation = simd_quatf(angle: a, axis: V3(0, 1, 0))
                    let e = v3(p, y)
                    at = e + v3(headingVec(a + 1.2), 1.4)
                    Visage.eye = at
                    q.apply(sp > 0.2 ? .move(ph, Pose.runs(sp), Pose.amp(sp)) : .idle(t), dt)
                    if i >= lead && (i - lead) % every == 0 {
                        for (m, v) in views.enumerated() {
                            let b: Float =
                                ["side": 1.45, "left": -1.45, "front": 0.2, "back": 2.95, "quarter": 0.75, "rear": -2.3][v] ?? 1.2
                            let eye = e + v3(headingVec(a + b), 0) * away + V3(0, 1.25, 0)
                            strips[m].append(
                                (snap(eye, e + V3(0, 0.70, 0), atan(0.92 / away) * 2 * 180 / .pi, warm), i == lead ? "\(n) \(c) \(v)" : ""))
                            warm = false
                        }
                    }
                }
                sheet(strips.flatMap { $0 }.striped(count), rows: views.count, "\(n)_\(c)_\(hour)")
                q.node.removeFromParentNode()
            }
        }
    }
}
extension SelfTest {
    /// the same people as passers-by who go their own way: on the pavement by day, in the rain, running from a shot, and on chairs
    static func passing() {
        begin()
        noHud = true
        let names = ["f2", "f16", "f21", "f9", "f3", "f14", "f15", "m21", "m6"],
            ids = names.compactMap { n in Crowd.everyone.firstIndex { $0.name == n } }
        var warm = true
        func round(_ q: Ped, _ tag: String, _ far: Float) -> [(CGImage, String)] {
            let b = v3(q.pos, q.y), h = q.heading
            let r = [Float(1.45), 2.95, -1.45, 0.2].map { a -> (CGImage, String) in
                let o = (
                    snap(b + v3(headingVec(h + a), 0) * far + V3(0, 1.3, 0), b + V3(0, 0.75, 0), atan(0.95 / far) * 2 * 180 / .pi, warm),
                    a == 1.45 ? tag : ""
                )
                warm = false
                return o
            }
            return r
        }
        for (tag, hr, rain, far) in [
            ("day", Float(11), Float(0), Float(3)), ("rain", 15, 0.9, 3), ("dusk", 20.2, 0, 7), ("shot", 13, 0, 3), ("sit", 13, 0, 2.3)
        ] {
            stage(hr, rain, s: 60)
            for q in g.peds where q.role == .civ { g.removePed(q) }
            g.peds.removeAll { $0.removed }
            g.player.fig.node.isHidden = true
            var mine: [Ped] = []
            let home = g.player.pos
            if tag == "sit" {
                let S = g.city.spots.indices.filter { !g.indoors($0) && g.city.spots[$0].scene == "sit" }.sorted {
                    dist(g.city.spots[$0].p, home) < dist(g.city.spots[$1].p, home)
                }
                for (k, i) in ids.enumerated() where k * 2 < S.count {
                    let j = S[k * 2], t = g.city.spots[j]
                    g.usedSpots.insert(j)
                    let q = g.spawnPed(.civ, t.p, t.h, who: i)
                    q.settle(j, t, phone: Node(geometry: g.pickGeo[5]))
                    mine.append(q)
                }
                g.player.pos = g.city.spots[S[0]].p + headingVec(g.city.spots[S[0]].h) * 4
                sim(3)
            } else {
                for (k, i) in ids.enumerated() {
                    let p = g.walkSpot(Street.at(48 + Float(k) * 3.2, -11 + Float(k % 2) * 1.4))
                    mine.append(g.spawnPed(.civ, p, headingOf(Street.d * (k % 2 == 0 ? 1 : -1)), who: i))
                }
                sim(tag == "day" ? 3 : 5)
                if tag == "shot" {
                    g.panic(home, 30)
                    sim(1.3)
                }
            }
            var rows: [[(CGImage, String)]] = []
            for (k, q) in mine.enumerated() where !q.removed {
                rows.append(round(q, "\(names[k]) \(tag) \(q.state) " + String(format: "%.1f m/s", q.speed), far))
                if tag != "sit" { sim(0.13) }
            }
            for (z, part) in stride(from: 0, to: rows.count, by: 4).map({ Array(rows[$0..<min($0 + 4, rows.count)]) }).enumerated() {
                let n = part.count
                sheet((0..<4).flatMap { c in (0..<n).map { part[$0][c] } }, rows: n, "street_\(tag)\(z)")
            }
        }
    }
}
private extension Array {
    /// from one view after the other to one moment after the other
    func striped(_ n: Int) -> [Element] {
        let r = count / n
        return (0..<n).flatMap { i in (0..<r).map { self[$0 * n + i] } }
    }
}

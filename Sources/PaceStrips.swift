import AppKit
import simd
import Foundation

/// The courses of `Paces` in the game's own picture: sun, real pavement, the camera behind the shoulder as in play, and one from the side below it.
/// `paces start/f13/0.8/2.0/9,turn/m22/1.0/2.0/9`: course, who, from and to in seconds, how many pictures.
extension SelfTest {
    static func paces(_ a: String) {
        begin()
        g.missions.lines = []
        g.missions.cooldown = 1e9
        noHud = true
        g.sky.hour = 11
        g.dayRate = 0
        g.fixedRain = 0
        g.sky.stale = true
        put(stand, 0)
        g.popT = 1e9
        sim(0.3)
        for p in g.peds { g.removePed(p) }
        g.peds.removeAll()
        for v in g.vehicles where dist(v.pos, stand) < 40 { v.node.removeFromParentNode() }
        g.vehicles.removeAll { dist($0.pos, stand) < 40 }
        g.player.fig.node.isHidden = true
        for row in a.split(separator: ",") {
            let f = row.split(separator: "/").map(String.init)
            guard f.count == 5, let c = Paces.courses.first(where: { $0.name == f[0] }), let who = cast(f[1]).first, let from = Float(f[2]),
                let to = Float(f[3]), let n = Int(f[4])
            else {
                check(false, "not understood: \(row)")
                continue
            }
            strip(c, who, "\(f[0])_\(f[1])", from, to, n)
        }
    }
    private static func strip(_ c: Paces.Course, _ who: Look, _ name: String, _ from: Float, _ to: Float, _ n: Int) {
        Figure.prepare([who])
        let f = Figure(who), dt: Float = 1 / 60
        g.scene.rootNode.addChildNode(f.node)
        f.scan?.settle()
        var at = stand, heading: Float = .pi * 1.25, stride: Float = 0, shots: [(CGImage, String)] = [], next = from
        let first = heading
        for i in 0..<Int(to * 60 + 2) {
            let t = Float(i) * dt, v = c.speed(t)
            g.time += dt
            heading += c.spin(t) * dt
            at += headingVec(heading) * v * dt
            stride += dt * Pose.cadence(v)
            let ground = v3(at, City.ground(at) + g.curbHeight(at))
            f.node.simdPosition = ground
            f.node.simdOrientation = simd_quatf(angle: heading, axis: V3(0, 1, 0))
            Visage.eye = ground + V3(2, 1.5, 0)
            f.speed = v
            f.phase = stride
            f.apply(v > 0.2 ? .move(stride, Pose.runs(v), Pose.amp(v)) : .idle(t), dt, rate: 13)
            if t < next - 1e-3 || shots.count >= 2 * n { continue }
            next += (to - from) / Float(max(n - 1, 1))
            let fresh = shots.isEmpty,
                behind = ground - v3(headingVec(first), 0) * 3.4 + v3(perp(headingVec(first)), 0) * 0.5 + V3(0, 1.75, 0),
                beside = ground + v3(perp(headingVec(first)), 0) * 3.4 + V3(0, 1.1, 0)
            shots.append((snap(behind, ground + V3(0, 0.95, 0), 40, fresh), String(format: "%.2f s  %.1f m/s", t, v)))
            shots.append((snap(beside, ground + V3(0, 0.90, 0), 36, false), ""))
        }
        sheet(shots, rows: 2, name)
        f.node.removeFromParentNode()
    }
}

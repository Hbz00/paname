import simd
import Foundation

/// Looks at the recorded ways of walking by themselves: `lab styles[:names]` prints how each one holds itself and moves, on both bodies.
extension Lab {
    static func styles(_ only: [String]) {
        let t0 = CFAbsoluteTimeGetCurrent()
        _ = Strides.shared?.info.count
        log(String(format: "opened in %.1f ms", (CFAbsoluteTimeGetCurrent() - t0) * 1000))
        guard let s = Strides.shared, let p = Scans.shared else {
            SelfTest.check(false, "no strides")
            return
        }
        for who in [Crowd.zelie, Crowd.cop] {
            guard let b = Body(who), let L = b.limbs else { continue }
            let g = b.rig, sex = who.female ? "" : "m_"
            var l: [Clip] = [
                "walk_neutral", "walk_neutral_01", "walk_fast_01", "walk_stroll_01", "run_neutral", "idle_neutral_01", "idle_neutral_02"
            ].compactMap { p.clip((who.female ? "f_" : "m_") + $0) }
            l += s.info.keys.filter { $0.hasPrefix("m_") == !who.female && ["walk", "jog", "run", "idle"].contains(s.info[$0]!.kind) }
                .sorted().compactMap { s.clip($0) }
            log(
                (who.female ? "f08" : "m08")
                    + "                 speed  step | hips | head up, in front, aside | lean: hips  back chest  neck  head (deg fwd) | chest turns | arm L fwd range, out, bend | arm R"
            )
            for c in l where only.isEmpty || only.contains(where: { c.name.contains($0) }) {
                var P = [[Float]](repeating: [], count: 5), hip: [Float] = [], turn: [Float] = [], A = [[V3]](repeating: [], count: 2),
                    top: [V3] = []
                let N = 60
                for k in 0..<N {
                    g.layers = []
                    g.extra = [:]
                    g.face = []
                    g.add(c, time: Float(k) / Float(N) * c.length, weight: 1, share: 1, rate: 1)
                    g.solve()
                    hip.append(g.spot(0).y)
                    top.append(g.spot(b.headBone))
                    for (i, x) in [1, b.spine[0], b.spine[1], b.spine[2], b.headBone].enumerated() {
                        let u = g.turn(x).act(V3(0, 1, 0))
                        P[i].append(atan2(u.z, u.y) * 57.3)
                    }
                    let f = g.turn(b.spine[1]).act(V3(0, 0, 1))
                    turn.append(atan2(f.x, f.z) * 57.3)
                    for i in 0..<2 {
                        let a = L.arms[i], S = g.spot(a.upper), K = g.spot(a.fore), W = g.spot(a.hand), u = simd_normalize(K - S),
                            w = simd_normalize(W - K)
                        A[i].append(V3(atan2(u.z, -u.y), asin(u.x * a.s), acos(simd_dot(u, w))) * 57.3)
                    }
                }
                func mean(_ x: [Float]) -> Float { x.reduce(0, +) / Float(x.count) }
                func span(_ x: [Float]) -> Float { x.max()! - x.min()! }
                var o = c.name.padding(toLength: 24, withPad: " ", startingAt: 0) + String(format: "%5.2f | %.3f |", c.speed, mean(hip))
                o += String(format: " %.3f %.3f %.3f |", mean(top.map(\.y)), mean(top.map(\.z)), mean(top.map(\.x)))
                for x in P { o += String(format: " %5.1f", mean(x)) }
                o += String(format: " | %4.0f |", span(turn))
                for i in 0..<2 {
                    o += String(
                        format: " %5.0f..%-4.0f %4.0f %4.0f |", A[i].map(\.x).min()!, A[i].map(\.x).max()!, mean(A[i].map(\.y)),
                        mean(A[i].map(\.z)))
                }
                log(o)
            }
            _ = sex
        }
        log(String(format: "%d movements unpacked, %.1f MB", s.unpacked.0, s.unpacked.1))
    }
}
extension Lab {
    /// how the hips, the chest and the head of a transition look about once the way and the heading are taken out: `lab cuts:Neutral_turn,…`
    static func cuts(_ n: [String]) {
        guard let s = Strides.shared, let b = Body(Crowd.zelie) else { return }
        let g = b.rig
        for x in n {
            let flip = x.hasSuffix("~"), x = flip ? String(x.dropLast()) : x
            guard let q = s.info[x], let c = s.clip(x, mirrored: flip, still: ["start", "stop", "turn"].contains(q.kind)) else { continue }
            var o =
                x
                + String(
                    format: " %.0f deg, left %@ right %@:", q.turnDegrees ?? 0, "\(q.left.map { [$0.heel, $0.toe] })",
                    "\(q.right.map { [$0.heel, $0.toe] })")
            for k in 0...12 {
                g.layers = []
                g.extra = [:]
                g.add(c, time: Float(k) / 12 * c.length * 0.999, weight: 1, share: 1, rate: 1)
                g.solve()
                o += " |"
                for i in [1, b.spine[1], b.headBone] {
                    let z = g.turn(i).act(V3(0, 0, 1))
                    o += String(format: " %.0f", atan2(z.x, z.z) * 57.3)
                }
            }
            log(o)
        }
    }
}

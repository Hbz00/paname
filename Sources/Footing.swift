import simd
import Foundation

/// A shoe that touches the ground does not move over it. The walk decides when a foot is on its way; this looks at the sole itself, and as long as any part of it is still down, or down already, the foot stays where it is.
extension Motion {
    /// One point under a shoe: from the ankle or, in front, from the joint of the toes, and how high it lies while the shoe stands flat.
    struct Tread {
        var at: V3, toe: V3, front: Float, rest: Float

        private static var known = [String: [[Tread]]](), lock = NSLock()
        /// The lowest points of both shoes of somebody, as they are drawn. Looked for once for each person and set of clothes.
        static func of(_ who: String, _ n: Node, _ g: Rig, _ l: Limbs, gap: Float) -> [[Tread]] {
            let key = "\(who) \(n.geometry?.vn ?? 0)"
            lock.lock()
            defer { lock.unlock() }
            if let t = known[key] { return t }
            let t = Fitting.tread(n, gap).enumerated().map { i, points in
                points.map { p, rest -> Tread in
                    let leg = l.legs[i], bones = (0..<4).filter { p.b[$0] == leg.toe || p.b[$0] == leg.nub },
                        front = bones.reduce(0) { $0 + p.w[$1] }
                    return Tread(at: p.v - g.pivot[leg.foot], toe: (p.v - g.pivot[leg.toe]) * front, front: front, rest: rest)
                }
            }
            known[key] = t
            return t
        }
    }

    /// below the first height the sole counts as down, above the second one it is free; in metres
    private static let down: Float = 0.0065, free: Float = 0.011
    /// how far a foot may stay behind before the leg would be pulled out of its joint
    private static let most: Float = 0.10

    /// The point that bears the weight can move from heel to toe as the shoe rolls over a kerb.
    func contact(_ i: Int, _ ankle: V3, _ q: simd_quatf, _ toes: simd_quatf, _ S: Float, _ ground: (V2) -> Float) -> (gap: Float, pivot: V3)
    {
        guard !tread[i].isEmpty else { return (0, .zero) }
        var low = Float.infinity, pivot = V3.zero
        for p in tread[i] {
            let d = (p.at - p.toe + toes.act(p.toe)) * S, v = ankle + q.act(d)
            let h = v.y - ground(V2(v.x, v.z))
            if h < low {
                low = h
                pivot = d
            }
        }
        return (low, pivot)
    }

    /// Turn around the part of the sole that is down. If another edge touches first, let it carry the shoe.
    func shoes(_ g: Rig, _ base: Node, _ S: Float, _ last: ArmPace.Picture, _ dt: Float) {
        // Somebody out of sight moves only every few pictures. What one picture shows stays within 24 degrees, as for the arms.
        let step = min(20.4 * dt, 0.42), Q = base.simdOrientation, B = base.simdPosition
        func street(_ p: V2) -> Float { shop?.floor(p) ?? City.town?.stand(p, B.y) ?? Floor.high(p) }
        for i in 0..<2 {
            let l = limbs.legs[i], old = i == 0 ? last.left.foot : last.right.foot
            let q = g.turn(l.foot), d = abs(simd_dot(old.vector, q.vector))
            guard d < cos(step * 0.5) else { continue }
            let to = simd_slerp(old, q, step / (2 * acos(d))), toes = q.inverse * g.turn(l.toe)
            var a = B + Q.act(g.spot(l.foot) * S)
            let c = contact(i, a, Q * q, toes, S, street)
            if c.gap < Motion.free { a += Q.act(q.act(c.pivot) - to.act(c.pivot)) }
            a.y -= min(0, contact(i, a, Q * to, toes, S, street).gap)
            limbs.put(g, i, Q.inverse.act(a - B) / S, to, toes, follow: false)
        }
    }

    /// The leg may still be catching up with the step. Put its actual tread against
    /// the ground before using it for the next landing or take-off.
    func support(_ g: Rig, _ i: Int, _ base: Node, _ S: Float) -> Bool {
        let l = limbs.legs[i], B = base.simdPosition, Q = base.simdOrientation
        let foot = g.turn(l.foot), q = Q * foot, t = foot.inverse * g.turn(l.toe)
        let ankle = B + Q.act(g.spot(l.foot) * S)
        func street(_ p: V2) -> Float { shop?.floor(p) ?? City.town?.stand(p, B.y) ?? Floor.high(p) }
        // Use a tread point that touched in both pictures. If two such
        // points disagree, the shoe is still turning into its landing.
        let old = s[i]
        var low = Float.infinity, shared = Float.infinity, drift = V2.zero, spread: Float = 0
        for p in tread[i] {
            let rear = p.at - p.toe
            let v = ankle + q.act(rear + t.act(p.toe)) * S
            let gap = v.y - street(V2(v.x, v.z)) - p.rest * S
            low = min(low, gap)
            if gap < Motion.down {
                let u = old.a + old.q.act(rear + old.t.act(p.toe)) * S
                if u.y - street(V2(u.x, u.z)) - p.rest * S < Motion.down {
                    let d = V2(u.x - v.x, u.z - v.z)
                    if shared.isFinite { spread = max(spread, dist(drift, d)) }
                    if gap < shared {
                        shared = gap
                        drift = d
                    }
                }
            }
        }
        guard low < Motion.free else { return false }
        // If the leg is still swinging keep the tread clear until it can bear weight.
        let h = B + Q.act(g.spot(l.thigh) * S)
        let reach = Limbs.stretch(l.a + l.b, l.a + l.b, 0) * S
        let landing = old.way == .plant || old.way == .air && old.u > 0.8
        let plant = landing && len(drift) < 0.025 && spread < 0.002 && simd_distance(ankle + v3(drift, 0), h) <= reach + 0.0002
        let lift = max(0, (plant ? 0 : Motion.free) - low)
        let move = v3(plant ? drift : .zero, lift)
        guard simd_length_squared(move) > 1e-10 else { return false }
        limbs.put(g, i, Q.inverse.act(ankle + move - B) / S, foot, t, follow: false)
        return true
    }

    /// Keeps shoe `i`, which is on its way to `aim`, from sliding, and lets it catch up once it is clear of the ground.
    func hold(_ i: Int, _ aim: inout V3, _ turn: simd_quatf, _ toes: simd_quatf, _ g: Rig, _ S: Float, _ ground: (V2) -> Float, _ dt: Float)
    {
        let leg = limbs.legs[i], old = s[i], front = turn * toes, oldFront = old.q * old.t
        var drag = old.drag
        let heel = aim + v3(drag, 0), ball = heel + turn.act(g.pivot[leg.toe] - g.pivot[leg.foot]) * S
        let floor = ground(V2(heel.x, heel.z)), floorFront = ground(V2(ball.x, ball.z))
        let edge = abs(old.to - old.from) > 0.04 || abs(floor - floorFront) > 0.04
        var low: Float = 9, contact: Float = 9, moved = V2.zero, ledge: Float = 0
        for p in tread[i] {
            // The bend runs through the sole. Share it between ankle and toes in the same proportions as the leather.
            let rear = p.at - p.toe, now = heel + (turn.act(rear) + front.act(p.toe)) * S
            let h = edge ? ground(V2(now.x, now.z)) : mix(floor, floorFront, p.front)
            let up = now.y - h - p.rest * S
            low = min(low, up)
            if up >= min(contact, Motion.free) { continue }
            let was = old.a + (old.q.act(rear) + oldFront.act(p.toe)) * S
            let before = edge ? ground(V2(was.x, was.z)) : h
            let wasUp = was.y - before - p.rest * S
            // A point that was already clear cannot anchor the next landing.
            // Catching it early shortens a running step and kicks the heel into a skirt.
            if wasUp < Motion.free && wasUp > -0.05 {
                contact = up
                ledge = before - h
                moved = V2(now.x - was.x, now.z - was.z)
            }
        }
        // Lift the whole shoe over a lip, including the inside of the bend, before letting it swing through.
        let clear = (edge ? 0.022 : 0.014) * smooth(0, 0.09, old.u) * (1 - smooth(0.79, 0.97, old.u))
        let lift = min(max(clear - low, 0), edge && old.u > 0.6 ? 0.17 : 0.045)
        let held = 1 - smooth(Motion.down, Motion.free, contact + lift)
        drag -= moved * held
        let far = simd_length(drag)
        if far > Motion.most { drag *= Motion.most / far }
        aim += v3(drag, max(lift, ledge * held) + min(far * 0.25, 0.015) * (1 - smooth(0.5, 0.8, old.u)))
        s[i].drag = drag * exp(-dt * (1 - held) * (5 + 25 * smooth(0.3, 0.8, old.u)))
    }
}

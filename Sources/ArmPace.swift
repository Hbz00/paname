import simd

/// Limits how fast forearms and hands turn against the chest.
/// Arms are put together from recordings, pockets, straps, telephones and what keeps them out of the clothes; where one of these takes over from another they used to be somewhere else in the next picture.
struct ArmPace {
    private var moved: Float = 0, rising = false

    /// Degrees a second. A walker's forearm turns at up to 350 by itself, a runner's at up to 800. Who has just set off lets the arms come along instead of throwing them forward.
    /// The recorded starts are brisk; at a stroll the same swing over a short first step looks like reaching for something.
    private func limit(_ speed: Float) -> Float {
        let brisk = smooth(0.9, 2.2, speed)
        return mix(mix(130, 300, brisk), 560 + 110 * speed, smooth(mix(0.45, 0.15, brisk), mix(1.1, 0.75, brisk), moved))
    }

    /// turns upper arm, forearm and hand to `to` and puts everything back together at the joints
    private static func lay(_ g: Rig, _ a: Limbs.Arm, _ to: [simd_quatf]) {
        let shoulder = g.spot(a.upper), elbow = g.spot(a.fore), wrist = g.spot(a.hand), old = [a.upper, a.fore, a.hand].map { g.turn($0) }
        let newElbow = shoulder + (to[0] * old[0].inverse).act(elbow - shoulder),
            newWrist = newElbow + (to[1] * old[1].inverse).act(wrist - elbow), palm = to[2] * old[2].inverse
        // Keep the scale of fingers tucked in a pocket when moving the whole hand.
        var m = simd_float4x4(palm)
        m.columns.3 = V4(newWrist - palm.act(wrist), 1)
        for b in a.fingers.joined() {
            g.palette[b] = m * g.palette[b]
            g.globals[b] = m * g.globals[b]
        }
        g.set(a.upper, to[0], shoulder)
        g.set(a.fore, to[1], newElbow)
        g.set(a.hand, to[2], newWrist)
    }
}

extension ArmPace {
    /// Last picture in the figure's axes, including reaches and any skipped pictures at a distance.
    struct Picture {
        let chest: simd_quatf, left: Side, right: Side
        struct Side {
            let upper: simd_quatf, fore: simd_quatf, hand: simd_quatf, foot: simd_quatf
            let grip: (bone: Int, palm: V3)?
            /// each finger joint against the one before it; empty while the hand is folded away in a pocket
            let fingers: [simd_quatf]
            init(_ g: Rig, _ stand: Stand, _ i: Int) {
                let a = stand.limbs.arms[i], h = i == 0 ? stand.st.l : stand.st.r
                upper = g.turn(a.upper)
                fore = g.turn(a.fore)
                hand = g.turn(a.hand)
                foot = g.turn(stand.limbs.legs[i].foot)
                if !stand.taken[i] && (h.strap || h == .bag) {
                    let b = h.strap ? g.chest : 1
                    grip = (b, g.turn(b).inverse.act(stand.palm(g, i) - g.spot(b)))
                } else {
                    grip = nil
                }
                fingers = ArmPace.fingers(g, a)
            }
        }
        init(_ g: Rig, _ stand: Stand) {
            chest = g.turn(g.chest)
            left = Side(g, stand, 0)
            right = Side(g, stand, 1)
        }
    }

    /// how every finger joint is turned against the one before it, the first ones against the hand
    fileprivate static func fingers(_ g: Rig, _ a: Limbs.Arm) -> [simd_quatf] {
        let c = g.palette[a.fingers[1][0]].columns.0
        if simd_length_squared(c) < 0.98 { return [] }  // folded up small inside a pocket
        let hand = g.turn(a.hand).inverse
        return a.fingers.flatMap { f -> [simd_quatf] in
            var back = hand
            return f.map {
                let q = g.turn($0), o = back * q
                back = q.inverse
                return o
            }
        }
    }
    /// A hand that opens to push off a wall, or closes round something, takes a few pictures to do it.
    private static func open(_ g: Rig, _ a: Limbs.Arm, from old: [simd_quatf], _ dt: Float) {
        let most = min(10 * dt, 0.30), bound = cos(most * 0.5), now = fingers(g, a)
        guard now.count == old.count, zip(old, now).contains(where: { abs(simd_dot($0.vector, $1.vector)) < bound }) else { return }
        let hand = g.turn(a.hand)
        var k = 0
        for f in a.fingers {
            var q = hand, at = g.spot(f[0])
            for j in f.indices {
                let d = abs(simd_dot(old[k].vector, now[k].vector))
                q = simd_normalize(q * (d < bound ? simd_slerp(old[k], now[k], most / (2 * acos(d))) : now[k]))
                k += 1
                g.set(f[j], q, at)
                if j + 1 < f.count { at += q.act(g.pivot[f[j + 1]] - g.pivot[f[j]]) }
            }
        }
    }

    /// Lead the free arm from the chest as before. Even when the chest turns, or a tray or a wall takes over, keep the final turn within one picture's reach.
    mutating func finish(_ g: Rig, _ stand: Stand, _ last: Picture?, moving: Bool, speed: Float, busy: Bool, held: Bool, _ dt: Float) {
        guard let last else {
            moved = 0
            rising = false
            return
        }
        // The first swing starts when the arms are free, even if the feet started earlier.
        if held {
            moved = 0
            rising = true
            return
        }
        moved = moving ? moved + dt : 0
        if !moving || speed > 2.2 { rising = false }
        let delta = g.turn(g.chest) * last.chest.inverse, rate = busy ? 1120 : (moving ? limit(speed) : 560)
        // A long arm can sweep a fingertip much farther than the wrist on that first walk.
        let cap: Float = rising ? min(0.42, 4 * dt) : 0.42, step = min(rate * dt / 57.3, cap), bound = cos(step * 0.5)
        for i in 0..<2 {
            let a = stand.limbs.arms[i], old = i == 0 ? last.left : last.right
            defer { ArmPace.open(g, a, from: old.fingers, dt) }
            // A requested grip includes the reach. Only leave the solved arm
            // alone once the palm follows the same point on the strap or bag.
            if !stand.taken[i], let (bone, palm) = old.grip,
                simd_distance(g.spot(bone) + g.turn(bone).act(palm), stand.palm(g, i)) < 0.001
            {
                continue
            }
            var slow = false
            func turn(_ b: Int, _ was: simd_quatf) -> simd_quatf {
                let q = g.turn(b), start = delta * was, d = abs(simd_dot(q.vector, start.vector))
                var to = q
                if d < bound {
                    slow = true
                    to = simd_slerp(start, q, step / (2 * acos(d)))
                }
                let c = abs(simd_dot(was.vector, to.vector))
                if c >= cos(cap * 0.5) { return to }
                slow = true
                return simd_slerp(was, to, cap / (2 * acos(c)))
            }
            let u = turn(a.upper, old.upper), f = turn(a.fore, old.fore), h = turn(a.hand, old.hand)
            if slow { ArmPace.lay(g, a, [u, f, h]) }
        }
    }
}

/// Carries the last drawn pose through flight, ground contact, getting up and the first strides.
/// Work in world axes about the hips. Even the direction the figure faces changes when she lands.
final class Recovery {
    private struct Bone { var p = V3.zero, q = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1) }
    private var last: [Bone], now: [Bone], children: [[Int]], fresh = true
    private let leg: [Bool]
    // Time since the first stride, including a stop against a wall.
    private var walking: Float = 0, lastHip = V2.zero
    func atHelmet(_ L: Limbs, _ head: Int) -> Bool {
        L.arms.allSatisfy { simd_distance(last[$0.hand].p, last[head].p) < 0.20 }
    }
    private(set) var standing: Float = 0
    init(_ g: Rig, _ L: Limbs) {
        var legs = Array(repeating: false, count: g.parent.count)
        for l in L.legs {
            for i in [l.thigh, l.calf, l.foot, l.toe] { legs[i] = true }
            if let i = l.nub { legs[i] = true }
        }
        leg = legs
        last = Array(repeating: Bone(), count: g.parent.count)
        now = last
        children = Array(repeating: [], count: last.count)
        for i in g.parent.indices where g.parent[i] >= 0 { children[g.parent[i]].append(i) }
    }

    /// Turn a bone only as far as its far end can follow. A turn and its parent's opposite turn add up at the joint.
    /// Keep the offsets in the bone's own axes so even a half turn does not shorten an arm.
    func follow(
        _ g: Rig, _ Q: simd_quatf, _ size: Float, down: Bool, sets off: Bool = false, speed: Float = 0, base: Node? = nil,
        motion: Motion? = nil, holdArms: Bool = false, _ dt: Float
    ) -> Bool {
        if !down { standing += dt }
        if off || walking > 0 { walking += dt }
        let hip = g.spot(0), back = Q.inverse
        // A running leg needs a longer swing. The arm chain still shares one reach,
        // from the shoulder to the last knuckle, even while taking off the helmet.
        let world = (base?.simdPosition ?? .zero) + Q.act(hip * size)
        let here = V2(world.x, world.z), travel = simd_distance(here, lastHip)
        lastHip = here
        let pace = walking > 0 ? min(speed, travel / max(dt, 1e-4)) : 0
        let walk = smooth(0.8, 1.5, pace), run = smooth(1.5, 3.2, pace)
        let stride = mix(mix(3.5, 4.8, walk), 12, run)
        // Matching a single picture doesn't mean the next swing is in reach.
        // Ease into the ordinary shoe rate after the first strides, then hand
        // the whole pose back together on a picture that needs no slowing.
        let release = smooth(2.1, 2.65, walking)
        let limit = min(mix(12.4, 20.4, release) * dt, 0.42), dot = cos(limit / 2)
        var caught = true
        for i in last.indices {
            let reach = (leg[i] ? stride : 3.5 + 5 * release) * dt / size
            let target = simd_normalize(Q * g.plain(i)), p = Q.act(g.spot(i) - hip)
            if fresh || dt > 0.1 {
                now[i] = Bone(p: p, q: target)
                continue
            }
            let old = last[i], at = now[i].p, d = abs(simd_dot(old.q, target))
            var share: Float = d < dot ? limit / (2 * acos(d)) : 1
            func turn(_ t: Float) -> simd_quatf { t == 1 ? target : simd_slerp(old.q, target, t) }
            func end(_ j: Int, _ q: simd_quatf, _ t: Float) -> V3 {
                let b = Q.act(g.spot(j) - hip) - p
                if t == 1 { return at + b }
                let a = last[j].p - old.p
                return at + q.act(mix3(old.q.inverse.act(a), target.inverse.act(b), t))
            }
            var q = turn(share)
            let most = reach * reach
            if children[i].contains(where: { simd_distance_squared(end($0, q, share), last[$0].p) > most }) {
                var lo: Float = 0, hi = share
                for _ in 0..<6 {
                    let t = (lo + hi) / 2, r = turn(t)
                    if children[i].allSatisfy({ simd_distance_squared(end($0, r, t), last[$0].p) <= most }) { lo = t } else { hi = t }
                }
                share = lo
                q = turn(share)
            }
            for j in children[i] { now[j].p = end(j, q, share) }
            now[i].q = q
            if share < 1 || simd_distance_squared(at, p) > 1e-10 {
                caught = false
                g.set(i, simd_normalize(back * q), hip + back.act(at))
            }
        }
        // Re-solving the knee for ground contact changes the starting pose
        // of the next picture. Keep it in sync with Motion.remember.
        if walking > 0, !down, let base, let motion, motion.placed, motion.fly == nil {
            for i in 0..<2 where motion.support(g, i, base, size) {
                let l = motion.limbs.legs[i]
                func remember(_ j: Int) { now[j] = Bone(p: Q.act(g.spot(j) - hip), q: Q * g.turn(j)) }
                remember(l.thigh)
                remember(l.calf)
                remember(l.foot)
                remember(l.toe)
                if let nub = l.nub { remember(nub) }
            }
        }
        fresh = false
        swap(&last, &now)
        return standing > 2.1 && (walking == 0 || walking >= 2.1) && !holdArms && caught
    }
}

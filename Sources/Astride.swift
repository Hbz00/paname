import Foundation
import simd

/// Somebody riding a scooter: hips on the seat, palms round the grips wherever the bars turn, soles flat on the board, a foot on the ground at a halt, and a body that goes with the machine.
final class Astride {
    // clasp: from the wrist's plane to the middle of a grip
    static let board: Float = 0.3240, seat = V3(0, 0.885, -0.33), clasp: Float = 0.038
    private struct Arm { var s: Float, clav: Int, up: Int, fore: Int, hand: Int, wide: Float, f: V3, n: V3, fingers: [[Int]], tips: [V3] }
    private struct Leg { var s: Float, up: Int, low: Int, foot: Int, high: Float }
    private let rig: Rig, S: Float, arms: [Arm], legs: [Leg], spine: Int, neck: Int, under: [Int: [Int]]
    private(set) var foot: Float = 1, walk: Float = 0, fore: Float = 0
    private var bow: Float = 0, side: Float = 0, was: Float = 0, push: Float = 0, ground: Float = 0, bars: Float = 0, lean: Float = 0,
        key: Float = 0, slow: Float = 0, hang: Float = 0, fresh = true, clock: Float = 0
    // how far the brake or a blow throws the body forward, how fast, and what the arms take up of it after a moment; where the feet are in their steps while they walk or push along (`walk` 1); the ground on the right
    private var surge: Float = 0, rush: Float = 0, ease: Float = 0, pace: Float = 0, groundR: Float = 0
    /// where the hands and feet had to be and how far away they stayed, for tests
    private(set) var missed: Float = 0

    init?(_ b: Body, tall: Float) {
        rig = b.rig
        S = tall
        let r = b.rig, bind = r.inv.map { simd_inverse($0) }
        func at(_ i: Int) -> V3 {
            let c = bind[i].columns.3
            return V3(c.x, c.y, c.z)
        }
        func ix(_ n: String) -> Int? { r.index("Bip01 " + n) }
        var a: [Arm] = [], l: [Leg] = []
        for (q, s) in [("L", Float(1)), ("R", -1)] {
            guard let c = ix("\(q) Clavicle"), let u = ix("\(q) UpperArm"), let f = ix("\(q) Forearm"), let h = ix("\(q) Hand"),
                let f1 = ix("\(q) Finger1"), let f4 = ix("\(q) Finger4"), let t = ix("\(q) Thigh"), let k = ix("\(q) Calf"),
                let o = ix("\(q) Foot")
            else { return nil }
            let mid = (at(f1) + at(f4)) / 2, d = simd_normalize(mid - at(h))
            var x = simd_normalize(at(f4) - at(f1))
            if simd_dot(simd_cross(x, d), V3(-at(h).x, 0, 0)) < 0 { x = -x }
            let n = simd_normalize(simd_cross(x, d))
            a.append(
                Arm(
                    s: s, clav: c, up: u, fore: f, hand: h, wide: simd_distance(mid, at(h)), f: d, n: n,
                    fingers: (0...4).map { k in ["", "1", "2"].compactMap { ix("\(q) Finger\(k)\($0)") } }.filter { $0.count == 3 },
                    tips: []))
            l.append(Leg(s: s, up: t, low: k, foot: o, high: at(o).y))
        }
        // where the flesh of the last joints lies: the bones say only where they begin
        if let g = b.node.geometry, let (sb, so) = g.skin {
            var mid: [Int: V4] = [:]
            for f in a.flatMap(\.fingers) { mid[f[2]] = V4(0, 0, 0, 0) }
            let v = g.vb.contents() + g.vo, k = sb.contents() + so
            for n in 0..<g.vn {
                let i = k.load(fromByteOffset: n * 8, as: SIMD4<UInt8>.self), w = k.load(fromByteOffset: n * 8 + 4, as: SIMD4<UInt8>.self)
                for j in 0..<4 where w[j] > 200 && mid[Int(i[j])] != nil {
                    let q = v.load(fromByteOffset: n * MemoryLayout<PV>.stride, as: PV.self)
                    mid[Int(i[j])]! += V4(q.px, q.py, q.pz, 1)
                }
            }
            for n in a.indices {
                a[n].tips = a[n].fingers.map { f in
                    let m = mid[f[2]]!
                    return m.w > 0 ? (V3(m.x, m.y, m.z) / m.w - at(f[2])) * 1.7 : (at(f[2]) - at(f[1])) * 0.85
                }
            }
        } else {
            for n in a.indices { a[n].tips = a[n].fingers.map { (at($0[2]) - at($0[1])) * 0.85 } }
        }
        guard let sp = ix("Spine"), let ne = ix("Neck") else { return nil }
        arms = a
        legs = l
        spine = sp
        neck = ne
        var u: [Int: [Int]] = [:]
        for b in a.flatMap({ [$0.clav, $0.up, $0.fore, $0.hand] + $0.fingers.flatMap { $0 } }) + l.flatMap({ [$0.up, $0.low, $0.foot] }) + [
            sp, ne, r.head
        ] {
            u[b] = r.bones.indices.filter {
                var k = $0
                while k >= 0 {
                    if k == b { return true }
                    k = r.parent[k]
                }
                return false
            }
        }
        under = u
    }

    private func at(_ i: Int) -> V3 {
        let c = rig.globals[i].columns.3
        return V3(c.x, c.y, c.z)
    }
    /// turns a bone with everything that hangs from it about `c`, and shifts it
    private func turn(_ b: Int, _ q: simd_quatf, about c: V3, by v: V3 = V3(0, 0, 0)) {
        var M = simd_float4x4(q)
        M.columns.3 = V4(c - q.act(c) + v, 1)
        for i in under[b]! {
            rig.globals[i] = M * rig.globals[i]
            rig.palette[i] = M * rig.palette[i]
        }
    }
    /// two bones reach for a place: the end of the second comes to `t`, the joint between bends towards `pole`. Says how much was missing
    private func reach(_ a: Int, _ b: Int, _ c: Int, _ t: V3, _ pole: V3) -> Float {
        let A = at(a), B = at(b), C = at(c), l1 = simd_distance(A, B), l2 = simd_distance(B, C), u = t - A, L = simd_length(u),
            D = clampf(L, abs(l1 - l2) + 0.01, (l1 + l2) * 0.9985), d = u / max(L, 1e-4)
        var m = pole - d * simd_dot(pole, d)
        m /= max(simd_length(m), 1e-4)
        let ca = clampf((l1 * l1 + D * D - l2 * l2) / (2 * l1 * D), -1, 1), K = A + d * (l1 * ca) + m * (l1 * (1 - ca * ca).squareRoot())
        turn(a, simd_quatf(from: (B - A) / l1, to: simd_normalize(K - A)), about: A)
        let B2 = at(b), C2 = at(c)
        turn(b, simd_quatf(from: simd_normalize(C2 - B2), to: simd_normalize(A + d * D - B2)), about: B2)
        return max(0, L - D)
    }
    /// the turn that brings a bone's hand or foot to where two directions of the resting body should point
    private func face(_ b: Int, _ f: V3, _ n: V3, _ to: V3, _ down: V3) {
        func base(_ f: V3, _ n: V3) -> simd_quatf { simd_quatf(simd_float3x3(f, n, simd_cross(f, n))) }
        let want = base(to, down) * base(f, n).inverse, now = simd_quatf(rig.palette[b])
        turn(b, simd_normalize(want * now.inverse), about: at(b))
    }

    /// closes a hand round a grip through `p` along `ax`: every joint comes to lie on the rubber, the fingers from the front, the thumb from behind
    private func close(_ a: Arm, _ p: V3, _ ax: V3, _ up: V3, _ fw: V3) {
        for (k, f) in a.fingers.enumerated() {
            let thumb = k == 0 && a.fingers.count == 5, on: Float = (thumb ? 0.0275 : 0.0250) / S
            for j in (thumb ? 1 : 0)..<3 {
                let J = at(f[j]), seg = j < 2 ? at(f[j + 1]) - J : simd_quatf(rig.palette[f[2]]).normalized.act(a.tips[k]), d = J - p,
                    x = simd_dot(d, fw), y = simd_dot(d, up), away = (x * x + y * y).squareRoot(), sa = simd_dot(seg, ax),
                    l = max(simd_length_squared(seg) - sa * sa, 1e-8).squareRoot(),
                    c = (away * away + on * on - l * l) / max(2 * away * on, 1e-6),
                    t = atan2(y, x) + (thumb ? 1 : -1) * acos(clampf(c, -1, 1))
                let to = fw * (cos(t) * on) + up * (sin(t) * on) - fw * x - up * y + ax * sa,
                    q = simd_quatf(from: simd_normalize(seg), to: simd_normalize(to))
                turn(f[j], q, about: J)
            }
        }
    }

    /// what the whole body does before hands and feet take hold: it lies down into the wind, is thrown forward against its arms when the brakes bite, comes back, nods once at the stop, and holds against the pull under full gas. Into a bend the rider starts first: the shoulders push the inner grip, the hips slide across the seat, the head stays nearly upright and looks through the bend
    func pose(_ v: Vehicle, _ g: Game, _ dt: Float) -> Pose {
        let u = v.speed, dv = clampf(u - was, -9, 3), a = (u - was) / max(dt, 1e-3)
        was = u
        func soft(_ r: Float) -> Float { fresh ? 1 : 1 - exp(-r * dt) }
        clock += dt
        push += (clampf(a / 9, -1, 0.7) - push) * soft(5)
        lean += (clampf(v.lean, -0.8, 0.8) - lean) * soft(18)
        bars = v.shownBars
        slow += (push - slow) * soft(3.5)
        // a weight on a spring: the arms. It feels every change of speed, however short, so a kerb or a wall throws it as well
        if !fresh {
            rush -= dv * 5.6
            let n = max(1, Int((dt * 240).rounded(.up))), h = dt / Float(n)
            for _ in 0..<n {
                rush += (-63 * surge - 8.2 * rush) * h
                surge += rush * h
                if surge > 1.7 {
                    surge = 1.7
                    rush = min(rush, 0)
                }
                if surge < -0.45 {
                    surge = -0.45
                    rush = max(rush, 0)
                }
            }
        }
        ease += (surge * 0.62 - ease) * soft(2.4)
        fore = surge - ease
        let want = -clampf(v.steer / max(v.c.lock(u), 0.02), -1, 1) * 0.73 * smooth(2.5, 6, u)
        key += (want - key) * soft(22)
        let lead = clampf(key - lean, -0.8, 0.8) * smooth(2.5, 6, u), l = clampf(lean, -0.73, 0.73) * smooth(1.5, 5, abs(u))
        hang += (l * 0.6 + key * 0.4 - hang) * soft(5)
        bow += (0.03 + 0.25 * smooth(7, 27, abs(u)) - bow) * soft(2)
        pace = v.pace
        let go = v.throttle > 0.3 && u > 0,
            step: Float = v.airborne || go ? 0 : u < 0 ? smooth(0.05, 0.25, -u) : u < 1.35 && a > -1.5 ? smooth(0.2, 0.4, u) : 0
        walk += clampf(step - walk, -4 * dt, 4.5 * dt)
        foot += clampf(
            (step == 0 && u > -0.3 && u < (v.throttle > 0.1 ? 0.45 : a < -1 ? 1.2 : 0.35) && !v.airborne ? 1 : 0) - foot, -4 * dt, 4.5 * dt)
        if fresh {
            foot = abs(u) < 0.9 ? 1 : 0
            walk = 0
            fresh = false
        }
        var p = Pose.ride
        let sit = push < 0 ? push * bow * 0.45 : push * 0.09, nod = max(push - slow, -0.3), sideways = sin(2 * .pi * pace) * walk
        p.spine = V3(bow + sit + fore * 0.30, -bars * 0.35 + l * 0.10 - lead * 0.16, -l * 0.12 - lead * 0.10)
        p.head = V3(
            -(bow + sit) * 0.85 - nod * 0.10 + fore * 0.26 + 0.004 * sin(clock * 1.7), -bars * 0.30 + (l * 0.7 + key * 0.3) * 0.62,
            l * 1.22 + lead * 0.10)
        p.hips = V3(0, 0, -l * 0.07 - foot * 0.10 - sideways * 0.05)
        p.spine.z += foot * 0.07 + sideways * 0.04
        p.head.z += foot * 0.02
        // where the ground is beside the machine: there may be a kerb
        func low(_ s: Float) -> Float {
            let P = v.pos + perp(v.fwd) * s + v.fwd * 0.02
            return clampf(City.ground(P) + g.curbHeight(P) - v.y, -0.10, 0.18)
        }
        ground += (low(-0.33) - ground) * soft(8)
        if walk > 0 { groundR += (low(0.33) - groundR) * soft(8) } else { groundR = ground }
        return p
    }

    /// In the skeleton the collar bones hang on the neck. A rider who leans keeps the head upright, up to 50 degrees against the back, and that turned the shoulders of the jacket with it and tore it open behind the arm. So the neck takes half of that turn, and the collar bones stay on the chest
    private func shoulders(_ hands: [V3]) {
        let c = rig.turn(rig.chest), n = rig.turn(neck), h = rig.turn(rig.head)
        turn(neck, simd_slerp(c, n, 0.5) * n.inverse, about: at(neck))
        turn(rig.head, h * rig.turn(rig.head).inverse, about: at(rig.head))
        raise = arms.map { _ in simd_quatf(angle: 0, axis: V3(0, 1, 0)) }
        girdle()
        // they go along with a raised arm: the upper arm alone would tear the jacket where the sleeve is set in
        raise = arms.enumerated().map { i, a in
            let d = c.inverse.act(simd_normalize(hands[i] - at(a.up))), up = clampf((d.y + 0.35) * 0.36, 0, 0.34),
                ahead = clampf(d.z * 0.24, -0.05, 0.22), across = clampf(-d.x * a.s * 0.26, -0.03, 0.16)
            return simd_quatf(angle: a.s * up, axis: V3(0, 0, 1)) * simd_quatf(angle: -a.s * (ahead + across), axis: V3(0, 1, 0))
        }
        girdle()
    }
    private func girdle() {
        let c = rig.turn(rig.chest)
        for (i, a) in arms.enumerated() {
            turn(a.clav, c * raise[i] * rig.turn(a.clav).inverse, about: at(a.clav), by: rig.at(rig.chest, rig.pivot[a.clav]) - at(a.clav))
        }
    }
    private var raise: [simd_quatf] = []

    /// after the recording has been solved: everything is put exactly where it belongs. `P` is where the figure stands in the scooter's own space, `shell` how that leans and stands in the vehicle's
    func hold(_ P: V3, _ shell: simd_float4x4) {
        func own(_ v: V3) -> V3 { (v - P) / S }
        let I = simd_quatf(angle: 0, axis: V3(0, 1, 0)), rest = foot * foot * (3 - 2 * foot)
        missed = 0
        // where a foot is on the road: at a halt the left one beside the bike; at walking pace each stays where it stands while the bike goes on, then is lifted round to the next place
        let S1 = shell.inverse
        func road(_ i: Int) -> V3 {
            let l = legs[i], w = i == 0 ? walk / max(walk + rest, 1e-4) : 1, s = pace + Float(i) * 0.5 - floor(pace + Float(i) * 0.5),
                on = s < 0.5, k = on ? 0.5 - s * 2 : (s - 0.5) * 2 - 0.5,
                up = on ? (k < 0 ? 0.18 : 0.06) * k * k : 0.10 * sin((s - 0.5) * 2 * .pi) + 0.03
            let p = S1 * V4(l.s * mix(0.300, 0.255, w), (i == 0 ? ground : groundR) + l.high * S + up * w, 0.020 + (k * 0.32 + 0.05) * w, 1)
            return V3(p.x, p.y, p.z)
        }
        let stood = road(0)
        func length(_ l: Leg) -> Float { (simd_distance(at(l.up), at(l.low)) + simd_distance(at(l.low), at(l.foot))) * S }
        var hip =
            Astride.seat
            + V3(0.030 * rest + 0.085 * hang, -0.012 * rest, 0.085 * max(rest, walk) + 0.045 * max(surge - ease, 0) - 0.03 * max(push, 0))
        hip.x += 0.032 * sin(2 * .pi * pace) * walk
        hip.y -= 0.010 * walk
        if rest > 0 {
            let from = hip + (at(legs[0].up) - at(legs[1].up)) * S / 2, u = stood - from, L = simd_length(u),
                far = clampf(L - length(legs[0]) * 0.992, 0, 0.10)
            hip += u / L * far * rest * V3(1.5, 0.6, 1.5)
        }
        // walking, the hips go over to the leg that stands, as far as it is too short
        if walk > 0 {
            let c = sin(2 * .pi * pace), h0 = hip
            for i in 0..<2 {
                let w = smooth(-0.7, 0.15, i == 0 ? c : -c), from = h0 + (at(legs[i].up) - at(legs[1 - i].up)) * S / 2, u = road(i) - from,
                    L = simd_length(u)
                hip += u / L * clampf(L - length(legs[i]) * 0.985, 0, 0.20) * w * walk * V3(1.5, 0.95, 1.1)
            }
        }
        let mid = (at(legs[0].up) + at(legs[1].up)) / 2, d = own(hip) - mid
        for i in rig.globals.indices {
            rig.globals[i].columns.3 += V4(d, 0)
            var M = matrix_identity_float4x4
            M.columns.3 = V4(d, 1)
            rig.palette[i] = M * rig.palette[i]
        }
        // the hands: fingers over the grip and down in front of it, palm on top
        let want = arms.map { a -> (V3, V3, V3, V3, V3, V3, V3) in
            let (p, ax) = Scooter.grip(a.s, bars), up = simd_normalize(V3(0, 1, 0) - ax * ax.y)
            var fw = simd_cross(up, ax)
            if fw.z < 0 { fw = -fw }
            let along = simd_normalize(fw * 0.90 - up * 0.42), n = simd_normalize(-up * 0.90 - fw * 0.42)
            return (own(p) - along * (a.wide * 0.86) - n * (Astride.clasp / S), along, n, own(p), ax, up, fw)
        }
        shoulders(want.map(\.0))
        // whoever has short arms bends further forward, until both hands reach
        for _ in 0..<4 {
            var far: Float = 0
            for (i, a) in arms.enumerated() {
                far = max(
                    far,
                    simd_distance(at(a.up), want[i].0) - (simd_distance(at(a.up), at(a.fore)) + simd_distance(at(a.fore), at(a.hand)))
                        * 0.975)
            }
            if far < 0.001 { break }
            let q = simd_quatf(angle: min(far * 1.7, 0.25), axis: V3(1, 0, 0))
            turn(spine, q, about: at(spine))
            turn(neck, simd_quatf(angle: -min(far * 1.7, 0.25) * 0.8, axis: V3(1, 0, 0)), about: at(neck))
            girdle()
        }
        for (i, a) in arms.enumerated() {
            let w = want[i]
            missed = max(missed, reach(a.up, a.fore, a.hand, w.0, V3(a.s * 0.80, -0.62, -0.25)) * S)
            face(a.hand, a.f, a.n, w.1, w.2)
            close(a, w.3, w.4, w.5, w.6)
        }
        // the feet: on the board, the left one on the ground at a halt; on its way it goes round the edge of the board
        for (i, l) in legs.enumerated() {
            let bx: Float = l.s * 0.098, on = V3(bx, Astride.board + l.high * S, 0.055)
            var t = on, yaw: Float = l.s * 0.10, tip = I, swings = false
            let off = min(1, walk * walk * (3 - 2 * walk) + (i == 0 ? rest : 0))
            if off > 0.001 {
                t = mix3(on, road(i), off) + V3(l.s * 0.07, 0.06, 0) * sin(off * .pi)
                yaw = mix(yaw, l.s * 0.30, off)
                tip = simd_slerp(I, simd_quatf(S1), off)
                if walk > 0 {
                    let s = pace + Float(i) * 0.5 - floor(pace + Float(i) * 0.5)
                    tip = tip * simd_quatf(angle: (s < 0.5 ? s * 2 - 0.5 : 1.5 - s * 2) * 0.55 * walk, axis: V3(1, 0, 0))
                    swings = s >= 0.5
                }
            }
            let short = reach(l.up, l.low, l.foot, own(t), V3(l.s * (0.16 + 0.25 * off), 0.30, 1)) * S
            if !swings { missed = max(missed, short) }
            let q = tip * simd_quatf(angle: yaw, axis: V3(0, 1, 0))
            turn(l.foot, simd_normalize(q * simd_quatf(rig.palette[l.foot]).inverse), about: at(l.foot))
        }
    }
}

extension Game {
    /// the player on two wheels, once a picture, after the scooter has been put where it is
    func saddle(_ dt: Float, _ into: Change?) -> Bool {
        let P = player
        guard let v = P.vehicle, v.kind == .scooter, let b = P.fig.scan else { return false }
        if astride == nil {
            astride = Astride(b, tall: P.fig.tall)
            b.telephone(false)
            b.hand.isHidden = false
        }
        guard let a = astride else { return false }
        let pose = a.pose(v, self, dt), at = P.fig.node.simdPosition
        P.fig.pose = Pose.mix(P.fig.pose, pose, 1 - exp(-60 * dt))
        b.saddle(P.fig.pose, a, at, v.shell.local, into, dt)
        return true
    }
}

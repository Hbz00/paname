import Foundation
import simd
private let I = simd_quatf(angle: 0, axis: V3(0, 1, 0))

/// How a body stood at one moment: which way every bone was turned and where the hips and both ankles were, in the world or in a vehicle's own space.
struct Shot {
    var q: [simd_quatf], hip: V3, feet: [V3] = [], joints: [V3] = []
    /// the same seen from something that has its own place and direction
    func into(_ m: simd_float4x4) -> Shot {
        let i = simd_inverse(m), r = simd_normalize(simd_quatf(i))
        func at(_ p: V3) -> V3 {
            let h = i * V4(p, 1)
            return V3(h.x, h.y, h.z)
        }
        return Shot(q: q.map { r * $0 }, hip: at(hip), feet: feet.map(at), joints: joints.map(at))
    }
}
/// On the way from how a body stood to how it is meant to be. `leg` (0 left, 1 right) goes first and is lifted over something, the other one stays on the ground until then; `duck` bends the back under a roof; `side` is the side of the vehicle, 1 the left one, 0 none; `slide` is how far to the left the seat beside is where somebody comes in or goes out; `lid` says how far a point is above the lining, `crown` is the top of the head, seen from its bone; `lift` is how high the two feet are lifted where there is no sill.
struct Change {
    var from: Shot, t: Float = 0, dur: Float, leg: Int? = nil, duck: Float = 0, out = false, side: Float = 0, slide: Float = 0,
        axis = V3(1, 0, 0), sill: Float = 0, lid: ((V3) -> Float)? = nil, crown: [V3] = [], lift = V2(0.34, 0.10), path: Path? = nil
    var over: Bool { t >= dur && (path?.arrived ?? true || t > dur + 1.2) }
    var u: Float { clampf(t / max(dur, 0.01), 0, 1) }
    /// the lining of this kind of car; outside its edge there is more and more room
    static func lid(_ k: Kind, _ place: simd_float4x4? = nil) -> ((V3) -> Float)? {
        guard let R = Headroom.roof(k) else { return nil }
        let e = Spec.all[k]!.W / 2 - 0.22, m = place.map { simd_inverse($0) }
        return { p in
            var q = p
            if let m {
                let h = m * V4(p, 1)
                q = V3(h.x, h.y, h.z)
            }
            let x = abs(q.x)
            return q.y - R(V3(min(x, e), q.y, q.z)) - max(0, x - e) * 2.2
        }
    }
}

extension Node {
    /// where this is now, whatever it hangs on
    var place: simd_float4x4 {
        var m = local, up = parent
        while let q = up {
            m = q.local * m
            up = q.parent
        }
        return m
    }
}

extension Rig {
    /// how a bone is turned, also when it is drawn smaller, as fingers in a pocket are
    func plain(_ i: Int) -> simd_quatf {
        let m = palette[i], s = max(simd_length(m.columns.0), 1e-4)
        return simd_normalize(
            simd_quatf(
                simd_float3x3(
                    V3(m.columns.0.x, m.columns.0.y, m.columns.0.z) / s, V3(m.columns.1.x, m.columns.1.y, m.columns.1.z) / s,
                    V3(m.columns.2.x, m.columns.2.y, m.columns.2.z) / s)))
    }
    func shot(_ Q: simd_quatf, _ p: V3, _ S: Float) -> Shot {
        Shot(
            q: globals.indices.map { Q * plain($0) }, hip: p + Q.act(spot(0) * S),
            feet: ["Bip01 L Foot", "Bip01 R Foot"].compactMap { index($0) }.map { p + Q.act(spot($0) * S) },
            joints: globals.indices.map { p + Q.act(spot($0) * S) })
    }
    /// moves a body from how it was to how it should be. The hips go and turn one chosen way round, every other bone turns against the one it hangs on, so nothing can spin; feet that carry stay where they are until it is their turn
    func change(_ c: Change, _ L: Limbs, _ Q: simd_quatf, _ p: V3, _ S: Float) {
        let over0 = c.slide != 0, whole = c.u, u = over0 ? clampf(c.out ? (whole - 0.36) / 0.64 : whole / 0.62, 0, 1) : whole,
            n = min(c.from.q.count, globals.count)
        if n == 0 { return }
        let iQ = Q.inverse, X = V3(1, 0, 0), Y = V3(0, 1, 0), Z = V3(0, 0, 1), arc = sin(u * .pi)
        func rot(_ a: Float, _ x: V3) -> simd_quatf { simd_quatf(angle: a, axis: x) }
        func ease(_ a: Float, _ b: Float, _ u0: Float? = nil) -> Float {
            let x = clampf(((u0 ?? u) - a) / (b - a), 0, 1)
            return x * x * x * (10 - 15 * x + 6 * x * x)
        }
        func own(_ w: V3) -> V3 { iQ.act(w - p) / S }
        let to = (0..<n).map { plain($0) }, was = c.from.q.prefix(n).map { simd_normalize(iQ * $0) },
            ends = L.legs.map { (spot($0.foot), turn($0.foot), turn($0.foot).inverse * turn($0.toe)) },
            knees = c.path != nil ? L.legs.map { spot($0.calf) } : [], car = c.duck > 0,
            side = over0 ? iQ.act(c.axis * c.slide) / S : V3(0, 0, 0)
        // The seated hands and knees have already been solved against the wheel and pedals.
        defer {
            if c.out && whole < 0.1 {
                let t = ease(0, 0.1, whole)
                for i in 0..<min(n, c.from.joints.count) { set(i, simd_slerp(was[i], turn(i), t), mix3(own(c.from.joints[i]), spot(i), t)) }
            }
        }
        // across from one seat to the other: the hips, then one foot after the other
        func aside(_ e: Float) -> V3 { side * (c.out ? e : 1 - e) + V3(0, over0 ? 0.09 * sin(e * .pi) / S : 0, 0) }
        let cross = c.out ? ease(0, 0.40, whole) : ease(0.56, 0.96, whole),
            steps = c.out ? [ease(0.10, 0.42, whole), ease(0, 0.32, whole)] : [ease(0.54, 0.86, whole), ease(0.66, 0.99, whole)]
        let a = own(c.from.hip) + (c.out ? aside(cross) : V3(0, 0, 0)), b = spot(0) + (c.out ? V3(0, 0, 0) : aside(cross))
        // how far each part is: hips sideways and down, the trunk, the arms
        let along: Float, down: Float, trunk: Float, arms: Float
        if !car {
            along = c.leg == nil ? ease(0, 1) : ease(0.08, 0.92)
            down = along
            trunk = c.leg == nil ? ease(0.05, 1) : along
            arms = ease(0.10, 1)
        } else if c.out {
            along = ease(0.12, 0.80)
            down = ease(0.36, 0.98)
            trunk = ease(0.10, 0.94)
            arms = ease(0.02, 0.80)
        } else {
            along = ease(0.18, 0.86)
            down = ease(0.06, 0.60)
            trunk = ease(0.06, 0.80)
            arms = over0 ? ease(0.50, 1, whole) : ease(0.24, 1)
        }
        // through the middle of the opening, past the pillar
        var hip = V3(mix(a.x, b.x, along), mix(a.y, b.y, down), mix(a.z, b.z, along))
        if car {
            let low = c.out ? smooth(0, 0.18, u) * (1 - smooth(0.42, 0.70, u)) : smooth(0.22, 0.52, u) * (1 - smooth(0.70, 0.98, u))
            hip.z += 0.20 * arc / S
            hip.y -= 0.06 * low / S
        } else if c.leg != nil && c.lift.x > 0.2 {
            hip.y += 0.05 * arc
        }
        // the way the hips turn round the vertical is chosen once: outwards, back first, when somebody stands the wrong way round
        var d = was[0] * to[0].inverse
        if d.real < 0 { d = simd_quatf(vector: -d.vector) }
        var yaw = wrapPi(2 * atan2(d.imag.y, d.real))
        let tip = rot(-yaw, Y) * d
        if c.side != 0 && abs(yaw) > 2.3 && yaw * c.side < 0 { yaw += 2 * .pi * c.side }
        let turned = rot(yaw * (1 - (car && !c.out ? ease(0, 0.62) : trunk)), Y), mine = turned.act(X), ahead = turned.act(Z)
        let
            stoop =
                c.duck
                * (car
                    ? (c.out ? smooth(0.02, 0.24, u) * (1 - smooth(0.52, 0.95, u)) : smooth(0.12, 0.46, u) * (1 - smooth(0.60, 0.94, u)))
                    : 0),
            over = (car ? 0.42 : 0) * c.side * sin(clampf(c.out ? (u - 0.05) * 1.3 : u * 1.35, 0, 1) * .pi)
        var hang = [Bool](repeating: false, count: n)
        for q in L.arms { hang[q.upper] = true }
        var bow: Float = 0
        func lay() {
            for i in 0..<n {
                let P = i == 0 ? hip : (parent[i] >= 0 ? at(parent[i], pivot[i]) : spot(i))
                if i == 0 || parent[i] < 0 {
                    set(
                        i,
                        rot(over * 0.6, ahead) * rot(stoop * 0.6 + bow * 0.55, mine) * turned
                            * simd_slerp(simd_quatf(angle: 0, axis: Y), tip, 1 - trunk) * to[i], P)
                    continue
                }
                let h = parent[i]
                if hang[h] { hang[i] = true }
                let from = was[h].inverse * was[i], aim = to[h].inverse * to[i], share = hang[i] ? arms : trunk
                var q = turn(h) * (c.path?.between(i, from, aim, share) ?? simd_slerp(from, aim, share))
                if i == chest && (stoop != 0 || over != 0 || bow != 0) {
                    q = rot(over * 0.4, ahead) * rot(stoop * 0.4 + bow * 0.45, mine) * q
                } else if i == head && (stoop != 0 || bow != 0) {
                    q = rot(-over * 0.55, ahead) * rot(-stoop * 0.50 - bow * 0.25, mine) * q
                }
                set(i, simd_normalize(q), P)
            }
        }
        lay()
        // the head stays under the roof's edge and its lining: as deep a bow as that takes
        if let lid = c.lid, !c.crown.isEmpty {
            func high() -> Float { c.crown.reduce(-9) { max($0, lid(p + Q.act(at(head, $1) * S))) } }
            let o = high()
            if o > 0 {
                hip.y -= min(o * 0.5, 0.05) / S
                bow = clampf((o - 0.05) * 6, 0, 0.8)
                lay()
            }
        }
        if let way = c.path {
            draw(c, way, L, was, knees, ends, along, S, own)
            return
        }
        // the feet: the one that goes first over the sill or the saddle, then the other
        guard let lead = c.leg, c.from.feet.count == 2 else { return }
        var F = ends.map(\.0)
        for k in 0..<2 {
            let first = k == lead,
                e =
                    car
                    ? (first ? (c.out ? ease(0.04, 0.46) : ease(0.02, 0.42)) : (c.out ? ease(0.46, 0.92) : ease(0.36, 0.88)))
                    : (first ? ease(0.05, 0.66) : ease(0.52, 0.98))
            let p0 = own(c.from.feet[k]) + (c.out ? aside(steps[k]) : V3(0, 0, 0)),
                p1 = ends[k].0 + (c.out ? V3(0, 0, 0) : aside(steps[k])), far = min(simd_length(V2(p1.x - p0.x, p1.z - p0.z)) / 0.35, 1),
                rise: Float = car ? max(0.21, (c.sill - p.y + 0.12) / S - (p0.y + p1.y) * 0.5) : (first ? c.lift.x : c.lift.y)
            // one that cannot reach hangs in the air on the way there
            let l = L.legs[k]
            F[k] = V3(mix(p0.x, p1.x, e), mix(p0.y, p1.y, e) + rise * far * sin(e * .pi), mix(p0.z, p1.z, e))
            L.put(
                self, k, F[k], simd_slerp(was[l.foot], ends[k].1, e), simd_slerp(was[l.foot].inverse * was[l.toe], ends[k].2, e), soft: 1,
                follow: false)
        }
    }
}

// MARK: poses along a line of time
extension Pose {
    private static func smooth4(_ a: Pose, _ b: Pose, _ c: Pose, _ d: Pose, _ u: Float, _ ta: Float, _ tb: Float, _ tc: Float, _ td: Float)
        -> Pose
    {  // through b and c, with the speed of the whole movement
        let h = tc - tb, u2 = u * u, u3 = u2 * u, m1 = h / max(tc - ta, 1e-3), m2 = h / max(td - tb, 1e-3), hb = 2 * u3 - 3 * u2 + 1,
            hc = -2 * u3 + 3 * u2, sb = u3 - 2 * u2 + u, sc = u3 - u2
        let wa = -sb * m1, wb = hb - sc * m2, wc = hc + sb * m1, wd = sc * m2
        func f(_ k: KeyPath<Pose, Float>) -> Float { a[keyPath: k] * wa + b[keyPath: k] * wb + c[keyPath: k] * wc + d[keyPath: k] * wd }
        func v(_ k: KeyPath<Pose, V3>) -> V3 { a[keyPath: k] * wa + b[keyPath: k] * wb + c[keyPath: k] * wc + d[keyPath: k] * wd }
        var p = b
        p.hipsY = f(\.hipsY)
        p.sway = f(\.sway)
        p.hips = v(\.hips)
        p.spine = v(\.spine)
        p.head = v(\.head)
        p.aL = v(\.aL)
        p.aR = v(\.aR)
        p.lL = v(\.lL)
        p.lR = v(\.lR)
        p.eL = f(\.eL)
        p.eR = f(\.eR)
        p.kL = max(f(\.kL), 0)
        p.kR = max(f(\.kR), 0)
        return p
    }
    static func along(_ k: [(Float, Pose)], _ t: Float) -> Pose {
        if t <= k[0].0 { return k[0].1 }
        if t >= k[k.count - 1].0 { return k[k.count - 1].1 }
        let i = k.firstIndex { $0.0 > t }! - 1, a = k[max(i - 1, 0)], b = k[i], c = k[i + 1], d = k[min(i + 2, k.count - 1)]
        return smooth4(a.1, b.1, c.1, d.1, (t - b.0) / (c.0 - b.0), a.0, b.0, c.0, d.0)
    }
    private static func key(
        _ y: Float, _ hips: Float, _ spine: Float, _ head: V3, _ aL: V3, _ eL: Float, _ aR: V3, _ eR: Float, _ lL: V3, _ kL: Float,
        _ lR: V3, _ kR: Float, twist: Float = 0
    ) -> Pose {
        var p = Pose()
        p.act = .down
        p.hipsY = y
        p.hips = V3(hips, twist, 0)
        p.spine = V3(spine, 0, 0)
        p.head = head
        p.aL = aL
        p.eL = eL
        p.aR = aR
        p.eR = eR
        p.lL = lL
        p.kL = kL
        p.lR = lR
        p.kR = kR
        return p
    }
    /// thrown on the back: the knees give way, the seat comes down first, the hands reach behind, then the shoulders
    private static let back: [(Float, Pose)] = [
        (
            0,
            key(-0.02, 0, 0.05, V3(0, 0, 0), V3(-0.3, 0, 0.25), -0.5, V3(-0.3, 0, -0.25), -0.5, V3(-0.10, 0, 0), 0.15, V3(0.05, 0, 0), 0.15)
        ),
        (
            0.14,
            key(
                -0.13, -0.22, 0.30, V3(0.22, 0, 0), V3(-1.0, 0, 0.60), -0.7, V3(-0.8, 0, -0.75), -0.6, V3(-0.55, 0, 0.05), 0.75,
                V3(-0.05, 0, -0.08), 0.65)
        ),
        (
            0.32,
            key(
                -0.66, -0.55, 0.42, V3(0.35, 0, 0), V3(0.45, 0, 0.60), -0.35, V3(0.55, 0, -0.70), -0.30, V3(-1.30, 0, 0.12), 0.85,
                V3(-1.00, 0, -0.10), 0.85)
        ),
        (
            0.48,
            key(
                -0.81, -1.10, 0.25, V3(0.45, 0, 0), V3(0.55, 0, 0.95), -0.45, V3(0.50, 0, -1.00), -0.40, V3(-0.95, 0, 0.16), 0.75,
                V3(-0.45, 0, -0.12), 0.45)
        ),
        (
            0.68,
            key(
                -0.82, -1.52, 0.02, V3(0.02, 0.25, 0), V3(-0.10, 0, 1.15), -0.50, V3(0.10, 0, -0.85), -0.25, V3(-0.40, 0, 0.18), 0.65,
                V3(0.02, 0, -0.14), 0.08)
        )
    ]
    /// thrown forward: one leg tries to catch up, knees and hands meet the ground, then the chest
    private static let front: [(Float, Pose)] = [
        (
            0,
            key(
                -0.02, 0.08, 0.05, V3(0, 0, 0), V3(-0.4, 0, 0.15), -0.6, V3(-0.2, 0, -0.15), -0.5, V3(-0.15, 0, 0), 0.20, V3(0.15, 0, 0),
                0.25)
        ),
        (
            0.14,
            key(
                -0.10, 0.42, 0.12, V3(-0.30, 0, 0), V3(-1.30, 0, 0.30), -0.8, V3(-1.50, 0, -0.30), -0.7, V3(-0.95, 0, 0.04), 0.75,
                V3(0.05, 0, -0.04), 0.50)
        ),
        (
            0.32,
            key(
                -0.55, 0.98, 0.10, V3(-0.55, 0, 0), V3(-1.55, 0, 0.35), -0.45, V3(-1.65, 0, -0.35), -0.40, V3(-0.35, 0, 0.08), 0.75,
                V3(-0.20, 0, -0.08), 0.60)
        ),
        (
            0.48,
            key(
                -0.77, 1.38, 0.02, V3(-0.45, 0.15, 0), V3(-1.15, 0.75, 1.0), -1.45, V3(-1.35, -0.6, -0.85), -1.35, V3(-0.12, 0, 0.10), 0.30,
                V3(-0.05, 0, -0.12), 0.30)
        ),
        (
            0.68,
            key(
                -0.83, 1.54, 0, V3(-0.06, 0.95, 0), V3(-0.10, 1.50, 1.30), -1.55, V3(-0.05, -1.45, -0.75), -0.85, V3(0.0, 0, 0.14), 0.06,
                V3(-0.30, 0, -0.28), 0.75)
        )
    ]
    /// up from the back: sits up with a hand behind, draws both feet in, leans over them and stands up out of a squat
    private static let riseBack: [(Float, Pose)] = [
        (0, back[4].1),
        (
            0.28,
            key(
                -0.82, -0.32, 0.48, V3(0.10, 0.1, 0), V3(0.95, 0, 0.35), -0.10, V3(-0.95, 0, -0.12), -0.55, V3(-2.20, 0, 0.12), 2.12,
                V3(-2.02, 0, -0.12), 1.95)
        ),
        (
            0.50,
            key(
                -0.62, 0.34, 0.42, V3(-0.35, 0, 0), V3(0.10, 0, 0.30), -0.20, V3(-1.10, 0, -0.10), -0.40, V3(-2.45, 0, 0.12), 2.35,
                V3(-2.32, 0, -0.12), 2.20)
        ),
        (
            0.76,
            key(
                -0.34, 0.56, 0.30, V3(-0.45, 0, 0), V3(-0.70, 0, 0.12), -0.45, V3(-0.80, 0, -0.10), -0.50, V3(-1.70, 0, 0.07), 1.75,
                V3(-1.62, 0, -0.07), 1.65)
        ),
        (
            1.00,
            key(
                -0.11, 0.30, 0.18, V3(-0.30, 0, 0), V3(-0.45, 0, 0.08), -0.40, V3(-0.45, 0, -0.08), -0.40, V3(-0.80, 0, 0.04), 0.92,
                V3(-0.75, 0, -0.04), 0.86)
        ), up
    ]
    private static let riseFront: [(Float, Pose)] = [
        (0, front[4].1),
        (
            0.28,
            key(
                -0.63, 1.34, -0.07, V3(-0.35, 0.2, 0), V3(-1.25, 0, 0.18), -0.45, V3(-1.25, 0, -0.18), -0.45, V3(-0.55, 0, 0.08), 0.95,
                V3(-0.75, 0, -0.06), 1.20)
        ),
        (
            0.55,
            key(
                -0.54, 1.19, 0.05, V3(-0.45, 0, 0), V3(-1.05, 0, 0.12), -0.15, V3(-1.00, 0, -0.12), -0.15, V3(-2.00, 0, 0.10), 1.85,
                V3(-0.60, 0, -0.06), 1.10)
        ), knee, half, up
    ]
    private static let knee: (Float, Pose) = (
        0.78,
        key(
            -0.46, 0.62, 0.30, V3(-0.45, 0, 0), V3(-1.15, 0, 0.05), -0.55, V3(-0.55, 0, -0.10), -0.35, V3(-2.20, 0, 0.06), 1.95,
            V3(-0.62, 0, -0.05), 1.45)
    )
    private static let half: (Float, Pose) = (
        1.00,
        key(
            -0.18, 0.45, 0.25, V3(-0.35, 0, 0), V3(-0.70, 0, 0.08), -0.45, V3(-0.35, 0, -0.10), -0.40, V3(-1.15, 0, 0.04), 1.05,
            V3(-0.60, 0, -0.04), 0.75)
    )
    private static let up: (Float, Pose) = (
        1.28,
        key(
            -0.01, 0.03, 0.06, V3(0, 0, 0), V3(-0.05, 0, 0.06), -0.20, V3(-0.05, 0, -0.06), -0.20, V3(-0.04, 0, 0), 0.08, V3(-0.02, 0, 0),
            0.06)
    )
    /// how long getting up takes until somebody can walk off
    static let rising: Float = 0.92
    /// lying there after a fall: `since` it began, `left` until they may go; those who stay down never get up
    static func fall(_ since: Float, left: Float, back on: Bool) -> Pose {
        let t = rising - left
        if t > 0 && since > 0.5 {
            var p = along(on ? riseBack : riseFront, t)
            p.rise = t
            p.supine = on
            return p
        }
        return along(on ? back : front, since)
    }

    /// A sliding body leaves the limbs behind. The knees and shoulders settle at different rates.
    mutating func trail(_ since: Float, _ slide: V2, back: Bool) {
        let speed = len(slide)
        if rise >= 0 || speed < 0.15 { return }
        let w = smooth(0.30, 0.68, since) * smooth(0.15, 4, speed), t = max(0, since - 0.48), side = slide.x / speed,
            along = (back ? -slide.y : slide.y) / speed
        let roll = w * (0.18 * side + 0.19 * cos(6 * t) * exp(-1.6 * t)), fold = w * (0.18 + 0.40 * exp(-2.2 * t))
        hips.y += roll * 0.45
        spine.y += roll * 0.55
        head.y -= roll * 0.6
        let lag = w * (0.68 - 0.32 * exp(-3 * t)) * along
        aL.z -= lag + side * w * 0.42
        aR.z += lag - side * w * 0.42
        eL -= fold * 0.55
        eR -= fold
        lL.z -= side * w * 0.32
        lR.z -= side * w * 0.39
        kL += fold * 0.75
        kR += fold * 0.45
        if back {
            lL.x -= fold * 0.40
            lR.x -= fold * 0.24
        }
    }

    private func mirrored() -> Pose {
        var p = self
        func m(_ v: V3) -> V3 { V3(v.x, -v.y, -v.z) }
        p.aL = m(aR)
        p.aR = m(aL)
        p.eL = eR
        p.eR = eL
        p.spine = m(spine)
        p.head = m(head)
        return p
    }
    private static func fists(_ aL: V3, _ eL: Float, _ aR: V3, _ eR: Float, _ spine: V3) -> Pose {
        var p = Pose()
        p.aL = aL
        p.eL = eL
        p.aR = aR
        p.eR = eR
        p.spine = spine
        p.head = V3(0.06 - spine.x * 0.6, -spine.y * 0.9, 0)
        return p
    }
    private static let blow: [(Float, Pose)] = [
        (0, fists(V3(-0.95, -0.12, 0.10), -1.95, V3(-0.85, 0.12, -0.12), -2.00, V3(0.12, -0.15, 0))),
        (0.13, fists(V3(-1.05, -0.12, 0.10), -1.85, V3(-0.45, 0.05, -0.28), -2.05, V3(0.06, -0.52, 0))),
        (0.38, fists(V3(-0.80, -0.20, 0.18), -2.10, V3(-1.50, -0.35, -0.02), -0.05, V3(0.26, 0.72, 0))),
        (0.50, fists(V3(-0.80, -0.20, 0.18), -2.10, V3(-1.46, -0.30, -0.02), -0.22, V3(0.24, 0.62, 0))),
        (0.78, fists(V3(-0.92, -0.14, 0.12), -2.00, V3(-0.95, 0.08, -0.12), -1.65, V3(0.14, 0.05, 0))),
        (1, fists(V3(-0.95, -0.12, 0.10), -1.95, V3(-0.85, 0.12, -0.12), -2.00, V3(0.12, -0.10, 0)))
    ]
    /// a straight blow out of the feet: hip, chest, arm. Afterwards the hands stay up for a moment
    static func blow(_ base: Pose, _ t: Float, left: Bool) -> Pose {
        var p = along(blow, min(t, 1))
        if left { p = p.mirrored() }
        var q = base
        q.arms = true
        q.fist = true
        q.aL = p.aL
        q.aR = p.aR
        q.eL = p.eL
        q.eR = p.eR
        q.spine = p.spine
        q.head = p.head
        return q
    }
    /// a weapon held in front in both hands, one shoulder towards the target
    static func sight(_ base: Pose, _ pitch: Float) -> Pose {
        var p = base
        p.arms = true
        let t: Float = 0.50
        p.spine = V3(0.05, -t, 0)
        p.aR = V3(-1.48 - pitch, t + 0.10, 0)
        p.eR = -0.10
        p.aL = V3(-1.25 - pitch, t - 0.50, 0)
        p.eL = -0.65
        p.head = V3(-pitch * 0.5, t * 0.9, 0)
        return p
    }
}

/// What a body on the ground has to remember: how high the floor is under each part of it (it rises a moment ahead of an edge), how far it was moved so that what carries stays in its place, and where feet and hands are pressed down.
struct Bed {
    var floor: [Float] = [], last: [V3] = [], away = V3(0, 0, 0), on = -1, at = V3(0, 0, 0), hip: Float = 0, toe: [V3?] = [nil, nil],
        hand: [V3?] = [nil, nil], press = [(V3(0, 0, 0), Float(0)), (V3(0, 0, 0), Float(0))], palm: [Float] = [0, 0], thrown = false
}
extension Body {
    /// whoever gets up ends up over the feet, not where they lay: the place somebody at `p` is at from now on, if there is room
    func up(_ p: V2, _ c: City) -> V2 {
        let d = V2(bed.away.x, bed.away.z)
        if simd_length_squared(d) < 1e-8 { return p }
        let q = p + d
        if c.resolve(q, 0.3) != nil { return p }
        bed.away = V3(0, 0, 0)
        return q
    }
    /// While the limbs are still on their way into the lying pose the trunk lies on the ground and carries. A foot or a hand that would dip in is lifted by its own leg or arm and does not raise the body
    private func lift(_ L: Limbs, _ world: (Int) -> V3, _ own: (V3) -> V3, _ dt: Float, raise: Bool, from: [V3]) {
        let straight = simd_quatf(angle: 0, axis: V3(0, 1, 0))
        for k in 0..<2 {
            let l = L.legs[k], foot = world(l.foot), below = foot.y - world(l.toe).y,
                sole = max(bed.floor[4 + 3 * k] + 0.070, bed.floor[5 + 3 * k] + 0.025 + below)
            if raise, foot.y < sole { L.put(rig, k, own(V3(foot.x, sole, foot.z)), rig.turn(l.foot), straight, soft: 1, follow: false) }
            // and no leg swings through the air on its way
            let roof = max(world(0).y + 0.28, from[k].y)
            if foot.y > roof { L.put(rig, k, own(V3(foot.x, roof, foot.z)), rig.turn(l.foot), straight, soft: 1, follow: false) }
            let hand = world(L.arms[k].hand), palm = bed.floor[11 + 3 * k] + 0.028
            if raise, hand.y < palm { L.pull(rig, k, own(V3(hand.x, palm, hand.z)), 1, elbow: 0) }
            level(L.arms[k], k, bed.floor[11 + 3 * k], world, own, dt)
        }
    }
    /// fingers that would point into the ground lie on it: the hand turns up about its wrist
    private func level(_ a: Limbs.Arm, _ k: Int, _ floor: Float, _ world: (Int) -> V3, _ own: (V3) -> V3, _ dt: Float) {
        guard let tip = a.fingers[2].last else { return }
        let wrist = world(a.hand), d = world(tip) - wrist, l = simd_length(d), low = floor + 0.015 - wrist.y
        if l < 1e-3 { return }
        // straight down there is no telling which way is up, and a hand that hangs is none that lies
        let flat = len(V2(d.x, d.z)) / l,
            wants =
                max(0, asin(clampf(low / l, -1, 1)) - asin(clampf(d.y / l, -1, 1))) * smooth(0.15, 0.45, flat)
                * (1 - smooth(0.06, 0.14, wrist.y - floor))
        // a wrist bends at 12 rad/s at most
        bed.palm[k] += clampf(wants - bed.palm[k], -12 * dt, 12 * dt)
        let angle = bed.palm[k]
        if angle < 1e-3 { return }
        let at = rig.spot(a.hand), up = own(wrist + V3(0, 1, 0)) - own(wrist), axis = simd_cross(rig.spot(tip) - at, up)
        if simd_length(axis) < 1e-5 { return }
        let q = simd_quatf(angle: angle, axis: simd_normalize(axis))
        for f in a.fingers.flatMap({ $0 }) { rig.set(f, simd_normalize(q * rig.turn(f)), at + q.act(rig.spot(f) - at)) }
        rig.set(a.hand, simd_normalize(q * rig.turn(a.hand)), at)
    }
    /// nobody lies in the ground or above it: the lowest part of the body touches it. `down`: may also be let down onto it. Whoever gets up holds on to the ground: hands press where they came down, a knee and then a foot carry and do not move, and the hips go up without a jump, also over a kerb
    func rest(_ Q: simd_quatf, _ p: V3, _ S: Float, down: Bool, _ r: Float, squat: Bool, _ dt: Float) {
        guard let L = limbs else { return }
        let iQ = Q.inverse, first = bed.floor.isEmpty
        func world(_ i: Int) -> V3 { p + Q.act(rig.spot(i) * S) }
        func own(_ w: V3) -> V3 { iQ.act(w - p) / S }
        func xz(_ v: V3) -> V2 { V2(v.x, v.z) }
        func go(_ d: V3) { rig.slide(iQ.act(d) / S) }
        go(bed.away)
        let carries = r < 0.10 || squat ? -1 : (r < 0.62 ? L.legs[1].calf : L.legs[0].foot)
        if carries >= 0 {
            let w = world(carries)
            if carries == bed.on {
                let d = V3(bed.at.x - w.x, 0, bed.at.z - w.z)
                bed.away += d
                go(d)
            } else {
                bed.on = carries
                bed.at = w
            }
        }
        // out of a squat: the hips go forward until they are over the feet
        if squat, let a = bed.toe[0], let b = bed.toe[1] {
            if bed.on < 0 {
                bed.on = 0
                bed.at = world(0)
            }
            let to = mix3(bed.at, (a + b) / 2 - Q.act(V3(0, 0, 0.13 * S)), smooth(0.30, 0.95, r)), w = world(0),
                d = V3(to.x - w.x, 0, to.z - w.z)
            bed.away += d
            go(d)
        }
        // The parts that touch: how thick they are, and when they no longer carry on the way up. Whoever was thrown off and lies on the front does not stand on the tips of the toes
        if lays { bed.thrown = true }
        let free: Float = r < 0 ? 0 : (squat ? smooth(0.18, 0.32, r) : smooth(0.22, 0.42, r)) * 0.5, idle: Float = lays ? 1 : 0,
            tips: Float = bed.thrown && !squat ? 0.5 : free
        var part: [(Int, Float, Float)] = [(0, 0.105, 0), (rig.chest, 0.115, 0), (headBone, lays && helmeted ? 0.150 : 0.075, 0)]
        for l in L.legs { part += [(l.calf, 0.055, idle), (l.foot, 0.070, tips + idle), (l.toe, 0.025, tips + idle)] }
        for a in L.arms { part += [(a.upper, 0.060, idle), (a.fore, 0.040, free + idle), (a.hand, 0.028, free + idle)] }
        if first {
            bed.floor = [Float](repeating: 0, count: part.count)
            bed.last = part.map { world($0.0) }
        }
        var up: Float = -9
        for (i, q) in part.enumerated() {
            let w = world(q.0), d = xz(w) - xz(bed.last[i]), l = simd_length(d), k = dt > 1e-4 ? min(0.09 / dt, 0.2 / max(l, 1e-4)) : 0,
                f = max(Floor.high(xz(w)), Floor.high(xz(w) + d * k))
            bed.floor[i] = first ? f : bed.floor[i] + clampf(f - bed.floor[i], -1.5 * dt, 1.8 * dt)
            bed.last[i] = w
            up = max(up, bed.floor[i] + q.1 - q.2 - w.y)
        }
        // on one foot and one knee the legs say how high the hips are
        let own2 = squat ? smooth(0.30, 0.44, r) : smooth(0.80, 1.0, r)
        if own2 > 0 { up = mix(up, (bed.floor[5] + bed.floor[8]) / 2 - p.y, own2) }
        up = up > 0 || down ? clampf(up, -0.30, 0.60) : 0
        let y = world(0).y
        if first && lays { bed.hip = y }
        if !first || lays { up = clampf(y + up, bed.hip - (r < 0 ? 5.0 : 2.0) * dt, bed.hip + (r < 0 ? 2.4 : 1.8) * dt) - y }
        go(V3(0, up, 0))
        bed.hip = y + up
        if let c = turnTo, let path = c.path {
            rig.steady(path, L) { simd_normalize(iQ * c.from.q[$0]) }
            lift(
                L, world, own, dt, raise: c.t < c.dur + 0.5, from: c.from.feet) /* a limb whose way leads through the ground would never arrive */
            path.turned = rig.limbs(L)
        }
        if r < 0 { return }
        for k in 0..<2 {
            let l = L.legs[k], flatten: Float = squat ? smooth(0.12, 0.27, r) : (k == 0 ? smooth(0.62, 0.75, r) : 0),
                sole = V3(cos(l.turn), 0, -sin(l.turn)), level = simd_quatf(angle: (k == 0 ? 0.12 : -0.12) - l.turn, axis: V3(0, 1, 0))
            var q = simd_slerp(rig.turn(l.foot), level, flatten)
            let ahead = q.act(V3(sin(l.turn), 0, cos(l.turn))), pitch = asin(clampf(-ahead.y, -1, 1)),
                toes = simd_quatf(angle: -clampf(pitch, 0, 0.9) * smooth(0.40, 0.55, r), axis: sole)
            if q.real < 0 { q = simd_quatf(vector: -q.vector) }
            let bone = rig.pivot[l.toe] - rig.pivot[l.foot], fl = bed.floor[5 + 3 * k],
                thick: Float = mix(0.022, rig.pivot[l.toe].y * S - (motion?.gap ?? 0) * S, flatten)
            var Z = world(l.toe)
            // Leave room for the shin when planting on a lower tread.
            if squat && bed.toe[k] == nil {
                let ankle = xz(world(l.foot)), d = norm(ankle - xz(p))
                let rise = Floor.high(ankle - d * 0.12) - Floor.high(ankle)
                Z += v3(d * clampf(rise, 0, 0.09) * smooth(0.10, 0.27, r), 0)
            }
            if r >= (squat ? 0.28 : 0.62) {
                if let t = bed.toe[k] {
                    Z = V3(t.x, max(t.y - 1.1 * dt, fl + thick), t.z)
                    if t.y < fl + thick { Z.y = min(t.y + 1.8 * dt, fl + thick) }
                } else {
                    Z.y = max(Z.y, fl + thick, fl + 0.070 + Q.act(q.act(bone)).y * S)
                }
                bed.toe[k] = Z
            } else {
                var clear: Float = squat ? 0 : 0.055 * smooth(0.40, 0.50, r) * (1 - smooth(0.49, 0.62, r))
                // Bring the leading shoe over the riser before pulling the knee forward.
                if !squat && k == 0 {
                    let ahead = xz(Z) + xz(Q.act(V3(0, 0, 0.65)))
                    let step = clampf(max(Floor.high(ahead), p.y) - fl, 0, 0.18)
                    clear += (step + 0.045) * smooth(0.04, 0.32, r) * (1 - smooth(0.40, 0.56, r))
                }
                Z.y = max(Z.y, fl + thick + clear, fl + 0.070 + Q.act(q.act(bone)).y * S)
                if simd_distance(Z, world(l.toe)) < 1e-4 && flatten == 0 { continue }
            }
            L.put(rig, k, own(Z) - q.act(bone), q, toes, soft: 1, follow: false)
        }
        for k in 0..<2 {
            let a = L.arms[k], w = world(a.hand), f = bed.floor[11 + 3 * k] + 0.028
            // Bring the right hand under the shoulder before the knee takes weight.
            if !squat {
                if k != 1 || r < 0.065 || r >= 0.62 {
                    bed.hand[k] = nil
                } else if bed.hand[k] == nil {
                    let s = world(a.upper) + Q.act(V3(-0.045, 0, -0.10) * S)
                    let at = V3(s.x, Floor.high(xz(s)) + 0.034, s.z)
                    bed.hand[k] = at
                    bed.press[k].0 = at
                }
            } else if let h = bed.hand[k] {
                if r >= 0.28 || simd_distance(xz(h), xz(w)) > 0.30 || w.y > f + 0.25 { bed.hand[k] = nil }
            } else if r < 0.28 && bed.hand[1 - k] == nil && w.y < f + 0.05 && bed.press[k].1 <= 0 {
                bed.hand[k] = V3(w.x, f, w.z)
                bed.press[k].0 = V3(w.x, f, w.z)
            }
            // only lifted out of the ground: the elbow stays on its side
            bed.press[k].1 = clampf(bed.press[k].1 + (bed.hand[k] != nil ? 9 : -7) * dt, 0, 1)
            let e = bed.press[k].1
            if e > 0 {
                L.pull(rig, k, own(bed.press[k].0), e * e * (3 - 2 * e))
            } else if w.y < f {
                L.pull(rig, k, own(V3(w.x, f, w.z)), 1, elbow: 0)
            }
            level(a, k, f - 0.028, world, own, dt)
        }
    }
}

extension Game {
    /// two people near each other whose feet come down together look like soldiers: whoever is later slows down a little, the other hurries. Looks at a tenth of everybody each time
    func unstep() {
        let eye = V2(camPos.x, camPos.z)
        for (i, p) in peds.enumerated() where !p.removed && (i + tickNo) % 10 == 0 {
            guard let b = p.fig.scan, b.walks, p.state == .walk, simd_distance_squared(p.pos, eye) < 1600 else { continue }
            let a = b.walkPhase
            var pull: Float = 0
            for q in peds where !q.removed && q !== p {
                let d = simd_distance_squared(q.pos, p.pos)
                if d > 36 { continue }
                guard let c = q.fig.scan, c.walks else { continue }
                let e = a - c.walkPhase, o = e - e.rounded(), near = 1 - smooth(0.12, 0.22, abs(o))
                if near > 0 { pull += (o > 0 || o == 0 && p.serial > q.serial ? 1 : -1) * near * (d < 9 ? 1 : 0.6) }
            }
            b.nudge += (1 + clampf(pull, -1, 1) * 0.06 - b.nudge) * 0.5
            if abs(b.nudge - 1) < 0.003 { b.nudge = 1 }
        }
    }
}

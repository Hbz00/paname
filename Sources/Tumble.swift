import Foundation
import simd

/// Somebody who comes off a machine at speed. The body is seventeen points, held together by the bones between them; the points fly, strike, slide and roll by themselves, and the skeleton is laid over them. So the fall begins in the very pose, place and speed of the saddle, and no two falls are the same.
final class Tumble {
    /// joints in the world. The head is its middle; hands and feet end in a second point
    enum Joint: Int, CaseIterable {
        case hipL, hipR, shoulderL, shoulderR, head, elbowL, elbowR, wristL, wristR, fingersL, fingersR, kneeL, kneeR, ankleL, ankleR,
            toesL, toesR
    }
    private typealias J = Joint
    /// how thick the body is around each point, in metres; the head wears a helmet
    private static let thick: [Float] = [
        0.115, 0.115, 0.095, 0.095, 0.150, 0.050, 0.050, 0.055, 0.055, 0.060, 0.060, 0.062, 0.062, 0.066, 0.066, 0.064, 0.064
    ]
    /// how heavy each is, in kilograms
    private static let heavy: [Float] = [11, 11, 10, 10, 5, 2.4, 2.4, 1.0, 1.0, 0.5, 0.5, 5, 5, 2.6, 2.6, 0.8, 0.8]
    /// two points stay between `least` and `most` metres apart
    private struct Tie { let a: Int, b: Int, least: Float, most: Float, firm: Float }

    /// cloth and skin on stone: more than the metal of a bike, so she stops before it does
    private static let rub: Float = 0.75
    /// a body gives back little of a blow
    private static let bounce: Float = 0.18
    private static let step: Float = 1 / 240, rounds = 6
    /// a limb whirls round the trunk at most this fast, in metres a second, and turns about itself at most so far in a picture, in radians
    private static let whirl: Float = 5.4, roll: Float = 0.12
    /// how fast fingertips and toes move round wrist and ankle, in metres a second
    private static let flick: Float = 1.8

    private(set) var p: [V3], v: [V3], t: Float = 0
    private let floor = FallGround()
    private let contacts = FallContacts()
    private var was = [V3](repeating: .zero, count: Joint.allCases.count)
    private var near: [Car] = []
    /// how fast the body as a whole may still rise: a wall or a bench stops it, but does not throw it up into the air
    private var rise: Float
    /// how fast it moves over the ground. What stands still, a wall or the fallen bike, never makes it faster; only a vehicle that drives into it does
    private var pace: Float, pushed = false, wall: City?
    private var ties: [Tie] = [], load: [Float], stopped: [Bool], clear: [Bool], touched: Float = -1, landed: Float = -1, still: Float = 0
    /// when the bike last bore some of the weight, whether she lies on top of it, and for how long she has hardly moved there
    private var borne: Float = -1, atop = false, perched: Float = 0
    private let light: [Float], first: Shot, start: [V3], size: Float, bike: Vehicle?
    /// how this one falls: which arm goes ahead, how far each leg is drawn up
    private let whim: [Float]
    /// the way each knee and elbow bends, carried along as the limb turns: left and right arm, left and right leg
    private var hinge: [V3] = [], frames: [simd_quatf] = [], previous: [simd_quatf] = []
    /// where the back of each foot and its toes point, seen from the foot's own frame
    private var soles: [(up: V3, ahead: V3)] = []
    /// the hardest blow of the last step, in metres a second, and whether the body has come to rest
    private(set) var blow: Float = 0, rests = false

    /// `shot` is how the body sat, `go` the speed it leaves with, `spin` how it turns about the hips, in radians a second
    init(_ shot: Shot, _ body: Body, _ go: V3, spin: V3, bike: Vehicle?) {
        let L = body.limbs!, S = max(body.node.simdScale.x, 0.1)
        first = shot
        size = S
        self.bike = bike
        whim = (0..<6).map { _ in RNG.dice.r(-1, 1) }
        var q = [V3](repeating: V3(0, 0, 0), count: J.allCases.count)
        func put(_ j: Joint, _ x: V3) { q[j.rawValue] = x }
        for (i, l) in L.legs.enumerated() {
            q[J.hipL.rawValue + i] = shot.joints[l.thigh]
            q[J.kneeL.rawValue + i] = shot.joints[l.calf]
            q[J.ankleL.rawValue + i] = shot.joints[l.foot]
            q[J.toesL.rawValue + i] = shot.joints[l.toe] + shot.q[l.foot].act(V3(0, -0.01, 0.072)) * S
        }
        for (i, a) in L.arms.enumerated() {
            q[J.shoulderL.rawValue + i] = shot.joints[a.upper]
            q[J.elbowL.rawValue + i] = shot.joints[a.fore]
            q[J.wristL.rawValue + i] = shot.joints[a.hand]
            q[J.fingersL.rawValue + i] = shot.joints[a.hand] + shot.q[a.hand].act(a.hf) * (0.115 * S)
        }
        put(.head, shot.joints[body.headAt] + shot.q[body.headAt].act(V3(0, 0.085, 0.015)) * S)
        p = q
        start = q
        light = Tumble.heavy.map { 1 / $0 }
        load = [Float](repeating: 0, count: q.count)
        stopped = [Bool](repeating: false, count: q.count)
        clear = [Bool](repeating: false, count: q.count)
        rise = max(go.y, 0) + 0.3
        pace = len(V2(go.x, go.z))
        let middle = (q[0] + q[1]) / 2
        v = q.map { go + simd_cross(spin, $0 - middle) }
        tie()
        hinge = bends(q, nil)
        frames = turns(q, hinge)
        previous = frames
        soles = L.legs.enumerated().map {
            let own = frames[13 + $0].inverse * shot.q[$1.foot]
            return (own.act(V3(0, 1, 0)), own.act(V3(sin($1.turn), 0, cos($1.turn))))
        }
    }

    var hip: V3 { (p[0] + p[1]) / 2 }
    private var chest: V3 { (p[2] + p[3]) / 2 }
    /// how fast the trunk moves
    var speed: V3 { (v[0] + v[1] + v[2] + v[3]) / 4 }
    /// x: to the left, y: from the hips to the shoulders, z: where the chest faces
    private func trunk(_ q: [V3], _ a: Int, _ b: Int) -> simd_float3x3 {
        let up = simd_normalize(q[2] + q[3] - q[0] - q[1])
        var x = q[a] - q[b]
        x -= up * simd_dot(x, up)
        x = simd_normalize(x)
        return simd_float3x3(x, up, simd_cross(x, up))
    }
    /// lying on the back rather than on the front
    var supine: Bool { trunk(p, 2, 3).columns.2.y > 0 }
    /// where the head points, seen from above
    var along: V2 {
        let d = chest - hip
        return V2(d.x, d.z)
    }

    // MARK: what holds the points together

    private func tie() {
        func far(_ a: Joint, _ b: Joint) -> Float { simd_distance(start[a.rawValue], start[b.rawValue]) }
        // whatever the saddle asked for is allowed
        func hold(_ a: Joint, _ b: Joint, _ least: Float, _ most: Float, _ firm: Float = 1) {
            let l = far(a, b)
            ties.append(Tie(a: a.rawValue, b: b.rawValue, least: min(least, l), most: max(most, l), firm: firm))
        }
        func bone(_ a: Joint, _ b: Joint) {
            let l = far(a, b)
            hold(a, b, l, l)
        }
        /// the third side of a triangle whose corner may open from `from` to `to` degrees
        func corner(_ a: Joint, _ m: Joint, _ b: Joint, _ from: Float, _ to: Float) {
            let x = far(a, m), y = far(m, b)
            func side(_ d: Float) -> Float { sqrt(x * x + y * y - 2 * x * y * cos(d / 57.2958)) }
            hold(a, b, side(from), side(to))
        }
        bone(.hipL, .hipR)
        bone(.shoulderL, .shoulderR)
        // the back turns and bends a little; the head nods
        for (a, b, k) in [
            (J.hipL, J.shoulderL, Float(0.05)), (.hipR, .shoulderR, 0.05), (.hipL, .shoulderR, 0.025), (.hipR, .shoulderL, 0.025)
        ] {
            let l = far(a, b)
            hold(a, b, l * (1 - k), l * (1 + k * 0.7))
        }
        for s in [J.shoulderL, .shoulderR] {
            let l = far(.head, s)
            hold(.head, s, l * 0.95, l * 1.06)
        }
        for h in [J.hipL, .hipR] { hold(.head, h, far(.hipL, .shoulderL) * 1.12, 9) }
        for (hip, knee, ankle, toes) in [(J.hipL, J.kneeL, J.ankleL, J.toesL), (.hipR, .kneeR, .ankleR, .toesR)] {
            bone(hip, knee)
            bone(knee, ankle)
            bone(ankle, toes)
            corner(hip, knee, ankle, 42, 176)
            corner(knee, ankle, toes, 78, 150)
        }
        for (top, elbow, wrist, tips) in [(J.shoulderL, J.elbowL, J.wristL, J.fingersL), (.shoulderR, .elbowR, .wristR, .fingersR)] {
            bone(top, elbow)
            bone(elbow, wrist)
            bone(wrist, tips)
            corner(top, elbow, wrist, 38, 174)
            corner(elbow, wrist, tips, 125, 180)
        }
        // limbs do not pass through each other or through the trunk
        hold(.kneeL, .kneeR, 0.15, 9)
        hold(.ankleL, .ankleR, 0.13, 9)
        hold(.kneeL, .ankleR, 0.13, 9)
        hold(.kneeR, .ankleL, 0.13, 9)
        hold(.wristL, .wristR, 0.12, 9)
        for k in [J.kneeL, .kneeR] {
            hold(.head, k, 0.30, 9)
            hold(.shoulderL, k, 0.24, 9)
            hold(.shoulderR, k, 0.24, 9)
        }
        for w in [J.wristL, .wristR, .fingersL, .fingersR] { hold(.head, w, 0.19, 9) }
    }

    private func pull(_ a: Int, _ b: Int, _ d: V3) {
        let w = light[a] + light[b]
        p[a] += d * (light[a] / w)
        p[b] -= d * (light[b] / w)
    }
    /// The four corners of the trunk as one stiff thing. What moves a limb against it moves it the other way, turning and all; otherwise a body would roll along by itself
    private struct Trunk { var middle: V3, mass: Float, eased: simd_float3x3 }
    private var core = Trunk(middle: V3(0, 0, 0), mass: 1, eased: matrix_identity_float3x3)
    private func weigh() {
        var c = V3(0, 0, 0), m: Float = 0
        for i in 0..<4 {
            c += p[i] * Tumble.heavy[i]
            m += Tumble.heavy[i]
        }
        c /= m
        var I = simd_float3x3(diagonal: V3(0.4, 0.4, 0.4))  // the flesh between the corners
        for i in 0..<4 {
            let d = p[i] - c, k = Tumble.heavy[i], q = simd_length_squared(d)
            for a in 0..<3 {
                I[a] -= d * (d[a] * k)
                I[a][a] += q * k
            }
        }
        core = Trunk(middle: c, mass: m, eased: I.inverse)
    }
    /// a push `J` (mass times way, or mass times speed) that a limb gives the trunk at the place `at`
    private func answer(_ J: V3, _ at: V3) -> (move: V3, turn: V3) { (J / core.mass, core.eased * simd_cross(at - core.middle, J)) }
    /// moves a limb's point by `d` against the trunk
    private func lever(_ i: Int, _ d: V3) {
        let l = simd_length(d)
        if l < 1e-6 { return }
        let n = d / l, arm = simd_cross(p[i] - core.middle, n), give = 1 / core.mass + simd_dot(arm, core.eased * arm),
            J = d / (light[i] + give), a = answer(-J, p[i]), c = core.middle
        for k in 0..<4 {
            let q = p[k]
            p[k] = q + a.move + simd_cross(a.turn, q - c)
        }
        p[i] += J * light[i]
    }
    /// moves the joint between `a` and `b` by `lack` along `n` against the two
    private func bow(_ k: Int, _ a: Int, _ b: Int, _ n: V3, _ lack: Float) {
        let u = clampf(simd_dot(p[k] - p[a], p[b] - p[a]) / max(simd_length_squared(p[b] - p[a]), 1e-4), 0, 1),
            J = lack / (light[k] + light[a] * (1 - u) * (1 - u) + light[b] * u * u)
        p[k] += n * (J * light[k])
        p[a] -= n * (J * light[a] * (1 - u))
        p[b] -= n * (J * light[b] * u)
    }
    private func hold() {
        for q in ties {
            let d = p[q.b] - p[q.a], l = max(simd_length(d), 1e-5), want = clampf(l, q.least, q.most)
            if l != want { pull(q.a, q.b, d * ((l - want) / l * q.firm)) }
        }
        if t < 0.05 { return }
        weigh()
        let H = trunk(p, 0, 1), C = trunk(p, 2, 3)
        for s in 0..<2 {
            knee(s, H)
            elbow(s, C)
        }
        nod(C)
    }
    /// a knee bends one way only, and a leg goes far forward but hardly back or across
    private func knee(_ s: Int, _ H: simd_float3x3) {
        let hip = J.hipL.rawValue + s, k = J.kneeL.rawValue + s, foot = J.ankleL.rawValue + s, side: Float = s == 0 ? 1 : -1
        let ahead = simd_cross(simd_normalize(p[foot] - p[hip]), H.columns.0), l = simd_length(ahead)
        if l > 0.3 {
            let n = ahead / l, bent = simd_dot(p[k] - p[hip], n)
            if bent < 0.012 { bow(k, hip, foot, n, 0.012 - bent) }
        }
        let thigh = p[k] - p[hip], long = simd_length(thigh), back = simd_dot(thigh, H.columns.2) / long,
            out = simd_dot(thigh, H.columns.0) * side / long
        if back < -0.38 { lever(k, H.columns.2 * ((-0.38 - back) * long * 0.5)) }
        if out < -0.20 { lever(k, H.columns.0 * (side * (-0.20 - out) * long * 0.5)) }
        if out > 0.80 { lever(k, H.columns.0 * (side * (0.80 - out) * long * 0.5)) }
    }
    /// an elbow bends the other way, stays outside the ribs and does not go far behind the back; hands stay outside the trunk
    private func elbow(_ s: Int, _ C: simd_float3x3) {
        let top = J.shoulderL.rawValue + s, e = J.elbowL.rawValue + s, hand = J.wristL.rawValue + s, side: Float = s == 0 ? 1 : -1
        let ahead = simd_cross(simd_normalize(p[hand] - p[top]), C.columns.0), l = simd_length(ahead)
        if l > 0.5 {
            let n = ahead / l, bent = simd_dot(p[e] - p[top], n)
            if bent > -0.008 { bow(e, top, hand, n, -0.008 - bent) }
        }
        let upper = p[e] - p[top], long = simd_length(upper), back = simd_dot(upper, C.columns.2) / long,
            out = simd_dot(upper, C.columns.0) * side / long
        if back < -0.55 { lever(e, C.columns.2 * ((-0.55 - back) * long * 0.5)) }
        if out < -0.30 { lever(e, C.columns.0 * (side * (-0.30 - out) * long * 0.5)) }
        let base = hip, tall = simd_length(chest - base)
        for i in [e, hand, J.fingersL.rawValue + s] {
            let q = p[i] - base, y = simd_dot(q, C.columns.1)
            if y < -0.12 || y > tall + 0.06 { continue }
            let x = simd_dot(q, C.columns.0), z = simd_dot(q, C.columns.2), r = V2(x / 0.215, z / 0.165), m = simd_length(r)
            if m < 1 { lever(i, (C.columns.0 * x + C.columns.2 * z) * ((1 / max(m, 0.2) - 1) * 0.6 * smooth(0.05, 0.35, t))) }
        }
    }
    /// the chin reaches the chest, the neck goes back only a little
    private func nod(_ C: simd_float3x3) {
        let h = J.head.rawValue, d = simd_dot(p[h] - chest, C.columns.2), want = clampf(d, -0.06, 0.18),
            aside = simd_dot(p[h] - chest, C.columns.0), most = clampf(aside, -0.11, 0.11)
        lever(h, (C.columns.2 * (want - d) + C.columns.0 * (most - aside)) * 0.7)
    }

    // MARK: what the body does by itself

    /// In the air the arms go out ahead of the chest and the knees stay drawn up as in the saddle: legs that swung down would turn the trunk upright again. Once she has struck something the legs give way, and at the end everything is loose
    private func brace(_ h: Float) {
        weigh()
        let H = trunk(p, 0, 1), C = trunk(p, 2, 3), slow = smooth(0.4, 2.5, simd_length(speed)), air = touched < 0,
            firm: Float = (air ? 130 : 26 + 34 * slow) * smooth(0, 0.12, t) * (air ? 1 : max(slow, 0.12))
        // `from` is a corner of the trunk
        func want(_ i: Int, _ from: Int, _ d: V3, _ F: simd_float3x3, _ k: Float = 1) {
            let to = p[from] + F * (d * size), a = (to - p[i]) * firm * k - (v[i] - v[from]) * (firm * k).squareRoot() * 0.9
            v[i] += a * h
            let b = answer(a * (-h * Tumble.heavy[i]), p[i]), c = core.middle
            for j in 0..<4 { v[j] += b.move + simd_cross(b.turn, p[j] - c) }
        }
        // straight legs would carry her for a third of a second, on her feet at the speed of a car: from the moment a foot or anything else strikes the ground the knees fold
        let since = min(touched < 0 ? 9 : t - touched, landed < 0 ? 9 : t - landed), down = since < 9,
            fold = down ? 60 * (1 - smooth(0.4, 0.8, since)) / max(firm, 1) : 0
        for s in 0..<2 {
            let x: Float = s == 0 ? 1 : -1, w = whim[s], u = whim[2 + s]
            want(J.elbowL.rawValue + s, 2 + s, air ? V3(x * 0.14, -0.04 + 0.07 * w, 0.21) : V3(x * 0.19, -0.14 + 0.08 * w, 0.08), C)
            want(
                J.wristL.rawValue + s, 2 + s, air ? V3(x * 0.20, 0.04 + 0.12 * w, 0.44) : V3(x * (0.24 + 0.06 * w), 0.02 + 0.10 * w, 0.20),
                C)
            want(
                J.kneeL.rawValue + s, s,
                !down ? V3(x * 0.14, -0.20 + 0.10 * u, 0.33 + 0.05 * u) : V3(x * 0.14, -0.20 + 0.08 * u, 0.33 + 0.05 * u), H, max(0.7, fold)
            )
            want(
                J.ankleL.rawValue + s, s,
                !down ? V3(x * 0.16, -0.55 + 0.08 * u, 0.10 + 0.10 * u) : V3(x * 0.16, -0.42 + 0.12 * u, 0.02 + 0.10 * u), H, max(0.5, fold)
            )
        }
    }

    // MARK: what it strikes

    /// The ground carries from below; a kerb that a sliding body meets from the side stops it
    private func ground(_ i: Int, _ was: V3, _ r: Float) {
        if simd_length(speed) < 4 && kerb(i, was, r) {
            p[i].x = was.x
            p[i].z = was.z
        }
        let high = floor.high(V2(p[i].x, p[i].z)), deep = high + r - p[i].y
        if deep <= 0 { return }
        p[i].y += deep
        load[i] += deep
    }
    /// whether the way from `was` leads into the face of a step
    private func kerb(_ i: Int, _ was: V3, _ r: Float) -> Bool {
        let go = V2(p[i].x - was.x, p[i].z - was.z), l = len(go)
        if l < 1e-6 { return false }
        let high = floor.high(V2(p[i].x, p[i].z) + go * (r * 0.9 / l))
        return high > p[i].y - r + 0.06 && floor.high(V2(was.x, was.z)) < high - 0.05
    }
    // a front is smoother than the road
    private func shift(_ i: Int, _ d: V2) {
        p[i].x += d.x
        p[i].z += d.y
        let n = len(d)
        if n > 1e-6 {
            load[i] += n * 0.4
            stopped[i] = true
        }
    }
    /// other vehicles: over the top of a low one, off the side of the rest
    private struct Car {
        let p: V2, f: V2, room: V2, outline: Chassis.Outline
        let y: Float, top: Float, speed: Float
        init(_ v: Vehicle) {
            p = v.pos
            f = v.fwd
            room = Chassis.Outline.room(v.c)
            outline = Chassis.Outline.now(v.c)
            y = v.y
            top = v.top
            speed = v.speed
        }
        func out(_ at: V2, _ r: Float) -> V2? {
            let d = at - p, side = perp(f), x = simd_dot(d, side), z = simd_dot(d, f)
            if abs(x) > room.x + r || abs(z) > room.y + r { return nil }
            guard let shift = outline.out(V2(x, z), r) else { return nil }
            return side * shift.x + f * shift.y
        }
    }
    private func vehicle(_ o: Car, _ i: Int, _ was: V3, _ r: Float) {
        if p[i].y - r > o.top || p[i].y < o.y - 1 { return }
        guard let d = o.out(V2(p[i].x, p[i].z), r) else { return }
        if was.y - r > o.top - 0.12 {
            let up = o.top + r - p[i].y
            p[i].y += up
            load[i] += up
        } else {
            shift(i, d)
        }
        if o.speed > 1 || o.speed < -1 { pushed = true }
    }
    /// the bike under or beside her, as three thick rods. What lies inside at the start is let out softly
    private static let rods: [(V3, V3, Float)] = [
        (V3(0, 0.50, -0.70), V3(0, 0.62, -0.10), 0.17), (V3(0, 0.28, -0.60), V3(0, 0.28, 0.50), 0.18),
        (V3(0, 0.35, 0.60), V3(0, 1.00, 0.36), 0.12)
    ]
    private func machine(_ M: simd_float4x4, _ i: Int, _ r: Float) {
        if perched > 0.3 && i > J.head.rawValue { return }
        var inside = false  // an arm or a leg on the far side would hold her there for good
        for (a, b, thick) in Tumble.rods {
            let A4 = M * V4(a, 1), B4 = M * V4(b, 1), A = V3(A4.x, A4.y, A4.z), B = V3(B4.x, B4.y, B4.z),
                u = clampf(simd_dot(p[i] - A, B - A) / simd_length_squared(B - A), 0, 1), d = p[i] - A - (B - A) * u,
                l = max(simd_length(d), 1e-4), deep = thick + r - l
            if deep <= 0 { continue }
            inside = true
            if d.y > 0 { borne = t }
            if clear[i] {
                p[i] += d / l * deep
                load[i] += deep * 0.5
            } else if t > 0.25 {
                p[i] += d / l * min(deep, 1.6 * Tumble.step)
            }
        }
        if !inside && t > 0.05 { clear[i] = true }
    }

    /// one step of time. `near`: the vehicles around
    func step(_ dt: Float, _ g: Game) {
        step(dt, city: g.city, vehicles: g.vehicles)
    }

    func step(_ dt: Float, city: City, vehicles: [Vehicle]) {
        if dt < 1e-3 || rests { return }
        let n = max(1, Int((dt / Tumble.step).rounded(.up))), h = dt / Float(n), at = V2(hip.x, hip.z)
        floor.prepare(at)
        contacts.prepare(at)
        near.removeAll(keepingCapacity: true)
        for o in vehicles where o !== bike && dist(o.pos, at) < o.hl + 2.5 { near.append(Car(o)) }
        let frame = bike?.shell.place, foot = floor.high(at)
        blow = 0
        for _ in 0..<n {
            t += h
            brace(h)
            pushed = false
            for i in p.indices {
                was[i] = p[i]
                v[i].y -= 9.81 * h
                p[i] += v[i] * h
                load[i] = 0
                stopped[i] = false
            }
            for k in 0..<Tumble.rounds {
                hold()
                for i in p.indices {
                    let r = radius(i)
                    if let M = frame { machine(M, i, r) }
                    for o in near { vehicle(o, i, was[i], r) }
                    if k % 2 == 1 { walls(city, i, was[i], r, foot) }
                    ground(i, was[i], r)
                }
            }
            rein(was, h)
            feet()
            // A hand stopped by a wall cannot come along with the hips.
            for i in p.indices where stopped[i] { walls(city, i, was[i], radius(i), foot) }
            for i in p.indices {
                ground(i, was[i], radius(i))
                let old = v[i]
                v[i] = (p[i] - was[i]) / h
                if load[i] > 0 { slide(i, old, h) }
            }
            atop = borne >= 0 && t - borne < 0.1 && hip.y - foot > Tumble.lying && t < 4
            if let M = frame, atop { leave(M, h) }
            calm(h)
            settle(h)
        }
        // a knee that has swung aside has turned the foot with it
        hinge = bends(p, hinge)
        feet()
        previous = turns(p, hinge)
    }
    /// both feet out of the ground. Twice, because toes that are lifted press the heel down, and the other way round
    private func feet() { for _ in 0..<2 { for i in J.ankleL.rawValue..<p.count { ground(i, p[i], radius(i)) } } }
    /// no limb runs ahead of the trunk faster than a limb can, and shoulders and hips whirl round each other no faster
    private func rein(_ was: [V3], _ h: Float) {
        var go = V3(0, 0, 0)
        for i in 0..<4 { go += (p[i] - was[i]) / 4 }
        for i in p.indices {
            let d = p[i] - was[i] - go, l = simd_length(d), most = Tumble.whirl * h * (i < 4 ? 0.5 : 1)
            if l > most { p[i] = was[i] + go + d * (most / l) }
        }
        // Measure reach from the pelvis too. In a roll the hips and the shoulders travel in opposite directions.
        let base = hip - (was[0] + was[1]) / 2, reach = mix(6, 3.35, smooth(0.04, 0.12, t)) * h
        for i in 2..<p.count {
            let d = p[i] - was[i] - base, l = simd_length(d)
            if l > reach { p[i] = was[i] + base + d * (reach / l) }
        }
        // a hand does not flick round the wrist, nor a foot round the ankle
        for (a, b) in [(J.wristL, J.fingersL), (.wristR, .fingersR), (.ankleL, .toesL), (.ankleR, .toesR)] {
            let i = b.rawValue, base = p[a.rawValue] - was[a.rawValue], d = p[i] - was[i] - base, l = simd_length(d),
                most = Tumble.flick * h
            if l > most { p[i] = was[i] + base + d * (most / l) }
        }
    }
    /// how far the skin around a point keeps it from what it touches
    /// how far below a point the body reaches: for a foot that depends on how it is held
    private func radius(_ i: Int) -> Float {
        let heel = i == J.ankleL.rawValue || i == J.ankleR.rawValue, toes = i == J.toesL.rawValue || i == J.toesR.rawValue
        if !heel && !toes { return Tumble.thick[i] }
        return max(Tumble.thick[i], shoe(heel ? i - J.ankleL.rawValue : i - J.toesL.rawValue, heel: heel))
    }
    /// The lowest edge of a shoe below the ankle or the toes, in metres. The sole lies 12.7 cm under the ankle and 6.4 cm under the toes, reaches 6 cm behind the one and 5 cm beyond the other and is 9 cm wide; 6 mm are for a shoe that bends
    private func shoe(_ s: Int, heel: Bool) -> Float {
        let line = p[J.toesL.rawValue + s] - p[J.ankleL.rawValue + s]
        if simd_length_squared(line) < 1e-6 { return 0 }
        let old = previous[13 + s], foot = simd_quatf(from: old.act(V3(1, 0, 0)), to: simd_normalize(line)) * old,
            up = foot.act(soles[s].up), front = foot.act(soles[s].ahead), side = abs(simd_cross(up, front).y), sole = up.y, ahead = front.y
        return (heel ? 0.127 : 0.064) * sole + (heel ? 0.060 * max(ahead, 0) : 0.050 * max(-ahead, 0)) + 0.045 * side + 0.006
    }
    /// nobody goes through a front, a wall or a post; whoever flies high enough goes over a bench or lands on it
    private func walls(_ city: City, _ i: Int, _ was: V3, _ r: Float, _ foot: Float) {
        let q = V2(p[i].x, p[i].z), over = was.y - r - foot + 0.10
        if let w = contacts.resolve(city, q, r, foot, over) {
            wall = city
            shift(i, w.0 - q)
        }
        if over > City.seat, p[i].y - r < foot + City.seat, let top = city.low(q, 0) {
            let up = foot + top + r - p[i].y
            if up > 0 {
                p[i].y += up
                load[i] += up
            }
        }
    }
    /// While a wrist is catching up to a blow the fingers can still be ahead of it. Take the blow through the whole body.
    func stop(_ rig: Rig, _ L: Limbs, _ m: simd_float4x4, _ Q: simd_quatf) {
        guard let wall else { return }
        var move = V2.zero
        func clear(_ i: Int, _ radius: Float) {
            let p = m * V4(rig.spot(i), 1), q = V2(p.x, p.z) + move
            if let w = contacts.resolve(wall, q, radius, m.columns.3.y, p.y - m.columns.3.y) { move += w.0 - q }
        }
        // In a corner the second hand can push the first one back through the wall.
        for _ in 0..<2 {
            let before = move
            for a in L.arms {
                clear(a.hand, 0.035)
                for f in a.fingers { for i in f { clear(i, i == f.last ? 0.035 : 0.012) } }
            }
            clear(0, 0.115)
            clear(rig.chest, 0.095)
            clear(rig.head, 0.15)
            if move == before { break }
        }
        if move != .zero { rig.slide(Q.inverse.act(v3(move, 0)) / size) }
    }
    /// what presses also rubs; a hard blow gives a little back
    private func slide(_ i: Int, _ old: V3, _ h: Float) {
        let press = load[i] / h, flat = V3(v[i].x, 0, v[i].z), l = simd_length(flat)
        if l > 1e-4 { v[i] -= flat * min(1, Tumble.rub * press / l) }
        if t > 0.08 { if i < J.ankleL.rawValue { if touched < 0 { touched = t } } else if landed < 0 { landed = t } }
        // off the wall again, so that nobody stands leaning against it
        let hit = simd_length(old - v[i])
        if hit > 2 && clear[i] {
            blow = max(blow, hit)
            if stopped[i] {
                let back = V3(v[i].x - old.x, 0, v[i].z - old.z), l = simd_length(back)
                if l > 2 { v[i] += back * (min(l * Tumble.bounce, 2.4) / l) }
            }
            if old.y < -1.5 && v[i].y < 0.4 { v[i].y -= old.y * Tumble.bounce }
        }
        v[i].y = min(v[i].y, max(2.2, old.y))
    }  // nothing on the road throws a body up like a ball
    /// Flesh and joints take up what the limbs do against the body as a whole, so nothing whirls or trembles for long
    private func calm(_ h: Float) {
        var c = V3(0, 0, 0), u = c, m: Float = 0
        for i in p.indices {
            c += p[i] * Tumble.heavy[i]
            u += v[i] * Tumble.heavy[i]
            m += Tumble.heavy[i]
        }
        c /= m
        u /= m
        var I = simd_float3x3(diagonal: V3(0.05, 0.05, 0.05)), L = V3(0, 0, 0)
        for i in p.indices {
            let d = p[i] - c, k = Tumble.heavy[i]
            L += simd_cross(d, v[i] - u) * k
            for a in 0..<3 {
                I[a] -= d * (d[a] * k)
                I[a][a] += simd_length_squared(d) * k
            }
        }
        rise = max(rise - 9.81 * h, 0.3)
        if u.y > rise {
            let less = u.y - rise
            u.y = rise
            for i in v.indices { v[i].y -= less }
        }
        let flat = V2(u.x, u.z), s = len(flat), most = max(pace, 1.6)
        if s > most && !pushed {
            let less = flat * (1 - most / s)
            u.x -= less.x
            u.z -= less.y
            for i in v.indices {
                v[i].x -= less.x
                v[i].z -= less.y
            }
            pace = most
        } else {
            pace = s
        }
        let w = I.inverse * L, k = (touched < 0 ? 3 : 7) * h
        for i in p.indices { v[i] += (u + simd_cross(w, p[i] - c) - v[i]) * k }
    }
    /// Nobody comes to rest on top of the bike: whoever has almost stopped there slides off, with more and more of a push of the arms, over the wheels rather than over the bars where a leg would hang
    private func leave(_ M: simd_float4x4, _ h: Float) {
        if touched < 0 || simd_length(speed) > 2 { return }
        perched += h
        let off = V2(hip.x - M.columns.3.x, hip.z - M.columns.3.z), way: V2
        // on its side: from the wheels to the bars it is about a metre
        if abs(M.columns.1.y) < 0.6 {
            let wheels = V2(0, 0) - norm(V2(M.columns.1.x, M.columns.1.z))
            way = simd_dot(off, wheels) < -0.7 ? V2(0, 0) - wheels : wheels
        } else {
            let side = norm(V2(M.columns.0.x, M.columns.0.z))
            way = simd_dot(off, side) < 0 ? V2(0, 0) - side : side
        }  // it still stands
        let now = simd_dot(V2(speed.x, speed.z), way), push = clampf((0.9 - now) * 40, 0, min(6 + perched * 24, 34)) * h
        for i in v.indices {
            v[i].x += way.x * push
            v[i].z += way.y * push
        }
    }
    /// hips higher than this above the ground lie on something
    private static let lying: Float = 0.26
    /// legs that still lean up a wall, and hips that still lie on the bike, come down first
    private var quiet: Bool {
        let h = hip.y + 0.15
        return p[J.ankleL.rawValue].y < h && p[J.ankleR.rawValue].y < h && !atop || t > 4
    }
    private func settle(_ h: Float) {
        let s = simd_length(speed), low = touched >= 0 && s < 1.5 && !atop
        if low {
            let k = 1 - (1.5 - s) * 5 * h
            for i in v.indices { v[i] *= k }
        }
        still = low && s < 0.22 && quiet ? still + h : 0
        if still > 0.30 || t > 7 { rests = true }
    }

    // MARK: the skeleton over the points

    /// the axis each knee and elbow turns about; a straight limb keeps the one it had
    private func bends(_ q: [V3], _ last: [V3]?) -> [V3] {
        let H = trunk(q, 0, 1).columns.0, C = trunk(q, 2, 3).columns.0
        return (0..<4).map { k in
            let s = k % 2, arm = k < 2, a = arm ? 2 + s : s, b = (arm ? J.elbowL : J.kneeL).rawValue + s,
                c = (arm ? J.wristL : J.ankleL).rawValue + s, d = simd_normalize(q[b] - q[a]), e = simd_normalize(q[c] - q[b])
            func across(_ x: V3) -> V3 {
                let y = x - d * simd_dot(x, d), l = simd_length(y)
                return l > 1e-3 ? y / l : simd_normalize(simd_cross(d, V3(d.y, d.z, d.x)))
            }
            let x = arm ? simd_cross(e, d) : simd_cross(d, e), sure = smooth(0.18, 0.55, simd_length(x)),
                was = across(last?[k] ?? (arm ? C : H))
            if simd_length(x) < 0.02 { return was }
            let to = simd_normalize(x)
            if last == nil { return across(was + to * 9) }
            let angle = atan2(simd_dot(simd_cross(was, to), d), simd_dot(was, to))
            return simd_quatf(angle: clampf(angle * sure * 0.35, -Tumble.roll, Tumble.roll), axis: d).act(was)
        }
    }
    /// Carry the previous cross axis along the bone. Where a foot or hand points along the hinge, its projection can reverse in a single picture.
    private func limb(_ line: V3, _ axis: V3, _ i: Int) -> simd_quatf {
        let d = simd_normalize(line), across = axis - d * simd_dot(axis, d), l = simd_length(across)
        guard !previous.isEmpty else { return Limbs.basis(d, l > 0.01 ? axis : (abs(d.y) < 0.8 ? V3(0, 1, 0) : V3(1, 0, 0))) }
        let q = previous[i], carry = simd_normalize(simd_quatf(from: q.act(V3(1, 0, 0)), to: d) * q)
        if l < 0.12 { return carry }
        let was = carry.act(V3(0, 1, 0)), angle = atan2(simd_dot(simd_cross(was, across), d), simd_dot(was, across))
        return simd_quatf(angle: clampf(angle * smooth(0.12, 0.45, l), -Tumble.roll, Tumble.roll), axis: d) * carry
    }
    /// how every part is turned: hips, chest, head, upper arms, forearms, hands, thighs, shins, feet
    private func turns(_ q: [V3], _ hinge: [V3]) -> [simd_quatf] {
        let H = trunk(q, 0, 1), C = trunk(q, 2, 3), base = (q[2] + q[3]) / 2
        var o = [simd_quatf(H), simd_quatf(C), Limbs.basis(q[4] - base, C.columns.0)]
        for (a, b) in [(J.shoulderL, J.elbowL), (.elbowL, .wristL), (.wristL, .fingersL)] {
            for s in 0..<2 { o.append(limb(q[b.rawValue + s] - q[a.rawValue + s], hinge[s], o.count)) }
        }
        for (a, b) in [(J.hipL, J.kneeL), (.kneeL, .ankleL), (.ankleL, .toesL)] {
            for s in 0..<2 { o.append(limb(q[b.rawValue + s] - q[a.rawValue + s], hinge[2 + s], o.count)) }
        }
        return o
    }

    /// Which part every bone belongs to: 0 hips ... 14 right foot, and how far the bones of the back go with the chest
    private static func parts(_ rig: Rig, _ L: Limbs, _ head: Int) -> [(part: Int, chest: Float, point: Int?)] {
        var o = [(part: Int, chest: Float, point: Int?)](repeating: (0, 0, nil), count: rig.globals.count),
            own: [Int: (Int, Float, Int?)] = [head: (2, 1, nil)]
        for (n, k) in [("Spine", Float(0.25)), ("Spine1", 0.60), ("Spine2", 1), ("Neck", 1)] {
            if let i = rig.index("Bip01 " + n) { own[i] = (k == 1 ? 1 : 0, k, nil) }
        }
        for (s, a) in L.arms.enumerated() {
            own[a.clav] = (1, 1, nil)
            own[a.upper] = (3 + s, 1, J.shoulderL.rawValue + s)
            own[a.fore] = (5 + s, 1, J.elbowL.rawValue + s)
            own[a.hand] = (7 + s, 1, J.wristL.rawValue + s)
        }
        for (s, l) in L.legs.enumerated() {
            own[l.thigh] = (9 + s, 0, s)
            own[l.calf] = (11 + s, 0, J.kneeL.rawValue + s)
            own[l.foot] = (13 + s, 0, J.ankleL.rawValue + s)
        }
        for i in o.indices {
            if let q = own[i] {
                o[i] = q
            } else if rig.parent[i] >= 0 {
                let up = o[rig.parent[i]]
                o[i] = (up.part, up.chest, nil)
            }
        }
        return o
    }
    private var belongs: [(part: Int, chest: Float, point: Int?)] = []

    /// lays the bones over the points. The first picture is exactly the pose it began with
    func lay(_ rig: Rig, _ L: Limbs, _ head: Int, _ Q: simd_quatf, _ at: V3) {
        if belongs.isEmpty { belongs = Tumble.parts(rig, L, head) }
        let now = previous, R = now.indices.map { simd_normalize(now[$0] * frames[$0].inverse) }, iQ = Q.inverse,
            hip0 = (start[0] + start[1]) / 2, chest0 = (start[2] + start[3]) / 2
        var spot = [V3](repeating: V3(0, 0, 0), count: belongs.count), turn = [simd_quatf](repeating: R[0], count: belongs.count)
        for i in belongs.indices {
            let b = belongs[i], j = first.joints[i], up = rig.parent[i], trunk = b.part < 2
            turn[i] = b.part == 0 && b.chest > 0 ? simd_slerp(R[0], R[1], b.chest) : R[b.part]
            if let k = b.point {
                spot[i] = p[k]
            } else if i == head {
                spot[i] = p[4] + turn[i].act(j - start[4])
            } else if trunk {
                spot[i] = mix3(hip + R[0].act(j - hip0), chest + R[1].act(j - chest0), b.chest)
            } else {
                spot[i] = spot[up] + turn[up].act(j - first.joints[up])
            }
            rig.set(i, simd_normalize(iQ * turn[i] * first.q[i]), iQ.act(spot[i] - at) / size)
        }
    }
}

/// Two turns that are half a circle apart can be joined either way round. This remembers for every bone which way was chosen, so that it does not change its mind on the way
final class Path {
    private var way: [Int: simd_quatf] = [:], side: [Int: V3] = [:], feet: [Int: (long: Float, turn: simd_quatf)] = [:]
    /// whether both legs are where they should be: until then nothing else may take them over
    var arrived = false
    /// a leg that is late hurries
    var haste: Float = 1
    /// how each bone of an arm or a leg was turned in the last picture, lifted out of the ground where it had to be
    var turned: [Int: simd_quatf] = [:]
    /// how far a foot is from the hip and how it is turned. Where it should be may leap as it finds its place on the ground; the foot itself follows, at most 2 cm and 0.16 rad in a picture
    func foot(_ k: Int, _ long: Float, _ turn: simd_quatf) -> (long: Float, turn: simd_quatf) {
        guard let old = feet[k] else {
            feet[k] = (long, turn)
            return (long, turn)
        }
        var d = old.turn.inverse * turn
        if d.real < 0 { d = simd_quatf(vector: -d.vector) }
        let l = simd_length(d.imag), angle = 2 * atan2(l, d.real)
        let o = (
            long: old.long + clampf(long - old.long, -0.02 * haste, 0.02 * haste),
            turn: angle < 0.16 * haste ? turn : simd_normalize(old.turn * simd_quatf(angle: 0.16 * haste, axis: d.imag / l))
        )
        if angle >= 0.16 * haste || abs(long - old.long) > 0.02 * haste { arrived = false }
        feet[k] = o
        return o
    }
    /// Where a leg points: a foot that passes close by the hip must not whirl it round, and a leg on its way round goes over the ground, not through the air
    func leg(_ k: Int, _ to: V3) -> V3 {
        guard let old = side[-1 - k] else {
            side[-1 - k] = to
            return to
        }
        let c = simd_cross(old, to), l = simd_length(c), near = l < 1e-5 || atan2(l, simd_dot(old, to)) < 0.12 * haste
        if near {
            side[-1 - k] = to
            return to
        }
        var o = simd_quatf(angle: 0.12 * haste, axis: c / l).act(old)
        let top = max(old.y, to.y), flat = len(V2(o.x, o.z))
        if o.y > top && flat > 0.05 {
            let wide = max(1 - top * top, 0).squareRoot() / flat
            o = V3(o.x * wide, top, o.z * wide)
        }
        arrived = false
        side[-1 - k] = o
        return o
    }
    /// The side a knee points to, at a right angle to the leg `d`: it turns at most 0.14 rad in a picture, and over the top or the side, never down through the ground
    func knee(_ k: Int, _ to: V3, _ d: V3) -> V3 {
        guard let old = side[k] else {
            side[k] = to
            return to
        }
        var up = V3(0, 1, 0) - d * d.y
        let l = simd_length(up)
        up = l > 0.2 ? up / l : to
        // almost straight down is reached from either side
        func turn(_ x: V3) -> Float { atan2(simd_dot(simd_cross(up, x), d), simd_dot(up, x)) }
        let a = turn(old)
        var b = turn(to)
        if a * b < 0 && abs(b) > 2.6 { b += b < 0 ? 2 * .pi : -2 * .pi }
        let step = clampf(b - a, -0.14 * haste, 0.14 * haste), o = simd_quatf(angle: a + step, axis: d).act(up)
        if step != b - a { arrived = false }
        side[k] = o
        return o
    }
    func between(_ i: Int, _ a: simd_quatf, _ b: simd_quatf, _ share: Float) -> simd_quatf {
        var d = a.inverse * b
        if let w = way[i] {
            if simd_dot(w, d) < 0 { d = simd_quatf(vector: -d.vector) }
        } else if d.real < 0 {
            d = simd_quatf(vector: -d.vector)
        }
        way[i] = d
        let l = simd_length(d.imag)
        return l < 1e-5 ? a : a * simd_quatf(angle: 2 * atan2(l, d.real) * share, axis: d.imag / l)
    }
}

extension Rig {
    /// Nothing whirls an arm or a leg about: each bone turns only so far in a picture, whatever the ground or the way asks for. Then the way is not over yet. `from`: how the bones were turned at the start
    func steady(_ path: Path, _ L: Limbs, from: (Int) -> simd_quatf) {
        func slow(_ chain: [(bone: Int, most: Float)], _ hangs: [Int]) {
            let old = chain.map { (turn: turn($0.bone), spot: spot($0.bone)) }, tail = hangs.map { (turn: turn($0), spot: spot($0)) }
            var at = old[0].spot
            for (i, link) in chain.enumerated() {
                let was = path.turned[link.bone] ?? from(link.bone)
                var d = was.inverse * old[i].turn
                if d.real < 0 { d = simd_quatf(vector: -d.vector) }
                let l = simd_length(d.imag), angle = 2 * atan2(l, d.real), late = angle > link.most,
                    now = late ? simd_normalize(was * simd_quatf(angle: link.most, axis: d.imag / l)) : old[i].turn
                if late { path.arrived = false }
                set(link.bone, now, at)
                let change = now * old[i].turn.inverse
                if i + 1 < chain.count {
                    at += change.act(old[i + 1].spot - old[i].spot)
                } else {
                    for (h, o) in zip(hangs, tail) { set(h, simd_normalize(change * o.turn), at + change.act(o.spot - old[i].spot)) }
                }
            }
        }
        for a in L.arms { slow([(a.upper, 0.13), (a.fore, 0.18), (a.hand, 0.22)], a.fingers.flatMap { $0 }) }
        for l in L.legs { slow([(l.thigh, 0.12), (l.calf, 0.16), (l.foot, 0.20)], [l.toe]) }
    }
    func limbs(_ L: Limbs) -> [Int: simd_quatf] {
        var q: [Int: simd_quatf] = [:]
        for b in L.arms.flatMap({ [$0.upper, $0.fore, $0.hand] }) + L.legs.flatMap({ [$0.thigh, $0.calf, $0.foot] }) { q[b] = turn(b) }
        return q
    }
    /// Both legs on the straight way from where they lie to where they should: the foot leads, the knee follows. `knees` and `ends`: where they should be, `e`: how far they are, `size`: how tall this body is
    func draw(
        _ c: Change, _ path: Path, _ L: Limbs, _ was: [simd_quatf], _ knees: [V3], _ ends: [(V3, simd_quatf, simd_quatf)], _ e: Float,
        _ size: Float, _ own: (V3) -> V3
    ) {
        path.arrived = true
        path.haste = 1 + 2 * max(0, c.t - c.dur)
        for (k, l) in L.legs.enumerated() {
            let S = spot(l.thigh), F = mix3(own(c.from.feet[k]), ends[k].0, e), most = (l.a + l.b) * 0.998
            let (D, q) = path.foot(k, clampf(simd_length(F - S), 0.2, most), path.between(-1 - k, was[l.foot], ends[k].1, e))
            var d = path.leg(k, simd_normalize(F - S))
            // where the straight way leads past the hip the leg would swing up: no foot goes higher than it was or will be
            let ceiling = max(own(c.from.feet[k]).y, ends[k].0.y, S.y + 0.05), high = clampf((ceiling - S.y) / D, -1, 1),
                flat = len(V2(d.x, d.z))
            if d.y > high && flat > 0.02 {
                let wide = (1 - high * high).squareRoot() / flat
                d = V3(d.x * wide, high, d.z * wide)
            }
            let P = S + d * D
            let hint = mix3(own(c.from.joints[l.calf]), knees[k], e) - S
            var out = hint - d * simd_dot(hint, d)
            out = simd_length(out) > 1e-3 ? simd_normalize(out) : simd_normalize(simd_cross(turn(l.thigh).act(V3(1, 0, 0)), d))
            let cosine = clampf((l.a * l.a + D * D - l.b * l.b) / (2 * l.a * D), -1, 1), bow = l.a * (1 - cosine * cosine).squareRoot(),
                base = S + d * (l.a * cosine)
            // where it would dip into the ground the knee is turned aside just as far as it takes, or the hips would have to rise for it
            let across = simd_cross(d, out), reach = bow * len(V2(out.y, across.y)), top = atan2(across.y, out.y),
                low = min(0.050 / size, knees[k].y - 0.002), need = reach > 1e-4 ? (low - base.y) / reach : -1
            if need > cos(top) { out = simd_quatf(angle: top - (top < 0 ? -1 : 1) * acos(min(need, 1)), axis: d).act(out) }
            out = path.knee(k, out, d)
            let K = base + out * bow
            set(l.thigh, Limbs.basis(K - S, out) * l.iu, S)
            set(l.calf, Limbs.basis(P - K, out) * l.ic, K)
            set(l.foot, q, P)
            set(l.toe, q * path.between(-3 - k, was[l.foot].inverse * was[l.toe], ends[k].2, e), P + q.act(pivot[l.toe] - pivot[l.foot]))
        }
    }
}

extension Body {
    var headAt: Int { headBone }
    /// on the way from where the fall left it into the lying pose: getting up waits until the legs are there
    var lays: Bool { turnTo?.path != nil }
    /// the body while it is thrown: clothes and hair hang from it as always, the hands let go of the bars
    func tumble(_ t: Tumble, _ base: Node, _ dt: Float) {
        guard let L = limbs else { return }
        let S = max(node.simdScale.x, 0.1)
        node.soles = nil
        rig.extra.removeAll(keepingCapacity: true)
        rig.bent = false
        rig.pose(dt)
        face?.rest(rig)
        rig.solve()
        t.lay(rig, L, headBone, base.simdOrientation, base.simdPosition)
        if let face, simd_distance_squared(base.simdPosition, Visage.eye) < Visage.far * Visage.far {
            face.update(rig, look: nil, talk: false, listen: false, walking: false, still: 0, dt, event: .pain)
            rig.solveFace()
        }
        for k in 0..<2 { L.close(rig, k, .loose, smooth(0, 0.25, t.t)) }
        if recovery == nil { recovery = Recovery(rig, L) }
        if let r = recovery {
            _ = r.follow(rig, base.simdOrientation, S, down: true, dt)
            t.stop(rig, L, node.place, base.simdOrientation)
            contact(base, dt, flying: true)
        }
        if dt > 0, let w = swing {
            w.seat = nil
            w.run(rig, at: base, scale: S, dt, far: simd_distance(base.simdPosition, Visage.eye))
        }
        cling()
        follow()
    }
}

extension Game {
    /// How somebody leaves a machine. `before`: how fast it went when it struck; `out`: which way the thing it struck faces, zero if nothing did; `tips`: how fast it falls to the left
    func launch(_ b: Body, _ v: Vehicle, _ before: V2, out: V2, tips: Float, up: Float) -> Tumble {
        let f = v.fwd, s = perp(f), fast = len(before), left = V3(-s.x, 0, -s.y), ahead = V3(f.x, 0, f.y)
        // head-on the hips and thighs are caught by the bars and the leg shield while the shoulders go on: over the bars. The faster, the further round. Over a kerb the bike goes on, and holds nobody back
        let head = max(0, -simd_dot(f, out)), caught = up > 0 ? 0 : head * max(0.35, 1 - 7 / max(fast, 1)),
            over = head * (up > 0 ? min(fast * 0.50, 7) : min(fast * 0.80, 9)) * RNG.dice.r(0.85, 1.15),
            twist = RNG.dice.r(-0.9, 0.9) * min(1, fast / 8)
        let spin = left * over - ahead * tips + V3(0, twist, 0), lift = up + head * min(0.5 + fast * 0.05, 1.4)
        // the picture shows where the bike was before this step, up to a hundredth of a second ago
        var sat = b.shot, on = v3(v.pos, v.y) - v.node.simdPosition
        on *= min(1, fast * lastDt / max(simd_length(on), 1e-4))
        sat.hip += on
        sat.joints = sat.joints.map { $0 + on }
        sat.feet = sat.feet.map { $0 + on }
        return Tumble(sat, b, V3(before.x * (1 - caught), lift, before.y * (1 - caught)), spin: spin, bike: v)
    }

    /// the player comes off the scooter, out of the saddle and with its speed
    func thrown(_ v: Vehicle, _ before: V2, out: V2 = V2(0, 0), up: Float = 0) {
        let P = player
        guard let b = P.fig.scan, b.limbs != nil else {
            exitCar(force: true)
            return
        }
        // The fall starts from where the body is. If it does not sit on the bike yet, it is put there first, or she would land somewhere else in town.
        if simd_distance(b.shot.hip, v3(v.pos, v.y)) > 4 {
            v.shell.addChildNode(P.fig.node)
            P.fig.node.simdPosition = V3(0, 0.10, -0.33)
            P.fig.node.simdOrientation = simd_quatf(angle: 0, axis: V3(0, 1, 0))
            P.fig.apply(.ride, 1, rate: 60)
        }
        let tips: Float = out == V2(0, 0) && up == 0 ? (v.lean > 0 ? 2.2 : -2.2) : 0, t = launch(b, v, before, out: out, tips: tips, up: up)
        exitCar(force: true)
        v.c.topple()
        P.tumble = t
        P.downT = 1.6
        P.velocity = before
        P.fell = 0
        b.settle()
        tumbling(0)
    }

    /// once a step while the player flies, slides and rolls. When she lies still she gets up as after every other fall
    func tumbling(_ dt: Float) {
        let P = player
        guard let t = P.tumble, let b = P.fig.scan else { return }
        t.step(dt, self)
        let hip = t.hip, s = t.speed
        P.pos = V2(hip.x, hip.z)
        P.velocity = V2(s.x, s.z)
        P.downT = 1.6
        P.y = City.town?.stand(P.pos, P.y) ?? City.ground(P.pos) + curbHeight(P.pos)
        placePlayer()
        b.tumble(t, P.fig.node, dt)
        if t.blow > 2.5 { audio.scene?.thud(at: P.pos, t.blow) }
        if t.rests {
            P.tumble = nil
            (P.heading, P.onBack) = Tumble.lies(t)
            P.velocity = V2(0, 0)
            P.fell = Tumble.flat
            P.downT = Pose.rising + Tumble.pause
            b.turnTo = Tumble.down(b)
            placePlayer()
            b.tumble(t, P.fig.node, 0)
        }
    }
}

extension Vehicle {
    /// how much of the speed at which it met something this vehicle lost itself: against a wall all of it, against another vehicle by weight
    func given(_ o: Vehicle?) -> Float { o.map { $0.spec.mass / ($0.spec.mass + spec.mass) } ?? 0.95 }
}

extension Tumble {
    /// since when somebody who lies still counts as having fallen, and how long they lie there before they get up, in seconds
    static let flat: Float = 1.2, pause: Float = 0.60
    /// from how the body came to rest to how somebody lies who is about to get up: the legs are drawn over the ground, not swung through the air
    static func down(_ b: Body) -> Change { Change(from: b.shot, dur: pause, path: Path()) }
    /// the direction the figure faces when it lies as the body does now, and whether on its back
    static func lies(_ t: Tumble) -> (Float, Bool) {
        let d = t.along, back = t.supine
        return (headingOf(back ? V2(0, 0) - d : d), back)
    }
}

extension Ped {
    /// a rider who is thrown off: the same body, the same helmet
    func thrown(_ t: Tumble, _ dmg: Float) {
        hp -= dmg
        state = .air
        timer = 0
        fell = 0
        vel = .zero
        vy = 0
        roll = t
        fig.scan?.settle()
    }
    /// once a step until they lie still
    func rolling(_ t: Tumble, _ g: Game, _ dt: Float) {
        t.step(dt, g)
        let hip = t.hip, s = t.speed
        pos = V2(hip.x, hip.z)
        vel = V2(s.x, s.z)
        y = City.town?.stand(pos, y) ?? City.ground(pos) + g.curbHeight(pos)
        fig.node.simdPosition = v3(pos, y)
        fig.node.simdOrientation = simd_quatf(angle: heading, axis: V3(0, 1, 0))
        fig.scan?.tumble(t, fig.node, dt)
        if t.rests {
            roll = nil
            (heading, onBack) = Tumble.lies(t)
            vel = .zero
            state = .down
            fell = Tumble.flat
            timer = 2.6 - Pose.rising - Tumble.pause
            let b = fig.scan
            if let b { b.turnTo = Tumble.down(b) }
            fig.node.simdOrientation = simd_quatf(angle: heading, axis: V3(0, 1, 0))
            b?.tumble(t, fig.node, 0)
        }
    }
}

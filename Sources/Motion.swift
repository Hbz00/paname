import simd

private let I = simd_quatf(angle: 0, axis: V3(0, 1, 0))
private func rot(_ a: Float, _ x: V3) -> simd_quatf { simd_quatf(angle: a, axis: x) }
private func frac(_ x: Float) -> Float { x - floor(x) }

/// What people stand on: height, and which way it faces. `ground` is the smooth land under everything, for hips that must not follow every step.
enum Floor {
    static var ground: (V2) -> Float = { City.ground($0) }, high: (V2) -> Float = { City.ground($0) }
    /// which way the ground faces under a shoe; a step beside it does not count
    static func normal(_ p: V2, _ high: (V2) -> Float = Floor.high) -> V3 {
        let e: Float = 0.10, h = high(p)
        func s(_ d: V2) -> Float {
            let a = high(p + d) - h, b = h - high(p - d)
            return abs(a) < abs(b) ? a : b
        }
        let x = s(V2(e, 0)), z = s(V2(0, e))
        return abs(x) + abs(z) < 1e-4 || abs(x) + abs(z) > 0.09 ? V3(0, 1, 0) : simd_normalize(V3(-x, e, -z))
    }
    static func use(_ c: City) {
        FallSurface.city = c
        ground = { City.ground($0) }
        high = { [unowned c] p in City.ground(p) + c.raised(p) }
    }
}
extension City {
    /// how far pavements and steps stand out of the land at a place
    func raised(_ p: V2) -> Float {
        if let t = City.town { return t.lift(p) }
        if abs(p.x + 125) < 4.5, p.y > -905, p.y < -845.5 {
            let k = ((p.y + 905) / 1.75).rounded(.down), z = -905 + k * 1.75
            return max(City.ground(V2(-125, z)), City.ground(V2(-125, z + 1.75))) + 0.25 - City.ground(p)
        }
        return curbs?.up(p) ?? !roads.onRoad(p) ? 0.16 - dip(p) : 0
    }
}

/// A value that is pulled to where it should be and has some weight of its own.
struct Spring {
    var x: Float = 0, v: Float = 0
    mutating func pull(_ to: Float, _ w: Float, _ d: Float = 1, _ dt: Float) {
        let n = max(1, Int((dt * w * 3).rounded(.up))), h = dt / Float(n)
        for _ in 0..<n {
            v += (w * w * (to - x) - 2 * d * w * v) * h
            x += v * h
        }
    }
}

/// How the player gets going, turns and stops: speeds and directions a body can really do, answering at once.
struct Drive {
    // speed over ground, where the hips point and how fast that turns, the push that is felt, the direction asked for and the speed that goes with it, tiredness 0...1, and whether the body has to look elsewhere than where it goes
    var v = V2(0, 0), heading: Float = 0, rate: Float = 0, acc = V2(0, 0), wants: V2? = nil, goal: Float = 0, effort: Float = 0,
        faced = false
    private var held: Float = 0
    /// `d` the direction asked for and how strongly (0...1), `top` the speed that goes with it; `face` is where the body has to look whatever the feet do
    mutating func step(_ d: V2, top: Float, face: Float?, ground: Bool, _ dt: Float) {
        faced = face != nil
        let m = min(1, len(d)), dir = m > 0.05 ? d / len(d) : V2(0, 0), old = v, h0 = heading
        wants = m > 0.05 ? dir : nil
        goal = m > 0.05 ? top * m : 0
        held = m > 0.05 ? held + dt : 0
        let sp = len(v)
        effort = clampf(effort + (sp > 5.5 ? dt / 8 : -dt / 20), 0, 1)
        if !ground {
            v += (dir * top * m - v) * (1 - exp(-2 * dt))
            if m > 0.05 && face == nil { turn(to: headingOf(dir), 300, dt) }
            acc = V2(0, 0)
            rate = wrapPi(heading - h0) / max(dt, 1e-4)
            return
        }
        if let f = face {  // side steps: the body looks where it aims
            heading += wrapPi(f - heading) * (1 - exp(-18 * dt))
            let w = dir * top * m, e = w - v, l = len(e), a: Float = (m > 0.05 ? 12 : 14) * dt
            v = l <= a ? w : v + e / l * a
        } else if m > 0.05 {
            let to = headingOf(dir), way = sp > 0.3 ? headingOf(v) : heading, off = wrapPi(to - way), turn0 = wrapPi(to - heading)
            if sp > 1.2 && abs(off) > 2.0 {  // the other way round: brake first, the shoulders already come round
                let b: Float = sp > 4.5 ? 15 : 17
                v *= max(0, 1 - b * dt / sp)
                turn(to: to, 150, dt)
            } else {
                // how fast somebody at this speed gets round a corner, in degrees a second
                let r: Float =
                    sp < 0.6
                    ? 560
                    : (sp < 1.6
                        ? mix(560, 430, sp - 0.6) : (sp < 3.9 ? mix(430, 330, (sp - 1.6) / 2.3) : mix(330, 175, min(1, (sp - 3.9) / 3.5))))
                turn(to: to, r, dt)
                let gate = clampf((cos(turn0) + 0.55) / 1.45, 0, 1), want = top * m * gate
                var s = sp
                if want > s {
                    let a: Float = s < 1.5 ? 12 : (s < 3.9 ? mix(11, 8, (s - 1.5) / 2.4) : mix(5.5, 2.2, min(1, (s - 3.9) / 3.5)))
                    s = min(want, s + a * dt)
                } else {
                    s = max(want, s - 9 * dt)
                }
                // the way over ground turns a little ahead of the hips
                let q =
                    sp > 0.3 ? way + clampf(off, -r * 1.25 * dt * .pi / 180, r * 1.25 * dt * .pi / 180) : heading + clampf(turn0, -0.6, 0.6)
                v = headingVec(q) * s
            }
        } else {
            let b: Float = sp > 4.5 ? 13 : 14
            v = sp <= b * dt ? V2(0, 0) : v * (1 - b * dt / sp)
            heading = heading + clampf(rate * dt * exp(-14 * dt), -0.05, 0.05) * (sp > 0.2 ? 1 : 0)
        }
        acc = (v - old) / max(dt, 1e-4)
        rate = wrapPi(heading - h0) / max(dt, 1e-4)
    }
    private mutating func turn(to: Float, _ deg: Float, _ dt: Float) {
        let e = wrapPi(to - heading), want = clampf(e * 14, -deg * .pi / 180, deg * .pi / 180)
        let r = rate + (want - rate) * (1 - exp(-38 * dt))
        heading = wrapPi(abs(r * dt) >= abs(e) ? to : heading + r * dt)
    }
    /// put somewhere else, or thrown about by something
    mutating func place(_ h: Float, _ s: V2 = V2(0, 0)) {
        heading = h
        v = s
        rate = 0
        acc = V2(0, 0)
        held = 0
    }
}

/// Both feet of one person, and the hips above them. There is one owner for a foot at any time: it stands (and then nothing moves it), it swings with the recorded walk, or it makes a single step to where it wants to stand.
final class Motion {
    enum Way { case plant, air, step }
    struct Sole {
        // how fast the ankle was going, and where the recording had it
        var v = V3(0, 0, 0), r = V3(0, 0, 0), offV = V3(0, 0, 0), T: Float = 0.3
        // where the flat foot stands, on the ground under the ankle; how far the heel is up; how far a step is; what is left of the pose before the last change, which fades; where ankle, foot and toes came out; which point of the sole touched the ground first, from the ankle; and how far it stays behind because the sole was not clear of the ground yet
        var way = Way.plant, p = V3(0, 0, 0), yaw: Float = 0, tilt = I, up: Float = 0, u: Float = 1, whole: Float = 1, dur: Float = 0.4,
            from: Float = 0, to: Float = 0, c: Float = 0, aside: Float = 0, nudge: Float = 0, off = V3(0, 0, 0), offQ = I, offT = I,
            w: Float = 0, a = V3(0, 0, 0), q = I, t = I, rel = V3(0, 0, 0), out: Float = 0, more: Float = 0, beside: Float = 0,
            lean: Float = 0, miss: V2? = nil, plan = V3(0, 0, 0), hold: Float = 0, left = V2(0, 0), om = V3(0, 0, 0), drag = V2(0, 0)
    }
    /// how fast something turned from `a` to `b`, as an axis as long as the angle in a second; and that turn after a time
    private static func rate(_ a: simd_quatf, _ b: simd_quatf, _ dt: Float) -> V3 {
        var q = b * a.inverse
        if q.real < 0 { q = simd_quatf(vector: -q.vector) }
        let l = simd_length(q.imag), x = 2 * atan2(l, q.real)
        return dt < 1e-4 || l < 1e-5 || x > 0.5 ? V3(0, 0, 0) : q.imag / l * min(x / dt, 14)
    }
    private static func turn(_ w: V3) -> simd_quatf {
        let a = simd_length(w)
        return a < 1e-5 ? simd_quatf(ix: 0, iy: 0, iz: 0, r: 1) : simd_quatf(angle: a, axis: w / a)
    }
    /// the points under both shoes, for whoever is drawn; without them nothing keeps a shoe on its way from sliding
    var tread: [[Tread]] = [[], []]
    let limbs: Limbs, heel: [V3]
    var s = [Sole(), Sole()], placed = false
    private var rise = Spring()
    private(set) var low: Float = 0
    private var sway = V3(0, 0, 0), slack = V3(0, 0, 0), slackTo = V3(0, 0, 0), stood: Float = 0, seen: (V3, Float)? = nil,
        wasMoving = false
    private(set) var vel = V2(0, 0), spin: Float = 0, push: Float = 0
    /// what the player's own movement says, before anything has moved
    var told: Drive? = nil
    var shop: ShopFloor?
    /// how high the hem of a skirt hangs that holds the heels down; nil for trousers and open coats
    var hold: Float? = nil
    /// which way the legs go, against where the chest looks: somebody who aims goes sideways with the hips turned after the feet, up to 60 degrees, and further round backwards
    private(set) var veer: Float = 0
    private var rear = false, round = Spring()
    var hips: Float { round.x }
    func steer(_ face: Float, _ gait: Gait, _ dt: Float) {
        var to: Float = 0, back = false
        if let d = told, d.faced {
            let v = d.v + (d.wants ?? V2(0, 0)) * 0.6
            if simd_length(v) > 0.3 {
                let a = wrapPi(headingOf(v) - face), b = wrapPi(a - .pi)
                func far(_ x: Float) -> Float { abs(x - veer) + abs(x) * 0.6 }
                back = abs(a) > 1.95 || abs(a) > 1.2 && far(b) + (gait.back ? -0.25 : 0.25) < far(a)
                to = back ? b : a
            } else {
                back = gait.back
            }
        }
        veer += (to - veer) * (1 - exp(-12 * dt))
        if abs(veer) < 1e-3 && to == 0 { veer = 0 }
        round.pull(clampf(to, -1.05, 1.05), 12, 1, dt)
        if to == 0 && abs(round.x) + abs(round.v) < 1e-3 { round = Spring() }
        if back == gait.back { return }
        // the other way round from now on: a foot in the air changes its mind on the way, one on the ground goes when it is its turn
        gait.turn(back: back)
        if placed, let i = (0..<2).filter({ s[$0].way == .air }).max(by: { s[$0].u < s[$1].u }) {
            let w = gait.window(i), b = w.1 - w.0
            gait.meet(i, b + (1 - b) * min(s[i].u, 0.7))
        }
    }
    /// off the ground: how fast upwards and how high above it
    var fly: (vy: Float, high: Float)? = nil
    private var flown: Float = 0, dip = Spring()
    private(set) var landed = 0, aloft: Float = 0
    /// are the feet led by this right now? If not, they simply follow the recorded walk
    var leads: Bool { placed }
    /// how far below the shoes' soles the ground is in the resting body
    let gap: Float
    init(_ l: Limbs, _ g: Rig, gap: Float, back: Float) {
        limbs = l
        self.gap = gap
        heel = (0..<2).map { i in V3(-sin(l.legs[i].turn) * 0, gap - l.legs[i].ankle, back) }
    }
    func forget() {
        placed = false
        seen = nil
    }
    private var stands = [(at: V3, yaw: Float, off: V2)](repeating: (V3(0, -999, 0), 0, V2(0, 0)), count: 2)
    /// where a foot may go instead, the nearest first: along the way and outwards (a little inwards)
    private static let spots: [V2] = {
        var o: [V2] = []
        for x in [Float(0), 0.05, -0.05, 0.10, -0.10, 0.15, -0.15, 0.20, -0.20, 0.25] {
            for y in [Float(0), 0.05, 0.10, 0.15, -0.04] { if x != 0 || y != 0 { o.append(V2(x, y)) } }
        }
        return o.sorted { simd_length($0 * V2(1, 1.3)) < simd_length($1 * V2(1, 1.3)) }
    }()

    /// the foot that is free to go first, for somebody who sets off towards `d` (in the body's own space)
    func first(_ d: V3) -> Int {
        if !placed { return 0 }
        if s[0].way != .plant { return 0 }
        if s[1].way != .plant { return 1 }
        let e = simd_dot(s[0].p - s[1].p, d)
        return e < -0.04 ? 0 : (e > 0.04 ? 1 : (weight > 0 ? 1 : 0))
    }
    /// the foot that comes down last when somebody halts now, and in how many seconds
    var last: (foot: Int, soon: Float) {
        if let i = (0..<2).first(where: { s[$0].way != .plant }) { return (i, 0.30) }
        return (s[0].c > s[1].c ? 0 : 1, 0.34)
    }
    /// how the trunk is hurled about at this moment, in its own space: forward and to the left, in metres per second squared
    var jolt: V3 {
        let a = told?.acc ?? headingVec(faces) * push
        if !placed { return V3(0, 0, 0) }
        let f = headingVec(faces), l = perp(f)
        return V3(clampf(-simd_dot(a, l), -16, 16), 0, clampf(simd_dot(a, f), -16, 16))
    }
    private var faces: Float { seen?.1 ?? 0 }
    private var weight: Float = 0, jumpLeg = 0, lastDrop: Float = 0
    private func speedOf(_ v: V2) -> Float { simd_length(v) }

    private func flat(_ i: Int, _ p: V3, _ yaw: Float, _ tilt: simd_quatf, _ up: Float, _ g: Rig, _ S: Float) -> (
        V3, simd_quatf, simd_quatf
    ) {
        let l = limbs.legs[i], q = tilt * rot(yaw - l.turn, V3(0, 1, 0)), a = p + tilt.act(V3(0, (l.ankle - gap) * S, 0))
        if abs(up) < 1e-4 { return (a, q, I) }
        let x = tilt.act(V3(cos(yaw), 0, -sin(yaw))), u = min(up, 0.70), r = rot(u, x),
            piv = a + q.act(up > 0 ? g.pivot[l.toe] - g.pivot[l.foot] + V3(0, 0, 0.012) : heel[i]) * S, Q = r * q, A = piv + r.act(a - piv)
        if up <= 0.70 { return (A, Q, up > 0 ? Q.inverse * q : I) }
        // beyond that the toes leave the ground as well, last of all their tip
        let tip = piv + tilt.act(V3(sin(yaw), 0, cos(yaw))) * 0.062 * S, r2 = rot(up - 0.70, x)
        return (tip + r2.act(A - tip), r2 * Q, (r2 * Q).inverse * r2 * q)
    }

    // MARK: the trunk
    /// how out of breath, 0...1; rain on everybody without a roof; and whether this one has one
    private(set) var tired: Float = 0
    static var rain: Float = 0
    var shelter = false
    private var hit: V2? = nil, huddle: Float = 0, guarded: Float = 0, hipTurn = Spring(), thrust = Spring()
    /// somebody runs into this person: which way, and how hard (1 is a shoulder, 2 a blow)
    func flinch(_ k: Float) { dip.v -= 0.95 * k }
    func shove(_ d: V2) {
        let l = simd_length(d)
        hit = (hit ?? V2(0, 0)) + (l > 2 ? d * (2 / l) : d)
    }
    /// what is left of the way somebody was going when the feet have stopped: the hips go on over them, the chest nods after, the knees give
    private var carryOn = V2(0, 0), carryV = V2(0, 0), nod = Spring()
    private var ankles = Spring(), chest = Spring(), roll = Spring(), twist = Spring(), cruise: Float = 0
    /// how the whole body leans: into a start, back against a stop, into a curve, chest and head round before the hips. Called before the bones are worked out, `on` is how much of it applies
    func lead(
        _ g: Rig, _ on: Float, spine: [Int], upper: [Int], clav: [Int], loose: Float, moving: Bool, speed: Float, face: Float, want: Pose,
        _ dt: Float
    ) {
        tired = told?.effort ?? clampf(tired + (speed > 4.6 ? dt / 10 : -dt / 20), 0, 1)
        // pushed: the chest gives way first, then the whole body from the feet up
        if let h = hit {
            hit = nil
            let f = simd_dot(h, headingVec(face)), l = simd_dot(h, perp(headingVec(face)))
            chest.v += f * 5.6
            ankles.v += f * 1.4
            roll.v += l * 2.2
            twist.v += l * 2.6
            if !moving && simd_length(h) > 0.6 { slackTo += v3(h * 0.10, 0) }
        }
        let f = headingVec(face), a = told.map { simd_dot($0.acc, f) } ?? push, turn = told?.rate ?? spin, v = min(speed, 7.4)
        var lean = clampf(0.6 * atan(a / 9.8), -0.175, 0.31) + (want.fist ? clampf(want.spine.x - 0.12, 0, 0.2) * 1.6 : 0)
        cruise += ((moving ? 0.055 * smooth(2, 3.9, v) + 0.115 * smooth(4, 7.4, v) : 0) * on - cruise) * (1 - exp(-10 * dt))
        lean = lean * on + cruise
        ankles.pull(lean * 0.40, 10, 0.75, dt)
        chest.pull(lean * 0.60, 17, 0.62, dt)
        let bank = 0.28 * smooth(0.8, 4.5, v)
        roll.pull(clampf(atan(v * turn / 9.8) * 0.8, -bank, bank) * on, 9, 0.85, dt)
        // where somebody wants to go: the chest is there before the hips
        let off =
            told.map({ $0.faced }) == true
            ? 0 : told?.wants.map { wrapPi(headingOf($0) - face) } ?? (told == nil ? clampf(spin * 0.22, -0.5, 0.5) : 0)
        twist.pull(clampf(off * 0.55, -0.62, 0.62) * on, 15, 0.8, dt)
        let wet = moving || loose > 0.5 ? Motion.rain * (shelter ? 0 : 1) : 0
        huddle += (wet - huddle) * (1 - exp(-1.5 * dt))
        hipTurn.pull((want.fist ? want.spine.y * 0.55 : (want.arms ? want.spine.y * 0.35 : 0)) * on, 24, 0.8, dt)
        thrust.pull(want.fist ? clampf((want.spine.x - 0.05) * 0.42, 0, 0.09) * on : 0, 22, 0.8, dt)
        guarded += ((want.fist ? on : 0) - guarded) * (1 - exp(-12 * dt))
        if on <= 0.001 && hips == 0 && abs(ankles.x) + abs(chest.x) + abs(roll.x) + abs(twist.x) < 1e-3 { return }
        let X = V3(1, 0, 0), Y = V3(0, 1, 0), Z = V3(0, 0, 1)
        func more(_ i: Int, _ e: simd_quatf) { g.extra[i] = e * (g.extra[i] ?? I) }
        more(0, rot(-roll.x, Z) * rot(ankles.x, X) * rot(hipTurn.x + hips * on, Y))
        more(spine[0], rot(twist.x * 0.5, Y) * rot(roll.x * 0.25, Z) * rot(chest.x * 0.58, X))
        more(spine[1], rot(twist.x * 0.5, Y) * rot(roll.x * 0.15, Z) * rot(chest.x * 0.42, X))
        more(spine[2], rot(twist.x * 0.35, Y) * rot(roll.x * 0.45, Z) * rot(-(ankles.x + chest.x) * 0.8 + huddle * 0.10, X))
        // the chest stays where it looks
        if hips != 0 {
            var y = hips * on
            for (i, k) in [Float(0.4), 0.6, 1].enumerated() {
                let b = spine[i]
                if g.bent { y *= 1 - g.bendW[b] }
                more(b, rot(-y * k, Y))
                y *= 1 - k
            }
        }
        // loose arms trail behind a start and swing on after a stop; in the rain the shoulders come up and the back rounds
        if huddle > 0.01 {
            more(upper[0], rot(-huddle * 0.14, X))
            more(upper[1], rot(-huddle * 0.14, X))
        }
        let brake = min(a, 0)
        nod.v += clampf(-brake * dt * 0.34, 0, 0.6) * on
        nod.pull(0, 6.6, 0.42, dt)
        if abs(nod.x) > 1e-3 {
            let n = clampf(nod.x, -0.10, 0.26)
            more(spine[0], rot(n * 0.45, X))
            more(spine[1], rot(n * 0.55, X))
            more(spine[2], rot(-n * 0.35, X))
        }
        if huddle > 0.01 {
            more(spine[1], rot(0.075 * huddle, X))
            more(clav[0], rot(0.15 * huddle, Z))
            more(clav[1], rot(-0.15 * huddle, Z))
        }
    }

    /// the ground under heel and tip of both shoes in the space of the body, and how high the soles are above it
    func tread(_ g: Rig, _ base: Node?, _ S: Float) -> (V4, V4, V4, V4) {
        func on(_ p: V3) -> V4 {
            var f: Float = 0
            if let n = base {
                let w = n.simdPosition + n.simdOrientation.act(p * S), q = V2(w.x, w.z)
                f = ((City.town?.stand(q, n.simdPosition.y) ?? Floor.high(q)) - n.simdPosition.y) / S
            }
            return V4(p.x, f, p.z, p.y - f)
        }
        func shoe(_ i: Int) -> (V4, V4) {
            let l = limbs.legs[i], a = g.spot(l.foot), b = g.spot(l.toe)
            return (
                on(a + g.turn(l.foot).act(heel[i] + V3(0, 0, 0.03))),
                on(b + g.turn(l.toe).act(V3(sin(l.turn), 0, cos(l.turn)) * 0.020 + V3(0, gap - g.pivot[l.toe].y, 0)))
            )
        }
        let l = shoe(0), r = shoe(1)
        return (l.0, l.1, r.0, r.1)
    }

    /// how long this person has been walking, and how high the hips were above the ground when they stood
    private var since: Float = 0, tallest: Float = 0
    /// How much further forward than the hips a walker may plan to put an ankle, as a part of the leg. Looking for a level spot at a kerb could ask for a lunge.
    private static let furthest: Float = 0.62
    /// called once the bones follow the recording
    func run(_ g: Rig, _ base: Node, _ S: Float, _ gait: Gait, _ stand: Stand, moving: Bool, recovering: Bool = false, _ dt: Float) {
        let B = base.simdPosition, Q = base.simdOrientation, iQ = Q.inverse, f3 = Q.act(V3(0, 0, 1)), face = atan2(f3.x, f3.z)
        func world(_ p: V3) -> V3 { B + Q.act(p * S) }
        func own(_ p: V3) -> V3 { iQ.act(p - B) / S }
        func xz(_ p: V3) -> V2 { V2(p.x, p.z) }
        // where the feet go and where the shoes point; without a turn of the hips both are straight on
        let way = V3(sin(veer), 0, cos(veer)) * (gait.back ? -1 : 1), t3 = Q.act(way), s3 = Q.act(V3(sin(hips), 0, cos(hips))),
            fore = rot(veer, V3(0, 1, 0)), aft = rot(-hips, V3(0, 1, 0))
        let r3 = V3(t3.z, 0, -t3.x)
        func along(_ p: V3, _ of: V3) -> Float { (p.x - of.x) * way.x + (p.z - of.z) * way.z }
        if let l = seen {
            let d = B - l.0
            if simd_length(V2(d.x, d.z)) > max(0.4, 12 * dt) || abs(d.y) > 1.5 || abs(wrapPi(face - l.1)) > max(0.8, 25 * dt) {
                placed = false
            } else if dt > 1e-4 {
                let v = V2(d.x, d.z) / dt, k = 1 - exp(-30 * dt), old = vel
                vel += (v - vel) * k
                spin += (wrapPi(face - l.1) / dt - spin) * k
                let f = V2(t3.x, t3.z)
                push += (clampf(simd_dot(vel - old, f) / dt, -16, 14) - push) * (1 - exp(-16 * dt))
            }
        }
        seen = (B, face)
        // whoever stops keeps the feet where they came down, if that is anywhere near
        let st = stand.st
        if !moving && wasMoving, placed {
            stood = 0
            if let i = (0..<2).first(where: { s[$0].way == .plant }) {
                let f = i == 0 ? st.fl : st.fr
                var e = s[i].p - world(V3(f.x, 0, f.y))
                e.y = 0
                let l = simd_length(e)
                slackTo = l > 0.13 ? e * (0.13 / l) : e
                slack = slackTo
            }
        }
        if moving { slackTo = V3(0, 0, 0) } else { stood += dt }
        since = moving ? since + dt : 0
        wasMoving = moving
        slack += (slackTo - slack) * (1 - exp(-8 * dt))
        func street(_ p: V2) -> Float { shop?.floor(p) ?? City.town?.stand(p, B.y) ?? Floor.high(p) }
        func road(_ p: V2) -> Float {
            if let (l, q) = City.town?.lay(p), let h = l.stand(q, B.y) { return h.0 - h.1 }
            return Floor.ground(p)
        }
        /// is the ground under a whole shoe that points along `f` one level? A slope is no step
        func level(_ a: V2, _ f: V2, back: Float = 0.085, tip: Float = 0.225) -> Bool {
            let s = V2(f.y, -f.x) * 0.055
            var L = street(a - f * back + s), R = street(a - f * back - s)
            if abs(L - R) > 0.05 { return false }
            for z in [Float(0.07), tip] {
                let l = street(a + f * z + s), r = street(a + f * z - s)
                if abs(l - r) > 0.05 || abs(l - L) > 0.065 || abs(r - R) > 0.065 { return false }
                L = l
                R = r
            }
            return true
        }
        let goal = [st.fl, st.fr].enumerated().map { i, f -> (V3, Float) in
            let p = world(V3(f.x, 0, f.y)) + slack, a = face + (i == 0 ? 1 : -1) * f.z * .pi / 180
            if moving { return (p, a) }
            let u = V2(sin(a), cos(a)), o = V2(u.y, -u.x) * (i == 0 ? 1 : -1)
            // nobody stands with a shoe half on a kerb
            if simd_distance(p, stands[i].at) > 0.02 || abs(wrapPi(a - stands[i].yaw)) > 0.05 {
                var m = V2(0, 0)
                if !level(xz(p), u), let q = Motion.spots.first(where: { level(xz(p) + u * $0.x + o * $0.y, u) }) { m = u * q.x + o * q.y }
                stands[i] = (p, a, m)
            }
            return (p + v3(stands[i].off, 0), a)
        }
        func ground(_ p: V3, _ tilt: Bool = true) -> (Float, simd_quatf) {
            let h = street(xz(p))
            if !tilt { return (h, I) }
            let n = Floor.normal(xz(p), street)
            return (h, n.y > 0.9999 ? I : simd_quatf(from: V3(0, 1, 0), to: n))
        }
        let rec = (0..<2).map { i -> (V3, simd_quatf, simd_quatf) in
            let l = limbs.legs[i], q = g.turn(l.foot)
            return (g.spot(l.foot) - V3(0, moving ? gait.raised : 0, 0), q, q.inverse * g.turn(l.toe))
        }
        func pitch(_ i: Int) -> Float {
            let t = limbs.legs[i].turn, f = rec[i].1.act(V3(sin(t), 0, cos(t)))
            return -asin(clampf(f.y, -1, 1))
        }
        if !placed {
            placed = true
            slack = V3(0, 0, 0)
            slackTo = slack
            for i in 0..<2 {
                var k = Sole()
                if moving {
                    let a = world(rec[i].0), t = limbs.legs[i].turn, f = (Q * rec[i].1).act(V3(sin(t), 0, cos(t)))
                    k.p = a
                    k.yaw = atan2(f.x, f.z)
                } else {
                    k.p = goal[i].0
                    k.yaw = goal[i].1
                }
                let h = ground(k.p)
                k.p.y = h.0
                k.tilt = h.1
                let o = flat(i, k.p, k.yaw, k.tilt, 0, g, S)
                (k.a, k.q, k.t) = o
                k.c = frac(gait.phase - gait.window(i).0)
                s[i] = k
            }
            rise = Spring(x: (s[0].p.y + s[1].p.y) / 2 - (road(xz(s[0].p)) + road(xz(s[1].p))) / 2)
            low = 0
            sway = V3(0, 0, 0)
        }
        weight = stand.load

        // jumping: both feet leave, come up under the body, and reach for the ground before it is there
        if let f = fly {
            if flown == 0 {
                for i in 0..<2 {
                    s[i].way = .air
                    s[i].from = s[i].p.y
                    s[i].to = s[i].p.y
                }
            }
            flown += dt
            let left = (f.vy + max(f.vy * f.vy + 30 * max(f.high, 0), 0).squareRoot()) / 15, get = 1 - smooth(0.05, 0.24, left)
            aloft = min(1, flown / 0.12)
            let run = min(speedOf(vel) / 4, 1), lead: Float = jumpLeg == 0 ? 1 : -1
            var A = [V3](repeating: .zero, count: 2), R = [I, I], T = [I, I]
            for i in 0..<2 {
                let l = limbs.legs[i], h = g.spot(l.thigh), front = (i == 0 ? lead : -lead) * run, up = smooth(0, 0.16, flown) * (1 - get),
                    L = (l.a + l.b) * mix(0.97, 0.70 - 0.05 * front + (front > 0 ? 0.16 : -0.06) * smooth(0.2, 0.6, flown), up),
                    z =
                        mix(
                            front > 0 ? 0.16 : -0.10,
                            front * (front > 0 ? mix(0.26, 0.42, smooth(0.1, 0.55, flown)) : mix(0.40, 0.24, smooth(0.15, 0.6, flown)))
                                + 0.03, up) * (0.4 + run) + (get * run * 0.12), x = h.x * 1.12,
                    low = -(max(L * L - z * z, 0.04)).squareRoot()
                A[i] = world(V3(x, h.y + low, h.z + z))
                let pitch = mix(-0.05, front > 0.3 ? 0.10 : 0.55, up) + (1 - smooth(0, 0.14, flown)) * 0.6
                R[i] = Q * rot(pitch, V3(1, 0, 0))
                T[i] = I
                let k = s[i], w = 1 - smooth(0, 0.16, flown)
                if flown <= dt * 1.01 {
                    s[i].off = k.a - A[i]
                    s[i].offQ = k.q * R[i].inverse
                }
                if w > 0 {
                    A[i] += s[i].off * w
                    R[i] = simd_slerp(I, s[i].offQ, w) * R[i]
                }
            }
            for i in 0..<2 {
                let l = limbs.legs[i], floor = street(xz(A[i])) + (l.ankle - gap) * S
                if A[i].y < floor { A[i].y = floor }
                limbs.put(g, i, own(A[i]), iQ * R[i], T[i])
                s[i].a = world(g.spot(l.foot))
                s[i].q = Q * g.turn(l.foot)
                s[i].t = T[i]
                s[i].v = .zero
                s[i].r = .zero
                s[i].p = V3(s[i].a.x, street(xz(s[i].a)), s[i].a.z)
            }
            lastDrop = f.vy
            return
        }
        if flown > 0 {
            flown = 0
            landed += 1
            jumpLeg = 1 - jumpLeg
            dip.v = -clampf(-lastDrop * 0.55, 1.0, 3.6)
            rise = Spring(x: street(xz(B)) - road(xz(B)))
            for i in 0..<2 {
                let l = limbs.legs[i], f = (s[i].q).act(V3(sin(l.turn), 0, cos(l.turn)))
                s[i].way = .plant
                s[i].yaw = atan2(f.x, f.z)
                let h = ground(s[i].a)
                s[i].p = V3(s[i].a.x, h.0, s[i].a.z)
                s[i].tilt = h.1
                s[i].up = 0
                s[i].u = 1
                s[i].c = frac(gait.phase - gait.window(i).0)
                s[i].rel = g.pivot[l.toe] - g.pivot[l.foot]
                let o = flat(i, s[i].p, s[i].yaw, s[i].tilt, 0, g, S)
                do {
                    let r = s[i].a + s[i].q.act(s[i].rel) * S - o.0 - o.1.act(s[i].rel) * S
                    s[i].p += V3(r.x, 0, r.z)
                }
                s[i].off = V3(0, s[i].a.y - o.0.y, 0)
                s[i].offQ = s[i].q * o.1.inverse
                s[i].offT = I
                s[i].w = 1
            }
        }
        aloft *= exp(-14 * dt)
        dip.pull(0, 13, 0.75, dt)

        // what each foot does now; the heel of a standing one only comes up when the hips are past it (`ready`)
        /// the highest ground under a shoe in the air that points along `f`. Before a step it rises ahead of the toes, so the foot is up when it gets there
        func over(_ p: V3, _ f: V2, _ step: Bool) -> Float {
            let a = xz(p)
            var y = street(a)
            if step {
                let w = xz(t3), s = V2(f.y, -f.x) * 0.055, tip = a + f * 0.225
                for e in [s, -s] {
                    y = max(y, street(a - f * 0.085 + e), street(a + f * 0.07 + e))
                    y = max(y, street(tip + e), street(tip + w * 0.07 + e) - 0.04)
                    y = max(y, street(tip + w * 0.14 + e) - 0.11)
                }
            }
            return y
        }
        var aim = [V3](repeating: .zero, count: 2), turnTo = [I, I], toes = [I, I]
        // A passer-by can already be moving the other way while the body
        // turns. Lead the next landing along the path, before the supporting
        // leg runs out of reach. A player already steers the stride explicitly.
        var redirect = V3.zero
        let speed = len(vel)
        if moving && told == nil && speed > 0.2 {
            let v = v3(vel / speed, 0), forward = simd_dot(v, t3)
            redirect = (v - t3) * ((1 - smooth(0, 0.8, forward)) * smooth(0.2, 1, speed))
        }
        // In recovery the recorded landing can lead the sole. Before lifting
        // the other foot to settle, let this one take the weight.
        func supports(_ i: Int) -> Bool {
            let k = s[i]
            return k.way == .plant && (!recovering || contact(i, k.a, k.q, k.t, S, street).gap < 0.01)
        }
        // the same moment, counted from the other end
        let turned = gait.back != rear
        if turned {
            rear = gait.back
            for i in 0..<2 { s[i].c = frac(gait.phase - gait.window(i).0) }
        }
        // A sudden stop can catch both shoes in the air. Let the nearer
        // one land where it is, so they don't both take a settling step.
        var landing: Int?
        if recovering && !moving && s[0].way == .air && s[1].way == .air {
            func height(_ i: Int) -> Float {
                let k = s[i]
                return contact(i, k.a, k.q, k.t, S, street).gap
            }
            landing = height(0) < height(1) ? 0 : 1
        }
        for i in 0..<2 {
            let (on, off) = gait.window(i), beta = off - on, c = frac(gait.phase - on)
            var k = s[i], fresh = false
            func leave(_ w: Way) {
                k.way = w
                k.u = 0
                k.aside = 0
                k.nudge = 0
                k.beside = 0
                k.lean = 0
                k.plan = .zero
                k.hold = 0
                k.drag = .zero
                k.from = k.p.y
                k.to = k.p.y
                fresh = true
            }
            func land() {  // comes down: heel or ball first, wherever it is now
                let l = limbs.legs[i], t = l.turn, f = k.q.act(V3(sin(t), 0, cos(t))), up = -asin(clampf(f.y, -1, 1)),
                    yaw = atan2(f.x, f.z), rel = up > 0 ? g.pivot[l.toe] - g.pivot[l.foot] : heel[i], q = rot(yaw - t, V3(0, 1, 0))
                var p = k.a + k.q.act(rel) * S - q.act(rel) * S
                let h = ground(p)
                p.y = h.0
                k.p = p
                k.rel = rel
                k.yaw = yaw
                k.tilt = h.1
                k.up = up
                k.way = .plant
                k.u = 1
                fresh = true
                landed += 1
                if k.plan != .zero {
                    let e = V2(simd_dot(p - k.plan, t3), simd_dot(p - k.plan, r3))
                    if abs(e.x) < 0.2 && abs(e.y) < 0.2 { k.miss = k.miss == nil ? e : k.miss! * 0.5 + e * 0.5 }
                }
            }
            if landing == i {
                land()
            } else if moving {
                let wrapped = c < k.c - 0.5
                k.c = c
                switch k.way {
                case .plant:
                    if (c >= beta || k.u < 0) && (s[1 - i].way == .plant || gait.run > 0.3 || c >= beta + 0.12) {
                        leave(.air)
                        k.whole = max(1 - c, 0.12)
                    }
                case .step:
                    leave(.air)
                    k.whole = max(1 - c, 0.12)
                case .air:
                    if turned {
                        let h = k.p.y
                        k.p.y = mix(k.from, k.to, smooth(0, 1, k.u))
                        leave(.air)
                        k.p.y = h
                        k.whole = max(1 - c, 0.12)
                    } else if wrapped || (c < beta && k.u > 0.97) {
                        land()
                    } else {
                        k.u = clampf(1 - (1 - c) / k.whole, 0, 1)
                    }
                }
            } else if k.way == .air {
                leave(.step)
                k.dur = 0.30
            } else if k.way == .plant && supports(1 - i) {
                let q = gait.cue
                if q?.foot == i {
                    leave(.step)
                    k.dur = q!.dur
                    slackTo *= 0.4
                } else {
                    let e = simd_distance(xz(k.p), xz(goal[i].0)) + abs(wrapPi(goal[i].1 - k.yaw)) * 0.16,
                        o = simd_distance(xz(s[1 - i].p), xz(goal[1 - i].0)) + abs(wrapPi(goal[1 - i].1 - s[1 - i].yaw)) * 0.16
                    if e > (gait.turns ? 0.20 : (stood < 1.5 ? 0.09 : 0.05)) && e >= o {
                        leave(.step)
                        k.dur = clampf(0.26 + e * 0.5, 0.28, 0.50)
                        slackTo *= 0.4
                    }
                }
            }
            // where it should be
            var A: V3, R: simd_quatf, T: simd_quatf
            // During recovery the weight-bearing shoe stays put. Take the
            // change of heading with it when it lifts, not across a flat sole.
            switch k.way {
            // turned too far away: the shoe turns on its ball, outside, where it touches the ground however high the heel is
            case .plant:
                let gone = -along(own(k.p), g.spot(0)), ready = gait.back ? 1 : mix(smooth(-0.06, 0.09, gone), 1, gait.run),
                    want = moving ? min(pitch(i), 0) + max(pitch(i), 0) * ready : 0,
                    soft = want > 0 ? max(0, want - 0.10) + min(want, 0.10) * 0.15 : want
                k.up += (soft - k.up) * (1 - exp(-(moving ? 40 : 12) * dt))
                let far = wrapPi(k.yaw - face - hips - (i == 0 ? 0.2 : -0.2))
                if !recovering && abs(far) > 1.05 {
                    let l = limbs.legs[i], v = g.pivot[l.toe] - g.pivot[l.foot] + V3(i == 0 ? 0.045 : -0.045, 0, 0.010),
                        pivot = tread[i].min { simd_distance_squared($0.at, v) < simd_distance_squared($1.at, v) }?.at ?? v,
                        a = rot(k.yaw - l.turn, V3(0, 1, 0)).act(pivot)
                    k.yaw -= far > 0 ? far - 1.05 : far + 1.05
                    let b = rot(k.yaw - l.turn, V3(0, 1, 0)).act(pivot)
                    k.p += V3(a.x - b.x, 0, a.z - b.z) * S
                }
                (A, R, T) = flat(i, k.p, k.yaw, k.tilt, k.up, g, S)
            // under a skirt no heel flies up much higher than the hem
            case .air:
                let mid = V3(g.spot(0).x, 0, g.spot(0).z)
                var e0 = gait.foot(i, mid + aft.act(rec[i].0 - mid), mid, rest: limbs.legs[i].ankle, push: push, u: k.u)
                if let c = hold {
                    let r = limbs.legs[i].ankle, a = r + 0.05, b = max(r + 0.24, c + 0.10)
                    if e0.y > a { e0.y = a + (b - a) * (1 - exp(-(e0.y - a) / (b - a))) }
                }
                let e = mid + fore.act(e0 - mid)
                A = world(e) + redirect * (max(0, e0.z - mid.z) * S * smooth(0.2, 0.65, k.u))
                R = Q * rec[i].1
                T = rec[i].2
                let left = (1 - c) / max(gait.beat, 0.3),
                    far = mid + fore.act(V3(e0.x - mid.x, 0, (gait.landing(i) + clampf(-push * 0.011, -0.12, 0.13)) * (gait.back ? -1 : 1)))
                let bias = k.miss ?? s[1 - i].miss.map { V2($0.x, -$0.y) } ?? gait.miss * V2(1, i == 0 ? 1 : -1)
                var there = world(far) + redirect * (max(0, along(far, mid)) * S) + V3(vel.x, 0, vel.y) * left + t3 * bias.x + r3 * bias.y
                if k.u < 0.75 {  // never on an edge: a little shorter, longer or beside, so that the whole sole is on one level
                    let l = limbs.legs[i], ff = k.q.act(V3(sin(l.turn), 0, cos(l.turn))),
                        dir = simd_normalize(V2(ff.x, ff.z) + xz(s3) * 0.3), T0 = xz(t3), R0 = xz(r3), at = xz(there),
                        sd: Float = i == 0 ? 1 : -1
                    let room = ((l.a + l.b) * Motion.furthest - along(far, mid)) * S - bias.x
                    /// the nearest spot where the whole sole is on one level, or most of it; one that asks for a longer step only when there is no other
                    func find(_ most: Float, _ back: Float, _ tip: Float) -> V2? {
                        Motion.spots.first { $0.x <= most && level(at + T0 * $0.x + R0 * ($0.y * sd), dir, back: back, tip: tip) }
                    }
                    if !level(at + T0 * k.aside + R0 * k.beside, dir, back: 0.10, tip: 0.24) {
                        k.aside = 0
                        k.beside = 0
                        if !level(at, dir, back: 0.10, tip: 0.24), case let most = gait.run > 0.3 ? 1 : max(room, 0.02),
                            let q = find(most, 0.10, 0.24) ?? find(most + 0.08, 0.10, 0.24) ?? find(most + 0.08, 0.085, 0.225)
                                ?? find(1, 0.02, 0.225)
                        {
                            k.aside = q.x
                            k.beside = q.y * sd
                        }
                    }
                }
                let soon: Float = 14 + 36 * smooth(0.55, 0.9, k.u)
                k.lean += (k.beside - k.lean) * (1 - exp(-soon * dt))
                k.nudge += (k.aside - k.nudge) * (1 - exp(-soon * dt))
                A += (t3 * k.nudge + r3 * k.lean) * smooth(0.1, 0.8, k.u)
                there += t3 * k.aside + r3 * k.beside
                if k.u < 0.93 { k.plan = there - t3 * bias.x - r3 * bias.y }
                let h = ground(k.u < 0.9 ? there : A, k.u > 0.55)
                if k.u < 0.9 || abs(h.0 - k.to) < 0.05 { k.to += (h.0 - k.to) * (fresh ? 1 : 1 - exp(-25 * dt)) }
                let nose = k.q.act(V3(sin(limbs.legs[i].turn), 0, cos(limbs.legs[i].turn))), l0 = limbs.legs[i].ankle,
                    lift = k.to > k.from ? smooth(0, 0.5, k.u) : smooth(0.45, 0.95, k.u),
                    here = over(A, simd_normalize(V2(nose.x, nose.z)), abs(k.to - k.from) > 0.04)
                A.y =
                    max(mix(k.from, k.to, lift), min(here, max(k.from, k.to) + 0.02))
                    + (l0 + (e.y - l0) * (1 - 0.6 * smooth(0.06, 0.30, k.to - k.from)) - gap) * S
                if h.1 != I { R = simd_slerp(I, h.1, smooth(0.6, 1, k.u)) * R }
            case .step:
                k.u = min(1, k.u + dt / k.dur)
                // whoever turns puts the foot where it has to be when it is down
                let lead = rot(clampf(spin * k.dur * (1 - k.u), -0.45, 0.45), V3(0, 1, 0)), to = B + lead.act(goal[i].0 - B),
                    yaw = goal[i].1 + 2 * asin(clampf(lead.imag.y, -1, 1))
                let h = ground(to), a = sin(k.u * .pi)
                k.to = h.0
                var p = to
                p.y = mix(k.from, k.to, k.to > k.from ? smooth(0, 0.5, k.u) : smooth(0.4, 1, k.u))
                (A, R, T) = flat(i, p, yaw, h.1, 0.30 * a * (1 - k.u), g, S)
                A.y += 0.045 * a * S
                // it stands where it came down
                if k.u >= 1 {
                    let f = k.q.act(V3(sin(limbs.legs[i].turn), 0, cos(limbs.legs[i].turn))), h = ground(k.a)
                    k.way = .plant
                    k.p = V3(k.a.x, h.0, k.a.z)
                    k.yaw = atan2(f.x, f.z)
                    k.tilt = h.1
                    k.up = 0
                    k.w = 0
                    (A, R, T) = flat(i, k.p, k.yaw, k.tilt, 0, g, S)
                }
            }
            let W = world(rec[i].0), vW = k.r == .zero || dt < 1e-4 || simd_distance(W, k.r) > 0.6 ? V3(0, 0, 0) : (W - k.r) / dt
            k.r = W
            if fresh {
                if k.way == .plant {
                    let r = k.a + k.q.act(k.rel) * S - A - R.act(k.rel) * S
                    k.p += V3(r.x, 0, r.z)
                    A += V3(r.x, 0, r.z)
                    k.off = V3(0, k.a.y - A.y, 0)
                    k.offV = .zero
                } else {
                    // Air starts at u = 0. A settling step already advanced u by
                    // dt / dur, so its velocity term carries the first picture.
                    k.off = k.a - A
                    if !recovering || k.way == .air { k.off += k.v * dt }
                    k.offV = k.way == .air ? k.v - vW : k.v
                    k.T = k.way == .air ? k.whole / max(gait.beat, 0.3) : k.dur
                }
                // The heel goes on rising in the moment it leaves, or the toes jump ahead.
                k.offQ = (k.way == .air && flown == 0 ? Motion.turn(k.om * dt) : I) * k.q * R.inverse
                k.offT = k.t * T.inverse
                k.w = 1
                if k.offQ.real < 0 { k.offQ = simd_quatf(vector: -k.offQ.vector) }
                if k.offT.real < 0 { k.offT = simd_quatf(vector: -k.offT.vector) }
            }
            switch k.way {
            case .plant:
                k.w *= fresh ? 1 : exp(-22 * dt)
                if k.w < 0.002 { k.w = 0 }
            case .air: k.w = 1 - smooth(0, 0.8, k.u)
            case .step: k.w = 1 - smooth(0, 1, k.u)
            }
            if k.w > 0 {
                if k.way == .air {
                    let x = min(k.u / 0.7, 1), y = min(k.u / 0.45, 1), ax: Float = (1 - x) * (1 - x), ay: Float = (1 - y) * (1 - y),
                        wx: Float = ax * (1 + 2 * x), wy: Float = ay * (1 + 2 * y), vx: Float = k.T * 0.7 * x * ax,
                        vy: Float = k.T * 0.45 * y * ay
                    A += k.off * V3(wx, wy, wx) + k.offV * V3(vx, vy, vx)
                } else {
                    A += k.off * k.w
                    if k.way == .plant {
                        let d = (R.act(k.rel) - (simd_slerp(I, k.offQ, k.w) * R).act(k.rel)) * S
                        A += V3(d.x, 0, d.z)
                    }
                    if k.way == .step { A += k.offV * (k.T * k.u * (1 - k.u) * (1 - k.u)) }
                }
                R = simd_slerp(I, k.offQ, k.w) * R
                T = simd_slerp(I, k.offT, k.w) * T
            }
            // who walks on never draws a foot back over the ground after it has left it, also when this step was shorter than the recorded one
            if k.way == .air {
                let l = limbs.legs[i], v = simd_length(vel),
                    tip = xz(A + (R.act(g.pivot[l.toe] - g.pivot[l.foot]) + (R * T).act(V3(sin(l.turn), 0, cos(l.turn)) * 0.072)) * S)
                if fresh {
                    k.left = tip
                } else if v > 0.2 && k.u < 0.6 {
                    let d = vel / v, e = simd_dot(k.left - tip, d)
                    if e > 0 {
                        let w: Float = e * smooth(0.2, 0.6, v) * (1 - smooth(0.3, 0.6, k.u)) * (1 - gait.run)
                        A += V3(d.x, 0, d.y) * w
                    }
                }
            }
            // Keep the lower street as the pivot height. Only the tread still on the lip can hold the foot up.
            if k.way == .plant && k.from - k.p.y > 0.05 {
                let h = contact(i, A, R, T, S, street).gap
                A.y -= h > 0 ? h * (1 - k.w) : h
            }
            aim[i] = A
            turnTo[i] = R
            toes[i] = T
            s[i] = k
        }
        // a shoe on its way goes neither through the ground nor into the face of a step: the toes stay back until they are high enough
        for i in 0..<2 where s[i].way != .plant {
            let l = limbs.legs[i], R = turnTo[i], T = R * toes[i], ball = g.pivot[l.toe] - g.pivot[l.foot],
                fd = V3(sin(l.turn), 0, cos(l.turn)), joint = aim[i] + R.act(ball) * S,
                tip = joint + T.act(fd * 0.072 + V3(0, gap - g.pivot[l.toe].y, 0)) * S, back = aim[i] + R.act(heel[i]) * S
            var d: Float = 0, up: Float = 0
            // and on its way it passes a finger's breadth above it: a tip that only just does not go through scrapes along the ground
            // (the first step after a key a little more: whoever plays sees at once that it did something)
            let first: Float = told != nil && since < 0.45 ? 0.009 : 0,
                clear: Float =
                    s[i].way == .air
                    ? (0.015 + first * (1 - smooth(0.35, 0.65, s[i].u))) * S * smooth(-0.05, 0.09, s[i].u)
                        * (1 - smooth(0.66, 0.92, s[i].u)) : 0
            let early = s[i].way == .air && s[i].u < 0.45, q = xz(T.act(fd)) * 0.02, w = V2(q.y, -q.x) * 1.4, low = tip.y
            // no step there to stay behind: up it goes, or the tip dives into the level ground
            for e in [q + w, q - w] {
                let a = xz(tip) + e, f = street(a) - low
                var z = early && f > 0.03 ? d : 0.18
                while z < 0.18 && street(a - xz(t3) * z) - low > 0.03 { z += 0.03 }
                if z < 0.18 { d = z } else if f < 0.09 { up = max(up, f + clear) }
            }
            do {
                let p = joint + R.act(V3(0, gap - g.pivot[l.toe].y, 0)) * S, f = street(xz(p)) - p.y
                if f < 0.09 { up = max(up, f + clear) }
            }
            s[i].hold = max(d >= 0.18 ? 0 : d, s[i].hold * exp(-14 * dt))
            if s[i].hold > 1e-3 { aim[i] -= t3 * s[i].hold }
            let hb = street(xz(back)) - back.y
            if hb < 0.09 { up = max(up, hb + clear) }
            if up > 0 { aim[i].y += up }
        }
        // one leg does not go through the other: a foot in the air goes round the outside of the one that stands
        for i in 0..<2 {
            if s[i].way == .plant {
                s[i].out = 0
                s[i].more = 0
                continue
            }
            let d = own(aim[i]) - own(aim[1 - i]), side: Float = i == 0 ? 1 : -1, lat = (d.x * cos(hips) - d.z * sin(hips)) * side,
                along = d.x * sin(hips) + d.z * cos(hips), room: Float = 0.085 + 0.045 * smooth(1.5, 5, abs(told?.rate ?? spin)),
                to = min(max(room - lat, 0), 0.32) * (1 - smooth(0.10, 0.32, abs(along))) + s[i].more
            s[i].out += (to - s[i].out) * (1 - exp(-40 * dt))
            if s[i].out > 1e-4 { aim[i] += Q.act(V3(cos(hips), 0, -sin(hips)) * (side * s[i].out * S)) }
        }

        for i in 0..<2 where s[i].way != .plant {
            // Make the last adjustment to a kerb while the shoe is still up. A planted foot may never drift to a better spot.
            if s[i].way == .air && s[i].u > 0.70 {
                let l = limbs.legs[i], R = turnTo[i], f = R.act(V3(sin(l.turn), 0, cos(l.turn))),
                    nose = xz(f) / max(simd_length(xz(f)), 1e-3)
                // Where the ankle will be when the shoe rolls flat about the first point of contact.
                let rel = f.y > 0 ? heel[i] : g.pivot[l.toe] - g.pivot[l.foot], flat = rot(atan2(f.x, f.z) - l.turn, V3(0, 1, 0))
                let p = xz(aim[i] + (R.act(rel) - flat.act(rel)) * S)
                if !level(p, nose),
                    let q = Motion.spots.first(where: {
                        abs($0.x) < 0.16 && abs($0.y) < 0.11 && level(p + xz(t3) * $0.x + xz(r3) * ($0.y * (i == 0 ? 1 : -1)), nose)
                    })
                {
                    let d = t3 * q.x + r3 * (q.y * (i == 0 ? 1 : -1))
                    aim[i] += d * smooth(0.70, 0.95, s[i].u)
                }
            }
            hold(i, &aim[i], turnTo[i], toes[i], g, S, street, dt)
        }

        // hips: over the feet when standing, along with the recording when walking
        let on = stand.on, stood = (0..<2).map { i in own(s[i].way == .plant ? s[i].p : (s[i].way == .step ? goal[i].0 : aim[i])) },
            a = stood[0], b = stood[1],
            carry: Float = s[0].way == .step ? -0.55 : (s[1].way == .step ? 0.55 : clampf(stand.load, -1, 1) * 0.84), mid = (a + b) / 2,
            over =
                V3(
                    clampf(mid.x + (a.x - b.x) * 0.5 * carry, -0.13, 0.13), 0,
                    clampf(mid.z + (a.z - b.z) * 0.5 * carry - 0.004, -0.13, 0.13) - st.lean / S) + stand.drift, r0 = g.spot(0)
        sway += (over * on + V3(0, 0, 0) - sway) * (1 - exp(-7 * dt))
        let shift = moving ? sway : sway - V3(r0.x, 0, r0.z) * on
        let ahead = V3(clampf(sin(roll.x) * 0.9, -0.12, 0.12), 0, clampf(sin(ankles.x - 0.4 * cruise) * 0.9, -0.05, 0.10) + thrust.x)
        do {
            let a = told?.acc ?? (dt > 1e-4 ? headingVec(face) * push : V2(0, 0)), v = vel + carryV, l = simd_length(v),
                d = l > 0.05 ? v / l : V2(0, 0), slow = min(simd_dot(a, d), 0)
            carryV -= d * (slow * dt * 0.34)
            let n = 2
            for _ in 0..<n {
                let h = min(dt, 0.05) / Float(n)
                carryV += (carryOn * -46 - carryV * 9.0) * h
                carryOn += carryV * h
            }
            let far = simd_length(carryOn)
            if far > 0.10 { carryOn *= 0.10 / far }
            dip.v += slow * dt * 0.16
        }
        let onward = iQ.act(V3(carryOn.x, 0, carryOn.y)) / S
        g.slide(V3(shift.x, 0, shift.z) + ahead + onward)
        if moving {
            let v = max(len(vel), (told?.goal ?? 0) * 0.8), most = gait.back ? 0.38 : max(0.42, gait.trail(v) / S + 0.04)
            var need: Float = 0
            for i in 0..<2 where s[i].way == .plant {
                let w = gait.window(i)
                need = max(need, -along(own(s[i].p), g.spot(0)) + v / S * max(w.1 - w.0 - s[i].c, 0) / max(gait.beat, 0.3))
            }
            let q = clampf(need / most, 1, 1.8)
            gait.hurry += (q - gait.hurry) * (1 - exp(-(q > gait.hurry ? 60 : 5) * dt))
        }
        // as high as the ground under the feet that carry
        var sum: Float = 0, k: Float = 0
        for i in 0..<2 where s[i].way == .plant {
            let h = simd_length(V2(own(s[i].p).x, own(s[i].p).z) - V2(g.spot(0).x, g.spot(0).z)), w = max(0.08, 1 - h / 0.6)
            sum += w
            k += w * (s[i].p.y - road(xz(s[i].p)))
        }
        if sum > 0 { rise.pull(k / sum, 11 + len(vel) * 1.2, 1, dt) }
        let up = (road(xz(B)) + rise.x - B.y) / S - gait.low * (1 - on) - gap + dip.x - 0.035 * guarded - 0.19 * stand.fold
        g.slide(V3(0, up, 0))
        // and never higher than the legs reach
        // the knee takes the weight
        let calm: Float = moving ? (1 - smooth(1.9, 3.0, len(vel))) * smooth(0.5, 1.0, len(vel)) : 0, cap: Float = mix(0.990, 0.996, calm)
        func give(_ i: Int) -> Float {
            let c = s[i].c
            return calm <= 0 || c > 0.4 ? 0 : 0.015 * calm * smooth(0, 0.08, c) * (1 - smooth(0.17, 0.36, c))
        }
        // a foot far behind does not pull the hips down: its heel comes up, and then it has to go
        var most: Float = 9, deep: Float = 0
        let O = (0..<2).map { own(aim[$0]) }
        for i in 0..<2 {
            let l = limbs.legs[i], h = g.spot(l.thigh), q = V2(O[i].x - h.x, O[i].z - h.z),
                L =
                    (l.a + l.b)
                    * (s[i].way == .plant ? (on > 0.5 ? (carry * (i == 0 ? 1 : -1) > 0.2 ? 0.996 : 0.9985) : cap - give(i)) : 0.999)
            var y = O[i].y + max(L * L - simd_length_squared(q), 0.02).squareRoot() - h.y
            if s[i].way == .air && s[i].u > 0.12 {
                if s[i].u < 0.45 { continue }
                y += (1 - smooth(0.45, 0.92, s[i].u)) * 0.30
            }
            if s[i].way == .air { deep = max(deep, clampf((s[i].from - s[i].to) / S, 0, 0.12)) }
            if s[i].way == .plant && along(O[i], h) > 0.10 { deep = max(deep, 0.08) }
            if s[i].way == .plant && moving {
                let t: Float = -along(O[i], h)
                y +=
                    0.015 * calm * smooth(0.22, 0.45, s[i].c) * smooth(0, 0.12, t) + 0.10 * smooth(0.32, 0.54, t)
                    + (since < 1.1 ? 0.030 * smooth(0.12, 0.34, t) : 0)
            }
            most = min(most, y)
        }
        // a start may take the hips 3 cm down, not more, as long as the legs reach
        let here = g.spot(0).y - (road(xz(B)) + rise.x - B.y) / S,
            sunk = moving && since < 1.1 ? max(tallest - 0.030 / S - here, 0) * (1 - smooth(0.8, 1.1, since)) : 0
        let tall: Float = 0.03 * calm + sunk,
            want = most > 8 ? 0 : (on > 0.5 ? clampf(most, -0.20, 0.05) : clampf(most, -0.13 - deep, tall))
        low += clampf(
            (want - low) * (1 - exp(-(want < low ? 26 : 12 + 25 * calm) * dt)), -mix(0.55, 0.9, smooth(1.8, 3.2, len(vel))) * dt,
            mix(0.7, 1.0, smooth(1.8, 3.2, len(vel))) * dt)
        g.slide(V3(0, low, 0))
        if !moving && on > 0.9 { tallest = here + low }
        for i in 0..<2 {
            let l = limbs.legs[i], h = g.spot(l.thigh), full: Float = l.a + l.b
            var reach: Float = full * 0.9985
            if moving && s[i].way == .plant {
                let win = gait.window(i)
                let x: Float = s[i].c / max(win.1 - win.0, 0.1)
                let k: Float = smooth(0.66, 1, x) * calm
                reach -= full * 0.028 * k
            }
            var P = O[i], R = turnTo[i], T = toes[i]
            // Descend over the landing spot. Shortening the leg along its axis would pull the heel back into the kerb.
            let down =
                s[i].way == .air
                ? s[i].u > 0.75 && s[i].from - s[i].to > 0.05 : s[i].way == .plant && s[i].from - s[i].p.y > 0.05 && s[i].w > 0
            if down {
                let d = xz(h - P), drop = sqrt(max(0, reach * reach - simd_length_squared(d)))
                P.y = max(P.y, h.y - drop)
            } else if s[i].way == .plant && simd_distance(h, P) > reach && along(P, h) < 0.10 {
                let sg: Float = gait.back ? -1 : 1
                var x = max(s[i].up * sg, 0), step: Float = 0.14, fit = false
                for _ in 0..<13 {
                    x += step
                    let o = flat(i, s[i].p, s[i].yaw, s[i].tilt, x * sg, g, S)
                    P = own(o.0)
                    R = o.1
                    T = o.2
                    if s[i].from - s[i].p.y > 0.05 { P.y -= contact(i, o.0, R, T, S, street).gap / S }
                    // the heel comes up when the leg is too short, and then the foot has to go
                    let ok = simd_distance(h, P) <= reach
                    if ok { fit = true }
                    if fit { step = (ok ? -0.5 : 0.5) * abs(step) } else if x > (gait.back ? 0.45 : 1.0) { break }
                }
                if simd_distance(h, P) > full * 0.9985 + 0.01 || x > (gait.back ? 0.40 : 0.86) { s[i].u = -1 }
            }
            limbs.put(g, i, P, iQ * R, T, soft: s[i].way == .air ? smooth(0, 0.2, s[i].u) * (1 - smooth(0.5, 0.8, s[i].u)) : 0)
        }
        // the shins as they are now: what is still too close is made up for in the next picture
        for i in 0..<2 where s[i].way != .plant {
            let a = limbs.legs[i], b = limbs.legs[1 - i], K = g.spot(a.calf), P = g.spot(a.foot), k = g.spot(b.calf), p = g.spot(b.foot),
                (l, u, w) = Limbs.gap(K, P, k, p)
            var miss: Float = 0
            if l < 0.085 {
                let d = mix3(K, P, u) - mix3(k, p, w)
                miss = clampf(0.085 - (d.x * cos(hips) - d.z * sin(hips)) * (i == 0 ? 1 : -1), 0, 0.10)
            }
            s[i].more = miss > 0 ? min(s[i].more + miss * 0.8, 0.22) : s[i].more * exp(-9 * dt)
        }
    }

    // The next step must start from the shoe that was drawn, including any limit on its turn.
    func remember(_ g: Rig, _ base: Node, _ S: Float, _ dt: Float, settling: Bool = false) {
        let Q = base.simdOrientation
        for i in 0..<2 {
            let l = limbs.legs[i], a = base.simdPosition + Q.act(g.spot(l.foot) * S), q = g.turn(l.foot)
            // The rise carries the ankle between two poses. Its displacement
            // is not a push off the ground for the following step.
            let jump = a - s[i].a
            s[i].v = !settling && fly == nil && dt > 1e-4 && simd_length(jump) < 0.5 ? jump / dt : .zero
            s[i].om = settling ? .zero : Motion.rate(s[i].q, Q * q, dt)
            s[i].a = a
            s[i].q = Q * q
            s[i].t = q.inverse * g.turn(l.toe)
        }
    }
}

extension Limbs {
    /// how far two straight pieces of bone are apart at their closest, and where that is on each (0...1)
    static func gap(_ a: V3, _ b: V3, _ c: V3, _ d: V3) -> (Float, Float, Float) {
        let u = b - a, v = d - c, w = a - c, uu = simd_dot(u, u), uv = simd_dot(u, v), vv = simd_dot(v, v), uw = simd_dot(u, w),
            vw = simd_dot(v, w), D = uu * vv - uv * uv
        var s: Float = D < 1e-8 ? 0 : clampf((uv * vw - vv * uw) / D, 0, 1), t: Float = (uv * s + vw) / max(vv, 1e-8)
        if t < 0 {
            t = 0
            s = clampf(-uw / max(uu, 1e-8), 0, 1)
        } else if t > 1 {
            t = 1
            s = clampf((uv - uw) / max(uu, 1e-8), 0, 1)
        }
        return (simd_distance(a + u * s, c + v * t), s, t)
    }
    static func apart(_ a: V3, _ b: V3, _ c: V3, _ d: V3) -> Float { gap(a, b, c, d).0 }
    /// how far the ankle may be from the hip. A knee that comes out of a straight leg would snap; `soft` lets it give a little before that
    @inline(__always) static func stretch(_ x: Float, _ L: Float, _ soft: Float) -> Float {
        let D = clampf(x, 0.16, L * 0.9992), g: Float = 0.04
        if soft <= 0 { return D }
        let over: Float = D / L - 1 + g
        if over <= 0 { return D }
        let fall: Float = g * exp(-over / g), E: Float = L * (1 - fall)
        return D + (E - D) * soft
    }
    /// puts an ankle at `p` with the foot turned to `q` and the toes `t` against it; the knee stays in the plane it is in and follows the foot half way
    func put(_ g: Rig, _ k: Int, _ p: V3, _ q: simd_quatf, _ t: simd_quatf, soft: Float = 0, follow: Bool = true) {
        let l = legs[k], S = g.spot(l.thigh), K0 = g.spot(l.calf), P0 = g.spot(l.foot), F = V3(sin(l.turn * 0.5), 0, cos(l.turn * 0.5)),
            kf = g.turn(l.thigh).act(F), v = p - S, D: Float = Limbs.stretch(simd_length(v), l.a + l.b, soft), d = simd_normalize(v),
            d0 = simd_normalize(P0 - S)
        func flat(_ v: V3, _ d: V3) -> V3 { v - d * simd_dot(v, d) }
        let hang = simd_quatf(from: d0, to: d), m0 = flat(K0 - S, d0) + simd_normalize(flat(kf, d0) + V3(0, 0, 1e-4)) * 0.03
        var e = flat(hang.act(m0), d)
        e = simd_normalize(e)
        // toes that point elsewhere take the knee with them
        let a0 = g.turn(l.foot).act(V3(sin(l.turn), 0, cos(l.turn))), a1 = q.act(V3(sin(l.turn), 0, cos(l.turn)))
        if follow && abs(a0.y) < 0.85 && abs(a1.y) < 0.85 {
            let w = clampf(wrapPi(atan2(a1.x, a1.z) - atan2(a0.x, a0.z)), -1.4, 1.4) * 0.5 * min(1, (0.85 - max(abs(a0.y), abs(a1.y))) * 4)
            e = rot(w * d.y, d).act(e)
        }
        let c = clampf((l.a * l.a + D * D - l.b * l.b) / (2 * l.a * D), -1, 1),
            K = S + d * (l.a * c) + e * (l.a * (1 - c * c).squareRoot()), P = S + d * D, u0 = simd_normalize(K0 - S),
            u1 = simd_normalize(K - S), w0 = simd_normalize(P0 - K0), w1 = simd_normalize(P - K), bend0 = simd_normalize(flat(m0, d0))
        g.set(l.thigh, Limbs.basis(u1, e) * Limbs.basis(u0, bend0).inverse * g.turn(l.thigh), S)
        g.set(l.calf, Limbs.basis(w1, e) * Limbs.basis(w0, bend0).inverse * g.turn(l.calf), K)
        g.set(l.foot, q, P)
        let Z = P + q.act(g.pivot[l.toe] - g.pivot[l.foot])
        g.set(l.toe, q * t, Z)
        if let n = l.nub { g.set(n, q * t, Z + (q * t).act(g.pivot[n] - g.pivot[l.toe])) }
    }
}

import Foundation
import simd

/// What lies under a wheel: the lower ground, whatever stands on it beside or below the wheel (pavement, lawn, next stair), and where the edge between the two runs.
struct Under {
    // height of the lower ground; how far the upper one stands above it here (0.16 for a pavement, less where the kerb is dropped, 0 where there is none)
    var h: Float = 0, up: Float = 0
    var kerb: Float = 99, n = V2(0, 1)  // distance to the edge, positive on the lower side; direction across it, upwards
    var grip: Float = 1, rough: Float = 0  // 1 dry asphalt; 0 smooth, 1 setts: only two wheels feel it
    /// how high a wheel stands (radius, half width, direction): a round tyre meets the edge of the kerb before its middle gets there, and rolls up over it; as long as its flank is on the edge it stays up
    @inline(__always) func contact(_ R: Float, _ W: Float, _ f: V2) -> Float {
        if up <= 0.001 { return h }
        let d = flank(W, f)
        if d <= 0 { return h + up }
        let q = d / max(abs(simd_dot(f, n)), 0.05)
        return q >= R ? h : h + max(0, up - (R - (R * R - q * q).squareRoot()))
    }
    /// from the edge to the nearest side of the tyre
    @inline(__always) func flank(_ W: Float, _ f: V2) -> Float { kerb - W * abs(cross2(f, n)) }
}

/// How one kind of vehicle rides and holds the road. Lengths in metres, accelerations in m/s2, angles in radians.
struct Ride {
    var acc: Float  // pull of the engine at standstill
    var cg: Float, h: Float  // where the weight sits: share of the wheelbase behind the front axle, height
    var hz: Float, damp: Float, bar: Float  // body on its springs: swings a second, damping (1 = none left), extra stiffness against roll
    var mu: Float, pf: Float, pr: Float  // grip on dry asphalt in g; slip angle where the front and the rear tyres hold best
    var brake: Float, front: Float  // hardest braking; share of the engine's pull on the front wheels
    // turning inertia against that of a box; how fast the wheel is turned (full lock per second); how much the car helps to catch a slide
    var turn: Float, quick: Float, help: Float
    var back: Float  // top speed in reverse
    var bite: Float = 1  // how much better the driven tyres hold forwards than sideways
    static let all: [Kind: Ride] = [
        .hatch: Ride(
            acc: 6.6, cg: 0.42, h: 0.50, hz: 1.75, damp: 0.60, bar: 0.70, mu: 1.00, pf: 0.092, pr: 0.092, brake: 8.5, front: 0.8,
            turn: 0.70, quick: 7.4, help: 0.8, back: 8.0),
        .sedan: Ride(
            acc: 6.6, cg: 0.47, h: 0.52, hz: 1.68, damp: 0.64, bar: 1.0, mu: 0.94, pf: 0.112, pr: 0.084, brake: 8.4, front: 0.6, turn: 0.84,
            quick: 5.8, help: 1.0, back: 8.0),
        .sport: Ride(
            acc: 10.5, cg: 0.54, h: 0.42, hz: 2.05, damp: 0.72, bar: 0.55, mu: 1.24, pf: 0.086, pr: 0.080, brake: 10.4, front: 0.22,
            turn: 0.74, quick: 8.0, help: 0.31, back: 9.0, bite: 1.32),
        .van: Ride(
            acc: 5.4, cg: 0.48, h: 0.80, hz: 1.55, damp: 0.60, bar: 0.62, mu: 0.84, pf: 0.115, pr: 0.090, brake: 7.5, front: 0.9,
            turn: 0.85, quick: 5.2, help: 1.0, back: 7.0),
        .taxi: Ride(
            acc: 6.6, cg: 0.45, h: 0.52, hz: 1.62, damp: 0.64, bar: 1.05, mu: 0.90, pf: 0.120, pr: 0.084, brake: 8.2, front: 0.8,
            turn: 0.88, quick: 5.3, help: 1.0, back: 8.0),
        .police: Ride(
            acc: 7.9, cg: 0.47, h: 0.50, hz: 1.80, damp: 0.66, bar: 0.80, mu: 1.12, pf: 0.095, pr: 0.084, brake: 9.2, front: 0.4,
            turn: 0.76, quick: 7.2, help: 0.9, back: 9.0),
        .bus: Ride(
            acc: 3.2, cg: 0.56, h: 1.10, hz: 1.15, damp: 0.88, bar: 0.94, mu: 0.72, pf: 0.110, pr: 0.090, brake: 6.6, front: 0.0,
            turn: 0.80, quick: 4.0, help: 1.0, back: 5.0),
        .scooter: Ride(
            acc: 6.8, cg: 0.55, h: 0.56, hz: 2.00, damp: 0.75, bar: 0.00, mu: 0.98, pf: 0.090, pr: 0.080, brake: 8.0, front: 0.0,
            turn: 1.30, quick: 6.5, help: 1.0, back: 4.5)
    ]
}

extension Chassis {
    /// What all vehicles of a kind have in common: where the wheels are and what they carry.
    final class Frame {
        let kind: Kind, spec: Spec, ride: Ride, n: Int
        // right, forward, from the middle of the car, which is where `pos` and `vel` are taken; part of the weight on each
        let wheels: [V2], share: [Float]
        // axles in front of and behind the centre of gravity, which lies e in front of the middle
        let a: Float, b: Float, e: Float, L: Float
        let k2: Float, w2: Float, c2: Float, iy: Float, ix: Float  // turning inertia; springs and dampers; inertia nose up and sideways
        // seen from above; width of a tyre; two wheels: how far the round tyre lifts the bike for every 0.05 rad it leans
        lazy var shape = Outline.of(kind)
        var tyre: Float = 0.2, crown: [Float] = []
        var half: Float { flank > 0 ? flank : kind == .scooter ? 0.03 : tyre * 0.45 }
        var flank: Float = 0  // half the width of the tyre as the model has it, 0 while it is not known
        func lift(_ lean: Float) -> Float {
            if crown.isEmpty { return 0 }
            let x = min(abs(lean) / 0.05, Float(crown.count) - 1.001), i = Int(x)
            return mix(crown[i], crown[i + 1], x - Float(i))
        }
        init(_ k: Kind, _ at: [V3]? = nil) {
            kind = k
            ride = Ride.all[k]!
            var s = Spec.all[k]!
            s.acc = ride.acc
            s.grip = ride.mu * Chassis.g
            if let at {
                s.wheelR = at[0].y
                s.base = at[0].z - at[at.count - 1].z
            }
            spec = s
            let B = s.base / 2, x = s.W / 2 - 0.12
            wheels =
                at.map { $0.map { V2(-$0.x, $0.z) } }
                ?? (k == .scooter ? [V2(0, B), V2(0, -B)] : [V2(-x, B), V2(x, B), V2(-x, -B), V2(x, -B)])
            n = wheels.count
            k2 = (s.L * s.L + s.W * s.W) / 12 * ride.turn
            let F = wheels[0].y
            L = F - wheels[n - 1].y
            a = ride.cg * L
            b = L - a
            e = F - a
            let f = b / L, r = a / L
            share = k == .scooter ? [f, r] : [f / 2, f / 2, r / 2, r / 2]
            w2 = pow(2 * .pi * ride.hz, 2)
            c2 = 2 * ride.damp * 2 * .pi * ride.hz
            iy = a * b * 1.05 + 0.1
            ix = pow(0.40 * s.W, 2)
        }
        #if !BENCH
            var cycle: Outline.Parts?
            static let all = Dictionary(
                uniqueKeysWithValues: Kind.allCases.map { k in
                    let f = Frame(k, CarModels.wheelPos(k))
                    f.tyre = CarModels.tyre(k)
                    return (k, f)
                })
        #endif
        /// how far the front wheels turn at a speed: the full lock when parking; from about 25 km/h on just enough to use all the grip there is, so that a key held down corners as hard as the car can and no harder
        /// Two wheels: the angle that belongs to the deepest lean, so that a key held down lays the bike right over and half a key lays it half over
        /// `bite`: how much more than its lean the bike turns, see Chassis.bite
        func lock(_ v: Float, _ bite: Float = 1) -> Float {
            let u = max(abs(v), 0.1)
            if n == 2 { return min(spec.steer, atan(L * Chassis.deep * bite / (u * u))) }
            return min(spec.steer, atan(spec.base * ride.mu * Chassis.g * 0.92 / (u * u)) + ride.pf * 0.55)
        }
    }

}

/// Everything a car knows about its own movement. One step is 1/120 s, always; pictures are drawn between two steps.
struct Chassis {
    static let h: Float = 1 / 120, g: Float = 9.81
    var of: Frame
    // yaw: heading per second, left positive, as everywhere in the game
    var pos = V2(0, 0), vel = V2(0, 0), heading: Float = 0, yaw: Float = 0
    // the body: height at the centre of gravity, nose up, right side down
    var z: Float = 0, vz: Float = 0, pitch: Float = 0, vp: Float = 0, roll: Float = 0, vr: Float = 0
    // between which pitch and which roll it has lately been: at the top of a bus a little of it is a lot, and what it leans against must not lose it at every nod
    var sway = V4(0, 0, 0, 0)
    // front wheels, right positive; what the body feels; slip against the best one; how loud the tyres are
    var steer: Float = 0, ax: Float = 0, ay: Float = 0, slipF: Float = 0, slipR: Float = 0, skid: Float = 0
    // two wheels: leaning to the left, how fast; how far the front wheel is turned; lying on its side
    var lean: Float = 0, vl: Float = 0, bars: Float = 0, fallen = false
    // two wheels: the pull of the engine, which needs a moment to build up; how far the tail has slid out, to the left positive, and how fast; clock of the small balancing; a knock in the bars and how fast it moves; how long a slide has been past saving; somebody sits on it; and that is the player
    var gas: Float = 0, tail: Float = 0, vt: Float = 0, beat: Float = 0, jolt = V2(0, 0), lost: Float = 0, crew = false, own = false
    // two wheels: the push at the bars that starts the roll; how far a kerb still turns the nose, and how fast it does; whether it goes up a kerb (1) or along it (-1), and how long that still counts; a moment in which the rider only holds on; how far round it has swung with the rear wheel locked; how much further the nose may go down after a blow, and a moment after it; the pull that tips the bike forward and back, a tenth of a second late, for a fork is soft; steps of the feet at walking pace; a moment after each wheel met a kerb; which way out of the last thing it ran into; how hard the rider comes off; the small unevenness under each wheel, now and a step ago
    var twist: Float = 0, veer: Float = 0, swing: Float = 0, kerbWay: Float = 0, kerbLeft: Float = 0, daze: Float = 0, whirl: Float = 0,
        stoop: Float = 0, rocked: Float = 0, dive: Float = 0, pace: Float = 0, edge = V2(0, 0), out = V2(0, 0), flung: Float = 0,
        bent: Float = 0, uneven = V2(0, 0), rut = V2(0, 0)
    /// for each wheel: height of the ground, the same a step ago, spring, turns
    var ground = SIMD4<Float>(repeating: 0), last = SIMD4<Float>(repeating: 0), travel = SIMD4<Float>(repeating: 0),
        spin = SIMD4<Float>(repeating: 0)
    // seconds without ground; how steep it is to the right and ahead; a moment after touching something, how far in front and behind; 1 while the hand brake is on, gone half a second later; a moment after another car pushed it with nobody inside; how much higher round wheels stand on a hill; the last thing it touched is no wider than a post; how fast it really got on lately while it touches something
    var air: Float = 0, slope = V2(0, 0), scrape: Float = 0, front: Float = 0, rear: Float = 0, loose: Float = 0, shoved: Float = 0,
        tilt: Float = 0, narrow = false, flow: Float = 0
    var corner: Float = 0  // how far to the right a post touches the tail
    let near = Nearby()
    init(_ f: Frame) { of = f }
    var fwd: V2 { headingVec(heading) }
    /// height of the middle of the car
    var mid: Float { z - of.e * pitch }

    /// puts it down where it stands, without a drop
    mutating func settle(_ soil: (V2) -> Under) {
        let f = fwd, r = perp(f), n = of.n, W = of.wheels
        for i in 0..<n { ground[i] = soil(pos + r * W[i].x + f * W[i].y).contact(of.spec.wheelR, of.half, f) }
        last = ground
        slope = .zero
        tilt = 0
        air = 0
        let m = n / 2, hf = (ground[0] + ground[m - 1]) / 2, hr = (ground[m] + ground[n - 1]) / 2
        pitch = (hf - hr) / of.L
        roll = n == 4 ? ((ground[0] + ground[2]) - (ground[1] + ground[3])) / (4 * W[1].x) : 0
        z = hf - (W[0].y - of.e) * pitch
        vz = 0
        vp = 0
        vr = 0
        sway = V4(pitch, pitch, roll, roll)
        for i in 0..<n { travel[i] = ground[i] - (z + (W[i].y - of.e) * pitch - W[i].x * roll) }
        let up = max(0, travel.max() - 0.15)
        z += up
        for i in 0..<n { travel[i] = max(-0.11, travel[i] - up) }
    }

    /// how much a tyre holds at a slip angle, 1 at the best one: straight at first, rounded at the top, and only a little less when it slides, so that a slide can be caught
    @inline(__always) static func hold(_ s: Float) -> Float {
        let x = abs(s)
        return (x < 1 ? 0.5 * x * (3 - x * x) : 1 - 0.16 * (1 - exp((1 - x) * 0.6))) * (s < 0 ? -1 : 1)
    }

    /// `pull`: -1...1 as in Vehicle.throttle, `want`: angle of the front wheels asked for
    mutating func step(_ pull: Float, _ want: Float, _ hand: Bool, _ soil: (V2) -> Under) {
        let h = Chassis.h, g = Chassis.g, F = of, L = F.L, a = F.a, b = F.b, e = F.e, k2 = F.k2, n = F.n, R = F.spec.wheelR
        let f = fwd, r = perp(f)
        // turning right; forward and to the right, at the centre of gravity
        var o = -yaw, u = simd_dot(vel, f), w = simd_dot(vel, r) + e * o
        // what will be under the wheels at the end of this step
        let to = pos + vel * h
        var grip: Float = 0, hF: Float = 0, hR: Float = 0, hl: Float = 0, hr: Float = 0
        last = ground
        let W = F.half
        var rub = SIMD4<Float>(repeating: 0), rx = rub, ry = rub  // tyres that scrape along a kerb: how deep, which way out
        // where the front wheels point; how far a leaning wheel reaches over a kerb, for its height
        let ahead = f * cos(bars) + r * sin(bars), over = n == 2 && !fallen ? r * -tan(clampf(lean, -0.8, 0.8)) : V2(0, 0)
        // a round tyre that leans stands beside its middle: on a hill that is another height
        let foot =
            n == 2 && !fallen && abs(lean) > 0.1
            ? r * (lean > 0 ? -10 : 10) * (F.lift(abs(lean) + 0.05) - F.lift(abs(lean) - 0.05)) : V2(0, 0)
        for i in 0..<n {
            let x = F.wheels[i].x, y = F.wheels[i].y
            let p = to + r * x + f * y
            var q = soil(p)
            if foot != V2(0, 0) { q.h += City.town == nil ? City.ground(p + foot) - City.ground(p) : soil(p + foot).h - q.h }
            grip += q.grip * F.share[i]
            let f = y > 0 ? ahead : f
            if q.up > 0.05 && q.kerb > 0 { q.kerb = max(0, q.kerb - max(0, simd_dot(over, q.n) * q.up)) }
            ground[i] = q.contact(R, W, f)
            if n == 2 {
                rut[i] = uneven[i]
                uneven[i] = Chassis.grain(p, q.rough)
            }
            // round a corner of the kerb, or beside a dropped one, the tyre meets another part of it first
            if q.kerb > -R && q.kerb < R + W {
                for t in [R * 0.8, -R * 0.8] {
                    var e = soil(to + r * x + fwd * y + f * t)
                    if e.up > 0.001 && (simd_dot(e.n, q.n) < 0.98 || e.up > q.up + 0.01) {
                        e.kerb += t * simd_dot(f, e.n) - max(0, simd_dot(over, e.n) * e.up)
                        ground[i] = max(ground[i], e.contact(R, W, f))
                    }
                }
            }
            // where a pavement comes down to a crossing the tyre rests on its highest part
            if q.kerb <= W && q.up > 0.001 && q.up < 0.155 {
                let s = V2(f.y, -f.x)
                for t in [s * W, s * -W, f * R * 0.3, f * R * -0.3] {
                    let e = soil(to + r * x + fwd * y + t)
                    if e.kerb <= 0 { ground[i] = max(ground[i], e.h + e.up) }
                }
            }
            // at a flat angle and without a push a tyre does not climb a kerb, it rubs along it
            let mine = own && n == 2 && !fallen, near = q.flank(W, f), slant = abs(simd_dot(f, q.n))
            if mine { decide(i, q, near) }
            if q.up > 0.07, q.kerb > 0, last[i] < q.h + q.up * 0.4, mine ? kerbWay < 0 : slant < 0.34,
                near < (mine ? max(0.004, R * slant) : 0.004)
            {
                let arm = r * x + fwd * y, m = simd_dot(vel + V2(arm.y, -arm.x) * yaw, q.n)
                if m < (mine ? 99 : 1.1) && near > (mine ? -0.16 : -0.02) {
                    ground[i] = q.h
                    rub[i] = max(0.0001, -near)
                    rx[i] = -q.n.x
                    ry[i] = -q.n.y
                    if mine { graze(i, q, m, &u) }
                }
            }
            if mine {
                edge[i] = max(0, edge[i] - h)
                if rub[i] == 0, q.up > 0.07, q.kerb > -R, edge[i] == 0, last[i] < q.h + q.up * 0.25, ground[i] > q.h + 0.002 {
                    climb(i, q, &u, &w)
                }
            }
            if y > 0 { hF += q.h } else { hR += q.h }
            if x > 0 { hr += q.h } else { hl += q.h }
        }
        // an empty car gives way when it is pushed
        if shoved > 0 {
            shoved -= h
            grip *= 0.45
        }
        // on a hill a round wheel touches the road ahead of its hub and stands that much higher, and so does a wide one that leans
        let high = R * ((1 + simd_length_squared(slope)).squareRoot() - 1) + (n == 4 ? W * abs(roll + slope.x) : 0)
        tilt += (high - tilt) * min(1, h * (high > tilt ? 40 : 8))
        if tilt > 0.0005 { for i in 0..<n { ground[i] += tilt } }
        slope = V2(n == 4 ? (hr - hl) / (4 * F.wheels[1].x) : 0, (hF - hR) * (n == 4 ? 0.5 : 1) / L)

        // the body on its springs. Heights are measured from where it stands at rest
        let w2 = F.w2, rest = g / w2
        var lift: Float = 0, mp: Float = 0, mr: Float = 0, feel: Float = 0, fx: Float = 0
        // a round tyre swallows short bumps, the more the faster it rolls
        let tread: Float = n == 2 ? mix(1, 0.35, smooth(3, 9, abs(u))) : 1
        for i in 0..<n {
            // s: pressed together; bed: setts and seams go into the springs, the wheel is drawn on the road that is drawn
            let x = F.wheels[i].x, y = F.wheels[i].y - e, at = z + y * pitch - x * roll, va = vz + y * vp - x * vr,
                bed = n == 2 ? ground[i] + uneven[i] * tread : ground[i],
                vc = n == 2 ? (bed - last[i] - rut[i] * tread) / h : (ground[i] - last[i]) / h, s = bed - at, part = F.share[i]
            var q: Float = 0
            if s > -min(rest, 0.11) {
                let d = vc - va, dd = d / (1 + abs(d) * 0.9)
                q = clampf(w2 * (s + rest) + F.c2 * dd + (s > 0.08 ? w2 * 3 * (s - 0.08) : 0), 0, 2.4 * g)
            }
            // a bump costs speed; a hill does not count as one, its weight pulls further down
            lift += q * part
            mp += q * part * y
            mr -= q * part * x
            feel += min(q / g, 1.6) * part
            let bump = vc - max(0, slope.y * u)
            if bump > 0.02 { fx -= min(bump * part * g / max(abs(u), 1) * 0.35, 1.5) * (u > 0 ? 1 : -1) }
        }
        let on = min(feel, 1)
        air = on > 0.08 ? 0 : air + h
        // Across a step or a seam the bar can only feel the travel of the two springs (0.15 + 0.11 m).
        if n == 4 {
            let t = F.wheels[1].x, level = ((ground[0] + ground[2]) - (ground[1] + ground[3])) / (4 * t)
            vr += (mr - ay * F.ride.h - F.ride.bar * w2 * t * t * clampf(roll - level, -0.13 / t, 0.13 / t) * on) / F.ix * h
            vr = clampf(vr, -1.5, 1.5)
            roll += vr * h
        } else {
            roll = 0
            vr = 0
        }
        // two wheels: in a bend the springs carry more than the weight, and coming through the upright with speed they carry less, so the bike rises there and drops into the next bend
        let press =
            n == 2 && !fallen
            ? clampf(g * cos(lean) - ay / (own ? Chassis.bite(u) : 1) * sin(lean) * on - F.ride.h * vl * vl, 0.6 * g, 1.5 * g) : g
        if n == 2 && stoop > 0.02 && pitch < 0 { mp *= 0.22 }
        vz += (lift - press) * h
        if n == 2 { dive += (ax - dive) * h * (abs(ax) > abs(dive) ? 8 : 16) }
        vp += (mp + (n == 2 ? dive : ax) * F.ride.h) / F.iy * h
        if n == 4 { vp = clampf(vp, -1.5, 1.5) }
        z += vz * h
        pitch += vp * h
        // two wheels stay two wheels: with one of them on the ground the bike nods a little and never rears up; in the air it keeps its nose near the way it flies
        if n == 2 {
            let to = on > 0.04 ? lieP : clampf(atan(vz / max(abs(u), 3)) * 0.5, -0.3, 0.3), a: Float = on > 0.04 ? 0.125 : 0.16
            if pitch > to + a {
                pitch = max(to + a, pitch - 2.4 * h)
                vp = min(vp, 0)
            } else if pitch < to - a - stoop {
                pitch = min(to - a - stoop, pitch + 2.4 * h)
                vp = max(vp, 0)
            }
            stoop = max(0, stoop - h * 0.32)
        }
        // the springs are at their end: the wheel carries the body with it
        if n == 4 {
            let d = 0.012 * h
            sway = V4(min(pitch, sway.x + d), max(pitch, sway.y - d), min(roll, sway.z + d), max(roll, sway.w - d))
        }
        var low: Float = 0
        for i in 0..<n { low = max(low, ground[i] - 0.15 - (z + (F.wheels[i].y - e) * pitch - F.wheels[i].x * roll)) }
        if low > 0 {
            z += low
            vz = max(vz, 0)
        }
        for i in 0..<n { travel[i] = clampf(ground[i] - (z + (F.wheels[i].y - e) * pitch - F.wheels[i].x * roll), -0.11, 0.15) }

        // pedals: the same law as ever, so that computer drivers and traffic keep their feet, but no more than the tyres can hold
        var pushF: Float = 0, pushR: Float = 0, brk: Float = 0
        let S = F.spec, still = pull == 0 && abs(u) < 0.35, drive = F.ride.front
        // uphill: the first gear pulls half of the hill, and the tyres hold as much more as the hill takes, so that everything gets up every street in any weather
        let climb = pull * slope.y > 0 ? min(abs(slope.y), 0.4) * g * on : 0
        if pull > 0 {
            if u < -0.5 {
                brk = min(14 * pull, F.ride.brake)
            } else {
                let x = (S.acc + climb * 0.5) * pull * max(0, 1 - pow(max(u, 0) / S.vmax, 2))
                pushF = x * drive
                pushR = x - pushF
            }
        } else if pull < 0 {
            if u > 0.6 {
                brk = min(-15 * pull, F.ride.brake * (0.2 + 0.8 * grip)) * clampf(0.45 + u * 0.4, 0, 1)
            } else if own && n == 2 {
                let s = sin(2 * .pi * pace)
                pushR = (1.7 + 1.1 * s * s + climb) * pull * max(0, 1 - pow(max(-u, 0) / Chassis.stroll, 2))
            }  // a scooter has no reverse gear: the feet push it, one after the other
            else {
                let x = (6 + climb * 0.5) * pull * max(0, 1 - pow(max(-u, 0) / F.ride.back, 2))
                pushF = x * drive
                pushR = x - pushF
            }
        }
        if still || hand && abs(u) < 0.4 { brk = shoved > 0 ? 1.5 : 4 }
        let drag = u * 0.025 + (abs(u) > 0.05 ? (u > 0 ? 0.45 : -0.45) : 0) + (pull == 0 ? u * 0.12 : 0)
        // weight on the axles, in m/s2: moves forward under braking
        // half of it: with all of it the tail comes round when braking into a corner
        let mu = F.ride.mu * grip * on, move = clampf(ax * F.ride.h / L, -2.5, 2.5) * 0.5, capF = mu * max(0.5, g * b / L - move),
            capR = mu * max(0.5, g * a / L + move), part = capF / max(capF + capR, 0.01)
        u += (fx - drag - slope.y * g * on) * h
        w -= slope.x * g * on * h
        let side: Float =
            scrape <= 0 || pull == 0 ? 1 : ((pull > 0 ? front : rear) > 0.38 ? mix(0.06, 0.45, clampf(abs(u) / 5, 0, 1)) : 0.45)
        scrape = max(0, scrape - h)
        var fu: Float = 0, fw: Float = 0
        if n == 2 && fallen {
            scrapeAlong(&u, &w, &o, grip * on)
        } else if n == 2 {
            let q = ride(&u, &w, &o, want, pull, pushF + pushR, brk, grip, on, side, hand)
            fu = q.x
            fw = q.y
            skid = max(skid, min(0.5, abs(tail) * 1.2) * on)
        } else {
            // steering: the wheels point where they are told, plus a helping hand towards the direction of travel once the tail comes out
            loose = hand ? 1 : max(0, loose - h * 2)
            let help = min(1, F.ride.help + (1 - min(grip, 1)) * 0.6) * (1 - 0.8 * loose), tail = abs(u) > 2 ? atan2(w - b * o, abs(u)) : 0,
                over = max(0, abs(tail) - F.ride.pr) * (tail < 0 ? -1 : 1), aid = hand || u < 0 ? 0 : clampf(over * 1.3 * help, -0.5, 0.5)
            let d = clampf(want + aid, -S.steer, S.steer), cd = cos(d), sd = sin(d)
            steer = want
            let ka = 1 / (1 + a * a / k2), kb = 1 / (1 + b * b / k2), bite = scrape > 0 ? 1 : F.ride.bite
            do {  // front axle. No force may do more within a step than stop what it works against
                let vx = u * cd + (w + a * o) * sd, vy = -u * sd + (w + a * o) * cd
                var X = pushF * on
                if brk > 0 { X -= clampf(vx / h * 0.5, -brk * part, brk * part) }
                let all = X
                X = clampf(X, -capF * 0.92, capF * 0.90 * bite * (1 - 0.4 * help * min(1, abs(slipF))))
                let room = max(capF * capF - X * X * 0.62, capF * capF * 0.1).squareRoot() * side * (hand ? 1.3 : 1)
                X += clampf(all - X, pull < 0 ? -climb * drive : 0, pull > 0 ? climb * drive : 0)
                slipF = atan2(vy, max(abs(vx), 0.6)) / F.ride.pf
                let most = abs(vy) * ka / h * 0.9, Y = -clampf(room * Chassis.hold(slipF), -most, most)
                let U = X * cd - Y * sd, W = X * sd + Y * cd
                u += U * h
                w += W * h
                o += a * W / k2 * h
                fu += U
                fw += W
            }
            do {  // rear axle
                let vy = w - b * o
                var U: Float, W: Float
                if hand && abs(u) > 0.4 {
                    let s = V2(u, vy), l = max(len(s), 0.3), B = min(capR * 0.72, l / h * 0.5)
                    U = -B * s.x / l
                    W = -B * s.y / l * 0.9
                    slipR = 1.6
                } else {
                    var X = pushR * on
                    if brk > 0 {
                        let B = brk * (1 - part) * (1 - 0.4 * help * min(1, abs(slipR)))
                        X -= clampf(u / h * 0.5, -B, B)
                    }
                    let all = X
                    X = clampf(X, -capR * 0.92, capR * 0.92 * bite * (1 - 0.4 * help * min(1, abs(slipR))))
                    let room = max(capR * capR - X * X * 0.62, capR * capR * 0.1).squareRoot() * side
                    X += clampf(all - X, pull < 0 ? climb * (drive - 1) : 0, pull > 0 ? climb * (1 - drive) : 0)
                    slipR = atan2(vy, max(abs(u), 0.6)) / F.ride.pr
                    let most = abs(vy) * kb / h * 0.9
                    U = X
                    W = -clampf(room * Chassis.hold(slipR), -most, most)
                }
                u += U * h
                w += W * h
                o -= b * W / k2 * h
                fu += U
                fw += W
            }
            // the car wants to turn as fast as its front wheels say, never faster: calms the tail, stops the turning at once when the wheel is let go
            if hand {
                o *= 1 - h
            } else if abs(u) > 1.5 {
                let top = mu * g / abs(u), ref = clampf(u * tan(d) / (L * (1 + 0.0024 * u * u)), -top, top),
                    extra = o * ref < 0 ? abs(o) : abs(o) - abs(ref)
                o += (ref - o) * min(1, (extra > 0 ? 8 + 22 * min(1, extra * 2) : 2.5) * help * on * h)
            }
            // hung up on a post: steering away from it swings the nose off
            if narrow && side < 1 && pull > 0 && front > 0.38 && abs(want) > 0.15 && abs(u) < 2.5 {
                let to: Float = want > 0 ? 0.9 : -0.9
                if (to - o) * to > 0 {
                    let d = clampf(to - o, -12 * h, 12 * h)
                    o += d
                    w += b * d
                }
            }
            // Backing straight onto one corner, let the tail slip round the post about the front axle.
            if narrow && scrape > 0.18 && pull < -0.5 && rear > 0.38 && abs(corner) > F.spec.W * 0.12 && abs(want) < 0.05 && u < 0.1
                && u > -1.5
            {
                let to: Float = corner > 0 ? 0.65 : -0.65
                if (to - o) * to > 0 {
                    let d = clampf(to - o, -9 * h, 9 * h)
                    o += d
                    w -= a * d
                }
            }
            bars = steer
        }
        let near = min(1, h * 14)
        ax += ((on > 0.3 ? fu : 0) - ax) * near
        ay += ((on > 0.3 ? fw : 0) - ay) * near
        yaw = -clampf(o, -4, 4)
        heading += yaw * h
        vel = f * u + r * (w - e * o)
        if still && abs(u) < 0.03 && abs(w) < 0.03 {
            vel = .zero
            yaw = 0
        }
        pos += vel * h
        // the player's bike is turned by `swing`, softly, not by the blow
        if rub.max() > 0 {
            for i in 0..<n where rub[i] > 0 {
                let m = V2(rx[i], ry[i]), arm = r * F.wheels[i].x + f * F.wheels[i].y, x = simd_dot(vel + V2(arm.y, -arm.x) * yaw, m)
                pos += m * min(rub[i], 0.03)
                if x < 0 {
                    let t = (own && n == 2 && !fallen ? 0.3 : 1) * (arm.y * m.x - arm.x * m.y), j = -x / (1 + t * t / k2)
                    vel += m * j
                    yaw += t * j / k2
                }
            }
        }
        let slide = max(abs(slipF) - 1.15, abs(slipR) - 1.1, 0) * (abs(u) + abs(w) > 3 ? 1 : 0)
        skid += ((hand && abs(u) > 5 ? max(0.6, min(1, slide)) : min(1, slide * 1.4)) * on - skid) * min(1, h * 12)
        for i in 0..<n { if !(hand && F.wheels[i].y < 0) { spin[i] += (u - F.wheels[i].x * o) * h / R } }
        if fallen { tip() }
    }

    /// deepest lean of the scooter on dry road: 42 degrees, as sideways pull
    static let deep: Float = 8.83
    /// The player's bike turns tighter than its lean would carry a real one: half as much again at town speeds, less and less when fast. Without that no street corner of the 6th can be taken without braking first
    static func bite(_ v: Float) -> Float { mix(1.55, 1.15, smooth(12, 25, abs(v))) }
    /// how far the front wheels turn at a speed, for whoever holds the bars
    func lock(_ v: Float) -> Float { of.lock(v, own && of.n == 2 ? Chassis.bite(v) : 1) }
    /// With the key for a bend held down the rider eases off to this speed (m/s), however much gas is asked for, and loses this much on the way (m/s2): the bend closes instead of opening
    static let round: Float = 7.2
    static let scrub: Float = 4.6
    /// how far the wheels run out from under the rider when the roll starts. The weight of a real one sits higher, but then the way first goes 7 cm to the wrong side, and who aims at a gap misses it: the bars show the push, the road hardly feels it
    static let tall: Float = 0.08
    /// the roll: fastest (rad/s) and hardest (rad/s2) at a standstill, and the speed (m/s) at which the turning wheels halve both
    static let brisk: Float = 3.0
    static let kick: Float = 56
    static let gyro: Float = 34
    /// how far ahead of the lean the path is, in seconds of rolling: the rider moves before the machine does
    static let early: Float = 0.10
    /// share of the deepest lean a key asks for at once, and after how many seconds it asks for all of it
    static let first: Float = 0.61
    static let whole: Float = 0.90
    /// how much a rider slows down in a wet bend that is too tight, m/s2
    static let ease: Float = 3.5
    /// as fast as feet push it backwards, m/s
    static let stroll: Float = 1.1
    /// the small unevenness of a road, in metres: setts stand a little proud of each other, asphalt has a flat seam now and then. The same at the same place, so nothing moves while the bike stands
    static func grain(_ p: V2, _ rough: Float) -> Float {
        if rough > 0 { return rough * 0.0045 * (sin(p.x * 8.7 + sin(p.y * 2.9) * 1.4) + sin(p.y * 9.6 + sin(p.x * 3.3) * 1.2)) }
        let u = p.x * 0.86 + p.y * 0.51, v = p.y * 0.86 - p.x * 0.51, a = abs(u - (u / 13).rounded() * 13),
            b = abs(v - (v / 17).rounded() * 17), d = min(a, b)
        return d > 0.18 ? 0 : -0.0015 * (1 + cos(d * 17.45))
    }
    /// Two wheels. The rider wants a lean, and everything else follows from how the bike gets there: to fall to the right the wheels first have to run out to the left (the bars turn against the bend for a moment), then the lean carries the bend, tan(lean) = v2 / (r g), and to stand up again the wheels are steered under the weight. Fast wheels are gyroscopes and make the roll slower. Only at walking pace do the bars alone steer.
    /// u, w, o: forward, to the right, turning right; returns what the tyres do
    private mutating func ride(
        _ u: inout Float, _ w: inout Float, _ o: inout Float, _ want: Float, _ throttle: Float, _ push: Float, _ brk: Float, _ grip: Float,
        _ on: Float, _ side: Float, _ hand: Bool
    ) -> V2 {
        // what a tyre can hold altogether
        let h = Chassis.h, g = Chassis.g, L = of.L, v = abs(u), touch = min(1, on * 1.7), tyre = of.ride.mu * g * grip * touch
        let hands = clampf(want, -of.spec.steer, of.spec.steer)
        steer = own && v < 1.6 ? steer + clampf(hands - steer, -2.4 * h, 2.4 * h) : hands
        let bend = tan(steer) / L, fast = u > 0 ? smooth(2.0, 4.6, u) : 0
        // engine and brakes: the pull builds up in a tenth of a second and dies away a little faster
        gas += (push - gas) * min(1, h * (abs(push) > abs(gas) ? 9 : 14))
        var X = gas * on
        // how far over the rider dares to go: to the grip of the road, with more in hand when it is wet
        let bite = own && !hand ? Chassis.bite(v) : 1, down = g * bite,
            dare = min(Chassis.deep * pow(min(grip, 1), 1.28), tyre * 0.94) * bite, wet = own && grip < 0.95
        // in a wet bend the rider brakes with little more than half of what the tyre holds, so that enough is left to keep the bike in the bend
        let press = wet ? min(brk, tyre * mix(0.95, 0.55, smooth(0.3, 0.7, abs(u * u * bend) / max(dare, 0.1)))) : brk
        if brk > 0 { X -= clampf(u / h * 0.5, -press, press) }
        // whoever brakes hard has less left for the bend, and the brake itself sets the bike upright
        let used = brk > 0 ? min(v > 1 ? -X / max(tyre, 0.1) : 0, 0.98) : 0,
            safe = dare * max(0.30, (1 - used * used).squareRoot() * (1 - 0.18 * used))
        // At speed full lock asks for the same sideways pull however slowly we go. Ease off only above a cruising speed in the bend, leaving the wet limit on lean and turn in force.
        let asked = abs(u * u * bend) / max(safe, 0.1), cruise = mix(smooth(5, 8, v), smooth(11.3, 13.7, v), smooth(0, 0.25, throttle))
        let tight = wet && brk == 0 && !hand ? smooth(1.00, 1.30, asked) * cruise : 0
        // the player's rider meters the gas to the grip left over from turning
        let pulls = own ? 0 : max(0, gas) * on
        // the tail: on the hand brake or with too much gas on a slippery road it comes round, the further the more the rider asks for; let go it swings back into line
        let key = clampf(steer / max(lock(u) * (own ? Chassis.first : 1), 0.02), -1, 1), rear = tyre * 0.78, held = own && whirl > 1.35,
            spare = max(rear * rear - pow(g * tan(lean) * 0.55, 2), rear * rear * 0.09).squareRoot(),
            spun = v > 2.5 && fast > 0 ? clampf(pulls / max(spare, 0.1) - 1, 0, 1) : 0, caught = held && v < 5,
            locked = hand && u > 3 && !caught  // once round and slow: a foot goes down and the tail is caught
        if hand { whirl += abs(o) * h } else { whirl = max(0, whirl - 1.6 * h) }
        let
            out: Float =
                locked
                ? key * mix(0.60, 0.98, smooth(12.5, 20, v)) * smooth(3, 8, v) : (spun > 0 ? clampf(-lean * 2, -1, 1) * spun * 0.42 : 0),
            loose = locked || spun > 0
        vt += ((out - tail) * (loose ? 13 : 58) - vt * (loose ? 5.6 : 12.5)) * h
        tail += vt * h
        // the roll
        let ask = clampf(u * u * bend, -safe, safe), heavy = 1 / (1 + v / Chassis.gyro), still = v < 0.5 && crew, back = abs(lean) > 0.05,
            wave = crew ? smooth(0.15, 0.7, v) * (1 - smooth(1.8, 4.2, v)) : 0
        if v > 0.05 { beat += h }
        if own {
            pace += u * h / 0.64
            pace -= floor(pace)
        }
        daze = max(0, daze - h)
        let sway = (sin(beat * 4.7) * 0.6 + sin(beat * 7.9 + 1) * 0.4) * wave
        var to = still ? 0.075 : -atan(ask / down) * smooth(0.5, 2.6, v) * (locked ? 0.72 : 1) + sway * 0.022
        if u < 0 {
            to = still ? 0.075 : own ? 0.034 * sin(2 * .pi * pace) * smooth(0.1, 0.5, v) : 0
        } else if own {
            to += 0.018 * sin(2 * .pi * pace) * wave
        }
        // up again it comes faster than down, the more so above 60 km/h, where a rider who waits for it has already crossed the lane; and through the upright it keeps its speed
        let
            up: Float =
                back && (to * lean < 0 || abs(to) < abs(lean) - 0.05) ? mix(0.75, 1.3, smooth(5, 9, v)) + 0.4 * smooth(16, 21, v) : 1,
            swift = max(mix(1.3, Chassis.brisk * heavy * up, fast), vl * (to - lean) > 0 ? min(abs(vl), 4.2 * heavy) - 1.5 * h : 0),
            hard = mix(6, Chassis.kick * heavy * up, fast) * mix(0.6, 1, min(grip, 1)) * (daze > 0 ? 0.3 : 1),
            rate = clampf((to - lean) * mix(4, 10.6 * (0.45 + 0.75 * heavy), fast), -swift, swift)
        var turn = clampf((rate - vl) * mix(9, 22, fast), -hard, hard)
        if on < 0.1 { turn = -2 * vl }
        vl += turn * h
        vl = clampf(vl, -3.4, 3.4)
        lean += vl * h
        // sideways: what holds the lean, less what makes it. `run`: how far the wheels run out from under the rider
        let run = turn * Chassis.tall * smooth(3.5, 11, v) * fast
        var A = clampf(-down * tan(lean + vl * Chassis.early * fast) + run, -tyre * bite, tyre * bite)
        // coming upright because the rider let go, the wheels are steered under the weight just as far as it takes: the nose stops turning and does not swing back
        if own && abs(to) < 0.05 { A *= A * lean > 0 ? 0 : smooth(0.03, 0.10, abs(lean)) }
        if own { A = steady(A, into: A * lean < 0 && abs(to) > abs(lean) - 0.02 && to * lean > 0, rolls: lean * vl > 0, most: safe) }
        let slow = u * bend * min(1, safe / max(abs(u * u * bend), 0.01)) + u * sway * 0.055,
            goal = mix(slow, A / max(v, 1), fast) + vt * fast + swing
        swing += (Chassis.nose * Chassis.nose * veer - 2 * Chassis.nose * swing) * h
        veer -= swing * h
        twist += (turn * 0.0021 * smooth(2, 9, v) * fast - twist) * h * 30
        o += ((caught ? o * 0.90 : goal) - o) * min(1, h * 48 * touch * side)
        // the tyres roll where they point, a little askew under load, and the tail wherever it has slid to; after a blow from the side they need a moment to catch up
        let slip = tail + 0.034 * clampf(A / (Chassis.deep * bite), -1, 1) * fast, line = of.b * o - tan(clampf(slip, -1.2, 1.2)) * u,
            most = max(tyre, 0.5) * bite * (locked ? 0.80 : 1.25) * side * h, d = clampf(line - w, -most, most), off = abs(line - w)
        w += d
        slipF = 0
        slipR = off > most + 0.25 && !locked ? 1.6 : (loose || abs(tail) > 0.06 ? 1 + min(1, abs(tail) * 3) : 0)
        // the front wheel points along its way; pushed over by the rider it points a little further out than it rolls, and a knock from the road shakes it
        jolt.y -= (jolt.x * 3200 + jolt.y * 34) * h
        if on > 0.1 && v > 1 {
            let q = (ground[0] - last[0] + uneven[0] - rut[0]) / h - max(0, slope.y * u)
            if abs(q) > 0.12 { jolt.y += clampf(q, -1.2, 1.2) * 110 * h }
        }
        jolt.x = clampf(jolt.x + jolt.y * h, own ? -0.13 : -0.05, own ? 0.13 : 0.05)
        let far =
            clampf(atan2(w + of.a * o, max(v, 1)), -of.spec.steer, of.spec.steer)
            + clampf(twist + 0.034 * clampf(A / (Chassis.deep * bite), -1, 1), -0.08, 0.08)
        bars += (mix(steer + sway * 0.065, far, fast) - bars) * min(1, h * 60)
        // the bend is held: off the gas, down to the speed that takes a street corner
        if own && !hand && u > 0 {
            let held = smooth(0.80, 0.99, abs(steer) / max(lock(u), 0.02)) * smooth(2, 4, v)
            X = min(X, mix(X, max((Chassis.round - v) * 3, -Chassis.scrub), held))
        }
        X = min(X, mix(X, -Chassis.ease, tight))
        // a wheel that slides brakes as well as it can
        if locked { X -= min(v / h * 0.3, tyre * 0.38) } else if hand && own { X -= min(v / h * 0.3, 5) }
        let pull = A / bite, room = max(tyre * tyre - pull * pull, tyre * tyre * 0.16).squareRoot()
        X = clampf(X, -min(8, room), min(7.4, room))
        u += X * h
        // past saving: far round on the hand brake at speed
        lost =
            locked && (abs(atan2(w, max(v, 0.1))) > (grip < 0.8 ? 0.70 : 0.86) && u * u + w * w > 42 || held)
            ? lost + h : max(0, lost - 2 * h)
        // after a blow the bike hangs over and has no speed left to stand up with
        rocked = max(0, rocked - h)
        if own && rocked > 0 && v < 1.3 && abs(lean) > 0.24 {
            flung = max(flung, 1)
            rocked = 0
        }
        return V2(X, d / h)
    }

    /// While the bike goes over into a bend the nose turns faster and faster and never slackens: what the roll gave it at first stays until the lean has caught up. `a`: the pull to the side that lean and roll make, `most`: what the deepest lean makes
    private mutating func steady(_ a: Float, into: Bool, rolls: Bool, most: Float) -> Float {
        if !into {
            bent = 0
            return a
        }
        let now = clampf(a, -most, most)
        bent =
            bent * now <= 0 || abs(bent) <= abs(now) ? now : clampf(bent + (rolls ? 0 : (now - bent) * min(1, Chassis.h * 14)), -most, most)
        return bent
    }
    /// how a kerb turns the nose: this quickly (1/s), which spreads the turn over about a fifth of a second
    static let nose: Float = 16
    /// The rule of the kerb, the same at every speed: flatter than `flat` (22 degrees) the bike is turned along the stone, steeper it goes up. Just above that the nose is still turned away a good deal, less and less up to `steep` (36 degrees)
    static let flat: Float = 0.384, steep: Float = 0.628
    /// from this speed on, straight at it, a kerb throws the rider: 63 km/h
    static let toss: Float = 17.5
    /// The first wheel that touches the stone decides which way the bike goes, and the other one follows: +1 up, -1 along it. The bike has to come away from the kerb before the next time counts
    private mutating func decide(_ i: Int, _ q: Under, _ near: Float) {
        let f = fwd, slant = abs(simd_dot(f, q.n)),
            touches = q.up > 0.07 && q.kerb > 0 && near < of.spec.wheelR * slant + 0.02 && last[i] < q.h + q.up * 0.4,
            between = abs(last[0] - last[1]) > 0.08
        if touches || between {
            kerbLeft = 0.3
            if kerbWay == 0 && touches { kerbWay = asin(min(slant, 1)) < Chassis.flat ? -1 : 1 }
        } else if i == 0 {
            kerbLeft -= Chassis.h
            if kerbLeft <= 0 { kerbWay = 0 }
        }
    }
    /// A wheel meets the stone of a kerb, `q.up` high, and goes up. It costs speed by height and angle, turns the nose a little away, shakes the bars and tips the bike towards it; taken fast and straight on it throws the rider
    private mutating func climb(_ i: Int, _ q: Under, _ u: inout Float, _ w: inout Float) {
        edge[i] = 0.4
        let f = fwd, r = perp(f), m = simd_dot(f * u + r * w, q.n), tall = smooth(0.06, 0.15, q.up)
        if m < 0.6 { return }
        let c = simd_dot(f, q.n), s = simd_dot(r, q.n), slant = min(1, abs(s) * 1.6),
            away: Float = abs(s) > 0.08 ? (s > 0 ? -1 : 1) : (sin(q.n.x * 5 + pos.x * 7.3 + pos.y * 3.1) > 0 ? 1 : -1),
            cost = m * (i == 0 ? 0.34 : 0.14) * tall
        u -= cost * c
        w -= cost * s
        if i > 0 { return }
        let angle = asin(clampf(abs(c), 0, 1)), soft = 1 - smooth(Chassis.flat, Chassis.steep, angle)
        veer += away * tall * min(1, m / 3) * (0.12 * slant + 0.35 * angle * soft)
        jolt.y += away * min(m, 9) * 1.25 * tall
        vl += away * min(m, 9) * 0.26 * tall * (0.4 + 0.6 * slant)
        daze = max(daze, (0.10 + 0.03 * min(m, 10)) * tall)
        if m * (0.6 + 0.4 * c * c) > Chassis.toss && tall > 0.8 { flung = m }
    }
    /// at a shallow angle the front wheel does not get up the stone at all: it is turned along it, and the bike tips towards the pavement
    private mutating func graze(_ i: Int, _ q: Under, _ m: Float, _ u: inout Float) {
        u -= clampf(u, -1.2 * Chassis.h, 1.2 * Chassis.h)
        if i > 0 { return }
        let f = fwd, away: Float = simd_dot(perp(f), q.n) > 0 ? -1 : 1
        veer = away * asin(clampf(simd_dot(f, q.n), 0, 1))
        if edge[0] == 0 && m > 0.4 {
            jolt.y += away * min(m, 5) * 1.2
            vl += away * min(m, 5) * 0.20
            daze = max(daze, 0.14)
            u *= 1 - 0.035 * min(m, 5)
        }
        edge[0] = 0.12
    }

    /// It lies down now, to the side it leans to. Sliding on, it turns with the wheels ahead, and once it lies nothing makes it turn any faster
    mutating func topple() {
        let v = len(vel), side: Float = lean + vl * 0.15 > 0 ? 1 : -1, chance = 0.75 + 0.5 * abs(sin(pos.x * 7.1 + pos.y * 3.7))
        fallen = true
        tail = 0
        veer = 0
        swing = 0
        vl = side * max(1.1, vl * side)
        yaw = clampf(yaw + side * min(v * 0.10, 1.3) * chance, -2.6, 2.6)
    }
    /// Falling over takes half a second: slowly at first, then faster and faster, as anything tall does; then it bounces once, a little. 1.36: the first blow on the side, before the fork swings round
    private mutating func tip() {
        let h = Chassis.h, side: Float = vl == 0 ? (lean < 0 ? -1 : 1) : (abs(lean) > 0.3 ? (lean > 0 ? 1 : -1) : (vl > 0 ? 1 : -1))
        if lean * side >= 1.36 && vl == 0 { return }
        vl += side * 30 * sin(max(lean * side, 0.05)) * h
        lean += vl * h
        if lean * side > 1.36 {
            lean = side * 1.36
            vl = abs(vl) > 1 ? vl * -0.28 : 0
        }
    }
    /// Lying on its side it scrapes along, whichever way it points: metal and plastic hold half as well as rubber. The spin dies away with the speed
    private mutating func scrapeAlong(_ u: inout Float, _ w: inout Float, _ o: inout Float, _ grip: Float) {
        let h = Chassis.h, v = (u * u + w * w).squareRoot(), down = smooth(0.5, 1.2, abs(lean)),
            slows = (0.20 + 0.32 * down) * Chassis.g * grip * h, left = v > slows ? 1 - slows / v : 0
        u *= left
        w *= left
        o *= v > 0.4 ? left : max(0, 1 - 9 * h)
        slipF = 0
        slipR = 0
        let downHard = abs(lean) >= 1.36 && vl == 0
        let stop: Float = downHard ? of.spec.steer : -0.35
        bars += (stop * (lean > 0 ? 1 : -1) - bars) * min(1, h * (downHard ? 3.5 : 5))
        jolt *= 1 - 8 * h
    }

    /// Run into something without being thrown: the fork goes in, the rear wheel comes off the ground, and at a slant the bike is tipped away from it. `out`: away from what it ran into
    mutating func jarred(_ hard: Float, _ out: V2) {
        let c = -simd_dot(fwd, out), s = simd_dot(perp(fwd), out), side: Float = s > 0 ? -1 : 1
        vp -= max(0, c) * min(hard, 7.6) * 0.30
        stoop = max(stoop, 0.042 * min(hard, 7.6) * max(0, c))
        vl += side * min(hard, 7.6) * 0.38 * min(1, 2 * abs(s) * abs(c))
        jolt.y -= side * min(hard, 7.6) * 0.8 * min(1, 2 * abs(s))
        daze = 0.55
        rocked = 1.1
    }

    /// one place where something that stands touches the car: where, which way out, how deep
    struct Hit {
        var at: V2, n: V2, deep: Float, under: Float = 9 /* how far the body must go down to pass below it: ledges and awnings only */
    }
    /// moves the car out of everything it touches at once; the last millimetres softly, so that nothing trembles. False when it was free already
    mutating func push(_ hits: [Hit]) -> Bool {
        if !hits.contains(where: { $0.deep > 0.0025 }) { return false }
        let was = pos
        // In a narrow gap the two sides share the air left between them. Trying to recover it twice pushes the car back out of the gap.
        var rest: Float = 0.002, axis = V2.zero
        if hits.count > 1, let a = hits.max(by: { $0.deep < $1.deep }) {
            for b in hits where simd_dot(a.n, b.n) < -0.94 {
                axis = a.n
                rest = min(0.012, max(rest, (a.deep + b.deep) / 2))
            }
        }
        for _ in 0..<4 {
            for q in hits {
                let gap: Float = rest > 0.002 && abs(simd_dot(axis, q.n)) > 0.94 ? rest : 0.002,
                    left = max(q.deep - 0.012, (q.deep - gap) * 0.4) - simd_dot(pos - was, q.n)
                if left > 0 { pos += q.n * left }
            }
        }
        return pos != was
    }
    /// takes away the speed into what it touches. Two corners against a wall share the blow, so the car does not start to spin. Returns how hard it was
    mutating func strike(_ hits: [Hit], _ came: V2? = nil) -> Float {
        let k2 = of.k2
        scrape = 0.2
        front = hits.map { simd_dot($0.at - pos, fwd) }.max()! / of.spec.L
        rear = -hits.map { simd_dot($0.at - pos, fwd) }.min()! / of.spec.L
        narrow = hits.allSatisfy { dist($0.at, hits[0].at) < 0.3 }
        if narrow && rear > 0.38 { corner = simd_dot(hits[0].at - pos, perp(fwd)) }
        func into(_ q: Hit) -> Float {
            let arm = q.at - pos
            return simd_dot(vel + V2(arm.y, -arm.x) * yaw, q.n)
        }
        let worst = hits.map(into).min()!
        if worst >= 0 { return 0 }
        #if !BENCH
            if -worst >= Blow.threshold {
                let h = Blow.face(hits, into), arm = h.at - pos
                let slip = simd_dot(vel + V2(arm.y, -arm.x) * yaw, perp(h.n))
                near.blow = Blow(h.at, h.n, -worst, slip, came ?? pos, fwd)
            }
        #endif
        if of.n == 2 { out = hits.min { into($0) < into($1) }!.n }
        var sum = [Float](repeating: 0, count: hits.count)
        // pressed against something the car slips along it
        let give: Float = worst < -2.5 ? 0.12 : 0, rough: Float = worst < -1.5 ? 0.2 : 0.05
        // corners close together take many rounds to share a blow evenly
        for k in 0..<40 {
            var most: Float = 0
            for i in k % 2 == 0 ? Array(hits.indices) : hits.indices.reversed() {
                let q = hits[i], arm = q.at - pos, vp = vel + V2(arm.y, -arm.x) * yaw, rn = arm.y * q.n.x - arm.x * q.n.y,
                    dj = (-simd_dot(vp, q.n) - give * worst) / (1 + rn * rn / k2), j = max(0, sum[i] + dj), d = j - sum[i]
                sum[i] = j
                vel += q.n * d
                yaw += rn * d / k2
                most = max(most, abs(d))
            }
            if most < 0.002 { break }
        }
        for (i, q) in hits.enumerated() {
            let t = perp(q.n), arm = q.at - pos, vp = vel + V2(arm.y, -arm.x) * yaw, rt = arm.y * t.x - arm.x * t.y,
                jt = clampf(-simd_dot(vp, t) / (1 + rt * rt / k2), -rough * sum[i], rough * sum[i])
            vel += t * jt
            yaw += rt * jt / k2
        }
        yaw = clampf(yaw, -3.2, 3.2)
        return -worst
    }
    /// the state between two steps, for pictures
    static func between(_ p: Chassis, _ q: Chassis, _ k: Float) -> Chassis {
        var c = q
        c.pos = mix2(p.pos, q.pos, k)
        c.heading = mix(p.heading, q.heading, k)
        c.z = mix(p.z, q.z, k)
        c.pitch = mix(p.pitch, q.pitch, k)
        c.roll = mix(p.roll, q.roll, k)
        c.lean = mix(p.lean, q.lean, k)
        c.steer = mix(p.steer, q.steer, k)
        c.bars = mix(p.bars, q.bars, k)
        c.tail = mix(p.tail, q.tail, k)
        c.jolt = mix2(p.jolt, q.jolt, k)
        c.travel = p.travel + (q.travel - p.travel) * k
        c.ground = p.ground + (q.ground - p.ground) * k
        c.spin = p.spin + (q.spin - p.spin) * k
        return c
    }
}

/// From keys, mouse and pad to pedals and steering. Only the player needs it.
struct Hands {
    var foot: Float = 0, wheel: Float = 0, held: Float = 0
    /// `u`: how far the wheel is wanted, `a`: pedals; `v` speed. `foot` and `wheel` follow, both -1...1
    /// `two`: two wheels. A key held down asks for a good part of the lean at once and for the whole of it only after a second, so that a tap or a small correction is not a dive; bike and rider themselves are what makes it soft. In a corner taken at walking pace there is no lean to be soft about: the key asks for all of it
    mutating func shape(_ a: Float, _ u: Float, _ v: Float, _ r: Ride, _ dt: Float, two: Bool = false) {
        let up: Float = a == 0 || a * foot < 0 ? 14 : (a < 0 ? 9 : 8)
        if a * foot < 0 && abs(a) > 0.5 { foot = 0 }
        foot += clampf(a - foot, -up * dt, up * dt)
        let fast = clampf(abs(v) / 30, 0, 1), key = abs(u) > 0.999
        held = u != 0 && u * wheel >= 0 ? held + dt : 0
        if two {
            let f = smooth(2, 6, abs(v)), soft = smooth(3, 7, abs(v)),
                aim = key ? u * mix(1, Hands.asks(held, v), soft) : u * (0.45 + 0.55 * abs(u)),
                rate = mix(r.quick, 24, f) * (abs(aim) < abs(wheel) || aim * wheel < 0 ? 1.9 : 1)
            wheel += clampf(aim - wheel, -rate * dt, rate * dt)
            return
        }
        // the last bit of lock comes only when the key is held: small taps stay small
        let aim = key ? u * mix(1, 0.80 + 0.20 * clampf((held - 0.25) / 0.5, 0, 1), fast) : u * (0.45 + 0.55 * abs(u))
        let rate = r.quick * (abs(aim) < abs(wheel) || aim * wheel < 0 ? 1.9 : mix(1.15, 0.72, fast))
        wheel += clampf(aim - wheel, -rate * dt, rate * dt)
    }
    /// share of the deepest lean that a key asks for after so many seconds. It grows from the first moment on: a pause on the way would let the bend slacken and tighten again
    /// In town it asks for most of it at once, on a fast road for less and later, so that a tap stays a tap
    static func asks(_ held: Float, _ v: Float) -> Float {
        let fast = smooth(11, 22, abs(v)), first = mix(0.70, Chassis.first, fast)
        return first + (1 - first) * smooth(0, mix(0.45, Chassis.whole, fast), held)
    }
    /// what a thumb has to do to turn the wheel by `t`: for tests that drive through the pad
    static func thumb(_ t: Float) -> Float {
        let x = min(abs(t), 0.998)
        return (-0.45 + (0.2025 + 2.2 * x).squareRoot()) / 1.1 * (t < 0 ? -1 : 1)
    }
}

/// The chase camera: sits behind the car, looks a little into the bend, keeps the horizon still. Whatever the player does by hand comes on top of that and goes with the car: the camera never stops following.
struct Chase {
    var yaw: Float = 0, pitch: Float = 0.13, dist: Float = 6.4, fov: Float = 60, y: Float = 0, push: Float = 0, astern: Float = 0
    // how far the player has turned it away from the car; seconds since they last did; how much the mouse moved lately
    var side: Float = 0, rest: Float = 9, stir: Float = 0
    /// how much of the turning the camera makes at once; behind a bike, which turns quicker, more
    var hug: Float = 0.55
    /// the player turns the camera: `by` is already part of `yaw`. A hand that only rests on the mouse does not hold it
    mutating func look(_ by: Float, _ up: Float, _ dt: Float) {
        side = wrapPi(side + by)
        stir = stir * exp(-3 * dt) + abs(by) + abs(up)
        rest = stir > 0.03 && abs(by) + abs(up) > 0 ? 0 : rest + dt
    }
    // behind a bike: how far the horizon tips, how far the eye goes to the inside of the bend, how far it sinks
    var roll: Float = 0, aside: Float = 0, low: Float = 0, wide: Float = 0
    /// the eye leans with the bike, a fifth of the way, a moment later, softly and never faster than 27 degrees a second; it comes a little to the inside, sinks with the speed and dips when the brakes bite. Seen from the side or from ahead the horizon stays level
    mutating func ride(_ lean: Float, _ v: Float, _ ax: Float, _ from: Float, _ dt: Float) {
        let l = clampf(lean, -0.8, 0.8) * smooth(1.5, 6, v), s = max(0, cos(from))
        roll += clampf(damp(roll, -l * 0.20 * s, 6.5, dt) - roll, -0.47 * dt, 0.47 * dt)
        aside = damp(aside, l * 0.42 * s, 4, dt)
        low = damp(low, 0.17 * smooth(6, 28, v) + clampf(-ax * 0.014, -0.05, 0.11), 4.5, dt)
        wide = 4 * smooth(8, 28, v)
        hug = 0.72
        // and it never turns round while the bike is pushed back
        astern = -9
    }
    /// `turning`: how fast the nose turns, `beta`: angle between nose and travel, `ax`: how hard it pulls or brakes
    mutating func follow(
        _ heading: Float, _ turning: Float, _ beta: Float, _ v: Float, _ ax: Float, _ height: Float, _ slope: Float, base: Float,
        _ dt: Float
    ) {
        let sp = abs(v)
        astern = v < -4 ? min(astern + dt, 1.6) : (v > -1 ? 0 : max(0, astern - dt))
        let back = astern > 1.2  // a short way back out of a gap is no reason to look round
        if sp > 1 {
            var mid = yaw - side
            let goal = back ? heading + .pi : heading - (v < 0 ? 0 : clampf(beta, -0.5, 0.5) * 0.35),
                most: Float = back || abs(wrapPi(goal - mid)) > 1.2 ? 1.7 : 2.8, k = 4.2 + 0.05 * sp
            mid += turning * dt * hug * (back ? 0 : 1) * smooth(1, 6, sp)
            mid += clampf(wrapPi(goal - mid) * (1 - exp(-k * dt)), -most * dt, most * dt)
            let wait = mix(1.2, 0.45, smooth(3, 7, sp)), home = smooth(wait, wait + 0.7, rest)
            side -= clampf(side * (1 - exp(-mix(2.5, 4.5, smooth(3, 7, sp)) * home * dt)), -2.8 * dt, 2.8 * dt)
            yaw = mid + side
            pitch = damp(pitch, 0.13 - atan(slope) * 0.6, 2.2 * home, dt)
        }
        push = damp(push, clampf(ax * 0.022, -0.20, 0.16), 3, dt)
        dist = damp(dist, base + sp * 0.022 + push, 6, dt)
        fov = damp(fov, 60 + wide + 13 * (1 - exp(-sp / 28)), 2.2, dt)
        y = abs(height - y) > 1.5 ? height : damp(y, height, 11, dt)
    }
}

#if !BENCH
    /// The edges of the town a wheel can climb, as they are built: kerbs with their rounded corners, and the lawns that stand a little higher. How far is the next one, on which side of it are we, and what is the road made of.
    final class Kerbs {
        struct Line { var p: [V2], low: Float, high: Float }
        static let s: Float = 4, reach: Float = 1.2
        private var first: [Int32] = [], list: [Int32] = [], a: [V2] = [], d: [V2] = [], l: [Float] = [], step: [V2] = [],
            flat: [Float] = [], sett: [Bool] = []
        private let lo: V2, w: Int, h: Int
        /// `setts`: outlines of the places laid with setts instead of asphalt; `raised`: places higher than the pavement round them
        init(_ lines: [Line], setts: [[V2]], raised: [[V2]]) {
            var p0 = V2(1e9, 1e9), p1 = V2(-1e9, -1e9)
            for r in lines {
                for p in r.p {
                    p0 = simd_min(p0, p)
                    p1 = simd_max(p1, p)
                }
            }
            let s = Kerbs.s, R = Kerbs.reach
            lo = p0 - 8
            w = Int((p1.x - p0.x + 16) / s) + 1
            h = Int((p1.y - p0.y + 16) / s) + 1
            var cells = [[Int32]](repeating: [], count: w * h)
            // pavements overlap here and there: what lies inside another one is no kerb
            let box = lines.map { r in r.p.reduce((V2(1e9, 1e9), V2(-1e9, -1e9))) { (simd_min($0.0, $1), simd_max($0.1, $1)) } }
            func paved(_ p: V2, _ near: [Int]) -> Bool {
                near.contains {
                    p.x > box[$0].0.x && p.y > box[$0].0.y && p.x < box[$0].1.x && p.y < box[$0].1.y && polyContains(lines[$0].p, p)
                }
            }
            func each(_ p: V2, _ q: V2, _ f: (Int) -> Void) {
                let u = (simd_min(p, q) - R - lo) / s, v = (simd_max(p, q) + R - lo) / s
                for x in Int(u.x)...Int(v.x) {
                    for y in Int(u.y)...Int(v.y) {
                        let c = middle(x, y)
                        if dist(closestOnSeg(p, q, c).0, c) < s * 0.708 + R { f(y * w + x) }
                    }
                }
            }
            for (z, r) in lines.enumerated() {
                let near =
                    r.low > 0
                    ? []
                    : lines.indices.filter {
                        lines[$0].low == 0 && box[$0].0.x <= box[z].1.x && box[$0].1.x >= box[z].0.x && box[$0].0.y <= box[z].1.y
                            && box[$0].1.y >= box[z].0.y
                    }
                for i in r.p.indices {
                    let p = r.p[i], q = r.p[(i + 1) % r.p.count], L = dist(p, q)
                    if L < 1e-3 { continue }
                    let e = (q - p) / L, inn = perp(e) * 0.06
                    var runs = [V2(0, L)]
                    func open(_ t: Float) -> Bool {
                        let c = p + e * t
                        return paved(c + inn, near) && !paved(c - inn, near)
                    }
                    func real(_ m: Int) -> [Bool] { (0..<m).map { open(L * (Float($0) + 0.5) / Float(m)) } }
                    // a corner often reaches a little into the pavement next to it: the ends are looked at closely
                    func ends() -> Bool {
                        (0..<8).allSatisfy {
                            let t = 0.125 + Float($0) * 0.25
                            return t > L || open(t) && open(L - t)
                        }
                    }
                    if r.low == 0, real(max(1, Int(L / 2))).contains(false) || !ends() {
                        let m = max(1, Int(L / 0.25)), ok = real(m)
                        runs = []
                        for (k, y) in ok.enumerated() {
                            let g = L / Float(m), t = Float(k) * g
                            if !y { continue }
                            if k > 0 && ok[k - 1] { runs[runs.count - 1].y = t + g } else { runs.append(V2(t, t + g)) }
                        }
                    }
                    for c in runs {
                        let k = Int32(a.count)
                        a.append(p + e * c.x)
                        d.append(e)
                        l.append(c.y - c.x)
                        step.append(V2(r.low, r.high))
                        each(p + e * c.x, p + e * c.y) { cells[$0].append(k) }
                    }
                }
            }
            for c in cells {
                first.append(Int32(list.count))
                list += c
            }
            flat = [Float](repeating: 0, count: w * h)
            first.append(Int32(list.count))
            sett = [Bool](repeating: false, count: w * h)
            func fill(_ q: [V2], _ f: (Int) -> Void) {
                var u = q[0], v = q[0]
                for p in q {
                    u = simd_min(u, p)
                    v = simd_max(v, p)
                }
                u = simd_max((u - lo) / s, V2(0, 0))
                v = simd_min((v - lo) / s, V2(Float(w - 1), Float(h - 1)))
                if v.x < u.x || v.y < u.y { return }
                for x in Int(u.x)...Int(v.x) { for y in Int(u.y)...Int(v.y) where polyContains(q, middle(x, y)) { f(y * w + x) } }
            }
            for r in lines where r.low == 0 { fill(r.p) { flat[$0] = City.kerbH } }
            for q in setts { fill(q) { sett[$0] = true } }
            for q in raised { fill(q) { flat[$0] = City.lawnH } }
        }
        private func middle(_ x: Int, _ y: Int) -> V2 { lo + V2(Float(x) + 0.5, Float(y) + 0.5) * Kerbs.s }
        /// (distance to the edge, positive on the lower side; direction upwards; height of the lower and of the upper side; laid with setts); nil outside the town
        @inline(__always) func look(_ p: V2) -> (Float, V2, V2, Bool)? {
            let q = (p - lo) / Kerbs.s
            if q.x < 0 || q.y < 0 || q.x >= Float(w) || q.y >= Float(h) { return nil }
            let i = Int(q.y) * w + Int(q.x), e = Int(first[i + 1])
            var k = Int(first[i])
            if k == e { return (99, V2(0, 1), V2(flat[i], flat[i]), sett[i]) }
            // nearest is a corner: of its two edges the one we are further off knows the side
            var best: Float = 1e9, off: Float = 0, side: Float = 1, n = V2(0, 1), at = 0
            while k < e {
                let j = Int(list[k])
                k += 1
                let r = p - a[j], t = min(max(simd_dot(r, d[j]), 0), l[j]), o = r - d[j] * t, m = simd_length_squared(o)
                if m > best + 3e-4 { continue }
                let q = perp(d[j]), w = simd_dot(r, q)
                if m < best - 3e-4 || abs(w) > off {
                    best = min(m, best)
                    off = abs(w)
                    n = q
                    side = w > 0 ? -1 : 1
                    at = j
                }
            }
            return (side * best.squareRoot(), n, step[at], sett[i])
        }
    }

    /// a flight of steps: from the top riser on, in the direction down; heights of the treads
    struct Flight { var from: V2, down: V2, half: Float, deep: Float, y: [Float] }

    extension City {
        static let kerbH: Float = 0.16, lawnH: Float = 0.24, wetGrip: Float = 0.68, settGrip: Float = 0.88
        /// all edges, once the streets are laid
        func edgeMap() {
            kerbs = Kerbs(
                rims.map { .init(p: $0, low: 0, high: City.kerbH) } + lawns.map { .init(p: $0, low: City.kerbH, high: City.lawnH) },
                setts: blocks.filter { $0.style == 2 }.map { roads.pts(roads.faces[$0.face]) }, raised: lawns)
        }
        /// what a wheel at p stands on
        func under(_ p: V2, _ wet: Float, y: Float? = nil) -> Under {
            var q = Under()
            q.grip = 1 - (1 - City.wetGrip) * wet
            if let t = City.town { return t.under(p, y, q.grip) }
            q.h = City.ground(p)
            if q.h > 0 {
                q.h = onto(p)
                for f in flights {
                    let r = p - f.from, s = simd_dot(r, f.down), side = perp(f.down), a = simd_dot(r, side), out = abs(a) - f.half,
                        end = Float(f.y.count) * f.deep
                    if s < -0.6 || s >= end + 0.6 || out > 1.2 { continue }
                    let i = max(0, min(f.y.count - 1, Int(s / f.deep)))
                    // beside, above and below the flight lies the ground as it is everywhere: the nearest step stands up from it like a kerb
                    if out > 0 || s < 0 || s >= end {
                        let k = kerbs?.look(p)
                        q.h += k.map { $0.0 <= 0 ? $0.2.y : $0.2.x } ?? 0
                        let t = s < 0 ? -s : s - end
                        q.up = f.y[i] - q.h
                        if out > 0 && t > 0 {
                            let e = V2(out, t)
                            q.kerb = len(e)
                            q.n = (side * (a > 0 ? -out : out) + f.down * (s < 0 ? t : -t)) / max(q.kerb, 1e-4)
                        } else if out > 0 {
                            q.kerb = out
                            q.n = side * (a > 0 ? -1 : 1)
                        } else {
                            q.kerb = t
                            q.n = f.down * (s < 0 ? 1 : -1)
                        }
                        if q.up < 0.01 {
                            q.up = 0
                            q.kerb = 99
                        }
                        return q
                    }
                    q.h = f.y[i]
                    if i > 0 {
                        q.up = f.y[i - 1] - q.h
                        q.kerb = s - Float(i) * f.deep
                        q.n = -f.down
                    }
                    return q
                }
            }
            guard let k = kerbs?.look(p) else {
                let s = side(p)
                q.kerb = s.0
                q.n = s.1
                q.up = City.kerbH
                return q
            }
            q.kerb = k.0
            q.n = k.1
            q.h += k.2.x
            q.up = k.2.y - k.2.x
            if k.0 < 0.6 && k.2.x == 0 { q.up -= dip(p, back: max(0, -k.0)) }
            if k.3 && k.0 > 0 {
                q.grip *= City.settGrip
                q.rough = 1
            }
            return q
        }
        /// the kerb from the plan of the streets alone, for places outside the built town
        func side(_ p: V2) -> (Float, V2) {
            var b: (Float, V2) = (-99, V2(0, 1))
            for i in roads.grid[roads.gk(Int(floor(p.x / 60)), Int(floor(p.y / 60)))] ?? [] {
                let e = roads.edges[i], q = closestOnSeg(roads.nodes[e.a].p, roads.nodes[e.b].p, p).0, d = e.w * 0.5 - dist(p, q)
                if d > b.0 { b = (d, norm(p - q)) }
            }
            return b
        }
    }

    extension Game {
        /// Everything that drives moves in steps of 1/120 s, whatever the picture rate; what is drawn lies between the last two steps.
        func traffic(_ dt: Float, mirrors: Bool = true) {
            var moving = vehicles.filter { $0.awake }
            for v in moving { v.sweep.removeAll(keepingCapacity: true) }
            if timeTownLife { before = Dictionary(uniqueKeysWithValues: moving.map { ($0.id, $0.vel) }) }
            stepLeft += dt
            player.vehicle?.manned = true
            // who can meet whom before the next picture
            var pairs: [(Vehicle, Vehicle)] = []
            let at = vehicles.map { v in V3(v.pos.x, v.pos.y, Chassis.Outline.reach(v.c) + len(v.vel) * (dt + 0.02)) },
                up = vehicles.map(\.awake)
            for i in vehicles.indices {
                for j in (i + 1)..<max(vehicles.count, i + 1) where up[i] || up[j] {
                    let d = at[i] - at[j], R = at[i].z + at[j].z
                    if d.x * d.x + d.y * d.y < R * R { pairs.append((vehicles[i], vehicles[j])) }
                }
            }
            // Only pairs of two parked cars were left out. Add them once, as soon as the first wakes.
            func woke(_ v: Vehicle) {
                moving.append(v)
                v.sweep.append(.init(v.old))
                let r = Chassis.Outline.reach(v.c) + len(v.vel) * (stepLeft + 0.02)
                for (j, o) in vehicles.enumerated() where !o.awake {
                    let R = r + at[j].z
                    if simd_distance_squared(v.pos, o.pos) < R * R { pairs.append((v, o)) }
                }
            }
            while stepLeft >= Chassis.h - 1e-6 {
                stepLeft -= Chassis.h
                for v in moving {
                    let hit = v.step(city, wet)
                    v.sweep.append(.init(v.old))
                    if hit >= Blow.threshold { dent(v, nil) }
                    if hit > 3.5 { crash(v, hit, nil) }
                    // a slide past saving: the bike lies down on the inside, the rider slides after it
                    if v.c.lost > 0.25 && v.manned && !player.gone {
                        v.c.lost = 0
                        hurt(6)
                        if !player.gone { thrown(v, v.vel) }
                    }
                    // a high kerb taken fast and straight on; or tipped over after a blow, hardly moving
                    if v.c.flung > 0 {
                        let m = v.c.flung
                        v.c.flung = 0
                        if v === player.vehicle && !player.gone {
                            shake = max(shake, m * 0.03)
                            hurt(m < 2 ? 2 : min(20, 4 + (m - 9) * 2))
                            if player.gone {
                            } else if m < 2 {
                                thrown(v, v.vel)
                            } else {
                                thrown(v, v.vel + v.fwd * (m * 0.25), out: V2(0, 0) - v.fwd, up: 0.8)
                            }
                        }
                    }
                }
                let n = moving.count
                var i = 0
                while i < pairs.count {
                    let (a, b) = pairs[i], A = a.awake, B = b.awake
                    i += 1
                    let h = Vehicle.collide(a, b, city)
                    if !A && a.awake { woke(a) }
                    if !B && b.awake { woke(b) }
                    if h >= Blow.threshold {
                        dent(a, b)
                        dent(b, a)
                    }
                    if h > 2.2 {
                        crash(a, h, b)
                        crash(b, h, a)
                    }
                }
                clutter(Chassis.h, moving)
                if let t = City.town { bins.step(self, vehicles, t) }
                for j in n..<moving.count { moving[j].old = moving[j].c }
            }
            let k = clampf(stepLeft / Chassis.h, 0, 1)
            for v in moving {
                v.show(k)
                v.sweepRoom()
            }
            for o in props.values where o.loose { o.show() }
            lookRound()
            if mirrors { brush(dt) }
        }
        /// the camera behind the car the player drives; returns the point it looks at and how high that is above the car
        func chase(_ v: Vehicle, _ dt: Float) -> V3 {
            let at = v.node.simdPosition, u = v.speed, beta = abs(u) > 2 ? atan2(simd_dot(v.vel, perp(v.fwd)), abs(u)) : 0,
                base: Float = v.kind == .bus ? 13 : (v.kind == .scooter ? 4.6 : (v.kind == .van ? 7.6 : 6.4))
            let by = wrapPi(yaw - cam.yaw), up = pitch - cam.pitch, hand = sinceMouse < 0.5
            // turned by nobody: the game has put it somewhere else
            cam.yaw = yaw
            cam.pitch = pitch
            cam.dist = camDist
            cam.fov = fov
            if hand {
                cam.look(by, up, dt)
            } else {
                cam.rest += dt
                if abs(by) > 0.001 {
                    cam.side = 0
                    cam.rest = 9
                }
            }
            // the eye follows the bend that the lean makes, not the bars: they first go the other way
            let two = v.kind == .scooter,
                turning = two ? mix(v.yaw, Chassis.g * tan(clampf(v.lean, -0.8, 0.8)) / max(u, 3), smooth(3, 7, u)) : v.yaw
            if two { cam.ride(v.fallen ? 0 : v.lean, u, v.c.ax, yaw - v.heading, dt) }
            cam.follow(v.heading, turning, beta, u, v.c.ax, at.y, v.c.slope.y, base: base * [1, 1.55, 0.82][camMode], dt)
            yaw = cam.yaw
            pitch = cam.pitch
            fov = cam.fov
            camDist = cam.dist
            if two {
                let r = perp(headingVec(yaw)) * -cam.aside
                return V3(at.x + r.x, cam.y + 1.55 - cam.low, at.z + r.y)
            }
            return V3(at.x, cam.y + (v.kind == .bus ? 3.4 : 1.45), at.z)
        }
    }
#endif

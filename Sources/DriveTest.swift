import Foundation
import simd
import QuartzCore

/// What the test bench can drive: the game's own Vehicle (see `GameRig` below) or a model that is still being worked on.
/// Everything is read the way it is SEEN, so smoothing between physics steps and springs of the body are part of the result.
protocol Testbed: AnyObject {
    var kind: Kind { get }
    /// a fresh vehicle on the test ground, rolling at `speed` m/s
    func fresh(_ p: V2, _ heading: Float, _ speed: Float)
    /// raw, as from the hardware: keys give 0 or 1, a pad anything between. A throttle between 0 and 1 always comes from a pad, so that a speed can be held while steering by key
    func press(_ throttle: Float, _ turn: Float, _ hand: Bool, keys: Bool)
    func tick(_ dt: Float)
    func see() -> Seen
    func weather(_ wet: Bool)
    /// a wall (box) or a post (circle) on the test ground
    func obstacle(post: V2, _ r: Float)
    func obstacle(wall: V2, _ sx: Float, _ sz: Float)
    /// where things stand on the test ground
    static var site: V2 { get }
    /// x of the kerb east of the site: west of it road, east of it pavement
    static var kerb: Float { get }
    /// real places of the town and the heading to drive there: "hill" straight up, "dropped" over the kerb of a crossing, "stairs" down from the top, "setts" and "asphalt" two level streets
    static var places: [String: (V2, Float)] { get }
}

extension Testbed {
    /// the mouse moves so many points to the right before the next picture
    func mouse(_ points: Float) { (self as? Mouse)?.move(points) }
}
protocol Mouse { func move(_ points: Float) }

/// one picture's worth of numbers. Angles in radians: pitch up, roll right side down
struct Seen {
    var t: Float = 0, dt: Float = 0, pos = V2(0, 0), y: Float = 0, heading: Float = 0, vel = V2(0, 0), yaw: Float = 0, pitch: Float = 0,
        roll: Float = 0
    var gaps: [Float] = [], steer: Float = 0, skid: Float = 0, camYaw: Float = 0, camPitch: Float = 0, camDist: Float = 0, fov: Float = 0,
        bars: Float = 0, fork: Float = 0, rear: Float = 0, camRoll: Float = 0, foot: Float = 0, down = false, hit: Float = 0,
        shape: Chassis.Outline? = nil  // seen from above, leaning and all
    var fwd: V2 { headingVec(heading) }
    var v: Float { simd_dot(vel, fwd) }
    /// angle between nose and travel, degrees, right positive
    var beta: Float { len(vel) < 1 ? 0 : atan2(simd_dot(vel, perp(fwd)), abs(simd_dot(vel, fwd))) * 57.2958 }
}

final class DriveTest {
    typealias S = Seen
    let rig: Testbed, k: Kind, spec: Spec
    struct Row { var part: String, name: String, v: Float?, want: ClosedRange<Float>?, digits: Int }
    var rows: [Row] = []
    init(_ r: Testbed) {
        rig = r
        k = r.kind
        spec = Spec.all[k]!
    }
    static var hz: Float = 60, dump: String? = nil
    var P: V2 { type(of: rig).site }
    /// a slower picture rate shows bigger jumps from one picture to the next and sees everything up to a picture later: the limits, set for 60 a second, follow
    func row(_ n: String, _ v: Float?, _ limit: ClosedRange<Float>? = nil, _ digits: Int = 1) {
        let slow = max(1, 60 / DriveTest.hz), late = 1000 / DriveTest.hz * (1 - 1 / slow)
        let want = limit.map {
            n.contains("in a picture")
                ? $0.lowerBound...($0.upperBound * slow) : n.hasSuffix(", ms") ? $0.lowerBound...($0.upperBound + late) : $0
        }
        rows.append(Row(part: n.hasPrefix(" ") ? rows.last?.part ?? "" : n, name: n, v: v, want: want, digits: digits))
    }

    // MARK: driving a stretch
    /// what the driver does at time t with what they see
    typealias Hands = (Float, Seen) -> (Float, Float, Bool)
    /// holds a speed without touching anything else
    static func hold(_ v0: Float) -> (Seen) -> Float { { s in clampf((v0 - s.v) * 0.6 + 0.08, -0.3, 1) } }
    func go(
        _ name: String, _ kmh: Float, _ secs: Float, keys: Bool = true, at: V2 = V2(0, 0), heading: Float = 0, hz: Float? = nil,
        uneven: Bool = false, settle: Float = 0.7, _ hands: Hands
    ) -> [Seen] {
        let v0 = kmh / 3.6, h = hz ?? DriveTest.hz
        rig.fresh(P + at - headingVec(heading) * v0 * settle, heading, v0)
        var out: [Seen] = [], s = rig.see(), t: Float = 0
        let keep = DriveTest.hold(v0)
        var n = 0
        let beat: [Float] = [1, 1, 1.35, 1, 0.8, 2, 1, 1.1, 0.7, 1.6]
        while t < settle {
            rig.press(v0 > 0.5 ? keep(s) : 0, 0, false, keys: false)
            rig.tick(1 / h)
            s = rig.see()
            t += 1 / h
        }
        t = 0
        s.t = 0
        out.append(s)
        var padT: Float = 0, padU: Float = 0
        while t < secs {
            var (a, u, b) = hands(t, s)
            let dt = (uneven ? beat[n % beat.count] : 1) / h
            n += 1
            // a thumb takes a tenth of a second
            if !keys {
                padT += clampf(a - padT, -dt / 0.10, dt / 0.10)
                padU += clampf(u - padU, -dt / 0.10, dt / 0.10)
                a = padT
                u = padU
            }
            rig.press(a, u, b, keys: keys)
            rig.tick(dt)
            t += dt
            s = rig.see()
            s.t = t
            s.dt = dt
            out.append(s)
        }
        rig.press(0, 0, false, keys: true)
        if let d = DriveTest.dump {
            let D: Float = 57.2958
            var txt = "t,x,z,y,heading,v,beta,yaw,pitch,roll,gapmin,steer,camyaw,campitch,camdist,fov\n"
            for s in out {
                var a: [Float] = [s.t, s.pos.x, s.pos.y, s.y, s.heading * D, s.v, s.beta, s.yaw * D]
                a += [s.pitch * D, s.roll * D, s.gaps.min() ?? 0, s.steer * D]
                a += [wrapPi(s.camYaw - s.heading) * D, s.camPitch * D, s.camDist, s.fov]
                txt += a.map { String(format: "%.4f", $0) }.joined(separator: ",") + "\n"
            }
            try? txt.write(toFile: "\(d)/\(k)_\(name).csv", atomically: true, encoding: .utf8)
        }
        return out
    }

    // MARK: reading the result
    /// how far the tail slides out: direction in which the rear axle moves against where it points, degrees. This is what feels like soap; the middle of a car always points a little into a tight bend
    func tail(_ s: Seen) -> Float {
        let u = abs(simd_dot(s.vel, s.fwd))
        #if BENCH
            let rear = -spec.base * 0.5
        #else
            let rear = Chassis.Frame.all[k]!.wheels.last!.y
        #endif
        return len(s.vel) < 1 ? 0 : atan2(simd_dot(s.vel, perp(s.fwd)) - rear * s.yaw, u) * D
    }
    func peak(_ a: [Float]) -> Float { a.max { abs($0) < abs($1) } ?? 0 }
    func steps(_ a: [Float]) -> [Float] { zip(a.dropFirst(), a).map { $0 - $1 } }
    /// largest change from one picture to the next, and largest change of that change: what the eye reads as a jump
    func jump(_ a: [Float]) -> (Float, Float) {
        let d = steps(a)
        return (abs(peak(d)), abs(peak(steps(d))))
    }
    func mean(_ a: [Float]) -> Float { a.reduce(Float(0), +) / Float(max(1, a.count)) }
    /// how often a value turns round by more than `eps`: trembling and bouncing
    func turns(_ a: [Float], _ eps: Float) -> Int {
        var n = 0, up = true, moved = false, ext: Float = a.first ?? 0
        for x in a {
            let ahead = up ? x - ext : ext - x
            if ahead > 0 {
                ext = x
                if ahead > eps { moved = true }
            } else if -ahead > eps {
                if moved { n += 1 }
                moved = true
                up.toggle()
                ext = x
            }
        }
        return n
    }
    func when(_ s: [Seen], from: Float = 0, _ f: (Seen) -> Bool) -> Float? { s.first { $0.t >= from && f($0) }?.t }
    /// from when on something stays true
    func since(_ s: [Seen], from: Float, _ f: (Seen) -> Bool) -> Float? {
        var t: Float? = nil
        for q in s where q.t >= from { if f(q) { if t == nil { t = q.t } } else { t = nil } }
        return t.map { $0 - from }
    }
    /// how fast the direction of travel turns, per picture, smoothed over three
    func bend(_ s: [Seen]) -> [Float] {
        var a = [Float](repeating: 0, count: s.count)
        for i in 1..<s.count where len(s[i].vel) > 1 && len(s[i - 1].vel) > 1 {
            let h1: Float = headingOf(s[i].vel), h0: Float = headingOf(s[i - 1].vel)
            a[i] = wrapPi(h1 - h0) / max(s[i].dt, 1e-4)
        }
        var o = a
        for i in 1..<max(1, a.count - 1) { o[i] = (a[i - 1] + a[i] + a[i + 1]) / 3 }
        return o
    }
    let D: Float = 57.2958

    // MARK: the programme
    /// The scooter has ranges of its own wherever a two-wheeler cannot answer like a car. Its first answer is the lean, not the nose: before it can turn right it must fall to the right, and before that its wheels run out to the left. `riding`, in BikeTest, looks at just that.
    func run() {
        start()
        brakes()
        stepSteer()
        circle()
        slalom()
        lane()
        tooFast()
        power()
        ninety()
        corner()
        handBrake()
        parking()
        kerbs()
        hill()
        town()
        wetRoad()
        clock()
        crash()
        view()
        if k == .scooter {
            riding()
            room()
        }
    }

    func start() {
        let s = go("start", 0, 14) { _, _ in (1, 0, false) }
        row(
            "0-50 km/h, s", when(s) { $0.v > 50 / 3.6 },
            k == .bus ? 4.5...8 : k == .van ? 3...5.5 : k == .sport ? 1.2...1.9 : k == .police ? 1.6...2.6 : 2.2...4.2)
        row(
            "0-100 km/h, s", when(s) { $0.v > 100 / 3.6 },
            k == .sport ? 2.8...4.2 : k == .scooter || k == .bus || k == .van ? nil : k == .police ? 4.5...7 : 6...14)
        row("  nose up at most, deg", (s.map(\.pitch).max() ?? 0) * D, k == .scooter ? 2.2...5 : 0.4...(k == .bus || k == .van ? 2.2 : 1.6))
        let j = jump(s.map { $0.pitch * D })
        row("  pitch jump in a picture, deg", j.0, 0...0.22, 2)
        row("  pitch kick, deg", j.1, 0...0.10, 2)
        row(
            "  answer: 1 m/s2 after, ms", (when(s) { $0.v > 0.1 }).map { $0 * 1000 }, 0...(k == .scooter ? 150 : 110), 0) /* scooter: a belt gearbox takes up the pull in a tenth of a second; short and tall, it squats twice as far as a car */
    }

    func brakes() {
        for v0 in [Float(50), 100] where v0 < 90 || k != .bus {
            let s = go("brake\(Int(v0))", v0, 7) { _, q in (q.v > 0.35 ? -1 : 0, 0, false) }, v = s[0].v, end = s.first { $0.v < 0.4 }
            row(
                "brake \(Int(v0)) km/h, m", end.map { dist($0.pos, s[0].pos) * pow(v0 / 3.6 / v, 2) },
                v0 == 50
                    ? (k == .bus ? 13...17 : k == .van ? 12...14.5 : k == .sport ? 9...11 : k == .police ? 10...12 : 10.5...13)
                    : (k == .sport ? 34...42 : k == .police ? 37...46 : 40...54))
            row(
                "  nose down at most, deg", -(s.map(\.pitch).min() ?? 0) * D,
                k == .sport ? 0.7...1.5 : k == .scooter ? 3...6 : k == .bus ? 0.7...2 : 1...2.3) /* a fork dives visibly: its wheelbase is half a car's and the weight sits as high */
            let j = jump(s.map { $0.pitch * D })
            row("  pitch jump in a picture, deg", j.0, 0...(k == .scooter ? 0.5 : 0.35), 2)
            row("  pitch kick, deg", j.1, 0...0.15, 2)
            if let e = end, v0 == 50 {
                let r = s.filter { $0.t >= e.t }
                row("  swings back after the stop, deg", (r.map(\.pitch).max() ?? 0) * D, 0...0.9, 2)
                row("  at rest after, s", since(s, from: e.t) { abs($0.pitch * self.D) < 0.12 }, 0...0.9, 2)
                row("  turns of the body", Float(turns(r.map { $0.pitch * D }, 0.08)), 0...2, 0)
            }
        }
    }

    /// press a direction key for a second, let go: how long until nose and road follow
    func stepSteer() {
        for v0 in [Float(40), 80] {
            for keys in [true, false] where keys || v0 == 40 {
                let hold = DriveTest.hold(v0 / 3.6),
                    s = go("step\(Int(v0))\(keys ? "k" : "p")", v0, 3) { t, q in (hold(q), t < 1.3 ? (keys ? 1 : 0.6) : 0, false) }
                let last = s.filter { $0.t > 0.9 && $0.t < 1.3 }, Y = mean(last.map { $0.yaw }), b = bend(s),
                    B = mean(s.indices.filter { s[$0].t > 0.9 && s[$0].t < 1.3 }.map { b[$0] })
                let n10 = when(s) { $0.yaw / Y > 0.1 }, n50 = when(s) { $0.yaw / Y > 0.5 }, n90 = when(s) { $0.yaw / Y > 0.9 },
                    t50: Float? = s.indices.first { b[$0] / B > 0.5 }.map { s[$0].t }, p = keys ? "key" : "pad",
                    ms = { (x: Float?) in x.map { $0 * 1000 } }
                row("steer \(Int(v0)) \(p): nose starts, ms", ms(n10), k == .scooter ? 60...260 : 0...100, 0)
                row("  nose half there, ms", ms(n50), k == .scooter ? 130...450 : 0...(k == .bus ? 320 : 190), 0)
                row(
                    "  nose there, ms", ms(n90), 0...(k == .bus ? 750 : k == .scooter ? 900 : 420), 0) /* scooter: the bend goes on closing while the speed comes down */
                // scooter: first the countersteer, then the lean, then the bend; nose and road the other way for a tenth of a second
                row("  travel half there, ms", ms(t50), k == .scooter ? nil : 0...240, 0)
                row("  travel behind nose, ms", t50.flatMap { a in n50.map { (a - $0) * 1000 } }, k == .scooter ? nil : -200...75, 0)
                row("  tail slides while turning, deg", abs(peak(s.filter { $0.t < 1.3 }.map(tail))), 0...4)
                row("  nose against travel, deg", abs(peak(s.filter { $0.t < 1.3 }.map(\.beta))), v0 > 60 ? 0...3.2 : nil)
                row(
                    "  let go: nose still, ms", since(s, from: 1.3) { abs($0.yaw / Y) < 0.1 }.map { $0 * 1000 },
                    0...(k == .scooter ? 720 : 380), 0) /* scooter: 42 degrees have to come up again first */
                row(
                    "  let go: travel straight, ms",
                    {
                        var t: Float? = nil
                        for i in s.indices where s[i].t >= 1.3 { if abs(b[i] / B) < 0.1 { if t == nil { t = s[i].t } } else { t = nil } }
                        return t.map { ($0 - 1.3) * 1000 }
                    }(), 0...(k == .bus ? 600 : k == .scooter ? 780 : 450), 0)
                row(
                    "  let go: slip under 0.3 deg, ms", since(s, from: 1.3) { abs($0.beta) < 0.3 }.map { $0 * 1000 },
                    0...(k == .bus || k == .scooter ? 650 : 480), 0)
                if keys {
                    row(
                        "  roll at most, deg", abs(peak(s.map { $0.roll * D })),
                        k == .scooter ? 38...45 : k == .sport ? 0.8...2.2 : k == .bus || k == .van ? 2...4.2 : 1.5...3.2)
                    let j = jump(s.map { $0.roll * D })
                    row("  roll jump in a picture, deg", j.0, 0...(k == .scooter ? 3 : 0.4), 2)
                }
            }
        }
    }

    func circle() {
        for v0 in [Float(30), 50, 80] {
            let hold = DriveTest.hold(v0 / 3.6), s = go("circle\(Int(v0))", v0, 5) { _, q in (hold(q), 1, false) },
                e = s.filter { $0.t > 3 }
            guard let a = e.first, let z = e.last else { continue }
            let w = abs(wrapPi(z.heading - a.heading)) < 0.01 ? 0 : mean(e.map { abs($0.yaw) }), v = mean(e.map { len($0.vel) })
            row("full lock at \(Int(v0)): radius, m", w > 0.01 ? v / w : nil, nil)
            row(
                "  sideways, g", v * w / 9.81,
                v0 == 30 ? nil : (k == .bus || k == .van ? 0.45...0.9 : k == .sport ? 0.85...1.3 : k == .scooter ? 1.1...1.5 : 0.65...1.05),
                2)
            row("  speed kept, km/h", v * 3.6, nil, 0)
            row("  tail slides, deg", mean(e.map { abs(tail($0)) }), 0...(k == .scooter ? 6 : 4.5))
            row(
                "  nose against travel, deg", mean(e.map { abs($0.beta) }), v0 > 40 ? 0...(k == .scooter ? 8 : 3.2) : nil) /* a scooter turns so tightly that its middle, half a metre ahead of the rear wheel, must point into the bend */
            row("  roll outward, deg", -mean(e.map { $0.roll }) * D, k == .scooter ? -45...(-38) : k == .sport ? 0.8...2.2 : 1.6...4.2)
        }
    }

    func slalom() {
        let v0: Float = k == .bus ? 40 : 60, hold = DriveTest.hold(v0 / 3.6),
            s = go("slalom", v0, 6.4) { t, q in (hold(q), Int((t + 0.4) / 0.8) % 2 == 0 ? 1 : -1, false) }, e = s.filter { $0.t > 1.6 }
        row("slalom \(Int(v0)): slip at most, deg", abs(peak(e.map(\.beta))), k == .bus || k == .scooter ? 0...7 : 0...4.5)
        row("  speed left, km/h", (e.last?.v ?? 0) * 3.6, nil, 0)
        // how far travel runs behind the key: best match of the two signals
        let b = bend(e), key: [Float] = e.map { Int(($0.t + 0.4) / 0.8) % 2 == 0 ? -1 : 1 }
        func lag(_ x: [Float]) -> Float {
            var best: (Float, Int) = (-1e9, 0)
            for d in 0..<48 {
                var c: Float = 0
                for i in d..<x.count { c += x[i] * key[i - d] }
                c /= Float(x.count - d)
                if c > best.0 { best = (c, d) }
            }
            return Float(best.1) / DriveTest.hz * 1000
        }
        row("  nose behind the key, ms", lag(e.map(\.yaw)), k == .scooter ? 200...520 : 0...230, 0)
        row(
            "  travel behind the key, ms", lag(b), k == .scooter ? 120...560 : 0...260, 0) /* from one side to the other the scooter goes through 80 degrees */
        row("  roll range, deg", abs((e.map(\.roll).max() ?? 0) - (e.map(\.roll).min() ?? 0)) * D, nil)
    }

    func lane() {
        let v0: Float = k == .bus ? 50 : 70, hold = DriveTest.hold(v0 / 3.6),
            s = go("lane", v0, 3.4) { t, q in (hold(q), t < 0.35 ? 1 : (t < 0.70 ? -1 : 0), false) }, z = s.last!
        row("lane change \(Int(v0)): sideways, m", abs(z.pos.x - s[0].pos.x), nil)
        row("  slip at most, deg", abs(peak(s.map(\.beta))), 0...4)
        row("  calm after letting go, s", since(s, from: 0.7) { abs($0.beta) < 0.3 && abs($0.yaw) < 0.02 }, 0...0.7, 2)
        row("  heading off at the end, deg", abs(wrapPi(z.heading - s[0].heading)) * D, nil)
    }

    /// foot down into a corner much too tight for the speed, then off the gas, then straight
    func tooFast() {
        let v0: Float = k == .bus ? 70 : 100, s = go("toofast", v0, 5) { t, _ in (t < 0.5 ? 1 : 0, t < 2 ? 1 : 0, false) },
            e = s.filter { $0.t < 2 }, b = bend(s), w: [Float] = e.indices.map { abs(b[$0]) * len(e[$0].vel) / 9.81 }
        row("too fast \(Int(v0)): slip at most, deg", abs(peak(e.map(\.beta))), (k == .bus ? 1 : k == .scooter ? 0.5 : 2)...16)
        row("  sideways at most, g", w.max(), nil, 2)
        row("  turned in 2 s, deg", abs(wrapPi(e.last!.heading - s[0].heading)) * D, nil, 0)
        row("  speed lost, km/h", (s[0].v - (e.last?.v ?? 0)) * 3.6, nil, 0)
        row("  caught after, s", since(s, from: 2) { abs($0.beta) < 1 && abs($0.yaw) < 0.05 }, 0...0.9, 2)
        row("  slid all the way round", s.contains { abs($0.beta) > 70 } ? 1 : 0, 0...0, 0)
    }

    /// foot down in the middle of a tight bend
    func power() {
        let s = go("power", 35, 5) { t, _ in (t > 0.6 && t < 2.6 ? 1 : 0.1, t < 2.6 ? 1 : 0, false) }
        row("foot down in a bend: tail slides, deg", abs(peak(s.map(tail))), k == .sport ? 5...12 : 0...12)
        row("  speed gained, km/h", ((s.first { $0.t > 2.6 }?.v ?? 0) - s[0].v) * 3.6, nil, 0)
        row("  straight again after, s", since(s, from: 2.6) { abs($0.beta) < 1 && abs($0.yaw) < 0.05 }, 0...0.9, 2)
    }

    /// a street corner at 50 with nothing but the key: how much room each vehicle needs, and how it feels in it
    func ninety() {
        let s = go("ninety", 50, 6) { _, _ in (0, 1, false) }, e = s.first { abs(wrapPi($0.heading - s[0].heading)) > .pi / 2 }
        row(
            "90 degrees at 50: metres ahead", e.map { abs(simd_dot($0.pos - s[0].pos, headingVec(s[0].heading))) },
            k == .bus ? 15...23 : 10...20)
        row("  s", e?.t, nil, 2)
        row("  roll at most, deg", abs(peak(s.map(\.roll))) * D, k == .scooter ? 8...45 : 1...3.4)
    }

    /// The way people really turn: the key for the bend held down, the gas held down or let go. How much street a corner and a U-turn take
    func room() {
        for (v0, gas) in [(Float(0), Float(1)), (15, 1), (30, 1), (45, 1), (60, 1), (30, 0), (45, 0), (60, 0), (45, -1), (60, -1)] {
            let
                s = go("room\(Int(v0))_\(Int(gas))", v0, 7, settle: v0 == 0 ? 0.3 : 0.7) { _, q in (gas < 0 && q.v < 4 ? 0 : gas, 1, false)
                },
                f = headingVec(s[0].heading), r = perp(f)
            func turned(_ a: Float) -> Seen? {
                var sum: Float = 0, last = s[0].heading
                return s.first {
                    sum += wrapPi($0.heading - last)
                    last = $0.heading
                    return abs(sum) >= a
                }
            }
            let q = turned(.pi / 2), u = turned(.pi * 0.97)
            func ahead(_ e: Seen?) -> Float? { e.map { simd_dot($0.pos - s[0].pos, f) } }
            func aside(_ e: Seen?) -> Float? { e.map { abs(simd_dot($0.pos - s[0].pos, r)) } }
            // the streets of the 6th are 8 to 10 m wide from house to house, the road in them often 5
            if k == .scooter && gas == 1 {
                let n = "turning at \(Int(v0)) with the gas held"
                if v0 <= 15 { row("\(n): back again within, m", aside(u), 2...7.5) }
                if v0 > 0 && v0 <= 45 { row("\(n): corner after, m ahead", ahead(q), 1...(v0 < 40 ? 7 : 13)) }
            }
            func text(_ e: Seen?) -> String {
                e.map {
                    String(
                        format: "%.1f m ahead, %.1f m aside, %.1f s, %.0f km/h", simd_dot($0.pos - s[0].pos, f),
                        abs(simd_dot($0.pos - s[0].pos, r)), $0.t, $0.v * 3.6)
                } ?? "never"
            }
            print(
                "\(k) \(Int(v0)) km/h, gas \(Int(gas)): corner \(text(q)); back again \(text(u)); leans \(Int(abs(peak(s.map(\.roll))) * D)) deg"
            )
        }
    }

    /// what everybody does at a street corner: brakes and turns at once, then foot down while still turning
    func corner() {
        let s = go("corner", 60, 4.5) { t, q in (t < 0.35 ? -1 : (q.v > 25 / 3.6 && t < 2 ? -1 : 1), t > 0.15 && t < 1.9 ? 1 : 0, false) },
            e = s.filter { $0.t < 1.9 }
        row("braking into a corner: tail slides, deg", abs(peak(e.map(tail))), 0...9)
        row("  turned, deg", abs(wrapPi(e.last!.heading - s[0].heading)) * D, k == .bus ? 32...120 : k == .van ? 50...120 : 60...140, 0)
        row(
            "  travel turned, deg", abs(wrapPi(headingOf(e.last!.vel) - headingOf(s[0].vel))) * D,
            k == .bus ? 32...120 : k == .van ? 50...120 : 60...140, 0)
        row("  straight again after, s", since(s, from: 1.9) { abs($0.beta) < 1 && abs($0.yaw) < 0.05 }, 0...0.7, 2)
    }

    func handBrake() {
        for v0 in [Float(45), 70] {
            let s = go("hand\(Int(v0))", v0, 4.5) { t, _ in t < 1 ? (0, 1, true) : (t < 1.5 ? (0, 0, false) : (0.6, 0, false)) }
            row("hand brake \(Int(v0)): slip at most, deg", abs(peak(s.map(\.beta))), k == .bus ? 0...60 : k == .van ? 8...70 : 25...100)
            row(
                "  nose turned, deg", abs(wrapPi(s.last!.heading - s[0].heading)) * D,
                k == .bus || k == .van ? nil : (k == .scooter ? 20 : k == .sedan || k == .taxi ? 48 : 60)...200, 0) /* a scooter that swings round in a second lies on its side */
            row("  speed at the end of it, km/h", (s.first { $0.t >= 1 }.map { len($0.vel) } ?? 0) * 3.6, nil, 0)
            row("  straight again after, s", since(s, from: 1) { abs($0.beta) < 2 }, 0...1.8, 2)
        }
    }

    func parking() {
        let s = go("reverse", 0, 3.5) { _, _ in (-1, 0, false) }
        row("reverse, km/h after 3 s", -(s.first { $0.t > 3 }?.v ?? 0) * 3.6, k == .scooter ? 2.6...4.4 : k == .bus ? 10...20 : 15...34, 0)
        row("  nose while reversing, deg", peak(s.map { $0.pitch * D }), k == .scooter ? -4...4 : -2...2)
        let hold = DriveTest.hold(2.2), c = go("lock", 8, 5) { _, q in (hold(q), 1, false) }.filter { $0.t > 1.5 },
            w = mean(c.map { abs($0.yaw) }), v = mean(c.map { len($0.vel) })
        row(
            "  turning circle, m", w > 0.01 ? 2 * v / w : nil,
            k == .bus ? 14...24 : k == .van ? 9...13.5 : k == .scooter ? 2.5...6 : 8...11.5)
        let r = go("stop", 12, 4) { _, _ in (0, 0, false) }
        row("  lets roll out, m from 12 km/h", dist(r[0].pos, r.last!.pos), nil)
        let q = go("creep", 0, 2, settle: 0.3) { _, _ in (0, 0, false) }
        row("  standing: drifts, mm", dist(q[0].pos, q.last!.pos) * 1000, 0...2, 1)
        row("  standing: trembles, mm", abs(peak(steps(q.map(\.y)))) * 1000, 0...0.3, 2)
    }

    /// over the kerb of 0.16 m, straight and at a shallow angle
    func kerbs() {
        let K = type(of: rig).kerb - P.x
        for (v0, a, n) in [
            (Float(30), Float(90), "30 straight"), (30, 25, "30 at 25 deg"), (6, 90, "6 straight"), (60, 45, "60 at 45 deg")
        ] {
            let h = a / 57.2958, d = headingVec(h), run = K / max(d.x, 0.1) - (spec.L / 2 + 1.5), hold = DriveTest.hold(v0 / 3.6)
            let
                s = go(
                    "kerb\(Int(v0))_\(Int(a))", v0, v0 < 10 ? (k == .bus ? 9 : 5) : 2.6, at: V2(K, 0) - d * (K / max(d.x, 0.1) - run),
                    heading: h
                ) { _, q in (hold(q), 0, false) }, in0 = -(s.flatMap(\.gaps).min() ?? 0) * 100, ys = s.map { $0.y * 100 }, j = jump(ys)
            row("kerb \(n): wheel in the stone, cm", max(0, in0), 0...2.5)
            row("  body rises, cm", (ys.last ?? 0) - ys[0], 13...17)
            row("  height jump in a picture, cm", j.0, 0...(v0 < 10 ? 2 : 6))
            row("  height kick, cm", j.1, 0...4)
            row(
                "  tilts at most, deg", abs(peak(s.map { max(abs($0.pitch), k == .scooter ? 0 : abs($0.roll)) * D })),
                0...(k == .scooter ? 13 : 9))
            row("  over it", s.last!.pos.x > type(of: rig).kerb ? 1 : 0, 1...1, 0)
            row("  speed after, km/h", len(s.last!.vel) * 3.6, nil, 0)
        }
    }

    func hill() {
        guard let (p, up) = type(of: rig).places["hill"] else { return row("hill for the bench", nil, 0...0) }
        let at = p - P
        let s = go("uphill", 30, 2.4, at: at, heading: up) { _, _ in (1, 0, false) }, j = jump(s.map { $0.pitch * D })
        row("uphill: steepest, deg", (s.map(\.pitch).max() ?? 0) * D)
        row("  pitch kick, deg", j.1, 0...0.15, 2)
        row("  wheel in the road, cm", max(0, -(s.flatMap(\.gaps).min() ?? 0) * 100), 0...2.5)
        row("  wheel in the air, cm", (s.flatMap(\.gaps).max() ?? 0) * 100, 0...4)
        let q = go("across", 0, 3, at: at, heading: up + .pi / 2, settle: 0.4) { _, _ in (0, 0, false) }
        row("  parked across: slides, cm", dist(q[0].pos, q.last!.pos) * 100, 0...2)
        let u = go("hold", 0, 3, at: at, heading: up, settle: 0.4) { _, _ in (0, 0, true) }
        row("  hand brake uphill: slides, cm", dist(u[0].pos, u.last!.pos) * 100, 0...2)
        for wet in [false, true] {
            rig.weather(wet)
            defer { rig.weather(false) }
            let s = go("start", 0, 4, at: at, heading: up, settle: 0.4) { _, _ in (1, 0, false) }
            row("  start uphill, \(wet ? "rain" : "dry"): km/h after 4 s", (s.map(\.v).max() ?? 0) * 3.6, (k == .bus ? 15 : 22)...200, 0)
        }
    }

    /// the town's own surfaces: a dropped kerb, the grand stair, setts
    func town() {
        let at = type(of: rig).places
        if let (p, h) = at["dropped"] {
            let hold = DriveTest.hold(10 / 3.6), s = go("dropped", 10, 2.4, at: p - P, heading: h) { _, q in (hold(q), 0, false) },
                j = jump(s.map { $0.y * 100 })
            row("dropped kerb at 10: wheel in the stone, cm", max(0, -(s.flatMap(\.gaps).min() ?? 0) * 100), 0...2.5)
            row("  height jump in a picture, cm", j.0, 0...1)
            row("  body rises, cm", (s.last!.y - s[0].y) * 100, 8...17)
            row(
                "  tilts at most, deg", abs(peak(s.map { max(abs($0.pitch), k == .scooter ? 0 : abs($0.roll)) * D })),
                0...(k == .scooter ? 8 : 5))
            row("  gets on it", simd_dot(s.last!.pos - s[0].pos, headingVec(h)), 4...9)
        }
        if k != .bus, let (p, h) = at["stairs"] {
            let hold = DriveTest.hold(15 / 3.6), s = go("stairs", 15, 12, at: p - P, heading: h) { _, q in (hold(q), 0, false) }
            row("down the stairs at 15: wheel in the stone, cm", max(0, -(s.flatMap(\.gaps).min() ?? 0) * 100), 0...4)
            row("  height kick, cm", jump(s.map { $0.y * 100 }).1, 0...6)
            row("  nose down at most, deg", -(s.map(\.pitch).min() ?? 0) * D, 4...18)
            row("  gets down, m", simd_dot(s.last!.pos - s[0].pos, headingVec(h)), 40...60, 0)
        }
        if let a = at["setts"], let b = at["asphalt"] {
            let q = [a, b].map { x -> Float in
                let s = go("setts", 40, 4, at: x.0 - P, heading: x.1) { _, q in (q.v > 0.35 ? -1 : 0, 0, false) }
                return (s.first { $0.v < 0.4 } ?? s.last!).pos.x.isNaN ? 0 : dist((s.first { $0.v < 0.4 } ?? s.last!).pos, s[0].pos)
            }
            row("setts: brake 40 km/h, m", q[0])
            row("  against asphalt", q[0] / max(q[1], 0.1), 1.02...1.3, 2)
        }
    }

    func wetRoad() {
        let dry = rows.first { $0.name == "brake 50 km/h, m" }?.v ?? nil
        rig.weather(true)
        defer { rig.weather(false) }
        let s = go("wetbrake", 50, 8) { _, q in (q.v > 0.35 ? -1 : 0, 0, false) }, v = s[0].v
        let far = s.first { $0.v < 0.4 }.map { dist($0.pos, s[0].pos) * pow(50 / 3.6 / v, 2) }
        row("wet: brake 50 km/h, m", far, k == .bus ? 17...25 : k == .sport ? 11.5...17 : k == .police ? 12.5...18 : 14...20)
        row("  against dry", far.flatMap { w in dry.map { w / $0 } }, 1.15...1.6, 2)
        let hold = DriveTest.hold(50 / 3.6), c = go("wetcircle", 50, 4) { _, q in (hold(q), 1, false) }.filter { $0.t > 2 }
        row("  sideways, g", mean(c.map { abs($0.yaw) * len($0.vel) }) / 9.81, 0.4...(k == .scooter ? 1.0 : 0.85), 2)
        row("  slip, deg", mean(c.map { abs($0.beta) }), 0...(k == .sport ? 11 : 7))
        let q = go("wetstart", 0, 11) { _, _ in (1, 0, false) }
        for v in [Float(50), 100] { row(v == 50 ? "  rain: 0-50 km/h, s" : "  rain: 0-100 km/h, s", when(q) { $0.v > v / 3.6 }) }
    }

    /// the same keys at 30, 60 and 120 pictures a second, and with uneven pictures
    func clock() {
        func play(_ hz: Float, _ u: Bool = false) -> [Seen] {
            go("clock\(Int(hz))\(u ? "u" : "")", 60, 4, hz: hz, uneven: u) { t, _ in
                let T = t + 1e-3
                return (T < 1 ? 1 : (T < 2.4 ? 0 : -1), T >= 0.5 && T < 1.2 ? 1 : (T >= 1.2 && T < 1.7 ? -1 : 0), false)
            }
        }
        func at(_ s: [Seen], _ t: Float) -> V2 {
            let i = s.firstIndex { $0.t >= t } ?? s.count - 1
            if i == 0 { return s[0].pos - s[0].pos }
            let a = s[i - 1], b = s[i]
            return mix2(a.pos, b.pos, (t - a.t) / max(b.t - a.t, 1e-5)) - s[0].pos
        }
        let a = play(60), b = play(30), c = play(120), T: Float = 3.4
        row("30 against 60 pictures: apart, m", dist(at(a, T), at(b, T)), 0...0.35, 2)
        row("120 against 60: apart, m", dist(at(a, T), at(c, T)), 0...0.35, 2)
        let u = go("even", 60, 3, hz: 60, uneven: true, { _, q in (DriveTest.hold(60 / 3.6)(q), 0, false) }),
            seen = (1..<u.count).map { dist(u[$0].pos, u[$0 - 1].pos) / max(u[$0].dt, 1e-4) / max(len(u[$0].vel), 1) }
        row("uneven pictures: speed seen wobbles, %", ((seen.max() ?? 1) - (seen.min() ?? 1)) * 100, 0...3)
    }

    func crash() {
        let H = spec.L / 2, W = spec.W / 2
        let k = Chassis.Outline.of(k), kind = self.k  // the real shape seen from above; for a leaning bike that of its wheels
        func corners(_ s: Seen) -> [V2] {
            let r = perp(s.fwd)
            return (s.shape ?? k).p.map { s.pos + s.fwd * $0.y + r * $0.x }
        }
        let zw = P.y + 400
        rig.obstacle(wall: V2(P.x - 40, zw + 5), 140, 10)
        for (v0, a) in [(Float(50), Float(0)), (50, 60), (8, 0)] {
            let h = a / 57.2958, d = headingVec(h),
                s = go("wall\(Int(v0))_\(Int(a))", v0, 2.5, at: V2(P.x - 80, zw) - d * ((H + 2.5) / max(d.y, 0.3)) - P, heading: h) {
                    _, _ in (1, 0, false)
                }
            // from the camera behind the car a pixel is 4.3 mm at least
            row(
                "wall \(Int(v0)) km/h, \(Int(a)) deg: corner inside, cm",
                max(0, (s.map { q in corners(q).map(\.y).max()! - zw }.max() ?? 0) * 100), 0...1)
            row("  thrown back, km/h", max(0, -(s.map { simd_dot($0.vel, d) }.min() ?? 0)) * 3.6, 0...9)
            row("  spins at most, deg/s", abs(peak(s.map { $0.yaw * D })), nil, 0)
            let e = s.filter { $0.t > 1.6 }
            row("  trembles against it, mm", abs(peak(steps(steps(e.map { $0.pos.y })))) * 1000, 0...4)
        }
        let zp = P.y + 300
        for (i, o) in [Float(0), 0.5, 0.96].enumerated() {
            let q = V2(P.x - 40 - Float(i) * 45, zp)
            rig.obstacle(post: q, 0.07)  // far apart: a bus that swings round one must not run into the next
            let s = go("post\(i)", 25, 2.5, at: q + V2(W * o, -(H + 2.5)) - P) { _, _ in (0.5, 0, false) }
            func deep(_ s: Seen) -> Float {
                let r = q - s.pos
                return 0.07 + (s.shape ?? k).inside(V2(simd_dot(r, perp(s.fwd)), simd_dot(r, s.fwd)))
            }
            row("post at \(Int(o * 100)) % of the width: inside, cm", max(0, (s.map(deep).max() ?? 0) * 100), 0...1)
            row("  gets past it", s.last!.pos.y > zp + H * 0.5 ? 1 : 0, nil, 0)
            if i == 1 {
                let e = go("postaway", 25, 5, at: q + V2(W * o, -(H + 2.5)) - P) { t, _ in (1, t > 0.7 ? -1 : 0, false) }
                row(
                    "  has it behind its middle steering away, s", when(e) { simd_dot(q - $0.pos, $0.fwd) < 0 },
                    0...(kind == .bus ? 2.6 : (kind == .van ? 2.1 : 1.8)), 2)
            }
        }
    }

    /// how calm the picture is: camera against car
    func view() {
        let b = go("view_brake", 60, 4) { t, q in (t < 1 ? 1 : (q.v > 0.35 ? -1 : 0), 0, false) }
        row("camera: horizon moves on braking, deg", ((b.map(\.camPitch).max() ?? 0) - (b.map(\.camPitch).min() ?? 0)) * D, 0...0.6, 2)
        row("  distance changes, m", (b.map(\.camDist).max() ?? 0) - (b.map(\.camDist).min() ?? 0), 0...0.9, 2)
        row("  lens changes, deg", (b.map(\.fov).max() ?? 0) - (b.map(\.fov).min() ?? 0), 0...(k == .scooter ? 13 : 9))
        let hold = DriveTest.hold(50 / 3.6), s = go("view_steer", 50, 4) { t, q in (hold(q), t < 1.5 ? 1 : 0, false) },
            off = s.map { wrapPi($0.camYaw - $0.heading) * D }
        row("  swings behind the nose, deg", abs(peak(off)), (k == .bus ? 1 : 2)...(k == .scooter ? 9.5 : 8))
        row(
            "  back behind the car after letting go, s", since(s, from: 1.5) { abs(wrapPi($0.camYaw - $0.heading)) * self.D < 1.5 },
            0...1.1, 2)
        row(
            "  passes the middle by, deg",
            {
                let e = s.filter { $0.t > 1.5 }.map { wrapPi($0.camYaw - $0.heading) * D }
                let g = peak(off) > 0 ? Float(1) : -1
                return max(0, -(e.map { $0 * g }.min() ?? 0))
            }(), 0...1.5)
        // a hand resting on the mouse, two points every half second, does not hold the camera while the car turns; a look to the side stays with the car and comes back by itself
        var n = 0
        let
            m = go(
                "view_mouse", 50, 4,
                { t, q in
                    if n % 30 == 0 && t < 2.2 { self.rig.mouse(2) }
                    n += 1
                    return (hold(q), t < 1.5 ? 1 : 0, false)
                }), far = m.map { wrapPi($0.camYaw - $0.heading) * D }
        row("  the same with a hand on the mouse, deg", abs(peak(far)), (k == .bus ? 1 : 2)...(k == .scooter ? 10 : 9))
        let
            l = go(
                "view_look", 50, 4,
                { t, q in
                    if t < 0.3 { self.rig.mouse(20) }
                    return (hold(q), t < 1.5 ? 1 : 0, false)
                }), to = l.map { wrapPi($0.camYaw - $0.heading) * D }
        func at(_ t: Float) -> Float { abs(to[l.firstIndex { $0.t >= t } ?? 0]) }
        row("  a look aside: half a second later, deg", at(0.75), 35...70)
        row("  and three seconds later", at(3.3), 0...4)
    }

    // MARK: the table
    static func table(_ all: [DriveTest]) -> String {
        guard let f = all.first(where: { $0.k != .bus && $0.k != .scooter }) ?? all.first else { return "" }
        var bad = [Kind: Int](), sum = 0,
            out =
                "measure".padding(toLength: 46, withPad: " ", startingAt: 0) + all.map { "\($0.k)".leftPad(9) }.joined()
                + "   wanted (\(f.k))\n"
        for r in f.rows {
            out += r.name.padding(toLength: 46, withPad: " ", startingAt: 0)
            for t in all {
                guard
                    let q = t.rows.first(where: { $0.part == r.part && $0.name == r.name })
                        ?? t.rows.first(where: { $0.part.prefix(8) == r.part.prefix(8) && $0.name == r.name })
                else {
                    out += "- ".leftPad(9)
                    continue
                }
                let ok = q.want == nil || (q.v.map { q.want!.contains($0) } ?? false)
                if q.want != nil {
                    sum += 1
                    if !ok { bad[t.k, default: 0] += 1 }
                }
                out += ((q.v.map { String(format: "%.\(q.digits)f", $0) } ?? "never") + (ok ? " " : "*")).leftPad(9)
            }
            if let w = r.want { out += "   " + String(format: "%.\(r.digits)f ... %.\(r.digits)f", w.lowerBound, w.upperBound) }
            out += "\n"
        }
        return out + "outside the wanted range (*): \(bad.values.reduce(0, +)) of \(sum)   "
            + all.map { "\($0.k) \(bad[$0.k] ?? 0)" }.joined(separator: ", ")
    }
}
extension String { func leftPad(_ n: Int) -> String { count >= n ? self : String(repeating: " ", count: n - count) + self } }

#if !BENCH
    // MARK: the game on the bench
    /// the real Vehicle, driven through keys and pad, with the game's own steps and camera
    final class GameRig: Testbed, Mouse {
        func move(_ p: Float) { g.input.mouse(p, 0) }
        let kind: Kind
        unowned let g: Game
        var car: Vehicle!, hit: Float = 0, health: Float = 100
        init(_ k: Kind, _ g: Game) {
            kind = k
            self.g = g
        }
        static let site = V2(6000, 0), kerb: Float = 6200
        static var places: [String: (V2, Float)] = [:]
        /// a wide square of asphalt far outside the town: streets side by side, known to the same grids as every street
        static func ground(_ g: Game) {
            let R = g.city.roads
            if R.nodes.contains(where: { $0.p == V2(6187.5, -900) }) { return }
            for i in 0..<18 {
                let x = 6200 - 12.5 - Float(i) * 24, n = R.nodes.count
                R.nodes.append(RoadNode(p: V2(x, -900)))
                R.nodes.append(RoadNode(p: V2(x, 1500)))
                R.edges.append(RoadEdge(a: n, b: n + 1, cls: 3, name: ""))
                let e = R.edges.count - 1
                for u in Int(floor((x - 20) / 60))...Int(floor((x + 20) / 60)) {
                    for w in Int(floor(Float(-920) / 60))...Int(floor(Float(1520) / 60)) { R.grid[R.gk(u, w), default: []].append(e) }
                }
            }
        }
        /// looks for streets in the built town that show what the test wants
        static func town(_ g: Game) {
            places = [:]
            let c: City = g.city, R = c.roads
            var hill: Float = 0.08, long: [String: Float] = [:]
            for e in R.edges.prefix(R.edges.count - 18) {
                var a = R.nodes[e.a].p, b = R.nodes[e.b].p
                if City.ground(a) > City.ground(b) { swap(&a, &b) }
                let L = dist(a, b), up = City.ground(b) - City.ground(a), d = norm(b - a)
                if L < 52 { continue }
                if L > 62, up / L > hill {
                    hill = up / L
                    places["hill"] = (a + d * 13, headingOf(d))
                }
                if up == 0 {
                    let q = a + d * (L * 0.35), u = c.under(q + perp(d) * 1.2, 0), n = u.grip < 1 ? "setts" : "asphalt"
                    if u.kerb > 1, c.under(q + d * 10, 0).grip == u.grip, L > long[n] ?? 0 {
                        long[n] = L
                        places[n] = (q, headingOf(d))
                    }
                }
            }
            for x in c.crossings {
                for s in [Float(-1), 1] {
                    let n = perp(x.d) * s, k = x.p + n * (x.w * 0.5)
                    if places["dropped"] == nil, City.ground(x.p) == 0, c.under(k - n * 0.6, 0).kerb > 0.5,
                        c.under(k + n * 0.6, 0).kerb < -0.5, c.under(k + n * 4, 0).kerb < 0,
                        [7, 10].allSatisfy({ c.under(k + n * $0, 0).kerb < 0 }),
                        (-4...9).allSatisfy({ c.resolve(k + n * Float($0), 1.4) == nil })
                    {
                        places["dropped"] = (k - n * 1.2, headingOf(n))
                    }
                }
            }
            if let f = c.flights.first { places["stairs"] = (f.from - f.down * 8, headingOf(f.down)) }
            SelfTest.log("places: " + places.map { "\($0.key) \($0.value.0)" }.sorted().joined(separator: ", "))
        }
        func fresh(_ p: V2, _ h: Float, _ v: Float) {
            for o in g.vehicles { o.node.removeFromParentNode() }
            g.vehicles = []
            for q in g.peds { g.removePed(q) }
            g.peds = []
            g.player.vehicle = nil
            g.stepLeft = 0
            car = g.spawnCar(kind, 4, p, h)
            car.mission = true
            car.vel = car.fwd * v
            g.player.vehicle = car
            g.player.pos = p
            g.player.hp = 1e6
            g.player.downT = 0
            g.player.gone = false
            g.mode = .play
            g.slow = 1
            g.yaw = h
            g.pitch = 0.13
            g.cam = Chase(yaw: h, y: car.y)
            g.sinceMouse = 9
            g.shake = 0
            g.missions.cooldown = 9999
            hit = 0
            g.input.clear()
            g.input.lx = 0
            g.input.rt = 0
            g.input.lt = 0
            g.input.padA = false
        }
        func press(_ a: Float, _ u: Float, _ b: Bool, keys: Bool) {
            let i = g.input, foot = keys && (abs(a) > 0.999 || a == 0)
            i.key(13, foot && a > 0)
            i.key(1, foot && a < 0)
            i.rt = foot ? 0 : max(0, a)
            i.lt = foot ? 0 : max(0, -a)
            i.key(2, keys && u > 0)
            i.key(0, keys && u < 0)
            i.lx = keys ? 0 : u
            i.key(49, keys && b)
            i.padA = !keys && b
        }
        func tick(_ dt: Float) {
            g.popT = 99
            g.sinceMouse = 9
            g.tick(dt)
            if g.player.vehicle == nil { g.player.vehicle = car }
            car.health = 100
            car.burning = 0
        }
        func weather(_ w: Bool) {
            g.fixedRain = w ? 1 : 0
            g.wet = w ? 1 : 0
            g.rain = w ? 1 : 0
        }
        func obstacle(post: V2, _ r: Float) { g.city.addCircle(post, r) }
        func obstacle(wall: V2, _ sx: Float, _ sz: Float) { g.city.addBox(wall, sx, sz) }
        /// the road, or the pavement 16 cm above it
        func surface(_ p: V2) -> Float {
            let u = g.city.under(p, 0)
            return u.h + (u.kerb <= 0 ? u.up : 0)
        }
        private func whole(_ n: Node) -> simd_float4x4 {
            var m = n.local, p = n.parent
            while let q = p, q !== g.scene.rootNode {
                m = q.local * m
                p = q.parent
            }
            return m
        }
        func see() -> Seen {
            let v = car!, m = whole(v.shell), f = simd_normalize(V3(m.columns.2.x, m.columns.2.y, m.columns.2.z)),
                r = simd_normalize(V3(-m.columns.0.x, -m.columns.0.y, -m.columns.0.z)), c = m * V4(0, 0.6, 0, 1)
            var s = Seen()
            s.pos = V2(v.node.simdPosition.x, v.node.simdPosition.z)
            s.y = c.y - 0.6
            s.heading = headingOf(V2(f.x, f.z))
            s.vel = v.vel
            s.yaw = v.yaw
            s.pitch = asin(clampf(f.y, -1, 1))
            s.roll = -asin(clampf(r.y, -1, 1))
            s.steer = v.steer
            s.skid = v.skid
            // how far the lowest point of each tyre is above whatever lies under it, along its whole contact length
            s.gaps = v.wheels.map { w in
                let q = whole(w), a = simd_normalize(V3(q.columns.0.x, q.columns.0.y, q.columns.0.z)),
                    p = V3(q.columns.3.x, q.columns.3.y, q.columns.3.z)
                return p.y - v.c.of.spec.wheelR * max(0, 1 - a.y * a.y).squareRoot() - surface(V2(p.x, p.z))
            }
            s.camYaw = g.yaw
            s.camPitch = g.pitch
            s.camDist = g.camDist
            s.fov = g.fov
            if kind == .scooter {
                s.bars = v.shownBars
                s.fork = v.c.travel[0]
                s.rear = v.c.travel[1]
                s.camRoll = g.scene.cam.roll
                s.foot = g.astride?.foot ?? 0
                s.down = v.fallen
            }
            s.shape = Chassis.Outline.now(v.c)
            return s
        }
        var spec: Spec { Spec.all[kind]! }
    }
    extension SelfTest {
        /// `drive bench [kinds]`, and at the end of `drive`: every vehicle through the same programme, numbers only, no pictures; fails for every number outside its range. HZ=30 for another picture rate, TRACE=1 writes every run as a table
        static func bench(_ a: String) {
            begin()
            log("bench: starts in \(g.mode), clock at \(g.slow), player gone \(g.player.gone)")
            sim(8, until: { !g.player.gone })
            g.missions.clean()
            GameRig.ground(g)
            GameRig.town(g)
            g.fixedRain = 0
            let want = a.split(separator: ",").map(String.init), env = ProcessInfo.processInfo.environment
            requireNames(want, Kind.allCases.map { "\($0)" })
            if let h = env["HZ"].flatMap({ Float($0) }) { DriveTest.hz = h }
            if env["TRACE"] != nil { DriveTest.dump = out }
            let t0 = CACurrentMediaTime()
            var all: [DriveTest] = []
            for k in Kind.allCases where want.isEmpty || want.contains("\(k)") {
                let t = DriveTest(GameRig(k, g))
                if env["ROOM"] != nil {
                    t.room()
                    continue
                }
                t.run()
                all.append(t)
            }
            if all.isEmpty { return }
            log(DriveTest.table(all))
            log(String(format: "%.1f s of testing", CACurrentMediaTime() - t0))
            for t in all {
                let want = t.rows.filter { $0.want != nil }, bad = want.filter { r in !(r.v.map { r.want!.contains($0) } ?? false) }
                for r in bad {
                    check(
                        false,
                        "bench, \(t.k): \(r.part == r.name ? "" : r.part + " /")\(r.name) = \(r.v.map { String(format: "%.2f", $0) } ?? "never"), wanted \(r.want!)"
                    )
                }
                if bad.isEmpty { check(true, "bench: the \(t.k) keeps all \(want.count) targets") }
            }
            // everybody expects this order at a traffic light
            for n in ["0-50 km/h, s", "0-100 km/h, s", "  rain: 0-50 km/h, s", "  rain: 0-100 km/h, s"] {
                func t(_ k: Kind) -> Float? { all.first { $0.k == k }?.rows.first { $0.name == n }?.v }
                if let a = t(.sport), let b = t(.police), let c = t(.sedan), let d = t(.taxi) {
                    check(
                        a < b * 0.92 && b < min(c, d) * 0.92,
                        String(
                            format: "%@: sports car %.1f, police %.1f, saloon %.1f, taxi %.1f, in this order",
                            n.trimmingCharacters(in: .whitespaces), a, b, c, d))
                }
            }
            // and no two kinds of car should feel the same
            do {
                let n = "90 degrees at 50: metres ahead", o: [Kind] = [.sport, .police, .hatch, .sedan, .taxi],
                    m = o.compactMap { k in all.first { $0.k == k }?.rows.first { $0.name == n }?.v ?? nil }
                if m.count == o.count {
                    check(
                        zip(m.dropFirst(), m).allSatisfy { $0 - $1 > 0.25 } && m[4] - m[0] > 2.4,
                        "\(n): sports car, police, hatchback, saloon, taxi " + m.map { String(format: "%.1f", $0) }.joined(separator: ", "))
                }
            }
            if env["MAP"] != nil { kerbMap() }
            if want.isEmpty {
                shove()
                cost()
            }
        }
        /// a car standing in the way can be pushed aside, along and across
        static func shove() {
            let a0 = GameRig.places["asphalt"]!
            for (n, turned) in [("behind", Float(0)), ("across", Float.pi / 2)] {
                for o in g.vehicles { o.node.removeFromParentNode() }
                g.vehicles = []
                g.player.vehicle = nil
                let f = headingVec(a0.1)
                let me = g.spawnCar(.hatch, 1, a0.0, a0.1),
                    it = g.spawnCar(.hatch, 2, a0.0 + f * (turned == 0 ? 4.4 : 3.3), a0.1 + turned, parked: true), p = it.pos
                me.awake = true
                me.manned = true
                me.throttle = 1
                for _ in 0..<180 {
                    me.throttle = 1
                    g.traffic(1 / 60)
                    me.health = 100
                    it.health = 100
                }
                check(dist(it.pos, p) > 1.5, String(format: "an empty car standing %@ is pushed away: %.1f m in 3 s", n, dist(it.pos, p)))
            }
        }
        /// does the height the wheels use agree with the pavements as they are built? Looks 25 cm either side of every kerb line
        static func kerbMap() {
            let c: City = g.city
            var n = 0, bad = 0, real = 0, far: [Float] = [], spots: [(Float, V2)] = []
            let box = c.rims.map { r in r.reduce((V2(1e9, 1e9), V2(-1e9, -1e9))) { (simd_min($0.0, $1), simd_max($0.1, $1)) } }
            for r in c.rims {
                for i in r.indices {
                    let a = r[i], b = r[(i + 1) % r.count], L = dist(a, b)
                    if L < 0.05 { continue }
                    let e = (b - a) / L, inn = perp(e)
                    var s: Float = 0.2
                    while s < L {
                        let q = a + e * s
                        s += 1
                        for (o, road) in [(Float(-0.25), true), (0.25, false)] {
                            n += 1
                            let p = q + inn * o
                            let truth = !box.indices.contains {
                                p.x > box[$0].0.x && p.y > box[$0].0.y && p.x < box[$0].1.x && p.y < box[$0].1.y
                                    && polyContains(c.rims[$0], p)
                            }
                            if ((c.kerbs!.look(p)?.0 ?? 99) > 0) != truth {
                                bad += 1
                                if c.roads.onRoad(p) { real += 1 }
                                var d: Float = 0.25
                                while d < 6 && ((c.kerbs!.look(q + inn * (road ? -d : d))?.0 ?? 99) > 0) != road { d += 0.1 }
                                far.append(d)
                                spots.append((d, p))
                            }
                        }
                    }
                }
            }
            far.sort()
            let len = c.rims.reduce(Float(0)) { t, r in t + r.indices.reduce(Float(0)) { $0 + dist(r[$1], r[(r.count + $1 - 1) % r.count]) }
            }
            log(
                String(
                    format:
                        "kerbs: %d lines, %d points, %.0f km. Height wrong at %d of %d places beside them (%.1f %%); out by %.2f m in the middle, %.2f m at the 90th, %.2f m at worst; %d of them on a road by the plan",
                    c.rims.count, c.rims.reduce(0) { $0 + $1.count }, len / 1000, bad, n, Float(bad) / Float(max(n, 1)) * 100,
                    far.isEmpty ? 0 : far[far.count / 2], far.isEmpty ? 0 : far[far.count * 9 / 10], far.last ?? 0, real))
            for x in spots.sorted(by: { $0.0 > $1.0 }).prefix(6) { log(String(format: "   %.1f m wrong at %.1f, %.1f", x.0, x.1.x, x.1.y)) }
            var kinds = [Int: Int](), low = 0
            for q in c.cols {
                kinds[q.kind, default: 0] += 1
                if q.kind == 1 && q.r < 0.2 { low += 1 }
            }
            log(
                "colliders: polygons \(kinds[0] ?? 0), circles \(kinds[1] ?? 0) of which thin \(low), segments \(kinds[2] ?? 0); loose things \(c.props.count); street edges per 60 m cell \(c.roads.grid.values.map { $0.count }.max() ?? 0) at most"
            )
        }
        /// pictures of how a car stands: `stance [kind]` in a bend, braking, pulling away, two wheels on the pavement
        static func stance(_ a: String) {
            begin()
            g.missions.lines = []
            noHud = true
            g.sky.hour = 13
            g.fixedRain = 0
            let k = Kind.allCases.first { "\($0)" == a } ?? .sedan
            let spot = V2(-700, -455)
            func fresh(_ kmh: Float) -> Vehicle {
                if g.player.vehicle != nil {
                    g.player.vehicle!.vel = .zero
                    g.exitCar(force: true)
                    sim(1.2)
                }
                drop(k, spot)
                sim(1.5, until: { g.player.vehicle != nil })
                let v = g.player.vehicle!
                for o in g.vehicles where o !== v { o.node.removeFromParentNode() }
                g.vehicles = [v]
                v.vel = v.fwd * (kmh / 3.6)
                return v
            }
            func snap(_ n: String, _ v: Vehicle, _ f: Float, _ r: Float, _ up: Float, _ fov: Float = 40) {
                let at = v.node.simdPosition, p = at + v3(v.fwd * f + perp(v.fwd) * r, up)
                g.scene.cam.pos = p
                g.camPos = p
                g.scene.cam.look = at + V3(0, 0.55, 0)
                g.scene.cam.fieldOfView = fov
                g.scene.cut = true
                shot(n, 30)
            }
            func hold() { g.popT = 99 }
            var v = fresh(45)
            sim(0.4, [13], each: hold)
            sim(0.7, [2], each: hold)
            snap("bend_front", v, 6.2, 0, 0.9)
            snap("bend_rear", v, -6.2, 0, 1.2)
            v = fresh(50)
            sim(0.3, each: hold)
            sim(0.5, [1], each: hold)
            snap("brake_side", v, 0, 7, 0.8)
            v = fresh(0)
            sim(0.3, each: hold)
            sim(0.6, [13], each: hold)
            snap("start_side", v, 0, 7, 0.8)
            v = fresh(0)
            let r = perp(v.fwd)
            var d: Float = 0
            while d < 25 && g.city.roads.onRoad(v.pos + r * d) { d += 0.05 }
            let h = v.heading
            v.pos += r * (d - 0.25)
            v.heading = h
            v.vel = .zero
            sim(0.8, [], each: hold)
            log("kerb \(d) m to the right")
            snap("kerb_front", v, 5.6, 2.2, 0.7)
            snap("kerb_side", v, 1.4, 3.4, 0.45, 50)
        }
        /// forty awake cars, spread over the town and then all in one street: time of one picture's worth of driving, contacts and drawing positions included
        static func cost() {
            func mid(_ n: Int = 240, _ f: () -> Void) -> (Double, Double) {
                var t: [Double] = []
                for _ in 0..<n {
                    let a = CACurrentMediaTime()
                    f()
                    t.append((CACurrentMediaTime() - a) * 1000)
                }
                t.sort()
                return (t[n / 2], t[n * 9 / 10])
            }
            for tight in [false, true] {
                for o in g.vehicles { o.node.removeFromParentNode() }
                g.vehicles = []
                g.player.vehicle = nil
                var r = RNG(9)
                let N = g.city.roads.nodes.count - 40, s0 = g.roadSpot(V2(-700, -455))
                for i in 0..<40 {
                    let s =
                        tight
                        ? (s0.0 + headingVec(s0.1) * (Float(i / 2) * 7 - 60) + perp(headingVec(s0.1)) * Float(i % 2 * 3), s0.1)
                        : g.roadSpot(g.city.roads.nodes[Int(r.r(0, Float(N)))].p)
                    let v = g.spawnCar(Kind(rawValue: i % 8)!, 1, s.0, s.1)
                    v.awake = true
                    v.vel = v.fwd * 9
                    v.throttle = 0.4
                    v.turn = i % 3 == 0 ? 0.3 : 0
                }
                let all = mid {
                    g.traffic(1 / 60)
                    for v in g.vehicles {
                        v.awake = true
                        v.health = 100
                    }
                }
                log(
                    String(
                        format: "40 awake cars %@: %.3f ms a picture in the middle, %.3f ms at the 90th",
                        tight ? "in one street" : "over the town", all.0, all.1))
                check(all.0 < 0.3, "driving costs under 0.3 ms a picture")
            }
            for v in g.vehicles { v.awake = true }
            let own = mid {
                for v in g.vehicles {
                    for _ in 0..<2 { _ = v.step(g.city, 0) }
                    v.show(0.5)
                }
            }
            log(String(format: "   of which cars and ground %.3f ms", own.0))
            var h: Float = 0
            let a = CACurrentMediaTime()
            for v in g.vehicles { for k in 0..<2500 { h += g.city.under(v.pos + V2(Float(k % 50) * 0.1, Float(k / 50) * 0.1), 0).up } }
            log(String(format: "one look at the ground: %.0f ns (%.0f)", (CACurrentMediaTime() - a) / 100_000 * 1e9, h))
        }
    }
#endif

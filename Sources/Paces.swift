import simd
import Foundation

/// Setting off, stopping and turning on the spot, measured on what is drawn: the soles of the shoes, the chest, the hips and the hands.
/// It never asks the walk what it believes it is doing: a shoe that is dragged along while the walk calls it "in the air" counts like any other.
/// `lab paces` measures everybody and says pass or fail; `lab paces:turn,f3,m4` one course, some people; `lab pacefilm:start/f19/0.7/2.2/1.57,...` draws a strip each.
enum Paces {
    struct Course {
        var name: String, seconds: Float, speed: (Float) -> Float, spin: (Float) -> Float = { _ in 0 }, from: Float = 0.6,
            floor: (V2) -> Float = { _ in 0 }
    }
    /// Passers-by speed up by 1.4 metres a second in every second and brake with 2.6.
    static let start = Course(
        name: "start", seconds: 21,
        speed: { t in
            let u = t.truncatingRemainder(dividingBy: 5)
            return clampf(min((u - 0.8) * 1.4, (4.2 - u) * 2.6), 0, 1.35)
        })
    /// Somebody who has to go at once, and to stop at once.
    static let quick = Course(
        name: "quick", seconds: 16,
        speed: { t in
            let u = t.truncatingRemainder(dividingBy: 3.2)
            return 1.35 * clampf((u - 0.8) * 4, 0, 1) * clampf((2.6 - u) * 4, 0, 1)
        })
    /// 113 degrees round on the spot, left and right in turn.
    static let turn = Course(
        name: "turn", seconds: 12, speed: { _ in 0 },
        spin: { t in
            let u = t.truncatingRemainder(dividingBy: 2.4)
            return u > 1 && u < 1.9 ? (Int(t / 2.4) % 2 == 0 ? 2.2 : -2.2) : 0
        })
    static let even = Course(name: "even", seconds: 8, speed: { t in clampf((t - 0.5) * 1.4, 0, 1.0) }, from: 3)
    static let courses = [start, quick, turn, even] + kerbs

    struct Result {
        var name = "", slide: Float = 0, slideAt: Float = 0  // the furthest a shoe slid while it touched the ground, in centimetres
        // the trunk in degrees forward: furthest, while standing before anything happens, and on average
        var bow: Float = -90, bowAt: Float = 0, stands: Float = 0, mean: Float = 0
        // how far the hips sank below where they were while standing, in the first 0.9 s of setting off, in centimetres
        var drop: Float = 0, dropAt: Float = 0
        var jolt: Float = 0, joltAt = ""  // the sharpest change of a joint's turning speed within one picture, in degrees a second
        var arm: Float = 0, armAt = ""  // the fastest a forearm or a hand turned against the chest, in degrees a second
        var over: Float { bow - stands }
    }
    private static let watched = [
        "Pelvis", "Spine2", "Head", "L Thigh", "L Calf", "L Foot", "R Thigh", "R Calf", "R Foot", "L UpperArm", "L Forearm", "L Hand",
        "R UpperArm", "R Forearm", "R Hand"
    ]

    /// One person goes over a course; `each` sees every picture of it.
    static func run(_ look: Look, _ c: Course, each: (Float, Figure, V2, Float) -> Void) {
        Floor.ground = { _ in 0 }
        Floor.high = c.floor
        Swing.gust = .zero
        let f = Figure(look), dt: Float = 1 / 60
        var at = V2(0, 0), heading: Float = 0, stride: Float = 0, y: Float = 0
        f.scan?.settle()
        for i in 0..<Int(c.seconds * 60) {
            let t = Float(i) * dt, v = c.speed(t)
            heading += c.spin(t) * dt
            at += headingVec(heading) * v * dt
            stride += dt * Pose.cadence(v)
            y = damp(y, c.floor(at), 10, dt)
            f.node.simdPosition = v3(at, y)
            f.node.simdOrientation = simd_quatf(angle: heading, axis: V3(0, 1, 0))
            Visage.eye = v3(at, y + 1.5) + V3(3, 0, 0)
            f.speed = v
            f.phase = stride
            f.apply(v > 0.2 ? .move(stride, Pose.runs(v), Pose.amp(v)) : .idle(t), dt, rate: 13)
            each(t, f, at, heading)
        }
    }

    /// TELL=1 names every sharp change of a joint and what the hands were doing
    private static let told = ProcessInfo.processInfo.environment["TELL"] != nil

    static func measure(_ look: Look, _ c: Course) -> Result? {
        var r = Result()
        r.name = look.who?.name ?? "zelie"
        var soles: Soles?, joints: Joints?, leans: [Float] = [], calm: [Float] = [], hips: Float? = nil
        run(look, c) { t, f, _, _ in
            guard let b = f.scan, let gap = b.motion?.gap else { return }
            if soles == nil {
                let p = Fitting.tread(b.node, gap)
                guard p.count == 2 && p.allSatisfy({ !$0.isEmpty }) else { return }
                soles = Soles(p)
                joints = Joints(b.rig)
            }
            let up = b.rig.turn(b.spine[1]).act(V3(0, 1, 0)), lean = atan2(up.z, up.y) * 57.3, high = b.rig.spot(0).y * f.tall * 100
            if t > c.from - 0.1 && t < c.from + 0.1 {
                calm.append(lean)
                hips = max(hips ?? 0, high)
            }
            if t < c.from {
                joints!.start(b.rig)
                return
            }
            leans.append(lean)
            if lean > r.bow {
                r.bow = lean
                r.bowAt = t
            }
            if let h = hips, c.name == "start", t.truncatingRemainder(dividingBy: 5) < 1.7, t.truncatingRemainder(dividingBy: 5) > 0.8,
                h - high > r.drop
            {
                r.drop = h - high
                r.dropAt = t
            }
            let s = soles!.step(f, b.rig) * 100
            if s > r.slide {
                r.slide = s
                r.slideAt = t
            }
            let j = joints!.step(b.rig, 1 / 60)
            if j.0 > 1500, told {
                Lab.log(String(format: "%@ %@ %.2f %@ %.0f  %@: ", r.name, c.name, t, j.1, j.0, b.stance) + (b.stand?.doing ?? ""))
            }
            if told, c.name == "start", Int((t * 60).rounded()) % 4 == 0, t.truncatingRemainder(dividingBy: 5) > 0.7,
                t.truncatingRemainder(dividingBy: 5) < 1.8, let m = b.motion
            {
                Lab.log(
                    String(
                        format: "   hips %@ %.2f high %.1f of %.1f, legs %.3f, start %.3f, sole %@", r.name, t, high, hips ?? 0, m.low,
                        b.gait.raised, m.s.map { "\($0.way)" }.joined(separator: " ")))
            }
            if joints!.arm.0 > r.arm {
                r.arm = joints!.arm.0
                r.armAt = String(format: "%@ %.2f", joints!.arm.1, t)
            }
            if j.0 > r.jolt {
                r.jolt = j.0
                r.joltAt = String(format: "%@ %.2f", j.1, t)
            }
        }
        guard !leans.isEmpty else { return nil }
        r.mean = leans.reduce(0, +) / Float(leans.count)
        r.stands = calm.isEmpty ? 0 : calm.reduce(0, +) / Float(calm.count)
        return r
    }

    /// Follows the points of both soles that touch the ground.
    struct Soles {
        private let points: [[(Lab.Sole, Float)]]
        private var old: [[V3]] = [], slid: [Float] = [0, 0], gone = [0, 0]
        /// a sole this close to the ground is seen to touch it, and what stood on it a picture ago may have been this high
        private static let near: Float = 0.006, was: Float = 0.010
        init(_ p: [[(Lab.Sole, Float)]]) { points = p }
        /// how far the shoe that slid further has gone since it came down, in metres
        mutating func step(_ f: Figure, _ g: Rig) -> Float {
            let now = points.map { $0.map { f.node.simdPosition + f.node.simdOrientation.act(Lab.place($0.0, g) * f.tall) } }
            defer { old = now }
            if old.isEmpty { return 0 }
            func height(_ p: V3) -> Float { p.y - Floor.high(V2(p.x, p.z)) }
            for k in 0..<2 {
                let rest = points[k].map { $0.1 * f.tall }, on = now[k].indices.filter { height(now[k][$0]) - rest[$0] < Soles.near }
                if on.isEmpty {
                    gone[k] += 1
                    if gone[k] > 6 { slid[k] = 0 }
                    continue
                }
                gone[k] = 0
                // whoever turns on the ball of the foot does not slide: what counts is the point that moved least
                let moved = on.filter { height(old[k][$0]) - rest[$0] < Soles.was }.map {
                    simd_length(V2(now[k][$0].x - old[k][$0].x, now[k][$0].z - old[k][$0].z))
                }
                slid[k] += moved.min() ?? 0
            }
            return max(slid[0], slid[1])
        }
    }

    /// Follows how fast the bones turn.
    struct Joints {
        private let bones: [(String, Int)]
        private var old: [simd_quatf] = [], speed: [V3] = [], bent: [simd_quatf] = []
        /// the forearm or hand that turned fastest against the chest in this picture
        private(set) var arm: (Float, String) = (0, "")
        init(_ g: Rig) { bones = watched.compactMap { n in g.index("Bip01 " + n).map { (n, $0) } } }
        mutating func start(_ g: Rig) {
            old = bones.map { g.turn($0.1) }
            speed = []
            bent = []
        }
        private mutating func arms(_ g: Rig, _ dt: Float) {
            let home = g.turn(g.chest).inverse, now = bones.map { home * g.turn($0.1) }
            arm = (0, "")
            defer { bent = now }
            if bent.isEmpty { return }
            for i in bones.indices where bones[i].0.hasSuffix("Forearm") || bones[i].0.hasSuffix("Hand") {
                let v = 2 * acos(min(abs(simd_dot(now[i].vector, bent[i].vector)), 1)) / dt * 57.3
                if v > arm.0 { arm = (v, bones[i].0) }
            }
        }
        /// the sharpest change since the last picture, in degrees a second, and which bone it was
        mutating func step(_ g: Rig, _ dt: Float) -> (Float, String) {
            arms(g, dt)
            let now = bones.map { g.turn($0.1) }
            defer { old = now }
            if old.isEmpty { return (0, "") }
            let v = zip(now, old).map { a, b -> V3 in
                var q = a * b.inverse
                if q.real < 0 { q = simd_quatf(vector: -q.vector) }
                let s = simd_length(q.imag)
                return s < 1e-6 ? .zero : q.imag / s * (2 * atan2(s, q.real) / dt * 57.3)
            }
            defer { speed = v }
            var worst: (Float, String) = (0, "")
            if speed.isEmpty { return worst }
            for i in v.indices {
                let d = simd_distance(v[i], speed[i])
                if d > worst.0 { worst = (d, bones[i].0) }
            }
            return worst
        }
    }

    // MARK: what is asked of everybody
    static func looks(_ names: [String]) -> [Look] {
        func one(_ w: Persona) -> Look {
            var q = Look.zelie
            q.who = w
            q.person = w.body
            return q
        }
        return names.isEmpty
            ? [Look.zelie] + Crowd.everyone.map(one)
            : names.flatMap { n in n == "zelie" ? [Look.zelie] : Crowd.everyone.filter { $0.name == n }.map(one) }
    }
    private static func part(_ x: [Float], _ q: Float) -> Float { x.isEmpty ? 0 : x.sorted()[min(x.count - 1, Int(Float(x.count) * q))] }
    private static func worst(_ r: [Result], _ k: (Result) -> Float, _ at: (Result) -> String) -> String {
        r.sorted { k($0) > k($1) }.prefix(5).map { String(format: "%@ %.1f @%@", $0.name, k($0), at($0)) }.joined(separator: ", ")
    }
    private static func clock(_ t: Float) -> String { String(format: "%.2f", t) }

    static func check(_ only: [String] = []) -> [(Bool, String)] {
        if only == ["hands"] { return hands() }
        let chosen = courses.filter { only.contains($0.name) }, who = looks(only.filter { n in !courses.contains { $0.name == n } })
        Figure.prepare(who)
        var out: [(Bool, String)] = []
        for c in chosen.isEmpty ? courses : chosen {
            let r = who.compactMap { measure($0, c) }
            if r.count != who.count || r.isEmpty {
                out.append((false, "\(c.name) measured \(r.count) of \(who.count) people"))
                continue
            }
            /// `most` for the one in the middle and for the worst one
            func ask(_ what: String, _ k: (Result) -> Float, _ at: (Result) -> String, mid: Float, end: Float, share: Float = 1) {
                let x = r.map(k), m = part(x, 0.5), e = share < 1 ? part(x, share) : x.max()!
                out.append(
                    (
                        m <= mid && e <= end,
                        String(
                            format: "%@: %@, middle %.1f (at most %.1f), %@ %.1f (at most %.1f): ", c.name, what, m, mid,
                            share < 1 ? "nine in ten under" : "worst", e, end) + worst(r, k, at)
                    ))
            }
            switch c.name {
            case "start":
                ask("trunk forward, degrees", { $0.bow }, { clock($0.bowAt) }, mid: 18, end: 28)
                ask("hips sink, cm", { $0.drop }, { clock($0.dropAt) }, mid: 4, end: 4)
                ask("shoes slide, cm", { $0.slide }, { clock($0.slideAt) }, mid: 1, end: 1)
            case "quick":
                ask("trunk forward, degrees", { $0.bow }, { clock($0.bowAt) }, mid: 28, end: 40)
                ask("shoes slide, cm", { $0.slide }, { clock($0.slideAt) }, mid: 1, end: 1)
            case "turn":
                ask("trunk further forward than standing, degrees", { $0.over }, { clock($0.bowAt) }, mid: 9, end: 18)
                ask("shoes slide, cm", { $0.slide }, { clock($0.slideAt) }, mid: 1, end: 1)
            case "kerbs", "kerbs2", "kerbs3": ask("shoes slide, cm", { $0.slide }, { clock($0.slideAt) }, mid: 1, end: 1)
            default:
                ask("trunk forward on average, degrees", { $0.mean }, { clock($0.bowAt) }, mid: 15, end: 20)
                ask("shoes slide, cm", { $0.slide }, { clock($0.slideAt) }, mid: 1, end: 1)
            }
            ask("forearms and hands turn, degrees a second", { $0.arm }, { $0.armAt }, mid: 900, end: 900)
            ask("change of a joint's speed in one picture, degrees a second", { $0.jolt }, { $0.joltAt }, mid: 2500, end: 2500)
        }
        return only.isEmpty ? out + hands() : out
    }

    /// Measure every picture up to the fourth time the left ankle overtakes the right.
    private struct Walk {
        var traits = "", track: [Float] = [], angles: [Float] = [], leads = 0, ahead = false
        init(_ look: Look) {
            let c = Course(name: "same", seconds: 6, speed: { clampf(($0 - 0.5) * 3, 0, 1) * 1.35 })
            run(look, c) { t, f, _, _ in
                guard let b = f.scan, let l = b.limbs, leads < 4 else { return }
                if traits.isEmpty { traits = b.gait.traits + (b.stand.map { "\($0.manner)" } ?? "") }
                let g = b.rig, d = g.spot(l.legs[0].foot) - g.spot(l.legs[1].foot)
                if d.z < -0.04 { ahead = false }
                if t > 0.9 && d.z > 0.04 && !ahead {
                    ahead = true
                    leads += 1
                }
                track.append(d.x * f.tall)
                let chest = g.turn(b.spine[1]), up = chest.act(V3(0, 1, 0)), fw = chest.act(V3(0, 0, 1)), hip = g.turn(0).act(V3(0, 0, 1))
                angles.append(atan2(up.z, up.y))
                angles.append(wrapPi(atan2(fw.x, fw.z) - atan2(hip.x, hip.z)))
                for k in l.legs {
                    let toe = g.spot(k.toe) - g.spot(k.foot)
                    angles.append(atan2(toe.x, toe.z))
                }
                for k in l.arms {
                    let e = g.spot(k.fore), a = simd_normalize(e - g.spot(k.upper)), h = simd_normalize(g.spot(k.hand) - e)
                    angles.append(acos(clampf(simd_dot(a, h), -1, 1)))
                }
            }
        }
    }
    /// Make everybody twice in opposite orders, after different numbers of other people.
    static func same() -> (Bool, String) {
        let who = looks([])
        Figure.prepare(who)
        let first = who.map(Walk.init)
        _ = Figure(.zelie)
        let again = who.reversed().map(Walk.init).reversed()
        var mm: Float = 0, deg: Float = 0, odd: [String] = []
        for (w, pair) in zip(who, zip(first, again)) {
            let (a, b) = pair, width = zip(a.track, b.track).map { abs($0 - $1) * 1000 }.max() ?? .infinity
            let angle = zip(a.angles, b.angles).map { abs(wrapPi($0 - $1)) * 180 / Float.pi }.max() ?? .infinity
            mm = max(mm, width)
            deg = max(deg, angle)
            if a.traits != b.traits || a.leads != 4 || b.leads != 4 || a.track.count != b.track.count || !(width <= 3 && angle <= 0.3) {
                odd.append(w.who?.name ?? "zelie")
            }
        }
        let ways = Set(first.map(\.traits)).count
        return (
            odd.isEmpty && ways == who.count,
            "three strides, \(who.count) people made twice, \(odd.count) differ \(odd.prefix(5)), \(ways) ways of walking"
                + String(format: ", track %.2f mm, lean/toes/twist/elbows %.3f degrees", mm, deg)
        )
    }

    /// Strips of drawings: course / person / from / to / where one looks from, in radians from the front (1.57 the side, 3.14 behind) [/ pictures]
    static func film(_ rows: [String]) {
        let all = rows.map { $0.split(separator: "/").map(String.init) }.filter { $0.count >= 5 },
            most = all.map { $0.count > 5 ? Int($0[5])! : 13 }.max() ?? 13
        var cells: [Lab.Cell] = []
        Figure.prepare(looks(all.map { $0[1] }))
        for p in all {
            guard let c = courses.first(where: { $0.name == p[0] }), let who = looks([p[1]]).first, let from = Float(p[2]),
                let to = Float(p[3]), let view = Float(p[4])
            else { continue }
            var row: [Lab.Cell] = [], next = from
            run(who, c) { t, f, at, h in
                guard t >= next - 1e-3, row.count < most, let b = f.scan, let s = Fitting.skin(b.node) else { return }
                next += (to - from) / Float(most - 1)
                row.append(
                    Lab.Cell(
                        s: s, at: v3(at, 0), turn: h, size: f.tall, view: view - h, name: String(format: "%@ %@ %.2f", p[1], c.name, t)))
            }
            while row.count < most, let l = row.last { row.append(l) }
            cells += row
        }
        let file = Lab.out + "/pacefilm.jpg"
        Lab.paint(cells, most, file)
        Lab.log(file)
    }
}

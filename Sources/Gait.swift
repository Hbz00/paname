import simd
import Foundation

/// One way of walking: which recordings are mixed at which speed, and what makes this person's walk their own.
final class Gait {
    /// a recording of a walk and where in it the left heel comes down
    struct Way {
        enum Part { case own, quick, hands, jog, run, rear }
        // down: from when to when the left shoe is on the ground, the right one half a stride later; share: how much of this person's own walk it is
        var clip: Clip, heel: Float, late: Float, down: V2, part = Part.own, share: Float = 1
        /// recordings of more than one stride: the moments when a heel comes down, left and right in turn, as parts of the recording, one stride on at the end
        var marks: [Float] = []
        var laps: Int { marks.isEmpty ? 1 : (marks.count - 1) / 2 }
        var step: Float { simd_length(clip.travel) / Float(laps) }
        /// the moment in the recording after so many strides. Nobody's left and right step last equally long, but at an even speed that would be a limp, so the recording runs a little faster through the longer one
        func at(_ n: Float) -> Float {
            let p = n - floor(n)
            if marks.isEmpty {
                let x = p + late * (1 - cos(p * 2 * .pi)) / 2 + heel
                return x - floor(x)
            }
            let N = marks.count - 1
            var x = ((n - down.x) * 2).truncatingRemainder(dividingBy: Float(N))
            if x < 0 { x += Float(N) }
            let i = min(Int(x), N - 1), u = x - Float(i), h = marks[i + 1] - marks[i],
                a = i > 0 ? marks[i] - marks[i - 1] : marks[N] - marks[N - 1],
                b = i + 2 <= N ? marks[i + 2] - marks[i + 1] : marks[1] - marks[0]
            let m0 = 2 * a * h / (a + h), m1 = 2 * h * b / (h + b),
                y = marks[i] + u * (m0 + u * (3 * h - 2 * m0 - m1 + u * (m0 + m1 - 2 * h)))
            return y - floor(y)
        }
        init(clip: Clip, heel: Float, late: Float, down: V2, part: Part = .own, share: Float = 1) {
            self.clip = clip
            self.heel = heel
            self.late = late
            self.down = down
            self.part = part
            self.share = share
        }
        /// one of the recorded ways of walking, by its name, for a man or a woman; "~" at the end is the same with left and right changed over
        init?(_ s: Strides, _ name: String, _ female: Bool, _ part: Part, _ share: Float) {
            let flip = name.hasSuffix("~"), n = (female ? "" : "m_") + (flip ? String(name.dropLast()) : name)
            guard let c = s.clip(n, mirrored: flip), let q = s.info[n], q.left.count == q.right.count, q.left.count > 0, Gait.usable(c)
            else { return nil }
            clip = c
            heel = 0
            late = 0
            self.part = part
            self.share = share
            let k = q.left.count
            var m: [Float] = []
            for i in 0..<(2 * k) {
                var x = q.time(Float(i) / 2, mirrored: flip) / c.length
                while let l = m.last, x <= l { x += 1 }
                m.append(x)
            }
            m.append(m[0] + 1)
            marks = m
            var sum: Float = 0
            for (l, o) in [(q.left, q.right), (q.right, q.left)].enumerated() {
                for i in 0..<k {
                    let a = o.0[i].heel, h = l == 0 ? o.1[i].heel - a : (i + 1 < k ? o.1[i + 1].heel : o.1[0].heel + c.length) - a,
                        on = o.0[i].toe - a, next = (i + 1 < k ? o.0[i + 1].heel : o.0[0].heel + c.length) - a
                    sum += on < h ? on / h * 0.5 : 0.5 + (on - h) / max(next - h, 0.05) * 0.5
                }
            }
            down = V2(Way.lead, Way.lead + clampf(sum / Float(2 * k), 0.25, 0.70))
        }
        /// the clock begins when a leg is furthest in front, a moment before its heel is down
        static let lead: Float = 0.025
    }
    /// this person's own takes, then the ones for when it has to go quicker, for what the hands do, and for running
    private(set) var ways: [Way]
    let who: Persona
    private(set) var phase: Float = 0, on = false
    private var was: Float = 0, sp: Float = 0, lap = 0
    // stride length, feet apart, hips from side to side and tipping, trunk forward, arms left and right, how high knees come, how bent they stay, toes outward, bounce
    var reach: Float = 1, width: Float = 0, sway: Float = 1, roll: Float = 1, lean: Float = 0, swing = V2(1, 1), knee: Float = 0,
        sink: Float = 0, out: Float = 0, jaunt: Float = 0
    /// for every recording: when the left leg is furthest in front, how much later than half a stride the right one is, how long after that the shoe is on the ground, and for how much of the stride
    private static let heels: [String: V4] = [
        "f_walk_stroll_01": V4(0.223, 0.020, 0.025, 0.64), "f_walk_neutral": V4(0.232, -0.046, 0.022, 0.60),
        "f_walk_neutral_01": V4(0.198, -0.004, 0.025, 0.625), "f_walk_fast_01": V4(0.164, 0.054, 0.022, 0.615),
        "f_run_neutral": V4(0.232, 0.004, 0.070, 0.27),
        "m_walk_stroll_01": V4(0.684, -0.037, 0.030, 0.64), "m_walk_neutral": V4(0.194, -0.054, 0.025, 0.585),
        "m_walk_neutral_01": V4(0.648, 0.017, 0.022, 0.67), "m_walk_fast_01": V4(0.686, 0, 0.022, 0.605),
        "m_run_neutral": V4(0.248, 0, 0.095, 0.275)
    ]
    static func usable(_ c: Clip?) -> Bool {
        guard let c else { return false }
        return c.speed.isFinite && c.speed > 0
    }
    init?(_ w: Persona, _ o: Outline, _ clip: (String) -> Clip?, _ seed: Int, strides: Strides? = Strides.shared) {
        who = w
        seedy = seed
        let p = w.female ? "f_" : "m_"
        var r = RNG(Hair.seed(w.name) &* 31 &+ UInt64(seed))
        let mid = (w.walk + seed) % 2 == 0 ? "walk_neutral" : "walk_neutral_01", m = Manner(w, o, seed)
        func way(_ n: String, _ q: Way.Part = .own, _ share: Float = 1) -> Way? {
            guard let c = clip(p + n), Gait.usable(c) else { return nil }
            let h = Gait.heels[p + n] ?? V4(0.2, 0, 0.025, 0.62)
            return Way(clip: c, heel: h.x, late: h.y, down: V2(h.z, h.z + h.w), part: q, share: share)
        }
        guard let walk = way(mid) ?? way("walk_neutral"), let run = way("run_neutral", .run) else { return nil }
        if let s = strides {
            func take(_ n: String, _ q: Way.Part, _ share: Float) -> Way? {
                n.hasPrefix("walk") ? way(n, q, share) : Way(s, n, w.female, q, share)
            }
            var l = m.takes.compactMap { take($0.0, .own, $0.1) }
            if l.isEmpty { l = [walk] }
            let sum = l.reduce(0) { $0 + $1.share }
            for i in l.indices { l[i].share /= sum }
            // quick, short steps or long ones: the rhythm somebody was recorded with, half of it
            reach = 1 + 0.5 * l.reduce(0) { $0 + $1.share * (clampf($1.step / (2 * Gait.pace($1.clip.speed)), 0.6, 1.25) - 1) } - 0.03
            ways = l + [take(m.quick, .quick, 1), take(m.jog, .jog, 1)].compactMap { $0 } + [run]
            still = (s, m.takes.max { $0.1 < $1.1 }?.0 ?? "Neutral_walk")
        } else {
            let slow = way("walk_stroll_01")
            ways = [slow, slow == nil || walk.clip.speed > 0.8 ? walk : nil, way("walk_fast_01", .quick)].compactMap { $0 } + [run]
            still = nil
        }
        let old = smooth(0.35, 1, w.age), heavy = max(w.girth, 0),
            heels = w.female && [.f05, .f11].contains(Shoe(w.body)) && !w.outfit.contains { $0.kind == .trainers }
        reach += r.r(-0.07, 0.07) - 0.20 * old - 0.05 * heavy - (heels ? 0.09 : 0)
        width = r.r(-0.008, 0.014) + 0.030 * heavy + 0.022 * old - (heels ? 0.016 : 0) - (w.female ? 0.006 : -0.006)
        sway = 1 + r.r(-0.35, 0.45) + (heels ? 0.55 : 0) + 0.35 * heavy
        roll = 1 + r.r(-0.4, 0.5) + (heels ? 0.6 : 0)
        lean = r.r(-0.035, 0.050) + 0.05 * old
        knee = r.r(-0.12, 0.18) - 0.30 * old
        sink = 0.018 * old + r.r(0, 0.006)
        out = r.r(-3, 9) + 8 * heavy + 5 * old
        jaunt = r.r(-0.3, 0.6) * (1 - old)
        reach = clampf(reach * m.reach, 0.72, 1.16)
        out += m.toes
        var arms = r.r(0.75, 1.25)
        if m.way == .easy, let s = Gait.spread(w) {
            width = mix(-0.016, 0.026, s.x) + 0.030 * heavy + 0.022 * old - (heels ? 0.012 : 0)
            sway = mix(0.55, 1.75, s.y) + (heels ? 0.4 : 0)
            roll = mix(1.8, 0.45, s.y) + (heels ? 0.4 : 0)
            arms = mix(0.55, 1.40, s.w)
        }
        let a = arms * (1 - 0.45 * old), odd = r.r(0.85, 1.0)
        swing = r.chance(0.5) ? V2(a, a * odd) : V2(a * odd, a)
        if o.strap == 1 { if o.side > 0 { swing.x *= 0.25 } else { swing.y *= 0.25 } }
    }
    /// The same seed follows a name through changes of body, even for a uniform.
    static func number(_ w: Persona, body _: Int = 0) -> Int { Int(Hair.seed(w.name) % 997) }
    /// Spread track, hips, elbows and arm swing evenly by the number in a passer-by's name.
    static func spread(_ w: Persona) -> SIMD4<Float>? {
        guard let sex = w.name.first, sex == "f" || sex == "m", let n = Int(w.name.dropFirst()), (0..<24).contains(n) else { return nil }
        let i = n * 2 + (sex == "f" ? 1 : 2), x = SIMD4<Double>(0.8567, 0.7339, 0.6287, 0.5386) * Double(i) + 0.5
        return SIMD4<Float>(x - x.rounded(.down))
    }

    /// Hands can stay in pockets when setting off, even changing the recording. Choose the idle pose here by name before Stand considers what other people have been doing.
    private var pause: Float = 0, waiting: String?, visits = 0
    func rest(_ g: Rig, _ q: Stand, _ scene: String?, _ active: Bool, _ dt: Float) -> String? {
        if active || scene != nil || Stand.only != nil {
            pause = 0
            waiting = nil
            return scene
        }
        // A pose already taken at a restart has its own idle clock in Stand.
        // Leave it in charge until the next change of activity.
        if q.fresh && q.st.name != "loose" {
            waiting = nil
            pause = .infinity
            return nil
        }
        let first = pause == 0 && !q.fresh
        pause -= dt
        if pause > 0 && !q.fresh { return waiting }
        // Stand supplies the winded pose for 3.5 + 3 * winded seconds, then would make a shared choice.
        if first && q.winded > 0.62 {
            pause = 3.4 + 3 * q.winded
            return nil
        }
        visits += 1
        var r = RNG(Hair.seed(who.name) &+ UInt64(visits) &* 104729)
        pause = r.r(6, 14)
        // The first idle picture at load precedes the first input from the player.
        if (q.player || who.name == Crowd.zelie.name) && (first || q.fresh) {
            waiting = "loose"
            return waiting
        }
        var choices: [(Float, String)] = []
        for a in Stance.idle where a.name != q.st.name {
            let f = a.fits(who, q.out)
            if f > 0 { choices.append((-log(max(r.f(), 1e-6)) / f, a.name)) }
        }
        waiting = "loose"
        for (_, n) in choices.sorted(by: { $0.0 < $1.0 }).prefix(6) {
            if let s = Stance.named(n, q.out, visits), q.clears(g, s) {
                waiting = n
                break
            }
        }
        return waiting
    }
    /// everything that belongs to a person's walk, as text: for the test that somebody who comes back still walks the same
    var traits: String {
        "\(ways.map { "\($0.clip.name) \($0.share)" }) \(reach) \(width) \(sway) \(roll) \(lean) \(swing) \(knee) \(sink) \(out) \(jaunt) \(rests.map(\.name))"
    }
    private struct Shoe: Equatable {
        let n: String
        init(_ b: String) { n = b }
        static let f05 = Shoe("f05"), f11 = Shoe("f11")
    }
    private let still: (Strides, String)?  // where starts, stops and turns come from, and which way of walking they belong to

    /// what the hands do changes the whole walk: the recording of somebody with hands in the pockets, behind the back, folded or at a telephone takes over most of it. Looked up once for each person, the first time it happens
    func holds(_ name: String?) {
        guard name != held else { return }
        held = name
        guard let n = name, grips[n] == nil, let (s, _) = still else { return }
        guard let w = Way(s, n, who.female, .hands, 1) else {
            grips[n] = -1
            return
        }
        let i = ways.count - 1
        ways.insert(w, at: i)
        if shares.count > i { shares.insert(0, at: i) }
        grips[n] = i
    }
    private var held: String? = nil, grips: [String: Int] = [:]
    /// ways of standing about that go with this way of walking: next to nothing moves in them, so they come between the livelier ones
    lazy var rests: [Clip] = {
        guard let (s, own) = still else { return [] }
        let n = own.replacingOccurrences(of: "~", with: "").replacingOccurrences(of: "_walk", with: ""), f = who.female ? "" : "m_"
        return (["Proud", "Heavyset", "Elated", "Rushed"].contains(n) ? [n, "Neutral"] : ["Neutral"]).compactMap {
            s.clip(f + $0 + "_idle", mirrored: seedy % 2 == 1)
        }
    }()
    private let seedy: Int
    /// how long one step is at a speed, in metres, for legs of ordinary length: people walk faster with longer steps and with more of them
    private static let steps: [(Float, Float)] = [
        (0, 0.34), (0.5, 0.42), (0.9, 0.55), (1.4, 0.74), (2.0, 0.95), (3.0, 1.16), (3.9, 1.35), (5.5, 1.68), (7.4, 2.0)
    ]
    static func pace(_ v: Float) -> Float {
        for i in 1..<steps.count where v < steps[i].0 {
            let a = steps[i - 1], b = steps[i]
            return mix(a.1, b.1, (v - a.0) / (b.0 - a.0))
        }
        return steps.last!.1
    }
    /// sets the recordings to the right moment and mixture. `first` is the leg that is free to go, left 0; `air` says that it is off the ground already
    func stride(
        _ g: Rig, speed: Float, scale: Float, first: Int, air: Bool = false, spin: Float = 0, goal: Float = 0, stops: Bool = false,
        _ dt: Float
    ) {
        if lands.count != ways.count { measure(g) }
        let start = !on
        if start {
            on = true
            sp = speed
        }
        sp += (speed - sp) * (1 - exp(-22 * dt))
        let v = max(sp, 0.12) / max(scale, 0.3)
        var mix = [Float](repeating: 0, count: ways.count), i = 0
        let last = ways.count - 1
        // from walking to running over a small range, and not back and forth
        if last > 0 {
            let edge: Float = was > 0 ? 2.05 : 2.45
            if start { was = v > edge ? 1 : 0 } else if frac(phase * 2) < 0.25 || abs(v - edge) > 0.8 { was = v > edge ? 1 : 0 }
        }
        if was > 0 {
            mix[last] = 1
            if let j = ways.firstIndex(where: { $0.part == .jog }) {
                let u = 0.85 - 0.60 * smooth(2.2, 3.4, v) - 0.25 * smooth(4, 6, v)
                mix[j] = u
                mix[last] = 1 - u
            }
        } else if still == nil {
            while i < last - 1 && v > ways[i + 1].clip.speed * reach { i += 1 }
            let top = max(last - 1, 0), a = ways[min(i, top)].clip.speed * reach, b = ways[min(i + 1, top)].clip.speed * reach,
                u = i >= top ? 0 : clampf((v - a) / max(b - a, 0.05), 0, 1)
            mix[min(i, top)] += 1 - u
            mix[min(i + 1, top)] += u
        } else {
            let q = ways.contains { $0.part == .quick } ? smooth(1.45, 2.2, v) * 0.8 : 0
            for (k, w) in ways.enumerated() { if w.part == .own { mix[k] = w.share * (1 - q) } else if w.part == .quick { mix[k] = q } }
            if let h = held, let k = grips[h], k >= 0 {
                let c: Float = 0.75 * (1 - 0.6 * q)
                for i in mix.indices { mix[i] *= 1 - c }
                mix[k] = c
            }
        }
        for k in mix.indices {
            let m = shares.count > k ? shares[k] : mix[k]
            var n = m + (mix[k] - m) * (1 - exp(-9 * dt))
            if n < 0.004 && mix[k] == 0 { n = 0 }
            if shares.count > k { shares[k] = n } else { shares.append(n) }
        }
        let t = shares.reduce(0, +)
        var L: Float = 0
        run = 0
        for k in shares.indices {
            shares[k] /= max(t, 1e-4)
            L += shares[k] * ways[k].step
            if ways[k].part == .run || ways[k].part == .jog { run += shares[k] }
        }
        var pace: Float = 0
        for k in shares.indices where ways[k].part != .run && ways[k].part != .jog { pace += shares[k] * ways[k].clip.speed }
        vigour = run > 0.99 ? 1 : clampf(v * (1 - run) / max(pace, 0.2), 0.6, 1.7)
        let own = 1 + (reach - 1) * (1 - run)
        length = 2 * Gait.pace(v) * own
        stretch = clampf(length / max(L, 0.3), 0.30, 1.75)
        even = stretch
        fast = smooth(4.2, 7, v)
        // steps have a quickest and a slowest beat, whatever the speed: the first one is made at once
        beat = clampf(v / max(length, 0.2), 0.62 + 0.2 * smooth(0.4, 2, abs(spin)), 2.2)
        beat = max(beat, abs(spin) / 3.6)
        if goal > speed + 0.2 {
            let q = goal / max(scale, 0.3)
            beat = max(beat, 0.88 * q / (2 * Gait.pace(q)))
        }
        if stops { beat = max(beat, 1.35) }
        beat = min(beat * hurry, max(beat, 2.6))
        if v / max(length, 0.2) < beat { stretch = clampf(v / beat / max(L, 0.3), 0.12, 1.75) }
        if nudge != 1 {
            beat *= nudge
            stretch /= nudge
        }
        if start {
            phase = frac(window(first).1 + (air ? 0.12 : 0))
            leave(g, first, air)
        }
        let from = onset(dt)
        for i in 0..<2 {
            if frac(phase - window(i).0) + dt * beat >= 1 { falls += 1 }
        }
        phase += dt * beat
        if phase >= 1 {
            lap = (lap + 1) % 12
            phase = frac(phase)
        }
        let n = back ? -(Float(lap) + phase) : Float(lap) + phase
        let rest = 1 - (from?.2 ?? 0)
        var l = ways.indices.compactMap { shares[$0] > 0 ? (ways[$0].clip, ways[$0].at(n) * ways[$0].clip.length, shares[$0] * rest) : nil }
        if let f = from { l.append(f) }
        raised = l.reduce(0) { $0 + $1.2 * ($1.0.raised.isEmpty ? 0 : $1.0.raised[min(Int($1.1 * $1.0.fps), $1.0.frames - 1)]) }
        g.stride(l)
    }
    /// how often a foot has come down in the recorded walk
    private(set) var falls = 0
    /// how much higher the hips are than the recorded feet were meant for
    private(set) var raised: Float = 0
    /// walking backwards is the recording from its end to its start; everything about the order of the feet stays as it is
    private(set) var back = false
    func turn(back b: Bool) {
        if b != back {
            back = b
            if on {
                phase = frac(-phase)
                lap = 11 - lap
            }
        }
    }
    /// the moment when foot `i` is `c` of a stride after it came down
    func meet(_ i: Int, _ c: Float) { phase = frac(window(i).0 + c) }
    private func frac(_ x: Float) -> Float { x - floor(x) }
    /// how far ahead of the hips foot `i` comes down next. Nobody's steps are all equally long, so this looks at the very step that comes in every recording
    func landing(_ i: Int) -> Float {
        if back || lands.count != shares.count { return (0.31 - 0.07 * run) * stretch }
        let n = Float(lap) + phase
        var z: Float = 0
        for k in shares.indices where shares[k] > 0 {
            let l = lands[k], x = ((n - ways[k].down.x - Float(i) / 2 - 1e-4).rounded(.up) * 2 + Float(i))
            z += shares[k] * l[((Int(x) % l.count) + l.count) % l.count]
        }
        if let c = setOff {
            let q = i == c.foot && c.q < c.marks[1].0 ? 1 : (i != c.foot && c.q < c.marks[2].0 ? 2 : 0)
            if q > 0 {
                let e = gone(c, c.marks[q].0)
                z += (c.lands[q - 1] - z) * e
            }
        }
        return z * stretch
    }
    /// how much further ahead and further out than that the whole sole comes to lie, on the average of many people, until this one's own feet have learnt it
    var miss: V2 { V2(0.037 - 0.092 * run, -0.007 - 0.014 * run) }
    /// where the ankle is ahead of the hips whenever a heel comes down, left and right in turn, for every recording, measured on these legs
    private var lands: [[Float]] = []
    private func measure(_ g: Rig) {
        lands = ways.map { w in Gait.ahead(g, w.clip, (0..<2 * w.laps).map { ($0 % 2, w.at(w.down.x + Float($0) / 2) * w.clip.length) }) }
    }
    private static func ahead(_ g: Rig, _ c: Clip, _ at: [(Int, Float)]) -> [Float] {
        let n = c.bones.count, ix = Dictionary(c.bones.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a }),
            feet = ["L", "R"].map { g.index("Bip01 \($0) Foot") ?? 0 }
        func z(_ foot: Int, _ f: Int) -> Float {
            var i = foot, p = g.t[i]
            while g.parent[i] >= 0 {
                i = g.parent[i]
                let q = ix[g.bones[i].name].map { c.rot[f * n + $0] } ?? g.r[i]
                p = q.act(p)
                if g.parent[i] >= 0 { p += g.t[i] }
            }
            return p.z
        }
        return at.map { foot, t in
            let x = clampf(t * c.fps, 0, Float(c.frames - 1)), a = min(Int(x), c.frames - 2), u = x - Float(a)
            return z(feet[foot], a) * (1 - u) + z(feet[foot], a + 1) * u
        }
    }
    /// when a shoe comes down and when it leaves, as parts of a stride
    func window(_ i: Int) -> (Float, Float) {
        let h: Float = i == 0 ? 0 : 0.5
        if shares.isEmpty { return (h, h + 0.6) }
        var a: Float = 0, b: Float = 0
        for k in shares.indices {
            a += shares[k] * ways[k].down.x
            b += shares[k] * ways[k].down.y
        }
        b = max(b - 0.05 * fast, a + 0.12)
        return back ? (1 - h - b, 1 - h - a) : (h + a, h + b)
    }
    private var shares: [Float] = [], fast: Float = 0
    private(set) var length: Float = 1.3, stretch: Float = 1, beat: Float = 1
    private var even: Float = 1
    /// how much of this is running, and how much wider arms swing than when it was recorded, because the walk is quicker than that
    private(set) var run: Float = 0, vigour: Float = 1
    /// a recorded start, stop or turn, and where in it this person is
    struct Cut {
        var clip: Clip, t: Float, marks: [(Float, Float)] = [], falls: [[Footfall]] = [], deg: Float = 0, q: Float = 0, left: Float = 0,
            foot = 0, lands: [Float] = []
    }
    private var setOff: Cut? = nil, halted: Cut? = nil, round: Cut? = nil, calm: Float = 0
    /// the foot that has to go now in a turn on the spot, and how long it is in the air
    private(set) var cue: (foot: Int, dur: Float)? = nil
    var turns: Bool { round != nil }
    /// a transition in this person's own way, or an ordinary one (whoever hangs the head too: that start looks at the ground); `foot` (left 0) goes first on a start and comes down last on a stop, `way` is where a turn goes (left 1). Left and right change places where the recording has them the other way round
    private func cut(_ kind: String, foot: Int? = nil, way: Float = 0) -> Cut? {
        guard let (s, own) = still else { return nil }
        let style =
            own.hasPrefix("walk") || own.hasPrefix("Depressed")
            ? "Neutral" : own.replacingOccurrences(of: "~", with: "").replacingOccurrences(of: "_walk", with: "")
        // the ordinary turn was recorded with the head left behind; who turns round looks ahead
        for n in kind == "turn" ? [style == "Neutral" ? "Proud" : style, "Proud"] : [style, "Neutral"] {
            let name = (who.female ? "" : "m_") + n + "_" + kind
            guard let q = s.info[name] else { continue }
            let flip = foot.map { ($0 == 0) != (q.foot == .left) } ?? ((q.turnDegrees ?? 0) * way < 0)
            if flip && !q.mirror { continue }
            guard let c = s.clip(name, mirrored: flip, still: true) else { continue }
            return Cut(clip: c, t: 0, falls: flip ? [q.right, q.left] : [q.left, q.right], deg: abs(q.turnDegrees ?? 0))
        }
        return nil
    }
    /// sets off: the moments when the first foot leaves and lands and when the other one lands are put on the clock of the walk
    private func leave(_ g: Rig, _ i: Int, _ air: Bool) {
        setOff = nil
        halted = nil
        round = nil
        cue = nil
        guard var c = cut("start", foot: i), let up = c.falls[i].first?.toe, c.falls[i].count > 1 else { return }
        let o = c.falls[1 - i], w = window(i), fly = max(1 - (w.1 - w.0), 0.2), last = o.count > 1 ? o[1].heel : c.clip.length
        c.marks = [(0, up), (fly, c.falls[i][1].heel), (fly + 0.5, max(last, c.falls[i][1].heel + 0.05))]
        c.q = air ? 0.12 : 0
        c.foot = i
        c.lands = Gait.ahead(g, c.clip, [(i, c.marks[1].1), (1 - i, c.marks[2].1)])
        setOff = c
    }
    /// how much of the start is seen after so much of a stride
    private func gone(_ c: Cut, _ q: Float) -> Float { (0.92 - 0.55 * run) * (1 - smooth(0.30, c.marks[2].0, q)) }
    private func onset(_ dt: Float) -> (Clip, Float, Float)? {
        guard var c = setOff else { return nil }
        let m = c.marks, k = c.q < m[1].0 ? 0 : 1, u = (c.q - m[k].0) / (m[k + 1].0 - m[k].0), share = gone(c, c.q)
        if share < 0.004 {
            setOff = nil
            return nil
        }
        c.q += dt * beat
        setOff = c
        return (c.clip, clampf(m[k].1 + (m[k + 1].1 - m[k].1) * u, 0, c.clip.length), share)
    }
    /// comes to a halt: `foot` is the one that still has to come down, in about `soon` seconds
    func halt(_ foot: Int, _ soon: Float) {
        halted = nil
        guard sp < 4.5, var c = cut("stop", foot: foot), let down = c.falls[foot].last?.heel else { return }
        c.t = max(down - soon, 0)
        c.left = c.clip.length - c.t
        halted = c
    }
    /// what the body does while the feet stand or go round on the spot: the end of a stop, or a turn that runs as fast as the body turns; nil when it just stands
    func settle(_ spin: Float, _ dt: Float) -> (clip: Clip, t: Float, fade: Float, held: Bool)? {
        cue = nil
        if var c = round {
            if abs(spin) < 0.35 { calm += dt } else { calm = 0 }
            let rate = clampf(abs(spin) * 57.3 / max(c.deg / c.clip.length, 1), calm > 0 ? 0.8 : 0.4, 2.4), was = c.t
            c.t += dt * rate
            if c.t >= c.clip.length - 0.02 || calm > 0.25 || spin * c.left < -0.35 {
                round = nil
                return nil
            }
            for i in 0..<2 {
                for (n, f) in c.falls[i].enumerated() where f.toe > was && f.toe <= c.t && n + 1 < c.falls[i].count {
                    cue = (i, clampf((c.falls[i][n + 1].heel - f.toe) / rate, 0.22, 0.50))
                }
            }
            round = c
            return (c.clip, c.t, 0.22, true)
        }
        if abs(spin) > 0.8, var c = cut("turn", way: spin) {
            halted = nil
            c.left = spin > 0 ? 1 : -1
            let i = c.falls[0].count > 1 && c.falls[1].count > 1 && c.falls[0][0].toe < c.falls[1][0].toe ? 0 : 1
            c.t = max((c.falls[i].first?.toe ?? 0) - 0.03, 0)
            calm = 0
            round = c
            return (c.clip, c.t, 0.22, true)
        }
        if var c = halted {
            c.left -= dt
            if c.left < 0.12 {
                halted = nil
                return nil
            }
            halted = c
            return (c.clip, c.t, 0.18, false)
        }
        return nil
    }
    func stop() {
        on = false
        shares = []
        run = 0
        hurry = 1
    }
    /// more than 1 when a standing foot would be left too far behind before its turn comes: the steps get quicker and shorter
    var hurry: Float = 1
    /// how far behind the hips an ankle is when it leaves, at an even speed of `v`
    func trail(_ v: Float) -> Float {
        let w = window(0), walk = 1 - run
        return (w.1 - w.0) * length * (1 - 0.12 * walk) - (0.31 - 0.07 * run) * even + 0.07 * run
    }
    /// a little quicker or slower than this person would go, to fall out of step with somebody beside them
    var nudge: Float = 1

    /// what this body adds of its own, on top of the recording: called before the bones are worked out
    func own(_ g: Rig, _ on: Float, speed: Float, _ dt: Float, upper: [Int], spine: [Int]) {
        if on <= 0.001 { return }
        let c = cos(phase * 2 * .pi), s = sin(phase * 2 * .pi) * (back ? -1 : 1), run = self.run, w = on * (1 - run * 0.7)
        func q(_ a: Float, _ x: V3) -> simd_quatf { simd_quatf(angle: a, axis: x) }
        func more(_ i: Int, _ e: simd_quatf) { g.extra[i] = e * (g.extra[i] ?? q(0, V3(0, 1, 0))) }
        let X = V3(1, 0, 0), Y = V3(0, 1, 0), Z = V3(0, 0, 1)
        // the hip over the leg in the air drops, the trunk stays upright above it
        let tip = (roll - 1) * 0.050 * s * w
        more(0, q(-tip, Z) * q(-(sway - 1) * 0.045 * c * w, Y))
        more(spine[0], q(tip * 0.6, Z) * q((sway - 1) * 0.05 * c * w, Y) * q((lean * 0.6) * w, X))
        more(spine[1], q((lean * 0.4) * w, X) * q((sway - 1) * 0.035 * c * w, Y))
        // arms swing against the legs: more or less than the recording has
        more(upper[0], q((swing.x - 1) * 0.30 * c * w * min(speed, 1.6) / 1.4, X))
        more(upper[1], q(-(swing.y - 1) * 0.30 * c * w * min(speed, 1.6) / 1.4, X))
    }
    /// where a foot goes while it is in the air (`u` of the way), instead of where the recording has it, in the body's own space above flat ground. Steps shorter than recorded are shorter behind the hips as well, else the foot would first go back while the toes are still at the ground
    func foot(_ i: Int, _ p: V3, _ hips: V3, rest: Float, push: Float, u: Float) -> V3 {
        let run = self.run, w = 1 - run, side: Float = i == 0 ? 1 : -1, air = max(p.y - rest, 0),
            clear = max(0.030 - air, 0) * smooth(0.1, 0.3, u) * (1 - smooth(0.7, 0.9, u)), way: Float = back ? -1 : 1,
            z = (p.z - hips.z) * way, land = clampf(-push * 0.011, -0.12, 0.13) * smooth(0.35, 1, u)
        return V3(
            p.x + side * width * w,
            p.y + (max(air * knee, -air * 0.5) + clear) * w + fast * 0.13 * smooth(0.25, 0.55, u) * (1 - smooth(0.65, 0.95, u)),
            hips.z + (z * (1 + (stretch - 1) * (z < 0 && stretch > 1 ? max(1 - u / 0.35, 0) : 1)) + land) * way)
    }
    var low: Float { sink * (1 - run) }
}

extension Rig {
    /// makes room for `n` more recordings: the faintest of those on their way out goes, not the oldest, which may be what is seen
    func room(_ n: Int) {
        while layers.count + n > 7,
            let i = layers.indices.filter({ layers[$0].target == 0 }).min(by: {
                layers[$0].weight * layers[$0].share < layers[$1].weight * layers[$1].share
            })
        {
            if layers[i].weight * layers[i].share > 0.04 { leap = true }
            layers.remove(at: i)
        }
    }
    /// several recordings of the same movement at once, each at its own moment and share
    func stride(_ w: [(Clip, Float, Float)], fade: Float = 0.24) {
        for i in layers.indices {
            let hit = w.first { $0.0 === layers[i].clip }
            layers[i].target = hit == nil ? 0 : 1
            layers[i].rate = 1 / fade
            if let h = hit {
                let far = abs(h.1 - layers[i].time) / h.0.length
                if layers[i].weight > 0.05 && max(layers[i].share, h.2) > 0.2
                    && (min(far, 1 - far) > 0.10 || abs(layers[i].share - h.2) > 0.3)
                {
                    leap = true
                }
                layers[i].held = true
                layers[i].time = h.1
                layers[i].share = h.2
            }
        }
        let new = w.filter { h in !layers.contains { $0.clip === h.0 } }
        if !new.isEmpty { room(new.count) }
        for h in new {
            let first = layers.isEmpty
            let ref = layers.first { $0.held }?.weight
            add(h.0, time: h.1, weight: first ? 1 : (ref ?? 0), share: h.2, rate: 1 / fade)
        }
    }
}

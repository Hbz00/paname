import simd
import Foundation

private let I = simd_quatf(angle: 0, axis: V3(0, 1, 0))
private func between(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b - a) * t }
private func rot(_ a: Float, _ x: V3) -> simd_quatf { simd_quatf(angle: a, axis: x) }

/// How somebody carries themselves, standing and walking: what one knows a person by from behind, long before the face.
struct Manner {
    /// ways of walking off without having to think about it
    enum Way: CaseIterable { case easy, brisk, slack, proud, heavy, old, dreamy, swing, strut, glad, cross }
    var way = Way.easy
    // arms: how far the elbows stand off, how far in front they hang, how bent the elbow is, how far the palm looks back instead of at the thigh, and how much each arm swings
    var out: Float = 0.06, fore: Float = 0, flex: Float = 0.26, palm: Float = 0.45, odd = V2(1, 1)
    // back rounded with the belly forward, head forward and down, shoulders against the hips, chest from side to side over the leg that carries, up and down, each shoulder lower, head to one side
    var slump: Float = 0, nod: Float = 0, turn: Float = 0.07, sway: Float = 0, bounce: Float = 0, drop = V2(0, 0), tilt: Float = 0
    var bag = 0, roll: Float = 0.45, grip = Grip.loose, beat: Float = 1, reach: Float = 1, toes: Float = 0
    /// the recordings this person's walk is made of, each with its share; which one takes over when it has to go quicker, and how they jog. "~" is the same one with left and right changed over
    // own: how much the arms do what was recorded, instead of only when
    var takes: [(String, Float)] = [("Neutral_walk", 1)], quick = "walk_fast_01", jog = "Neutral_jog", own: Float = 0.45
    /// tests: everybody walks with this one recording
    static var only: String? = nil
    init() {}
    init(_ w: Persona, _ o: Outline, _ seed: Int) {
        if o.bag != nil { bag = o.side > 0 ? 1 : 2 }
        var r = RNG(Hair.seed(w.name) &* 131 &+ UInt64(seed) &+ 3)
        let old = smooth(0.35, 1, w.age), big = max(w.girth, 0)
        // most people simply walk; a strong way of doing it is rare. It goes by the name alone: whoever comes back gets a new body, but is still the same person
        var who = RNG(Hair.seed(w.name) &* 131 &+ 3)
        let young = 1 - smooth(0.3, 0.6, w.age),
            l: [(Way, Float)] = [
                (.easy, 6.5), (.brisk, 2.4 * (1 - old)), (.slack, w.female ? 0.4 : 0.7), (.proud, w.stoop > 0.1 ? 0 : 0.7),
                (.heavy, big > 0.25 ? 2 + 7 * min(big, 1) : 0), (.old, old > 0.55 ? 22 * old : 0), (.dreamy, 0.25),
                (.swing, w.female ? 0 : 0.6 * young), (.strut, w.female ? 0.3 * young : 0.1 * young), (.glad, w.mood > 0.1 ? 0.4 : 0.1),
                (.cross, w.mood < -0.05 ? 0.35 : 0)
            ]
        var x = who.f() * l.reduce(0) { $0 + $1.1 }
        for q in l {
            x -= q.1
            if x <= 0 {
                way = q.0
                break
            }
        }
        out = r.r(0.015, 0.060) + 0.03 * big
        fore = r.r(-0.05, 0.07)
        flex = r.r(0.16, 0.40)
        palm = r.r(0.10, 0.95)
        let k = r.r(0.55, 0.95)
        odd = r.chance(0.5) ? V2(1, k) : V2(k, 1)
        slump = r.r(-0.02, 0.09)
        nod = r.r(-0.02, 0.09)
        turn = r.r(0.05, 0.10)
        sway = r.r(0, 0.02)
        drop = r.chance(0.5) ? V2(r.r(0.01, 0.05), 0) : V2(0, r.r(0.01, 0.05))
        tilt = r.r(-0.05, 0.05)
        toes = r.r(0, 7)
        switch way {
        case .easy:
            if !w.name.hasPrefix("zelie"), let s = Gait.spread(w) {
                out = mix(0.005, 0.095, s.z) + 0.03 * big
                sway = mix(0.030, 0, s.y)
                let low = mix(0, 0.075, abs(s.x * 2 - 1))
                drop = s.x < 0.5 ? V2(low, 0) : V2(0, low)
            }
        case .brisk:
            flex += 0.24
            turn += 0.03
            beat = 1.07
            reach = 1.05
            slump -= 0.05
            nod += 0.03
            odd *= 1.15
            fore += 0.06
        case .slack:
            slump += 0.10
            nod += 0.08
            beat = 0.93
            bounce = 0.012
            sway += 0.025
            odd *= 0.75
            palm = 0.95
            toes += 6
            fore += 0.05
        case .proud:
            slump -= 0.09
            nod -= 0.05
            out += 0.045
            turn += 0.05
            sway += 0.02
            flex += 0.06
            odd *= 1.1
            palm += 0.2
        case .heavy:
            out += 0.06
            sway += 0.045
            odd *= 0.7
            palm = 0.9
            beat = 0.94
            slump -= 0.03
            toes += 7
            reach = 0.94
        case .old:
            slump += 0.10
            nod += 0.07
            turn *= 0.4
            odd *= 0.4
            flex += 0.22
            beat = 0.96
            reach = 0.92
            fore += 0.05
        case .dreamy:
            beat = 0.95
            nod += 0.05
            tilt *= 1.8
            odd *= 0.85
            bounce = 0.006
        case .swing, .strut, .glad, .cross: break
        }
        pickTakes(w, &who)
        if w.name.hasPrefix("zelie") {
            way = .easy
            out = 0.03
            fore = 0.02
            flex = 0.30
            palm = 0.45
            odd = o.side > 0 ? V2(0.78, 1) : V2(1, 0.78)
            slump = 0.03
            nod = 0.02
            turn = 0.085
            sway = 0.014
            drop = V2(0, 0.02)
            tilt = 0.02
            beat = 1
            reach = 1
            bounce = 0.006
            toes = 3
            takes = [("Neutral_walk", 0.4), ("Rushed_walk", 0.3), ("Proud_walk", 0.3)]
            quick = "Rushed_walk"
            own = 0.5
        }
        if let n = Manner.only {
            takes = [(n, 1)]
            own = 0.9
        }
        roll = 0.45 * (1 - min(big * 2.2, 1))
        // a big chest leaves the shoulders no room to roll forward
        slump = max(slump * (1 - min(big * 1.4, 0.9)), -0.03 - 0.06 * max(0, 1 - big * 3))
        // no two hands hang alike: how far each finger is curled
        func f(_ a: Float, _ b: Float, _ c: Float) -> V3 {
            let k = r.r(0.75, 1.25)
            return V3(a * k, b * k, c * k)
        }
        grip = Grip(f(15, 27, 14), f(23, 36, 18), f(29, 42, 20), f(33, 44, 22), V2(r.r(18, 30), r.r(12, 24)))
    }
}

extension Manner {
    /// which recordings belong to this way of walking. Everybody gets a mixture of their own; what is left out of a strong style is an ordinary walk
    private mutating func pickTakes(_ w: Persona, _ r: inout RNG) {
        func side(_ n: String) -> String { r.chance(0.5) ? n : n + "~" }
        func one(_ l: [(String, Float)]) -> String {
            var x = r.f() * l.reduce(0) { $0 + $1.1 }
            for q in l {
                x -= q.1
                if x <= 0 { return q.0 }
            }
            return l[0].0
        }
        let plain = one([("Neutral_walk", 4), ("ArmsBySide_walk", 2.6), ("walk_neutral", 1.6), ("walk_neutral_01", 1.6)]),
            base = plain.hasPrefix("walk") ? plain : side(plain)
        func with(_ n: String, _ a: Float, _ b: Float) {
            let k = r.r(a, b)
            takes = [(side(n), k), (base, 1 - k)]
            own = 0.35 + 0.55 * k
        }
        switch way {
        case .easy:
            let k = r.r(0.12, 0.42),
                other = one([
                    ("Proud_walk", 1), ("SwingShoulders_walk", 0.8), ("Strutting_walk", w.female ? 1 : 0.5), ("Elated_walk", 0.35),
                    ("Depressed_walk", 0.8), ("Rushed_walk", 1.2), ("LookUp_walk", 0.5), ("DuckFoot_walk", 0.7), ("PigeonToed_walk", 0.35),
                    ("Followed_walk", 0.5), ("walk_stroll_01", 1), ("Heavyset_walk", w.girth > 0.05 ? 1.5 : 0)
                ])
            takes = [(base, 1 - k), (other.hasPrefix("walk") ? other : side(other), k)]
            own = r.r(0.3, 0.6)
        case .brisk:
            with("Rushed_walk", 0.55, 0.85)
            quick = "Rushed_walk"
        case .slack: with("Depressed_walk", 0.18, 0.38)  // more of it and they stare at their feet
        case .proud:
            with("Proud_walk", 0.65, 0.95)
            jog = "Proud_jog"
        case .heavy:
            with("Heavyset_walk", 0.25 + 0.35 * min(w.girth, 1), 0.5 + 0.4 * min(w.girth, 1))
            jog = "Heavyset_jog"
        case .old:
            let k = r.r(0.06, 0.13) + 0.06 * smooth(0.6, 1, w.age)
            slump *= 0.5
            nod *= 0.5
            takes = [("Old_walk", k), (base, 1 - k)]
            own = 0.4 + 0.4 * k
        case .dreamy: with("LookUp_walk", 0.25, 0.45)
        case .swing: with("SwingShoulders_walk", 0.4, 0.65)
        case .strut:
            with("Strutting_walk", 0.40, 0.65)
            jog = "Strutting_jog"
        case .glad:
            with("Elated_walk", 0.35, 0.60)
            jog = "Elated_jog"
        case .cross:
            with("Angry_walk", 0.30, 0.50)
            quick = "Angry_walk"
        }
    }
}

/// The weight of one arm: it hangs from the shoulder, lags behind a start and swings on after a stop.
struct Dangle { var a = Spring(), e = Spring(), l = Spring(), firm: Float = 0, fresh = true, q: simd_quatf? = nil }

extension Manner {
    /// The back, the shoulders and the head of this person, on top of what the recording does. `w` how much of it, `c`, `s` where in the stride (1 with the left leg in front; above 0 while the left leg carries), nought for whoever stands
    func wear(_ g: Rig, _ w: Float, head: Int, clav: [Int], c: Float = 0, s: Float = 0, duck: Float = 0) {
        if w <= 0.001 { return }
        let X = V3(1, 0, 0), Y = V3(0, 1, 0), Z = V3(0, 0, 1)
        func more(_ i: Int, _ e: simd_quatf) { g.extra[i] = e * (g.extra[i] ?? I) }
        let t = turn * c * w, l = sway * s * w, b = (slump + 0.20 * duck) * w, n = (nod + 0.16 * duck) * w, up = 0.40 * duck * w
        more(3, rot(t * 0.55, Y) * rot(-l * 0.7, Z) * rot(-b * 0.75, X))
        more(4, rot(t * 0.75, Y) * rot(-l * 0.5, Z) * rot(b * 1.75, X))
        more(5, rot(-t * 0.9, Y) * rot(l * 0.8, Z) * rot(n * 1.3 - b * 0.1, X))
        more(head, rot(-t * 0.4, Y) * rot(l * 0.4 + tilt * w, Z) * rot(-b * 0.9 - n * 0.9, X))
        more(clav[0], rot(up - (drop.x + max(slump, 0) * 0.25) * w, Z) * rot(-max(slump, 0) * roll * w, Y))
        more(clav[1], rot((drop.y + max(slump, 0) * 0.25) * w - up, Z) * rot(max(slump, 0) * roll * w, Y))
    }
}

extension Limbs {
    /// Lets an arm hang the way arms do: elbow by the side and never quite straight, forearm coming in front of the thigh, palm half back, hand falling from the wrist. The recording says when it swings; how it swings is this person's own.
    /// `push` is how the shoulder is hurled about, in the body's own space; `run` how much of this is running
    func hang(
        _ g: Rig, _ k: Int, _ h: inout Dangle, _ m: Manner, _ w: Float, moving: Bool, run: Float, speed: Float, push: V3, side: Float,
        clock: Float, vigour: Float = 1, _ dt: Float
    ) {
        if w <= 0.01 {
            h.fresh = true
            return
        }
        let a = arms[k], s = a.s, S = g.spot(a.upper), K = g.spot(a.fore), W = g.spot(a.hand), c = g.turn(g.chest), z = c.act(V3(0, 0, 1)),
            Y = rot(atan2(z.x, z.z), V3(0, 1, 0)), iY = Y.inverse, u = iY.act(simd_normalize(K - S)), f = iY.act(simd_normalize(W - K))
        let odd = k == 0 ? m.odd.x : m.odd.y, hard = smooth(4.2, 7, speed) * run, ua = atan2(u.z, -u.y),
            fa = f.y > 0.2 && f.z < 0 ? ua + 1.6 : atan2(f.z, -f.y), bend = clampf(fa - ua, 0, 2.4)
        // where shoulder and elbow want to be
        var A: Float = 0, E: Float = 0
        if moving {
            let own: Float = m.own, ug: Float = ua * vigour, aw: Float = between(ug * odd + m.fore, ug, own),
                ar: Float = (ua - 0.05) * (1 + 0.30 * hard), e0: Float = m.flex + (bend - 0.28) * 0.8 * odd,
                ew: Float = between(e0, bend + 0.08, own) + 0.30 * max(aw, 0), er: Float = bend * (1 + 0.10 * hard)
            A = between(aw, ar, run)
            E = between(ew, er, run)
        } else {
            A = ua * 0.35 + m.fore * 0.7 + 0.015 * sin(clock * 0.7 + s)
            E = m.flex * 0.85 + 0.02 * sin(clock * 0.53 + s * 2)
        }
        let wide: Float = max(asin(clampf(u.x * s, -1, 1)) * 0.55, 0.05),
            free: Float = between(m.out + side, max(asin(clampf(u.x * s, -1, 1)), 0.03), m.own * 0.8 * h.firm),
            L: Float = between(free, wide, run)
        // an arm beside a bag stays in front of it instead of going out round it
        if m.bag == k + 1, run < 0.9 {
            let q = max(A, -0.02) * 0.7 + 0.10
            A = between(q, A, run)
        }
        if h.fresh {
            h.fresh = false
            h.a = Spring(x: A)
            h.e = Spring(x: E)
            h.l = Spring(x: L)
            h.firm = moving ? 1 : 0
        }
        // who walks swings the arm on purpose; who has stopped has an arm that swings on until it has had enough
        h.firm += ((moving ? 1 : 0) - h.firm) * (1 - exp(-(moving ? 4.5 : 16) * dt))
        let q = h.firm * h.firm
        h.a.v -= push.z * dt * between(0.32, 0.10, q)
        h.e.v -= push.z * dt * 0.25 * (1 - q)
        h.l.v -= push.x * s * dt * between(0.5, 0.12, q)
        h.a.pull(A, between(5.6, 40, q), between(0.20, 1, q), dt)
        h.e.pull(max(E, 0.08), between(7.5, 40, q), between(0.34, 1, q), dt)
        h.l.pull(L, between(6.5, 16, q), between(0.35, 0.9, q), dt)
        if !moving && h.a.x > 0.55 { h.a.v -= (h.a.x - 0.55) * 60 * dt }  // an arm swings on, it is not thrown
        let ax = clampf(h.a.x, -1.3, 1.6), ex = clampf(h.e.x, 0.05, 2.4), lx = clampf(h.l.x, -0.02, 0.6), fx = ax + ex,
            swing = clampf(ax + ex * 0.4, -0.3, 0.9), iw: Float = 0.03 + 0.16 * max(swing, 0) - lx * 0.7,
            ir: Float = max(-asin(clampf(f.x * s, -1, 1)), 0.06), inward: Float = between(iw, ir, max(run, m.own * 0.6 * h.firm))
        let u1 = Y.act(V3(s * sin(lx), -cos(lx) * cos(ax), cos(lx) * sin(ax))),
            f1 = Y.act(V3(-s * sin(inward), -cos(inward) * cos(fx), cos(inward) * sin(fx)))
        // the hand falls from the wrist, the palm looks at the thigh and a little back
        let droop = 0.30 * (1 - run) * min(1, abs(sin(fx)) + 0.25),
            F = simd_normalize(f1 + V3(0, -droop, 0) + Y.act(V3(-s * 0.05, 0, 0.03))), p = between(m.palm, 0.25, run),
            N0 = Y.act(V3(-s * cos(p), 0.05, -sin(p))), N = simd_normalize(N0 - F * simd_dot(N0, F)), E1 = u1 - f1
        let K1 = S + u1 * a.la, W1 = K1 + f1 * a.lb
        var q1 = simd_quatf(from: simd_normalize(K - S), to: u1) * g.turn(a.upper)
        var h1 = simd_normalize(simd_cross(E1, simd_normalize(W1 - S)))
        if simd_length(E1) < 0.02 { h1 = Y.act(V3(-1, 0, 0)) }
        let hq = Limbs.basis(u1, h1) * a.iu
        q1 = simd_slerp(q1, hq, 0.6)
        let H = Limbs.basis(F, N) * a.ih
        var qf = Limbs.basis(f1, h1) * a.iF
        let r = H * qf.inverse
        var tw = 2 * atan2(simd_dot(r.imag, f1), r.real)
        if tw > .pi { tw -= 2 * .pi }
        if tw < -.pi { tw += 2 * .pi }
        qf = rot(Limbs.wrung(tw), f1) * qf
        if w >= 0.995 {
            g.set(a.upper, q1, S)
            g.set(a.fore, qf, K1)
            g.set(a.hand, H, W1)
            return
        }
        let qa = simd_slerp(g.turn(a.upper), q1, w), qb = simd_slerp(g.turn(a.fore), qf, w), qc = simd_slerp(g.turn(a.hand), H, w),
            K2 = S + qa.act(a.u) * a.la, W2 = K2 + qb.act(a.f) * a.lb
        g.set(a.upper, qa, S)
        g.set(a.fore, qb, K2)
        g.set(a.hand, qc, W2)
    }
}

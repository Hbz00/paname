import Foundation
import simd

/// Plays recorded movement on a scanned person, and bends the recording towards the game's own poses for aiming, fighting, falling and riding.
final class Body {
    let node: Node, rig: Rig, hand = Node(), top = Node()
    var holding = false
    var delivery: (Parcel, Node)?
    private(set) var palm: [(bone: Int, rest: simd_quatf)] = []
    private var fingers: [[(bone: Int, turn: Float)]] = [[], []], knuckle = [V3(0, 0, 0), V3(0, 0, 0)], grip: [Float] = [0, 0]
    private struct Moves { var idle: [Clip], scene: [String: Clip] }
    private static var moves: [Bool: Moves] = [:]
    static func canMove(_ name: String) -> Bool { load(name.hasPrefix("f")) != nil }
    private static func load(_ female: Bool) -> Moves? {
        if let m = moves[female] { return m }
        guard let s = Scans.shared else { return nil }
        let p = female ? "f_" : "m_"
        func c(_ n: String) -> Clip? { s.clip(p + n) }
        let i = ["idle_neutral_01", "idle_neutral_02", "idle_look_around_01"].compactMap(c)
        guard !i.isEmpty, Gait.usable(c("walk_neutral")), Gait.usable(c("run_neutral")) else { return nil }
        var sc: [String: Clip] = [:]
        for (k, n) in [
            ("sit", "sit_chair_idle_neutral_01"), ("talk", "gestic_talk_neutral_01"), ("listen", "gestic_listen_neutral_01"),
            ("phone", "cell_phone_textmessage")
        ] { if let x = c(n) { sc[k] = x } }
        let m = Moves(idle: i, scene: sc)
        moves[female] = m
        return m
    }
    /// the game's eleven joints and the bones that follow them
    private static let follow: [(String, Int, String?)] = [
        ("Bip01", 0, nil), ("Bip01 Pelvis", 0, nil), ("Bip01 Spine", 1, nil), ("Bip01 Spine1", 1, nil), ("Bip01 Spine2", 1, nil),
        ("Bip01 Neck", 2, nil), ("Bip01 Head", 2, nil), ("Bip01 L UpperArm", 3, "Bip01 L Forearm"), ("Bip01 L Forearm", 4, "Bip01 L Hand"),
        ("Bip01 R UpperArm", 5, "Bip01 R Forearm"), ("Bip01 R Forearm", 6, "Bip01 R Hand"), ("Bip01 L Thigh", 7, "Bip01 L Calf"),
        ("Bip01 L Calf", 8, "Bip01 L Foot"), ("Bip01 R Thigh", 9, "Bip01 R Calf"), ("Bip01 R Calf", 10, "Bip01 R Foot")
    ]
    private let ties: [(bone: Int, joint: Int, rest: simd_quatf)], mv: Moves, seed: Int
    let hold: Int, handBone: Int, foreBone: Int, headBone: Int, foreRest: simd_quatf, headRest: simd_quatf
    let face: Visage?, who: Persona, upper: [Int], spine: [Int], clav: [Int]
    private var feet: [Foot] = [], breath: Float = 0, ease: Float = 0, walkT: Float = 0
    let limbs: Limbs?, swing: Swing?, motion: Motion?
    let stand: Stand?
    let gait: Gait
    private var grasp: [Node] = [], held: [(Int, Held, Node)] = []
    let mouthBone: Int
    /// where a hand should be (left, right), in the body's own space, and how strongly; where a shoe should be; things that stay level whatever the arm does; and whether the mouth moves
    var reach: [(at: V3, w: Float)?] = [nil, nil], soles: [(at: V3, w: Float)?] = [nil, nil], clasp: [Hold] = [.free, .free], speaks = false
    let level = [Node(), Node()]
    private var pull: [(at: V3, w: Float)] = [(.zero, 0), (.zero, 0)], firm: [Float] = [0, 0]
    /// somebody brings this guest's cup: no other one appears in the hand
    var served: Bool {
        get { stand?.served ?? false }
        set { stand?.served = newValue }
    }
    /// how far away arms still reach for things
    static var grasp: Float = 55
    private(set) var full: Float = 0
    private var arms: Float = 0, pulse: Float = 0, was: (simd_quatf, V3)? = nil, lying = false, clench: Float = 0
    var turnTo: Change? = nil, bed = Bed()
    private var going: Float = 0, slack = V3(0, 0, 0), idleT: Float = 0, idleN = 0
    static var count = 0  // separate timing for people with the same look
    init?(_ w: Persona) {
        let name = w.body
        guard let m = Body.load(name.hasPrefix("f")), let n = Cast.shared?.node(w), let r = n.rig else { return nil }
        let bind = r.inv.map { simd_inverse($0) }
        func rot(_ m: simd_float4x4) -> simd_quatf { simd_normalize(simd_quatf(m)) }
        func at(_ i: Int) -> V3 {
            let c = bind[i].columns.3
            return V3(c.x, c.y, c.z)
        }
        var t: [(bone: Int, joint: Int, rest: simd_quatf)] = []
        for (b, j, c) in Body.follow {
            guard let i = r.index(b) else { continue }
            var a = simd_quatf(angle: 0, axis: V3(0, 1, 0))
            if let c = c, let k = r.index(c) { a = simd_quatf(from: simd_normalize(at(k) - at(i)), to: V3(0, -1, 0)) }
            t.append((i, j, simd_normalize(a * rot(bind[i]))))
        }
        guard let h = r.index("Bip01 R Hand"), let f = t.first(where: { $0.joint == 6 }), let e = r.index("Bip01 Head") else { return nil }
        for (k, side) in ["L", "R"].enumerated() {  // which way fingers close: across the knuckles, towards the body
            guard let hd = r.index("Bip01 \(side) Hand"), let a = r.index("Bip01 \(side) Finger1"), let b = r.index("Bip01 \(side) Finger4")
            else { continue }
            let mid = (at(a) + at(b)) * 0.5, d = simd_normalize(mid - at(hd))
            var x = simd_normalize(at(b) - at(a))
            let c = at(hd)
            if simd_dot(simd_cross(x, d), V3(-c.x, 0, 0)) < 0 { x = -x }
            knuckle[k] = x
            palm.append((hd, rot(bind[hd])))
            for f in 1...4 {
                for (q, w) in [("", Float(1.05)), ("1", 1.35), ("2", 0.8)] {
                    if let i = r.index("Bip01 \(side) Finger\(f)\(q)") { fingers[k].append((i, w * (f == 1 && side == "R" ? 0.62 : 1))) }
                }
            }
        }
        ties = t
        mv = m
        node = n
        rig = r
        handBone = h
        foreBone = f.bone
        foreRest = f.rest
        headBone = e
        headRest = rot(bind[e])
        Body.count += 1
        seatSeed = Body.count
        let id = Gait.number(w)
        seed = id
        idleN = id
        who = w
        face = Visage(r, w, id + seatSeed * 1009)
        func ix(_ s: String) -> Int { r.index("Bip01 " + s) ?? 0 }
        upper = [ix("L UpperArm"), ix("R UpperArm")]
        spine = [ix("Spine1"), ix("Spine2"), ix("Neck")]
        clav = [ix("L Clavicle"), ix("R Clavicle")]
        mouthBone = r.index("Bip01 MUpperLip") ?? -1
        breath = Float(id % 9)
        hold = r.parent[ix("L Thigh")]
        limbs = Limbs(r)
        motion = limbs.map { Motion($0, r, gap: Body.gap(n), back: w.female ? -0.066 : -0.078) }
        if let m = motion, let l = limbs { m.tread = Motion.Tread.of(w.name, n, r, l, gap: m.gap) }
        stand = limbs.map { Stand(w, Cast.shared!.outline(w), $0, id) }
        swing = Swing(Cast.shared!.flaps(w), r)
        if let q = swing {
            stand?.cloth = { [unowned r] in q.hem(r) }
            motion?.hold = q.skirt
        }
        guard let gait = Gait(w, Cast.shared!.outline(w), { Scans.shared?.clip($0) }, id) else { return nil }
        self.gait = gait
        feet = ["L", "R"].map {
            Foot(
                thigh: ix("\($0) Thigh"), calf: ix("\($0) Calf"), foot: ix("\($0) Foot"), toe: ix("\($0) Toe0"),
                rest: at(ix("\($0) Toe0")).y)
        }
        n.addChildNode(hand)
        n.addChildNode(top)
        for q in level { n.addChildNode(q) }
        grasp = [Node(), Node()]
        for q in grasp { n.addChildNode(q) }
        FallSkin.prepare(self)
    }
    /// where both soles are, in the body's own space, and whether they are down; for tests
    var under: [(V3, Bool)] {
        feet.map {
            let c = rig.spot($0.toe)
            return (c, c.y < $0.rest + 0.012)
        }
    }
    var stance: String { stand?.st.name ?? "" }
    /// what is in the hands, and how high the head reaches with hair or hat, in the body's own space
    var hands: [Held] { held.map(\.1) }
    var crown: Float {
        rig.spot(headBone).y + 0.232 * who.headSize + (who.outfit.contains { $0.hat || $0.kind == .phones } ? 0.034 : 0.008)
    }
    var walkPhase: Float { gait.phase }
    /// how often a foot has come down, and who counts: 1 the led feet, 2 the recorded walk
    var falls: (Int, Int) { motion.map { $0.leads ? (1, $0.landed) : (2, gait.falls) } ?? (2, gait.falls) }
    var walks: Bool { gait.on }
    var nudge: Float {
        get { gait.nudge }
        set { gait.nudge = newValue }
    }
    var lockState: String {
        motion.map { m in
            m.s.map { k in String(format: "%@ %.2f %.3f", "\(k.way)", k.u, k.w * simd_length(k.off)) }.joined(separator: " | ")
                + String(format: " ph %.2f beat %.2f run %.2f st %.2f", gait.phase, gait.beat, gait.run, gait.stretch)
        } ?? ""
    }
    func cloth(_ i: Int) -> [V3] { swing?.points(i, rig) ?? [] }
    /// for sitting in and on vehicles
    var seatClip: Clip? { mv.scene["sit"] }
    let seatSeed: Int
    var belt: Node?, beltRest = (simd_quatf(angle: 0, axis: V3(0, 1, 0)), V3(0, 0, 0))
    private var bare: (Geo, [(Float, Geo)], HairGeo?)?
    /// the same person with a helmet on
    static func helmeted(_ w: Persona) -> Persona {
        var q = w
        q.name += "~helmet"
        q.outfit.removeAll { $0.hat || $0.kind == .phones || $0.kind == .hood }
        q.outfit.append(Wear(kind: .helmet, col: V3(0.62, 0.60, 0.55), col2: V3(0.42, 0.05, 0.03)))
        return q
    }
    /// Keep who: the shader seeds the creases of the clothes with it.
    func helmet(_ on: Bool) {
        if on, bare == nil, let g = node.geometry, let n = Cast.shared?.node(Body.helmeted(who)) {
            bare = (g, node.lods, node.hair)
            node.geometry = n.geometry
            node.lods = n.lods
            node.hair = n.hair
        } else if !on, let b = bare {
            bare = nil
            node.geometry = b.0
            node.lods = b.1
            node.hair = b.2
        }
    }
    /// a helmet goes on and off with both hands: it changes while they are at the head
    private var helmetT: (t: Float, on: Bool)? = nil
    var helmeted: Bool { bare != nil }
    func dress(helmet on: Bool) { helmetT = on == (bare != nil) ? nil : (0, on) }
    func crowning(_ dt: Float, hurry: Bool) {
        guard var c = helmetT, let L = limbs else { return }
        c.t += dt * (hurry ? 2.5 : 1)
        // Let the hands arrive at the helmet before it lifts off.
        if let r = recovery, !c.on, helmeted, !r.atHelmet(L, headBone) { c.t = min(c.t, 0.46) }
        let t = recovery == nil ? c.t : c.t - clampf((c.t - 0.30) * 0.75, 0, 0.12)
        if t >= 0.36 { helmet(c.on) }
        if t >= 0.85 {
            helmetT = nil
            return
        }
        helmetT = c
        let w: Float = smooth(0, 0.30, t) * (1 - smooth(0.44, 0.85, t)),
            up: Float = 0.15 * (c.on ? 1 - smooth(0.22, 0.38, t) : smooth(0.34, 0.50, t)), H = rig.spot(headBone), q = rig.turn(headBone)
        for i in 0..<2 {
            L.pull(rig, i, H + q.act(V3(L.arms[i].s * 0.135, 0.055 + up, 0.045)), w)
            L.close(rig, i, .cup, w)
        }
    }
    /// the ways of standing about in turn: those of the scans, looking around among them, and every other time this person's own instead of an ordinary one
    private func quiet(_ n: Int) -> Clip {
        let l = gait.rests, c = mv.idle.count, k = n % c
        return k < 2 && !l.isEmpty && (n / c) % 2 == 1 ? l[(n / c / 2 + k) % l.count] : mv.idle[k]
    }
    private func near(_ b: Node?) -> Bool {
        b.map { simd_distance_squared($0.simdPosition, Visage.eye) < Visage.far * Visage.far } ?? false
    }
    /// whatever comes next begins with how the body is now
    /// on the way out of a car
    var climbing: Bool { turnTo.map { $0.duck > 0 } ?? false }
    func shift(_ dur: Float, leg: Int? = nil) {
        guard let w = was else { return }
        turnTo = Change(from: rig.shot(w.0, w.1, max(node.simdScale.x, 0.1)), dur: dur, leg: leg)
    }
    /// how the body is drawn now, wherever it hangs
    var shot: Shot {
        let m = node.place, S = max(node.simdScale.x, 0.1)
        return rig.shot(
            simd_normalize(simd_quatf(simd_float4x4(m.columns.0 / S, m.columns.1 / S, m.columns.2 / S, m.columns.3))),
            V3(m.columns.3.x, m.columns.3.y, m.columns.3.z), S)
    }
    /// the body was moved by hand: feet go where they belong at once
    /// arm in arm with `o`, who walks on the right (`side` 1) or on the left (-1); `on` false lets go
    func link(_ o: Body?, side: Float, from b: Node, to c: Node?, _ on: Bool) {
        guard let q = stand else { return }
        let i = side > 0 ? 1 : 0
        guard on, let o = o, let z = o.stand, let c = c else {
            q.hook(i, nil)
            return
        }
        let j = 1 - i
        z.offer(j)
        if !z.bent(j) {
            q.hook(i, nil)
            return
        }
        let a = z.limbs.arms[j], S = max(node.simdScale.x, 0.1), T = max(o.node.simdScale.x, 0.1), iq = b.simdOrientation.inverse
        func here(_ p: V3) -> V3 { iq.act(c.simdPosition + c.simdOrientation.act(p * T) - b.simdPosition) / S }
        let e = here(o.rig.spot(a.fore))
        q.hook(i, (e, here(o.rig.spot(a.hand)) - e))
    }
    /// something loud or close: shoulders up, head down between them, knees giving; then they look where it came from
    func start(_ at: V3, _ k: Float, after: Float = 0) {
        if let c = fright, c.t < 0.9 { return }
        fright = (at, -after, k)
    }
    var recovery: Recovery?
    private var upright = Upright(), armPace = ArmPace(), fright: (at: V3, t: Float, k: Float)? = nil, duck: Float = 0
    func settle() {
        face?.reset()
        recovery = nil
        surface = nil
        fright = nil
        turnTo = nil
        was = nil
        lying = false
        bed = Bed()
        nudge = 1
        full = 0
        arms = 0
        clench = 0
        for k in 0..<2 where reach[k] == nil { pull[k].w = 0 }
        stand?.reset(player: motion?.told != nil)
        telephone(false)
        hand.isHidden = false
        swing?.forget()
        motion?.forget()
    }
    /// how thick the soles are left above the ground by the resting body
    private static func gap(_ n: Node) -> Float {
        guard let m = n.geometry, m.skin != nil else { return 0 }
        let low = 2 * m.center.y - m.hi
        return abs(low) < 0.05 ? low : 0
    }
    private static func turns(_ p: Pose) -> [simd_quatf] {
        func e(_ v: V3) -> simd_quatf {
            simd_quatf(angle: v.z, axis: V3(0, 0, 1)) * simd_quatf(angle: v.y, axis: V3(0, 1, 0))
                * simd_quatf(angle: v.x, axis: V3(1, 0, 0))
        }
        func x(_ a: Float) -> simd_quatf { simd_quatf(angle: a, axis: V3(1, 0, 0)) }
        let h = e(p.hips), s = h * e(p.spine), al = s * e(p.aL), ar = s * e(p.aR), ll = h * e(p.lL), lr = h * e(p.lR)
        return [h, s, s * e(p.head), al, al * x(p.eL), ar, ar * x(p.eR), ll, ll * x(p.kL), lr, lr * x(p.kR)]
    }
    /// The bars and the board set the seated pose; the step over the saddle still starts where she stood.
    func saddle(_ p: Pose, _ a: Astride, _ at: V3, _ shell: simd_float4x4, _ into: Change?, _ dt: Float) {
        let S = max(node.simdScale.x, 0.1), q = Body.turns(p)
        rig.extra.removeAll(keepingCapacity: true)
        rig.play(mv.idle[idleN % mv.idle.count], fade: 0.35, from: 0)
        for t in ties {
            rig.bendW[t.bone] = 1
            rig.bendQ[t.bone] = q[t.joint] * t.rest
        }
        rig.lift = (V3(0, 0.95 + p.hipsY, 0) * (rig.t[0].y / 0.95), 1)
        rig.bent = true
        rig.pose(dt)
        face?.update(rig, look: nil, talk: false, listen: false, walking: false, still: 1, dt)
        rig.solve()
        a.hold(at, shell)
        if let c = into, let L = limbs { rig.change(c, L, simd_quatf(angle: 0, axis: V3(0, 1, 0)), at, S) }
        if let w = swing {
            w.seat = (Astride.seat.y - at.y) / S
            w.run(rig, at: nil, scale: 1, dt, far: 5)
        }
        cling()
        follow()
    }
    /// `want` says what the person is doing, `pose` is the game's own smoothed pose for it
    func apply(_ want: Pose, _ pose: Pose, speed: Float, scene: String?, _ dt: Float, _ rate: Float, gaze: V3? = nil, at base: Node? = nil)
    {
        // Riders seats whoever is on the scooter
        if want.act == .ride {
            recovery = nil
            surface = nil
            node.soles = nil
            stand?.restart()
            was = nil
            motion?.forget()
            return
        }
        // A pooled body still has recordings after placement. Only carry motion
        // across continuous pictures, including the change of detail at 15 m.
        let d2 = base.map { simd_distance_squared($0.simdPosition, Visage.eye) } ?? Float.infinity
        let onFoot = !lying && want.act != .down && want.act != .kneel && turnTo == nil && scene != "sit"
        let close = onFoot && (motion?.told != nil || d2 < 400)
        let last =
            close && rate < 60 && dt > 0 && stand?.fresh == false && !rig.layers.isEmpty ? stand.map { ArmPace.Picture(rig, $0) } : nil
        node.soles = nil
        var gaze = gaze
        duck = 0
        if var c = fright {
            let was = c.t
            c.t += dt
            if was <= 0 && c.t > 0 { motion?.flinch(c.k) }
            duck = c.t > 0 ? c.k * smooth(0, 0.10, c.t) * exp(-max(c.t - 0.22, 0) * 3.2) : 0
            if c.t > 0.16 && c.t < 1.5 + c.k { gaze = c.at }
            fright = c.t > 3 ? nil : c
        }
        rig.extra[1] = nil  // whoever drove a car or rode a bicycle with this body leant back or forward in the hips; nobody else does
        // falling down and getting up start from however the body is at that moment
        if (want.act == .down) != lying {
            lying.toggle()
            if rate < 60 {
                shift(lying ? 0.17 : (recovery == nil ? 0.55 : 0.32), leg: lying ? nil : 1)
                turnTo?.lift = V2(0.11, 0.07)
            }
            full = lying ? 1 : 0
        }
        let k = rate >= 60 ? 1 : 1 - exp(-11 * dt), k1 = k
        full += ((want.act == .down || want.act == .kneel ? 1 : 0) - full) * k
        arms += ((want.arms ? 1 : 0) - arms) * (want.arms ? max(k, 1 - exp(-(want.fist ? 30 : 22) * dt)) : k)
        if full < 0.002 { full = 0 }
        if arms < 0.002 { arms = 0 }
        if let m = motion, let n = base {
            let d = n.simdOrientation.act(V3(0, 0, 1))
            m.steer(atan2(d.x, d.z), gait, dt)
        }
        // While getting up the base can turn well before the feet. Don't race
        // through the first swing using that turn as a measure of cadence.
        let rising = recovery != nil && turnTo != nil
        if want.act == .move {
            let f =
                motion.map {
                    (
                        $0.first(base.map { $0.simdOrientation.act(V3(0, 0, 1)) } ?? V3(0, 0, 1)),
                        $0.placed && $0.s.contains { $0.way != .plant }
                    )
                } ?? (0, false)
            gait.holds(stand?.grip)
            gait.stride(
                rig, speed: speed, scale: who.tall * rig.t[0].y / 0.95, first: f.0, air: f.1, spin: rising ? 0 : motion?.spin ?? 0,
                goal: motion?.told?.goal ?? 0, stops: motion?.told.map { $0.wants == nil } ?? false, dt)
        } else {
            if gait.on, let m = motion, m.placed, near(base) {
                let i = m.last
                gait.halt(i.foot, i.soon)
            }
            gait.stop()
            rig.room(1)
        }
        // a second turn starts in the same recording: the pose goes over, it does not jump
        if want.act == .move {
        } else if scene != "sit", !want.arms, want.act != .down, want.act != .kneel, let m = motion, m.placed,
            let c = gait.settle(m.spin, dt)
        {
            rig.play(c.clip, fade: c.fade, from: c.t)
            if c.held, let i = rig.layers.firstIndex(where: { $0.clip === c.clip }) {
                if abs(rig.layers[i].time - c.t) > 0.1 && rig.layers[i].weight > 0.05 { rig.leap = true }
                rig.layers[i].time = c.t
                rig.layers[i].held = true
            }
        } else if let s = scene, let c = mv.scene[s] {
            rig.play(c, fade: 0.4, from: Float(seed * 37 % 100) / 100 * c.length)
        } else {
            idleT -= dt
            if idleT <= 0 {
                idleN += 1
                idleT = quiet(idleN).length
            }
            rig.play(quiet(idleN), fade: 0.35, from: 0)
        }
        if full > 0 || arms > 0 {
            let q = Body.turns(pose)
            for t in ties {
                // the legs hang from the lowest bone of the back: what the arms do never turns that one
                let upper = t.joint >= 3 && t.joint <= 6,
                    w = max(full, upper ? arms : (t.joint == 1 && t.bone != hold ? arms * (want.fist ? 0.84 : 0.75) : 0))
                rig.bendW[t.bone] = w
                if w > 0 { rig.bendQ[t.bone] = q[t.joint] * t.rest }
            }
            let s = rig.t[0].y / 0.95
            rig.lift = (V3(pose.sway, 0.95 + pose.hipsY, 0) * s, full)
            rig.bent = true
        } else {
            rig.bent = false
        }
        rig.pose(dt)
        // Both hands are needed for the helmet before either can go into a pocket.
        let busy =
            (recovery != nil && helmetT != nil) || want.arms || want.act == .down || want.act == .kneel || full > 0.02 || arms > 0.02
            || (holding && scene != "phone")
        // posture: arms that hang close, a breath, a back that is straight or bent
        let near = d2 < Visage.far * Visage.far, moving = want.act == .move, free = (1 - full) * (1 - arms), feetDown = 1 - full,
            sits = scene == "sit" && !moving
        let tired = motion?.tired ?? 0
        stand?.winded = tired
        breath += dt
        pulse += dt * mix(moving ? 2.4 : 1.55, 4.6, tired)
        if pulse > 200 * .pi { pulse -= 200 * .pi }
        ease += ((sits || (scene == "phone" && !moving) ? 0 : 1) - ease) * (1 - exp(-6 * dt))
        func tilt(_ a: Float, _ x: V3) -> simd_quatf { simd_quatf(angle: a, axis: x) }
        let spent = moving || stand?.st.name == "winded" ? 0 : smooth(0.25, 0.9, tired) * free * 0.6, b = sin(pulse) * (1 + 4.2 * tired),
            hug = (0.115 - max(who.girth, 0) * 0.09 - who.wrapped) * ease * free, bend = who.stoop * free * (sits ? 0.3 : 1)
        rig.extra[headBone] = nil
        rig.extra[upper[0]] = tilt(-0.26 * spent, V3(1, 0, 0)) * tilt(-hug, V3(0, 0, 1))
        rig.extra[upper[1]] = tilt(-0.26 * spent, V3(1, 0, 0)) * tilt(hug, V3(0, 0, 1))
        let brace: Float = delivery?.0.heavy == true ? 0.0305 : 0
        rig.extra[spine[0]] = tilt(-brace + bend * 0.22 + 0.03 * tired * free + 0.24 * spent, V3(1, 0, 0))
        rig.extra[spine[1]] = tilt(-brace + bend * 0.16 + 0.12 * spent - 0.010 * b, V3(1, 0, 0))
        rig.extra[spine[2]] = tilt(-bend * 0.20 - 0.10 * spent + 0.008 * tired * b, V3(1, 0, 0))
        rig.extra[clav[0]] = tilt(0.012 * b, V3(0, 0, 1))
        rig.extra[clav[1]] = tilt(-0.012 * b, V3(0, 0, 1))
        let way = base.map { n -> Float in
            let f = n.simdOrientation.act(V3(0, 0, 1))
            return atan2(f.x, f.z)
        }
        going += ((moving && !busy ? 1 : 0) - going) * (1 - exp(-8 * dt))
        if going < 0.004 { going = 0 }
        motion?.shelter = clasp.contains(.umbrella) || held.contains { $0.1 == .umbrella } || who.outfit.contains { $0.kind == .hood }
        stand?.pace = speed
        stand?.player = motion?.told != nil
        if let q = stand {
            q.plan(
                rig, scene: gait.rest(rig, q, scene, moving || busy, dt), moving: moving, busy: busy, quick: want.arms || want.act == .down,
                way: way, stepping: motion?.s.contains { $0.way == .step } ?? false, dt)
        }
        gait.own(rig, going * free, speed: speed, dt, upper: upper, spine: spine)
        if let q = stand, scene == nil || moving {
            let a = gait.phase * 2 * .pi, w = going * (1 - gait.run * 0.75)
            q.manner.wear(
                rig, q.poise * free * (sits ? 0 : 1) * (moving || scene == nil ? 1 : 0), head: headBone, clav: clav, c: cos(a) * w,
                s: sin(a) * w, duck: duck)
        }
        if let w = way, near {
            motion?.lead(
                rig, feetDown * (sits ? 0 : 1), spine: spine, upper: upper, clav: clav, loose: free, moving: moving, speed: speed, face: w,
                want: want, dt)
            upright.apply(rig, spine, free * feetDown * (sits ? 0 : 1))
        }
        if d2 < Visage.distant * Visage.distant, let f = face, let n = base {
            var t: V3? = stand?.st.look == 1 && f.portrait == nil ? stand?.eyes : nil
            let reading = t != nil || scene == "phone"
            var event: Expression?
            if want.act == .down {
                event = .pain
            } else if let fright, fright.t > 0 && fright.t < 1.3 {
                event = fright.t < 0.35 ? .surprised : .afraid
            } else if f.cue == nil || f.cue == .polite {
                if reading {
                    event = .phone
                } else if moving && speed > 2.65 {
                    event = .effort
                } else if tired > 0.62 {
                    event = .tired
                }
            }
            if !reading, let g = gaze, full == 0 {
                let q = n.simdOrientation.inverse.act(g - n.simdPosition) / max(node.simdScale.x, 0.1)
                t = q
            }
            f.update(
                rig, look: t, talk: scene == "talk" && !moving || speaks, listen: scene == "listen" && !moving, walking: moving,
                still: free * (sits ? 0.8 : 1), dt, event: event, distant: !near)
        } else {
            face?.rest(rig)
        }
        for k in 0..<min(palm.count, 2) {
            let on: Float = want.fist || want.act == .ride || (k == 1 && holding && scene != "phone") ? 1 : 0
            grip[k] += (on - grip[k]) * k1
            if grip[k] < 0.01 {
                grip[k] = 0
                for f in fingers[k] { rig.extra[f.bone] = nil }
            } else {
                rig.solve()
                let ax = simd_normalize(simd_quatf(rig.globals[palm[k].bone])) * palm[k].rest.inverse
                for f in fingers[k] { rig.extra[f.bone] = simd_quatf(angle: f.turn * grip[k], axis: ax.act(knuckle[k])) }
            }
        }
        rig.solve()
        let S = max(node.simdScale.x, 0.1)
        do {
            let up = rig.turn(spine[1]).act(V3(0, 1, 0)), turns = !moving && gait.turns
            upright.see(
                atan2(up.z, up.y), busy: (moving || turns) && near && free > 0.5 && !sits, turning: turns, speed: speed,
                player: motion?.told != nil, dt)
        }
        // the feet: this person's own stride, and while a sole is down it stays where it is
        // whoever is out of sight moves only now and then: feet cannot be led in such steps, they start afresh when somebody looks
        if near && feetDown > 0.9 && !sits && dt < 0.1, let n = base, let m = motion, let q = stand {
            m.run(rig, n, S, gait, q, moving: moving, recovering: recovery != nil, dt)
        } else {
            motion?.forget()
        }
        // both hands on what is aimed
        if arms > 0.05 && want.arms && !want.fist && holding, let L = limbs {
            let h = rig.spot(L.arms[1].hand)
            L.pull(rig, 0, h + V3(0.030, -0.035, -0.020), smooth(0.3, 0.95, arms))
        }
        if let n = base, near || turnTo?.out == true {
            if var c = turnTo, !c.out, let L = limbs {
                c.t += dt
                if want.act == .down, let w = was {
                    let d = n.simdPosition - w.1
                    if simd_length(d) < 1.5 { c.from.hip += V3(d.x, 0, d.z) }
                }
                if c.over {
                    turnTo = nil
                } else {
                    turnTo = c
                    rig.change(c, L, n.simdOrientation, n.simdPosition, S)
                }
            }
            if want.act == .down {
                rest(
                    n.simdOrientation, n.simdPosition, S,
                    down: n.simdPosition.y < Floor.high(V2(n.simdPosition.x, n.simdPosition.z)) + 0.03, want.rise, squat: want.supine, dt)
            } else if !bed.floor.isEmpty {
                bed = Bed()
            }
            was = (n.simdOrientation, n.simdPosition)
        } else {
            turnTo = nil
            was = nil
        }
        for i in 0..<feet.count {
            if let s = soles[i], full > 0.5 {
                let c = rig.globals[feet[i].toe].columns.3
                rig.step(feet[i], (s.at - V3(c.x, c.y, c.z)) * s.w)
            }
        }
        if let q = stand {
            q.limp = climbing
            q.loose = free * (sits ? 0 : 1) * (busy ? 0 : 1)
            q.run = gait.on ? gait.run : 0
            // Start from the recording's own swing before adding the walker's accent.
            q.vigour = q.fresh ? 1 : gait.vigour
            q.push = motion?.jolt ?? V3(0, 0, 0)
            for k in 0..<2 {
                q.taken[k] =
                    (delivery.map { $0.0 != .meal || k == 1 } ?? false) || reach[k] != nil || pull[k].w > 0.01 || !level[k].children.isEmpty
            }
            q.settle(rig, at: base, scale: S, dt)
            stretch(q, d2 < Body.grasp * Body.grasp, dt)
            lean(near, base, dt)
        }
        if helmetT != nil && want.act != .down && (recovery?.standing ?? 1) >= 0.22 {
            crowning(recovery == nil ? dt : dt * 0.80, hurry: recovery == nil && speed > 2.5 || want.arms)
        }
        // a whole fist, thumb and all
        if want.fist || clench > 0, let L = limbs {
            clench += ((want.fist ? 1 : 0) - clench) * (1 - exp(-16 * dt))
            if clench < 0.01 && !want.fist { clench = 0 }
            for k in 0..<2 where k == 0 || !holding { L.close(rig, k, .fist, clench) }
        }
        if var c = turnTo, c.out, let n = base, let L = limbs {
            rig.change(c, L, n.simdOrientation, n.simdPosition, S)
            c.t += dt
            turnTo = c.over ? nil : c
        }
        if let last, let n = base { motion?.shoes(rig, n, S, last, dt) }
        // A hand that catches up in this picture belongs to the walk from the next one.
        let heldArms = recovery != nil
        if let r = recovery, let n = base {
            if r.follow(
                rig, n.simdOrientation, S, down: lying, sets: moving && !lying, speed: speed, base: n, motion: motion,
                holdArms: !onFoot || helmetT != nil, dt)
            {
                recovery = nil
            }
            // The next turn starts at the knee and elbow that actually carried the weight.
            if let path = turnTo?.path, let L = limbs { path.turned = rig.limbs(L) }
        }
        if !onFoot && near { rig.solveFace() }
        if let n = base, lying || surface != nil {
            contact(n, dt, down: lying, rise: want.rise, idle: want.act == .stand && scene == nil)
        }
        if let m = motion, m.placed, let n = base { m.remember(rig, n, S, dt, settling: rising) }
        if let m = motion { node.soles = m.tread(rig, near ? base : nil, S) }
        if let q = swing {
            q.seat = sits ? 0.46 : nil
            q.run(rig, at: base, scale: S, dt, far: base.map { simd_distance($0.simdPosition, Visage.eye) } ?? 0)
        }
        if let q = stand {
            if close { armPace.finish(rig, q, last, moving: moving, speed: speed, busy: busy, held: heldArms, dt) }
            // Clear this picture's hem with the whole arm, then seat the load on the finished palm.
            for k in 0..<2 where !level[k].children.isEmpty {
                if !heldArms && full == 0 && clasp[k] == .free && reach[k] == nil { shopping(q, k) }
                seat(k)
            }
            carry(q, busy)
            if delivery != nil { supportParcel() }
        }
        func rot(_ m: simd_float4x4) -> simd_quatf { simd_normalize(simd_quatf(m)) }
        let h = rig.globals[handBone].columns.3, t = rig.globals[headBone].columns.3
        hand.simdOrientation = rot(rig.globals[foreBone]) * foreRest.inverse
        hand.simdPosition = V3(h.x, h.y, h.z)
        top.simdOrientation = rot(rig.globals[headBone]) * headRest.inverse
        top.simdPosition = V3(t.x, t.y, t.z)
    }
    /// the height of the lower one of the two soles in the world
    func sole(_ n: Node) -> Float {
        var low: Float = 1e6
        for f in feet {
            let c = rig.globals[f.toe].columns.3, p = V3(c.x, c.y - f.rest, c.z)
            low = min(low, n.simdPosition.y + n.simdOrientation.act(p).y * max(n.simdScale.x, 0.1))
        }
        return low
    }
    // Shopping hangs from a freely swinging hand. Clear the whole bag, down to its bottom, after the skirt has moved.
    private func shopping(_ q: Stand, _ k: Int) {
        let a = q.limbs.arms[k], s = a.s, S = rig.spot(a.upper), P = q.palm(rig, k), o = q.out
        var edge = s * rig.at(1, o.round(o.hip - 0.06, s * .pi / 2, 0)).x
        if let cloth = swing?.hem(rig) { for p in cloth.p where p.y > P.y - 0.57 && p.y < P.y + 0.14 { edge = max(edge, s * p.x) } }
        func away(_ p: V3, _ gap: Float) -> Float {
            let x = s * (p.x - S.x), y = S.y - p.y, d = edge + gap - s * S.x
            if x >= d || y < 0.15 { return 0 }
            return asin(clampf(d / sqrt(x * x + y * y), -1, 1)) - atan2(x, y)
        }
        // Leave a tenth of a millimetre for rounding when the palm is rebuilt.
        let t = max(away(P, 0.0751), away(rig.spot(a.hand), 0.045))
        if t <= 0 { return }
        let r = simd_quatf(angle: s * t, axis: V3(0, 0, 1))
        for i in [a.upper, a.fore, a.hand] + a.fingers.joined() { rig.set(i, r * rig.turn(i), S + r.act(rig.spot(i) - S)) }
    }
    /// the place where the hand holds things, before the next step puts them there
    func seat(_ k: Int) {
        guard let q = stand else { return }
        let a = q.limbs.arms[k]
        level[k].simdPosition = q.palm(rig, k) + rig.turn(a.hand).act(a.hn) * clasp[k].gap
    }
    /// both palms against a wall that faces along `n`, `room` metres in front of the body; nil: they come down again
    func press(_ w: (n: V2, room: Float)?, _ pos: V2, _ y: Float) {
        guard let w else {
            wall = nil
            return
        }
        wall = (V3(pos.x, y, pos.y) - v3(w.n, 0) * (0.34 + w.room), v3(w.n, 0))
    }
    func busy(_ p: Pose) -> Bool { p.arms || p.act == .down || p.act == .ride }
    private func lean(_ near: Bool, _ base: Node?, _ dt: Float) {
        let on = wall != nil && near
        pressed += ((on ? 1 : 0) - pressed) * (1 - exp(-(on ? 17 : 6) * dt))
        if pressed < 0.01 {
            if !on {
                pressed = 0
                leanWay = [nil, nil]
            }
            return
        }
        guard let L = limbs, let b = base else { return }
        if let w = wall {
            let q = b.simdOrientation.inverse, S = max(node.simdScale.x, 0.1)
            flat = (q.act(w.at - b.simdPosition) / S, q.act(w.n))
        }
        let n = flat.n, across = simd_normalize(V3(n.z, 0, -n.x)) * (n.z > 0 ? 1 : -1)
        for k in 0..<2 {
            let a = L.arms[k], f = simd_normalize(V3(0, 1, 0) + across * (a.s * 0.18)),
                at = flat.at + across * (a.s * 0.185) + V3(0, 1.27, 0) + n * 0.030 - f * 0.085
            L.arm(
                rig, k, Limbs.Put(p: at, q: Limbs.basis(f, -n) * a.ih, e: simd_normalize(V3(a.s * 0.55, -0.80, -0.15)), g: .flat), pressed,
                &leanWay[k])
            L.close(rig, k, .flat, pressed)
        }
    }
    private var wall: (at: V3, n: V3)? = nil, flat = (at: V3(0, 0, 0), n: V3(0, 0, -1)), pressed: Float = 0,
        leanWay: [simd_quatf?] = [nil, nil]
    var surface: FallSurface?
    /// brings a hand to where it is wanted: the elbow drops and points back. What it carries goes exactly there and stays level, and the hand closes round that
    private func stretch(_ q: Stand, _ near: Bool, _ dt: Float) {
        let L = q.limbs, e = 1 - exp(-7 * dt)
        for k in 0..<2 {
            if let delivery, delivery.0 != .meal || k == 1 { continue }
            let a = L.arms[k], full = !level[k].children.isEmpty, w = reach[k]?.w ?? 0
            if let g = reach[k] { pull[k].at = pull[k].w < 0.02 ? g.at : pull[k].at + (g.at - pull[k].at) * e }
            pull[k].w += (w - pull[k].w) * e
            if w == 0 && pull[k].w < 0.01 { pull[k].w = 0 }
            let way = clasp[k].way(a.s)
            firm[k] += ((way != nil && reach[k] != nil ? 1 : 0) - firm[k]) * e
            if firm[k] < 0.01 { firm[k] = 0 }
            if pull[k].w >= 0.01 && near {
                let S = rig.spot(a.upper), K = rig.spot(a.fore), W = rig.spot(a.hand), t = mix3(W, pull[k].at, pull[k].w), v = t - S,
                    D = clampf(simd_length(v), abs(a.la - a.lb) + 0.01, (a.la + a.lb) * 0.998), dir = simd_normalize(v)
                func side(_ v: V3) -> V3 {
                    let q = v - dir * simd_dot(v, dir), l = simd_length(q)
                    return l > 1e-4 ? q / l : V3(0, -1, 0)
                }
                let m = side(mix3(side(K - S), side(V3(a.s * 0.42, -1, -0.40)), pull[k].w)),
                    ca = clampf((a.la * a.la + D * D - a.lb * a.lb) / (2 * a.la * D), -1, 1),
                    elbow = S + dir * (a.la * ca) + m * (a.la * (1 - ca * ca).squareRoot()), end = S + dir * D
                let q1 = simd_quatf(from: simd_normalize(K - S), to: simd_normalize(elbow - S)),
                    q2 = simd_quatf(from: simd_normalize(q1.act(W - K)), to: simd_normalize(end - elbow))
                var turn = q2 * q1 * rig.turn(a.hand), p = end
                if firm[k] > 0, let r = way {
                    let c = Limbs.basis(r.f, r.n) * a.ih, at = clasp[k] == .parcel ? pull[k].at : end + simd_normalize(end - elbow) * 0.085
                    turn = simd_slerp(turn, c, firm[k])
                    p = mix3(end, at - c.act(a.hf) * (a.wide * 0.95) - c.act(a.hn) * (0.022 + clasp[k].gap), firm[k])
                }
                L.arm(rig, k, Limbs.Put(p: p, q: turn, e: m, g: .loose), 1)
                L.close(rig, k, Grip.mix(.loose, way?.g ?? .half, way == nil ? 0.4 : firm[k]), 1)
            } else if full {
                L.close(rig, k, way?.g ?? .rod, 1)
            }
        }
    }
    /// a passenger with a telephone
    func telephone(_ on: Bool) {
        for h in held { h.2.removeFromParentNode() }
        held = []
        if on {
            let n = Held.phone.node(left: false)
            grasp[1].addChildNode(n)
            held = [(1, .phone, n)]
        }
    }
    func cling() {
        for h in held {
            guard let q = stand?.grasp(rig, h.0) else { return }
            grasp[h.0].simdPosition = q.0
            grasp[h.0].simdOrientation = q.1
        }
    }
    /// puts what a stance needs into the hands, and takes it away again
    private func carry(_ q: Stand, _ busy: Bool) {
        if held.count != q.props.count || zip(held, q.props).contains(where: { $0.0 != $1.0 || $0.1 != $1.1 }) {
            for h in held { h.2.removeFromParentNode() }
            held = q.props.map { p in
                let n = p.1.node(left: p.0 == 0)
                grasp[p.0].addChildNode(n)
                return (p.0, p.1, n)
            }
            hand.isHidden = q.props.contains { $0.1 == .phone } && !busy
        }
        for i in Set(held.map(\.0)) {
            let g = q.grasp(rig, i)
            grasp[i].simdPosition = g.0
            grasp[i].simdOrientation = g.1
        }
    }
}

extension Look {
    /// one of the people in Crowd; draws from `r` as often as it always did, because the city is built from the same numbers
    static func passer(_ i: Int, _ r: inout RNG) -> Look {
        var l = random(&r)
        let who = Crowd.everyone[i % Crowd.everyone.count]
        l.who = who
        l.person = who.body
        _ = r.f()
        return l
    }
}

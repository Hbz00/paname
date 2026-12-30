import Foundation
import simd

/// What makes a face alive: blinking, eyes that jump from thing to thing, a head that turns towards people, lips that move with speech, a mood.
final class Visage {
    /// Full eye and speech animation stops at far. Keep the head and corners longer.
    static var eye = V3(0, 0, 0)
    static let far: Float = 15
    static var hold: Float? = nil, say: Float? = nil  // hold: lids kept this far shut, only for test pictures
    private struct Part { let bone: Int, kind: Kind, side: Float, pivot: V3, ball: V3, axis: V3 }
    private enum Kind {
        case eye, lidTop, lidLow, jaw, lipLow, lipUp, tongue, cornerLow, fold, upper, corner, cheek, browIn, browMid, browOut, nose,
            masseter, other
    }
    static let distant: Float = 42
    private let lidRest, laughDrop: Float
    private let parts: [Part], corners: [Part], eyes: V3, head: Int, chest: Int, w: Persona
    private var cross: Float = 0, r: RNG, gazeRNG: RNG, saccadeIn: Float = 0
    private var aim = V2.zero, at = V2.zero, turn = V2.zero, turnW: Float = 0, ahead: Float = 8
    private var reaction: Reaction, blink: Blink
    var cue: Expression?, portrait: Expression?
    var late = false, listener = false
    var partner: (face: V3, until: Float)?
    private var hurt: Float = 0
    func hit() { hurt = 0.65 }
    func reset() {
        cue = nil
        reaction = Reaction(gazeRNG.next())
        partner = nil
        listener = false
        late = false
        hurt = 0
        at = .zero
        turn = .zero
        saccadeIn = 0
        turnW = 0
        mouth = 0
        lip = 0
        loud = 0
        speaking = false
        phrase = 0
        syllable = 0
        syllableT = 1
        sinceShut = 0
    }
    /// lips closed (m, b, p), then e, i, o, u, a, f: how far the jaw opens, and lips from round to wide
    private static let shapes: [V2] = [
        V2(0, 0), V2(0.42, 0.65), V2(0.26, 0.95), V2(0.70, -0.70), V2(0.32, -1), V2(1, 0.15), V2(0.13, 0.25)
    ]
    private var sinceShut = 0, phrase: Float = 0, speaking = false, syllable: Float = 1, syllableT: Float = 1, loud: Float = 0,
        round: Float = 0, mouth: Float = 0, lip: Float = 0
    init?(_ g: Rig, _ who: Persona, _ seed: Int) {
        guard let h = g.index("Bip01 Head"), let c = g.index("Bip01 Spine2"), let l = g.index("Bip01 LEye"), g.index("Bip01 MJaw") != nil
        else { return nil }
        w = who
        head = h
        chest = c
        let key = UInt64(seed) &* 7919 &+ 5
        r = RNG(key)
        gazeRNG = RNG(key ^ 0x51AC)
        reaction = Reaction(key)
        blink = Blink(key)
        // The fitted rims still differ in depth, particularly under the brow on b03.
        switch who.head {
        case "m05": lidRest = 0.064
        case "m14": lidRest = 0.036 + who.form.eyeOpen * 0.009
        case "b03": lidRest = 0.054 + who.form.eyeOpen * 0.014
        default: lidRest = 0.046 - who.form.lidTop * 0.004
        }
        // Estimate the fitted width once. The two corners add 19 mm and the jaw supplies most of the opening.
        let f = who.form
        let breadth = who.headSize * (1 + 0.044 * f.mouthW + 0.035 * f.jaw + 0.025 * f.wide)
        let width = (who.female ? 0.043 : 0.0475) * breadth + 0.019
        laughDrop = width / 3 - (who.female ? 0.0178 : 0.0168)
        let e = g.pivot[l]
        eyes = V3(0, e.y, e.z)
        func under(_ i: Int) -> Bool {
            var a = g.parent[i]
            while a >= 0 {
                if a == h { return true }
                a = g.parent[a]
            }
            return false
        }
        let all = g.bones.indices.filter(under).map { i in
            let n = g.bones[i].name, p = g.pivot[i], s: Float = p.x >= 0 ? 1 : -1
            let k: Kind
            switch n.dropFirst("Bip01 ".count) {
            case "LEye", "REye": k = .eye
            case "LEyeBlinkTop", "REyeBlinkTop": k = .lidTop
            case "LEyeBlinkBottom", "REyeBlinkBottom": k = .lidLow
            case "MJaw": k = .jaw
            case "MBottomLip": k = .lipLow
            case "MUpperLip": k = .lipUp
            case "MTongue": k = .tongue
            case "LMouthBottom", "RMouthBottom": k = .cornerLow
            case "LCaninus", "RCaninus": k = .fold
            case "LUpperlip", "RUpperlip", "LUpperLip", "RUpperLip": k = .upper
            case "LMouthCorner", "RMouthCorner": k = .corner
            case "LCheek", "RCheek": k = .cheek
            case "LInnerEyebrow", "RInnerEyebrow": k = .browIn
            case "MMiddleEyebrow": k = .browMid
            case "LOuterEyebrow", "ROuterEyebrow": k = .browOut
            case "MNose": k = .nose
            case "LMasseter", "RMasseter": k = .masseter
            default: k = .other
            }
            let E = who.eye(s)
            return Part(
                bone: i, kind: k, side: s, pivot: p, ball: V3(s * abs(e.x), e.y, e.z) + E.at, axis: V3(cos(E.turn), sin(E.turn), 0))
        }
        parts = all
        corners = all.filter { $0.kind == .corner }
    }
    /// `look` is a place in the body's own space, or nothing in particular; called just before the bones are worked out
    func update(
        _ g: Rig, look: V3?, talk: Bool, listen: Bool, walking: Bool, still: Float, _ dt: Float,
        event: Expression? = nil, distant: Bool = false
    ) {
        let feeling = portrait ?? (hurt > 0 ? .pain : event ?? cue)
        hurt = max(0, hurt - dt)
        let listening = listen || listener
        reaction.step(dt, feeling, w, talking: talk, listening: listening, late: late)
        let centre = reaction.left.toward(reaction.right, 0.5)
        let phase = reaction.phase
        let nod = listening ? smooth(0.50, 0.90, sin(phase * 1.74)) : 0
        let bob = nod * 0.105 * max(0, sin(phase * 8.2)) + (talk ? 0.035 * loud * sin(phase * 3.1) : 0)
        let pitch = centre.brow.w - bob
        let weight = still * min(0.78, abs(pitch) * 7 + (listening ? 0.3 : 0))
        if distant {
            g.look = V4(0, pitch, weight, 0)
            g.face.removeAll(keepingCapacity: true)
            let identity = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
            for p in corners {
                let m = p.side > 0 ? reaction.left.mouth : reaction.right.mouth
                g.face.append((p.bone, identity, p.pivot, V3(p.side * m.y * 0.0095, m.x * 0.006, -m.y * 0.006)))
            }
            return
        }
        let D = g.palette[head],
            back = simd_transpose(
                simd_float3x3(
                    V3(D.columns.0.x, D.columns.0.y, D.columns.0.z), V3(D.columns.1.x, D.columns.1.y, D.columns.1.z),
                    V3(D.columns.2.x, D.columns.2.y, D.columns.2.z))), C = g.palette[chest],
            cb = simd_transpose(
                simd_float3x3(
                    V3(C.columns.0.x, C.columns.0.y, C.columns.0.z), V3(C.columns.1.x, C.columns.1.y, C.columns.1.z),
                    V3(C.columns.2.x, C.columns.2.y, C.columns.2.z)))
        let here4 = D * V4(eyes, 1), here = V3(here4.x, here4.y, here4.z)
        func angles(_ d: V3) -> V2 { V2(atan2(d.x, d.z), atan2(d.y, simd_length(V2(d.x, d.z)))) }
        // A point on the horizon counters the pitch of the recorded walk.
        let phone = reaction.current == .phone
        let target = look ?? (here + V3(0, phone ? -0.35 : 0, phone ? 0.52 : ahead))
        let a = angles(cb * (target - here))
        let following = abs(a.x) < 1.75
        let goal = following ? V2(clampf(a.x, -1.05, 1.05), clampf(a.y, phone ? -0.60 : -0.42, 0.34)) : .zero
        turn += (goal - turn) * (1 - exp(-4.5 * dt))
        let attention: Float = look != nil || phone ? (abs(a.x) < 0.25 ? 0.60 : 0.84) : (walking ? 0.40 : 0.22)
        let want = max(weight, following ? still * attention : 0)
        turnW += (want - turnW) * (1 - exp(-4.8 * dt))
        g.look = V4(turn.x + (talk ? 0.05 * sin(phase * 0.9) : 0), turn.y + pitch, turnW, 0)
        saccadeIn -= dt
        if saccadeIn <= 0 {
            saccadeIn = gazeRNG.r(0.60, look == nil ? 3 : 1.95)
            ahead = gazeRNG.r(6, 12)
            let size: Float = look == nil ? 0.095 : 0.027
            aim = V2(gazeRNG.r(-size, size), gazeRNG.r(-0.012, 0.018))
        }
        let local = angles(back * (target - here))
        let to = (abs(local.x) < 1.35 ? local : .zero) + (portrait == nil ? aim : .zero)
        let near = 0.031 / max(simd_length(target - here), 0.45)
        cross += (near - cross) * (1 - exp(-14 * dt))
        at += (simd_clamp(to, V2(-0.52, -0.39), V2(0.52, 0.30)) - at) * (1 - exp(-38 * dt))
        let shut = Visage.hold ?? blink.step(dt, afraid: reaction.current == .afraid)
        // speech: syllables in phrases, with a breath between
        if talk {
            phrase -= dt
            if phrase <= 0 {
                speaking.toggle()
                phrase = speaking ? r.r(1.3, 4.2) : r.r(0.35, 1.3)
            }
            syllableT += dt / 0.155
            if syllableT >= 1 {
                syllableT = 0
                sinceShut += 1
                let m = !speaking || sinceShut > 4 || (sinceShut > 1 && r.chance(0.18)) ? 0 : 1 + r.i(6)
                if m == 0 { sinceShut = 0 }
                let q = Visage.shapes[m]
                syllable = q.x * r.r(0.7, 1.1)
                round = q.y
            }
        } else {
            syllable = 0
            syllableT = 1
            speaking = false
        }
        loud += ((speaking ? 1 : 0) - loud) * (1 - exp(-8 * dt))
        mouth += (syllable - mouth) * (1 - exp(-24 * dt))
        if let h = Visage.say {
            mouth = h
            lip = 0
        }
        lip += ((speaking ? round : 0) - lip) * (1 - exp(-14 * dt))
        let speech = Visage.say != nil ? Float(1) : loud
        let mouth = max(self.mouth, centre.mouth.z * (1 - speech))
        // Leave room for speech to round and spread the corners.
        let expression = 1 - 0.66 * (talk ? speech : 0)
        // Let the lips follow the jaw so the teeth fill the top third of a laugh.
        let drop = max(0, mouth - 0.16) * max(0, centre.mouth.x) * (w.female ? 0.0019 : 0.0038)
        let open = mouth * mix(0.125, w.female ? 0.127 : 0.108, max(0, centre.mouth.x))
        // Stretch only the open smiles. The lower lip already rolls back as the jaw turns.
        let stretch = smooth(0.39, 0.68, centre.mouth.x * expression)
        let laugh = smooth(0.68, 1, centre.mouth.x * expression)
        let top = 0.0026 + 0.0030 * laugh
        let bottom = -laughDrop * laugh
        let retract = 0.00185 + 0.00025 * laugh
        let roll = -0.00175 + (w.female ? 0.00086 : 0.00052) * laugh - open * bottom
        let o = max(-lip, 0) * loud
        // The jaw has used the opening. Share the pull on each side between the lips, corners and folds.
        func motion(_ pose: Expression.Pose) -> Expression.Pose {
            let lift = pose.mouth.x * expression, wide = pose.mouth.y * expression * (1 - o * 0.7)
            let smile = max(0, lift)
            let pull = min(wide, smile * 1.1) * 0.0095 + max(0, wide - smile * 1.1) * 0.004
            return Expression.Pose(V4(lift, wide, pull, pose.mouth.w), pose.eyes, pose.brow)
        }
        let middle = motion(centre), left = motion(reaction.left), right = motion(reaction.right)
        // Reuse the rig's buffer with one write back for the whole pose.
        var face = g.face
        g.face = []
        face.removeAll(keepingCapacity: true)
        let none = simd_quatf(angle: 0, axis: V3(1, 0, 0))
        func rx(_ a: Float) -> simd_quatf { simd_quatf(angle: a, axis: V3(1, 0, 0)) }
        for p in parts {
            let s = p.side, e = p.ball
            let pose = abs(p.pivot.x) < 0.001 ? middle : (s > 0 ? left : right)
            let lift = pose.mouth.x, wide = pose.mouth.y, pull = pose.mouth.z
            let smile = max(0, lift)
            let press = pose.mouth.w * (1 - speech)
            let cheek = pose.eyes.z, wrinkle = pose.eyes.w, knit = pose.brow.z
            func lid(_ a: Float) -> simd_quatf { simd_quatf(angle: a, axis: p.axis) }
            var q = none, c = p.pivot, v = V3(0, 0, 0)
            switch p.kind {
            case .eye:
                q = simd_quatf(angle: at.x - s * cross, axis: V3(0, 1, 0)) * rx(-at.y)
                c = e
            case .lidTop:
                let raise = pose.eyes.x * (pose.eyes.x < 0 ? 0.22 : 0.17)
                let angle = lidRest - raise - at.y * (at.y > 0 ? 0.94 : 0.72)
                q = lid(mix(clampf(angle, -0.24, 0.61), Lids.shut, shut))
                c = e
            case .lidLow:
                let rise = clampf(at.y * 0.30 + 0.016 + pose.eyes.y * 0.18, -0.12, Lids.rise)
                q = lid(-mix(rise, Lids.rise, shut))
                c = e
            case .jaw: q = rx(open)
            case .lipLow:
                v = V3(0, press * 0.0010 - mouth * (0.0016 - 0.0020 * smile) - drop, o * 0.0030 - wide * 0.0004)
                v = mix3(v, V3(0, bottom, roll), stretch)
            case .lipUp:
                v = V3(0, mouth * 0.0012 - press * 0.0006 + smile * min(mouth * 0.018, 0.00155) - drop, o * 0.0028)
                v = mix3(v, V3(0, top, -retract), stretch)
            case .upper:
                v = V3(s * pull * 0.4, mouth * 0.0016 + wrinkle * 0.0014 + smile * 0.002, o * 0.0020 - smile * 0.001)
                v = mix3(v, V3(0, top - 0.0036 - 0.0006 * laugh, -retract), stretch)
            case .cornerLow:
                v = V3(s * (pull * 0.40 + max(lip, 0) * 0.00075 - o * 0.0028), lift * 0.0026, o * 0.0020)
                v = mix3(v, V3(0, bottom + 0.0037 + 0.0007 * laugh, roll), stretch)
            case .corner:
                v = V3(
                    s * (pull + max(lip, 0) * 0.0013 - o * 0.0052),
                    lift * 0.006 + max(0, 1 - 2 * smile) * mouth * (w.streetFace ? 0.0005 : 0.0023),
                    -pull * 0.62 + o * 0.0030)
            case .fold: v = V3(s * pull * 0.48, cheek * 0.004 + wrinkle * 0.002, cheek * 0.0014)
            case .cheek: v = V3(s * cheek * 0.0020, cheek * 0.005, cheek * 0.0032)
            case .browIn: v = V3(-s * knit * 0.0035, pose.brow.x * 0.006 + nod * 0.0018, knit * 0.0006)
            case .browMid: v = V3(0, pose.brow.x * 0.004 - knit * 0.0014, knit * 0.0008)
            case .browOut: v = V3(0, pose.brow.y * 0.0052 + nod * 0.0012, 0)
            case .masseter: v = V3(s * pose.mouth.w * 0.0017, -mouth * 0.0015, 0)
            case .nose: v = V3(0, wrinkle * 0.0018, -wrinkle * 0.0007)
            case .tongue, .other: break
            }
            face.append((p.bone, q, c, v))
        }
        g.face = face
    }
    // Read the street before pose jobs fan out. Each worker then owns just its figure.
    func attend(_ p: Ped, _ g: Game, _ gaze: V3?) -> V3? {
        let m = p.mind
        late = g.sky.hour < 6.5 || g.sky.hour > 22
        listener = false
        cue = nil
        switch p.state {
        case .air, .down: cue = .pain
        case .hands, .flee: cue = .afraid
        case .fight:
            if p.arrest > 0 || p.attackT < 1.4 || p.role != .cop || g.level > 0 { cue = .angry }
        case .stand, .walk:
            if m?.alarmed == true {
                cue = .afraid
            } else if (m?.grump ?? 0) > 0 {
                cue = .angry
                return v3(g.player.pos, g.player.y + 1.56)
            } else if let m, m.bumped > 0 {
                cue = m.bumped > 0.88 ? .surprised : .annoyed
            } else if let partner, partner.until >= g.time {
                listener = p.fig.scan?.speaks != true && p.fig.scene != "talk"
                return partner.face
            } else if p.fig.scene == "phone" {
                cue = .phone
                return nil
            } else if p.speed > 2.65 {
                cue = .effort
            } else if let gaze, V2(gaze.x, gaze.z) == g.player.pos, dist(p.pos, g.player.pos) < 4,
                simd_dot(headingVec(g.player.heading), p.pos - g.player.pos) > 0
            {
                cue = .polite
            } else if !g.indoors(p.spot) && p.fig.scene != "sit" && m?.errand != .shelter {
                let sun = g.sky.sunDir
                if g.rain > 0.18 && m?.brolly?.up != true {
                    cue = .rain
                } else if sun.y > 0.025 && sun.y < 0.39 && g.sky.cover < 0.70 && simd_dot(headingVec(p.heading), V2(sun.x, sun.z)) > 0.76 {
                    cue = .sun
                }
            }
        }
        return gaze
    }

    static func converse(_ a: Ped, _ b: Ped, _ time: Float) {
        func face(_ p: Ped) -> V3 {
            v3(p.pos, p.y + (p.fig.scene == "sit" ? 1.16 : 1.59) * p.fig.tall)
        }
        a.fig.scan?.face?.partner = (face(b), time + 0.18)
        b.fig.scan?.face?.partner = (face(a), time + 0.18)
    }
    func rest(_ g: Rig) {
        if !g.face.isEmpty { g.face.removeAll(keepingCapacity: true) }
        g.look.z = 0
        turnW = 0
    }
}

/// The bones of one leg.
struct Foot { var thigh = 0, calf = 0, foot = 0, toe = 0, rest: Float = 0 }

extension Rig {
    /// moves an ankle by `d`, bending hip and knee; all in the body's own space
    func step(_ f: Foot, _ d: V3) {
        func at(_ i: Int) -> V3 {
            let c = globals[i].columns.3
            return V3(c.x, c.y, c.z)
        }
        let a = at(f.thigh), b = at(f.calf), c = at(f.foot), l1 = simd_distance(a, b), l2 = simd_distance(b, c)
        var t = c + d
        let u = t - a, L = simd_length(u)
        if L < 1e-3 { return }
        let D = clampf(L, abs(l1 - l2) + 0.01, (l1 + l2) * 0.9992), dir = u / L
        t = a + dir * D
        var m = (b - a) - dir * simd_dot(b - a, dir)
        let lm = simd_length(m)
        m = lm > 1e-4 ? m / lm : V3(0, 0, 1)
        let ca = clampf((l1 * l1 + D * D - l2 * l2) / (2 * l1 * D), -1, 1), k = a + dir * (l1 * ca) + m * (l1 * (1 - ca * ca).squareRoot())
        let q1 = simd_quatf(from: (b - a) / l1, to: simd_normalize(k - a)), q2 = simd_quatf(from: (c - b) / l2, to: simd_normalize(t - k))
        func put(_ i: Int, _ q: simd_quatf?, _ p: V3) {
            var g = globals[i]
            g.columns.3 = V4(0, 0, 0, 1)
            if let q = q { g = simd_float4x4(q) * g }
            g.columns.3 = V4(p, 1)
            globals[i] = g
            palette[i] = g * inv[i]
        }
        let toe = at(f.toe) - c
        put(f.thigh, q1, a)
        put(f.calf, q2, k)
        put(f.foot, nil, t)
        put(f.toe, nil, t + toe)
    }
}

extension Game {
    /// what a person looks at: whoever they talk to, or somebody who comes close
    func gaze(_ p: Ped) -> V3? {
        func face(_ q: Ped) -> V3 { V3(q.pos.x, q.y + 1.56 * (q.fig.tall), q.pos.y) }
        if p.spot >= 0, let s = p.fig.scene, s == "talk" || s == "listen" {
            let o = s == "talk" ? p.spot + 1 : p.spot - 1
            if let q = peds.first(where: { $0.spot == o }) { return face(q) }
        }
        if p.state == .fight || p.state == .hands { return v3(player.pos, player.y + 1.5) }
        if p.state != .walk && p.state != .stand { return nil }
        // glances: at whoever comes towards them, longest just before they pass, then away again; never a stare. Everybody has a rhythm of their own, some look at people a lot, some hardly
        let id = Float(p.serial % 97), shy = 0.55 + 0.45 * sin(id * 2.4), k = time * (0.20 + 0.002 * id) + id * 1.37,
            beat = k - floor(k), ahead = headingVec(p.heading)
        let d = player.pos - p.pos, l = len(d)
        if l < 7.5 && l > 0.3 && !player.fig.node.isHidden && player.vehicle == nil && simd_dot(d / l, ahead) > 0.15
            && beat < mix(0.24, 0.56, shy) * (l < 4 ? 1.15 : 0.8)
        {
            return v3(player.pos, player.y + 1.57)
        }
        if p.fig.scene != nil && l > 5.5 { return nil }
        if beat > 0.56 && beat < 0.56 + mix(0.12, 0.36, shy) {
            var best: Ped? = nil, b: Float = 30
            for q in peds where q !== p {
                let e = q.pos - p.pos, m = simd_length_squared(e)
                if m < b && m > 0.1 && simd_dot(e, ahead) > 0.30 * m.squareRoot() {
                    b = m
                    best = q
                }
            }
            if let q = best { return face(q) }
        }
        // A short glance at the step back onto the pavement.
        if p.state == .walk, let m = p.mind, m.across, let link = m.link {
            let edge = link.kerb(1 - m.end) - p.pos
            if simd_length_squared(edge) < 3.24 && simd_dot(edge, ahead) > 0.7 {
                return v3(p.pos + ahead * 1.8, p.y)
            }
        }
        // and into the shop window or doorway they walk along, if there is one on that side
        if p.state == .walk && beat > 0.90 && abs(p.lookId) % 5 < 3 {
            let side = perp(ahead) * (abs(p.lookId) % 2 == 0 ? 1 : -1)
            for s in [side, -side] where city.insideBuilding(p.pos + s * 3.4 + ahead * 1.6) {
                return v3(p.pos + s * 3.4 + ahead * 1.6, p.y + 1.54)
            }
        }
        return nil
    }
}

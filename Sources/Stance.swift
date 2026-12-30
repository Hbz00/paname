import simd
import Foundation

/// How a hand is closed: degrees at the three joints of the first to the little finger, then how far the thumb comes over the palm and how far it bends.
struct Grip {
    var i: V3, m: V3, r: V3, l: V3, t: V2
    init(_ i: V3, _ m: V3, _ r: V3, _ l: V3, _ t: V2) {
        self.i = i
        self.m = m
        self.r = r
        self.l = l
        self.t = t
    }
    static func mix(_ a: Grip, _ b: Grip, _ u: Float) -> Grip {
        Grip(mix3(a.i, b.i, u), mix3(a.m, b.m, u), mix3(a.r, b.r, u), mix3(a.l, b.l, u), mix2(a.t, b.t, u))
    }
    static let loose = Grip(V3(16, 22, 10), V3(22, 28, 14), V3(26, 32, 16), V3(28, 34, 16), V2(18, 14)),
        half = Grip(V3(34, 48, 24), V3(42, 54, 26), V3(48, 58, 28), V3(50, 58, 28), V2(38, 26)),
        fist = Grip(V3(68, 88, 48), V3(72, 90, 50), V3(74, 90, 50), V3(74, 86, 48), V2(52, 46))
    static let waist = Grip(V3(4, 8, 4), V3(4, 8, 4), V3(6, 10, 4), V3(8, 12, 5), V2(-6, 4)),
        flat = Grip(V3(4, 8, 4), V3(4, 8, 4), V3(6, 10, 4), V3(8, 12, 5), V2(10, 6)),
        rest = Grip(V3(12, 18, 9), V3(15, 22, 10), V3(18, 24, 11), V3(20, 26, 12), V2(16, 10)),
        rod = Grip(V3(58, 78, 40), V3(62, 80, 42), V3(66, 82, 42), V3(68, 80, 42), V2(48, 34)),
        phone = Grip(V3(24, 40, 24), V3(30, 44, 26), V3(34, 48, 26), V3(40, 54, 28), V2(46, 12))
    static let cup = Grip(V3(38, 62, 34), V3(44, 64, 34), V3(56, 72, 38), V3(50, 60, 30), V2(52, 26)),
        mug = Grip(V3(30, 40, 22), V3(34, 42, 24), V3(38, 44, 24), V3(42, 46, 24), V2(50, 10)),
        smoke = Grip(V3(14, 22, 8), V3(18, 26, 10), V3(48, 62, 30), V3(56, 66, 32), V2(30, 34)),
        point = Grip(V3(2, 6, 3), V3(62, 84, 46), V3(66, 86, 46), V3(68, 82, 44), V2(46, 40)),
        wheel = Grip(V3(46, 64, 34), V3(50, 68, 36), V3(54, 70, 36), V3(56, 68, 36), V2(30, 18)),
        tray = Grip(V3(-4, 12, 6), V3(0, 14, 6), V3(2, 14, 6), V3(0, 12, 6), V2(-6, 4))
}

/// A place for one hand in the resting body's own space, carried by a bone: the wrist, where the fingers point, where the palm faces, which way the elbow goes.
struct Reach {
    enum On { case hips, chest, head, body }
    var p: V3, f: V3, n: V3, e: V3, on = On.chest, g = Grip.rest
}

/// The outside of one dressed person, so that hands find pockets, straps and hips.
struct Outline {
    static let rows = 32, cols = 32, limbs = 8
    // crown: the outermost points of the head with hair and hat; pocket 0 none, 1 trousers, 2 coat or jacket, 3 a jumper's pouch; strap 0 none, 1 shoulder bag, 2 across the chest, 3 rucksack; side of the bag
    var hip: Float = 0.92, neck: Float = 1.45, r = [Float](repeating: 0.13, count: rows * cols), zc = [Float](repeating: 0, count: rows),
        pocket = 1, strap = 0, side: Float = 1, pockets: [Pocket?] = [nil, nil], straps: [[(p: V3, n: V3)]] = [],
        thick = [Float](repeating: 0.045, count: 2 * limbs), thigh: Float = 0.09, soft: Float = 0.010, crown: [V3] = [],
        bag: (c: V3, half: V3, q: simd_quatf)? = nil
    init() {}
    init(_ f: Wardrobe.Fit, _ w: Persona) {
        hip = f.hipY
        neck = f.neckY
        let o = w.outfit.first { $0.over }
        for i in 0..<Outline.rows {
            let y = high(i)
            zc[i] = f.zc(y)
            for j in 0..<Outline.cols { r[i * Outline.cols + j] = f.out(y, Float(j) / Float(Outline.cols) * 2 * .pi) }
        }
        let trousers = !w.outfit.contains { $0.kind == .skirt || $0.kind == .apron } && w.body != "f11"
        pocket =
            o.map {
                $0.kind == .knit
                    ? (w.outfit.contains { $0.kind == .hood } ? 3 : (trousers ? 1 : 0))
                    : ($0.kind == .coat || $0.kind == .puffer || !trousers ? 2 : 1)
            } ?? (trousers ? 1 : 0)
        if let b = w.outfit.first(where: { [.tote, .cross, .pack].contains($0.kind) }) {
            strap = b.kind == .tote ? 1 : (b.kind == .cross ? 2 : 3)
            side = b.open > 0.5 ? 1 : -1
        }
    }
    /// from the hip joints to the very top
    var rise: Float { (crown.map(\.y).max() ?? hip + 0.8) - hip }
    func high(_ i: Int) -> Float { hip - 0.30 + (neck - hip + 0.32) * Float(i) / Float(Outline.rows - 1) }
    /// how far the clothes stand out at a height and an angle, 0 in front and growing to the left
    func out(_ y: Float, _ a: Float) -> (Float, Float) {
        let f = clampf((y - hip + 0.30) / (neck - hip + 0.32), 0, 0.9999) * Float(Outline.rows - 1), i = Int(f), u = f - Float(i),
            g = (a / (2 * .pi) + 2) * Float(Outline.cols), j = Int(floor(g)), v = g - Float(j), C = Outline.cols
        return (
            mix(mix(r[i * C + j % C], r[i * C + (j + 1) % C], v), mix(r[(i + 1) * C + j % C], r[(i + 1) * C + (j + 1) % C], v), u),
            mix(zc[i], zc[i + 1], u)
        )
    }
    /// a point `off` outside the clothes at a height and an angle
    func round(_ y: Float, _ a: Float, _ off: Float) -> V3 {
        let q = out(y, a), R = q.0 + off
        return V3(sin(a) * R, y, q.1 + cos(a) * R)
    }
    /// the same in front of (or behind) the body, `x` to the left of the middle
    /// how far a big belly pushes folded arms forward
    func belly(_ K: Float) -> Float { clampf((front(0, neck - 0.38 * K, 0).z - front(0, neck - 0.27 * K, 0).z) * 0.7, 0, 0.03) }
    func front(_ x: Float, _ y: Float, _ off: Float, back: Bool = false) -> V3 {
        var a: Float = 0
        for _ in 0..<4 {
            let q = out(y, back ? .pi - a : a)
            a = asin(clampf(x / max(q.0, 0.05), -0.95, 0.95))
        }
        let q = out(y, back ? .pi - a : a), z = cos(a) * q.0 + off
        return V3(x, y, q.1 + (back ? -z : z))
    }
}

/// What the hands do. `.free` leaves them to the recording.
enum Hold: Equatable {
    case free, jeans, coat, crossUnder, crossOver, strapTop, strapChest, strapPack, bag, knee, hook, phone, typing, call, front, frontOver,
        back, backOver, hip, elbow, chin, watch, collar, drink, eat, smoke, tray, parcel, umbrella, pram, wall, sill, point, palm, lapTable,
        lapCup, lapPhone, lapChin, lapThigh, lapBack, lapTalk, lapFold
    var strap: Bool { self == .strapTop || self == .strapChest || self == .strapPack }
    /// the hand belongs in the cloth, or round something that lies on it
    var inside: Bool {
        switch self {
        case .jeans, .coat, .strapTop, .strapChest, .strapPack: return true
        default: return false
        }
    }
    /// the hand has to be exactly there
    var fixed: Bool { inside || self == .hip || self == .lapCup || self == .lapTable || self == .pram || self == .knee }
}

extension Hold {
    /// how the hand lies round something that goes to a place of its own: where the fingers point, where the palm faces, and the fingers
    func way(_ s: Float) -> (f: V3, n: V3, g: Grip)? {
        switch self {
        case .umbrella: return (V3(-s * 0.80, 0.18, 0.40), V3(-s * 0.42, 0.05, -0.88), .rod)
        case .tray: return (V3(s * 0.42, 0.10, 0.88), V3(0, 0.99, -0.06), .tray)
        case .drink: return (V3(-s * 0.68, 0.06, 0.60), V3(-s * 0.66, -0.06, -0.72), .cup)
        case .parcel: return (V3(-s * 0.35, -0.16, 0.92), V3(-s * 0.55, 0.83, 0.10), .half)
        case .phone: return (V3(-s * 0.22, 0.95, 0.14), V3(-s * 0.16, 0.10, -0.98), .phone)
        case .sill: return (V3(s * 0.10, 0.88, 0.40), V3(0, -0.35, 0.94), .flat)
        default: return nil
        }
    }
    /// from the skin of the palm to the middle of the thing
    var gap: Float {
        switch self {
        case .drink: return 0.028
        case .phone: return -0.004
        default: return 0
        }
    }
}

/// One way of being somewhere: both hands, both feet, the trunk and where the eyes go. Feet: ankle to the left and forward of the middle, in metres, and turned out by so many degrees; `load` puts the weight on the left (1) or the right (-1) leg.
struct Stance {
    // hinge: how far the whole trunk tips forward in the hips; bend: trunk forward, turned to the left, tilted to the left; look 0 as it likes, 1 at what is in the right hand, 2 in the left, 3 straight on and a little down; lean: how far the hips go back to a wall
    var name: String, l = Hold.free, r = Hold.free, fl = V3(0.10, 0, 10), fr = V3(-0.10, 0, 10), load: Float = 0, bend = V3(0, 0, 0),
        look = 0, props: [(Int, Held)] = [], sits = false, lean: Float = 0, period: Float = 0, hinge: Float = 0
    var mirrored: Stance {
        var s = self
        s.fl = V3(-fr.x, fr.y, fr.z)
        s.fr = V3(-fl.x, fl.y, fl.z)
        s.load = -load
        s.bend = V3(bend.x, -bend.y, -bend.z)
        return s
    }

    /// where to stand: weight on one leg, or both
    static let feet: [(V3, V3, Float)] = [
        (V3(0.052, -0.020, 7), V3(-0.128, 0.065, 34), 1), (V3(0.128, 0.065, 34), V3(-0.052, -0.020, 7), -1),
        (V3(0.056, 0.010, 10), V3(-0.130, -0.035, 30), 1), (V3(0.130, -0.035, 30), V3(-0.056, 0.010, 10), -1),
        (V3(0.100, 0.010, 14), V3(-0.100, 0, 14), 0.2), (V3(0.070, -0.02, 6), V3(-0.108, 0.070, 17), 0.95),
        (V3(0.108, 0.070, 17), V3(-0.070, -0.02, 6), -0.95), (V3(0.050, -0.03, 4), V3(-0.135, 0.075, 38), 1),
        (V3(0.135, 0.075, 38), V3(-0.050, -0.03, 4), -1), (V3(0.060, 0.02, 10), V3(-0.140, -0.045, 32), 1),
        (V3(0.140, -0.045, 32), V3(-0.060, 0.02, 10), -1)
    ]
    /// doing nothing in particular: what the hands may do, and who does it
    static let idle: [(name: String, l: Hold, r: Hold, fits: (Persona, Outline) -> Float)] = [
        ("loose", .free, .free, { _, _ in 0.5 }),
        ("pockets", .jeans, .jeans, { w, o in o.pocket == 1 ? (w.female ? 0.7 : 1.4) : 0 }),
        ("pocket", .free, .jeans, { _, o in o.pocket == 1 ? 1 : 0 }), ("one hand away", .jeans, .free, { _, o in o.pocket == 1 ? 0.8 : 0 }),
        ("coat", .coat, .coat, { _, o in o.pocket >= 2 ? 1.8 : 0 }), ("coat one", .coat, .free, { _, o in o.pocket == 2 ? 1 : 0 }),
        (
            "arms crossed", .crossUnder, .crossOver,
            { w, _ in w.outfit.contains { $0.kind == .police } ? 0 : 1 + (w.mood < 0 ? 0.5 : 0) - max(w.girth, 0) * 0.5 }
        ), ("elbow", .front, .elbow, { w, _ in w.girth > 0.45 ? 0 : (w.female ? 1.1 : 0.2) }),
        ("hands in front", .front, .frontOver, { w, _ in w.female ? 0.9 : 0.6 + w.age * 0.4 }),
        ("hands behind", .back, .backOver, { w, o in o.strap == 3 ? 0 : (w.female ? 0.25 : 0.35) + w.age * 1.6 }),
        ("hand on hip", .hip, .free, { w, o in o.strap == 1 && o.side > 0 ? 0 : (w.female ? 0.9 : 0.5) }),
        ("other hip", .free, .hip, { w, o in o.strap == 1 && o.side < 0 ? 0 : (w.female ? 0.8 : 0.4) }),
        ("strap", .strapTop, .strapTop, { _, o in o.strap == 1 ? 3 : 0 }),
        ("chest strap", .strapChest, .strapChest, { _, o in o.strap == 2 ? 2.4 : 0 }),
        ("pack straps", .strapPack, .strapPack, { _, o in o.strap == 3 ? 2.4 : 0 }),
        ("one pack strap", .strapPack, .free, { _, o in o.strap == 3 ? 1.4 : 0 }),
        ("texting", .free, .phone, { w, _ in 1.1 - w.age * 0.8 }),
        ("texting, one hand away", .coat, .phone, { w, o in o.pocket == 0 ? 0 : 0.9 - w.age * 0.7 }),
        ("typing", .typing, .phone, { w, _ in 0.7 - w.age * 0.5 }),
        ("collar", .free, .collar, { w, o in w.outfit.contains { $0.kind == .scarf || $0.kind == .coat } ? 0.7 : 0.15 })
    ]

    /// what anybody can be asked to do by name, through `Figure.scene`
    static func named(_ n: String, _ o: Outline, _ k: Int) -> Stance? {
        let a = feet[k % 4], e = feet[4 + k % 3]
        func st(
            _ l: Hold, _ r: Hold, _ f: (V3, V3, Float), bend: V3 = V3(0, 0, 0), look: Int = 0, props: [(Int, Held)] = [], period: Float = 0
        ) -> Stance { Stance(name: n, l: l, r: r, fl: f.0, fr: f.1, load: f.2, bend: bend, look: look, props: props, period: period) }
        let away: Hold = o.pocket >= 2 ? .coat : (o.pocket == 1 ? .jeans : .free)
        switch n {
        case "window":
            return [
                st(away, away, e, bend: V3(0.10, 0, 0), look: 3), st(.back, .backOver, e, bend: V3(0.13, 0, 0), look: 3),
                st(.crossUnder, .chin, a, bend: V3(0.06, 0, 0), look: 3),
                st(o.strap == 1 && o.side > 0 ? .strapTop : away, .free, a, bend: V3(0.15, 0, 0.03), look: 3)
            ][k % 4]
        case "wait":
            return [
                st(away, away, a), st(.crossUnder, .crossOver, a), st(.front, .frontOver, e),
                st(.free, .phone, a, look: 1, props: [(1, .phone)]), st(.hip, .free, a),
                st(
                    o.strap == 3 ? .strapPack : (o.strap == 1 && o.side > 0 ? .strapTop : away),
                    o.strap == 1 && o.side < 0 ? .strapTop : .free, a)
            ][k % 6]
        case "watch": return st(.watch, away, a, bend: V3(0.04, 0, 0), look: 2, props: [(0, .watch)])
        case "drink": return st(away, .drink, a, props: [(1, .paperCup)], period: 9)
        case "eat": return st(.free, .eat, a, props: [(1, .snack)], period: 6)
        case "smoke": return st(away, .smoke, a, props: [(1, .cigarette)], period: 8)
        case "tray": return st(.tray, .free, e, props: [(0, .tray)])
        case "parcel": return st(.parcel, .parcel, e, bend: V3(-0.07, 0, 0), props: [(1, .parcel)])
        // The weather routine already attached the umbrella to the right palm.
        case "rain": return st(.free, .umbrella, a)
        case "rainPhone": return st(.phone, .umbrella, a, look: 2, props: [(0, .phone)])
        case "umbrella": return st(k % 2 == 0 ? away : .free, .umbrella, a, props: [(1, .umbrella)])
        case "pram": return st(.pram, .pram, e, bend: V3(0.05, 0, 0))
        case "lean":
            var s = st(
                [away, .crossUnder, .free][k % 3], [away, .crossOver, .phone][k % 3], (V3(0.085, 0.10, 10), V3(-0.03, 0.15, 14), 1),
                bend: V3(0.03, 0, 0), look: k % 3 == 2 ? 1 : 0, props: k % 3 == 2 ? [(1, .phone)] : [])
            s.lean = 0.13
            return s
        case "call": return st(k % 2 == 0 ? away : .free, .call, a, props: [(1, .phone)])
        case "text": return st(k % 2 == 0 ? .typing : away, .phone, a, look: 1, props: [(1, .phone)])
        case "point": return st(away, .point, e)
        case "crossed": return st(.crossUnder, .crossOver, a)
        case "behind": return st(.back, .backOver, e)
        default:
            return idle.first { $0.name == n }.map { q in
                st(q.l, q.r, a, look: q.r == .phone ? 1 : 0, props: q.r == .phone ? [(1, .phone)] : [])
            }
        }
    }
    /// what may go on while walking
    static let carried: Set<String> = ["drink", "eat", "smoke", "tray", "parcel", "umbrella", "rain", "rainPhone", "pram", "call", "text"]
    /// at a café table: feet and legs come from the recording, the rest from here
    static func seated(_ k: Int, _ served: Bool = false) -> Stance {
        var q: [(Hold, Hold, V3, Int, [(Int, Held)], Float)] = [
            (.lapTable, .lapTable, V3(0.20, 0, 0), 0, [], 0), (.lapThigh, .lapPhone, V3(0.14, 0, 0), 1, [(1, .phone)], 0),
            (.lapTable, .lapChin, V3(0.24, 0.08, 0.03), 0, [], 0), (.lapThigh, .lapThigh, V3(0.04, -0.14, 0), 0, [], 0),
            (.lapTable, .lapTalk, V3(0.18, 0.12, 0), 0, [], 0), (.lapTable, .lapPhone, V3(0.16, 0, 0), 1, [(1, .phone)], 0),
            (.lapThigh, .lapTable, V3(0.12, -0.10, -0.02), 0, [], 0), (.lapFold, .lapFold, V3(0.24, 0, 0), 0, [], 0)
        ]
        if served {
            q.removeAll { !$0.4.isEmpty }
            q += [(.lapPhone, .lapThigh, V3(0.14, 0, 0), 2, [(0, .phone)], 0), (.lapPhone, .lapTable, V3(0.16, 0, 0), 2, [(0, .phone)], 0)]
        }
        let c = q[k % q.count]
        return Stance(name: "sit \(k % q.count)", l: c.0, r: c.1, bend: c.2, look: c.3, props: c.4, sits: true, period: c.5)
    }
}

/// The arms and legs of one skeleton, and how to put a hand or a foot somewhere.
final class Limbs {
    struct Arm {
        var clav: Int, upper: Int, fore: Int, hand: Int, fingers: [[Int]], s: Float, la: Float, lb: Float, u: V3, f: V3, hf: V3, hn: V3,
            lf: V3, wide: Float, iu: simd_quatf, iF: simd_quatf, ih: simd_quatf
    }
    struct Leg {
        var thigh: Int, calf: Int, foot: Int, toe: Int, nub: Int?, a: Float, b: Float, ankle: Float, turn: Float, iu: simd_quatf,
            ic: simd_quatf
    }
    struct Put { var p: V3, q: simd_quatf, e: V3, g: Grip }
    let arms: [Arm], legs: [Leg], reach: Float
    static func basis(_ a: V3, _ h: V3) -> simd_quatf {
        let x = simd_normalize(a), z = simd_normalize(simd_cross(x, h)), y = simd_cross(z, x)
        return simd_quatf(simd_float3x3(x, y, z))
    }
    init?(_ g: Rig) {
        func ix(_ s: String) -> Int? { g.index("Bip01 " + s) }
        var A: [Arm] = [], L: [Leg] = []
        for (n, s) in [("L", Float(1)), ("R", -1)] {
            guard let c = ix("\(n) Clavicle"), let u = ix("\(n) UpperArm"), let f = ix("\(n) Forearm"), let h = ix("\(n) Hand"),
                let t = ix("\(n) Thigh"), let k = ix("\(n) Calf"), let o = ix("\(n) Foot"), let e = ix("\(n) Toe0")
            else { return nil }
            let P = g.pivot, fi = (0..<5).map { q in ["", "1", "2"].compactMap { ix("\(n) Finger\(q)\($0)") } }
            if fi.contains(where: { $0.count < 3 }) { return nil }
            let U = simd_normalize(P[f] - P[u]), F = simd_normalize(P[h] - P[f]), H = simd_normalize(simd_cross(U, F)),
                hf = simd_normalize((P[fi[1][0]] + P[fi[2][0]] + P[fi[3][0]]) / 3 - P[h])
            var hn = simd_normalize(simd_cross(hf, P[fi[4][0]] - P[fi[1][0]]))
            if hn.x * s > 0 { hn = -hn }
            A.append(
                Arm(
                    clav: c, upper: u, fore: f, hand: h, fingers: fi, s: s, la: simd_distance(P[u], P[f]), lb: simd_distance(P[f], P[h]),
                    u: U, f: F, hf: hf, hn: hn, lf: simd_normalize(P[fi[4][0]] - P[fi[1][0]]), wide: simd_distance(P[h], P[fi[2][0]]),
                    iu: Limbs.basis(U, H).inverse, iF: Limbs.basis(F, H).inverse, ih: Limbs.basis(hf, hn).inverse))
            let d = P[e] - P[o], fwd = simd_normalize(V3(d.x, 0, d.z))
            L.append(
                Leg(
                    thigh: t, calf: k, foot: o, toe: e, nub: ix("\(n) Toe0Nub"), a: simd_distance(P[t], P[k]), b: simd_distance(P[k], P[o]),
                    ankle: P[o].y, turn: atan2(d.x, d.z), iu: Limbs.basis(P[k] - P[t], fwd).inverse,
                    ic: Limbs.basis(P[o] - P[k], fwd).inverse))
        }
        arms = A
        legs = L
        reach = A[0].la + A[0].lb
    }

    /// where a hand is now. The elbow of an almost straight arm points nowhere in particular; `exact` takes it as it is all the same, for whoever wants this very pose again
    func now(_ g: Rig, _ k: Int, exact: Bool = false) -> Put {
        let a = arms[k], S = g.spot(a.upper), K = g.spot(a.fore), W = g.spot(a.hand)
        var e = K - (S + W) / 2
        let d = simd_normalize(W - S)
        e -= d * simd_dot(e, d)
        if exact, simd_length(e) > 0.002 { return Put(p: W, q: g.turn(a.hand), e: simd_normalize(e), g: .loose) }
        let want = V3(a.s * 0.35, 0, -1), l = simd_length(e)
        return Put(
            p: W, q: g.turn(a.hand),
            e: simd_normalize(
                e / max(l, 0.01) * smooth(0.02, 0.09, l) + simd_normalize(want - d * simd_dot(want, d)) * (1 - smooth(0.02, 0.09, l))),
            g: .loose)
    }
    /// a reach in the space the body is in now
    func place(_ g: Rig, _ k: Int, _ r: Reach) -> Put {
        let a = arms[k], b: Int
        switch r.on {
        case .hips: b = 1
        case .chest: b = g.chest
        case .head: b = g.head
        case .body: b = -1
        }
        let q = b < 0 ? simd_quatf(angle: 0, axis: V3(0, 1, 0)) : g.turn(b), p4 = b < 0 ? V4(r.p, 1) : g.palette[b] * V4(r.p, 1)
        return Put(p: V3(p4.x, p4.y, p4.z), q: q * Limbs.basis(r.f, r.n) * a.ih, e: q.act(simd_normalize(r.e)), g: r.g)
    }
    /// from one place of a hand to another; `way` remembers which way round the hand turned last time
    static func mix(_ a: Put, _ b: Put, _ t: Float, _ way: UnsafeMutablePointer<simd_quatf?>? = nil) -> Put {
        var r = simd_normalize(b.q * a.q.inverse)
        if let l = way?.pointee {
            if simd_dot(l.vector, r.vector) < 0 { r = simd_quatf(vector: -r.vector) }
        } else if r.real < 0 {
            r = simd_quatf(vector: -r.vector)
        }
        way?.pointee = r
        let m = simd_length(r.imag),
            q = m > 1e-5 ? simd_quatf(angle: 2 * atan2(m, r.real) * t, axis: r.imag / m) * a.q : simd_slerp(a.q, b.q, t)
        return Put(p: mix3(a.p, b.p, t), q: q, e: simd_normalize(mix3(a.e, b.e, t) + V3(0, -1e-4, 0)), g: Grip.mix(a.g, b.g, t))
    }
    /// bends shoulder, elbow and wrist; `w` below 1 leaves some of the recording in the upper arm. `way`: how the upper arm got from the recording to the reach last time, so that it does not suddenly take the other way round
    func arm(_ g: Rig, _ k: Int, _ t: Put, _ w: Float, _ way: UnsafeMutablePointer<simd_quatf?>? = nil, least: Float = 0) {
        let a = arms[k]
        var S = g.spot(a.upper)
        if let c = collar(g, k, t, w) {
            g.set(a.clav, c.0 * g.turn(a.clav), g.spot(a.clav))
            S = c.1
        }
        let v = t.p - S, D = clampf(simd_length(v), max(least, abs(a.la - a.lb) + 0.03), (a.la + a.lb) * 0.997), d = simd_normalize(v)
        var e = t.e - d * simd_dot(t.e, d)
        e = simd_length(e) > 1e-3 ? simd_normalize(e) : V3(0, 0, -1)
        let c = clampf((a.la * a.la + D * D - a.lb * a.lb) / (2 * a.la * D), -1, 1)
        var K = S + d * (a.la * c) + e * (a.la * (1 - c * c).squareRoot())
        var u = simd_normalize(K - S), h = simd_normalize(simd_cross(e, d)), qu = Limbs.basis(u, h) * a.iu
        if w < 1 {
            let c0 = g.turn(a.upper)
            var r = simd_normalize(qu * c0.inverse)
            if let l = way?.pointee {
                if simd_dot(l.vector, r.vector) < 0 { r = simd_quatf(vector: -r.vector) }
            } else if r.real < 0 {
                r = simd_quatf(vector: -r.vector)
            }
            way?.pointee = r
            let m = simd_length(r.imag)
            if m > 1e-4 { qu = simd_quatf(angle: 2 * atan2(m, r.real) * w, axis: r.imag / m) * c0 }
            u = qu.act(a.u)
            K = S + u * a.la
            h = qu.act(a.iu.inverse.act(V3(0, 1, 0)))
        }
        let P = S + d * D
        var f = simd_normalize(P - K)
        if least > 0 && w < 1 {
            let b = simd_dot(u, f), low = (least * least - a.la * a.la - a.lb * a.lb) / (2 * a.la * a.lb)
            if b < low {
                let side = f - u * b
                f = u * low + (simd_length(side) < 1e-5 ? simd_cross(h, u) : simd_normalize(side)) * sqrt(1 - low * low)
            }
        }
        var qf = Limbs.basis(f, h) * a.iF
        // the hand turns half in the forearm
        let r = t.q * qf.inverse
        var tw = 2 * atan2(simd_dot(r.imag, f), r.real)
        if tw > .pi { tw -= 2 * .pi }
        if tw < -.pi { tw += 2 * .pi }
        qf = simd_quatf(angle: Limbs.wrung(tw), axis: f) * qf
        g.set(a.upper, qu, S)
        g.set(a.fore, qf, K)
        g.set(a.hand, t.q, K + f * a.lb)
    }
    /// how much of a hand's turn the forearm takes: most of it as far as a forearm goes, then less and less, so that nothing jumps where one way round becomes the other
    static func wrung(_ t: Float) -> Float {
        let a = abs(t), r: Float = a < 1.9 ? a * 0.62 : 1.178 * (0.5 + 0.5 * cos((a - 1.9) / (.pi - 1.9) * .pi))
        return t < 0 ? -r : r
    }
    /// brings a wrist to `at`, `w` of the way; the hand keeps its place on the forearm
    func pull(_ g: Rig, _ k: Int, _ at: V3, _ w: Float, elbow: Float? = nil) {
        let r = arms[k], a = g.spot(r.upper), b = g.spot(r.fore), c = g.spot(r.hand), t = mix3(c, at, w), u = t - a, l = simd_length(u)
        if l < 1e-3 { return }
        let D = clampf(l, abs(r.la - r.lb) + 0.01, (r.la + r.lb) * 0.998), dir = u / l
        func side(_ v: V3) -> V3 {
            let q = v - dir * simd_dot(v, dir), l = simd_length(q)
            return l > 1e-4 ? q / l : V3(0, -1, 0)
        }
        let m = side(mix3(side(b - a), side(V3(r.s * 0.42, -1, -0.40)), elbow ?? w)),
            ca = clampf((r.la * r.la + D * D - r.lb * r.lb) / (2 * r.la * D), -1, 1),
            K = a + dir * (r.la * ca) + m * (r.la * (1 - ca * ca).squareRoot()), end = a + dir * D
        let q1 = simd_quatf(from: simd_normalize(b - a), to: simd_normalize(K - a)), f0 = q1.act(c - b),
            q2 = simd_quatf(from: simd_normalize(f0), to: simd_normalize(end - K)), h = g.turn(r.hand), all = q2 * q1
        g.set(r.upper, q1 * g.turn(r.upper), a)
        g.set(r.fore, all * g.turn(r.fore), K)
        for f in r.fingers { for i in f { g.set(i, all * g.turn(i), end + all.act(g.spot(i) - c)) } }
        g.set(r.hand, all * h, end)
    }
    /// closes the fingers round whatever the hand holds; at w = 0 they keep the recording
    func close(_ g: Rig, _ k: Int, _ q: Grip, _ w: Float) {
        let a = arms[k], R = g.turn(a.hand), x = simd_normalize(simd_cross(a.hf, a.hn)), rad = Float.pi / 180
        func rot(_ d: Float, _ x: V3) -> simd_quatf { simd_quatf(angle: d * rad, axis: x) }
        for n in 0..<5 {
            let f = a.fingers[n], c = n == 0 ? V3(0, 0, 0) : [q.i, q.m, q.r, q.l][n - 1]
            var P = g.at(a.hand, g.pivot[f[0]]), sum: Float = 0
            let side =
                simd_normalize(simd_cross(a.hn, a.hf))
                * simd_sign(simd_dot(simd_cross(a.hn, a.hf), g.pivot[a.fingers[1][0]] - g.pivot[a.fingers[4][0]]))
            for j in 0..<3 {
                sum += c[j]
                var Q: simd_quatf
                if n == 0 {
                    let o = rot(q.t.x, simd_normalize(simd_cross(side, a.hn)))
                    Q = R * o * rot(q.t.y * [0.3, 0.9, 1.6][j], simd_normalize(simd_cross(side, a.hf)))
                } else {
                    Q = R * rot((Float(n) - 2.4) * -2.0, a.hn) * rot(sum, x)
                }
                if w < 1 { Q = simd_slerp(g.turn(f[j]), Q, w) }
                g.set(f[j], Q, P)
                if j < 2 { P += Q.act(g.pivot[f[j + 1]] - g.pivot[f[j]]) }
            }
        }
    }
    /// which way a foot points on the map, whatever its pitch: at a right angle to its own left
    func points(_ g: Rig, _ k: Int) -> Float {
        let s = g.turn(legs[k].foot).act(V3(1, 0, 0))
        return atan2(-s.z, s.x) + legs[k].turn
    }
    /// fingers that are inside a pocket are folded up small: nobody sees them, and they cannot come out through tight cloth
    func tuck(_ g: Rig, _ k: Int, _ w: Float) {
        if w <= 0 { return }
        let a = arms[k], q = g.turn(a.hand), s: Float = 1 - 0.78 * w, P = g.spot(a.hand) + q.act(a.hf) * 0.050 + q.act(a.hn) * 0.006
        var m = simd_float4x4(diagonal: V4(s, s, s, 1))
        m.columns.3 = V4(P * (1 - s), 1)
        for b in a.fingers.joined() {
            g.palette[b] = m * g.palette[b]
            g.globals[b] = m * g.globals[b]
        }
    }
    /// puts an ankle at `p` with the foot turned by `yaw` and the heel lifted by `up`. The knee bends about one axis, so that a thigh does not roll over when the knee comes higher than the hip
    func leg(_ g: Rig, _ k: Int, _ p: V3, yaw: Float, up: Float = 0, knee: Float = 0) {
        let l = legs[k], S = g.spot(l.thigh), v = p - S, D = clampf(simd_length(v), 0.2, (l.a + l.b) * 0.9985), d = simd_normalize(v),
            fwd = V3(sin(yaw + knee), 0, cos(yaw + knee))
        var e = fwd - d * simd_dot(fwd, d)
        e = simd_normalize(e)
        let c = clampf((l.a * l.a + D * D - l.b * l.b) / (2 * l.a * D), -1, 1),
            K = S + d * (l.a * c) + e * (l.a * (1 - c * c).squareRoot()), P = S + d * D
        let lat = simd_cross(V3(0, -1, 0), fwd)
        g.set(l.thigh, Limbs.basis(K - S, simd_cross(lat, K - S)) * l.iu, S)
        g.set(l.calf, Limbs.basis(P - K, simd_cross(lat, P - K)) * l.ic, K)
        let y = simd_quatf(angle: yaw - l.turn, axis: V3(0, 1, 0)), q = simd_quatf(angle: up, axis: V3(cos(yaw), 0, -sin(yaw))) * y
        g.set(l.foot, q, P)
        g.set(
            l.toe, up > 0 ? simd_quatf(angle: up * 0.25, axis: V3(cos(yaw), 0, -sin(yaw))) * y : q,
            P + q.act(g.pivot[l.toe] - g.pivot[l.foot]))
    }
}

extension Rig {
    func spot(_ i: Int) -> V3 {
        let c = globals[i].columns.3
        return V3(c.x, c.y, c.z)
    }
    func at(_ i: Int, _ p: V3) -> V3 {
        let c = palette[i] * V4(p, 1)
        return V3(c.x, c.y, c.z)
    }
    /// where something is that several bones carry together
    func carried(_ k: (UInt32, UInt32)) -> simd_float4x4 {
        var a = simd_float4x4(0)
        for j in 0..<4 {
            let w = Float(k.1 >> (8 * UInt32(j)) & 255) / 255
            if w > 0 { a += w * palette[Int(k.0 >> (8 * UInt32(j)) & 255)] }
        }
        return a * simd_float4x4(diagonal: V4(repeating: 1 / max(a.columns.3.w, 0.01)))
    }
    /// how far a bone is turned from where it rests
    func turn(_ i: Int) -> simd_quatf { simd_normalize(simd_quatf(palette[i])) }
    /// puts a bone's joint at `p`, turned by `q` from where it rests
    func set(_ i: Int, _ q: simd_quatf, _ p: V3) {
        var m = simd_float4x4(q)
        m.columns.3 = V4(p - q.act(pivot[i]), 1)
        palette[i] = m
        globals[i] = m * bind[i]
    }
    /// moves the whole body
    func slide(_ d: V3) {
        let v = V4(d, 0)
        for i in globals.indices {
            globals[i].columns.3 += v
            palette[i].columns.3 += v
        }
    }
}

/// Keeps a person standing: which stance, for how long, how the hands get there and which foot steps when.
final class Stand {
    /// the smallest shifting of weight while nothing happens
    var drift: V3 {
        let t = clock * 0.9 + Float(k)
        return V3(0.0045 * sin(t * 0.83), 0, 0.0035 * sin(t * 0.61 + 1))
    }
    private struct Hand {
        var was: Hold = .free, now: Hold = .free, t: Float = 1, dur: Float = 0.8, prop: Held? = nil, way = V2(0, 0), want = V2(0, 0),
            look: Float = 0, mid: Limbs.Put? = nil, turn: simd_quatf? = nil, twist: simd_quatf? = nil, last: Limbs.Put? = nil,
            au = V3(0, 0, 0), af = V3(0, 0, 0)
    }  // way: how far the elbow swings out and the hand stands off to clear the clothes; look: when that is worked out again
    let who: Persona, out: Outline, limbs: Limbs, manner: Manner
    private var hangs = [Dangle(), Dangle()]
    // loose: how much the arms belong to nobody; push: how the trunk is hurled about
    var loose: Float = 1, run: Float = 0, vigour: Float = 1, push = V3(0, 0, 0)
    // only what somebody really does counts, not what the clothes ruled out
    private(set) var st = Stance(name: "loose") {
        didSet {
            if oldValue.name != st.name {
                Stand.count(oldValue.name, -1)
                Stand.count(st.name, 1)
            }
        }
    }
    private(set) var props: [(Int, Held)] = [], load: Float = 0
    private var r: RNG, left: Float = 0, k = 0, key = "", clock: Float = 0, hands = [Hand(), Hand()], planted = false, hipsAt: Float = 0,
        chestAt: Float = 0, bend = V3(0, 0, 0)
    private(set) var fold: Float = 0
    private(set) var on: Float = 0, still: Float = 0, fresh = true, eyes: V3?
    var pace: Float = 0
    private var size: Float = 1
    private var barred = Set<String>()
    var taken = [false, false], served = false
    var rain: String?
    private var lost = [false, false]
    private static var used: [String: Int] = [:], lately: [String: Float] = [:], lock = NSLock()
    private static func count(_ n: String, _ k: Int) {
        lock.lock()
        used[n, default: 0] += k
        lock.unlock()
    }
    /// tests: everybody takes this stance
    static var only: String? = nil
    init(_ w: Persona, _ o: Outline, _ l: Limbs, _ seed: Int) {
        who = w
        out = o
        limbs = l
        manner = Manner(w, o, Gait.number(w, body: seed))
        r = RNG(UInt64(seed) &* 104729 &+ 17)
        k = r.i(1000)
        Stand.count("loose", 1)
    }
    deinit { Stand.count(st.name, -1) }

    /// what both hands are doing, for tests: from what to what, and how far
    var doing: String { hands.map { String(format: "%@>%@ %.2f", "\($0.was)", "\($0.now)", $0.t) }.joined(separator: ", ") }
    func restart() {
        fresh = true
        planted = false
        if key == "idle" {
            left = 0
            key = ""
        }
    }
    /// the hands let go of everything at once and hang for a while
    func idle(_ t: Float) {
        hands = [Hand(), Hand()]
        st = Stance(name: "loose")
        props = []
        key = "idle"
        left = t
    }
    func reset(player: Bool) {
        // A walker named loose can still have a phone. Only the player's own idle pose survives placement.
        if !player || key != "loose" { idle(0) }
        linked = false
        crook = nil
        lost = [false, false]
        taken = [false, false]
        restart()
    }
    /// the next thing to do while nothing happens; what fewest others are doing comes first
    private func pick(_ g: Rig) -> Stance {
        // what others did a moment ago is not repeated either
        for _ in 0..<6 {
            let s = choose()
            if s.name == "loose" || clears(g, s) {
                Stand.lock.lock()
                for n in Stand.lately.keys { Stand.lately[n]! *= 0.92 }
                Stand.lately[s.name, default: 0] += 1
                Stand.lock.unlock()
                return s
            }
            barred.insert(s.name)
        }
        return Stance(name: "loose")
    }
    /// can both arms get there without going through what this person wears?
    func clears(_ g: Rig, _ s: Stance) -> Bool {
        // the sleeve above a hand in a pocket always lies against the clothes
        let c = cage(g)
        for (i, h) in [s.l, s.r].enumerated() where h != .free && h != .elbow {
            if h.strap && strap(g, i, h) == nil { return false }
            let
                most: Float =
                    h == .jeans ? (s.l == s.r ? 0.032 : 0.040) - out.belly(1) * 0.4 : h == .coat ? 0.045 : h.strap ? 0.008 : 0.022,
                left = limbs.dodge(g, c, i, target(g, i, h), hand: !h.inside, fixed: h.fixed).1
            if left >= most { return false }
        }
        return true
    }
    /// what this person wears, as it is at this moment; `cloth` is what the swinging parts did last
    var limp = false  // somebody else moves the arms
    var cloth: (() -> (p: [V3], cols: Int, loop: Bool)?)? = nil
    private func cage(_ g: Rig) -> Cage {
        if let c = cloth?() { return Cage(g, out, limbs, cloth: c.p, c.cols, loop: c.loop) }
        return Cage(g, out, limbs)
    }
    private func choose() -> Stance {
        Stand.lock.lock()
        defer { Stand.lock.unlock() }
        var best: (Float, Int) = (-1e9, 0)
        for (i, q) in Stance.idle.enumerated() {
            let f = q.fits(who, out)
            if f <= 0 || q.name == st.name || barred.contains(q.name) { continue }
            let v =
                Stand.only == q.name
                ? 1e6 : log(f) + r.r(-0.6, 0.6) - 1.5 * Float(Stand.used[q.name] ?? 0) - 1.2 * (Stand.lately[q.name] ?? 0)
            if v > best.0 { best = (v, i) }
        }
        let q = Stance.idle[best.1]
        var f = Stance.feet[r.i(Stance.feet.count)]
        if who.age > 0.6 { f = Stance.feet[4 + r.i(3)] }
        let across = r.r(-1, 1)
        let wide: Float = (who.female ? 0.86 : 1.10) + max(who.girth, 0) * 0.15
        f.0.x *= wide
        f.1.x *= wide
        f.0.y += r.r(-0.02, 0.02)
        f.1.y += r.r(-0.02, 0.02)
        f.0.z += r.r(-4, 6)
        f.1.z += r.r(-4, 6)
        var l = q.l, h = q.r
        if q.name == "strap" || q.name == "chest strap", out.bag != nil,
            r.chance(q.name == "strap" ? 0.6 : 0.7) || out.strap == 2 && out.arm(0, 0.5) > 0.050
        {
            if out.side > 0 { l = .bag } else { h = .bag }
        }
        if q.name == "strap" || q.name == "chest strap" {
            if out.side > 0 {
                h = r.chance(0.5) && out.pocket > 0 ? (out.pocket == 1 ? .jeans : .coat) : .free
            } else {
                l = r.chance(0.5) && out.pocket > 0 ? (out.pocket == 1 ? .jeans : .coat) : .free
            }
        }
        if q.name == "pocket" || q.name == "coat one", r.chance(0.5) { swap(&l, &h) }
        func usual(_ h: Hold) -> Hold { h == .coat && out.pocket == 1 ? .jeans : h }
        let phone = h == .phone
        return Stance(
            name: q.name, l: usual(l), r: usual(h), fl: f.0, fr: f.1, load: f.2 * r.r(0.75, 1),
            bend: V3(r.r(-0.03, 0.03) + (phone ? 0.05 : 0), across * 0.20, r.r(-0.03, 0.03)), look: phone ? 1 : 0,
            props: phone ? [(1, .phone)] : [])
    }
    /// a hand goes somewhere else; called off on the way, it goes on from where it is (`mid`, seen from the chest)
    private func send(_ i: Int, _ to: Hold, _ dur: Float) {
        var h = hands[i]
        h.dur = dur
        if h.t < 1 && h.was == to && h.mid == nil {
            h.t = 1 - h.t
            h.was = h.now
        } else {
            h.mid = h.last
            h.was = h.now
            h.t = 0
            h.want = V2(0, 0)
            h.look = 0
        }
        h.now = to
        h.turn = nil
        h.twist = nil
        hands[i] = h
    }
    func take(_ s: Stance) {
        st = s
        clock = 0
        for (i, h) in [s.l, s.r].enumerated() where hands[i].now != h { send(i, h, r.r(0.65, 1.0)) }
        props = props.filter { p in s.props.contains { $0 == p } }
    }

    /// chooses what to do; called before the bones are worked out, so that the trunk can bend with it
    func plan(
        _ g: Rig, scene: String?, moving: Bool, busy: Bool, quick: Bool = false, way: Float? = nil, stepping step: Bool = false, _ dt: Float
    ) {
        clock += dt
        let scene = rain ?? scene
        let known = scene.flatMap { Stance.named($0, out, k) }, sits = scene == "sit" && !moving,
            carry = moving && scene.map { Stance.carried.contains($0) } ?? false
        let want =
            busy
            ? ""
            : (sits
                ? "sit"
                : (moving
                    ? (carry ? scene! : "walk")
                    : (known != nil ? scene! : (scene == nil ? "idle" : (scene == "phone" && k % 3 != 0 ? "phone" : "clip")))))
        if want != key {
            key = want
            k += 1
            left = 0
            switch key {
            case "sit":
                take(Stance.seated(Stand.only.flatMap { $0.hasPrefix("sit ") ? Int($0.dropFirst(4)) : nil } ?? k, served))
                left = 1e9
            case "idle":
                if winded > 0.62 && !fresh {
                    take(
                        Stance(
                            name: "winded", l: .knee, r: .knee, fl: V3(0.15, 0.05, 14), fr: V3(-0.15, -0.02, 16), load: 0.15,
                            bend: V3(0.42, 0, 0)))
                    st.hinge = 0.42
                    st.lean = 0.13
                    left = 3.5 + 3 * winded
                } else if player && !fresh {
                    let f = Stance.feet[r.i(4)]
                    take(Stance(name: "loose", fl: f.0, fr: f.1, load: f.2 * r.r(0.7, 1), bend: V3(0, r.r(-0.1, 0.1), 0)))
                    left = r.r(7, 10)
                } else if fresh || planted == false {
                    left = 0
                } else {
                    left = r.r(0.2, 1.2)
                }
            case "walk": take(walks())
            case "phone":
                var s = Stance.named(k % 5 == 0 ? "call" : "text", out, k)!
                s.name = "phone"
                take(s)
            case "clip", "": take(Stance(name: "clip"))
            default:
                if let s = known ?? scene.flatMap({ Stance.named($0, out, k) }) {
                    take(s)
                    left = r.r(14, 30)
                }
            }
        }
        // hands that have to be somewhere at once
        if quick { for i in 0..<2 where hands[i].t < 1 { hands[i].dur = min(hands[i].dur, 0.10) } }
        if key == "idle" {
            left -= dt
            if left <= 0 {
                if st.name == "winded" && winded > 0.3 {
                    take(
                        Stance(
                            name: "getting breath", l: .hip, r: out.bag != nil && out.side < 0 ? .free : .hip, fl: V3(0.12, 0, 16),
                            fr: V3(-0.12, 0.03, 18), load: 0.3, bend: V3(-0.03, 0, 0)))
                    left = r.r(4, 6)
                } else {
                    take(pick(g))
                    left = r.r(6, 15)
                }
            }
        } else if left < 1e8, left > 0 {
            left -= dt
            if left <= 0, let s = scene.flatMap({ Stance.named($0, out, k) }) {
                var q = s
                let f = Stance.feet[r.i(4)]
                if s.lean == 0 {
                    q.fl = f.0
                    q.fr = f.1
                    q.load = f.2
                }
                st = q
                left = r.r(8, 18)
            }
        }
        let stands = !moving && !sits && !busy && key != "clip"
        still = stands ? 1 : 0
        on += ((stands ? 1 : 0) - on) * (fresh ? 1 : 1 - exp(-(stands ? 7 : 12) * dt))
        if on < 0.01 && !stands {
            on = 0
            planted = false
        }
        let k1 = fresh ? 1 : 1 - exp(-3.4 * dt)
        load += ((stands ? st.load * (step ? 0.4 : 1) : 0) - load) * k1
        bend += ((moving || busy ? V3(0, 0, 0) : st.bend) - bend) * k1
        // hips up over the leg that carries, shoulders the other way
        let tilt = (0.155 + 0.012 * sin(clock * 0.6 + Float(k))) * load * on, X = V3(1, 0, 0), Y = V3(0, 1, 0), Z = V3(0, 0, 1)
        func q(_ a: Float, _ x: V3) -> simd_quatf { simd_quatf(angle: a, axis: x) }
        // turning on the spot: the chest goes first, the hips come after, then the feet
        var late: Float = 0, lateC: Float = 0
        if let w = way {
            if fresh {
                hipsAt = w
                chestAt = w
            } else if moving {
                hipsAt += wrapPi(w - hipsAt) * (1 - exp(-16 * dt))
                chestAt += wrapPi(w - chestAt) * (1 - exp(-24 * dt))
            } else {
                hipsAt += wrapPi(w - hipsAt) * (1 - exp(-5 * dt))
                chestAt += wrapPi(w - chestAt) * (1 - exp(-10 * dt))
            }
            late = clampf(wrapPi(hipsAt - w), -1.0, 1.0) * on
            lateC = clampf(wrapPi(chestAt - w), -1.0, 1.0) * on - late
        }
        fold += (st.hinge * on - fold) * k1
        if fold < 0.003 { fold = 0 }
        g.extra[0] = on > 0 || fold > 0 ? q(tilt, Z) * q(-0.07 * load * on + late, Y) * q(fold, X) : nil
        func more(_ i: Int, _ e: simd_quatf) { g.extra[i] = e * (g.extra[i] ?? q(0, Y)) }
        more(3, q(-tilt * 1.15, Z) * q(0.05 * load * on + bend.y * 0.5 + lateC * 0.5, Y) * q(bend.x * 0.55, X) * q(-bend.z * 0.5, Z))
        more(4, q(-tilt * 0.45, Z) * q(bend.y * 0.5 + lateC * 0.5, Y) * q(bend.x * 0.45, X) * q(-bend.z * 0.5, Z))
        more(5, q(tilt * 0.55, Z) * q(-bend.x * 0.35, X))
    }
    /// the recorded walk that goes with what the hands do at the moment, if there is one
    var grip: String? {
        if player || key != "walk" { return nil }
        switch (hands[0].now, hands[1].now) {
        case (.jeans, .jeans), (.coat, .coat), (.jeans, .coat), (.coat, .jeans): return "HandsInPockets_walk"
        case (.back, _), (_, .back), (.backOver, _), (_, .backOver): return "ArmsBehindBack_walk"
        case (.crossUnder, .crossOver), (.crossOver, .crossUnder): return "ArmsFolded_walk"
        case (.call, _): return "OnPhoneLeft_walk"
        case (_, .call): return "OnPhoneRight_walk"
        default: return nil
        }
    }
    /// is this the one the player moves? She keeps her hands free
    var player = false, winded: Float = 0
    /// what the hands do on the way: what they did already, or one of the things people do when they walk
    /// how much of a person's own bearing there is room for: with both arms before the body the shoulders are already where they go
    private(set) var poise: Float = 1
    private func settlePoise(_ dt: Float) {
        let shut: Set<String> = ["arms crossed", "elbow", "hands in front", "typing"]
        let to: Float = shut.contains(st.name) && hands[0].now != .free ? 0.45 : 1
        poise += (to - poise) * (1 - exp(-3 * dt))
    }
    /// the arm of whoever walks beside them: elbow and forearm in their own space
    private(set) var crook: (V3, V3)? = nil
    private var linked = false
    /// takes the arm of somebody (`at` their elbow and forearm) with hand `i`, or lets go of it; true while the hand is there
    @discardableResult func hook(_ i: Int, _ at: (V3, V3)?) -> Bool {
        let ok = at.map { simd_length($0.0 - V3(0, $0.0.y, 0)) < 0.62 } ?? false
        if ok, key == "walk", !taken[i], !st.sits {
            crook = at
            if hands[i].now != .hook {
                if hands[i].t < 1 || hands[i].now == .phone { return false }
                send(i, .hook, 0.8)
            }
            linked = true
        } else if linked {
            linked = false
            for j in 0..<2 where hands[j].now == .hook {
                send(j, key == "walk" ? .free : (j == 0 ? st.l : st.r) == .hook ? .free : (j == 0 ? st.l : st.r), 0.7)
            }
        } else if let a = at {
            crook = a
        }
        return linked
    }
    /// offers the crook of arm `i`: that hand goes into a pocket, or before the belly
    func offer(_ i: Int) {
        if key == "walk", !taken[i], hands[i].t >= 1, out.pocket > 0, hands[i].now != .coat, hands[i].now != .jeans, hands[i].now != .bag {
            props.removeAll { $0.0 == i }
            st.props.removeAll { $0.0 == i }
            st.look = 0
            send(i, out.pocket == 1 ? .jeans : .coat, 0.9)
        }
    }
    func bent(_ i: Int) -> Bool { (hands[i].now == .coat || hands[i].now == .jeans) && hands[i].t > 0.8 }
    private func walks() -> Stance {
        var s = Stance(name: st.name)
        s.l = keep(hands[0].now, 0)
        s.r = keep(hands[1].now, 1)
        if player || pace > 2.0 || s.l != .free || s.r != .free { return s }
        let old = who.age, cold = Motion.rain > 0.3 && !who.outfit.contains { $0.kind == .hood },
            pocket: Hold = out.pocket == 1 ? .jeans : .coat, can: Float = out.pocket > 0 ? 1 : 0, left = out.side > 0
        var l: [(Float, Hold, Hold, String)] = [
            (2.6, .free, .free, ""), (can * (w0 ? 0.35 : 0.75) + (cold ? can * 2 : 0), pocket, pocket, ""), (can * 0.35, pocket, .free, ""),
            (can * 0.35, .free, pocket, "")
        ]
        if out.strap == 1 || out.strap == 2 {
            let b: Hold = out.bag != nil ? .bag : .strapTop
            l[0].0 = 0.9
            l += [(1.3, left ? b : .free, left ? .free : b, ""), (0.8, left ? .strapTop : .free, left ? .free : .strapTop, "")]
        }
        if out.strap == 3 { l += [(0.8, .strapPack, .strapPack, ""), (0.5, .strapPack, .free, "")] }
        if out.strap != 3 { l.append((max(old - 0.45, 0) * 4, .back, .backOver, "")) }
        if old < 0.7 && !cold { l += [(0.45, .free, .phone, "phone"), (can * 0.25, pocket, .phone, "phone")] }
        if cold { l.append((0.7, .crossUnder, .crossOver, "")) }
        var x = r.f() * l.reduce(0) { $0 + $1.0 }
        for q in l {
            x -= q.0
            if x <= 0 {
                s.l = q.1
                s.r = q.2
                if q.3 == "phone" {
                    s.props = [(1, .phone)]
                    s.look = 1
                }
                break
            }
        }
        return s
    }
    private var w0: Bool { who.female }
    /// what the hands go on doing when somebody walks off; who hurries needs both arms
    private func keep(_ h: Hold, _ i: Int) -> Hold {
        if pace > 2.0 { return .free }
        switch h {
        case .jeans, .coat: return k % 3 == 0 ? .free : h
        case .strapTop, .strapChest, .strapPack: return k % 2 == 0 ? h : .free
        case .bag: return h
        default: return .free
        }
    }

    /// hands where they belong; called after the bones are worked out
    func settle(_ g: Rig, at base: Node?, scale S: Float, _ dt: Float) {
        size = S
        settlePoise(fresh ? 9 : dt)
        if on > 0 { planted = true }
        // hands, and arms that stay outside the clothes. Where a hand really is on the chest is kept from picture to picture (`last`): the next movement starts from there, whatever became of the strap or the pocket it was at
        let cage = cage(g)
        for i in 0..<2 {
            // Keep the grip even beyond the distance where the precise reach is solved.
            if taken[i] && !(i == 1 && rain != nil) {
                hands[i] = Hand()
                lost[i] = true
                props.removeAll { $0.0 == i }
                continue
            } else if lost[i] {
                lost[i] = false
                hands[i].now = i == 0 ? st.l : st.r
                hands[i].t = 0
                hands[i].dur = 0.8
            }
            if hands[i].now.strap && strap(g, i, hands[i].now) == nil { take(Stance(name: "loose")) }
            if pace > 2.0 && key == "walk" && hands[i].now != .free {
                send(i, .free, 0.45)
                st.props = []
                st.look = 0
                props = []
            }
            hands[i].t = min(1, hands[i].t + dt / hands[i].dur)
            if fresh { hands[i].t = 1 }
            let h = hands[i]
            if h.now == .free || (h.was == .free && h.t < 1) {
                if !limp {
                    limbs.hang(
                        g, i, &hangs[i], manner, loose * (key == "clip" ? 0.25 : 1), moving: key == "walk", run: run, speed: pace,
                        push: push, side: 0, clock: clock + Float(k), vigour: vigour, fresh ? 1 : dt)
                }
                var x = hands[i].au, y = hands[i].af
                if limp {
                    x = .zero
                    y = .zero
                } else {
                    limbs.aside(g, cage, i, &x, &y, fresh ? 1 : dt)
                }
                hands[i].au = x
                hands[i].af = y
            } else {
                hands[i].au = .zero
                hands[i].af = .zero
                hangs[i].fresh = true
            }
            if h.t >= 1 {
                hands[i].mid = nil
                if h.now == .free { hands[i].last = nil }
            }
            let held = h.was != .free || h.mid != nil
            if h.now == .free && h.t >= 1 {
                hands[i].way *= exp(-6 * dt)
                hands[i].look = 0
                limbs.close(
                    g, i, Grip.mix(manner.grip, .half, max(0.22, run * (0.35 + 0.65 * smooth(3.5, 6.5, pace)))), key == "clip" ? 0.6 : 0.92)
                if key != "clip" { limbs.ease(g, cage, i, 1) }
                continue
            }
            // on a chair the elbow does not go up to the shoulder for a fold in the sleeve; and nobody holds a strap or the other elbow or crosses the arms who would have to push the arm through the chest for it
            hands[i].look -= dt
            if hands[i].look <= 0 || fresh {
                hands[i].look = 0.4
                let k = h.now == .free ? h.was : h.now, t = target(g, i, k),
                    j = limbs.joints(g, i, off(limbs.turned(g, i, t, h.want.x), cage, h.want.y))
                if limbs.deep(cage, i, j.S, j.K, j.W, t.q, hand: !k.inside) > 0.003 || j.K.y > j.S.y - 0.12 && k != .free
                    || (h.want != V2(0, 0) && h.t < 0.5)
                {
                    let best = limbs.dodge(g, cage, i, t, hand: !k.inside, fixed: k.fixed)
                    if best.1 >= (h.now.strap ? 0.022 : [.elbow, .crossUnder, .crossOver].contains(h.now) ? 0.045 : 9) {
                        take(Stance(name: "loose"))
                    }
                    var v = best.0
                    if st.sits { v.x = clampf(v.x, -0.8, 0.8) }
                    hands[i].want = v
                }
            }
            hands[i].way += (hands[i].want - hands[i].way) * (fresh ? 1 : 1 - exp(-7 * dt))
            let sw = hands[i].way
            func there(_ g: Rig, _ i: Int, _ h: Hold) -> Limbs.Put {
                off(limbs.turned(g, i, self.target(g, i, h), sw.x), cage, h.strap ? 0 : sw.y)
            }
            func before() -> Limbs.Put {
                if let m = h.mid {
                    let c = g.turn(g.chest)
                    return Limbs.Put(p: g.spot(g.chest) + c.act(m.p), q: c * m.q, e: c.act(m.e), g: m.g)
                }
                return there(g, i, h.was)
            }
            var shown = Grip.loose
            let u = h.t * h.t * (3 - 2 * h.t), least = h.now.strap || h.t < 1 && h.was.strap ? limbs.folded(out, i) : 0
            if h.now != .free && held || h.t >= 1 {
                var p = there(g, i, h.now)
                if h.t < 1 {
                    var way = hands[i].twist
                    p = Limbs.mix(before(), p, u, &way)
                    hands[i].twist = way
                    p.p += g.turn(g.chest).act(V3(limbs.arms[i].s * 0.05, 0, 0.07)) * sin(h.t * .pi)
                }
                limbs.arm(g, i, p, 1, least: least)
                shown = p.g
                limbs.close(g, i, p.g, 1)
            } else {
                let c = limbs.now(g, i), into = h.now != .free, o = into ? there(g, i, h.now) : before(), w = into ? u : 1 - u
                var turn = hands[i].twist, p = into ? Limbs.mix(c, o, w, &turn) : Limbs.mix(o, c, 1 - w, &turn)
                hands[i].twist = turn
                p.e = simd_normalize(p.e + g.turn(g.chest).act(V3(limbs.arms[i].s * 0.45, -0.1, -0.6)) * (3.2 * w * (1 - w)))
                p.p += g.turn(g.chest).act(V3(limbs.arms[i].s * 0.04, 0, 0.06)) * sin(h.t * .pi)
                var way = hands[i].turn
                limbs.arm(g, i, p, w, &way, least: least)
                hands[i].turn = way
                shown = Grip.mix(manner.grip, p.g, w)
                limbs.close(g, i, shown, 0.92)
            }
            if !h.now.inside && !h.was.inside { limbs.ease(g, cage, i, 1) }  // no finger goes through the cloth it lies on
            func pocket(_ h: Hold) -> Bool { h == .jeans || h == .coat }
            if pocket(h.now) && out.pockets[i] != nil {
                limbs.tuck(g, i, smooth(0.78, 1, h.t))
            } else if pocket(h.was) && out.pockets[i] != nil {
                limbs.tuck(g, i, 1 - smooth(0, 0.22, h.t))
            }
            do {
                let c = g.turn(g.chest).inverse
                var m = limbs.now(g, i, exact: true)
                m.p = c.act(m.p - g.spot(g.chest))
                m.q = c * m.q
                m.e = c.act(m.e)
                m.g = shown
                hands[i].last = m
            }
            if h.t > 0.45 { for p in st.props where p.0 == i && !props.contains(where: { $0 == p }) { props.append(p) } }
        }
        eyes = nil
        if st.look == 1 || st.look == 2, !taken[st.look == 1 ? 1 : 0], still > 0 || st.sits || key == "walk",
            clock.truncatingRemainder(dividingBy: 13) > 2.2
        {
            eyes = palm(g, st.look == 1 ? 1 : 0)
        } else if st.look == 3, still > 0 {
            let t = clock * 0.35
            eyes = V3(0.9 * sin(t * 1.1 + Float(k)), 1.10 + 0.25 * sin(t * 1.7), 1.7)
        }
        fresh = false
    }
    private func off(_ p: Limbs.Put, _ c: Cage, _ d: Float) -> Limbs.Put {
        if d < 1e-4 { return p }
        var q = p
        q.p += c.way(p.p) * d
        return q
    }
    func palm(_ g: Rig, _ i: Int) -> V3 {
        let a = limbs.arms[i], q = g.turn(a.hand)
        return g.spot(a.hand) + q.act(a.hf) * (a.wide * 0.95) + q.act(a.hn) * 0.022
    }
    /// axes for what is held: x away from the palm, y towards the thumb, z along the fingers
    func grasp(_ g: Rig, _ i: Int) -> (V3, simd_quatf) {
        let a = limbs.arms[i], q = g.turn(a.hand), z = a.hf, x = simd_normalize(a.hn - z * simd_dot(a.hn, z))
        return (palm(g, i), simd_normalize(q * simd_quatf(simd_float3x3(x, simd_cross(z, x), z))))
    }

    /// rises and falls once in a while: a sip, a bite, a pull
    private func beat(_ every: Float, _ hold: Float) -> Float {
        let e = every * (0.8 + 0.4 * Float(k % 7) / 6),
            t = (clock + Float(k % 11) * 0.7).truncatingRemainder(dividingBy: e) - (e - hold - 1.6)
        return t < 0 ? 0 : smooth(0, 0.8, t) * (1 - smooth(0.8 + hold, 1.6 + hold, t))
    }
    // Keep the same grip as the shoulders move. Only search the seam again if the wrist can no longer reach it.
    private var grips = [Reach?](repeating: nil, count: 2)
    private func strap(_ g: Rig, _ i: Int, _ h: Hold) -> Limbs.Put? {
        let a = limbs.arms[i], s = a.s, n = out.neck, least = limbs.folded(out, i)
        func fits(_ r: Reach, _ margin: Float) -> Limbs.Put? {
            let t = limbs.place(g, i, r), S = limbs.collar(g, i, t, 1)?.1 ?? g.spot(a.upper), d = simd_distance(S, t.p)
            return d >= least + margin && d <= (a.la + a.lb) * 0.997 ? t : nil
        }
        if let r = grips[i], let t = fits(r, 0) { return t }
        grips[i] = out.strap(
            h == .strapPack ? i : 0,
            { p in
                h == .strapChest ? simd_distance(V2(p.x, p.y), V2(s * 0.075, n - 0.285)) : abs(p.y - n + (h == .strapTop ? 0.215 : 0.235))
            }
        ) { p, normal, up in
            var x = simd_normalize(simd_cross(up, normal))
            if x.x * s > 0 { x = -x }
            let f = simd_normalize(x + up * 0.55 - normal * 0.10),
                r = Reach(p: p - f * (a.wide * 0.93) + normal * 0.029, f: f, n: -normal, e: V3(s * 0.62, -0.80, -0.12), g: Grip.rod)
            return fits(r, 0.008) == nil ? nil : r
        }
        return grips[i].map { limbs.place(g, i, $0) }
    }
    private func target(_ g: Rig, _ i: Int, _ h: Hold) -> Limbs.Put {
        func at(_ r: Reach) -> Limbs.Put { limbs.place(g, i, r) }
        let s = limbs.arms[i].s, o = out, K = limbs.reach / 0.5, hip = o.hip, n = o.neck
        func mouth(_ y: Float, _ f: V3, _ nn: V3, _ gr: Grip) -> Reach {
            Reach(p: g.pivot[g.head] + V3(s * 0.075, 0.045 + y, 0.155), f: f, n: nn, e: V3(s * 0.55, -0.8, 0.1), on: .head, g: gr)
        }
        switch h {
        case .free: return limbs.now(g, i)
        case .jeans, .coat:
            guard let q = o.pockets[i] else { return limbs.now(g, i) }  // the wrist at the opening, the hand down inside
            let deep: Float = o.pocket == 1 ? 0.30 : 0.50, f = simd_normalize(q.to - q.n * deep), m = g.carried(q.sk),
                Q = simd_normalize(simd_quatf(m)), w = q.p + f * 0.026 - q.n * (o.pocket == 1 ? 0.026 : 0.012), P = m * V4(w, 1)
            return Limbs.Put(
                p: V3(P.x, P.y, P.z), q: Q * Limbs.basis(f, -q.n + V3(-s * 0.25, 0, 0)) * limbs.arms[i].ih,
                e: g.turn(1).act(simd_normalize(V3(s * 0.75, 0.05, -0.70))), g: h == .jeans ? Grip.flat : Grip.rest)
        case .crossUnder:
            return at(
                Reach(
                    p: o.front(-s * 0.045 * K, n - 0.290 * K, 0.045 + o.belly(K)), f: V3(-s * 0.94, 0.20, -0.16),
                    n: V3(-s * 0.12, -0.15, -1), e: V3(s * 0.62, -0.75, 0.05), g: Grip.rest))
        case .crossOver:
            return at(
                Reach(
                    p: o.front(
                        -s * 0.040 * K, n - 0.262 * K, 0.098 + o.belly(K) * 0.8 + clampf((o.arm(1 - i, 0.55) - 0.050) * 1.6, 0, 0.035)),
                    f: V3(-s * 0.92, 0.26, -0.30), n: V3(-s * 0.25, 0.05, -1), e: V3(s * 0.66, -0.75, 0.10), g: Grip.rest))
        case .strapTop, .strapChest, .strapPack: return strap(g, i, h) ?? limbs.now(g, i)
        case .phone:
            let j: Float = 0.004 * sin(clock * 2.1)
            return at(
                Reach(
                    p: o.front(s * 0.055, n - 0.285 * K, 0.185 * K) + V3(0, j, 0), f: V3(-s * 0.34, 0.66, 0.44),
                    n: V3(-s * 0.12, 0.42, -0.88), e: V3(s * 0.55, -0.85, -0.1), g: Grip.phone))
        case .typing:
            let j: Float = 0.006 * max(0, sin(clock * 9.3)) * (sin(clock * 0.8) > -0.4 ? 1 : 0)
            return at(
                Reach(
                    p: o.front(s * 0.062, n - 0.290 * K, 0.170 * K) + V3(0, j, 0), f: V3(-s * 0.42, 0.62, 0.48),
                    n: V3(-s * 0.62, 0.30, -0.60), e: V3(s * 0.55, -0.85, -0.1), g: Grip.phone))
        case .call:
            return at(
                Reach(
                    p: g.pivot[g.head] + V3(s * 0.108, -0.035, 0.085), f: V3(-s * 0.02, 0.86, -0.42), n: V3(-s * 0.92, 0.10, -0.30),
                    e: V3(s * 0.62, -0.75, 0.25), on: .head, g: Grip.phone))
        case .front:
            return at(
                Reach(
                    p: o.front(s * 0.072, hip + 0.015, 0.052), f: V3(-s * 0.55, -0.80, 0.02), n: V3(-s * 0.10, 0.05, -1),
                    e: V3(s * 0.85, -0.1, -0.5), on: .hips, g: Grip.rest))
        case .frontOver:
            return at(
                Reach(
                    p: o.front(s * 0.082, hip + 0.022, 0.078), f: V3(-s * 0.72, -0.66, -0.02), n: V3(-s * 0.10, 0.02, -1),
                    e: V3(s * 0.85, -0.1, -0.5), on: .hips, g: Grip.half))
        case .back:
            return at(
                Reach(
                    p: o.front(s * 0.070, hip + 0.060, 0.022, back: true), f: V3(-s * 0.80, -0.58, -0.08), n: V3(0, 0.1, -1),
                    e: V3(s * 0.75, 0.1, -0.60), on: .hips, g: Grip.half))
        case .backOver:
            return at(
                Reach(
                    p: o.front(s * 0.085, hip + 0.070, 0.050, back: true), f: V3(-s * 0.90, -0.42, -0.04), n: V3(0, 0.05, 1),
                    e: V3(s * 0.75, 0.1, -0.60), on: .hips, g: Grip.half))
        case .hook:
            guard let a = crook else { return limbs.now(g, i) }  // through the crook of somebody else's arm, the hand on the forearm
            let d = simd_normalize(a.1), up = simd_normalize(V3(0, 1, 0.55) - d * simd_dot(V3(0, 1, 0.55), d)),
                f = simd_normalize(simd_cross(up, d) * (simd_cross(up, d).x * s > 0 ? 0.72 : -0.72) + d * 0.62),
                c = a.0 + d * 0.075 + up * 0.058
            return Limbs.Put(
                p: c - f * (limbs.arms[i].wide * 0.62), q: Limbs.basis(f, -up) * limbs.arms[i].ih,
                e: simd_normalize(V3(s * 0.45, -0.75, -0.55)), g: Grip.half)
        case .knee:
            // leaning on both thighs, out of breath
            let l = limbs.legs[i], A = g.spot(l.thigh), B = g.spot(l.calf), d = simd_normalize(B - A),
                up = simd_normalize(V3(s * 0.12, 0.25, 1) - d * simd_dot(V3(s * 0.12, 0.25, 1), d)),
                c = A + (B - A) * 0.74 + up * (o.thigh * 0.60 + 0.012), f = simd_normalize(d * 0.75 + V3(-s * 0.55, 0, 0.15))
            return Limbs.Put(
                p: c - f * (limbs.arms[i].wide * 0.55), q: Limbs.basis(f, -up) * limbs.arms[i].ih,
                e: g.turn(g.chest).act(simd_normalize(V3(s * 0.85, 0.15, -0.45))), g: Grip.rest)
        case .bag:
            guard let b = o.bag else { return limbs.now(g, i) }  // the hand lies on the front edge of the bag and holds it to the body
            let away = b.q.act(V3(0, 0, 1)), ahead = b.q.act(V3(1, 0, 0)), z = ahead.z < 0 ? -ahead : ahead,
                at0 = b.c + z * (b.half.x * 0.62) + V3(0, b.half.y * 0.55, 0) + away * (b.half.z * 0.75 + 0.012),
                f = simd_normalize(V3(0, -0.72, 0) - z * 0.45 + away * 0.10)
            return at(Reach(p: at0 - f * 0.055 + away * 0.012, f: f, n: -away, e: V3(s * 0.55, 0.05, -0.85), on: .hips, g: Grip.half))
        case .hip:
            let w = o.round(hip + 0.120, s * 1.86, 0.037), t = o.round(hip + 0.078, s * 1.12, 0.040)
            return at(
                Reach(
                    p: w, f: simd_normalize(t - w), n: o.into(hip + 0.095, s * 1.50), e: V3(s * 0.92, 0.0, -0.38), on: .hips, g: Grip.waist)
            )
        case .elbow:  // round the other forearm, wherever that is now
            let b = limbs.arms[1 - i], A = g.spot(b.fore), B = g.spot(b.hand), c = A + (B - A) * 0.42,
                R = o.arm(1 - i, (b.la + b.lb * 0.42) / limbs.reach), Q = g.turn(g.chest),
                out = Q.act(simd_normalize(V3(-s * 0.15, 0.25, 1))), f = simd_normalize(Q.act(V3(-s * 0.90, 0.30, -0.30))),
                a = limbs.arms[i]
            return Limbs.Put(
                p: c + out * (R + 0.018) - f * (a.wide * 0.90), q: Limbs.basis(f, -out) * a.ih,
                e: Q.act(simd_normalize(V3(s * 0.75, -0.62, -0.10))), g: Grip.half)
        case .chin:
            return at(
                Reach(
                    p: g.pivot[g.head] + V3(s * 0.050, -0.085, 0.120), f: V3(-s * 0.36, 0.86, -0.10), n: V3(-s * 0.30, 0.15, -0.95),
                    e: V3(s * 0.35, -0.9, 0.2), on: .head, g: Grip.half))
        case .watch:
            return at(
                Reach(
                    p: o.front(s * 0.030, n - 0.215 * K, 0.215 * K), f: V3(-s * 0.93, 0.10, 0.10), n: V3(-s * 0.05, -0.70, 0.72),
                    e: V3(s * 0.78, -0.55, -0.05), g: Grip.half))
        case .collar:
            let j: Float = 0.010 * sin(clock * 3.1) * max(0, sin(clock * 0.9))
            return at(
                Reach(
                    p: o.front(s * 0.082, n - 0.135, 0.055) + V3(0, j, 0), f: V3(-s * 0.45, 0.82, -0.30), n: V3(-s * 0.35, -0.1, -0.95),
                    e: V3(s * 0.58, -0.80, 0.0), g: Grip.half))
        case .drink:
            let u = beat(9, 1.0),
                a = at(
                    Reach(
                        p: o.front(s * 0.115, n - 0.290 * K, 0.165 * K), f: V3(-s * 0.72, 0.10, 0.62), n: V3(-s * 0.66, -0.02, -0.75),
                        e: V3(s * 0.55, -0.85, -0.2), g: Grip.mug))
            return u <= 0 ? a : Limbs.mix(a, at(mouth(-0.045, V3(-s * 0.80, 0.30, 0.20), V3(-s * 0.18, -0.34, -0.92), Grip.mug)), u)
        case .eat:
            let u = beat(6, 0.7),
                a = at(
                    Reach(
                        p: o.front(s * 0.10, n - 0.270 * K, 0.150 * K), f: V3(-s * 0.60, 0.42, 0.50), n: V3(-s * 0.62, -0.05, -0.75),
                        e: V3(s * 0.55, -0.85, -0.2), g: Grip.rod))
            return u <= 0 ? a : Limbs.mix(a, at(mouth(-0.055, V3(-s * 0.66, 0.60, -0.10), V3(-s * 0.35, -0.10, -0.92), Grip.rod)), u)
        case .smoke:
            let u = beat(8, 0.9),
                a = at(
                    Reach(
                        p: o.round(hip + 0.075, s * 1.15, 0.090), f: V3(s * 0.10, -0.55, 0.80), n: V3(-s * 0.94, -0.10, 0.05),
                        e: V3(s * 0.40, -0.2, -0.90), on: .hips, g: Grip.smoke))
            return u <= 0 ? a : Limbs.mix(a, at(mouth(-0.050, V3(-s * 0.55, 0.80, 0.05), V3(-s * 0.55, 0.05, -0.80), Grip.smoke)), u)
        case .tray:
            return at(
                Reach(
                    p: V3(s * 0.245 * K, n - 0.035, 0.150 * K), f: V3(s * 0.42, 0.10, 0.88), n: V3(0, 0.99, -0.06),
                    e: V3(s * 0.35, -0.92, -0.2), g: Grip.tray))
        case .parcel:
            return at(
                Reach(
                    p: o.front(s * 0.165, n - 0.405 * K, 0.150), f: V3(-s * 0.35, -0.16, 0.92), n: V3(-s * 0.80, 0.58, 0.10),
                    e: V3(s * 0.55, -0.6, -0.6), g: Grip.half))
        case .umbrella:
            return at(
                Reach(
                    p: o.front(s * 0.098, n - 0.205 * K, 0.130), f: V3(-s * 0.80, 0.18, 0.40), n: V3(-s * 0.42, 0.05, -0.88),
                    e: V3(s * 0.50, -0.85, -0.2), g: Grip.rod))
        case .pram:
            return at(
                Reach(
                    p: V3(s * 0.170, hip + 0.085, 0.330), f: V3(-s * 0.10, -0.15, 0.95), n: V3(0, -0.96, -0.20),
                    e: V3(s * 0.55, -0.7, -0.5), on: .hips, g: Grip.rod))
        case .wall:
            return at(
                Reach(
                    p: o.round(hip + 0.02, s * 2.35, 0.030), f: V3(s * 0.20, -0.94, -0.1), n: V3(0, 0, -1), e: V3(s * 0.8, 0, -0.5),
                    on: .hips, g: Grip.flat))
        case .sill:
            return at(
                Reach(
                    p: V3(s * 0.12, hip + 0.10, 0.28), f: V3(-s * 0.7, -0.1, 0.5), n: V3(0, -1, 0), e: V3(s * 0.8, -0.3, -0.3), on: .hips,
                    g: Grip.flat))
        case .point:
            let u = 0.5 + 0.5 * sin(clock * 1.1 + 1.2),
                a = at(
                    Reach(
                        p: V3(s * 0.20 * K, n - 0.10, 0.36 * K), f: V3(s * 0.32, 0.16, 0.92), n: V3(-s * 0.55, -0.75, 0.1),
                        e: V3(s * 0.55, -0.8, 0), g: Grip.point))
            return Limbs.mix(
                a,
                at(
                    Reach(
                        p: V3(s * 0.20 * K, n - 0.22, 0.25 * K), f: V3(s * 0.30, 0.10, 0.92), n: V3(-s * 0.45, -0.85, 0.1),
                        e: V3(s * 0.55, -0.8, -0.1), g: Grip.point)), u * 0.8)
        case .palm:
            let u = 0.5 + 0.5 * sin(clock * 1.9 + Float(i))
            return at(
                Reach(
                    p: V3(s * (0.17 + 0.05 * u) * K, n - (0.30 - 0.05 * u) * K, 0.23 * K), f: V3(-s * 0.10, 0.12, 0.98),
                    n: V3(-s * 0.25, 0.94, 0.1), e: V3(s * 0.55, -0.8, -0.3), g: Grip.loose))
        // at a table 0.72 m high, the edge about 0.28 m in front
        // the cup stands 5 cm to the right of the middle and 44 cm ahead: the right hand lies along the edge in front of its saucer, the left one beside it
        case .lapTable:
            return at(
                Reach(
                    p: s > 0 ? V3(0.165, (0.737 + 0.030) / size, 0.345) : V3(-0.170, (0.737 + 0.030) / size, 0.322),
                    f: s > 0 ? V3(-0.42, -0.05, 0.78) : V3(0.90, -0.05, 0.08), n: V3(0, -0.99, 0.02), e: V3(s * 0.75, -0.55, -0.25),
                    on: .body, g: Grip.rest))
        case .lapFold:
            // forearms on the table, one over the other
            return at(
                Reach(
                    p: V3(s * 0.030, (0.737 + (s > 0 ? 0.034 : 0.072)) / size, s > 0 ? 0.312 : 0.292), f: V3(-s * 0.98, 0.02, 0.04),
                    n: V3(0, -0.99, 0.02), e: V3(s * 0.85, -0.42, -0.25), on: .body, g: Grip.rest))
        case .lapCup:
            let u = beat(11, 0.9),
                a = at(
                    Reach(
                        p: V3(s * 0.130, (0.737 + 0.063) / size, 0.385), f: V3(-s * 0.62, -0.12, 0.70), n: V3(-s * 0.70, -0.20, -0.55),
                        e: V3(s * 0.70, -0.60, -0.2), on: .body, g: Grip.cup))
            return u <= 0 ? a : Limbs.mix(a, at(mouth(-0.052, V3(-s * 0.76, 0.34, 0.10), V3(-s * 0.40, -0.20, -0.86), Grip.cup)), u)
        case .lapPhone:
            return at(
                Reach(
                    p: V3(s * 0.080, 0.830, 0.330), f: V3(-s * 0.30, 0.55, 0.62), n: V3(-s * 0.10, 0.60, -0.78),
                    e: V3(s * 0.70, -0.65, -0.1), on: .body, g: Grip.phone))
        case .lapChin:
            return at(
                Reach(
                    p: g.pivot[g.head] + V3(s * 0.055, -0.095, 0.105), f: V3(-s * 0.20, 0.95, -0.05), n: V3(-s * 0.55, 0.20, -0.80),
                    e: V3(s * 0.30, -0.9, 0.35), on: .head, g: Grip.half))
        case .lapThigh:
            return at(
                Reach(
                    p: V3(s * 0.130, 0.700, 0.200), f: V3(-s * 0.36, -0.22, 0.90), n: V3(-s * 0.10, -0.97, -0.05),
                    e: V3(s * 0.65, -0.2, -0.7), on: .body, g: Grip.rest))
        case .lapBack:
            return at(
                Reach(
                    p: V3(s * 0.300, 0.840, -0.235), f: V3(s * 0.25, -0.86, -0.12), n: V3(-s * 0.90, -0.20, 0.2),
                    e: V3(s * 0.85, 0.1, -0.35), on: .body, g: Grip.loose))
        case .lapTalk:
            let u = 0.5 + 0.5 * sin(clock * 1.7), v = 0.5 + 0.5 * sin(clock * 0.61 + 2)
            return at(
                Reach(
                    p: V3(s * (0.160 + 0.06 * v), 0.830 + 0.085 * u * v, 0.330 + 0.03 * u),
                    f: V3(-s * (0.35 - 0.5 * v), 0.15 + 0.25 * u, 0.86), n: V3(-s * 0.60, 0.55 * v - 0.2, -0.25),
                    e: V3(s * 0.65, -0.7, -0.2), on: .body, g: Grip.loose))
        }
    }
}

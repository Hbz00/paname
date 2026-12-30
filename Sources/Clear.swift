import simd
import Foundation

/// Where a hand goes into a garment: the middle of the opening, the way out of the cloth, the way the hand slides in, and the bones that carry the place. Everything in the resting body's own space.
struct Pocket { var p: V3, n: V3, to: V3, sk: (UInt32, UInt32) }

/// What the making of clothes tells the hands: where the pockets open and where a strap runs. Written once, while a person is made.
final class Sewn {
    var pockets: [Pocket?] = [nil, nil], straps: [[(p: V3, n: V3)]] = [], bag: (c: V3, half: V3, q: simd_quatf, chest: Bool)?
}

extension Wardrobe {
    /// the opening of both pockets on the grid of a garment, the left one first, exactly where it is drawn; empty where nothing is sewn on. `pouch`: a hooded jumper has one in front, open on both sides
    static func openings(_ g: Garment, _ hip: Float, pouch: Bool) -> [[(Float, Float)]] {
        let E = Float(g.cols), R = Float(g.rows)
        func slant(_ y: Float, _ a: Float, _ b: Float) -> [[(Float, Float)]] {
            let i = g.row(hip + y, 8)
            return [(a, b), (E - a, E - b)].map { a, b in
                (0...6).map { q in
                    let u = Float(q) / 6
                    return (i + u * 7, mix(a, b, u))
                }
            }
        }
        switch g.o.kind {
        case .coat:
            return [(Float(8.5), Float(13.5)), (50.5, 55.5)].map { a, b in
                let i = g.row(hip + 0.030, Int(a))
                return (0...4).map { (i, mix(a, b, Float($0) / 4)) }
            }
        case .jacket: return g.o.weave == 5 ? slant(0.145, 5, 10) : slant(0.115, 6, 8.6)
        case .knit:
            if !pouch { return [] }
            let i = g.row(hip + 0.150, 32), j = min(i + 9.5, R - 4.2)
            return [Float(39.5), 24.5].map { x in (0...4).map { (mix(i, j, Float($0) / 4), x) } }
        case .puffer: return slant(0.090, 6, 9)
        default: return []
        }
    }
    /// the same as places for hands
    static func pockets(_ g: Garment, _ hip: Float, pouch: Bool) -> [Pocket?] {
        let l = openings(g, hip, pouch: pouch)
        if l.count < 2 { return [nil, nil] }
        return l.enumerated().map { side, c in
            let m = c[c.count / 2], q = g.spot(m.0, m.1), s: Float = side == 0 ? 1 : -1, low = Float(g.rows) - 0.5
            var e: (Float, Float)
            switch g.o.kind {
            case .coat: e = (m.0 + 9, m.1)
            case .knit: e = (m.0 + 2.5, m.1 - s * 5.5)
            default: e = (m.0 + 8, m.1 - s * 3.0)
            }
            let b = g.spot(min(e.0, low), e.1)
            return Pocket(p: q.p, n: q.n, to: simd_normalize(b.p - q.p), sk: g.far[q.k])
        }
    }
    /// trousers have theirs on the front of the hip, where nothing hangs over them
    static func trousers(_ f: Fit) -> [Pocket?] {
        [Float(1), -1].map { s in
            let y = f.hipY + 0.048, a = s * 1.16, R = f.out(y, a)
            return Pocket(
                p: V3(sin(a) * R, y, f.zc(y) + cos(a) * R), n: simd_normalize(V3(sin(a), 0, cos(a))),
                to: simd_normalize(V3(s * 0.05, -0.97, 0.10)), sk: (1, 255))
        }
    }
}

extension Outline {
    /// `d` is what was sewn, `low` how far down the scanned shirt hangs
    init(_ w: Persona, _ d: Wardrobe.Dressed, _ bare: Wardrobe.Fit, low: Float) {
        var F = d.fit
        if let s = d.skirt { F = Wardrobe.Fit(F, over: s) }
        self.init(F, w)
        for i in r.indices { r[i] += 0.002 }
        let o = w.outfit.first { $0.over },
            hem = min(o.map { Wardrobe.hem($0, bare.hipY) } ?? 9, d.top == nil || (o?.open ?? 0) > 0 ? low : 9),
            skirt = w.outfit.contains { $0.kind == .skirt } || w.body == "f11"
        pockets = d.sewn.pockets
        if pockets[0] == nil && !skirt && hem > bare.hipY + 0.030 {
            pockets = Wardrobe.trousers(bare)
            pocket = 1
        } else if pockets[0] == nil {
            pocket = 0
        } else {
            pocket = o?.kind == .knit ? 3 : 2
        }
        straps = d.sewn.straps
        soft = o?.kind == .puffer ? 0.055 : (o?.kind == .coat ? 0.048 : (o?.kind == .jacket ? 0.034 : 0.014))
        if let b = d.sewn.bag, !b.chest { bag = (b.c, b.half, b.q) }
        thigh = clampf(bare.out(hip - 0.20, .pi / 2) - abs(bare.k.pos[bare.k.at("L Thigh")].x), 0.06, 0.12) + 0.006
        // the bag stands out from the clothes too, and an arm goes round it
        if let b = d.sewn.bag, !b.chest {
            let inv = b.q.inverse, H = b.half + V3(0.006, 0.006, 0.006)
            for i in 0..<Outline.rows {
                let y = high(i)
                if abs(y - b.c.y) > H.y { continue }
                for j in 0..<Outline.cols {
                    let a = Float(j) / Float(Outline.cols) * 2 * .pi, x = V3(sin(a), 0, cos(a))
                    var R: Float = 0.52
                    while R > r[i * Outline.cols + j] {
                        let v = inv.act(V3(0, y, zc[i]) + x * R - b.c) / H
                        if pow(abs(v.x), 3.4) + pow(abs(v.y), 3.4) + pow(abs(v.z), 3.4) < 1 {
                            r[i * Outline.cols + j] = R
                            break
                        }
                        R -= 0.004
                    }
                }
            }
        }
        // how thick the arms are with their sleeves, from the shoulder to the wrist
        for s in 0..<2 {
            for k in 0..<Outline.limbs {
                let t = Float(k) / Float(Outline.limbs - 1)
                var R: Float = 0
                for q in 0..<12 { R += bare.sleeve(s, t, Float(q) / 12 * 2 * .pi) / 12 }
                if let g = d.top, g.along > 0 {
                    let i = max(1, min(g.along, Int(t * Float(g.along) + 0.5)))
                    var c = V3(0, 0, 0)
                    for m in 0..<Garment.ring { c += g.p[g.arm(s, i, m)] }
                    c /= Float(Garment.ring)
                    var q: Float = 0
                    for m in 0..<Garment.ring { q += simd_distance(g.p[g.arm(s, i, m)], c) }
                    R = max(R, q / Float(Garment.ring))
                }
                thick[s * Outline.limbs + k] = R
            }
        }
    }
    /// straight into the clothes at a height and an angle, following how they widen below
    func into(_ y: Float, _ a: Float) -> V3 {
        let u = round(y, a + 0.12, 0) - round(y, a - 0.12, 0), v = round(y + 0.05, a, 0) - round(y - 0.05, a, 0),
            n = simd_normalize(simd_cross(u, v))
        return simd_dot(n, V3(sin(a), 0, cos(a))) > 0 ? -n : n
    }
    func arm(_ s: Int, _ t: Float) -> Float {
        let f = clampf(t, 0, 0.9999) * Float(Outline.limbs - 1), i = Int(f)
        return mix(thick[s * Outline.limbs + i], thick[s * Outline.limbs + i + 1], f - Float(i))
    }
    /// the place on a strap that is nearest to what `want` asks for, with the way it runs (upwards) and the way out; only where it lies in front
    func strap(_ i: Int, _ want: (V3) -> Float, _ tryAt: (V3, V3, V3) -> Reach?) -> Reach? {
        if i >= straps.count { return nil }
        let l = straps[i]
        var best: Reach?, bd: Float = 1e9
        for k in 1..<max(l.count - 1, 1) where l[k].n.z > 0.35 && l[k].p.z > 0 {
            let d = want(l[k].p)
            if d >= bd { continue }
            let t = simd_normalize(l[k + 1].p - l[k - 1].p)
            if let q = tryAt(l[k].p, l[k].n, t.y < 0 ? -t : t) {
                best = q
                bd = d
            }
        }
        return best
    }
}

/// The dressed trunk as it stands at this moment, to ask how deep something lies in it.
struct Cage {
    let o: Outline, hips: simd_float4x4, chest: simd_float4x4, out: (simd_quatf, simd_quatf), legs: [(a: V3, b: V3)]
    private var tail: [Float] = [], mid = V2(0, 0), top: Float = 0
    private static let rows = 9, cols = 24, step: Float = 0.045
    /// `cloth`: where the swinging part of a coat or skirt is now, `C` points a row
    init(_ g: Rig, _ o: Outline, _ l: Limbs, cloth: [V3] = [], _ C: Int = 1, loop: Bool = false) {
        self.o = o
        hips = g.palette[1].inverse
        chest = g.palette[g.chest].inverse
        out = (g.turn(1), g.turn(g.chest))
        legs = l.legs.map { (g.spot($0.thigh), g.spot($0.calf)) }
        if cloth.count >= C * 2, C > 2 {
            let N = Cage.cols, h = g.spot(1)
            mid = V2(h.x, h.z)
            top = cloth[0].y
            tail = Array(repeating: 0, count: Cage.rows * N)
            for r in 0..<(cloth.count / C - 1) {
                for c in 0..<(loop ? C : C - 1) {
                    let a = cloth[r * C + c], b = cloth[r * C + (c + 1) % C], d = cloth[(r + 1) * C + c],
                        e = cloth[(r + 1) * C + (c + 1) % C]
                    if top - min(d.y, e.y) > Float(Cage.rows) * Cage.step + 0.1 { continue }
                    for u in [Float(0), 0.34, 0.67] {
                        for v in [Float(0), 0.5] {
                            let p = mix3(mix3(a, b, v), mix3(d, e, v), u), i = Int((top - p.y) / Cage.step + 0.5)
                            if i < 0 || i >= Cage.rows { continue }
                            let x = p.x - mid.x, z = p.z - mid.y, j = Int((atan2(x, z) / (2 * .pi) + 1) * Float(N) + 0.5) % N
                            tail[i * N + j] = max(tail[i * N + j], (x * x + z * z).squareRoot())
                        }
                    }
                }
            }
        }
    }
    /// the same against what moves below the waist: both thighs, and the skirts of a coat as they hang at this moment
    @inline(__always) private func below(_ p: V3, _ R: Float) -> Float {
        var m: Float = -1
        for l in legs {
            let e = l.b - l.a, t = clampf(simd_dot(p - l.a, e) / simd_length_squared(e), 0, 1)
            m = max(m, o.thigh * (1 - 0.35 * t) + R - simd_distance(p, l.a + e * t))
        }
        if !tail.isEmpty {
            let i = Int((top - p.y) / Cage.step + 0.5), x = p.x - mid.x, z = p.z - mid.y
            if i >= 0 && i < Cage.rows {
                let j = Int((atan2(x, z) / (2 * .pi) + 1) * Float(Cage.cols) + 0.5) % Cage.cols
                let r = tail[i * Cage.cols + j]
                if r > 0 { m = max(m, r + 0.004 + R - (x * x + z * z).squareRoot()) }
            }
        }
        return m
    }
    /// where a point would lie on the resting body
    @inline(__always) func rest(_ p: V3) -> (V3, Float) {
        let q = V4(p, 1), a = hips * q, b = chest * q, w = smooth(o.hip + 0.04, o.hip + 0.32, (a.y + b.y) * 0.5), c = a + (b - a) * w
        return (V3(c.x, c.y, c.z), w)
    }
    /// how many metres a ball of radius `R` reaches into the clothes; below 0 it is outside
    @inline(__always) func deep(_ p: V3, _ R: Float) -> Float {
        let q = rest(p).0
        if q.y > o.neck - 0.035 { return -1 }
        let low = q.y < o.hip ? below(p, R) : -1
        if q.y < o.hip - 0.29 { return low }
        let z = o.out(q.y, 0).1, c = o.out(q.y, atan2(q.x, q.z - z))
        return max(low, c.0 + R - simd_length(V2(q.x, q.z - c.1)))
    }
    /// straight out of the clothes at a place
    func way(_ p: V3) -> V3 {
        let (q, w) = rest(p), z = o.out(q.y, 0).1, l = V2(q.x, q.z - z), d = simd_length(l) > 1e-4 ? simd_normalize(l) : V2(0, 1)
        return simd_slerp(out.0, out.1, w).act(V3(d.x, 0, d.y))
    }
}

extension Limbs {
    /// where the weight of trunk, head and arms lies, seen from the hips
    func weight(_ g: Rig) -> V3 {
        let h = g.spot(0), c = g.spot(g.chest), t = g.spot(g.head)
        let low: V3 = mix3(h, c, 0.15), up: V3 = mix3(c, t, 0.10)
        var m: V3 = low * 0.18
        m += up * 0.52
        m += t * 0.12
        for a in arms {
            let u = g.spot(a.upper), f = g.spot(a.fore), w = g.spot(a.hand)
            m += (u + f) * 0.028
            m += (f + w) * 0.031
        }
        return m / 1.056 - h
    }
    /// At half the forearm the two sleeves must fit between the bones, even at the limit of 140 degrees.
    static func folded(_ a: Float, _ b: Float, _ r: Float) -> Float {
        let sn = clampf(2 * r / b, 0, 1), c = min(cos(Float.pi * 40 / 180), sqrt(1 - sn * sn))
        return sqrt(a * a + b * b - 2 * a * b * c)
    }
    func folded(_ o: Outline, _ i: Int) -> Float {
        let a = arms[i], L = a.la + a.lb
        return Limbs.folded(a.la, a.lb, o.arm(i, a.la * 0.6 / L) + o.arm(i, (a.la + a.lb * 0.5) / L) - o.soft)
    }
    /// where shoulder, elbow and wrist come to lie when a hand goes to `t`
    func joints(_ g: Rig, _ k: Int, _ t: Put) -> (S: V3, K: V3, W: V3, d: V3) {
        let a = arms[k]
        var S = g.spot(a.upper)
        if let c = collar(g, k, t, 1) { S = c.1 }
        let v = t.p - S, D = clampf(simd_length(v), abs(a.la - a.lb) + 0.03, (a.la + a.lb) * 0.997), d = simd_normalize(v)
        var e = t.e - d * simd_dot(t.e, d)
        e = simd_length(e) > 1e-3 ? simd_normalize(e) : V3(0, 0, -1)
        let c = clampf((a.la * a.la + D * D - a.lb * a.lb) / (2 * a.la * D), -1, 1)
        return (S, S + d * (a.la * c) + e * (a.la * (1 - c * c).squareRoot()), S + d * D, d)
    }
    /// the shoulder girdle goes a little with the arm: how far it turns, and where the shoulder is then
    func collar(_ g: Rig, _ k: Int, _ t: Put, _ w: Float) -> (simd_quatf, V3)? {
        let a = arms[k], S = g.spot(a.upper), lift = simd_normalize(t.p - S), up = clampf((lift.y + 0.35) * 0.30, 0, 0.32) * w,
            ahead = clampf(lift.z * 0.16, -0.05, 0.12) * w, across = clampf(-lift.x * a.s * 0.18, -0.02, 0.12) * w
        if up + abs(ahead) + across <= 0.01 { return nil }
        let c = g.spot(a.clav),
            q = simd_quatf(angle: a.s * up, axis: V3(0, 0, 1)) * simd_quatf(angle: -a.s * (ahead + across), axis: V3(0, 1, 0))
        return (q, c + q.act(S - c))
    }
    /// how deep the arm lies in the clothes. The upper half of the upper arm always touches them; `hand` false: the hand belongs inside
    func deep(_ c: Cage, _ k: Int, _ S: V3, _ K: V3, _ W: V3, _ q: simd_quatf, hand: Bool) -> Float {
        let L = la(k), a = arms[k], f = q.act(a.hf)
        var m: Float = -1
        for t in [Float(0.70), 0.85] { m = max(m, c.deep(S + (K - S) * t, c.o.arm(k, t * a.la / L) * 0.92) - 0.010 - c.o.soft) }
        m = max(m, c.deep(K, c.o.arm(k, a.la / L) * 0.92) - c.o.soft)  // an upper arm lies against the side: cloth gives way there
        for t in [Float(0.25), 0.5, 0.75] { m = max(m, c.deep(K + (W - K) * t, c.o.arm(k, (a.la + t * a.lb) / L) * 0.92)) }
        if hand {
            m = max(
                m, c.deep(W, 0.024), c.deep(W + f * (a.wide * 0.55), 0.017), c.deep(W + f * a.wide, 0.013),
                c.deep(W + f * (a.wide * 1.2) + q.act(a.lf) * 0.034, 0.010))
        }
        return m
    }
    /// every finger that would go into the clothes is bent back until it lies on them, the thumb as well: `w` of the way
    func ease(_ g: Rig, _ c: Cage, _ k: Int, _ w: Float) {
        if w <= 0.01 { return }
        for (n, f) in arms[k].fingers.enumerated() {
            let P = g.spot(f[0]), thick: Float = n == 0 ? 0.017 : 0.010
            for _ in 0..<3 {
                let M = g.spot(f[1]), E = g.spot(f[2]), T = E + (E - M) * 0.95
                var most: Float = 0.001, at = T
                for p in [T, (T + E) / 2, E, (E + M) / 2] {
                    let d = c.deep(p, thick)
                    if d > most {
                        most = d
                        at = p
                    }
                }
                if most <= 0.001 { break }
                let r = at - P, x = simd_cross(r, c.way(at)), l = simd_length(x)
                if l < 1e-5 { break }
                let q = simd_quatf(angle: min((most + 0.0015) / max(l, 0.016) * w, 0.70), axis: x / l)
                for b in f { g.set(b, q * g.turn(b), P + q.act(g.spot(b) - P)) }
            }
            // and its ball gives way by a few millimetres
            if n == 0 {
                let M = g.spot(f[1]), m = (P + M) / 2, d = max(c.deep(M, 0.024), c.deep(m, 0.024))
                if d > 0.001 {
                    let o = c.way(M) * min(d, 0.018) * w
                    for b in f { g.set(b, g.turn(b), g.spot(b) + o) }
                }
            }
        }
    }
    private func la(_ k: Int) -> Float { arms[k].la + arms[k].lb }
    /// swings the elbow round the line from shoulder to wrist, and if that is not enough moves the hand off the clothes, until the arm lies outside them, but nobody carries an elbow as high as the shoulder. x: how far it swings, y: how far the hand moves; then what still lies inside
    func dodge(_ g: Rig, _ c: Cage, _ k: Int, _ t: Put, hand: Bool, fixed: Bool) -> (V2, Float) {
        let n = c.way(t.p)
        var best = V2(0, 0), cost: Float = 1e9, left: Float = 0
        for o in fixed ? [Float(0)] : [0, 0.012, 0.026, 0.045, 0.070] {
            var u = t
            u.p += n * o
            for a in [Float(0), 0.18, -0.18, 0.36, -0.36, 0.60, -0.60, 0.85, -0.85, 1.15, -1.15] {
                let v = turned(g, k, u, a), j = joints(g, k, v), d = deep(c, k, j.S, j.K, j.W, v.q, hand: hand),
                    high = max(0, j.K.y - j.S.y + 0.21), e = max(0, d - 0.004) * 70 + a * a * 0.10 + o * 5 + high * 14
                if e < cost {
                    cost = e
                    best = V2(a, o)
                    left = max(0, d)
                }
            }
            if left < 0.005 { break }
        }
        return (best, left)
    }
    /// the same reach with the elbow swung round by `a`, outwards and up where that is above 0
    func turned(_ g: Rig, _ k: Int, _ t: Put, _ a: Float) -> Put {
        if a == 0 { return t }
        var u = t
        let S = collar(g, k, t, 1)?.1 ?? g.spot(arms[k].upper), d = simd_normalize(t.p - S)
        u.e = simd_quatf(angle: a * arms[k].s, axis: d).act(t.e - d * simd_dot(t.e, d))
        return u
    }
    /// an arm that hangs or swings by itself is kept outside the clothes, only as far as it has to: first the upper arm turns out about the shoulder, pressing soft clothes in a little, while the forearm goes on hanging the way it did; then the forearm turns about the elbow
    /// `U`, `F`: how far the upper arm and the forearm are turned out at the moment, as an axis times an angle. It comes quickly and goes slowly, so an arm that swings past a bag keeps clear of it all along instead of hopping round it at every step
    func aside(_ g: Rig, _ c: Cage, _ k: Int, _ U: inout V3, _ F: inout V3, _ dt: Float) {
        let a = arms[k], hand = [a.fore, a.hand] + a.fingers.joined(), S = g.spot(a.upper), u0 = g.turn(a.upper),
            rest = hand.map { (g.turn($0), g.spot($0)) }
        aside(g, c, k)
        func log(_ q: simd_quatf) -> V3 {
            let p = q.real < 0 ? -q.vector : q.vector, s = simd_length(V3(p.x, p.y, p.z))
            return s < 1e-5 ? .zero : V3(p.x, p.y, p.z) / s * (2 * atan2(s, p.w))
        }
        func turn(_ v: V3) -> simd_quatf {
            let l = simd_length(v)
            return l < 1e-5 ? simd_quatf(angle: 0, axis: V3(0, 1, 0)) : simd_quatf(angle: l, axis: v / l)
        }
        func ease(_ x: inout V3, _ v: V3) { x += (v - x) * (dt >= 1 ? 1 : 1 - exp(-(simd_length(v) > simd_length(x) ? 13 : 1.6) * dt)) }
        ease(&U, log(g.turn(a.upper) * u0.inverse))
        ease(&F, log(g.turn(a.fore) * rest[0].0.inverse))
        let qu = turn(U), qf = turn(F), K0 = rest[0].1, K = S + qu.act(K0 - S)
        g.set(a.upper, qu * u0, S)
        for (i, b) in hand.enumerated() { g.set(b, qf * rest[i].0, K + qf.act(rest[i].1 - K0)) }
    }
    func aside(_ g: Rig, _ c: Cage, _ k: Int) {
        let a = arms[k], S = g.spot(a.upper), L = a.la + a.lb, soft = c.o.soft, hand = [a.fore, a.hand] + a.fingers.joined()
        func bend(_ q: simd_quatf, _ l: [Int], _ o: V3) {
            for b in l {
                let p = g.spot(b)
                g.set(b, q * g.turn(b), o + q.act(p - o))
            }
        }
        func away(_ at: V3, _ o: V3, _ d: Float, _ most: Float) -> simd_quatf? {
            let r = at - o, x = simd_cross(r, c.way(at)), l = simd_length(x)
            return l < 1e-4 ? nil : simd_quatf(angle: min((d + 0.002) / max(simd_length(r), 0.08), most), axis: x / l)
        }
        for _ in 0..<2 {
            let K = g.spot(a.fore)
            var most: Float = 0.004, at = V3(0, 0, 0)
            for t in [Float(0.8), 1] {
                let p = S + (K - S) * t, d = c.deep(p, c.o.arm(k, t * a.la / L) * 0.86) - soft
                if d > most {
                    most = d
                    at = p
                }
            }
            if most <= 0.004 { break }
            guard let q = away(at, S, most, 0.22) else { break }
            bend(q, [a.upper], S)
            let m = S + q.act(K - S) - K
            for b in hand { g.set(b, g.turn(b), g.spot(b) + m) }
        }
        for _ in 0..<3 {
            let K = g.spot(a.fore), W = g.spot(a.hand), h = g.turn(a.hand), f = h.act(a.hf), n = h.act(a.hn)
            var most: Float = 0.004, at = V3(0, 0, 0)
            func see(_ p: V3, _ R: Float) {
                let d = c.deep(p, R) * min(1, 0.22 / max(simd_distance(p, K), 0.05))
                if d > most {
                    most = d
                    at = p
                }
            }
            for t in [Float(0.35), 0.6, 0.85] { see(K + (W - K) * t, c.o.arm(k, (a.la + a.lb * t) / L) * 0.96 - soft * (1 - t)) }
            see(W, 0.026)
            see(W + f * (a.wide * 0.8), 0.018)
            see(W + f * (a.wide * 1.45) + n * 0.022, 0.012)
            see(W + f * (a.wide * 0.7) + n * 0.035, 0.011)
            if most <= 0.004 { return }
            let d = most * max(simd_distance(at, K), 0.22) / 0.22
            guard let q = away(at, K, d, 0.30) else { return }
            bend(q, hand, K)
        }
    }
}

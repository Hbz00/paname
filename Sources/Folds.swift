import simd
import Foundation

/// Folds as cloth makes them: sleeves, trouser legs and the trunk of a jacket are put over a limb that hangs or bends (FoldCloth.swift), and what they do there is unrolled into a map. The people shader lays the maps over everybody's clothes and goes from one to the other as a joint bends; the clothes themselves take their bumps from the same maps.
enum Folds {
    /// sleeves are unrolled from the front (inside of the elbow) outwards, legs and trunks from the front to the left; downwards from the shoulder, the hip and the neck
    enum Kind: Int, CaseIterable {
        case softSleeve, firmSleeve, jeans, trousers, softBent, firmBent, jeansBent, trousersBent, softTrunk, firmTrunk, raised
    }
    static let W = 256, H = 512
    /// the maps in the order the shader knows them (34_cloth.metal): of what is worn in pairs there are two, so that the left never mirrors the right
    static let list: [(Kind, UInt64)] = [
        (.softSleeve, 5), (.softSleeve, 6), (.firmSleeve, 9), (.firmSleeve, 12), (.jeans, 21), (.jeans, 24), (.trousers, 30),
        (.trousers, 33), (.softBent, 5), (.firmBent, 9), (.jeansBent, 21), (.trousersBent, 30), (.softTrunk, 52), (.firmTrunk, 57),
        (.raised, 57)
    ]
    /// all of them, made once on all cores in a few seconds and then kept on disk: heights for the mesh, half as fine as the pictures and small in memory, and the pictures until they are fetched
    static let all: [Heights] = {
        var o = [Heights?](repeating: nil, count: list.count), pic = [[UInt8]](repeating: [], count: list.count)
        let g = NSLock()
        DispatchQueue.concurrentPerform(iterations: list.count) { i in
            let s = make(list[i].0, list[i].1), p = paint(s), h = Heights(s)
            g.lock()
            o[i] = h
            pic[i] = p
            g.unlock()
        }
        gate.lock()
        pictures = pic
        gate.unlock()
        return o.map { $0! }
    }()
    private static var pictures: [[UInt8]] = [], gate = NSLock()
    /// the pictures, once; after that only the graphics card has them
    static func fetch() -> [[UInt8]] {
        _ = all
        gate.lock()
        defer {
            pictures = []
            gate.unlock()
        }
        return pictures
    }
    struct Heights {
        private let h: [Float16]
        static let W = Folds.W / 2, H = Folds.H / 2
        init(_ s: Sheet) {
            var o = [Float16](repeating: 0, count: Heights.W * Heights.H)
            for y in 0..<Heights.H {
                for x in 0..<Heights.W {
                    let a = y * 2 * Folds.W + x * 2, b = min(y * 2 + 1, Folds.H - 1) * Folds.W + x * 2
                    o[y * Heights.W + x] = Float16((s.h[a] + s.h[a + 1] + s.h[b] + s.h[b + 1]) / 4 * 256)
                }
            }
            h = o
        }
        /// height in metres at a broken place: once round = 1, whole length = 1
        func at(_ u: Float, _ v: Float) -> Float {
            let W = Heights.W, H = Heights.H, x = (u - floor(u)) * Float(W) - 0.25 + Float(W),
                y = clampf(v * Float(H) - 0.25, 0, Float(H - 1)), i = Int(x), j = min(Int(y), H - 2), a = x - Float(i), b = y - Float(j)
            func q(_ i: Int, _ j: Int) -> Float { Float(h[j * W + i % W]) / 256 }
            return mix(mix(q(i, j), q(i + 1, j), a), mix(q(i, j + 1), q(i + 1, j + 1), a), b)
        }
    }
    /// how a cloth folds, for the shader: `firm` cloth or pressed trousers, how much (1: as on the map), how worn its ridges are
    static func cut(firm: Bool, _ much: Float, worn: Float = 0) -> UInt32 {
        (firm ? 2 : 1) | UInt32(clampf(much * 5, 0, 7) + 0.5) << 2 | UInt32(clampf(worn, 0, 1) * 7 + 0.5) << 5
    }
    /// the same for what the scanned bodies wear, by slot (0 top, 1 sleeve, 2 legs, 4 underneath)
    static func cut(_ body: String, _ slot: Int) -> UInt32 {
        if slot == 4 { return cut(firm: false, 0.6) }
        if slot > 2 { return 0 }
        switch body {
        case "b03": return cut(firm: true, slot == 2 ? 0.8 : 1)
        case "f11": return slot == 2 ? 0 : cut(firm: false, 0.6)
        case "f05", "f08": return slot == 2 ? cut(firm: false, 0.6, worn: 0.4) : cut(firm: false, 0.7)
        case "m05": return slot == 2 ? cut(firm: false, 0.6, worn: 0.3) : cut(firm: true, 0.8, worn: 0.2)
        default: return slot == 2 ? cut(firm: true, 0.6, worn: 0.15) : cut(firm: false, 0.9)
        }
    }
    static func cut(_ o: Wear) -> UInt32 {
        switch o.kind {
        case .puffer: return cut(firm: true, 0.5)
        case .knit: return cut(firm: false, 0.8)
        case .coat: return cut(firm: true, 0.9)
        case .jacket: return cut(firm: true, o.weave == 4 ? 1.2 : 1, worn: o.weave == 1 ? 0.72 : (o.weave == 5 ? 0.6 : 0))
        default: return 0
        }
    }
    struct Sheet { var h: [Float], wide: Float, long: Float }

    /// a sleeve, a trouser leg or the trunk of a jacket, cut, put on and left to fall: see FoldCloth.swift. Sizes in metres are those of a person of 1.70 m
    static func make(_ k: Kind, _ seed: UInt64) -> Sheet {
        func sleeve(_ firm: Bool, _ bend: Float) -> Tube {
            var t = Tube()
            t.long = 0.52
            t.cut = { s in firm ? mix(0.066, 0.050, smooth(0, 1, s)) : mix(0.057, 0.041, smooth(0, 1, s)) }
            t.limb = { s in s < 0.5 ? mix(0.049, 0.038, s * 2) : mix(0.041, 0.027, (s - 0.5) * 2) }
            t.N = firm ? 32 : 36
            t.M = firm ? 50 : 56
            t.bend = bend
            t.twist = 0.7
            t.spare = firm ? 0.055 : 0.07
            t.push = 0.25
            t.stiff = firm ? 0.9 : 0.5
            t.uneven = 0.16
            return t
        }
        /// the knee gives way backwards; in front of the hip there is always too much, since trousers are cut for sitting down too
        func leg(_ firm: Bool, _ bend: Float) -> Tube {
            var t = Tube()
            t.N = 38
            t.M = 68
            t.long = 0.86
            t.cut = { s in firm ? mix(0.092, 0.074, smooth(0, 0.6, s)) : mix(0.088, 0.062, smooth(0, 0.6, s)) }
            t.limb = { s in
                s < 0.5 ? mix(0.086, 0.054, s * 2) : (s < 0.7 ? mix(0.054, 0.055, (s - 0.5) * 5) : mix(0.055, 0.036, (s - 0.7) / 0.3))
            }
            t.bend = -bend
            t.joint = 0.49
            t.twist = 0.25
            t.spare = firm ? 0.030 : 0.034
            t.push = 0.8
            t.stiff = 0.95
            t.uneven = 0.11
            t.slack = { u, s in
                let f = 0.5 + 0.5 * cos(u * 2 * .pi)
                return V3(0, 0.22 * f * smooth(0.13, 0.03, s), 0.10 * smooth(0.25, 0.05, s))
            }
            return t
        }
        /// smooth over the shoulders, too wide beside the hanging arms, and pushed up a little by the hips. `up`: both arms raised, which draws the sides up with them
        func trunk(_ firm: Bool, up: Bool) -> Tube {
            var t = Tube()
            t.N = 64
            t.M = 34
            t.long = 0.60
            t.flat = 0.74
            t.cut = { s in mix(0.181, firm ? 0.190 : 0.183, smooth(0.15, 0.5, s)) * mix(1, 0.97, smooth(0.8, 0.95, s)) }
            t.limb = { s in
                s < 0.3
                    ? mix(0.180, 0.176, s / 0.3)
                    : (s < 0.62 ? mix(0.176, 0.140, smooth(0.3, 0.62, s)) : mix(0.140, 0.174, smooth(0.62, 0.95, s)))
            }
            t.spare = firm ? 0.045 : 0.060
            t.push = firm ? 0.5 : 0.7
            t.stiff = firm ? 0.9 : 0.8
            t.uneven = firm ? 0.12 : 0.16
            t.cuff = 0.95
            func side(_ u: Float) -> Float { min(abs(u - 0.25), abs(u - 0.75)) }
            // from the shoulder blades and the chest it slants down to the sides, where an arm hangs in the way
            t.slack = { u, s in
                let d = side(u), way: Float = u < 0.25 || (u > 0.5 && u < 0.75) ? 1 : -1
                return V3(
                    up ? 0 : 0.10 * exp(-d * d / 0.0060) * smooth(0.18, 0.36, s) * smooth(0.80, 0.45, s), 0.04 * smooth(0.45, 0.75, s),
                    way * (firm ? 0.10 : 0.16) * exp(-(d - 0.07) * (d - 0.07) / 0.004) * smooth(0.10, 0.25, s) * smooth(0.72, 0.4, s))
            }
            if up { t.lift = { u in 0.07 * exp(-side(u) * side(u) / 0.008) } }
            return t
        }
        var t: Tube
        switch k {
        case .softSleeve: t = sleeve(false, 0.35)
        case .firmSleeve: t = sleeve(true, 0.35)
        case .softBent: t = sleeve(false, 1.6)
        case .firmBent: t = sleeve(true, 1.6)
        case .jeans: t = leg(false, 0.05)
        case .trousers: t = leg(true, 0.05)
        case .jeansBent: t = leg(false, 1.3)
        case .trousersBent: t = leg(true, 1.3)
        case .softTrunk: t = trunk(false, up: false)
        case .firmTrunk: t = trunk(true, up: false)
        case .raised: t = trunk(true, up: true)
        }
        t.seed = seed
        let r = t.run([(300, 5), (160, 6), (45, 7)]), trunk = t.flat != 1, wide = 2 * .pi * t.cut(0.5) * (1 + t.flat) / 2
        var q = Sheet(
            h: Tube.height(r.p, r.N, r.M, W: W, H: H, wide: wide, long: t.long, reach: trunk ? 0.07 : 0.045), wide: wide, long: t.long)
        // the two ends are held in seams: what the held rows do is not cloth
        for y in 0..<H {
            let v = Float(y) / Float(H - 1), e = min(v, 1 - v) * t.long,
                on = smooth(0.004, 0.030, e) * (trunk && k != .raised ? mix(0.35, 1, smooth(0.10, 0.42, v)) : 1)
            for x in 0..<W { q.h[y * W + x] *= on }
        }
        q.h = blur(q.h, (trunk ? 0.007 : 0.004) / wide * Float(W), (trunk ? 0.006 : 0.004) / t.long * Float(H))
        // pressed, back and front
        if k == .trousers || k == .trousersBent {
            let mx = wide / Float(W)
            for y in 0..<H {
                let v = Float(y) / Float(H), on = smooth(0.10, 0.22, v) * (1 - 0.55 * smooth(0.80, 0.93, v))
                for x in 0..<W { for c in [0, W / 2, W] { q.h[y * W + x] += on * 0.0024 * exp(-abs(Float(x - c) * mx) / 0.0075) } }
            }
        }
        return q
    }

    /// evens a picture out over so many dots across (it closes round) and down
    static func blur(_ a: [Float], _ sx: Float, _ sy: Float) -> [Float] {
        var a = a, b = a
        let rx = max(0, Int((sx / 2).rounded())), ry = max(0, Int((sy / 2).rounded()))
        for _ in 0..<2 {
            if rx > 0 {
                for y in 0..<H {
                    var s: Float = 0
                    for d in -rx...rx { s += a[y * W + (d + W * 4) % W] }
                    for x in 0..<W {
                        b[y * W + x] = s / Float(2 * rx + 1)
                        s += a[y * W + (x + rx + 1) % W] - a[y * W + (x - rx + W * 4) % W]
                    }
                }
            } else {
                b = a
            }
            if ry > 0 {
                for x in 0..<W {
                    var s: Float = 0
                    func q(_ y: Int) -> Float { b[min(max(y, 0), H - 1) * W + x] }
                    for d in -ry...ry { s += q(d) }
                    for y in 0..<H {
                        a[y * W + x] = s / Float(2 * ry + 1)
                        s += q(y + ry + 1) - q(y - ry)
                    }
                }
            } else {
                a = b
            }
        }
        return a
    }
    /// slopes across and along, the light that gets into the folds, and how far the cloth stands off, 16 mm each way
    static func paint(_ s: Sheet) -> [UInt8] {
        let mx = s.wide / Float(W), my = s.long / Float(H)
        var o = [UInt8](repeating: 0, count: W * H * 4)
        func q(_ x: Int, _ y: Int) -> Float { s.h[min(max(y, 0), H - 1) * W + (x + W * 2) % W] }
        let dirs = (0..<8).map { V2(cos(Float($0) * .pi / 4), sin(Float($0) * .pi / 4)) }
        for y in 0..<H {
            for x in 0..<W {
                let c = q(x, y), gx = (q(x + 1, y) - q(x - 1, y)) / (2 * mx), gy = (q(x, y + 1) - q(x, y - 1)) / (2 * my)
                var open: Float = 0
                for d in dirs {
                    var up: Float = 0
                    for r in [Float(0.004), 0.009, 0.016, 0.028] {
                        up = max(up, (q(x + Int((d.x * r / mx).rounded()), y + Int((d.y * r / my).rounded())) - c) / r)
                    }
                    open += 1 - up / sqrt(1 + up * up)
                }
                func b(_ f: Float) -> UInt8 { UInt8(clampf(f, 0, 1) * 255 + 0.5) }
                let i = (y * W + x) * 4
                o[i] = b(gx / 4 + 0.5)
                o[i + 1] = b(gy / 4 + 0.5)
                o[i + 2] = b(open / 8)
                o[i + 3] = b(c / 0.032 + 0.5)
            }
        }
        return o
    }

    // MARK: where a place on the resting body lies on the maps. The same as limbSpot in 34_cloth.metal
    private static let
        arms = [
            (V3(0.172, 1.380, -0.061), V3(0.359, 1.210, -0.063), V3(0.524, 1.063, 0.031)),
            (V3(0.210, 1.429, -0.025), V3(0.416, 1.231, -0.019), V3(0.588, 1.046, 0.081))
        ],
        legs = [
            (V3(0.088, 0.924, 0), V3(0.104, 0.499, -0.032), V3(0.118, 0.100, -0.063)),
            (V3(0.088, 0.896, 0), V3(0.109, 0.498, 0.016), V3(0.117, 0.103, -0.015))
        ]
    enum Limb: Int { case arm = 1, leg, trunk }
    static func spot(_ o: V3, _ limb: Limb, male: Bool) -> V2 {
        let s = male ? 1 : 0
        if limb == .trunk {
            let n: Float = male ? 1.522 : 1.454, z: Float = (male ? -0.010 : -0.058) * smooth(n - 0.38, n, o.y)
            return V2(atan2(o.x, o.z - z) / (2 * .pi), (n - 0.045 - o.y) / 0.60)
        }
        let (a, b, c) = (limb == .arm ? arms : legs)[s], q = V3(abs(o.x), o.y, o.z), d1 = simd_normalize(b - a), d2 = simd_normalize(c - b),
            a1 = simd_dot(q - a, d1), la = simd_distance(a, b)
        let t: Float = a1 < la ? a1 / la * 0.5 : 0.5 + max(simd_dot(q - b, d2), 0) / simd_distance(b, c) * 0.5,
            m: V3 = t < 0.5 ? a + d1 * a1 : b + d2 * (max(t - 0.5, 0) * 2 * simd_distance(b, c)),
            d = simd_normalize(mix3(d1, d2, smooth(0.4, 0.6, t)))
        let ex = simd_normalize(V3(0, 0, 1) - d * d.z), ey = simd_cross(ex, d), r = q - m
        return V2(atan2(simd_dot(r, ey), simd_dot(r, ex)) / (2 * .pi), limb == .arm ? t : (t < 0.5 ? t * 0.98 : 0.49 + (t - 0.5) * 0.875))
    }
    /// how far cloth stands off its smooth shape there. `who` is the number the shader knows the person by, which decides between the two of a pair
    static func height(_ o: V3, _ limb: Limb, male: Bool, firm: Bool, who: Int) -> Float {
        let q = spot(o, limb, male: male), pair = (who + (o.x < 0 ? 1 : 0)) & 1
        switch limb {
        case .arm: return all[(firm ? 2 : 0) + pair].at(q.x, q.y)
        case .leg:
            return all[(firm ? 6 : 4) + pair].at(q.x, q.y)
                * (1 - 0.7 * smooth(0.86, 0.95, q.y)) /* a hem is stitched double and keeps its round */
        case .trunk: return all[firm ? 13 : 12].at(who & 1 == 0 ? q.x : -q.x, q.y) * smooth(0.97, 0.72, q.y)
        }
    }
    /// which of the two maps of a pair this person wears on which side
    static func side(_ w: Persona) -> Int { Int(Hair.seed(w.name) >> 7 & 1) }
    /// how far the cloth of that cut stands off at a place on the resting body; what would sink into the body stays outside
    static func stand(_ o: V3, leg: Bool, male: Bool, cut: UInt32, who: Int) -> Float {
        let much = Float(cut >> 2 & 7) / 5, firm = cut & 3 == 2
        if leg { return max(height(o, .leg, male: male, firm: firm, who: who) * much, -0.002) }
        let x: Float = abs(o.x) - (male ? 0.205 : 0.180) - max(0, 1.30 - o.y) * 0.6, w = smooth(-0.012, 0.028, x)
        return max(
            mix(
                w < 1 ? height(o, .trunk, male: male, firm: firm, who: who) : 0,
                w > 0 ? height(o, .arm, male: male, firm: firm, who: who) : 0, w) * much, -0.002)
    }
}

import Metal
import simd
import Foundation

/// Hair made in code. Every strip of hair grows from the scalp, falls under its own weight, lies on the head, the shoulders and the clothes, and is drawn by 36_hair.metal straight from a list of points: there are no triangles to store, and far away simply fewer, wider strips are drawn.
enum Hair {
    enum Style: CaseIterable {
        case scan, bald, buzz, sides, crop, part, quiff, swept, curlyShort, afroShort, pixie, bob, long, wavy, curly, afro, tail, bun, locs
    }
    /// how a strip is drawn. Must match H_ in 36_hair.metal
    enum Look: UInt8 { case straight = 0, wavy, ringlet, coil, single, rope, stub, braid, lock }
    /// which hairline a person has, and how far it has moved back, in metres
    static func line(_ w: Persona) -> String {
        w.female ? "f" : (w.style == .sides ? "crown" : (["m05", "m08", "b03"].contains(w.head) ? w.head : "m"))
    }
    static func recede(_ w: Persona) -> Float {
        let k = Float(seed(w.name) % 97) / 97
        return w.female ? -0.003 * k : -0.007 * k * w.age - 0.002 * k
    }
    /// how much lighter the lower ends are, from sun or from the hairdresser: 0 not at all, 1 like the heroine's
    static func ends(_ w: Persona) -> Float {
        if w.name.hasPrefix("zelie") { return 1 }
        if !w.female || w.grey > 0.15 || w.hair.x < 0.016 { return 0.12 }
        let k = Float(seed(w.name) / 97 % 89) / 89
        return k < 0.45 ? 0.15 : k
    }
    /// what follows a ~ in a name does not count: "vesper~young" grows the same hair as "vesper", in another colour
    static func seed(_ s: String) -> UInt64 {
        s.utf8.prefix { $0 != 126 }.reduce(1469598103934665603) { ($0 ^ UInt64($1)) &* 1099511628211 }
    }
    /// roughly where the skull lies; hats use it too
    struct Skull { var c: V3, r: V3, neck: V3, chestY: Float, back: Float, front: Float, wide: Float, scalpY: Float }
    static func skull(_ k: Cast.Skel, _ w: Persona) -> Skull {
        let e = k.pos[k.at("LEye")], n = k.pos[k.at("Neck")], m = !w.female, h = w.headSize
        return Skull(
            c: V3(0, e.y + 0.022, e.z - (m ? 0.078 : 0.075)), r: V3(m ? 0.080 : 0.077, m ? 0.110 : 0.099, m ? 0.105 : 0.102) * h,
            neck: V3(0, n.y, n.z), chestY: n.y, back: k.pos[4].z - (m ? 0.115 : 0.135), front: k.pos[4].z + (m ? 0.14 : 0.115),
            wide: m ? 0.21 : 0.18, scalpY: e.y + (m ? 0.121 : 0.121))
    }
    /// where a beard grows: before the ear up to the temple, cheeks below it, chin, upper lip, not the lips themselves
    static func beard(_ u: V2) -> Float {
        let a = abs(u.x - 0.5), lip = pow(a / 0.051, 1.35) + pow(abs(u.y - 0.407) / 0.0205, 1.35)
        if lip < 1 { return 0 }
        let mo = 1 - smooth(0.7, 1.15, simd_length((u - V2(0.5, 0.379)) / V2(0.056, 0.014)))
        let j =
            smooth(0.356, 0.430, u.y + a * 0.30 + 0.10 * smooth(0.165, 0.205, a)) * smooth(0.540, 0.475, u.y + a * 0.30)
            * (1 - smooth(0.200, 0.232, a)) * (1 - 0.6 * smooth(0.08, 0.17, a))
        return max(mo, j)
    }

    /// one strip while it is being made
    /// `out`: which way is out at each point, if it is not simply away from the head; `shade`: light that reaches each point, if the maker knows; `show`: how much of it is there at all; `soft`: how unevenly its hairs begin, for roots at the hairline; `tone`: darker or lighter than the rest, shared by a lock
    /// `coil`: a lock is stored as the line it winds round; this is how far off that line it runs, in metres, `turns` how often it goes round, to the left if below zero. `free`: how freely each point swings
    struct Strip {
        var p: [V3] = [], out: [V3] = [], shade: [Float] = [], w: Float = 0.010, tip: Float = 0.35, look = Look.straight, n = 10,
            fill: Float = 0, layer: Float = 1, id: Float = 0, root = V3(0, 1, 0), dark: Float = 0.6, deep: Float = 0.42, show: Float = 1,
            soft: Float = 0, tone: Float = -1, jaw: Float = 0, bangs = false, coil: Float = 0, turns: Float = 0, free: Float = 1
    }

    /// Recover the UV under a root, including locks grown from the parting without a UV.
    struct Skin {
        let v: [PV], order: [UInt32]
        private var cells: [SIMD3<Int>: [Int]] = [:]
        private static func cell(_ p: V3) -> SIMD3<Int> { SIMD3<Int>(floor(p * 100)) }
        private func point(_ i: Int) -> V3 {
            let a = v[Int(order[i])]
            return V3(a.px, a.py, a.pz)
        }
        init(_ v: [PV], _ order: [UInt32]) {
            self.v = v
            self.order = order
            for i in stride(from: 0, to: order.count, by: 3) where v[Int(order[i])].aux >> 24 == 16 {
                let a = point(i), b = point(i + 1), c = point(i + 2)
                let lo = Self.cell(simd_min(a, simd_min(b, c)) - 0.003), hi = Self.cell(simd_max(a, simd_max(b, c)) + 0.003)
                for x in lo.x...hi.x {
                    for y in lo.y...hi.y {
                        for z in lo.z...hi.z { cells[SIMD3(x, y, z), default: []].append(i) }
                    }
                }
            }
        }
        func uv(_ p: V3) -> V2? {
            var best: Float = 0.003 * 0.003, result: V2?
            func tex(_ i: Int) -> V2 {
                let a = v[Int(order[i])]
                return V2(a.u, a.v)
            }
            for i in cells[Self.cell(p)] ?? [] {
                let a = point(i), x = point(i + 1) - a, y = point(i + 2) - a, n = simd_cross(x, y), area = simd_length_squared(n)
                if area < 1e-18 { continue }
                let d = p - a
                let u = clampf(simd_dot(simd_cross(d, y), n) / area, 0, 1)
                let t = clampf(simd_dot(simd_cross(x, d), n) / area, 0, 1 - u)
                let err = simd_length_squared(d - x * u - y * t)
                if err < best {
                    best = err
                    result = tex(i) * (1 - u - t) + tex(i + 1) * u + tex(i + 2) * t
                }
            }
            return result
        }
    }

    /// what hair lies on: the head as a radius in every direction from its middle, and the neck, shoulders and clothes as a height seen from above
    struct Ground {
        let c: V3
        static let A = 64, B = 32, X = 48, Z = 48, cell: Float = 0.0125
        var rad = Array(repeating: Float(0), count: A * B), top = Array(repeating: Float(-9), count: X * Z), low: Float
        /// metres inside the hairline in every direction from the middle of the head; below zero lies the face
        var edge = Array(repeating: Float(-1), count: A * B)
        init(_ s: Cast.Soup, _ c: V3, body: Bool, line: (String, Float)? = nil) {
            self.c = c
            low = c.y - 0.62
            let A = Ground.A, B = Ground.B, X = Ground.X, Z = Ground.Z, h = Ground.cell
            func pos(_ i: UInt32) -> V3 {
                let v = s.v[Int(i)]
                return V3(v.px, v.py, v.pz)
            }
            for l in [s.o, s.c] {
                for t in stride(from: 0, to: l.count, by: 3) {
                    let a = pos(l[t])
                    if a.y < low || simd_distance_squared(a, c) > 0.4 { continue }
                    let b = pos(l[t + 1]), d = pos(l[t + 2]), kind = s.v[Int(l[t])].aux >> 28, head = kind == 1
                    if !head && !body { continue }
                    if kind == 2 || kind == 6 || kind == 7 { continue }
                    let n = min(max(Int(max(simd_distance(a, b), simd_distance(b, d), simd_distance(d, a)) / 0.005), 1), 24)
                    for i in 0...n {
                        for j in 0...(n - i) {
                            var q = a * (Float(n - i - j) / Float(n))
                            q += b * (Float(i) / Float(n))
                            q += d * (Float(j) / Float(n))
                            if head {
                                let r = q - c, k = simd_length(r)
                                if k < 1e-3 || r.y < -0.135 {
                                } else {
                                    let x = min(Int((atan2(r.x, r.z) / (2 * .pi) + 0.5) * Float(A)), A - 1),
                                        y = min(max(Int((asin(clampf(r.y / k, -1, 1)) / .pi + 0.5) * Float(B)), 0), B - 1)
                                    rad[y * A + x] = max(rad[y * A + x], k)
                                    if let e = line {
                                        let va = s.v[Int(l[t])], vb = s.v[Int(l[t + 1])], vd = s.v[Int(l[t + 2])],
                                            f = V3(Float(n - i - j), Float(i), Float(j)) / Float(n)
                                        edge[y * A + x] = max(
                                            edge[y * A + x],
                                            HeadMaps.depth(
                                                e.0, V2(va.u * f.x + vb.u * f.y + vd.u * f.z, va.v * f.x + vb.v * f.y + vd.v * f.z)) + e.1)
                                    }
                                }
                            }
                            if body && q.y < c.y - (head ? 0.105 : 0.03) && abs(q.x) < 0.22 {
                                let x = Int((q.x / h + Float(X) / 2).rounded(.down)),
                                    z = Int(((q.z - c.z) / h + Float(Z) * 0.46).rounded(.down))
                                if x >= 0 && x < X && z >= 0 && z < Z { top[z * X + x] = max(top[z * X + x], q.y) }
                            }
                        }
                    }
                }
            }
            for _ in 0..<10 {
                var g = rad
                for y in 0..<B {
                    for x in 0..<A where rad[y * A + x] == 0 {
                        var a: Float = 0, n: Float = 0
                        for (i, j) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                            let Y = y + j
                            if Y < 0 || Y >= B { continue }
                            let q = rad[Y * A + (x + i + A) % A]
                            if q > 0 {
                                a += q
                                n += 1
                            }
                        }
                        if n > 0 { g[y * A + x] = a / n }
                    }
                }
                rad = g
            }
            do {
                var g = rad
                for y in 0..<B {
                    for x in 0..<A {
                        let u = min(y + 1, B - 1), d = max(y - 1, 0)
                        g[y * A + x] =
                            rad[y * A + x] * 0.5
                            + (rad[y * A + (x + 1) % A] + rad[y * A + (x + A - 1) % A] + rad[u * A + x] + rad[d * A + x]) * 0.125
                    }
                }
                rad = g
            }
            if body {
                for i in top.indices where top[i] < low { top[i] = low }
                for _ in 0..<2 {
                    var g = top
                    for z in 1..<(Z - 1) {
                        for x in 1..<(X - 1) {
                            let i = z * X + x
                            g[i] = max(top[i] * 0.4 + (top[i - 1] + top[i + 1] + top[i - X] + top[i + X]) * 0.15, top[i] - 0.004)
                        }
                    }
                    top = g
                }
            }
        }
        func radius(_ u: V3) -> Float {
            let A = Ground.A, B = Ground.B, x = (atan2(u.x, u.z) / (2 * .pi) + 0.5) * Float(A) - 0.5,
                y = clampf((asin(clampf(u.y, -1, 1)) / .pi + 0.5) * Float(B) - 0.5, 0, Float(B) - 1.001), i = Int(x.rounded(.down)),
                j = Int(y), a = x - Float(i), b = y - Float(j)
            func g(_ i: Int, _ j: Int) -> Float { rad[j * A + (i + A) % A] }
            return mix(mix(g(i, j), g(i + 1, j), a), mix(g(i, j + 1), g(i + 1, j + 1), a), b)
        }
        /// metres inside the hairline in a direction from the middle of the head
        func inside(_ u: V3) -> Float {
            let A = Ground.A, B = Ground.B, x = (atan2(u.x, u.z) / (2 * .pi) + 0.5) * Float(A) - 0.5,
                y = clampf((asin(clampf(u.y, -1, 1)) / .pi + 0.5) * Float(B) - 0.5, 0, Float(B) - 1.001), i = Int(x.rounded(.down)),
                j = Int(y), a = x - Float(i), b = y - Float(j)
            func e(_ i: Int, _ j: Int) -> Float { max(edge[j * A + (i + A) % A], -0.03) }
            return mix(mix(e(i, j), e(i + 1, j), a), mix(e(i, j + 1), e(i + 1, j + 1), a), b)
        }
        /// whether a hair at this place hangs before the forehead, the eyes or the nose. What lies beside the cheeks is no harm
        func overFace(_ p: V3, _ margin: Float = 0.008, _ wide: Float = 0.062) -> Bool {
            let q = p - c, l = simd_length(q)
            if l < 1e-3 || q.z < 0.045 || abs(q.x) > wide || q.y < -0.125 { return false }
            let u = q / l, x = min(Int((atan2(u.x, u.z) / (2 * .pi) + 0.5) * Float(Ground.A)), Ground.A - 1),
                y = min(max(Int((asin(clampf(u.y, -1, 1)) / .pi + 0.5) * Float(Ground.B)), 0), Ground.B - 1)
            return edge[y * Ground.A + x] < -margin && edge[y * Ground.A + x] > -0.9
        }
        private func height(_ x: Float, _ z: Float) -> Float {
            let X = Ground.X, Z = Ground.Z, u = x / Ground.cell + Float(X) / 2 - 0.5, v = (z - c.z) / Ground.cell + Float(Z) * 0.46 - 0.5
            if u < 0 || v < 0 || u >= Float(X - 1) || v >= Float(Z - 1) { return low }
            let i = Int(u), j = Int(v), a = u - Float(i), b = v - Float(j)
            return mix(mix(top[j * X + i], top[j * X + i + 1], a), mix(top[(j + 1) * X + i], top[(j + 1) * X + i + 1], a), b)
        }
        /// the way out for a point that comes closer than `gap`, or nothing
        func push(_ p: V3, _ gap: Float, _ body: Bool) -> V3 {
            let q = p - c, l = simd_length(q)
            var o = V3(0, 0, 0)
            if l > 1e-4 && q.y > -0.125 {
                let u = q / l, r = radius(u) + gap
                if l < r { o = u * (r - l) * smooth(-0.125, -0.085, q.y) }
            }
            if body && q.y < -0.02 {
                let e: Float = 0.010, H = height(p.x, p.z),
                    n = simd_normalize(V3(height(p.x - e, p.z) - height(p.x + e, p.z), 2 * e, height(p.x, p.z - e) - height(p.x, p.z + e))),
                    d = (H - p.y) * n.y + gap * 0.8 + 0.0035
                if d > 0 && p.y > low + 0.02 { o += n * min(d, 0.009) }
            }
            return o
        }
    }

    // MARK: growing
    /// a place on the scalp or the chin where hair grows
    struct Root { var p: V3, n: V3, uv: V2, in1: Float, jaw: Float = 0 }
    final class Groom {
        /// `r` is for single hairs. `own` is for what makes the hairdo of a person (parting, length, layers, how full): it has its own stream, so that it stays the same however many hairs are tried
        let w: Persona, s: Skull, g: Ground, k: Cast.Skel
        var r: RNG, own: RNG, long: [Strip] = [], short: [Strip] = [], beard: [Strip] = [], locks: [Strip] = []
        /// where tied hair leaves the head, if it does
        var tie: V3? = nil
        /// how this hair hangs: 0 not at all, 1 straight, 2 in curls, 3 tied in a tail
        var hang = 0
        /// how freely a place in the hair swings with the head, 0...1
        func free(_ p: V3) -> Float {
            let q = p - s.c
            if hang == 0 { return 0 }
            if hang == 3 {
                guard let t = tie else { return 0 }
                let l = simd_length(q)
                return smooth(0, 0.26, simd_distance(p, t)) * (q.y > -0.125 && l > 1e-3 ? smooth(0.010, 0.022, l - g.radius(q / l)) : 1)
                    * smooth(0.02, -0.01, p.z - t.z)
            }
            return smooth(0.030, -0.250, q.y)
        }
        /// how much of the thickness of the hair is left beside the ears; the crown keeps all of it
        var slim: Float = 1
        init(_ w: Persona, _ s: Skull, _ g: Ground, _ k: Cast.Skel) {
            self.w = w
            self.s = s
            self.g = g
            self.k = k
            r = RNG(Hair.seed(w.name) &+ 77)
            // f8 and f5 would tie nearly the same tail
            own = RNG(Hair.seed(w.name == "f8" ? "f8 plaited" : w.name) ^ 0x5A5A_0F0F_3C3C)
        }
        func noise(_ p: V3) -> Float {
            let i = V3(p.x.rounded(.down), p.y.rounded(.down), p.z.rounded(.down)), f0 = p - i, f = f0 * f0 * (V3(3, 3, 3) - 2 * f0)
            func h(_ a: Float, _ b: Float, _ c: Float) -> Float {
                let q = sin((i.x + a) * 127.1 + (i.y + b) * 311.7 + (i.z + c) * 74.7) * 43758.547
                return q - q.rounded(.down)
            }
            func e(_ c: Float) -> Float { mix(mix(h(0, 0, c), h(1, 0, c), f.x), mix(h(0, 1, c), h(1, 1, c), f.x), f.y) }
            return mix(e(0), e(1), f.z)
        }
        func tangent(_ d: V3, _ n: V3) -> V3 {
            let t = d - n * simd_dot(d, n), l = simd_length(t)
            return l > 1e-4 ? t / l : simd_normalize(simd_cross(n, V3(1, 0, 0.1)))
        }
        /// keeps a hair that is combed tight on the skull: no further off than `gap`
        func hug(_ p: inout V3, _ gap: Float) {
            let q = p - s.c, l = simd_length(q)
            if l < 1e-3 { return }
            let far = l - g.radius(q / l) - 0.001 - gap
            if far > 0 { p -= q / l * min(far, 0.006) }
        }
        func jit(_ a: Float) -> V3 { V3(r.r(-a, a), r.r(-a, a), r.r(-a, a)) }
        /// lets one strip grow from `p` towards `d` for `len` metres. `heavy`: how fast it gives way to its weight; `gap` how far above the head it must stay after its first centimetres; `each` may steer it on the way
        func grow(
            _ p0: V3, _ n: V3, _ d0: V3, len: Float, heavy: Float, gap: Float, steps: Int, body: Bool, lift: Float = 0.022,
            smoothing: Int = 11, _ each: ((inout V3, inout V3, Float) -> Bool)? = nil
        ) -> [V3] {
            var p = p0 - n * 0.0012, d = simd_normalize(d0), o = [p], path: Float = 0, rest = 0
            let patience = 2 + Int(abs(p0.x * 9100).truncatingRemainder(dividingBy: 4))
            let ds = len / Float(steps)
            o.reserveCapacity(steps + 1)
            func wide(_ q: V3) -> Float { slim == 1 ? gap : gap * mix(slim, 1, smooth(-0.02, 0.075, q.y - s.c.y)) }
            for _ in 0..<steps {
                d = simd_normalize(d + V3(0, -heavy * ds, 0))
                p += d * ds
                path += ds
                let q = g.push(p, 0.001 + wide(p) * smooth(0, lift, path), body), l = simd_length(q)
                if l > 1e-5 {
                    p += q
                    let u = q / l
                    d -= u * min(simd_dot(d, u), 0) * 0.9
                    let m = simd_length(d)
                    d = m > 1e-3 ? d / m : V3(0, -1, 0)
                }
                if body && l > 1e-4 && p.y < s.c.y - 0.11 && d.y > -0.50 { rest += 1 }
                if let f = each, !f(&p, &d, path) {
                    o.append(p)
                    break
                }
                o.append(p)
                if rest > patience { break }
            }
            if o.count < 4 { return o }
            for k in 0..<smoothing {
                var q = o
                for i in 1..<(o.count - 1) { q[i] = (o[i - 1] + o[i] * 2 + o[i + 1]) * 0.25 }
                q[1] = mix3(o[1], q[1], 0.5)
                o = q
                if k < smoothing - 2 {
                    var run: Float = 0
                    for i in 2..<o.count {
                        run += simd_distance(o[i], o[i - 1])
                        let f = g.push(o[i], 0.001 + wide(o[i]) * smooth(0, lift, run), body), l = simd_length(f)
                        if l > 1e-5 { o[i] += f * min(1, 0.003 / l) }
                    }
                }
            }
            // smoothing must not leave anything under the skin; the map of the head is coarser than the head, so what runs far keeps a few millimetres
            let far = min(gap * 0.9, 0.0045)
            for k in 0..<3 {
                var run: Float = 0
                for i in 1..<o.count {
                    run += simd_distance(o[i], o[i - 1])
                    if i > 1 { o[i] += g.push(o[i], 0.0012 + far * smooth(0.006, 0.030, run), body) }
                }
                if k < 2 {
                    var q = o
                    for i in 2..<(o.count - 1) { q[i] = (o[i - 1] + o[i] * 2 + o[i + 1]) * 0.25 }
                    o = q
                }
            }
            return o
        }
        /// the same line with `n` points at even steps
        static func even(_ p: [V3], _ n: Int) -> [V3] {
            var at: [Float] = [0]
            for i in 1..<p.count { at.append(at[i - 1] + simd_distance(p[i], p[i - 1])) }
            let L = at.last!
            if L < 1e-6 { return Array(repeating: p[0], count: n) }
            var o: [V3] = [], j = 0
            o.reserveCapacity(n)
            for i in 0..<n {
                let t = L * Float(i) / Float(n - 1)
                while j < p.count - 2 && at[j + 1] < t { j += 1 }
                o.append(mix3(p[j], p[j + 1], clampf((t - at[j]) / max(at[j + 1] - at[j], 1e-6), 0, 1)))
            }
            return o
        }
        /// strips draw together towards their tips, as hair does
        static func gather(_ l: inout [Strip], _ leaders: Int, _ much: Float, _ keep: Float = 0.35) {
            let m = min(leaders, l.count / 4)
            if m < 4 { return }
            for i in 0..<m where l[i].tone < 0 { l[i].tone = l[i].id }
            let lead = (0..<m).map { l[$0] }
            for i in m..<l.count {
                var best = 0, bd: Float = 9
                for j in 0..<m {
                    let d = simd_distance_squared(l[i].p[0], lead[j].p[0])
                    if d < bd {
                        bd = d
                        best = j
                    }
                }
                let q = lead[best], n = l[i].p.count, o = l[i].p[0] - q.p[0], k = much * (0.6 + 0.8 * l[i].id)
                l[i].tone = mix(l[i].tone < 0 ? l[i].id : l[i].tone, q.tone, 0.72)
                l[i].layer *= mix(1, 0.62, smooth(0.35, 1, bd.squareRoot() / 0.018))
                if q.p.count != n || bd > 0.0016 { continue }
                for a in 1..<n {
                    let t = Float(a) / Float(n - 1)
                    l[i].p[a] = mix3(l[i].p[a], q.p[a] + o * keep, min(k * smooth(0.05, 1, t), 0.95))
                }
            }
        }
    }

    /// everything that grows on one person, ready to draw
    static func make(_ w: Persona, _ soup: Cast.Soup, _ k: Cast.Skel, _ c: Cast) -> HairGeo? {
        let hairy = ![.scan, .bald].contains(w.style)
        if !hairy && w.beard < 0.3 { return nil }
        let s = skull(k, w), st = w.style, drapes = [.bob, .long, .wavy, .curly, .locs, .tail].contains(st), key = line(w),
            back = recede(w), G = Groom(w, s, Ground(soup, s.c, body: drapes, line: (key, back)), k)
        // roots, thrown at the skin like darts that keep their distance from each other
        var hair: [(Int, Float)] = [], sum: Float = 0, chin: [(Int, Float)] = [], csum: Float = 0
        func at(_ i: UInt32) -> (V3, V3, V2) {
            let v = soup.v[Int(i)]
            return (V3(v.px, v.py, v.pz), Geo.normal(v.n), V2(v.u, v.v))
        }
        for t in stride(from: 0, to: soup.o.count, by: 3) where soup.v[Int(soup.o[t])].aux >> 28 == 1 {
            let a = at(soup.o[t]), b = at(soup.o[t + 1]), d = at(soup.o[t + 2]), ar = simd_length(simd_cross(b.0 - a.0, d.0 - a.0))
            if hairy && max(HeadMaps.depth(key, a.2), HeadMaps.depth(key, b.2), HeadMaps.depth(key, d.2)) + back > -0.004 {
                sum += ar
                hair.append((t, sum))
            }
            if w.beard >= 0.3 && max(beard(a.2), beard(b.2), beard(d.2)) > 0.03 {
                csum += ar
                chin.append((t, csum))
            }
        }
        /// how much of a place of the skin goes along when the mouth opens: a beard does the same
        let chinBones = Set(
            k.name.indices.filter { i in
                var j = i
                while j >= 0 {
                    if j == k.at("MJaw") { return true }
                    let q = k.parent[j]
                    if q == j { break }
                    j = q
                }
                return false
            })
        func jawed(_ i: UInt32) -> Float {
            var s: Float = 0
            for j in 0..<4 where chinBones.contains(Int(soup.sk[Int(i) * 8 + j])) { s += Float(soup.sk[Int(i) * 8 + 4 + j]) / 255 }
            return s
        }
        func pick(_ l: [(Int, Float)], _ total: Float) -> Root {
            var lo = 0, hi = l.count - 1
            let q = G.r.f() * total
            while lo < hi {
                let m = (lo + hi) / 2
                if l[m].1 < q { lo = m + 1 } else { hi = m }
            }
            let t = l[lo].0
            var x = G.r.f(), y = G.r.f()
            if x + y > 1 {
                x = 1 - x
                y = 1 - y
            }
            let z = 1 - x - y, a = at(soup.o[t]), b = at(soup.o[t + 1]), d = at(soup.o[t + 2])
            var p = a.0 * z
            p += b.0 * x
            p += d.0 * y
            var n = a.1 * z
            n += b.1 * x
            n += d.1 * y
            var u = a.2 * z
            u += b.2 * x
            u += d.2 * y
            return Root(
                p: p, n: simd_normalize(n), uv: u, in1: 1,
                jaw: min(jawed(soup.o[t]) * z + jawed(soup.o[t + 1]) * x + jawed(soup.o[t + 2]) * y, 1))
        }
        func darts(_ l: [(Int, Float)], _ total: Float, _ want: Int, _ even: Float = 0.62, _ ok: (inout Root) -> Bool) -> [Root] {
            if l.isEmpty { return [] }
            let gap = (total * 0.5 / Float(want)).squareRoot() * even
            var grid: [SIMD3<Int32>: [V3]] = [:], out: [Root] = [], tries = 0
            out.reserveCapacity(want)
            while out.count < want && tries < want * 7 {
                tries += 1
                var q = pick(l, total)
                if !ok(&q) { continue }
                let c = SIMD3<Int32>(
                    Int32((q.p.x / gap).rounded(.down)), Int32((q.p.y / gap).rounded(.down)), Int32((q.p.z / gap).rounded(.down)))
                var near = false
                if tries < want * 5 {
                    search: for a in Int32(-1)...1 {
                        for b in Int32(-1)...1 {
                            for d in Int32(-1)...1 {
                                if let h = grid[c &+ SIMD3(a, b, d)] {
                                    for z in h where simd_distance_squared(z, q.p) < gap * gap {
                                        near = true
                                        break search
                                    }
                                }
                            }
                        }
                    }
                }
                if near { continue }
                grid[c, default: []].append(q.p)
                out.append(q)
            }
            return out
        }
        /// inside the hairline, which frays: 1 from about a centimetre in
        func inside(_ q: inout Root) -> Bool {
            let d = HeadMaps.depth(key, q.uv) + back + (G.noise(q.p * 150) - 0.5) * 0.007 + (G.noise(q.p * 420) - 0.5) * 0.006
            q.in1 = smooth(-0.002, 0.016, d)
            return G.r.f() < q.in1 * 1.15 - 0.04
        }
        if hairy {
            style(
                G, { n, e in darts(hair, sum, n, e, inside) },
                { n, a, b in
                    darts(hair, sum, n, 0.4) { q in
                        let d = HeadMaps.depth(key, q.uv) + back
                        q.in1 = smooth(-0.002, 0.012, d)
                        return d > a && d < b
                    }
                })
        }
        if hairy && st != .locs { feather(G, Skin(soup.v, soup.o)) }
        if w.beard >= 0.3 {
            whiskers(
                G,
                darts(chin, csum, Int(1500 + 2300 * w.beard), 0.55) { q in
                    let m = beard(q.uv) + (G.noise(q.p * 170) - 0.5) * 0.25
                    q.in1 = clampf(m, 0, 1)
                    return G.r.f() < smooth(0.05, 0.55, m)
                })
        }
        if G.long.isEmpty && G.short.isEmpty && G.beard.isEmpty && G.locks.isEmpty { return nil }
        return HairGeo(G, s, k)
    }

    /// Even parting strips and the axes of curls can start at the forehead.
    private static func feather(_ g: Groom, _ skin: Skin) {
        let key = line(g.w), back = recede(g.w)
        var fine = RNG(seed(g.w.name) ^ 0xEA73_1221)
        let split = [.bob, .long, .wavy, .curly, .bun, .tail].contains(g.w.style) && Wardrobe.hatY(g.w) > 1
        var wisps: [Strip] = []
        func trim(_ strips: inout [Strip]) {
            for i in strips.indices where strips[i].w > 0.0015 {
                let p = strips[i].p[0]
                let offset = SIMD3<Float16>(p - g.s.c)
                guard let uv = skin.uv(g.s.c + V3(offset)) else { continue }
                let d = HeadMaps.depth(key, uv) + back
                let bay = smooth(0.031, 0.057, abs(p.x)) * smooth(0.04, 0.07, p.z - g.s.c.z)
                let depth = d - 0.004 * bay - 0.003 * g.noise(p * 95)
                if depth > 0.024 { continue }
                var q = strips[i]
                let dense = smooth(0, 0.016, depth), thick = smooth(0.016, 0.024, depth)
                q.w = mix(fine.r(0.0007, 0.00145) * mix(0.6, 1, dense), q.w, thick)
                q.show *= mix(0.28, 1, dense)
                q.soft = max(q.soft, 0.7 * (1 - thick))
                q.fill *= thick
                if q.look != .coil && q.look != .lock {
                    q.n = min(q.n, 1 + Int(dense * 2 + Float(q.n) * thick))
                }
                if q.look == .lock { q.coil *= mix(0.42, 1, dense) }
                strips[i] = q
                // Split only the exposed first few centimetres. The hidden length needs no extra rows.
                if !split || depth > 0.016 || q.p.count < 10 || p.z < g.s.c.z { continue }
                let axis = simd_normalize(q.p[1] - p + V3(0, 0.00001, 0))
                let across = simd_cross(q.root, axis)
                for side in [Float(-1), 1] {
                    var f = Strip()
                    f.id = fine.f()
                    f.look = .single
                    f.root = q.root
                    f.n = 1
                    f.w = fine.r(0.0005, 0.00095)
                    f.tip = 0.12
                    f.show = q.show
                    f.tone = q.tone < 0 ? q.id : q.tone
                    let end = fine.r(1.1, 2.8)
                    for j in 0..<4 {
                        let t = Float(j) / 3, u = t * end, k = Int(u)
                        let a = mix3(q.p[k], q.p[k + 1], u - Float(k))
                        f.p.append(a + across * (side * (0.0009 + t * 0.002)) + q.root * (0.0008 + t * 0.001))
                    }
                    if !f.p.contains(where: { g.g.overFace($0, 0.006, 0.055) }) { wisps.append(f) }
                }
            }
        }
        trim(&g.long)
        trim(&g.short)
        trim(&g.locks)
        g.short.append(contentsOf: wisps)
    }

    private static func whiskers(_ G: Groom, _ roots: [Root]) {
        let w = G.w
        var fine = RNG(seed(w.name) ^ 0x7354_63DA)
        for q in roots {
            let e = G.s.c.y - 0.022, x = q.p.x, up = q.uv.y < 0.407 && abs(q.uv.x - 0.5) < 0.058, low = smooth(e - 0.095, e - 0.125, q.p.y),
                mid = smooth(0.030, 0.012, abs(x))
            var o = Strip()
            o.look = .stub
            o.id = G.r.f()
            o.jaw = q.jaw
            let a = abs(q.uv.x - 0.5), y = q.uv.y + a * 0.30
            let cheek = (y - 0.377 + 0.10 * smooth(0.165, 0.205, a)) * 0.49
            let under = (0.522 - y) * 0.49
            let fade = up ? 1 : smooth(0, 0.012, min(cheek, under) + fine.r(-0.001, 0.001))
            o.n = fade * q.in1 < 0.35 ? 1 : 2
            o.w = G.r.r(0.0009, 0.00119) * (o.n == 1 ? 0.55 : 1)
            o.tip = 0.06
            o.dark = 0.75
            var len =
                (up ? 0.0060 : mix(0.0055, 0.014, max(mid, 0.35 * low))) * (0.45 + 1.25 * w.beard) * G.r.r(0.55, 1.15)
                * (0.35 + 0.65 * q.in1)
            len *= mix(0.35, 1, fade)
            // Shorten the moustache before its tips can reach the upper lip.
            if up {
                let rim = 0.407 - 0.0205 * pow(max(0, 1 - pow(a / 0.051, 1.35)), 1 / 1.35)
                len = min(len, (rim - q.uv.y) * 0.50)
            }
            let flow: V3 = up ? V3(x * 22, -0.75, 0.15) : V3(-x * 3 * low, mix(-0.9, -0.2, low), mix(-0.30, 0.75, max(mid, low)))
            let d = q.n * (up ? 0.45 : 0.62) + G.tangent(flow, q.n) * 0.8 + G.jit(0.28)
            o.layer = G.r.r(0.5, 1)
            o.root = q.n
            if len < 0.001 || !fine.chance(fade) { continue }
            var p = q.p - q.n * 0.00032, v = simd_normalize(d)
            for _ in 0..<4 {
                o.p.append(p)
                p += v * len / 3
                v = simd_normalize(v + V3(0, -0.16, 0) - q.n * 0.10)
            }
            G.beard.append(o)
            // Keep the mass at the chin with pairs growing in the same direction.
            if fine.chance(0.50 * q.in1 * fade) {
                let across = G.tangent(V3(1, 0, 0), q.n) * fine.r(-0.0013, 0.0013)
                let scale = fine.r(0.65, 0.97)
                let start = o.p[0]
                o.p = o.p.map { start + across + ($0 - start) * scale }
                o.id = fine.f()
                G.beard.append(o)
            }
        }
    }

    /// a curl that swings out all alone looks as if it floated beside the head: such strips are left away, and only single hairs stand off
    private static func company(_ l: [Strip]) -> [Strip] {
        let h: Float = 0.016
        func at(_ p: V3) -> SIMD3<Int32> {
            SIMD3(Int32((p.x / h).rounded(.down)), Int32((p.y / h).rounded(.down)), Int32((p.z / h).rounded(.down)))
        }
        var full: [SIMD3<Int32>: Float] = [:]
        for q in l where q.look != .single {
            for i in 1..<q.p.count { full[at(q.p[i]), default: 0] += simd_distance(q.p[i], q.p[i - 1]) * q.w }
        }
        func round(_ p: V3) -> Float {
            let c = at(p)
            var s: Float = 0
            for x in Int32(-1)...1 { for y in Int32(-1)...1 { for z in Int32(-1)...1 { s += full[c &+ SIMD3(x, y, z)] ?? 0 } } }
            return s
        }
        return l.filter { q in
            if q.look == .single { return true }
            let n = q.p.count, own = (1..<n).reduce(Float(0)) { $0 + simd_distance(q.p[$1], q.p[$1 - 1]) * q.w } / Float(n)
            var lone = 0
            for i in stride(from: n / 3, to: n, by: 2) where round(q.p[i]) < own * 9 + 0.0042 { lone += 1 }
            return lone * 2 * 4 < n
        }
    }

    /// Give each hanging loc room on both sides. The ends can drift further than the roots.
    private static func separate(_ g: Groom) {
        var loose = RNG(seed(g.w.name) ^ 0x37DA_1835)
        var locs: [Strip] = []
        for var q in g.long {
            let a = q.p[0]
            if locs.contains(where: { simd_distance_squared($0.p[0], a) < 0.013 * 0.013 }) { continue }
            let cross = loose.chance(0.16), sway = loose.r(-0.018, 0.018)
            for j in 1..<q.p.count {
                let t = Float(j) / Float(q.p.count - 1), d = q.p[j] - g.s.c
                let out = simd_normalize(V3(d.x, 0, d.z + 0.0001))
                let lift: Float = cross ? 0.014 * sin(.pi * t) : 0
                q.p[j] += (out * lift + V3(out.z, 0, -out.x) * (sway * t)) * smooth(0.10, 0.4, t)
            }
            locs.append(q)
        }
        // Push across the other strand, even when its nearest point lies between rows.
        for _ in 0..<4 {
            let old = locs
            for i in old.indices {
                let q = old[i]
                for m in 1..<q.p.count {
                    let p = q.p[m]
                    var move = V3.zero
                    for j in old.indices where j != i {
                        let other = old[j], room = (q.w + other.w) * 0.5 + 0.003
                        var gap = room, delta = V3.zero
                        for k in 1..<other.p.count {
                            let a = other.p[k - 1], v = other.p[k] - a, d = p - a
                            if simd_length_squared(d) > 0.04 * 0.04 { continue }
                            let diff = d - v * clampf(simd_dot(v, d) / max(1e-10, simd_length_squared(v)), 0, 1)
                            let l = simd_length(diff)
                            if l < gap {
                                gap = l
                                delta = diff
                            }
                        }
                        move += delta * ((room - gap) / max(gap, 0.0001))
                    }
                    var z = p + move * min(0.46, 0.003 / max(simd_length(move), 0.0001))
                    z += g.g.push(z, 0.004, true)
                    locs[i].p[m] = z
                }
            }
        }
        g.long = locs
        // Fine hairs converge from the four sides of a small square of scalp.
        for q in locs {
            let a = q.p[0], b = q.p[1]
            let x = g.tangent(V3(1, 0, 0), q.root), y = simd_cross(x, q.root)
            for i in 0..<8 {
                let side = i % 2 == 0 ? x : y, across = i % 2 == 0 ? y : x
                let off = side * (i % 4 < 2 ? 0.005 : -0.005) + across * loose.r(-0.005, 0.005)
                var f = Strip()
                f.id = loose.f()
                f.look = .stub
                f.n = 2
                f.w = 0.00125
                f.root = q.root
                f.tone = q.id
                f.p = [a + off + q.root * 0.001, a + off * 0.68 + q.root * 0.002, mix3(a, b, 0.22) + off * 0.3, mix3(a, b, 0.54)]
                g.short.append(f)
            }
            let tip = q.p.last!, along = simd_normalize(tip - q.p[q.p.count - 2])
            for _ in 0..<3 {
                let spread = g.tangent(V3(loose.r(-1, 1), loose.r(-1, 1), loose.r(-1, 1)), along) * loose.r(0.001, 0.004)
                var f = Strip()
                f.id = loose.f()
                f.look = .single
                f.n = 1
                f.w = 0.00055
                f.root = q.root
                f.tone = q.id
                f.p = [
                    tip - along * 0.008, tip - along * 0.003 + spread * 0.4, tip + spread * 0.7,
                    tip + along * loose.r(0.002, 0.009) + spread
                ]
                g.short.append(f)
            }
        }
    }

    // MARK: the styles
    private static func style(_ G: Groom, _ roots: (Int, Float) -> [Root], _ edge: (Int, Float, Float) -> [Root]) {
        let w = G.w, s = G.s, st = w.style, male = !w.female, hat = Wardrobe.hatY(w), side: Float = G.own.chance(0.5) ? 1 : -1,
            thickness: Float = male ? 1 : 1.05
        /// roots under a hat do not grow; just below its rim hair is pressed flat
        func covered(_ q: V3) -> Bool { hat < 1 && Wardrobe.under(w, q - s.c) > 0.008 }
        // under the band of headphones, and just below a hat
        let band = w.outfit.contains { $0.kind == .phones }
        func press(_ q: V3) -> Float {
            if band {
                let z = q.z - (s.c.z + (w.female ? -0.005 : -0.002)), y = q.y - (s.c.y - 0.028)
                return mix(0.08, 1, min(y > 0 ? smooth(0.011, 0.034, abs(z)) : 1, smooth(0.036, 0.052, simd_length(V2(z, y)))))
            }
            return hat < 1 ? mix(0.12, 1, smooth(0, -0.035, Wardrobe.under(w, q - s.c))) : 1
        }
        // the parting: from the hairline to the whorl at the back of the crown
        let where_ = G.own.f(),
            part =
                side
                * (st == .part
                    ? G.own.r(0.022, 0.040)
                    : (where_ < 0.30 ? G.own.r(0, 0.005) : (where_ < 0.80 ? G.own.r(0.014, 0.032) : G.own.r(0.036, 0.047)))),
            u0 = simd_normalize(V3(part, 0.075, 0.062)), whorl = simd_normalize(V3(part * 0.5, 0.080, -0.058))
        func along(_ u: V3) -> V3 {
            let z = clampf(u.z, whorl.z, u0.z), t = (z - whorl.z) / (u0.z - whorl.z), x = mix(whorl.x, u0.x, t)
            return V3(x, max(1 - z * z - x * x, 0).squareRoot(), z)
        }
        /// away from the parting, and round the whorl behind it
        func fall(_ u: V3, _ n: V3) -> V3 {
            let q = along(u)
            var d = u - q
            let l = simd_length(d)
            d = l > 1e-3 ? d / l : V3(u.x > q.x ? 1 : -1, 0, 0)
            if u.z > whorl.z + 0.02 {
                d = V3(u.x > q.x ? 1 : -1, 0, 0) * smooth(whorl.z, whorl.z + 0.25, u.z) + d * (1 - smooth(whorl.z, whorl.z + 0.25, u.z))
            }
            let low = smooth(0.45, -0.25, u.y), behind = smooth(0.05, -0.55, u.z)
            d = mix3(d, V3(d.x * mix(1, 0.15, behind), -1, 0), low)
            return G.tangent(d, n)
        }
        func layer(_ u: V3) -> Float { clampf(0.74 * smooth(-0.95, 0.72, u.y) + 0.26 * G.r.f(), 0, 1) }
        func finish(_ o: inout Strip, _ p: [V3], _ rows: Int) -> Bool {
            if p.count < 3 { return false }
            o.p = Groom.even(p, rows)
            return true
        }
        // Keep each style's darts and draw order, including tied hair which grows towards the knot.
        func edgeStrip(_ q: Root) -> Strip {
            var o = Strip()
            o.id = G.r.f()
            o.root = q.n
            o.layer = G.r.r(0.7, 1)
            o.look = .stub
            o.w = G.r.r(0.0010, 0.00148) * mix(0.55, 1, q.in1)
            o.n = q.in1 < 0.45 ? 1 : 2
            o.tip = 0.12
            o.dark = 0.80
            o.show = mix(st == .curly ? 0.30 : 0.40, 1, q.in1)
            return o
        }
        func combBack(_ list: [Root]) {
            for q in list {
                let u = simd_normalize(q.p - s.c)
                if u.y < -0.1 { continue }
                var o = edgeStrip(q)
                let dir = fall(u, q.n) * 0.55 + V3(0, 0, -1.0), up = 0.001 + 0.006 * G.r.f()
                let p = G.grow(
                    q.p, q.n, G.tangent(dir, q.n) + q.n * G.r.r(0.08, 0.22) + G.jit(0.08), len: G.r.r(0.022, 0.050), heavy: 5, gap: up,
                    steps: 12, body: false, lift: 0.03
                ) { p, _, _ in
                    G.hug(&p, up + 0.004)
                    return true
                }
                if p.contains(where: { G.g.overFace($0, 0.004) }) { continue }
                if finish(&o, p, 4) { G.short.append(o) }
            }
        }
        /// single hairs that stand off from the rest. They start well inside the hair, and none may hang over the face
        func stray(
            _ list: [Root], _ rows: Int, _ len: ClosedRange<Float>, _ lift: Float, into long: Bool, _ stop: Float = -9, tight: Bool = false,
            _ dir: (Root, V3) -> V3
        ) {
            for q in list where !covered(q.p) && q.in1 >= 0.999 {
                let u = simd_normalize(q.p - s.c)
                var o = Strip()
                o.look = .single
                o.w = G.r.r(0.00035, 0.0006)
                o.n = 1
                o.tip = 0.4
                o.id = G.r.f()
                o.layer = 1
                o.root = q.n
                o.dark = 0.9
                let l = G.r.r(len.lowerBound, len.upperBound), bend = G.jit(0.9), a = G.r.f() * 6.28
                let p = G.grow(
                    q.p, q.n, dir(q, u) + q.n * lift + G.jit(tight ? 0.10 : 0.25), len: l, heavy: tight ? 0 : (long ? 14 : 3),
                    gap: tight ? 0.003 : (long ? G.r.r(0.004, 0.012) : 0.002), steps: 14, body: long, smoothing: 1
                ) { p, d, x in
                    d = simd_normalize(d + bend * 0.10 * sin(x * 60 + a))
                    if tight { G.hug(&p, 0.0055) }
                    return p.y > stop
                }
                if p.contains(where: { G.g.overFace($0, 0.002, 0.075) }) { continue }
                if finish(&o, p, rows) { if long { G.long.append(o) } else { G.short.append(o) } }
            }
        }

        switch st {
        case .buzz, .sides:
            let buzz = st == .buzz, n = buzz ? 5200 : 3000
            for q in roots(n, 0.6) where !covered(q.p) {
                var o = Strip()
                let nape = smooth(-0.045, -0.075, q.p.y - s.c.y) * smooth(-0.02, -0.05, q.p.z - s.c.z),
                    deep = HeadMaps.depth(Hair.line(w), q.uv)
                o.show = mix(0.55, 1, q.in1) * mix(1, smooth(-0.002, 0.022, deep), nape)
                if G.r.f() > o.show + 0.25 { continue }
                o.look = .stub
                o.n = 5
                o.w = G.r.r(0.0022, 0.0034) * mix(0.6, 1, q.in1)
                o.tip = 0.5
                o.id = G.r.f()
                o.tone = 0.35 + 0.3 * G.noise(q.p * 40) + 0.1 * o.id
                o.root = q.n
                o.dark = 0.85
                o.layer = G.r.r(0.7, 1)
                let top = smooth(0, 0.09, q.p.y - s.c.y),
                    len =
                        (buzz ? mix(0.0032, 0.0058, top) : mix(0.006, 0.013, smooth(-0.05, 0.05, q.p.y - s.c.y))) * G.r.r(0.7, 1.15)
                        * mix(0.5, 1, q.in1), u = simd_normalize(q.p - s.c),
                    ring = simd_normalize(u - whorl * simd_dot(u, whorl) + V3(0, 1e-4, 0)),
                    down = mix3(
                        buzz ? V3(side * 0.2, -0.7 * (1 - top), 0.6 * top + 0.1) : V3(0, -1, -0.35),
                        ring + simd_cross(whorl, ring) * side * 0.8, smooth(0.72, 0.94, simd_dot(u, whorl)))
                var v = simd_normalize(q.n * (buzz ? 0.75 : 0.35 * press(q.p)) + G.tangent(down, q.n) * 0.8 + G.jit(0.22)),
                    p = q.p - q.n * 0.0004
                for _ in 0..<4 {
                    o.p.append(p)
                    p += v * len / 3
                    v = simd_normalize(v - q.n * 0.10)
                }
                G.short.append(o)
            }
        case .crop, .part, .quiff, .swept, .pixie:
            let N = [.crop: 3900, .part: 3300, .quiff: 3400, .swept: 2300, .pixie: 2700][st]!,
                rows = st == .swept ? 9 : (st == .crop ? 6 : 7)
            var out: [Strip] = []
            for q in roots(N, 0.62) where !covered(q.p) {
                let u = simd_normalize(q.p - s.c), top = smooth(0.18, 0.72, u.y), front = smooth(0.15, 0.7, u.z) * top,
                    tuft = V3(G.noise(q.p * 75) - 0.5, G.noise(q.p * 75 + V3(9, 0, 0)) - 0.5, G.noise(q.p * 75 + V3(0, 9, 0)) - 0.5) * 2,
                    pr = press(q.p)
                var o = Strip()
                o.id = G.r.f()
                o.root = q.n
                o.layer = G.r.f()
                o.w = G.r.r(0.0044, 0.0068) * mix(0.45, 1, q.in1) * mix(male && st != .swept ? 0.72 : 1, 1, top)
                o.n = st == .crop ? 7 : 6
                o.tip = 0.30
                o.dark = 0.82
                o.tone = 0.28 + 0.34 * G.noise(q.p * 55) + 0.16 * o.id
                o.soft = 1 - q.in1
                o.show = mix(0.55, 1, q.in1)
                var len: Float = 0.02, d = q.n, heavy: Float = 4, gap: Float = 0.002
                let
                    lying =
                        mix(0.0075, 0.024, smooth(-0.050, 0.045, q.p.y - s.c.y))
                        * G.r.r(0.8, 1.2) /* the back and the sides, clipped shorter towards the neck */, nape = smooth(-0.35, -0.75, u.y)
                switch st {
                case .crop:
                    // round the whorl at the back of the crown, from there forwards and down
                    let round1 = simd_normalize(u - whorl * simd_dot(u, whorl) + V3(0, 1e-4, 0)), turn = simd_cross(whorl, round1) * side
                    len = mix(lying, 0.036 * G.r.r(0.70, 1.12), top)
                    d =
                        q.n * mix(0.07, 0.36, top)
                        + G.tangent(
                            mix3(
                                V3(side * 0.30, -0.9 * (1 - top), mix(-0.20, 0.65, top)), round1 + turn * 0.7,
                                smooth(0.70, 0.93, simd_dot(u, whorl))), q.n) + tuft * mix(0.06, 0.34, top)
                    heavy = 13
                    gap = 0.001 + 0.007 * o.layer * top
                case .part:
                    len = mix(lying, 0.066 * G.r.r(0.8, 1.08), smooth(0.35, 0.80, u.y))
                    d = q.n * mix(0.08, 0.55, top) + fall(u, q.n) * 1.0 + V3(0, 0, u.z > 0.3 ? 0.15 : -0.25) + tuft * mix(0.06, 0.16, top)
                    heavy = 9
                    gap = 0.0015 + 0.011 * o.layer * top
                case .quiff:
                    len = mix(lying, 0.050 * (0.75 + 0.55 * front) * G.r.r(0.8, 1.1), top)
                    d =
                        q.n * mix(0.07, 0.72, top * (0.35 + 0.65 * front))
                        + G.tangent(V3(side * 0.34, -0.9 * (1 - top), -0.85 * mix(0.35, 1, top)), q.n) + tuft * mix(0.10, 0.22, top)
                    heavy = 10
                    gap = 0.0015 + 0.012 * o.layer * top
                case .swept:
                    len = mix(0.070, 0.125, top) * G.r.r(0.75, 1.08) * mix(1, 0.6, nape)
                    d = q.n * mix(0.08, 0.24, top) + G.tangent(V3(u.x * 0.35, -0.55 * (1 - top), -1), q.n) + tuft * 0.08
                    heavy = 14
                    gap = 0.002 + 0.008 * o.layer * mix(0.5, 1, top)
                default:
                    len = mix(0.040, 0.075, top) * G.r.r(0.75, 1.08) * mix(1, 0.65, nape)
                    d =
                        q.n * mix(0.16, 0.42, top)
                        + G.tangent(V3(side * 0.55 * top + u.x * 0.3, -0.75 * (1 - top) - 0.1, mix(-0.25, 0.65, top)), q.n) + tuft * 0.16
                    heavy = 9
                    gap = 0.002 + 0.011 * o.layer
                }
                // faded towards the ears and the neck
                if male && st != .swept {
                    let cut = smooth(-0.100, 0.015, q.p.y - s.c.y)
                    o.show *= mix(0.72, 1, cut)
                    o.w *= mix(0.80, 1, cut)
                    o.tone = mix(min(o.tone, 0.30), o.tone, cut)
                    o.dark = mix(0.62, 0.82, cut)
                }
                len *= mix(0.45, 1, q.in1)
                gap *= pr
                d = mix3(G.tangent(d, q.n), d, pr) + G.jit(0.09)
                if hat < 1 { len = min(len, mix(0.030, 0.12, smooth(0, -0.05, Wardrobe.under(w, q.p - s.c)))) }
                let brow = s.c.y - 0.006, tight = st == .swept || (st == .pixie && u.y < 0.4)
                let p = G.grow(q.p, q.n, d, len: len, heavy: heavy, gap: gap, steps: 14, body: false, lift: 0.012, smoothing: 4) {
                    p, _, _ in
                    if tight { G.hug(&p, gap + 0.003) }
                    return !(male == false && p.z > s.c.z + 0.05 && p.y < brow)
                }
                if male && p.contains(where: { G.g.overFace($0, 0.012, 0.050) }) { continue }
                if finish(&o, p, rows) { out.append(o) }
            }
            Groom.gather(&out, st == .crop ? 340 : 300, st == .crop ? 0.42 : 0.46, 0.50)
            if male { out.removeAll { $0.p.contains { G.g.overFace($0, 0.012, 0.048) } } }
            G.long = out
            stray(roots(70, 0.4), 4, 0.012...0.026, 0.5, into: false) { q, u in
                G.tangent(V3(side * 0.3, 0.2, st == .crop ? 0.4 : -0.6), q.n)
            }
        case .curlyShort:  // loose curls of a few centimetres, each a corkscrew of its own
            let rows = 13
            for q in roots(2700, 0.6) where !covered(q.p) {
                let u = simd_normalize(q.p - s.c), top = smooth(0.1, 0.75, u.y), pr = press(q.p)
                var o = Strip()
                o.id = G.r.f()
                o.root = q.n
                o.layer = G.r.f()
                o.look = .wavy
                o.tip = 0.12
                o.w = G.r.r(0.0036, 0.0058) * mix(0.45, 1, q.in1)
                o.n = 6
                o.soft = 1 - q.in1
                o.fill = 0.55 * smooth(0.15, 0.8, q.in1)
                o.dark = 0.55
                o.deep = 0.58
                let len = 0.056 * mix(0.50, 1, top) * G.r.r(0.75, 1.1) * mix(0.45, 1, q.in1),
                    d =
                        mix3(
                            G.tangent(V3(0, -1, 0.1), q.n),
                            q.n * mix(0.45, 0.9, top) + G.tangent(V3(side * 0.4, -0.6 * (1 - top), 0.5), q.n) * 0.8, pr) + G.jit(0.35),
                    line = Groom.even(
                        G.grow(
                            q.p, q.n, d, len: len, heavy: 9, gap: (0.001 + 0.010 * o.layer * top) * pr, steps: 12, body: false, lift: 0.015,
                            smoothing: 2), rows), wave = 0.024 * G.r.r(0.8, 1.3),
                    amp: Float = 0.0050 * G.r.r(0.7, 1.2) * mix(0.6, 1, q.in1), hand: Float = o.id > 0.5 ? 1 : -1, ph = G.r.f() * 6.28
                for i in 0..<rows {
                    let t = Float(i) / Float(rows - 1),
                        dir = simd_normalize(line[min(i + 1, rows - 1)] - line[max(i - 1, 0)] + V3(0, -1e-5, 0)),
                        out = G.tangent(line[i] - s.c, dir), across = simd_cross(dir, out), f = len * t / wave * 6.283 * hand + ph,
                        radial = out * cos(f) + across * sin(f), a = amp * smooth(0, 0.3, t)
                    o.p.append(line[i] + radial * a + out * a * 0.7)
                    o.out.append(simd_normalize(radial * 0.85 + out * 0.45))
                }
                if o.p.contains(where: { G.g.overFace($0, 0.012, 0.050) }) { continue }
                G.long.append(o)
            }
        case .afroShort, .afro:
            let N = [.afroShort: 3000, .afro: 2400][st]!, rows = st == .afro ? 7 : 5
            for q in roots(N, 0.6) where !covered(q.p) && q.in1 > 0.30 {
                let u = simd_normalize(q.p - s.c), top = smooth(0.1, 0.75, u.y), pr = press(q.p)
                var o = Strip()
                o.id = G.r.f()
                o.root = q.n
                o.layer = G.r.f()
                o.tip = 0.75
                o.look = st == .curlyShort ? .ringlet : .coil
                let full = mix(0.5, 1, q.in1)
                let len: Float =
                    (st == .afro ? 0.086 * mix(0.78, 1, top) : (st == .afroShort ? 0.024 * mix(0.75, 1, top) : 0.052 * mix(0.55, 1, top)))
                    * G.r.r(0.80, 1.06) * mix(0.35, 1, q.in1) * mix(st == .afro || band ? 0 : 1, 1, pr)
                o.w = (st == .afro ? 0.024 : (st == .afroShort ? 0.012 : 0.011)) * G.r.r(0.8, 1.15) * full
                o.n = max(1, Int(len / (st == .curlyShort ? 0.021 : 0.0085) + 0.5))
                o.dark = st == .afro ? 0.42 : 0.60
                // one round shape takes the light, not every tuft for itself
                let d =
                    mix3(G.tangent(V3(0, -1, 0.1), q.n), q.n, pr * (st == .curlyShort ? 0.75 : 1)) + G.jit(st == .curlyShort ? 0.6 : 0.38)
                let p = G.grow(q.p, q.n, d, len: len, heavy: st == .curlyShort ? 5 : 0.6, gap: 0, steps: 10, body: false, smoothing: 1)
                if finish(&o, p, rows) {
                    let away = simd_normalize(o.p[rows - 1] - s.c + V3(0, 0.02, 0.01))
                    o.out = Array(repeating: away, count: rows)
                    o.show = mix(0.5, 1, q.in1)
                    G.long.append(o)
                }
            }
        case .curly:
            G.hang = 2
            let comb = Comb(covered: covered, press: press, fall: fall, along: along, side: side, hat: hat < 1),
                top: [Root] =
                    hat > 1
                    ? (0..<240).map { i in
                        let u = simd_normalize(
                            along(V3(0, 0, mix(whorl.z, u0.z, (Float(i) + G.r.f()) / 240))) + V3(G.r.r(-0.14, 0.14), 0, 0))
                        return Root(p: s.c + u * (G.g.radius(u) + 0.0004), n: u, uv: V2(0.5, 0.1), in1: 1)
                    } : []
            // under a helmet the curls are pressed flat, but what is long comes out below its rim, round the back from ear to ear
            let spill: [Root] =
                w.outfit.contains { $0.kind == .helmet }
                ? (0..<230).map { i in
                    let a = Float.pi + (Float(i) + G.r.f() - 115) / 115 * 1.85, r = G.r.r(0.092, 0.116), x = sin(a) * r,
                        z = cos(a) * r * 1.28, y = -0.05 - Wardrobe.under(w, V3(x, -0.05, z)) - G.r.r(0.002, 0.016)
                    return Root(p: s.c + V3(x, y, z), n: simd_normalize(V3(x, -0.030, z)), uv: V2(0.5, 0.9), in1: 1)
                } : []
            ringlets(
                G, comb, roots, crown: top,
                whorl: spill
                    + (hat > 1
                        ? (0..<26).map { i in
                            let a = Float(i) * 2.39996, r = 0.34 * (Float(i) / 26).squareRoot(),
                                c1 = simd_normalize(V3(1, 0, 0) - whorl * whorl.x),
                                u = simd_normalize(whorl + (c1 * cos(a) + simd_cross(whorl, c1) * sin(a)) * r)
                            return Root(p: s.c + u * (G.g.radius(u) + 0.0004), n: u, uv: V2(0.5, 0.1), in1: 1)
                        } : []))
            if hat > 1 { combBack(edge(760, 0, 0.030)) }
            for q in roots(900, 0.6) where !covered(q.p) && hat > 1 && q.in1 > 0.85 {
                var o = Strip()
                o.id = G.r.f()
                o.look = .wavy
                o.root = q.n
                o.layer = 0.3
                o.w = 0.00475 * mix(0.4, 1, q.in1)
                o.n = 9
                o.tip = 0.4
                o.dark = 0.6
                o.fill = 0.8
                let u = simd_normalize(q.p - s.c)
                // Take both draws before moving the filler back to keep later roots in place.
                let jitter = G.jit(0.12), length = G.r.r(0.03, 0.05)
                if HeadMaps.depth(line(w), q.uv) + recede(w) < 0.024 { continue }
                if finish(
                    &o,
                    G.grow(
                        q.p, q.n, fall(u, q.n) + jitter + q.n * 0.1, len: length, heavy: 6, gap: 0.003, steps: 10,
                        body: false), 4)
                {
                    G.short.append(o)
                }
            }
        case .bob, .long, .wavy:
            // what makes this head of hair this person's: how full, how far down, cut straight or in layers, waves tight or wide, behind an ear or not, over the shoulder or down the back
            let full1 = G.own.r(0.55, 1.12), drop: Float = G.own.r(0.215, 0.385), layered = G.own.r(0, 1), arc = G.own.r(-0.25, 0.55),
                swing = G.own.r(0.98, 1.65), bend1 = G.own.r(0.55, 1.35),
                ears = [V2(0, 0), V2(0, 0), V2(1, 0), V2(0, 1), V2(1, 1)][G.own.i(5)],
                over = [V2(0, 0), V2(1, 1), V2(1, 0), V2(0, 1)][G.own.i(4)]
            G.slim = G.own.r(0.30, 0.62)
            // whoever wears a hood or a scarf has the hair inside it
            let rows = [.bob: 18, .long: 20, .wavy: 26][st]!, N = [.bob: 1430, .long: 1430, .wavy: 1280][st]!,
                cut: Float = st == .bob ? s.c.y - s.r.y * G.own.r(1.02, 1.62) : s.c.y - drop,
                fringe = (st == .bob || st == .long) && w.female && G.own.chance(0.4) && hat > 1,
                full: Float = [.bob: 0.022, .long: 0.018, .wavy: 0.027][st]! * thickness * full1,
                base: Float = [.bob: 0.34, .long: 0.24 + drop * 0.62, .wavy: 0.24 + drop * 0.62][st]!,
                scarf = w.outfit.contains { $0.kind == .scarf },
                tucked = scarf || simd_length(G.g.push(V3(0, s.c.y - 0.105, s.c.z - 0.135), 0, true)) > 0.001
            var out: [Strip] = []
            if !tucked { G.hang = 1 }
            for q in roots(N, 0.64) where !covered(q.p) {
                let u = simd_normalize(q.p - s.c), ly = layer(u), pr = press(q.p), off = smooth(0, 0.30, simd_length(u - along(u))),
                    sd: Float = u.x > along(u).x ? 1 : -1, ph = G.noise(q.p * (st == .wavy ? 17 : 28)) * 6.5 + G.r.r(-0.3, 0.3),
                    eared = (sd > 0 ? ears.x : ears.y) > 0, ahead = (sd > 0 ? over.x : over.y) > 0 && st != .bob && u.z > -0.05
                var o = Strip()
                o.id = G.r.f()
                o.root = q.n
                o.layer = ly
                o.w = G.r.r(0.0085, 0.0125) * mix(0.35, 1, q.in1)
                o.n = max(3, Int(13 * mix(0.35, 1, q.in1)))
                o.soft = 1 - q.in1
                o.show = mix(0.6, 1, q.in1)
                o.tip = 0.012
                o.fill = ly < 0.62 ? 0.9 : 0.15
                o.dark = mix(0.45, 0.78, ly)
                var len = base * (st == .bob ? G.r.r(0.80, 1.0) : G.r.r(mix(0.95, 0.58, layered), 1.05)) * mix(0.55, 1, q.in1),
                    gap = (0.0045 + full * ly) * mix(0.35, 1, pr) * mix(0.30, 1, off),
                    d =
                        fall(u, q.n) + q.n * mix(0.10, 0.50, smooth(0.3, 0.9, u.y)) * pr * mix(0.25, 1, off)
                        + V3(0, 0, -0.42 * smooth(0.1, 0.7, u.z)) + G.jit(0.06), heavy: Float = 22
                if st == .wavy { o.look = .wavy }
                let bangs = fringe && u.z > 0.50 && abs(q.p.x) < 0.046 && u.y > 0.52
                o.bangs = bangs
                if bangs {
                    d = q.n * 0.5 + V3(q.p.x * 3, -0.25, 1)
                    len = 0.11
                    heavy = 16
                    gap = 0.004 + 0.006 * ly
                }
                let wall = s.c.z + 0.030, wide: Float = 0.070,
                    stop =
                        bangs
                        ? s.c.y - 0.012 + abs(q.p.x) * -0.15 + G.r.r(-0.006, 0.014)
                        : max(cut, scarf ? s.c.y - 0.150 : -9) + arc * abs(q.p.x) + G.r.r(-0.006, 0.006) * (1 + 2 * ly)
                            + (st == .bob ? 0.010 : 0.034) * (G.noise(q.p * 62 + V3(3, 0, 5)) - 0.35),
                    amp: Float = st == .wavy ? 0.0088 * bend1 : 0.0022 * bend1, wave: Float = st == .wavy ? 0.092 * swing : 0.16
                // the face stays free, and what is long hangs down the back
                var p = G.grow(q.p, q.n, d, len: len, heavy: heavy, gap: gap, steps: 34, body: !tucked) { p, d, x in
                    if bangs { return p.y > stop }
                    let free = smooth(0.004, 0.075, q.p.y - p.y), lim = wide * free
                    if p.z > s.c.z + 0.010 && abs(p.x) < lim {
                        p.x += (sd * lim - p.x) * 0.35
                        d = simd_normalize(d + V3(sd * 0.12, 0, -0.10))
                    }
                    if !fringe && p.y < s.c.y + 0.030 && p.y > s.c.y - 0.16 && p.z > wall {
                        p.z += (wall - p.z) * 0.22
                        d = simd_normalize(V3(d.x, d.y, min(d.z, 0) - 0.10))
                    }
                    let low = smooth(0.085, 0.17, s.c.y - p.y), lim2 = mix(0.082, 0.094, full1) - 0.014 * low
                    if abs(p.x) > lim2 {
                        p.x += (sd * lim2 - p.x) * 0.24 * low
                        d = simd_normalize(V3(d.x * (1 - 0.45 * low), d.y, d.z))
                    }
                    if eared && p.y < s.c.y + 0.022 && p.y > s.c.y - 0.085 && p.z > s.c.z - 0.012 {
                        p.z += (s.c.z - 0.012 - p.z) * 0.30
                        d = simd_normalize(V3(d.x, d.y, min(d.z, 0) - 0.12))
                    }
                    let rear = ahead ? s.c.z + 0.050 : s.c.z - 0.014
                    if ahead ? p.z < rear && p.z > s.c.z - 0.03 : p.z > rear { p.z += (rear - p.z) * (ahead ? 0.13 : 0.16) * low }
                    return p.y > stop
                }
                if !bangs && p.count > 6 {
                    let sway = G.r.r(-0.35, 0.35)
                    var m = p
                    for i in 0..<p.count {
                        let t = Float(i) / Float(p.count - 1),
                            dir = simd_normalize(p[min(i + 1, p.count - 1)] - p[max(i - 1, 0)] + V3(0, -1e-5, 0))
                        var out = V3(p[i].x - s.c.x, max(p[i].y - s.c.y, 0), p[i].z - s.c.z + 1e-4)
                        out = G.tangent(out, dir)
                        let across = simd_cross(dir, out),
                            f =
                                (s.c.y - p[i].y) / wave * 6.283 + G.noise(V3(p[i].x * 25, p[i].y * 6, p[i].z * 25)) * 7
                                + sway /* a soft wave belongs to the place, not to the strand: what lies side by side or on top of each other swings together, or it breaks up into tiles */
                        let a = amp * smooth(0.10, 0.45, t) * (0.75 + 0.5 * t) * (1 - 0.6 * smooth(0.65, 1, t))
                        m[i] = p[i] + out * (sin(f) * a * 0.72) + across * (cos(f) * a * 0.70)
                    }
                    p = m
                }
                if finish(&o, p, rows) { out.append(o) }
            }
            do {
                let own = out
                // what would be drawn through the temple keeps the way it grew
                Groom.gather(&out, st == .wavy ? 105 : 170, st == .wavy ? 0.66 : 0.52)
                for i in out.indices where out[i].p.dropFirst(2).contains(where: { simd_length(G.g.push($0, 0.0015, !tucked)) > 0.0008 }) {
                    out[i].p = own[i].p
                }
            }
            // nobody walks about with a strip across the eyes
            out.removeAll { q in
                q.p.contains {
                    ($0.y < s.c.y + (fringe ? -0.022 : 0.024) && $0.y > s.c.y - 0.13 && $0.z > s.c.z + 0.050 && abs($0.x) < 0.064)
                        || (!fringe && G.g.overFace($0, 0.010, 0.050))
                }
            }
            G.long = out
            stray(roots(110, 0.4), rows, (base * 0.30)...(base * 0.85), 0.45, into: true, max(cut, scarf ? s.c.y - 0.13 : -9) - 0.004) {
                q, u in fall(u, q.n) + V3(0, 0, -0.3 * smooth(0.1, 0.7, u.z))
            }
            for i in 0..<170 where hat > 1 {
                let a = Float(i) * 2.39996, r = 0.30 * pow(Float(i) / 170, 0.85), c1 = simd_normalize(V3(1, 0, 0) - whorl * whorl.x),
                    c2 = simd_cross(whorl, c1), u = simd_normalize(whorl + (c1 * cos(a) + c2 * sin(a)) * r)
                let away = c1 * cos(a + 0.6) + c2 * sin(a + 0.6)
                var o = Strip()
                o.id = G.r.f()
                o.root = u
                o.layer = 0.9
                o.w = 0.0095
                o.n = 11
                o.tip = 0.2
                o.dark = 0.90
                o.fill = 0.6
                if finish(
                    &o,
                    G.grow(
                        s.c + u * (G.g.radius(u) + 0.0004), u, away + u * 0.10 + V3(0, -0.2, -0.2), len: G.r.r(0.05, 0.10), heavy: 12,
                        gap: 0.002 + 0.006 * G.r.f(), steps: 12, body: false), 4)
                {
                    // Keep the tips of the whorl under the parting instead of sticking up through it.
                    if w.female && w.streetFace {
                        for j in 1...3 {
                            let ray = simd_normalize(o.p[j] - s.c)
                            o.p[j] = s.c + ray * (G.g.radius(ray) + 0.001)
                        }
                    }
                    G.short.append(o)
                }
            }
            if hat > 1 && !fringe { combBack(edge(520, 0, 0.026)) }
            // short hair on both sides of the parting, so that the skin shows as a thin line only
            if hat > 1 {
                for i in 0..<110 {
                    let t = (Float(i / 2) + G.r.f()) / 55, z = mix(whorl.z, u0.z, t), sd: Float = i % 2 == 0 ? 1 : -1
                    var u = along(V3(0, 0, z))
                    u = simd_normalize(u + V3(sd * 0.012, 0, 0))
                    let p0 = s.c + u * (G.g.radius(u) + 0.0004)
                    var o = Strip()
                    o.id = G.r.f()
                    o.root = u
                    o.layer = 1
                    o.w = 0.0085
                    o.n = 10
                    o.tip = 0.2
                    o.dark = 0.72
                    let length = G.r.r(0.05, 0.09), gap = 0.002 + 0.006 * G.r.f()
                    if w.female && w.streetFace {
                        // The roots fade out. Start under the opposite side so the full widths overlap across the part.
                        let front = smooth(0.35, 0.64, z)
                        let centre = simd_normalize(along(u) + V3(0, -0.105 * front, 0.07 * front))
                        let across = G.tangent(V3(sd, 0, -0.25 * z), centre)
                        let lift = (0.0038 + full * 0.13) * press(p0)
                        o.fill = 0.78
                        for j in 0...3 {
                            let f = Float(j) / 3
                            let ray = simd_normalize(centre + across * ((length * f * 0.78 - 0.0065) / s.r.y))
                            let height = mix(lift, gap, smooth(0.35, 1, f))
                            o.p.append(s.c + ray * (G.g.radius(ray) + height))
                        }
                        G.short.append(o)
                    } else if finish(
                        &o,
                        G.grow(p0, u, V3(sd, 0.05, -0.25 * z) + u * 0.12, len: length, heavy: 11, gap: gap, steps: 12, body: false), 4)
                    {
                        G.short.append(o)
                    }
                }
            }
        case .tail, .bun:
            // drawn tight to one place at the back of the head: a knot low in the neck, or higher up
            let old = w.age > 0.6, loose: Float = G.own.r(old ? 0.15 : 0.35, 1), parted = hat > 1 && G.own.chance(old ? 0.3 : 0.55),
                messy = st == .bun && !old && G.own.chance(0.7), rows = 14,
                high: Float =
                    st == .bun
                    ? (parted ? G.own.r(-0.040, 0.012) : G.own.r(-0.015, 0.066))
                    : (parted ? G.own.r(-0.035, 0.010) : G.own.r(-0.005, 0.060)),
                tie =
                    V3(0, s.c.y + high, s.c.z) + V3(0, 0, -G.g.radius(simd_normalize(V3(0, high, -0.1))) * (1 - high * high * 40) - 0.003),
                puff = G.own.r(0.4, 1.3)
            G.tie = tie
            G.hang = st == .tail ? 3 : 0
            var out: [Strip] = []
            /// steers a hair to the knot and keeps it on the head
            func pull(_ p: inout V3, _ d: inout V3, _ gap: Float, _ start: Float) -> Bool {
                let to = tie - p, l = simd_length(to)
                d = simd_normalize(mix3(d, to / max(l, 1e-4), parted ? mix(0.10, 0.40, smooth(0.01, 0.07, start)) : 0.35))
                G.hug(&p, gap * smooth(0.012, 0.055, l) * smooth(0, 0.03, start) + 0.0004)
                return l > 0.012
            }
            for q in roots(1500, 0.62) where !covered(q.p) {
                var o = Strip()
                o.id = G.r.f()
                o.root = q.n
                o.layer = G.r.f()
                o.w = G.r.r(0.0070, 0.0105) * mix(0.40, 1, q.in1)
                o.n = 12
                o.tip = 0.45
                o.soft = 1 - q.in1
                o.show = mix(0.55, 1, q.in1)
                o.fill = o.layer < 0.5 ? 0.9 : 0.2
                o.dark = 0.82
                o.deep = 0.70
                let L = simd_distance(q.p, tie), u = simd_normalize(q.p - s.c), up = smooth(0.35, 0.85, u.y),
                    gap: Float = 0.0010 + (0.0050 * puff + 0.0075 * loose * mix(0.35, 1, up)) * o.layer * press(q.p),
                    aim = G.tangent(tie - q.p, q.n),
                    way = parted ? mix3(aim, fall(u, q.n), 0.75 * smooth(0.25, 0.75, u.y) * smooth(-0.35, 0.10, u.z)) : aim
                if finish(
                    &o,
                    G.grow(
                        q.p, q.n, way + q.n * (0.06 + 0.42 * loose * up * (parted ? 0.5 : 1)) + G.jit(0.05 * loose), len: L * 1.55,
                        heavy: 0, gap: gap * 0.5, steps: 24, body: false, lift: 0.03, smoothing: 4, { p, d, x in pull(&p, &d, gap, x) }),
                    rows)
                {
                    out.append(o)
                }
            }
            Groom.gather(&out, 150, 0.22 + 0.16 * loose, 0.8)
            for q in edge(760, -0.001, 0.030) where !covered(q.p) {
                let u = simd_normalize(q.p - s.c)
                if u.y < -0.35 { continue }
                var o = edgeStrip(q)
                let gap = 0.0004 + 0.0022 * G.r.f()
                if finish(
                    &o,
                    G.grow(
                        q.p, q.n, G.tangent(tie - q.p, q.n) + G.jit(0.08), len: G.r.r(0.022, 0.050), heavy: 0, gap: gap * 0.5, steps: 12,
                        body: false, lift: 0.03, { p, d, x in pull(&p, &d, gap, x) }), 4)
                {
                    G.short.append(o)
                }
            }
            stray(roots(46, 0.4), rows, 0.02...0.05, 0.10, into: true, tight: true) { q, u in
                G.tangent(simd_normalize(tie - q.p) + V3(u.x * 0.5, -0.3, 0), q.n)
            }
            let curl: Float = G.own.chance(0.4) ? 0.010 : 0.002, L: Float = G.own.r(0.20, 0.36)
            // what always escapes: a few thin strands before the ears and at the temples, and short ones in the neck
            if hat > 1 {
                let long1 = G.own.r(0.06, 0.15) * loose, few = Int(3 + 9 * loose)
                var left = [few, few]
                for q in edge(900, 0.001, 0.016) {
                    let u = simd_normalize(q.p - s.c), i = u.x > 0 ? 1 : 0,
                        temple = u.z > 0.42 && abs(u.x) > 0.52 && u.y > -0.02 && u.y < 0.62, nape = u.z < -0.35 && u.y < -0.35
                    if !(temple && left[i] > 0) && !(nape && G.r.chance(0.16 + 0.3 * loose)) { continue }
                    if temple { left[i] -= 1 }
                    var o = Strip()
                    o.id = G.r.f()
                    o.root = q.n
                    o.layer = 1
                    o.look = .wavy
                    o.w = temple ? G.r.r(0.0016, 0.0048) : G.r.r(0.0010, 0.0022)
                    o.n = temple ? 7 : 4
                    o.tip = 0.3
                    o.dark = 0.9
                    o.soft = 0.6
                    o.show = 0.95
                    let sd: Float = u.x > 0 ? 1 : -1, a = G.r.f() * 6.28, amp = G.r.r(0.0010, 0.0026)
                    let p = G.grow(
                        q.p, q.n,
                        temple ? q.n * 0.45 + V3(sd * 0.5, -0.5, -0.12) + G.jit(0.2) : q.n * 0.35 + V3(sd * 0.1, -1, -0.1) + G.jit(0.35),
                        len: temple ? long1 * G.r.r(0.45, 1.1) + 0.022 : G.r.r(0.018, 0.045), heavy: 15, gap: 0.004 + 0.006 * G.r.f(),
                        steps: 16, body: false, smoothing: 2
                    ) { p, d, x in
                        p += V3(cos(x * 58 + a), 0, sin(x * 58 + a)) * amp
                        return p.y > s.c.y - 0.15
                    }
                    if p.contains(where: { G.g.overFace($0, 0.010, 0.056) }) { continue }
                    if finish(&o, p, rows) { out.append(o) }
                }
            }
            if st == .tail && G.own.chance(0.42) {  // plaited: one thick braid down the back, tied off above a short brush
                let line = Groom.even(
                    G.grow(tie, V3(0, 0, -1), V3(0, 0.25, -1), len: L * 1.05, heavy: 30, gap: 0.013, steps: 30, body: true), rows + 3)
                var o = Strip()
                o.look = .braid
                o.id = 0.4
                o.w = G.own.r(0.026, 0.032)
                o.tip = 0.55
                o.n = Int(L / 0.021)
                o.layer = 1
                o.dark = 0.95
                o.deep = 1
                o.root = V3(0, 0.3, -1)
                o.tone = 0.5
                o.p = Array(line.prefix(rows))
                out.append(o)
                let end = line[rows - 1], way = simd_normalize(end - line[rows - 3])
                for i in 0..<46 {
                    var o = Strip()
                    o.id = G.r.f()
                    o.w = 0.0062
                    o.n = 8
                    o.tip = 0.25
                    o.layer = 0.8
                    o.dark = 0.8
                    o.deep = 0.8
                    o.fill = 0.4
                    o.root = V3(0, 0.2, -1)
                    let a = Float(i) * 2.39996, r = 0.0052 * (Float(i) / 46).squareRoot(), side = V3(cos(a), 0, sin(a))
                    if finish(
                        &o,
                        G.grow(
                            end + side * r - way * 0.006, V3(0, 0, -1), way + side * 0.22, len: G.r.r(0.040, 0.062), heavy: 8, gap: 0.004,
                            steps: 10, body: true, smoothing: 1), rows)
                    {
                        out.append(o)
                    }
                }
            } else if st == .tail {
                let thick = G.own.r(0.85, 1.35), wavy1 = curl > 0.005
                for i in 0..<230 {
                    var o = Strip()
                    o.id = G.r.f()
                    if wavy1 { o.look = .wavy }
                    o.w = wavy1 ? 0.0085 : 0.010
                    o.n = 12
                    let ly = G.r.f(), a = Float(i) * 2.39996, ring = ly.squareRoot()
                    o.layer = ly
                    o.fill = ly < 0.5 ? 0.9 : 0.1
                    o.dark = 0.44
                    o.deep = 0.36
                    o.tip = 0.35
                    o.tone = 0.05 + 0.40 * G.r.f()
                    let at = tie + V3(cos(a), sin(a), 0) * 0.012 * ring * thick,
                        d = V3(cos(a) * 0.36 * ring, 0.45 + sin(a) * 0.34 * ring, -1)
                    o.root = simd_normalize(V3(cos(a) * 0.9, 0.3 + sin(a) * 0.5, -0.6))
                    if finish(
                        &o,
                        G.grow(
                            at, V3(0, 0, -1), d, len: L * G.r.r(0.72, 1), heavy: 26, gap: 0.006 + 0.026 * ring * thick, steps: 30,
                            body: true,
                            { p, _, x in
                                let c = 0.036 * thick * smooth(0, 0.05, x) * smooth(0.42, 0.08, x) * ring
                                p.x += (cos(a) * c - p.x + tie.x) * 0.20
                                if wavy1 {
                                    p.x += sin(x * 62 + a * 0.35) * 0.0030
                                    p.z += cos(x * 62 + a * 0.35) * 0.0022
                                }
                                return true
                            }), rows)
                    {
                        out.append(o)
                    }
                }
            } else {
                // the knot: a rope of hair as thick as a thumb, wound two and a half times round itself and standing further out towards its middle. Each strip lies on the rope and turns with it
                let size = (messy ? G.own.r(1.25, 1.70) : G.own.r(0.95, 1.30)) * (hat < 1 ? 0.7 : 1), rough: Float = messy ? 1 : 0.35,
                    turns: Float = messy ? 1.35 : 1.7, back = simd_normalize(V3(0, high * 6 + 0.05, -1)), e1 = V3(1, 0, 0),
                    e2 = simd_cross(back, e1), hand: Float = side, lean = G.own.r(-0.12, 0.12)
                func rope(_ t: Float) -> (V3, V3, Float) {
                    let f = t * turns * 2 * .pi * hand + 1.2, R = mix(0.0225, 0.0030, t) * size,
                        thick = mix(0.0118, 0.0088, t) * size * smooth(-0.09, 0.05, t) * (1 + 0.28 * rough * sin(t * 17 + 2)),
                        rise = (0.0085 + 0.0165 * smooth(0, 1, t)) * size
                    let c = tie + (e1 * cos(f) + e2 * sin(f) * (1 + lean)) * R + back * rise
                    return (c, simd_normalize((e2 * cos(f) - e1 * sin(f)) * hand), thick)
                }
                for i in 0..<300 {
                    var o = Strip()
                    o.id = G.r.f()
                    o.w = 0.0075 * size
                    o.n = 9
                    o.tip = 0.6
                    o.fill = 0.8
                    o.dark = 1
                    o.deep = 1
                    o.layer = 1
                    o.root = back
                    o.tone = G.r.f() * 0.5 + 0.5 * G.noise(V3(Float(i % 24), 3, 1))
                    let t0 = G.r.r(-0.06, 0.86), span = G.r.r(0.12, 0.24), a0 = Float(i) * 2.39996,
                        inner = G.r.r(0.86, 1.03) + (G.r.chance(0.35) ? rough * G.r.r(0.05, 0.42) : 0), slip = rough * G.r.r(-0.9, 0.9)
                    for m in 0..<rows {
                        let t = min(t0 + span * Float(m) / Float(rows - 1), 1), (c, along, thick) = rope(max(t, 0)),
                            x = simd_normalize(simd_cross(along, back)), y = simd_cross(x, along),
                            f = a0 + t * 13 + slip * sin(Float(m) * 0.45), n = x * cos(f) + y * sin(f)
                        o.p.append(c + n * thick * (inner + 0.10 * rough * sin(Float(m) * 0.7 + a0)))
                        o.out.append(n)
                        let out1 = simd_dot(n, back),
                            away = simd_dot(n, simd_normalize(c - tie - back * simd_dot(c - tie, back) + back * 0.001))
                        o.shade.append(
                            clampf(0.24 + 0.68 * smooth(-0.45, 0.75, out1) + 0.25 * smooth(0.6, 1, away) * (1 - max(t, 0)), 0, 1))
                    }
                    out.append(o)
                }
                // ends that slipped out of the knot
                for i in 0..<Int(10 + 34 * rough) {
                    let t = G.r.r(0.05, 0.75), (c, along, thick) = rope(t), a = Float(i) * 2.39996,
                        x = simd_normalize(simd_cross(along, back)), y = simd_cross(x, along), n = x * cos(a) + y * sin(a)
                    if simd_dot(n, back) < -0.2 { continue }
                    var o = Strip()
                    o.id = G.r.f()
                    o.look = .wavy
                    o.w = G.r.r(0.0010, 0.0038)
                    o.n = 4
                    o.tip = 0.25
                    o.layer = 1
                    o.dark = 0.9
                    o.root = n
                    o.tone = G.r.f()
                    var p = c + n * thick * 0.8, d = simd_normalize(n * G.r.r(0.3, 0.8) + along * G.r.r(0.4, 1) * hand), l: [V3] = [p]
                    let len = G.r.r(0.022, 0.050) * mix(0.7, 1, rough), turn = G.r.r(-60, 60)
                    for _ in 0..<10 {
                        p += d * len / 10
                        let q = simd_normalize(simd_cross(back, d) + V3(0, 1e-4, 0))
                        d = simd_normalize(d + q * turn * len / 10 - n * 0.08 + V3(0, -0.10, 0))
                        l.append(p)
                    }
                    if finish(&o, l, rows) { out.append(o) }
                }
            }
            G.long.append(contentsOf: out)
        case .locs:
            let rows = 16, box = G.own.chance(0.4) && w.name != "f14"
            G.slim = 0.7
            G.hang = 1
            for q in roots(box ? 270 : 240, 0.82) where !covered(q.p) {
                let u = simd_normalize(q.p - s.c), ly = layer(u), pr = press(q.p)
                var o = Strip()
                o.id = G.r.f()
                o.root = q.n
                o.look = box ? .braid : .rope
                o.w = G.r.r(0.0069, 0.0088)
                o.fill = 0.98  // sideways component of the normal at the edge of a loc
                o.n = box ? 46 : 30
                o.tip = 0.25
                o.layer = ly
                o.dark = mix(0.55, 0.9, ly)
                let sd: Float = u.x > along(u).x ? 1 : -1, bend = G.jit(1), a = G.r.f() * 6
                let p = G.grow(
                    q.p, q.n, fall(u, q.n) + q.n * 0.30 * pr + V3(0, 0, -0.45 * smooth(0.1, 0.7, u.z)) + G.jit(0.16),
                    len: 0.30 * G.r.r(0.72, 1.05), heavy: 24, gap: (0.004 + 0.026 * ly) * mix(0.4, 1, pr), steps: 32, body: true
                ) { p, d, x in
                    d = simd_normalize(d + bend * 0.045 * sin(x * 38 + a))
                    let lim = 0.070 * smooth(0.004, 0.075, q.p.y - p.y)
                    if p.z > s.c.z + 0.010 && abs(p.x) < lim { p.x += (sd * lim - p.x) * 0.35 }
                    let wall = s.c.z + 0.032
                    if p.y < s.c.y + 0.03 && p.z > wall { p.z += (wall - p.z) * 0.22 }
                    let low = smooth(0.085, 0.17, s.c.y - p.y), lim2 = 0.112 - 0.020 * low
                    if abs(p.x) > lim2 { p.x += (sd * lim2 - p.x) * 0.16 * low }
                    return true
                }
                if p.contains(where: { G.g.overFace($0, 0.012, 0.050) }) { continue }
                if HeadMaps.depth(line(w), q.uv) + recede(w) < 0.023 { continue }
                if finish(&o, p, rows) { G.long.append(o) }
            }
            separate(G)
            for q in roots(1100, 0.6) where !covered(q.p) {
                var o = Strip()
                o.look = .stub
                o.n = 1
                o.w = mix(0.0008, 0.0012, q.in1)
                o.show = mix(0.22, 0.90, q.in1)
                o.tip = 0.12
                o.id = G.r.f()
                o.root = q.n
                o.dark = 0.7
                o.layer = 0.6
                let u = simd_normalize(q.p - s.c), v = simd_normalize(q.n * 0.18 + fall(u, q.n) + G.jit(0.08))
                var p = q.p
                for _ in 0..<4 {
                    o.p.append(p)
                    p += v * (0.002 + 0.004 * o.id)
                }
                G.short.append(o)
            }
        default: break
        }
        // fine, short hair along the edge: single hairs that lie flat the way the rest is combed, fainter and shorter towards the face
        if ![.buzz, .sides].contains(st) {
            let sweep: V3 = [.crop, .pixie, .curlyShort].contains(st) ? V3(side * 0.3, -0.2, 0.5) : V3(0, 0.1, -0.8),
                small = [.afro, .afroShort, .curlyShort, .locs].contains(st)
            for q in edge(male ? 1500 : 2000, -0.005, 0.015) where !covered(q.p) {
                let u = simd_normalize(q.p - s.c)
                var o = Strip()
                o.look = .stub
                o.n = 1
                let bay = smooth(0.030, 0.057, abs(q.p.x)) * smooth(0.40, 0.76, u.z)
                let d = HeadMaps.depth(line(w), q.uv) + recede(w) - 0.004 * bay + (G.noise(q.p * 100) - 0.5) * 0.005
                let dense = smooth(-0.003, 0.015, d)
                o.w = G.r.r(0.00065, 0.00132) * mix(0.63, 1, dense)
                o.tip = 0.12
                o.id = G.r.f()
                o.root = q.n
                o.dark = 0.95
                o.layer = 1
                o.show = mix(0.12, 1, dense)
                let length: Float = o.id < 0.32 ? 0.012 : (o.id < 0.76 ? 0.025 : 0.045)
                let len = length * G.r.r(0.72, 1.14) * mix(0.36, 1, dense) * (small || male ? 0.60 : 1)
                let low = smooth(0.35, -0.1, u.y)
                let back = G.tangent(mix3(sweep + V3(u.x * 0.9, 0, 0), V3(u.x * 0.2, -0.8, -0.6), low), q.n)
                let comb = G.tie.map { G.tangent($0 - q.p, q.n) } ?? mix3(back, fall(u, q.n), male ? 0.14 : 0.42)
                let way = comb + q.n * (0.16 + 0.16 * o.id) * press(q.p) + G.jit(0.08)
                var p = q.p - q.n * 0.00024, v = simd_normalize(way)
                for _ in 0..<4 {
                    o.p.append(p)
                    p += v * len / 3
                    v = simd_normalize(v - q.n * (0.07 + len * 2))
                }
                if o.p.contains(where: { G.g.overFace($0, 0.008, 0.050) }) {
                    o.p = o.p.map { mix3(q.p, $0, 0.25) }
                }
                G.short.append(o)
            }
        }
        if [.curly, .wavy, .curlyShort].contains(st) { G.long = company(G.long) }
        // curls that would come out through the shell of a helmet are left away: nobody sees them inside it
        if w.outfit.contains(where: { $0.kind == .helmet }) {
            func pokes(_ o: Strip) -> Bool { o.p.contains { Wardrobe.under(w, $0 - s.c) > 0.004 } }
            G.long.removeAll(where: pokes)
            G.short.removeAll(where: pokes)
            G.locks.removeAll(where: pokes)
        }
    }
}

/// Hair as the graphics chip reads it: twelve bytes for every point along a strip, eight for the strip itself.
final class HairGeo {
    struct Row { var x: Float16, y: Float16, z: Float16, n: UInt16, w: UInt8, ao: UInt8, v: UInt8, jaw: UInt8 }
    struct Card { var id: UInt8, look: UInt8, n: UInt8, fill: UInt8, layer: UInt8, tone: UInt8, show: UInt8, soft: UInt8 }
    /// what one draw needs to know. Must match HDraw in 36_hair.metal
    struct Draw {
        var c: V4, body: V4, i: SIMD4<UInt32>, shell = V4(0, 0, 0, 0), half = V4(1, 1, 1, 0), felt = V4(0, 0, 0, 0), sway = V4(0, 0, 0, 0),
            was = V4(0, 0, 0, 0)
    }
    enum Kind { case long, short, beard, curl }
    struct Batch { var kind: Kind, curls: Bool, rows: Int, cards: Int, row: (MTLBuffer, Int), card: (MTLBuffer, Int) }
    /// the strips of one batch as they lie in memory, on their way to the graphics chip or from the disk
    struct Strips { var kind: Kind, curls: Bool, rows: Int, row: [Row], card: [Card] }
    let batches: [Batch], manes: [ManeGeo], felt: Int, c: V3, head: V3, hang: Int, rest: V3, body: V4, bones: SIMD3<UInt32>, jaw: UInt32,
        bytes: Int
    /// for the tests: strips that hang over the forehead, and the outline of the hair (how wide, how far to the front and how far to the back, in ten slices from the crown down), in centimetres
    let astray: Int, outline: [Float]
    /// `hang` says how it swings, see Groom; `rest`: where the weight sits that it swings with
    /// `manes`: the skin over all of it, fine and coarse; `felt`: what kind of hair that shows
    init(
        _ all: [Strips], _ manes: [Mane], _ felt: Int, _ c: V3, _ head: V3, _ body: V4, _ bones: SIMD3<UInt32>, _ jaw: UInt32,
        _ astray: Int, _ outline: [Float], _ hang: Int, _ rest: V3
    ) {
        self.hang = hang
        self.rest = rest
        self.c = c
        self.head = head
        self.body = body
        self.bones = bones
        self.jaw = jaw
        self.astray = astray
        self.outline = outline
        bytes = all.reduce(0) { $0 + $1.row.count * 12 + $1.card.count * 8 } + manes.reduce(0) { $0 + $1.dot.count * 16 + $1.tri.count * 2 }
        self.manes = manes.map { ManeGeo($0) }
        self.felt = felt
        batches = all.map { s in
            Batch(
                kind: s.kind, curls: s.curls, rows: s.rows, cards: s.card.count,
                row: s.row.withUnsafeBytes { GPU.store($0.baseAddress!, $0.count) },
                card: s.card.withUnsafeBytes { GPU.store($0.baseAddress!, $0.count) })
        }
    }
    convenience init(_ g: Hair.Groom, _ s: Hair.Skull, _ k: Cast.Skel) {
        let depth = Hair.Depth(g.long + g.short + g.locks), deep = !g.locks.isEmpty || g.long.count > 40
        var out: [Strips] = [], bad = 0, line = Array(repeating: Float(0), count: 30), mix_ = RNG(Hair.seed(g.w.name) &+ 5)
        func u8(_ f: Float) -> UInt8 { UInt8(clampf(f, 0, 1) * 255 + 0.5) }
        // The wave behind the ear lies in the shade of both the shell and the locks.
        func open(_ p: V3, _ ao: Float) -> Float {
            guard g.w.style == .wavy else { return ao }
            let side = smooth(0.045, 0.070, abs(p.x)) * smooth(0.012, -0.016, p.z)
            let fall = smooth(0, -0.032, p.y) * smooth(-0.19, -0.122, p.y)
            return mix(ao, max(ao, 0.49), side * fall)
        }
        for (kind, all) in [(Kind.curl, g.locks), (.long, g.long), (.short, g.short), (.beard, g.beard)] where !all.isEmpty {
            let n = all[0].p.count
            var rows: [Row] = [], cards: [Card] = [], list = all
            rows.reserveCapacity(n * list.count)
            // any first few of them are a fair sample of all: far away only those are drawn
            for i in stride(from: list.count - 1, to: 0, by: -1) { list.swapAt(i, Int(mix_.next() % UInt64(i + 1))) }
            for q in list {
                guard q.p.count == n else { Startup.fail(.loading) }
                let lock = kind == .curl
                let loc = kind == .long && g.w.style == .locs
                let ends = kind == .long && [.bob, .long, .wavy].contains(g.w.style)
                cards.append(
                    lock
                        ? Card(
                            id: u8(q.id), look: q.look.rawValue, n: UInt8(clamping: Int(abs(q.turns) * 8 + 0.5)), fill: u8(q.coil / 0.0255),
                            layer: u8(q.layer), tone: u8(q.tone), show: u8(q.show), soft: q.turns < 0 ? 0 : 255)
                        : Card(
                            id: u8(q.id), look: q.look.rawValue, n: UInt8(clamping: q.n), fill: u8(q.fill), layer: u8(q.layer),
                            tone: u8(q.tone < 0 ? q.id : q.tone), show: u8(q.show), soft: u8(q.soft)))
                let roll = (q.id * 7.31).truncatingRemainder(dividingBy: 1) * 0.7 - 0.35
                var run: Float = 0
                if kind != .beard {
                    if !q.bangs && q.p.contains(where: { g.g.overFace($0, 0.014, 0.045) && $0.y > s.c.y + 0.02 }) { bad += 1 }
                    if q.look != .single {
                        for z in q.p {
                            let o = z - s.c, j = Int((0.12 - o.y) / 0.05)
                            if j >= 0 && j < 10 {
                                line[j] = max(line[j], abs(o.x) * 100)
                                line[10 + j] = max(line[10 + j], o.z * 100)
                                line[20 + j] = max(line[20 + j], -o.z * 100)
                            }
                        }
                    }
                }
                for i in 0..<n {
                    let p = q.p[i], t = simd_normalize(q.p[min(i + 1, n - 1)] - q.p[max(i - 1, 0)] + V3(0, -1e-6, 0)),
                        f = Float(i) / Float(n - 1)
                    if i > 0 { run += simd_distance(p, q.p[i - 1]) }
                    let o = p - s.c, low = smooth(-0.02, -0.22, o.y)
                    var m =
                        q.out.count == n
                        ? q.out[i]
                        : simd_normalize(
                            mix3(q.root, simd_normalize(V3(o.x, o.y * mix(1, 0.12, low), o.z)), smooth(0, 0.35, n > 5 ? f : f * 0.3)))
                    m = m - t * simd_dot(m, t)
                    let l = simd_length(m)
                    m = l > 1e-3 ? m / l : simd_normalize(simd_cross(t, V3(1, 0, 0.2)))
                    let x = simd_cross(t, m)
                    let end =
                        n > 9 && q.look != .rope && q.look != .braid
                        ? smooth(0.40, 0.92, f)
                        : 0 /* towards its tip a lock lies down among the others: no tilt and no shade of its own, or its end shows as the edge of a tile */
                    if !lock {
                        m = simd_normalize(
                            m + x * roll * (1 - end) * (q.out.isEmpty ? (q.look == .straight || q.look == .wavy ? 1 : 0.5) : 0))
                    }
                    let e = m / (abs(m.x) + abs(m.y) + abs(m.z))
                    var h = V2(e.x, e.y)
                    if e.z < 0 { h = V2((1 - abs(e.y)) * (e.x >= 0 ? 1 : -1), (1 - abs(e.x)) * (e.y >= 0 ? 1 : -1)) }
                    let a = UInt16(UInt8(bitPattern: Int8(clampf(h.x, -1, 1) * 127))),
                        b = UInt16(UInt8(bitPattern: Int8(clampf(h.y, -1, 1) * 127)))
                    let taper = loc ? (i == 0 ? 0.14 : (i == n - 1 ? q.tip : 1)) : mix(1, q.tip, f * f)
                    let root = n > 5 && !loc && (q.look == .straight || q.look == .wavy || lock) && i == 0
                    let wd = root ? min(q.w, 0.0012) : q.w * taper,
                        ao =
                            q.shade.count == n
                            ? q.shade[i]
                            : mix(q.dark, mix(n > 9 ? q.deep : 0.62, 1, q.layer * (n > 9 ? q.layer : 1)), smooth(0, 0.03, run))
                                * (1 - 0.85 * end) + 0.82 * 0.85 * end
                    var oc = ao
                    if deep && kind != .beard && q.look != .single && q.shade.isEmpty {
                        let w = o.y > -0.06 ? simd_normalize(o + V3(0, 1e-4, 0)) : simd_normalize(V3(o.x, 0, o.z + 1e-4))
                        oc =
                            mix(0.22, 1, depth.open(p, w))
                            * mix(
                                kind == .short
                                    ? 0.9 : mix(0.62, 1, smooth(0.02, 0.10, q.look == .stub ? 0.1 : g.g.inside(simd_normalize(o)))), 1,
                                smooth(0, 0.03, run))
                    }
                    if ends {
                        oc = mix(oc, max(oc, 0.78), smooth(0.62, 0.9, f))
                    }
                    rows.append(
                        Row(
                            x: Float16(o.x), y: Float16(o.y), z: Float16(o.z), n: a | b << 8, w: UInt8(clampf(wd * 10000, 1, 255)),
                            ao: u8(open(o, oc)), v: u8(f), jaw: u8(kind == .beard ? q.jaw : g.free(p) * q.free)))
                }
            }
            out.append(
                Strips(kind: kind, curls: kind == .curl || n > 9 && all.contains { $0.look == .wavy }, rows: n, row: rows, card: cards))
        }
        let long = [.bob, .long, .wavy, .curly, .locs, .tail].contains(g.w.style)
        let manes = [Float(long ? 0.0092 : 0.0068), long ? 0.0165 : 0.0132, 0.028].compactMap { size -> Mane? in
            guard var m = Mane(g, s, size) else { return nil }
            if g.w.style == .wavy {
                for i in m.dot.indices {
                    let d = m.dot[i]
                    m.dot[i].ao = u8(open(V3(Float(d.x), Float(d.y), Float(d.z)), Float(d.ao) / 255))
                }
            }
            return m
        }
        self.init(
            out, manes, Mane.kind(g.w.style), s.c,
            k.pos[k.at("Head")], V4(s.neck.y + 0.070, s.neck.y - 0.035, s.neck.y + 0.030, s.neck.y - 0.16),
            SIMD3(UInt32(k.at("Head")), UInt32(k.at("Neck")), UInt32(k.at("Spine2"))), UInt32(k.at("MJaw")), bad, line, g.hang,
            g.hang == 3 ? (g.tie ?? s.c) + V3(0, -0.17, -0.055) : s.c + V3(0, -0.17, -0.085))
    }
    /// how much a point at rest goes along with the head, the neck and the chest. Must match hairBones in 36_hair.metal: behind the ears it leaves the head higher up, because there it lies on the collar, and a collar does not nod
    func carried(_ p: V3) -> V3 {
        let n = body.x - 0.07,
            b =
                body + ((hang == 2 ? V4(n + 0.20, n - 0.01, n + 0.10, n - 0.10) : V4(n + 0.14, n + 0.06, n + 0.10, n)) - body)
                    * smooth(0.06, 0, p.z - c.z),
            a = 1 - smooth(b.y, b.x, p.y), d = 1 - smooth(b.w, b.z, p.y)
        return V3(1 - a, a * (1 - d), a * d)
    }
    /// every point of the hair on the head, as it lies at rest, without beard and stray single hairs
    func points(_ f: (V3) -> Void) {
        for b in batches where b.kind != .beard {
            let r = (b.row.0.contents() + b.row.1).assumingMemoryBound(to: Row.self),
                q = (b.card.0.contents() + b.card.1).assumingMemoryBound(to: Card.self)
            for i in 0..<b.cards where q[i].look != Hair.Look.single.rawValue {
                for j in 0..<b.rows {
                    let p = r[i * b.rows + j], at = c + V3(Float(p.x), Float(p.y), Float(p.z))
                    f(at)
                    if b.kind == .curl && q[i].tone & 3 == 0 { f(at + Mane.unoct(p.n) * (Float(q[i].fill) / 10000 * 1.5)) }
                }
            }
        }
    }
    /// the order in which the points of many strips are joined; shared by everybody whose strips have as many points
    private static var orders: [Int: (MTLBuffer, Int)] = [:], made: [Int: Int] = [:]
    static func order(_ rows: Int, _ step: Int, _ cards: Int) -> (MTLBuffer, Int) {
        let k = rows * 16 + step
        if let o = orders[k], made[k]! >= cards { return o }
        let n = (cards + 511) / 512 * 512, rows = step == 0 ? 2 * rows - 1 : rows
        var ix: [UInt32] = [], at = Array(stride(from: 0, to: rows, by: max(step, 1)))
        if at.last != rows - 1 { at.append(rows - 1) }
        for c in 0..<n {
            for r in at {
                let v = UInt32((c * rows + r) * 2)
                ix += [v, v + 1]
            }
            ix.append(.max)
        }
        let b = GPU.need(GPU.dev.makeBuffer(bytes: ix, length: ix.count * 4, options: .storageModeShared))
        b.label = "hair order"
        let o = (b, at.count * 2 + 1)
        orders[k] = o
        made[k] = n
        return o
    }
    /// what is drawn of a batch `near` metres from the eye: how many strips, how much wider, every how many points, and how far the curls are drawn straight.
    /// A curl needs four points a turn, so curls lose strips and keep their points until they are too small to be seen, and are smoothed before that. A few steps away the skin over the hair takes over and the strips go one by one
    static func plan(_ b: Batch, _ near: Float, _ share: Float = 1, _ wider: Float = 1) -> (
        n: Int, wide: Float, step: Int, calm: Float, many: Float
    )? {
        if b.kind == .curl {
            let d = max(near, 0.1), fewer = 1 - smooth(9, 18, near)
            if near >= 18 || share < 1 { return nil }
            let thin = clampf(pow(3.4 / d, 0.85), 0.10, 1), many = Float(b.cards) * thin * fewer
            if many < 1 { return nil }
            return (
                min(b.cards, Int(many) + 1), pow(1 / thin, 0.60) * wider, near < 2.2 ? 104 : (near < 4.8 ? 68 : (near < 8 ? 46 : 28)),
                smooth(5.5, 13, near), d < 3.4 ? 1e6 : many
            )
        }
        let shade = share < 1, d = max(near, 0.1),
            last: V2 = b.kind == .beard ? V2(3.5, 9) : (b.rows <= 5 ? V2(3.2, 8) : (b.curls ? V2(6, 14) : V2(3.8, 8.5)))
        if b.kind == .beard && shade || b.rows <= 5 && shade && near > 9 || near >= last.y { return nil }
        let
            thin =
                (b.kind == .beard
                    ? clampf(pow(3.6 / d, 0.85), 0.05, 1)
                    : (b.curls ? clampf(pow(2.8 / d, 0.90), 0.05, 1) : clampf(pow(2.6 / d, 0.95), 0.045, 1))) * share,
            many = Float(b.cards) * thin * (1 - smooth(last.x, last.y, near)), n = min(b.cards, Int(many) + 1),
            wide = min(pow(1 / thin, b.kind == .beard ? 0.60 : (b.curls ? 0.62 : 0.60)) * wider, b.curls ? 3 : 2.5)
        if many < 1 { return nil }
        let all: Float = near < 2.6 ? 1e6 : many
        if b.curls {
            return (
                n, wide, shade ? 2 : (near < 2 ? 0 : near < 13 ? 1 : (near < 28 ? 2 : 4)),
                shade ? 0 : smooth(6, 13, near) * 0.75 + smooth(18, 28, near) * 0.25, all
            )
        }
        let step = near < 1.6 && !shade ? (b.rows > 5 && b.kind != .beard ? 0 : 1) : (near < 13 ? 2 : 4)
        return (n, wide, min(step, b.rows > 9 ? 4 : (b.rows > 5 ? 2 : (near < 8 ? 1 : 3))), 0, all)
    }
    /// triangles drawn for this hair at a distance
    func tris(_ near: Float, _ share: Float = 1) -> Int {
        (share < 1 && !manes.isEmpty
            ? 0
            : batches.reduce(0) { a, b in
                guard let p = HairGeo.plan(b, near, share) else { return a }
                if b.kind == .curl { return a + p.n * (p.step - 1) * 2 }
                return a + p.n * (p.step == 0 ? 2 * b.rows - 2 : (b.rows - 1 + p.step - 1) / p.step) * 2
            }) + (mane(near).map { $0.count / 3 } ?? 0)
    }
    /// the skin over the hair that is drawn at a distance: fine close by, coarse further off, and from 30 metres on, where a point of the picture is three centimetres wide, one with cells of that size
    func mane(_ near: Float, shade: Bool = false) -> ManeGeo? {
        manes.isEmpty ? nil : manes[min(near < 15 ? 0 : (near < 30 || shade || !Renderer.on(35) ? 1 : 2), manes.count - 1)]
    }
    /// how far the skin of the hair has come out `near` metres from the eye: curls are to be seen one by one as long as they are bigger than a few dots
    static func out(_ near: Float, _ felt: Int) -> Float { felt == 1 ? smooth(5.5, 13, near) : smooth(2.4, 6.5, near) }
    /// that skin; `shade`: for the shadow maps
    func cover(_ e: MTLRenderCommandEncoder, _ near: Float, shell: Int = 0, shade: Bool = false, sway: Sway? = nil) {
        guard let m = mane(shade ? max(near * 2.5, 6) : near, shade: shade) else { return }
        var d = Draw(c: V4(c, 1), body: body, i: SIMD4(0, bones.x, bones.y | bones.z << 16, 0))
        d.felt = V4(shade ? 0.6 : HairGeo.out(near, felt), Float(felt), 0, Float(hang))
        if let s = sway {
            d.sway = V4(s.now, Float(hang))
            d.was = V4(s.old, 0)
        }
        if (felt == 3 || felt == 4) && !shade && d.felt.x <= 0 { return }
        if shell > 0 {
            let (m, h) = Thing.shell(shell == 2)
            d.shell = V4(head + m, Float(shell))
            d.half = V4(h, 0)
        }
        e.setVertexBuffer(m.dot.0, offset: m.dot.1, index: 0)
        e.setVertexBytes(&d, length: MemoryLayout<Draw>.stride, index: 10)
        if !shade { e.setFragmentBytes(&d, length: MemoryLayout<Draw>.stride, index: 10) }
        e.drawIndexedPrimitives(type: .triangle, indexCount: m.count, indexType: .uint16, indexBuffer: m.tri.0, indexBufferOffset: m.tri.1)
    }
    /// `near`: metres to the eye. `share` thins it further, for shadows
    func draw(_ e: MTLRenderCommandEncoder, _ near: Float, _ share: Float = 1, _ wider: Float = 1, shell: Int = 0, sway: Sway? = nil) {
        for b in batches {
            guard let p = HairGeo.plan(b, near, share, wider) else { continue }
            let lock = b.kind == .curl, o = HairGeo.order(lock ? p.step : b.rows, lock ? 1 : p.step, b.cards)
            var d = Draw(
                c: V4(c, p.wide), body: b.kind == .beard ? V4(-98, -99, -98, -99) : body,
                i: SIMD4(
                    UInt32(b.rows) | (lock ? UInt32(p.step) << 16 : 0), bones.x, b.kind == .beard ? jaw : bones.y | bones.z << 16,
                    UInt32(p.step) | UInt32(p.calm * 255) << 8))
            d.felt.z = p.many
            d.felt.w = Float(hang)
            if let s = sway, b.kind != .beard {
                d.sway = V4(s.now, Float(hang))
                d.was = V4(s.old, 0)
            }
            if shell > 0 && b.kind != .beard {
                let (m, h) = Thing.shell(shell == 2)
                d.shell = V4(head + m, Float(shell))
                d.half = V4(h, 0)
            }
            e.setVertexBuffer(b.row.0, offset: b.row.1, index: 0)
            e.setVertexBuffer(b.card.0, offset: b.card.1, index: 4)
            e.setVertexBytes(&d, length: MemoryLayout<Draw>.stride, index: 10)
            e.drawIndexedPrimitives(type: .triangleStrip, indexCount: p.n * o.1, indexType: .uint32, indexBuffer: o.0, indexBufferOffset: 0)
        }
    }
}

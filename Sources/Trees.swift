import simd
import Foundation

/// The build of one tree, in metres. +z is the side of the road, -z the side of the houses, where the town prunes it back.
struct TreeForm {
    var seed: UInt64, lime = false, tall: Float = 13, clear: Float = 4.2, trunk: Float = 0.23, side: Float = 4.2, road: Float = 4.7,
        house: Float = 2.9
    var lean: Float = 0.4, limbs = 4, leader: Float = 0.45, shoots = 980, clump: Float = 0.42
    /// six plane trees as they stand along a boulevard, then two limes
    static let all: [TreeForm] = [
        TreeForm(seed: 11, tall: 13.4, clear: 4.3, trunk: 0.235, side: 4.4, road: 5.0, lean: 0.5, limbs: 4),
        TreeForm(seed: 23, tall: 12.3, clear: 3.9, trunk: 0.215, side: 4.5, road: 4.6, lean: 0.2, limbs: 3, leader: 0.55, shoots: 900),
        TreeForm(seed: 37, tall: 14.4, clear: 4.7, trunk: 0.255, side: 4.1, road: 5.2, house: 2.7, lean: 0.8, limbs: 5, shoots: 1040),
        TreeForm(seed: 41, tall: 12.9, clear: 3.6, trunk: 0.225, side: 4.6, road: 5.1, lean: 0.6, limbs: 3, leader: 0.12, shoots: 980),
        TreeForm(
            seed: 59, tall: 13.8, clear: 4.5, trunk: 0.210, side: 3.9, road: 4.7, house: 2.6, lean: 0.9, limbs: 4, leader: 0.35,
            shoots: 800, clump: 0.48),
        TreeForm(
            seed: 67, tall: 11.4, clear: 3.8, trunk: 0.165, side: 3.5, road: 3.9, house: 2.6, lean: 0.3, limbs: 4, leader: 0.62, shoots: 680
        ),
        TreeForm(
            seed: 71, lime: true, tall: 11.6, clear: 3.1, trunk: 0.185, side: 3.5, road: 3.7, house: 3.0, lean: 0.1, limbs: 6, leader: 0.70,
            shoots: 900, clump: 0.36),
        TreeForm(
            seed: 83, lime: true, tall: 9.8, clear: 2.8, trunk: 0.150, side: 3.0, road: 3.1, house: 2.7, lean: 0.1, limbs: 5, leader: 0.72,
            shoots: 680, clump: 0.38)
    ]
}

/// Grows one street tree. The crown is an outline filled with points of free light; the limbs of the pruned trunk grow towards them and use them up, which gives forks, gaps and an even spread of twigs. Leafy shoots go on the thin ends.
final class Tree {
    struct Node { var p: V3, up: Int, r: Float = 0, kid = -1, sway: Float = 0, trunk = false }
    struct Leafy { var o: V3, x: V3, y: V3, z: V3, kind: Int, size: Float, ao: Float = 1, sway: Float, tone: V3, out: Float, id: Int }
    let f: TreeForm, base: Float
    private var g: RNG
    private(set) var n: [Node] = [], leafy: [Leafy] = []
    private var fill = [Float](repeating: 0, count: 32 * 32 * 40)
    static let step: Float = 0.30

    init(_ form: TreeForm) {
        f = form
        g = RNG(form.seed)
        base = form.clear
        grow()
        thicken()
        dress()
        shade()
    }

    // MARK: numbers without order, but the same every time
    private static func h(_ x: Int, _ y: Int, _ z: Int, _ s: UInt64) -> Float {
        var k = UInt64(bitPattern: Int64(x &* 73856093 ^ y &* 19349663 ^ z &* 83492791)) &+ s &* 0x9E3779B97F4A7C15
        k = (k ^ (k >> 30)) &* 0xBF58476D1CE4E5B9
        k = (k ^ (k >> 27)) &* 0x94D049BB133111EB
        return Float((k ^ (k >> 31)) >> 40) / Float(1 << 24)
    }
    static func noise(_ p: V3, _ s: UInt64) -> Float {
        let i = p.rounded(.down), q = p - i, w = q * q * (V3(3, 3, 3) - 2 * q), x = Int(i.x), y = Int(i.y), z = Int(i.z)
        func e(_ a: Int, _ b: Int) -> Float { mix(h(x, y + a, z + b, s), h(x + 1, y + a, z + b, s), w.x) }
        return mix(mix(e(0, 0), e(1, 0), w.y), mix(e(0, 1), e(1, 1), w.y), w.z)
    }

    // MARK: outline of the crown
    /// where the middle of the crown is at a height
    private func axis(_ y: Float) -> V2 {
        let t = clampf(y / f.clear, 0, 1), u = max(0, y - f.clear) / (f.tall - f.clear)
        return V2(0.16 * sin(y * 0.55 + Float(f.seed)) * t, f.lean * (0.35 * t * t + 0.9 * u))
    }
    /// 0 in the middle, 1 at the outline, more outside
    func reach(_ p: V3) -> Float {
        let t = (p.y - base) / (f.tall - base)
        if t < -0.06 || t > 1 { return 3 }
        let q = V2(p.x, p.z) - axis(p.y), l = simd_length(q)
        let a = atan2(q.x, q.y), s = sin(a) / f.side, c = cos(a) / (q.y > 0 ? f.road : f.house)
        let tm: Float = f.lime ? 0.30 : 0.42,
            k: Float =
                t < tm
                ? 0.42 + 0.58 * sin(.pi / 2 * max(t + 0.06, 0) / (tm + 0.06))
                : pow(max(1 - pow((t - tm) / (1 - tm), f.lime ? 1.6 : 2.1), 0), f.lime ? 0.75 : 0.62)
        let lump = 0.80 + 0.42 * Tree.noise(V3(cos(a) * 1.5 + 5, t * 3.4, sin(a) * 1.5 + 9), f.seed)
        return l * (s * s + c * c).squareRoot() / max(k * lump, 0.02)
    }

    // MARK: growing
    private func add(_ p: V3, _ up: Int, trunk: Bool = false) -> Int {
        n.append(Node(p: p, up: up, trunk: trunk))
        return n.count - 1
    }
    private func grow() {
        let D = Tree.step
        var last = -1, y: Float = -0.12
        while y < f.clear {
            let a = axis(y)
            last = add(V3(a.x, y, a.y), last, trunk: true)
            y += D
        }
        let top = last
        /// a limb that the pruners left: sets off sideways, then turns up to the light
        func limb(_ from: Int, _ az: Float, _ el: Float, _ len: Float) {
            var k = from, e = el, a = az
            let turn = g.r(-0.12, 0.12)
            for i in 0..<Int(len / D) {
                a += turn + g.r(-0.10, 0.10)
                e = min(e + g.r(0.01, 0.10), 1.40)
                let d = V3(sin(a) * cos(e), sin(e), cos(a) * cos(e))
                let p = n[k].p + d * D
                if i > 3 && reach(p) > 0.86 { break }
                k = add(p, k)
            }
        }
        let a0 = g.r(0, 6.283)
        for i in 0..<f.limbs {
            let a = a0 + (Float(i) + g.r(-0.22, 0.22)) / Float(f.limbs) * 2 * .pi
            limb(top - (i * (f.lime ? 2 : 1)) % 5, a, g.r(0.62, 1.05), g.r(2.3, 3.6))
        }
        if f.leader > 0.2 {
            limb(top, g.r(0, 6.283), 1.38, (f.tall - f.clear) * f.leader)
        } else {
            let a = g.r(0, 3.14)
            limb(top, a, 1.15, 4.2)
            limb(top, a + .pi, 1.10, 3.8)
        }
        // points of light, thick near the outline, with gaps between the clumps
        var pts: [V3] = [], tries = 0
        let hw = max(f.side, f.road) * 1.25
        while pts.count < 1900 && tries < 80000 {
            tries += 1
            let p = V3(g.r(-hw, hw), g.r(base - 0.3, f.tall), g.r(-hw, hw)), e = reach(p)
            if e > 1 || g.f() > 0.22 + 0.78 * smooth(0.25, 0.85, e) { continue }
            if Tree.noise(p * 0.78, f.seed + 5) * 0.65 + Tree.noise(p * 1.7, f.seed + 6) * 0.35 < f.clump { continue }
            pts.append(p)
        }
        var near = pts.map { p -> (Int, Float) in
            var b = (0, Float(1e9))
            for i in n.indices {
                let d = simd_distance_squared(n[i].p, p)
                if d < b.1 { b = (i, d) }
            }
            return b
        }
        var live = Array(pts.indices)
        let kill: Float = 0.46 * 0.46, see: Float = 3.4 * 3.4
        for _ in 0..<110 {
            var pull: [Int: V3] = [:]
            for i in live where near[i].1 < see {
                let k = near[i].0
                pull[k, default: .zero] += simd_normalize(pts[i] - n[k].p)
            }
            if pull.isEmpty { break }
            let from = n.count
            for k in pull.keys.sorted() {
                let q = n[k], d0 = q.up >= 0 ? simd_normalize(q.p - n[q.up].p) : V3(0, 1, 0),
                    v = simd_normalize(pull[k]!) + d0 * 0.45 + V3(g.r(-1, 1), g.r(-0.6, 1), g.r(-1, 1)) * 0.16 + V3(0, 0.06, 0),
                    p = q.p + simd_normalize(v) * D
                if n[k...].contains(where: { $0.up == k && simd_distance_squared($0.p, p) < D * D * 0.2 }) { continue }
                _ = add(p, k)
            }
            if n.count == from { break }
            live = live.filter { i in
                for j in from..<n.count {
                    let d = simd_distance_squared(n[j].p, pts[i])
                    if d < near[i].1 { near[i] = (j, d) }
                }
                return near[i].1 > kill
            }
        }
    }
    /// each fork carries the wood of everything beyond it; then the kinks are smoothed out
    private func thicken() {
        let e: Float = 2.15
        var s = [Float](repeating: 0, count: n.count), big = s
        let r0: Float = f.lime ? 0.0036 : 0.0042
        for i in stride(from: n.count - 1, through: 0, by: -1) {
            if s[i] == 0 { s[i] = pow(r0, e) }
            n[i].r = pow(s[i], 1 / e)
            let u = n[i].up
            if u >= 0 {
                s[u] += s[i]
                if n[i].r > big[u] {
                    big[u] = n[i].r
                    n[u].kid = i
                }
            }
        }
        let R = n[0].r
        for i in n.indices {
            n[i].r *= 1 + (f.trunk / R - 1) * pow(n[i].r / R, 0.42)
            if n[i].trunk { n[i].r *= 1.10 - 0.22 * n[i].p.y / f.clear }
        }
        for _ in 0..<3 {
            let q = n
            for i in n.indices where q[i].up >= 0 && q[i].kid >= 0 && !q[i].trunk {
                n[i].p = q[i].p * 0.5 + (q[q[i].up].p + q[q[i].kid].p) * 0.25
            }
        }
        // thin wood never grows straight
        for i in n.indices where !n[i].trunk {
            let p = n[i].p, w = smooth(0.045, 0.012, n[i].r) * 0.30
            if w <= 0 { continue }
            func k(_ s: UInt64) -> Float { Tree.noise(p * 1.9, f.seed + s) - 0.5 }
            n[i].p += V3(k(21), k(22) * 0.8, k(23)) * w
        }
        for i in n.indices where n[i].up >= 0 {
            let u = n[n[i].up]
            n[i].sway = n[i].trunk ? 0 : min(1, u.sway + Tree.step * 0.011 / (n[i].r + 0.012))
        }
    }

    // MARK: leaves
    private func dress() {
        let thin = n.indices.filter { !n[$0].trunk && n[$0].r < (f.lime ? 0.015 : 0.0155) && n[$0].p.y > f.clear - 0.4 }
        var order = thin
        for i in order.indices.reversed() { order.swapAt(i, g.i(i + 1)) }
        order.sort { (n[$0].kid < 0 ? 0 : 1) < (n[$1].kid < 0 ? 0 : 1) }
        // as many shoots as asked for, as evenly spread as possible
        var lo: Float = 0.05, hi: Float = 1.2, pick: [Int] = []
        for _ in 0..<9 {
            let m = (lo + hi) / 2
            pick = []
            var cells: [SIMD3<Int32>: [V3]] = [:]
            for i in order {
                let p = n[i].p, c = SIMD3<Int32>((p / m).rounded(.down))
                var ok = true
                search: for x in Int32(-1)...1 {
                    for y in Int32(-1)...1 {
                        for z in Int32(-1)...1 {
                            for q in cells[c &+ SIMD3(x, y, z)] ?? [] where simd_distance_squared(p, q) < m * m {
                                ok = false
                                break search
                            }
                        }
                    }
                }
                if ok {
                    pick.append(i)
                    cells[c, default: []].append(p)
                }
            }
            if pick.count > f.shoots { lo = m } else { hi = m }
        }
        for (id, i) in pick.enumerated() {
            let p = n[i].p, u = n[n[i].up].p, d = simd_normalize(p - u), a = axis(p.y),
                out = simd_normalize(V3(p.x - a.x, 0.02, p.z - a.y)), e = min(reach(p), 1.2)
            func jit(_ k: Float) -> V3 { V3(g.r(-k, k), g.r(-k, k), g.r(-k, k)) }
            let y = simd_normalize(d * 0.75 + out * 0.45 + V3(0, n[i].kid < 0 ? -0.05 : 0.10, 0) + jit(0.55))
            var z = V3(0, 0.62, 0) + out * (0.25 + 0.6 * e) + jit(0.55)
            z = simd_normalize(z - y * simd_dot(z, y))
            let x = simd_cross(y, z), k = smooth(0.45, 1.0, e)
            leafy.append(
                Leafy(
                    o: p, x: x, y: y, z: z, kind: g.i(8), size: g.r(0.84, 1.14), sway: n[i].sway,
                    tone: mix3(V3(0.88, 0.94, 0.98), V3(1.10, 1.05, 0.98), k) * g.r(0.90, 1.10), out: e, id: id))
        }
    }
    private func cell(_ p: V3) -> Int {
        let i = SIMD3<Int32>(((p - V3(0, 2, 0)) * 2 + V3(16, 0, 16)).rounded(.down))
        if i.x < 0 || i.y < 0 || i.z < 0 || i.x > 31 || i.y > 39 || i.z > 31 { return -1 }
        return (Int(i.y) * 32 + Int(i.z)) * 32 + Int(i.x)
    }
    /// how much sky still reaches each shoot through the leaves round it
    private func shade() {
        for l in leafy {
            let c = l.o + l.y * 0.45 * l.size
            for x in [Float(-0.2), 0.2] {
                for y in [Float(-0.2), 0.2] {
                    for z in [Float(-0.2), 0.2] {
                        let i = cell(c + V3(x, y, z))
                        if i >= 0 { fill[i] += 0.32 / 8 / 0.125 }
                    }
                }
            }
        }
        for i in leafy.indices { leafy[i].ao = open(leafy[i].o + leafy[i].y * 0.45 + leafy[i].z * 0.1) }
    }
    func open(_ p: V3) -> Float {
        var s: Float = 0, w: Float = 0
        for k in 0..<22 {
            let y = 1 - (Float(k) + 0.5) / 22 * 1.7, r = (max(0, 1 - y * y)).squareRoot(), a = Float(k) * 2.39996,
                d = V3(cos(a) * r, y, sin(a) * r), m = 0.35 + max(0, d.y)
            var t: Float = 0.35, th: Float = 0
            while t < 5.5 && th < 6 {
                let i = cell(p + d * t)
                if i >= 0 { th += fill[i] * 0.25 }
                t += 0.5
            }
            s += exp(-th * 0.62) * m
            w += m
        }
        return s / w
    }

    // MARK: into triangles
    private struct Out {
        let m = Mesh()
        var flap: [UInt8] = []
        mutating func v(_ p: V3, _ n: V3, _ uv: V2, _ c: V3, ao: Float, sway: Float, flap f: UInt8 = 0) -> UInt32 {
            m.ao = ao
            m.wind = sway
            flap.append(f)
            return m.add(p, n, uv, c)
        }
        /// leaves carry their own small movement in the last byte: how far they swing, and when
        func raw(_ still: Bool = false) -> ([PV], [UInt32], [UInt32], [UInt32]) {
            var q = m.raw()
            for i in q.0.indices where !still && flap[i] > 0 { q.0[i].aux = q.0[i].aux & 0xFFFFFF | UInt32(flap[i]) << 24 }
            return q
        }
    }
    private func wood(_ o: inout Out, _ lod: Int) {
        let least: Float = [0, 0.0085, 0.024, 0.05][lod], bark: M = f.lime ? .rind : .limb, tile: Float = f.lime ? 0.9 : 1.5
        var k = RNG(f.seed + 77)
        let scars = (0..<9).map { _ in (k.r(1.7, f.clear - 0.2), k.r(0, 6.283), k.r(0.05, 0.10)) }
        let dark = f.lime ? V3(0.62, 0.60, 0.56) : V3(0.60, 0.50, 0.38)
        func sides(_ r: Float) -> Int {
            let t =
                [(0.13, 28, 14, 7, 5), (0.05, 12, 8, 5, 4), (0.02, 7, 5, 4, 3), (0.009, 4, 4, 3, 3), (0, 3, 3, 3, 3)]
                as [(Float, Int, Int, Int, Int)]
            let q = t.first { r > $0.0 } ?? t[4]
            return [q.1, q.2, q.3, q.4][lod]
        }
        var todo = [(0, -1)]
        while let (first, from) = todo.popLast() {
            var c: [Int] = [], i = first
            while i >= 0 {
                c.append(i)
                for j in n.indices.dropFirst(i + 1) where n[j].up == i && j != n[i].kid && n[j].r > least { todo.append((j, i)) }
                i = n[i].kid
                if i >= 0 && n[i].r <= least { break }
            }
            // centre line, radius and movement
            var P: [(V3, Float, Float)] = []
            if from >= 0 {
                let b = n[from], a = n[first], d = simd_normalize(a.p - b.p)
                P.append((b.p, a.r * 1.3, b.sway))
                if a.r > 0.02 && lod < 2 {
                    P.append((b.p + d * b.r * 1.02, a.r * 1.28, b.sway))
                    if b.r * 1.02 + a.r * 1.6 < Tree.step * 0.9 {
                        P.append((b.p + d * (b.r * 1.02 + a.r * 1.5), a.r * 1.04, mix(b.sway, a.sway, 0.5)))
                    }
                }
            }
            let skip = [1, 2, 3, 4][lod]
            for (q, j) in c.enumerated() {
                let thin = n[j].r < 0.012 && lod == 0
                if q % (thin ? 2 : skip) == 0 || q == c.count - 1 {
                    P.append((n[j].p, n[j].r * (q == c.count - 1 && n[j].kid < 0 ? 0.6 : 1), n[j].sway))
                }
            }
            if P.count < 2 { continue }
            if lod == 0 && P[P.count / 2].1 > 0.03 {
                var Q = [P[0]]
                for i in 0..<(P.count - 1) {
                    let a = P[max(i - 1, 0)], b = P[i], c = P[i + 1], d = P[min(i + 2, P.count - 1)]
                    let sub = i < (from >= 0 ? 2 : 0) ? 1 : (n[first].trunk && i < 14 ? 3 : 2)
                    for s in 1...sub {
                        let t = Float(s) / Float(sub), t2 = t * t, t3 = t2 * t
                        let k1: V3 = c.0 - a.0, k2: V3 = a.0 * 2 - b.0 * 5 + c.0 * 4 - d.0, k3: V3 = b.0 * 3 - a.0 - c.0 * 3 + d.0
                        var p: V3 = b.0 * 2 + k1 * t
                        p += k2 * t2
                        p += k3 * t3
                        p *= 0.5
                        Q.append((p, mix(b.1, c.1, t), mix(b.2, c.2, t)))
                    }
                }
                P = Q
            }
            let seg = sides(P[min(2, P.count - 1)].1), trunk = n[first].trunk, around = 2 * Float.pi * P[0].1, once = around > 1.0
            let u0 = k.f(), v0 = k.f()
            var rows: [[(V3, V2, V3, Float, Float)]] = [], up = V3(0, 0, 1), run: Float = 0
            for (i, q) in P.enumerated() {
                let d = simd_normalize(P[min(i + 1, P.count - 1)].0 - P[max(i - 1, 0)].0)
                if abs(simd_dot(up, d)) > 0.95 { up = abs(d.x) < 0.9 ? V3(1, 0, 0) : V3(0, 0, 1) }
                let x = simd_normalize(simd_cross(up, d)), y = simd_cross(d, x)
                up = y
                if i > 0 { run += simd_distance(q.0, P[i - 1].0) }
                var row: [(V3, V2, V3, Float, Float)] = []
                let
                    sky: Float =
                        lod < 3 && q.0.y > f.clear - 1
                        ? 0.35 + 0.65 * open(q.0) : (trunk ? mix(0.38, 0.9, smooth(0.02, 0.42, q.0.y)) : 0.9),
                    twig = smooth(0.030, 0.007, q.1), age = trunk ? smooth(2.6, 0.2, q.0.y) : 0
                for s in 0...seg {
                    let an = Float(s % seg) / Float(seg) * 2 * .pi, nn = x * cos(an) + y * sin(an)
                    var r = q.1,
                        tone =
                            mix3(V3(1, 1, 1), dark, twig) * (1 - 0.30 * age) * (trunk ? mix(0.62, 1, smooth(0.0, 0.30, q.0.y)) : 1)
                            * mix(1, 0.86, smooth(f.clear - 1, f.clear + 1.5, q.0.y))
                    if trunk && lod < 2 {
                        let h = q.0.y, foot = exp(-max(h, 0) * 3.2)
                        r *=
                            1 + foot * (0.30 + 0.17 * cos(an * 4 + Float(f.seed)) + 0.10 * sin(an * 7 + 1)) + 0.10
                            * (Tree.noise(V3(cos(an) * 1.6 + 7, h * 0.9, sin(an) * 1.6 + 3), f.seed) - 0.5) + 0.07
                            * (Tree.noise(V3(cos(an) * 3 + 7, h * 3, sin(an) * 3), f.seed + 1) - 0.5)
                        if lod == 0 {
                            for (sy, sa, sz) in scars {
                                let da = atan2(sin(an - sa), cos(an - sa)) * q.1 / sz, dy = (h - sy) / (sz * 1.25),
                                    e = (da * da + dy * dy).squareRoot()
                                if e < 2.6 {
                                    r += sz * (0.42 * exp(-(e - 1) * (e - 1) * 5) - 0.16 * exp(-e * e * 4))
                                    tone *= 1 - 0.50 * exp(-e * e * 2.6)
                                }
                            }
                        }
                    }
                    let a = Float(s) / Float(seg), u = once ? a : abs(a * 2 - 1) * around * 0.5 / tile
                    row.append((q.0 + nn * r, V2(u + (once ? 0 : u0), v0 - run / tile), tone, sky, q.2))
                }
                rows.append(row)
            }
            var prev: [UInt32] = []
            for i in rows.indices {
                let a = rows[max(i - 1, 0)], b = rows[min(i + 1, rows.count - 1)], m = rows[i]
                var ids: [UInt32] = []
                for s in 0...seg {
                    let l = m[(s + seg - 1) % seg].0, r = m[(s + 1) % seg].0
                    var nn = simd_cross(r - l, b[s].0 - a[s].0)
                    nn = simd_length_squared(nn) > 1e-14 ? simd_normalize(nn) : simd_normalize(m[s].0 - P[i].0)
                    if simd_dot(nn, m[s].0 - P[i].0) < 0 { nn = -nn }
                    ids.append(o.v(m[s].0, nn, m[s].1, m[s].2, ao: m[s].3, sway: m[s].4))
                }
                if !prev.isEmpty {
                    for s in 0..<seg {
                        o.m.tri(prev[s], prev[s + 1], ids[s + 1], bark)
                        o.m.tri(prev[s], ids[s + 1], ids[s], bark)
                    }
                }
                prev = ids
            }
        }
    }

    /// close up every leaf is there on its own
    private func singles(_ o: inout Out, _ some: Bool = false) {
        let F = Foliage.shared.shoots[f.lime ? 1 : 0]
        for l in leafy {
            func T(_ v: V3) -> V3 { l.o + (l.x * v.x + l.y * v.y + l.z * v.z) * l.size }
            func R(_ v: V3) -> V3 { l.x * v.x + l.y * v.y + l.z * v.z }
            for (k, q0) in F[l.kind].blades.enumerated() {
                if some && (k * 3 + l.id) % 5 > 2 { continue }
                var b = q0
                if some {
                    let m = (b.s + b.t) * 0.5
                    for w in [\Foliage.Blade.s, \.r, \.t, \.l] { b[keyPath: w] = m + (b[keyPath: w] - m) * 1.30 }
                }
                if b.cell == 3 && l.id % 3 != 0 { b.cell = 0 }
                let (u, e) = Foliage.leafUV(b.cell), ph = UInt8((l.id * 7 + k * 11) & 31), c = l.tone * b.tone,
                    ao = clampf(l.ao * (1 + (b.s.z + b.t.z) * 0.6), 0, 1), w = min(1, l.sway + 0.05)
                let s = o.v(T(b.s), R(b.n), u + V2(0, e.y), c, ao: ao * b.sky.x, sway: w, flap: ph),
                    r = o.v(T(b.r), R(b.nr), u + e, c, ao: ao * b.sky.y, sway: w, flap: 3 << 5 | ph),
                    t = o.v(T(b.t), R(b.n), u + V2(e.x, 0), c, ao: ao * b.sky.z, sway: w, flap: 6 << 5 | ph),
                    q = o.v(T(b.l), R(b.nl), u, c, ao: ao * b.sky.w, sway: w, flap: 3 << 5 | ph)
                o.m.tri(s, r, t, .blade)
                o.m.tri(s, t, q, .blade)
            }
        }
    }
    /// one arched picture, cut to its outline
    private func card(_ o: inout Out, _ far: Bool, _ l: Leafy, fine: Bool) {
        let sp = f.lime ? 1 : 0, S = (far ? Foliage.shared.boughs : Foliage.shared.shoots)[sp][l.kind], ph = UInt8((l.id * 7) & 31)
        func T(_ p: V2) -> V3 { l.o + (l.x * p.x + l.y * p.y + l.z * Foliage.sag(p, far)) * l.size }
        func put(_ p: V2) -> UInt32 {
            let k: Float = far ? 0.22 : 0.40, b: Float = far ? 0.40 : 0.68
            let nn = simd_normalize(l.z + l.x * p.x * 2 * k + l.y * p.y * b)
            return o.v(
                T(p), nn, Foliage.cardUV(sp, far, l.kind, p), l.tone, ao: clampf(l.ao * (1 + (p.y - (far ? 0.9 : 0.4)) * 0.18), 0, 1),
                sway: min(1, l.sway + 0.05), flap: UInt8(min(3, max(0, p.y) * (far ? 1 : 3))) << 5 | ph)
        }
        let ids = S.hull.map(put)
        if fine {
            let c = put(S.hull.reduce(V2(0, 0), +) / 8)
            for i in 0..<8 { o.m.tri(c, ids[i], ids[(i + 1) % 8], .foliage) }
        } else {
            for i in 1..<7 { o.m.tri(ids[0], ids[i], ids[i + 1], .foliage) }
        }
    }
    /// neighbouring shoots gathered into boughs, about `d` apart
    private func gather(_ d: Float) -> [Leafy] {
        var mid: [V3] = [], own = [Int](repeating: 0, count: leafy.count)
        func centre(_ l: Leafy) -> V3 { l.o + l.y * 0.42 * l.size }
        for l in leafy {
            let c = centre(l)
            if !mid.contains(where: { simd_distance_squared($0, c) < d * d }) { mid.append(c) }
        }
        for _ in 0..<3 {
            for (i, l) in leafy.enumerated() {
                let c = centre(l)
                own[i] = mid.indices.min { simd_distance_squared(mid[$0], c) < simd_distance_squared(mid[$1], c) }!
            }
            var s = [V4](repeating: .zero, count: mid.count)
            for (i, l) in leafy.enumerated() { s[own[i]] += V4(centre(l), 1) }
            for i in mid.indices where s[i].w > 0 { mid[i] = V3(s[i].x, s[i].y, s[i].z) / s[i].w }
        }
        var r: [Leafy] = [], q = RNG(f.seed + 9)
        for i in mid.indices {
            let k = leafy.indices.filter { own[$0] == i }.map { leafy[$0] }
            if k.isEmpty { continue }
            let c = Float(k.count), a = axis(mid[i].y), out = simd_normalize(V3(mid[i].x - a.x, 0.1, mid[i].z - a.y))
            var y = V3.zero, z = V3.zero, t = V3.zero, ao: Float = 0, sw: Float = 0
            for l in k {
                y += l.y
                z += l.z
                t += l.tone
                ao += l.ao
                sw += l.sway
            }
            y = simd_normalize(y / c + V3(q.r(-0.3, 0.3), q.r(-0.3, 0.3), q.r(-0.3, 0.3)) + V3(0, 0.02, 0))
            z = z / c + out * 0.45 + V3(q.r(-0.5, 0.5), q.r(-0.5, 0.5), q.r(-0.5, 0.5))
            z = simd_normalize(z - y * simd_dot(z, y))
            r.append(
                Leafy(
                    o: mid[i], x: simd_cross(y, z), y: y, z: z, kind: q.i(8), size: c, ao: ao / c, sway: sw / c, tone: t / c, out: 1, id: i)
            )
        }
        return r
    }
    private func boughs(_ o: inout Out, _ d: Float, fine: Bool, _ gain: Float) {
        let sp = f.lime ? 1 : 0, S = Foliage.shared
        var b = gather(d)
        let have = leafy.reduce(Float(0)) { $0 + S.shoots[sp][$1.kind].cover * $1.size * $1.size },
            raw = b.reduce(Float(0)) { $0 + S.boughs[sp][$1.kind].cover * pow($1.size, 0.7) }, k = have / raw * gain
        for i in b.indices {
            b[i].size = (pow(b[i].size, 0.7) * k).squareRoot()
            b[i].o -= b[i].y * 1.0 * b[i].size + b[i].z * 0.10 * b[i].size
            card(&o, true, b[i], fine: fine)
        }
    }
    /// seed balls hang from the plane tree on long threads, one or two on each
    private func balls(_ o: inout Out) {
        var q = RNG(f.seed + 3)
        for l in leafy where q.chance(0.055) {
            var p = l.o + l.y * q.r(0.05, 0.4)
            let c = V3(0.30, 0.26, 0.14) * q.r(0.7, 1.2)
            for _ in 0..<(q.chance(0.5) ? 2 : 1) {
                let e = p + V3(q.r(-0.02, 0.02), -q.r(0.07, 0.12), q.r(-0.02, 0.02))
                func ring(_ a: V3, _ r: Float, _ y: Float) -> [UInt32] {
                    (0...6).map { i in
                        let t = Float(i) / 6 * 2 * .pi, d = V3(cos(t), 0, sin(t))
                        return o.v(
                            a + d * r, simd_normalize(d * r + V3(0, y, 0) + V3(0, 1e-4, 0)), V2(0.3 + Float(i) * 0.01, 0.3), c, ao: l.ao,
                            sway: l.sway)
                    }
                }
                func join(_ a: [UInt32], _ b: [UInt32]) {
                    for i in 0..<6 {
                        o.m.tri(a[i], b[i + 1], a[i + 1], .limb)
                        o.m.tri(a[i], b[i], b[i + 1], .limb)
                    }
                }
                join(ring(e, 0.0015, 0), ring(p, 0.0015, 0))
                let r: Float = 0.0145
                let z = [(-0.95, 0.31), (-0.5, 0.87), (0.1, 0.99), (0.6, 0.8), (0.97, 0.24)].map {
                    ring(e + V3(0, Float($0.0) * r, 0), Float($0.1) * r, Float($0.0) * r)
                }
                for i in 1..<z.count { join(z[i - 1], z[i]) }
                p = e
            }
        }
    }

    /// 0: single leaves, 1: three in five of them, larger, 2: pictures of shoots, 3: pictures of boughs, 4: a rough one for reflections and bounced light, whose `uv` say where on a leaf you are, in metres past 5000, so that lacquer close by can break it up (40_light, leafAt)
    private func form(_ lod: Int) -> Out {
        var o = Out()
        switch lod {
        case 0:
            wood(&o, 0)
            singles(&o)
            if !f.lime { balls(&o) }
        case 1:
            wood(&o, 1)
            singles(&o, true)
        case 2:
            wood(&o, 2)
            for l in leafy { card(&o, false, l, fine: false) }
        case 3:
            wood(&o, 3)
            boughs(&o, 0.72, fine: false, 1.0)
        default:
            wood(&o, 3)
            let c = f.lime ? V3(0.048, 0.076, 0.026) : V3(0.054, 0.080, 0.028)
            var q = RNG(f.seed + 1)
            for (li, l) in leafy.enumerated() {
                for twin in 0..<2 {
                    let p = l.o + l.y * 0.4 + V3(q.r(-0.3, 0.3), q.r(-0.3, 0.3), q.r(-0.3, 0.3)), t = q.r(0, 6.28), s = q.r(0.17, 0.25),
                        a: V3 = l.x * cos(t) + l.y * sin(t), b: V3 = l.y * cos(t) - l.x * sin(t), k = q.r(-0.1, 0.25)
                    let lift: V3 = l.z * 0.05, r0: V3 = p - a * (s * k) + lift, r1: V3 = b * (s * 0.92),
                        l0: V3 = p - a * (s * (k + 0.1)) + lift, l1: V3 = b * (s * 0.86)
                    let v: [V3] = [p - a * s, r0 + r1, p + a * s, l0 - l1]
                    for sg in [Float(1), -1] {
                        let base = V2(5000, 5000) + V2(Float(li % 47), Float(twin * 3 + li % 5)) * 0.7,
                            id = v.map {
                                o.v($0, l.z * sg, base + V2(simd_dot($0 - p, a), simd_dot($0 - p, b)), c * l.tone, ao: 1, sway: 0)
                            }
                        o.m.tint = 1
                        for (x, y) in [(1, 2), (2, 3)] {
                            sg > 0 ? o.m.tri(id[0], id[x], id[y], .flat) : o.m.tri(id[0], id[y], id[x], .flat)
                        }
                    }
                }
            }
        }
        return o
    }
    /// a window box of geraniums, one metre long, z towards the street
    static func geraniums(_ m: Mesh, _ near: Bool) {
        var r = RNG(9)
        m.tint = 0
        m.ao = 1
        m.bx(-0.5, 0.5, 0, 0.16, 0.02, 0.20, .iron, V3(0.19, 0.075, 0.042))
        m.bx(-0.515, 0.515, 0.145, 0.165, 0.005, 0.215, .iron, V3(0.21, 0.085, 0.048))
        m.ao = 0.6
        m.flat(V2(-0.49, 0.03), V2(0.49, 0.03), V2(0.49, 0.19), V2(-0.49, 0.19), (0.167, 0.167, 0.167, 0.167), .soil, V3(0.5, 0.5, 0.5))
        /// a card standing at `p` that leans over by `lean`, turned by `turn`
        func card(_ p: V3, _ s: Float, _ turn: Float, _ lean: Float, _ cell: Int, _ c: V3, _ ao: Float) {
            let x = V3(cos(turn), 0, -sin(turn)), f = V3(sin(turn), 0, cos(turn)), y = simd_normalize(V3(0, cos(lean), 0) + f * sin(lean)),
                (u, e) = Foliage.leafUV(cell), n = simd_normalize(simd_cross(x, y) + V3(0, 0.5, 0))
            m.wind = 0.10
            func v(_ a: Float, _ b: Float) -> UInt32 {
                m.ao = ao * mix(0.55, 1, b)
                return m.add(
                    p + x * (a * s) + y * (b * s) - f * (b * b * s * 0.12), simd_normalize(n + x * a * 0.8),
                    u + V2((a + 0.5) * e.x, (1 - b) * e.y), c)
            }
            let a = v(-0.5, 0), b = v(0.5, 0), c0 = v(0.5, 1), d = v(-0.5, 1)
            m.tri(a, b, c0, .blade)
            m.tri(a, c0, d, .blade)
            m.wind = 0
        }
        for i in 0..<(near ? 17 : 7) {
            let q = Float(i) / (near ? 16 : 6)
            card(
                V3(mix(-0.42, 0.42, q) + r.r(-0.03, 0.03), r.r(0.10, 0.16), i % 3 == 0 ? 0.09 : r.r(0.13, 0.20)),
                r.r(0.20, 0.28) * (near ? 1 : 1.35), r.r(-0.8, 0.8), i % 3 == 0 ? r.r(-0.2, 0.3) : r.r(0.4, 1.35), 6,
                V3(r.r(0.95, 1.15), 1, r.r(0.9, 1.1)) * r.r(0.50, 0.80), i % 3 == 0 ? 0.65 : 0.9)
        }
        let cs = [V3(0.62, 0.035, 0.035), V3(0.58, 0.03, 0.05), V3(0.70, 0.10, 0.07), V3(0.68, 0.16, 0.24)]
        for i in 0..<(near ? 15 : 8) {
            let q = Float(i) / (near ? 14 : 7)
            card(
                V3(mix(-0.44, 0.44, q) + r.r(-0.04, 0.04), r.r(0.17, 0.29), r.r(0.08, 0.22)), r.r(0.11, 0.15) * (near ? 1 : 1.25),
                r.r(-0.6, 0.6), r.r(-0.1, 0.75), 7, r.pick(cs), 1)
        }
        m.ao = 1
    }
    /// a tree far away, where single twigs cover less than a point of the picture: the leaves of each `span` metres become one card with the same cover
    private func distant(_ span: Float, _ gain: Float) -> Geo {
        var o = Out()
        boughs(&o, span, fine: false, gain)
        o.m.lathe(.zero, [V2(f.trunk, -0.15), V2(0.14, f.clear + 3)], 3, f.lime ? .rind : .limb, V3(0.83, 0.78, 0.72))
        return o.m.geo()!
    }
    /// all trees of the town, grown side by side
    static func models(_ all: [TreeForm] = TreeForm.all) -> [Model] {
        let k = all.count, lods = 5
        _ = Foliage.shared
        var t = [Tree?](repeating: nil, count: k), o = [Geo?](repeating: nil, count: k * lods)
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: k) { i in
            let x = Tree(all[i])
            lock.lock()
            t[i] = x
            lock.unlock()
        }
        // each goes to the graphics chip as soon as it is done
        DispatchQueue.concurrentPerform(iterations: k * lods) { i in
            autoreleasepool {
                let q = t[i / lods]!.form(i % lods).raw(i % lods == lods - 1)
                lock.lock()
                o[i] = Geo(q.0, q.1, q.2, q.3)
                lock.unlock()
            }
        }
        return (0..<k).map { i in
            var g = (0..<lods).map { o[i * lods + $0]! }
            let trace = g.removeLast()
            g += [t[i]!.distant(1.44, 0.97), t[i]!.distant(2, 0.96)]
            for q in g + [trace] { q.leafy = true }
            return Model(lods: g, dist: [15, 40, 100, 300, 480, 750], shadow: 420, trace: trace, soft: 0.16, shade: 2)
        }
    }
}

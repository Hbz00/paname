import Metal
import simd
import Foundation

/// Curls as whole locks, light that finds its way into the depth of the hair, and the way hair swings.
extension Hair {
    /// what the hairdo knows about its head: where the parting runs, which way hair falls, what a hat covers
    struct Comb { var covered: (V3) -> Bool, press: (V3) -> Float, fall: (V3, V3) -> V3, along: (V3) -> V3, side: Float, hat: Bool }

    /// A head of curls. Every lock is one line that falls like any hair, and a band of strands that winds round it like a spring: big ones, small ones, and thin ones that stand off by themselves
    static func ringlets(_ G: Groom, _ k: Comb, _ roots: (Int, Float) -> [Root], crown: [Root], whorl: [Root]) {
        let w = G.w, s = G.s, zelie = w.name.hasPrefix("zelie"), full: Float = zelie ? 0.050 : 0.046 * G.own.r(0.70, 1.12),
            base: Float = zelie ? 0.298 : G.own.r(0.22, 0.34), size: Float = zelie ? 1 : G.own.r(0.80, 1.18),
            tight: Float = zelie ? 1 : G.own.r(0.85, 1.2)
        G.slim = 0.85
        // three sorts: the mass of the hair, thinner locks between, and wisps
        for (sort, list) in [
            (
                0,
                roots(zelie ? 250 : 215, 0.76) + crown.enumerated().filter { $0.offset % 9 == 0 }.map { $0.element } + whorl
                    + roots(230, 0.5).filter { $0.n.z < 0.1 && $0.p.y < s.c.y + 0.02 }
            ), (1, roots(zelie ? 130 : 100, 0.6)), (2, roots(zelie ? 170 : 110, 0.5))
        ] {
            for q in list where !k.covered(q.p) && (sort == 0 || q.in1 > 0.7) {
                let u = simd_normalize(q.p - s.c), a = k.along(u),
                    ly: Float = sort == 2 ? 0.80 + 0.20 * G.r.f() : clampf(0.70 * smooth(-0.95, 0.72, u.y) + 0.30 * G.r.f(), 0, 1),
                    pr = k.press(q.p), off = smooth(0, 0.12, simd_length(u - a)), sd: Float = u.x > a.x ? 1 : -1
                var o = Strip()
                o.look = .lock
                o.id = G.r.f()
                o.root = q.n
                o.layer = ly
                o.show = mix(0.7, 1, q.in1)
                o.tone = clampf(0.5 + (G.noise(q.p * 34) - 0.5) * 0.7 + G.r.r(-0.25, 0.25), 0, 1)
                let big = G.r.f(),
                    r0: Float =
                        (sort == 0
                            ? (big < 0.25 ? G.r.r(0.0092, 0.0122) : (big < 0.75 ? G.r.r(0.0068, 0.0092) : G.r.r(0.0046, 0.0068)))
                            : (sort == 1 ? G.r.r(0.0036, 0.0062) : G.r.r(0.0030, 0.0070))) * size
                o.coil = r0 * mix(0.65, 1, q.in1)
                o.w =
                    (sort == 0 ? r0 * G.r.r(0.95, 1.50) : (sort == 1 ? r0 * G.r.r(1.0, 1.5) : G.r.r(0.0009, 0.0020))) * mix(0.55, 1, q.in1)
                o.tip = 0.55
                var
                    len =
                        base * (sort == 2 ? G.r.r(0.45, 0.85) : G.r.r(0.72, 1.06)) * mix(1.10, 0.86, ly) * mix(0.60, 1, q.in1)
                        * mix(1, 0.86, smooth(0.35, 0.95, abs(u.x))) * mix(0.80, 1, smooth(-0.85, 0.20, u.y)),
                    gap = (0.004 + full * ly) * mix(0.35, 1, pr) + (sort == 2 ? 0.017 * G.r.f() * smooth(0.95, 0.3, u.y) : 0)
                var d =
                    k.fall(u, q.n) * mix(0.25, 1, off) + q.n * mix(0.40, 0.80, smooth(0.3, 0.9, u.y)) * pr * mix(1.3, 1, off)
                    + V3(0, 0, -0.42 * smooth(0.1, 0.7, u.z)) + G.jit(0.24)
                if q.uv.y > 0.85 { d = q.n * 0.45 + V3(0, -0.9, 0) + G.jit(0.40) }  // out from under a helmet
                let near = 1 - smooth(0.05, 0.42, simd_length(u - a))
                if near > 0 {
                    if G.r.f() < 0.45 * near { d.x = -d.x }
                    d = mix3(d, u * 0.85 + V3(G.r.r(-0.75, 0.75), 0.30, G.r.r(-0.6, 0.15) - 1.0 * smooth(-0.1, 0.35, u.z)), near * 0.80)
                    gap = mix(gap, 0.006 + 0.60 * full * ly, near)
                    len *= mix(1, 0.78, near * smooth(-0.2, 0.3, u.z))
                }
                let wall = s.c.z + 0.012, wide: Float = 0.084, wave = G.jit(1), ph = G.r.f() * 6.28
                // the face stays free, and what is long hangs down the back; over the head nothing stands up like a hook
                let p = G.grow(q.p, q.n, d, len: len, heavy: 17, gap: gap, steps: 32, body: true, smoothing: 7) { p, d, x in
                    if p.y > s.c.y - 0.03 { G.hug(&p, gap * 1.05 + 0.006) }
                    let free = smooth(0.004, 0.075, q.p.y - p.y), lim = wide * free
                    if p.z > s.c.z + 0.010 && abs(p.x) < lim {
                        p.x += (sd * lim - p.x) * 0.35
                        d = simd_normalize(d + V3(sd * 0.12, 0, -0.10))
                    }
                    if p.y < s.c.y + 0.030 && p.y > s.c.y - 0.16 && p.z > wall {
                        p.z += (wall - p.z) * 0.22
                        d = simd_normalize(V3(d.x, d.y, min(d.z, 0) - 0.10))
                    }
                    let drop = s.c.y - p.y, low = smooth(0.030, 0.13, drop), lim2 = mix(0.128, 0.088, smooth(0.06, 0.25, drop))
                    if abs(p.x) > lim2 {
                        p.x += (sd * lim2 - p.x) * 0.24 * low
                        d = simd_normalize(V3(d.x * (1 - 0.45 * low), d.y, d.z))
                    }
                    let rear = s.c.z - 0.014
                    if p.z > rear { p.z += (rear - p.z) * 0.16 * low }
                    d = simd_normalize(d + wave * 0.105 * sin(x * 42 + ph))
                    return true
                }
                if p.count < 5 { continue }
                o.p = Groom.even(p, rowsOfLock)
                let L = zip(o.p, o.p.dropFirst()).reduce(Float(0)) { $0 + simd_distance($1.0, $1.1) }
                if L < 0.03 { continue }
                let free = G.r.f(), pitch = o.coil * mix(2.5, 8.2, pow(free, 1.35)) * tight + (sort == 2 ? 0.010 : 0)
                o.turns = min(L / pitch, 31) * (G.r.chance(0.5) ? 1 : -1)
                for i in 0..<rowsOfLock {
                    let dir = simd_normalize(o.p[min(i + 1, rowsOfLock - 1)] - o.p[max(i - 1, 0)] + V3(0, -1e-5, 0))
                    o.out.append(G.tangent(V3(o.p[i].x - s.c.x, max(o.p[i].y - s.c.y, 0), o.p[i].z - s.c.z + 1e-4), dir))
                }
                if o.p.contains(where: {
                    ($0.y < s.c.y + 0.024 && $0.y > s.c.y - 0.13 && $0.z > s.c.z + 0.050 && abs($0.x) < 0.070)
                        || G.g.overFace($0, sort == 2 ? 0.002 : 0.006, 0.058)
                }) {
                    continue
                }
                G.locks.append(o)
                // the strands of a big lock do not keep together: one or two thinner bands run along beside it, a little before or behind, and come apart towards the end
                if sort == 0 {
                    for _ in 0..<(r0 > 0.0066 * size ? 2 : 1) {
                        var b = o
                        b.id = o.id + (G.r.chance(0.5) ? 1 : -1) * G.r.r(0.09, 0.30) / 7
                        if b.id < 0 || b.id > 1 { continue }
                        b.w = r0 * G.r.r(0.35, 0.95)
                        b.coil = o.coil * G.r.r(0.72, 1.22)
                        b.turns = o.turns * G.r.r(0.94, 1.06)
                        b.tone = clampf(o.tone + G.r.r(-0.18, 0.18), 0, 1)
                        let away = G.jit(0.011), short = G.r.r(0.74, 1.0)
                        b.turns *= short  // and none ends where the others do
                        for i in 0..<rowsOfLock {
                            let t = Float(i) / Float(rowsOfLock - 1), x = t * short * Float(rowsOfLock - 1), a = min(Int(x), rowsOfLock - 2)
                            b.p[i] = mix3(o.p[a], o.p[a + 1], x - Float(a)) + away * t
                        }
                        G.locks.append(b)
                    }
                }
            }
        }
        lone(G)
    }
    /// a curl that hangs by itself beside the head or lies on the neck like a drawing goes, and so does one that runs across an ear
    private static func lone(_ G: Groom) {
        let c = G.s.c, cell: Float = 0.013
        func key(_ p: V3) -> SIMD3<Int32> {
            let q = (p - c) / cell
            return SIMD3(Int32(q.x.rounded(.down)), Int32(q.y.rounded(.down)), Int32(q.z.rounded(.down)))
        }
        func over(_ p: V3) -> Bool {
            abs(p.y - c.y + 0.032) < 0.034 && p.z > c.z - 0.012 && p.z < c.z + 0.030 && abs(p.x) < 0.098 && abs(p.x) > 0.060
        }
        G.locks.removeAll { o in o.w > 0.0025 && o.p.dropFirst(2).contains(where: over) }
        for _ in 0..<2 {
            var near: [SIMD3<Int32>: Set<Int>] = [:]
            for (i, o) in G.locks.enumerated() where o.w > 0.0025 {
                for j in 1..<o.p.count {
                    for t in [Float(0), 0.5] { near[key(mix3(o.p[j - 1], o.p[j], t)), default: []].insert(Int(o.id * 7) &+ i / 3 &* 8) }
                }
            }
            func alone(_ p: V3, _ i: Int) -> Bool {
                let k = key(p)
                var n = Set<Int>()
                for x in Int32(-1)...1 {
                    for y in Int32(-1)...1 { for z in Int32(-1)...1 { if let q = near[k &+ SIMD3(x, y, z)] { n.formUnion(q) } } }
                }
                return n.count < 4
            }
            let gone = Set(
                G.locks.indices.filter { i in
                    let o = G.locks[i]
                    return o.w > 0.0025 && (4..<11).filter { alone(o.p[$0], i) }.count >= 4
                })
            if gone.isEmpty { break }
            G.locks = G.locks.enumerated().filter { !gone.contains($0.offset) }.map(\.element)
        }
    }
    /// points kept of the line a lock winds round
    static let rowsOfLock = 14

    /// How much light finds its way to a place in the hair: all strips are counted into small cells, and from every point the way out is walked in a few directions. This is what lets locks stand before each other instead of lying in one plane
    struct Depth {
        let lo: V3, h: Float = 0.0055, n: SIMD3<Int>
        var c: [Float]
        init(_ l: [Strip]) {
            var a = V3(repeating: 9), b = V3(repeating: -9)
            for q in l {
                for p in q.p {
                    a = simd_min(a, p)
                    b = simd_max(b, p)
                }
            }
            lo = a - V3(repeating: 0.03)
            let e = (b - lo + V3(repeating: 0.03)) / h
            n = SIMD3(max(Int(e.x), 1), max(Int(e.y), 1), max(Int(e.z), 1))
            c = Array(repeating: 0, count: n.x * n.y * n.z)
            for q in l where q.look != .single {
                let m = q.p.count
                for i in 1..<m {
                    let L = simd_distance(q.p[i], q.p[i - 1]), k = max(1, Int(L / h + 0.5)), v = Float(i) / Float(m - 1),
                        w =
                            (q.look == .lock ? q.w * 1.25 : (q.look == .rope || q.look == .braid ? q.w * 1.8 : q.w * 0.8))
                            * mix(1, q.tip, v * v) * L / Float(k)
                    for j in 0..<k { if let o = at(q.p[i - 1] + (q.p[i] - q.p[i - 1]) * ((Float(j) + 0.5) / Float(k))) { c[o] += w } }
                }
            }
            // softened once along every axis; then the share of a cell's face that is covered
            for st in [1, n.x, n.x * n.y] {
                var e = c
                if c.count > 2 * st { for i in st..<(c.count - st) { e[i] = c[i] * 0.5 + (c[i - st] + c[i + st]) * 0.25 } }
                c = e
            }
            let s = 0.5 / (h * h)
            for i in c.indices { c[i] *= s }
        }
        func at(_ p: V3) -> Int? {
            let q = (p - lo) / h
            if q.x < 0 || q.y < 0 || q.z < 0 { return nil }
            let x = Int(q.x), y = Int(q.y), z = Int(q.z)
            return x < n.x && y < n.y && z < n.z ? (z * n.y + y) * n.x + x : nil
        }
        /// 1 outside, towards 0 deep inside. `o`: which way is out
        func open(_ p: V3, _ o: V3) -> Float {
            let up = V3(0, 1, 0), t = simd_length(simd_cross(o, up)) > 0.1 ? simd_normalize(simd_cross(o, up)) : V3(1, 0, 0)
            var s: Float = 0
            for (d, w) in [
                (o, Float(0.34)), (simd_normalize(o + up * 0.9), 0.30), (simd_normalize(o + t * 0.9 + up * 0.2), 0.18),
                (simd_normalize(o - t * 0.9 + up * 0.2), 0.18)
            ] {
                var a: Float = 0
                for i in 1...8 { if let j = at(p + d * (h * (0.6 + Float(i)))) { a += c[j] } }
                s += w * exp(-a * 0.85)
            }
            return s
        }
    }
}

/// Hair that hangs lags behind the head: a weight on a soft spring, somewhere among the ends of the hair, that the head drags along, wind pushes and rain makes heavier. One for every person who is drawn; the graphics chip bends the hair towards it
final class Sway {
    private var x = V3.zero, v = V3.zero, a = V3.zero, seen = -9
    private(set) var now = V3.zero, old = V3.zero
    /// `at`: where the weight would hang at rest, in the world; `kind`: 1 straight hair, 2 curls, 3 a tail; `picture`: number of this picture, `shift`: how far the middle of the world was moved since the last one; `front`: which way the head looks
    func step(_ at: V3, _ kind: Int, _ dt: Float, _ picture: Int, _ shift: V3, _ wind: V3, _ wet: Float, _ front: V3) {
        if picture == seen { return }
        x += shift
        a += shift
        if picture != seen + 1 || simd_distance(at, a) > 1.2 {
            x = at
            v = .zero
            a = at
            now = .zero
            old = .zero
            seen = picture
            return
        }
        seen = picture
        old = now
        let dt = min(dt, 0.05)
        if dt < 1e-5 { return }
        let f: Float = kind == 3 ? 1.35 : (kind == 2 ? 2.3 : 1.9), k = f * f * 39.5,
            loss = 2 * (kind == 2 ? 0.20 : 0.26) * (1 + wet * 0.8) * k.squareRoot(), air: Float = (kind == 3 ? 0.8 : 1.1) * (1 - 0.6 * wet),
            va = (at - a) / dt, n = max(1, Int((dt / 0.009).rounded(.up))), e = dt / Float(n), from = a
        for i in 1...n {
            let p = from + (at - from) * (Float(i) / Float(n))
            var g = (p - x) * k
            g += (va - v) * loss
            g += (wind - v) * air
            v += g * e
            x += v * e
        }
        a = at
        var o = x - at
        let
            most: Float =
                (kind == 3 ? 0.16 : (kind == 2 ? 0.055 : 0.060)) * (1 + 0.7 * smooth(4, 14, simd_length(va))) /* riding, it streams */,
            l = simd_length(o)
        if l > most * 3 {
            x = at + o * (most * 3 / l)
            v = v * 0.5 + va * 0.5
        }
        o.y *= kind == 2 ? 0.9 : 0.35
        let into = simd_dot(o, front)
        if into > 0 { o -= front * (into * 0.85) } /* what hangs behind cannot swing through the neck and the coat */
        now = o * (most / (most * most + l * l).squareRoot()) * (1 - 0.45 * wet)
    }
    /// the breath of air in a street, the same for everybody near each other
    static func wind(_ p: V3, _ t: Float) -> V3 {
        let g = 0.55 + 0.45 * sin(t * 0.7 + p.x * 0.05 + p.z * 0.04)
        return V3(sin(t * 1.3 + p.x * 0.3) * 0.7 + 0.8, 0.15 * sin(t * 2.1 + p.z), sin(t * 1.1 + p.z * 0.35 + 1.7) * 0.8) * (g * 1.5)
    }
}

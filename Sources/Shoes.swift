import simd
import Foundation

/// The form a laced shoe is made on: its outline on the ground, how high it is, and the skin between the two.
private struct Last {
    let heel: V3, d: V3, x: V3, len: Float, wide: Float, inner: Float, run: Bool
    // the outline by its length, 0 at the toe, .5 at the heel: share of the length, place (along, outwards), way out
    var ring: [(t: Float, p: V2, n: V2)] = []
    /// half the width there; the inside of a foot is hollow, the outside is not
    func half(_ t: Float, _ out: Bool) -> Float {
        let e: Float = pow(max(1 - pow(abs(2 * t - 1), 4.2), 0), 0.46),
            W: Float = mix(0.70, 1, smooth(0.22, 0.68, t)) * mix(1, 0.88, smooth(0.80, 1, t)), h: Float = (t - 0.42) / 0.15
        return wide * e * W * (1 - (out ? 0.02 : 0.15) * exp(-h * h))
    }
    private static func table(_ a: [V2], _ t: Float) -> Float {
        var i = 0
        while i < a.count - 2 && t > a[i + 1].x { i += 1 }
        let u = clampf((t - a[i].x) / (a[i + 1].x - a[i].x), 0, 1), s0 = i > 0 ? (a[i + 1].y - a[i - 1].y) / (a[i + 1].x - a[i - 1].x) : 0,
            s1 = i + 2 < a.count ? (a[i + 2].y - a[i].y) / (a[i + 2].x - a[i].x) : (a[i + 1].y - a[i].y) / (a[i + 1].x - a[i].x),
            w = a[i + 1].x - a[i].x, u2 = u * u, u3 = u2 * u
        return a[i].y * (2 * u3 - 3 * u2 + 1) + s0 * w * (u3 - 2 * u2 + u) + a[i + 1].y * (3 * u2 - 2 * u3) + s1 * w * (u3 - u2)
    }
    /// top of the shoe along its middle, and top of the sole, both over the ground
    func high(_ t: Float) -> Float {
        Last.table(
            [
                V2(0, 0.078), V2(0.12, 0.083), V2(0.27, 0.086), V2(0.36, 0.097), V2(0.50, 0.083), V2(0.64, 0.066), V2(0.78, 0.054),
                V2(0.90, 0.046), V2(1, 0.036)
            ], t) + spring(t) * 0.8 + (run ? 0.006 * smooth(0.7, 0.1, t) : 0)
    }
    func deck(_ t: Float) -> Float { (run ? mix(0.038, 0.025, smooth(0.10, 0.75, t)) : 0.026) + spring(t) }
    /// the toe is turned up a little
    func spring(_ t: Float) -> Float {
        let q = smooth(0.74, 1.04, t)
        return 0.013 * q * q
    }
    init(heel: V3, d: V3, len: Float, wide: Float, inner: Float, run: Bool) {
        self.heel = heel
        self.d = d
        self.len = len
        self.wide = wide
        self.inner = inner
        self.run = run
        x = V3(d.z, 0, -d.x)
        var q: [(Float, V2)] = []
        for i in 0..<360 {
            let a = Float(i) / 360 * 2 * .pi, t = (cos(a) + 1) / 2, S: Float = sin(a) >= 0 ? 1 : -1
            q.append((t, V2(t * len, S * half(t, S != inner) + 0.010 * inner * smooth(0.52, 1, t))))
        }
        var L: [Float] = [0]
        for i in 1...360 { L.append(L[i - 1] + simd_distance(q[i % 360].1, q[i - 1].1)) }
        var k = 0
        let n = 240
        for j in 0..<n {
            let want = L[360] * Float(j) / Float(n)
            while L[k + 1] < want { k += 1 }
            let u = (want - L[k]) / max(L[k + 1] - L[k], 1e-6), a = q[k], b = q[(k + 1) % 360]
            ring.append((mix(a.0, b.0, u), mix2(a.1, b.1, u), .zero))
        }
        for j in 0..<n {
            let e = ring[(j + 2) % n].p - ring[(j + n - 2) % n].p
            ring[j].n = simd_normalize(V2(e.y, -e.x)) * (e.y * ring[j].n.x >= 0 ? 1 : 1)
        }
        let m = ring[0].n.x > 0 ? Float(1) : -1
        for j in 0..<n { ring[j].n *= m }
    }
    func at(_ q: V2, _ y: Float) -> V3 { heel + d * q.x + x * q.y + V3(0, y, 0) }
    func edge(_ u: Float) -> (t: Float, p: V2, n: V2) {
        let f = (u - floor(u)) * Float(ring.count), i = Int(f) % ring.count, a = ring[i], b = ring[(i + 1) % ring.count], k = f - floor(f)
        return (mix(a.t, b.t, k), mix2(a.p, b.p, k), mix2(a.n, b.n, k))
    }
    /// a place on the sole's side: `grow` out from the outline
    func sole(_ u: Float, _ grow: Float, _ y: Float) -> V3 {
        let e = edge(u)
        return at(e.p + e.n * grow, y)
    }
    /// a place on the upper: `v` 0 at the sole, 1 along the middle of the top
    func skin(_ u: Float, _ v: Float, _ off: Float = 0) -> V3 {
        let e = edge(u), b = clampf(v, 0, 1) * .pi / 2, back = smooth(0.26, 0.04, e.t), cb = pow(max(cos(b), 0), mix(0.74, 0.36, back)),
            sb = pow(max(sin(b), 0), 0.86), mid = clampf(e.t, 0.075, 0.80), bow: Float = 0.010 * smooth(0.52, 1, mid) + 0.004,
            top = V2(mid * len, inner * bow), base: V2 = e.p - e.n * 0.0015
        let p: V2 = top + (base - top) * cb + e.n * (off * cb), t: Float = clampf(p.x / len, 0, 1), y0: Float = deck(e.t) - 0.002,
            y: Float = y0 + (high(t) - y0) * sb + off * sb
        return at(p, y)
    }
    /// the way round to that share of the length, on the side `s` (1 or -1)
    func turn(_ t: Float, _ s: Float) -> Float {
        var a: Float = 0, b: Float = 0.5
        for _ in 0..<16 {
            let m = (a + b) / 2
            if edge(m).t > t { a = m } else { b = m }
        }
        return s > 0 ? a : 1 - a
    }
}

extension Wardrobe {
    /// flat laced shoes, some made for a court, some for running: a sole of two rubbers, an upper drawn over the last, what is sewn on it, laces, a sock
    static func trainers(_ o: Wear, _ w: Persona, _ l: Int, _ s: inout Cast.Soup, _ k: Cast.Skel) {
        let seed = Hair.seed(w.name), run = seed >> 3 & 3 == 0, lum = simd_dot(o.col, V3(0.33, 0.34, 0.33)), n = 44,
            light = simd_mix(o.col, V3(0.50, 0.49, 0.46), V3(repeating: 0.7)),
            rubber = run ? light : (lum > 0.2 ? simd_mix(o.col, o.col2, V3(repeating: 0.6)) : o.col2),
            under: V3 = seed >> 5 & 3 == 0 ? V3(0.20, 0.135, 0.080) : (run ? V3(0.045, 0.044, 0.043) : rubber * 0.80)
        let tone = lum > 0.2 ? o.col * V3(0.62, 0.60, 0.57) : o.col * 1.35 + V3(repeating: 0.008),
            heelCol =
                w.name.hasPrefix("zelie")
                ? V3(0.075, 0.060, 0.040)
                : [tone, V3(0.030, 0.036, 0.055), V3(0.045, 0.062, 0.050), tone, V3(0.11, 0.045, 0.038), tone][Int(seed % 6)],
            lace = lum > 0.06 ? V3(0.52, 0.51, 0.48) : V3(0.20, 0.195, 0.19), from = s.v.count
        defer {
            s.cut = 0
            within(from, &s, k)
        }
        for sd in ["L", "R"] {
            let F = k.pos[k.at("\(sd) Foot")], T = k.pos[k.at("\(sd) Toe0")], fb = UInt32(k.at("\(sd) Foot")),
                tb = UInt32(k.at("\(sd) Toe0")), d = simd_normalize(V3(T.x - F.x, 0, T.z - F.z)), len: Float = w.female ? 0.262 : 0.294,
                heel = V3(F.x, 0, F.z) - d * (len * 0.235), toeAt = simd_dot(T - heel, d) / len
            let g = Last(heel: heel, d: d, len: len, wide: w.female ? 0.0435 : 0.0495, inner: F.x > 0 ? -1 : 1, run: run), x = g.x
            func sk(_ p: V3) -> (UInt32, UInt32) {
                let t = simd_dot(p - heel, d) / len, q = smooth(toeAt - 0.06, toeAt + 0.10, t)
                return Fit.pack([fb: 1 - q + 0.001, tb: q])
            }
            /// rings round the sole: out from the outline, up from the ground (1: up to the deck)
            func rubberRing(_ r: [(Float, Float)], _ col: V3) {
                var t = Sheet(rows: r.count, cols: n, loop: true)
                for (out, h) in r {
                    for j in 0..<n {
                        let u = Float(j) / Float(n), e = g.edge(u), sp: Float = g.spring(e.t),
                            swell: Float = run ? 0.0035 * sin(.pi * clampf(h, 0, 1)) * smooth(0.6, 0.1, e.t) : 0,
                            y: Float = sp + (g.deck(e.t) - sp) * h, p = g.sole(u, out + swell, y)
                        t.p.append(p)
                        t.uv.append(V2(Float(j) * 0.015, h * 0.028))
                        t.ao.append(h < 0.1 ? 0.45 : (h > 0.97 ? 0.7 : 1))
                        t.sk.append(sk(p))
                    }
                }
                emit(t, l, &s, col: col, weave: 2, kind: .hard)
            }
            rubberRing(
                l < 2
                    ? [(-0.005, 1.02), (0.0022, 1.02), (0.0036, 0.96), (0.0042, 0.72), (0.0040, 0.42), (0.0026, 0.38), (0.0026, 0.34)]
                    : [(-0.005, 1.02), (0.0036, 0.98), (0.0040, 0.36)], rubber)
            rubberRing(
                l < 2
                    ? [(0.0026, 0.34), (0.0044, 0.32), (0.0046, 0.10), (0.0026, 0.02), (-0.014, 0.0)]
                    : [(0.0040, 0.36), (0.0040, 0.06), (-0.010, 0.0)], under)
            // the underside, from edge to edge and a little hollow along the middle, with a tread
            do {
                let from: Float = l < 2 ? -0.014 : -0.010, m = n / 2
                var t = Sheet(rows: m + 1, cols: 3, loop: false)
                for i in 0...m {
                    let a = g.sole(Float(i) / Float(n), from, g.spring(g.edge(Float(i) / Float(n)).t)),
                        b = g.sole(1 - Float(i) / Float(n), from, g.spring(g.edge(1 - Float(i) / Float(n)).t)), flat = simd_distance(a, b),
                        c = (a + b) / 2 + V3(0, min(0.0030, flat * 0.06), 0)
                    for (q, p) in [a, c, b].enumerated() {
                        t.p.append(p)
                        t.uv.append(V2(simd_dot(p - heel, d), simd_dot(p - heel, x)))
                        t.ao.append(q == 1 ? 0.62 : 0.55)
                        t.sk.append(sk(p))
                    }
                }
                emit(
                    t, l, &s, col: simd_mix(under * 0.8, V3(0.10, 0.092, 0.082), V3(repeating: 0.5)), weave: 2, kind: .hard,
                    like: Array(repeating: V3(0, -1, 0), count: t.p.count))
            }
            s.cut = 3 | 5 << 2
            var t = Sheet(rows: 12, cols: n, loop: true)
            for i in 0..<12 {
                let v = 1 - Float(i) / 11
                for j in 0..<n {
                    let u = Float(j) / Float(n), p = g.skin(u, v)
                    t.p.append(p)
                    t.uv.append(V2(simd_dot(p - heel, d) / len, simd_dot(p - heel, x) + p.y))
                    t.ao.append(i == 11 ? 0.55 : (i == 10 ? 0.85 : 1))
                    t.sk.append(sk(p))
                }
            }
            emit(t, l, &s, col: o.col, weave: o.weave)
            s.cut = 0
            if l < 2 {
                /// a piece sewn on: from `a` to `b` round the shoe, between two heights that may change on the way
                func piece(
                    _ a: Float, _ b: Float, _ m: Int, _ r: Int, _ low: (Float) -> Float, _ top: (Float) -> Float, _ col: V3, _ weave: Int,
                    thick: Float = 0.0013
                ) {
                    var t = Sheet(rows: r + 2, cols: m + 2, loop: false), like: [V3] = []
                    for i in 0..<(r + 2) {
                        for c in 0..<(m + 2) {
                            let q = Float(max(min(c - 1, m - 1), 0)) / Float(m - 1), v0 = low(q),
                                v = mix(v0, top(q), Float(max(min(i - 1, r - 1), 0)) / Float(r - 1)),
                                rim = i == 0 || c == 0 || i == r + 1 || c == m + 1, p = g.skin(mix(a, b, q), v, rim ? -0.0006 : thick)
                            t.p.append(p)
                            t.uv.append(V2(q * 0.12, v * 0.07))
                            t.ao.append(rim ? 0.45 : 1)
                            t.sk.append(sk(p))
                            like.append(simd_normalize(p - heel - d * clampf(simd_dot(p - heel, d), 0.04, len - 0.05) - V3(0, 0.02, 0)))
                        }
                    }
                    emit(t, l, &s, col: col, weave: weave, like: like)
                }
                /// a line of stitches over the shoe
                func stitch(_ q: [(Float, Float)], _ off: Float, _ col: V3) {
                    var t = Sheet(rows: q.count, cols: 3, loop: false), like: [V3] = [], L: Float = 0
                    let c = q.map { g.skin($0.0, $0.1, off) }
                    for i in c.indices {
                        let along = simd_normalize(c[min(i + 1, c.count - 1)] - c[max(i - 1, 0)]),
                            out = simd_normalize(c[i] - heel - d * clampf(simd_dot(c[i] - heel, d), 0.04, len - 0.05) - V3(0, 0.02, 0)),
                            side = simd_normalize(simd_cross(along, out))
                        if i > 0 { L += simd_distance(c[i], c[i - 1]) }
                        for m in 0..<3 {
                            let v = Float(m) - 1
                            t.p.append(c[i] + side * (v * 0.0045) + out * 0.0003)
                            t.uv.append(V2(v * 0.0045, L))
                            t.ao.append(1)
                            t.sk.append(sk(c[i]))
                            like.append(out)
                        }
                    }
                    emit(t, 0, &s, col: col, weave: 14, like: like)
                }
                let fine = l == 0
                piece(
                    0.385, 0.615, fine ? 13 : 7, fine ? 5 : 3, { _ in 0.02 }, { q in mix(0.30, 0.70, pow(sin(q * .pi), 0.7)) }, heelCol, 5)
                if run || seed >> 7 & 1 == 0 {
                    piece(-0.125, 0.125, fine ? 15 : 7, fine ? 4 : 3, { _ in 0.02 }, { q in 0.26 + 0.16 * sin(q * .pi) }, tone, 5)
                }
                for z in [Float(1), -1] {
                    let a = g.turn(0.68, z), b = g.turn(0.345, z)
                    piece(a, b, fine ? 9 : 5, 3, { q in mix(0.60, 0.50, q) }, { q in mix(0.76, 0.84, q) }, tone, 5, thick: 0.0018)
                    if fine {
                        let c = g.turn(0.44, z), e = g.turn(0.56, z)
                        stitch(
                            (0...6).map { i in
                                let q = Float(i) / 6
                                return (mix(c, e, q * q), mix(0.52, 0.04, q))
                            }, 0, o.col * 0.94)
                        if !run {
                            let f = g.turn(0.26, z), h = g.turn(0.20, z)
                            stitch(
                                (0...5).map { i in
                                    let q = Float(i) / 5
                                    return (mix(f, h, q), mix(0.56, 0.04, q))
                                }, 0, o.col * 0.94)
                        }
                    }
                }
            }
            if l == 0 {
                /// where a lace goes in; between them it lies on the tongue
                func hole(_ q: Float, _ v: Float) -> V3 {
                    let t = 0.375 + q * 0.054
                    return heel + d * (t * len) + x * (v * g.half(t, true) * (0.40 + 0.02 * q) + 0.004 * g.inner)
                        + V3(0, g.high(t) + 0.0030 - 0.0050 * v * v, 0)
                }
                func string(_ c: [V3], _ wide: Float) {
                    emit(
                        tube(c, Array(repeating: V3(0, 1, 0), count: c.count), { _ in wide }, { _ in wide * 0.36 }, 6, sk: sk), 0, &s,
                        col: lace, weave: 10)
                }
                for q in 0..<6 {
                    for v in [Float(1), -1] {
                        let p = hole(Float(q), v * 1.06) - V3(0, 0.0012, 0)
                        emit(
                            blob(p, V3(0.0030, 0.0012, 0.0030), n: 2, seg: 6, sk: sk(p)), 0, &s,
                            col: lum > 0.2 ? o.col * 0.42 : o.col * 0.6, weave: 0, kind: .hard)
                    }
                }
                for q in 0..<5 {
                    for v in [Float(1), -1] {
                        let a = hole(Float(q), v), b = hole(Float(q + 1), -v), over: Float = v > 0 ? 0.0042 : 0.0024
                        string(
                            (0...5).map { i in
                                let u = Float(i) / 5
                                return mix3(a, b, u) + V3(0, over * sin(u * .pi), 0)
                            }, 0.0033)
                    }
                }
                string((0...4).map { hole(5, 1 - Float($0) / 2) }, 0.0033)
                let knot: V3 = hole(0, 0) + V3(0, 0.0045, 0) - d * 0.004
                emit(blob(knot, V3(0.0052, 0.0036, 0.0042), n: 2, seg: 8, sk: sk(knot)), 0, &s, col: lace, weave: 10)
                for v in [Float(1), -1] {
                    string(
                        (0...8).map { i in
                            let u = Float(i) / 8, e: Float = sin(u * .pi), fwd: Float = 0.012 * sin(u * 2 * .pi) + 0.005 * e,
                                drop: Float = 0.010 * e * e
                            return knot + x * (v * 0.026 * e) + d * fwd - V3(0, drop, 0)
                        }, 0.0026)
                    string(
                        [knot, knot + x * (v * 0.012) + d * 0.014 - V3(0, 0.004, 0), knot + x * (v * 0.021) + d * 0.027 - V3(0, 0.012, 0)],
                        0.0024)
                }
            }
            // a padded collar round the ankle, the tongue, and the sock in it
            let C = k.pos[k.at("\(sd) Calf")], up = simd_normalize(C - F)
            if l < 2 {
                let m = l == 0 ? 20 : 12,
                    ring = (0...m).map { i -> V3 in
                        let a = Float(i) / Float(m) * 2 * .pi, back = max(-cos(a), 0)
                        return V3(F.x, 0, F.z) + d * (cos(a) * (cos(a) > 0 ? 0.043 : 0.047) - 0.001) + x
                            * (sin(a) * (w.female ? 0.030 : 0.035))
                            + V3(0, g.high(0.2) - 0.003 + 0.007 * cos(a) + 0.012 * back * back - 0.004 * abs(sin(a)), 0)
                    }
                emit(
                    tube(ring, ring.map { _ in V3(0, 1, 0) }, { _ in 0.0058 }, { _ in 0.0080 }, l == 0 ? 8 : 5, sk: { _ in (fb, 255) }), l,
                    &s, col: tone, weave: 10)
                let lie: V3 = simd_normalize(V3(0, 1, 0) - d * 0.70), tg: V3 = heel + d * (0.372 * len) + V3(0, g.high(0.372) + 0.010, 0),
                    turn = simd_quatf(simd_float3x3(x, lie, simd_normalize(simd_cross(x, lie))))
                emit(
                    blob(tg, V3(0.022, 0.026, 0.0050), n: 3.2, seg: l == 0 ? 12 : 8, rot: turn, sk: (fb, 255)), l, &s, col: o.col * 0.95,
                    weave: 10)
                emit(
                    tube(
                        [F - V3(0, 0.01, 0), F + up * 0.05, F + up * 0.095], Array(repeating: V3(0, 0, 1), count: 3),
                        { i in (w.female ? 0.034 : 0.040) - 0.006 * i }, { i in (w.female ? 0.038 : 0.045) - 0.007 * i }, 12,
                        sk: { _ in (fb | UInt32(k.at("\(sd) Calf")) << 8, 100 | 155 << 8) }), l, &s,
                    col: Wear.quiet(w.dye[4] ?? V3(0.5, 0.5, 0.5)), weave: 2)
            }
        }
    }
    /// what of a shoe is higher than the hem over it stays inside the trouser leg. All layers of the shoe give way by the same amount, or the upper would come through what is sewn on it
    private static func within(_ from: Int, _ s: inout Cast.Soup, _ k: Cast.Skel) {
        let A = 36, H = 26, step: Float = 0.007
        for sd in ["L", "R"] {
            let F = k.pos[k.at("\(sd) Foot")], side: Float = F.x > 0 ? 1 : -1
            var leg: [V3] = []
            for v in s.v[0..<from] where v.py < 0.19 && v.px * side > 0 && v.aux >> 24 == UInt32(Cast.Kind.cloth.rawValue) << 4 | 2 {
                leg.append(V3(v.px, v.py, v.pz))
            }
            if leg.count < 12 { continue }
            var m = V3(0, 0, 0)
            for p in leg { m += p / Float(leg.count) }
            let ring = leg.map { p in (dir: simd_normalize(V2(p.x - m.x, p.z - m.z)), r: simd_length(V2(p.x - m.x, p.z - m.z)), y: p.y) }
            func spot(_ i: Int) -> (a: Float, h: Float, r: Float) {
                let x = s.v[i].px - m.x, z = s.v[i].pz - m.z
                return ((atan2(x, z) / (2 * .pi) + 1) * Float(A), clampf(s.v[i].py / step, 0, Float(H - 1) - 0.01), simd_length(V2(x, z)))
            }
            let mine = (from..<s.v.count).filter { s.v[$0].px * side > 0 }
            var far = [Float](repeating: 0, count: A * H), give = far
            for i in mine {
                let q = spot(i), a = Int(q.a.rounded()), h = Int(q.h.rounded())
                for da in -1...1 {
                    for dh in -1...1 where h + dh >= 0 && h + dh < H {
                        let x = ((a + da) % A + A) % A * H + h + dh
                        far[x] = max(far[x], q.r)
                    }
                }
            }
            for a in 0..<A {
                let w0 = Float(a) / Float(A) * 2 * .pi, u = V2(sin(w0), cos(w0)), near = ring.filter { simd_dot($0.dir, u) > 0.94 }
                guard let hem = near.map(\.y).min() else { continue }
                for h in 0..<H {
                    let y = Float(h) * step
                    var sum: Float = 0, w: Float = 0
                    for e in near {
                        let d = (e.y - y) / 0.012, f: Float = exp(-d * d - (1 - simd_dot(e.dir, u)) * 60)
                        sum += e.r * f
                        w += f
                    }
                    if w > 1e-3 { give[a * H + h] = min(max(far[a * H + h] - sum / w + 0.0075, 0), 0.030) * smooth(hem - 0.012, hem, y) }
                }
            }
            for i in mine {
                let q = spot(i)
                if q.r < 0.012 { continue }
                let a = Int(q.a), h = Int(q.h), fa = q.a - Float(a), fh = q.h - Float(h)
                func g(_ a: Int, _ h: Int) -> Float { give[a % A * H + min(h, H - 1)] }
                var d: Float = mix(mix(g(a, h), g(a + 1, h), fa), mix(g(a, h + 1), g(a + 1, h + 1), fa), fh)
                if s.v[i].aux >> 8 & 255 == 3 | 5 << 2 {
                    d += 0.0045 * smooth(0, 0.0012, d)
                } /* the upper is wider meshed than what lies on it */
                let z = max(q.r - d, 0.010) / q.r
                s.v[i].px = m.x + (s.v[i].px - m.x) * z
                s.v[i].pz = m.z + (s.v[i].pz - m.z) * z
            }
        }
    }
}

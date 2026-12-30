import simd
import Foundation

extension Wardrobe {
    /// half the way round that an apron covers, and how far up and down it goes: `len` down to the shins, `open` 1: no bib, tied at the waist
    private static let half: Float = 1.95
    private static func reach(_ o: Wear, _ f: Fit) -> (waist: Float, top: Float, low: Float) {
        let waist = f.hipY + 0.085
        return (waist, o.open < 0.5 ? f.neckY - 0.165 : waist + 0.012, mix(f.hipY - 0.20, 0.30, o.len))
    }
    /// the cloth of an apron: cut wider than the waist, drawn together there by its strings, hung from the neck by its strap, and for the rest free. It falls over the belly and the thighs, and what is too wide makes folds. Everything below the hips swings on bones of its own
    static func tied(_ o: Wear, _ w: Persona, _ f: Fit, _ ph: Float) -> Garment {
        let (waist, top, low) = reach(o, f), rows = Int(((top - low) / 0.0195).rounded()),
            g = Garment(o, rows: rows, wrap: false, along: 0, cap: 0, pit: 0), C = g.cols, chest: Float = w.female ? 0.62 : 0.66,
            bib = o.open < 0.5, cut = Folds.cut(w.body, 0), who = Folds.side(w), male = !w.female
        func wide(_ y: Float) -> Float {
            y > waist ? mix(half, chest, smooth(waist, waist + 0.17, y)) : half + 0.04 * smooth(waist, low, y)
        }
        func shirt(_ p: V3) -> Float { p.y > f.hipY - 0.06 ? max(Folds.stand(p, leg: false, male: male, cut: cut, who: who), 0) : 0 }
        g.p = Array(repeating: V3(0, 0, 0), count: g.body)
        g.uv = Array(repeating: V2(0, 0), count: g.body)
        var hang = [Float](repeating: 0, count: C + 1), at0 = 0
        for i in 0...rows {
            let y = mix(top, low, Float(i) / Float(rows))
            if y > waist - 0.004 { at0 = i }
            for j in 0...C {
                let a = (Float(j) / Float(C) * 2 - 1) * wide(y), r = f.out(y, a)
                var R = r + 0.009 + shirt(f.at(a, r, y))
                if y > waist {
                    for d in [Float(-0.12), 0.12] { R = max(R, (f.out(y, a + d) + 0.007) * 0.995) }
                } else {
                    R = max(R, hang[j] - 0.0015)
                }
                hang[j] = R
                g.p[g.at(i, j)] = f.at(a, R, y)
            }
        }
        let half1 = (0..<C).reduce(Float(0)) { $0 + simd_distance(g.p[g.at(at0, $1)], g.p[g.at(at0, $1 + 1)]) } / 2,
            slack: Float = o.weave == 1 ? 0.10 : 0.13
        for i in 0...rows {
            let y = mix(top, low, Float(i) / Float(rows))
            for j in 0...C {
                let v = Float(j) / Float(C) * 2 - 1
                g.uv[g.at(i, j)] = V2(
                    v * (y > waist ? mix(half1, half1 * chest / half, smooth(waist, waist + 0.17, y)) : half1) * (1 + slack), waist - y)
            }
        }
        let trunk = Around(top: top + 0.05) { p in
            let z = f.zc(p.y), a = atan2(p.x, p.z - z), m = simd_length(V2(p.x, p.z - z)), r = f.out(p.y, a),
                s = (f.out(p.y + 0.012, a) - f.out(p.y - 0.012, a)) / 0.024
            return (m - r - shirt(p)) / sqrt(1 + min(s * s, 40))
        }
        let m = Loom(g.p)
        for i in 0...rows {
            let y = mix(top, low, Float(i) / Float(rows)),
                more = 1 + slack * smooth(waist, waist - 0.05, y) + 0.02 * smooth(waist + 0.03, waist + 0.10, y)
            for j in 0...C {
                let a = g.at(i, j)
                if j < C { m.tie(a, g.at(i, j + 1), more, 0.9) }
                if j + 2 <= C { m.tie(a, g.at(i, j + 2), more, 0.16) }
                if i < rows {
                    m.tie(a, g.at(i + 1, j), 1, 0.95)
                    if j < C {
                        let d: Float = (1 + more) / 2
                        m.tie(a, g.at(i + 1, j + 1), d, 0.25)
                        m.tie(g.at(i + 1, j), g.at(i, j + 1), d, 0.25)
                    }
                }
                if i + 2 <= rows { m.tie(a, g.at(i + 2, j), 1, 0.16) }
            }
        }
        // held by the strings, and by the strap at the two corners of the bib, between which its edge sags a little
        for j in 0...C {
            m.w[g.at(at0, j)] = 0
            m.w[g.at(0, j)] = 0
            if bib {
                let v = Float(j) / Float(C) * 2 - 1
                m.p[g.at(0, j)].y -= 0.012 * (1 - v * v)
            }
        }
        var rnd = RNG(UInt64(abs(Int(ph * 900))) &+ 11)
        for i in m.p.indices where m.w[i] > 0 {
            let q = m.p[i]
            m.p[i] +=
                V3(rnd.r(-1, 1), 0, rnd.r(-1, 1)) * 0.003 + simd_normalize(V3(q.x, 0, q.z - f.zc(q.y)))
                * (0.006 * max(wave(Float(i % (C + 1)) * 0.42 + ph, 0), 0))
        }
        for (n, d, r) in [(170, Float(0.97), Float(0.12)), (30, 0.6, 0.4)] {
            m.fall(n, 4, damp: d, rub: r) { _, p in
                let e = trunk.at(p)
                return (
                    0.0075 + 0.0065 * smooth(waist + 0.01, waist + 0.05, p.y) + 0.0045 * smooth(waist - 0.02, waist - 0.08, p.y) - e.0, e.1
                )
            }
        }
        g.p = m.p
        settle(g, 0.2)
        g.far = g.p.map { f.tail($0) }
        for i in g.p.indices {
            let u = smooth(f.hipY + 0.035, f.hipY + 0.075, g.p[i].y)
            if u >= 1 {
                g.far[i] = f.bind(g.p[i], 1)
            } else if u > 0 {
                var d: [UInt32: Float] = [:]
                for (s, k) in [(g.far[i], 1 - u), (f.bind(g.p[i], 1), u)] {
                    for b in 0..<4 {
                        let x = Float(s.1 >> (8 * UInt32(b)) & 255)
                        if x > 0 { d[s.0 >> (8 * UInt32(b)) & 255, default: 0] += x * k }
                    }
                }
                g.far[i] = Fit.pack(d)
            }
        }
        g.sk = g.far
        hangs(g, .coat, f.hipY + 0.030, 4)
        g.flap!.closed = false
        g.flap!.fit(f)
        return g
    }

    /// draws an apron: the cloth on both sides, its turned edges, the strings with their bow, the strap round the neck and a pocket
    static func apron(_ o: Wear, _ w: Persona, _ l: Int, _ s: inout Cast.Soup, _ f: Fit, _ ph: Float, _ g: Garment) {
        let (waist, _, low) = reach(o, f), bib = o.open < 0.5, rows = g.rows + 1, cols = g.cols / 2 + 1, top0 = Folds.cut(w.body, 0),
            who = Folds.side(w)
        s.cut = 3 | UInt32(o.soil) << 5
        defer { s.cut = 0 }
        // the trousers under it lie a centimetre further in, or a fold of theirs comes through when a leg moves
        for i in s.v.indices
        where s.v[i].aux >> 24 == Cast.Kind.cloth.rawValue << 4 | 2 && s.v[i].py < waist + 0.01 && s.v[i].py > low - 0.02 {
            let v = s.v[i], p = V3(v.px, v.py, v.pz),
                in1 = 0.011 * smooth(low, low + 0.05, p.y) * smooth(half + 0.05, half - 0.25, abs(atan2(p.x, p.z - f.zc(p.y)))),
                q = p - Geo.normal(v.n) * in1
            s.v[i].px = q.x
            s.v[i].pz = q.z
        }
        // and what faces forward behind it, where nobody can look, is not there at all
        do {
            func gone(_ i: UInt32) -> Bool {
                let v = s.v[Int(i)]
                return v.aux >> 24 == Cast.Kind.cloth.rawValue << 4 | 2 && v.py < waist - 0.02 && v.py > low + 0.11
                    && v.pz > f.zc(v.py) + 0.012 && abs(atan2(v.px, v.pz - f.zc(v.py))) < 1.40 && Geo.normal(v.n).z > 0.05
            }
            var keep: [UInt32] = []
            keep.reserveCapacity(s.o.count)
            for t in stride(from: 0, to: s.o.count, by: 3) where !(gone(s.o[t]) && gone(s.o[t + 1]) && gone(s.o[t + 2])) {
                keep += [s.o[t], s.o[t + 1], s.o[t + 2]]
            }
            s.o = keep
        }
        // every second thread of the cloth is drawn. Under the strings and beside the bow it lies in shade
        var t = Sheet(rows: rows, cols: cols, loop: false), like: [V3] = [], line: [V3] = []
        for i in 0..<rows {
            for c in 0..<cols {
                let x = g.at(i, c * 2), p = g.p[x]
                t.p.append(p)
                t.uv.append(g.uv[x])
                t.ao.append(g.ao[x] * mix(0.62, 1, smooth(0.004, 0.030, waist - p.y)) * mix(0.8, 1, smooth(0.0, 0.03, abs(p.y - waist))))
                t.sk.append(g.sk[x])
                like.append(V3(p.x, 0, p.z - f.zc(p.y)))
            }
        }
        emit(t, l, &s, col: o.col, weave: o.weave, both: l < 2, like: like)
        if l > 1 { return }
        let away: (V3) -> V3 = { p in simd_normalize(V3(p.x, 0, p.z - f.zc(p.y))) }
        /// a strip along points of the cloth itself, with their bones, so that it goes wherever they go
        func along(_ q: [(Int, Int)], _ width: Float, _ thick: Float, _ off: Float = 0, shade: Float = 0.94) {
            let c = q.map { g.p[g.at($0.0, $0.1)] + g.n[g.at($0.0, $0.1)] * off }, n = q.map { g.n[g.at($0.0, $0.1)] }, m = l == 0 ? 8 : 6
            var t = tube(c, n, { _ in width }, { _ in thick }, m, sk: { _ in (0, 255) })
            for (i, x) in q.enumerated() { for k in 0..<m { t.sk[i * m + k] = g.sk[g.at(x.0, x.1)] } }
            emit(t, l, &s, col: o.col * shade, weave: o.weave)
        }
        func strip(_ c: [V3], _ out: (V3) -> V3, _ width: Float, _ thick: Float, _ sk: (V3) -> (UInt32, UInt32), shade: Float = 0.94) {
            emit(tube(c, c.map(out), { _ in width }, { _ in thick }, l == 0 ? 8 : 6, sk: sk), l, &s, col: o.col * shade, weave: o.weave)
        }
        along((0..<cols).map { (rows - 1, $0 * 2) }, 0.0085, 0.0021)
        along((0..<cols).map { (0, $0 * 2) }, 0.010, 0.0024, 0.0005)
        for j in [0, g.cols] { along((0..<rows).map { ($0, j) }, 0.0060, 0.0019) }
        // the strings: round the waist from side to side, over the cloth in front, and a bow behind. Around the waist, not the hips: a waiter ties his twice and in front
        s.cut = 3
        for i in 0..<37 {
            let a = Float(i) / 36 * 2 * .pi + .pi, y = waist + 0.004 + 0.003 * wave(a * 2 + ph, 1)
            line.append(
                f.at(
                    a,
                    max(f.out(y, a), f.out(y + 0.012, a), f.out(y - 0.012, a)) + 0.0125
                        + max(Folds.stand(f.at(a, f.out(y, a), y), leg: false, male: !w.female, cut: top0, who: who), 0), y))
        }
        strip(line, away, 0.0095, 0.0018, { p in f.bind(p, 1) }, shade: 0.88)
        let knot = line[bib ? 0 : 18] + away(line[bib ? 0 : 18]) * 0.006, ks = f.bind(knot, 1), z: Float = bib ? 1 : -1
        emit(blob(knot, V3(0.013, 0.011, 0.007), n: 2.4, seg: 8, sk: ks), l, &s, col: o.col * 0.88, weave: o.weave)
        for v in [Float(-1), 1] {
            strip(
                (0...7).map { i in
                    let u = Float(i) / 7, e = sin(u * .pi)
                    return knot + V3(v * 0.046 * e, 0.012 * sin(u * 2 * .pi) - 0.022 * e, -0.006 * e * z)
                }, away, 0.0080, 0.0014, { _ in ks }, shade: 0.9)
            strip(
                (0...5).map { i in
                    let u = Float(i) / 5
                    return knot
                        + V3(
                            v * (0.008 + 0.022 * u), -(v < 0 ? 0.17 : 0.145) * u,
                            (-0.004 + 0.004 * wave(u * 5, v)) * z + (bib ? 0 : 0.010 * u))
                }, away, 0.0080, 0.0012, { _ in ks }, shade: 0.9)
        }
        if bib {
            let map = Relief(s, f)
            for v in [Float(-1), 1] {
                let x = g.at(0, v < 0 ? 1 : g.cols - 1), e = g.p[x] + g.n[x] * 0.003, a1 = v * 1.12
                // up from the corner it is drawn straight, unless the chest is in the way, and then round the neck
                let p1 = crest(map, f, a1, 0.040)
                var c: [V3] = (0..<12).map { i in
                    let q = mix3(e, p1, Float(i) / 12), z = q.z - f.zc(q.y), a = atan2(q.x, z)
                    return i == 0 ? e : f.at(a, max(simd_length(V2(q.x, z)), map.at(q.y, a) + 0.0035), q.y)
                }
                for i in 0...14 {
                    let u = Float(i) / 14
                    c.append(crest(map, f, mix(a1, v * .pi, u), mix(0.040, 0.030, u)))
                }
                for _ in 0..<3 {
                    let q = c
                    for i in 1..<(c.count - 1) { c[i] = (q[i - 1] + q[i] * 2 + q[i + 1]) / 4 }
                }
                strip(
                    c, { p in simd_normalize(away(p) + V3(0, 1.8 * smooth(f.neckY - 0.13, f.neckY - 0.03, p.y), 0)) }, 0.0105, 0.0020,
                    { p in f.bind(p, 1) }, shade: 0.88)
            }
        }
        // a wide pocket below the strings, on the threads of the cloth: its mouth stands open a little, its other edges are sewn down
        s.cut = 3 | UInt32(o.soil) << 5
        let i0 = min(max(1, (0..<rows).first { waist - g.p[g.at($0, g.cols / 2)].y > 0.070 } ?? 1), rows - 10), j0 = g.cols / 2 - 10, H = 8,
            B = 10
        if rows - i0 > H + 2 {
            var q = Sheet(rows: H + 1, cols: B + 1, loop: false), ql: [V3] = []
            for i in 0...H {
                for c in 0...B {
                    let x = g.at(i0 + i, j0 + c * 2), rim = i == H || c == 0 || c == B, u = Float(i) / Float(H),
                        v = Float(c) / Float(B) * 2 - 1, open: Float = 0.0036 + 0.0075 * (1 - v * v) * pow(1 - u, 3)
                    q.p.append(g.p[x] + g.n[x] * (rim ? 0.0004 : open))
                    q.uv.append(g.uv[x] + V2(0.31, 0))
                    q.ao.append(rim ? 0.50 : (i == 0 ? 0.9 : 1))
                    q.sk.append(g.sk[x])
                    ql.append(g.n[x])
                }
            }
            emit(q, l, &s, col: o.col * 0.97, weave: o.weave, like: ql)
            do {
                let m = l == 0 ? 8 : 6, c = (0...B).map { q.p[$0] }
                var t = tube(c, (0...B).map { ql[$0] }, { _ in 0.0070 }, { _ in 0.0016 }, m, sk: { _ in (0, 255) })
                for i in 0...B { for k in 0..<m { t.sk[i * m + k] = q.sk[i] } }
                emit(t, l, &s, col: o.col * 0.95, weave: o.weave)
            }
        }
    }

    /// the top of the shoulder in a direction, so much away from the neck
    private static func crest(_ map: Relief, _ f: Fit, _ a: Float, _ off: Float, _ lift: Float = 0.0045) -> V3 {
        let R = f.neckR(a) + off
        var y = f.neckY + 0.05
        while y > f.neckY - 0.16 && map.at(y, a) < R { y -= 0.002 }
        return f.at(a, R, y + lift)
    }
    /// what a policeman wears over his shirt: a padded vest that ends above the belt, with pouches in front and the word on chest and back, and a belt with what hangs on it
    static func duty(_ o: Wear, _ w: Persona, _ l: Int, _ s: inout Cast.Soup, _ k: Cast.Skel, _ f: Fit) {
        let top = f.neckY - 0.085, low = f.hipY + 0.125, pit = f.neckY - 0.215, map = Relief(s, f), cloth = V3(0.0105, 0.0125, 0.0190),
            sk: (V3) -> (UInt32, UInt32) = { f.bind($0, 1) }, away: (V3) -> V3 = { p in simd_normalize(V3(p.x, 0, p.z - f.zc(p.y))) }
        /// a plate in its cover: it lies on what stands out furthest and bridges the rest, and it knows nothing of the arms
        struct Plate {
            let top: Float, low: Float, mid: Float
            var r: [Float]
            static let N = 24
            func at(_ y: Float, _ a: Float) -> Float {
                let N = Plate.N, u = clampf((top - y) / (top - low), 0, 1) * Float(N) - 0.001,
                    v = clampf(((a - mid) / 1.6 + 1) / 2, 0, 1) * Float(N) - 0.001, i = max(Int(u), 0), j = max(Int(v), 0),
                    x = max(u, 0) - Float(i), z = max(v, 0) - Float(j), W = N + 1
                return mix(mix(r[i * W + j], r[i * W + j + 1], z), mix(r[(i + 1) * W + j], r[(i + 1) * W + j + 1], z), x)
            }
        }
        func plate(_ mid: Float) -> Plate {
            let N = Plate.N, W = N + 1
            var base = [Float](repeating: 0, count: W * W)
            for i in 0...N {
                for j in 0...N {
                    let y = mix(top + 0.03, low - 0.03, Float(i) / Float(N)), a = mid + (Float(j) / Float(N) * 2 - 1) * 1.6
                    base[i * W + j] = min(map.at(y, a), f.out(y, a) + 0.024)
                }
            }
            var r = base
            for _ in 0..<26 {
                let q = r
                for i in 0...N {
                    for j in 0...N {
                        let e =
                            (q[max(i - 1, 0) * W + j] + q[min(i + 1, N) * W + j] + q[i * W + max(j - 1, 0)] + q[i * W + min(j + 1, N)]) / 4
                        r[i * W + j] = max(base[i * W + j], min(e, base[i * W + j] + 0.030))
                    }
                }
            }
            for _ in 0..<4 {
                let q = r
                for i in 1..<N {
                    for j in 1..<N { r[i * W + j] = (q[(i - 1) * W + j] + q[(i + 1) * W + j] + q[i * W + j - 1] + q[i * W + j + 1]) / 4 }
                }
            }
            return Plate(top: top + 0.03, low: low - 0.03, mid: mid, r: r)
        }
        let front = plate(0), rear = plate(.pi)
        func skin(_ y: Float, _ a: Float) -> Float {
            let b = a.remainder(dividingBy: 2 * .pi)
            return abs(b) <= .pi / 2 ? front.at(y, b) : rear.at(y, b < 0 ? b + 2 * .pi : b)
        }
        func panel(_ mid: Float, _ back: Bool) -> Sheet {
            let R = 17, C = 17
            var t = Sheet(rows: R, cols: C, loop: false)
            for i in 0..<R {
                for c in 0..<C {
                    let u = Float(i) / Float(R - 1), v = Float(c) / Float(C - 1) * 2 - 1,
                        y = mix(top - (back ? 0 : 0.030 * (1 - v * v)), low - 0.010 * cos(v * 1.5), u),
                        a = mid + v * mix(0.58, 1.30, smooth(pit + 0.085, pit - 0.045, y)),
                        edge = min(min(u, 1 - u) * Float(R - 1), (1 - abs(v)) * Float(C - 1) / 2),
                        p = f.at(a, (back ? rear : front).at(y, a) + (edge < 0.5 ? 0.0005 : (edge < 1.5 ? 0.0115 : 0.0155)), y)
                    t.p.append(p)
                    t.uv.append(V2(v * 0.2, y))
                    t.ao.append(edge < 0.5 ? 0.45 : 1)
                    t.sk.append(sk(p))
                }
            }
            return t
        }
        for back in [false, true] {
            let t = panel(back ? .pi : 0, back)
            emit(t, l, &s, col: cloth, weave: 4, like: t.p.map(away))
        }
        if l > 1 { return }
        /// a strip lying on the vest from place to place (height, direction)
        func ribbon(_ c: [V3], _ wide: Float, _ thick: Float, _ col: V3, _ weave: Int) {
            emit(
                tube(
                    c, c.map { p in simd_normalize(away(p) + V3(0, 1.8 * smooth(f.neckY - 0.12, f.neckY - 0.04, p.y), 0)) }, { _ in wide },
                    { _ in thick }, l == 0 ? 8 : 6, sk: sk), l, &s, col: col, weave: weave)
        }
        func band(_ q: [V2], _ wide: Float, _ thick: Float, _ off: Float, _ col: V3, _ weave: Int) {
            ribbon(
                q.map { f.at($0.y, ($0.x < low ? max(map.at($0.x, $0.y), f.out($0.x, $0.y)) : skin($0.x, $0.y)) + off, $0.x) }, wide, thick,
                col, weave)
        }
        // over the shoulders beside the neck, and round the ribs from plate to plate
        for v in [Float(-1), 1] {
            let a = f.at(v * 0.46, front.at(top - 0.014, v * 0.46) + 0.013, top - 0.014),
                b = f.at(.pi - v * 0.46, rear.at(top - 0.010, .pi - v * 0.46) + 0.013, top - 0.010),
                up = [Float(1.02), 1.40, 1.85].map { crest(map, f, v * $0, 0.052, 0.006) }, key = [a] + up + [b]
            var c: [V3] = []
            for i in 0..<(key.count - 1) { for q in 0..<5 { c.append(mix3(key[i], key[i + 1], Float(q) / 5)) } }
            c.append(b)
            for _ in 0..<6 {
                let q = c
                for i in 1..<(c.count - 1) { c[i] = (q[i - 1] + q[i] * 2 + q[i + 1]) / 4 }
            }
            // evened out it would cut through the shoulder: lifted back onto what is worn there, the more the higher it lies, and evened once more
            for _ in 0..<2 {
                for i in 1..<(c.count - 1) {
                    let p = c[i], z = p.z - f.zc(p.y), g = atan2(p.x, z), R = simd_length(V2(p.x, z))
                    var most: Float = 0
                    for d in [Float(-0.020), 0, 0.020] {
                        var y = f.neckY + 0.05
                        while y > p.y && map.at(y, g + d / max(R, 0.05)) < R { y -= 0.002 }
                        most = max(most, y - p.y)
                    }
                    c[i].y += min(most, 0.05) + 0.004
                }
                let q = c
                for i in 1..<(c.count - 1) { c[i] = (q[i - 1] + q[i] * 2 + q[i + 1]) / 4 }
            }
            ribbon(c, 0.023, 0.0045, cloth * 1.15, 4)
            band((0...5).map { V2(low + 0.060, v * mix(1.15, .pi - 1.15, Float($0) / 5)) }, 0.026, 0.0035, 0.009, cloth * 1.2, 4)
        }
        func box(_ y: Float, _ a: Float, _ r: V3, _ off: Float, _ col: V3, _ weave: Int, hard: Bool = false, n: Float = 5) {
            let c = f.at(a, skin(y, a) + off, y), q = simd_quatf(from: V3(0, 0, 1), to: away(c))
            emit(blob(c, r, n: n, seg: l == 0 ? 14 : 8, rot: q, sk: sk(c)), l, &s, col: col, weave: weave, kind: hard ? .hard : .made)
        }
        // pouches with flaps, a radio high on the left with its aerial and the cord to a small loudspeaker
        for a in [Float(-0.52), -0.18] {
            box(low + 0.075, a, V3(0.026, 0.040, 0.013), 0.026, cloth * 1.1, 4)
            box(low + 0.100, a, V3(0.0275, 0.015, 0.0145), 0.027, cloth * 1.35, 4)
        }
        box(top - 0.120, 0.66, V3(0.021, 0.042, 0.015), 0.030, V3(0.011, 0.011, 0.012), 5)
        band([V2(top - 0.085, 0.62), V2(top - 0.045, 0.60), V2(top - 0.005, 0.58)], 0.0030, 0.0030, 0.030, V3(0.010, 0.010, 0.010), 2)
        box(top - 0.045, -0.52, V3(0.015, 0.019, 0.010), 0.024, V3(0.013, 0.013, 0.014), 5)
        // the belt: broad and stiff, it stands off a little; a holster on the right hip, cuffs and a torch in pouches
        let by = f.hipY + 0.072
        band((0...40).map { V2(by, Float($0) / 40 * 2 * .pi + .pi) }, 0.024, 0.0035, 0.0065, V3(0.012, 0.012, 0.013), 2)
        box(by, 0, V3(0.027, 0.021, 0.0045), 0.012, V3(0.016, 0.016, 0.017), 5)
        box(by - 0.070, -1.62, V3(0.022, 0.082, 0.021), 0.026, V3(0.011, 0.011, 0.012), 5, n: 3.4)
        box(by + 0.022, -1.64, V3(0.013, 0.034, 0.015), 0.031, V3(0.017, 0.017, 0.018), 5, n: 3.4)
        for (a, r) in [(Float(1.35), V3(0.026, 0.032, 0.017)), (1.95, V3(0.018, 0.040, 0.016)), (-2.35, V3(0.028, 0.032, 0.017))] {
            box(by - 0.004, a, r, 0.020, cloth * 1.2, 4)
        }
        // the word, in strokes of pale cloth
        let letters: [[[V2]]] = [
            [[V2(0, 0), V2(0, 6), V2(3, 6), V2(3, 3), V2(0, 3)]], [[V2(0, 0), V2(0, 6), V2(3, 6), V2(3, 0), V2(0, 0)]],
            [[V2(0, 6), V2(0, 0), V2(3, 0)]], [[V2(1.5, 0), V2(1.5, 6)]], [[V2(3, 6), V2(0, 6), V2(0, 0), V2(3, 0)]],
            [[V2(3, 6), V2(0, 6), V2(0, 0), V2(3, 0)], [V2(0, 3), V2(2.5, 3)]]
        ]
        func word(_ mid: Float, _ y0: Float, _ size: Float) {
            let R = skin(y0, mid) + 0.018
            for (n, ch) in letters.enumerated() {
                for line in ch {
                    for (a, b) in zip(line, line.dropFirst()) {
                        let d = simd_normalize(b - a), e = V2(-d.y, d.x) * 0.46, m = 4
                        var t = Sheet(rows: 2, cols: m, loop: false)
                        for side in [Float(-1), 1] {
                            for i in 0..<m {
                                let t0: Float = Float(i) / Float(m - 1), way: V2 = b - a + d * 0.92
                                var q: V2 = a - d * 0.46
                                q += way * t0
                                q += e * side
                                let col: Float = (Float(n) - 2.5) * 4.7, x: Float = (q.x - 1.5 + col) * size,
                                    y: Float = y0 + (q.y - 3) * size, g: Float = mid + x / R, p: V3 = f.at(g, skin(y, g) + 0.0210, y)
                                t.p.append(p)
                                t.uv.append(q * size)
                                t.ao.append(1)
                                t.sk.append(sk(p))
                            }
                        }
                        emit(t, l, &s, col: V3(0.52, 0.53, 0.54), weave: 10, like: t.p.map(away))
                    }
                }
            }
        }
        word(.pi, top - 0.135, 0.0086)
        word(0, top - 0.150, 0.0056)
    }
}

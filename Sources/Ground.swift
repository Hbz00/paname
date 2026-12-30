import simd
import Foundation

/// a zebra crossing: its middle, the way the street runs, kerb to kerb, half its depth
struct Crossing { var p: V2, d: V2, w: Float, half: Float, edge: Int, node: Int }

/// Carriageways, kerbs, gutters and pavements. Every surface carries where on the street it lies, in metres, so that wear, joints and dirt follow the street.
extension City {
    // MARK: crossings and dropped kerbs
    static let backOff: Float = 3.2, stopBack: Float = 5.4  // from the end of the junction to the middle of the crossing, and to the lights
    func planCrossings() {
        for (i, e) in roads.edges.enumerated() where !e.dead && e.cls >= 1 && e.cls != 4 {
            let a = roads.nodes[e.a].p, b = roads.nodes[e.b].p, L = dist(a, b), d = (b - a) / max(L, 0.01)
            if let own = Street.crossings(self, i) {
                for (s, n) in own { crossings.append(Crossing(p: a + d * s, d: d, w: e.w, half: 1.4, edge: i, node: n)) }
                continue
            }
            if L > 40 && setback[i].0 > 3 {
                for (n, s) in [(e.a, setback[i].0 + City.backOff), (e.b, L - setback[i].1 - City.backOff)]
                where roads.nodes[n].edges.count >= 3 {
                    crossings.append(Crossing(p: a + d * s, d: d, w: e.w, half: 1.3, edge: i, node: n))
                }
            }
        }
        for (i, c) in crossings.enumerated() {
            for s in [Float(-1), 1] {
                let q = c.p + perp(c.d) * (s * c.w * 0.5)
                for x in -1...1 { for y in -1...1 { crossGrid[City.key(q + V2(Float(x), Float(y)) * 4, 8), default: []].insert(i) } }
            }
        }
    }
    /// how far the pavement drops at a point: full at a crossing's kerb, nothing 1.6 m behind it. `back` is the distance behind the kerb when it is known
    func dip(_ p: V2, back: Float? = nil) -> Float {
        guard let ids = crossGrid[City.key(p, 8)] else { return 0 }
        var k: Float = 0
        for i in ids {
            let c = crossings[i], q = p - c.p, s = abs(simd_dot(q, c.d)), o = abs(simd_dot(q, perp(c.d))) - c.w * 0.5
            if o < -1.5 || o > 3 { continue }
            k = max(k, (1 - smooth(c.half + 0.05, c.half + 1.0, s)) * (1 - clampf(((back ?? o) - 0.30) / 1.35, 0, 1)))
        }
        return k * 0.142
    }

    // MARK: outlines
    /// a closed line of points with inward normals, stretched at corners so that offsets stay parallel
    struct Rim {
        var p: [V2], n: [V2], s: [Float]
        init(_ q: [V2], closed: Bool = true) {
            p = q
            let N = q.count
            n = []
            s = [0]
            for i in 0..<N {
                let a = i == 0 ? (closed ? N - 1 : 0) : i - 1, b = i == N - 1 ? (closed ? 0 : N - 1) : i + 1
                let e0 = a == i ? norm(q[b] - q[i]) : norm(q[i] - q[a]), e1 = b == i ? e0 : norm(q[b] - q[i])
                let u = perp(e0), v = perp(e1)
                n.append((u + v) / max(1 + simd_dot(u, v), 0.5))
                if i > 0 { s.append(s[i - 1] + dist(q[i], q[i - 1])) }
            }
        }
        func at(_ i: Int, _ off: Float) -> V2 { p[i] + n[i] * off }
    }
    /// a closed line with more points where it runs over the hill
    func bend(_ o: [V2]) -> [V2] {
        if !o.contains(where: { g($0) > 0 }) { return o }
        var fit: [V2] = []
        func run(_ a: V2, _ b: V2) {
            if bent(a, b) {
                let m = (a + b) * 0.5
                run(a, m)
                run(m, b)
            } else {
                fit.append(a)
            }
        }
        for k in o.indices { run(o[k], o[(k + 1) % o.count]) }
        return fit
    }
    /// rounds the corners that were cut off; returns points and, for every side of the outline, where it begins
    func rounded(_ c: [V2], _ cut0: [Bool], borders: [V2], fine: Bool) -> ([V2], [Int]) {
        let N = c.count
        var o: [V2] = [], cut = cut0, skipped = false
        // no corner of the kerb is sharper than this radius: in a sharper one the stones would lie on top of each other
        let blunt: Float = 0.75
        // the blunt end of a wedge between two streets is one round corner too
        if N > 3 {
            for i in 0..<N where !cut0[i] {
                let a = c[(i + N - 1) % N], b = c[i], d = c[(i + 1) % N], e = c[(i + 2) % N]
                if cut[(i + N - 1) % N] || cut[(i + 1) % N] || dist(b, d) > 2.2 || dist(a, b) < 5 || dist(d, e) < 5 { continue }
                let u = norm(b - a), v = norm(e - d)
                if cross2(u, norm(d - b)) > 0 && cross2(norm(d - b), v) > 0 && simd_dot(u, v) < 0.2 { cut[i] = true }
            }
        }
        for i in 0..<N {
            let j = (i + 1) % N, pv = (i + N - 1) % N, nx = (i + 1) % N
            if cut[i] && !cut[pv] && !cut[nx] {
                let dp = norm(c[i] - c[pv]), dq = norm(c[(nx + 1) % N] - c[j]), den = cross2(dp, dq)
                if den > 0.12 || (den > 0 && simd_dot(dp, dq) < 0) {
                    let P = c[i] + dp * (cross2(c[j] - c[i], dq) / den), k = max(dist(P, c[i]), dist(P, c[j])),
                        lim = 0.30 * min(dist(c[pv], c[i]), dist(c[j], c[(nx + 1) % N])), phi = acos(clampf(simd_dot(dp, dq), -1, 1)),
                        t = min(max(min(k * 1.25, k + lim), blunt * tan(phi / 2)), k + lim * 1.4), R = t / tan(phi / 2), A = P - dp * t,
                        C = A + perp(dp) * R, n = coarse ? 3 : max(5, Int((R * phi / (fine ? 0.42 : 0.9)).rounded(.up)))
                    for q in 0...n {
                        let a = phi * Float(q) / Float(n), r = A - C
                        o.append(C + V2(r.x * cos(a) - r.y * sin(a), r.x * sin(a) + r.y * cos(a)))
                    }
                    continue
                }
            }
            if !cut[pv] || !(cut[pv] && !cut[(pv + N - 1) % N] && !cut[i]) {
                let u = norm(c[i] - c[pv]), v = norm(c[nx] - c[i]), z = simd_dot(u, v),
                    lim = 0.3 * min(dist(c[pv], c[i]), dist(c[i], c[nx]))
                if cross2(u, v) > 0 && z < 0.5 && lim > 0.4 {
                    let phi = acos(clampf(z, -1, 1)), t = min(blunt * tan(phi / 2), lim), R = t / tan(phi / 2), A = c[i] - u * t,
                        C = A + perp(u) * R, n = coarse ? 2 : 5
                    for q in 0...n {
                        let a = phi * Float(q) / Float(n), r = A - C
                        o.append(C + V2(r.x * cos(a) - r.y * sin(a), r.x * sin(a) + r.y * cos(a)))
                    }
                } else {
                    o.append(c[i])
                }
            } else if o.isEmpty {
                o.append(c[i])
                skipped = true
            } else if dist(o[o.count - 1], c[i]) > 3.5 {
                o.append(c[i])
            }
        }
        // the first corner was only a stand-in when the last one is round
        if skipped && o.count > 4 && dist(o[o.count - 1], o[0]) <= 3.5 { o.removeFirst() }
        var tidy: [V2] = []
        for q in o where tidy.isEmpty || dist(tidy[tidy.count - 1], q) > 0.05 { tidy.append(q) }
        while tidy.count > 4 && dist(tidy[0], tidy[tidy.count - 1]) <= 0.05 { tidy.removeLast() }
        o = tidy
        // on the hill a long straight kerb bends with the ground
        o = bend(o)
        // where each side begins: the line from its corner of the front to its corner of the kerb
        var hit: [(Float, Int)] = []
        for i in 0..<N {
            let q = borders[i], r = c[i] - q, l = len(r)
            var best: Float = 1e9, at: Float = -1
            if l > 0.05 {
                let u = r / l
                for k in o.indices {
                    let a = o[k], b = o[(k + 1) % o.count], e = b - a, den = cross2(u, e)
                    if abs(den) < 1e-5 { continue }
                    let t = cross2(u, a - q) / -den, h = simd_dot(a + e * t - q, u)
                    if t >= -0.001 && t <= 1.001 && h > 0 && abs(h - l) < best {
                        best = abs(h - l)
                        at = Float(k) + clampf(t, 0, 0.9999)
                    }
                }
            }
            if at < 0 || best > 8 {
                var bd: Float = 1e9
                for k in o.indices {
                    let d = dist(o[k], c[i])
                    if d < bd {
                        bd = d
                        at = Float(k)
                    }
                }
            }
            hit.append((at, i))
        }
        hit.sort { $0.0 < $1.0 }
        var out: [V2] = [], mark = [Int](repeating: 0, count: N), h = 0
        for k in o.indices {
            let a = o[k], b = o[(k + 1) % o.count]
            out.append(a)
            while h < hit.count && Int(hit[h].0) == k {
                let t = hit[h].0 - Float(k)
                if t < 0.02 {
                    mark[hit[h].1] = out.count - 1
                } else {
                    let q = mix2(a, b, t)
                    if dist(q, b) < 0.05 {
                        mark[hit[h].1] = k + 1 < o.count ? out.count : 0
                        h += 1
                        continue
                    }
                    if dist(q, out[out.count - 1]) > 0.05 { out.append(q) }
                    mark[hit[h].1] = out.count - 1
                }
                h += 1
            }
        }
        // finer steps on slopes and where the kerb drops
        var fin: [V2] = [], mk = mark
        for k in out.indices {
            let a = out[k], b = out[(k + 1) % out.count], L = dist(a, b)
            for i in 0..<N where mark[i] == k { mk[i] = fin.count }
            fin.append(a)
            if L < 0.5 || (coarse && g(a) + g(b) < 0.02) { continue }
            var st = max(1, Int(L / 0.36)), keep = [Bool](repeating: false, count: st + 1)
            if g(a) + g(b) > 0.02 {
                let e = max(1, st / max(1, Int((L / 6).rounded(.up))))
                for i in stride(from: e, to: st, by: e) { keep[i] = true }
            }
            for i in 1..<max(st, 2) where i < st {
                let q = mix2(a, b, Float(i) / Float(st))
                let d0 = dip(mix2(a, b, Float(i - 1) / Float(st)), back: 0), d1 = dip(q, back: 0),
                    d2 = dip(mix2(a, b, Float(i + 1) / Float(st)), back: 0)
                if abs(d0 + d2 - 2 * d1) > 0.0005 { keep[i] = true }
            }
            st = keep.count - 1
            for i in 1..<max(st, 2) where i < st && keep[i] { fin.append(mix2(a, b, Float(i) / Float(st))) }
        }
        return (fin, mk)
    }

    /// four points on the ground, in order round the piece, facing up
    func patch(
        _ m: Mesh, _ a: V2, _ b: V2, _ c: V2, _ d: V2, _ y: (Float, Float, Float, Float), _ mat: M, _ uv: (V2, V2, V2, V2),
        _ col: V3 = V3(1, 1, 1)
    ) {
        let A = v3(a, y.0), B = v3(b, y.1), C = v3(c, y.2), D = v3(d, y.3)
        var n = simd_cross(C - A, B - D)
        let l = simd_length(n)
        n = l > 1e-7 ? n / l : V3(0, 1, 0)
        let f = n.y < 0
        if f { n = -n }
        let i = [m.add(A, n, uv.0, col), m.add(B, n, uv.1, col), m.add(C, n, uv.2, col), m.add(D, n, uv.3, col)]
        _ = f
        if cross2(b - a, c - a) >= 0 { m.tri(i[0], i[2], i[1], mat) } else { m.tri(i[0], i[1], i[2], mat) }
        if cross2(c - a, d - a) >= 0 { m.tri(i[0], i[3], i[2], mat) } else { m.tri(i[0], i[2], i[3], mat) }
    }

    // MARK: carriageway
    /// half of every street round a block, from its middle to the kerb line. uv = (distance from the middle, 512 * class + distance along), alpha = how much traffic keeps to its lanes there
    func roadway(_ m: Mesh, _ S: [V2], _ sc: [Int], _ raw: LPoly?, _ cen: V2, y0: Float = 0) {
        let keep = m.ao, shift = Int(abs(cen.x * 3.7 + cen.y * 11.3))
        defer { m.ao = keep }
        let quads = raw.map { ringQuads(S, $0) } ?? S.indices.map { ($0, S[$0], S[($0 + 1) % S.count], cen, cen) }
        for q in quads {
            let a = q.1, b = q.2, L = dist(a, b)
            if L < 0.05 { continue }
            // no two sides quite level: where they overlap, one of them always wins
            let d = (b - a) / L, r = perp(d), k = Float(sc[q.0]) * 512, s0 = simd_dot(q.4 - a, d), s1 = simd_dot(q.3 - a, d),
                hw = Roads.width[sc[q.0]] * 0.5, hair = Float((q.0 * 7 + shift) % 61) * 0.0002
            func uv(_ p: V2) -> V2 { V2(simd_dot(p - a, r), k + clampf(simd_dot(p - a, d), 0, 510)) }
            // every triangle is turned to face up by itself: in a twisted piece one of them would otherwise look down and leave a hole; it lies a hair lower, under its neighbours
            func piece(_ p: [V2], _ w: [Float]) {
                let pos = polyArea(p) >= 0
                func put(_ n: Int, _ low: Float) -> UInt32 {
                    m.ao = w[n]
                    return m.add(v3(p[n], g(p[n]) + y0 - low - hair), V3(0, 1, 0), uv(p[n]), V3(1, 1, 1))
                }
                let i = p.indices.map { put($0, 0) }
                for t in 1..<(p.count - 1) {
                    let z = cross2(p[t] - p[0], p[t + 1] - p[0])
                    if abs(z) < 1e-6 { continue }
                    if g(p[0]) + g(p[t]) + g(p[t + 1]) > 0.002 || bent(p[0], p[t]) || bent(p[t], p[t + 1]) || bent(p[0], p[t + 1]) {
                        let low: Float = (z > 0) == pos ? 0 : 0.0152
                        follow([p[0], p[t], p[t + 1]], [w[0], w[t], w[t + 1]]) { q, u in
                            slope(q[0], q[1], q[2])
                            let k = q.indices.map { n -> UInt32 in
                                m.ao = u[n]
                                return m.add(v3(q[n], g(q[n]) + y0 - low - hair), V3(0, 1, 0), uv(q[n]), V3(1, 1, 1))
                            }
                            if z > 0 { m.tri(k[0], k[2], k[1], .road) } else { m.tri(k[0], k[1], k[2], .road) }
                        }
                        continue
                    }
                    if (z > 0) == pos {
                        if pos { m.tri(i[0], i[t + 1], i[t], .road) } else { m.tri(i[0], i[t], i[t + 1], .road) }
                    } else {
                        let k = [put(0, 0.0152), put(t, 0.0152), put(t + 1, 0.0152)]
                        if z > 0 { m.tri(k[0], k[2], k[1], .road) } else { m.tri(k[0], k[1], k[2], .road) }
                    }
                }
            }
            if raw == nil || min(L, s1) - max(0, s0) < 1 || abs(simd_dot(q.4 - a, r) - hw) > 0.3 {
                piece([a, b, q.3, q.4], [0, 0, 0, 0])
                continue
            }
            let e0 = max(0, s0), e1 = min(L, s1)
            piece([a, a + d * e0, a + d * e0 + r * hw, q.4], [0, 0, 0, 0])
            piece([a + d * e1, b, q.3, a + d * e1 + r * hw], [0, 0, 0, 0])
            let hilly = g(a) + g(b) + g((a + b) * 0.5) > 0.02, f: Float = min(4, (e1 - e0) * 0.2), t: Float = min(13, (e1 - e0) * 0.45)
            var st = [e0, e0 + f, e0 + t, e1 - t, e1 - f, e1]
            if hilly {
                var x = e0 + 6
                while x < e1 {
                    st.append(x)
                    x += 6
                }
            }
            st = st.sorted()
            func wear(_ s: Float) -> Float { smooth(f, t, s - e0) * smooth(f, t, e1 - s) }
            for i in 1..<st.count where st[i] - st[i - 1] > 0.02 {
                let u = a + d * st[i - 1], v = a + d * st[i], w0 = wear(st[i - 1]), w1 = wear(st[i])
                piece([u, v, v + r * hw, u + r * hw], [w0, w1, w1, w0])
            }
        }
    }
    /// a plain area of asphalt with no lanes
    func tarmac(_ m: Mesh, _ p: [V2], _ y: (V2) -> Float, cls: Int = 1) {
        let keep = m.ao
        m.ao = 0
        let n0 = m.v.count
        m.flatPoly(p, y, .road, scale: 1)
        for i in n0..<m.v.count {
            m.v[i].u = 0
            m.v[i].v = Float(cls) * 512 + 4
        }
        m.ao = keep
    }

    /// an outline of any shape, also one that bends back, cut into triangles by taking off one free corner after the other
    static func cutUp(_ p: [V2]) -> [(V2, V2, V2)] {
        var r = polyArea(p) >= 0 ? p : p.reversed(), out: [(V2, V2, V2)] = []
        func free(_ i: Int, _ strict: Bool) -> Bool {
            let n = r.count, a = r[(i + n - 1) % n], b = r[i], c = r[(i + 1) % n], z = cross2(b - a, c - b)
            if z <= (strict ? 1e-4 : -1e-3) { return false }
            for k in 0..<n where k != i && k != (i + 1) % n && k != (i + n - 1) % n {
                let q = r[k]
                if dist(q, a) < 0.01 || dist(q, b) < 0.01 || dist(q, c) < 0.01 { continue }
                if cross2(b - a, q - a) > -1e-4 && cross2(c - b, q - b) > -1e-4 && cross2(a - c, q - c) > -1e-4 { return false }
            }
            return true
        }
        while r.count > 3 {
            let n = r.count
            var best = -1, bq: Float = -1  // the best shaped free corner first: long thin splinters look bad on slopes
            for strict in [true, false] where best < 0 {
                for i in 0..<n where free(i, strict) {
                    let a = r[(i + n - 1) % n], b = r[i], c = r[(i + 1) % n],
                        q =
                            abs(cross2(b - a, c - b))
                            / max(simd_length_squared(b - a), simd_length_squared(c - b), simd_length_squared(a - c), 1e-6)
                    if q > bq {
                        bq = q
                        best = i
                    }
                }
            }
            if best < 0 { best = 0 }
            out.append((r[(best + n - 1) % n], r[best], r[(best + 1) % n]))
            r.remove(at: best)
        }
        if r.count == 3 { out.append((r[0], r[1], r[2])) }
        return out
    }
    /// plain asphalt under a whole block and the halves of its streets, a little below the carriageway: whatever the strips above leave open, there is always a road underneath
    func bed(_ m: Mesh, _ S: [V2], cls: Int, _ mat: M = .road, scale: Float = 1, low: Float = 0.03) {
        let keep = m.ao
        if mat == .road { m.ao = 0 }
        defer { m.ao = keep }
        let hilly = S.contains { g($0) > 0.01 }
        func lay(_ a: V2, _ b: V2, _ c: V2, _ deep: Int) {
            let l = [dist(a, b), dist(b, c), dist(c, a)], w = l.max()!
            if hilly && w > 7 && deep < 14 {
                if l[0] == w {
                    let q = mix2(a, b, 0.5)
                    lay(a, q, c, deep + 1)
                    lay(q, b, c, deep + 1)
                } else if l[1] == w {
                    let q = mix2(b, c, 0.5)
                    lay(a, b, q, deep + 1)
                    lay(a, q, c, deep + 1)
                } else {
                    let q = mix2(c, a, 0.5)
                    lay(a, b, q, deep + 1)
                    lay(q, b, c, deep + 1)
                }
                return
            }
            let z = cross2(b - a, c - a)
            if abs(z) < 1e-6 { return }
            let i = [a, b, c].map {
                m.add(v3($0, g($0) - low), V3(0, 1, 0), mat == .road ? V2(0, Float(cls) * 512 + 4) : $0 * scale, V3(1, 1, 1))
            }
            if z > 0 { m.tri(i[0], i[2], i[1], mat) } else { m.tri(i[0], i[1], i[2], mat) }
        }
        for t in City.cutUp(S) { lay(t.0, t.1, t.2, 0) }
    }

    // MARK: kerb, gutter, pavement
    static let stoneW: Float = 0.30, gutterW: Float = 0.427, rampD: Float = 1.65
    /// granite kerbstones along a line with the pavement on its inner side, and the strip of setts at their foot
    func kerb(_ m: Mesh, _ r: Rim, closed: Bool, gutter: Bool, water: Float = 1, h H: Float = 0.16) {
        let N = r.p.count, keep = m.ao, tone = V3(1, 1, 1)
        defer { m.ao = keep }
        var ids: [[UInt32]] = [], gu: [[UInt32]] = [], total = r.s[N - 1]
        if closed { total += dist(r.p[N - 1], r.p[0]) }
        for q in 0..<(closed ? N + 1 : N) {
            let i = q % N, s = q == N ? total : r.s[i], b = g(r.p[i]), h = coarse ? H : H - dip(r.p[i], back: 0), nn = norm(r.n[i]),
                out = V3(-nn.x, 0, -nn.y), up = V3(0, 1, 0), sl = simd_normalize(out + up)
            func P(_ o: Float, _ y: Float) -> V3 { v3(r.at(i, o), b + y) }
            if coarse {
                m.ao = 0.8
                ids.append([
                    m.add(P(0, -0.05), out, V2(s, -0.05), tone), m.add(P(0.01, h), simd_normalize(out * 0.4 + up), V2(s, h), tone),
                    m.add(P(City.stoneW, h), up, V2(s, h + 0.28), tone)
                ])
                if gutter {
                    m.ao = water
                    gu.append([m.add(P(0, 0.006), up, V2(s, 0), tone), m.add(P(-City.gutterW, 0.004), up, V2(s, City.gutterW), tone)])
                }
                continue
            }
            m.ao = 0.62
            let a0 = m.add(P(0, -0.05), out, V2(s, -0.05), tone)
            m.ao = 1
            let a1 = m.add(P(0.014, h - 0.020), simd_normalize(out * 0.96 + up * 0.10), V2(s, h - 0.02), tone),
                b1 = m.add(P(0.034, h), simd_normalize(sl * 0.5 + up), V2(s, h + 0.012), tone),
                c0 = m.add(P(0.05, h), up, V2(s, h + 0.03), tone), c1 = m.add(P(City.stoneW, h), up, V2(s, h + 0.28), tone)
            ids.append([a0, a1, b1, c0, c1])
            if gutter {
                m.ao = water
                gu.append([m.add(P(0, 0.006), up, V2(s, 0), tone), m.add(P(-City.gutterW, 0.004), up, V2(s, City.gutterW), tone)])
            }
        }
        for q in 1..<ids.count {
            let a = ids[q - 1], b = ids[q]
            for k in 0..<(a.count - 1) {
                m.tri(a[k], b[k + 1], b[k], .kerb)
                m.tri(a[k], a[k + 1], b[k + 1], .kerb)
            }
            if gutter {
                m.tri(gu[q - 1][0], gu[q][0], gu[q][1], .sett)
                m.tri(gu[q - 1][0], gu[q][1], gu[q - 1][1], .sett)
            }
        }
    }
    /// kerb line, gutter and paving round a block, out to the building line. `rings` are the pieces between kerb and front, side by side
    func pavement(_ m: Mesh, _ c: [V2], _ cut: [Bool], _ rings: [(Int, V2, V2, V2, V2)], _ mat: M, gutter: Bool, water: Float, fine: Bool) {
        let col = V3(1, 1, 1), H: Float = 0.16
        if rings.count != c.count {
            let r = Rim(bend(c))
            if !coarse { rims.append(r.p) }
            kerb(m, r, closed: true, gutter: gutter, water: water)
            drape(m, r.p.indices.map { r.at($0, City.stoneW) }, H, .foot, scale: 1, fan: true)
            return
        }
        let (o, mark) = rounded(c, cut, borders: rings.map(\.4), fine: fine), r = Rim(o), N = o.count
        kerb(m, r, closed: true, gutter: gutter, water: water)
        if !coarse { rims.append(o) }
        // how far behind the kerb the ramp strip may reach at each point without folding back in a bend
        var deep = [Float](repeating: City.rampD, count: N)
        for i in 0..<N {
            let j = (i + 1) % N, e = o[j] - o[i], k = simd_dot(r.n[j] - r.n[i], e)
            if k < -1e-6 {
                let f = max(City.stoneW + 0.02, 0.85 * simd_length_squared(e) / -k)
                deep[i] = min(deep[i], f)
                deep[j] = min(deep[j], f)
            }
        }
        for (i, q) in rings.enumerated() {
            let a = q.1, d = norm(q.2 - q.1), t = perp(d)
            func uv(_ p: V2) -> V2 {
                let e = p - a
                return V2(simd_dot(e, d) + Float(i) * 37, simd_dot(e, t))
            }
            var ch: [Int] = [mark[i]]
            let end = mark[(i + 1) % c.count]
            while ch[ch.count - 1] != end && ch.count <= N { ch.append((ch[ch.count - 1] + 1) % N) }
            if ch.count < 2 { continue }
            // the borders to the neighbours run straight from the kerb to the corners of the front; both neighbours use the same points on them, and nothing in between crosses them. Each side lies a hair lower than the kerb and not level with the next: two pavings in one place flicker
            let K = ch.count - 1, A0 = r.at(ch[0], City.stoneW), A1 = r.at(ch[K], City.stoneW),
                low = H - (i == c.count - 1 && i % 3 == 0 ? 0.0045 : 0.0015 + Float(i % 3) * 0.001)
            func border(_ a: V2, _ f: V2, _ k: Int) -> V2 { a + (f - a) * min(1, (deep[k] - City.stoneW) / max(dist(a, f), 0.01)) }
            let B0 = border(A0, q.4, ch[0]), B1 = border(A1, q.3, ch[K]), s0: Float = cross2(q.4 - A0, d) < 0 ? 1 : -1
            func inside(_ p: V2) -> Bool { cross2(q.4 - A0, p - A0) * -s0 > -1e-4 && cross2(q.3 - A1, p - A1) * s0 > -1e-4 }
            func ramp(_ k: Int) -> V2 {
                if k == 0 { return B0 }
                if k == K { return B1 }
                let a = r.at(ch[k], City.stoneW)
                var off = deep[ch[k]]
                for _ in 0..<8 {
                    let p = r.at(ch[k], off)
                    if inside(p) { return p }
                    off = City.stoneW + (off - City.stoneW) * 0.7
                }
                return a
            }
            let span = simd_dot(B1 - B0, d)
            func inner(_ p: V2, _ k: Int) -> V2 {
                if k == 0 { return q.4 }
                if k == K { return q.3 }
                return mix2(q.4, q.3, abs(span) > 0.05 ? clampf(simd_dot(p - B0, d) / span, 0, 1) : Float(k) / Float(K))
            }
            func top(_ i: Int) -> Float { g(r.p[i]) + low - dip(r.p[i], back: 0) }
            func rise(_ i: Int, _ p: V2) -> Float {
                let w = clampf((dist(p, r.at(i, City.stoneW))) / (City.rampD - City.stoneW), 0, 1)
                return g(p) + low - dip(r.p[i], back: 0) * (1 - w)
            }
            var b0 = ramp(0), f0 = inner(b0, 0)
            for k in 1...K {
                let i0 = ch[k - 1], i1 = ch[k], a0 = r.at(i0, City.stoneW), a1 = r.at(i1, City.stoneW), b1 = ramp(k), f1 = inner(b1, k)
                defer {
                    b0 = b1
                    f0 = f1
                }
                if coarse {
                    patch(
                        m, a0, a1, f1, f0, (g(a0) + low, g(a1) + low, g(f1) + low, g(f0) + low), mat, (uv(a0), uv(a1), uv(f1), uv(f0)), col)
                    continue
                }
                patch(m, a0, a1, b1, b0, (top(i0), top(i1), rise(i1, b1), rise(i0, b0)), mat, (uv(a0), uv(a1), uv(b1), uv(b0)), col)
                patch(m, b0, b1, f1, f0, (rise(i0, b0), rise(i1, b1), g(f1) + low, g(f0) + low), mat, (uv(b0), uv(b1), uv(f1), uv(f0)), col)
            }
        }
    }
    /// what a pavement is laid with: poured asphalt on most streets, granite slabs on the grand ones
    func paving(_ f: Int, _ cls: [Int]) -> M {
        if let m = Street.paving(self, f) { return m }
        let c = cls.max() ?? 0, h = Float((f &* 2654435761) & 0xFFFF) / 65536
        return h < [0.05, 0.12, 0.45, 0.85, 0.85][c] ? .slabs : .foot
    }
}

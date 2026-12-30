import Foundation

/// The body of one house from its outline: walls that meet the roof exactly, and a roof that rises from every open side.
/// Plain Swift. Lengths in mm on the plan, heights in cm over sea level; `side` tells which side of the outline a wall belongs to.
struct PlotHouse {
    // from a to b with the house on the usual side; inner: the back of a parapet
    struct Wall { var a: MM, b: MM, y0: Double, y1a: Double, y1b: Double, side: PlanSide.Kind, ring: Int, i: Int, inner = false }
    struct Tri {
        var a: MM, b: MM, c: MM, ya: Double, yb: Double, yc: Double, steep: Bool
        /// the slope it belongs to: direction into the house (x, y on the plan) and how steeply it rises (z, metre a metre), so that all pieces of one slope are lit and covered as one plane; no rise on the flat top
        var fall = SIMD3<Double>(0, 0, 0)
    }
    var walls: [Wall] = [], roof: [Tri] = [], note: String? = nil, eaves = 0.0, top = 0.0, area2 = 0

    /// height of the roof over the eaves, by distance from the outline
    struct Shape { var out: Int, up: Double, out2 = 0, up2 = 0.0, parapet = 0.0 }  // first slope: mm in, cm up; second slope after it
    static func shape(_ h: PlanHouse, room: Double) -> Shape {
        var s = standard(h, room: room)
        if let rise = h.roofRise {
            if h.roof == 3 {
                s.parapet = rise
            } else if s.up > 0 {
                let scale = rise / (s.up + s.up2)
                s.up *= scale
                s.up2 *= scale
            }
        }
        return s
    }
    private static func standard(_ h: PlanHouse, room: Double) -> Shape {
        switch h.roof {
        case 1:
            let w = min(1350, Int(room * 0.45)), v = min(3800, Int(room * 0.9) - w)
            return w < 500
                ? Shape(out: 0, up: 0)
                : (v > 900
                    ? Shape(out: w, up: 300 * Double(w) / 1350, out2: v, up2: Double(v) * 0.024)
                    : Shape(out: w, up: 300 * Double(w) / 1350))
        case 2:
            let w = min(6500, Int(room * 0.92))
            return w < 700 ? Shape(out: 0, up: 0) : Shape(out: w, up: Double(w) * 0.072)
        case 3: return Shape(out: 0, up: 0, parapet: 90)
        default: return Shape(out: 0, up: 0)
        }
    }

    /// how far in from the open sides a roof can rise before it meets the one from the other side: what a good part of the house has room for, not its narrowest corner
    static func room(_ h: PlanHouse) -> Double {
        var got: [(Double, Double)] = []
        let all = h.rings.enumerated().flatMap { r, q in
            q.indices.map { (q[$0], q[($0 + 1) % q.count], h.sides[r][$0].kind != .party, r, $0) }
        }
        for long in [1500.0, 300.0] {
            for (a, b, open, r, i) in all where open {
                let v = b - a, l = Double(v.sq).squareRoot()
                if l < long { continue }
                let n = (-Double(v.y) / l, Double(v.x) / l)
                for t in [0.15, 0.5, 0.85] {
                    let s = (Double(a.x) + Double(v.x) * t, Double(a.y) + Double(v.y) * t)
                    var hit = 1e9, half = false
                    for (c, d, o, r2, j) in all where !(r2 == r && j == i) {
                        let w = (Double(d.x - c.x), Double(d.y - c.y)), den = n.0 * w.1 - n.1 * w.0
                        if abs(den) < 1e-9 { continue }
                        let q = (Double(c.x) - s.0, Double(c.y) - s.1), x = (q.0 * w.1 - q.1 * w.0) / den, y = (q.0 * n.1 - q.1 * n.0) / den
                        if x > 1 && y >= 0 && y <= 1 && x < hit {
                            hit = x
                            half = o
                        }
                    }
                    if hit < 1e8 { got.append((half ? hit / 2 : hit, l)) }
                }
            }
            if !got.isEmpty { break }
        }
        // a public building keeps one level ridge: its slopes end where even its narrower wings have room for them
        let part = (h.more?.flags ?? 0) & PlanMore.monument != 0 ? 0.13 : 0.3
        got.sort { $0 < $1 }
        let sum = got.reduce(0) { $0 + $1.1 }
        var u = 0.0
        for g in got {
            u += g.1
            if u >= sum * part { return g.0 }
        }
        return 0
    }

    /// One straight eaves line from which the roof rises. The carpenter does not follow every kink of a yard: small steps of the outline lie under one straight slope
    struct Slope {
        var c: SIMD2<Double>, u: SIMD2<Double>, l: Double, before = -1, after = -1
        var n: SIMD2<Double> { SIMD2(-u.y, u.x) }
    }
    static func slopes(_ h: PlanHouse) -> [Slope] {
        var out: [Slope] = []
        func D(_ q: MM) -> SIMD2<Double> { SIMD2(Double(q.x), Double(q.y)) }
        for (r, q) in h.rings.enumerated() {
            let N = q.count
            if N < 3 { continue }
            let k = h.sides[r].map(\.kind)
            func same(_ i: Int) -> Bool { k[(i + N) % N] == k[(i + N - 1) % N] }
            // chains of sides of one kind; a ring of only one kind is cut at two corners that lie far apart
            var cuts = (0..<N).filter { !same($0) }
            if cuts.isEmpty {
                let a = (0..<N).min { q[$0].x + q[$0].y < q[$1].x + q[$1].y }!, b = (0..<N).max { (q[$0] - q[a]).sq < (q[$1] - q[a]).sq }!
                cuts = [min(a, b), max(a, b)]
            }
            let first = out.count
            for (j, a) in cuts.enumerated() {
                var b = cuts[(j + 1) % cuts.count]
                if b <= a { b += N }
                let kind = k[a]
                if kind == .party { continue }
                let near: Double = kind == .street ? 40 : (h.roof == 2 ? 420 : 110)
                func thin(_ i: Int, _ e: Int) -> [Int] {
                    let p = D(q[i % N]), v = D(q[e % N]) - p, L = max((v * v).sum().squareRoot(), 1)
                    var far = near, at = -1
                    if e - i > 1 {
                        for m in (i + 1)..<e {
                            let w = D(q[m % N]) - p, t = min(max((w * v).sum() / (L * L), 0), 1), x = w - v * t,
                                s = (x * x).sum().squareRoot()
                            if s > far {
                                far = s
                                at = m
                            }
                        }
                    }
                    return at < 0 ? [e] : thin(i, at) + thin(at, e)
                }
                var p = a
                for e in thin(a, b) {
                    let v = D(q[e % N]) - D(q[p % N]), l = (v * v).sum().squareRoot()
                    if l > 1 { out.append(Slope(c: D(q[p % N]), u: v / l, l: l)) }
                    p = e
                }
            }
            for i in first..<out.count {
                for j in first..<out.count where i != j {
                    let e = out[i].c + out[i].u * out[i].l - out[j].c
                    if (e * e).sum() < 4 {
                        out[i].after = j
                        out[j].before = i
                    }
                }
            }
        }
        return out
    }

    init(_ h: PlanHouse, floor: Double) {  // floor: the lowest ground round the house, cm
        eaves = Double(h.base + h.tall)
        let s = PlotHouse.shape(h, room: PlotHouse.room(h))
        if s.out == 0 && h.roof < 3 { note = h.roof == 0 ? "roof not known: flat zinc" : "no room for its roof: flat zinc" }
        if !build(h, s, floor) {
            walls = []
            roof = []
            note = "roof failed: flat zinc"
            if !build(h, Shape(out: 0, up: 0), floor) { note = "outline makes no sense" }
        }
    }

    private mutating func build(_ h: PlanHouse, _ s: Shape, _ floor: Double) -> Bool {
        var lo = h.rings[0][0], hi = lo
        for p in h.rings[0] {
            lo = MM(min(lo.x, p.x), min(lo.y, p.y))
            hi = MM(max(hi.x, p.x), max(hi.y, p.y))
        }
        let m = MM(1000, 1000)
        let f = Flat(lo - m, hi + m, cell: 4000)
        f.add(h.rings, area: 0)
        var one: [Hem] = [], two: [Hem] = []
        if s.out > 0 {
            for (r, q) in h.rings.enumerated() {
                let w = h.sides[r].map { $0.kind == .party ? 0 : s.out }
                one.append(Hem(q, w))
                if s.out2 > 0 { two.append(Hem(q, w.map { $0 > 0 ? $0 + s.out2 : 0 })) }
            }
        }
        for q in one + two { q.lay(f, area: 1) }
        f.build()
        if f.fault() != nil { return false }
        let inside = f.regions.map { r in r.contains { $0.area == 0 && $0.turn != 0 } }
        var heights: [MM: Double] = [:]
        // the roof rises with the distance from the nearest open side, so that it is nowhere steeper than it should be
        // Round a corner of a yard the two slopes meet in one straight hip, not in a fan
        let open = PlotHouse.slopes(h), fine = (h.more?.flags ?? 0) & PlanMore.monument != 0 ? 7.0 : 11.0
        func side(_ m: SIMD2<Double>) -> (Double, Int) {
            var b = 1e18, at = -1
            for (i, q) in open.enumerated() {
                let w = m - q.c, s = (w * q.u).sum(), t = (w * q.n).sum()
                var d: Double, k = i
                if s >= 0 && s <= q.l {
                    d = t >= 0 ? t : max(0, -t - 450)
                } else {
                    let e = s < 0 ? w : w - q.u * q.l, round = (e * e).sum().squareRoot()
                    if round >= b * 1.5 { continue }
                    d = max(abs(t), round * 0.7)
                    if t < 0 { d = max(0, d + 450 * t / max(round, 1)) }
                    let o = s < 0 ? q.before : q.after
                    if o >= 0 {
                        let g = open[o], z = ((m - g.c) * g.n).sum()
                        if z > d {
                            d = z
                            k = o
                        }
                    }
                    d = min(d, round)
                }
                if d < b {
                    b = d
                    at = k
                }
            }
            return (b, at)
        }
        func up(_ m: SIMD2<Double>) -> Double {
            if s.out == 0 { return eaves }
            let d = side(m).0
            var y = min(d / Double(s.out), 1) * s.up
            if s.out2 > 0 { y += min(max(0, d - Double(s.out)) / Double(s.out2), 1) * s.up2 }
            return eaves + y
        }
        func fall(_ q: [MM]) -> SIMD3<Double> {
            if open.isEmpty { return .zero }
            let m = SIMD2(Double(q[0].x + q[1].x + q[2].x) / 3, Double(q[0].y + q[1].y + q[2].y) / 3), (d, i) = side(m)
            let far = open.max { $0.l < $1.l }!
            if s.out == 0 || i < 0 || d >= Double(s.out + s.out2) { return SIMD3(far.n.x, far.n.y, 0) }
            let k = d < Double(s.out) ? s.up / Double(s.out) : s.up2 / Double(max(s.out2, 1))
            return SIMD3(open[i].n.x, open[i].n.y, k * 10)
        }
        func y(_ p: MM) -> Double {
            if let v = heights[p] { return v }
            let v = up(SIMD2(Double(p.x), Double(p.y)))
            heights[p] = v
            return v
        }
        // pieces of the plan, cut again where a ridge, a valley or a bend of the slope runs through them
        struct Piece { var p: [MM], e: [Bool] }  // e: the edge from here to the next corner lies on the outline
        var ps: [Piece] = []
        for t in 0..<f.count where inside[Int(f.region[t])] {
            let v = f.tri(t)
            area2 += f.size2(t)
            ps.append(
                Piece(
                    p: [f.pts[v.0], f.pts[v.1], f.pts[v.2]],
                    e: (0..<3).map {
                        let n = Int(f.tn[t * 3 + $0])
                        return n < 0 || !inside[Int(f.region[n])]
                    }))
        }
        if s.out > 0 {
            var cuts: [[MM]: MM?] = [:]
            func cut(_ a: MM, _ b: MM) -> MM? {
                let (a, b) = (a.x, a.y) < (b.x, b.y) ? (a, b) : (b, a)
                if let c = cuts[[a, b]] { return c }
                let A = SIMD2(Double(a.x), Double(a.y)), d = SIMD2(Double(b.x - a.x), Double(b.y - a.y)), ya = y(a), yb = y(b)
                var best = fine * 1.25, at = -1.0
                if (d * d).sum() > 250_000 {
                    for k in 1..<24 {
                        let u = Double(k) / 24, e = abs(up(A + d * u) - ya - (yb - ya) * u)
                        if e > best {
                            best = e
                            at = u
                        }
                    }
                }
                var c: MM? = nil
                if at > 0 {
                    for w in [0.02, 0.006, 0.002] {
                        for u in [at - w, at + w] {
                            let e = abs(up(A + d * u) - ya - (yb - ya) * u)
                            if e > best {
                                best = e
                                at = u
                            }
                        }
                    }
                    c = MM(a.x + Int((d.x * at).rounded()), a.y + Int((d.y * at).rounded()))
                }
                cuts[[a, b]] = c
                return c
            }
            for _ in 0..<5 {
                var next: [Piece] = [], more = false
                for q in ps {
                    let c = (0..<3).map { cut(q.p[$0], q.p[($0 + 1) % 3]) }, n = c.compactMap { $0 }.count
                    if n == 0 || ps.count > 4000 {
                        next.append(q)
                        continue
                    }
                    more = true
                    if n == 3 {
                        let a = c[0]!, b = c[1]!, d = c[2]!
                        next += [
                            Piece(p: [q.p[0], a, d], e: [q.e[0], false, q.e[2]]), Piece(p: [a, q.p[1], b], e: [q.e[0], q.e[1], false]),
                            Piece(p: [d, b, q.p[2]], e: [false, q.e[1], q.e[2]]), Piece(p: [a, b, d], e: [false, false, false])
                        ]
                        continue
                    }
                    let k = n == 1 ? c.firstIndex { $0 != nil }! : (c.firstIndex { $0 == nil }! + 1) % 3, i = (k + 1) % 3, j = (k + 2) % 3,
                        m = c[k]!  // the cut edge runs from k to i
                    if n == 1 {
                        next += [
                            Piece(p: [q.p[k], m, q.p[j]], e: [q.e[k], false, q.e[j]]),
                            Piece(p: [m, q.p[i], q.p[j]], e: [q.e[k], q.e[i], false])
                        ]
                    } else {
                        let w = c[i]!
                        next += [
                            Piece(p: [m, q.p[i], w], e: [q.e[k], q.e[i], false]), Piece(p: [q.p[k], m, w], e: [q.e[k], false, false]),
                            Piece(p: [q.p[k], w, q.p[j]], e: [false, q.e[i], q.e[j]])
                        ]
                    }
                }
                ps = next.filter { turn($0.p[0], $0.p[1], $0.p[2]) != 0 || $0.e.contains(true) }
                if !more { break }
            }
        }
        // corners that are not needed go again: one is moved onto a neighbour when the roof stays within a hand's width of its shape
        if s.out > 0 {
            var id: [MM: Int] = [:], at: [MM] = [], hs: [Double] = [], star: [[Int]] = [], T: [[Int]] = [], E: [[Bool]] = []
            let fixed = Set(h.rings.joined()), knee = eaves + s.up
            for q in ps {
                if turn(q.p[0], q.p[1], q.p[2]) == 0 {
                    T = []
                    at = []
                    star = []
                    break
                }
                T.append(
                    q.p.map { p in
                        if let i = id[p] { return i }
                        id[p] = at.count
                        at.append(p)
                        hs.append(y(p))
                        star.append([])
                        return at.count - 1
                    })
                E.append(q.e)
                for i in T.last! { star[i].append(T.count - 1) }
            }
            /// how far a piece would lie from the true roof; nothing if it is turned over, thin or runs across the bend of a mansard
            func off(_ t: [Int]) -> Double? {
                let a = at[t[0]], b = at[t[1]], c = at[t[2]], ya = hs[t[0]], yb = hs[t[1]], yc = hs[t[2]]
                let A = SIMD2(Double(a.x), Double(a.y)), B = SIMD2(Double(b.x), Double(b.y)), C = SIMD2(Double(c.x), Double(c.y)),
                    u = B - A, v = C - A, w = C - B, size = u.x * v.y - u.y * v.x,
                    long = max((u * u).sum(), (v * v).sum(), (w * w).sum()).squareRoot()
                if size <= 60 * long { return nil }
                if s.up2 > 0 || s.out2 == 0, max(ya, yb, yc) > knee + 2, min(ya, yb, yc) < knee - 2 { return nil }
                var e = 0.0
                for (k, l) in [(1.0 / 3, 1.0 / 3), (0.5, 0.0), (0.0, 0.5), (0.5, 0.5), (0.16, 0.16), (0.68, 0.16), (0.16, 0.68)] {
                    let q = A + u * k + v * l
                    e = max(e, abs(up(q) - ya - (yb - ya) * k - (yc - ya) * l))
                    if e > fine { return nil }
                }
                return e
            }
            for _ in 0..<3 {
                var gone = 0
                for v in at.indices where !star[v].isEmpty {
                    let S = star[v]
                    var rim: [Int] = [], near: [Int] = []
                    for t in S {
                        let k = T[t].firstIndex(of: v)!
                        if E[t][k] { rim.append(T[t][(k + 1) % 3]) }
                        if E[t][(k + 2) % 3] { rim.append(T[t][(k + 2) % 3]) }
                        for j in 1...2 where !near.contains(T[t][(k + j) % 3]) { near.append(T[t][(k + j) % 3]) }
                    }
                    if !rim.isEmpty && (rim.count != 2 || rim[0] == rim[1] || fixed.contains(at[v])) { continue }
                    var best: (Double, Int)? = nil
                    for u in rim.isEmpty ? near : rim {
                        let both = S.filter { T[$0].contains(u) }
                        if both.count != (rim.isEmpty ? 2 : 1) { continue }
                        var next = Set<Int>()
                        for t in star[u] { next.formUnion(T[t]) }
                        if near.filter({ $0 != u && next.contains($0) }).count != both.count { continue }
                        var e = 0.0, fits = true
                        for t in S where !both.contains(t) {
                            guard let x = off(T[t].map { $0 == v ? u : $0 }) else {
                                fits = false
                                break
                            }
                            e = max(e, x)
                        }
                        if fits && e < (best?.0 ?? 1e9) { best = (e, u) }
                    }
                    guard let (_, u) = best else { continue }
                    gone += 1
                    for t in S where T[t].contains(u) {
                        // the edge of the lost piece between x and u
                        let i = T[t].firstIndex(of: v)!, x = T[t].first { $0 != u && $0 != v }!, edge = E[t][(i + 1) % 3]
                        if edge {
                            for o in S where o != t && T[o].contains(x) && !T[o].contains(u) {
                                let a = T[o].firstIndex(of: v)!, b = T[o].firstIndex(of: x)!
                                E[o][(a + 1) % 3 == b ? a : b] = true
                            }
                        }
                        for i in T[t] where i != v { star[i].removeAll { $0 == t } }
                    }
                    let left = S.filter { !T[$0].contains(u) }
                    for t in S where T[t].contains(u) { T[t] = [] }
                    for t in left {
                        T[t] = T[t].map { $0 == v ? u : $0 }
                        star[u].append(t)
                    }
                    star[v] = []
                }
                if gone == 0 { break }
            }
            if !T.isEmpty { ps = T.indices.filter { !T[$0].isEmpty }.map { t in Piece(p: T[t].map { at[$0] }, e: E[t]) } }
        }
        // which side of the outline a piece of the edge lies on
        func side(_ a: MM, _ b: MM) -> (Int, Int) {
            var best = (0, 0), bd = 1e18
            let m = SIMD2(Double(a.x + b.x) / 2, Double(a.y + b.y) / 2)
            for (r, q) in h.rings.enumerated() {
                for i in q.indices {
                    let c = q[i], d = q[(i + 1) % q.count], v = SIMD2(Double(d.x - c.x), Double(d.y - c.y)),
                        w = m - SIMD2(Double(c.x), Double(c.y)), t = min(max((w * v).sum() / max((v * v).sum(), 1), 0), 1), e = w - v * t,
                        g = (e * e).sum()
                    if g < bd {
                        bd = g
                        best = (r, i)
                    }
                }
            }
            return best
        }
        top = eaves
        for q in ps {
            let ya = y(q.p[0]), yb = y(q.p[1]), yc = y(q.p[2])
            top = max(top, ya, yb, yc)
            let steep = max(ya, yb, yc) - min(ya, yb, yc) > 40 && s.up > 0 && min(ya, yb, yc) < eaves + s.up - 1
            if turn(q.p[0], q.p[1], q.p[2]) != 0 {
                roof.append(Tri(a: q.p[0], b: q.p[1], c: q.p[2], ya: ya, yb: yb, yc: yc, steep: steep, fall: fall(q.p)))
            }
            for k in 0..<3 where q.e[k] {
                let a = q.p[k], b = q.p[(k + 1) % 3], (r, e) = side(a, b), o = h.sides[r][e], p = s.parapet
                var y0 = floor - 60
                if o.kind == .party { y0 = max(y0, Double(o.to) - 30) }
                let ta = y(a) + p, tb = y(b) + p
                if max(ta, tb) > y0 + 1 {
                    walls.append(Wall(a: a, b: b, y0: min(y0, ta, tb), y1a: ta, y1b: tb, side: o.kind, ring: r, i: e))
                }
                if p > 0 { walls.append(Wall(a: b, b: a, y0: eaves, y1a: tb, y1b: ta, side: o.kind, ring: r, i: e, inner: true)) }
            }
        }
        top += s.parapet
        return !roof.isEmpty
    }
}

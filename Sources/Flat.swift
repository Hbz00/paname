import Foundation

/// A point of a plan in whole millimetres: x east, y south.
struct MM: Hashable {
    var x: Int, y: Int
    @inline(__always) init(_ x: Int, _ y: Int) {
        self.x = x
        self.y = y
    }
    @inline(__always) static func + (a: MM, b: MM) -> MM { MM(a.x + b.x, a.y + b.y) }
    @inline(__always) static func - (a: MM, b: MM) -> MM { MM(a.x - b.x, a.y - b.y) }
    @inline(__always) var sq: Int { x * x + y * y }
}
/// twice the area of the triangle a b c; above zero when c lies on the inner side of a -> b
@inline(__always) func turn(_ a: MM, _ b: MM, _ c: MM) -> Int { (b.x - a.x) &* (c.y - a.y) &- (b.y - a.y) &* (c.x - a.x) }
/// twice the area of an outline, above zero for outlines that run the usual way round
func area2(_ p: [MM]) -> Int {
    var s = 0
    for i in p.indices {
        let a = p[i], b = p[i + 1 == p.count ? 0 : i + 1]
        s += a.x * b.y - a.y * b.x
    }
    return s
}
/// how often an outline goes round a point; nil when the point lies on it
func winds(_ p: [MM], _ q: MM) -> Int {
    var w = 0
    for i in p.indices {
        let a = p[i], b = p[i + 1 == p.count ? 0 : i + 1]
        if (a.y <= q.y) != (b.y <= q.y) {
            let t = turn(a, b, q)
            if b.y > a.y { if t > 0 { w += 1 } } else if t < 0 { w -= 1 }
        }
    }
    return w
}

/// The flat plan. Lines go in, in any order and as untidy as they come; areas and triangles come out that share all their corners, so that
/// neither holes nor overlaps can exist. All arithmetic is exact: whole millimetres, 64 bits, 128 where a circle is tested.
///
/// Two rules hold after every line that is added: no two edges cross, and no corner lies closer than `tol` to an edge that does not end in it,
/// or closer than one and a half times that to another corner (less, and three corners could hand a line round in circles). Whatever comes closer is drawn together. Every area remembers which of its edges run where, so areas survive this unharmed.
final class Flat {
    struct Own { var area: Int32, turn: Int32 }  // crossing the edge from its outer to its inner side adds `turn` rounds of `area`
    let lo: MM, hi: MM, tol: Int, weld: Int
    // corners
    private(set) var pts: [MM] = []
    private var vHead: [Int32], vNext: [Int32] = [], eOf: [Int32] = []  // eOf: first entry in the list of edges at a corner
    // edges
    private(set) var eu: [Int32] = [], ev: [Int32] = [], own: [[Own]] = [], live: [Bool] = []
    private var bare: [Bool] = []
    private var links: [(Int32, Int32)] = [], cells: [(Int32, Int32)] = [], cHead: [Int32], mark: [Int32] = [], stamp: Int32 = 0
    private let nx: Int, ny: Int, cell: Int
    private var work: [(Int32, Int32, [Own], Bool)] = []
    static var talk = false
    private(set) var tangled = 0  // lines given up after too many attempts; must stay 0

    init(_ lo: MM, _ hi: MM, tol: Int = 4, cell c: Int = 2000) {
        self.lo = lo
        self.hi = hi
        self.tol = tol
        weld = tol * 3 / 2
        let w = max(hi.x - lo.x, hi.y - lo.y)
        cell = max(c, w / 160 + 1)
        nx = (hi.x - lo.x) / cell + 1
        ny = (hi.y - lo.y) / cell + 1
        vHead = Array(repeating: -1, count: nx * ny)
        cHead = vHead
        // the frame itself: four corners and four sides that never move
        let c = [lo, MM(hi.x, lo.y), hi, MM(lo.x, hi.y)].map { fresh($0) }
        for i in 0..<4 { store(c[i], c[(i + 1) % 4], [], true) }
    }

    // MARK: corners and edges
    @inline(__always) private func col(_ x: Int) -> Int { min(max((x - lo.x) / cell, 0), nx - 1) }
    @inline(__always) private func row(_ y: Int) -> Int { min(max((y - lo.y) / cell, 0), ny - 1) }
    private func fresh(_ p: MM) -> Int32 {
        let i = Int32(pts.count), c = row(p.y) * nx + col(p.x)
        pts.append(p)
        vNext.append(vHead[c])
        vHead[c] = i
        eOf.append(-1)
        return i
    }
    /// the corner that already stands within `tol` of a point
    private func near(_ p: MM) -> Int32 {
        var best: Int32 = -1, bd = weld * weld
        for y in row(p.y - weld)...row(p.y + weld) {
            for x in col(p.x - weld)...col(p.x + weld) {
                var i = vHead[y * nx + x]
                while i >= 0 {
                    let d = (pts[Int(i)] - p).sq
                    if d < bd || (d == bd && i < best) {
                        bd = d
                        best = i
                    }
                    i = vNext[Int(i)]
                }
            }
        }
        return best
    }
    private func onFrame(_ p: MM) -> Bool { p.x == lo.x || p.x == hi.x || p.y == lo.y || p.y == hi.y }
    /// a corner for a point: an old one close by, or a new one. A new corner next to an edge pulls that edge in.
    private func corner(_ q: MM) -> Int32 {
        var p = MM(min(max(q.x, lo.x), hi.x), min(max(q.y, lo.y), hi.y))
        if p.x - lo.x < tol { p.x = lo.x } else if hi.x - p.x < tol { p.x = hi.x }
        if p.y - lo.y < tol { p.y = lo.y } else if hi.y - p.y < tol { p.y = hi.y }
        let i = near(p)
        if i >= 0 { return i }
        let v = fresh(p)
        for y in row(p.y - tol)...row(p.y + tol) {
            for x in col(p.x - tol)...col(p.x + tol) {
                var k = cHead[y * nx + x]
                while k >= 0 {
                    let (e, n) = cells[Int(k)]
                    k = n
                    if live[Int(e)], eu[Int(e)] != v, ev[Int(e)] != v, close(p, pts[Int(eu[Int(e)])], pts[Int(ev[Int(e)])]) {
                        bend(Int(e), v)
                    }
                }
            }
        }
        return v
    }
    /// is p closer than `tol` to the inside of the line a b?
    @inline(__always) private func close(_ p: MM, _ a: MM, _ b: MM) -> Bool {
        let d = b - a, q = p - a, l = d.sq, s = q.x &* d.x &+ q.y &* d.y
        if s <= 0 || s >= l { return false }
        let c = Double(turn(a, b, p))
        return c * c < Double(tol * tol) * Double(l)
    }
    private func bend(_ e: Int, _ v: Int32) {
        live[e] = false
        work.append((eu[e], v, own[e], bare[e]))
        work.append((v, ev[e], own[e], bare[e]))
        own[e] = []
    }
    /// calls f with every square a line passes through
    @inline(__always) private func along(_ a: MM, _ b: MM, _ pad: Int, _ f: (Int) -> Bool) {
        let y0 = row(min(a.y, b.y) - pad), y1 = row(max(a.y, b.y) + pad)
        if y0 == y1 {
            for x in col(min(a.x, b.x) - pad)...col(max(a.x, b.x) + pad) { if f(y0 * nx + x) { return } }
            return
        }
        let (p, q) = a.y <= b.y ? (a, b) : (b, a), dy = Double(max(q.y - p.y, 1)), dx = Double(q.x - p.x)
        for r in y0...y1 {
            let t0 = min(max(Double(lo.y + r * cell - pad - p.y) / dy, 0), 1),
                t1 = min(max(Double(lo.y + (r + 1) * cell + pad - p.y) / dy, 0), 1), xa = p.x + Int(dx * t0), xb = p.x + Int(dx * t1)
            for x in col(min(xa, xb) - pad - 1)...col(max(xa, xb) + pad + 1) { if f(r * nx + x) { return } }
        }
    }
    private func find(_ u: Int32, _ v: Int32) -> Int? {
        var k = eOf[Int(u)]
        while k >= 0 {
            let (e, n) = links[Int(k)]
            if live[Int(e)] && (eu[Int(e)] == v || ev[Int(e)] == v) { return Int(e) }
            k = n
        }
        return nil
    }
    private func join(_ a: inout [Own], _ b: [Own], _ s: Int32) {
        for o in b {
            if let i = a.firstIndex(where: { $0.area == o.area }) {
                a[i].turn += o.turn * s
                if a[i].turn == 0 { a.remove(at: i) }
            } else {
                a.append(Own(area: o.area, turn: o.turn * s))
            }
        }
    }
    private func store(_ u: Int32, _ v: Int32, _ o: [Own], _ b: Bool) {
        if let e = find(u, v) {
            join(&own[e], o, eu[e] == u ? 1 : -1)
            bare[e] = bare[e] || b
            if own[e].isEmpty && !bare[e] { live[e] = false }
            return
        }
        if o.isEmpty && !b { return }
        let e = Int32(eu.count)
        eu.append(u)
        ev.append(v)
        own.append(o)
        live.append(true)
        bare.append(b)
        mark.append(0)
        for w in [u, v] {
            links.append((e, eOf[Int(w)]))
            eOf[Int(w)] = Int32(links.count - 1)
        }
        along(pts[Int(u)], pts[Int(v)], 0) { c in
            cells.append((e, cHead[c]))
            cHead[c] = Int32(cells.count - 1)
            return false
        }
    }

    /// where two crossing lines meet, to the nearest millimetre, the same whichever way round they are given
    static func meet(_ a: MM, _ b: MM, _ c: MM, _ d: MM) -> MM {
        let r = b - a, s = d - c, den = r.x * s.y - r.y * s.x
        if den == 0 { return a }
        let n = (c.x - a.x) * s.y - (c.y - a.y) * s.x  // a + r * n / den
        func part(_ k: Int) -> Int {
            let m = k.multipliedFullWidth(by: n), neg = m.high < 0
            var hi = UInt64(bitPattern: Int64(m.high)), lo = UInt64(m.low)
            if neg {
                lo = ~lo &+ 1
                hi = ~hi &+ (lo == 0 ? 1 : 0)
            }
            let dd = UInt64(den.magnitude)
            let (l2, o) = lo.addingReportingOverflow(dd / 2)
            if o { hi += 1 }
            if hi >= dd { return 0 }
            let q = Int(dd.dividingFullWidth((hi, l2)).quotient)
            return neg != (den < 0) ? -q : q
        }
        return MM(a.x + part(r.x), a.y + part(r.y))
    }

    /// works off everything that is waiting: each line is cut wherever it meets a corner or another line
    private func settle() {
        var steps = 0
        while let (u, v, o, b) = work.popLast() {
            if u == v { continue }
            steps += 1
            if steps > 200_000 {
                tangled += 1
                work = []
                return
            }
            if Flat.talk && steps > 199_980 {
                print(
                    "  ", u, pts[Int(u)].x, pts[Int(u)].y, "->", v, pts[Int(v)].x, pts[Int(v)].y, "waiting", work.count,
                    o.map { "\($0.area):\($0.turn)" })
            }
            let A = pts[Int(u)], B = pts[Int(v)]
            var hit: Int32 = -1, bs = Int.max
            let d = B - A
            along(A, B, tol) { c in
                var i = vHead[c]
                while i >= 0 {
                    if i != u && i != v, close(pts[Int(i)], A, B) {
                        let q = pts[Int(i)] - A, s = q.x * d.x + q.y * d.y
                        if s < bs {
                            bs = s
                            hit = i
                        }
                    }
                    i = vNext[Int(i)]
                }
                return false
            }
            if hit >= 0 {
                work.append((hit, v, o, b))
                work.append((u, hit, o, b))
                continue
            }
            var other = -1
            stamp += 1
            along(A, B, 0) { c in
                var k = cHead[c]
                while k >= 0 {
                    let (e, n) = cells[Int(k)]
                    k = n
                    let i = Int(e)
                    if !live[i] || mark[i] == stamp { continue }
                    mark[i] = stamp
                    let p = eu[i], q = ev[i]
                    if p == u || p == v || q == u || q == v { continue }
                    let P = pts[Int(p)], Q = pts[Int(q)]
                    if (turn(A, B, P) > 0) != (turn(A, B, Q) > 0) && (turn(P, Q, A) > 0) != (turn(P, Q, B) > 0) {
                        other = i
                        return true
                    }
                }
                return false
            }
            if other >= 0 {
                let P = pts[Int(eu[other])], Q = pts[Int(ev[other])], s = other
                var X = Flat.meet(A, B, P, Q)
                if onFrame(P) && onFrame(Q) && (P.x == Q.x || P.y == Q.y) {
                    if P.x == Q.x && (P.x == lo.x || P.x == hi.x) { X.x = P.x }
                    if P.y == Q.y && (P.y == lo.y || P.y == hi.y) { X.y = P.y }
                }
                let w = corner(X)
                if live[s] && eu[s] != w && ev[s] != w { bend(s, w) }
                if w == u || w == v {
                    if work.isEmpty || steps > 100_000 {
                        tangled += 1
                        continue
                    }
                    work.insert((u, v, o, b), at: 0)
                    continue
                }
                work.append((w, v, o, b))
                work.append((u, w, o, b))
                continue
            }
            store(u, v, o, b)
        }
    }

    // MARK: what goes in
    /// the part of a line inside the frame; cuts are the same from both sides of a border, whichever way the line runs
    private func clipped(_ a: MM, _ b: MM) -> (MM, MM)? {
        if max(a.x, b.x) < lo.x || min(a.x, b.x) > hi.x || max(a.y, b.y) < lo.y || min(a.y, b.y) > hi.y { return nil }
        if min(a.x, b.x) >= lo.x && max(a.x, b.x) <= hi.x && min(a.y, b.y) >= lo.y && max(a.y, b.y) <= hi.y { return (a, b) }
        let swap = (a.x, a.y) > (b.x, b.y), p = swap ? b : a, q = swap ? a : b
        var s = p, e = q
        func at(x: Int) -> MM { MM(x, p.y + Flat.ratio(q.y - p.y, x - p.x, q.x - p.x)) }
        func at(y: Int) -> MM { MM(p.x + Flat.ratio(q.x - p.x, y - p.y, q.y - p.y), y) }
        if s.x < lo.x { s = at(x: lo.x) }
        if e.x > hi.x { e = at(x: hi.x) }
        if s.x > hi.x || e.x < lo.x { return nil }
        if s.y < lo.y {
            if e.y < lo.y { return nil }
            s = at(y: lo.y)
        } else if s.y > hi.y {
            if e.y > hi.y { return nil }
            s = at(y: hi.y)
        }
        if e.y < lo.y { e = at(y: lo.y) } else if e.y > hi.y { e = at(y: hi.y) }
        if s.x < lo.x || s.x > hi.x || e.x < lo.x || e.x > hi.x { return nil }
        return swap ? (e, s) : (s, e)
    }
    /// a * b / c to the nearest whole number
    static func ratio(_ a: Int, _ b: Int, _ c: Int) -> Int {
        let n = a * b, m = n.magnitude, d = c.magnitude, q = Int((m + d / 2) / d)
        return (n < 0) != (c < 0) ? -q : q
    }
    /// one line; with an area it is part of that area's outline
    func line(_ a: MM, _ b: MM, area: Int32 = -1) {
        var x: Int32 = -1, y: Int32 = -1
        line(a, b, area, &x, &y)
    }
    /// x and y remember which corners the two ends became, so that an outline closes even where several corners would do
    private func line(_ a: MM, _ b: MM, _ area: Int32, _ x: inout Int32, _ y: inout Int32) {
        guard a != b else {
            y = x
            return
        }
        guard let (p, q) = clipped(a, b) else { return }
        let u = p == a && x >= 0 ? x : corner(p)
        if p == a { x = u }
        let v = q == b && y >= 0 ? y : corner(q)
        if q == b { y = v }
        if !work.isEmpty { settle() }
        if u == v { return }
        work.append((u, v, area < 0 ? [] : [Own(area: area, turn: 1)], area < 0))
        settle()
    }
    /// an area, as one or more closed outlines; holes run the other way round
    func add(_ rings: [[MM]], area: Int32) {
        while outlines.count <= Int(area) { outlines.append([]) }
        outlines[Int(area)] += rings
        for r in rings where r.count > 2 {
            var id = [Int32](repeating: -1, count: r.count)
            for i in r.indices {
                let j = i + 1 == r.count ? 0 : i + 1
                var x = id[i], y = id[j]
                line(r[i], r[j], area, &x, &y)
                id[i] = x
                id[j] = y
            }
        }
    }
    private(set) var outlines: [[[MM]]] = []
    /// corners on the frame, agreed with the neighbour before anything else goes in
    func pin(_ p: [MM]) {
        for q in p where onFrame(q) {
            _ = corner(q)
            if !work.isEmpty { settle() }
        }
    }

    // MARK: triangles
    // three corners, neighbours and edges (or -1) a triangle; side k runs from corner k to k + 1
    private(set) var tv: [Int32] = [], tn: [Int32] = [], te: [Int32] = []
    private(set) var region: [Int32] = [], regions: [[Own]] = [], slivers = 0
    var count: Int { tv.count / 3 }
    private var vt: [Int32] = [], flips: [(Int32, Int32)] = []
    // the side that starts at a
    @inline(__always) private func side(_ t: Int, _ a: Int32) -> Int { tv[t * 3] == a ? 0 : (tv[t * 3 + 1] == a ? 1 : 2) }
    // the side towards neighbour n
    @inline(__always) private func facing(_ t: Int, _ n: Int32) -> Int { tn[t * 3] == n ? 0 : (tn[t * 3 + 1] == n ? 1 : 2) }
    @inline(__always) private func P(_ i: Int32) -> MM { pts[Int(i)] }
    /// does d lie inside the circle through a, b, c? exact
    static func inside(_ a: MM, _ b: MM, _ c: MM, _ d: MM) -> Bool {
        let p = a - d, q = b - d, r = c - d, A = p.sq, B = q.sq, C = r.sq, x = q.x * r.y - q.y * r.x, y = r.x * p.y - r.y * p.x,
            z = p.x * q.y - p.y * q.x
        let i = Double(A) * Double(x), j = Double(B) * Double(y), k = Double(C) * Double(z), f = i + j + k,
            e = (abs(i) + abs(j) + abs(k)) * 1e-15
        if f > e { return true }
        if f < -e { return false }
        var hi = 0, lo: UInt = 0
        for (u, v) in [(A, x), (B, y), (C, z)] {
            let m = u.multipliedFullWidth(by: v), (s, o) = lo.addingReportingOverflow(m.low)
            lo = s
            hi = hi &+ m.high &+ (o ? 1 : 0)
        }
        return hi > 0 || (hi == 0 && lo > 0)
    }
    private func set(_ t: Int, _ a: Int32, _ b: Int32, _ c: Int32, _ x: Int32, _ y: Int32, _ z: Int32) {
        let k = t * 3
        tv[k] = a
        tv[k + 1] = b
        tv[k + 2] = c
        tn[k] = x
        tn[k + 1] = y
        tn[k + 2] = z
        vt[Int(a)] = Int32(t)
        vt[Int(b)] = Int32(t)
        vt[Int(c)] = Int32(t)
    }
    private func grow() -> Int {
        let t = tv.count / 3
        for _ in 0..<3 {
            tv.append(-1)
            tn.append(-1)
            te.append(-1)
        }
        return t
    }
    private func relink(_ t: Int32, _ from: Int32, _ to: Int32) {
        if t >= 0 {
            let k = Int(t) * 3
            for i in 0..<3 where tn[k + i] == from {
                tn[k + i] = to
                return
            }
        }
    }
    /// turns the diagonal of the two triangles at side k of t. a, b: ends of the old diagonal; c, d: ends of the new one
    private func flip(_ t: Int, _ k: Int) {
        let u = Int(tn[t * 3 + k]), j = facing(u, Int32(t)), a = tv[t * 3 + k], b = tv[t * 3 + (k + 1) % 3], c = tv[t * 3 + (k + 2) % 3],
            d = tv[u * 3 + (j + 2) % 3]
        let bc = tn[t * 3 + (k + 1) % 3], ca = tn[t * 3 + (k + 2) % 3], ad = tn[u * 3 + (j + 1) % 3], db = tn[u * 3 + (j + 2) % 3],
            ebc = te[t * 3 + (k + 1) % 3], eca = te[t * 3 + (k + 2) % 3], ead = te[u * 3 + (j + 1) % 3], edb = te[u * 3 + (j + 2) % 3]
        set(t, c, a, d, ca, ad, Int32(u))
        set(u, d, b, c, db, bc, Int32(t))
        relink(ad, Int32(u), Int32(t))
        relink(bc, Int32(t), Int32(u))
        te[t * 3] = eca
        te[t * 3 + 1] = ead
        te[t * 3 + 2] = -1
        te[u * 3] = edb
        te[u * 3 + 1] = ebc
        te[u * 3 + 2] = -1
    }
    /// makes the triangles round freshly changed sides as round as they can be
    private func round() {
        var n = 0
        while let (a, b) = flips.popLast() {
            n += 1
            if n > 4_000_000 {
                flips = []
                return
            }
            guard let (t, k) = half(a, b), te[t * 3 + k] < 0, tn[t * 3 + k] >= 0 else { continue }
            let u = Int(tn[t * 3 + k]), j = facing(u, Int32(t)), c = tv[t * 3 + (k + 2) % 3], d = tv[u * 3 + (j + 2) % 3]
            if Flat.inside(P(a), P(b), P(c), P(d)) {
                flip(t, k)
                flips.append((a, d))
                flips.append((d, b))
                flips.append((b, c))
                flips.append((c, a))
            }
        }
    }
    /// the triangle with side a -> b
    private func half(_ a: Int32, _ b: Int32) -> (Int, Int)? {
        var hit: (Int, Int)? = nil
        fan(a) { t, k in
            if tv[t * 3 + (k + 1) % 3] == b {
                hit = (t, k)
                return true
            }
            return false
        }
        return hit
    }
    /// all triangles at a corner, with the place of the corner in them
    @inline(__always) private func fan(_ a: Int32, _ f: (Int, Int) -> Bool) {
        let t0 = vt[Int(a)]
        if t0 < 0 { return }
        var t = t0
        repeat {
            let k = side(Int(t), a)
            if f(Int(t), k) { return }
            t = tn[Int(t) * 3 + (k + 2) % 3]
        } while t >= 0 && t != t0
        if t >= 0 { return }
        t = t0
        while true {
            let k = side(Int(t), a)
            t = tn[Int(t) * 3 + k]
            if t < 0 { return }
            if f(Int(t), side(Int(t), a)) { return }
        }
    }

    private func insert(_ v: Int32, _ from: inout Int) {
        let p = P(v)
        var t = from, guardN = 0
        walk: while true {
            guardN += 1
            for i in 0..<3 {
                let k = (i + guardN) % 3
                if turn(P(tv[t * 3 + k]), P(tv[t * 3 + (k + 1) % 3]), p) < 0 {
                    let n = tn[t * 3 + k]
                    if n < 0 { continue }
                    t = Int(n)
                    continue walk
                }
            }
            break
        }
        from = t
        var on = -1
        for k in 0..<3 where turn(P(tv[t * 3 + k]), P(tv[t * 3 + (k + 1) % 3]), p) == 0 { on = k }
        if on < 0 {
            let a = tv[t * 3], b = tv[t * 3 + 1], c = tv[t * 3 + 2], x = tn[t * 3], y = tn[t * 3 + 1], z = tn[t * 3 + 2], u = grow(),
                w = grow()
            te[u * 3] = te[t * 3 + 1]
            te[w * 3] = te[t * 3 + 2]
            te[t * 3 + 1] = -1
            te[t * 3 + 2] = -1
            set(t, a, b, v, x, Int32(u), Int32(w))
            set(u, b, c, v, y, Int32(w), Int32(t))
            set(w, c, a, v, z, Int32(t), Int32(u))
            relink(y, Int32(t), Int32(u))
            relink(z, Int32(t), Int32(w))
            flips += [(a, b), (b, c), (c, a)]
        } else {
            let k = on, a = tv[t * 3 + k], b = tv[t * 3 + (k + 1) % 3], c = tv[t * 3 + (k + 2) % 3], y = tn[t * 3 + (k + 1) % 3],
                z = tn[t * 3 + (k + 2) % 3], n = tn[t * 3 + k], u = grow()
            if n < 0 {
                set(t, a, v, c, -1, Int32(u), z)
                set(u, v, b, c, -1, y, Int32(t))
                relink(y, Int32(t), Int32(u))
                flips += [(b, c), (c, a)]
            } else {
                let m = Int(n), j = facing(m, Int32(t)), d = tv[m * 3 + (j + 2) % 3], ad = tn[m * 3 + (j + 1) % 3],
                    db = tn[m * 3 + (j + 2) % 3], w = grow()
                set(t, a, v, c, Int32(m), Int32(u), z)
                set(u, v, b, c, Int32(w), y, Int32(t))
                set(m, v, a, d, Int32(t), ad, Int32(w))
                set(w, b, v, d, Int32(u), Int32(m), db)
                relink(y, Int32(t), Int32(u))
                relink(db, Int32(m), Int32(w))
                flips += [(b, c), (c, a), (a, d), (d, b)]
            }
        }
        round()
    }
    /// makes sure the line of edge e is a side of the triangles
    private func force(_ e: Int) {
        let a = eu[e], b = ev[e], A = P(a), B = P(b)
        func fix() -> Bool {
            guard let (t, k) = half(a, b) ?? half(b, a) else { return false }
            te[t * 3 + k] = Int32(e)
            let n = tn[t * 3 + k]
            if n >= 0 { te[Int(n) * 3 + facing(Int(n), Int32(t))] = Int32(e) }
            return true
        }
        if fix() { return }
        var cross: [(Int32, Int32)] = [], t = -1, k = -1
        fan(a) { u, i in
            let p = tv[u * 3 + (i + 1) % 3], q = tv[u * 3 + (i + 2) % 3]
            if turn(A, B, P(p)) < 0 && turn(A, B, P(q)) > 0 && turn(P(p), P(q), B) < 0 {
                t = u
                k = (i + 1) % 3
                return true
            }
            return false
        }
        if t < 0 {
            tangled += 1
            return
        }
        while true {
            let p = tv[t * 3 + k], q = tv[t * 3 + (k + 1) % 3], n = tn[t * 3 + k]
            cross.append((p, q))
            if n < 0 || te[t * 3 + k] >= 0 || cross.count > 100_000 {
                if Flat.talk { print("  edge", a, A, b, B, "runs into", te[t * 3 + k], p, P(p), q, P(q)) }
                tangled += 1
                return
            }
            let u = Int(n), j = facing(u, Int32(t)), c = tv[u * 3 + (j + 2) % 3]
            if c == b { break }
            t = u
            k = turn(A, B, P(c)) > 0 ? (j + 1) % 3 : (j + 2) % 3
        }
        var made: [(Int32, Int32)] = [], i = 0, tries = 0
        while i < cross.count {
            tries += 1
            if tries > 200_000 {
                tangled += 1
                return
            }
            let (p, q) = cross[i]
            i += 1
            guard let (t, k) = half(p, q), tn[t * 3 + k] >= 0 else { continue }
            let u = Int(tn[t * 3 + k]), j = facing(u, Int32(t)), c = tv[t * 3 + (k + 2) % 3], d = tv[u * 3 + (j + 2) % 3]
            if turn(P(c), P(p), P(d)) <= 0 || turn(P(d), P(q), P(c)) <= 0 {
                cross.append((p, q))
                continue
            }
            flip(t, k)
            let sc = turn(A, B, P(c)), sd = turn(A, B, P(d))
            if c != a && c != b && d != a && d != b && (sc > 0) != (sd > 0) {
                cross.append((c, d))
            } else if !(c == a && d == b) && !(c == b && d == a) {
                made.append((c, d))
            }
        }
        if !fix() {
            tangled += 1
            return
        }
        flips += made
        round()
    }

    /// a corner next to a long side that is no edge can leave a splinter: turn the side round
    private func smooth() {
        for _ in 0..<12 {
            slivers = 0
            var moved = false
            for t in 0..<count {
                let a = P(tv[t * 3]), b = P(tv[t * 3 + 1]), c = P(tv[t * 3 + 2]), h = thin(a, b, c)
                if h >= Flat.thinnest { continue }
                slivers += 1
                var best = h, bk = -1
                for k in 0..<3 where te[t * 3 + k] < 0 && tn[t * 3 + k] >= 0 {
                    let u = Int(tn[t * 3 + k]), j = facing(u, Int32(t)), p = P(tv[t * 3 + k]), q = P(tv[t * 3 + (k + 1) % 3]),
                        o = P(tv[t * 3 + (k + 2) % 3]), d = P(tv[u * 3 + (j + 2) % 3])
                    if turn(o, p, d) <= 0 || turn(d, q, o) <= 0 { continue }
                    let was = min(h, thin(q, p, d)), now = min(thin(o, p, d), thin(d, q, o))
                    if now > was + 1e-6 && now > best {
                        best = now
                        bk = k
                    }
                }
                if bk >= 0 {
                    flip(t, bk)
                    moved = true
                }
            }
            if !moved { break }
        }
    }
    /// a very short edge that only far corners can see: put a corner of its own in front of it. False when nothing more can be done
    private func relieve(_ round: Int) -> Bool {
        var done = false
        let list = (0..<count).filter { thin(P(tv[$0 * 3]), P(tv[$0 * 3 + 1]), P(tv[$0 * 3 + 2])) < Flat.thinnest }
        for t in list {
            let v = (0..<3).map { P(tv[t * 3 + $0]) }
            if thin(v[0], v[1], v[2]) >= Flat.thinnest { continue }
            let sides = (0..<3).filter { te[t * 3 + $0] >= 0 }, all = sides.isEmpty ? [0, 1, 2] : sides
            search: for reach in [600.0, 300, 150, 80, 40, 20, 10, 6, 4, 3, 2] {
                for (k, w) in all.flatMap({ [($0, 0.5), ($0, 0.25), ($0, 0.75)] }) {
                    let a = v[k], b = v[(k + 1) % 3], d = b - a, l = max(Double(d.sq).squareRoot(), 1)
                    let q = MM(a.x + Int(Double(d.x) * w - Double(d.y) / l * reach), a.y + Int(Double(d.y) * w + Double(d.x) / l * reach))
                    // walk there without crossing an edge
                    var at = t, n = 0
                    walk: while n < 60 {
                        n += 1
                        for i in 0..<3 where turn(P(tv[at * 3 + i]), P(tv[at * 3 + (i + 1) % 3]), q) < 0 {
                            if te[at * 3 + i] >= 0 || tn[at * 3 + i] < 0 {
                                n = 99
                                break walk
                            }
                            at = Int(tn[at * 3 + i])
                            continue walk
                        }
                        break
                    }
                    if n >= 60 { continue }
                    let c = (0..<3).map { P(tv[at * 3 + $0]) }
                    if (0..<3).contains(where: {
                        Double(turn(c[$0], c[($0 + 1) % 3], q)) / Double(max((c[($0 + 1) % 3] - c[$0]).sq, 1)).squareRoot() < 1.2
                    }) {
                        continue
                    }
                    let s = fresh(q)
                    vt.append(-1)
                    var from = at
                    insert(s, &from)
                    done = true
                    break search
                }
            }
        }
        return done
    }
    static let thinnest = 1.0

    /// height of the flattest triangle at t, in millimetres
    @inline(__always) private func thin(_ a: MM, _ b: MM, _ c: MM) -> Double {
        Double(turn(a, b, c)) / Double(max((b - a).sq, (c - b).sq, (a - c).sq)).squareRoot()
    }
    /// cuts everything into triangles, then tells every piece which areas it belongs to
    func build(seed: (MM) -> [Own]? = { _ in nil }) {
        vt = Array(repeating: -1, count: pts.count)
        tv = []
        tn = []
        te = []
        _ = grow()
        _ = grow()
        set(0, 0, 1, 2, -1, -1, 1)
        set(1, 0, 2, 3, 0, -1, -1)
        tv.reserveCapacity(pts.count * 6)
        // corners in the order of a snake through the squares, so that each is found next to the last
        var at = 0
        for r in 0..<ny {
            for c in 0..<nx {
                var i = vHead[r * nx + (r & 1 == 0 ? c : nx - 1 - c)]
                while i >= 0 {
                    if i > 3 { insert(i, &at) }
                    i = vNext[Int(i)]
                }
            }
        }
        for e in eu.indices where live[e] { force(e) }
        for n in 0..<40 {
            smooth()
            if slivers == 0 || !relieve(n) { break }
        }
        label(seed)
    }

    private func label(_ seed: (MM) -> [Own]?) {
        region = Array(repeating: -1, count: count)
        regions = []
        if count == 0 { return }
        // the stoutest triangle: its middle is surely clear of every edge
        var big = 0, ba = 0.0
        for t in 0..<count {
            let a = thin(P(tv[t * 3]), P(tv[t * 3 + 1]), P(tv[t * 3 + 2]))
            if a > ba {
                ba = a
                big = t
            }
        }
        let c = P(tv[big * 3]) + P(tv[big * 3 + 1]) + P(tv[big * 3 + 2]), m = MM(c.x / 3, c.y / 3)
        var first: [Own] = []
        if let s = seed(m) {
            first = s
        } else {
            for (i, rs) in outlines.enumerated() {
                var w = 0
                for r in rs { w += winds(r, m) }
                if w != 0 { first.append(Own(area: Int32(i), turn: Int32(w))) }
            }
        }
        regions.append(first)
        region[big] = 0
        var wait: [(Int, Int32)] = [], stack = [big]
        while true {
            while let t = stack.popLast() {
                let r = region[t]
                for k in 0..<3 {
                    let n = tn[t * 3 + k]
                    if n < 0 || region[Int(n)] >= 0 { continue }
                    if te[t * 3 + k] < 0 {
                        region[Int(n)] = r
                        stack.append(Int(n))
                    } else {
                        wait.append((t, Int32(k)))
                    }
                }
            }
            var found = false
            while let (t, k) = wait.popLast() {
                let n = Int(tn[t * 3 + Int(k)])
                if region[n] >= 0 { continue }
                let e = Int(te[t * 3 + Int(k)]), a = tv[t * 3 + Int(k)]
                var o = regions[Int(region[t])]
                // t lies on the inner side of its own side a -> b: leaving t across it takes the edge's turns away when the edge runs the same way
                join(&o, own[e], eu[e] == a ? -1 : 1)
                region[n] = Int32(regions.count)
                regions.append(o)
                stack.append(n)
                found = true
                break
            }
            if !found { break }
        }
    }

    // MARK: what comes out
    /// corners of triangle t, the way round of the outlines
    @inline(__always) func tri(_ t: Int) -> (Int, Int, Int) { (Int(tv[t * 3]), Int(tv[t * 3 + 1]), Int(tv[t * 3 + 2])) }
    func size2(_ t: Int) -> Int { turn(P(tv[t * 3]), P(tv[t * 3 + 1]), P(tv[t * 3 + 2])) }
    /// the outline an area ended up with after everything close was drawn together, as area only
    func settled2(_ area: Int32) -> Int {
        var s = 0
        for e in eu.indices where live[e] {
            for o in own[e] where o.area == area {
                let a = P(eu[e]), b = P(ev[e])
                s += (a.x * b.y - a.y * b.x) * Int(o.turn)
            }
        }
        return s
    }
    func has(_ r: Int, _ area: Int32) -> Bool { regions[r].contains { $0.area == area } }
    /// checks the promises: returns nil or what is wrong
    func fault(minHeight: Double = 1) -> String? {
        if tangled > 0 { return "\(tangled) lines given up" }
        var sum = 0
        for t in 0..<count {
            let a = size2(t)
            if a <= 0 { return "triangle \(t) is turned over" }
            sum += a
            let h = thin(P(tv[t * 3]), P(tv[t * 3 + 1]), P(tv[t * 3 + 2]))
            if h < minHeight {
                if Flat.talk {
                    for u in [t] + (0..<3).compactMap({ tn[t * 3 + $0] < 0 ? nil : Int(tn[t * 3 + $0]) }) {
                        print(
                            "  ", u,
                            (0..<3).map { k in
                                "\(tv[u * 3 + k]) (\(P(tv[u * 3 + k]).x),\(P(tv[u * 3 + k]).y)) \(te[u * 3 + k] < 0 ? "--" : "==")"
                            }.joined(separator: " "), thin(P(tv[u * 3]), P(tv[u * 3 + 1]), P(tv[u * 3 + 2])))
                    }
                }
                return String(format: "triangle %d is %.3f mm thin", t, h)
            }
            for k in 0..<3 {
                let n = tn[t * 3 + k]
                if n < 0 {
                    let p = P(tv[t * 3 + k]), q = P(tv[t * 3 + (k + 1) % 3])
                    if !(p.x == q.x && (p.x == lo.x || p.x == hi.x)) && !(p.y == q.y && (p.y == lo.y || p.y == hi.y)) {
                        return "a side inside the frame has one triangle"
                    }
                    continue
                }
                let j = facing(Int(n), Int32(t))
                if tn[Int(n) * 3 + j] != Int32(t) || tv[Int(n) * 3 + j] != tv[t * 3 + (k + 1) % 3]
                    || tv[Int(n) * 3 + (j + 1) % 3] != tv[t * 3 + k]
                {
                    return "neighbours do not agree at triangle \(t)"
                }
                if te[t * 3 + k] < 0 && region[t] != region[Int(n)] { return "two areas without an edge between them" }
            }
        }
        if sum != 2 * (hi.x - lo.x) * (hi.y - lo.y) { return "triangles cover \(sum / 2) of \((hi.x - lo.x) * (hi.y - lo.y)) mm2" }
        return nil
    }
}

/// Growing and shrinking. Strips are laid along every side of an outline, each with its own width; what they leave free is the shrunk outline.
/// Inside the strips `level` rises from 0 at the side to 1 at the strip's far edge: that is the shape of a roof.
struct Hem {
    struct Strip {
        var quad: [MM], a: SIMD2<Double>, n: SIMD2<Double>, w: Double, b: SIMD2<Double>, m: SIMD2<Double>, v: Double, side: Int, joint: Bool
    }
    private(set) var strips: [Strip] = [], hips: [(MM, MM)] = []
    /// `wide`: width of the strip for every side, in mm, inwards. The outline runs the usual way round (holes the other way).
    init(_ p: [MM], _ wide: [Int], sharp: Double = 2.6) {
        func D(_ q: MM) -> SIMD2<Double> { SIMD2(Double(q.x), Double(q.y)) }
        func R(_ q: SIMD2<Double>) -> MM { MM(Int(q.x.rounded()), Int(q.y.rounded())) }
        let N = p.count
        var dir: [SIMD2<Double>] = []
        for i in 0..<N {
            let d = D(p[(i + 1) % N]) - D(p[i])
            dir.append(d / max((d * d).sum().squareRoot(), 1e-9))
        }
        // where the far edges of the strips before and after corner i meet, seen from the corner, and how sharply the outline turns there
        var far = [SIMD2<Double>](repeating: .zero, count: N), bent = [Double](repeating: 0, count: N)
        for i in 0..<N {
            let d = dir[i], e = dir[(i + N - 1) % N], w = Double(wide[i]), v = Double(wide[(i + N - 1) % N]), c = e.x * d.y - e.y * d.x
            bent[i] = c
            var f = abs(c) < 1e-3 ? SIMD2(-d.y, d.x) * max(w, v) : (d * v - e * w) / c
            let l = (f * f).sum().squareRoot(), k = max(w, v) * sharp
            if l > k { f *= k / l }
            far[i] = f
        }
        for i in 0..<N {
            let d = dir[i], n = SIMD2(-d.y, d.x), w = Double(wide[i]), a = D(p[i]), j = (i + 1) % N, b = D(p[j]), h = (i + N - 1) % N,
                e = dir[h], m = SIMD2(-e.y, e.x), v = Double(wide[h]), c = bent[i]
            if w > 0 {
                let x = c > 0 && (far[i] * d).sum() < 0 ? far[i] : n * w, y = bent[j] > 0 && (far[j] * d).sum() > 0 ? far[j] : n * w
                strips.append(Strip(quad: [p[i], p[j], R(b + y), R(a + x)], a: a, n: n, w: w, b: a, m: n, v: w, side: i, joint: false))
            }
            if w <= 0 && v <= 0 { continue }
            if c < -1e-3 {
                strips.append(
                    Strip(
                        quad: [p[i], R(a + m * v), R(a + far[i]), R(a + n * w)], a: a, n: n, w: w, b: a, m: m, v: v, side: i, joint: true))
            }
            if w > 0 && v > 0 && abs(c) > 0.02 { hips.append((p[i], R(a + far[i]))) }
        }
    }
    /// 0 on the outline, 1 where no strip reaches
    func level(_ q: MM) -> Double {
        let p = SIMD2(Double(q.x), Double(q.y))
        var best = 1.0
        for s in strips {
            var inQ = true
            let c = s.quad, up = area2(c) >= 0
            for i in c.indices {
                let a = c[i], b = c[(i + 1) % c.count]
                let l = Double((b - a).sq).squareRoot()
                if l > 0, Double(turn(a, b, q)) * (up ? 1 : -1) < -12 * l {
                    inQ = false
                    break
                }
            }
            if !inQ { continue }
            let u = s.w > 0 ? ((p - s.a) * s.n).sum() / s.w : 0
            let x = s.joint ? max(u, s.v > 0 ? ((p - s.b) * s.m).sum() / s.v : 0) : u
            best = min(best, max(0, x))
        }
        return best
    }
    /// puts the strips into a plan as areas from `first` on (one number for all of them), and the lines of hips and valleys
    func lay(_ f: Flat, area: Int32) {
        for s in strips {
            let q = area2(s.quad) >= 0 ? s.quad : s.quad.reversed()
            f.add([q], area: area)
        }
        for h in hips { f.line(h.0, h.1) }
    }
}

extension Flat {
    /// outlines round all pieces for which `take` holds, the usual way round (holes the other way)
    func rings(_ take: (Int) -> Bool) -> [[MM]] {
        var next: [Int32: [Int32]] = [:]
        for t in 0..<count where take(Int(region[t])) {
            for k in 0..<3 {
                let n = tn[t * 3 + k]
                if n < 0 || !take(Int(region[Int(n)])) { next[tv[t * 3 + k], default: []].append(tv[t * 3 + (k + 1) % 3]) }
            }
        }
        // where outlines touch in a corner, take the sharpest turn inwards
        var out: [[MM]] = []
        for s in next.keys.sorted() {
            while var b = next[s]?.popLast() {
                var r = [s], a = s
                while b != s {
                    r.append(b)
                    guard var l = next[b], !l.isEmpty else { break }
                    var pick = 0
                    if l.count > 1 {
                        let d = pts[Int(b)] - pts[Int(a)]
                        var bv = -10.0
                        for (i, c) in l.enumerated() {
                            let q = pts[Int(c)] - pts[Int(b)], v = atan2(Double(d.x * q.y - d.y * q.x), Double(d.x * q.x + d.y * q.y))
                            if v > bv {
                                bv = v
                                pick = i
                            }
                        }
                    }
                    let c = l.remove(at: pick)
                    next[b] = l
                    a = b
                    b = c
                }
                if r.count > 2 { out.append(r.map { pts[Int($0)] }) }
            }
        }
        return out
    }
    /// an outline drawn in by `d` mm (or spread out, when d is below zero), all sides alike
    static func shrink(_ rings: [[MM]], _ d: Int) -> [[MM]] {
        var lo = rings[0][0], hi = lo
        for r in rings {
            for p in r {
                lo = MM(min(lo.x, p.x), min(lo.y, p.y))
                hi = MM(max(hi.x, p.x), max(hi.y, p.y))
            }
        }
        let m = 1000 + 3 * abs(d)
        lo = lo - MM(m, m)
        hi = hi + MM(m, m)
        let f = Flat(lo, hi)
        f.add(rings, area: 0)
        for r in rings {
            let q = d >= 0 ? r : Array(r.reversed()), h = Hem(q, q.map { _ in abs(d) })
            for s in h.strips { f.add([area2(s.quad) >= 0 ? s.quad : s.quad.reversed()], area: 1) }
        }
        f.build()
        return f.rings { d >= 0 ? f.has($0, 0) && !f.has($0, 1) : f.has($0, 0) || f.has($0, 1) }
    }
}

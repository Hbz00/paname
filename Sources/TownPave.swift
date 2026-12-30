import simd
import Foundation

/// What years of use leave on the ground of one square. Pavements are poured in lengths from the kerb to the houses, each of its own age, with mended squares and trenches, covers of iron and drains in the kerb; the roadway has patches with a rim of tar and sealed cracks.
/// Every piece knows its place: st.x = metres along it + 1 + 32 x its length in tenths, st.y = metres from the kerb + 1 + 32 x its width in tenths (+ 128: a house stands behind it); negative st.x: a mended piece with a seam all round. The shader draws seams, dirt and wear from that (G_FOOT), without a map or a pattern that repeats.
final class TownPave {
    // a kerb: its ends, the ways inwards, corners, how high it stands over the road
    struct Edge { var A: V2, B: V2, ia: V2, ib: V2, a: Int32, b: Int32, up: Float }
    struct Lying { var kind: TownThings.Kind, p: V2, yaw: Float, up: Float, road = false }  // something of iron that lies in the ground
    let f: TownFloor, lay: TownLay, ids: [Int], paved: Set<Int>
    private(set) var things: [Lying] = []
    private var cover = [UInt8](repeating: 0, count: 512 * 512)

    /// which pavements are slabs: the whole of one, however many squares it crosses, so that the ground never changes in the middle of a street or inside a corner. Those along large public buildings, and a few narrow ones
    static func stone(_ all: [(PlanTile, TownLay)]) -> Set<Int> {
        var sum: [Int: V3] = [:]  // by pavement: metres along houses, along large ones, its size
        for (t, l) in all {
            let L = l.top, great = Set(t.houses.indices.filter { Monument.of(t.houses[$0]) != nil }.map { Int32(t.areas.count + $0) })
            for i in 0..<L.count where L.kind[i] == .walk && Int(L.area[i]) < t.areas.count {
                var s = V3(0, 0, cross2(L.p(i, 1) - L.p(i, 0), L.p(i, 2) - L.p(i, 0)) / 2)
                for e in 0..<3 {
                    let nb = Int(L.nb[i * 3 + e])
                    if nb >= 0, L.kind[nb] == .house {
                        let w = dist(L.p(i, e), L.p(i, (e + 1) % 3))
                        s.x += w
                        if great.contains(L.area[nb]) { s.y += w }
                    }
                }
                sum[t.areas[Int(L.area[i])].id, default: V3(0, 0, 0)] += s
            }
        }
        return Set(sum.filter { id, s in s.y > s.x * 0.45 && s.y > 12 || s.x > 20 && s.z < s.x * 3.0 && luck(id, 0.17) }.keys)
    }
    private static func luck(_ id: Int, _ p: Float) -> Bool {
        var d = RNG(UInt64(bitPattern: Int64(id)) &* 77 &+ 19)
        return d.chance(p)
    }
    /// number of the pavement in the plan, the same in every square it crosses
    private func number(_ t: Int?) -> Int {
        t.flatMap {
            let a = Int(lay.top.area[$0])
            return a < ids.count ? ids[a] : nil
        } ?? 0
    }

    init(_ f: TownFloor, _ e: [Edge], ids: [Int], paved: Set<Int>) {
        self.f = f
        lay = f.lay
        self.ids = ids
        self.paved = paved
        if !lay.measured { return }
        var next: [Int32: Int] = [:], from = Set<Int32>(), done = [Bool](repeating: false, count: e.count)
        for (i, q) in e.enumerated() {
            next[q.a] = i
            from.insert(q.b)
        }
        for pass in 0..<2 {
            for i in e.indices where !done[i] && (pass == 1 || !from.contains(e[i].a)) {
                var run: [Edge] = [], k = i
                while !done[k] {
                    done[k] = true
                    run.append(e[k])
                    guard let n = next[e[k].b] else { break }
                    k = n
                }
                chain(run)
            }
        }
        under(e)
        for l in f.lanes { worn(l) }
    }

    // MARK: pavements
    /// slabs under the whole of such a pavement, laid the way most of its kerb runs: what the lengths along the kerb leave open at the corners is stone too
    private func under(_ e: [Edge]) {
        var way: [Int: [(V2, Float)]] = [:]
        for q in e {
            let L = dist(q.A, q.B)
            if L < 0.05 { continue }
            let u = (q.B - q.A) / L, id = number(lay.top.find((q.A + q.B) / 2 + perp(u) * 0.3))
            if paved.contains(id) { way[id, default: []].append((u, L)) }
        }
        let T = lay.top
        var dirs: [Int: V2] = [:]
        for t in 0..<T.count where T.kind[t] == .walk {
            let id = number(t)
            if !paved.contains(id) { continue }
            let u: V2
            if let d = dirs[id] {
                u = d
            } else {
                let w = way[id] ?? []
                u =
                    w.max { a, b in
                        w.reduce(0) { $0 + (abs(cross2($1.0, a.0)) < 0.1 ? $1.1 : 0) }
                            < w.reduce(0) { $0 + (abs(cross2($1.0, b.0)) < 0.1 ? $1.1 : 0) }
                    }?.0 ?? V2(1, 0)
                dirs[id] = u
            }
            let i = (0..<3).map { k -> UInt32 in
                let p = T.p(t, k), w = p + f.o
                return f.paint.add(
                    v3(p, T.y[t * 3 + k] + 0.0012), V3(0, 1, 0), V2(simd_dot(w, u), 1800 + simd_dot(w, perp(u))), V3(0.96, 0.96, 0.96))
            }
            f.paint.tri(i[0], i[2], i[1], .slabs)
        }
    }
    private struct Reach { var d: Float, house: Bool }
    /// how far the pavement goes from a place at the kerb, and what ends it
    private func reach(_ p: V2, _ i: V2) -> Reach? {
        func at(_ t: Float) -> Int? { lay.top.find(p + i * t) }
        func foot(_ t: Float) -> Bool { at(t).map { lay.top.kind[$0] == .walk || lay.top.kind[$0] == .isle } ?? false }
        if !foot(0.06) { return nil }
        var t: Float = 0.06, n: Float = 0.4
        while t < 13 {
            n = t + 0.4
            if !foot(n) { break }
            t = n
        }
        if t >= 13 { return Reach(d: 13, house: false) }
        for _ in 0..<5 {
            let m = (t + n) / 2
            if foot(m) { t = m } else { n = m }
        }
        let k = at(n + 0.05), h = k.map { lay.top.kind[$0] == .house } ?? false
        return Reach(d: n, house: h)
    }
    /// one run of kerbstones, cut into nearly straight stretches
    private func chain(_ e: [Edge]) {
        let w = City.stoneW
        guard let q0 = e.first else { return }
        var d = RNG(UInt64(abs(q0.A.x + f.o.x) * 64) &* 7919 &+ UInt64(abs(q0.A.y + f.o.y) * 64)), k = 0
        let pour = d.r(3.4, 6.4), id = number(lay.top.find((q0.A + q0.B) / 2 + perp(norm(q0.B - q0.A)) * 0.3)), slabs = paved.contains(id),
            setts = TownPave.luck(id &+ 7, 0.06)
        // a pavement that goes on in the next square is laid a little beyond the border: both squares then end along it, not at two slants
        let whole = e.reduce(0) { $0 + dist($1.A, $1.B) },
            real = whole > 22 && lay.what((q0.A + q0.B) / 2 + perp(norm(q0.B - q0.A)) * 0.5) == .walk  // islands in the road have no drain
        var since = d.r(6, 26)
        if real {
            for (j, q) in e.enumerated() {
                let L = dist(q.A, q.B)
                func bend(_ k: Int) -> Float { e.indices.contains(k) ? simd_dot(norm(e[k].B - e[k].A), norm(q.B - q.A)) : 1 }
                if q.up > 0.10 && (L > 3 || min(bend(j - 1), bend(j + 1)) > 0.996) {
                    while since < L {
                        let p = mix2(q.A, q.B, since / L)
                        things.append(Lying(kind: .gully, p: p, yaw: headingOf(perp(norm(q.B - q.A))), up: 0, road: true))
                        since += d.r(28, 46)
                    }
                }
                since -= L
                if since < 0 { since = 3 }
            }
        }
        while k < e.count {
            let u0 = norm(e[k].B - e[k].A)
            var pts = [e[k].A + e[k].ia * w], last = k, turn: Float = 0, u = u0
            for j in k..<e.count {
                let v = norm(e[j].B - e[j].A)
                if j > k {
                    let a = abs(atan2(cross2(u, v), simd_dot(u, v)))
                    turn += a
                    if a > 0.30 || turn > 0.42 { break }
                }
                pts.append(e[j].B + e[j].ib * w)
                last = j
                u = v
            }
            if rim(e[k].A) && k == 0 { pts.insert(pts[0] - u0 * 3, at: 0) }
            if rim(e[last].B) && last == e.count - 1 { pts.append(pts.last! + u * 3) }
            stretch(pts, pour, slabs, setts, &d)
            k = last + 1
        }
    }
    /// at the border of the square?
    private func rim(_ p: V2) -> Bool { min(p.x, p.y) < 0.01 || max(p.x, p.y) > 255.99 }
    /// a stretch of pavement along nearly straight kerbstones
    private func stretch(_ p: [V2], _ pour: Float, _ slabs: Bool, _ setts: Bool, _ d: inout RNG) {
        var s: [Float] = [0]
        for i in 1..<p.count { s.append(s[i - 1] + dist(p[i], p[i - 1])) }
        let L = s.last!
        if L < 0.8 { return }
        func at(_ x: Float) -> V2 {
            let i = (s.firstIndex { $0 >= x } ?? s.count - 1)
            return i == 0 ? p[0] : mix2(p[i - 1], p[i], (x - s[i - 1]) / max(s[i] - s[i - 1], 1e-4))
        }
        let i0 = perp(norm(p.last! - p[0])), probe = stride(from: Float(0.5), to: L, by: 2).compactMap { reach(at($0), i0) }
        if probe.isEmpty { return }
        let mean = probe.reduce(0) { $0 + $1.d } / Float(probe.count), noble = slabs, common = probe.map(\.d).sorted()[probe.count / 2]
        if noble && L < 2.5 { return }
        let n = max(1, Int((L / (noble ? 6 : pour)).rounded()))
        var cuts = (0...n).map { L * Float($0) / Float(n) }
        if n > 1 { for j in 1..<n { cuts[j] += d.r(-0.16, 0.16) * L / Float(n) } }
        var depth: [(Float, Float)] = []  // middle of each length, how deep it is: for what is mended later
        for j in 0..<n {
            let a = at(cuts[j]), b = at(cuts[j + 1]), l = dist(a, b)
            if l < 0.3 { continue }
            let u = (b - a) / l, i = perp(u)
            var r: [(Float, Reach)] = []
            for t in [Float(0.03), 0.5, 0.97] {
                if var q = reach(a + u * (l * t) + i * 0.02, i) {
                    if noble && q.d > common * 1.35 + 0.3 {
                        q.d = common
                        q.house = false
                    }
                    r.append((t, q))
                }
            }
            if r.isEmpty { continue }
            // where the houses step back between two of these places, or end, one more is asked
            if !noble {
                for _ in 0..<2 {
                    var q = [r[0]]
                    for m in 1..<max(r.count, 1) {
                        let c = r[m - 1], e = r[m], t = (c.0 + e.0) / 2
                        if (e.0 - c.0) * l > 0.5, let h = reach(a + u * (l * t) + i * 0.02, i),
                            abs(h.d - (c.1.d + e.1.d) / 2) > 0.10 || h.house != c.1.house || h.house != e.1.house || c.1.house != e.1.house
                        {
                            q.append((t, h))
                        }
                        q.append(e)
                    }
                    r = q
                }
            }
            let W = r.reduce(0) { $0 + $1.1.d } / Float(r.count), house = r.filter(\.1.house).count * 2 >= r.count
            depth.append(((cuts[j] + cuts[j + 1]) / 2, W))
            if W < 0.35 { continue }
            var far = r.map { q -> V2 in
                let t: Float = q.0 < 0.1 ? 0 : (q.0 > 0.9 ? 1 : q.0)
                return a + u * (l * t) + i * (q.1.d + 0.15)
            }
            if r[0].0 > 0.1 { far.insert(a + i * (r[0].1.d + 0.15), at: 0) }
            if r.last!.0 < 0.9 { far.append(b + i * (r.last!.1.d + 0.15)) }
            func deep(_ t: Float) -> Float {
                let c = r.indices.first { r[$0].0 >= t } ?? r.count - 1
                if c == 0 { return r[0].1.d }
                let q = (t - r[c - 1].0) / max(r[c].0 - r[c - 1].0, 1e-3)
                return mix(r[c - 1].1.d, r[c].1.d, clampf(q, 0, 1))
            }
            // where two streets meet their pavements overlap: what is poured already stays
            let (had, all, under) = claim(a, u, i, l, W)
            if all > 3 && had * 100 > all * 38 { continue }
            // each a little higher than those it covers: at one height rounding decides which is seen
            let up = 0.002 + 0.0007 * Float(min(under, 3))
            let near = [a] + p.indices.filter { s[$0] > cuts[j] + 0.01 && s[$0] < cuts[j + 1] - 0.01 }.map { p[$0] } + [b]
            if noble {
                let s0 = cuts[j]
                f.coat(near + far.reversed(), on: [.walk, .isle], .slabs, up, V3(1, 1, 1) * d.r(0.90, 1.02)) { q in
                    V2(s0 + simd_dot(q - a, u), max(simd_dot(q - a, i), 0) + 0.3)
                }
                // where a length ends at a corner, three rows of setts lie across the pavement
                for (e, x) in [(j == 0, Float(0)), (j == n - 1, l - 0.32)] where e && L > 4 {
                    let c = a + u * x
                    if rim(c) || rim(c + u * 0.32) { continue }
                    f.coat([c, c + u * 0.32, c + u * 0.32 + i * (W + 0.1), c + i * (W + 0.1)], on: [.walk, .isle], .sett, up + 0.0013) {
                        q in V2(simd_dot(q - c, i), 1.28 + simd_dot(q - c, u))
                    }
                }
                continue
            }
            // wide pavements are poured in two strips
            let rows: [(Float, Float)] = W > 4.6 && l > 2 ? [(Float(0), W * d.r(0.42, 0.58)), (Float(0), W)] : [(Float(0), W)]
            let split = rows.count > 1 ? min(rows[0].1, (r.map(\.1.d).min() ?? W) * 0.92) : W
            let front = near.map { (simd_dot($0 - a, u), $0) }
            func start(_ x: Float) -> V2 {
                let k = max(front.firstIndex { $0.0 >= x - 1e-4 } ?? front.count - 1, 1), q = front[k - 1], w = front[k]
                return mix2(q.1, w.1, clampf((x - q.0) / max(w.0 - q.0, 1e-4), 0, 1))
            }
            // up to what lies behind, from place to place: only a stretch with a house at both its ends has the dirt of a wall's foot
            for (c, row) in rows.enumerated() where c == rows.count - 1 {
                let t = age(&d), code = Float(Int(min(l, 30) * 10))
                _ = row
                for m in 1..<far.count {
                    let x0 = simd_dot(far[m - 1] - a, u), x1 = simd_dot(far[m] - a, u)
                    if x1 - x0 < 0.01 { continue }
                    func ends(_ x: Float) -> Bool {
                        let q = r.min { abs($0.0 * l - x) < abs($1.0 * l - x) }!
                        return q.1.house && abs(q.0 * l - x) < 0.3
                    }
                    let dA = deep(x0 / l), dB = deep(x1 / l), wall = ends(x0) && ends(x1) && abs(dA - dB) < max(0.35, (x1 - x0) * 0.45),
                        wide = wall ? min((dA + dB) / 2, 12.7) : 12.7, wc = Float(Int(wide * 10) + (wall ? 128 : 0))
                    let foot: [V2] =
                        c == 0
                        ? [start(x0)] + front.filter { $0.0 > x0 + 0.01 && $0.0 < x1 - 0.01 }.map(\.1) + [start(x1)]
                        : [a + u * x0 + i * split, a + u * x1 + i * split]
                    f.coat(foot + [far[m], far[m - 1]], on: [.walk, .isle], .foot, up, t) { q in
                        let x = simd_dot(q - a, u), y = simd_dot(q - a, i),
                            k: Float = wall ? wide / max(mix(dA, dB, clampf((x - x0) / (x1 - x0), 0, 1)), 0.2) : 1
                        return V2(clampf(x + 1, 0.02, 31.9) + 32 * code, clampf(y * k + 1, 0.02, 31.9) + 32 * wc)
                    }
                }
            }
            for (c, row) in rows.enumerated() where c < rows.count - 1 {
                let wall = row.1 == W && house, t = age(&d), code = Float(Int(min(l, 30) * 10)), wide = min(wall ? W : row.1, 12.7),
                    wc = Float(Int(wide * 10) + (wall ? 128 : 0)), poly: [V2]
                if rows.count == 1 {
                    poly = near + far.reversed()
                } else if c == 0 {
                    poly = near + [b + i * split, a + i * split]
                } else {
                    poly = [a + i * split, b + i * split] + far.reversed()
                }
                f.coat(poly, on: [.walk, .isle], .foot, up, t) { q in
                    let x = simd_dot(q - a, u), y = simd_dot(q - a, i), k = wall ? wide / max(deep(x / l), 0.2) : 1
                    return V2(clampf(x + 1, 0.02, 31.9) + 32 * code, clampf(y * k + 1, 0.02, 31.9) + 32 * wc)
                }
            }
        }
        if noble || depth.isEmpty { return }
        // a row of setts behind the kerbstones
        if setts && mean > 1.6 { ribbon(p, s, 0, L, 0, 0.30, .sett, 0.0048, V3(0.95, 0.95, 0.95)) { x, y in V2(x, y + 0.14) } }
        func width(_ x: Float) -> Float { depth.min { abs($0.0 - x) < abs($1.0 - x) }!.1 }
        func patch(_ x0: Float, _ x1: Float, _ y0: Float, _ y1: Float, _ up: Float) {
            let l = x1 - x0, w = y1 - y0, t = age(&d, new: true), cx = Float(Int(l * 10)), cy = Float(Int(w * 10))
            ribbon(p, s, x0, x1, y0, y1, .foot, up, t) { x, y in V2(-(clampf(x, 0, 30) + 1 + 32 * cx), clampf(y, 0, 30) + 1 + 32 * cy) }
        }
        // trenches of gas and water from the road to a house, and along the street
        var x = d.r(3, 30)
        while x < L - 1.5 {
            let w = d.r(0.5, 0.95), D = width(x)
            if D < 9 {
                patch(x, x + w, 0, D + 0.1, 0.0042)
                if d.chance(0.6) { things.append(Lying(kind: .valve, p: at(x + w / 2) + i0 * d.r(0.35, 0.8), yaw: d.r(0, 6), up: 0.0055)) }
            }
            x += d.r(12, 46)
        }
        if L > 9 && mean > 1.4 && d.chance(0.42) {
            let l = min(d.r(6, 28), L - 1, 29), a = d.r(0.5, max(L - l - 0.4, 0.6)), w = d.r(0.45, 0.8),
                y = d.r(0.35, max(mean - w - 0.3, 0.4))
            patch(a, a + l, y, y + w, 0.0046)
        }
        // squares cut out and filled again, most of them round a cover
        x = d.r(1, 9)
        while x < L - 1.6 {
            let D = width(x), w = d.r(0.8, 1.7), h = min(d.r(0.7, 1.5), D - 0.5)
            if h > 0.5 {
                let y = d.r(0.2, max(D - h - 0.2, 0.25))
                patch(x, x + w, y, y + h, 0.0052)
                if d.chance(0.55) {
                    things.append(
                        Lying(kind: d.chance(0.5) ? .lid : .twin, p: at(x + w / 2) + i0 * (y + h / 2), yaw: headingOf(i0), up: 0.0066))
                }
            }
            x += d.r(5, 21)
        }
        x = d.r(1, 8)
        while x < L - 0.5 {
            let D = width(x)
            if D > 1.1 {
                let k = d.f()
                things.append(
                    Lying(
                        kind: k < 0.60 ? .valve : (k < 0.82 ? .twin : .lid), p: at(x) + i0 * d.r(0.45, max(D - 0.6, 0.5)),
                        yaw: headingOf(i0), up: 0.0062))
            }
            x += d.r(4, 15)
        }
    }
    /// how old a length of asphalt is: pale and dusty, or black and fresh
    private func age(_ d: inout RNG, new: Bool = false) -> V3 {
        let k = d.f(),
            l: Float =
                new
                ? (k < 0.52 ? d.r(0.50, 0.68) : (k < 0.80 ? d.r(0.76, 0.90) : d.r(1.12, 1.28)))
                : (k < 0.12 ? d.r(0.66, 0.76) : (k < 0.20 ? d.r(1.08, 1.16) : d.r(0.87, 1.03))),
            w = d.r(-0.035, 0.035)
        return V3(1 + w, 1, 1 - w) * l
    }
    /// marks a piece as taken; how much of it was already, and how much there is, in half metres
    private func claim(_ a: V2, _ u: V2, _ i: V2, _ l: Float, _ w: Float) -> (Int, Int, Int) {
        var had = 0, all = 0, under = 0, mine: [Int] = [], y: Float = 0.25
        while y < w {
            var x: Float = 0.25
            while x < l {
                let q = (a + u * x + i * y) * 2, k = Int(q.x), j = Int(q.y)
                if q.x >= 0 && q.y >= 0 && k < 512 && j < 512 {
                    all += 1
                    let c = j * 512 + k
                    if cover[c] > 0 {
                        had += 1
                        under = max(under, Int(cover[c]))
                    }
                    mine.append(c)
                }
                x += 0.5
            }
            y += 0.5
        }
        if all <= 3 || had * 100 <= all * 38 {
            for c in mine { cover[c] = UInt8(min(under + 1, 4)) }
        } else {
            for c in mine where cover[c] == 0 { cover[c] = 1 }
        }
        return (had, all, under)
    }
    /// a strip that follows the kerb: from x0 to x1 along it, y0 to y1 away from it
    private func ribbon(
        _ p: [V2], _ s: [Float], _ x0: Float, _ x1: Float, _ y0: Float, _ y1: Float, _ m: M, _ up: Float, _ c: V3,
        _ uv: (Float, Float) -> V2
    ) {
        for k in 1..<p.count where s[k] > x0 + 1e-3 && s[k - 1] < x1 - 1e-3 {
            let L = max(s[k] - s[k - 1], 1e-4), a = p[k - 1], u = (p[k] - a) / L, i = perp(u)
            func side(_ j: Int) -> V2 {
                if j <= 0 || j >= p.count - 1 { return i }
                let v = i + perp(norm(p[j + 1 - (j < k ? 1 : 0)] - p[j - (j < k ? 1 : 0)]))
                let q = simd_length_squared(v)
                return q < 0.5 ? i : v * (2 / q)
            }
            let s0 = max(x0, s[k - 1]), s1 = min(x1, s[k]), e0 = s0 > s[k - 1] ? i : side(k - 1), e1 = s1 < s[k] ? i : side(k),
                A = a + u * (s0 - s[k - 1]), B = a + u * (s1 - s[k - 1])
            f.coat([A + e0 * y0, B + e1 * y0, B + e1 * y1, A + e0 * y1], on: [.walk, .isle], m, up, c) { q in
                uv(s[k - 1] + simd_dot(q - a, u) - x0, simd_dot(q - a, i) - y0)
            }
        }
    }

    // MARK: roadway
    /// patches, trenches and sealed cracks of one street. The number of the street decides, so that neighbouring squares draw the same
    private func worn(_ l: Lane) {
        let L = l.s1 - l.s0
        if L < 8 || l.id >= 1 << 40 { return }
        var d = RNG(UInt64(bitPattern: Int64(l.id)) &* 31 &+ 5)
        let r = perp(l.d), half = l.w / 2 - City.gutterW - 0.1
        if half < 1 { return }
        func P(_ s: Float, _ o: Float) -> V2 { l.a + l.d * s + r * o }
        func piece(_ s: Float, _ o: Float, _ a: Float, _ b: Float, _ m: M, _ up: Float, _ c: V3, _ ao: Float) {
            f.paint.ao = ao
            f.coat([P(s, o), P(s + a, o), P(s + a, o + b), P(s, o + b)], on: [.road], m, up, c, thin: m == .mark) { l.uv($0) }
            f.paint.ao = 1
        }
        func mend(_ s: Float, _ o: Float, _ a: Float, _ b: Float) {
            let k = d.f(), t: Float = k < 0.62 ? d.r(0.55, 0.74) : (k < 0.80 ? d.r(0.80, 0.90) : d.r(1.16, 1.32)), w = d.r(-0.03, 0.03),
                e: Float = 0.022
            piece(s, o, a, b, .road, 0.0032, V3(1 + w, 1, 1 - w) * t, 0.6)
            if k < 0.8 {
                for q in [
                    (s - e, o - e, a + 2 * e, 2 * e), (s - e, o + b - e, a + 2 * e, 2 * e), (s - e, o, 2 * e, b), (s + a - e, o, 2 * e, b)
                ] { piece(q.0, q.1, q.2, q.3, .mark, 0.0040, City.tar, 1) }
            }
        }
        var s = l.s0 + d.r(4, 26)
        while s < l.s1 - 4 {
            let k = d.f()
            if k < 0.24 {
                mend(s, -half, d.r(0.6, 1.1), 2 * half)
            } else if k < 0.42 {
                let a = min(d.r(7, 24), l.s1 - s - 1), b = d.r(0.55, 1.1)
                mend(s, d.r(-half + 0.1, half - b - 0.1), a, b)
                s += a * 0.6
            } else {
                let a = d.r(0.9, 4.2), b = min(d.r(0.8, 2.4), half)
                mend(s, d.r(-half, half - b), a, b)
            }
            s += d.r(9, 34)
        }
        // covers of the sewer, near the middle of the street
        s = l.s0 + d.r(5, 22)
        while s < l.s1 - 4 {
            let o = l.mid + d.r(-0.35, 0.35) * half
            if d.chance(0.45) { mend(s - 0.65, o - 0.65, 1.3, 1.3) }
            let p = P(s, o)
            if p.x > 0.6 && p.y > 0.6 && p.x < 255.4 && p.y < 255.4 {
                things.append(Lying(kind: .cover, p: p, yaw: d.r(0, 6), up: 0.0052, road: true))
            }
            s += d.r(20, 44)
        }
        // cracks filled with tar wander over the road
        s = l.s0 + d.r(2, 20)
        while s < l.s1 - 5 {
            var q = V2(s, d.r(-half, half)), a: Float = d.chance(0.7) ? d.r(-0.35, 0.35) : d.r(1.1, 1.9), run = [q]
            for _ in 0..<(8 + d.i(26)) {
                a += d.r(-0.42, 0.42)
                q += V2(cos(a), sin(a)) * 0.24
                if abs(q.y) > half || q.x > l.s1 - 1 || q.x < l.s0 + 1 { break }
                run.append(q)
            }
            if run.count > 5 {
                let w: Float = d.r(0.022, 0.040),
                    e = run.indices.map { j -> V2 in
                        perp(norm(run[min(j + 1, run.count - 1)] - run[max(j - 1, 0)])) * w
                            * (j == 0 || j == run.count - 1 ? 0.3 : d.r(0.7, 1.3))
                    }
                for j in 1..<run.count {
                    f.coat(
                        [run[j - 1] - e[j - 1], run[j] - e[j], run[j] + e[j], run[j - 1] + e[j - 1]].map { P($0.x, $0.y) }, on: [.road],
                        .mark, 0.0044, City.tar, thin: true
                    ) { l.uv($0) }
                }
            }
            s += d.r(7, 30)
        }
    }

    // MARK: what trees and people leave behind
    /// leaves under the trees and in the gutter beside them, cigarette ends round bins and benches; all from one sheet of pictures
    func litter(_ t: PlanTile) {
        if !lay.measured { return }
        let m = f.thin
        func P(_ q: MM) -> V2 { V2(Float(q.x - t.lo.x) / 1000, Float(q.y - t.lo.y) / 1000) }
        func high(_ p: V2) -> Float? {
            guard p.x > 0.1, p.y > 0.1, p.x < 255.9, p.y < 255.9, let k = lay.top.find(p) else { return nil }
            let g = lay.top.kind[k]
            return g == .house || g == .open || g == .water || g == .stairs
                || [.lawn, .hedge, .flowerBed, .cemetery, .sport, .gardenSteps].contains(g) ? nil : lay.top.level(lay.top.y, k, p)
        }
        func spot(_ p: V2, _ cell: Int, _ z: Float, _ c: Float, _ d: inout RNG, _ lift: Float) {
            guard let y = high(p) else { return }
            let a = d.r(0, 6.283), x = V2(cos(a), sin(a)) * z / 2, w = perp(x), u = Float(cell % 4) / 4, v = Float(cell / 4) / 4,
                e: Float = 0.25, h = y + 0.0075, n = V3(d.r(-1, 1) * lift * 6, 1, d.r(-1, 1) * lift * 6)
            m.quad(
                v3(p - x - w, h + d.f() * lift), v3(p + x - w, h + d.f() * lift), v3(p + x + w, h + d.f() * lift),
                v3(p - x + w, h + d.f() * lift), .stain, V3(1, 1, 1) * c, uv: (V2(u, v + e), V2(u + e, v + e), V2(u + e, v), V2(u, v)),
                n: simd_normalize(n))
        }
        for i in t.items where i.level >= 0 {
            let p = P(i.p)
            var d = RNG(UInt64(i.id) &* 5 &+ 11)
            switch i.kind {
            case .tree:
                guard let g = lay.what(p), ![.lawn, .hedge, .flowerBed, .cemetery, .sport, .gardenSteps].contains(g) else { continue }
                for _ in 0..<(9 + d.i(9)) {
                    let a = d.r(0, 6.283), q = 0.3 + 3.2 * d.f().squareRoot()
                    spot(p + V2(cos(a), sin(a)) * q, d.i(8), d.r(0.07, 0.13), d.r(0.45, 1), &d, 0.014)
                }
            case .bin, .bench:
                for _ in 0..<(3 + d.i(5)) { spot(p + V2(d.r(-1, 1), d.r(-1, 1)), 8, 0.066, d.r(0.6, 1), &d, 0) }
                if d.chance(0.35) { spot(p + V2(d.r(-0.9, 0.9), d.r(-0.9, 0.9)), 13 + d.i(3), d.r(0.3, 0.6), 1, &d, 0) }
                if d.chance(0.25) { spot(p + V2(d.r(-0.8, 0.8), d.r(-0.8, 0.8)), 9 + d.i(2), 0.09, 0.85, &d, 0) }
            default: break
            }
        }
    }
    /// how something flat lies on the ground: as steep as the ground under it
    func laid(_ q: Lying) -> (V3, V3)? {
        guard let c = lay.stand(q.p) else { return nil }
        let r: Float = 0.3
        func y(_ v: V2) -> Float { lay.stand(q.p + v).flatMap { abs($0.0 - c.0) < 0.08 ? $0.0 : nil } ?? c.0 }
        return (v3(q.p, c.0 + q.up), simd_normalize(V3(y(V2(-r, 0)) - y(V2(r, 0)), 2 * r, y(V2(0, -r)) - y(V2(0, r)))))
    }
}

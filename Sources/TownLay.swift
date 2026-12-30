import simd
import Foundation

/// The ground of one square, worked out once for everybody: triangles that share all their corners, what each one is, how high its corners lie.
/// Where the plan was measured the heights are those of the plan to the centimetre, each area with its own, so that a kerb is as high as the real one.
/// Plain Swift, no graphics; metres from the square's north-west corner. Three layers of use: drawing, standing, painting.
final class TownLay {
    /// one level: the street, or the river bank below it
    struct Layer {
        // three numbers a triangle: corners, neighbours beyond the side that starts there, height, height without the kerb, corner of the area (shared by its triangles); under: ground of the lower level below
        var P: [V2] = [], tri: [Int32] = [], nb: [Int32] = [], area: [Int32] = [], kind: [Ground] = [], y: [Float] = [], base: [Float] = [],
            under: [Bool] = [], own: [Int32] = []
        var owns = 0
        fileprivate var cells: [Int32] = [], at: [Int32] = []
        static let n = 64, cell: Float = 4
        var count: Int { kind.count }
        @inline(__always) func p(_ t: Int, _ k: Int) -> V2 { P[Int(tri[t * 3 + k])] }
        /// the triangle at a place
        func find(_ p: V2) -> Int? {
            let i = Int(p.x / Layer.cell), j = Int(p.y / Layer.cell)
            if count == 0 || p.x < 0 || p.y < 0 || i >= Layer.n || j >= Layer.n { return nil }
            for q in at[j * Layer.n + i]..<at[j * Layer.n + i + 1] {
                let t = Int(cells[Int(q)]), a = self.p(t, 0), b = self.p(t, 1), c = self.p(t, 2)
                if cross2(b - a, p - a) >= -1e-3 && cross2(c - b, p - b) >= -1e-3 && cross2(a - c, p - c) >= -1e-3 { return t }
            }
            return nil
        }
        @inline(__always) func level(_ v: [Float], _ t: Int, _ q: V2) -> Float {
            let a = p(t, 0), b = p(t, 1), c = p(t, 2), z = cross2(b - a, c - a)
            if z < 1e-6 { return v[t * 3] }
            let w = clampf(cross2(q - a, c - a) / z, -0.02, 1.02), u = clampf(cross2(b - a, q - a) / z, -0.02, 1.02)
            return v[t * 3] + (v[t * 3 + 1] - v[t * 3]) * w + (v[t * 3 + 2] - v[t * 3]) * u
        }
        /// triangles that a box may touch
        func touch(_ lo: V2, _ hi: V2, _ f: (Int) -> Void) {
            if count == 0 || hi.x < 0 || hi.y < 0 || lo.x > 256 || lo.y > 256 { return }
            func c(_ v: Float) -> Int { min(max(Int(v / Layer.cell), 0), Layer.n - 1) }
            let x0 = c(lo.x), x1 = c(hi.x), y0 = c(lo.y), y1 = c(hi.y)
            if x0 == x1 && y0 == y1 {
                for q in at[y0 * Layer.n + x0]..<at[y0 * Layer.n + x0 + 1] { f(Int(cells[Int(q)])) }
                return
            }
            var seen = Set<Int32>()
            for j in y0...y1 {
                for i in x0...x1 {
                    for q in at[j * Layer.n + i]..<at[j * Layer.n + i + 1] where seen.insert(cells[Int(q)]).inserted {
                        f(Int(cells[Int(q)]))
                    }
                }
            }
        }
        /// lays a convex piece on the ground: calls f with every part of it that lies in one triangle
        func drape(_ q: [V2], _ want: (Int) -> Bool, _ f: (Int, [V2]) -> Void) {
            var lo = q[0], hi = q[0]
            for p in q {
                lo = simd_min(lo, p)
                hi = simd_max(hi, p)
            }
            touch(lo, hi) { t in
                if !want(t) { return }
                var o = q
                for k in 0..<3 where o.count > 2 {
                    let a = p(t, k), d = p(t, (k + 1) % 3) - a
                    var r: [V2] = []
                    for i in o.indices {
                        let u = o[i], v = o[(i + 1) % o.count], s = cross2(d, u - a), e = cross2(d, v - a)
                        if s >= 0 {
                            r.append(u)
                            if e < 0 { r.append(u + (v - u) * (s / (s - e))) }
                        } else if e > 0 {
                            r.append(u + (v - u) * (s / (s - e)))
                        }
                    }
                    o = r
                }
                if o.count > 2 { f(t, o) }
            }
        }
        /// where two pieces of roadway meet, a street and a bridge say, they meet at one height: a step of a few centimetres in the survey becomes none
        mutating func weld() {
            weld(TownLay.drive, 0.6)
            // likewise two pieces of one pavement: a lip of a few centimetres in the middle of it is nothing but the survey's
            weld([.walk, .square, .isle], 0.10)
        }
        private mutating func weld(_ what: Set<Ground>, _ most: Float) {
            var at: [Int32: (lo: Float, hi: Float)] = [:]
            for t in 0..<count where what.contains(kind[t]) {
                for k in 0..<3 {
                    let v = tri[t * 3 + k], h = y[t * 3 + k]
                    if let q = at[v] { at[v] = (min(q.lo, h), max(q.hi, h)) } else { at[v] = (h, h) }
                }
            }
            for t in 0..<count where what.contains(kind[t]) {
                for k in 0..<3 {
                    let i = t * 3 + k
                    if let q = at[tri[i]], q.hi - q.lo > 0.004, q.hi - q.lo < most {
                        let m = (q.lo + q.hi) / 2 - y[i]
                        y[i] += m
                        base[i] += m
                    }
                }
            }
        }
        /// The survey measured points along outlines. Where one lies a hand's breadth beside the line between two others, but well above or
        /// below it, the roadway between the three is a needle that stands on edge, and a wheel meets it as a step. The three give way to each
        /// other until the needle lies as flat as a street does. Only points of the roadway move, and its kerbs with them.
        mutating func soften() {
            struct Needle { var a: Int, b: Int, c: Int, t: Float, most: Float }
            let steep: Float = 0.08, most: Float = 0.25, end = Layer.cell * Float(Layer.n)
            var needles: [Needle] = []
            for t in 0..<count where TownLay.drive.contains(kind[t]) {
                var far = 0
                for k in 1..<3 where dist(p(t, k), p(t, (k + 1) % 3)) > dist(p(t, far), p(t, (far + 1) % 3)) { far = k }
                let (a, b, c) = (t * 3 + far, t * 3 + (far + 1) % 3, t * 3 + (far + 2) % 3), A = P[Int(tri[a])], d = P[Int(tri[b])] - A,
                    e = P[Int(tri[c])] - A, long = simd_length(d)
                if long < 0.05 { continue }
                let wide = abs(cross2(d, e)) / long
                if wide < 2 { needles.append(Needle(a: a, b: b, c: c, t: simd_dot(e, d) / (long * long), most: 0.004 + steep * wide)) }
            }
            func off(_ n: Needle) -> Float { y[n.c] - mix(y[n.a], y[n.b], n.t) }
            // more than half a metre is a wall or a bridge, and no mistake
            needles.removeAll { abs(off($0)) > 0.5 }
            if !needles.contains(where: { abs(off($0)) > $0.most }) { return }
            var low = [Float](repeating: .infinity, count: P.count), high = low.map { -$0 }, give = [Float](repeating: 1, count: P.count)
            for i in tri.indices {
                let v = Int(tri[i]), k = kind[i / 3]
                if TownLay.drive.contains(k) {
                    low[v] = min(low[v], y[i])
                    high[v] = max(high[v], y[i])
                } else if [.house, .stairs, .gardenSteps, .water, .quay].contains(k) {
                    give[v] = 0  // fronts were measured from the ground at their foot, and steps have their own height
                }
            }
            for i in P.indices {
                // the next square has the points on the border too; and where a street and a bridge meet at two heights a point belongs to neither
                let border = P[i].x < 0.01 || P[i].y < 0.01 || P[i].x > end - 0.01 || P[i].y > end - 0.01
                if border || high[i] - low[i] > 0.01 { give[i] = 0 }
            }
            var move = [Float](repeating: 0, count: P.count)
            func push(_ v: Int, _ by: Float) -> Float {
                let was = move[v]
                move[v] = clampf(was + by * give[v], -most, most)
                return abs(move[v] - was)
            }
            for _ in 0..<400 {
                var moved: Float = 0
                for n in needles {
                    let a = Int(tri[n.a]), b = Int(tri[n.b]), c = Int(tri[n.c]), u = 1 - n.t,
                        h = off(n) + move[c] - move[a] * u - move[b] * n.t, over = abs(h) - n.most,
                        sum = give[c] + give[a] * u * u + give[b] * n.t * n.t
                    if over < 0.002 || sum == 0 { continue }
                    let q = (h > 0 ? over : -over) / sum
                    moved = max(moved, push(c, -q), push(a, q * u), push(b, q * n.t))
                }
                if moved < 0.001 { break }
            }
            for i in tri.indices where kind[i / 3] != .open {
                let v = Int(tri[i]), m = move[v]
                // a kerb goes with its street and keeps its height; the wall above a slope stays
                if m == 0 || y[i] < low[v] - 0.4 || y[i] > high[v] + 0.4 { continue }
                y[i] += m
                base[i] += m
            }
        }
        /// splinters of open space between a street and a bridge, left over where two outlines do not quite meet, become part of the ground beside them
        mutating func heal() {
            var seen = Set<Int>()
            for t0 in 0..<count where kind[t0] == .open && !seen.contains(t0) {
                var run = [t0], k = 0, size: Float = 0, edge = false
                seen.insert(t0)
                while k < run.count {
                    let t = run[k]
                    k += 1
                    size += cross2(p(t, 1) - p(t, 0), p(t, 2) - p(t, 0)) / 2
                    for e in 0..<3 {
                        let n = Int(nb[t * 3 + e])
                        if n < 0 { edge = true } else if kind[n] == .open && seen.insert(n).inserted { run.append(n) }
                    }
                }
                if size > 4 || edge { continue }
                var at: [Int32: Int] = [:]
                let all = Set(run.flatMap { t in (0..<3).map { tri[t * 3 + $0] } })
                for i in tri.indices where all.contains(tri[i]) && kind[i / 3] != .open && kind[i / 3] != .house {
                    if at[tri[i]] == nil || TownLay.drive.contains(kind[i / 3]) { at[tri[i]] = i }
                }
                if !all.allSatisfy({ at[$0] != nil }) { continue }
                for t in run {
                    guard
                        let n = (0..<3).map({ Int(nb[t * 3 + $0]) }).first(where: {
                            kind[$0] != .open && kind[$0] != .house && !run.contains($0)
                        }) ?? at[tri[t * 3]].map({ $0 / 3 })
                    else { continue }
                    for e in 0..<3 {
                        let i = at[tri[t * 3 + e]]!
                        y[t * 3 + e] = y[i]
                        base[t * 3 + e] = base[i]
                        own[t * 3 + e] = own[i]
                    }
                    kind[t] = kind[n]
                    area[t] = area[n]
                    under[t] = false
                }
            }
        }
        /// the height another corner list has at my corner v
        func same(_ t: Int, _ v: Int32) -> Int? {
            for k in 0..<3 where tri[t * 3 + k] == v { return t * 3 + k }
            return nil
        }

        /// pick: which area is seen in a region, or -1; ground: height where nothing was measured, in metres
        fileprivate init(_ f: Flat, _ lo: MM, _ areas: [PlanArea], _ kinds: [Ground], _ pick: [Int], _ under: [Bool], ground: (MM) -> Float)
        {
            P = f.pts.map { V2(Float($0.x - lo.x) / 1000, Float($0.y - lo.y) / 1000) }
            var map = [Int32](repeating: -1, count: f.count), n: Int32 = 0
            for t in 0..<f.count where pick[Int(f.region[t])] >= 0 {
                map[t] = n
                n += 1
            }
            if n == 0 { return }
            for t in 0..<f.count where map[t] >= 0 {
                let v = f.tri(t), r = Int(f.region[t])
                tri += [Int32(v.0), Int32(v.1), Int32(v.2)]
                for k in 0..<3 {
                    let q = Int(f.tn[t * 3 + k])
                    nb.append(q < 0 ? -1 : (map[q] < 0 ? -2 : map[q]))
                }
                area.append(Int32(pick[r]))
                kind.append(kinds[pick[r]])
                self.under.append(under[r])
            }
            // corners: one for every area that meets at a point
            var ids: [Int64: Int32] = [:], what: [(area: Int, v: Int)] = [], h: [Float] = []
            own = [Int32](repeating: 0, count: tri.count)
            for t in 0..<count {
                for k in 0..<3 {
                    let a = Int(area[t]), v = Int(tri[t * 3 + k]), key = Int64(a) << 32 | Int64(v)
                    if let i = ids[key] {
                        own[t * 3 + k] = i
                    } else {
                        let i = Int32(what.count)
                        ids[key] = i
                        own[t * 3 + k] = i
                        what.append((a, v))
                    }
                }
            }
            owns = what.count
            h = [Float](repeating: .nan, count: owns)
            var by: [Int: [Int]] = [:], open: [Int] = []
            for (i, w) in what.enumerated() {
                if w.area < areas.count && areas[w.area].level == 0 && kinds[w.area] == .water {
                    let a = areas[w.area]
                    h[i] = Float(a.y.first?.first ?? a.h) / 100
                } else if w.area < areas.count && !areas[w.area].y.isEmpty {
                    by[w.area, default: []].append(i)
                } else {
                    h[i] = ground(f.pts[w.v]) + (TownLay.raised.contains(kinds[w.area]) ? 0.16 : 0)
                }
            }
            for (a, list) in by {
                let q = areas[a]
                var exact: [MM: Int] = [:]
                for (r, y) in zip(q.rings, q.y) { for (p, v) in zip(r, y) { exact[p] = v } }
                for i in list {
                    let p = f.pts[what[i].v]
                    if let v = exact[p] {
                        h[i] = Float(v) / 100
                        continue
                    }
                    // on a side of the outline: between its two ends. Only the sheet inside an area is left over
                    var best = 144.0, val = Double.nan
                    for (r, y) in zip(q.rings, q.y) where y.count == r.count {
                        for k in r.indices {
                            let u = r[k], n = k + 1 == r.count ? 0 : k + 1, d = r[n] - u, e = p - u
                            if min(u.x, r[n].x) - 12 > p.x || max(u.x, r[n].x) + 12 < p.x || min(u.y, r[n].y) - 12 > p.y
                                || max(u.y, r[n].y) + 12 < p.y
                            {
                                continue
                            }
                            let L = Double(d.sq), s = L > 0 ? min(max(Double(e.x * d.x + e.y * d.y) / L, 0), 1) : 0,
                                x = Double(e.x) - Double(d.x) * s, z = Double(e.y) - Double(d.y) * s, m = x * x + z * z
                            if m < best {
                                best = m
                                val = Double(y[k]) + Double(y[n] - y[k]) * s
                            }
                        }
                    }
                    // inside an area that goes on in the next square: between the two places where its outline crosses the border, so that both squares find the same height
                    if val.isNaN {
                        let e = 256_000, dx = p.x - lo.x, dz = p.y - lo.y, side = dx == 0 || dx == e, along = side ? p.y : p.x,
                            line = side ? p.x : p.y
                        if side || dz == 0 || dz == e {
                            var lower: (Double, Double)? = nil, upper: (Double, Double)? = nil
                            for (r, y) in zip(q.rings, q.y) where y.count == r.count {
                                for k in r.indices {
                                    let n = k + 1 == r.count ? 0 : k + 1, (u0, u1) = side ? (r[k].x, r[k].y) : (r[k].y, r[k].x),
                                        (n0, n1) = side ? (r[n].x, r[n].y) : (r[n].y, r[n].x)
                                    if u0 == n0 || (u0 > line) == (n0 > line) { continue }
                                    let s = Double(line - u0) / Double(n0 - u0), at = Double(u1) + Double(n1 - u1) * s - Double(along),
                                        v = Double(y[k]) + Double(y[n] - y[k]) * s
                                    if at <= 0 {
                                        if lower == nil || at > lower!.0 { lower = (at, v) }
                                    } else if upper == nil || at < upper!.0 {
                                        upper = (at, v)
                                    }
                                }
                            }
                            if let l = lower, let u = upper { val = l.1 + (u.1 - l.1) * (-l.0 / max(u.0 - l.0, 1e-6)) }
                        }
                    }
                    if val.isNaN { open.append(i) } else { h[i] = Float(val / 100) }
                }
            }
            if !open.isEmpty {
                var place: [Int32: Int] = [:]
                for (k, i) in open.enumerated() { place[Int32(i)] = k }
                var near = [[(Int32, Float)]](repeating: [], count: open.count)
                for t in 0..<count {
                    for k in 0..<3 {
                        let a = own[t * 3 + k], b = own[t * 3 + (k + 1) % 3], w = 1 / max(dist(p(t, k), p(t, (k + 1) % 3)), 0.01)
                        if let i = place[a] { near[i].append((b, w)) }
                        if let i = place[b] { near[i].append((a, w)) }
                    }
                }
                for step in 0..<90 {
                    for (k, i) in open.enumerated() {
                        var s: Float = 0, w: Float = 0
                        for (j, q) in near[k] where !h[Int(j)].isNaN {
                            s += h[Int(j)] * q
                            w += q
                        }
                        if w > 0 { h[i] = s / w }
                    }
                    if step > 40 && open.count > 3000 { break }
                }
                for i in open where h[i].isNaN { h[i] = ground(f.pts[what[i].v]) }
            }
            y = own.map { h[Int($0)] }
            // without the kerb: the lowest ground within a step's height that meets at the same corner; in between it runs level with the roadway up to the houses
            var low = [Float](repeating: .infinity, count: P.count * 1), many: [Int32: [Float]] = [:]
            for (i, w) in what.enumerated() where kinds[w.area] != .house && kinds[w.area] != .open && kinds[w.area] != .none {
                if low[w.v] == .infinity { low[w.v] = h[i] } else if low[w.v] != h[i] { many[Int32(w.v), default: [low[w.v]]].append(h[i]) }
            }
            var b = h
            for (i, w) in what.enumerated() {
                let raw = w.area >= areas.count || areas[w.area].y.isEmpty
                if raw {
                    if TownLay.raised.contains(kinds[w.area]) { b[i] = h[i] - 0.16 }
                    continue
                }
                if let m = many[Int32(w.v)] { for v in m where v >= h[i] - 0.40 && v < b[i] { b[i] = v } }
            }
            base = own.map { b[Int($0)] }
            index()
        }
        fileprivate init() {}
        private mutating func index() {
            var pairs: [(Int32, Int32)] = []
            for t in 0..<count {
                let p = [self.p(t, 0), self.p(t, 1), self.p(t, 2)], lo = simd_min(simd_min(p[0], p[1]), p[2]),
                    hi = simd_max(simd_max(p[0], p[1]), p[2])
                func c(_ v: Float) -> Int { min(max(Int(v / Layer.cell), 0), Layer.n - 1) }
                for j in c(lo.y)...c(hi.y) {
                    for i in c(lo.x)...c(hi.x) {
                        let m = V2(Float(i), Float(j)) * Layer.cell + Layer.cell / 2
                        var out = false
                        for e in 0..<3 {
                            let a = p[e], d = p[(e + 1) % 3] - a
                            if cross2(d, m - a) < -(abs(d.x) + abs(d.y)) * Layer.cell / 2 - 1e-3 {
                                out = true
                                break
                            }
                        }
                        if !out { pairs.append((Int32(j * Layer.n + i), Int32(t))) }
                    }
                }
            }
            at = [Int32](repeating: 0, count: Layer.n * Layer.n + 1)
            for q in pairs { at[Int(q.0) + 1] += 1 }
            for i in 1..<at.count { at[i] += at[i - 1] }
            var put = at
            cells = [Int32](repeating: 0, count: pairs.count)
            for q in pairs {
                cells[Int(put[Int(q.0)])] = q.1
                put[Int(q.0)] += 1
            }
        }
    }
    let x: Int, z: Int, top: Layer, low: Layer, measured: Bool, extended: Bool, sag: Float
    /// ground a step above the roadway where nothing was measured; also what has kerbstones round it
    static let raised: Set<Ground> = [.walk, .yard, .lawn, .sand, .square, .isle, .hedge, .flowerBed, .sport, .cemetery]
    static let drive: Set<Ground> = [.road, .cross, .setts, .mixed]

    let real: [Bool]  // areas and houses that are in the plan, not invented round it
    init(_ t: PlanTile, lanes: [Lane], extended: Bool = false) {
        let surveyed = t.areas.map { $0.id < TownRim.id && $0.kind != .none } + t.houses.map { $0.id < TownRim.id }
        self.extended = extended
        self.real = surveyed
        x = t.x
        z = t.z
        let lo = t.lo
        let real = t.areas.contains { !$0.y.isEmpty }
        measured = real
        func L(_ p: MM) -> V2 { V2(Float(p.x - lo.x) / 1000, Float(p.y - lo.y) / 1000) }
        func H(_ p: MM) -> Float { Float(PlanTile.height(t.heights, lo, p) / 100) }
        // where nothing was real: the finest grid the ground needs so that it lies where the game thinks it is: the game reads heights between points 16 m apart
        var bend = 0
        if !real {
            for j in 0...16 {
                for i in 0...16 {
                    let h = Int(t.heights[j * 17 + i])
                    if i > 0 && i < 16 { bend = max(bend, abs(2 * h - Int(t.heights[j * 17 + i - 1]) - Int(t.heights[j * 17 + i + 1]))) }
                    if j > 0 && j < 16 {
                        bend = max(bend, abs(2 * h - Int(t.heights[(j - 1) * 17 + i]) - Int(t.heights[(j + 1) * 17 + i])))
                    }
                    if i > 0 && j > 0 {
                        bend = max(
                            bend,
                            abs(
                                h + Int(t.heights[(j - 1) * 17 + i - 1]) - Int(t.heights[(j - 1) * 17 + i]) - Int(t.heights[j * 17 + i - 1])
                            ))
                    }
                }
            }
        }
        let grid = bend > 6 ? 8 : (bend > 0 ? 16 : 0), nA = t.areas.count
        let f = Flat(t.lo, t.hi), kinds = t.areas.map(\.kind) + t.houses.map { _ in Ground.house }
        for (i, a) in t.areas.enumerated() where a.level == 0 || real { f.add(a.rings, area: Int32(i)) }
        for (i, h) in t.houses.enumerated() { f.add(h.rings, area: Int32(nA + i)) }
        // where the wheel tracks of a street begin and end
        for l in lanes where l.s1 - l.s0 > 18 {
            for s in [l.s0, l.s0 + 8, l.s1 - 8, l.s1] {
                let c = l.a + l.d * s, r = perp(l.d) * (l.w * 0.5 + 0.05), u = c - r, v = c + r
                if max(u.x, v.x) < 0 || max(u.y, v.y) < 0 || min(u.x, v.x) > 256 || min(u.y, v.y) > 256 { continue }
                f.line(
                    MM(lo.x + Int((u.x * 1000).rounded()), lo.y + Int((u.y * 1000).rounded())),
                    MM(lo.x + Int((v.x * 1000).rounded()), lo.y + Int((v.y * 1000).rounded())))
            }
        }
        if grid > 0 {
            for i in 1..<(256 / grid) {
                let v = i * grid * 1000
                f.line(MM(lo.x + v, lo.y), MM(lo.x + v, t.hi.y))
                f.line(MM(lo.x, lo.y + v), MM(t.hi.x, lo.y + v))
            }
        }
        f.build()
        func best(_ r: [Int]) -> Int { r.max { Ground.rank[Int(kinds[$0].rawValue)] < Ground.rank[Int(kinds[$1].rawValue)] } ?? -1 }
        // invented land round the real town gives way to anything known
        let pick = f.regions.map { r -> Int in
            let q = r.filter { $0.turn != 0 }.map { Int($0.area) }.filter { $0 >= nA || t.areas[$0].level == 0 },
                k = q.filter { surveyed[$0] || (!extended && $0 >= nA) }
            if real, !k.isEmpty, k.allSatisfy({ kinds[$0] == .open }) {
                let e = q.filter { $0 < nA && TownRim.deck(t.areas[$0].id) }
                if !e.isEmpty { return best(e) }
            }
            return best(k.isEmpty ? q : k)
        }
        let below = f.regions.map { r in
            r.contains { $0.turn != 0 && Int($0.area) < nA && (real ? t.areas[Int($0.area)].level < 0 : kinds[Int($0.area)] == .open) }
        }
        // a region of no area at all is roadway: only in the invented town
        let bare = pick.contains(-1), K = bare ? kinds + [.road] : kinds, all = bare ? pick.map { $0 < 0 ? kinds.count : $0 } : pick
        var T = Layer(f, lo, t.areas, K, all, below, ground: H)
        if real {
            T.heal()
            T.weld()
            T.soften()
        }
        top = T
        let deep = t.areas.indices.filter { t.areas[$0].level < 0 }
        if deep.isEmpty {
            low = Layer()
        } else {
            let g = Flat(t.lo, t.hi)
            for i in deep { g.add(t.areas[i].rings, area: Int32(i)) }
            g.build()
            low = Layer(
                g, lo,
                t.areas.map { a in
                    var a = a
                    if a.level < 0 && a.y.isEmpty { a.y = a.rings.map { $0.map { _ in a.h } } }
                    return a
                }, kinds,
                g.regions.map { r -> Int in
                    let q = r.filter { $0.turn != 0 }.map { Int($0.area) }, k = q.filter { t.areas[$0].id < TownRim.id }
                    return best(k.isEmpty ? q : k)
                }, g.regions.map { _ in false }, ground: H)
        }
        var s: Float = 0
        if !real {
            for t0 in 0..<T.count where T.kind[t0] != .open && T.kind[t0] != .house {
                let i = (0..<3).map { f.pts[Int(T.tri[t0 * 3 + $0])] }, m = (T.base[t0 * 3] + T.base[t0 * 3 + 1] + T.base[t0 * 3 + 2]) / 3
                s = max(s, abs(m - H(MM((i[0].x + i[1].x + i[2].x) / 3, (i[0].y + i[1].y + i[2].y) / 3))))
            }
        }
        sag = s
    }

    // MARK: questions. `y`: about how high the one who asks stands, when it matters which level is meant
    func what(_ p: V2) -> Ground? { top.find(p).map { top.kind[$0] } }
    /// height of the ground and how much of it is kerb; under open ground that of the bank below
    static let step: Float = 0.155
    static func tread(_ h: Float) -> Float { (floor(h / step) + 0.5) * step }
    var terrace: ((V2, Float, Ground, Int) -> Float?)?
    /// passages behind open arches, inside the outlines of their houses; filled in before the square is used
    var covers: [CoveredWalk] = []
    /// the floor of a covered walk that runs inside a house, nil everywhere else
    func covered(_ p: V2) -> Float? {
        for w in covers { if let y = w.floor(p) { return y } }
        return nil
    }
    func surface(_ l: Layer, _ t: Int, _ p: V2) -> Float {
        if l.kind[t] == .house, let y = covered(p) { return y }
        let h = l.level(l.y, t, p)
        if let y = terrace?(p, h, l.kind[t], Int(l.area[t])) { return y }
        return stepped(l, t) ? TownLay.tread(h) : h
    }
    func stepped(_ l: Layer, _ t: Int) -> Bool {
        guard (l.kind[t] == .stairs || l.kind[t] == .gardenSteps) && measured else { return false }
        let i = t * 3, a = l.y[i], b = l.y[i + 1], c = l.y[i + 2]
        if max(a, b, c) - min(a, b, c) < 0.02 { return false }
        let n = simd_cross(v3(l.p(t, 1) - l.p(t, 0), b - a), v3(l.p(t, 2) - l.p(t, 0), c - a))
        return simd_length(V2(n.x, n.z)) >= 0.05 * simd_length(n)
    }
    func stand(_ p: V2, _ y: Float? = nil) -> (Float, Float)? {
        guard let t = top.find(p) else { return nil }
        let open = top.kind[t] == .open
        if !open {
            let h = surface(top, t, p)
            if let y = y, top.under[t], h > y + 1.6, let q = low.find(p) { return (surface(low, q, p), 0) }
            return (h, h - top.level(top.base, t, p))
        }
        guard let q = low.find(p) else { return (top.level(top.y, t, p), 0) }
        return (surface(low, q, p), 0)
    }
    func deep(_ p: V2) -> Ground? { low.find(p).map { low.kind[$0] } }
    /// height at a thing of the plan that says on which level it stands
    func at(_ p: V2, _ level: Int) -> Float? {
        if level < 0, let q = low.find(p) { return low.level(low.y, q, p) }
        return stand(p)?.0
    }
}
/// One street as a square sees it: how the wheels run on it and what is painted on it. Metres from the square's corner.
struct Lane {
    // inner: a short piece between two junctions, inside a crossing; free, mid: half the width that is free and where its middle lies, where that was measured
    var a: V2, d: V2, w: Float, s0: Float, s1: Float, cls: Int, one: Bool, cross: (Bool, Bool), stop: (Bool, Bool), id: Int,
        free: Float = 0, mid: Float = 0, inner = false
    /// where cars drive: the middle of the street to the parked cars, as Driver.offs sees it
    var half: Float { free > 0 ? free : w / 2 - (w >= 6.5 ? 2.2 : 0.3) }
    var n: Int { max(1, min(3, Int(half / (free > 0 ? 2.9 : 3)))) }
    func holds(_ p: V2) -> Bool {
        let q = p - a, s = simd_dot(q, d)
        return s > s0 && s < s1 && abs(simd_dot(q, perp(d))) < w / 2 + 0.02
    }
    func wear(_ p: V2) -> Float {
        let s = simd_dot(p - a, d)
        return clampf(min(s - s0, s1 - s) / 8, 0, 1)
    }
    /// the road surface knows lanes 1.9 m (one each way) or 2.1, 6.1 and 10.1 m (several) from the middle: stretch the real street onto those
    func uv(_ p: V2) -> V2 {
        let o = simd_dot(p - a, perp(d)) - mid
        if half < 2.9 && (one || half < 2.4) { return V2(1.9 + o, 4) }
        if one { return V2(o * 3.8 / half, 4) }
        return n == 1 ? V2(o * 3.8 / half, 4) : V2(o * 4.2 * Float(n) / half, 3 * 512 + 4)
    }
    /// painted lines along the street, metres from its middle
    var lines: [Float] {
        if one { return half < 2.9 ? [] : [0.001] }
        if w < 6.5 || free > 0 && free < 2.4 { return [] }
        return [0]
            + (1..<max(n, 1)).flatMap { k -> [Float] in
                let o = half * Float(k) / Float(n)
                return [o, -o]
            }
    }
}

import Foundation

/// Places the street plan leaves out although they are public ground, by hand: a point inside, what it is, its name for the report.
let missingPlaces: [(Double, Double, Ground, String)] = [
    (1778, 345, .walk, "Place Saint-Andre-des-Arts"), (1507, 365, .mixed, "Cour du Commerce Saint-Andre"),
    (1818, -20, .walk, "steps and forecourt of the Palais, rue de Harlay"),
    (1370, 806, .lawn, "Jardin du Luxembourg, northern edge"),
    (1446, 804, .lawn, "Jardin du Luxembourg, northern edge"),
    (1170, 804, .lawn, "Jardin du Luxembourg, northern edge"),
    (1292, 814, .lawn, "Jardin du Luxembourg, northern edge")
]
/// The last 70 m of two quays: the surface files end there, kerb lines, heights, lamps and trees go on. Edges drawn by eye, in
/// metres; the kerbs among them then take their exact course from the kerb file. Whatever a file says about the ground goes before.
extension Town {
    func missingQuays() -> [Street] {
        typealias Line = [(Double, Double)]
        /// the long kerb strokes within 60 cm of a line drawn by eye, end to end
        func kerb(_ l: Line) -> Line {
            let e = l.map { P2($0.0 * 1000, $0.1 * 1000) }
            func at(_ p: P2) -> (Double, Double) {
                var s = 0.0, best = (0.0, 1e9)
                for i in 1..<e.count {
                    let q = onto(e[i - 1], e[i], p), d = len(q.0 - p), L = len(e[i] - e[i - 1])
                    if d < best.1 { best = (s + q.1 * L, d) }
                    s += L
                }
                return best
            }
            var c: [(Double, P2)] = []
            for s in src[.kerb] {
                let r = s.rings[0].map(D)
                for i in r.indices.dropFirst() where len(r[i] - r[i - 1]) > 1000 {
                    let a = at(r[i - 1]), b = at(r[i])
                    if a.1 < 600 && b.1 < 600 && abs(a.0 - b.0) > 900 {
                        c.append((a.0, r[i - 1]))
                        c.append((b.0, r[i]))
                    }
                }
            }
            c.sort { ($0.0, $0.1.x) < ($1.0, $1.1.x) }
            var o = [e[0]]
            for q in c where len(q.1 - o[o.count - 1]) > 50 { o.append(q.1) }
            if len(e[e.count - 1] - o[o.count - 1]) > 50 { o.append(e[e.count - 1]) }
            return o.map { ($0.x / 1000, $0.y / 1000) }
        }
        let hn = kerb([(1857, -74.5), (1874, -70), (1930, -53)]), hs = kerb([(1930, -45.5), (1889.5, -57.5), (1856.5, -68)]),
            hw: Line = [(1930, -56.5), (1916.5, -60.5), (1903, -64.5), (1892, -67.5), (1873, -73.5), (1865.5, -76), (1857, -78)]
        let mn = kerb([(1903, -197), (1930, -185.5)]), ms = kerb([(1930, -172), (1885, -190.5)]),
            mw: Line = [(1885, -185), (1899, -179), (1902.5, -177.5), (1930, -166)],
            low: Line = [(1897, -177.5), (1906, -174.5), (1930, -164.5)], nose: Line = [(1930, -157), (1903, -168.5), (1897, -168)]
        let all: [(Ground, Int, String, Line)] = [
            (.road, 0, "Quai de l'Horloge", hn + hs), (.walk, 0, "Quai de l'Horloge, river side", hw + hn),
            (.walk, 0, "Quai de l'Horloge, house side", hs + [(1857.5, -62), (1930, -39.5)]),
            (.road, 0, "Quai de la Megisserie", mn + ms),
            (.walk, 0, "Quai de la Megisserie, house side", mn + [(1930, -194), (1907, -202)]),
            (.walk, 0, "Quai de la Megisserie, river side", ms + mw),
            (.quay, -1, "foot of the wall", mw + low.reversed()), (.road, -1, "river bank road", low + nose),
            (.quay, -1, "river bank", nose.reversed() + [(1930, -148), (1903, -159.5), (1896, -162.5)])
        ]
        return all.enumerated().map { i, q in
            let r = q.3.map { R(P2($0.0 * 1000, $0.1 * 1000)) }
            log.add("missing pieces of two quays drawn along their kerb lines")
            log.note("quay", "\(q.2) at \(Log.place(middle(r))), \(Int(abs(m2([r])))) m2")
            return Street(
                kind: q.0, level: q.1, rings: [area2(r) < 0 ? r.reversed() : r], from: q.0 == .road ? .road : .walk, n: -40 - i, hand: true)
        }
    }
}

/// The finished map of one level: pieces that touch but never overlap. For every triangle the piece it belongs to.
struct Level { var f: Flat, of: [Int32], parts: [Part] }
/// one connected piece: its label and its outline with every corner a neighbour has on it
// beside: the piece across each side of the outline, -1 at the frame
struct Part { var label: Label, rings: [[MM]] = [], area = 0.0, first = 0, beside: [[Int32]] = [] }

extension Town {
    /// 4. ground nobody described: gaps at walls, yards, gardens, the river, missing places
    func fill() {
        let f = map!
        let mid = (0..<f.count).map { t -> MM in
            let v = f.tri(t), a = f.pts[v.0], b = f.pts[v.1], c = f.pts[v.2]
            return MM((a.x + b.x + c.x) / 3, (a.y + b.y + c.y) / 3)
        }
        let inside = mid.map(self.inside)
        func give(_ k: Ground, _ n: Int, level: Int = 0) -> Int32 {
            labels.append(Label(kind: k, level: level, from: nil, n: n, rank: 0))
            return Int32(labels.count - 1)
        }
        let void = give(.none, -9)
        for t in 0..<f.count where !inside[t] {
            if piece[t] < 0 {
                piece[t] = void
            } else if area == .sixth {
                // Keep the original complete outlines at the old boundary. Cut new streets at the offset.
                let l = labels[Int(piece[t])]
                if let layer = l.from, l.n >= (src.prior[layer] ?? 0), layer != .house { piece[t] = void }
            }
        }
        // strips along walls join the pavement next to them
        let strips = patches { piece[$0] == stripLabel }
        for p in strips {
            let n = p.touch.filter {
                $0.key >= 0 && [.walk, .mixed, .square, .isle, .stairs].contains(labels[Int($0.key)].kind) && Int($0.key) != stripLabel
            }.max { ($0.value, -$0.key) < ($1.value, -$1.key) }
            if let n { for t in p.t { piece[t] = n.key } }
            log.add("gaps between wall and pavement closed")
            log.add("m2 of such gaps x 10", Int((p.area * 10).rounded()))
        }
        let garden = src[.tree].filter { $0.text("domanialite") == "Jardin" }.map(\.at)
        let find = Finder(f)
        var green: [Int: Int] = [:]
        for p in garden { if let t = find.at(p) { green[t, default: 0] += 1 } }
        let firstShed = src[.house].count
        var named: [Int: Int] = [:]
        for (i, m) in missingPlaces.enumerated() { if let t = find.at(MM(Int(m.0 * 1000), Int(m.1 * 1000))) { named[t] = i } }
        // carriage gates and surveyed heights lie only on ground that is open to the street
        var signs: [Int: Int] = [:]
        for g in src[.gate] { if let t = find.at(R(middle(g.rings[0]))) { signs[t, default: 0] += 6 } }
        for q in spots.p { if let t = find.at(q) { signs[t, default: 0] += 1 } }
        // at the rim: ground of a plot is a yard, whatever no file speaks of stays unknown. Crumbs between the two and ground shut in
        // by houses go to the yard
        for p in patches({ piece[$0] < 0 }) where p.touch[void] != nil && !p.t.contains(where: { named[$0] != nil }) {
            let own = p.t.filter { onPlot[$0] }.reduce(0.0) { $0 + Double(f.size2($1)) / 2e6 },
                water = p.touch.contains { $0.key >= 0 && labels[Int($0.key)].kind == .open }
            if area == .sixth && own > 0 && p.lo.y > 0 && !within([Area.original], p.lo) { continue }
            if own > 0.85 * p.area || water { continue }
            let k = give(.none, -8)
            for t in p.t where !onPlot[t] || own < 0.1 * p.area { piece[t] = k }
        }
        for p in patches({ piece[$0] >= 0 && labels[Int(piece[$0])].n == -8 }) {
            if (2 * p.area / max(p.round, 0.001) < 0.9 && p.touch.contains(where: { $0.key < 0 })) || p.touch[void] == nil {
                for t in p.t { piece[t] = -1 }
            } else {
                log.add("patches inside the box of which no file says what they are")
                log.add("m2 of them", Int(p.area))
                if p.area > 20 { log.note("unknown", "\(p.place), \(Int(p.area)) m2") }
            }
        }
        for p in patches({ piece[$0] < 0 }) {
            var by: [Ground: Double] = [:]
            for (k, v) in p.touch { by[k < 0 ? .none : labels[Int(k)].kind, default: 0] += v }
            func share(_ k: Ground...) -> Double { k.reduce(0) { $0 + (by[$1] ?? 0) } / max(p.round, 0.001) }
            let trees = p.t.reduce(0) { $0 + (green[$1] ?? 0) }, wide = 2 * p.area / max(p.round, 0.001)
            var k: Int32
            if let i = p.t.compactMap({ named[$0] }).first {
                let m = missingPlaces[i]
                k = give(m.2, -20 - i)
                log.add("missing public places filled in by hand")
                log.note("place", "\(m.3) at \(p.place), \(Int(p.area)) m2")
            } else if p.area < 1 && share(.house) > 0.98,
                let n = p.touch.filter({ $0.key >= 0 && labels[Int($0.key)].kind == .house }).max(by: {
                    (labels[Int($0.key)].n >= firstShed ? 1 : 0, $0.value, -$0.key) < (
                        labels[Int($1.key)].n >= firstShed ? 1 : 0, $1.value, -$1.key
                    )
                }), wide < 0.3 || labels[Int(n.key)].n >= firstShed
            {
                k = n.key
                log.add("cracks between houses closed")
            } else if share(.open) > 0.2 && (p.area > 5000 || share(.none) > 0.02) {
                k = give(.open, -10)
                river.append(Int(k))
                log.add("pieces of river")
                log.add("m2 of river seen from above", Int(p.area))
            } else if share(.open) > 0.5 {
                k = give(.open, trees > 0 || p.place == "1588,-131" ? -12 : -11)
                low.append((Int(k), labels[Int(k)].n == -12 ? .lawn : .quay))
                log.add("missing pieces of the river bank filled in")
                log.note("bank", "\(p.place), \(Int(p.area)) m2")
            } else if share(.house) < 0.1 && share(.road, .cross) > 0.03 || (p.area < 0.05) {
                let n = p.touch.filter { $0.key >= 0 && labels[Int($0.key)].kind != .house && labels[Int($0.key)].kind != .open }.max {
                    ($0.value, -$0.key) < ($1.value, -$1.key)
                }
                if p.area < 0.5, let n {
                    k = n.key
                    log.add("cracks between pieces of the street plan closed")
                } else {
                    k = give(.road, -13)
                    log.add("missing pieces of roadway filled in")
                    log.note("roadway", "\(p.place), \(String(format: "%.1f", p.area)) m2")
                }
            } else if wide < 0.6 && share(.house) < 0.97 && p.touch.contains(where: { $0.key >= 0 && labels[Int($0.key)].kind == .walk }) {
                k =
                    p.touch.filter { $0.key >= 0 && labels[Int($0.key)].kind == .walk }.max { ($0.value, -$0.key) < ($1.value, -$1.key) }!
                    .key
                log.add("narrow leftovers given to the pavement")
            } else if trees == 0 && p.area < 1000 && p.t.reduce(0, { $0 + (signs[$1] ?? 0) }) > 5 && share(.walk, .stairs, .mixed) > 0.2 {
                k = give(.walk, -17)
                log.add("forecourts of plots with gates or surveyed heights, made pavement")
                log.note("forecourt", "\(p.place), \(Int(p.area)) m2")
            } else {
                let g = trees > 0 || (share(.house) < 0.15 && p.area > 100)
                k = give(g ? .lawn : .yard, g ? -15 : -14)
                log.add(g ? "gardens" : "yards")
                log.add(g ? "m2 of gardens" : "m2 of yards", Int(p.area))
                if g { log.note("garden", "\(p.place), \(Int(p.area)) m2, \(trees) trees") }
            }
            for t in p.t { piece[t] = k }
            // In the larger institutional plots only the entrance apron was surveyed.
            // Keep the unsurveyed interior as yard, even when the entire plot is very large.
            if area == .sixth && labels[Int(k)].kind == .yard && p.t.reduce(0, { $0 + (signs[$1] ?? 0) }) > 5 {
                let apron = give(.walk, -17)
                var front = Set(p.t.filter { signs[$0] != nil })
                for t in front {
                    for j in 0..<3 {
                        let u = Int(f.tn[3 * t + j])
                        if u >= 0 && piece[u] == k && f.size2(u) < 40_000_000 { front.insert(u) }
                    }
                }
                for t in front { piece[t] = apron }
                log.add("surveyed entrance aprons in large plots")
            }
        }
        gardens?.finish(self)
        absorb(0.5)
        street = level(f, piece)
        restoreFrontages()
    }

    /// crumbs of street ground smaller than `least` m2 join the neighbour they touch most
    func absorb(_ least: Double) {
        let f = map!
        for _ in 0..<3 {
            var seen = [Bool](repeating: false, count: f.count), n = 0
            for s in 0..<f.count where !seen[s] {
                let me = piece[s], l = labels[Int(me)]
                var st = [s], all = [s], a = 0, touch: [Int32: Double] = [:]
                seen[s] = true
                while let t = st.popLast() {
                    a += f.size2(t)
                    for k in 0..<3 {
                        let m = Int(f.tn[t * 3 + k])
                        if m < 0 { continue }
                        if piece[m] == me {
                            if !seen[m] {
                                seen[m] = true
                                st.append(m)
                                all.append(m)
                            }
                        } else {
                            touch[piece[m], default: 0] += len(D(f.pts[Int(f.tv[t * 3 + k])]) - D(f.pts[Int(f.tv[t * 3 + (k + 1) % 3])]))
                        }
                    }
                }
                if Double(a) / 2e6 >= least || l.kind == .house || l.kind == .none || l.kind == .open { continue }
                let ok = touch.filter {
                    let k = labels[Int($0.key)].kind
                    return k != .house && k != .none && k != .open
                }
                guard let to = ok.max(by: { ($0.value, -$0.key) < ($1.value, -$1.key) })?.key else { continue }
                for t in all {
                    piece[t] = to
                    seen[t] = true
                }
                n += 1
                log.add("crumbs under 0.5 m2 joined to the ground next to them")
            }
            if n == 0 { return }
        }
    }

    /// connected pieces with their outlines
    func level(_ f: Flat, _ piece: [Int32]) -> Level {
        var of = [Int32](repeating: -1, count: f.count), parts: [Part] = []
        for s in 0..<f.count where of[s] < 0 && piece[s] >= 0 {
            let id = Int32(parts.count)
            var st = [s], a = 0
            of[s] = id
            while let t = st.popLast() {
                a += f.size2(t)
                for k in 0..<3 {
                    let n = Int(f.tn[t * 3 + k])
                    if n >= 0 && of[n] < 0 && piece[n] == piece[s] {
                        of[n] = id
                        st.append(n)
                    }
                }
            }
            parts.append(Part(label: labels[Int(piece[s])], area: Double(a) / 2e6, first: s))
        }
        // corners where the border may be straightened: two pieces only, and within 2 mm of the line
        var ends = [Int32](repeating: 0, count: f.pts.count)
        for t in 0..<f.count {
            for k in 0..<3 {
                let n = Int(f.tn[t * 3 + k])
                if n < 0 || of[n] != of[t] {
                    ends[Int(f.tv[t * 3 + k])] += n < 0 ? 100 : 1
                    ends[Int(f.tv[t * 3 + (k + 1) % 3])] += n < 0 ? 100 : 1
                }
            }
        }
        var next: [[Int32: [Int32]]] = Array(repeating: [:], count: parts.count)
        for t in 0..<f.count where of[t] >= 0 {
            for k in 0..<3 {
                let n = Int(f.tn[t * 3 + k])
                if n < 0 || of[n] != of[t] { next[Int(of[t])][f.tv[t * 3 + k], default: []].append(f.tv[t * 3 + (k + 1) % 3]) }
            }
        }
        let rings = Many1.map(parts.count) { i -> [[Int32]] in
            var nx = next[i], out: [[Int32]] = []
            for s in nx.keys.sorted() {
                while var b = nx[s]?.popLast() {
                    var r = [s], a = s
                    while b != s {
                        r.append(b)
                        guard var l = nx[b], !l.isEmpty else { break }
                        var pick = 0
                        if l.count > 1 {
                            let d = f.pts[Int(b)] - f.pts[Int(a)]
                            var bv = -10.0
                            for (i, c) in l.enumerated() {
                                let q = f.pts[Int(c)] - f.pts[Int(b)],
                                    v = atan2(Double(d.x * q.y - d.y * q.x), Double(d.x * q.x + d.y * q.y))
                                if v > bv {
                                    bv = v
                                    pick = i
                                }
                            }
                        }
                        a = b
                        b = l.remove(at: pick)
                        nx[a] = l
                    }
                    out.append(r)
                }
            }
            return out
        }
        // the largest outline first, holes after it; the same corner is dropped on both sides
        func thinned(_ c: [Int32]) -> [Int32] {
            let n = c.count
            if n < 3 { return c }
            if c[0] > c[n - 1] || (c[0] == c[n - 1] && c[1] > c[n - 2]) { return thinned(c.reversed()).reversed() }
            var keep = [Bool](repeating: false, count: n)
            keep[0] = true
            keep[n - 1] = true
            var st = [(0, n - 1)]
            if c[0] == c[n - 1] {
                var far = 1, m = -1
                for i in 1..<(n - 1) {
                    let d = (f.pts[Int(c[i])] - f.pts[Int(c[0])]).sq
                    if d > m {
                        m = d
                        far = i
                    }
                }
                keep[far] = true
                st = [(0, far), (far, n - 1)]
            }
            while let (i, j) = st.popLast() {
                if j - i < 2 { continue }
                let a = D(f.pts[Int(c[i])]), b = D(f.pts[Int(c[j])])
                var w = 1.5, at = -1
                for k in (i + 1)..<j {
                    let p = D(f.pts[Int(c[k])]), h = len(p - onto(a, b, p).0)
                    if h > w {
                        w = h
                        at = k
                    }
                }
                if at >= 0 {
                    keep[at] = true
                    st.append((i, at))
                    st.append((at, j))
                }
            }
            return c.indices.filter { keep[$0] }.map { c[$0] }
        }
        func straight(_ r: [Int32]) -> [Int32] {
            let n = r.count
            var cut = r.indices.filter { ends[Int(r[$0])] != 4 }
            if cut.isEmpty { cut = [r.indices.min { r[$0] < r[$1] }!] }
            var o: [Int32] = []
            for (q, i) in cut.enumerated() {
                let j = q + 1 < cut.count ? cut[q + 1] : cut[0] + n
                o += thinned((i...j).map { r[$0 % n] }).dropLast()
            }
            return o.count > 2 ? o : r
        }
        // who lies across: known by the small border piece that starts at a corner; along a straightened side it is always the same one
        var across: [SIMD2<Int32>: Int32] = [:]
        for t in 0..<f.count where of[t] >= 0 {
            for k in 0..<3 {
                let n = Int(f.tn[t * 3 + k])
                if n < 0 || of[n] != of[t] { across[SIMD2(f.tv[t * 3 + k], f.tv[t * 3 + (k + 1) % 3])] = n < 0 ? -1 : of[n] }
            }
        }
        for i in parts.indices {
            let r = rings[i].map { r -> ([MM], [Int32]) in
                let q = straight(r)
                var b: [Int32] = [], at = r.firstIndex(of: q[0])!
                for v in q {
                    while r[at] != v { at = (at + 1) % r.count }
                    b.append(across[SIMD2(v, r[(at + 1) % r.count])] ?? -1)
                }
                return (q.map { f.pts[Int($0)] }, b)
            }.sorted { (abs(area2($0.0)), $0.0[0].x, $0.0[0].y) > (abs(area2($1.0)), $1.0[0].x, $1.0[0].y) }
            parts[i].rings = r.map(\.0)
            parts[i].beside = r.map(\.1)
        }
        return Level(f: f, of: of, parts: parts)
    }

    /// 5. the river bank and the water, also where a bridge or a quay lies above them
    func bank() {
        let f = Flat(lo, hi)
        var mine: [Label] = []
        func add(_ r: [[MM]], _ l: Label) {
            mine.append(l)
            f.add(r, area: Int32(mine.count - 1))
        }
        let water = street.parts.filter { $0.label.kind == .open && $0.label.n == -10 }.flatMap(\.rings)
        // bridges: ground that lies between two pieces of water no more than 32 m apart
        let grown = Flat.shrink(water, -16_000), closed = Flat.shrink(grown, 15_990)
        add(closed, Label(kind: .water, level: -1, from: nil, n: -16, rank: 1))
        add(water, Label(kind: .water, level: -1, from: nil, n: -10, rank: 2))
        for p in street.parts where p.label.kind == .open && (p.label.n == -11 || p.label.n == -12) {
            add(p.rings, Label(kind: p.label.n == -12 ? .lawn : .quay, level: -1, from: nil, n: p.label.n, rank: 3))
        }
        for s in streets where s.level < 0 {
            add(
                s.rings,
                Label(
                    kind: s.kind == .walk ? .quay : s.kind, level: -1, from: s.from, n: s.n,
                    rank: s.hand ? 3 : (s.kind == .stairs ? 9 : (s.kind == .road ? 4 : 5))))
        }
        let cover = Int32(mine.count)
        mine.append(Label(kind: .none, from: nil, n: 0, rank: -1))
        for p in street.parts where p.label.kind != .open && p.label.kind != .none { f.add(p.rings, area: cover) }
        f.build()
        if let w = f.fault(minHeight: 0.2) {
            print("river level: \(w)")
            exit(1)
        }
        var best = f.regions.map { r -> Int32 in
            var b: Int32 = -1
            for o in r where o.turn != 0 && o.area != cover {
                if b < 0 || (mine[Int(o.area)].rank, -o.area) > (mine[Int(b)].rank, -b) { b = o.area }
            }
            return b
        }
        for (i, r) in f.regions.enumerated() where best[i] >= 0 && mine[Int(best[i])].n == -16 && !r.contains(where: { $0.area == cover }) {
            best[i] = -1
        }
        let keep = labels
        labels = mine
        var l = level(f, f.region.map { best[Int($0)] })
        labels = keep
        // of the ground between waters only real bridges stay, not rounded corners of the quay
        var out = Set<Int32>()
        for (i, p) in l.parts.enumerated() where p.label.n == -16 {
            if p.area < 60 { out.insert(Int32(i)) } else { log.add("m2 of river under bridges", Int(p.area)) }
        }
        if !out.isEmpty {
            let q = l.of.map { $0 >= 0 && out.contains($0) ? Int32(-1) : ($0 < 0 ? -1 : $0) }
            var labelsOf = l.parts.map(\.label)
            swap(&labels, &labelsOf)
            l = level(f, q)
            swap(&labels, &labelsOf)
        }
        river1 = l
    }
}

import Foundation

func plen(_ p: [P2]) -> Double {
    var s = 0.0
    for i in 1..<max(1, p.count) { s += len(p[i] - p[i - 1]) }
    return s
}
/// fewer corners, never further than `tol` from the line
func thin(_ p: [P2], _ tol: Double) -> [P2] {
    if p.count < 3 { return p }
    let a = p[0], b = p[p.count - 1]
    var m = 0.0, k = 0
    for i in 1..<(p.count - 1) {
        let h = len(p[i] - onto(a, b, p[i]).0)
        if h > m {
            m = h
            k = i
        }
    }
    if m <= tol { return [a, b] }
    return thin(Array(p[0...k]), tol).dropLast() + thin(Array(p[k...]), tol)
}
func along(_ p: [P2], _ d: Double) -> P2 {
    var r = d
    for i in 1..<p.count {
        let l = len(p[i] - p[i - 1])
        if r <= l { return p[i - 1] + (p[i] - p[i - 1]) * (l > 0 ? r / l : 0) }
        r -= l
    }
    return p[p.count - 1]
}
func trimmed(_ p: [P2], _ d: Double) -> [P2] {
    var r = d, i = 1
    while i < p.count {
        let l = len(p[i] - p[i - 1])
        if r < l { return [p[i - 1] + (p[i] - p[i - 1]) * (r / l)] + p[i...] }
        r -= l
        i += 1
    }
    return [p[p.count - 1]]
}

/// The lines that run in the middle of an area. b = -1: the line ends there
final class Medial {
    struct Line { var a: Int, b: Int, p: [P2], live = true }
    var nodes: [P2] = [], rad: [Double] = [], lines: [Line] = []
    let segs = Segs(4000)
    init(_ rings: [[MM]], step: Double, lo: MM, hi: MM) {
        var dense: [[MM]] = []
        for r in rings {
            var o: [MM] = []
            for i in r.indices {
                let a = D(r[i]), b = D(r[(i + 1) % r.count]), l = len(b - a), n = max(1, Int((l / step).rounded(.up)))
                for k in 0..<n { o.append(R(a + (b - a) * (Double(k) / Double(n)))) }
                segs.add(a, b)
            }
            dense.append(o)
        }
        let f = Flat(lo, hi)
        f.add(dense, area: 0)
        f.build()
        let ins = (0..<f.count).map { f.has(Int(f.region[$0]), 0) }
        func nb(_ t: Int, _ k: Int) -> Int {
            let n = Int(f.tn[t * 3 + k])
            return n >= 0 && ins[n] ? n : -1
        }
        func pt(_ t: Int, _ k: Int) -> P2 { D(f.pts[Int(f.tv[t * 3 + k])]) }
        var deg = [Int](repeating: 0, count: f.count), id = [Int](repeating: -1, count: f.count), hub: [Int] = []
        for t in 0..<f.count where ins[t] { for k in 0..<3 where nb(t, k) >= 0 { deg[t] += 1 } }
        func centre(_ t: Int) -> (P2, Double) {
            let a = pt(t, 0), b = pt(t, 1), c = pt(t, 2), ab = b - a, ac = c - a, d = 2 * cross(ab, ac),
                u = P2(ac.y * dot(ab, ab) - ab.y * dot(ac, ac), ab.x * dot(ac, ac) - ac.x * dot(ab, ab)) / d, g = (a + b + c) / 3
            let ok = len(u) < 60_000 && dot(ab, ac) > 0 && dot(a - b, c - b) > 0 && dot(a - c, b - c) > 0
            return ok ? (a + u, len(u)) : (g, segs.nearest(g, 60_000).d)
        }
        for t in 0..<f.count where deg[t] == 3 {
            let (c, r) = centre(t)
            id[t] = nodes.count
            hub.append(t)
            nodes.append(c)
            rad.append(r)
        }
        var seen = [Bool](repeating: false, count: f.count)
        for (i, t) in hub.enumerated() {
            for k in 0..<3 {
                var p = [nodes[i]], u = t, s = k, end = -2
                seen[t] = true
                while end == -2 {
                    p.append((pt(u, s) + pt(u, (s + 1) % 3)) / 2)
                    let v = nb(u, s), from = (0..<3).first { nb(v, $0) == u }!
                    seen[v] = true
                    if id[v] >= 0 {
                        let j = id[v]
                        p.append(nodes[j])
                        end = j
                        if j < i || (j == i && from <= k) { end = -3 }
                        break
                    }
                    if deg[v] == 1 {
                        p.append(pt(v, (from + 2) % 3))
                        end = -1
                        break
                    }
                    s = (0..<3).first { $0 != from && nb(v, $0) >= 0 }!
                    u = v
                }
                if end != -3 { lines.append(Line(a: i, b: end, p: p)) }
            }
        }
        // rings and strips without any fork
        for t in 0..<f.count where ins[t] && !seen[t] && deg[t] > 0 {
            var walk = [t], at: [P2] = [], u = t, from = -1, ring = false
            seen[t] = true
            func go() {
                while let k = (0..<3).first(where: {
                    let v = nb(u, $0)
                    return v >= 0 && v != from && (!seen[v] || (v == t && walk.count > 2))
                }) {
                    let v = nb(u, k)
                    at.append((pt(u, k) + pt(u, (k + 1) % 3)) / 2)
                    if v == t {
                        ring = true
                        return
                    }
                    from = u
                    u = v
                    seen[v] = true
                    walk.append(v)
                }
            }
            go()
            let i = nodes.count
            if ring {
                nodes.append(at[0])
                rad.append(segs.nearest(at[0], 60_000).d)
                lines.append(Line(a: i, b: i, p: at + [at[0]]))
                continue
            }
            let one = at
            at = []
            u = t
            from = walk.count > 1 ? walk[1] : -1
            walk = [t]
            go()
            let all = Array(at.reversed()) + one
            if all.isEmpty { continue }
            let k = all.count / 2
            nodes.append(all[k])
            rad.append(segs.nearest(all[k], 60_000).d)
            if k > 0 { lines.append(Line(a: i, b: -1, p: Array(all[0...k].reversed()))) }
            if k < all.count - 1 { lines.append(Line(a: i, b: -1, p: Array(all[k...]))) }
        }
    }
    /// spurs into corners go, those no longer than `wedge` times the free radius where they start and `stub` more; what is left with
    /// two lines becomes one line
    func prune(stub: Double, thin least: Double, wedge: Double = 1) {
        let N = nodes.count
        var again = true
        func ends() -> [[Int]] {
            var c = Array(repeating: [Int](), count: N)
            for (i, l) in lines.enumerated() where l.live {
                c[l.a].append(i)
                if l.b >= 0 { c[l.b].append(i) }
            }
            return c
        }
        while again {
            again = false
            for i in lines.indices where lines[i].live && lines[i].b < 0 {
                let c = lines[i], l = plen(c.p), r = rad[c.a], w = segs.nearest(along(c.p, min(l, r + 2500)), 30_000).d
                if l < wedge * r + stub || w < least {
                    lines[i].live = false
                    again = true
                }
            }
            var c = ends()
            for v in 0..<N where c[v].count == 2 && c[v][0] != c[v][1] {
                let i = c[v][0], j = c[v][1]
                if !lines[i].live || !lines[j].live { continue }
                let x = lines[i].b == v ? lines[i] : Line(a: lines[i].b, b: lines[i].a, p: lines[i].p.reversed()),
                    y = lines[j].a == v ? lines[j] : Line(a: lines[j].b, b: lines[j].a, p: lines[j].p.reversed())
                var z = Line(a: x.a, b: y.b, p: x.p + y.p.dropFirst())
                if z.a < 0 { z = Line(a: z.b, b: z.a, p: z.p.reversed()) }
                if z.a < 0 { continue }
                lines[i] = z
                lines[j].live = false
                for w in [z.a, z.b] where w >= 0 { c[w] = c[w].map { $0 == j ? i : $0 } }
                c[v] = []
                again = true
            }
            c = ends()
            for v in 0..<N where c[v].count == 1 {
                let i = c[v][0]
                if !lines[i].live || lines[i].b < 0 || lines[i].a == lines[i].b { continue }
                if lines[i].a == v { lines[i] = Line(a: lines[i].b, b: lines[i].a, p: lines[i].p.reversed()) }
                if plen(lines[i].p) + rad[v] < wedge * rad[lines[i].a] + stub {
                    lines[i].live = false
                } else {
                    lines[i].b = -1
                    c[v] = []
                }
                again = true
            }
        }
        lines = lines.filter(\.live)
    }
}

/// The streets as lines with junctions, from the outline of all carriageways.
final class Net {
    struct Node { var p: P2, r: Double, js: Int, edges: [Int] = [] }  // r: free radius; js: corners merged into this junction, 0 an end
    struct Edge {
        var a: Int, b: Int, p: [P2], w: [Double] = [], name = "", votes: [String: Int] = [:], dir = 0, why = "", car = true, over = false,
            twin: [Twin] = []
        var l: Double { plen(p) }
        var wide: Double { mid(w) }
    }
    /// a stretch where the two directions run apart, round an island: from s0 to s1 along the line
    struct Twin { var s0: Double, s1: Double, on: [P2], back: [P2] }
    var nodes: [Node] = [], edges: [Edge] = []
    let med: Medial, log: Log
    private let find = Segs(8000)
    init(_ rings: [[MM]], _ lo: MM, _ hi: MM, _ log: Log) {
        self.log = log
        med = Medial(rings, step: 1000, lo: lo, hi: hi)
        med.prune(stub: 8000, thin: 900)
        merge()
        widths()
    }

    private func merge() {
        let N = med.nodes.count
        var up = Array(0..<N)
        func root(_ i: Int) -> Int {
            var i = i
            while up[i] != i { i = up[i] }
            return i
        }
        // corners whose free circles overlap belong to one junction
        for c in med.lines where c.b >= 0 && c.a != c.b {
            let l = plen(c.p), r = max(med.rad[c.a], med.rad[c.b]), s = min(med.rad[c.a], med.rad[c.b])
            if l < r + 0.35 * s {
                let a = root(c.a), b = root(c.b)
                if a != b { up[max(a, b)] = min(a, b) }
            }
        }
        var group: [Int: [Int]] = [:]
        for v in Set(med.lines.flatMap { [$0.a, $0.b] }).sorted() where v >= 0 { group[root(v), default: []].append(v) }
        var id: [Int: Int] = [:]
        for (r, vs) in group.sorted(by: { $0.key < $1.key }) {
            id[r] = nodes.count
            nodes.append(
                Node(p: vs.reduce(P2(0, 0)) { $0 + med.nodes[$1] } / Double(vs.count), r: vs.map { med.rad[$0] }.max()!, js: vs.count))
        }
        for c in med.lines {
            let a = id[root(c.a)]!
            if c.b >= 0 {
                let b = id[root(c.b)]!
                if a == b && plen(c.p) < 2.6 * nodes[a].r + 4000 { continue }
                edges.append(Edge(a: a, b: b, p: c.p))
            } else {
                nodes.append(Node(p: c.p.last!, r: 0, js: 0))
                edges.append(Edge(a: a, b: nodes.count - 1, p: c.p))
            }
        }
        // the teeth that bays in the kerb leave behind: a running mean over 9 m
        for i in edges.indices {
            let L = edges[i].l
            if L < 3000 { continue }
            let n = max(2, Int(L / 1000))
            var q = (0...n).map { along(edges[i].p, L * Double($0) / Double(n)) }
            for _ in 0..<2 {
                var o = q
                for k in 1..<n {
                    let r = min(4, min(k, n - k))
                    o[k] = q[(k - r)...(k + r)].reduce(P2(0, 0), +) / Double(2 * r + 1)
                }
                q = o
            }
            edges[i].p = q
        }
        link()
        // the best middle of a junction: closest to the straight continuation of all its streets
        for v in nodes.indices where nodes[v].js > 0 {
            var a = 0.05, b = 0.0, c = 0.05, x = 0.0, y = 0.0
            let c0 = nodes[v].p, R = nodes[v].r
            for e in nodes[v].edges {
                for end in 0..<2 where (end == 0 ? edges[e].a : edges[e].b) == v {
                    let q = end == 0 ? edges[e].p : edges[e].p.reversed(), L = plen(q), s0 = along(q, min(R * 1.1, L * 0.4)),
                        s1 = along(q, min(R * 1.1 + 8000, L * 0.6))
                    if len(s1 - s0) < 1500 { continue }
                    let n = inward(unit(s1 - s0)), k = dot(n, s0 - c0)
                    a += n.x * n.x
                    b += n.x * n.y
                    c += n.y * n.y
                    x += n.x * k
                    y += n.y * k
                }
            }
            let det = a * c - b * b
            var d = P2((x * c - y * b) / det, (y * a - x * b) / det)
            if len(d) > R * 0.8 { d = d * (R * 0.8 / len(d)) }
            nodes[v].p = c0 + d
        }
        for i in edges.indices {
            var p = edges[i].p
            let L = plen(p), A = nodes[edges[i].a], B = nodes[edges[i].b]
            p = trimmed(p, min(A.js > 0 ? A.r * 1.1 : 0, L * 0.45))
            p = trimmed(p.reversed(), min(B.js > 0 ? B.r * 1.1 : 0, L * 0.45)).reversed()
            if A.js > 0 { p.insert(A.p, at: 0) }
            if B.js > 0 { p.append(B.p) }
            edges[i].p = p
        }
    }
    func link() {
        for i in nodes.indices { nodes[i].edges = [] }
        for (i, e) in edges.enumerated() {
            nodes[e.a].edges.append(i)
            if e.b != e.a { nodes[e.b].edges.append(i) }
        }
    }
    /// kerb to kerb, square to the line, every metre between two junctions. A piece that lies in junctions only is as wide as the
    /// street it continues, never wider than the free circle there
    func widths() {
        for i in edges.indices { edges[i].w = width(edges[i]) }
        let bare = edges.map { $0.w.isEmpty }
        for _ in 0..<6 {
            let had = edges
            for i in edges.indices where had[i].w.isEmpty {
                let o = [had[i].a, had[i].b].compactMap { v in go(i, v, had).map { had[$0].wide } }
                if !o.isEmpty { edges[i].w = [o.min()!] }
            }
        }
        for i in edges.indices where bare[i] {
            let e = edges[i], c = 2 * max(nodes[e.a].r, nodes[e.b].r),
                w = e.w.isEmpty ? across(along(e.p, e.l / 2), unit(e.p.last! - e.p[0])) : e.wide
            edges[i].w = [c > 2500 ? min(w, c) : w]
            log.add("pieces inside a junction that take the width of the street they continue")
        }
    }
    /// the piece that goes straight on from i at node v, of known width
    private func go(_ i: Int, _ v: Int, _ e: [Edge]) -> Int? {
        func dir(_ k: Int) -> P2 {
            let p = e[k].a == v ? e[k].p : e[k].p.reversed()
            return unit(along(p, 12_000) - p[0])
        }
        let a = dir(i)
        return nodes[v].edges.filter { $0 != i && !e[$0].w.isEmpty && dot(dir($0), a) < -0.7 }.min {
            (dot(dir($0), a), $0) < (dot(dir($1), a), $1)
        }
    }
    func width(_ e: Edge) -> [Double] {
        let L = e.l, ra = nodes[e.a].js > 0 ? nodes[e.a].r * 1.2 : min(1500, L / 3),
            rb = nodes[e.b].js > 0 ? nodes[e.b].r * 1.2 : min(1500, L / 3)
        var s = ra, o: [Double] = []
        while s <= L - rb {
            o.append(across(along(e.p, s), unit(along(e.p, min(L, s + 2500)) - along(e.p, max(0, s - 2500)))))
            s += 1000
        }
        return o
    }
    func across(_ q: P2, _ d: P2) -> Double {
        let n = inward(d)
        return med.segs.ray(q, n, 40_000).d + med.segs.ray(q, n * -1, 40_000).d
    }

    /// nearest street: number, place along it, distance from its middle (above zero: on the right hand from a to b). Wide streets
    /// reach further
    private var widthsAtIndex: [Double] = [], segAt: [(edge: Int, s: Double)] = [], look = Segs(8000)
    func index() {
        // Width is a median. Sorting all the samples for every nearby lamp dominated furnishing.
        widthsAtIndex = edges.map(\.wide)
        look = Segs(8000)
        segAt = []
        for (i, e) in edges.enumerated() {
            var s = 0.0
            for k in 1..<e.p.count {
                look.add(e.p[k - 1], e.p[k], segAt.count)
                segAt.append((i, s))
                s += len(e.p[k] - e.p[k - 1])
            }
        }
    }
    func nearest(_ q: P2, far: Double = 30_000, _ ok: (Int) -> Bool = { _ in true }) -> (edge: Int, s: Double, d: Double)? {
        var best = far, r: (Int, Double, Double)? = nil, rk = -1
        look.near(q - P2(far, far), q + P2(far, far)) { j in
            let g = look.s[j], (i, s0) = segAt[g.id]
            if !ok(i) { return }
            let (c, t) = onto(g.a, g.b, q), h = q - c, m = len(h), score = max(0, m - widthsAtIndex[i] * 0.45) + m * 0.05
            if score < best || (score == best && g.id < rk) {
                best = score
                rk = g.id
                r = (i, s0 + t * len(g.b - g.a), cross(g.b - g.a, h) >= 0 ? m : -m)
            }
        }
        return r.map { (edge: $0.0, s: $0.1, d: $0.2) }
    }

    /// dead ends that look straight at another carriageway across at most `far` of kerb are joined to it
    func joinEnds(_ far: Double) {
        for v in nodes.indices where nodes[v].edges.count == 1 {
            let i = nodes[v].edges[0], e = edges[i], q = e.a == v ? Array(e.p.reversed()) : e.p, L = plen(q)
            if L < 1 { continue }
            let p = q.last!, u = unit(p - along(q, max(0, L - 6000)))
            func on(_ q: P2) -> Bool { within(area, R(q)) }
            var k = -1000.0, out = -1.0, back = -1.0
            while k < 9000 {
                let w = on(p + u * k)
                if out < 0 {
                    if !w && k > 0 { out = k }
                } else if w {
                    back = k
                    break
                } else if k - out > far {
                    break
                }
                k += 100
            }
            if back < 0 { continue }
            index()
            guard let g = nearest(p + u * (back + 300), far: 15_000, { $0 != i }) else { continue }
            let j = g.edge, to: Int
            if g.s < max(2000, nodes[edges[j].a].r) {
                to = edges[j].a
            } else if edges[j].l - g.s < max(2000, nodes[edges[j].b].r) {
                to = edges[j].b
            } else {
                to = split(j, g.s)
            }
            if edges[i].b == v {
                edges[i].p.append(nodes[to].p)
                edges[i].b = to
            } else {
                edges[i].p.insert(nodes[to].p, at: 0)
                edges[i].a = to
            }
            edges[i].over = true
            nodes[v].js = -1
            link()
            log.add("streets joined to the next one across a kerb")
            log.note("join", Log.place(p))
        }
        link()
        index()
    }
    var area: [[MM]] = []
    func split(_ j: Int, _ s: Double) -> Int {
        let e = edges[j], m = nodes.count, n = e.w.count, k = min(n, max(0, Int(Double(n) * s / e.l)))
        nodes.append(Node(p: along(e.p, s), r: e.wide / 2, js: 1))
        var x = e, y = e
        x.b = m
        x.p = trimmed(e.p.reversed(), e.l - s).reversed()
        y.a = m
        y.p = trimmed(e.p, s)
        x.w = Array(e.w.prefix(max(1, k)))
        y.w = Array(e.w.suffix(max(1, n - k)))
        edges[j] = x
        edges.append(y)
        return m
    }

    /// nodes reached from r, forwards or backwards
    func reach(_ r: Int, back: Bool, _ dir: [Int], all: Bool = false) -> [Bool] {
        var seen = [Bool](repeating: false, count: nodes.count), st = [r]
        seen[r] = true
        while let v = st.popLast() {
            for i in nodes[v].edges where all || edges[i].car {
                let e = edges[i], w = e.a == v ? e.b : e.a, need = (e.a == v ? 1 : -1) * (back ? -1 : 1)
                if (dir[i] == 0 || dir[i] == need) && !seen[w] {
                    seen[w] = true
                    st.append(w)
                }
            }
        }
        return seen
    }
}

/// "SAINT GERMAIN (BOULEVARD)" -> "Boulevard Saint-Germain"
func streetName(_ s: String) -> String {
    let up = s.uppercased()
    var kind = "", n = up
    if let i = up.lastIndex(of: "("), up.hasSuffix(")") {
        kind = String(up[up.index(after: i)...].dropLast())
        n = up[..<i].trimmingCharacters(in: .whitespaces)
    }
    var w = (kind + " " + n).replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "'", with: " ").split(separator: " ").map(
        String.init)
    // the files put the little words last: "SEINE DE (RUE)"
    if !kind.isEmpty {
        var tail: [String] = []
        while let l = w.last, w.count > 2, ["DE", "DU", "DES", "LA", "LE", "LES", "L", "D"].contains(l) {
            tail.insert(l, at: 0)
            w.removeLast()
        }
        let k = kind.split(whereSeparator: { " -'".contains($0) }).count
        w.insert(contentsOf: tail, at: min(k, w.count))
    }
    let accents = [
        "PERES": "Pères", "MEDECINE": "Médecine", "ECOLE": "École", "ECOLES": "Écoles", "ANDRE": "André", "GREGOIRE": "Grégoire",
        "EPERON": "Éperon", "ECHAUDE": "Échaudé", "SEVRES": "Sèvres", "MEZIERES": "Mézières", "FEROU": "Férou", "GARANCIERE": "Garancière",
        "CONDE": "Condé", "ODEON": "Odéon", "CREBILLON": "Crébillon", "REGNARD": "Regnard", "BENOIT": "Benoît", "GUENEGAUD": "Guénégaud",
        "MICHELET": "Michelet", "CHATEAU": "Château", "JEROME": "Jérôme", "HELENE": "Hélène", "SEVERIN": "Séverin", "ACADEMIE": "Académie",
        "VERNEUIL": "Verneuil", "REGARD": "Regard", "BUCHERIE": "Bûcherie", "CLEMENT": "Clément", "LEOPOLD": "Léopold", "SEDAR": "Sédar",
        "THEATRE": "Théâtre", "MEGISSERIE": "Mégisserie", "FRANCOIS": "François", "GIT": "Gît", "COEUR": "Cœur", "GERARD": "Gérard",
        "DESIRE": "Désiré", "RENE": "René", "DELAVIGNE": "Delavigne", "PRES": "Prés", "ALLEE": "Allée", "EVEQUE": "Évêque",
        "HOTEL": "Hôtel", "POIREE": "Poirée", "HONORE": "Honoré", "SEGUIER": "Séguier", "UNIVERSITE": "Université", "MEDICIS": "Médicis",
        "QUEBEC": "Québec", "COMEDIE": "Comédie", "SEBASTIEN": "Sébastien", "DEBRE": "Debré", "PAINLEVE": "Painlevé", "PIERNE": "Pierné",
        "COETLOGON": "Coëtlogon", "PRE": "Pré", "ORFEVRES": "Orfèvres"
    ]
    var o: [String] = []
    for (i, x) in w.enumerated() {
        if ["DE", "DU", "DES", "LA", "LE", "LES", "ET", "AU", "AUX"].contains(x) && i > 0 {
            o.append(x.lowercased())
        } else if (x == "L" || x == "D") && i > 0 {
            o.append(x.lowercased() + "'")
        } else {
            o.append(accents[x] ?? x.prefix(1) + x.dropFirst().lowercased())
        }
    }
    var r = ""
    for (i, x) in o.enumerated() {
        if i > 0 && !r.hasSuffix("'") {
            let last = o[i - 1]
            r += last == "Saint" || last == "Sainte" || last == "Saints" ? "-" : " "
        }
        r += x
    }
    for (a, b) in [
        ("Saint-Germain des Prés", "Saint-Germain-des-Prés"), ("Saint-André des Arts", "Saint-André-des-Arts"),
        ("Pape Carpantier", "Pape-Carpantier"), ("Beaux Arts", "Beaux-Arts"), ("Monsieur le Prince", "Monsieur-le-Prince"),
        ("Cherche Midi", "Cherche-Midi"), ("Vieux Colombier", "Vieux-Colombier"), ("Quatre Vents", "Quatre-Vents"),
        ("Bourbon le Château", "Bourbon-le-Château"), ("Gît le Cœur", "Gît-le-Cœur"), ("Germain l'Auxerrois", "Germain-l'Auxerrois")
    ] { r = r.replacingOccurrences(of: a, with: b) }
    return r
}

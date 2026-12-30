import Foundation

/// Paths for people: middle lines of pavements and squares, crossings, stairs, passages through houses into the yards, and the last
/// steps to every door.
final class Walks {
    struct Seg { var a: Int, b: Int, wide: Double, group: Int }
    var p: [P2] = [], level: [Int] = [], segs: [Seg] = [], links: [(a: Int, b: Int, wide: Double, flags: Int)] = [], up: [Int] = []
    private var cuts: [Int: [(Double, Int)]] = [:]
    var look: [Int: Segs] = [:]
    func node(_ q: P2, _ l: Int) -> Int {
        p.append(q)
        level.append(l)
        up.append(p.count - 1)
        return p.count - 1
    }
    func root(_ i: Int) -> Int {
        var i = i
        while up[i] != i {
            up[i] = up[up[i]]
            i = up[i]
        }
        return i
    }
    func join(_ a: Int, _ b: Int) {
        let x = root(a), y = root(b)
        if x != y { up[max(x, y)] = min(x, y) }
    }
    func seg(_ a: Int, _ b: Int, _ w: Double, _ g: Int) {
        segs.append(Seg(a: a, b: b, wide: w, group: g))
        if look[g] == nil { look[g] = Segs(6000) }
        look[g]!.add(p[a], p[b], segs.count - 1)
        join(a, b)
    }
    func link(_ a: Int, _ b: Int, _ w: Double, _ f: Int) {
        if a == b { return }
        links.append((a, b, w, f))
        join(a, b)
    }
    var on: (MM, Int) -> Bool = { _, _ in false }  // is the ground at a place of this group?
    /// can one walk straight from a to b without leaving the ground of the group? The first 30 cm do not count
    func clear(_ a: P2, _ b: P2, _ g: Int) -> Bool {
        let l = len(b - a), n = max(1, Int(l / 250))
        for k in 1...n {
            let d = l * Double(k) / Double(n)
            if d > 300 && !on(R(a + (b - a) * (d / l)), g) { return false }
        }
        return true
    }
    func sees(_ q: P2, _ g: Int) -> Bool {
        guard let l = look[g] else { return false }
        return l.nearest(q, 60_000) { self.clear(q, nearestOn(l.s[$0].a, l.s[$0].b, q).0, g) }.i >= 0
    }
    /// a place on the nearest path of a group that can be seen from here; the path is cut there
    func onto(_ q: P2, _ g: Int) -> Int? {
        guard let l = look[g] else { return nil }
        var n = l.nearest(q, 60_000) { self.clear(q, nearestOn(l.s[$0].a, l.s[$0].b, q).0, g) }
        if n.i < 0 { n = l.nearest(q, 200_000) }
        if n.i < 0 { return nil }
        let s = l.s[n.i].id, t = nearestOn(p[segs[s].a], p[segs[s].b], q), L = len(p[segs[s].b] - p[segs[s].a])
        if t.1 * L < 500 { return segs[s].a }
        if (1 - t.1) * L < 500 { return segs[s].b }
        if let c = cuts[s]?.first(where: { abs($0.0 - t.1) * L < 300 }) { return c.1 }
        let m = node(t.0, level[segs[s].a])
        join(m, segs[s].a)
        cuts[s, default: []].append((t.1, m))
        return m
    }
    var yards = Int.max  // groups from this number on lie inside blocks
    /// every path, cut where something joins it; inside blocks only those that lead somewhere
    var all: [(a: Int, b: Int, wide: Double, flags: Int)] {
        var o: [(a: Int, b: Int, wide: Double, flags: Int)] = []
        for (i, s) in segs.enumerated() {
            let f = s.group >= yards ? PlanPath.yard : 0
            var l = s.a
            for c in (cuts[i] ?? []).sorted(by: { ($0.0, $0.1) < ($1.0, $1.1) }) {
                o.append((l, c.1, s.wide, f))
                l = c.1
            }
            o.append((l, s.b, s.wide, f))
        }
        let n = o.count
        o += links
        var deg = [Int](repeating: 0, count: p.count), at: [[Int]] = Array(repeating: [], count: p.count),
            live = [Bool](repeating: true, count: o.count)
        for (i, e) in o.enumerated() {
            deg[e.a] += 1
            deg[e.b] += 1
            at[e.a].append(i)
            at[e.b].append(i)
        }
        for v in p.indices {
            var v = v
            while deg[v] == 1, let i = at[v].first(where: { live[$0] }), i < n, o[i].flags == PlanPath.yard {
                live[i] = false
                deg[v] = 0
                v = o[i].a == v ? o[i].b : o[i].a
                deg[v] -= 1
            }
        }
        return o.indices.filter { live[$0] }.map { o[$0] }
    }
}
private func nearestOn(_ a: P2, _ b: P2, _ q: P2) -> (P2, Double) { onto(a, b, q) }
extension Ground {
    /// ground that belongs to the street and is safe to walk on
    var dry: Bool { [.walk, .mixed, .isle, .square, .stairs, .quay].contains(self) }
    var inner: Bool { [.yard, .lawn, .sand, .hedge, .flowerBed, .sport, .cemetery, .gardenSteps, .water].contains(self) }
}

extension Town {
    func walkers() {
        let W = Walks()
        var note: [String] = []
        // connected dry ground: groups 0, 1, 2 ... on the street, then on the river bank
        struct Dry { var of: [Int], area: [Double], base: Int }
        func dry(_ L: Level, _ ok: (Ground) -> Bool, _ base: Int, _ lv: Int) -> Dry {
            let f = L.f
            var of = [Int](repeating: -1, count: f.count), ar: [Double] = []
            for s in 0..<f.count where of[s] < 0 && L.of[s] >= 0 && ok(L.parts[Int(L.of[s])].label.kind) {
                let id = base + ar.count
                var st = [s], a = 0.0
                of[s] = id
                while let t = st.popLast() {
                    a += Double(f.size2(t)) / 2e6
                    for k in 0..<3 {
                        let n = Int(f.tn[t * 3 + k])
                        if n >= 0 && of[n] < 0 && L.of[n] >= 0 && ok(L.parts[Int(L.of[n])].label.kind)
                            && len(D(f.pts[Int(f.tv[t * 3 + k])]) - D(f.pts[Int(f.tv[t * 3 + (k + 1) % 3])])) > 20
                        {
                            of[n] = id
                            st.append(n)
                        }
                    }
                }
                ar.append(a)
            }
            // the lines in the middle
            let keep = labels
            labels = [Label(kind: .walk, from: nil, n: 0, rank: 0)]
            let rings = level(f, of.map { $0 >= 0 ? 0 : -1 }).parts.flatMap(\.rings).filter {
                area2($0) > 0 || Double(-area2($0)) / 2e6 > 0.6
            }
            labels = keep
            let m = Medial(rings, step: 700, lo: lo, hi: hi)
            m.prune(stub: 1500, thin: 0, wedge: 1.6)
            var id = [Int](repeating: -1, count: m.nodes.count), at = Finder(f)
            func group(_ q: P2) -> Int {
                for d in [P2(0, 0), P2(60, 0), P2(-60, 0), P2(0, 60), P2(0, -60), P2(200, 0), P2(-200, 0), P2(0, 200), P2(0, -200)] {
                    if let t = at.at(R(q + d)), of[t] >= 0 { return of[t] }
                }
                return -1
            }
            func seat(_ q: P2) -> P2 {
                for d in [0.0, 100, 200, 300] {
                    for u in [P2(1, 0), P2(-1, 0), P2(0, 1), P2(0, -1)] { if let t = at.at(R(q + u * d)), of[t] >= 0 { return q + u * d } }
                }
                return q
            }  // in strips narrower than the raster a corner may lie beside the ground
            func nd(_ v: Int) -> Int {
                if id[v] < 0 { id[v] = W.node(seat(m.nodes[v]), lv) }
                return id[v]
            }
            // Inside the Luxembourg, use the surveyed alleys instead of cutting
            // across the parterre, basin and retaining walls on the medial axis.
            let park = gardens.flatMap { _ in at.at(MM(1359000, 976000)) }.map { of[$0] }
            for l in m.lines {
                let g = group(l.p[l.p.count / 2])
                if g < 0 || g == park { continue }
                let q = thin(l.p, 120)
                var a = nd(l.a)
                for k in 1..<q.count {
                    let b = k == q.count - 1 && l.b >= 0 ? nd(l.b) : W.node(seat(q[k]), lv)
                    var w = 1e9
                    for x in stride(from: 0.0, through: 1, by: 0.25) {
                        w = min(w, 2 * m.segs.nearest(q[k - 1] + (q[k] - q[k - 1]) * x, 30_000).d)
                    }
                    W.seg(a, b, w, g)
                    a = b
                }
            }
            // small islands without a line of their own
            var one = ar.indices.map { W.look[base + $0] == nil }
            for t in 0..<f.count where of[t] >= 0 && one[of[t] - base] {
                let g = of[t] - base
                one[g] = false
                let ring = L.parts[Int(L.of[t])].rings[0], c = D(inner(ring))
                var e = P2(20, 0)
                for k in stride(from: 300.0, to: 20, by: -40) {
                    if let u = [P2(k, 0), P2(0, k), P2(-k, 0), P2(0, -k)].first(where: { u in
                        (1...4).allSatisfy { at.at(R(c + u * (Double($0) / 4))).map { of[$0] == base + g } ?? false }
                    }) {
                        e = u
                        break
                    }
                }
                W.seg(W.node(c, lv), W.node(c + e, lv), 600, base + g)
            }
            at = Finder(f)
            return Dry(of: of, area: ar, base: base)
        }
        let S = street!, up = dry(S, { $0.dry }, 0, 0), low = dry(river1, { $0.dry || $0 == .lawn }, up.area.count, -1),
            yards = dry(S, { $0.inner && $0 != .water && $0 != .hedge && $0 != .flowerBed }, up.area.count + low.area.count, 0), f = S.f
        W.yards = yards.base
        W.on = { [unowned self] p, g in
            g >= low.base && g < yards.base
                ? riverFind.at(p).map { low.of[$0] == g } ?? false : streetFind.at(p).map { up.of[$0] == g || yards.of[$0] == g } ?? false
        }
        log.add("separate pieces of pavement and square", up.area.count)
        log.add("of them larger than 5 m2", up.area.filter { $0 > 5 }.count)

        // marked crossings: the stretches of kerb they touch, longer than 0.7 m
        let lit = src[.signal].filter { $0.text("lib_lumi_1").hasPrefix("Caisson") }.map { D($0.at) }
        var touch: [Int: [(MM, MM, Int)]] = [:]
        for t in 0..<f.count {
            let p = Int(S.of[t])
            if p < 0 || S.parts[p].label.kind != .cross { continue }
            for k in 0..<3 {
                let n = Int(f.tn[t * 3 + k])
                if n >= 0 && up.of[n] >= 0 {
                    touch[S.parts[p].label.n, default: []].append(
                        (f.pts[Int(f.tv[t * 3 + k])], f.pts[Int(f.tv[t * 3 + (k + 1) % 3])], up.of[n]))
                }
            }
        }
        var poor = 0
        for (_, all) in touch.sorted(by: { $0.key < $1.key }) {
            var s = all, runs: [(Double, P2, Int)] = []
            while let e = s.popLast() {
                var r = [e], grew = true
                while grew {
                    grew = false
                    for (k, q) in s.enumerated() where q.2 == e.2 && r.contains(where: { $0.0 == q.1 || $0.1 == q.0 }) {
                        r.append(q)
                        s.remove(at: k)
                        grew = true
                        break
                    }
                }
                let l = r.reduce(0) { $0 + len(D($1.0) - D($1.1)) }
                if l > 700 { runs.append((l, r.reduce(P2(0, 0)) { $0 + (D($1.0) + D($1.1)) / 2 * len(D($1.0) - D($1.1)) } / l, e.2)) }
            }
            if runs.count < 2 {
                poor += 1
                continue
            }
            runs.sort { ($0.1.x, $0.1.y) < ($1.1.x, $1.1.y) }
            let mid = runs.reduce(P2(0, 0)) { $0 + $1.1 } / Double(runs.count),
                fl = PlanPath.crossing | (lit.contains { len($0 - mid) < 14_000 } ? PlanPath.lights : 0)
            let ends = runs.compactMap { r -> Int? in
                let e = W.node(r.1, 0)
                return W.tie(e, r.2, 1200, 0) ? e : nil
            }
            let wide = min(6000, runs.map(\.0).min()!)
            if ends.count == 2 {
                W.link(ends[0], ends[1], wide, fl)
            } else {
                let h = W.node(mid, 0)
                for e in ends { W.link(e, h, wide, fl) }
            }
        }
        log.add("crossings that join two pavements", touch.count - poor)
        log.add("crossings that touch fewer than two pavements", poor + src[.cross].count - touch.count)

        // from the river bank up to the street: stairs, and ramps where both have the same height
        let edgeUp = Segs(4000)
        for t in 0..<f.count where up.of[t] >= 0 {
            for k in 0..<3 {
                let n = Int(f.tn[t * 3 + k])
                if n < 0 || up.of[n] < 0 { edgeUp.add(D(f.pts[Int(f.tv[t * 3 + k])]), D(f.pts[Int(f.tv[t * 3 + (k + 1) % 3])]), up.of[t]) }
            }
        }
        for (i, q) in river1.parts.enumerated() where q.label.kind.dry {
            var best: (Double, P2, Int, P2)? = nil
            for (r, ring) in q.rings.enumerated() {
                for j in ring.indices {
                    let c = (j + 1) % ring.count, u = D(ring[j]), v = D(ring[c]), l = len(v - u), n = max(1, Int(l / 500))
                    for m in 0...n {
                        let k = Double(m) / Double(n), p = u + (v - u) * k, g = edgeUp.nearest(p, 1500)
                        if g.i < 0 { continue }
                        let s = edgeUp.s[g.i], w = len(s.b - s.a), t = onto(s.a, s.b, p).1,
                            e = s.a + (s.b - s.a) * (w < 1900 ? 0.5 : min(max(t, 900 / w), 1 - 900 / w)), x = onto(u, v, e),
                            h = Double(riverHeights[i][r][j]) * (1 - x.1) + Double(riverHeights[i][r][c]) * x.1,
                            d = abs(h - height(at: R(e))) + len(x.0 - e) / 3 + (w < 1000 ? 30 : 0)
                        if best == nil || d < best!.0 { best = (d, x.0, s.id, e) }
                    }
                }
            }
            guard let b = best, q.label.kind == .stairs || b.0 < 45, let t = riverFind.at(inner(q.rings[0])), low.of[t] >= 0 else {
                continue
            }
            let x = W.node(b.1, -1), y = W.node(b.3, 0)
            guard W.tie(x, low.of[t], 1500, 0), W.tie(y, b.2, 1500, 0) else { continue }
            W.link(x, y, 1500, q.label.kind == .stairs ? PlanPath.stairs : 0)
            openings.append((b.3, 1500))
            log.add(q.label.kind == .stairs ? "stairs between street and river bank" : "ramps between street and river bank")
        }

        // pieces that no crossing reaches: straight over the roadway at the narrowest place
        let edges = Segs(4000)
        var rim: [Int: [P2]] = [:]
        for (L, d) in [(S, up), (river1!, low)] {
            let f = L.f
            for t in 0..<f.count where d.of[t] >= 0 {
                for k in 0..<3 {
                    let n = Int(f.tn[t * 3 + k])
                    if n >= 0 && d.of[n] >= 0 { continue }
                    let a = D(f.pts[Int(f.tv[t * 3 + k])]), b = D(f.pts[Int(f.tv[t * 3 + (k + 1) % 3])])
                    edges.add(a, b, d.of[t])
                    let m = max(1, Int(len(b - a) / 1500))
                    for q in 0..<m { rim[d.of[t], default: []].append(a + (b - a) * (Double(q) / Double(m))) }
                }
            }
        }
        func rootOf(_ g: Int) -> Int { W.root(W.segs[W.look[g]!.s[0].id].a) }
        let groups = rim.keys.sorted().filter { W.look[$0] != nil }
        func side(_ g: Int) -> Bool { g < low.base }
        /// can people go straight from a to b, over the roadway if need be, but not through walls, water or solid ground?
        func bare(_ a: P2, _ b: P2, _ low: Bool) -> Bool {
            let l = len(b - a), n = max(1, Int(l / 250))
            if l < 60 { return true }
            for k in 0..<n {
                let q = R(a + (b - a) * ((Double(k) + 0.5) / Double(n)))
                let g: Ground?
                if low {
                    g = riverFind.at(q).flatMap { river1.of[$0] >= 0 ? river1.parts[Int(river1.of[$0])].label.kind : nil }
                } else {
                    g = self.ground(at: q).flatMap { $0.level == 0 ? $0.kind : nil }
                }
                guard let x = g, x.driven || x.dry || (low && x == .lawn) else { return false }
            }
            return true
        }
        var tries = 0, again = true
        while again || tries == 0 {
            if !again { tries = 1 }
            again = false
            var size: [Int: Double] = [:]
            for g in groups { size[rootOf(g), default: 0] += side(g) ? up.area[g] : low.area[g - low.base] }
            let main = size.max { ($0.value, -$0.key) < ($1.value, -$1.key) }!.key
            var cand: [(d: Double, a: P2, g: Int, b: P2, h: Int)] = []
            var best: [Int: (d: Double, a: P2, g: Int, b: P2, h: Int)] = [:]
            for g in groups where rootOf(g) != main {
                let r = rootOf(g)
                for q in rim[g]! {
                    let n = edges.nearest(q, min(best[r]?.d ?? 32_000, 32_000)) {
                        side(edges.s[$0].id) == side(g) && W.look[edges.s[$0].id] != nil && rootOf(edges.s[$0].id) != r
                    }
                    if n.i >= 0 && n.d < (best[r]?.d ?? 1e9) {
                        let b = onto(edges.s[n.i].a, edges.s[n.i].b, q).0, h = edges.s[n.i].id
                        if !bare(q, b, !side(g)) { continue }
                        if tries == 0 && !(W.sees(q, g) && W.sees(b, h)) { continue }
                        if tries == 1 && (side(g) ? up.area[g] : 99) < 1 { continue }
                        best[r] = (n.d, q, g, b, h)
                    }
                }
            }
            cand = best.sorted { $0.key < $1.key }.map(\.value).sorted { ($0.d, $0.g) < ($1.d, $1.g) }
            for c in cand where rootOf(c.g) != rootOf(c.h) {
                let u = W.node(c.a, side(c.g) ? 0 : -1), v = W.node(c.b, side(c.h) ? 0 : -1)
                guard W.tie(u, c.g, 1200, 0), W.tie(v, c.h, 1200, 0) else { continue }
                W.link(u, v, 1500, c.d > 60 ? PlanPath.unmarked : 0)
                again = true
                if c.d > 60 {
                    log.add("places to cross without a marked crossing")
                    log.add("metres of them", Int(c.d / 1000))
                }
            }
        }

        // yards: through a gate in the wall, through the gateway of a house, or through the house with the shortest way
        struct Wall {
            var a: P2, b: P2, beyond: Int
            var out: P2 {
                let u = unit(b - a)
                return P2(u.y, -u.x)
            }
        }
        var walls: [Int: [Wall]] = [:], open = Set<Int>(), no: [Int: Int] = [:]
        for (i, b) in built.enumerated() { no[b.part] = i }
        if let gardens { open = gardens.connect(self, W, yards.of, up.of) }
        for (i, q) in S.parts.enumerated() where q.label.kind.inner && yards.of[q.first] >= 0 {
            let g = yards.of[q.first]
            for (r, ring) in q.rings.enumerated() {
                for j in ring.indices {
                    let o = Int(q.beside[r][j])
                    if o >= 0 && !S.parts[o].label.kind.inner {
                        walls[g, default: []].append(Wall(a: D(ring[j]), b: D(ring[(j + 1) % ring.count]), beyond: o))
                    }
                }
            }
            _ = i
        }
        let all = (0..<yards.area.count).map { yards.base + $0 }
        var round: [[Int]] = Array(repeating: [], count: built.count), borders: [Int: [Int]] = [:]
        func house(_ w: Wall) -> Int { S.parts[w.beyond].label.kind == .house ? no[w.beyond]! : -1 }
        for g in all {
            for w in walls[g] ?? [] {
                let h = house(w)
                if h >= 0 && !round[h].contains(g) {
                    round[h].append(g)
                    borders[g, default: []].append(h)
                }
            }
        }
        /// from a place outside through a gate in a wall to q in yard g
        func into(_ from: Int, _ q: P2, _ g: Int, _ w: Double, _ f: Int) -> Bool {
            let v = W.node(q, 0)
            guard W.tie(v, g, 1000, PlanPath.yard) else { return false }
            W.link(from, v, w, PlanPath.gate | PlanPath.yard | f)
            return true
        }
        /// from stop `from`, outside house h at wall place p with o outwards, through this one house to q beyond its wall place e
        /// (away: outwards there), on ground g
        func through(
            _ h: Int, _ from: Int, _ p: P2, _ o: P2, _ e: P2, _ away: P2, _ g: Int, _ w: Double, _ f: Int, _ lane: Int = PlanPath.yard
        ) -> Bool {
            guard let q = built[h].way(p - o * 250, e - away * 250) else { return false }
            let v = W.node(e + away * 300, 0)
            guard W.tie(v, g, 1000, lane) else { return false }
            W.chain(from, [W.p[from]] + q + [W.p[v]], v, w, PlanPath.gate | lane | f)
            return true
        }
        /// where house h meets ground g of the yards, the place nearest to p: on the wall, and outwards from there
        func meet(_ h: Int, _ g: Int, _ p: P2) -> (P2, P2) {
            var best = 1e18, q = (p, P2(0, 1))
            for w in walls[g]! where house(w) == h {
                let l = len(w.b - w.a)
                var k = 0.5
                if l >= 500 { k = min(max(onto(w.a, w.b, p).1, 250 / l), 1 - 250 / l) }
                let o = w.a + (w.b - w.a) * k, d = len(o - p) + (l < 700 ? 20_000 : 0)
                if d < best {
                    best = d
                    q = (o, w.out * -1)
                }
            }
            return q
        }
        for g in all where !open.contains(g) {
            var best: (w: Double, at: P2, o: P2)? = nil
            for s in walls[g] ?? [] where S.parts[s.beyond].label.kind.dry {
                let l = len(s.b - s.a)
                var w = min(l, 20_000), at = (s.a + s.b) / 2
                if let k = wallGates.min(by: { len($0 - at) < len($1 - at) }), len(onto(s.a, s.b, k).0 - k) < 2500 {
                    w += 100_000
                    at = onto(s.a, s.b, k).0
                }
                if l > 900 && (best == nil || w > best!.w) { best = (w, at, s.out) }
            }
            if let b = best, let t = streetFind.at(R(b.at + b.o * 250)), up.of[t] >= 0 {
                let o = W.node(b.at + b.o * 250, 0), real = b.w > 99_000
                guard W.tie(o, up.of[t], 1200, 0), into(o, b.at - b.o * 250, g, 1500, real ? 0 : PlanPath.thought) else { continue }
                open.insert(g)
                openings.append((b.at, real ? 2800 : 1500))
                log.add(
                    real ? "yards and gardens behind a gate from the sources" : "yards and gardens with a gate of our own in their wall")
            }
        }
        doorStop = built.map { _ in -1 }
        func last(_ q: P2) -> Int? {
            guard let t = streetFind.at(R(q)) else { return nil }
            let g = up.of[t] >= 0 ? up.of[t] : yards.of[t]
            guard g >= 0 else { return nil }
            let v = W.node(q, 0)
            return W.tie(v, g, 1000, PlanPath.door | (up.of[t] >= 0 ? 0 : PlanPath.yard)) ? v : nil
        }
        func enter(_ h: Int) -> Int? {
            if doorStop[h] >= 0 { return doorStop[h] }
            guard let d = built[h].door else { return nil }
            let (p, o) = built[h].place(d)
            if let v = last(p + o * 350) {
                doorStop[h] = v
                return v
            }
            return nil
        }
        // a gateway leads into the yard behind its own house: the one straight ahead, or else the nearest the house touches
        for (h, b) in built.enumerated() {
            for s in b.more.spots where s.kind == .gate {
                let (p, o) = b.place(s)
                var t = 500.0, hit: (P2, P2, Int)? = nil
                while t < 60_000 {
                    guard let i = streetFind.at(R(p - o * t)), S.of[i] >= 0 else { break }
                    if yards.of[i] >= 0 {
                        hit = (p - o * (t - 125), o * -1, yards.of[i])
                        break
                    }
                    if Int(S.of[i]) != b.part { break }
                    t += 250
                }
                if hit == nil || open.contains(hit!.2) {
                    let near = round[h].filter { !open.contains($0) }.map { g -> (P2, P2, Int) in
                        let m = meet(h, g, p)
                        return (m.0, m.1, g)
                    }.min { (len($0.0 - p), $0.2) < (len($1.0 - p), $1.2) }
                    hit = near
                }
                if let k = hit, !open.contains(k.2), let v = last(p + o * 350) {
                    if doorStop[h] < 0 { doorStop[h] = v }
                    if through(h, v, p, o, k.0, k.1, k.2, Double(s.wide * 10), 0) {
                        open.insert(k.2)
                        log.add("yards reached through a gateway")
                    }
                }
            }
        }
        func front(_ h: Int) -> Bool {
            guard let d = built[h].door else { return false }
            let (p, o) = built[h].place(d)
            return streetFind.at(R(p + o * 350)).map { up.of[$0] >= 0 } ?? false
        }
        /// yard g is opened from its nearest neighbour: a house that touches it and the street, or it and a yard one can reach
        /// already. Always through one house only
        func openUp() {
            again = true
            var pass = 0
            while again {
                again = false
                pass += 1
                for g in all where !open.contains(g) {
                    var best: [(l: Double, h: Int, e: P2, away: P2)] = []
                    for h in borders[g] ?? [] where front(h) {
                        let p = built[h].place(built[h].door!).0, m = meet(h, g, p)
                        best.append((len(p - m.0), h, m.0, m.1))
                    }
                    for b in best.sorted(by: { ($0.l, $0.h) < ($1.l, $1.h) }).prefix(4) {
                        if let e = enter(b.h) {
                            let (p, o) = built[b.h].place(built[b.h].door!)
                            if through(b.h, e, p, o, b.e, b.away, g, 1200, PlanPath.thought) {
                                open.insert(g)
                                log.add("yards reached through the house in front")
                                again = true
                                break
                            }
                        }
                    }
                    if open.contains(g) || pass < 2 { continue }
                    var near: [(l: Double, h: Int, k: Int, a: (P2, P2), b: (P2, P2))] = []
                    for h in borders[g] ?? [] {
                        for k in round[h] where k != g && open.contains(k) {
                            let m0 = meet(h, k, meet(h, g, middle(built[h].rings[0])).0), m1 = meet(h, g, m0.0)
                            near.append((len(m0.0 - m1.0), h, k, m0, m1))
                        }
                    }
                    for b in near.sorted(by: { ($0.l, $0.h, $0.k) < ($1.l, $1.h, $1.k) }).prefix(4) {
                        let v = W.node(b.a.0 + b.a.1 * 300, 0)
                        if W.tie(v, b.k, 1000, PlanPath.yard), through(b.h, v, b.a.0, b.a.1, b.b.0, b.b.1, g, 1000, PlanPath.thought) {
                            open.insert(g)
                            log.add("yards reached from the yard next door, through the house between them")
                            again = true
                            break
                        }
                    }
                }
                if pass == 1 { again = true }
            }
        }
        openUp()
        /// a stop inside house h at the wall it shares with n, and the stops on the way there from place a in h
        func toWall(_ h: Int, _ n: Int, _ from: Int, _ a: P2) -> Int? {
            guard let (m, i) = built[h].shared(n), let q = built[h].way(a, m + i * 250) else { return nil }
            let v = W.node(m, 0)
            W.chain(from, [W.p[from]] + q + [m], v, 1000, PlanPath.gate | PlanPath.yard | PlanPath.thought)
            return v
        }
        // what is still shut in has houses round it that touch neither the street nor another yard: on through the house behind, from
        // wall to wall
        for g in all where !open.contains(g) {
            if open.contains(g) { continue }
            var from: [Int: Int] = [:], line = (borders[g] ?? []).sorted(), found: Int? = nil
            for h in line { from[h] = -1 }
            var i = 0
            while i < line.count, found == nil {
                let h = line[i]
                i += 1
                for n in Set(built[h].party.flatMap { $0 }).sorted() where n >= 0 && from[n] == nil && built[h].shared(n) != nil {
                    from[n] = h
                    line.append(n)
                    if front(n) || round[n].contains(where: { open.contains($0) }) {
                        found = n
                        break
                    }
                }
                if line.count > 400 { break }
            }
            guard var h = found else { continue }
            var at = -1, p = P2(0, 0)
            if front(h), let e = enter(h) {
                let (q, o) = built[h].place(built[h].door!)
                at = e
                p = q - o * 250
            } else if let k = round[h].first(where: { open.contains($0) }) {
                let m = meet(h, k, middle(built[h].rings[0]))
                let v = W.node(m.0 + m.1 * 300, 0)
                if W.tie(v, k, 1000, PlanPath.yard) {
                    at = v
                    p = m.0 - m.1 * 250
                }
            }
            if at < 0 { continue }
            var n = 1, ok = true
            while let k = from[h], k >= 0 {
                guard let v = toWall(h, k, at, p), let w = built[k].shared(h) else {
                    ok = false
                    break
                }
                at = v
                p = w.0 + w.1 * 250
                h = k
                n += 1
            }
            if !ok { continue }
            let m = meet(h, g, p)
            guard let q = built[h].way(p, m.0 - m.1 * 250) else { continue }
            let v = W.node(m.0 + m.1 * 300, 0)
            if !W.tie(v, g, 1000, PlanPath.yard) { continue }
            W.chain(at, [W.p[at]] + q + [W.p[v]], v, 1000, PlanPath.gate | PlanPath.yard | PlanPath.thought)
            open.insert(g)
            log.add("yards shut in by houses without a way of their own, reached through \(n) houses from wall to wall")
            log.note("shut in", "yard at \(Log.place(m.0)), through \(n) houses")
            openUp()
        }
        // doors and gates onto ground nobody knows are walled up
        for h in built.indices {
            let b = built[h], n = b.more.spots.count
            built[h].more.spots = b.more.spots.filter { s in
                if s.kind == .shop { return true }
                let (p, o) = b.place(s)
                return [up.of, yards.of].contains { of in streetFind.at(R(p + o * 350)).map { of[$0] >= 0 } ?? false }
            }
            if built[h].more.spots.count < n {
                log.add("doors and gates onto ground beyond the district, left out", n - built[h].more.spots.count)
                if let d = built[h].door, !built[h].more.spots.contains(d) {
                    built[h].door = built[h].more.spots.first { $0.kind != .shop }
                }
            }
        }
        for h in built.indices { _ = enter(h) }
        var had = Set<MM>()
        for (i, l) in W.level.enumerated() where l == 0 { had.insert(R(W.p[i])) }
        for b in built {
            for s in b.more.spots where s.kind != .shop {
                let (p, o) = b.place(s)
                if !had.contains(R(p + o * 350)) { _ = last(p + o * 350) }
            }
        }
        // houses without a door of their own: through a neighbour that has one
        again = true
        while again {
            again = false
            for h in built.indices where doorStop[h] < 0 {
                for n in built[h].party.flatMap({ $0 }) where n >= 0 && doorStop[n] >= 0 {
                    doorStop[h] = doorStop[n]
                    if built[h].why == "" { built[h].why = "its wall looks at ground beyond the district: entered through a neighbour" }
                    again = true
                    break
                }
            }
        }
        // a door that still leads nowhere: through the wall to the house beside it
        for h in built.indices where doorStop[h] >= 0 {
            for n in Set(built[h].party.flatMap { $0 }).sorted()
            where n >= 0 && doorStop[n] >= 0 && W.root(doorStop[n]) != W.root(doorStop[h]) {
                guard let a = built[h].door, let b = built[n].door else { continue }
                let (p, o) = built[h].place(a), (q, u) = built[n].place(b)
                if let v = toWall(h, n, doorStop[h], p - o * 250), let w = built[n].shared(h),
                    let r = built[n].way(w.0 + w.1 * 250, q - u * 250)
                {
                    W.chain(v, [W.p[v]] + r + [W.p[doorStop[n]]], doorStop[n], 1000, PlanPath.gate | PlanPath.yard | PlanPath.thought)
                    log.add("houses joined to the rest through the house beside them")
                    break
                }
            }
        }
        // courts of public ground behind houses: under a house that touches both
        do {
            var own: [Int: [Int: (P2, P2, Double)]] = [:]
            for (h, b) in built.enumerated() {
                for (r, ring) in b.rings.enumerated() {
                    for j in ring.indices {
                        let n = Int(
                            S.parts[b.part].rings.indices.contains(r) && j < S.parts[b.part].beside[r].count
                                ? S.parts[b.part].beside[r][j] : -1)
                        if n < 0 || !S.parts[n].label.kind.dry { continue }
                        let g = up.of[S.parts[n].first]
                        if g < 0 { continue }
                        let (u, v) = b.ends(r, j), l = len(v - u)
                        if l > (own[h]?[g]?.2 ?? 700) { own[h, default: [:]][g] = ((u + v) / 2, inward(unit(v - u)) * -1, l) }
                    }
                }
            }
            for _ in 0..<3 {
                var size: [Int: Double] = [:]
                for g in groups where side(g) { size[rootOf(g), default: 0] += up.area[g] }
                let main = size.max { ($0.value, -$0.key) < ($1.value, -$1.key) }!.key
                for g in groups where side(g) && rootOf(g) != main && up.area[g] > 20 {
                    var best: [(Double, Int, Int)] = []
                    for (h, q) in own.sorted(by: { $0.key < $1.key }) {
                        if let a = q[g] {
                            for (k, b) in q.sorted(by: { $0.key < $1.key }) where k != g && W.look[k] != nil && rootOf(k) == main {
                                best.append((len(a.0 - b.0), h, k))
                            }
                        }
                    }
                    for c in best.sorted(by: { ($0.0, $0.1, $0.2) < ($1.0, $1.1, $1.2) }).prefix(4) {
                        let a = own[c.1]![c.2]!, b = own[c.1]![g]!, v = W.node(a.0 + a.1 * 300, 0)
                        if W.tie(v, c.2, 1200, 0), through(c.1, v, a.0, a.1, b.0, b.1, g, 2000, PlanPath.thought, 0) {
                            log.add("public courts reached by a passage under a house")
                            log.note("passage", "\(Log.place(a.0)) to \(Log.place(b.0)), \(Int(c.0 / 1000)) m")
                            break
                        }
                    }
                }
            }
        }
        // what can be reached
        var size: [Int: Int] = [:]
        for d in doorStop where d >= 0 { size[W.root(d), default: 0] += 1 }
        let main = size.max { ($0.value, -$0.key) < ($1.value, -$1.key) }!.key
        mainWalk = size[main]!
        for (h, d) in doorStop.enumerated() where d < 0 || W.root(d) != main {
            note.append(
                "\(built[h].id) at "
                    + "\(Log.place(middle(built[h].rings[0])))"
                    + "\(within([box], R(middle(built[h].rings[0]))) ? "" : " (beyond the district)")"
            )
            built[h].more.flags |= PlanMore.closed
            built[h].why = "stands on ground beyond the district, no way to it is known"
        }
        apart = note
        for h in built.indices where doorStop[h] < 0 || built[h].why.hasPrefix("its wall") {
            built[h].door = nil
            built[h].more.spots.removeAll { $0.kind == .door }
        }
        log.add("house doors that can all be reached on foot from each other", mainWalk)
        log.add("houses that cannot be reached", note.count)
        log.add("yards and gardens, counted as separate places", all.count)
        log.add("yards and gardens nobody can reach", all.filter { !open.contains($0) }.count)
        for g in all where !open.contains(g) {
            log.note(
                "yard", "no way into the one at \(Log.place(W.p[W.segs[W.look[g]!.s[0].id].a])), \(Int(yards.area[g - yards.base])) m2")
        }
        // into the file, only what hangs together with the rest
        var id = [Int](repeating: -1, count: W.p.count)
        func put(_ i: Int) -> Int {
            if id[i] < 0 {
                id[i] = file.stops.count
                let q = R(W.p[i])
                var h = Int((W.level[i] < 0 ? ground.low.at(q) : height(at: q)).rounded())
                if let gardens, within(gardens.park, q) { h = gardens.terrain.cm(q) }
                file.stops.append(PlanNode(p: q, level: W.level[i], y: h))
            }
            return id[i]
        }
        for e in W.all where W.root(e.a) == main && e.a != e.b {
            let a = put(e.a), b = put(e.b)
            file.paths.append(PlanPath(a: a, b: b, wide: Int(min(e.wide, 60_000) / 10), flags: e.flags))
        }
        doorStop = doorStop.map { $0 < 0 || id[$0] < 0 ? -1 : id[$0] }
        let free = file.paths.filter { $0.flags == 0 }
        func metres(_ e: PlanPath) -> Double { len(D(file.stops[e.a].p) - D(file.stops[e.b].p)) / 1000 }
        log.add("metres of pavement paths", Int(free.reduce(0) { $0 + metres($1) }))
        log.add("of them under 0.9 m wide", Int(free.filter { $0.wide < 90 }.reduce(0) { $0 + metres($1) }))
    }
}

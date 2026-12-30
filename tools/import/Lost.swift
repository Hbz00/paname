import Foundation

/// a building the house file does not hold, taken from the volume file. n: number of its largest piece there; plot: the land
/// register's number
struct Shed { var rings: [[MM]], floors: Int, n: Int, plot: Int, ground = 0.0 }

/// Kerbs of streets at the rim that no file holds, in metres, by hand. The ends lie on known kerbs; the course follows the kerb
/// opposite, the barriers and tree beds beside it (boulevard Saint-Germain), the roadway edge before it and a height point marked as
/// roadway (pont Saint-Michel), the row of bicycle docks (place Saint-Sulpice side).
let missingKerbs: [((Double, Double), (Double, Double))] = [
    ((762.7, 149.9), (744, 141)), ((1914.5, 294.2), (1926, 299.1)), ((1911.2, 659.3), (1922, 660.7))
]

/// Streets and houses the main files leave out. The files were cut by the middle of each piece, so at the rim of a district whole
/// streets are missing although their kerbs, heights, lamps and parking bays are there;
/// and the house file has no sheds and few back buildings. Ground without a name that shows signs of a street is cut along its kerbs,
/// and each part is named by what touches it.
extension Town {
    /// what the volume files say of every square of 25 cm: 1 open ground of a plot, 2 a building, 4 a building with free ground under it
    func plotMap() -> Raster {
        let r = Raster(lo, hi)
        for s in src[.open] { r.paint(s.rings, 1, add: true) }
        for s in src[.built] { r.paint(s.rings, s.int("b_rdc") == 0 ? 4 : 2, add: true) }
        return r
    }

    /// one kerb line on its way: where it stands, which way it goes on, the side of its pavement (nil: not known)
    private struct End { var p: P2, d: P2, up: P2?, line: Int, free = true }

    /// 1b. looks through all ground that no file names
    func findLost() {
        let f = Flat(lo, hi)
        labels = streets.map { Label(kind: $0.level < 0 ? .open : $0.kind, level: $0.level, from: $0.from, n: $0.n, rank: 0) }
        func add(_ r: [[MM]], _ k: Ground, _ s: Source.Layer) {
            labels.append(Label(kind: k, from: s, n: 0, rank: 0))
            f.add(r, area: Int32(labels.count - 1))
        }
        for (i, s) in streets.enumerated() { f.add(s.rings, area: Int32(i)) }
        for s in src[.cross] { add(s.rings, .cross, .cross) }
        for s in src[.house] { add(s.rings, .house, .house) }
        for i in box.indices { f.line(box[i], box[(i + 1) % box.count]) }
        f.build()
        map = f
        labels.append(Label(kind: .none, from: nil, n: -9, rank: 0))
        let beyond = Int32(labels.count - 1)
        piece = (0..<f.count).map { t in
            let v = f.tri(t), c = MM((f.pts[v.0].x + f.pts[v.1].x + f.pts[v.2].x) / 3, (f.pts[v.0].y + f.pts[v.1].y + f.pts[v.2].y) / 3)
            return !self.inside(c) ? beyond : f.regions[Int(f.region[t])].filter { $0.turn != 0 }.map(\.area).max() ?? -1
        }
        let at = Finder(f), ps = patches { piece[$0] < 0 }
        var of = [Int](repeating: -1, count: f.count)
        for (i, p) in ps.enumerated() { for t in p.t { of[t] = i } }
        func inside(_ p: MM) -> Int? { at.at(p).flatMap { of[$0] >= 0 ? of[$0] : nil } }
        // the signs
        var pairs = ps.map { _ in 0 }, bays = pairs, lamps = pairs, kerb = pairs.map(Double.init)
        let line = src[.kerb].map { $0.rings[0].map(D) }
        for i in spots.p.indices where spots.role[i] == .low { if let k = inside(spots.p[i]) { pairs[k] += 1 } }
        for s in src[.parking] { if let k = inside(s.at) { bays[k] += 1 } }
        for s in src[.lamp] where s.text("voie_categorie") == "VOIES PUBLIQUES" { if let k = inside(s.at) { lamps[k] += 1 } }
        for r in line {
            for i in r.indices.dropFirst() {
                let l = len(r[i] - r[i - 1]), m = max(1, Int(l / 200))
                for j in 0..<m {
                    if let k = inside(R(r[i - 1] + (r[i] - r[i - 1]) * ((Double(j) + 0.5) / Double(m)))) { kerb[k] += l / Double(m) / 1000 }
                }
            }
        }
        let plot = plotMap(), byHand = Set(missingPlaces.compactMap { inside(MM(Int($0.0 * 1000), Int($0.1 * 1000))) }), keep = labels
        labels = ps.map { _ in Label(kind: .none, from: nil, n: 0, rank: 0) }
        var rings: [[[MM]]] = Array(repeating: [], count: ps.count)
        for q in level(f, of.map(Int32.init)).parts { rings[of[q.first]] += q.rings }
        labels = keep
        // Index volume bounds once. A patch only needs the buildings in the cells it touches.
        let volumes = src[.built]
        let bounds = volumes.map { v -> (MM, MM) in
            let r = v.rings[0]
            return (MM(r.map(\.x).min()!, r.map(\.y).min()!), MM(r.map(\.x).max()!, r.map(\.y).max()!))
        }
        func cells(_ a: MM, _ b: MM, _ visit: (SIMD2<Int>) -> Void) {
            for y in a.y / 32000...b.y / 32000 {
                for x in a.x / 32000...b.x / 32000 { visit(SIMD2(x, y)) }
            }
        }
        var index: [SIMD2<Int>: [Int]] = [:]
        for (i, b) in bounds.enumerated() where volumes[i].int("b_rdc") != 0 {
            cells(b.0, b.1) { index[$0, default: []].append(i) }
        }
        let yards = src[.open].map { s -> (MM, MM) in
            let r = s.rings[0]
            return (MM(r.map(\.x).min()!, r.map(\.y).min()!), MM(r.map(\.x).max()!, r.map(\.y).max()!))
        }
        var more: [Street] = []
        for (i, p) in ps.enumerated() where p.area > 3 {
            var by: [Ground: Double] = [:]
            for (k, v) in p.touch { by[labels[Int(k)].kind, default: 0] += v }
            if (by[.open] ?? 0) > 0.2 * p.round { continue }
            var own = 0.0, all = 0.0, built = 0.0
            Raster.around(rings[i], lo, hi).each { k in
                all += 1
                if plot.v[k] & 1 != 0 { own += 1 }
                if plot.v[k] & 2 != 0 { built += 1 }
            }
            let m = 0.0625
            var mine: [Shed] = []
            if built * m >= 8 && !byHand.contains(i) {
                var ids = Set<Int>()
                cells(p.lo, p.hi) { ids.formUnion(index[$0] ?? []) }
                let local = ids.sorted().filter {
                    let b = bounds[$0]
                    return b.0.x < p.hi.x && b.1.x > p.lo.x && b.0.y < p.hi.y && b.1.y > p.lo.y
                }
                mine = findSheds(p, rings[i], local.map { volumes[$0] })
                sheds += mine
            }
            let street =
                2 * p.area > p.round && !byHand.contains(i) && (pairs[i] > 0 || kerb[i] > 3)
                && (by[.house] ?? 0) + (by[.none] ?? 0) >= 0.1 * p.round && own < 0.8 * all && Double(pairs[i]) * 3 + kerb[i] >= own * m / 6
            if street {
                log.add("streets the surface files leave out, found by their kerbs and heights")
                log.note(
                    "street",
                    "\(p.place), \(Int(p.area)) m2: \(pairs[i]) kerb heights, \(Int(kerb[i])) m of kerb, \(bays[i]) parking "
                        + "places, \(lamps[i]) lamps"
                )
                more += lostStreet(p, rings[i], line, 900 + i, mine, at)
            }
            // at the rim: only what the volume file calls open ground of a plot is a yard
            if (by[.none] ?? 0) > 0 {
                if area == .sixth && p.lo.y > 0 && !within([Area.original], p.lo) && (built + own) > 0 {
                    rimPlots.append(rings[i])
                    continue
                }
                for (k, s) in src[.open].enumerated()
                where yards[k].0.x < p.hi.x && yards[k].1.x > p.lo.x && yards[k].0.y < p.hi.y && yards[k].1.y > p.lo.y
                    && (s.rings[0].contains(where: { within(rings[i], $0) })
                        || rings[i].contains(where: { $0.contains { within(s.rings, $0) } }))
                {
                    let r = Flat.shrink(s.rings, 600)
                    if !r.isEmpty { rimPlots.append(Flat.shrink(r, -700)) }
                }
            }
        }
        streets += more
    }

    /// the buildings of the volume file on one patch of unnamed ground. The two files lie up to a metre apart: slots narrower than a
    /// metre between them are closed
    private func findSheds(_ p: Patch, _ rings: [[MM]], _ vol: [Shape]) -> [Shed] {
        let pad = MM(2000, 2000), names = labels
        defer { labels = names }
        if vol.isEmpty { return [] }
        func trim(_ r: [[MM]], _ d: Int) -> [[MM]] {
            let a = r.isEmpty ? [] : Flat.shrink(r, d)
            return a.isEmpty ? [] : Flat.shrink(a, -d)
        }
        // 1. what is built here, without the thin strips that only come from the shift between the files
        let g = Flat(p.lo - pad, p.hi + pad)
        g.add(rings, area: 0)
        for (i, v) in vol.enumerated() { g.add(v.rings, area: Int32(i + 1)) }
        g.build()
        let levels = Set(vol.map { $0.int("h_et_max") }).sorted()
        func at(_ r: Int) -> Int? {
            g.has(r, 0) ? g.regions[r].filter { $0.area > 0 && $0.turn != 0 }.map { vol[Int($0.area) - 1].int("h_et_max") }.max() : nil
        }
        let solid = levels.map { l in trim(g.rings { at($0) == l }, 450) }
        if solid.allSatisfy(\.isEmpty) { return [] }
        // 2. what stays free, without slots narrower than a metre; those go to the building beside them
        let a = Flat(p.lo - pad, p.hi + pad)
        a.add(rings, area: 0)
        for (k, r) in solid.enumerated() where !r.isEmpty { a.add(r, area: Int32(k + 1)) }
        a.build()
        let free = trim(a.rings { a.has($0, 0) && a.regions[$0].filter { $0.turn != 0 }.count == 1 }, 500)
        let h = Flat(p.lo - pad, p.hi + pad)
        h.add(rings, area: 0)
        for (k, r) in solid.enumerated() where !r.isEmpty { h.add(r, area: Int32(k + 1)) }
        let open = Int32(solid.count + 1)
        if !free.isEmpty { h.add(free, area: open) }
        h.build()
        var of = (0..<h.count).map { t -> Int32 in
            let r = Int(h.region[t])
            if !h.has(r, 0) { return -1 }
            return h.regions[r].filter { $0.turn != 0 && $0.area > 0 && $0.area < open }.map { $0.area - 1 }.max()
                ?? (h.has(r, open) ? -1 : -2)
        }
        var wave = of.indices.filter { of[$0] >= 0 }
        while !wave.isEmpty {
            var next: [Int] = []
            for t in wave {
                for k in 0..<3 {
                    let n = Int(h.tn[t * 3 + k])
                    if n >= 0 && of[n] == -2 {
                        of[n] = of[t]
                        next.append(n)
                    }
                }
            }
            wave = next
        }
        labels = levels.map { Label(kind: .house, from: nil, n: $0, rank: 0) }
        let L = level(h, of.map { max($0, -1) })
        var out: [Shed] = []
        for q in L.parts where q.area >= 8 {
            let c = trim(q.rings, 700)
            if c.isEmpty || q.rings.contains(where: { $0.count < 3 }) { continue }
            var best = (0.0, 0)
            // Keep the same sampling origin but scan at most one volume, not a whole block.
            for (i, v) in vol.enumerated() where v.int("h_et_max") == q.label.n {
                let r: Raster
                if v.rings.count == 1 {
                    r = Raster.around(v.rings, p.lo - pad, p.hi + pad).r
                } else {
                    r = Raster(p.lo - pad, p.hi + pad)
                    r.paint(v.rings, 1, add: true)
                }
                var n = 0.0
                for k in r.v.indices where r.v[k] != 0 && within(q.rings, r.area(k)) { n += 1 }
                if n > best.0 { best = (n, i) }
            }
            // a long narrow strip of a building that otherwise is a house already: only the shift between the files
            let wide = 2 * q.area / (q.rings.reduce(0) { $0 + plen($1.map(D) + [D($1[0])]) } / 1000), all = m2(vol[best.1].rings)
            if wide < 1.7 && q.area < 0.4 * all {
                log.add("strips along houses that only the shift between the files makes, left out")
                continue
            }
            out.append(Shed(rings: q.rings, floors: q.label.n, n: vol[best.1].int("objectid"), plot: vol[best.1].int("n_sq_pf")))
        }
        return out
    }

    /// one patch: cut it along its kerbs, name the parts
    private func lostStreet(_ p: Patch, _ rings: [[MM]], _ line: [[P2]], _ no: Int, _ sheds: [Shed], _ old: Finder) -> [Street] {
        let pad = MM(3000, 3000), a = p.lo - pad, b = p.hi + pad, whole = map!, names = labels, kinds = piece
        defer {
            map = whole
            labels = names
            piece = kinds
        }
        func near(_ q: P2, _ m: Double) -> Bool {
            q.x > Double(p.lo.x) - m && q.y > Double(p.lo.y) - m && q.x < Double(p.hi.x) + m && q.y < Double(p.hi.y) + m
        }
        func here(_ q: P2) -> Bool { within(rings, R(q)) }
        let rim = Segs(2000)
        for r in rings { rim.add(r) }
        let strokes = Segs(2000)
        var ends: [End] = [], lines: [(P2, P2)] = []
        let tips = Dots(1000, line.flatMap { [R($0[0]), R($0[$0.count - 1])] })
        func alone(_ k: Int) -> Bool {
            plen(line[k]) < 3500
                && ![line[k][0], line[k][line[k].count - 1]].contains { tips.around(R($0), 60).contains { $0.i / 2 != k } }
        }
        for (k, r) in line.enumerated() where r.contains(where: { near($0, 500) }) && !alone(k) {
            for i in r.indices.dropFirst() {
                strokes.add(r[i - 1], r[i], k)
                lines.append((r[i - 1], r[i]))
            }
            let n = r.count
            if n < 2 || len(r[0] - r[n - 1]) < 20 || plen(r) < 100 { continue }
            ends.append(End(p: r[0], d: unit(r[0] - along(r, min(1500, plen(r)))), up: nil, line: k))
            ends.append(End(p: r[n - 1], d: unit(r[n - 1] - along(r.reversed(), min(1500, plen(r)))), up: nil, line: k))
        }
        // kerbs known only by two heights: the low one lies on the line, the high one on the pavement side
        var side: [Int: [(P2, P2)]] = [:]
        for i in spots.p.indices where spots.role[i] == .low && near(D(spots.p[i]), 500) {
            let q = D(spots.p[i]), u = unit(D(spots.p[spots.mate[i]]) - q), g = strokes.nearest(q, 300)
            if g.i >= 0 {
                side[strokes.s[g.i].id, default: []].append((q, u))
                continue
            }
            if !here(q) && rim.nearest(q, 300).i < 0 { continue }
            ends.append(End(p: q, d: inward(u), up: u, line: -1 - i))
            ends.append(End(p: q, d: inward(u) * -1, up: u, line: -1 - i))
        }
        for i in ends.indices where ends[i].line >= 0 {
            if let u = side[ends[i].line]?.min(by: { len($0.0 - ends[i].p) < len($1.0 - ends[i].p) }), len(u.0 - ends[i].p) < 4000 {
                ends[i].up = u.1
            }
            if !here(ends[i].p) && rim.nearest(ends[i].p, 300).i < 0 {
                ends[i].free = false
            } else if strokes.nearest(ends[i].p, 60, { strokes.s[$0].id != ends[i].line }).i >= 0 {
                ends[i].free = false
            }
        }
        /// how well two loose ends go together: metres, dearer the more the line must bend; nil when it cannot be
        func cost(_ e: End, _ o: End) -> Double? {
            let v = o.p - e.p, l = len(v), u = unit(v)
            if l < 600 { return l }
            if l > 32_000 { return nil }
            let a = dot(u, e.d), b = -dot(u, o.d)
            if a < 0.55 || b < 0.55 || (e.line < 0 && a < 0.9) || (o.line < 0 && b < 0.9) { return nil }
            if let x = e.up, let y = o.up, dot(x, y) < (l < 5000 ? 0.3 : 0.7) { return nil }
            if strokes.ray(e.p + u * 100, u, l - 200).i >= 0 || rim.ray(e.p + u * 300, u, l - 600).i >= 0 { return nil }
            return l * (1 + 3 * (2 - a - b))
        }
        for k in missingKerbs {
            let a = P2(k.0.0, k.0.1) * 1000, b = P2(k.1.0, k.1.1) * 1000
            if !here((a + b) / 2) { continue }
            lines.append((a, b))
            for i in ends.indices where len(ends[i].p - a) < 1500 {
                if ends[i].free { lines.append((ends[i].p, a)) }
                ends[i].free = false
            }
            log.add("kerbs drawn by hand where every file ends")
        }
        while true {
            var pick: (d: Double, i: Int, j: Int)? = nil
            for i in ends.indices where ends[i].free {
                let r = rim.nearest(ends[i].p, 600)
                if r.i >= 0 && !here(ends[i].p + ends[i].d * 800) {
                    if r.d < pick?.d ?? 1e9 { pick = (r.d, i, -1) }
                    continue
                }
                for j in ends.indices where j > i && ends[j].free && ends[j].line != ends[i].line {
                    if let c = cost(ends[i], ends[j]), c < pick?.d ?? 1e9 { pick = (c, i, j) }
                }
            }
            guard let q = pick else { break }
            let e = ends[q.i]
            ends[q.i].free = false
            if q.j < 0 {
                let s = rim.s[rim.nearest(e.p, 600).i]
                lines.append((e.p, onto(s.a, s.b, e.p).0))
                continue
            }
            let o = ends[q.j]
            ends[q.j].free = false
            lines.append((e.p, o.p))
            let u = unit(o.p - e.p)
            if len(o.p - e.p) > 3000 {
                for j in ends.indices where ends[j].free && ends[j].line < 0 {
                    if ends[j].line == o.line { ends[j].d = u } else if ends[j].line == e.line { ends[j].d = u * -1 }
                }
            }
        }
        // what is left runs straight on to the edge of the patch
        for e in ends where e.free {
            let g = rim.ray(e.p + e.d * 50, e.d, 30_000), s = strokes.ray(e.p + e.d * 100, e.d, 30_000).d
            if g.i >= 0 && s > g.d { lines.append((e.p, e.p + e.d * (g.d + 60))) }
        }
        let g = Flat(a, b)
        g.add(rings, area: 0)
        for s in src[.open] where s.rings[0].contains(where: { near(D($0), 0) }) {
            let r = Flat.shrink(s.rings, 900)
            if !r.isEmpty { g.add(Flat.shrink(r, -900), area: 1) }
        }
        for q in sheds { g.add(q.rings, area: 1) }
        for l in lines { g.line(R(l.0), R(l.1)) }
        g.build()
        func mine(_ t: Int) -> Bool {
            let r = Int(g.region[t])
            return g.has(r, 0) && !g.has(r, 1)
        }
        var of = [Int](repeating: -1, count: g.count), area: [Double] = []
        for s in 0..<g.count where of[s] < 0 && mine(s) {
            var st = [s], m = 0.0
            of[s] = area.count
            while let t = st.popLast() {
                m += Double(g.size2(t)) / 2e6
                for k in 0..<3 {
                    let n = Int(g.tn[t * 3 + k])
                    if n >= 0 && of[n] < 0 && mine(n) && g.te[t * 3 + k] < 0 {
                        of[n] = area.count
                        st.append(n)
                    }
                }
            }
            area.append(m)
        }
        // votes: above zero roadway, below zero pavement
        let find = Finder(g)
        func part(_ q: P2) -> Int? { find.at(R(q)).flatMap { of[$0] >= 0 ? of[$0] : nil } }
        var vote = area.map { _ in 0.0 }, wall = vote, free = area.map { _ in true }, join: [Int: [Int: Double]] = [:]
        func tell(_ q: P2, _ v: Double) { if let k = part(q) { vote[k] += v } }
        for i in spots.p.indices where spots.role[i] == .low && near(D(spots.p[i]), 500) {
            let q = D(spots.p[i]), u = unit(D(spots.p[spots.mate[i]]) - q)
            tell(q - u * 250, 4)
            tell(q + u * 250, -4)
        }
        for s in src[.parking] where near(D(s.at), 0) { tell(D(s.at), s.text("locsta").contains("rottoir") ? -3 : 3) }
        for s in src[.post] where near(D(s.at), 0) { tell(D(s.at), -0.3) }
        for s in src[.gate] {
            let c = middle(s.rings[0])
            if near(c, 0) { tell(c, -3) }
        }
        for t in 0..<g.count where of[t] >= 0 {
            for k in 0..<3 {
                let n = Int(g.tn[t * 3 + k])
                if n < 0 { continue }
                let u = D(g.pts[Int(g.tv[t * 3 + k])]), v = D(g.pts[Int(g.tv[t * 3 + (k + 1) % 3])]), l = len(v - u) / 1000
                if of[n] >= 0 {
                    if of[n] != of[t] { join[of[t], default: [:]][of[n], default: 0] += l }
                    continue
                }
                let d = unit(v - u), q = (u + v) / 2 + P2(d.y, -d.x) * 60
                guard let w = old.at(R(q)), kinds[w] >= 0 else {
                    free[of[t]] = false
                    continue
                }
                switch names[Int(kinds[w])].kind {
                case .road, .cross: vote[of[t]] += l
                case .walk, .square: vote[of[t]] -= l
                case .house:
                    vote[of[t]] -= 0.4 * l
                    wall[of[t]] += l
                default: break
                }
                free[of[t]] = false
            }
        }
        var kind = vote.map { $0 > 0 ? Ground.road : .walk }
        for k in kind.indices where vote[k] == 0 {
            if let o = (join[k] ?? [:]).max(by: { ($0.value, -$0.key) < ($1.value, -$1.key) })?.key { kind[k] = kind[o] }
        }
        for k in kind.indices where free[k] && area[k] < 400 && kind[k] == .walk && (join[k] ?? [:]).allSatisfy({ kind[$0.key] == .road }) {
            kind[k] = .isle
        }
        let all: [Ground] = [.road, .walk, .isle]
        labels = all.map { Label(kind: $0, from: nil, n: 0, rank: 0) }
        let L = level(g, of.map { $0 < 0 ? -1 : Int32(all.firstIndex(of: kind[$0])!) })
        return L.parts.enumerated().map { i, q in
            Street(
                kind: q.label.kind, rings: q.rings, from: q.label.kind == .road ? .road : (q.label.kind == .isle ? .isle : .walk),
                n: -no * 100 - i, hand: true)
        }
    }
}

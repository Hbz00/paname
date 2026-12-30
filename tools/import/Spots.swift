import Foundation

extension Town {
    /// 8. gateways, shops and doors, each at its place in a wall. One stretch of front is shared out among them.
    func spotsOfHouses() {
        let front = Segs(4000)
        var own: [(house: Int, run: Int, side: Int)] = []
        for (i, b) in built.enumerated() {
            for (r, q) in b.runs.enumerated() {
                for (k, s) in q.sides.enumerated() {
                    let (u, v) = b.ends(s.ring, s.side)
                    front.add(u, v, own.count)
                    own.append((i, r, k))
                }
            }
        }
        func along(_ p: P2, _ far: Double, _ house: Int? = nil) -> (house: Int, run: Int, s: Double, d: Double)? {
            let g = front.nearest(p, far) { house == nil || own[front.s[$0].id].house == house! }
            if g.i < 0 { return nil }
            let o = own[front.s[g.i].id], q = built[o.house].runs[o.run].sides[o.side]
            return (o.house, o.run, q.at + onto(front.s[g.i].a, front.s[g.i].b, p).1 * q.len, g.d)
        }
        struct Take { var a: Double, b: Double, kind: PlanSpot.Kind, trade = 0 }
        var taken: [[[Take]]] = built.map { $0.runs.map { _ in [] } }
        for g in src[.gate] {
            let r = g.rings[0], c = middle(r)
            guard let q = along(c, 6000), r.map({ along(D($0), 6000, q.house)?.d ?? 9e9 }).min()! < 2000 else {
                log.add("gateways without a street front near them: gates in a wall, where a yard is near")
                wallGates.append(c)
                continue
            }
            let L = built[q.house].runs[q.run].len, ss = r.compactMap { along(D($0), 6000, q.house) }.filter { $0.run == q.run }.map(\.s)
            // At a corner the centre can face a short front while every vertex faces another one.
            guard let start = ss.min(), let end = ss.max() else {
                log.add("gateways straddling fronts, kept as wall gates")
                log.note("wall gate", Log.place(c))
                wallGates.append(c)
                continue
            }
            let w = min(max((end - start) - 600, 2400), 3600)
            if L < 1800 {
                log.add("gateways on a front too short for them, left out")
                continue
            }
            let wide = min(w, L - 200), s = min(max(q.s, wide / 2 + 100), L - wide / 2 - 100)
            if taken[q.house][q.run].contains(where: { $0.a < s + wide / 2 && $0.b > s - wide / 2 }) {
                log.add("gateways drawn twice")
                continue
            }
            taken[q.house][q.run].append(Take(a: s - wide / 2, b: s + wide / 2, kind: .gate))
            log.add("gateways placed")
        }
        // every house on a street gets a door; a gateway is the door where there is one
        var wish: [Int: [(run: Int, s: Double, trade: Int)]] = [:]
        let S = street!, at = Finder(S.f)
        var ofPiece: [Int: Int] = [:]
        for (i, b) in built.enumerated() { ofPiece[b.part] = i }
        for q in src[.shop] {
            let p = D(q.at), t = at.at(q.at).map { Int(S.of[$0]) }, home = t.flatMap { ofPiece[$0] }
            let near = home.flatMap { along(p, 6000, $0) } ?? along(p, 6000)
            guard let n = near else {
                log.add("shops far from any street front, left out")
                log.note("shop", "\(q.text("CODE_ACTIVITE")) at \(Log.place(q.at))")
                continue
            }
            wish[n.house, default: []].append((n.run, n.s, trade(q.text("CODE_ACTIVITE"))))
        }
        for i in built.indices {
            let runs = built[i].runs
            var w = wish[i] ?? []
            w.sort { ($0.run, $0.s, $0.trade) < ($1.run, $1.s, $1.trade) }
            let gate = taken[i].contains { $0.contains { $0.kind == .gate } }
            if !gate, let r = runs.indices.max(by: { (runs[$0].len, -$0) < (runs[$1].len, -$1) }), runs[r].len > 900 {
                let L = runs[r].len, mine = w.filter { $0.run == r }.map(\.s), wide = min(1300, L - 200)
                if L < 3800 && !mine.isEmpty {
                    log.add("narrow houses entered through their shop")
                } else {
                    let left = mine.map { $0 }.min() ?? 0, right = L - (mine.max() ?? L)
                    let a = mine.isEmpty ? max(100, L / 2 - wide / 2) : (left >= right ? 250 : L - 250 - wide)
                    taken[i][r].append(Take(a: a, b: a + wide, kind: .door))
                }
            }
            for r in runs.indices {
                let mine = w.filter { $0.run == r }
                if mine.isEmpty { continue }
                var gaps: [(Double, Double)] = [], x = 150.0
                for t in taken[i][r].sorted(by: { $0.a < $1.a }) {
                    if t.a - 150 > x { gaps.append((x, t.a - 150)) }
                    x = t.b + 150
                }
                if runs[r].len - 150 > x { gaps.append((x, runs[r].len - 150)) }
                var put = gaps.map { _ in [(run: Int, s: Double, trade: Int)]() }
                for m in mine {
                    func room(_ k: Int) -> Bool { gaps[k].1 - gaps[k].0 >= 2200 * Double(put[k].count + 1) }
                    let k = gaps.indices.filter(room).min { a, b in
                        func d(_ g: (Double, Double)) -> Double { max(0, max(g.0 - m.s, m.s - g.1)) }
                        return (d(gaps[a]), a) < (d(gaps[b]), b)
                    }
                    if let k {
                        put[k].append(m)
                    } else if put.allSatisfy(\.isEmpty),
                        let k = gaps.indices.max(by: { gaps[$0].1 - gaps[$0].0 < gaps[$1].1 - gaps[$1].0 }), gaps[k].1 - gaps[k].0 > 1200
                    {
                        put[k].append(m)
                    } else {
                        log.add("shops without room at their front, left out")
                    }
                }
                for (k, g) in gaps.enumerated() where !put[k].isEmpty {
                    let q = put[k], n = q.count
                    var cut = [g.0]
                    for j in 1..<max(n, 1) { cut.append((q[j - 1].s + q[j].s) / 2) }
                    cut.append(g.1)
                    if (1...n).contains(where: { cut[$0] - cut[$0 - 1] < 2200 }) {
                        cut = (0...n).map { g.0 + (g.1 - g.0) * Double($0) / Double(n) }
                    }
                    for j in 0..<n {
                        let c = min(max(q[j].s, cut[j] + 1100), max(cut[j] + 1100, cut[j + 1] - 1100)), a = max(cut[j], c - 4500),
                            b = min(cut[j + 1], c + 4500)
                        taken[i][r].append(Take(a: a + 60, b: b - 60, kind: .shop, trade: q[j].trade))
                        log.add("shops placed")
                    }
                }
            }
            // from the stretch of front back to single sides
            var spots: [PlanSpot] = []
            for r in runs.indices {
                for t in taken[i][r].sorted(by: { $0.a < $1.a }) {
                    let c = (t.a + t.b) / 2, s = runs[r].sides.last { $0.at <= c } ?? runs[r].sides[0]
                    let best =
                        runs[r].sides.max { a, b in
                            func o(_ q: (ring: Int, side: Int, at: Double, len: Double)) -> Double {
                                min(q.at + q.len, t.b) - max(q.at, t.a)
                            }
                            return o(a) < o(b)
                        } ?? s
                    let a = max(t.a, best.at), b = min(t.b, best.at + best.len)
                    spots.append(
                        PlanSpot(
                            kind: t.kind, ring: best.ring, side: best.side, at: Int(((a + b) / 2 - best.at) / 10),
                            wide: max(60, Int((b - a) / 10)), trade: t.trade))
                }
            }
            // houses in yards: the door is in the longest wall on the yard
            if runs.isEmpty || runs.map(\.len).max()! <= 900 {
                let b = built[i]
                var best: (Int, Int, Double)? = nil
                for (r, k) in b.kind.enumerated() {
                    for (j, x) in k.enumerated() where x != .party {
                        let (u, v) = b.ends(r, j), l = len(v - u)
                        if best == nil || l > best!.2 { best = (r, j, l) }
                    }
                }
                if let q = best, q.2 > 300 {
                    spots.append(PlanSpot(kind: .door, ring: q.0, side: q.1, at: Int(q.2 / 20), wide: min(110, Int(q.2 / 10) - 10)))
                    log.add("doors on yards")
                } else {
                    built[i].more.flags |= PlanMore.closed
                    built[i].why = "no wall of its own on a street or yard: entered through a neighbour"
                    log.add("houses without a free wall")
                }
            }
            built[i].more.spots = spots
            built[i].door = spots.first { $0.kind == .gate } ?? spots.first { $0.kind == .door } ?? spots.first
        }
    }
}

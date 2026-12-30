import simd
import Foundation

/// What a real town must find out about its own streets before anybody drives there: how much of each piece is free between kerbs, islands, posts and parked cars, where the lights of the plan stand,
/// before which crossing cars stop, and which narrow streets only take one car at a time. Measured on the ground as it is built, once, at the start.
final class TownTraffic {
    // things of the plan left out because no car would get past them; stop lines; which way the walkers' light on a pole looks
    private(set) var stray = 0
    var skip = Set<Int>(), stops: [(V2, V2, Float)] = [], look: [Int: Float] = [:]
    /// a pole with lights: where, which way it looks, the junction and the street it belongs to, for cars or for people
    var lights: [(p: V2, h: Float, node: Int, edge: Int, cars: Bool, walkers: Float?, y: Float)] = []
    var slots: [Slot] = [], bays: [TownBay] = []
    private let city: City, R: Roads, what: (V2) -> Ground?, high: (V2) -> Float?
    static let need: Float = 2.7

    init(_ c: City, _ f: PlanFile, _ items: [PlanItem], what w: @escaping (V2) -> Ground?, high h: @escaping (V2) -> Float?) {
        city = c
        R = c.roads
        what = w
        high = h
        junctions(f)
        widths(items)
        signals(items)
        share()
        for k in [Kind.bus, .van] { R.exits[k] = Driver.exits(R, k) }
    }

    static func at(_ i: PlanItem) -> V2 { V2(Float(Double(i.p.x) / 1000), Float(Double(i.p.y) / 1000)) }
    private func drive(_ p: V2) -> Bool { what(p).map(TownLay.drive.contains) ?? false }

    // MARK: junctions
    /// lights where the plan has them. Junctions of a few pieces count as one: they change together, and nobody stops in the middle
    private func junctions(_ f: PlanFile) {
        var up = Array(R.nodes.indices)
        func root(_ i: Int) -> Int {
            var i = i
            while up[i] != i {
                up[i] = up[up[i]]
                i = up[i]
            }
            return i
        }
        for i in R.nodes.indices { R.nodes[i].lights = f.nodes[i].lights }
        let lit = R.nodes.indices.filter { R.nodes[$0].lights }
        for (k, i) in lit.enumerated() {
            for j in lit[(k + 1)...] where dist(R.nodes[i].p, R.nodes[j].p) < 26 {
                let a = root(i), b = root(j)
                if a != b { up[max(a, b)] = min(a, b) }
            }
        }
        for i in lit {
            let g = root(i)
            R.nodes[i].group = g + 1
        }
        gather(lit)
        for i in R.nodes.indices where R.nodes[i].group > 0 { R.nodes[i].phase = R.nodes[R.nodes[i].group - 1].phase }
        var main: [Int: (Int, Float, V2)] = [:]
        for e in R.edges where !e.dead {
            for n in [e.a, e.b] where R.nodes[n].lights {
                let g = R.nodes[n].group, L = dist(R.nodes[e.a].p, R.nodes[e.b].p)
                if R.nodes[e.a].group == R.nodes[e.b].group { continue }
                let o = main[g] ?? (-1, 0, V2(0, 1))
                if (e.cls, e.w, L) > (o.0, o.1, -1) { main[g] = (e.cls, e.w, (R.nodes[e.b].p - R.nodes[e.a].p) / max(L, 0.01)) }
            }
        }
        for i in R.nodes.indices where R.nodes[i].group > 0 { R.nodes[i].axis = main[R.nodes[i].group]?.2 ?? V2(0, 1) }
        // how far before a junction cars stop: before its crossing where it has lights; pieces that only go on have no junction between them
        for (i, e) in R.edges.enumerated() where !e.dead {
            let L = R.edgeLen(i)
            func end(_ n: Int, _ s: Float) -> Float {
                let bend = R.nodes[n].edges.count <= 2, one = R.nodes[e.a].group == R.nodes[e.b].group
                if bend && (!R.nodes[n].lights || one) { return 0 }
                if !R.nodes[n].lights || one { return s }
                let a = R.nodes[n].p, d = norm(R.nodes[n == e.a ? e.b : e.a].p - a)
                var far: Float = -1, x: Float = 0
                while x < min(L, 24) {
                    if what(a + d * x) == .cross || what(a + d * x + perp(d) * 2) == .cross {
                        far = x
                    } else if far >= 0 && x > far + 4 {
                        break
                    }
                    x += 0.25
                }
                return far > 0 ? max(far + 2 - City.stopBack, 0) : (bend && onto.contains(n) ? 0 : s)
            }
            var s = (end(e.a, city.setback[i].0), end(e.b, city.setback[i].1))
            if s.0 + s.1 > L - 3.4 {
                let k = max(L - 3.4, 0) / max(s.0 + s.1, 0.01)
                s = (s.0 * k, s.1 * k)
            }
            if L < 3.4 { s = ((L - 3.4) / 2, (L - 3.4) / 2) }
            city.setback[i] = s
        }
    }

    /// A junction is drawn with many short pieces of street, and only a few of their ends carry its lights. Whatever else lies on its roadway belongs to it all the same: a bend between two of its lights, the slip out of it,
    /// the last metres of a street that leads in. Cars wait where they come onto the roadway: with a light in the middle one car stood there and closed the junction to everybody else
    private func gather(_ lit: [Int]) {
        for (g, ns) in Dictionary(grouping: lit, by: { R.nodes[$0].group }).sorted(by: { $0.key < $1.key }) {
            /// along a street from one of the lights as far as it only bends: the bends, where it ends, its last piece
            func run(_ n: Int, _ e: Int, _ on: (V2) -> Bool) -> ([Int], Int, Int) {
                var o: [Int] = [], e = e, at = R.other(e, n), L = R.edgeLen(e)
                while R.nodes[at].group == 0, R.nodes[at].edges.count == 2, L < 40, on(R.nodes[at].p),
                    let x = R.nodes[at].edges.first(where: { $0 != e })
                {
                    o.append(at)
                    e = x
                    L += R.edgeLen(e)
                    at = R.other(e, at)
                }
                return (o, at, e)
            }
            var all = Set(ns)
            for n in ns {
                for e in R.nodes[n].edges {
                    let (o, end, _) = run(n, e) { _ in true }
                    if end != n && ns.contains(end) { all.formUnion(o) }
                }
            }
            for i in all { R.nodes[i].group = g }
            let inner = Set(all.flatMap { R.nodes[$0].edges }.filter { all.contains(R.edges[$0].a) && all.contains(R.edges[$0].b) }),
                disc = ns.map { n in (R.nodes[n].p, (R.nodes[n].edges.map { R.edges[$0].w }.max() ?? 0) / 2) }
            func on(_ p: V2) -> Bool {
                disc.contains { dist($0.0, p) < $0.1 }
                    || inner.contains {
                        let e = R.edges[$0]
                        return dist(closestOnSeg(R.nodes[e.a].p, R.nodes[e.b].p, p).0, p) < e.w / 2
                    }
            }
            /// a short street from here to the next light: the cars between the two need all of it to stand in, so it stays as it is
            func link(_ n: Int, _ e: Int) -> Bool {
                var e = e, at = R.other(e, n), L = R.edgeLen(e)
                while R.nodes[at].group == 0, R.nodes[at].edges.count == 2, L < 60, let x = R.nodes[at].edges.first(where: { $0 != e }) {
                    e = x
                    L += R.edgeLen(e)
                    at = R.other(e, at)
                }
                return R.nodes[at].group > 0 && R.nodes[at].group != g && L < 60
            }
            for n in ns.sorted() {
                for e in R.nodes[n].edges where R.nodes[R.other(e, n)].group == 0 && !link(n, e) {
                    let (o, _, x) = run(n, e, on)
                    for i in o { R.nodes[i].group = g }
                    if let i = o.last, !R.edges[x].oneway || R.edges[x].b == i {
                        R.nodes[i].lights = true
                        onto.insert(i)
                    }
                }
            }
        }
    }
    /// ends of pieces that have a light although the plan shows it further in
    private var onto = Set<Int>()

    // MARK: free width
    private struct Row { var a: V2, d: V2, r: V2, L: Float, lo: Float, hi: Float, one: Bool, n = 0 }
    private(set) var nudged = 0, blocked = 0, unfit = 0, led = 0, halved = 0
    private var more: [(Int, Int)] = []
    private func widths(_ items: [PlanItem]) {
        var rows: [Int: Row] = [:], slim: [Int: Float] = [:]
        // Sample the width independently. Parking and obstacles still claim space in plan order.
        let measured = Many.map(R.edges.count, part: 16) { [self] i -> Row? in
            let e = R.edges[i]
            if e.dead { return nil }
            let a = R.nodes[e.a].p, b = R.nodes[e.b].p, L = dist(a, b)
            if L < 0.7 { return nil }
            let d = (b - a) / L, r = perp(d)
            var lo: [Float] = [], hi: [Float] = []
            let n = max(1, Int(L / 1.2))
            let cut = min(4, L * 0.25)
            for k in 0..<n {
                let s = cut + (L - 2 * cut) * (Float(k) + 0.5) / Float(n), c = a + d * s
                var m: Float? = nil
                for o in [Float(0), 0.6, -0.6, 1.2, -1.2, 2, -2, 3, -3, 4, -4] where drive(c + r * o) {
                    m = o
                    break
                }
                guard let m = m else { continue }
                var x = m
                while x > -14 && drive(c + r * (x - 0.2)) { x -= 0.2 }
                lo.append(x)
                x = m
                while x < 14 && drive(c + r * (x + 0.2)) { x += 0.2 }
                hi.append(x)
            }
            if lo.isEmpty { return nil }
            lo.sort()
            hi.sort()
            let q = lo.count / 8
            var u = max(lo[lo.count - 1 - q], -e.w * 0.75 - 1), v = min(hi[q], e.w * 0.75 + 1)
            let us = max(lo[lo.count - 1], u), vs = min(hi[0], v)
            if vs - us > max(2.6, (v - u) * 0.72) {
                u = us
                v = vs
            }
            return Row(a: a, d: d, r: r, L: L, lo: u, hi: v, one: e.oneway)
        }
        for (i, row) in measured.enumerated() {
            guard let row else { continue }
            if row.hi - row.lo < 2 {
                slim[i] = clampf((row.lo + row.hi) / 2, -1.5, 1.5)
            } else {
                rows[i] = row
            }
        }
        let street = City.town!
        // All the furniture along a stretch of pavement asks about the same cells.
        var cache: [SIMD4<Int>: [Int]] = [:]
        func nearby(_ p: V2) -> [Int] {
            let key = street.graph.window(p, 24)
            if let streets = cache[key] { return streets }
            let streets = street.graph.near(key)
            cache[key] = streets
            return streets
        }
        func near(_ p: V2) -> [Int] { nearby(p).filter { rows[$0] != nil } }
        /// may this stand here? It takes what it needs from every piece of street it reaches into, as long as a car still gets past
        func takes(_ p: V2, _ f: V2, _ long: Float, _ wide: Float, over: Float = 0.5) -> Bool {
            var new: [(Int, Float, Float)] = []
            for i in near(p) {
                let q = rows[i]!, s = simd_dot(p - q.a, q.d), o = simd_dot(p - q.a, q.r),
                    al = abs(simd_dot(f, q.d)) * long + abs(simd_dot(perp(f), q.d)) * wide,
                    ac = abs(simd_dot(f, q.r)) * long + abs(simd_dot(perp(f), q.r)) * wide
                let far = abs(simd_dot(f, q.d)) > 0.8 ? over : 0.5
                if s < -al - far || s > q.L + al + far { continue }
                if o - ac > q.hi || o + ac < q.lo { continue }
                let keepLeft = o - ac - q.lo, keepRight = q.hi - (o + ac)
                if max(keepLeft, keepRight) < TownTraffic.need { return false }
                if keepLeft >= keepRight { new.append((i, q.lo, o - ac)) } else { new.append((i, o + ac, q.hi)) }
            }
            for (i, u, v) in new {
                rows[i]!.lo = u
                rows[i]!.hi = v
            }
            return true
        }
        // things that stand fast come first, then the cars at the kerb
        for i in items where [.post, .barrier, .stone, .signal, .bin, .lamp, .tree, .planter, .bench].contains(i.kind) && i.level == 0 {
            let p = TownTraffic.at(i)
            if !drive(p) || (i.kind == .lamp && i.sort & 7 != 1) { continue }
            let t = Float(i.turn) * .pi / 180, L = Float(max(i.long, 10)) / 200, w = Float(max(i.wide, 10)) / 200
            if !takes(p, headingVec(t), L + 0.1, w + 0.1) { skip.insert(i.id) }
            // The plan has railings of works in the middle of the roadway. One belongs at the edge of a pavement or an island.
            if i.kind == .barrier {
                let along = headingVec(t)
                let open = [-L, 0, L].allSatisfy { s in
                    (0..<8).allSatisfy { drive(p + along * s + headingVec(Float($0) * .pi / 4) * 1.1) }
                }
                if open {
                    skip.insert(i.id)
                    stray += 1
                }
            }
        }
        // no car stands round a tree, a lamp or a post: there the place stays empty
        var stands: [Int: [V2]] = [:]
        for i in items
        where [.post, .stone, .signal, .lamp, .tree, .planter, .bin].contains(i.kind) && i.level == 0
            && !(i.kind == .lamp && i.sort & 7 == 0) && !skip.contains(i.id)
        {
            let p = TownTraffic.at(i)
            stands[City.key(p, 8), default: []].append(p)
        }
        func clear(_ p: V2, _ f: V2) -> Bool {
            for x in -1...1 {
                for z in -1...1 {
                    for q in stands[City.key(p + V2(Float(x), Float(z)) * 8, 8)] ?? []
                    where abs(simd_dot(q - p, f)) < 2.6 && abs(simd_dot(q - p, perp(f))) < 1.12 { return false }
                }
            }
            return true
        }
        for i in items where i.kind == .slot {
            let k = i.sort & 15, up = i.sort & 64 != 0
            if !up && k != 9 && (i.sort & 48 == 0 || k >= 3) { bay(i, k) }
            if k == 9 || k == 4 || k == 5 {
                if !takes(TownTraffic.at(i), headingVec(Float(i.turn) * .pi / 180), Float(i.long) / 200, 0.9) { skip.insert(i.id) }
                continue
            }
            var h = Float(i.turn) * .pi / 180, p = TownTraffic.at(i)
            let wide = Float(max(i.wide, 160)) / 100, long = Float(max(i.long, 200)) / 100, square = i.sort & 48 != 0, first = slots.count
            // motorcycles stand side by side, square to the kerb; the others one to a place
            if k == 3 {
                let u = headingVec(h), n = max(1, min(Int(long / 1.05), 9)), side = up ? 0 : edge(p, perp(u))
                for j in 0..<n {
                    slots.append(
                        Slot(
                            p: p + u * ((Float(j) + 0.5) * long / Float(n) - long / 2), h: headingOf(perp(u) * (side >= 0 ? 1 : -1)) + 0.16,
                            id: slots.count, kind: 3, up: up))
                }
                if !takes(p, u, long / 2, 1.05) { slots.removeLast(slots.count - first) }
                continue
            }
            // 15 cm clear of the kerb
            if !square && !up {
                let r = perp(headingVec(h)), s = edge(p, r)
                if s != 0 {
                    let d = abs(s), want: Float = 1.07, by = clampf(d - want, -1.1, 1.1)
                    p += r * (s > 0 ? by : -by)
                }
            }
            if square {
                let f = headingVec(h), a = reach(p, f), b = reach(p, -f)
                if let q = a ?? b { p += (a != nil ? f : -f) * clampf(q - 2.35, -1.2, 1.2) }
            }
            // a step to the front or back is often enough
            let f0 = headingVec(h)
            if !clear(p, f0) {
                if let s = [Float(0.6), -0.6, 1.2, -1.2].first(where: { s in
                    clear(p + f0 * s, f0)
                        && !slots.suffix(60).contains {
                            dist($0.p, p + f0 * s) < 4.9 && abs(simd_dot(headingVec($0.h), f0)) > 0.9
                                && abs(simd_dot($0.p - p, perp(f0))) < 1.6
                        }
                }), !square {
                    p += f0 * s
                    nudged += 1
                } else {
                    blocked += 1
                    continue
                }
            }
            if !up && !takes(p, headingVec(h), min(long, 4.6) / 2, 0.98, over: 4.5) { continue }
            if up && what(p) == .house { continue }
            if wide < 1.7 { h += 0 }
            slots.append(Slot(p: p, h: h, id: slots.count, kind: k, up: up))
        }
        // too short or too narrow to be measured: one car's width in the middle
        for i in R.edges.indices where !R.edges[i].dead && rows[i] == nil {
            R.edges[i].half = 1.05
            R.edges[i].shift = slim[i] ?? 0
        }
        for (i, q) in rows {
            R.edges[i].half = (q.hi - q.lo) / 2
            R.edges[i].shift = (q.hi + q.lo) / 2
        }
        // a short piece on an open junction does not jump sideways: it keeps to the lanes of the longer one it goes on from
        func run(_ i: Int) -> Float { dist(R.nodes[R.edges[i].a].p, R.nodes[R.edges[i].b].p) }
        func way(_ i: Int) -> V2 { norm(R.nodes[R.edges[i].b].p - R.nodes[R.edges[i].a].p) }
        for i in rows.keys.filter({ run($0) < 14 }).sorted(by: { run($0) != run($1) ? run($0) > run($1) : $0 < $1 }) {
            let e = R.edges[i], d = way(i), L = run(i)
            var best = (L, -1)
            for n in [e.a, e.b] {
                for j in R.nodes[n].edges
                where j != i && !R.edges[j].dead && R.edges[j].half > 0 && R.edges[j].oneway == e.oneway && run(j) > best.0
                    && abs(simd_dot(way(j), d)) > 0.75
                { best = (run(j), j) }
            }
            if best.1 < 0 { continue }
            let o = R.edges[best.1], s = simd_dot(way(best.1), d) > 0 ? o.shift : -o.shift, lo = max(e.shift - e.half, s - o.half - 0.7),
                hi = min(e.shift + e.half, s + o.half + 0.7)
            if hi - lo > 2.1 {
                R.edges[i].half = (hi - lo) / 2
                R.edges[i].shift = (hi + lo) / 2
                continue
            }
            // on a square the widest gap may lie far to the side: is there roadway along the line of the longer one?
            let a = R.nodes[e.a].p, r = perp(d), n = max(2, Int(L / 0.6))
            func free(_ x: Float) -> Bool {
                (0...n).allSatisfy { k in
                    let c = a + d * (L * Float(k) / Float(n)) + r * x
                    return drive(c)
                        && !(-1...1).contains { u in
                            (-1...1).contains { v in
                                (stands[City.key(c + V2(Float(u), Float(v)) * 8, 8)] ?? []).contains { dist($0, c) < 0.35 }
                            }
                        }
                }
            }
            var best2: (Float, Float) = (0, 0), from: Float? = nil
            for k in 0...Int(o.half * 2 / 0.2) {
                let x = s - o.half + Float(k) * 0.2
                if free(x) {
                    if from == nil { from = x }
                    if x - from! > best2.1 - best2.0 { best2 = (from!, x) }
                } else {
                    from = nil
                }
            }
            if best2.1 - best2.0 > 2.1 {
                R.edges[i].half = (best2.1 - best2.0) / 2
                R.edges[i].shift = (best2.1 + best2.0) / 2
                led += 1
            }
        }
        // A one-way piece drawn over a street for both directions is the right-hand half of it, not all of it: its left lane was the one the others come along
        for i in rows.keys.sorted() where R.edges[i].oneway {
            let e = R.edges[i], d = way(i), r = perp(d), m = (R.nodes[e.a].p + R.nodes[e.b].p) / 2
            var best: (Float, Float, Float) = (0.9, 0, 0)
            for j in street.graph.near(m, 8) where j != i && !R.edges[j].dead && !R.edges[j].oneway && rows[j] != nil {
                let o = R.edges[j], u = way(j), a = R.nodes[o.a].p, s = simd_dot(m - a, u), c = a + u * s, al = abs(simd_dot(u, d))
                if al < best.0 || s < -1 || s > run(j) + 1 || abs(simd_dot(c - m, r)) > 1 { continue }
                let x = simd_dot(c + perp(u) * o.shift - m, r), lo = max(e.shift - e.half, x), hi = min(e.shift + e.half, x + o.half)
                if hi - lo > 2.1 { best = (al, lo, hi) }
            }
            if best.2 > best.1 {
                R.edges[i].half = (best.2 - best.1) / 2
                R.edges[i].shift = (best.2 + best.1) / 2
                halved += 1
            }
        }
        // and a few metres across an open junction have no width of their own: they lead from the lane before them to the lane after them
        for i in rows.keys.sorted() where R.edges[i].oneway && run(i) < 8 {
            let e = R.edges[i], g = R.nodes[e.a].group
            if g == 0 || R.nodes[e.b].group != g || R.nodes[e.a].edges.count != 2 || R.nodes[e.b].edges.count != 2 { continue }
            guard let p = R.nodes[e.a].edges.first(where: { $0 != i }), let q = R.nodes[e.b].edges.first(where: { $0 != i }),
                R.edges[p].oneway, R.edges[q].oneway, simd_dot(way(p), way(i)) < 0.75, simd_dot(way(i), way(q)) < 0.75
            else { continue }
            R.edges[i].shift = clampf((R.edges[p].shift + R.edges[q].shift) / 2, e.shift - e.half + 1, e.shift + e.half - 1)
            R.edges[i].half = min(e.half, 1.4)
        }
        // a street that only goes on does not lose a lane for a few metres and find it again, as long as two cars still pass each other there
        for i in rows.keys where !R.edges[i].oneway {
            let e = R.edges[i], n = Driver.offs(e).count
            func lanes(_ k: Int) -> Int {
                let o = R.nodes[k].edges
                return o.count == 2
                    ? o.filter { $0 != i && !R.edges[$0].oneway && rows[$0] != nil }.map { Driver.offs(R.edges[$0]).count }.max() ?? 0 : 0
            }
            if min(lanes(e.a), lanes(e.b)) > n && e.half / Float(n + 1) > 2.6 { more.append((i, n + 1)) }
        }
        for (i, n) in more { R.edges[i].lanes = n }
        // nobody parks right at the corner of a narrow street: who turns in needs the room
        func corner(_ s: Slot) -> Bool {
            let f = headingVec(s.h)
            return near(s.p).contains { i in
                let e = R.edges[i]
                if e.half > 2.1 || abs(simd_dot(way(i), f)) < 0.8 { return false }
                return [e.a, e.b].contains { n in
                    R.nodes[n].edges.filter { !R.edges[$0].dead }.count > 2
                        && dist(closestOnSeg(s.p - f * 2.1, s.p + f * 2.1, R.nodes[n].p).0, R.nodes[n].p) < 6
                }
            }
        }
        slots.removeAll { !$0.up && $0.kind != 3 && corner($0) }
        // what still stands where wheels run, at the edge of a very narrow lane or close to a junction, is left out as well
        func rolls(_ p: V2, _ f: V2, _ long: Float, _ wide: Float, _ gap: Float = 0.92) -> Bool {
            nearby(p).contains { i in
                let e = R.edges[i]
                if e.dead { return false }
                let a = R.nodes[e.a].p, L = dist(a, R.nodes[e.b].p)
                if L < 0.1 { return false }
                let d = (R.nodes[e.b].p - a) / L, r = perp(d), s = simd_dot(p - a, d), o = simd_dot(p - a, r),
                    ac = abs(simd_dot(f, r)) * long + abs(simd_dot(perp(f), r)) * wide
                return s >= 0 && s <= L && Driver.tracks(e).contains { abs($0 - o) < ac + gap }
            }
        }
        for i in items
        where [.post, .barrier, .stone, .signal, .bin, .lamp, .tree, .planter].contains(i.kind) && i.level == 0
            && !(i.kind == .lamp && i.sort & 7 != 1)
        {
            let p = TownTraffic.at(i)
            if rolls(p, headingVec(Float(i.turn) * .pi / 180), 0.14, 0.14) { skip.insert(i.id) }
        }
        slots.removeAll { rolls($0.p, headingVec($0.h), $0.kind == 3 ? 0.95 : 2.1, $0.kind == 3 ? 0.4 : 0.9, 1.2) }
        // the plan has places that end in a works fence, on a step or inside the next car: those stay empty. Bodies are 4.6 by 1.84 m
        func ends(_ s: Slot, _ l: Float, _ w: Float) -> [V2] {
            let f = headingVec(s.h) * l, r = perp(headingVec(s.h)) * w
            return [s.p + f + r, s.p + f - r, s.p - f - r, s.p - f + r]
        }
        func level(_ s: Slot) -> Bool {
            var lo = Float.infinity, hi = -Float.infinity
            for c in ends(s, 2.35, 0.95) {
                guard let k = what(c), k != .none, k != .house, k != .open, k != .water, k != .hedge, k != .flowerBed, k != .sport,
                    k != .cemetery, k != .gardenSteps, let h = high(c)
                else { return false }
                lo = min(lo, h)
                hi = max(hi, h)
            }
            return hi - lo < 0.6
        }
        func meet(_ a: Slot, _ b: Slot) -> Bool {
            dist(a.p, b.p) < 4.9
                && [headingVec(a.h), perp(headingVec(a.h)), headingVec(b.h), perp(headingVec(b.h))].allSatisfy { x in
                    let p = ends(a, 2.3, 0.92).map { simd_dot($0, x) }, q = ends(b, 2.3, 0.92).map { simd_dot($0, x) }
                    return p.min()! < q.max()! && q.min()! < p.max()!
                }
        }
        var stay: [Slot] = [], by: [Int: [Slot]] = [:]
        for s in slots {
            if s.kind != 3 {
                if !level(s) {
                    unfit += 1
                    continue
                }
                var hit = false
                for x in -1...1 {
                    for z in -1...1 {
                        if (by[City.key(s.p + V2(Float(x), Float(z)) * 8, 8)] ?? []).contains(where: { meet($0, s) }) { hit = true }
                    }
                }
                if hit {
                    unfit += 1
                    continue
                }
                by[City.key(s.p, 8), default: []].append(s)
            }
            stay.append(s)
        }
        slots = stay
        for i in slots.indices { slots[i].id = i }
    }
    /// how far it is from a place to the end of the roadway on either side; the nearer one, below zero on the left
    /// where the edge of a parking place is painted: measured from the kerb, beside the way the cars go
    private func bay(_ i: PlanItem, _ kind: Int) {
        let p = TownTraffic.at(i), u = headingVec(Float(i.turn) * .pi / 180), s = edge(p, perp(u))
        guard abs(s) > 0.3, let n = R.nearestEdge(p) else { return }
        let e = R.edges[n.0], out = perp(u) * (s > 0 ? 1 : -1), d = norm(R.nodes[e.b].p - R.nodes[e.a].p)
        let way = simd_dot(e.oneway ? d : perp(-out), u) > 0 ? u : -u
        bays.append(
            TownBay(
                id: i.id, kind: kind, foot: p + out * abs(s), way: way, out: out, wide: clampf(Float(i.wide) / 100, 1.8, 2.2),
                half: max(Float(i.long) / 200, 1) - 0.1))
    }
    private func edge(_ p: V2, _ r: V2) -> Float {
        let a = reach(p, r), b = reach(p, -r)
        if let a = a {
            if let b = b, b < a { return -b }
            return a
        }
        return b.map { -$0 } ?? 0
    }
    private func reach(_ p: V2, _ r: V2) -> Float? {
        if !drive(p) { return nil }
        var x: Float = 0
        while x < 3 {
            if !drive(p + r * x) { return x }
            x += 0.05
        }
        return nil
    }

    // MARK: lights
    private func signals(_ items: [PlanItem]) {
        let live = R.edges.indices.filter {
            !R.edges[$0].dead && R.nodes[R.edges[$0].a].group != R.nodes[R.edges[$0].b].group
                && (R.nodes[R.edges[$0].a].lights || R.nodes[R.edges[$0].b].lights)
        }
        let graph = City.town!.graph, lit = Set(live)
        for i in items where i.kind == .signal && !skip.contains(i.id) {
            let p = TownTraffic.at(i), h = Float(i.turn) * .pi / 180, d = headingVec(h)
            var best = (Float(1e9), -1, -1)
            for e in graph.near(p, 34) where lit.contains(e) {
                let E = R.edges[e]
                for n in [E.a, E.b] where R.nodes[n].lights {
                    let q = R.nodes[n].p, away = norm(R.nodes[n == E.a ? E.b : E.a].p - q)
                    if dist(p, q) > 34 { continue }
                    let line = q + away * clampf(simd_dot(p - q, away), 0, 40)
                    let c = dist(p, line) + dist(p, q) * 0.25 + (1 - simd_dot(away, d)) * 9 + (E.oneway && n == E.a ? 9 : 0)
                    if c < best.0 { best = (c, n, e) }
                }
            }
            if best.1 < 0 { continue }
            let E = R.edges[best.2], q = R.nodes[E.a].p, r = perp(norm(R.nodes[E.b].p - q)), side: Float = simd_dot(p - q, r) > 0 ? -1 : 1,
                w = i.sort & 2 != 0 ? headingOf(r * side) : nil
            if let w = w { look[i.id] = w }
            lights.append((p, h, best.1, best.2, i.sort & 1 != 0, w, high(p) ?? 0))
        }
        // stop lines, on the side of those who come
        for e in live {
            let E = R.edges[e]
            for n in [E.a, E.b] where R.nodes[n].lights && !(E.oneway && n == E.a) {
                let q = R.nodes[n].p, away = norm(R.nodes[n == E.a ? E.b : E.a].p - q),
                    s = (n == E.a ? city.setback[e].0 : city.setback[e].1) + City.stopBack, L = R.edgeLen(e)
                if s > L { continue }
                let c = q + away * s, right = perp(-away), mid = (n == E.b ? 1 : -1) * E.shift, half = max(E.half, 1.5)
                stops.append(
                    E.oneway || half < 2.4 ? (c + right * mid, -away, half + 0.2) : (c + right * (mid + half / 2), -away, half / 2))
            }
        }
    }

    // MARK: one at a time
    /// streets for both directions that are too narrow for two cars: pieces that follow each other are one stretch, and it takes cars from one end only at a time
    private func share() {
        var next = 0
        func follow(_ i: Int, _ start: Int, _ forth: Bool) {
            var e = i, n = start
            while true {
                let on = R.nodes[n].edges
                guard on.count == 2, let o = on.first(where: { $0 != e }), tight(o), R.edges[o].stretch < 0 else { return }
                R.edges[o].stretch = next
                R.edges[o].along = (forth ? R.edges[o].a : R.edges[o].b) == n
                n = R.other(o, n)
                e = o
            }
        }
        for i in R.edges.indices where tight(i) && R.edges[i].stretch < 0 {
            R.edges[i].stretch = next
            R.edges[i].along = true
            follow(i, R.edges[i].b, true)
            follow(i, R.edges[i].a, false)
            next += 1
        }
        R.inside = Array(repeating: [0, 0], count: next)
    }
    private func tight(_ i: Int) -> Bool {
        let e = R.edges[i]
        return !e.dead && !e.oneway && e.half > 0 && e.half < 2.4
    }
}

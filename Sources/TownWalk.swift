import simd
import Foundation

/// Where people walk in a real town: its pavements, squares and passages as the plan has them, and over a street only where it is marked, or where the street is a lane.
final class TownWalk {
    // kind: 0 pavement, 1 marked crossing, 2 across a lane. Node and edge identify the lights.
    struct Way { var to: Int, wide: Float, kind: UInt8, node = -1, edge = -1, garden = false }
    let p: [V2]
    private(set) var at: [[Way]]
    private var cells: [Int: [(Int, Int)]] = [:]
    private(set) var metres: Float = 0, isles = 0, kerbs = 0
    static let cell: Float = 24
    var taken: ((V2) -> Bool)?
    private let what: (V2) -> Ground?
    private var free: [Int: (Float, Float)] = [:]
    private(set) var starts: [Int: [Int]] = [:]
    private var gardenCells: [Int: [(Int, Int)]] = [:]

    init(
        _ f: PlanFile, _ R: Roads, _ lights: [(p: V2, h: Float, node: Int, edge: Int, cars: Bool, walkers: Float?, y: Float)],
        low: Bool = false, fits: ((V2, V2) -> Bool)? = nil, what: @escaping (V2) -> Ground?
    ) {  // low: the paths of the river bank. fits: can one walk straight from one to the other?
        self.what = what
        p = f.stops.map { V2(Float(Double($0.p.x) / 1000), Float(Double($0.p.y) / 1000)) }
        at = Array(repeating: [], count: p.count)
        let
            foot: Set<Ground> =
                low
                ? [
                    .walk, .square, .mixed, .isle, .stairs, .setts, .sand, .lawn, .yard, .quay, .road, .cross, .gardenSteps, .flowerBed,
                    .cemetery, .sport
                ]
                : [.walk, .square, .mixed, .isle, .stairs, .setts, .sand, .lawn, .yard, .flowerBed, .sport, .cemetery, .gardenSteps],
            drive: Set<Ground> = low ? [] : [.road, .cross]
        var lit: [Int: [Int]] = [:]
        for (i, l) in lights.enumerated() where R.nodes[l.node].lights { lit[City.key(l.p, 20), default: []].append(i) }
        // The garden avenues and their gate links carry the same flag as private yards.
        let gardens = !low && f.wholeSixth
        for e in f.paths
        where e.flags & PlanPath.door == 0 && (gardens || e.flags & PlanPath.yard == 0) && (f.stops[e.a].level < 0) == low
            && (f.stops[e.b].level < 0) == low
        {
            let a = p[e.a], b = p[e.b], L = dist(a, b)
            if L < 0.05 { continue }
            let n = max(2, Int(L))
            let inner = e.flags & PlanPath.yard != 0
            var road = 0, bad = false, garden = false
            for k in 0...n {
                guard let g = what(mix2(a, b, Float(k) / Float(n))) else {
                    if low && (k == 0 || k == n) { continue }
                    bad = true
                    break
                }
                if inner {
                    if g == .yard {
                        bad = true
                        break
                    }
                    if [.lawn, .sand, .stairs, .gardenSteps, .sport, .cemetery, .flowerBed].contains(g) { garden = true }
                }
                if drive.contains(g) {
                    road += 1
                } else if !foot.contains(g) {
                    bad = true
                    break
                }
            }
            if bad || (inner && !garden && e.flags & PlanPath.gate == 0) || fits?(a, b) == false { continue }
            let marked = e.flags & PlanPath.crossing != 0, across = marked || e.flags & PlanPath.unmarked != 0 || road * 4 > n
            if across && !marked && L > 8 { continue }
            // Short unmarked links can join several traffic islands into a route across a boulevard.
            if gardens && across && !marked && (what(a) == .isle || what(b) == .isle) { continue }
            // nobody balances along the kerb between two lanes
            if !across && e.wide < 80 && L > 3 {
                var on = 0
                for k in 0...n where what(mix2(a, b, Float(k) / Float(n))) == .isle { on += 1 }
                if on * 2 > n {
                    kerbs += 1
                    continue
                }
            }
            var w = Way(to: e.b, wide: Float(e.wide) / 100, kind: marked ? 1 : (across ? 2 : 0))
            // The same flags also occur in the gardens south of rue Auguste-Comte.
            if gardens && inner && a.x > 990 && a.x < 1600 && a.y > 780 && a.y < 1325 { w.garden = true }
            if marked {
                let c = (a + b) / 2
                var best: (Float, Int) = (13, -1)
                let x = Int(floor(c.x / 20)), z = Int(floor(c.y / 20))
                for i in x - 1...x + 1 {
                    for j in z - 1...z + 1 {
                        for k in lit[City.key(V2(Float(i) * 20 + 1, Float(j) * 20 + 1), 20)] ?? [] {
                            let d = min(dist(lights[k].p, a), dist(lights[k].p, b), dist(lights[k].p, c))
                            if d < best.0 { best = (d, k) }
                        }
                    }
                }
                if best.1 >= 0 {
                    w.node = lights[best.1].node
                    w.edge = lights[best.1].edge
                }
            }
            at[e.a].append(w)
            w.to = e.a
            at[e.b].append(w)
        }
        // pieces without a crossing that hang together out on the roadway and lead further than over a lane: nobody walks there
        var over: [Int: Bool] = [:]
        func out(_ s: Int) -> Bool {
            if let o = over[s] { return o }
            let o = what(p[s]).map { drive.contains($0) } ?? false
            over[s] = o
            return o
        }
        var met = Set<Int>()
        for s in p.indices where !met.contains(s) && out(s) && at[s].contains(where: { $0.kind == 2 }) {
            var q = [s], i = 0, ends = [p[s]]
            met.insert(s)
            while i < q.count {
                for w in at[q[i]] where w.kind == 2 {
                    ends.append(p[w.to])
                    if out(w.to), met.insert(w.to).inserted { q.append(w.to) }
                }
                i += 1
            }
            if !ends.contains(where: { a in ends.contains { dist(a, $0) > 13 } }) { continue }
            for k in q {
                for w in at[k] where w.kind == 2 { at[w.to].removeAll { $0.kind == 2 && $0.to == k } }
                at[k].removeAll { $0.kind == 2 }
            }
        }
        // a kerb island of a few metres that one could only step onto and back again from the same pavement is no way either: people got caught there behind its post
        var part = [Int](repeating: -1, count: p.count), long: [Float] = [], signed: [Bool] = [], members: [[Int]] = []
        for s in p.indices where part[s] < 0 && !at[s].isEmpty {
            let id = long.count
            var q = [s], i = 0, L: Float = 0, m = false
            part[s] = id
            while i < q.count {
                for w in at[q[i]] where w.kind != 2 {
                    L += dist(p[q[i]], p[w.to]) / 2
                    if w.kind == 1 { m = true }
                    if part[w.to] < 0 {
                        part[w.to] = id
                        q.append(w.to)
                    }
                }
                i += 1
            }
            long.append(L)
            signed.append(m)
            members.append(q)
        }
        for id in long.indices where long[id] < 9 && !signed[id] {
            var to = Set<Int>()
            for k in members[id] { for w in at[k] where w.kind == 2 { to.insert(part[w.to]) } }
            if to.count > 1 { continue }
            for k in members[id] {
                for w in at[k] { at[w.to].removeAll { $0.to == k } }
                at[k] = []
            }
            isles += 1
        }
        // small loose ends are nobody's way
        var seen = [Bool](repeating: false, count: p.count)
        for s in p.indices where !seen[s] && !at[s].isEmpty {
            var q = [s], i = 0, L: Float = 0
            seen[s] = true
            while i < q.count {
                for w in at[q[i]] {
                    L += dist(p[q[i]], p[w.to]) / 2
                    if !seen[w.to] {
                        seen[w.to] = true
                        q.append(w.to)
                    }
                }
                i += 1
            }
            if L < 120 { for k in q { at[k] = [] } } else { metres += L }
        }
        for a in p.indices where !at[a].isEmpty {
            starts[TownPaths.key(p[a]), default: []].append(a)
            for (k, w) in at[a].enumerated() where w.kind == 0 && a < w.to {
                let L = dist(p[a], p[w.to]), n = max(1, Int(L / 8))
                var last = Int.min
                for j in 0...n {
                    let c = City.key(mix2(p[a], p[w.to], Float(j) / Float(n)), TownWalk.cell)
                    if c != last {
                        cells[c, default: []].append((a, k))
                        if w.garden { gardenCells[c, default: []].append((a, k)) }
                        last = c
                    }
                }
            }
        }
    }

    /// the nearest place on a pavement
    func spot(_ q: V2) -> V2 {
        var best = q, bd = Float.infinity
        for r in 0..<60 {
            if Float(r - 1) * TownWalk.cell > bd { break }
            for x in -r...r {
                for z in -r...r where max(abs(x), abs(z)) == r {
                    for (a, k) in cells[City.key(q + V2(Float(x), Float(z)) * TownWalk.cell, TownWalk.cell)] ?? [] {
                        let c = closestOnSeg(p[a], p[at[a][k].to], q).0, d = dist(c, q)
                        if d < bd {
                            bd = d
                            best = c
                        }
                    }
                }
            }
        }
        return best
    }
    /// somewhere on a pavement about there, and the piece it lies on
    func any(_ q: V2, _ g: inout RNG) -> (V2, Int, Int)? {
        guard let l = cells[City.key(q, TownWalk.cell)], !l.isEmpty else { return nil }
        var (a, k) = l[g.i(l.count)]
        for _ in 0..<3 where at[a][k].wide < 1 { (a, k) = l[g.i(l.count)] }
        return on(a, k, &g)
    }

    private func on(_ a: Int, _ k: Int, _ g: inout RNG) -> (V2, Int, Int) {
        let b = at[a][k].to, forth = g.chance(0.5)
        return (mix2(p[a], p[b], g.r(0.05, 0.95)), forth ? a : b, forth ? b : a)
    }
    static func openGarden(_ hour: Float) -> Bool { hour >= 7.5 && hour < 21.5 }

    static func visitors(_ cells: Int, _ hour: Float, _ rain: Float) -> Int {
        guard openGarden(hour) else { return 0 }
        return Int(Float(min(32, cells * 3)) * (1 - rain * 0.7))
    }

    func garden(_ i: Int, _ j: Int) -> Bool {
        !gardenCells.isEmpty && i >= 0 && way(i, j)?.garden == true
    }

    // Draw from the nearby paths themselves. Street samples strongly favour the shops beyond the gates.
    func gardenNear(_ c: V2) -> [Int] {
        guard !gardenCells.isEmpty else { return [] }
        var nearby: [Int] = []
        for x in -4...4 {
            for z in -4...4 {
                let cell = City.key(c + V2(Float(x), Float(z)) * TownWalk.cell, TownWalk.cell)
                if let ways = gardenCells[cell], ways.contains(where: { dist(p[$0.0], c) < 80 }) { nearby.append(cell) }
            }
        }
        return nearby
    }

    func inGarden(_ nearby: [Int], _ g: inout RNG) -> (V2, Int, Int) {
        let (a, k) = g.pick(gardenCells[g.pick(nearby)]!)
        return on(a, k, &g)
    }

    func nearest(_ q: V2, limit: Float = 9) -> (a: Int, b: Int, foot: V2)? {
        var best = limit, result: (Int, Int, V2)?
        for x in -1...1 {
            for z in -1...1 {
                let k = City.key(q + V2(Float(x), Float(z)) * TownWalk.cell, TownWalk.cell)
                for (a, i) in cells[k] ?? [] {
                    let b = at[a][i].to, foot = closestOnSeg(p[a], p[b], q).0, d = dist(foot, q)
                    if d < best {
                        best = d
                        result = dist(p[a], foot) < dist(p[b], foot) ? (a, b, foot) : (b, a, foot)
                    }
                }
            }
        }
        return result
    }

    func way(_ a: Int, _ b: Int) -> Way? { at.indices.contains(a) ? at[a].first { $0.to == b } : nil }
    private func next(_ from: Int, _ n: Int, _ hour: Float, _ g: inout RNG) -> Int {
        var best = from, bw: Float = -1
        let d = norm(p[n] - p[from])
        for w in at[n] where !w.garden || TownWalk.openGarden(hour) {
            var v = g.f() * (w.to == from ? 0.01 : (w.kind == 0 ? (w.wide < 1 ? 0.35 : 1) : (w.kind == 1 ? 0.6 : 0.03)))
            if w.kind == 0 && w.to != from { v *= 0.6 + 0.6 * max(0, simd_dot(d, norm(p[w.to] - p[n]))) }
            if v > bw {
                bw = v
                best = w.to
            }
        }
        return best
    }

    /// how far one may keep to the left and to the right of a piece of pavement without stepping off it: measured when the piece is first walked on
    private func sides(_ a: Int, _ b: Int, _ w: Way) -> (Float, Float) {
        let k = a * p.count + b
        if let r = free[k] { return r }
        let room = clampf(w.wide / 2 - 0.5, 0, 1.1)
        var r = (-room, room)
        if w.kind == 0 {
            let L = dist(p[a], p[b]), d = norm(p[b] - p[a]), n = max(2, min(Int(L / 0.8), 40))
            let r0 = perp(d), step = L / Float(n)
            func bad(_ o: Float) -> Int {
                var m = 0
                for i in 0...n {
                    let c: V2 = p[a] + d * (step * Float(i)) + r0 * o
                    let g: Ground? = what(c)
                    if g == .road || g == .house || g == .hedge || g == .water || g == nil || taken?(c) == true { m += 1 }
                }
                return m
            }
            let os: [Float] = (-8...8).map { Float($0) * 0.2 }
            let c: [Int] = os.map { bad($0) }
            let least: Int = c.min()!
            var best = (0, -1, Float(9))
            var i = 0
            while i < os.count {
                if c[i] > least {
                    i += 1
                    continue
                }
                var j = i
                while j + 1 < os.count && c[j + 1] <= least { j += 1 }
                let off: Float = max(0, max(os[i], -os[j]))
                let nearer = off < best.2 - 0.01, same = abs(off - best.2) < 0.01
                if nearer || (same && j - i > best.1 - best.0) { best = (i, j, off) }
                i = j + 1
            }
            let lo: Float = os[best.0], hi: Float = os[best.1], gap: Float = hi - lo > 0.7 ? 0.3 : (hi - lo) / 2
            let l: Float = lo + gap, h: Float = hi - gap
            r = (max(l, min(-room, h)), min(h, max(room, l)))
        }
        free[k] = r
        return r
    }

    /// for tests: what a person on the roadway is doing there
    func kind(_ q: Ped) -> String {
        let (a, b) = q.way
        guard a >= 0, let w = way(a, b) else { return "without a way" }
        let off = dist(closestOnSeg(p[a], p[b], q.pos).0, q.pos)
        return w.kind == 0
            ? "off a pavement" : (w.kind == 2 ? "over a lane" : (off < w.wide / 2 + 0.5 ? "beside the stripes" : "far from the stripes"))
    }

    func tell(_ q: Ped) -> String {
        let (a, b) = q.way
        guard a >= 0 else { return "-" }
        let w = way(a, b)
        return String(
            format: "%.2f, %.2f -> %.2f, %.2f wide %.2f, kind %d, keeps %.2f...%.2f, his side %.2f, waits %.1f", p[a].x, p[a].y, p[b].x,
            p[b].y, w?.wide ?? -1, Int(w?.kind ?? 9), free[a * p.count + b]?.0 ?? 0, free[a * p.count + b]?.1 ?? 0, q.aside, q.near.1)
    }
    func stroll(_ q: Ped, _ g: Game, _ dt: Float) {
        if q.block < 0 || q.way.0 < 0 {
            let s = spot(q.pos)
            var b = (Float(1e9), -1, -1)
            for x in -1...1 {
                for z in -1...1 {
                    for (a, k) in cells[City.key(s + V2(Float(x), Float(z)) * TownWalk.cell, TownWalk.cell)] ?? [] {
                        let d = dist(closestOnSeg(p[a], p[at[a][k].to], s).0, s)
                        if d < b.0 { b = (d, a, at[a][k].to) }
                    }
                }
            }
            if b.1 < 0 {
                q.state = .stand
                return
            }
            q.way = q.dir > 0 ? (b.1, b.2) : (b.2, b.1)
            q.block = 0
            q.near = (1e9, 0)
        }
        let (a, b) = q.way, w = way(a, b), d = norm(p[b] - p[a]), room = w.map { sides(a, b, $0) } ?? (-0.2, 0.2),
            tgt = p[b] + perp(d) * mix(room.0, room.1, (q.aside + 1) / 2), left = dist(q.pos, tgt)
        if left < 0.55 || simd_dot(q.pos - tgt, d) > 0 && left < 2 {
            q.way = (b, next(a, b, g.sky.hour, &g.rng))
            q.near = (1e9, 0)
            return
        }
        // at the kerb: wait for the light, or for cars that will not stop any more
        if let w = w, w.kind > 0, dist(q.pos, p[a]) < 1.5, q.near.1 < 26 {
            var hold = false
            if w.node >= 0 {
                hold = g.lightState(w.node, w.edge) != 2
            } else {
                let c = (p[a] + p[b]) / 2
                hold = q.near.1 < 5 && g.vehicles.contains { dist($0.pos, c) < 16 && len($0.vel) > 2.5 && simd_dot($0.vel, c - $0.pos) > 0 }
            }
            if hold {
                q.near.1 += dt
                q.speed = damp(q.speed, 0, 10, dt)
                return
            }
        }
        // whoever gets no further turns round
        if left < q.near.0 - 0.25 {
            q.near = (left, 0)
        } else {
            q.near.1 += dt
            if q.near.1 > (w?.kind ?? 0 > 0 ? 34 : 4) {
                q.way = (b, a)
                q.near = (1e9, 0)
                q.aside = -q.aside
                return
            }
        }
        // back to one's own line, not straight for its end
        var v = norm(tgt - q.pos)
        if w?.kind == 0 {
            let L = dist(p[a], p[b]), o = tgt - p[b], s = clampf(simd_dot(q.pos - p[a], d) + 1.6, 0, L)
            v = norm(p[a] + d * s + o - q.pos)
        }
        for o in g.peds where o !== q && simd_distance_squared(o.pos, q.pos) < 1.2 {
            v = norm(v + norm(q.pos - o.pos) * 0.8 + perp(v) * 0.35)
        }
        q.move(v, w?.kind ?? 0 > 0 ? max(q.pace, 1.35) : q.pace, g, dt)
    }

    /// the round of a block without the parts that run through houses or beyond the known ground: the longest free piece, there and back
    static func open(_ l: [V2], _ what: (V2) -> Ground?) -> [V2] {
        let n = l.count
        if n < 3 { return [] }
        let free: [Bool] = l.indices.map { i in
            let a = l[i], b = l[(i + 1) % n], k = max(1, Int(dist(a, b) / 0.7))
            return !(0...k).contains {
                let g = what(mix2(a, b, Float($0) / Float(k)))
                return g == nil || g == .house || g == Ground.none || g == .open || g == .hedge || g == .water
            }
        }
        if !free.contains(false) { return l }
        var best = (0, 0, Float(0))
        for s in 0..<n where free[s] && !free[(s + n - 1) % n] {
            var e = s, L: Float = 0
            while free[e % n] && e - s < n {
                L += dist(l[e % n], l[(e + 1) % n])
                e += 1
            }
            if L > best.2 { best = (s, e - s, L) }
        }
        if best.2 < 12 { return [] }
        var r = (0...best.1).map { l[(best.0 + $0) % n] }
        r += r.dropFirst().dropLast().reversed()
        if r.count < 3 { r.append(mix2(r[0], r[1], 0.5)) }
        return r
    }
}

extension TownWalk {
    // The way to a safe spot may itself be blocked. Search both sides of each obstruction.
    func nearbyPavements(_ centre: V2, within radius: Float) -> [V2] {
        var points = Set<V2>(), seen = Set<Int>()
        let r = Int(ceil(radius / Self.cell)) + 1
        for x in -r...r {
            for z in -r...r {
                let key = City.key(centre + V2(Float(x), Float(z)) * Self.cell, Self.cell)
                for (a, k) in cells[key] ?? [] {
                    let edge = at[a][k]
                    guard !edge.garden, seen.insert(a * p.count + edge.to).inserted else { continue }
                    let u = p[a], v = p[edge.to], q = closestOnSeg(u, v, centre).0
                    guard dist(q, centre) <= radius else { continue }
                    points.insert(q)
                    for end in [u, v] {
                        let n = Int(ceil(dist(q, end) / 0.4))
                        for i in 0..<n {
                            let s = mix2(q, end, Float(i + 1) / Float(n))
                            if dist(s, centre) > radius { break }
                            points.insert(s)
                        }
                    }
                }
            }
        }
        return points.sorted { dist($0, centre) < dist($1, centre) }
    }
}

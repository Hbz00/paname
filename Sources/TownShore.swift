import simd
import Foundation

/// The river bank as a place for people: its own walking map, the ramps and stairs that lead down to it, who sees whom between the bank, the bridges and the street above.
/// The plan only sketches these paths: at the stairs and beside the ramps they run through walls. So each is walked once over the finished ground, and where a step is too high a way round is looked for on a fine grid.
final class TownShore {
    private(set) var p: [V2] = [], y: [Float] = [], at: [[(to: Int, far: Float)]] = [], links: [(low: Int, top: V2)] = [], walk: TownWalk!
    private let step: (V2, Float) -> Float?
    /// for tests: what became of the paths of the bank and of the ways down to it
    private(set) var tale = ""
    private typealias Map = (far: [Float], next: [Int])

    /// step: how high one stands there who comes from a place at this height; nil where nobody can stand. bed: how high the bank lies, whatever is above it
    init(
        _ f: PlanFile, _ roads: Roads, what: @escaping (V2) -> Ground?, bed: @escaping (V2) -> Float?,
        step s: @escaping (V2, Float) -> Float?
    ) {
        step = s
        var id: [Int: Int] = [:]
        func node(_ i: Int, _ h: Float) -> Int {
            if let k = id[i] { return k }
            p.append(V2(Float(Double(f.stops[i].p.x) / 1000), Float(Double(f.stops[i].p.y) / 1000)))
            y.append(h)
            at.append([])
            id[i] = p.count - 1
            return p.count - 1
        }
        func place(_ i: Int) -> V2 { V2(Float(Double(f.stops[i].p.x) / 1000), Float(Double(f.stops[i].p.y) / 1000)) }
        // the ways down first: their lower end is where one still stands at the height of the street
        for e in f.paths where (f.stops[e.a].level < 0) != (f.stops[e.b].level < 0) {
            let l = f.stops[e.a].level < 0 ? e.a : e.b, t = place(l == e.a ? e.b : e.a), h = City.ground(t)
            let k = node(l, dist(place(l), t) < 1 ? h : bed(place(l)) ?? h)
            links.append((k, t))
        }
        var low: [(Int, Int)] = [], fine = 0, round = 0, lost = 0, good = Set<Int>()
        for (i, e) in f.paths.enumerated()
        where f.stops[e.a].level < 0 && f.stops[e.b].level < 0 && e.flags & (PlanPath.door | PlanPath.yard) == 0 {
            guard let u = bed(place(e.a)), let v = bed(place(e.b)) else {
                lost += 1
                continue
            }
            low.append((node(e.a, u), node(e.b, v)))
            good.insert(i)
        }
        func join(_ a: Int, _ b: Int) {
            let d = dist(p[a], p[b])
            if d < 0.01 && a == b { return }
            at[a].append((b, d))
            at[b].append((a, d))
        }
        // Search independent detours together, then number the new bends in plan order.
        let places = p, levels = y, pairs = low
        let paths = Many.map(pairs.count, part: 1) { [self] i -> [(V2, Float)]? in
            let (a, b) = pairs[i]
            if dist(places[a], places[b]) < 0.05 || straight(places[a], levels[a], places[b], levels[b]) { return [] }
            return around(places[a], levels[a], places[b], levels[b])
        }
        for (i, pair) in pairs.enumerated() {
            let (a, b) = pair
            if paths[i]?.isEmpty == true {
                join(a, b)
                fine += 1
                continue
            }
            guard let w = paths[i] else {
                lost += 1
                continue
            }
            round += 1
            var last = a
            for (q, h) in w {
                p.append(q)
                y.append(h)
                at.append([])
                join(last, p.count - 1)
                last = p.count - 1
            }
            join(last, b)
        }
        links.removeAll { at[$0.low].isEmpty }
        walk = TownWalk(
            f, roads, [], low: true,
            fits: { [unowned self] a, b in
                guard let u = bed(a), let v = bed(b) else { return false }
                return self.straight(a, u, b, v)
            }, what: what)
        var part = [Int](repeating: -1, count: p.count), long: [Float] = []
        for s in p.indices where part[s] < 0 && !at[s].isEmpty {
            var q = [s], i = 0, L: Float = 0
            part[s] = long.count
            while i < q.count {
                for w in at[q[i]] {
                    L += w.far / 2
                    if part[w.to] < 0 {
                        part[w.to] = long.count
                        q.append(w.to)
                    }
                }
                i += 1
            }
            long.append(L)
        }
        tale =
            "ways on the bank: \(fine) pieces as in the plan, \(round) led round a wall, \(lost) lost; \(Int(walk.metres)) m to stroll on; islands "
            + long.enumerated().filter { $0.1 > 30 }.map { q in
                String(format: "%.0f m with ", q.1)
                    + links.filter { part[$0.low] == q.0 }.map { String(format: "%.0f,%.0f", $0.top.x, $0.top.y) }.joined(separator: " ")
            }.joined(separator: "; ")
    }

    /// can one walk straight from a to b, step by step?
    private func straight(_ a: V2, _ ya: Float, _ b: V2, _ yb: Float) -> Bool {
        let n = max(1, Int((dist(a, b) / 0.25).rounded(.up)))
        var h = ya
        for k in 1...n {
            guard let u = step(mix2(a, b, Float(k) / Float(n)), h), abs(u - h) < 0.5 else { return false }
            h = u
        }
        return abs(h - yb) < 0.6
    }
    /// a way round what lies between two places, on a grid of 40 cm. It keeps off walls where there is room
    private func around(_ a: V2, _ ya: Float, _ b: V2, _ yb: Float) -> [(V2, Float)]? {
        let c: Float = 0.4, room: Float = 26, lo = simd_min(a, b) - room, hi = simd_max(a, b) + room, w = Int((hi.x - lo.x) / c) + 1,
            h = Int((hi.y - lo.y) / c) + 1
        func P(_ k: Int) -> V2 { a + V2(Float(k % w - ox), Float((k / w) % h - oz)) * c }
        let ox = Int((a.x - lo.x) / c), oz = Int((a.y - lo.y) / c)
        var cost = [Float](repeating: .infinity, count: w * h * 2), high = [Float](repeating: 0, count: w * h * 2),
            from = [Int32](repeating: -1, count: w * h * 2), heap: [(Float, Int)] = []
        func push(_ x: (Float, Int)) {
            heap.append(x)
            var i = heap.count - 1
            while i > 0 {
                let q = (i - 1) / 2
                if heap[i].0 < heap[q].0 {
                    heap.swapAt(q, i)
                    i = q
                } else {
                    break
                }
            }
        }
        func pop() -> (Float, Int) {
            let r = heap[0], l = heap.removeLast()
            if !heap.isEmpty {
                heap[0] = l
                var i = 0
                while true {
                    var m = i
                    let s = 2 * i + 1
                    if s < heap.count && heap[s].0 < heap[m].0 { m = s }
                    if s + 1 < heap.count && heap[s + 1].0 < heap[m].0 { m = s + 1 }
                    if m == i { break }
                    heap.swapAt(m, i)
                    i = m
                }
            }
            return r
        }
        // two floors: whoever stands near the height of the bank is in the lower one
        let split = (ya + yb) / 2
        func floor(_ u: Float) -> Int { abs(ya - yb) < 1.5 ? 0 : (u < split ? 0 : 1) }
        let s = oz * w + ox + floor(ya) * w * h
        cost[s] = 0
        high[s] = ya
        push((dist(a, b), s))
        var looked = 0
        while !heap.isEmpty && looked < 60000 {
            let (f, k) = pop(), q = P(k), u = high[k]
            if f > cost[k] + dist(q, b) + 0.01 { continue }
            looked += 1
            if dist(q, b) < 0.6 && abs(u - yb) < 0.7 {
                var o: [(V2, Float)] = [], n = k, i = 0
                while n != s {
                    if i % 2 == 0 { o.append((P(n), high[n])) }
                    n = Int(from[n])
                    i += 1
                }
                return o.reversed()
            }
            let x = k % w, z = (k / w) % h
            for dx in -1...1 {
                for dz in -1...1 where (dx != 0 || dz != 0) && x + dx >= 0 && x + dx < w && z + dz >= 0 && z + dz < h {
                    let e = V2(Float(dx), Float(dz)) * c, half = step(q + e * 0.5, u)
                    guard let m = half, abs(m - u) < 0.4, let v = step(q + e, m), abs(v - m) < 0.4 else { continue }
                    var tight: Float = 0
                    for o in [V2(0.38, 0), V2(-0.38, 0), V2(0, 0.38), V2(0, -0.38)]
                    where step(q + e + o, v).map({ abs($0 - v) > 0.55 }) ?? true { tight += 0.7 }
                    let n = (z + dz) * w + x + dx + floor(v) * w * h, g = cost[k] + len(e) * (1 + tight)
                    if g < cost[n] {
                        cost[n] = g
                        high[n] = v
                        from[n] = Int32(k)
                        push((g + dist(q + e, b), n))
                    }
                }
            }
        }
        return nil
    }

    /// the piece of a way nearest to a place at this height, and how far off it is
    private func piece(_ q: V2, _ h: Float) -> (Int, Int, V2)? {
        var b: (Float, Int, Int, V2)? = nil
        for i in p.indices where abs(p[i].x - q.x) < 90 && abs(p[i].y - q.y) < 90 {
            for w in at[i] where w.to > i || w.far > 90 {
                let c = closestOnSeg(p[i], p[w.to], q).0, d = dist(c, q)
                if d > (b?.0 ?? .infinity) { continue }
                let t = w.far > 0.01 ? dist(p[i], c) / w.far : 0, v = d + max(0, abs(mix(y[i], y[w.to], t) - h) - 0.7) * 12
                if v < b?.0 ?? .infinity { b = (v, i, w.to, c) }
            }
        }
        return b.map { ($0.1, $0.2, $0.3) }
    }
    /// a path of the bank may cross the edge of a street above: whoever is on it there goes on along it
    func on(_ q: V2, _ h: Float) -> Bool {
        guard let (i, k, c) = piece(q, h), dist(c, q) < 1.2 else { return false }
        let L = dist(p[i], p[k])
        return abs(mix(y[i], y[k], L > 0.01 ? dist(p[i], c) / L : 0) - h) < 0.7
    }
    /// how far every place of the bank is from b, and the next one on the way there
    private func map(_ b: V2, _ h: Float) -> Map {
        var far = [Float](repeating: .infinity, count: p.count), next = [Int](repeating: -1, count: p.count)
        guard let (s, t, q) = piece(b, h) else { return (far, next) }
        far[s] = dist(p[s], q) + dist(q, b)
        far[t] = dist(p[t], q) + dist(q, b)
        var open = [s, t]
        while let k = open.indices.min(by: { far[open[$0]] < far[open[$1]] }) {
            let n = open.remove(at: k), d = far[n]
            for w in at[n] {
                let e = d + w.far
                if e < far[w.to] - 1e-4 {
                    if !open.contains(w.to) { open.append(w.to) }
                    far[w.to] = e
                    next[w.to] = n
                }
            }
        }
        return (far, next)
    }
    private func line(_ m: Map, _ s: Int) -> [V2] {
        var o = [p[s]], n = s, k = 0
        while m.next[n] >= 0, k < 4000 {
            n = m.next[n]
            o.append(p[n])
            k += 1
        }
        return o
    }
    /// a way for people when one end or both lie on the bank: along it, and up or down where there is a ramp or a flight of steps. da, db: is that end down there? `street`: a way along the streets
    func way(_ a: V2, _ ya: Float, _ da: Bool, _ b: V2, _ yb: Float, _ db: Bool, street: (V2, V2) -> [V2]?) -> [V2]? {
        let none: Map = ([], []), A = da ? map(a, ya) : none, B = db ? map(b, yb) : none, slow: Float = 1.3
        // on to the path first, then along it: whoever cuts across from beside it ends up on the wrong side of a wall
        let own = da ? piece(a, ya) : nil, start: [V2] = own.map { dist($0.2, a) > 0.6 ? [a, $0.2] : [a] } ?? [a]
        if da && db {
            var best = Float.infinity, first: Int? = nil, over: (Int, Int)? = nil
            if let (s, t, _) = own {
                let u: Float = B.far[s] + dist(a, p[s]), v: Float = B.far[t] + dist(a, p[t])
                if min(u, v) < .infinity {
                    best = min(u, v)
                    first = u < v ? s : t
                }
            }
            for (i, l) in links.enumerated() where A.far[l.low] < .infinity {
                for (j, r) in links.enumerated() where i != j && B.far[r.low] < .infinity {
                    let w: Float = A.far[l.low] + B.far[r.low] + dist(l.top, r.top) * slow
                    if w < best - 5 {
                        best = w
                        over = (i, j)
                    }
                }
            }
            if let (i, j) = over {
                var o = start
                o += line(A, links[i].low).reversed()
                o += street(links[i].top, links[j].top) ?? [links[i].top, links[j].top]
                o += line(B, links[j].low)
                o.append(b)
                return o
            }
            return first.map {
                var o = start
                o += line(B, $0)
                o.append(b)
                return o
            }
        }
        var best = Float.infinity, at: Int? = nil
        for (i, l) in links.enumerated() {
            let x: Float = da ? A.far[l.low] : dist(l.top, a) * slow, y: Float = db ? B.far[l.low] : dist(l.top, b) * slow
            if x + y < best {
                best = x + y
                at = i
            }
        }
        guard let i = at else { return nil }
        let l = links[i]
        if da {
            var o = start
            o += line(A, l.low).reversed()
            o.append(l.top)
            if let s = street(l.top, b) { o += s.dropFirst() } else { o.append(b) }
            return o
        }
        var o: [V2] = street(a, l.top) ?? [a, l.top]
        o += line(B, l.low)
        o.append(b)
        return o
    }
}
extension Town {
    /// is somebody at this height down on the bank, or on a ramp or a flight of steps that leads there?
    func deep(_ p: V2, _ y: Float) -> Bool {
        guard rim != nil, let (l, q) = lay(p), let i = l.top.find(q) else { return false }
        if l.top.kind[i] == .open { return l.low.find(q) != nil }
        return l.top.under[i] && l.top.level(l.top.y, i, q) > y + 1.6 && l.low.find(q) != nil
    }
    /// how high the bank lies here, whatever may be above it
    func bed(_ p: V2) -> Float? { lay(p).flatMap { l, q in l.low.find(q).map { l.low.level(l.low.y, $0, q) } } }
    /// a way on foot from one height to another
    func walkway(_ a: V2, _ ya: Float, _ b: V2, _ yb: Float) -> [V2] {
        var da = deep(a, ya), db = deep(b, yb)
        if da != db, let s = shore { if da { db = s.on(b, yb) } else { da = s.on(a, ya) } }
        if da || db,
            let w = shore?.way(
                a, ya, da, b, yb, db,
                street: { u, v in
                    dist(u, v) < 30 && self.ray(u, v, self.height(u) + 0.45, self.height(v) + 0.45) > 0.995 ? [u, v] : self.walkway(u, v)
                })
        {
            return w
        }
        return walkway(a, b)
    }
    /// how high one stands at p who comes from a place at height y. nil: a house, the river, the land beyond the fence
    func tread(_ p: V2, _ y: Float) -> Float? {
        guard let (l, q) = lay(p), let i = l.top.find(q), let h = l.stand(q, y)?.0 else { return nil }
        let down = l.top.kind[i] == .open || h < l.top.level(l.top.y, i, q) - 1
        if down {
            guard let j = l.low.find(q), ![.water, .none, .house].contains(l.low.kind[j]), l.real.indices.contains(Int(l.low.area[j])),
                l.real[Int(l.low.area[j])]
            else { return nil }
            return h
        }
        return [.house, .none, .water, .hedge].contains(l.top.kind[i]) || !known(p) ? nil : h
    }
    /// does the eye get from a to b? Past the walls as ever, but neither through a bridge nor through the edge of a quay. ya, yb: heights over the sea
    func sight(_ a: V2, _ ya: Float, _ b: V2, _ yb: Float) -> Bool {
        if ray(a, b, ya, yb) <= 0.995 { return false }
        if abs(ya - yb) < 1.2 || rim == nil { return true }
        let n = max(3, Int(dist(a, b) / 0.7))
        var was: Bool? = nil
        for k in 0...n {
            let t = Float(k) / Float(n), p = mix2(a, b, t), y = mix(ya, yb, t)
            guard let (l, q) = lay(p), let i = l.top.find(q), l.top.kind[i] != .open else {
                was = nil
                continue
            }
            let over = y > l.top.level(l.top.y, i, q)
            if !over && !l.top.under[i] || was != nil && was != over { return false }
            was = over
        }
        return true
    }
    /// is there a bridge or a street over somebody who stands at this height?
    func roofed(_ p: V2, _ y: Float) -> Bool { rim != nil && what(p) != .open && height(p) > y + 2 }
}
extension Game {
    /// do an officer's eyes at a reach a person at b? The heights are those of their feet
    func spots(_ a: V2, _ ya: Float, _ b: V2, _ yb: Float) -> Bool {
        City.town.map { $0.sight(a, ya + 1.5, b, yb + 1.5) } ?? (city.raycast(a, b) > 0.995)
    }
}
extension Ped {
    /// Which way to run in a real town: away from the danger, but only where there is room. Walls, benches, the water's edge and steep drops turn one aside. nil: cornered
    func escape(_ g: Game, _ t: Town, _ dt: Float) -> V2? {
        if dist(pos, held.0) > 0.6 { held = (pos, 0) } else { held.1 += dt }
        nav -= dt
        if nav > 0 && held.1 < 0.7 { return free }
        if held.1 > 2.5 {
            held = (pos, 0)
            return nil
        }
        nav = 0.3 + Float(serial % 5) * 0.05
        let away = dist(pos, threat) > 0.05 ? norm(pos - threat) : headingVec(heading), f = headingVec(heading)
        var best: Float = -9
        // Run along a pavement when possible. If already in traffic, prefer the shortest way out.
        var road: Float = 0
        func room(_ e: V2) -> Float {
            road = 0
            var h = y, r: Float = 0, s: Float = 0.55
            while s < 5 {
                let p = pos + e * s, k = t.stand(p, h)
                if abs(k - h) > 0.9 || t.inside(p) || !t.ashore(p) { return r }
                if let z = g.city.resolve(p, 0.3, y: k)?.0, dist(z, p) > 0.08, s > 1 || simd_dot(z - p, e) < 0 { return r }
                if role == .civ && t.what(p) == .road { road += 0.55 }
                h = k
                r = s
                s += 0.55
            }
            return r
        }
        for k in 0..<12 {
            let a = Float((k + 1) / 2) * (k % 2 == 0 ? 1 : -1) * .pi / 6 * round, e = away * cos(a) + perp(away) * sin(a), r = room(e)
            if r < 1 { continue }
            let v = r / 5 + cos(a) * 0.6 + simd_dot(e, f) * 0.3 - road * 0.55
            if v > best {
                best = v
                free = e
            }
            if k == 0 && r > 4.5 && road == 0 { break }
        }
        return best > -8 ? free : nil
    }
}

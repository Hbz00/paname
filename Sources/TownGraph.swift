import Foundation

/// All streets of a town, however large, in flat arrays: nearest street, ways through the town, and where cars may go without getting stuck.
/// Plain Swift, read by several threads at once; every thread looks for ways with a `Finder` of its own.
final class TownGraph {
    typealias P = SIMD2<Float>
    struct Edge { var a: Int32, b: Int32, cls: UInt8, wide: Float, flags: UInt8, name: Int32, len: Float, cars: Bool }
    // around[first[n]..<first[n + 1]]: the edges at n
    private(set) var p: [P] = [], edges: [Edge] = [], names: [String] = [], first: [Int32] = [], around: [Int32] = []
    private(set) var level: [Int8] = []
    private var cells: [Int32] = [], cellAt: [Int32] = [], lo = P(0, 0), nx = 0, ny = 0
    static let cell: Float = 60
    static let cost: [Float] = [1.35, 1.12, 1.0, 0.95, 1.05]
    @inline(__always) func far(_ e: Int, _ n: Int) -> Int { Int(edges[e].a) == n ? Int(edges[e].b) : Int(edges[e].a) }
    func at(_ n: Int) -> ArraySlice<Int32> { around[Int(first[n])..<Int(first[n + 1])] }

    init(_ f: PlanFile) {
        p = f.nodes.map { P(Float(Double($0.p.x) / 1000), Float(Double($0.p.y) / 1000)) }
        level = f.nodes.map { Int8(clamping: $0.level) }
        names = f.names
        // junctions less than 60 cm apart are one
        var one = Array(p.indices)
        func root(_ i: Int) -> Int {
            var i = i
            while one[i] != i {
                one[i] = one[one[i]]
                i = one[i]
            }
            return i
        }
        for e in f.edges where TownGraph.len(p[e.a] - p[e.b]) < 0.6 {
            let a = root(e.a), b = root(e.b)
            if a != b { one[max(a, b)] = min(a, b) }
        }
        edges = f.edges.compactMap { e in
            let u = root(e.a), v = root(e.b)
            if u == v { return nil }
            let d = p[u] - p[v]
            return Edge(
                a: Int32(u), b: Int32(v), cls: UInt8(min(max(e.cls, 0), 4)), wide: Float(e.wide) / 100,
                flags: UInt8(truncatingIfNeeded: e.flags), name: Int32(e.name), len: (d * d).sum().squareRoot(),
                cars: e.flags & (PlanEdge.closed | PlanEdge.stairs) == 0 && f.nodes[e.a].level >= 0 && f.nodes[e.b].level >= 0)
        }
        first = [Int32](repeating: 0, count: p.count + 1)
        for e in edges {
            first[Int(e.a) + 1] += 1
            first[Int(e.b) + 1] += 1
        }
        for i in 0..<p.count { first[i + 1] += first[i] }
        var at = first
        around = [Int32](repeating: 0, count: edges.count * 2)
        for (i, e) in edges.enumerated() {
            for n in [Int(e.a), Int(e.b)] {
                around[Int(at[n])] = Int32(i)
                at[n] += 1
            }
        }
        // squares of 60 m with the streets that pass through them
        lo = p.reduce(P(1e9, 1e9)) { P(min($0.x, $1.x), min($0.y, $1.y)) } - 1
        let hi = p.reduce(P(-1e9, -1e9)) { P(max($0.x, $1.x), max($0.y, $1.y)) } + 1
        nx = max(1, Int((hi.x - lo.x) / TownGraph.cell) + 1)
        ny = max(1, Int((hi.y - lo.y) / TownGraph.cell) + 1)
        var pairs: [(Int32, Int32)] = []
        for (i, e) in edges.enumerated() {
            let a = p[Int(e.a)], b = p[Int(e.b)], n = max(1, Int(e.len / 4))
            var last = -1
            for k in 0...n {
                let q = a + (b - a) * (Float(k) / Float(n)),
                    c = Int((q.y - lo.y) / TownGraph.cell) * nx + Int((q.x - lo.x) / TownGraph.cell)
                if c != last {
                    pairs.append((Int32(c), Int32(i)))
                    last = c
                }
            }
        }
        cellAt = [Int32](repeating: 0, count: nx * ny + 1)
        for q in pairs { cellAt[Int(q.0) + 1] += 1 }
        for i in 0..<(nx * ny) { cellAt[i + 1] += cellAt[i] }
        var put = cellAt
        cells = [Int32](repeating: 0, count: pairs.count)
        for q in pairs {
            cells[Int(put[Int(q.0)])] = q.1
            put[Int(q.0)] += 1
        }
        keepFlowing()
    }

    /// one-way streets and dead ends can trap cars: only streets from which every other such street can be reached stay open to them
    private func keepFlowing() {
        func reach(_ s: Int, _ back: Bool) -> [Bool] {
            var seen = [Bool](repeating: false, count: p.count), st = [s]
            seen[s] = true
            while let n = st.popLast() {
                for i in at(n) {
                    let e = edges[Int(i)]
                    if !e.cars || (e.flags & 1 != 0 && Int(back ? e.b : e.a) != n) { continue }
                    let m = far(Int(i), n)
                    if !seen[m] {
                        seen[m] = true
                        st.append(m)
                    }
                }
            }
            return seen
        }
        var best: [Bool] = [], bn = 0
        for t in 0..<6 {
            let s = p.count * (t * 2 + 1) / 13
            if s >= p.count || !at(s).contains(where: { edges[Int($0)].cars }) { continue }
            let a = reach(s, false), b = reach(s, true), c = zip(a, b).map { $0 && $1 }, n = c.lazy.filter { $0 }.count
            if n > bn {
                bn = n
                best = c
            }
            if n > p.count / 2 { break }
        }
        if best.isEmpty { return }
        for i in edges.indices where edges[i].cars && !(best[Int(edges[i].a)] && best[Int(edges[i].b)]) { edges[i].cars = false }
    }
    static func onto(_ a: P, _ b: P, _ q: P) -> P {
        let d = b - a, l = (d * d).sum()
        return l < 1e-6 ? a : a + d * min(max(((q - a) * d).sum() / l, 0), 1)
    }
    static func len(_ a: P) -> Float { (a * a).sum().squareRoot() }
    func nearest(_ q: P, cars: Bool = false, reach: Int = 6) -> (Int, P, Float)? {
        let cx = Int(((q.x - lo.x) / TownGraph.cell).rounded(.down)), cy = Int(((q.y - lo.y) / TownGraph.cell).rounded(.down))
        var best: (Int, P, Float)? = nil
        for r in 0...reach {
            if let b = best, b.2 < Float(r - 1) * TownGraph.cell { break }
            for y in (cy - r)...(cy + r) where y >= 0 && y < ny {
                for x in (cx - r)...(cx + r) where x >= 0 && x < nx && (abs(x - cx) == r || abs(y - cy) == r) {
                    for k in cellAt[y * nx + x]..<cellAt[y * nx + x + 1] {
                        let i = Int(cells[Int(k)]), e = edges[i]
                        if cars && !e.cars { continue }
                        let c = TownGraph.onto(p[Int(e.a)], p[Int(e.b)], q), d = TownGraph.len(c - q)
                        if best == nil || d < best!.2 || (d == best!.2 && i < best!.0) { best = (i, c, d) }
                    }
                }
            }
        }
        return best
    }
    /// streets that pass through a square round q
    func near(_ q: P, _ r: Float) -> [Int] { near(window(q, r)) }
    func window(_ q: P, _ r: Float) -> SIMD4<Int> {
        let x0 = max(0, Int((q.x - r - lo.x) / TownGraph.cell)), x1 = min(nx - 1, Int(max(0, (q.x + r - lo.x) / TownGraph.cell))),
            y0 = max(0, Int((q.y - r - lo.y) / TownGraph.cell)), y1 = min(ny - 1, Int(max(0, (q.y + r - lo.y) / TownGraph.cell)))
        return SIMD4(x0, x1, y0, y1)
    }
    func near(_ window: SIMD4<Int>) -> [Int] {
        let x0 = window.x, x1 = window.y, y0 = window.z, y1 = window.w
        if x0 > x1 || y0 > y1 { return [] }
        var s = Set<Int>()
        for y in y0...y1 { for x in x0...x1 { for k in cellAt[y * nx + x]..<cellAt[y * nx + x + 1] { s.insert(Int(cells[Int(k)])) } } }
        return s.sorted()
    }

    /// Looks for ways. Holds its own notes, so one per thread.
    final class Finder {
        let g: TownGraph
        private var cost: [Float], came: [Int32], stamp: [Int32], now: Int32 = 0, heap: [(Float, Int32)] = []
        private(set) var looked = 0
        init(_ g: TownGraph) {
            self.g = g
            cost = [Float](repeating: 0, count: g.p.count)
            came = [Int32](repeating: -1, count: g.p.count)
            stamp = [Int32](repeating: 0, count: g.p.count)
        }
        // equal costs: the lower number first, so that the same question always gets the same answer
        @inline(__always) private func less(_ a: (Float, Int32), _ b: (Float, Int32)) -> Bool { a.0 < b.0 || (a.0 == b.0 && a.1 < b.1) }
        private func push(_ x: (Float, Int32)) {
            heap.append(x)
            var i = heap.count - 1
            while i > 0 {
                let q = (i - 1) / 2
                if less(heap[i], heap[q]) {
                    heap.swapAt(q, i)
                    i = q
                } else {
                    break
                }
            }
        }
        private func pop() -> (Float, Int32) {
            let r = heap[0], l = heap.removeLast()
            if !heap.isEmpty {
                heap[0] = l
                var i = 0
                while true {
                    var m = i
                    let a = 2 * i + 1, b = a + 1
                    if a < heap.count && less(heap[a], heap[m]) { m = a }
                    if b < heap.count && less(heap[b], heap[m]) { m = b }
                    if m == i { break }
                    heap.swapAt(m, i)
                    i = m
                }
            }
            return r
        }
        /// the way from one place to another along the streets; both ends included. nil when there is none
        func way(_ from: P, _ to: P, cars: Bool = true) -> [P]? {
            looked = 0
            guard let s = g.nearest(from, cars: cars), let t = g.nearest(to, cars: cars) else { return nil }
            let se = g.edges[s.0], te = g.edges[t.0]
            if s.0 == t.0 && !(cars && se.flags & 1 != 0 && TownGraph.len(t.1 - g.p[Int(se.a)]) < TownGraph.len(s.1 - g.p[Int(se.a)])) {
                return [from, s.1, t.1, to]
            }
            now &+= 1
            heap.removeAll(keepingCapacity: true)
            func left(_ n: Int) -> Float { TownGraph.len(g.p[n] - to) * 0.95 }
            for n in [Int(se.a), Int(se.b)] {
                if cars && se.flags & 1 != 0 && n == Int(se.a) { continue }
                let d = TownGraph.len(g.p[n] - s.1) * TownGraph.cost[Int(se.cls)]
                cost[n] = d
                came[n] = -1
                stamp[n] = now
                push((d + left(n), Int32(n)))
            }
            var end = -1, best = Float.infinity
            while !heap.isEmpty {
                let (f, i) = pop(), n = Int(i)
                if f >= best { break }
                let c = cost[n]
                if f > c + left(n) + 0.01 { continue }
                looked += 1
                if n == Int(te.a) || (n == Int(te.b) && !(cars && te.flags & 1 != 0)) {
                    let w = c + TownGraph.len(g.p[n] - t.1) * TownGraph.cost[Int(te.cls)]
                    if w < best {
                        best = w
                        end = n
                    }
                }
                for k in g.at(n) {
                    let e = g.edges[Int(k)]
                    if cars && (!e.cars || (e.flags & 1 != 0 && Int(e.a) != n)) { continue }
                    let m = Int(e.a) == n ? Int(e.b) : Int(e.a), w = c + e.len * TownGraph.cost[Int(e.cls)] + 4
                    if stamp[m] != now || w < cost[m] {
                        cost[m] = w
                        came[m] = Int32(n)
                        stamp[m] = now
                        push((w + left(m), Int32(m)))
                    }
                }
            }
            if end < 0 { return nil }
            var path = [to, t.1], n = end
            while n >= 0 {
                path.append(g.p[n])
                n = Int(came[n])
            }
            path.append(s.1)
            path.append(from)
            var o: [P] = []
            for q in path.reversed() where o.last != q { o.append(q) }
            return o
        }
    }

    /// Ways across the town, looked for on another thread. Ask again every picture: the answer comes when it is ready, until then the last one for the same goal.
    final class Guide {
        private let q = DispatchQueue(label: "ways", qos: .userInitiated), lock = NSLock(), f: Finder
        private var done: [Int: (P, P, [P])] = [:], busy = Set<Int>(), order: [Int] = []
        private(set) var slowest = 0.0, asked = 0
        init(_ g: TownGraph) { f = Finder(g) }
        /// `who`: whoever needs the way; a new one is looked for when either end has moved
        func way(_ who: Int, _ from: P, _ to: P, cars: Bool = true, moved: Float = 12) -> [P]? {
            lock.lock()
            defer { lock.unlock() }
            let old = done[who]
            if let o = old, TownGraph.len(o.0 - from) < moved, TownGraph.len(o.1 - to) < moved { return o.2 }
            if !busy.contains(who) {
                busy.insert(who)
                asked += 1
                q.async { [self] in
                    let t = DispatchTime.now().uptimeNanoseconds
                    let w = f.way(from, to, cars: cars) ?? [from, to]
                    lock.lock()
                    slowest = max(slowest, Double(DispatchTime.now().uptimeNanoseconds - t) / 1e6)
                    if done[who] == nil { order.append(who) }
                    done[who] = (from, to, w)
                    busy.remove(who)
                    if order.count > 64 { done[order.removeFirst()] = nil }
                    lock.unlock()
                }
            }
            return old.flatMap { TownGraph.len($0.1 - to) < 40 ? $0.2 : nil }
        }
    }
}

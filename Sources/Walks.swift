import Foundation
import simd

/// The pavement round one block, measured: for every metre of it which places across are free, and which of those lead on.
/// `a` runs along it in samples of about a metre, `u` across it, from the middle line towards the kerb.
final class Way {
    static let cell: Float = 0.2, low: Float = -4.4, wide = 56
    let block: Int, p: [V2], n: [V2], N: Int, step: Float
    /// +1 when whoever walks forwards has the houses on the right
    let hand: Float
    /// for walking forwards and backwards: 0 blocked or a dead end, 1 tight, 2 free
    private(set) var ok: [[UInt8]] = [[], []]
    private(set) var busy: [Float], wall: [Float], kerb: [Float]
    private(set) var shut = 0
    private var bars: [Int] = []  // bars: how many metres up to here nobody gets past
    var gates: [Gate] = [], panes: [(a: Float, p: V2, out: V2)] = [], doors: [(Float, Int)] = [], stalls: [(Float, V2, Float)] = [],
        covers: [(Float, V2, V2)] = []
    struct Gate { let a: Float, link: Link, end: Int }

    init?(_ c: City, _ id: Int) {
        let b = c.blocks[id], l = b.loop
        if l.count < 3 { return nil }
        var L: Float = 0
        for i in l.indices { L += dist(l[i], l[(i + 1) % l.count]) }
        if L < 24 { return nil }
        let N = Int(L.rounded()), st = L / Float(N)
        var q: [V2] = [], k = 0, done: Float = 0
        for i in 0..<N {
            let s = Float(i) * st
            while k < l.count - 1 && s > done + dist(l[k], l[(k + 1) % l.count]) {
                done += dist(l[k], l[(k + 1) % l.count])
                k += 1
            }
            let e = dist(l[k], l[(k + 1) % l.count])
            q.append(mix2(l[k], l[(k + 1) % l.count], clampf((s - done) / max(e, 0.01), 0, 1)))
        }
        for _ in 0..<9 { q = q.indices.map { i in q[i] * 0.5 + (q[(i + 1) % N] + q[(i + N - 1) % N]) * 0.25 } }  // corners become bends
        let sg: Float = polyArea(l) >= 0 ? 1 : -1
        var m = q.indices.map { i in perp(norm(q[(i + 1) % N] - q[(i + N - 1) % N])) * -sg }
        for _ in 0..<2 { m = m.indices.map { i in norm(m[i] * 2 + m[(i + 1) % N] + m[(i + N - 1) % N]) } }
        block = id
        p = q
        n = m
        self.N = N
        step = st
        hand = sg
        func reach(_ o: V2, _ d: V2, _ poly: [V2]) -> Float {
            var t: Float = 9
            for i in poly.indices {
                let a = poly[i], e = poly[(i + 1) % poly.count] - a, den = cross2(d, e)
                if abs(den) < 1e-5 { continue }
                let k = cross2(a - o, e) / den, h = cross2(a - o, d) / den
                if k > 0 && k < t && h >= 0 && h <= 1 { t = k }
            }
            return t
        }
        kerb = q.indices.map { reach(q[$0], m[$0], b.curb) }
        wall = q.indices.map { b.facade.count > 2 ? reach(q[$0], -m[$0], b.facade) : 1.4 }
        busy = Array(repeating: 0.25, count: N)
        for i in stride(from: 0, to: N, by: 4) {
            let w: Float =
                c.roads.nearestEdge(q[i] + m[i] * 3).map { $0.2 > 24 ? 0.12 : [0.20, 0.42, 1, 1, 0.8][c.roads.edges[$0.0].cls] } ?? 0.12
            for j in i..<min(i + 4, N) { busy[j] = w }
        }
        // what stands on the pavement and is not a collider
        let W = Way.wide, body: Float = 0.29
        var free = [Bool](repeating: false, count: N * W), near: [(V2, Float)] = []
        let lo = q.reduce(q[0]) { simd_min($0, $1) } - 8, hi = q.reduce(q[0]) { simd_max($0, $1) } + 8
        for x in Int(floor(lo.x / 40))...Int(floor(hi.x / 40)) {
            for y in Int(floor(lo.y / 40))...Int(floor(hi.y / 40)) {
                let key = (x + 5000) * 20000 + y + 5000
                for i in c.propGrid[key] ?? [] {
                    near.append((c.props[i].p, [0.45, 0.36, 0.3, 0.12, 0.28, 0.46, 0.46, 0.56, 0.40][min(c.props[i].kind, 8)] + body))
                }
                for i in c.spotGrid[key] ?? [] { near.append((c.spots[i].p, 0.30 + body)) }
            }
        }
        var cellsOf: [Int: [Int]] = [:]
        for (i, o) in near.enumerated() {
            let r = o.1 + 0.6
            for x in Int(floor((o.0.x - r) / 4))...Int(floor((o.0.x + r) / 4)) {
                for y in Int(floor((o.0.y - r) / 4))...Int(floor((o.0.y + r) / 4)) {
                    cellsOf[(x + 5000) * 20000 + y + 5000, default: []].append(i)
                }
            }
        }
        for i in 0..<N {
            let t = (q[(i + 1) % N] - q[(i + N - 1) % N]) * 0.25, k0 = max(0, Int(((-wall[i] + 0.32) - Way.low) / Way.cell) + 1),
                k1 = min(W - 1, Int((min(kerb[i] - 0.38, 6.4) - Way.low) / Way.cell))
            if k0 > k1 { continue }
            for k in k0...k1 {
                let o = q[i] + m[i] * (Way.low + Float(k) * Way.cell)
                var ok = true
                for e in [o - t * 0.5, o + t * 0.5] where ok {
                    if c.resolve(e, body) != nil {
                        ok = false
                        break
                    }
                    for j in cellsOf[City.key(e, 4)] ?? [] where simd_distance_squared(near[j].0, e) < near[j].1 * near[j].1 {
                        ok = false
                        break
                    }
                }
                free[i * W + k] = ok
            }
        }
        // which places lead on, stepping aside at most a cell a metre, or two where it is tight
        for d in 0..<2 {
            var v = free.map { $0 ? UInt8(2) : 0 }, nx = v
            for _ in 0..<22 {
                for i in 0..<N {
                    let j = d == 0 ? (i + 1) % N : (i + N - 1) % N
                    for k in 0..<W where free[i * W + k] {
                        let o = j * W + k
                        var b2 = v[o]
                        if k > 0 { b2 = max(b2, v[o - 1]) }
                        if k < W - 1 { b2 = max(b2, v[o + 1]) }
                        if b2 == 2 {
                            nx[i * W + k] = 2
                            continue
                        }
                        if k > 1 { b2 = max(b2, v[o - 2]) }
                        if k < W - 2 { b2 = max(b2, v[o + 2]) }
                        nx[i * W + k] = b2 > 0 ? 1 : 0
                    }
                }
                swap(&v, &nx)
            }
            ok[d] = v
        }
        shut = (0..<N).filter { i in !(0..<W).contains { free[i * W + $0] } }.count
        var bar = [Int](repeating: 0, count: 2 * N + 1)
        for i in 0..<(2 * N) {
            bar[i + 1] = bar[i] + ((0..<W).contains { ok[0][(i % N) * W + $0] > 0 || ok[1][(i % N) * W + $0] > 0 } ? 0 : 1)
        }
        bars = bar
        for x in Int(floor(lo.x / 40))...Int(floor(hi.x / 40)) {
            for y in Int(floor(lo.y / 40))...Int(floor(hi.y / 40)) {
                for s in c.shopGrid[(x + 5000) * 20000 + y + 5000] ?? [] {
                    let o = V2(s.p.x, s.p.z) + s.out * 0.5
                    if let (a, u) = project(o), u > -4.2 && u < 2, simd_dot(n[Int(a) % N], s.out) > 0.8 { panes.append((a, o, s.out)) }
                }
                for k in c.doorGrid[(x + 5000) * 20000 + y + 5000] ?? [] {
                    let d = c.doors[k]
                    if d.cafe { continue }
                    var clear = true
                    for z in [Float(0.55), 0.9, 1.25, 1.6] {
                        let e = d.p + d.out * z
                        if near.contains(where: { simd_distance_squared($0.0, e) < $0.1 * $0.1 }) || z > 0.8 && c.resolve(e, 0.27) != nil {
                            clear = false
                            break
                        }
                    }
                    if clear, let (a, u) = project(d.p + d.out * 0.9), u > -4.2 && u < 2, simd_dot(n[Int(a) % N], d.out) > 0.8 {
                        doors.append((a, k))
                    }
                }
            }
        }
        for (p, o) in c.awnings where p.x > lo.x - 4 && p.x < hi.x + 4 && p.y > lo.y - 4 && p.y < hi.y + 4 {
            for z in [Float(-1.7), -0.8, 0.1, 0.9, 1.8] {
                let q = p + o * 0.62 + perp(o) * z
                if near.contains(where: { dist($0.0, q) < $0.1 + 0.05 }) || c.resolve(q, 0.27) != nil { continue }
                if let (a, u) = project(q), abs(u) < 5, simd_dot(n[Int(a) % N], o) > 0.8 { covers.append((a, q, o)) }
            }
        }
        for (p, h) in c.stalls where p.x > lo.x - 4 && p.x < hi.x + 4 && p.y > lo.y - 4 && p.y < hi.y + 4 {
            let q = p + headingVec(h) * 1.55
            if let (a, u) = project(q), abs(u) < 4 { stalls.append((a, q, h)) }
        }
    }
    @inline(__always) func wrap(_ a: Float) -> Float {
        let l = Float(N)
        var x = a.truncatingRemainder(dividingBy: l)
        if x < 0 { x += l }
        return x >= l ? 0 : x
    }
    @inline(__always) func at(_ a: Float, _ u: Float) -> V2 {
        let x = wrap(a), i = Int(x), j = (i + 1) % N, f = x - Float(i)
        return mix2(p[i], p[j], f) + mix2(n[i], n[j], f) * u
    }
    @inline(__always) func across(_ a: Float) -> V2 {
        let x = wrap(a), i = Int(x)
        return norm(mix2(n[i], n[(i + 1) % N], x - Float(i)))
    }
    @inline(__always) func along(_ a: Float) -> V2 { perp(across(a)) * hand }
    @inline(__always) func tier(_ a: Float, _ u: Float, _ back: Bool) -> UInt8 {
        let k = Int(((u - Way.low) / Way.cell).rounded())
        if k < 0 || k >= Way.wide { return 0 }
        return ok[back ? 1 : 0][Int(wrap(a + 0.5)) * Way.wide + k]
    }
    /// signed distance in samples from a to b, the short way round
    @inline(__always) func gap(_ a: Float, _ b: Float) -> Float {
        var d = wrap(b) - wrap(a)
        let l = Float(N)
        if d > l / 2 { d -= l }
        if d < -l / 2 { d += l }
        return d
    }
    /// is the way shut somewhere within these metres? A place just behind counts as here
    func barred(_ a: Float, _ d: Float, _ dir: Float) -> Bool {
        if d > Float(N) || d < 0 || shut == 0 { return false }
        let s = Int(dir > 0 ? wrap(a) : wrap(a - d)), e = min(s + Int(d), 2 * N)
        return bars[e] > bars[s]
    }
    /// how far it is to walk from a to b, the shorter way round that is open
    func walk(_ a: Float, _ b: Float) -> Float {
        let d = gap(a, b), s: Float = d >= 0 ? 1 : -1
        if !barred(a, abs(d), s) { return abs(d) }
        let o = Float(N) - abs(d)
        return barred(a, o, -s) ? 1e8 : o
    }
    /// where on the pavement a place is
    func project(_ q: V2) -> (Float, Float)? {
        var bd: Float = 1e9, bi = 0
        for i in 0..<N {
            let d = simd_distance_squared(p[i], q)
            if d < bd {
                bd = d
                bi = i
            }
        }
        if bd > 400 { return nil }
        var a = Float(bi), u: Float = 0
        for _ in 0..<4 {
            let t = along(a), m = across(a), d = q - at(a, 0)
            u = simd_dot(d, m)
            let k = max(0.4, dist(at(a + 0.5, u), at(a - 0.5, u)))
            a += clampf(simd_dot(q - at(a, u), t) / k, -1.5, 1.5)
        }
        return (wrap(a), u)
    }
    /// the free stretch across at `a` nearest to `u`
    func room(_ a: Float, _ u: Float, _ back: Bool, _ least: UInt8 = 1) -> (Float, Float)? {
        let v = ok[back ? 1 : 0], o = Int(wrap(a + 0.5)) * Way.wide, k = Int(((u - Way.low) / Way.cell).rounded())
        var best = -1, bd = 999
        for i in 0..<Way.wide where v[o + i] >= least {
            if abs(i - k) < bd {
                bd = abs(i - k)
                best = i
            }
        }
        if best < 0 { return nil }
        var x = best, y = best
        while x > 0 && v[o + x - 1] >= least { x -= 1 }
        while y < Way.wide - 1 && v[o + y + 1] >= least { y += 1 }
        return (Way.low + Float(x) * Way.cell, Way.low + Float(y) * Way.cell)
    }
}

/// Somewhere to cross a street: from kerb to kerb, with its own row of people waiting on each side.
final class Link {
    let id: Int, p: V2, d: V2, a: V2, b: V2, half: Float, edge: Int, node: Int, cls: Int, lit: Bool, painted: Bool, w: Float
    var ways: [(Int, Float)?] = [nil, nil], rows: [[Ped?]] = [Array(repeating: nil, count: 10), Array(repeating: nil, count: 10)],
        on: [Ped] = []
    init(_ i: Int, _ c: Crossing, _ a: V2, _ b: V2, cls k: Int, lit l: Bool, painted z: Bool) {
        id = i
        p = (a + b) * 0.5
        d = c.d
        self.a = a
        self.b = b
        half = c.half
        edge = c.edge
        node = c.node
        cls = k
        lit = l
        painted = z
        w = dist(a, b)
    }
    func kerb(_ e: Int) -> V2 { e == 0 ? a : b }
    /// the way across, starting from this end
    func over(_ e: Int) -> V2 { norm(e == 0 ? b - a : a - b) }
    /// where the k-th person waits: first those at the kerb, then a second row; everybody keeps to the right half first
    func place(_ e: Int, _ k: Int) -> V2 {
        let o = over(e), r = perp(o), row = Float(k / 5), x: [Float] = [0.75, 0.05, 1.4, -0.65, -1.3]
        return kerb(e) - o * (0.62 + row * 0.74) + r * ((x[k % 5] + row * 0.3) * min(half / 1.35, 1))
    }
    /// every place in town where people cross
    static func all(_ c: City) -> [Link] {
        var o: [Link] = []
        let R = c.roads
        for x in c.crossings {
            let r = perp(x.d) * (x.w * 0.5)
            o.append(Link(o.count, x, x.p - r, x.p + r, cls: R.edges[x.edge].cls, lit: R.nodes[x.node].lights, painted: true))
        }
        // small streets have no zebra: people walk straight on at the corner, a little way in
        for (i, e) in R.edges.enumerated() where !e.dead && e.cls == 0 {
            for n in [e.a, e.b] where R.nodes[n].edges.count >= 3 {
                let q = R.nodes[n].p, d = norm(R.nodes[R.other(i, n)].p - q), s = (e.a == n ? c.setback[i].0 : c.setback[i].1) + 1.2,
                    m = q + d * s, r = perp(d)
                if R.edgeLen(i) < s * 2 { continue }
                var t: [Float] = [99, 99]
                for b in c.blocks where simd_distance_squared(b.center, m) < 40000 {
                    for k in b.curb.indices {
                        let a = b.curb[k], g = b.curb[(k + 1) % b.curb.count] - a
                        for (z, v) in [-r, r].enumerated() {
                            let den = cross2(v, g)
                            if abs(den) < 1e-5 { continue }
                            let l = cross2(a - m, g) / den, h = cross2(a - m, v) / den
                            if l > 1 && l < t[z] && h >= 0 && h <= 1 { t[z] = l }
                        }
                    }
                }
                if t[0] < 12 && t[1] < 12 {
                    o.append(
                        Link(
                            o.count, Crossing(p: m, d: d, w: t[0] + t[1], half: 1.1, edge: i, node: n), m - r * t[0], m + r * t[1], cls: 0,
                            lit: R.nodes[n].lights, painted: false))
                }
            }
        }
        return o
    }
}

extension Game {
    /// a junction's lights: where it is in its cycle, whether this street is the main one there, and the length of each part.
    /// Green for the main street, amber, all red; then the same for the side streets
    func phase(_ n: Int, _ e: Int) -> (t: Float, main: Bool, big: Bool) {
        let R = city.roads, es = R.nodes[n].edges
        var top = es[0]
        for x in es where R.edges[x].cls > R.edges[top].cls { top = x }
        func d(_ x: Int) -> V2 { norm(R.nodes[R.other(x, n)].p - R.nodes[n].p) }
        let big = R.edges[top].cls >= 2
        return ((time + R.nodes[n].phase * 2.5).truncatingRemainder(dividingBy: big ? 52 : 36), abs(simd_dot(d(top), d(e))) > 0.7, big)
    }
    /// 0 green, 1 amber, 2 red
    func lightState(_ n: Int, _ e: Int) -> Int {
        if City.town != nil { return townLight(n, e) }
        let (t, main, big) = phase(n, e)
        if main {
            let g: Float = big ? 24 : 14
            return t < g ? 0 : (t < g + 3 ? 1 : 2)
        }
        let s: Float = big ? 29 : 18, g: Float = big ? 18 : 13
        return t < s ? 2 : (t < s + g ? 0 : (t < s + g + 3 ? 1 : 2))
    }
    /// for people crossing this street: 0 walk, 1 finish what you started, 2 wait; and the seconds until its traffic gets green
    func walkState(_ n: Int, _ e: Int) -> (Int, Float) {
        let (t, main, big) = phase(n, e), cycle: Float = big ? 52 : 36, from: Float = main ? (big ? 29 : 18) : 0,
            go: Float = main ? (big ? 9 : 7) : (big ? 14 : 7), end: Float = main ? cycle : (big ? 29 : 18)
        if t < from || t >= end { return (2, 0) }
        return (t < from + go ? 0 : 1, end - t)
    }
    /// does the green man show? The lamp and its knock ask the same question
    func green(_ n: Int, _ e: Int) -> Bool { life.on ? walkState(n, e).0 == 0 : lightState(n, e) == 2 }
}

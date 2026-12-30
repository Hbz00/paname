import simd
import Foundation

/// A bridge of the real town, found in its ground: where the street lies over the water below. Its piers stand where the footway widens into bays; where there are none the spans are even.
/// Stone vaults between the piers, or thin iron arches under a foot bridge.
struct TownBridge {
    static let spring: Float = 1.2, thick: Float = 1.1
    // a: middle of the first end; along d; half: from the middle to the parapet; top: height of the roadway every 4 m; pier: half its width
    var a: V2, d: V2, long: Float, half: Float, piers: [Float], iron: Bool, water: Float, top: [Float], pier: Float
    static func at(_ all: [TownBridge], _ p: V2) -> TownBridge? { all.first { $0.holds(p) } }
    func holds(_ p: V2) -> Bool {
        let q = p - a, s = simd_dot(q, d)
        return s > -0.5 && s < long + 0.5 && abs(simd_dot(q, perp(d))) < half + 5.5
    }
    func deck(_ s: Float) -> Float {
        let u = clampf(s / 4, 0, Float(top.count - 1) - 1e-3), i = Int(u)
        return top.count < 2 ? top[0] : mix(top[i], top[i + 1], u - Float(i))
    }
    var spans: [(Float, Float)] {
        let p = [-pier] + piers + [long + pier]
        return (1..<p.count).map { (p[$0 - 1] + pier, p[$0] - pier) }
    }
    /// height of the arch over a station; nil inside a pier
    func arch(_ s: Float) -> Float? {
        guard let q = spans.first(where: { s >= $0.0 && s <= $0.1 }) else { return nil }
        let m = (q.0 + q.1) / 2, h = max((q.1 - q.0) / 2, 0.1), u = clampf((s - m) / h, -1, 1), y0 = water + TownBridge.spring,
            crown = min(deck(m) - TownBridge.thick, y0 + h * 1.02)
        return y0 + max(crown - y0, 0.5) * (1 - u * u).squareRoot()
    }
    /// how far down the side of the bridge reaches at a place whose roadway lies at y
    func foot(_ p: V2, _ y: Float) -> Float {
        if iron { return y - 0.75 }
        let q = p - a, s = simd_dot(q, d)
        if s < 0 || s > long { return y - TownBridge.thick }
        if abs(simd_dot(q, perp(d))) > half + 0.45 { return water - 1.5 }
        return min(arch(s) ?? water - 1.5, y - 0.55)
    }

    /// all bridges of a town; `lays` by square
    static func find(_ lays: [TownLay]) -> [TownBridge] {
        let step: Float = 2
        struct Spot: Hashable { var x: Int, y: Int }
        var deck: [Spot: (Float, Float)] = [:]
        for l in lays where l.low.kind.contains(.water) {
            let o = V2(Float(l.x), Float(l.z)) * 256
            for j in 0..<128 {
                for i in 0..<128 {
                    let p = V2(Float(i) + 0.5, Float(j) + 0.5) * step
                    guard let t = l.top.find(p), l.top.under[t], l.top.kind[t] != .open, l.top.kind[t] != .house, l.top.kind[t] != .none,
                        let q = l.low.find(p), l.low.kind[q] == .water
                    else { continue }
                    deck[Spot(x: Int((p.x + o.x) / step - 0.5), y: Int(((p.y + o.y) / step - 0.5).rounded()))] = (
                        l.top.level(l.top.y, t, p), l.low.level(l.low.y, q, p)
                    )
                }
            }
        }
        var left = Set(deck.keys), all: [TownBridge] = []
        let order = deck.keys.sorted { ($0.x, $0.y) < ($1.x, $1.y) }
        // sides over the open water, to find the direction and the bays
        var sides: [(V2, V2)] = []
        for l in lays where l.low.kind.contains(.water) {
            let o = V2(Float(l.x), Float(l.z)) * 256, T = l.top
            for t in 0..<T.count where T.under[t] && T.kind[t] != .open && T.kind[t] != .house {
                for e in 0..<3 {
                    let nb = Int(T.nb[t * 3 + e])
                    if nb >= 0 && T.kind[nb] == .open { sides.append((T.p(t, e) + o, T.p(t, (e + 1) % 3) + o)) }
                }
            }
        }
        for one in order where left.contains(one) {
            var list = [one], k = 0
            left.remove(one)
            while k < list.count {
                let c = list[k]
                k += 1
                for j in -1...1 {
                    for i in -1...1 {
                        let q = Spot(x: c.x + i, y: c.y + j)
                        if left.remove(q) != nil { list.append(q) }
                    }
                }
            }
            if list.count < 45 { continue }
            let pts = list.map { V2(Float($0.x) + 0.5, Float($0.y) + 0.5) * step }, mid = pts.reduce(V2(0, 0), +) / Float(pts.count),
                near = Set(list),
                mine = sides.filter { s in
                    let m = (s.0 + s.1) / 2
                    return (-2...2).contains { j in
                        (-2...2).contains { i in near.contains(Spot(x: Int(m.x / step) + i, y: Int((m.y / step).rounded(.down)) + j)) }
                    }
                }
            if mine.isEmpty { continue }
            // the direction most of the side runs in
            var d = V2(1, 0), best: Float = 0
            for q in mine where dist(q.0, q.1) > 1.5 {
                let u = norm(q.1 - q.0),
                    w = mine.reduce(Float(0)) { $0 + (abs(cross2(u, norm($1.1 - $1.0))) < 0.06 ? dist($1.0, $1.1) : 0) }
                if w > best {
                    best = w
                    d = u
                }
            }
            if d.y < 0 || (d.y == 0 && d.x < 0) { d = -d }
            let r = perp(d)
            func middle(_ v: [(Float, Float)]) -> Float? {
                let q = v.sorted { $0.0 < $1.0 }, w = q.reduce(Float(0)) { $0 + $1.1 }
                var s: Float = 0
                for x in q {
                    s += x.1
                    if s >= w / 2 { return x.0 }
                }
                return nil
            }
            let along = mine.filter { abs(cross2(d, norm($0.1 - $0.0))) < 0.1 }.map {
                (simd_dot(($0.0 + $0.1) / 2 - mid, r), dist($0.0, $0.1))
            }
            guard let e0 = middle(along.filter { $0.0 < 0 }) ?? along.map({ -abs($0.0) }).min(),
                let e1 = middle(along.filter { $0.0 >= 0 }) ?? along.map({ abs($0.0) }).max()
            else { continue }
            let c = (e0 + e1) / 2, half = (e1 - e0) / 2
            if half < 1.5 { continue }
            let inner = pts.filter { abs(simd_dot($0 - mid, r) - c) < half }.map { simd_dot($0 - mid, d) }
            guard let s0 = inner.min(), let s1 = inner.max(), s1 - s0 > 10 else { continue }
            let a = mid + r * c + d * (s0 - 1), long = s1 - s0 + 2
            // bays: where the side stands out
            var bays: [[Float]] = [[], []]
            for q in mine {
                for p in [q.0, (q.0 + q.1) / 2, q.1] {
                    let v = simd_dot(p - a, r)
                    if abs(v) > half + 1 && abs(v) < half + 5 { bays[v < 0 ? 0 : 1].append(simd_dot(p - a, d)) }
                }
            }
            var at: [Float] = []
            for b in bays {
                var run: [Float] = []
                func end() {
                    if let l = run.first, let h = run.last, h - l > 1.5 && h - l < 12 { at.append((l + h) / 2) }
                    run = []
                }
                for s in b.sorted() {
                    if let l = run.last, s - l > 2.5 { end() }
                    run.append(s)
                }
                end()
            }
            at.sort()
            var piers: [Float] = []
            for s in at { if let l = piers.last, s - l < 6 { piers[piers.count - 1] = (l + s) / 2 } else { piers.append(s) } }
            piers = piers.filter { $0 > 6 && $0 < long - 6 }
            let foot = half < 7
            if piers.isEmpty {
                let n = max(1, Int((long / (foot ? 22 : 20)).rounded()))
                piers = (1..<max(n, 1)).map { long * Float($0) / Float(n) }
            }
            var top: [Float] = []
            for i in 0...Int(long / 4) + 1 {
                let p = a + d * min(Float(i) * 4, long)
                var y = Float.infinity
                for q in pts.indices where abs(simd_dot(pts[q] - p, d)) < 3 { y = min(y, deck[list[q]]!.0) }
                top.append(y == .infinity ? top.last ?? deck[list[0]]!.0 : y)
            }
            all.append(
                TownBridge(
                    a: a, d: d, long: long, half: half, piers: piers, iron: foot && long > 40, water: list.map { deck[$0]!.1 }.min()!,
                    top: top, pier: foot ? 0.8 : 2.3))
        }
        return all
    }

    // MARK: drawing
    /// everything between the two sides, for one square
    func draw(_ m: Mesh, _ o: V2, under g: (V2) -> Float? = { _ in nil }) {
        let r = perp(d)
        func mine(_ s: Float, _ l: Float = 0) -> Bool {
            let p = a + d * s + r * l - o
            return p.x >= 0 && p.y >= 0 && p.x < 256 && p.y < 256
        }
        func P(_ s: Float, _ l: Float, _ y: Float) -> V3 { v3(a + d * s + r * l - o, y) }
        let n = V3(d.x, 0, d.y), side = V3(r.x, 0, r.y), stone = TownFloor.stone * 0.92, W = half + 0.02, low = water - 1.5,
            y0 = water + TownBridge.spring
        if mine(long / 2) || mine(0) || mine(long) || [Float](stride(from: 0, to: long, by: 20)).contains(where: { mine($0) }) {
        } else {
            return
        }
        // the ground across the whole width: what lies between the sides can be lower than both
        func lows(_ s: Float) -> [Float] {
            let K = max(2, Int((2 * W / 1.5).rounded(.up)))
            return (0...K).compactMap { g({ V2($0.x, $0.z) }(P(s, -W + 2 * W * Float($0) / Float(K), 0))) }
        }
        for (k, q) in spans.enumerated() {
            if q.1 - q.0 < 1 { continue }
            let N = iron ? 12 : 16
            for i in 0..<N {
                let s0 = q.0 + (q.1 - q.0) * Float(i) / Float(N), s1 = q.0 + (q.1 - q.0) * Float(i + 1) / Float(N)
                if !mine((s0 + s1) / 2) { continue }
                if iron {
                    let
                        y = { (s: Float) -> Float in
                            let u = (s - (q.0 + q.1) / 2) / ((q.1 - q.0) / 2)
                            return mix(y0 + 0.6, deck((q.0 + q.1) / 2) - 1.0, 1 - u * u)
                        }, c = TownFloor.iron
                    m.quad(
                        P(s0, -W, deck(s0) - 0.75), P(s1, -W, deck(s1) - 0.75), P(s1, W, deck(s1) - 0.75), P(s0, W, deck(s0) - 0.75),
                        .plain, c * 1.6, n: V3(0, -1, 0))
                    for j in 0..<5 {
                        let l = (Float(j) - 2) / 2 * (W - 0.35)
                        m.beam(P(s0, l, y(s0)), P(s1, l, y(s1)), 0.24, .iron, c)
                        if i % 2 == 0 && deck(s0) - 0.75 - y(s0) > 0.25 {
                            m.beam(P(s0, l, y(s0)), P(s0, l, deck(s0) - 0.75), 0.10, .iron, c)
                        }
                    }
                    if i % 3 == 0 { m.beam(P(s0, -W + 0.3, y(s0)), P(s0, W - 0.3, y(s0)), 0.10, .iron, c) }
                    continue
                }
                // a vault stays below the street, also where the street comes down at the end of the bridge
                let ya = arch(s0) ?? y0, yb = arch(s1) ?? y0, mid = (q.0 + q.1) / 2,
                    nn = simd_normalize(V3(0, y0 - (ya + yb) / 2 - 1, 0) + n * (mid - (s0 + s1) / 2))
                func V(_ s: Float, _ l: Float, _ y: Float) -> V3 {
                    let p = P(s, l, y)
                    var top = Float.infinity
                    for w in lows(s) { top = min(top, w) }
                    return V3(p.x, min(p.y, top - 0.3), p.z)
                }
                m.quad(V(s0, -W, ya), V(s1, -W, yb), V(s1, W, yb), V(s0, W, ya), .ashlar, stone * 0.8, n: nn)
            }
            // the faces of the piers, the noses that part the water
            for (s, f) in [(q.0, Float(1)), (q.1, Float(-1))] where mine(s) && !iron {
                m.quad(P(s, -W, low), P(s, W, low), P(s, W, y0), P(s, -W, y0), .ashlar, stone * 0.85, n: n * f)
            }
            _ = k
        }
        for p in piers where mine(p) {
            for e in [Float(-1), 1] {
                let w = pier, tip = W + (iron ? 1.6 : 3.4), back = iron ? Float(0) : W - 0.1, y1 = iron ? y0 + 0.8 : y0 + 1.4
                for f in [Float(-1), 1] {
                    let nn = simd_normalize(side * e * w + n * f * (tip - W))
                    m.quad(P(p + f * w, W * e, low), P(p, tip * e, low), P(p, tip * e, y1), P(p + f * w, W * e, y1), .ashlar, stone, n: nn)
                    let i = [P(p + f * w, W * e, y1), P(p, tip * e, y1), P(p, W * e, y1 + 0.9)]
                    let nt = simd_normalize(V3(0, 1, 0) + nn * 0.5), c = simd_cross(i[1] - i[0], i[2] - i[0]),
                        id = i.map { m.add($0, nt, V2(0, 0), TownFloor.cap) }
                    if simd_dot(c, nt) > 0 { m.tri(id[0], id[1], id[2], .plain) } else { m.tri(id[0], id[2], id[1], .plain) }
                    if iron {
                        m.quad(
                            P(p + f * w, -W, low), P(p + f * w, W, low), P(p + f * w, W, y1), P(p + f * w, -W, y1), .ashlar, stone, n: n * f
                        )
                    }
                }
                _ = back
            }
            if iron {
                m.quad(
                    P(p - pier, -W, y0 + 0.8), P(p + pier, -W, y0 + 0.8), P(p + pier, W, y0 + 0.8), P(p - pier, W, y0 + 0.8), .plain,
                    TownFloor.cap, n: V3(0, 1, 0))
                for l in [-W + 0.4, W - 0.4] { m.beam(P(p, l, y0 + 0.8), P(p, l, deck(p) - 0.75), 0.5, .ashlar, stone) }
            }
        }
    }
}

import simd
import Foundation

/// Draws the ground of one square from its lay: surfaces, kerbs, steps, quay walls with their parapets, bridges, the closed ends of the town and everything that is painted on the road.
final class TownFloor {
    private(set) var edges: [TownPave.Edge] = []
    private let river: TownBank?
    let lay: TownLay, road = Mesh(), walk = Mesh(), paint = Mesh(), thin = Mesh(), base: Mesh, ground: TileGround, lanes: [Lane],
        bridges: [TownBridge], o: V2
    static let surface: [Ground: M] = [
        .road: .road, .cross: .road, .walk: .foot, .yard: .sett, .lawn: .grass, .sand: .sand, .setts: .sett, .mixed: .sett, .stairs: .slabs,
        .water: .water, .quay: .slabs, .square: .slabs, .isle: .foot, .none: .road,
        .hedge: .grass, .flowerBed: .grass, .sport: .plain, .cemetery: .grass, .gardenSteps: .slabs
    ]
    static let court = V3(0.62, 0.19, 0.105)
    static let stone = V3(0.86, 0.83, 0.76), cap = V3(0.92, 0.90, 0.86), iron = V3(0.045, 0.055, 0.05)

    init(
        _ l: TownLay, _ m: Mesh, _ g: TileGround, _ ln: [Lane], _ b: [TownBridge], _ origin: V2, bank q0: TownBank? = nil,
        areas: [PlanArea] = [], garden: TownGarden? = nil
    ) {
        river = q0
        lay = l
        base = m
        ground = g
        lanes = ln
        bridges = b
        o = origin
        var was: [Int] = []
        street(garden, areas)
        TilePiece.tally("street", base, &was)
        if l.low.count > 0 { bank(areas) }
        TilePiece.tally("bank", base, &was)
        for q in b {
            q.draw(
                base, o,
                under: { p in
                    l.top.find(p).flatMap { l.top.kind[$0] == .open || l.top.kind[$0] == .house ? nil : l.top.level(l.top.y, $0, p) }
                })
        }
        TilePiece.tally("bridges", base, &was)
    }

    /// a side of a triangle as a piece of an edge: corners, heights here and beyond, which triangle, where it lies along the whole line, and the way inwards at both ends so that strips meet without a gap
    private struct Side {
        var t: Int, e: Int, a: Int32, b: Int32, A: V2, B: V2, ya: Float, yb: Float, na: Float, nb: Float, s: Float = 0, ia = V2(0, 0),
            ib = V2(0, 0)
        var L: Float { dist(A, B) }
        var u: V2 { norm(B - A) }
    }
    private func joined(_ e: [Side]) -> [Side] {
        var r = e, next: [Int32: Int] = [:], prev: [Int32: Int] = [:]
        for (i, q) in e.enumerated() {
            next[q.a] = i
            prev[q.b] = i
        }
        func meet(_ x: V2, _ y: V2) -> V2 {
            let s = x + y, l = simd_length_squared(s)
            return l < 0.35 ? y : s * (2 / l)
        }
        for (i, q) in e.enumerated() {
            let n = perp(q.u)
            r[i].ia = prev[q.a].map { meet(perp(e[$0].u), n) } ?? n
            r[i].ib = next[q.b].map { meet(perp(e[$0].u), n) } ?? n
            // at the border of a square the next stone belongs to the neighbour: both are cut along the border
            func rim(_ p: V2) -> V2? {
                let v = min(abs(p.x), abs(p.x - 256)), w = min(abs(p.y), abs(p.y - 256))
                if min(v, w) > 0.004 { return nil }
                let c = v < w ? V2(0, 1) : V2(1, 0), d = simd_dot(c, n)
                return abs(d) > 0.5 ? c / d : nil
            }
            if prev[q.a] == nil, let c = rim(q.A) { r[i].ia = c }
            if next[q.b] == nil, let c = rim(q.B) { r[i].ib = c }
        }
        var done = [Bool](repeating: false, count: e.count)
        for pass in 0..<2 {
            for i in e.indices where !done[i] && (pass == 1 || prev[e[i].a] == nil) {
                var k = i, s: Float = 0
                while !done[k] {
                    done[k] = true
                    r[k].s = s
                    s += e[k].L
                    guard let n = next[e[k].b] else { break }
                    k = n
                }
            }
        }
        return r
    }
    /// parapets without the stray blocks: a piece shorter than a step and a half that nothing joins on to is left out
    private func lone(_ e: [Side]) -> [Side] {
        if !lay.measured { return joined(e) }
        var long: [Int32: Float] = [:], at: [Int32: [Int]] = [:]
        for (i, q) in e.enumerated() {
            at[q.a, default: []].append(i)
            at[q.b, default: []].append(i)
        }
        var seen = Set<Int>(), keep: [Side] = []
        for i in e.indices where !seen.contains(i) {
            var run = [i], k = 0
            seen.insert(i)
            while k < run.count {
                for v in [e[run[k]].a, e[run[k]].b] { for j in at[v]! where seen.insert(j).inserted { run.append(j) } }
                k += 1
            }
            let L = run.reduce(0) { $0 + e[$1].L },
                rim = run.contains {
                    let q = e[$0]
                    return min(q.A.x, q.A.y, q.B.x, q.B.y) < 0.3 || max(q.A.x, q.A.y, q.B.x, q.B.y) > 255.7
                }
            if L > 2.2 || rim { keep += run.map { e[$0] } }
        }
        _ = long
        long = [:]
        return joined(keep)
    }
    /// smooth normals: every corner of an area leans as its triangles do on average
    private func normals(_ L: TownLay.Layer) -> [V3] {
        var n = [V3](repeating: V3(0, 0, 0), count: L.owns)
        for t in 0..<L.count {
            let p = (0..<3).map { v3(L.p(t, $0), L.y[t * 3 + $0]) }, c = simd_cross(p[2] - p[0], p[1] - p[0])
            for k in 0..<3 { n[Int(L.own[t * 3 + k])] += c }
        }
        return n.map { simd_length_squared($0) > 1e-12 ? simd_normalize($0) : V3(0, 1, 0) }
    }

    /// surveyed, and not land invented round it
    private func known(_ a: Int32) -> Bool { a < 0 || Int(a) >= lay.real.count || lay.real[Int(a)] }

    // MARK: street level
    private func street(_ garden: TownGarden?, _ areas: [PlanArea]) {
        let L = lay.top, n = normals(L)
        var shared: [Int32: UInt32] = [:], kerbs: [Side] = [], drops: [Side] = [], ends: [Side] = [], pools: [Side] = []
        let flights = garden?.flights.filter { dist($0.head, simd_clamp($0.head, o, o + 256)) < 24 } ?? []
        for f in flights where f.head.x >= o.x && f.head.y >= o.y && f.head.x < o.x + 256 && f.head.y < o.y + 256 {
            f.stone(base, o)
        }
        for t in 0..<L.count {
            let k = L.kind[t]
            if k == .open || k == .house { continue }
            let i = [L.p(t, 0), L.p(t, 1), L.p(t, 2)], y = [L.y[t * 3], L.y[t * 3 + 1], L.y[t * 3 + 2]], area = Int(L.area[t])
            let material = TownFloor.surface[k]!
            var (mat, tint) =
                areas.indices.contains(area)
                ? garden?.surface(areas[area], material) ?? (material, V3(repeating: 1)) : (material, V3(repeating: 1))
            if k == .sport && mat == material { tint = TownFloor.court }
            if !flights.isEmpty && (k == .stairs || k == .sand || k == .lawn) {
                let old = k == .stairs && areas.indices.contains(area) && flights.contains { $0.id == areas[area].id }
                if flights.indices.contains(where: { j in
                    flights[j].cut(walk, o, i, y, old ? .gravel : mat, old ? V3(0.94, 0.99, 1) : tint, remaining: flights[(j + 1)...])
                }) {
                    continue
                }
                if old {
                    walk.triangle(v3(i[0], y[0]), v3(i[2], y[2]), v3(i[1], y[1]), .gravel, V3(0.94, 0.99, 1))
                    continue
                }
            }
            if (k == .stairs || k == .gardenSteps) && lay.measured {
                steps(L, t, road)
            } else if mat == .road {
                let c = (i[0] + i[1] + i[2]) / 3, l = k == .none ? nil : lanes.first { $0.holds(c) }
                let q = (0..<3).map { j -> UInt32 in
                    road.ao = l?.wear(i[j]) ?? 0
                    return road.add(v3(i[j], y[j]), n[Int(L.own[t * 3 + j])], l?.uv(i[j]) ?? V2(0, 512 + 4), V3(1, 1, 1))
                }
                road.tri(q[0], q[2], q[1], mat)
                road.ao = 1
            } else if L.under[t], k == .walk || k == .square, let b = TownBridge.at(bridges, (i[0] + i[1] + i[2]) / 3 + o), b.iron {
                let q = (0..<3).map { j -> UInt32 in
                    let r = i[j] + o - b.a
                    return base.add(
                        v3(i[j], y[j]), n[Int(L.own[t * 3 + j])], V2(simd_dot(r, b.d), simd_dot(r, perp(b.d))), V3(0.34, 0.42, 0.52))
                }
                base.tri(q[0], q[2], q[1], .boards)
            }  // planks across a foot bridge
            else {
                let m = TownLay.drive.contains(k) || k == .stairs || k == .gardenSteps ? road : walk,
                    q = (0..<3).map { j -> UInt32 in
                        let w = L.own[t * 3 + j]
                        if let s = shared[w] { return s }
                        let c = mat == .gravel ? garden?.worn(i[j] + o, tint) ?? tint : tint
                        let s = m.add(v3(i[j], y[j]), n[Int(w)], mat == .foot ? V2(0, 0) : i[j], c)
                        shared[w] = s
                        return s
                    }
                m.tri(q[0], q[2], q[1], mat)
            }
            if L.under[t] && TownBridge.at(bridges, (i[0] + i[1] + i[2]) / 3 + o) == nil {
                let q = (0..<3).map { base.add(v3(i[$0], y[$0] - 1.1), V3(0, -1, 0), i[$0], V3(0.8, 0.8, 0.8)) }
                base.tri(q[0], q[1], q[2], .ashlar)
            }
            // what lies beside it
            for e in 0..<3 {
                let nb = Int(L.nb[t * 3 + e]), a = L.tri[t * 3 + e], b = L.tri[t * 3 + (e + 1) % 3], A = i[e], B = i[(e + 1) % 3],
                    ya = y[e], yb = y[(e + 1) % 3], out = -perp(norm(B - A))
                if nb < 0 {
                    base.wall(A, B, ya - 0.5, yb - 0.5, ya, yb, out: out, .plain)
                    continue
                }
                let g = L.kind[nb]
                if k == .lawn && g == .sand && areas.indices.contains(area) { garden?.wear(thin, L, t, e, areas[area]) }
                if k == .hedge && g != .hedge {
                    let index = Int(L.area[t])
                    let h = areas.indices.contains(index) ? areas[index].h : 0
                    let height = h > 0 ? clampf(Float(h) / 100, 1.1, 2.2) : 1.65
                    ground.hedge(A, B, max(ya, yb) + height)
                }
                if g == .house { continue }
                var s = Side(t: t, e: e, a: a, b: b, A: A, B: B, ya: ya, yb: yb, na: 0, nb: 0)
                if g == .open {
                    let q = (A + B) / 2 + out * 0.06, h = lay.low.find(q).map { lay.low.level(lay.low.y, $0, q) }
                    s.na = h ?? min(ya, yb) - 8
                    for f in [Float(0.02), 0.25, 0.75, 0.98] {
                        let p = mix2(A, B, f) + out * 0.06
                        if let i = lay.low.find(p) { s.na = min(s.na, lay.low.level(lay.low.y, i, p)) }
                    } /* beside a ramp the wall stands on its lower end */
                    s.nb = s.na
                    if let h = h, (ya + yb) / 2 - h < 0.6 {
                        base.wall(A, B, h - 0.3, h - 0.3, ya, yb, out: out, .ashlar)
                        // A high quay can meet the side of a bridge extension without a drop.
                        let j = Int(L.area[t])
                        if lay.extended, areas.indices.contains(j), TownRim.deck(areas[j].id), known(L.area[nb]) { ends.append(s) }
                    } else {
                        drops.append(s)
                    }
                    continue
                }
                guard let ja = L.same(nb, a), let jb = L.same(nb, b) else { continue }
                s.na = L.y[ja]
                s.nb = L.y[jb]
                if k == .water && g != .water {
                    pools.append(s)
                    continue
                }
                if g == .water { continue }
                // only the known ground is fenced: invented blocks behind it have no fences of their own
                if k == .none { continue }
                if g == .none && !known(L.area[t]) { continue }
                if g == .none || known(L.area[t]) && !known(L.area[nb]) {
                    ends.append(s)
                    continue
                }
                if !known(L.area[t]) && known(L.area[nb]) { continue }
                if L.under[nb] && !L.under[t] && TownBridge.at(bridges, (A + B) / 2 + o) == nil {
                    let q = (A + B) / 2 + out * 0.06, h = lay.low.find(q).map { lay.low.level(lay.low.y, $0, q) } ?? ya - 1
                    let step = lay.measured && TownLay.raised.contains(k) && TownLay.raised.contains(g) && max(ya - s.na, yb - s.nb) < 0.75
                    base.wall(
                        A, B, h - 0.4, h - 0.4, step ? min(ya, s.na) - 0.02 : ya, step ? min(yb, s.nb) - 0.02 : yb, out: out, .ashlar,
                        TownFloor.stone)
                }
                let hard = TownLay.raised.contains(k) && TownLay.drive.contains(g)
                if hard {
                    kerbs.append(s)
                    ground.riser(A, B, ya - s.na, yb - s.nb, ya, yb)
                }
                if ya > s.na + 0.004 || yb > s.nb + 0.004 {
                    let la = min(ya, s.na) - 0.04, lb = min(yb, s.nb) - 0.04, tall = max(ya - s.na, yb - s.nb) > 0.45, w = dist(A, B)
                    if lay.measured && !hard && TownLay.raised.contains(k) && TownLay.raised.contains(g) && k != .stairs && g != .stairs
                        && k != .gardenSteps && g != .gardenSteps
                        && max(ya - s.na, yb - s.nb) < 0.75
                    {  // two pavements at different heights: a granite step with a nosing
                        let ha = max(ya - s.na, 0), hb = max(yb - s.nb, 0), i = perp(norm(B - A))
                        walk.ao = 0.85
                        walk.quad(
                            v3(A, la), v3(B, lb), v3(B, yb), v3(A, ya), .kerb, uv: (V2(0, -0.04), V2(w, -0.04), V2(w, hb), V2(0, ha)),
                            n: v3(out, 0))
                        walk.ao = 1
                        if max(ha, hb) > 0.03 {
                            let u = norm(B - A), a = A
                            coat([A, B, B + i * 0.32, A + i * 0.32], on: TownLay.raised, .kerb, 0.006) {
                                V2(simd_dot($0 - a, u), 0.19 + simd_dot($0 - a, i))
                            }
                        }
                    } else if tall {
                        base.wall(A, B, la, lb, ya, yb, out: out, .ashlar, TownFloor.stone)
                    } else if !lay.measured || !hard {
                        walk.quad(
                            v3(A, la), v3(B, lb), v3(B, yb), v3(A, ya), .kerb, uv: (V2(0, -0.04), V2(w, -0.04), V2(w, 0.16), V2(0, 0.16)),
                            n: v3(out, 0))
                    }
                }
            }
        }
        for q in joined(pools) { basin(q) }
        let K = joined(kerbs)
        var near: [Int: [(V2, V2)]] = [:]
        if lay.measured {
            for q in K {
                let n = max(1, Int((q.L / 0.9).rounded(.up)))
                for i in 0..<n {
                    let a = mix2(q.A, q.B, Float(i) / Float(n)), b = mix2(q.A, q.B, Float(i + 1) / Float(n))
                    near[City.key((a + b) / 2, 1.5), default: []].append((a, b))
                }
            }
        }
        for q in K { kerb(q, near) }
        edges = K.map { TownPave.Edge(A: $0.A, B: $0.B, ia: $0.ia, ib: $0.ib, a: $0.a, b: $0.b, up: min($0.ya - $0.na, $0.yb - $0.nb)) }
        for q in lone(drops) { parapet(q) }
        for q in joined(ends) { TownRim.close(self, q.A, q.B, q.ya, q.yb, q.s, q.ia, q.ib, lay.top.kind[q.t]) }
        lines()
    }
    /// A stone lip above both the water and the walk, joined round the corners.
    private func basin(_ q: Side) {
        let a = q.A, b = q.B, c = a + q.ia * 0.42, d = b + q.ib * 0.42
        let u = max(q.ya, q.na) + 0.38, v = max(q.yb, q.nb) + 0.38
        let i = perp(q.u)
        base.wall(a, b, q.na - 0.25, q.nb - 0.25, u, v, out: -i, .ashlar, TownFloor.stone)
        base.wall(d, c, q.yb - 0.25, q.ya - 0.25, v, u, out: i, .ashlar, TownFloor.stone)
        base.quad(v3(a, u), v3(b, v), v3(d, v), v3(c, u), .plain, TownFloor.cap, n: V3(0, 1, 0))
        ground.line(a, b, max(u, v))
    }

    /// height of the painted road at a place; nil beside it
    private func on(_ p: V2, _ want: Set<Ground>) -> Float? {
        lay.top.find(p).flatMap { want.contains(lay.top.kind[$0]) ? lay.top.level(lay.top.y, $0, p) : nil }
    }
    /// a flat piece laid on the ground, cut to the triangles below it: it can neither float nor sink in
    func coat(_ q: [V2], on want: Set<Ground>, _ m: M, _ up: Float, _ c: V3 = V3(1, 1, 1), thin small: Bool = false, _ uv: (V2) -> V2) {
        let T = lay.top, paint = small ? thin : self.paint
        T.drape(q, { want.contains(T.kind[$0]) }) { t, r in
            let id = r.map { paint.add(v3($0, T.level(T.y, t, $0) + up), V3(0, 1, 0), uv($0), c) }
            for k in 1..<(r.count - 1) { paint.tri(id[0], id[k + 1], id[k], m) }
        }
    }
    /// what of a strip reaches over the border of this square: the neighbour has the ground there but does not know of the strip. Laid at the height of the edge it belongs to
    private func over(_ q: [V2], _ m: M, _ up: Float, _ y: (V2) -> Float, _ uv: (V2) -> V2) {
        if q.allSatisfy({ $0.x > -0.002 && $0.y > -0.002 && $0.x < 256.002 && $0.y < 256.002 }) { return }
        var rest = q
        func cut(_ q: [V2], _ f: (V2) -> Float) -> [V2] {
            var r: [V2] = []
            for i in q.indices {
                let u = q[i], v = q[(i + 1) % q.count], s = f(u), e = f(v)
                if s >= 0 {
                    r.append(u)
                    if e < 0 { r.append(mix2(u, v, s / (s - e))) }
                } else if e > 0 {
                    r.append(mix2(u, v, s / (s - e)))
                }
            }
            return r
        }
        for f in [{ -$0.x }, { $0.x - 256 }, { -$0.y }, { $0.y - 256 }] as [(V2) -> Float] {
            let out = cut(rest, f)
            if out.count > 2 {
                let id = out.map { paint.add(v3($0, y($0) + up), V3(0, 1, 0), uv($0), V3(1, 1, 1)) }
                for k in 1..<(id.count - 1) { paint.tri(id[0], id[k + 1], id[k], m) }
            }
            rest = cut(rest) { -f($0) }
            if rest.count < 3 { return }
        }
    }
    /// granite along the edge of a pavement as high as the real one, and at its foot the gutter: a smooth strip of asphalt, as in nearly every street of the 6th.
    /// Its second coordinate is negative, which tells the shader that this is no pavement
    private func kerb(_ q: Side, _ near: [Int: [(V2, V2)]]) {
        let la = min(q.ya, q.na) - 0.04, lb = min(q.yb, q.nb) - 0.04, ha = max(q.ya - q.na, 0), hb = max(q.yb - q.nb, 0),
            n = v3(-perp(q.u), 0)
        if !lay.measured { return }
        if ha > 0.004 || hb > 0.004 {
            walk.ao = 0.8
            walk.quad(
                v3(q.A, la), v3(q.B, lb), v3(q.B, q.yb), v3(q.A, q.ya), .kerb,
                uv: (V2(q.s, -0.04), V2(q.s + q.L, -0.04), V2(q.s + q.L, hb), V2(q.s, ha)), n: n)
            walk.ao = 1
        }
        let u = q.u, i = perp(u), ka = simd_dot(q.ia, u), kb = simd_dot(q.ib, u)
        // round a bend the stones open like a fan: both ends of a piece have the length of their neighbours there
        func uv(_ p: V2, _ v: Float, _ s: Float) -> V2 {
            let x = simd_dot(p - q.A, u), y = simd_dot(p - q.A, i), w = q.L + (kb - ka) * y
            return V2(q.s + (w > q.L * 0.3 ? (x - ka * y) / w * q.L : x), v + s * y)
        }
        func along(_ p: V2, _ a: Float, _ b: Float) -> Float { mix(a, b, clampf(simd_dot(p - q.A, u) / max(q.L, 1e-3), 0, 1)) }
        let top = [q.A, q.B, q.B + q.ib * City.stoneW, q.A + q.ia * City.stoneW]
        coat(top, on: TownLay.raised, .kerb, 0.006) { uv($0, 0.19, 0.83) }
        over(top, .kerb, 0.008, { along($0, q.ya, q.yb) }) { uv($0, 0.19, 0.83) }
        if lay.top.kind[Int(lay.top.nb[q.t * 3 + q.e])] == .road || lay.top.kind[Int(lay.top.nb[q.t * 3 + q.e])] == .cross {
            let low = [q.A - q.ia * City.gutterW, q.B - q.ib * City.gutterW, q.B, q.A], g = City.gutterW
            // two edges close to each other share the ground between them: each has the gutter nearer to it, so that no strip lies over the other
            func other(_ p: V2, _ own: Float) -> Bool {
                for x in -1...1 {
                    for y in -1...1 {
                        for (a, b) in near[City.key(p + V2(Float(x), Float(y)) * 1.5, 1.5)] ?? [] {
                            let d = b - a, t = clampf(simd_dot(p - a, d) / max(simd_length_squared(d), 1e-6), 0, 1)
                            if dist(p, a + d * t) < own - 0.012 { return true }
                        }
                    }
                }
                return false
            }
            let tight = stride(from: Float(0), through: 1, by: min(1, 0.4 / max(q.L, 0.01))).contains {
                other(mix2(q.A - q.ia * g, q.B - q.ib * g, $0), g)
            }
            if tight {
                let rows = 8, n = max(1, Int((q.L / 0.10).rounded(.up))), high = abs(ka - kb) > 0.03 ? 2 : rows
                var own = [Bool](repeating: false, count: n * rows)
                for j in 0..<n {
                    let e = (Float(j) + 0.5) / Float(n), a0 = mix2(q.A, q.B, e), ia = mix2(q.ia, q.ib, e)
                    for r in 0..<rows {
                        let m = a0 - ia * ((Float(r) + 0.5) / Float(rows) * g)
                        own[j * rows + r] = !other(m, abs(simd_dot(m - q.A, i)))
                    }
                }
                // squares of the grid that lie together make one piece, as long as it goes and then as wide
                for r in 0..<rows {
                    var j = 0
                    while j < n {
                        if !own[j * rows + r] {
                            j += 1
                            continue
                        }
                        var k = j
                        while k < n && own[k * rows + r] { k += 1 }
                        var s = r + 1
                        while s < rows && s - r < high && (j..<k).allSatisfy({ own[$0 * rows + s] }) { s += 1 }
                        for t in j..<k { for w in r..<s { own[t * rows + w] = false } }
                        let e = Float(j) / Float(n), h = Float(k) / Float(n), a = Float(r) / Float(rows) * g,
                            b = Float(s) / Float(rows) * g, a0 = mix2(q.A, q.B, e), b0 = mix2(q.A, q.B, h), ia = mix2(q.ia, q.ib, e),
                            ib = mix2(q.ia, q.ib, h)
                        coat([a0 - ia * b, b0 - ib * b, b0 - ib * a, a0 - ia * a], on: [.road, .cross], .foot, 0.005) { uv($0, 0, 1) }
                        j = k
                    }
                }
            } else {
                let rows = min(4, max(1, Int((abs(ka - kb) * g * 25).rounded(.up))))
                for r in 0..<rows {
                    let a = Float(r) / Float(rows) * City.gutterW, b = Float(r + 1) / Float(rows) * City.gutterW
                    coat([q.A - q.ia * b, q.B - q.ib * b, q.B - q.ib * a, q.A - q.ia * a], on: [.road, .cross], .foot, 0.005) {
                        uv($0, 0, 1)
                    }
                }
            }
            over(low, .foot, 0.010, { along($0, q.na, q.nb) }) { uv($0, 0, 1) }
        }
    }

    /// the edge above the river: quay wall or side of a bridge, with a parapet on top. A bridge has its own; people on the bank below pass under the arches
    private func parapet(_ q: Side) {
        let L = lay.top, deck = L.under[q.t], mid = (q.A + q.B) / 2 + o, b = deck ? TownBridge.at(bridges, mid) : nil, out = -perp(q.u)
        var foot = q.na - 1.2
        let stone = TownFloor.stone
        // where the bank beside a ramp lies deeper than the plan said, the wall goes down to it
        if !deck {
            for s: Float in [0, 0.5, 1] {
                for d: Float in [0.25, 1.2] {
                    let p = mix2(q.A, q.B, s) + out * d
                    if let i = lay.low.find(p) { foot = min(foot, lay.low.level(lay.low.y, i, p) - 0.5) }
                }
            }
        }
        if let b = b {
            let n = max(1, Int((q.L / 0.8).rounded(.up)))
            for k in 0..<n {
                let s0 = Float(k) / Float(n), s1 = Float(k + 1) / Float(n), p = mix2(q.A, q.B, s0), r = mix2(q.A, q.B, s1),
                    y0 = mix(q.ya, q.yb, s0), y1 = mix(q.ya, q.yb, s1)
                base.wall(
                    p, r, b.foot(p + o, y0), b.foot(r + o, y1), y0, y1, out: out, b.iron ? .iron : .ashlar, b.iron ? TownFloor.iron : stone)
            }
            // a string course under the parapet
            if !b.iron {
                let w: Float = 0.16
                for (h0, h1) in [(Float(-0.34), Float(0))] {
                    base.wall(q.A - q.ia * w, q.B - q.ib * w, q.ya + h0, q.yb + h0, q.ya + h1, q.yb + h1, out: out, .plain, TownFloor.cap)
                    base.quad(
                        v3(q.A, q.ya + h0), v3(q.B, q.yb + h0), v3(q.B - q.ib * w, q.yb + h0), v3(q.A - q.ia * w, q.ya + h0), .plain,
                        TownFloor.cap * 0.7, n: V3(0, -1, 0))
                    base.quad(
                        v3(q.A, q.ya + h1), v3(q.B, q.yb + h1), v3(q.B - q.ib * w, q.yb + h1), v3(q.A - q.ia * w, q.ya + h1), .plain,
                        TownFloor.cap, n: V3(0, 1, 0))
                }
            }
        } else {
            base.wall(q.A, q.B, deck ? q.ya - 1.1 : foot, deck ? q.yb - 1.1 : foot, q.ya, q.yb, out: out, .ashlar, stone)
        }
        let low = deck ? (b.map { min($0.foot(q.A + o, q.ya), $0.foot(q.B + o, q.yb)) } ?? min(q.ya, q.yb) - 1.1) : -100
        if b?.iron == true {
            rail(q)
            ground.line(q.A, q.B, max(q.ya, q.yb) + 1.1, lo: low)
            return
        }
        let w: Float = 0.36, h: Float = 0.90, c: Float = 0.14, e: Float = 0.05, A2 = q.A + q.ia * w, B2 = q.B + q.ib * w
        base.wall(q.A, q.B, q.ya, q.yb, q.ya + h, q.yb + h, out: out, .ashlar, stone)
        // its foot stands in the pavement, however that slopes
        base.wall(B2, A2, q.yb - 0.32, q.ya - 0.32, q.yb + h, q.ya + h, out: -out, .ashlar, stone)
        let a0 = q.A - q.ia * e, b0 = q.B - q.ib * e, a1 = q.A + q.ia * (w + e), b1 = q.B + q.ib * (w + e), n = V3(out.x, 0, out.y),
            cap = TownFloor.cap
        base.quad(v3(a0, q.ya + h + c), v3(b0, q.yb + h + c), v3(b1, q.yb + h + c), v3(a1, q.ya + h + c), .plain, cap, n: V3(0, 1, 0))
        base.quad(v3(a0, q.ya + h), v3(b0, q.yb + h), v3(b0, q.yb + h + c), v3(a0, q.ya + h + c), .plain, cap, n: n)
        base.quad(v3(a1, q.ya + h), v3(b1, q.yb + h), v3(b1, q.yb + h + c), v3(a1, q.ya + h + c), .plain, cap, n: -n)
        base.quad(v3(a1, q.ya + h), v3(b1, q.yb + h), v3(B2, q.yb + h), v3(A2, q.ya + h), .plain, cap * 0.7, n: V3(0, -1, 0))
        base.quad(v3(q.A, q.ya + h), v3(q.B, q.yb + h), v3(b0, q.yb + h), v3(a0, q.ya + h), .plain, cap * 0.7, n: V3(0, -1, 0))
        // the round bays over the piers have a stone bench along the parapet
        if let b = b, lay.measured, [q.A, q.B].allSatisfy({ abs(simd_dot($0 + o - b.a, perp(b.d))) > b.half + 0.55 }) {
            let z: Float = 0.46, d: Float = 0.42, r: Float = 0.05, a2 = q.A + q.ia * (w + d), b2 = q.B + q.ib * (w + d),
                a3 = q.A + q.ia * (w + d + r), b3 = q.B + q.ib * (w + d + r)
            base.wall(b2, a2, q.yb - 0.32, q.ya - 0.32, q.yb + z - 0.10, q.ya + z - 0.10, out: -out, .plain, cap * 0.92)
            base.quad(v3(A2, q.ya + z), v3(B2, q.yb + z), v3(b3, q.yb + z), v3(a3, q.ya + z), .plain, cap, n: V3(0, 1, 0))
            base.quad(v3(a3, q.ya + z - 0.10), v3(b3, q.yb + z - 0.10), v3(b3, q.yb + z), v3(a3, q.ya + z), .plain, cap, n: -n)
            base.quad(
                v3(a3, q.ya + z - 0.10), v3(b3, q.yb + z - 0.10), v3(b2, q.yb + z - 0.10), v3(a2, q.ya + z - 0.10), .plain, cap * 0.6,
                n: V3(0, -1, 0))
            ground.line(a2, b2, max(q.ya, q.yb) + z, lo: low)
        }
        if L.nb[q.t * 3 + (q.e + 2) % 3] < 0 || true { ends(q, w, h + c) }
        ground.line((A2 + q.A) / 2, (B2 + q.B) / 2, max(q.ya, q.yb) + h + c, lo: low)
        ground.line((A2 + q.A) / 2, q.A, q.ya + h + c, lo: low)
        ground.line((B2 + q.B) / 2, q.B, q.yb + h + c, lo: low)
    }
    /// closes a parapet where nothing joins on: the end beside a flight of steps
    private func ends(_ q: Side, _ w: Float, _ h: Float) {
        for (p, i, y, d) in [(q.A, q.ia, q.ya, -q.u), (q.B, q.ib, q.yb, q.u)] where simd_length_squared(i - perp(q.u)) < 1e-6 {
            base.quad(v3(p, y - 0.32), v3(p + i * w, y - 0.32), v3(p + i * w, y + h), v3(p, y + h), .ashlar, TownFloor.stone, n: v3(d, 0))
        }
    }
    /// iron railing of a foot bridge: posts, two rails, a lattice between them
    private func rail(_ q: Side) {
        let i: Float = 0.10, c = TownFloor.iron, A = q.A + q.ia * i, B = q.B + q.ib * i
        func bar(_ y: Float, _ h: Float, _ t: Float) {
            for (s, f) in [(t, Float(1)), (-t, -1)] {
                let a = A + q.ia * s, b = B + q.ib * s
                base.quad(v3(a, q.ya + y), v3(b, q.yb + y), v3(b, q.yb + y + h), v3(a, q.ya + y + h), .iron, c, n: v3(perp(q.u) * f, 0))
            }
            base.quad(
                v3(A + q.ia * t, q.ya + y + h), v3(B + q.ib * t, q.yb + y + h), v3(B - q.ib * t, q.yb + y + h),
                v3(A - q.ia * t, q.ya + y + h), .iron, c, n: V3(0, 1, 0))
        }
        bar(1.06, 0.07, 0.05)
        bar(0.10, 0.05, 0.025)
        let n = max(1, Int((q.L / 1.5).rounded()))
        for k in 0...n {
            let f = Float(k) / Float(n), p = mix2(A, B, f), y = mix(q.ya, q.yb, f)
            base.beam(v3(p, y - 0.1), v3(p, y + 1.08), 0.05, .iron, c)
            if k < n {
                let p1 = mix2(A, B, Float(k + 1) / Float(n)), y1 = mix(q.ya, q.yb, Float(k + 1) / Float(n))
                for j in 0..<3 {
                    let u = Float(j) / 3, v = Float(j + 1) / 3
                    paint.beam(v3(mix2(p, p1, u), mix(y, y1, u) + 0.14), v3(mix2(p, p1, v), mix(y, y1, v) + 1.05), 0.018, .iron, c)
                    paint.beam(v3(mix2(p, p1, v), mix(y, y1, v) + 0.14), v3(mix2(p, p1, u), mix(y, y1, u) + 1.05), 0.018, .iron, c)
                }
            }
        }
    }

    // MARK: steps
    /// one triangle of a flight of stairs, cut into treads of 15.5 cm. The height over the sea counts them, so that neighbours always fit
    private func steps(_ L: TownLay.Layer, _ t: Int, _ m: Mesh) {
        let R = TownLay.step, P = (0..<3).map { v3(L.p(t, $0), L.y[t * 3 + $0]) }, lo = min(P[0].y, P[1].y, P[2].y),
            hi = max(P[0].y, P[1].y, P[2].y), c = V3(0.92, 0.91, 0.88)
        var n = simd_cross(P[2] - P[0], P[1] - P[0])
        n = simd_length(n) > 1e-7 ? simd_normalize(n) : V3(0, 1, 0)
        let flat = hi - lo < 0.02 || simd_length(V2(n.x, n.z)) < 0.05, down = norm(V2(n.x, n.z))
        func cut(_ q: [V3], _ y: Float, _ keep: Float) -> [V3] {
            var r: [V3] = []
            for i in q.indices {
                let a = q[i], b = q[(i + 1) % q.count], s = (a.y - y) * keep, e = (b.y - y) * keep
                if s >= 0 {
                    r.append(a)
                    if e < 0 { r.append(a + (b - a) * (s / (s - e))) }
                } else if e > 0 {
                    r.append(a + (b - a) * (s / (s - e)))
                }
            }
            return r
        }
        if flat {
            let q = P.map { m.add($0, V3(0, 1, 0), V2($0.x, $0.z), c) }
            m.tri(q[0], q[2], q[1], .slabs)
        } else {
            for k in Int((lo / R).rounded(.down))...Int((hi / R).rounded(.down)) {
                let y0 = Float(k) * R, q = cut(cut(P, y0, 1), y0 + R, -1), top = y0 + R / 2
                if q.count < 3 { continue }
                let id = q.map { m.add(V3($0.x, top, $0.z), V3(0, 1, 0), V2($0.x, $0.z), c) }
                for i in 1..<(q.count - 1) { m.tri(id[0], id[i + 1], id[i], .slabs) }
                let f = q.indices.filter { abs(q[$0].y - y0) < 1e-4 }
                if f.count == 2 {
                    let a = V2(q[f[0]].x, q[f[0]].z), b = V2(q[f[1]].x, q[f[1]].z)
                    if dist(a, b) > 0.01 {
                        ground.riser(a, b, R, R, top, top, -down)
                        m.wall(a, b, y0 - R / 2, y0 - R / 2, top, top, out: down, .slabs, c * 0.86)
                    }
                }
            }
        }
        // cheeks: nothing shows between the treads and what lies beside them
        for e in 0..<3 {
            let nb = Int(L.nb[t * 3 + e])
            if nb >= 0 && L.area[nb] == L.area[t] { continue }
            let a = P[e], b = P[(e + 1) % 3], out = -perp(norm(V2(b.x - a.x, b.z - a.z))), W = max(1, Int(abs(a.y - b.y) / R * 2))
            for k in 0..<W {
                let p = a + (b - a) * (Float(k) / Float(W)), q = a + (b - a) * (Float(k + 1) / Float(W)), y = (p.y + q.y) / 2,
                    tr = flat ? y : ((y / R).rounded(.down) + 0.5) * R, A = V2(p.x, p.z), B = V2(q.x, q.z)
                m.wall(A, B, y - 0.35, y - 0.35, tr, tr, out: out, .slabs, c * 0.8)
                m.wall(B, A, tr - 0.05, tr - 0.05, q.y, p.y, out: -out, .slabs, c * 0.8)
            }
        }
    }

    // MARK: the river bank and the water
    private func bank(_ areas: [PlanArea]) {
        let L = lay.low, n = normals(L)
        var shared: [Int32: UInt32] = [:]
        // one floor of large setts from the wall to the edge, its rows across the river's way, ramps and all
        let laid: Set<Ground> = lay.measured && river != nil ? [.quay, .road, .cross, .walk, .square, .mixed, .setts, .isle, .none] : []
        func setts(_ t: Int, _ p: V2) -> V2 {
            let a = Int(L.area[t]), d = river!.along(a < areas.count ? areas[a].id : -1), w = p + o
            return V2(simd_dot(w, perp(d)), simd_dot(w, d) + 5242.88) * 0.72
        }
        for t in 0..<L.count {
            let k = L.kind[t], i = [L.p(t, 0), L.p(t, 1), L.p(t, 2)], y = [L.y[t * 3], L.y[t * 3 + 1], L.y[t * 3 + 2]], wet = k == .water
            if k == .stairs || k == .gardenSteps {
                steps(L, t, base)
            } else {
                let m = wet ? base : walk,
                    q = (0..<3).map { j -> UInt32 in
                        let w = L.own[t * 3 + j]
                        if let s = shared[w] { return s }
                        let s = m.add(
                            v3(i[j], y[j]), wet ? V3(0, 1, 0) : n[Int(w)], laid.contains(k) ? setts(t, i[j]) : i[j],
                            laid.contains(k) ? V3(0.80, 0.79, 0.76) : V3(1, 1, 1))
                        shared[w] = s
                        return s
                    }
                m.tri(q[0], q[2], q[1], laid.contains(k) ? .sett : (TownFloor.surface[k] ?? .slabs))
            }
            if wet { continue }
            for e in 0..<3 {
                let nb = Int(L.nb[t * 3 + e]), a = L.tri[t * 3 + e], b = L.tri[t * 3 + (e + 1) % 3], A = i[e], B = i[(e + 1) % 3],
                    ya = y[e], yb = y[(e + 1) % 3], out = -perp(norm(B - A)), mid = (A + B) / 2
                if nb == -1 {
                    base.wall(A, B, ya - 0.5, yb - 0.5, ya, yb, out: out, .ashlar)
                    continue
                }
                if nb == -2 {  // land beside it: where the street runs over the bank its foundations show
                    // its top follows the street above in short pieces: one long straight edge comes up through the roadway where that sinks
                    if let u = lay.top.find(mid - out * 0.06), lay.top.under[u], lay.top.kind[u] != .open {
                        let h = lay.top.level(lay.top.y, u, mid)
                        if h - max(ya, yb) > 1.2 {
                            let N = max(1, Int((dist(A, B) / 0.8).rounded(.up)))
                            func roof(_ p: V2) -> Float {
                                [Float(-0.06), 0.3].reduce(h) { m, o in
                                    let q = p - out * o
                                    return lay.top.find(q).flatMap {
                                        lay.top.kind[$0] == .open || lay.top.kind[$0] == .house
                                            ? nil : min(m, lay.top.level(lay.top.y, $0, q))
                                    } ?? m
                                } - 0.05
                            }
                            for w in 0..<N {
                                let s0 = Float(w) / Float(N), s1 = Float(w + 1) / Float(N), p = mix2(A, B, s0), q = mix2(A, B, s1)
                                base.wall(
                                    p, q, mix(ya, yb, s0) - 0.3, mix(ya, yb, s1) - 0.3, roof(p), roof(q), out: -out, .ashlar,
                                    TownFloor.stone)
                            }
                            ground.wall(B, A, h, low: true)
                        }
                    }
                    continue
                }
                guard let ja = L.same(nb, a), let jb = L.same(nb, b) else { continue }
                let na = L.y[ja], nbb = L.y[jb]
                // the bank ends at a works fence too
                if L.kind[nb] != .water && lay.real[Int(L.area[t])] && !lay.real[Int(L.area[nb])] {
                    let v = -out
                    TownRim.close(self, A, B, ya, yb, simd_dot(A, norm(B - A)), v, v, k, low: true)
                }
                if L.kind[nb] == .water {
                    base.wall(A, B, na + 0.55, nbb + 0.55, ya, yb, out: out, .ashlar, TownFloor.stone * 0.9)
                    // the foot is always wet and green
                    base.wall(A, B, na - 1, nbb - 1, na + 0.55, nbb + 0.55, out: out, .ashlar, V3(0.36, 0.38, 0.28))
                    let w: Float = 0.45, p = perp(norm(B - A)) * w
                    walk.quad(
                        v3(A, ya + 0.012), v3(B, yb + 0.012), v3(B + p, yb + 0.012), v3(A + p, ya + 0.012), .kerb,
                        uv: (V2(0, 0.19), V2(dist(A, B), 0.19), V2(dist(A, B), 0.44), V2(0, 0.44)), n: V3(0, 1, 0))
                    // the river of the plan goes on under a street: where a ramp begins there at the height of the street nothing keeps one from walking on to it. Looked at metre by metre, two metres out; what lies behind the works fence stays closed
                    func firm(_ q: V2, _ y: Float) -> Bool {
                        [Float(0.3), 1, 2].allSatisfy { d in
                            let e = q + out * d
                            guard let u = lay.top.find(e), lay.top.kind[u] != .open, lay.real[Int(lay.top.area[u])] else { return false }
                            return abs(lay.top.level(lay.top.y, u, e) - y) < 0.6
                        }
                    }
                    let m = max(1, Int((dist(A, B) / 1).rounded(.up)))
                    func on(_ i: Int) -> Bool {
                        let s = Float(i) / Float(m)
                        return firm(mix2(A, B, s), mix(ya, yb, s))
                    }
                    let free = (0...m).map(on)
                    if free.contains(true) {
                        for i in 0..<m where !(free[i] && free[i + 1]) {
                            let s0 = Float(i) / Float(m), s1 = Float(i + 1) / Float(m), u = mix2(A, B, s0), v = mix2(A, B, s1)
                            ground.line(u + p * 0.4, v + p * 0.4, max(ya, yb) + 1.2, low: true)
                            ground.line(u, u + p * 0.4, mix(ya, yb, s0) + 1.2, low: true)
                            ground.line(v, v + p * 0.4, mix(ya, yb, s1) + 1.2, low: true)
                        }
                        continue
                    }
                    ground.line(A + p * 0.4, B + p * 0.4, max(ya, yb) + 1.2, low: true)
                    ground.line(A, A + p * 0.4, ya + 1.2, low: true)
                    ground.line(B, B + p * 0.4, yb + 1.2, low: true)
                    continue
                }
                if ya > na + 0.004 || yb > nbb + 0.004 {
                    base.wall(A, B, min(ya, na) - 0.05, min(yb, nbb) - 0.05, ya, yb, out: out, .ashlar, TownFloor.stone)
                    if max(ya - na, yb - nbb) > 0.6 { ground.line(A, B, max(ya, yb) + 1, low: true) }
                }
            }
        }
    }

    // MARK: what is painted
    /// is there raised ground, or the gutter at its foot, under a painted line?
    private func nearKerb(_ p: V2) -> Bool {
        (0..<9).contains { k in
            let a = Float(k) * .pi / 4, q = k == 8 ? p : p + V2(cos(a), sin(a)) * (City.gutterW + 0.10)
            return lay.what(q).map { TownLay.raised.contains($0) } ?? false
        }
    }
    private func lines() {
        let hard: Set<Ground> = [.road], T = lay.top
        if T.count == 0 { return }
        for l in lanes where l.cls >= 1 && !l.inner {
            var d = RNG(UInt64(l.id) &+ 909)
            let age = d.r(0.10, 0.62), r = perp(l.d),
                over = lay.measured ? lanes.filter { $0.id != l.id && $0.cls >= 1 && abs(cross2($0.d, l.d)) > 0.26 } : []
            /// the middle of a crossing stays free: no line runs on where another street has its lanes
            func open(_ s: Float, _ o: Float) -> Bool {
                let p = l.a + l.d * s + r * o
                return !over.contains { m in
                    let q = p - m.a, t = simd_dot(q, m.d)
                    return t > m.s0 - 3 && t < m.s1 + 3 && abs(simd_dot(q, perp(m.d)) - m.mid) < (m.free > 0 ? m.free : m.w / 2) + 0.9
                }
            }
            /// no line runs over the kerb of an island or over the setts round it
            func bare(_ s: Float, _ o: Float) -> Bool {
                !lay.measured || ![s - 0.8, s, s + 0.8].contains { nearKerb(l.a + l.d * $0 + r * o) }
            }
            func mark(_ s: Float, _ o: Float, _ long: Float, _ wide: Float, _ worn: Float) {
                let c = [V2(-long, -wide), V2(long, -wide), V2(long, wide), V2(-long, wide)].map {
                    l.a + l.d * (s + $0.x * 0.5) + r * (o + $0.y * 0.5)
                }
                paint.ao = 1 - worn
                coat(c, on: hard, .mark, 0.008, City.white) { l.uv($0) }
                paint.ao = 1
            }
            for o0 in l.lines {
                let o = o0 + l.mid
                var s = l.s0 + (l.free > 0 ? 2 : 8.5)
                while s < l.s1 - (l.free > 0 ? 1.5 : 8) {
                    let mid = o0 == 0, w = clampf(age + d.r(-0.1, 0.15), 0, 1)
                    if !over.isEmpty && !(open(s - 1.4, o) && open(s + 1.4, o)) {
                        s += mid ? 4.5 : 5
                        continue
                    }
                    if mid {
                        // Nobody may cross the middle before a stop line: unbroken there, double where a street has several lanes each way.
                        let solid = !l.one && (l.stop.0 && s - l.s0 < 22 || l.stop.1 && l.s1 - s < 22)
                        for k in 0..<(solid ? 3 : 2) {
                            let m = s - 0.75 + Float(k) * 1.5
                            if m + 0.75 > l.s1 - 1 || !bare(m, o) { continue }
                            for side in solid && l.n > 1 ? [-Float(0.12), 0.12] : [0] { mark(m, o + side, 1.5, 0.12, w) }
                        }
                        s += 4.5
                    } else {
                        if bare(s, o) { mark(s, o, 1.5, 0.12, w) }
                        s += 5
                    }
                }
            }
            for (z, stop, at, sg) in [(l.cross.0, l.stop.0, l.s0, Float(1)), (l.cross.1, l.stop.1, l.s1, Float(-1))] {
                if z {
                    var o = -l.w * 0.5 + 0.75
                    while o < l.w * 0.5 - 0.4 {
                        let w = clampf(age * 0.8 + d.r(-0.08, 0.12), 0, 1)
                        mark(at + sg * (City.backOff - 0.7), o, 1.4, 0.5, w)
                        mark(at + sg * (City.backOff + 0.7), o, 1.4, 0.5, w)
                        o += 1
                    }
                }
                if stop {
                    var o: Float = 0.5
                    while o < l.w * 0.5 - 0.5 {
                        mark(at + sg * City.stopBack, -sg * o, 0.15, 0.5, age)
                        o += 1
                    }
                }
            }
        }
    }
    /// what the plan knows to be painted: crossings, stop lines at lights, the edges of bus and cycle lanes
    func painted(_ t: PlanTile, _ h: TownHints) {
        func P(_ m: MM) -> V2 { V2(Float(m.x - t.lo.x) / 1000, Float(m.y - t.lo.y) / 1000) }
        for a in t.areas where a.kind == .cross && a.id < TownRim.id {
            let r = a.rings[0].map(P), c = r.reduce(V2(0, 0), +) / Float(r.count)
            zebra(r, h.way(c + o) ?? V2(0, 1), UInt64(a.id))
        }
        for q in h.stops {
            let p = q.0 - o
            if p.x < -20 || p.y < -20 || p.x > 276 || p.y > 276 { continue }
            var g = RNG(UInt64(abs(q.0.x) * 10))
            let r = perp(q.1), w: Float = 0.15
            var x = -q.2 + 0.4
            while x < q.2 - 0.4 {
                let c = p + r * x
                paint.ao = 1 - g.r(0.1, 0.4)
                coat(
                    [c - q.1 * w - r * 0.25, c - q.1 * w + r * 0.25, c + q.1 * w + r * 0.25, c + q.1 * w - r * 0.25], on: [.road], .mark,
                    0.008, City.white
                ) { k in lanes.first { $0.holds(k) }?.uv(k) ?? V2(0, 512 + 4) }
                paint.ao = 1
                x += 1
            }
        }
        for (i, l) in t.lines.enumerated() where l.kind == .bus || l.kind == .cycle {
            stroke(l.p.map(P), closed: l.closed, l.kind == .bus ? 0.18 : 0.12, 3, 1.33, 0.18 + Float(i % 5) * 0.08)
        }
    }
    /// a marked crossing of the plan: stripes half a metre wide along the way the cars go, cut to its outline
    func zebra(_ ring: [V2], _ d: V2, _ seed: UInt64) {
        let r = perp(d)
        var g = RNG(seed), lo = Float.infinity, hi = -Float.infinity
        for p in ring {
            let s = simd_dot(p, r)
            lo = min(lo, s)
            hi = max(hi, s)
        }
        let n = max(1, Int((hi - lo - 0.3).rounded(.down))), off = lo + (hi - lo - Float(n) + 0.5) / 2, age = g.r(0.08, 0.5)
        for k in 0..<n {
            let a = off + Float(k), b = a + 0.5
            for q in TownFloor.slice(ring, r, a, b) {
                paint.ao = 1 - clampf(age + g.r(-0.08, 0.14), 0, 1)
                coat(q, on: [.cross, .road], .mark, 0.008, City.white) { p in lanes.first { $0.holds(p) }?.uv(p) ?? V2(0, 512 + 4) }
            }
        }
        paint.ao = 1
    }
    /// the parts of an outline between two parallels: first cut into triangles, so that bent outlines come out right
    static func slice(_ ring: [V2], _ r: V2, _ a: Float, _ b: Float) -> [[V2]] {
        func cut(_ q: [V2], _ m: Float, _ keep: Float) -> [V2] {
            var o: [V2] = []
            for i in q.indices {
                let u = q[i], v = q[(i + 1) % q.count], s = (simd_dot(u, r) - m) * keep, e = (simd_dot(v, r) - m) * keep
                if s >= 0 {
                    o.append(u)
                    if e < 0 { o.append(u + (v - u) * (s / (s - e))) }
                } else if e > 0 {
                    o.append(u + (v - u) * (s / (s - e)))
                }
            }
            return o
        }
        let q = cut(cut(ring, a, 1), b, -1)
        return q.count > 2 ? [q] : []
    }
    /// a painted line of the plan: strokes and gaps along it
    func stroke(_ p: [V2], closed: Bool, _ wide: Float, _ on: Float, _ off: Float, _ worn: Float) {
        var s: Float = 0
        for i in 0..<(closed ? p.count : p.count - 1) {
            let a = p[i], b = p[(i + 1) % p.count], L = dist(a, b)
            if L < 0.02 { continue }
            let u = (b - a) / L, r = perp(u) * wide * 0.5
            var x: Float = 0
            while x < L {
                let c = (s + x).truncatingRemainder(dividingBy: on + off)
                if c < on {
                    let e = min(L, x + on - c), q = a + u * x, w = a + u * e
                    let m = (q + w) / 2, by = perp(u) * 0.55
                    if max(q.x, w.x) > 0 && max(q.y, w.y) > 0 && min(q.x, w.x) < 256 && min(q.y, w.y) < 256
                        && [m + by, m - by].allSatisfy({ lay.what($0).map { !TownLay.raised.contains($0) && $0 != .house } ?? true }),
                        !lay.measured || ![q, m, w].contains(where: { nearKerb($0) })
                    {
                        paint.ao = 1 - worn
                        coat([q - r, w - r, w + r, q + r], on: [.road], .mark, 0.008, City.white) { k in
                            lanes.first { $0.holds(k) }?.uv(k) ?? V2(0, 512 + 4)
                        }
                        paint.ao = 1
                    }
                    x = e + 1e-3
                } else {
                    x += on + off - c + 1e-3
                }
            }
            s += L
        }
    }
}

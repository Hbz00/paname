import simd
import Foundation

/// What the plan of a real town gets wrong is set right here, once, before anything is built from it.
enum TownMend {
    struct Count {
        var sunk = 0, seen = 0, bank = 0, left = 0
        var at: [(String, V2, Float)] = []
    }
    static let street: Set<Ground> = [.road, .walk, .cross, .setts, .mixed, .square]
    static func m(_ q: MM) -> V2 { V2(Float(Double(q.x) / 1000), Float(Double(q.y) / 1000)) }

    // Monument uses numbered corners. Include ring breaks and the order of every millimetre pair.
    static let outlines: [Int: (String, UInt64)] = [
        66505: ("Saint-Germain", 3432332264642854207), 125387: ("Saint-Germain tower", 7708010637385904514),
        53025: ("Odéon", 9637057149200602839), 16900: ("Institut", 8313744512068126640),
        23603: ("Saint-Sulpice aisle", 16406506678804367973), 93577: ("Saint-Sulpice aisle", 10987778057855501301),
        124776: ("Saint-Sulpice", 15994745785914640037)
    ]
    static func unchanged(_ h: PlanHouse) -> Bool {
        guard let expected = outlines[h.id] else { return true }
        var hash: UInt64 = 0
        for r in h.rings {
            hash = hash &* 31 &+ UInt64(r.count)
            for p in r {
                hash = hash &* 31 &+ UInt64(bitPattern: Int64(p.x))
                hash = hash &* 31 &+ UInt64(bitPattern: Int64(p.y))
            }
        }
        return hash == expected.1 && Monument.of(h) != nil
    }

    /// what: the ground at a place of the town; high: how high one stands there
    static func mend(_ t: inout PlanTile, what: (V2) -> Ground?, high: (V2) -> Float?) -> Count {
        var c = Count()
        bank(&t, &c)
        for k in t.houses.indices where t.houses[k].home && t.houses[k].id < TownRim.id {
            let h = t.houses[k]
            var feet: [(Float, Float)] = []
            for (r, q) in h.sides.enumerated() where r < h.rings.count {
                for (i, s) in q.enumerated() where i < h.rings[r].count && s.kind != .party {
                    let a = m(h.rings[r][i]), b = m(h.rings[r][(i + 1) % h.rings[r].count]), L = dist(a, b)
                    if L < 0.4 { continue }
                    let out = -perp((b - a) / L), n = L < 3 ? [Float(0.5)] : [0.2, 0.5, 0.8]
                    if s.kind == .street {
                        if L > 1 {
                            for u in n {
                                let p = mix2(a, b, u) + out * 0.5
                                if let g = what(p), street.contains(g), let y = high(p) { feet.append((y, L / Float(n.count))) }
                            }
                        }
                        continue
                    }
                    // a side of the yard that can be seen from a street less than fifteen metres away is a front as well
                    var hits = 0
                    views: for u in n {
                        let p = mix2(a, b, u)
                        for w in [Float(0), 0.6, -0.6, 1.1, -1.1] {
                            let d = out * cos(w) + perp(out) * sin(w)
                            var z: Float = 0.5
                            while z < 15 {
                                let g = what(p + d * z)
                                if g == .house || g == nil || g == Ground.none { break }
                                if street.contains(g!) && z > 0.8 {
                                    hits += 1
                                    if hits > n.count { break views }
                                    break
                                }
                                z += 0.7
                            }
                        }
                    }
                    if hits > n.count {
                        t.houses[k].sides[r][i].kind = .street
                        c.seen += 1
                        if L > 6 { c.at.append(("yard", (a + b) / 2, L)) }
                    }
                }
            }
            // a house can not lie lower than the pavement before it
            if feet.isEmpty || Monument.of(h) != nil { continue }
            let flags = h.more?.flags ?? 0
            // a great building of which nobody wrote down the height is not one storey high
            let size = Swift.abs(Double(area2(h.rings[0]))) / 2e6, front = feet.reduce(0) { $0 + $1.1 }
            if flags & PlanMore.guessed != 0 && h.tall < 320 && size > 500 && front > 30 {
                t.houses[k].tall = 1560
                t.houses[k].floors = max(h.floors, 5)
                c.at.append(("guess", m(h.rings[0][0]), Float(size)))
                c.sunk += 1
                continue
            }
            feet.sort { $0.0 < $1.0 }
            let half = feet.reduce(0) { $0 + $1.1 } / 2
            var s: Float = 0, y = feet[0].0
            for f in feet {
                s += f.1
                if s >= half {
                    y = f.0
                    break
                }
            }
            if Float(h.base + h.tall) / 100 < y + 2.5 {
                c.at.append(("sunk", m(h.rings[0][0]), y - Float(h.base + h.tall) / 100))
                t.houses[k].base = Int((y * 100).rounded())
                t.houses[k].tall = max(h.tall, 280)
                c.sunk += 1
            }
            // on a slope its upper end must still be a house and not a kerb
            else if let up = feet.last?.0, Float(h.base + h.tall) / 100 < up + 2.3 {
                c.at.append(("slope", m(h.rings[0][0]), up - Float(h.base + h.tall) / 100))
                t.houses[k].tall = Int((up * 100).rounded()) + 290 - h.base
                c.sunk += 1
            }
        }
        return c
    }

    /// single corners of the river bank that carry the height of the street above them come down to their neighbours, unless stairs or a ramp lead up there
    private static func bank(_ t: inout PlanTile, _ c: inout Count) {
        let low = t.areas.indices.filter { t.areas[$0].level < 0 && !t.areas[$0].y.isEmpty }
        if low.isEmpty { return }
        let old = low.map { t.areas[$0] }
        for (n, k) in low.enumerated() where ![.water, .stairs].contains(t.areas[k].kind) {
            let A = old[n]
            for r in A.rings.indices where r < A.y.count && A.y[r].count == A.rings[r].count && A.rings[r].count > 4 {
                let q = A.rings[r], y = A.y[r], sorted = y.sorted(), mid = sorted[sorted.count / 2]
                let high = y.indices.filter { y[$0] > mid + 50 }
                if high.isEmpty { continue }
                func leads(_ i: Int) -> Bool {
                    let p = m(q[i])
                    for (j, B) in old.enumerated() where j != n && B.kind != .water {
                        for (s, w) in B.rings.enumerated() where s < B.y.count && B.y[s].count == w.count {
                            let top = B.y[s].max() ?? 0, bot = B.y[s].min() ?? 0
                            if top - bot < 80 { continue }
                            for (e, x) in w.enumerated() where abs(B.y[s][e] - y[i]) < 45 && dist(m(x), p) < 1.6 { return true }
                        }
                    }
                    return false
                }
                for i in high {
                    if leads(i) { continue }
                    var a = i, b = i, da: Float = 0, db: Float = 0, peak = y[i]
                    for _ in 0..<q.count {
                        let w = (a + q.count - 1) % q.count
                        da += dist(m(q[a]), m(q[w]))
                        a = w
                        if y[a] <= mid + 50 { break }
                        peak = max(peak, y[a])
                    }
                    for _ in 0..<q.count {
                        let w = (b + 1) % q.count
                        db += dist(m(q[b]), m(q[w]))
                        b = w
                        if y[b] <= mid + 50 { break }
                        peak = max(peak, y[b])
                    }
                    // a long stretch that lies higher is a ramp or a terrace, not a mistake. Neighbours are judged together, by the highest of them
                    if da + db > 14 && peak - max(y[a], y[b]) < 150 {
                        c.left += 1
                        continue
                    }
                    if da + db > 30 {
                        c.left += 1
                        continue
                    }
                    t.areas[k].y[r][i] = Int((Float(y[a]) + Float(y[b] - y[a]) * da / max(da + db, 0.01)).rounded())
                    c.bank += 1
                    c.at.append(("bank", m(q[i]), Float(y[i] - t.areas[k].y[r][i]) / 100))
                }
            }
        }
    }

    /// A street that only goes on, but folds back on itself within a few metres, is a slip of the drawing: at the Pont Saint-Michel it led past the junction, back again and on once more, and every car drove that loop while the others missed their green.
    /// The point it folds at goes halfway between its neighbours
    static func unfold(_ f: inout PlanFile, driving: Bool = false) {
        var on = [[Int]](repeating: [], count: f.nodes.count)
        for (i, e) in f.edges.enumerated() {
            // A closed third arm can hide a fold from the first pass.
            if driving && e.flags & (PlanEdge.closed | PlanEdge.stairs) != 0 { continue }
            on[e.a].append(i)
            on[e.b].append(i)
        }
        // Moving the tip of a hairpin can reveal a second bend just behind it.
        for _ in 0..<(driving ? 8 : 1) {
            var changed = false
            for n in f.nodes.indices where on[n].count == 2 {
                let ends = on[n].map { f.edges[$0].a == n ? f.edges[$0].b : f.edges[$0].a }, p = m(f.nodes[n].p), a = m(f.nodes[ends[0]].p),
                    b = m(f.nodes[ends[1]].p)
                if folds(a, p, b) {
                    let q = (f.nodes[ends[0]].p.x + f.nodes[ends[1]].p.x, f.nodes[ends[0]].p.y + f.nodes[ends[1]].p.y)
                    f.nodes[n].p = MM(q.0 / 2, q.1 / 2)
                    changed = true
                }
            }
            if !changed { break }
        }
    }
    static func folds(_ a: V2, _ p: V2, _ b: V2) -> Bool {
        let x = dist(a, p), y = dist(p, b)
        return min(x, y) > 0.6 && max(x, y) < 15 && dist(a, b) < 8 && simd_dot((p - a) / x, (b - p) / y) < -0.5
    }

    /// streets that look open in the plan but where posts, planters or trees leave no gap for a car anywhere across them: no traffic, and no way of the map leads through. Where, and how wide the street is
    static var shutAt: [(V2, Float)] = []
    static func shut(_ f: inout PlanFile) {
        shutAt = []
        let at = f.places, q = f,
            hard = Many.map(at.count) { i -> [(V2, Float)] in
                (q.tile(at[i].0, at[i].1)?.items ?? []).compactMap { o in
                    if o.level < 0 { return nil }
                    switch o.kind {
                    case .post, .stone: return (m(o.p), max(Float(o.wide) / 200, 0.08))
                    case .planter: return (m(o.p), max(Float(min(o.wide, o.long)) / 200, 0.3))
                    case .tree: return (m(o.p), 0.25)
                    case .signal, .lamp: return o.kind == .lamp && o.sort & 7 == 0 ? nil : (m(o.p), 0.12)
                    default: return nil
                    }
                }
            }.flatMap { $0 }
        var near: [Int: [(V2, Float)]] = [:]
        for h in hard { near[City.key(h.0, 20), default: []].append(h) }
        for (i, e) in f.edges.enumerated() where e.flags & (PlanEdge.closed | PlanEdge.stairs) == 0 {
            let a = m(f.nodes[e.a].p), b = m(f.nodes[e.b].p), L = dist(a, b), w = Float(e.wide) / 200
            if L < 1 || w < 1 { continue }
            let u = (b - a) / L, r = perp(u)
            var seen = Set<Int>(), on: [(Float, Float, Float)] = []
            for k in 0...Int(L / 8) {
                let p = a + u * min(Float(k) * 8, L)
                for dz in -1...1 {
                    for dx in -1...1 {
                        let c = City.key(p + V2(Float(dx), Float(dz)) * 20, 20)
                        if !seen.insert(c).inserted { continue }
                        for h in near[c] ?? [] {
                            let s = simd_dot(h.0 - a, u), o = simd_dot(h.0 - a, r)
                            if s > 0 && s < L && abs(o) < w + 0.3 { on.append((s, o, h.1)) }
                        }
                    }
                }
            }
            // from one border to the other in steps too narrow for a car, straight or slanting
            let need: Float = 1.9
            var st = on.indices.filter { on[$0].1 - on[$0].2 + w < need }, been = Set(st)
            while let k = st.popLast() {
                let p = on[k]
                if w - p.1 - p.2 < need {
                    f.edges[i].flags |= PlanEdge.closed
                    shutAt.append((a + u * p.0 + r * p.1, e.wide > 0 ? w * 2 : 0))
                    break
                }
                for j in on.indices where !been.contains(j) && dist(V2(on[j].0, on[j].1), V2(p.0, p.1)) - p.2 - on[j].2 < need {
                    been.insert(j)
                    st.append(j)
                }
            }
        }
    }
}

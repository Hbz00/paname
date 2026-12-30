import Foundation

/// The finished ground of street level: every corner of the plan with its height in cm, once for the roadway and once for what people walk on. Its triangles have the same corners as the outlines in the file.
final class Land { let f: Flat, find: Finder, part: [Int32]; var road: [Double], walk: [Double]; private var id: [MM: Int32] = [:], near: Dots
    init(_ L: Level, _ lo: MM, _ hi: MM) { f = Flat(lo, hi); for (i, q) in L.parts.enumerated() { f.add(q.rings, area: Int32(i)) }; f.build(); find = Finder(f); let g = f; part = (0..<f.count).map { g.regions[Int(g.region[$0])].first { $0.turn != 0 }?.area ?? -1 }
        road = [Double](repeating: .nan, count: f.pts.count); walk = road; near = Dots(2000, f.pts); for (i, p) in f.pts.enumerated() { id[p] = Int32(i) } }
    /// the corner at a place; the map may have moved it by a few mm
    func corner(_ p: MM) -> Int? { id[p].map(Int.init) ?? near.around(p, 8).first?.i }
    /// height at a place, on the surface that is there
    func at(_ p: MM, _ driven: (Int32) -> Bool) -> Double? { guard let t = find.at(p) else { return nil }; let v = f.tri(t), y = driven(part[t]) ? road : walk, a = D(f.pts[v.0]), b = D(f.pts[v.1]), c = D(f.pts[v.2]), q = D(p), s = cross(b - a, c - a), u = cross(b - q, c - q) / s, w = cross(c - q, a - q) / s, h = y[v.0] * u + y[v.1] * w + y[v.2] * (1 - u - w); return h.isNaN ? nil : h }
    /// no side steeper than `k`: both ends give way, each as far as it may (0: stays), those in `span` only between two heights
    func ease(_ y: inout [Double], _ give: [Double], _ k: Double, _ span: [Int: ClosedRange<Double>] = [:], _ use: (Int) -> Bool) { var had = Set<SIMD2<Int32>>(), e: [(a: Int, b: Int, most: Double)] = []; for t in 0..<f.count where use(t) { for j in 0..<3 { let a = f.tv[t * 3 + j], b = f.tv[t * 3 + (j + 1) % 3]; if had.insert(SIMD2(min(a, b), max(a, b))).inserted, give[Int(a)] + give[Int(b)] > 0 { e.append((Int(a), Int(b), k * len(D(f.pts[Int(a)]) - D(f.pts[Int(b)])) / 10 + 0.5)) } } }
        for _ in 0..<600 { var worst = 0.0; for q in e { let d = y[q.a] - y[q.b], o = abs(d) - q.most; if o <= 0 { continue }; worst = max(worst, o); let s = give[q.a] + give[q.b], m = (d > 0 ? o : -o) / s; y[q.a] -= m * give[q.a]; y[q.b] += m * give[q.b]; if !span.isEmpty { for c in [q.a, q.b] { if let r = span[c] { y[c] = min(max(y[c], r.lowerBound), r.upperBound) } } } }; if worst < 0.3 { break } } }
}

extension Town {
    /// the number of the first house that only the volume file knows
    var firstShed: Int { src[.house].count }
    func driven(_ p: Int32) -> Bool { p >= 0 && street.parts[Int(p)].label.kind.driven }
    /// height of street level in cm: the ground, or the floor of the house that stands there
    func height(at p: MM) -> Double { if let t = land.find.at(p), land.part[t] >= 0, let h = houseOf[Int(land.part[t])], !built[h].ground.isNaN { return built[h].ground }; return land.at(p, driven) ?? ground.walk.at(p) }

    /// 7a. The height of every corner of the ground. Streets go by the survey. Yards, gardens and courts without a surveyed point lie as high as the floors of the houses round them; no ground is steeper than one can walk.
    func grounds() { let S = street!, H = ground!, L = Land(S, lo, hi), g = L.f; land = L; houseOf = [:]; for (i, b) in built.enumerated() { houseOf[b.part] = i }
        // the ground height the house file gives counts where it agrees with that of the houses round it
        let mid0 = built.map { R(middle($0.rings[0])) }, said = built.map { b -> Double? in b.plot < 0 || homes[b.plot].n >= self.firstShed ? nil : homes[b.plot].s.num("al_med_mnt").map { $0 * 100 - 33 } }, spot = Dots(25_000, mid0)
        fileGround = Many1.map(built.count) { i in guard let v = said[i] else { return nil }; let c = spot.around(mid0[i], 45_000).dropFirst().compactMap { said[$0.i] }; return c.count > 3 ? (abs(v - mid(c)) < 160 ? v : nil) : (abs(v - H.walk.at(mid0[i])) < 200 ? v : nil) }
        for i in built.indices where said[i] != nil && fileGround[i] == nil { log.add("houses with an impossible ground height in the file") }
        // ground with surveyed points of its own
        var points: [Int: [Int]] = [:]; for (k, p) in H.walk.dots.p.enumerated() { if let t = streetFind.at(p), S.of[t] >= 0 { points[Int(S.of[t]), default: []].append(k) } }
        let blind = S.parts.enumerated().map { i, q -> Bool in let k = q.label.kind; if !k.known || k.driven || k == .house { return false }; if k.inner { return true }; return points[i] == nil && q.area > 40 && (H.walk.dots.around(self.inner(q.rings[0]), 8000).isEmpty) }
        for (i, q) in S.parts.enumerated() where blind[i] && !q.label.kind.inner { log.add("public ground without a surveyed point, laid at the height of the houses round it"); log.note("height", "\(Log.place(middle(q.rings[0]))), \(Int(q.area)) m2 of \(q.label.kind)") }
        // floors: from the street in front where that was surveyed, otherwise from the file
        let floor = Many1.map(built.count) { [self] i -> Double? in let b = built[i]; var y: [Double] = []; for r in b.runs { for s in r.sides { let (u, v) = b.ends(s.ring, s.side), d = unit(v - u); var t = min(500, s.len / 2); while t < s.len { let p = R(u + d * t + P2(d.y, -d.x) * 700); if let k = streetFind.at(p), S.of[k] >= 0, !blind[Int(S.of[k])] { y.append(H.walk.at(p)) }; t += 2000 } } }; return y.isEmpty ? fileGround[i] : mid(y) }
        let low = Many1.map(S.parts.count) { [self] i -> [(p: P2, y: Double, w: Double)] in if !blind[i] { return [] }; let q = S.parts[i]; var o: [(p: P2, y: Double, w: Double)] = (points[i] ?? []).map { (D(H.walk.dots.p[$0]), H.walk.y[$0], 6) }
            for (r, ring) in q.rings.enumerated() { for j in ring.indices { let n = Int(q.beside[r][j]); if n < 0 { continue }; let a = D(ring[j]), b = D(ring[(j + 1) % ring.count]), l = len(b - a), m = max(1, Int(l / 2500)); let k = S.parts[n].label.kind; for x in 0..<m { let p = a + (b - a) * ((Double(x) + 0.5) / Double(m)); if let h = houseOf[n] { if let y = floor[h] { o.append((p, y, l / Double(m) / 1000)) } } else if k.known && !k.driven && !blind[n] { o.append((p, H.walk.at(R(p)), l / Double(m) / 1000)) } } } }; return o }
        // which surface every corner belongs to: 1 roadway, 2 surveyed, 4 not surveyed
        var kind = [UInt8](repeating: 0, count: g.pts.count), whose = [Int](repeating: -1, count: g.pts.count); for t in 0..<g.count { let p = Int(L.part[t]); if p < 0 { continue }; let k = S.parts[p].label.kind; if !k.known || k == .house { continue }; let v = g.tri(t); for c in [v.0, v.1, v.2] { if k.driven { kind[c] |= 1 } else if !blind[p] { kind[c] |= 2 } else { kind[c] |= 4; let o = whose[c]; if o < 0 || (k.inner ? 1 : 0, p) < (S.parts[o].label.kind.inner ? 1 : 0, o) { whose[c] = p } } } }
        L.road = Many1.map(g.pts.count) { kind[$0] & 1 != 0 ? H.road.at(g.pts[$0]) : .nan }; L.ease(&L.road, kind.map { Double($0 & 1) }, 0.10) { self.driven(L.part[$0]) }
        var give = kind.map { $0 & 2 != 0 ? 0.4 : ($0 & 4 != 0 ? 1.0 : 0) }, rise: [Int: Double] = [:]; for (p, e) in edgeOf { if let c = L.corner(p), kind[c] & 1 != 0 { rise[c] = e.y == 0 ? min(max(H.step.at(p, n: 3), 2), 20).rounded() : 0 } }
        let from = L.road; L.walk = Many1.map(g.pts.count) { c in let p = g.pts[c]; if let s = rise[c] { return from[c].rounded() + s }; if kind[c] & 2 != 0 || kind[c] == 0 { return H.walk.at(p) }; if kind[c] & 4 == 0 { return from[c] }; let q = low[whose[c]]; if q.isEmpty { return H.walk.at(p) }; var a = 0.0, w = 0.0; for s in q { let d = len(s.p - D(p)) / 1000, k = s.w / (d * d + 1.5); a += k * s.y; w += k }; return a / w }
        // first the ground gives way to the kerbs, then the kerbs beside a lowered one come down too, never below the roadway: a ramp instead of a jump
        func walked(_ t: Int) -> Bool { let p = L.part[t]; if p < 0 { return false }; let k = S.parts[Int(p)].label.kind; return k.known && !k.driven && k != .house && k != .stairs }
        for c in rise.keys { give[c] = 0 }; L.ease(&L.walk, give, 0.10, [:], walked); var span: [Int: ClosedRange<Double>] = [:]; for (c, s) in rise { give[c] = 0.5; let r = from[c].rounded(); span[c] = r...(r + s) }
        let had = L.walk; L.ease(&L.walk, give, 0.10, span, walked); log.add("kerb corners let down to make a ramp beside a lowered kerb", rise.keys.filter { had[$0] - L.walk[$0] > 1 }.count)
        streetHeights = S.parts.map { q in !q.label.kind.known || q.label.kind == .house ? [] : q.rings.map { $0.map { p in guard let c = L.corner(p) else { return Int(H.walk.at(p).rounded()) }; return Int((q.label.kind.driven ? L.road[c] : L.walk[c]).rounded()) } } } }

    /// 8a. every door, gateway and shop starts at the height of the ground before it; steps of 17 cm inside make up the rest to the floor
    func sills() { let edge = Segs(3000); var ends: [(Double, Double)] = []; for (i, q) in street.parts.enumerated() where !streetHeights[i].isEmpty { for (r, ring) in q.rings.enumerated() { for j in ring.indices { edge.add(D(ring[j]), D(ring[(j + 1) % ring.count]), ends.count); ends.append((Double(streetHeights[i][r][j]), Double(streetHeights[i][r][(j + 1) % ring.count]))) } } }
        var steps = 0; for i in built.indices { for (k, s) in built[i].more.spots.enumerated() { let (p, o) = built[i].place(s), g = edge.nearest(p, 40) { let e = edge.s[$0]; return dot(unit(e.b - e.a), inward(o)) < -0.99 }; let y = g.i < 0 ? Int((land.at(R(p + o * 20), driven) ?? built[i].base).rounded()) : { let e = edge.s[g.i], h = ends[e.id]; return Int((h.0 + (h.1 - h.0) * onto(e.a, e.b, p).1).rounded()) }(), d = Int(built[i].base) - y; built[i].more.spots[k].sill = y; built[i].more.spots[k].steps = abs(d) > 17 ? (d > 0 ? 1 : -1) * ((abs(d) + 16) / 17) : 0; if abs(d) > 17 { steps += 1 } } }; log.add("doors, gateways and shops that got their own threshold", built.reduce(0) { $0 + $1.more.spots.count }); log.add("of them with steps up or down to the floor", steps) }
}

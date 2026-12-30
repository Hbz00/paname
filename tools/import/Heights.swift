import Foundation

/// The height of the ground, in cm over sea level (city system), from the surveyed points: roadway, pavement and river bank each by themselves.
final class Heights { var road = Field(), walk = Field(), low = Field(), step = Field(); static let water = 2640          // the river as dammed up in the city
    struct Field { var y: [Double] = [], dots = Dots(12_000); mutating func add(_ p: MM, _ v: Double) { dots.add(p); y.append(v) }
        /// weighted mean of the `n` nearest points; near points count most
        func at(_ p: MM, n: Int = 6, skip: Int = -1) -> Double { if y.isEmpty { return 0 }; var r = 12_000, c: [(d: Double, i: Int)] = []; while true { c = dots.around(p, r).filter { $0.i != skip }; if c.count >= n || r > 400_000 { break }; r *= 2 }
            var a = 0.0, w = 0.0; for q in c.prefix(n) { let k = 1 / (q.d * q.d + 40_000); a += k * y[q.i]; w += k }; return w > 0 ? a / w : 0 } }
}
extension Ground { var driven: Bool { self == .road || self == .cross }
    var known: Bool { self != .open && self != .none } }

extension Town {
    /// 6. sort the points to their level, throw out the bad ones, find the kerbs, give the river bank its heights
    func levels() { let H = Heights(), at = Finder(street.f), under = Finder(river1.f); let bankLine = Segs(4000), kerbs = Segs(2000)
        for p in river1.parts where p.label.kind != .water { for r in p.rings { bankLine.add(r) } }; for s in src[.kerb] { kerbs.add(s.rings[0], closed: false) }
        func part(_ p: MM) -> Part? { at.at(p).flatMap { street.of[$0] < 0 ? nil : street.parts[Int(street.of[$0])] } }
        let n = spots.p.count; var near = [Bool](repeating: false, count: n), clear = Heights.Field()
        for i in 0..<n { let p = spots.p[i]; if bankLine.nearest(D(p), 700).i >= 0 { near[i] = true } else if let t = under.at(p), river1.of[t] >= 0 { near[i] = true }; if !near[i] { clear.add(p, spots.y[i]) } }
        var set = [Int](repeating: 0, count: n)          // 0 roadway, 1 pavement, 2 bank
        for i in 0..<n { let p = spots.p[i], k = part(p)?.label.kind ?? .none; if near[i] && spots.y[i] < 3450 && spots.y[i] < clear.at(p) - 130 { set[i] = 2; continue }; if near[i] && k == .open && bankLine.nearest(D(p), 400).i < 0 { set[i] = 2; continue }
            switch spots.role[i] { case .low: set[i] = 0; case .high: set[i] = 1; case .single: set[i] = k.driven || blockRoad(p, at) ? 0 : 1 } }
        // single points far off from all their neighbours are mistakes of the file
        var fields = [Heights.Field(), Heights.Field(), Heights.Field()]; for i in 0..<n { fields[set[i]].add(spots.p[i], spots.y[i]) }; var bad = 0
        for i in 0..<n { let c = fields[set[i]].dots.around(spots.p[i], 25_000).dropFirst().prefix(8).map { fields[set[i]].y[$0.i] }; if set[i] < 2 && c.count >= 5 && abs(mid(c) - spots.y[i]) > 120 && spots.p[i].x > 0 { let m = spots.mate[i]; if m < 0 || abs(mid(c) - spots.y[m]) > 120 { let close = fields[set[i]].dots.around(spots.p[i], 6_000).dropFirst().filter { abs(fields[set[i]].y[$0.i] - spots.y[i]) < 60 }; if close.isEmpty { set[i] = -1; bad += 1; log.note("height", "\(Log.place(spots.p[i])) says \(spots.y[i] / 100) m, around it \(mid(c) / 100) m"); continue } } } }
        log.add("single wrong heights left out", bad)
        for i in 0..<n where set[i] >= 0 { let p = spots.p[i], y = spots.y[i]; if set[i] == 0 { H.road.add(p, y) } else if set[i] == 1 { H.walk.add(p, y) } else { H.low.add(p, y) }; if spots.role[i] == .low, set[i] == 0, spots.mate[i] >= 0, set[spots.mate[i]] == 1 { let d = spots.y[spots.mate[i]] - y; if d >= 1 && d <= 30 { H.step.add(p, d) } } }
        ground = H
        // which corners lie on a kerb: only where the kerb file has a line; elsewhere roadway and pavement meet without a step
        var edge: [MM: SIMD2<Int32>] = [:]; var kerbLength = 0.0, flushLength = 0.0; kerbed = street.parts.map { _ in [] }
        for (i, q) in street.parts.enumerated() where q.label.kind.known && q.label.kind != .house && !q.label.kind.driven { for (r, ring) in q.rings.enumerated() { var ks: [Bool] = []; for j in ring.indices { let o = q.beside[r][j]; if o < 0 || !street.parts[Int(o)].label.kind.driven { ks.append(false); continue }; let a = D(ring[j]), b = D(ring[(j + 1) % ring.count]), l = len(b - a); let hits = [0.2, 0.5, 0.8].filter { kerbs.nearest(a + (b - a) * $0, 40).i >= 0 }.count, on = hits > 1; ks.append(on); if on { kerbLength += l } else { flushLength += l }
                for v in [ring[j], ring[(j + 1) % ring.count]] { edge[v, default: SIMD2(0, 0)] &+= on ? SIMD2(1, 0) : SIMD2(0, 1) } }; kerbed[i].append(ks) } }
        log.add("metres of kerb", Int(kerbLength / 1000)); log.add("metres where roadway and pavement meet without a kerb", Int(flushLength / 1000))
        let everything = spots.dots
        riverHeights = Many1.map(river1.parts.count) { i in let q = self.river1.parts[i]; return q.rings.map { $0.map { p in if q.label.kind == .water { return Heights.water }; if q.label.kind == .stairs, let c = everything.around(p, 1500).first { return Int(self.spots.y[c.i]) }; return Int(H.low.at(p).rounded()) } } }
        self.edgeOf = edge }
    private func blockRoad(_ p: MM, _ at: Finder) -> Bool { for d in [MM(30, 0), MM(-30, 0), MM(0, 30), MM(0, -30)] { if let t = at.at(p + d), street.of[t] >= 0, street.parts[Int(street.of[t])].label.kind.driven { return true } }; return false }
}

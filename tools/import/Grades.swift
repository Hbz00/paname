import Foundation

extension Town {
    // A fixed kerb on both sides of a steep cut can make the local averaging problem
    // infeasible. Propagate height limits over the actual tile diagonals too. The upper
    // and lower envelopes are both Lipschitz, so their midpoint preserves the grade.
    func reconcileGrades() {
        guard area == .sixth else { return }
        var index: [MM: Int] = [:]
        var xy: [MM] = []
        for (i, q) in street.parts.enumerated() where !streetHeights[i].isEmpty {
            for r in q.rings {
                for p in r where index[p] == nil {
                    index[p] = xy.count
                    xy.append(p)
                }
            }
        }
        var h = [Int](repeating: Int.min, count: xy.count * 2)
        for (i, q) in street.parts.enumerated() where !streetHeights[i].isEmpty {
            let road = q.label.kind.driven
            for (r, y) in zip(q.rings, streetHeights[i]) {
                for (p, v) in zip(r, y) {
                    let k = 2 * index[p]! + (road ? 1 : 0)
                    let old = road ? district?.road[p] : district?.walk[p]
                    h[k] = old != nil && Area.core(p) ? old! : v
                    if let gardens, q.label.n == -100 { h[k] = gardens.terrain.cm(p) }
                }
            }
        }
        // At a new junction on an old wall, interpolate on the original
        // pavement edge instead of sampling the city heights a second time.
        if let district {
            for (i, p) in xy.enumerated() where h[2 * i] != Int.min && district.walk[p] == nil && Area.core(p) {
                let match = district.pavement.nearest(D(p), 8)
                guard match.i >= 0 else { continue }
                let line = district.pavement.s[match.i]
                guard let a = district.walk[R(line.a)], let b = district.walk[R(line.b)] else { continue }
                let t = onto(line.a, line.b, D(p)).1
                h[2 * i] = a + Int((Double(b - a) * t).rounded())
            }
        }
        struct Bound { let a: Int, b: Int, limit: Int }
        let pieces = street.parts.indices.filter { !streetHeights[$0].isEmpty }
        let side = PlanTile.size
        let nx = (hi.x - lo.x) / side
        let ny = (hi.y - lo.y) / side
        let limits = Many1.map(nx * ny) { [self] k -> [Bound] in
            let a = lo + MM(k % nx * side, k / nx * side)
            let b = a + MM(side, side)
            let f = Flat(a, b)
            for i in pieces {
                let r = street.parts[i].rings
                if Town.reaches(r, a, b) { f.add(r, area: Int32(i)) }
            }
            f.build()
            var result: [Bound] = []
            for t in 0..<f.count {
                guard let part = f.regions[Int(f.region[t])].first(where: { $0.turn != 0 }) else { continue }
                let kind = street.parts[Int(part.area)].label.kind
                if kind == .stairs || kind == .gardenSteps { continue }
                let d = kind.driven ? 1 : 0
                for j in 0..<3 {
                    let p = f.pts[Int(f.tv[3 * t + j])]
                    let q = f.pts[Int(f.tv[3 * t + (j + 1) % 3])]
                    guard let x = index[p], let y = index[q] else { continue }
                    let u = 2 * x + d, v = 2 * y + d
                    if h[u] == Int.min || h[v] == Int.min { continue }
                    let rise = kind == .water ? 0 : Int(len(D(p) - D(q)) * 0.0118 + 1.35)
                    result.append(Bound(a: u, b: v, limit: rise))
                    result.append(Bound(a: v, b: u, limit: rise))
                }
            }
            return result
        }
        var bounds = limits.flatMap { $0 }
        // A basin can straddle a tile boundary. Connect its corners to one
        // water level even when the tile triangulator adds a border vertex.
        for i in pieces where street.parts[i].label.kind == .water {
            let rings = street.parts[i].rings
            let anchor = 2 * index[rings[0][0]]!
            for p in rings.flatMap({ $0 }) {
                let v = 2 * index[p]!
                bounds.append(Bound(a: anchor, b: v, limit: 0))
                bounds.append(Bound(a: v, b: anchor, limit: 0))
            }
        }
        for i in xy.indices where h[2 * i] != Int.min && h[2 * i + 1] != Int.min {
            let a = 2 * i, b = a + 1
            let step = max(0, min(30, h[a] - h[b]))
            bounds.append(Bound(a: a, b: b, limit: step))
            bounds.append(Bound(a: b, b: a, limit: 0))
        }
        // Anchor the old corners before adjusting new ones. At a shared edge
        // spend the available rise on the new side of the cut first.
        var floor = h.map { _ in -100000 }, ceiling = h.map { _ in 100000 }
        if let district {
            for (i, p) in xy.enumerated() where Area.core(p) {
                for k in [i * 2, i * 2 + 1] where h[k] != Int.min {
                    guard let y = k % 2 == 0 ? district.walk[p] : district.road[p] else { continue }
                    floor[k] = y
                    ceiling[k] = y
                }
            }
        }
        var lower = h, upper = h
        var changed = true
        while changed {
            changed = false
            for e in bounds {
                if ceiling[e.a] > ceiling[e.b] + e.limit {
                    ceiling[e.a] = ceiling[e.b] + e.limit
                    changed = true
                }
                if floor[e.b] < floor[e.a] - e.limit {
                    floor[e.b] = floor[e.a] - e.limit
                    changed = true
                }
                if upper[e.a] > upper[e.b] + e.limit {
                    upper[e.a] = upper[e.b] + e.limit
                    changed = true
                }
                if lower[e.b] < lower[e.a] - e.limit {
                    lower[e.b] = lower[e.a] - e.limit
                    changed = true
                }
            }
        }
        for k in h.indices where h[k] != Int.min {
            if lower[k] != upper[k] {
                h[k] = (lower[k] + upper[k]) / 2
                log.add("corners reconciled across tile diagonals and kerbs")
            }
            h[k] = min(ceiling[k], max(floor[k], h[k]))
            if let v = land.corner(xy[k / 2]) {
                if k % 2 == 0 { land.walk[v] = Double(h[k]) } else { land.road[v] = Double(h[k]) }
            }
        }
        for i in pieces {
            let q = street.parts[i]
            streetHeights[i] = q.rings.map { ring in ring.map { h[2 * index[$0]! + (q.label.kind.driven ? 1 : 0)] } }
        }
    }
}

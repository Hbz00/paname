import simd
import Foundation

/// The great buildings of the district that the plan only knows as an outline and a height. Each is found by a place inside it. What stands on the plan's outline (aisles, porches, foot of a tower) is built from the outline, what rises over it is described here by hand.
/// Everything goes into one mesh, in metres of the square it stands in; the same shapes for near and far. The fountains and the rider are in TownSets.
struct Monument {
    enum Kind { case germain, tower, sulpice, aisle, institut, odeon, palace }
    let kind: Kind, tall: Int, roof: Int  // tall: cm from the ground to the eaves of what is built from the outline; roof as in the plan

    /// where they stand, in millimetres of the plan
    private static let list: [(MM, Kind, Int, Int)] = [
        (MM(1150_000, 245_000), .germain, 1000, 3), (MM(1125_500, 233_500), .tower, 1700, 0), (MM(1165_000, 581_000), .sulpice, 2744, 2),
        (MM(1165_000, 562_000), .aisle, 1336, 3), (MM(1165_000, 598_000), .aisle, 1336, 3), (MM(1240_000, 580_000), .aisle, 1178, 3),
        (MM(1365_000, -108_000), .institut, 0, 0), (MM(1476_000, 740_000), .odeon, 0, 0)
    ]
    static let bells = list.filter { $0.1 == .tower || $0.1 == .sulpice }.map {
        (at: TownMend.m($0.0), heavy: $0.1 == .sulpice)
    }
    /// built whole here; the others keep the fronts of the plan and get their great pieces before them
    var own: Bool { kind == .palace || kind == .germain || kind == .tower || kind == .sulpice || kind == .aisle }
    static func of(_ h: PlanHouse) -> Monument? {
        if let height = Palace.height(h) { return Monument(kind: .palace, tall: height, roof: 0) }
        guard let m = h.more, m.flags & PlanMore.monument != 0 else { return nil }
        for q in list where inside(q.0, h.rings[0]) { return Monument(kind: q.1, tall: q.2, roof: q.3) }
        return nil
    }
    static func inside(_ p: MM, _ r: [MM]) -> Bool {
        var c = false
        for i in r.indices {
            let a = r[i], b = r[(i + 1) % r.count]
            if (a.y > p.y) != (b.y > p.y), Double(p.x - a.x) < Double(b.x - a.x) * Double(p.y - a.y) / Double(b.y - a.y) { c.toggle() }
        }
        return c
    }
    /// the house as the usual way of building should see it
    func plain(_ h: PlanHouse) -> PlanHouse {
        var q = h
        if kind == .institut { return q }
        // the wall behind the eight columns
        if kind == .odeon {
            let r = q.rings[0]
            if r.count > 13 {
                q.rings[0][11] = Monument.back(r[11], r[10], 430)
                q.rings[0][12] = Monument.back(r[12], r[13], 430)
            }
            return q
        }
        if kind != .sulpice {
            q.tall = tall
            q.roof = roof
            return q
        }
        // the wall behind the porch of columns lies five metres back
        let a = q.rings[0][2], b = q.rings[0][3], d = SIMD2(Double(b.x - a.x), Double(b.y - a.y)), l = (d * d).sum().squareRoot(),
            s = MM(Int(d.x / l * 5000), Int(d.y / l * 5000))
        for i in 0..<3 { q.rings[0][i] = q.rings[0][i] + s }
        return q
    }

    /// from a towards b, but so many millimetres before it
    private static func back(_ a: MM, _ b: MM, _ left: Double) -> MM {
        let d = SIMD2(Double(b.x - a.x), Double(b.y - a.y)), l = (d * d).sum().squareRoot()
        if l < left + 1 { return a }
        let k = (l - left) / l
        return a + MM(Int(d.x * k), Int(d.y * k))
    }
    static let stone = V3(0.84, 0.835, 0.82), dark = V3(0.030, 0.032, 0.036), wood = V3(0.060, 0.032, 0.018)
    /// everything beyond the plain body. L: from the plan to the square; near: fine parts too
    func draw(_ m: Mesh, _ h: PlanHouse, _ L: (MM) -> V2, near: Bool) {
        let g = Float(h.base) / 100, eaves = g + Float(tall) / 100
        m.tint = 0
        m.ao = 1
        if kind == .palace { return Palace.draw(m, h, L, near: near) }
        if !own {
            let i = kind == .institut ? 41 : 11, r = h.rings[0], a = L(r[i]), b = L(r[kind == .institut ? 46 : i + 1]),
                s = Site(m: m, o: a, u: norm(b - a), g: g, near: near)
            if kind == .institut { institut(s, dist(a, b)) } else { odeon(s, dist(a, b)) }
            return
        }
        // where it is lower than the plan says, its neighbours' walls begin too high: the piece between is added here
        let was = g + Float(h.tall) / 100
        if was > eaves {
            for (r, v) in h.sides.enumerated() {
                for (i, q) in v.enumerated() where q.kind == .party && Float(q.to) / 100 > eaves {
                    let a = L(h.rings[r][i]), b = L(h.rings[r][(i + 1) % h.rings[r].count]), top = min(was, Float(q.to) / 100)
                    if dist(a, b) < 0.05 { continue }
                    let old = Float(q.to) / 100 > was + 10
                    m.wall(
                        b, a, eaves - 0.3, eaves - 0.3, top, top, out: perp(norm(b - a)), old ? .ashlar : .plaster,
                        old ? Monument.stone : V3(0.70, 0.69, 0.66))
                }
            }
        }
        if kind == .sulpice {
            sulpice(m, h, L, g, near)
        } else {
            let s = Site(m: m, o: L(MM(1125_500, 233_500)), u: norm(V2(0.9672, 0.2540)), g: g, near: near)
            if kind == .tower { belfry(s) }
            if kind == .germain { germain(s) }
            // windows between buttresses along the outline
            let r = FrontRun.of(h.rings.map { $0.map(L) }, h.sides.map { $0.map { $0.kind == .party ? .party : .street } })
            if kind != .tower {
                for q in r {
                    for k in 0..<(q.p.count - 1) {
                        let a = q.p[k], b = q.p[k + 1], w = dist(a, b), d = norm(b - a), o = -perp(d)
                        if w < 4.4 { continue }
                        let n = max(1, Int((w / 5.2).rounded())), c = w / Float(n), top = eaves - 1.4, low = g + (eaves - g) * 0.30
                        for i in 0..<n {
                            let p = a + d * (c * (Float(i) + 0.5))
                            if h.more?.spots.contains(where: {
                                $0.ring == 0
                                    && dist(
                                        L(h.rings[0][$0.side]) + norm(
                                            L(h.rings[0][($0.side + 1) % h.rings[0].count]) - L(h.rings[0][$0.side]))
                                            * (Float($0.at) / 100), p) < 2.4
                            }) == true {
                                continue
                            }
                            s.arch(p, o, min(2.1, c * 0.42), low, top, frame: 0.26, out: 0.16, .glassWin, Monument.dark, lead: true)
                        }
                        for i in 0...n {
                            let e: Float = i == 0 ? 0.45 : (i == n ? -0.45 : 0)
                            s.buttress(a + d * (c * Float(i) + e), o, 0.85, 1.05, g - 0.6, eaves - 0.9)
                        }
                        s.band(a, b, o, eaves - 0.25, 0.30, 0.42)
                    }
                }
            }
        }
        // its doors
        for q in h.more?.spots ?? [] where q.ring == 0 && kind != .sulpice {
            let a = L(h.rings[0][q.side]), b = L(h.rings[0][(q.side + 1) % h.rings[0].count]), d = norm(b - a), o = -perp(d),
                y = q.sill > 0 ? Float(q.sill) / 100 : g, big = kind == .germain, s = Site(m: m, o: a, u: d, g: g, near: near)
            s.arch(
                a + d * (Float(q.at) / 100), o, big ? 2.4 : 1.1, y - 0.1, y + (big ? 4.6 : 2.5), frame: big ? 0.45 : 0.2,
                out: big ? 0.30 : 0.12, .wood, Monument.wood, lead: false)
        }
    }

    /// a place to build at: o is its origin, u and v its axes, g the ground
    struct Site {
        let m: Mesh, o: V2, u: V2, g: Float, near: Bool
        var v: V2 { perp(u) }
        func at(_ a: Float, _ b: Float) -> V2 { o + u * a + v * b }
        func face(_ a: V2, _ b: V2, _ n: V2, _ y0: Float, _ y1: Float, _ mat: M = .ashlar, _ c: V3 = Monument.stone) {
            let w = dist(a, b)
            m.quad(v3(a, y0), v3(b, y0), v3(b, y1), v3(a, y1), mat, c, uv: (V2(0, -y0), V2(w, -y0), V2(w, -y1), V2(0, -y1)), n: v3(n, 0))
        }
        func box(
            _ a0: Float, _ a1: Float, _ b0: Float, _ b1: Float, _ y0: Float, _ y1: Float, _ mat: M = .ashlar, _ c: V3 = Monument.stone,
            top: M? = .plain, under: Bool = false
        ) {
            let p = [at(a0, b0), at(a1, b0), at(a1, b1), at(a0, b1)], n = [-v, u, v, -u]
            for i in 0..<4 { face(p[i], p[(i + 1) % 4], n[i], y0, y1, mat, c) }
            if let t = top {
                m.quad(v3(p[0], y1), v3(p[1], y1), v3(p[2], y1), v3(p[3], y1), t, c, uv: (p[0], p[1], p[2], p[3]), n: V3(0, 1, 0))
            }
            if under {
                m.quad(
                    v3(p[0], y0), v3(p[1], y0), v3(p[2], y0), v3(p[3], y0), .plain, c * 0.8, uv: (p[0], p[1], p[2], p[3]), n: V3(0, -1, 0))
            }
        }
        /// mouldings round a box: steps of (outwards, height)
        func cornice(_ a0: Float, _ a1: Float, _ b0: Float, _ b1: Float, _ y: Float, _ pr: [V2], _ c: V3 = Monument.stone) {
            let q: [(V2, V2, V2)] = [
                (at(a0, b0), at(a1, b0), -v), (at(a1, b0), at(a1, b1), u), (at(a1, b1), at(a0, b1), v), (at(a0, b1), at(a0, b0), -u)
            ]
            for (a, b, n) in q {
                let d = norm(b - a)
                for i in 0..<(pr.count - 1) {
                    let p = pr[i], r = pr[i + 1], h = simd_distance(p, r), w = dist(a, b)
                    if h < 1e-4 { continue }
                    let k = simd_normalize(V3(n.x * (r.y - p.y), p.x - r.x, n.y * (r.y - p.y)))
                    m.quad(
                        v3(a + n * p.x - d * p.x, y + p.y), v3(b + n * p.x + d * p.x, y + p.y), v3(b + n * r.x + d * r.x, y + r.y),
                        v3(a + n * r.x - d * r.x, y + r.y), .plain, c, uv: (V2(0, h), V2(w, h), V2(w, 0), V2(0, 0)), n: k)
                }
            }
        }
        /// a straight ledge along a wall
        func band(_ a: V2, _ b: V2, _ n: V2, _ y: Float, _ out: Float, _ h: Float) {
            let p = [
                v3(a, y), v3(b, y), v3(b + n * out, y + h * 0.6), v3(a + n * out, y + h * 0.6), v3(b + n * out, y + h),
                v3(a + n * out, y + h), v3(b, y + h + 0.05), v3(a, y + h + 0.05)
            ]
            let c = Monument.stone
            m.quad(p[0], p[1], p[2], p[3], .plain, c, n: simd_normalize(V3(n.x, -0.6, n.y)))
            m.quad(p[3], p[2], p[4], p[5], .plain, c, n: v3(n, 0))
            m.quad(p[5], p[4], p[6], p[7], .plain, c, n: V3(0, 1, 0))
        }
        /// an arched opening on a wall: a stone frame standing out from it, dark or wood behind. p: middle of its foot on the wall, o: outwards
        func arch(_ p: V2, _ o: V2, _ w: Float, _ y0: Float, _ y1: Float, frame f: Float, out e: Float, _ mat: M, _ c: V3, lead: Bool) {
            let t = perp(o), r = w / 2, ys = y1 - r, n = near ? 10 : 6
            var q: [(V2, V2)] = [(V2(-r, y0), V2(-r - f, y0))]  // (inner, outer) as (across, height)
            for i in 0...n {
                let a = Float.pi * (1 - Float(i) / Float(n))
                q.append((V2(cos(a) * r, ys + sin(a) * r), V2(cos(a) * (r + f), ys + sin(a) * (r + f))))
            }
            q.append((V2(r, y0), V2(r + f, y0)))
            func X(_ k: V2, _ z: Float) -> V3 { v3(p + t * k.x + o * z, k.y) }
            let s = Monument.stone
            for i in 0..<(q.count - 1) {
                let a = q[i], b = q[i + 1], k = norm(b.0 - a.0), inn = V2(k.y, -k.x), i3 = v3(t * inn.x, 0) + V3(0, inn.y, 0)
                m.quad(X(a.0, e), X(b.0, e), X(b.1, e), X(a.1, e), .plain, s, uv: (a.0, b.0, b.1, a.1), n: v3(o, 0))
                m.quad(X(a.0, e), X(b.0, e), X(b.0, 0.02), X(a.0, 0.02), .plain, s * 0.75, n: i3)
                m.quad(X(a.1, e), X(b.1, e), X(b.1, 0), X(a.1, 0), .plain, s, n: -i3)
                let mid = V2(0, ys)
                m.triangle3(X(mid, 0.02), X(a.0, 0.02), X(b.0, 0.02), mat, c, v3(o, 0))
            }
            m.triangle3(X(V2(0, ys), 0.02), X(q[0].0, 0.02), X(q.last!.0, 0.02), mat, c, v3(o, 0))
            if f > 0 && mat == .glassWin {
                let a = p - t * (r + f + 0.08), b = p + t * (r + f + 0.08)
                band(a, b, o, y0 - 0.22, e + 0.12, 0.2)
            }
            if !lead || !near {
                if mat == .wood && near {
                    m.quad(
                        X(V2(-0.015, y0), 0.026), X(V2(0.015, y0), 0.026), X(V2(0.015, y1), 0.026), X(V2(-0.015, y1), 0.026), .wood,
                        c * 0.3, n: v3(o, 0))
                }
                return
            }
            let k = max(2, Int(w / 0.55))
            for i in 1..<k {
                let x = -r + w * Float(i) / Float(k), top = ys + (max(r * r - x * x, 0)).squareRoot()
                m.quad(
                    X(V2(x - 0.03, y0), 0.04), X(V2(x + 0.03, y0), 0.04), X(V2(x + 0.03, top), 0.04), X(V2(x - 0.03, top), 0.04), .iron,
                    V3(0.10, 0.10, 0.10), n: v3(o, 0))
            }
            var y = y0 + 0.7
            while y < ys + r * 0.6 {
                let x = y < ys ? r : (max(r * r - (y - ys) * (y - ys), 0)).squareRoot()
                m.quad(
                    X(V2(-x, y), 0.045), X(V2(x, y), 0.045), X(V2(x, y + 0.035), 0.045), X(V2(-x, y + 0.035), 0.045), .iron,
                    V3(0.10, 0.10, 0.10), n: v3(o, 0))
                y += 0.7
            }
        }
        /// a pier that holds the wall, in two steps with sloping tops
        func buttress(_ p: V2, _ o: V2, _ w: Float, _ deep: Float, _ y0: Float, _ y1: Float) {
            let s = Site(m: m, o: p, u: perp(o), g: g, near: near), ym = mix(y0, y1, 0.62)
            for (e, a, b) in [(deep, y0, ym), (deep * 0.62, ym, y1)] {
                let q = b == y1 ? Float(0) : deep * 0.62, c = Monument.stone, h = w / 2, x = [p - s.u * h, p + s.u * h]
                face(x[0] + o * e, x[1] + o * e, o, a, b)
                for (i, n) in [(0, -s.u), (1, s.u)] { face(x[i], x[i] + o * e, n, a, b) }
                let up = (e - q) * 0.9
                m.quad(
                    v3(x[0] + o * (e + 0.04), b), v3(x[1] + o * (e + 0.04), b), v3(x[1] + o * q, b + up), v3(x[0] + o * q, b + up), .plain,
                    c * 0.92, n: simd_normalize(V3(o.x, 1.1, o.y)))
                for (i, n) in [(0, -s.u), (1, s.u)] {
                    m.triangle3(v3(x[i] + o * q, b), v3(x[i] + o * e, b), v3(x[i] + o * q, b + up), .plain, c, v3(n, 0))
                }
            }
        }
        func column(_ a: Float, _ b: Float, _ y0: Float, _ y1: Float, _ r: Float) {
            let c = at(a, b), h = y1 - y0, k = near ? 16 : 7
            m.bx3(c, u, r * 1.35, y0, y0 + h * 0.03, .plain, Monument.stone)
            m.lathe(
                v3(c, y0),
                [
                    V2(r * 1.25, h * 0.03), V2(r * 1.28, h * 0.05), V2(r * 1.02, h * 0.065), V2(r, h * 0.30), V2(r * 0.84, h * 0.93),
                    V2(r * 0.90, h * 0.935), V2(r * 0.86, h * 0.945), V2(r * 1.18, h * 0.97)
                ], k, .plain, Monument.stone)
            m.bx3(c, u, r * 1.25, y0 + h * 0.97, y1, .plain, Monument.stone)
        }
        /// a roof with a straight ridge along u; gables of stone at open ends
        func gabled(_ a0: Float, _ a1: Float, _ b0: Float, _ b1: Float, _ y: Float, _ up: Float, _ mat: M, ends: (Bool, Bool)) {
            let bm = (b0 + b1) / 2, w = (b1 - b0) / 2, l = (up * up + w * w).squareRoot(), over: Float = 0.35
            for (b, n) in [(b0 - over, -v), (b1 + over, v)] {
                let e = y - over * up / w
                m.quad(
                    v3(at(a0, b), e), v3(at(a1, b), e), v3(at(a1, bm), y + up), v3(at(a0, bm), y + up), mat, V3(1, 1, 1),
                    uv: (V2(a0, l), V2(a1, l), V2(a1, 0), V2(a0, 0)), n: simd_normalize(V3(n.x * up, w, n.y * up)))
            }
            if ends.0 { m.triangle3(v3(at(a0, b0), y), v3(at(a0, b1), y), v3(at(a0, bm), y + up), .ashlar, Monument.stone, v3(-u, 0)) }
            if ends.1 { m.triangle3(v3(at(a1, b0), y), v3(at(a1, b1), y), v3(at(a1, bm), y + up), .ashlar, Monument.stone, v3(u, 0)) }
        }
        func pyramid(_ a0: Float, _ a1: Float, _ b0: Float, _ b1: Float, _ y: Float, _ up: Float, _ mat: M) {
            let p = [at(a0, b0), at(a1, b0), at(a1, b1), at(a0, b1)], n = [-v, u, v, -u], c = at((a0 + a1) / 2, (b0 + b1) / 2),
                w = (a1 - a0) / 2
            for i in 0..<4 {
                let a = p[i], b = p[(i + 1) % 4], k = simd_normalize(V3(n[i].x * up, w, n[i].y * up)), x = a + (c - a) * 0.16,
                    z = b + (c - b) * 0.16, y1 = y + up * 0.11
                m.quad(
                    v3(a, y), v3(b, y), v3(z, y1), v3(x, y1), mat, V3(1, 1, 1),
                    uv: (V2(0, 0), V2(2 * w, 0), V2(1.84 * w, -1), V2(0.16 * w, -1)), n: simd_normalize(V3(n[i].x * 0.8, 0.8, n[i].y * 0.8))
                )
                let id = [
                    m.add(v3(x, y1), k, V2(0.16 * w, -1), V3(1, 1, 1)), m.add(v3(z, y1), k, V2(1.84 * w, -1), V3(1, 1, 1)),
                    m.add(v3(c, y + up), k, V2(w, -up), V3(1, 1, 1))
                ]
                if simd_dot(simd_cross(v3(z, y1) - v3(x, y1), v3(c, y + up) - v3(x, y1)), k) > 0 {
                    m.tri(id[0], id[1], id[2], mat)
                } else {
                    m.tri(id[0], id[2], id[1], mat)
                }
            }
        }
    }

    /// the old bell tower over the west door: ten metres square, two rows of round arches under the bells, a spire of slate
    private func belfry(_ s: Site) {
        let h: Float = 4.93, y = s.g
        s.box(-h, h, -h, h, y + 15, y + 40.2, top: nil)
        for a in [Float(-1), 1] {
            for b in [Float(-1), 1] {
                let x = a * (h - 0.55), z = b * (h - 0.55)
                s.box(x - 0.75, x + 0.75, z - 0.75, z + 0.75, y + 15, y + 30.8)
            }
        }
        for e in [17.2, 24.4, 31.0] as [Float] {
            s.cornice(-h, h, -h, h, y + e, [V2(0, -0.10), V2(0.26, 0.02), V2(0.28, 0.20), V2(0, 0.32)])
        }
        for (n, t) in [(s.u, s.v), (-s.u, s.v), (s.v, s.u), (-s.v, s.u)] {
            let p = s.o + n * h
            for x in [Float(-1.75), 1.75] {
                s.arch(p + t * x, n, 1.75, y + 32.2, y + 38.2, frame: 0.42, out: 0.24, .flat, V3(0.012, 0.012, 0.013), lead: false)
                if s.near {
                    for k in 0..<7 {
                        let q = y + 32.6 + Float(k) * 0.62
                        s.m.quad(
                            v3(p + t * (x - 0.84) + n * 0.03, q), v3(p + t * (x + 0.84) + n * 0.03, q),
                            v3(p + t * (x + 0.84) + n * 0.20, q - 0.30), v3(p + t * (x - 0.84) + n * 0.20, q - 0.30), .slate,
                            V3(0.8, 0.8, 0.8), n: simd_normalize(V3(n.x, 0.7, n.y)))
                    }
                }
            }
            for x in [Float(-2.35), 0, 2.35] {
                s.arch(p + t * x, n, 1.25, y + 25.6, y + 29.9, frame: 0.30, out: 0.16, .ashlar, Monument.stone * 0.6, lead: false)
            }
            s.arch(p, n, 1.1, y + 18.6, y + 22.4, frame: 0.3, out: 0.16, .glassWin, Monument.dark, lead: true)
        }
        s.cornice(-h, h, -h, h, y + 39.3, [V2(0, -0.3), V2(0.10, -0.1), V2(0.14, 0.35), V2(0.46, 0.62), V2(0.50, 0.95), V2(-0.4, 1.0)])
        s.pyramid(-h - 0.5, h + 0.5, -h - 0.5, h + 0.5, y + 40.2, 16.5, .slate)
        s.m.beam(v3(s.o, y + 56.5), v3(s.o, y + 59.3), 0.09, .iron, V3(0.1, 0.1, 0.1))
        s.m.beam(v3(s.at(-0.6, 0), y + 58.4), v3(s.at(0.6, 0), y + 58.4), 0.08, .iron, V3(0.1, 0.1, 0.1))
    }
    /// high nave, crossing and round choir behind the tower
    private func germain(_ s: Site) {
        let y = s.g, h: Float = 5.4, end: Float = 63, top = y + 19.2
        s.box(4.9, end, -h, h, y + 9, top, top: nil)
        s.gabled(4.9, end, -h, h, top, 8.2, .slate, ends: (true, false))
        for b in [-h, h] { s.band(s.at(4.9, b), s.at(end, b), s.v * (b > 0 ? 1 : -1), top - 0.35, 0.30, 0.38) }
        for (a, w) in stride(from: Float(8.4), to: 61, by: 4.9).map({ ($0, Float(1.7)) }) where abs(a - 36.5) > 6 {
            for e in [Float(-1), 1] {
                s.arch(s.at(a, e * h), s.v * e, w, y + 12.6, y + 17.9, frame: 0.28, out: 0.18, .glassWin, Monument.dark, lead: true)
                s.buttress(s.at(a + 2.45, e * h), s.v * e, 0.7, 0.5, y + 9.5, top - 0.6)
            }
        }
        // crossing
        s.box(31.5, 41.5, -13.2, 13.2, y + 5, y + 17.4, top: nil)
        let k = Site(m: s.m, o: s.at(36.5, 0), u: s.v, g: s.g, near: s.near)
        k.gabled(-13.2, 13.2, -5, 5, y + 17.4, 7.6, .slate, ends: (true, true))
        for e in [Float(-1), 1] {
            s.arch(s.at(36.5, e * 13.2), s.v * e, 3.4, y + 8.2, y + 16.4, frame: 0.42, out: 0.24, .glassWin, Monument.dark, lead: true)
        }
        // choir: half a round, with its slate cone, and arches that lean on piers
        let n = s.near ? 12 : 6
        for i in 0..<n {
            let a = Float.pi * (Float(i) / Float(n) - 0.5), b = Float.pi * (Float(i + 1) / Float(n) - 0.5),
                p = s.at(end + cos(a) * h, sin(a) * h), q = s.at(end + cos(b) * h, sin(b) * h), o = norm((p + q) / 2 - s.at(end, 0)),
                c = s.at(end, 0)
            s.face(p, q, o, y + 9, top)
            s.m.triangle3(
                v3(p + o * 0.3, top - 0.3), v3(q + o * 0.3, top - 0.3), v3(c, top + 8.2), .slate, V3(1, 1, 1),
                simd_normalize(V3(o.x * 8.2, h, o.y * 8.2)))
            if i % 2 == 1 { s.arch(p, norm(p - c), 1.3, y + 12.6, y + 17.6, frame: 0.24, out: 0.2, .glassWin, Monument.dark, lead: true) }
        }
        for a in stride(from: Float(45.6), to: 63, by: 4.9) {
            for e in [Float(-1), 1] {
                let p = s.at(a, e * h), q = s.at(a, e * 10.6)
                s.box(a - 0.45, a + 0.45, min(e * 10.4, e * 11.7), max(e * 10.4, e * 11.7), y + 8, y + 13.6)
                for x in [Float(-0.28), 0.28] {
                    let d = s.u * x
                    s.m.quad(
                        v3(p + d, y + 15.9), v3(q + d, y + 11.6), v3(q + d, y + 12.7), v3(p + d, y + 17.4), .plain, Monument.stone,
                        n: v3(s.u * (x > 0 ? 1 : -1), 0))
                }
                let w = s.u * 0.28
                s.m.quad(
                    v3(p - w, y + 17.4), v3(p + w, y + 17.4), v3(q + w, y + 12.7), v3(q - w, y + 12.7), .plain, Monument.stone,
                    n: V3(0, 1, 0))
                s.m.quad(
                    v3(p - w, y + 15.9), v3(p + w, y + 15.9), v3(q + w, y + 11.6), v3(q - w, y + 11.6), .plain, Monument.stone * 0.8,
                    n: V3(0, -1, 0))
            }
        }
    }

    /// columns, gable and dome over the rounded court by the river
    private func institut(_ s: Site, _ W: Float) {
        let y = s.g, m = s.m,
            part: [V2] = [
                V2(0, 0), V2(0.10, 0.10), V2(0.12, 0.85), V2(0.20, 0.92), V2(0.22, 1.40), V2(0.60, 1.68), V2(0.66, 2.0), V2(-0.3, 2.1)
            ],
            mid = W / 2
        s.box(4.99, W - 5.01, 1.15, 1.9, y - 0.6, y + 13.4)
        s.arch(s.at(mid, 1.15), -s.v, 2.2, y - 0.1, y + 5.6, frame: 0.34, out: 0.22, .wood, Monument.wood, lead: false)
        s.arch(s.at(mid, 1.15), -s.v, 1.7, y + 7.4, y + 11.6, frame: 0.3, out: 0.2, .glassWin, Monument.dark, lead: true)
        for x in [Float(0.85), 4.15, W - 4.15, W - 0.85] {
            s.box(x - 0.82, x + 0.82, -0.72, 0.4, y - 0.6, y + 1.35)
            s.column(x, -0.10, y + 1.35, y + 13.4, 0.60)
        }
        s.box(-0.1, W + 0.1, -0.75, 1.9, y + 13.4, y + 15.4, under: true)
        s.cornice(-0.1, W + 0.1, -0.75, 1.9, y + 13.4, part)
        let k = Site(m: m, o: s.o, u: s.v, g: s.g, near: s.near)
        k.gabled(-0.7, 7, -W - 0.5, 0.5, y + 15.5, 3.7, .slate, ends: (true, false))
        for e in [Float(-0.5), W + 0.5] {
            m.beam(v3(s.at(e, -0.95), y + 15.6), v3(s.at(mid, -0.95), y + 19.45), 0.55, .plain, Monument.stone)
        }
        let c = Site(m: m, o: s.at(mid, 15.6), u: s.u, g: s.g, near: s.near), n = s.near ? 40 : 18, f = y + 13.6
        m.lathe(v3(c.o, f), Monument.drum2, n, .plain, Monument.stone)
        for q in 0..<8 {
            let a = Float(q) * .pi / 4, d = c.u * cos(a) + c.v * sin(a)
            c.arch(c.o + d * 8.16, d, 2.1, f + 7.2, f + 13.0, frame: 0.34, out: 0.26, .glassWin, Monument.dark, lead: true)
            for x in [Float(-0.24), 0.24] {
                let e = a + .pi / 8 + x, w = c.u * cos(e) + c.v * sin(e)
                m.bx3(c.o + w * 8.25, perp(w), 0.42, f + 6.3, f + 14.1, .plain, Monument.stone)
            }
        }
        // the dome: slate between ribs of lead, urns, lantern
        let R: Float = 8.45, H: Float = 11.4, y0 = f + 17.1, lead = V3(0.50, 0.51, 0.52)
        func at(_ t: Float) -> V2 { V2(R * cos(t), H * sin(t)) }
        let seg = s.near ? 12 : 6, end: Float = 1.36
        m.lathe(v3(c.o, y0), (0...seg).map { at(end * Float($0) / Float(seg)) }, n, .slate, V3(0.78, 0.80, 0.84), uRep: 40)
        for q in 0..<16 {
            let a = (Float(q) + 0.5) * .pi / 8, d = c.u * cos(a) + c.v * sin(a)
            for i in 0..<seg {
                let p = at(end * Float(i) / Float(seg)), r = at(end * Float(i + 1) / Float(seg))
                m.beam(
                    v3(c.o + d * (p.x + 0.02), y0 + p.y), v3(c.o + d * (r.x + 0.02), y0 + r.y), mix(0.42, 0.20, Float(i) / Float(seg)),
                    .plain, q % 2 == 0 ? lead : lead * 0.86)
            }
        }
        let t = y0 + at(end).y
        m.lathe(
            v3(c.o, t - 0.3),
            [
                V2(2.3, 0), V2(2.35, 0.5), V2(1.55, 0.7), V2(1.5, 4.2), V2(1.95, 4.45), V2(1.9, 4.8), V2(1.5, 5.6), V2(0.7, 6.6),
                V2(0.22, 7.2), V2(0.10, 8.2)
            ], s.near ? 16 : 8, .plain, lead)
        for q in 0..<8 {
            let a = Float(q) * .pi / 4, d = V2(cos(a), sin(a))
            c.arch(c.o + d * 1.50, d, 0.72, t + 0.9, t + 3.5, frame: 0.1, out: 0.08, .glassWin, Monument.dark, lead: false)
        }
        m.lathe(v3(c.o, t + 7.7), [V2(0, 0), V2(0.34, 0.2), V2(0.42, 0.45), V2(0.30, 0.75), V2(0, 0.9)], 10, .gold, V3(0.75, 0.52, 0.16))
        m.beam(v3(c.o, t + 8.5), v3(c.o, t + 10.6), 0.10, .gold, V3(0.75, 0.52, 0.16))
        m.beam(v3(c.at(-0.55, 0), t + 9.8), v3(c.at(0.55, 0), t + 9.8), 0.10, .gold, V3(0.75, 0.52, 0.16))
    }

    /// eight plain columns under a flat gallery, five doors behind
    private func odeon(_ s: Site, _ W: Float) {
        let y = s.g, top = y + 10.4,
            part: [V2] = [
                V2(0, 0), V2(0.04, 0.02), V2(0.05, 0.85), V2(0.14, 0.90), V2(0.15, 1.65), V2(0.50, 1.85), V2(0.55, 2.10), V2(-0.3, 2.2)
            ]
        for k in 0..<3 { s.box(-0.05, W + 0.05, 0.02 + Float(k) * 0.32, 3.4, y - 0.8, y - 0.42 + 0.16 * Float(k + 1)) }
        let f = y + 0.06
        s.box(0.35, W - 0.35, 2.95, 3.5, f - 0.5, top + 0.2)
        s.box(0.15, W - 0.15, 0.55, 3.5, top, top + 2.1, under: true)
        s.cornice(0.15, W - 0.15, 0.55, 3.5, top, part)
        s.box(0.6, W - 0.6, 1.0, 1.35, top + 2.1, top + 3.0)
        for k in 0..<8 {
            let x: Float = 1.15 + (W - 2.3) / 7 * Float(k)
            s.column(x, 1.3, f, top, 0.68)
        }
        // the blocks of the frieze
        if s.near {
            var x: Float = 0.75
            while x < W - 0.9 {
                s.box(x, x + 0.42, 0.40, 0.6, top + 0.98, top + 1.6, .plain)
                x += 1.02
            }
        }
        let bay: Float = (W - 2.3) / 7
        for k in 0..<7 {
            let x: Float = 1.15 + bay * (Float(k) + 0.5), door = k > 0 && k < 6
            s.arch(
                s.at(x, 2.95), -s.v, door ? 2.0 : 1.5, door ? f : f + 1.3, f + 4.9, frame: 0.28, out: 0.16, door ? .wood : .glassWin,
                door ? V3(0.035, 0.060, 0.050) : Monument.dark, lead: !door)
            s.arch(s.at(x, 2.95), -s.v, 1.45, f + 6.4, f + 9.0, frame: 0.22, out: 0.14, .glassWin, Monument.dark, lead: true)
        }
    }

    private static let drum2: [V2] = [
        V2(9.2, 0), V2(9.2, 5.4), V2(9.0, 5.6), V2(8.6, 5.7), V2(8.6, 6.2), V2(8.15, 6.3), V2(8.15, 14.0), V2(8.6, 14.2), V2(8.7, 15.0),
        V2(9.15, 15.35), V2(9.2, 15.75), V2(8.6, 15.8), V2(8.6, 17.1), V2(8.4, 17.15)
    ]

    private static let baluster: [V2] = [V2(0.08, 0), V2(0.05, 0.12), V2(0.12, 0.34), V2(0.05, 0.62), V2(0.09, 0.85)],
        drum: [V2] = [
            V2(4.5, 0), V2(4.5, 1.2), V2(4.2, 1.3), V2(4.2, 11.6), V2(4.5, 11.8), V2(4.55, 12.6), V2(5.0, 13.0), V2(5.05, 13.4),
            V2(4.4, 13.5), V2(4.4, 14.5), V2(4.1, 14.5), V2(0, 14.6)
        ]
    /// a front of two rows of columns between two unequal towers
    private func sulpice(_ m: Mesh, _ h: PlanHouse, _ L: (MM) -> V2, _ g: Float, _ near: Bool) {
        let a = L(h.rings[0][2]), b = L(h.rings[0][3]), z = L(h.rings[0][0]), u = norm(b - a), s = Site(m: m, o: a, u: u, g: g, near: near),
            W = simd_dot(z - a, s.v), T: Float = 12.2, y1 = g + 11.6, y2 = g + 25.4
        if W < 30 { return }
        let part: [V2] = [
            V2(0, 0), V2(0.10, 0.10), V2(0.12, 0.75), V2(0.16, 0.80), V2(0.18, 1.35), V2(0.62, 1.62), V2(0.68, 1.95), V2(-0.3, 2.05)
        ]
        // steps, floors and beams between the towers
        for k in 0..<5 { s.box(-2.6 + Float(k) * 0.42, 6, T - 0.2, W - T + 0.2, g - 0.6, g + 0.16 * Float(k + 1)) }
        let f0 = g + 0.8
        for (y, hh) in [(y1, Float(2.0)), (y2, Float(2.0))] {
            s.box(0.35, 5.2, T, W - T, y, y + hh, under: true)
            s.cornice(0.35, 5.2, T, W - T, y, part)
        }
        // columns: strong below, slender and paired with arches above
        let n = 7, step = (W - 2 * T) / Float(n)
        for k in 0...n {
            let x = T + step * Float(k), e: Float = k == 0 ? 0.9 : (k == n ? -0.9 : 0)
            s.column(1.35, x + e, f0, y1, 0.80)
            if near { s.column(3.9, x + e, f0, y1, 0.80) }
            s.column(1.35, x + e, y1 + 2.1, y2, 0.66)
            s.box(2.6, 4.6, x + e - 0.7, x + e + 0.7, y1 + 2, y2, top: nil)
        }
        for k in 0..<n {
            let x = T + step * (Float(k) + 0.5)
            s.arch(s.at(5.0, x), -u, 2.3, y1 + 3.4, y2 - 1.6, frame: 0.4, out: 0.25, .glassWin, Monument.dark, lead: true)
            if k % 2 == 1 { s.arch(s.at(5.0, x), -u, 2.5, f0, y1 - 3.6, frame: 0.45, out: 0.3, .wood, Monument.wood, lead: false) }
            // balustrade over each storey
            for y in [y1 + 2.02, y2 + 2.02] {
                s.box(0.55, 0.85, x - step / 2 + 0.35, x + step / 2 - 0.35, y + 0.85, y + 1.02, under: true)
                s.box(0.5, 0.9, x + step / 2 - 0.35, x + step / 2 + 0.35, y, y + 1.05)
                if near {
                    let c = 9
                    for q in 0..<c {
                        let w = x - step / 2 + 0.5 + (step - 1.0) * Float(q) / Float(c - 1)
                        m.lathe(v3(s.at(0.7, w), y), Monument.baluster, 6, .plain, Monument.stone)
                    }
                } else {
                    s.face(s.at(0.7, x - step / 2), s.at(0.7, x + step / 2), -u, y, y + 0.85, .plain, Monument.stone * 0.6)
                }
            }
        }
        // towers: north whole, south shorter
        for (b0, full) in [(Float(0), true), (W - T, false)] {
            let c = b0 + T / 2, k = Site(m: m, o: s.at(T / 2, c), u: u, g: g, near: near), h = T / 2
            k.box(-h, h, -h, h, g - 0.6, y2 + 2, top: .plain)
            for y in [y1, y2] { k.cornice(-h, h, -h, h, y, part) }
            let sides = [(-u, s.v), (u, s.v), (s.v, u), (-s.v, u)]
            for (q, t) in sides {
                let p = k.o + q * h
                k.arch(p, q, 2.6, f0 + 1.2, y1 - 2.6, frame: 0.4, out: 0.2, .ashlar, Monument.stone * 0.72, lead: false)
                k.arch(p, q, 2.6, y1 + 3.6, y2 - 1.8, frame: 0.4, out: 0.2, .glassWin, Monument.dark, lead: true)
                for x in [Float(-1), 1] {
                    for (y, e, r) in [(f0, y1, Float(0.72)), (y1 + 2.05, y2, Float(0.62))] {
                        let w = p + t * (x * (h - 1.3))
                        m.bx3(w, t, r, y, e, .plain, Monument.stone * 1.02)
                    }
                }
            }
            // the square storey with its gables, then the round one
            let i = h - 1.3, y3 = y2 + 2, y4 = y3 + (full ? 12.5 : 11)
            k.box(-i, i, -i, i, y3, y4)
            k.cornice(-i, i, -i, i, y4 - 1.3, [V2(0, 0), V2(0.12, 0.1), V2(0.14, 0.7), V2(0.5, 0.95), V2(0.54, 1.25), V2(-0.3, 1.3)])
            for (q, t) in sides {
                let p = k.o + q * i
                k.arch(p, q, 2.5, y3 + 1.6, y4 - 3.2, frame: 0.38, out: 0.22, .flat, V3(0.014, 0.014, 0.015), lead: false)
                for x in [Float(-1), 1] {
                    let w = p + t * (x * 2.6) + q * 0.35, r = Site(m: m, o: w, u: u, g: g, near: near)
                    r.column(0, 0, y3 + 0.4, y4 - 1.3, 0.42)
                }
                let a = p + q * 0.55 - t * 3.5, b = p + q * 0.55 + t * 3.5, e = p + q * 0.55
                if full {
                    m.triangle3(v3(a, y4), v3(b, y4), v3(e, y4 + 2.0), .plain, Monument.stone, v3(q, 0))
                    for (j, sg) in [(a, Float(-1)), (b, Float(1))] {
                        m.quad(
                            v3(j, y4), v3(e, y4 + 2.0), v3(e - q * 2, y4 + 2.0), v3(j - q * 2, y4), .plain, Monument.stone,
                            n: simd_normalize(V3(t.x * sg * 0.5, 1, t.y * sg * 0.5)))
                    }
                }
            }
            if !full {
                k.cornice(-i, i, -i, i, y4, [V2(0.1, 0), V2(0.1, 0.9), V2(-0.4, 0.9)])
                continue
            }
            let seg = near ? 24 : 10
            m.lathe(v3(k.o, y4), Monument.drum, seg, .plain, Monument.stone)
            for q in 0..<8 {
                let a = Float(q) * .pi / 4 + .pi / 8, d = V2(cos(a), sin(a)), e = V2(cos(a + .pi / 8), sin(a + .pi / 8)),
                    r = Site(m: m, o: k.o + d * 4.55, u: d, g: g, near: near)
                r.column(0, 0, y4 + 1.3, y4 + 11.7, 0.42)
                k.arch(k.o + e * 4.18, e, 1.5, y4 + 2.8, y4 + 9.6, frame: 0.26, out: 0.2, .flat, V3(0.014, 0.014, 0.015), lead: false)
            }
        }
    }
}

extension Mesh {
    /// a triangle that faces n
    func triangle3(_ a: V3, _ b: V3, _ c: V3, _ m: M, _ col: V3, _ n: V3) {
        func uv(_ p: V3) -> V2 { abs(n.y) > 0.7 ? V2(p.x, p.z) : V2(p.x * -n.z + p.z * n.x, -p.y) }
        let i = add(a, n, uv(a), col), j = add(b, n, uv(b), col), k = add(c, n, uv(c), col)
        if simd_dot(simd_cross(b - a, c - a), n) >= 0 { tri(i, j, k, m) } else { tri(i, k, j, m) }
    }
    /// a square post round c, r: half its width
    func bx3(_ c: V2, _ u: V2, _ r: Float, _ y0: Float, _ y1: Float, _ m: M, _ col: V3) {
        let v = perp(u), x: V2 = u * r, z: V2 = v * r, c0: V2 = c - x, c1: V2 = c + x, p: [V2] = [c0 - z, c1 - z, c1 + z, c0 + z],
            n: [V2] = [-v, u, v, -u]
        for i in 0..<4 {
            let a = p[i], b = p[(i + 1) % 4]
            quad(
                v3(a, y0), v3(b, y0), v3(b, y1), v3(a, y1), m, col, uv: (V2(0, -y0), V2(2 * r, -y0), V2(2 * r, -y1), V2(0, -y1)),
                n: v3(n[i], 0))
        }
        quad(v3(p[0], y1), v3(p[1], y1), v3(p[2], y1), v3(p[3], y1), m, col, uv: (p[0], p[1], p[2], p[3]), n: V3(0, 1, 0))
    }
}

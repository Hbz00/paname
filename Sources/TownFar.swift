import simd
import Foundation

/// The outside of a house: its family from the plan, everything else from its own dice. The same for the near, the middle and the far version of a square, so that a house keeps its colours when it comes closer.
struct HouseLook {
    var family: Family, tone: V3, stone: V3, wall: M, foot: M, slate: M, flat: M, rc: V3, paint: V3, blind: V3, casing: V3, sash = 0,
        frame = 0, rail = 0, door = 0, gate = 0, blinds = false, lean: Float = 0, belly: Float = 0, seed: UInt64
    /// what else sets it apart from its neighbours. sc: colour of steep slopes; pots: its chimney pots; wear: 0 freshly done up, 1 untouched for sixty years; trim: colour of its mouldings
    var sc = V3(1, 1, 1), pots = V3(0.42, 0.20, 0.115), wear: Float = 0.5, trim = V3(1, 1, 1)
    /// quoin: 1 long and short stones at its ends, 2 flat strips; bands: 1 a thin course under every row of windows, 2 a broad one at every floor; eave: 1 boards on rafters, 2 stone on brackets, 3 a hollow in plaster; perch: 1 one balcony in the middle of its first floor, 2 one before each window there, 3 one in the middle of every second floor; attic: its top storey has another tone
    var quoin = 0, bands = 0, eave = 0, perch = 0, attic = false
    /// which of the three drawn sheets of windows it uses from afar
    var st: Int { family.sheet }
    static let
        old = [
            V3(0.97, 0.98, 1.0), V3(1.0, 0.99, 0.97), V3(1.0, 0.94, 0.82), V3(0.72, 0.74, 0.79), V3(0.55, 0.56, 0.59), V3(0.98, 0.84, 0.64),
            V3(0.95, 0.80, 0.71), V3(0.82, 0.82, 0.83), V3(0.68, 0.64, 0.58), V3(1.0, 0.99, 1.0), V3(0.84, 0.74, 0.60),
            V3(0.80, 0.83, 0.78)
        ],
        plain = [
            V3(0.98, 0.99, 1.0), V3(0.80, 0.82, 0.87), V3(1.0, 0.94, 0.84), V3(0.64, 0.65, 0.68), V3(0.90, 0.84, 0.76), V3(1.0, 1.0, 0.99),
            V3(0.94, 0.82, 0.68)
        ]
    static let cut = [V3(0.97, 0.99, 1.0), V3(0.88, 0.91, 0.98), V3(0.78, 0.81, 0.88), V3(0.98, 0.97, 0.95), V3(0.90, 0.90, 0.91)],
        young = [V3(0.92, 0.92, 0.92), V3(0.72, 0.73, 0.74), V3(0.96, 0.93, 0.89), V3(0.62, 0.60, 0.58)]
    /// colours of shutters, and of house doors and gateways
    static let
        slats = [
            V3(0.80, 0.80, 0.78), V3(0.78, 0.77, 0.72), V3(0.52, 0.56, 0.59), V3(0.36, 0.42, 0.46), V3(0.10, 0.17, 0.13),
            V3(0.40, 0.48, 0.41), V3(0.60, 0.53, 0.42), V3(0.20, 0.125, 0.080), V3(0.44, 0.45, 0.45)
        ],
        gates = [
            V3(0.018, 0.055, 0.036), V3(0.016, 0.030, 0.070), V3(0.095, 0.020, 0.016), V3(0.024, 0.025, 0.027), V3(0.14, 0.066, 0.028),
            V3(0.030, 0.060, 0.075), V3(0.20, 0.20, 0.19), V3(0.045, 0.075, 0.045)
        ]
    init(_ h: PlanHouse) {
        var d = RNG(UInt64(h.id) &+ 7)
        seed = UInt64(h.id) &* 64
        let f = Family(h, tall: Float(h.tall) / 100)
        family = f
        let k = d.r(0.94, 1.02), slates = d.chance(0.66), tiles = d.f()
        tone =
            d.pick(
                f == .old || f == .low ? HouseLook.old : (f == .plain ? HouseLook.plain : (f == .modern ? HouseLook.young : HouseLook.cut)))
            * k
        if f == .civic { tone = V3(0.98, 0.99, 1.0) * k }
        stone = V3(0.86, 0.85, 0.835) * d.r(0.86, 1.06)
        wall = f == .stone || f == .civic ? .ashlar : (f == .modern ? .plain : .plaster)
        foot = f == .old || f == .low ? (d.chance(0.55) ? .ashlar : .plaster) : (f == .modern ? .plain : .ashlar)
        // tile lies on small old houses, and only on some of them: brown and red-brown, never orange. Slate and zinc cover the rest of the quarter
        let size = Float(abs(Double(area2(h.rings[0])))) / 2e6,
            clay: Float = f == .old ? (size < 90 ? 0.46 : (size < 210 ? 0.27 : 0.11)) : (f == .plain ? 0.10 : (f == .low ? 0.34 : 0))
        _ = d.r(0.80, 1.05)
        var e = RNG(seed &+ 5011)
        slate = slates ? .slate : .zinc
        flat = h.roof == 2 && tiles < clay ? .tile : (h.roof == 2 && (f == .civic || e.chance(f == .old ? 0.46 : 0.32)) ? .slate : .zinc)
        func cover(_ m: M) -> V3 {
            let k = e.r(0.86, 1.06)
            switch m {
            case .tile:
                return e.pick([
                    V3(0.50, 0.70, 0.82), V3(0.42, 0.62, 0.74), V3(0.58, 0.68, 0.72), V3(0.36, 0.60, 0.76), V3(0.48, 0.80, 0.98)
                ]) * k
            case .slate:
                return simd_min(
                    e.pick([V3(0.96, 0.96, 0.98), V3(0.82, 0.84, 0.88), V3(1, 0.97, 0.90), V3(0.72, 0.74, 0.80)]) * k, V3(1, 1, 1))
            default:
                return e.pick([
                    V3(0.70, 0.71, 0.72), V3(0.58, 0.60, 0.63), V3(0.48, 0.50, 0.52), V3(0.64, 0.62, 0.59), V3(0.54, 0.57, 0.62)
                ]) * k
            }
        }
        rc = cover(flat)
        sc = cover(slate)
        pots = e.pick([V3(0.29, 0.155, 0.10), V3(0.23, 0.145, 0.105), V3(0.31, 0.205, 0.14), V3(0.19, 0.13, 0.10)]) * e.r(0.85, 1.1)
        wear = f == .old || f == .low ? sqrt(e.f()) : (f == .modern ? 0.25 * e.f() : e.r(0.1, 0.9))
        trim = e.chance(0.5) ? stone : (e.chance(0.5) ? simd_min(tone * 1.10, V3(1, 1, 1)) : V3(0.93, 0.92, 0.89))
        switch f {
        case .old:
            quoin = e.pick([0, 0, 0, 0, 1, 2])
            bands = e.pick([0, 0, 0, 1, 2])
            eave = e.pick([0, 1, 1, 3, 3])
            perch = e.pick([0, 0, 0, 0, 0, 1, 1, 2])
            attic = e.chance(0.16)
        case .plain:
            quoin = e.pick([0, 0, 1, 2])
            bands = e.pick([0, 1, 2, 2])
            eave = e.pick([0, 2, 2, 3])
            perch = e.pick([0, 0, 1, 2, 2, 3])
            attic = e.chance(0.22)
            if e.chance(0.34) { wall = .ashlar }
        case .stone:
            quoin = e.pick([0, 0, 2])
            bands = e.pick([0, 1, 1, 2])
            eave = e.pick([0, 2, 2])
            perch = 0
        case .civic:
            quoin = e.pick([0, 1, 2, 2])
            bands = e.pick([1, 2, 2])
            eave = 2
        default: break
        }
        casing =
            d.pick([V3(0.68, 0.67, 0.64), V3(0.68, 0.67, 0.64), V3(0.60, 0.57, 0.48), V3(0.44, 0.45, 0.45), V3(0.72, 0.72, 0.70)])
            * d.r(0.9, 1.05)
        if f == .modern { casing = d.pick([V3(0.30, 0.31, 0.32), V3(0.70, 0.70, 0.70), V3(0.10, 0.10, 0.10)]) }
        paint = d.pick(HouseLook.gates) * d.r(0.8, 1.3)
        blind = d.pick(HouseLook.slats) * d.r(0.88, 1.06)
        switch f {
        case .old, .low:
            sash = d.pick([0, 1, 1, 1, 0, 2])
            frame = d.pick([0, 0, 1, 1, 2, 2])
            rail = d.pick([0, 0, 1, 2, 2])
            blinds = d.chance(0.46)
            door = d.pick([0, 0, 2])
            gate = d.pick([0, 0, 2, 1])
            lean = d.r(0.02, 0.11)
            belly = d.r(-0.015, 0.035)
        case .plain:
            sash = d.pick([0, 0, 3])
            frame = d.pick([1, 4, 4, 3])
            rail = d.pick([1, 0, 3])
            blinds = d.chance(0.62)
            door = d.pick([0, 1, 2])
            gate = d.pick([0, 1, 2])
            lean = d.chance(0.5) ? d.r(0.01, 0.04) : 0
        case .stone:
            sash = 0
            frame = d.pick([3, 4])
            rail = 4
            door = d.pick([1, 2])
            gate = d.pick([2, 1])
        case .modern:
            sash = 2
            frame = 1
            rail = 3
            door = 2
            gate = 1
        case .civic:
            sash = 0
            frame = d.pick([4, 3])
            rail = 0
            door = 1
            gate = 2
        }
        if h.fronts.values.contains(where: { FrontSurvey.book[$0].roof == .tile }) {
            flat = .tile
            rc = V3(0.65, 0.75, 0.84)
        } else if h.fronts.values.contains(where: { FrontSurvey.book[$0].roof == .zinc }) {
            flat = .zinc
            rc = V3(0.62, 0.62, 0.65)
        }
    }
    /// a chimney stack on a wall between two houses. c, d: middle and direction; y0 ... y1: from under the roof to where the pots stand
    struct Stack {
        var c: V2, d: V2, long: Float, y0: Float, y1: Float
        /// a plain block, as it is seen from far away
        func draw(_ m: Mesh, _ k: HouseLook) {
            let c0 = k.brick, o: V2 = perp(d) * 0.27, e: V2 = d * (long / 2 + 0.03), n0: V2 = c - e, n1: V2 = c + e,
                q: [V2] = [n0 - o, n1 - o, n1 + o, n0 + o], top = y1 + 0.35
            for i in 0..<4 {
                let a = q[i], b = q[(i + 1) % 4]
                m.wall(a, b, y0, y0, top, top, out: -perp(norm(b - a)), .plaster, c0)
            }
            m.quad(v3(q[0], top), v3(q[1], top), v3(q[2], top), v3(q[3], top), .plain, c0 * 0.7, n: V3(0, 1, 0))
        }
    }
    /// colour of its stacks: brick, or brick under old plaster
    var brick: V3 {
        var d = RNG(seed &+ 401)
        return d.pick([
            V3(0.76, 0.70, 0.61), V3(0.60, 0.56, 0.50), V3(0.68, 0.64, 0.58), V3(0.47, 0.43, 0.38), V3(0.56, 0.45, 0.35),
            V3(0.46, 0.33, 0.27), V3(0.84, 0.80, 0.73)
        ]) * d.r(0.85, 1.05)
    }
    /// flues that run up a bare side wall to the stacks: flat bands standing a hand's width out of it, sooty at the top
    func flues(_ m: Mesh, _ s: [Stack], _ a: V2, _ b: V2, _ o: V2, _ y0: Float, _ ya: Float, _ yb: Float) {
        let W = dist(a, b)
        if W < 0.3 || max(ya, yb) - y0 < 1.2 { return }
        let d = (b - a) / W
        for q in s {
            let r = q.c - a, x = simd_dot(r, d)
            if abs(simd_dot(r, o)) > 0.6 || abs(simd_dot(q.d, d)) < 0.98 { continue }
            let h = q.long * 0.42, x0 = max(0, x - h), x1 = min(W, x + h)
            if x1 - x0 < 0.05 { continue }
            let t0 = mix(ya, yb, x0 / W), t1 = mix(ya, yb, x1 / W), p = a + d * x0 + o * 0.11, e = a + d * x1 + o * 0.11, c = rear * 0.95,
                k = rear * V3(0.70, 0.68, 0.655)
            m.quad(v3(p, y0), v3(e, y0), v3(e, t1), v3(p, t0), .plaster, c, n: v3(o, 0), col2: k)
            if x - h > 0 { m.quad(v3(p - o * 0.11, y0), v3(p, y0), v3(p, t0), v3(p - o * 0.11, t0), .plaster, c, n: v3(-d, 0), col2: k) }
            if x + h < W { m.quad(v3(e - o * 0.11, y0), v3(e, y0), v3(e, t1), v3(e - o * 0.11, t1), .plaster, c, n: v3(d, 0), col2: k) }
            // it stands on a ledge of stone, not on air
            let g = d * 0.05, z = o * 0.05
            m.quad(
                v3(p - g + z, y0 + 0.02), v3(e + g + z, y0 + 0.02), v3(e + g + z, y0 + 0.24), v3(p - g + z, y0 + 0.24), .plain, rear,
                n: v3(o, 0))
            m.quad(
                v3(p - g + z, y0 + 0.24), v3(e + g + z, y0 + 0.24), v3(e + g - o * 0.11, y0 + 0.24), v3(p - g - o * 0.11, y0 + 0.24),
                .plain, rear, n: V3(0, 1, 0))
            m.quad(
                v3(p - g - o * 0.11, y0 + 0.02), v3(e + g - o * 0.11, y0 + 0.02), v3(e + g + z, y0 + 0.02), v3(p - g + z, y0 + 0.02),
                .plain, rear * 0.6, n: V3(0, -1, 0))
        }
    }
    /// stacks along the walls it shares: y gives the height of its roof over a place
    func stacks(_ h: PlanHouse, _ L: (MM) -> V2, top: Float, y: (V2) -> Float) -> [Stack] {
        if h.fronts.values.contains(where: { !FrontSurvey.book[$0].stacks.isEmpty }) {
            let runs = FrontRun.of(h.rings.map { $0.map(L) }, h.sides.map { $0.map(\.kind) })
            var list = [Stack]()
            for k in h.fronts.keys.sorted() {
                for item in FrontSurvey.book[h.fronts[k]!].stacks {
                    guard let (c, dir) = item.place(runs[k], h, L) else { continue }
                    let yr = y(c)
                    list.append(Stack(c: c, d: dir, long: 1.6, y0: yr - 1.2, y1: max(yr + 1, top + 0.3)))
                }
            }
            return list
        }
        if family == .modern || family == .low { return [] }
        var d = RNG(seed &+ 77), out: [Stack] = []
        // a public building carries its stacks in rows on the ridge, all of one size
        if family == .civic {
            if h.roof != 2 { return [] }
            let long = d.r(1.9, 2.8), gap = d.r(13, 18), far = d.r(3.6, 4.6), up = d.r(1.1, 1.7)
            for (r, s) in h.sides.enumerated() {
                for (i, q) in s.enumerated() where q.kind != .party {
                    let a = L(h.rings[r][i]), b = L(h.rings[r][(i + 1) % h.rings[r].count]), W = dist(a, b), dir = norm(b - a)
                    if W < 13 { continue }
                    let n = max(1, Int(W / gap))
                    for k in 0..<n where out.count < 26 {
                        let c = a + dir * (W * (Float(k) + 0.5) / Float(n)) + perp(dir) * far, yr = y(c)
                        if yr - top < -2.2 || out.contains(where: { dist($0.c, c) < 7 }) { continue }
                        out.append(Stack(c: c, d: dir, long: long, y0: yr - 1.0, y1: max(yr, top) + up))
                    }
                }
            }
            return out
        }
        for (r, s) in h.sides.enumerated() {
            for (i, q) in s.enumerated() where q.kind == .party {
                let a = L(h.rings[r][i]), b = L(h.rings[r][(i + 1) % h.rings[r].count]), W = dist(a, b), dir = norm(b - a),
                    go = d.chance(0.62), u = d.r(0.42, 0.58), long = d.r(1.0, 2.5), more = d.f()
                if W < 3 || !go || out.count > 5 { continue }
                for t in W > 11 ? [u - 0.22, u + 0.24] : [u] {
                    let c = a + dir * (W * t) + perp(dir) * 0.27, yr = y(c)
                    out.append(
                        Stack(
                            c: c, d: dir, long: min(long, W * 0.6), y0: yr - 1.2,
                            y1: min(max(yr + 0.9 + more * 0.7, top + 0.25 + more * 0.5), yr + 3.6)))
                }
            }
        }
        return out
    }
}

/// A roof as it is seen from more than half a kilometre away: the same slopes and heights as in PlotHouse, but with one straight ridge (or two, round a flat middle) instead of hips and valleys.
struct FarRoof {
    // run: how far the slope reaches in; skirt: height of a mansard or parapet, drawn as a band; ends: where a ridge meets a party wall
    var eaves: Float, run: Float = 0, slope: Float = 0, skirt: Float = 0, open: [(V2, V2)] = [], ridges: [(V2, V2)] = [],
        ends: [(side: Int, at: V2)] = []
    /// height of the roof over a place
    func y(_ p: V2) -> Float {
        if run <= 0 { return eaves + skirt }
        var d = run
        for s in open { d = min(d, simd_distance(closestOnSeg(s.0, s.1, p).0, p)) }
        return eaves + d * slope
    }
    init(_ h: PlanHouse, _ L: (MM) -> V2) {
        eaves = Float(h.base + h.tall) / 100
        let s = PlotHouse.shape(h, room: h.roof == 1 || h.roof == 2 ? PlotHouse.room(h) : 0)
        if h.roof == 3 {
            skirt = Float(s.parapet) / 100
            return
        }
        if s.out == 0 { return }
        if h.roof == 1 {
            skirt = Float(s.up) / 100
            return
        }
        let q = h.rings[0].map(L), k = q.count
        run = Float(s.out) / 1000
        slope = Float(s.up) / 100 / run
        for (r, v) in h.sides.enumerated() {
            let g = r == 0 ? q : h.rings[r].map(L)
            for (i, e) in v.enumerated() where e.kind != .party { open.append((g[i], g[(i + 1) % g.count])) }
        }
        var best = -1, bl: Float = 0
        for i in 0..<k where h.sides[0][i].kind != .party {
            let l = dist(q[i], q[(i + 1) % k])
            if l > bl {
                bl = l
                best = i
            }
        }
        if best < 0 { return }
        let a = q[best], u = norm(q[(best + 1) % k] - a), n = perp(u), mid = a + u * (bl / 2)
        /// where a line through c along d crosses the outline: how far along, and which side
        func hits(_ c: V2, _ d: V2) -> [(Float, Int)] {
            var o: [(Float, Int)] = []
            for i in 0..<k {
                let e = q[i], w = q[(i + 1) % k] - e, den = cross2(d, w)
                if abs(den) < 1e-5 { continue }
                let t = cross2(e - c, w) / den, x = cross2(e - c, d) / den
                if x >= 0 && x < 1 { o.append((t, i)) }
            }
            return o.sorted { $0.0 < $1.0 }
        }
        guard let far = hits(mid, n).first(where: { $0.0 > 0.5 }) else { return }
        let opposite = h.sides[0][far.1].kind != .party, deep = far.0
        for o in opposite ? (deep / 2 - run > 0.7 ? [run, deep - run] : [deep / 2]) : [min(run, deep * 0.97)] {
            let c = mid + n * o, x = hits(c, u)
            guard let i = x.firstIndex(where: { $0.0 > 0 }), i > 0 else { continue }
            var (t0, t1) = (x[i - 1].0, x[i].0)
            let l = t1 - t0
            if l < 1.5 { continue }
            for (e, hit) in [x[i - 1], x[i]].enumerated() {
                if h.sides[0][hit.1].kind == .party {
                    ends.append((hit.1, c + u * hit.0))
                } else if e == 0 {
                    t0 += min(run, l * 0.45)
                } else {
                    t1 -= min(run, l * 0.45)
                }
            }
            ridges.append((c + u * t0, c + u * t1))
        }
    }
}

/// One square seen from far away: plain bodies with their roofs, and patches of ground, in one mesh.
final class FarPiece {
    let world = World()
    var bytes = 0
    init(_ t: PlanTile, extended: Bool = false) {
        world.origin = V3(Float(t.x) * 256, 0, Float(t.z) * 256)
        let lo = t.lo, m = Mesh()
        func L(_ p: MM) -> V2 { V2(Float(p.x - lo.x) / 1000, Float(p.y - lo.y) / 1000) }
        func H(_ p: MM) -> Float { Float(PlanTile.height(t.heights, lo, p) / 100) }
        func B(_ p: V2) -> MM { MM(lo.x + Int((p.x * 1000).rounded()), lo.y + Int((p.y * 1000).rounded())) }
        let f = Flat(t.lo, t.hi, tol: 200, cell: 16000)
        var kinds: [Ground] = [], roofs: [Int: (FarRoof, HouseLook, Bool)] = [:]
        for a in t.areas where a.level == 0 {
            f.add(a.rings, area: Int32(kinds.count))
            kinds.append(a.kind)
        }
        var owners: [Bool] = []
        for h0 in t.houses where h0.home {
            owners.append(!extended || h0.id < TownRim.id)
            let great = Monument.of(h0), h = great?.plain(h0) ?? h0, look = HouseLook(h), roof = FarRoof(h, L), tone = look.tone,
                base = Float(h.base) / 100, eaves = roof.eaves, top = eaves + roof.skirt, fl = max(1, ((eaves - base) / 3.1).rounded())
            roofs[kinds.count] = (roof, look, h.roof == 1 && roof.skirt > 0)
            f.add(h.rings, area: Int32(kinds.count))
            kinds.append(.house)
            for r in roof.ridges { f.line(B(r.0), B(r.1)) }
            for q in look.stacks(h, L, top: roof.ridges.isEmpty ? top : eaves + roof.run * roof.slope, y: { roof.y($0) }) {
                q.draw(m, look)
            }
            great?.draw(m, h0, L, near: false)
            var painted = Set<SIMD2<Int>>()
            if !h.fronts.isEmpty {
                TownFront.layouts(h, L, .zero, { H(B($0)) + 0.16 }, { _ in (0, 0) }) { n, plan, levels, _, _ in
                    if h.fronts[n] != nil {
                        plan.distant(m, levels, plan.dressed(look), base - 1)
                        for p in plan.run.pieces { painted.insert(SIMD2(p.ring, p.side)) }
                    }
                }
            }
            for (r, s) in h.sides.enumerated() {
                let ring = h.rings[r]
                for (i, q) in s.enumerated() {
                    let a = L(ring[i]), b = L(ring[(i + 1) % ring.count]), W = dist(a, b)
                    if W < 0.8 { continue }
                    let o = -perp(norm(b - a)), n = max(1, (W / 2.75).rounded())
                    if great?.own == true {
                        m.wall(a, b, base - 1, base - 1, top, top, out: o, .ashlar, Monument.stone)
                        continue
                    }
                    if q.kind == .party {
                        let y0 = max(base - 1, Float(q.to) / 100 - 0.3)
                        if top > y0 + 0.5 { m.wall(a, b, y0, y0, top, top, out: o, .plaster, look.rear) }
                        continue
                    }
                    if q.kind == .street && painted.contains(SIMD2(r, i)) {
                        // The run was drawn as a whole above. Its roof skirt still belongs here.
                    } else if q.kind == .street {
                        m.wall(
                            a, b, base - 1, base - 1, eaves, eaves, out: o, [M.facadeH, .facadeF, .facadeM][look.st],
                            tone * City.farTone[look.st], u0: 0, u1: n / 4, v0: Float(max(h.floors, 1)) / 4, v1: 0)
                    } else {
                        m.wall(
                            a, b, base - 1, base - 1, eaves, eaves, out: o, .facadeM, look.rear * City.farTone[2] * 1.12, u0: 0, u1: n / 4,
                            v0: fl / 4, v1: 0)
                    }
                    if roof.skirt <= 0 { continue }
                    if h.roof == 3 {
                        m.wall(
                            a, b, eaves, eaves, top, top, out: o, q.kind == .street ? .plain : .plaster,
                            q.kind == .street ? tone : look.rear)
                        continue
                    }
                    // the steep part of a mansard: upright, but lit like the slope it stands for
                    let y = look.slate, s = roof.skirt
                    m.quad(
                        v3(a, eaves), v3(b, eaves), v3(b, top), v3(a, top), y, look.sc, uv: (V2(0, 0), V2(W, 0), V2(W, -s), V2(0, -s)),
                        n: simd_normalize(V3(o.x * s, 1.35, o.y * s)))
                }
            }
            for e in roof.ends {
                let i = e.side, a = L(h.rings[0][i]), b = L(h.rings[0][(i + 1) % h.rings[0].count]), o = -perp(norm(b - a)),
                    y = roof.y(e.at)
                if y < Float(h.sides[0][i].to) / 100 + 0.3 { continue }
                let c = look.rear, n = V3(o.x, 0, o.y),
                    k = [v3(a, eaves), v3(b, eaves), v3(e.at, y)].map { m.add($0, n, V2(simd_dot(V2($0.x, $0.z), norm(b - a)), -$0.y), c) }
                if simd_dot(simd_cross(v3(b, eaves) - v3(a, eaves), v3(e.at, y) - v3(a, eaves)), n) >= 0 {
                    m.tri(k[0], k[1], k[2], .plaster)
                } else {
                    m.tri(k[0], k[2], k[1], .plaster)
                }
            }
        }
        for i in 1..<4 {
            let v = i * 64_000
            f.line(MM(lo.x + v, lo.y), MM(lo.x + v, t.hi.y))
            f.line(MM(lo.x, lo.y + v), MM(t.hi.x, lo.y + v))
        }
        f.build()
        let wet = Float(t.areas.filter { $0.level < 0 && $0.kind == .water }.map(\.h).min() ?? -640) / 100,
            flats = t.areas.filter { $0.level == 0 }, real = flats.map { $0.id < TownRim.id && $0.kind != .none } + owners
        let up = f.regions.map { r -> Int? in
            let q = r.filter { $0.turn != 0 }.map { Int($0.area) }, k = q.filter { real[$0] }
            if !k.isEmpty, k.allSatisfy({ kinds[$0] == .open }) {
                let e = q.filter { $0 < flats.count && TownRim.deck(flats[$0].id) }
                if !e.isEmpty { return e.max { Ground.rank[Int(kinds[$0].rawValue)] < Ground.rank[Int(kinds[$1].rawValue)] } }
            }
            return (k.isEmpty ? q : k).max { Ground.rank[Int(kinds[$0].rawValue)] < Ground.rank[Int(kinds[$1].rawValue)] }
        }
        let P = f.pts.map(L), Y = f.pts.map(H)
        var flat: [Int: UInt32] = [:]  // ground lies flat enough here for its corners to be shared
        for q in 0..<f.count {
            let k = up[Int(f.region[q])], v = f.tri(q), i = [v.0, v.1, v.2]
            if let k = k, let r = roofs[k] {
                let p = i.map { v3(P[$0], r.0.y(P[$0])) }
                var n = simd_cross(p[2] - p[0], p[1] - p[0])
                let l = simd_length(n)
                n = l > 1e-6 ? n / l : V3(0, 1, 0)
                let ax = abs(n.y) > 0.98 ? V3(1, 0, 0) : simd_normalize(simd_cross(V3(0, 1, 0), n)), ay = simd_cross(n, ax),
                    j = p.map { m.add($0, n, V2(simd_dot($0, ax), -simd_dot($0, ay)), r.1.rc) }
                m.tri(j[0], j[2], j[1], r.1.flat)
                continue
            }
            let g = k.map { kinds[$0] } ?? .road,
                mat = g == .open ? M.water : (g == .road || g == .none || g == .cross ? .plain : TownFloor.surface[g] ?? .slabs),
                c = g == .road || g == .none || g == .cross ? FarPiece.road : (g == .sport ? TownFloor.court : V3(1, 1, 1)),
                s = Int(g.rawValue)
            let pool = g == .water ? k.map { Float(flats[$0].y.first?.first ?? flats[$0].h) / 100 } : nil
            let j = i.map { e -> UInt32 in
                let id = e * Ground.allCases.count + s
                if let u = flat[id] { return u }
                let u = m.add(v3(P[e], g == .open ? wet : (pool ?? (Y[e] - 0.05))), V3(0, 1, 0), P[e], c)
                flat[id] = u
                return u
            }
            m.tri(j[0], j[2], j[1], mat)
        }
        if let g = m.geo(lent: true) {
            g.grid(25)
            g.casts = 0
            world.chunks = [g]
            world.bound = (g.center, g.radius)
            bytes = g.vn * 32 + g.blend.upperBound * g.step
        }
    }
    /// asphalt from afar
    static let road = V3(0.20, 0.20, 0.21)
}

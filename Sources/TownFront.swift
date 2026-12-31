import simd
import Foundation

/// A street front of a house of the large town: first as drawn surfaces for the distance, later its own wall with real openings and the repeated parts of Town.HouseKit in them.
/// Both are made from the same plan (FrontPlan) and the same dice, so a front looks the same every time it is made and whoever makes it.
struct TownFront {
    // walk: width of the pavement; low: ground under its lowest corner; steep: 1 dormers of a mansard, 2 of a pitched roof; first: the main front of its house;
    // loft: see the function of that name
    let run: FrontRun, v: HouseLevels, plan: FrontPlan, look: HouseLook, H: Town.HouseKit, walk: Float, seed: UInt64, low: Float,
        steep: Int, first: Bool, loft: [Float], entry: Entrance, inUse: Bool, lay: TownLay
    var W: Float { run.W }
    struct Parts {
        var painted = false
        var m: [Int: [SInst]] = [:], glow: [ShopGlow] = [], lamps: [WallRect] = []
    }

    // MARK: shape
    private var leans: Bool { (look.lean != 0 || look.belly != 0) && !v.floors.isEmpty }
    /// how far the wall stands before (+) or behind its line at the floors: old walls lean back a little and bulge
    private func z(_ y: Float) -> Float {
        if !leans || y <= v.y1 { return 0 }
        let u = min((y - v.y1) / max(v.top - v.y1, 1), 1)
        return -look.lean * u + look.belly * 4 * u * (1 - u)
    }
    /// the same, straight between floors, as the wall is built
    var terrace: Float? { plan.observed?.setback == nil ? nil : v.floors.last?.y }
    func off(_ y: Float) -> Float {
        if let t = terrace { return y >= t - 0.001 ? -(plan.observed?.setback ?? 0) : 0 }
        if !leans { return 0 }
        guard let f = v.floors.last(where: { $0.y <= y + 1e-3 }) else { return 0 }
        let a = z(f.y), b = z(f.y + f.h)
        return y >= f.y + f.h ? b : mix(a, b, (y - f.y) / f.h)
    }
    func P(_ s: Float, _ y: Float, _ out: Float = 0) -> V3 { v3(run.at(s, off(y) + out), y) }
    /// a straight line that hides nothing the front does not hide, for the search of what is out of sight
    var chord: (V2, V2) {
        let a = run.p[0], b = run.p.last!
        if dist(a, b) < 0.05 { return (a, b) }
        let o = -perp(norm(b - a))
        var back: Float = 0
        for q in run.p { back = min(back, simd_dot(q - a, o)) }
        return (a + o * back, b + o * back)
    }
    /// ball round everything it draws
    var ball: (V3, Float) {
        var lo = run.p[0], hi = lo
        for q in run.p {
            lo = simd_min(lo, q)
            hi = simd_max(hi, q)
        }
        let y0 = low - 0.4, y1 = v.eaves + max(steep > 0 ? 3 : 0.4, plan.observed?.caps.map { $0.width * 1.2 }.max() ?? 0),
            c = v3((lo + hi) / 2, (y0 + y1) / 2)
        return (c, simd_distance(c, v3(lo, y0)) + 1.2)
    }

    /// what every window above the ground floor looks like
    struct Pane {
        var s: Float, f: Int, w: Float, y: Float, tall: Float, shut: Int, rail: Bool, blooms: Bool, perch = false, index = 0
    }  // shut: 0 no shutters, 1 open, 2 one leaf half closed, 3 both closed; perch: a small balcony before it
    func panes() -> [Pane] {
        var a: [Pane] = []
        let blinds = look.blinds && plan.blinds
        for (f, q) in v.floors.enumerated() {
            let row = plan.observed?.row(f + 1)
            let axes = row?.axes?.centres(W) ?? plan.axes
            for (k, x) in axes.enumerated() {
                let index = axes.count - k
                if plan.observed?.bay(at: W - x, row: f + 1) != nil { continue }
                var d = RNG(seed &+ UInt64(f * 40 + k) &* 977 &+ 5)
                let r = d.f()
                let p = row?.balcony.map { $0 == .single && row!.selected(index) } ?? (row?.axes == nil && perched(f, k))
                let w = row?.width(index, plan.wide) ?? plan.wide
                let door = row?.spans.contains(where: { $0.contains(W - x) }) == true
                let open = row?.shutters ?? blinds
                let shut = open ? (row?.shutters == true ? 1 : (r < 0.80 ? 1 : (r < 0.88 ? 2 : (r < 0.975 && !p ? 3 : 0)))) : 0
                a.append(
                    Pane(
                        s: x, f: f, w: w, y: q.y + (row?.sill ?? (p || door ? 0.10 : q.sill)),
                        tall: row?.height ?? (p ? min(q.h - 0.50, q.tall + q.sill - 0.10, 2.45) : q.tall),
                        shut: shut,
                        rail: row?.balcony == nil && !q.bal && !p && (q.sill < 0.98 || look.rail == 3) && look.family != .civic,
                        blooms: row?.balcony == nil && look.family != .civic && !p && d.chance(0.05), perch: p, index: index))
            }
        }
        return a
    }
    /// has this window a balcony of its own? On the first floor, or on the second where shops stand below
    func perched(_ f: Int, _ k: Int) -> Bool {
        let n = plan.axes.count, x = plan.axes[k], up = plan.items.contains { $0.kind == .shop } ? 1 : 0
        if look.perch == 0 || n == 0 || f < up || f >= v.floors.count || v.floors[f].bal || v.floors[f].h < 2.6 || x < 1.05 || W - x < 1.05
        {
            return false
        }
        if look.perch == 2 { return f == up && zip(plan.axes, plan.axes.dropFirst()).allSatisfy { $1 - $0 > 2.05 } }
        return k == n / 2 && (f == up || (look.perch == 3 && (f - up) % 2 == 0))
    }
    /// where the top storey begins that has a tone of its own
    private var attic: Float { look.attic && v.floors.count > 2 ? v.floors.last!.y : 1e9 }
    /// colour of the wall at a height
    private func paint(_ y: Float) -> V3 {
        y >= attic ? simd_min(look.tone * 0.55 + look.stone * V3(0.50, 0.49, 0.47), V3(1, 1, 1)) : look.tone
    }
    /// material and colour of the wall at a place
    func masonry(_ x: Float, _ y: Float) -> (M, V3) {
        if !v.floors.isEmpty && y >= v.y1 { return (look.wall, paint(y) * mottle(x, y)) }
        let base = plan.observed?.wall != nil ? look.tone : look.foot == .ashlar ? look.stone : look.tone * 0.94
        return (look.foot, base * mottle(x, y))
    }
    /// how far the edge of the roof stands out over the wall
    var brim: Float {
        let f = look.family
        if plan.observed?.dormer != nil { return 0.22 }
        if f == .old || f == .plain { return [f == .old ? 0.20 : 0.29, 0.40, 0.44, 0.25][look.eave] }
        return [Float(0.10), 0.20, 0.29, 0.44, 0.05, 0.44][f.rawValue]
    }

    /// dormers: where, how far behind the wall, and at what height they stand
    private var dormers: [(s: Float, back: Float, y: Float)] {
        let shape = plan.observed?.dormer
        if let b = plan.observed, let a = b.dormerAxes {
            return a.centres(W).map { ($0, steep == 1 ? 0.04 : 0.8, v.eaves + (steep == 1 ? 0.30 : 0.72)) }
        }
        if shape == FrontSurvey.Dormer.none || steep == 0 || W < 2.6 || plan.axes.isEmpty { return [] }
        var d = RNG(seed &+ 311)
        let civic = look.family == .civic, mid = gable,
            every = shape != nil || steep == 1 ? 1 : civic ? 2 : (plan.axes.count > 2 || d.chance(0.35) ? 2 : 1),
            from = every == 2 ? d.i(2) : 0
        if shape == nil && steep == 2 && !civic && d.chance(0.25) { return [] }
        var out: [(s: Float, back: Float, y: Float)] = [], last: Float = -9
        for (k, x) in plan.axes.enumerated()
        where (k + from) % every == 0 && !(mid.map { abs(x - $0.s) < $0.half + 1.4 } ?? false) && x > 0.85 && W - x > 0.85
            && x - last > 1.75 && loft[k] - v.eaves > (steep == 1 ? 2.0 : 1.2)
        {
            if let b = plan.observed, b.caps.contains(where: { abs(W - x - $0.x) < $0.width / 2 + 1 }) { continue }
            last = x
            out.append(steep == 1 ? (x, shape == nil ? 0.30 : 0.04, v.eaves + 0.30) : (x, 0.80, v.eaves + 0.72))
        }
        return out
    }
    /// dormers of public buildings are this much larger
    static let tall: Float = 1.32
    /// how much a part `tall` metres high is stretched to fit under the first floor
    private func fit(_ i: FrontPlan.Item, _ tall: Float, _ lo: Float, _ hi: Float) -> Float {
        clampf((v.y1 - i.foot - 0.07) / tall, lo, hi)
    }
    func leaf(_ i: FrontPlan.Item) -> Float { fit(i, look.door == 1 ? 3.20 : 2.92, 0.74, 1.12) }
    func gate(_ i: FrontPlan.Item) -> Float {
        i.w < 1.95 ? fit(i, 2.92, 0.74, 1.2) : fit(i, look.gate == 2 ? 3.6 : 3.84, 0.70, 1.12)
    }
    func shop(_ i: FrontPlan.Item) -> Float { fit(i, Town.HouseKit.shopTall, 0.70, 1.14) }
    /// opening in the wall behind something on the ground floor: from, to, bottom, top
    func hole(_ i: FrontPlan.Item) -> (Float, Float, Float, Float) {
        let a = i.s - i.w / 2, b = i.s + i.w / 2
        if let h = i.entry?.height { return (a, b, -99, i.foot + h) }
        switch i.kind {
        case .shop: return (a, b, -99, i.foot + Town.HouseKit.shopTall * shop(i))
        case .gate: return (a, b, -99, i.foot + (i.w < 1.95 ? 2.72 : (look.gate == 1 ? 3.15 : 3.31)) * gate(i))
        case .door: return (a, b, -99, i.foot + 2.72 * leaf(i))
        case .window:
            let k = low(i)
            return (a, b, i.foot + k.0, i.foot + k.0 + k.1)
        }
    }
    /// window on the ground floor: sill over the pavement, height
    private func low(_ i: FrontPlan.Item) -> (Float, Float) {
        let room = v.y1 - i.foot
        let r = plan.observed?.rows[0]
        if look.family == .civic { return (r?.sill ?? 1.3, r?.height ?? clampf(room - 1.9, 0.9, 2.4)) }
        let h = clampf(room - 1.75, 0.85, look.family == .old || look.family == .low ? 1.55 : 1.9)
        return (r?.sill ?? clampf(room - 0.45 - h, 0.7, 1.25), r?.height ?? h)
    }
    private func timber(_ i: FrontPlan.Item) -> V3 {
        if let shop = i.shop { return shop.colour / Self.albedo(.wood) }
        var d = RNG(seed &+ UInt64(i.s * 100) &+ 71)
        return Trade.of(i.trade).timber(&d)
    }

    // MARK: far
    /// from which part of a drawn sheet a single window comes: width and height of the opening as parts of a bay, sill in metres, height of a storey
    private static let crop: [(M, Float, Float, Float, Float)] = [
        (.facadeH, 0.422, 0.673, 0.46, 3.15), (.facadeF, 0.385, 0.603, 0.68, 2.95), (.facadeM, 0.371, 0.549, 0.80, 2.95)
    ]
    /// a picture on the wall, bent where the wall bends. uv: left, right, top, bottom
    func pic(
        _ m: Mesh, _ s: Float, _ w: Float, _ y0: Float, _ y1: Float, _ z: Float, _ mat: M, _ c: V3, _ uv: (Float, Float, Float, Float)
    ) {
        let a0 = max(s - w / 2, 0), b0 = min(s + w / 2, W)
        if b0 - a0 < 0.02 || y1 - y0 < 0.02 { return }
        var x = a0
        for q in run.s.dropFirst() where q > a0 + 0.02 {
            let e = q > b0 - 0.02 ? b0 : q
            if e <= x { break }
            func u(_ s: Float) -> Float { mix(uv.0, uv.1, (b0 - s) / (b0 - a0)) }
            m.quad(
                P(e, y0, z), P(x, y0, z), P(x, y1, z), P(e, y1, z), mat, c,
                uv: (V2(u(e), uv.3), V2(u(x), uv.3), V2(u(x), uv.2), V2(u(e), uv.2)), n: v3(-perp(run.dir(run.piece((x + e) / 2))), 0))
            x = e
            if e >= b0 { break }
        }
    }
    /// the drawn version, into one mesh of its own
    func drawn(_ m: Mesh) {
        let wind = m.wind
        if plan.observed != nil { m.wind = -1 }
        defer { m.wind = wind }
        var painted = Parts(painted: true)
        let tone = look.tone, base = plan.observed?.wall != nil ? tone : look.foot == .ashlar ? look.stone : tone * 0.94,
            open: [Float] = [0, 1, 0, 1],
            full = (open[0], open[1], open[2], open[3])
        // the wall, floor by floor where it leans
        let
            ys: [Float] =
                [low - 0.6, v.y1] + (leans ? v.floors.dropFirst().map(\.y) : (attic < v.eaves ? [attic] : []))
                + (v.eaves > v.y1 + 0.01 ? [v.eaves] : []),
            worn = plan.observed?.colour == nil ? 1 - 0.13 * look.wear : 1
        let levels = terrace.map { (ys + [$0 - 0.025, $0]).sorted() } ?? ys
        for k in 0..<(run.p.count - 1) {
            let o = v3(-perp(run.dir(k)), 0), A = run.s[k], B = run.s[k + 1]
            for (j, y) in levels.dropLast().enumerated() {
                let e = levels[j + 1]
                m.quad(P(B, y), P(A, y), P(A, e), P(B, e), j == 0 ? look.foot : look.wall, (j == 0 ? base : paint(y + 0.05)) * worn, n: o)
            }
        }
        if terrace != nil { returns(m, tone) }
        // windows with their shutters
        let q = TownFront.crop[look.st]
        func one(_ i: Float, _ j: Float) -> (Float, Float, Float, Float) {
            let b = (j + 1 - q.3 / q.4) / 4
            return ((i + 0.5 - q.1 / 2) / 4, (i + 0.5 + q.1 / 2) / 4, b - q.2 / 4, b)
        }
        for (n, w) in panes().enumerated() {
            let c = one(Float((n &* 7 &+ Int(seed >> 6 & 15)) % 4), Float((n / 3 &+ Int(seed >> 9 & 7)) % 4))
            // the first sheet has dressed stone round its windows: that is cut out with them. On the others it lies behind, unless shutters cover it
            let row = plan.observed?.row(w.f + 1)
            if let row, row.detailed {
                observedWindow(m, nil, &painted, row, w.f + 1, w.index, w.s, w.w, w.y, w.tall, w.perch, w.rail)
                continue
            }
            if let row, special(row, w.w) {
                light(m, nil, row, w.s, w.w, w.y, w.tall)
            } else if look.st == 0 {
                pic(
                    m, w.s, w.w * 1.31, w.y - w.tall * 0.064, w.y + w.tall * 1.093, 0.012, q.0, V3(1, 1, 1),
                    (c.0 - 0.0166, c.1 + 0.0166, c.2 - 0.0156, c.3 + 0.0107))
            } else {
                pic(m, w.s, w.w, w.y, w.y + w.tall, 0.012, q.0, V3(1, 1, 1), c)
                if look.frame > 0 && w.shut == 0 {
                    pic(m, w.s, w.w + 0.30, w.y - 0.10, w.y + w.tall + 0.17, 0.004, .plain, look.trim, full)
                }
            }
            if w.shut == 3 {
                pic(m, w.s, w.w, w.y, w.y + w.tall, 0.018, .wood, (row?.paint ?? look.blind) * 0.72, full)
            } else if w.shut > 0 {
                pic(m, w.s, w.w * 2, w.y, w.y + w.tall, 0.006, .wood, (row?.paint ?? look.blind) * 0.80, full)
            }
            if w.perch {
                pic(m, w.s, 1.86, w.y - 0.10, w.y + 0.85, 0.50, .iron, V3(0.11, 0.11, 0.11), full)
                pic(m, w.s, 1.86, w.y - 0.26, w.y - 0.08, 0.52, .plain, look.trim * 0.9, full)
            }
        }
        if look.quoin > 0 && !v.floors.isEmpty && W > 4 {
            for x in [Float(0.17), W - 0.17] { pic(m, x, 0.34, v.y1, v.top, 0.012, .plain, look.trim, full) }
        }
        if look.bands == 2 {
            for f in v.floors.dropFirst() where !f.bal { sweep(m, f.y, [V2(0.05, -0.08), V2(0.05, 0.08)], .plain, look.trim, ends: false) }
        }
        // ground floor
        for i in plan.items {
            let h = hole(i), s = i.s, w = i.w
            if let d = i.entry {
                portal(m, nil, &painted, i, d)
                portalTrim(m, &painted, i, d)
                continue
            }
            if i.kind == .window, let r = plan.observed?.rows[0] {
                if r.detailed {
                    observedWindow(m, nil, &painted, r, 0, groundIndex(i), s, w, h.2, h.3 - h.2, false, false)
                    continue
                }
                if let paint = r.paint { pic(m, s, w * 2, h.2, h.3, 0.014, .wood, paint, full) }
                light(m, nil, r, s, w, h.2, h.3 - h.2)
                continue
            }
            switch i.kind {
            case .shop:
                if let shop = i.shop {
                    paintedShop(m, i, shop)
                } else {
                    pic(m, s, w, i.foot, h.3, 0.02, .shop, timber(i), (0.012, 0.488, 0, 1))
                }
            case .gate:
                pic(m, s, w + 0.4, i.foot, h.3 + 0.22, 0.02, .plain, look.stone * 0.95, full)
                pic(m, s, w, i.foot, h.3, 0.03, .wood, look.paint * 0.8, (0, w, 0, h.3 - i.foot))
            case .door:
                let t = i.foot + (h.3 - i.foot) * 0.78
                pic(m, s, w, i.foot, t, 0.03, .wood, look.paint * 0.8, (0, w, 0, 2))
                pic(m, s, w, t, h.3, 0.03, .glassWin, V3(0.05, 0.05, 0.05), full)
            case .window: pic(m, s, w, h.2, h.3, 0.012, q.0, V3(1, 1, 1), one(Float(Int(seed >> 6) & 3), Float(Int(i.s * 3) & 3)))
            }
        }
        // balconies and mouldings as plain bands
        for (j, f) in v.floors.enumerated() where f.bal && !customRail(j) {
            for k in 0..<(run.p.count - 1) {
                let a = run.s[k], b = run.s[k + 1], o = v3(-perp(run.dir(k)), 0)
                m.quad(P(b, f.y, 0.66), P(a, f.y, 0.66), P(a, f.y + 0.95, 0.66), P(b, f.y + 0.95, 0.66), .iron, V3(0.11, 0.11, 0.11), n: o)
                m.quad(P(b, f.y), P(a, f.y), P(a, f.y, 0.66), P(b, f.y, 0.66), .plain, look.stone * 0.7, n: V3(0, -1, 0))
            }
        }
        if !v.floors.isEmpty && plan.observed?.courses != 0 {
            sweep(
                m, v.y1, look.family == .old ? [V2(0.03, -0.05), V2(0.03, 0.05)] : [V2(0, -0.18), V2(0.17, 0), V2(0, 0.08)], .plain,
                look.stone, ends: false)
        }
        let k = v.eaves - v.top
        if k > 0.02 && plan.observed?.crown != false {
            sweep(
                m, v.top, [V2(0, -0.04), V2(brim, k * 0.7), V2(brim, k + 0.04), V2(-0.3, k + 0.05)], .plain,
                look.eave == 1 ? look.trim * 0.6 : look.trim, ends: false)
        }
        let grow: Float = look.family == .civic || plan.observed?.dormer != nil ? TownFront.tall : 1
        grandFar(m)
        measuredTrim(m, nil)
        accents(m, nil, &painted)
        for q in dormers {
            let p = run.at(q.s, -q.back), d = run.dir(run.piece(q.s)) * (plan.observed?.dormerWidth.map { $0 / 1.2 } ?? grow),
                o = -perp(run.dir(run.piece(q.s))), u = p + d * 0.6,
                w = p - d * 0.6, y0 = q.y - 0.3, y1 = q.y + 1.65 * grow, bk = -o * 2.4, z = o * 0.02
            m.quad(v3(u, y0), v3(w, y0), v3(w, y1), v3(u, y1), .plain, look.stone, n: v3(o, 0))
            m.quad(
                v3(p + d * 0.42 + z, y0 + 0.5), v3(p - d * 0.42 + z, y0 + 0.5), v3(p - d * 0.42 + z, y1 - 0.2),
                v3(p + d * 0.42 + z, y1 - 0.2), .glassWin, V3(0.05, 0.05, 0.055), n: v3(o, 0))
            m.quad(v3(u, y1), v3(w, y1), v3(w + bk, y1 + 0.1), v3(u + bk, y1 + 0.1), .zinc, V3(0.8, 0.8, 0.8), n: V3(0, 1, 0))
            if let shape = plan.observed?.dormer, shape == .gable || shape == .round {
                let count = shape == .gable ? 2 : 8
                func top(_ j: Int) -> V3 {
                    let x = Float(j) * 2 / Float(count) - 1
                    return v3(p + d * x * 0.64, y1 + (1 - x * x) * 0.40)
                }
                for j in 0..<count { m.triangle(v3(p, y1 - 0.01), top(j), top(j + 1), .plain, look.trim) }
            }
            for (e, n) in [(u, d), (w, -d)] {
                m.quad(v3(e, y0), v3(e, y1), v3(e + bk, y1), v3(e + bk, y0), .zinc, V3(0.62, 0.62, 0.63), n: v3(n, 0))
            }
        }
    }

    /// the front as light and mirrors know it: plain walls with a picture of windows, shops in their colour
    func mirrored(_ m: Mesh) {
        if plan.observed != nil {
            plan.distant(m, v, look, low - 0.6)
            for i in plan.items where i.kind == .shop && i.shop == nil {
                pic(m, i.s, i.w, i.foot, hole(i).3, 0.02, .shop, timber(i), (0.012, 0.488, 0, 1))
            }
            return
        }
        let base = look.foot == .ashlar ? look.stone : look.tone * 0.94,
            n = Float(max(v.floors.count, 1)) / 4,
            up = v.eaves > v.y1 + 0.5 && !v.floors.isEmpty
        for k in 0..<(run.p.count - 1) {
            let o = -perp(run.dir(k)), a = run.p[k], b = run.p[k + 1]
            m.wall(a, b, low - 0.6, low - 0.6, v.y1, v.y1, out: o, look.foot, base)
            if up {
                m.wall(
                    a, b, v.y1, v.y1, v.eaves, v.eaves, out: o, [M.facadeH, .facadeF, .facadeM][look.st], look.tone * City.farTone[look.st],
                    u0: run.s[k] / 11, u1: run.s[k + 1] / 11, v0: n, v1: 0)
            }
        }
        for i in plan.items where i.kind == .shop && i.shop == nil {
            pic(m, i.s, i.w, i.foot, hole(i).3, 0.02, .shop, timber(i), (0.012, 0.488, 0, 1))
        }
    }

    // MARK: near
    /// a wall between two heights of the front with openings in it. Corners are shared, so that no light falls through between the pieces: every upright line keeps the heights that matter beside it, and the wall between two lines is one strip. ends: heights kept only at the two ends of a side
    func lattice(
        _ m: Mesh, _ holes: [(Float, Float, Float, Float)], _ rows: [Float], ends: [Float] = [], _ mat: M,
        splash: Bool = false, dirt: ((Float, Float) -> Float)? = nil, _ col: (Float, Float) -> V3
    ) {
        var sharp: [Float] = [0]
        for k in 1..<max(run.p.count - 1, 1) where run.bend(k) > 14 { sharp.append(run.s[k]) }
        sharp.append(W)
        func tidy(_ a: [Float], _ lo: Float, _ hi: Float) -> [Float] {
            var o: [Float] = [lo]
            for x in a.sorted() where x > lo + 1e-3 && x < hi - 1e-3 && x > o.last! + 1e-3 { o.append(x) }
            o.append(hi)
            return o
        }
        let sparse = dirt == nil || plan.observed?.hasNewWindows == true
        /// no step longer than this, so that dirt and clouds can follow
        func cut(_ a: [Float], _ st: Float) -> [Float] {
            if sparse { return a }
            var o = [a[0]]
            for i in 1..<a.count {
                let s = a[i - 1], d = a[i] - s, n = max(1, Int((d / st).rounded(.up)))
                for k in 1...n { o.append(k == n ? a[i] : s + d * Float(k) / Float(n)) }
            }
            return o
        }
        let y0 = rows.min()!, y1 = rows.max()!
        for g in 0..<(sharp.count - 1) {
            let a = sharp[g], b = sharp[g + 1]
            if b - a < 1e-3 { continue }
            let xs = cut(
                tidy(
                    run.s
                        + holes.flatMap {
                            sparse ? [$0.0, $0.1] : [$0.0 - 0.36, $0.0, $0.1, $0.1 + 0.36]
                        }, a, b), 1.45)
            var line: [[(Float, UInt32)]] = []
            line.reserveCapacity(xs.count)
            for (i, x) in xs.enumerated() {
                let n: V2
                if x > a + 1e-3, x < b - 1e-3, let k = run.s.firstIndex(where: { abs($0 - x) < 1e-3 }) {
                    n = norm(run.mitre(k))
                } else {
                    n = -perp(run.dir(run.piece(clampf(x, a + 2e-3, b - 2e-3))))
                }
                var ys = rows
                if let step = terrace, step > y0, step <= y1 { ys += [step - 0.025, step] }
                let wash = splash ? pavement(x) + 0.25 : -Float.infinity
                if splash { ys.append(wash) }
                if i == 0 || i == xs.count - 1 { ys += ends }
                for h in holes where h.0 < x + 2e-3 && h.1 > x - 2e-3 {
                    ys.append(h.2)
                    ys.append(h.3)
                }
                line.append(
                    cut(tidy(ys, y0, y1), 1.25).map { y in
                        m.dirt = dirt?(x, y) ?? 0
                        let c = col(x, y)
                        return (y, m.add(P(x, y), v3(n, 0), V2(x, -y), y < wash - 0.001 ? splashed(c) : c))
                    })
            }
            m.dirt = 0
            for i in 0..<(xs.count - 1) {
                let x = (xs[i] + xs[i + 1]) / 2
                var from = y0
                func strip(_ p: Float, _ q: Float) {
                    if q - p < 2e-3 { return }
                    let l = line[i].filter { $0.0 > p - 2e-3 && $0.0 < q + 2e-3 },
                        r = line[i + 1].filter { $0.0 > p - 2e-3 && $0.0 < q + 2e-3 }
                    var j = 0, k = 0
                    while j < l.count - 1 || k < r.count - 1 {
                        if k >= r.count - 1 || (j < l.count - 1 && l[j + 1].0 <= r[k + 1].0) {
                            m.tri(r[k].1, l[j].1, l[j + 1].1, mat)
                            j += 1
                        } else {
                            m.tri(r[k].1, l[j].1, r[k + 1].1, mat)
                            k += 1
                        }
                    }
                }
                for h in holes.filter({ x > $0.0 && x < $0.1 }).sorted(by: { $0.2 < $1.2 }) {
                    strip(from, min(h.2, y1))
                    from = max(from, h.3)
                }
                strip(from, y1)
            }
        }
    }
    /// a moulding along the whole front, round its corners: points are (outward, height)
    private func sweep(_ m: Mesh, _ y: Float, _ pr: [V2], _ mat: M, _ c: V3, ends: Bool = true) {
        let z0 = off(y)
        for k in 0..<(run.p.count - 1) {
            let a = run.p[k], b = run.p[k + 1], ma = run.mitre(k), mb = run.mitre(k + 1), o = -perp(run.dir(k))
            for i in 0..<(pr.count - 1) {
                let p = pr[i], q = pr[i + 1], h = simd_distance(p, q)
                if h < 1e-4 { continue }
                let n = simd_normalize(V3(o.x * (q.y - p.y), p.x - q.x, o.y * (q.y - p.y)))
                m.quad(
                    v3(b + mb * (z0 + p.x), y + p.y), v3(a + ma * (z0 + p.x), y + p.y), v3(a + ma * (z0 + q.x), y + q.y),
                    v3(b + mb * (z0 + q.x), y + q.y), mat, c,
                    uv: (V2(run.s[k + 1], h), V2(run.s[k], h), V2(run.s[k], 0), V2(run.s[k + 1], 0)), n: n)
            }
        }
        if !ends { return }
        let mid = pr.reduce(0) { $0 + $1.y } / Float(pr.count)
        for (e, open) in [(0, run.from == nil), (run.p.count - 1, run.to == nil)] where open {
            let p = run.p[e], mi = run.mitre(e), d = e == 0 ? -run.dir(0) : run.dir(run.p.count - 2)
            for i in 0..<(pr.count - 1) {
                let A = v3(p + mi * (z0 - 0.05), y + mid), B = v3(p + mi * (z0 + pr[i].x), y + pr[i].y),
                    C = v3(p + mi * (z0 + pr[i + 1].x), y + pr[i + 1].y)
                if simd_dot(simd_cross(B - A, C - A), v3(d, 0)) > 0 { m.triangle(A, B, C, mat, c) } else { m.triangle(A, C, B, mat, c) }
            }
        }
    }
    /// puts a part into the front. x, w: middle and width of its place, across which it lies straight; y: height; sc: its stretching
    func put(
        _ s: inout Parts, _ model: Int, _ x: Float, _ w: Float, _ y: Float, _ sc: V3, _ tint: V3, _ seed: Float, out: Float = 0,
        dx: Float = 0, height: Float = 0.5
    ) {
        let a = run.at(clampf(x - w / 2, 0, W)), b = run.at(clampf(x + w / 2, 0, W)), wide = dist(a, b) > 0.05,
            r = wide ? norm(a - b) : -run.dir(run.piece(x)), o = V2(-r.y, r.x), mid = wide ? (a + b) / 2 : a, z0 = off(y),
            lean = terrace == nil ? (off(y + height) - z0) / height : 0
        s.m[model, default: []].append(
            SInst.axes(
                V3(r.x, 0, r.y) * sc.x, V3(o.x * lean, 1, o.y * lean) * sc.y, V3(o.x, 0, o.y) * sc.z, v3(mid + o * (z0 + out) + r * dx, y),
                tint: tint, seed: seed))
    }

    /// how much of its light a wall keeps at a place: old plaster is cloudy
    func mottle(_ x: Float, _ y: Float) -> Float {
        let a: Float = look.family == .old || look.family == .low ? 0.10 : (look.family == .modern ? 0.02 : 0.045)
        func h(_ i: Float, _ j: Float) -> Float {
            let q = sin(i * 12.9898 + j * 78.233 + Float(seed >> 6 & 255)) * 43758.547
            return q - q.rounded(.down)
        }
        let u = x / 2.6, w = y / 2.1, i = u.rounded(.down), j = w.rounded(.down), p = smooth(0, 1, u - i), q = smooth(0, 1, w - j)
        return min(1, 1.01 - a + a * 2 * (mix(mix(h(i, j), h(i + 1, j), p), mix(h(i, j + 1), h(i + 1, j + 1), p), q) - 0.5))
    }
    /// white turned towards a colour by u
    func film(_ c: V3, _ u: Float) -> V3 { V3(1, 1, 1) + (c - V3(1, 1, 1)) * u }
    /// a soft stain on the wall: darkest in the middle of its upper edge (or of itself, when `round`), gone at its sides and below. It lies 3 mm before the wall
    private func stain(
        _ m: Mesh, _ a: Float, _ b: Float, _ y0: Float, _ y1: Float, _ k: V3, _ base: V3, _ mat: M, round: Bool = false, at: Float = 0.5
    ) {
        let a = max(a, 0.01), b = min(b, W - 0.01)
        if b - a < 0.05 || y1 - y0 < 0.05 { return }
        let c = mix(a, b, at), n = v3(-perp(run.dir(run.piece(c))), 0)
        if run.piece(a) != run.piece(b) { return }
        func corner(_ x: Float, _ y: Float, _ k: V3) -> UInt32 {
            let q: V3 = base * k
            return m.add(P(x, y, 0.003), n, V2(x, -y), q * mottle(x, y))
        }
        let w = V3(1, 1, 1)
        if round {
            let y = mix(y0, y1, 0.45), o = corner(c, y, k), e = [corner(a, y, w), corner(c, y0, w), corner(b, y, w), corner(c, y1, w)]
            for i in 0..<4 { m.tri(o, e[(i + 1) % 4], e[i], mat) }
            return
        }
        let p = [a, c, b].map { corner($0, y0, w) }, q = [corner(a, y1, w), corner(c, y1, k), corner(b, y1, w)]
        m.tri(p[1], p[0], q[0], mat)
        m.tri(p[1], q[0], q[1], mat)
        m.tri(p[1], q[1], q[2], mat)
        m.tri(p[1], q[2], p[2], mat)
    }
    /// where rain, soot and splashes leave their marks (0...1): under sills and at their ends, under cornice, courses and balconies, low down, at the edges of the house. The same sum as in the hand-made street
    private func grime(_ ps: [Pane], _ x: Float, _ y: Float, _ foot: Float) -> Float {
        let cloud: Float = (mottle(x * 0.8, y * 0.5) - 0.9) * 5
        var d: Float = 0.03 + 0.10 * cloud
        d += 0.26 * smooth(1.1, 0.0, y - foot)
        d += 0.24 * smooth(v.top - 1.1, v.top, y)
        for w in ps where y < w.y + 0.02 && y > w.y - 1.7 {
            let h: Float = w.w / 2, t: Float = x - w.s
            if abs(t) > h + 0.36 { continue }
            let near: Float = min(abs(t + h + 0.08), abs(t - h - 0.08)), e: Float = max(0, 1 - near / 0.30),
                fall: Float = 1 - (w.y - y) / 1.7
            d += (0.06 + 0.66 * e) * fall * (w.perch ? 1.4 : 1)
        }
        for f in v.floors {
            let deep: Float = f.bal ? 1.5 : 0.6, much: Float = f.bal ? 0.34 : 0.09, u: Float = (f.y - y) / deep
            if u > 0 && u < 1 { d += much * (1 - u) }
        }
        d += 0.32 * smooth(0.40, 0.0, min(x, W - x))
        d *= 0.18 + 0.92 * look.wear
        return d < 0.08 ? 0 : min(d, 0.74)
    }
    /// places that were mended with other plaster
    private func age(_ m: Mesh, _ ps: [Pane], _ tone: V3) {
        var d = RNG(seed &+ 1201)
        let worn = 0.3 + 0.7 * look.wear
        // Repairs are guesswork: none on a front that was measured.
        if (look.family != .old && look.family != .plain) || plan.observed != nil { return }
        for _ in 0..<Int((d.r(0, 3.2) * worn * W / 7).rounded()) {
            let f = d.pick(v.floors), s = d.r(0.3, W - 0.3), hx = d.r(0.18, 0.62), hy = d.r(0.15, 0.55),
                y = d.r(f.y + hy + 0.1, max(f.y + f.h - hy - 0.1, f.y + hy + 0.11))
            if s - hx < 0.05 || s + hx > W - 0.05 || run.piece(s - hx) != run.piece(s + hx)
                || ps.contains(where: {
                    abs($0.s - s) < $0.w / 2 + hx + ($0.shut > 0 ? 0.62 : 0.18) && $0.y - 0.12 < y + hy && $0.y + $0.tall + 0.2 > y - hy
                })
            {
                continue
            }
            let hue: V3 = d.pick([V3(1, 1, 1), V3(1, 0.985, 0.95), V3(0.96, 0.98, 1)]), lit: Float = d.r(0.88, 1.09),
                c: V3 = simd_min(paint(y) * hue * lit, V3(1, 1, 1)), n = v3(-perp(run.dir(run.piece(s))), 0), k = 7
            var id: [UInt32] = [m.add(P(s, y, 0.004), n, V2(s, -y), c)]
            for i in 0..<k {
                let p = Self.patchPoint(i, k, &d)
                let a = s + p.x * hx * p.z, b = y + p.y * hy * p.z
                id.append(m.add(P(a, b, 0.004), n, V2(a, -b), c))
            }
            for i in 0..<k { m.tri(id[0], id[1 + (i + 1) % k], id[1 + i], look.wall) }
        }
    }

    /// the built version: the wall with its mouldings into `m`, everything else as repeated parts
    func built(_ K: Kit, _ m: Mesh, _ edge: Mesh, _ s: inout Parts, details: Bool = true) {
        let wind = m.wind, detailWind = edge.wind
        if plan.observed != nil {
            m.wind = -1
            edge.wind = -1
        }
        defer {
            m.wind = wind
            edge.wind = detailWind
        }
        let tone = look.tone, stone = look.stone, base = plan.observed?.wall != nil ? tone : look.foot == .ashlar ? stone : tone * 0.94,
            ps = panes(), white = V3(1, 1, 1)
        var d = RNG(seed &+ 17)
        m.tint = 0
        m.ao = 1
        // walls: splashed and worn near the ground, darker under the cornice
        let footing = plan.feet.max() ?? low
        lattice(
            m, plan.items.map(hole),
            [low - 0.6, footing + 0.14, footing + 0.55, plan.observed != nil && v.floors.isEmpty ? v.eaves : v.y1], look.foot,
            splash: details && !grand && (look.foot == .ashlar || look.family == .modern),
            dirt: { x, y in grime(ps, x, y, footing) }
        ) { x, y in (y < footing + 0.3 ? base * V3(0.66, 0.65, 0.63) : base) * mottle(x, y) }
        if !v.floors.isEmpty {
            let cut = attic, y0 = v.floors[0].y
            for (a, b) in cut < v.eaves ? [(y0, cut), (cut, v.eaves)] : [(y0, v.eaves)] {
                let c = paint(a), q = ps.filter { $0.y + $0.tall > a && $0.y < b }
                lattice(
                    m, q.map { ($0.s - $0.w / 2, $0.s + $0.w / 2, $0.y, $0.y + $0.tall) }, [a, b] + (b == v.eaves ? [v.top - 0.35] : []),
                    ends: v.floors.dropFirst().map(\.y).filter { $0 > a && $0 < b }, look.wall, dirt: { x, y in grime(ps, x, y, footing) }
                ) { x, y in (y > v.top - 0.2 ? c * 0.80 : c) * mottle(x, y) }
            }
            age(m, ps, tone)
        }
        returns(m, tone)
        // windows
        let modern = look.family == .modern,
            trim = look.frame == 0 ? tone : (look.frame == 1 ? simd_min(tone * 1.10, white) : simd_min(look.trim * 1.05, white))
        for w in ps {
            var e = RNG(seed &+ UInt64(w.f * 40 + Int(w.s * 10)) &* 131 &+ 9)
            let sd = e.f()
            let row = plan.observed?.row(w.f + 1)
            if let row, row.detailed {
                observedWindow(m, edge, &s, row, w.f + 1, w.index, w.s, w.w, w.y, w.tall, w.perch, w.rail)
                continue
            }
            if let row, special(row, w.w) {
                light(m, edge, row, w.s, w.w, w.y, w.tall)
                if w.perch { put(&s, H.perch[0], w.s, 1, w.y - 0.08, white, look.trim, sd) }
                if w.shut > 0 {
                    let (k, sy) = Town.HouseKit.fit(w.tall)
                    put(&s, H.shut[k], w.s, w.w, w.y, V3(w.w / 1.08, sy, 1), row.paint ?? look.blind, 0)
                }
                continue
            }
            if modern && row?.panes == nil && row?.shutters == nil && !w.perch {
                let k = w.tall > 1.85 ? 1 : 0
                put(&s, H.broad[k], w.s, w.w, w.y, V3(w.w / 1.8, w.tall / [1.5, 2.15][k], 1), look.casing, sd)
                continue
            }
            let (k, sy) = Town.HouseKit.fit(w.tall), sc = V3(w.w / Town.HouseKit.wide, sy, 1),
                top = w.f == v.floors.count - 1 && v.floors.count > 2,
                fr = look.frame == 3 && (top || (look.family != .civic && w.f > 1)) ? 4 : look.frame
            if w.perch { put(&s, H.perch[Int(seed >> 11 & 1)], w.s, 1.0, w.y - 0.08, white, look.trim, sd) }
            if w.shut == 3 {
                _ = e.f()
                put(&s, H.frame[fr][k], w.s, w.w, w.y, sc, trim, 0)
                put(&s, H.closed[k], w.s, w.w, w.y, sc, row?.paint ?? look.blind, 0)
                continue
            }
            put(
                &s, H.sash[row?.panes.map { $0 ? 1 : 2 } ?? (look.sash == 1 && e.chance(0.3) ? 0 : look.sash)][k], w.s, w.w, w.y, sc,
                look.casing, sd)
            put(&s, H.frame[fr][k], w.s, w.w, w.y, sc, trim, 0)
            if w.rail { put(&s, H.rail[look.rail], w.s, w.w, w.y, V3(sc.x, 1, 1), white, 0) }
            if w.shut > 0 { put(&s, w.shut == 2 ? H.ajar[k] : H.shut[k], w.s, w.w, w.y, sc, row?.paint ?? look.blind, 0) }
            if w.blooms && w.shut < 2 {
                let b = Int(e.f() * 4)
                put(&s, b == 0 ? K.flowers : H.bloom[b - 1], w.s, w.w, w.y + 0.02, V3(0.9, 0.9, 0.9), white, sd, out: 0.02)
            }
        }
        for (j, f) in v.floors.enumerated() where f.bal && !customRail(j) {
            let n = max(1, Int(((W - 0.5) / 2.75).rounded())), c = (W - 0.5) / Float(n)
            for k in 0..<n { put(&s, K.balcony, 0.25 + c * (Float(k) + 0.5), c, f.y + 0.02, V3(c / 2.75, 1, 1), stone * 1.05, d.f()) }
            put(&s, K.balEnd, W - 0.25, 0, f.y + 0.02, white, stone * 1.05, 0)
            put(&s, K.balEnd, 0.25, 0, f.y + 0.02, V3(-1, 1, 1), stone * 1.05, 0)
        }
        for i in plan.items {
            if let d = i.entry {
                portal(m, edge, &s, i, d)
                portalTrim(m, &s, i, d)
            } else if i.kind == .window, let r = plan.observed?.rows[0] {
                let q = hole(i)
                if r.detailed {
                    observedWindow(m, edge, &s, r, 0, groundIndex(i), i.s, i.w, q.2, q.3 - q.2, false, false)
                    continue
                }
                light(m, edge, r, i.s, i.w, q.2, q.3 - q.2)
                if let paint = r.paint {
                    let (k, sy) = Town.HouseKit.fit(q.3 - q.2)
                    put(&s, H.shut[k], i.s, i.w, q.2, V3(i.w / Town.HouseKit.wide, sy, 1), paint, 0)
                }
            } else {
                ground(i, K, &s)
            }
        }
        measuredTrim(m, edge)
        accents(m, edge, &s)
        if details {
            foot(&s)
            if plan.observed?.replacesEntries != true { streetNames(&s) }
        }
        // mouldings and gutter
        let up = v.eaves - v.top, trim2 = look.trim
        m.dirt = 0.30 * look.wear
        if plan.observed?.courses != 0 {
            switch look.family {
            case .low: sweep(m, v.eaves, [V2(0, -0.10), V2(0.05, -0.08), V2(0.07, 0.0), V2(-0.2, 0.03)], .plain, stone)
            case .old:
                sweep(
                    m, v.y1,
                    d.chance(0.5)
                        ? [V2(0, -0.05), V2(0.03, -0.045), V2(0.035, 0.045), V2(0, 0.06)]
                        : [V2(0, -0.10), V2(0.03, -0.09), V2(0.045, -0.03), V2(0.10, 0.0), V2(0.105, 0.05), V2(0, 0.09)], .plain, stone)
            case .plain:
                sweep(
                    m, v.y1, [V2(0, -0.20), V2(0.05, -0.17), V2(0.07, -0.08), V2(0.17, -0.03), V2(0.18, 0.05), V2(0, 0.10)], .plain, stone)
            case .stone, .civic:
                sweep(
                    m, v.y1, [V2(0, -0.26), V2(0.06, -0.23), V2(0.08, -0.12), V2(0.20, -0.05), V2(0.22, 0.05), V2(0, 0.12)], .plain, stone)
            case .modern: sweep(m, v.top, [V2(0, -0.02), V2(0.05, 0), V2(0.05, 0.12), V2(-0.2, 0.12)], .zinc, V3(0.6, 0.6, 0.6))
            }
        }
        // courses under the windows or at the floors, and one below a top storey of another tone
        for (k, f) in v.floors.enumerated() where k > 0 && !f.bal && !ps.contains(where: { $0.perch && $0.f == k }) {
            if look.bands == 1 && !(look.frame > 2 && look.family == .stone) {
                sweep(m, f.y + f.sill, [V2(0, -0.12), V2(0.035, -0.105), V2(0.05, -0.05), V2(0.055, -0.005), V2(0, 0.01)], .plain, trim2)
            } else if look.bands == 2 || f.y == attic {
                sweep(
                    m, f.y, [V2(0, -0.14), V2(0.035, -0.125), V2(0.035, 0.02), V2(0.085, 0.05), V2(0.09, 0.10), V2(0, 0.135)], .plain, trim2
                )
            }
        }
        if look.quoin > 0 && !v.floors.isEmpty && W > 4 { quoins(m, &s, K, footing) }
        var was = TilePiece.count ? m.idx.map(\.count) : []
        grandNear(m, edge, footing, splash: details)
        if TilePiece.count { TilePiece.tally("grand", m, &was) }
        if plan.observed?.base == nil { skirting(m, edge, footing, splash: details) }
        if TilePiece.count { TilePiece.tally("skirting", m, &was) }
        // the edge of the roof
        if plan.observed?.crown != false && (look.family == .old || look.family == .plain || look.family == .stone || look.family == .civic)
        {
            let c = up / (look.family == .old ? 0.22 : (look.family == .plain ? 0.30 : 0.42)), w = brim,
                wood = look.trim * V3(0.44, 0.40, 0.35), n = max(1, Int((W / 1.0).rounded())), g = W / Float(n),
                great = look.family == .stone || look.family == .civic
            if great || look.eave == 2 {
                sweep(
                    m, v.top,
                    [
                        V2(0, -0.30), V2(0.03, -0.28), V2(0.04, 0), V2(0.12, 0.05 * c), V2(0.16, 0.14 * c), V2(w - 0.09, 0.20 * c),
                        V2(w - 0.01, up * 0.74), V2(w, up * 0.96), V2(-0.3, up + 0.02)
                    ], .plain, great ? stone : trim2)
                if look.eave == 2 {
                    let n = max(1, Int((W / 2.75).rounded())), g = W / Float(n)
                    for k in 0..<n {
                        put(
                            &s, K.modillion, g * (Float(k) + 0.5), g, v.top + 0.19 * c, V3(g / 2.75, 0.9, w / 0.46), great ? stone : trim2,
                            0)
                    }
                }
            } else if look.eave == 1 {
                sweep(m, v.top, [V2(0, -0.10), V2(0.03, -0.09), V2(0.04, -0.02), V2(0, 0)], .plain, trim2)
                sweep(
                    m, v.top, [V2(0, up * 0.50), V2(w - 0.02, up * 0.62), V2(w, up * 0.62), V2(w, up * 0.98), V2(-0.3, up + 0.02)], .wood,
                    wood)
                for k in 0..<n { put(&s, H.rafter, g * (Float(k) + 0.5), g, v.top + up * 0.52, V3(g, 1, w / 0.40), wood * 0.9, 0) }
            } else if look.eave == 3 {
                sweep(
                    m, v.top,
                    [
                        V2(0, -0.22), V2(0.022, -0.20), V2(0.026, -0.14), V2(0.05, 0), V2(0.09, up * 0.32), V2(0.15, up * 0.55),
                        V2(w - 0.02, up * 0.66), V2(w, up * 0.70), V2(w, up * 0.96), V2(-0.3, up + 0.02)
                    ], .plain, paint(v.top))
            } else {
                sweep(
                    m, v.top,
                    [
                        V2(0, -0.10), V2(0.04, -0.08), V2(0.05, 0.0), V2(w * 0.42, up * 0.22), V2(w * 0.80, up * 0.46),
                        V2(w - 0.01, up * 0.70), V2(w, up * 0.96), V2(-0.3, up + 0.02)
                    ], .plain, trim2)
            }
        }
        m.dirt = 0
        if plan.observed?.crown != false && look.family != .modern && look.family != .civic {
            let e = brim
            sweep(
                m, v.eaves + 0.02,
                [V2(e - 0.02, -0.03), V2(e + 0.05, -0.055), V2(e + 0.105, -0.01), V2(e + 0.11, 0.045), V2(e - 0.05, 0.02)], .zinc,
                V3(0.62, 0.60, 0.57))
        }
        // rain pipe down one end of the house
        let pipes = plan.observed?.pipes ?? []
        for x in pipes.isEmpty ? [pipePosition].compactMap({ $0 }) : pipes.map({ W - $0 }) {
            let f = pipes.isEmpty ? plan.feet[x < 1 ? 0 : plan.feet.count - 1] : pavement(x)
            let lands = pipes.isEmpty || pipeLands(x)
            if lands { put(&s, H.shoe, x, 0.2, f, white, look.paint * 0.6 + V3(0.10, 0.10, 0.10), 0) }
            var y = lands ? f + 1.7 : v.y1
            for e in [v.y1] + v.floors.map({ $0.y + $0.h }) where e > y + 0.2 {
                let t = min(e, v.eaves - 0.1)
                put(&s, H.pipe, x, 0.2, y, V3(1, t - y, 1), seed >> 9 & 3 == 0 ? V3(0.82, 0.80, 0.77) : tone * 1.45, 0)
                y = t
            }
        }
        for q in dormers {
            var size = look.family == .civic || plan.observed?.dormer != nil ? white * TownFront.tall : white
            if let w = plan.observed?.dormerWidth { size.x = w / 1.24 }
            put(
                &s, H.dormer[dormerKind], q.s, 0.9, q.y,
                size, stone, d.f(),
                out: -q.back - off(q.y))
        }
    }
    /// dressed stones at both ends of the front, long and short in turn, or a flat strip; never into a window or the shutter beside it
    private func quoins(_ m: Mesh, _ s: inout Parts, _ K: Kit, _ foot: Float) {
        guard let (w, low) = quoinSize(foot) else { return }
        for (e, sg) in [(Float(0), Float(1)), (W, -1)] {
            let y0 = quoinStart(low, min(e, e + sg * w), max(e, e + sg * w)), high = v.top - 0.12 - y0
            if high < 2 { continue }
            if run.piece(e + sg * 0.01) != run.piece(e + sg * w) { continue }
            if look.quoin == 1 {
                let n = max(1, Int((high / 3.15).rounded())), h = high / Float(n)
                for k in 0..<n { put(&s, K.quoin[0], e + sg * w / 2, w, y0 + h * Float(k), V3(w / 0.68, h / 3.15, 0.8), look.trim, 0) }
            } else {
                let z: Float = 0.030, x = e + sg * w * 0.8, u = v3(run.dir(run.piece(e + sg * 0.05)), 0) * sg,
                    o = v3(-perp(run.dir(run.piece(e + sg * 0.05))), 0)
                m.quad(P(e, y0, z), P(x, y0, z), P(x, y0 + high, z), P(e, y0 + high, z), .plain, look.trim, n: o)
                m.quad(P(x, y0), P(x, y0, z), P(x, y0 + high, z), P(x, y0 + high), .plain, look.trim * 0.92, n: u)
            }
        }
    }
    /// the sides of the wall where it stands before or behind its neighbours
    private func returns(_ m: Mesh, _ tone: V3) {
        if let y = terrace {
            for i in 1..<run.p.count {
                let a = run.s[i - 1], b = run.s[i]
                m.quad(P(a, v.eaves), P(b, v.eaves), v3(run.p[i], v.eaves), v3(run.p[i - 1], v.eaves), look.wall, tone, n: V3(0, -1, 0))
            }
            for e in [0, run.p.count - 1] {
                let x = run.s[e], d = run.dir(run.piece(x)) * (e == 0 ? -1 : 1)
                m.quad(P(x, y), v3(run.p[e], y), v3(run.p[e], v.eaves), P(x, v.eaves), look.wall, tone, n: v3(d, 0))
            }
            return
        }
        if !leans { return }
        let ys = v.floors.map(\.y) + [v.eaves]
        for (e, open) in [(0, run.from == nil), (run.p.count - 1, run.to == nil)] where open {
            let p = run.p[e], d = e == 0 ? -run.dir(0) : run.dir(run.p.count - 2), mi = run.mitre(e)
            for j in 0..<(ys.count - 1) {
                let a = ys[j], b = ys[j + 1], A = v3(p + mi * off(a), a), B = v3(p + mi * off(b), b)
                m.quad(A, v3(p - mi * 0.35, a), v3(p - mi * 0.35, b), B, look.wall, tone * 0.85, n: v3(d, 0))
                m.quad(v3(p + mi * 0.03, a), A, B, v3(p + mi * 0.03, b), .plaster, V3(0.72, 0.71, 0.69), n: v3(-d, 0))
            }
        }
    }

    func ground(_ i: FrontPlan.Item, _ K: Kit, _ s: inout Parts) {
        var d = RNG(seed &+ UInt64(i.s * 100) &* 37 &+ 3)
        let white = V3(1, 1, 1)
        func lamp(_ x: Float, _ y: Float) {
            if plan.items.contains(where: { awned($0) && abs(x - $0.s) < $0.w / 2 + 0.25 }) { return }
            s.lamps.append(WallRect(x, 0.23, y - 0.30, 0.37))
            put(&s, K.lantern, x, 0.2, y, V3(0.8, 0.8, 0.8), white, d.f(), out: 0.05)
        }
        switch i.kind {
        case .window:
            let q = low(i)
            if look.family == .old || look.family == .low {
                put(
                    &s, H.barred, i.s, i.w, i.foot + q.0, V3(i.w / 1.05, q.1 / 1.55, 1), look.foot == .ashlar ? look.stone : look.tone,
                    d.f())
            } else {
                let (k, sy) = Town.HouseKit.fit(q.1), sc = V3(i.w / Town.HouseKit.wide, sy, 1)
                put(&s, H.sash[look.sash][k], i.s, i.w, i.foot + q.0, sc, look.casing, d.f())
                put(&s, H.frame[4][k], i.s, i.w, i.foot + q.0, sc, look.stone, 0)
            }
        case .door:
            let k = leaf(i)
            put(&s, H.door[look.door], i.s, i.w, i.foot, V3(i.w / 1.26, k, 1), look.paint, d.f())
            if walk > 0.8 && d.chance(0.3) { lamp(i.s + i.w / 2 + 0.30, i.foot + 2.5 * k) }
        case .gate:
            let n = i.w < 2.75 ? 0 : 1
            if i.w < 1.95 {
                put(&s, H.door[2], i.s, i.w, i.foot, V3(i.w / 1.26, gate(i), 1), look.paint, d.f())
            } else {
                put(&s, H.gate[look.gate][n], i.s, i.w, i.foot, V3(i.w / Town.HouseKit.gateWide[n], gate(i), 1), look.paint, d.f())
            }
        case .shop:
            let t = Trade.of(i.trade), k = shop(i), (n, sx) = Town.HouseKit.shopFit(i.w), tim = timber(i),
                kind = i.shop.map { $0.surround == .stone ? 2 : 0 } ?? t.kind(&d, look.family),
                side = d.i(2), sd = Trade.room(d.f(), trade: i.trade)
            put(&s, H.shop[kind * 2 + side][n], i.s, i.w, i.foot, V3(sx, k, 1), tim, sd)
            if !t.empty {
                let o = -perp(run.dir(run.piece(i.s)))
                let c = v3(run.at(i.s) + o * 0.35, i.foot + 1.7), w = i.w / 5.28
                if let l = s.glow.last, simd_dot(l.out, o) > 0.98, simd_distance(l.p, c) < 4.8 {
                    s.glow[s.glow.count - 1] = ShopGlow(p: (l.p * l.wide + c * w) / (l.wide + w), out: o, seed: l.seed, wide: l.wide + w)
                } else {
                    s.glow.append(ShopGlow(p: c, out: o, seed: sd, wide: w))
                }
            }  // small shops side by side throw one light on the street
            dress(i, t, H.panes[kind * 2 + side][n], sx, k, &s, &d)
            // the name of the trade in raised letters
            if !t.words.isEmpty {
                let name = called(i, t)
                if let w = H.known(name, t.font(name)) {
                    let room = i.w - (kind == 2 ? 0.9 : 0.6), h = min(0.255, room / w.wide), board: Float = [0.115, 0.09, 0.075][kind],
                        light = simd_dot(tim, V3(0.3, 0.6, 0.1)) > 0.22
                    if h > 0.055 {
                        put(
                            &s, w.id, i.s, i.w, i.foot + (Town.HouseKit.fascia + (kind == 1 ? 0.10 : 0)) * k - h / 2,
                            V3(h, h * min(k, 1), 1), light ? V3(0.030, 0.030, 0.032) : t.ink(&d), 0, out: board)
                    }
                }
            }
            if awned(i) {
                _ = d.f()
                let c = max(1, Int(i.w.rounded())), w = (i.w - 0.1) / Float(c), st = i.shop == nil && d.chance(0.35) ? 1 : 0,
                    col = i.shop?.awning.map { $0 / Self.albedo(.canvas) } ?? d.pick(City.awn),
                    deep: Float = walk > 3 ? 1 : 0.72
                for q in 0..<c { put(&s, H.awning[st], i.s - i.w / 2 + 0.05 + w * (Float(q) + 0.5), w, i.foot, V3(w, k, deep), col, 0) }
                // seen from the pavement the cloth hides the board above, so its skirt carries the name too
                if !t.words.isEmpty {
                    let name = called(i, t)
                    if let q = H.known(name, t.font(name)) {
                        let h = min(0.118, (i.w - 0.5) / q.wide), dark = st == 1 || simd_dot(col, V3(0.3, 0.6, 0.1)) > 0.25
                        if h > 0.05 {
                            put(
                                &s, q.id, i.s, i.w, i.foot + (2.20 - 0.082) * k - h / 2, V3(h, h, 0.12),
                                dark ? V3(0.05, 0.05, 0.055) : V3(0.74, 0.70, 0.60), 0, out: 1.157 * deep)
                        }
                    }
                }
            }
            if t.lamps && d.chance(0.6) { for e in [Float(-1), 1] { lamp(i.s + e * (i.w / 2 - 0.1), i.foot + 2.55 * k) } }
        }
    }
    /// the name over a shop: one of those of its trade, the next one if it is too long for the board, and the shortest where all are
    private func called(_ i: FrontPlan.Item, _ t: Trade) -> String {
        let k = Int(seed >> 8) + (plan.items.firstIndex { $0.s == i.s } ?? 0), n = t.words.count,
            own = (0..<n).map { t.words[(k + $0) % n] }
        func wide(_ w: String) -> Float { H.known(w, t.font(w))?.wide ?? 99 }
        return own.first { (i.w - 0.9) / wide($0) > 0.12 } ?? own.min { wide($0) < wide($1) }!
    }
    /// has this shop an awning?
    func awned(_ i: FrontPlan.Item) -> Bool {
        if let shop = i.shop { return shop.awning != nil }
        if i.kind != .shop || walk <= 1.3 || i.w <= 1.9 { return false }
        let t = Trade.of(i.trade)
        var d = RNG(seed &+ UInt64(i.s * 100) &* 53 &+ 29)
        return !t.empty && d.chance(t.awning)
    }
    /// what hangs on the panes of a shop, by its trade
    private func dress(
        _ i: FrontPlan.Item, _ t: Trade, _ ps: [Town.HouseKit.Pane], _ sx: Float, _ k: Float, _ s: inout Parts, _ d: inout RNG
    ) {
        let white = V3(1, 1, 1)
        guard let big = ps.max(by: { $0.b - $0.a < $1.b - $1.a }) else { return }
        func hang(_ part: Int, _ x: Float, _ w: Float, _ y: Float, _ h: Float, _ z: Float, _ c: V3) {
            put(&s, part, i.s, i.w, i.foot + y * k, V3(w * sx, h * k, 1), c, d.f(), out: z, dx: x * sx)
        }
        if t.empty {
            let shut = i.trade == 1 && d.chance(0.5),
                c =
                    shut
                    ? d.pick([V3(0.30, 0.31, 0.31), V3(0.20, 0.22, 0.21), V3(0.42, 0.41, 0.38)])
                    : d.pick([V3(0.24, 0.165, 0.095), V3(0.33, 0.31, 0.28), V3(0.40, 0.40, 0.39)])
            if shut || (i.trade < 3 && d.chance(0.8)) {
                for p in ps {
                    hang(
                        shut ? H.roller : H.paper, (p.a + p.b) / 2, p.b - p.a, p.y0, shut ? 2.72 - p.y0 : p.y1 - p.y0,
                        p.z + (shut ? 0.045 : 0), c)
                }
            }
            return
        }
        let eats = (50...55).contains(i.trade)
        if eats {
            if d.chance(0.45) {
                let c = d.pick([V3(0.66, 0.65, 0.61), V3(0.66, 0.65, 0.61), V3(0.17, 0.028, 0.026), V3(0.60, 0.53, 0.40)]),
                    h = d.r(0.55, 0.78)
                for p in ps where p.b - p.a > 0.4 { hang(H.curtain, (p.a + p.b) / 2, p.b - p.a, p.y0, h, p.z, c) }
            }
            hang(
                H.card, big.a + 0.26, 0.31, 1.52, 0.44, big.z + 0.035,
                d.pick([V3(0.02, 0.02, 0.02), V3(0.16, 0.08, 0.03), V3(0.03, 0.06, 0.04)]))
            // In front of a pane, never of the door: whoever steps into its recess has to come out again.
            let wide = ps.filter { ($0.b - $0.a) * sx > 0.75 }
            if walk > 1.6 && d.chance(0.35), let p = d.chance(0.5) ? wide.last : wide.first {
                put(&s, H.easel, i.s, 0.4, i.foot, white, white, 0, out: d.r(0.55, 0.75), dx: (p.a + p.b) / 2 * sx)
            }
        } else if i.trade == 67 || i.trade == 65 {
            for p in ps {
                let n = max(1, Int(((p.b - p.a) * sx / 1.05).rounded(.down)))
                for q in 0..<n { hang(H.sheets, p.a + (p.b - p.a) * (Float(q) + 0.5) / Float(n), 0.95, 0.72, 1, p.z, white) }
            }
        } else if d.chance(0.4) {
            hang(H.card, big.a + 0.22, 0.16, 1.55, 0.21, big.z, white * 0.6)
        }
        // the trade once more, small, on the glass
        if !t.words.isEmpty && d.chance(eats ? 0.35 : 0.3) {
            let name = t.words[0]
            if let w = H.known(name, t.font(name)) {
                let h = min(0.105, (big.b - big.a) * sx * 0.62 / w.wide)
                if h > 0.05 {
                    put(
                        &s, w.id, i.s, i.w, i.foot + (eats ? 1.40 : 1.28) * k, V3(h, h, 0.2),
                        d.chance(0.6) ? V3(0.70, 0.70, 0.68) : V3(0.50, 0.36, 0.14), 0, out: big.z + 0.002, dx: (big.a + big.b) / 2 * sx)
                }
            }
        }
    }
}

extension Mesh {
    /// the ball round everything in it
    var ball: (V3, Float) {
        var lo = V3(1e9, 1e9, 1e9), hi = -lo
        for q in v {
            let p = V3(q.px, q.py, q.pz)
            lo = simd_min(lo, p)
            hi = simd_max(hi, p)
        }
        return ((lo + hi) * 0.5, simd_distance(lo, hi) * 0.5)
    }
    /// many meshes in one store, each drawn by its own range and none of them known to ray tracing
    /// lean: the same ranges once more without slivers, for `Bld.lean`
    static func only(_ list: [Mesh], _ ranges: inout [Range<Int>], lean: inout [Range<Int>]) -> Geo? {
        var out: [PV] = [], all: [UInt32] = []
        for m in list {
            let base = UInt32(out.count), a = all.count
            var mat = [UInt8](repeating: UInt8(M.plain.rawValue), count: m.v.count)
            for t in M.allCases {
                for i in m.idx[t.rawValue] {
                    mat[Int(i)] = UInt8(t.rawValue)
                    all.append(i + base)
                }
            }
            for i in m.v.indices { out.append(Geo.pack(m.v[i], Int(mat[i]))) }
            ranges.append(a..<all.count)
        }
        let places = list.flatMap { $0.v.map { V3($0.px, $0.py, $0.pz) } }
        for r in ranges {
            let first = all.count
            for i in stride(from: r.lowerBound, to: r.upperBound, by: 3) {
                let a = places[Int(all[i])], b = places[Int(all[i + 1])], c = places[Int(all[i + 2])]
                let longest = max(simd_distance(a, b), simd_distance(b, c), simd_distance(c, a))
                if simd_length(simd_cross(b - a, c - a)) >= longest * Bld.sliver { all += [all[i], all[i + 1], all[i + 2]] }
            }
            lean.append(first..<all.count)
        }
        return out.isEmpty ? nil : Geo(out, [], [], all, [], lent: true)
    }
}

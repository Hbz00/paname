import simd
import Foundation

extension FrontPlan {
    func dressed(_ original: HouseLook) -> HouseLook {
        guard let b = observed else { return original }
        var a = original
        if let wall = b.wall {
            a.wall = wall.material
            a.foot = a.wall
        }
        if b.hasNewWindows {
            a.lean = 0
            a.belly = 0
        }
        if let corners = b.corners { a.quoin = corners ? 1 : 0 }
        // Both the geometry and the painted wall multiply this tint by the texture.
        var target = b.colour
        if target == nil && (b.wall == .brick || b.wall == .pale) {
            target = b.wall == .brick ? V3(0.39, 0.18, 0.12) : V3(0.62, 0.51, 0.34)
        }
        if let target {
            a.tone = TownFront.tint(target, a.wall)
            a.attic = false
            // Brick houses have sills and frames of stone, in the colour of their bands.
            let stone = b.wall == .brick ? b.bands.lazy.compactMap(\.colour).first ?? V3(0.62, 0.55, 0.44) : target
            a.trim = TownFront.tint(stone, .plain)
            a.stone = b.stone.map { TownFront.tint($0, .plain) } ?? a.trim
        }
        if let bands = b.courses { a.bands = bands }
        if b.crown == false { a.eave = 0 }
        if b.crown == true { a.eave = 2 }
        return a
    }
}

extension TownFront {
    /// Deep dark openings for wide classroom lights and curtain walls. The reveal
    /// fills the cut in the lattice. Fine ironwork shares the existing 64 m mesh.
    func light(_ m: Mesh, _ edge: Mesh?, _ r: FrontSurvey.Row, _ x: Float, _ w: Float, _ y: Float, _ h: Float) {
        let far = edge == nil, z: Float = far ? 0.025 : (plan.observed?.wall == .brick ? -0.38 : -0.17)
        let iron = Town.HouseKit.iron, half = w / 2, top = y + h
        let head = r.head ?? .straight
        let rise: Float = head == .straight ? 0 : min(h * 0.42, half * (head == .round ? 1 : 0.28))
        let glass: V3 = plan.observed?.wall == .curtain ? V3(0.095, 0.16, 0.20) : V3(0.047, 0.068, 0.074)
        let casing = plan.observed?.wall == .brick ? V3(0.55, 0.53, 0.42) : (look.family == .modern ? iron : look.casing)
        pic(m, x, w, y, top, z, .glassWin, far && r.bars == true ? iron : glass, (0, 1, 0, 1))
        if !far {
            for sign: Float in [-1, 1] {
                let t = x + sign * half
                m.quad(P(t, y), P(t, y, z), P(t, top, z), P(t, top), .plain, look.trim * 0.72, n: v3(-sign * run.dir(run.piece(t)), 0))
            }
            for t in [y, top] {
                m.quad(
                    P(x - half, t), P(x + half, t), P(x + half, t, z), P(x - half, t, z), .plain, look.trim, n: V3(0, t == y ? 1 : -1, 0))
            }
            let columns = max(r.panes == true ? 4 : 2, Int((w / 0.85).rounded()))
            for i in 0...columns {
                let u = Float(i) / Float(columns) * 2 - 1
                let dy = rise * (1 - sqrt(max(0, 1 - u * u)))
                pic(m, x + (half - 0.025) * u, 0.048, y, top - dy, z + 0.025, .iron, casing, (0, 1, 0, 1))
            }
            let count = r.panes == true ? max(3, Int(h / 0.47)) : 1
            for i in 0...count {
                let t = y + 0.03 + (h - rise - 0.06) * Float(i) / Float(count)
                pic(m, x, w, t - 0.026, t + 0.026, z + 0.03, .iron, casing, (0, 1, 0, 1))
            }
            slab(m, x - half - 0.04, x + half + 0.04, y - 0.075, y, 0.065, look.trim)
        }
        if rise > 0 { arch(m, x, half, top, rise, far: far, carved: false) }
        if r.bars == true {
            let n = max(4, Int(w / 0.155))
            if let edge {
                for i in 1..<n {
                    let t = x - half + w * Float(i) / Float(n)
                    edge.beam(P(t, y, -0.04), P(t, top - rise, -0.04), 0.025, .iron, iron)
                }
                for t in [y + 0.17, y + h * 0.61, top - rise - 0.12] {
                    m.beam(P(x - half, t, -0.045), P(x + half, t, -0.045), 0.036, .iron, iron)
                }
            }

        }
    }

    /// Fill the spandrels above an ellipse and trace the intrados with cut stone.
    func arch(
        _ m: Mesh, _ x: Float, _ half: Float, _ top: Float, _ rise: Float, far: Bool, carved: Bool, projection: Float = 0,
        lining: Bool = true, stone: V3? = nil
    ) {
        let stone = stone ?? look.stone
        let n = far ? 4 : 14, t: Float = carved ? 0.27 : 0.085
        func at(_ k: Int, _ d: Float, _ z: Float) -> V3 {
            let a = Float(k) * Float.pi / Float(n)
            return P(x + cos(a) * (half + d), top - rise + sin(a) * (rise + d), z + projection)
        }
        for k in 0..<n {
            let a = at(k, 0, 0.042), b = at(k + 1, 0, 0.042)
            let o = v3(-perp(run.dir(run.piece(x))), 0)
            if projection > 0 {
                m.quad(a, b, V3(b.x, top, b.z), V3(a.x, top, a.z), .plain, stone, n: o)
            } else {
                // The corners above the arch are part of the wall: its stone runs on through them.
                func corner(_ s: Float, _ y: Float) -> UInt32 {
                    let w = masonry(s, y)
                    return m.add(P(s, y, far ? 0.042 : 0), o, V2(s, -y), w.1)
                }
                func s(_ k: Int) -> Float { x + cos(Float(k) * .pi / Float(n)) * half }
                func y(_ k: Int) -> Float { top - rise + sin(Float(k) * .pi / Float(n)) * rise }
                let mat = masonry(x, (top + a.y) / 2).0, p = corner(s(k), y(k)), q = corner(s(k + 1), y(k + 1)), r = corner(s(k + 1), top),
                    t = corner(s(k), top)
                m.tri(p, q, r, mat)
                m.tri(p, r, t, mat)
            }
            let z: Float = carved ? 0.19 : 0.065
            m.quad(at(k, 0, z), at(k + 1, 0, z), at(k + 1, t, z), at(k, t, z), .plain, stone * (k % 2 == 0 ? 1 : 0.94), n: o)
            if !far {
                if lining { m.quad(at(k, 0, z), at(k, 0, -0.14), at(k + 1, 0, -0.14), at(k + 1, 0, z), .plain, stone * 0.7) }
                m.quad(at(k, t, z), at(k + 1, t, z), at(k + 1, t, 0), at(k, t, 0), .plain, stone)
            }
        }
    }

}
extension TownFront {
    var dormerKind: Int {
        guard let d = plan.observed?.dormer else { return Int(seed >> 7) % 3 }
        return d == .gable ? 0 : d == .square ? 1 : 2
    }
    func special(_ row: FrontSurvey.Row, _ width: Float) -> Bool {
        row.bars == true || (row.head != nil && row.head != .straight) || width > 2.3 || plan.observed?.wall == .brick
            || plan.observed?.wall == .curtain || plan.observed?.wall == .concrete
    }
    func measuredTrim(_ m: Mesh, _ edge: Mesh?) {
        guard let b = plan.observed else { return }
        if let base = b.base, base > 0 {
            let top = v.foot + base
            // Between openings the plinth is uninterrupted. Split only the column
            // under each opening, even on a hill where every sill has a different height.
            let bottom = low - 0.5
            func panel(_ a: Float, _ c: Float, _ y: Float, _ t: Float) {
                pic(m, (a + c) / 2, c - a, y, t, 0.008, .plain, b.stone.map { TownFront.tint($0, .plain) } ?? look.stone, (0, 1, 0, 1))
            }
            var end: Float = 0
            if edge != nil {
                for item in plan.items {
                    let (a, c, y, t) = hole(item)
                    if y >= top { continue }
                    panel(end, a, bottom, top)
                    if y > bottom { panel(a, c, bottom, y) }
                    if t < top { panel(a, c, t, top) }
                    end = c
                }
            }
            panel(end, W, bottom, top)
        }
        if b.vents {
            // Lights of the cellar: low and small, in a flat stone frame, closed with bars or, in every third house, with a slotted plate.
            let plate = Int(W * 100) % 3 == 0, stone = b.stone.map { TownFront.tint($0, .plain) } ?? look.stone
            for i in plan.items where i.kind == .window {
                let half = min(i.w * 0.8, 0.96) / 2, y = i.foot + 0.30, t = min(y + 0.50, hole(i).2 - 0.30)
                if t - y < 0.2 { continue }
                pic(m, i.s, half * 2, y, t, 0.012, .iron, V3(0.012, 0.014, 0.014), (0, 1, 0, 1))
                guard let edge else { continue }
                let l = i.s - half, r = i.s + half
                for (a, c, low, high) in [
                    (l - 0.1, r + 0.1, t, t + 0.11), (l - 0.1, l, y, t), (r, r + 0.1, y, t), (l - 0.13, r + 0.13, y - 0.08, y)
                ] {
                    slab(edge, a, c, low, high, 0.045, stone * 1.06)
                }
                if plate {
                    let n = max(3, Int((t - y) / 0.075)), step = (t - y) / Float(n)
                    for k in 0..<n {
                        slab(edge, l, r, y + step * Float(k), y + step * (Float(k) + 0.62), 0.026, V3(0.10, 0.105, 0.10), .iron)
                    }
                } else {
                    let n = max(4, Int(half * 2 / 0.125))
                    for k in 1..<n {
                        let x = l + half * 2 * Float(k) / Float(n)
                        slab(edge, x - 0.009, x + 0.009, y, t, 0.034, V3(0.035, 0.037, 0.036), .iron)
                    }
                    slab(edge, l, r, (y + t) / 2 - 0.012, (y + t) / 2 + 0.012, 0.030, V3(0.035, 0.037, 0.036), .iron)
                }
            }
        }
        if b.wall == .brick && !b.hasNewWindows {
            func lintel(_ x: Float, _ width: Float, _ y: Float) {
                // Adjacent lintels meet across the narrow mullion of a pair.
                if edge == nil {
                    pic(m, x, width + 0.42, y, y + 0.38, 0.04, .plain, look.stone, (0, 1, 0, 1))
                } else {
                    slab(m, x - width / 2 - 0.21, x + width / 2 + 0.21, y, y + 0.38, 0.09, look.stone)
                }
            }
            for i in plan.items where i.kind == .window { lintel(i.s, i.w, hole(i).3) }
            for k in v.floors.indices {
                let f = v.floors[k], row = b.row(k + 1)
                let axes = row.axes?.centres(W) ?? plan.axes
                let width = row.width ?? plan.wide
                let y = f.y + f.sill + f.tall
                for x in axes {
                    lintel(x, width, y)
                    guard let edge, f.sill > 0.7 else { continue }
                    for i in -1...1 {
                        let u = x + Float(i) * width / 3
                        let t = f.y + f.sill - 0.58
                        slab(edge, u - width * 0.14, u + width * 0.14, t, t + 0.40, 0.08, look.tone * 1.17, .brick)
                        slab(edge, u - width * 0.11, u + width * 0.11, t + 0.06, t + 0.34, 0.09, look.tone * 0.76, .brick)
                    }
                }
            }
        }
        if b.wall == .concrete && b.courses == 2 {
            for f in v.floors { slab(m, 0, W, f.y - 0.13, f.y + 0.09, 0.26, look.trim) }
        }
    }
}
extension TownFront {
    /// How high the roof is over every axis of windows, a step behind the wall: all that dormers need to know, so that no front keeps the roof of its house
    static func loft(_ plan: FrontPlan, _ steep: Int, _ b: PlotHouse, _ L: (MM) -> V2) -> [Float] {
        steep == 0 ? [] : plan.axes.map { roofHeight(plan.run.at($0, steep == 1 ? -1.2 : -2.2), b, L) }
    }
    static func roofHeight(_ p: V2, _ b: PlotHouse, _ L: (MM) -> V2) -> Float {
        var y = Float(b.eaves) / 100
        for q in b.roof {
            let a = L(q.a), e = L(q.b), c = L(q.c), z = cross2(e - a, c - a)
            if abs(z) < 1e-5 { continue }
            let u = cross2(e - a, p - a) / z, w = cross2(p - a, c - a) / z
            if u >= -1e-3 && w >= -1e-3 && u + w <= 1.002 {
                y = Float(q.ya + (q.yb - q.ya) * Double(w) + (q.yc - q.ya) * Double(u)) / 100
            }
        }
        return y
    }
    static func slope(_ h: PlanHouse, _ b: PlotHouse, _ v: HouseLevels) -> Int {
        b.note != nil
            ? 0
            : (h.roof == 1
                ? 1
                : (h.roof == 2 && b.top - b.eaves > 190 && (v.family == .old || v.family == .plain || v.family == .civic)
                    ? 2 : 0))
    }
}

extension FrontPlan {
    /// Keep the masonry and the rhythm of the openings in reflections and beyond the streamed fronts.
    func distant(_ m: Mesh, _ v: HouseLevels, _ look: HouseLook, _ bottom: Float) {
        guard let b = observed else { return }
        let saved = m.wind
        m.wind = -1
        defer { m.wind = saved }
        let w = run.W
        func sheet(_ x: Float, _ width: Float, _ y: Float, _ top: Float, _ z: Float, _ mat: M, _ c: V3) {
            for k in run.pieces.indices {
                let a = max(x - width / 2, run.s[k]), e = min(x + width / 2, run.s[k + 1])
                if e - a > 0.001 { m.wall(run.at(a, z), run.at(e, z), y, y, top, top, out: -perp(run.dir(k)), mat, c) }
            }
        }
        sheet(w / 2, w, bottom, v.eaves, 0, look.wall, look.tone)
        if let base = b.base, base > 0 {
            sheet(w / 2, w, bottom, v.foot + base, 0.009, .plain, b.stone.map { TownFront.tint($0, .plain) } ?? look.stone)
        }
        for p in b.panels {
            let mat = p.wall.material
            sheet(w - (p.a + p.b) / 2, p.b - p.a, v.foot + p.bottom, v.foot + p.top, 0.011, mat, TownFront.tint(p.colour, mat))
        }
        for c in b.bands {
            sheet(
                w / 2, w, v.foot + c.y, v.foot + c.y + c.height, 0.12, .plain, c.colour.map { TownFront.tint($0, .plain) } ?? look.trim)
        }
        let glass = V3(0.062, 0.083, 0.097)
        for (k, f) in v.floors.enumerated() {
            let row = b.row(k + 1), xs = row.axes?.centres(w) ?? axes
            for (j, x) in xs.enumerated() where row.window != .blind && row.blind?.contains(xs.count - j) != true {
                sheet(x, row.width(xs.count - j, wide), f.y + f.sill, f.y + f.sill + f.tall, 0.028, .glassWin, glass)
            }
            if f.bal {
                for span in row.runs(w) {
                    let left = span.lowerBound, right = span.upperBound
                    sheet(w - (left + right) / 2, right - left, f.y - 0.18, f.y + 0.14, 0.58, .plain, look.trim * 0.64)
                }
            }
        }
        for i in items {
            if let shop = i.shop {
                let top = min(v.y1 - 0.07, i.foot + 3.705)
                sheet(i.s, i.w, i.foot - 0.32, top, 0.045, .flat, shop.colour)
                sheet(i.s, i.w - 0.4, i.foot + 0.4, top - 0.65, 0.052, .glassWin, glass)
                if let a = shop.awning { sheet(i.s, i.w, top - 1.22, top - 0.65, 0.48, .flat, a) }
            } else if i.entry != nil || i.kind == .window {
                let y = i.foot + (i.kind == .window ? b.rows[0]?.sill ?? 0.8 : 0)
                let top = min(v.y1, y + (i.entry?.height ?? b.rows[0]?.height ?? 2.8))
                sheet(i.s, i.w, y, top, 0.045, .flat, i.entry?.colour ?? glass)
            }
        }
    }
}

extension FrontSurvey.Wall {
    var material: M {
        switch self {
        case .ashlar: return .ashlar
        case .plaster: return .plaster
        case .brick: return .brick
        case .pale: return M.count > M.paleBrick.rawValue ? .paleBrick : .brick
        case .concrete: return .plain
        case .curtain: return .glassWin
        }
    }
}

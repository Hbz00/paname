import Foundation
import simd

// Entrances of measured houses: the leaves, what is above them, and the stone round them.
extension FrontPart {
    /// Every leaf comes narrow and wide, so that its frame keeps its proportions when it is fitted.
    static func wingSize(_ style: Int, _ wide: Bool) -> V2 { style > 4 ? V2(1.2, 0.5) : wide ? V2(1.3, 2.9) : V2(0.72, 2.45) }

    /// style 0: solid panels, 1: an iron grille above a panel, 2: panels with a round light, 3: glass behind scrolls, 4: plain glass;
    /// above the crossbar 5: a light with iron rings, 6: panels
    func wing(_ m: Mesh, _ style: Int, _ wide: Bool, _ level: Int) {
        let size = Self.wingSize(style, wide), w = size.x / 2, h = size.y, c = Self.white, close = level == 0, far = level >= 2
        let proud: Float = 0.036, dark = V3(0.030, 0.034, 0.036), gold = V3(0.42, 0.30, 0.13)
        m.tint = 1
        /// a piece of the frame
        func rail(_ a: Float, _ b: Float, _ y: Float, _ t: Float) {
            if close { m.bx(a, b, y, t, 0, proud, .wood, c) } else { m.face(a, b, y, t, proud, .wood, c) }
        }
        /// a raised field between the rails
        func field(_ a: Float, _ b: Float, _ y: Float, _ t: Float) {
            m.ao = far ? 1 : 0.72
            m.face(a, b, y, t, 0.002, .wood, c * (far ? 0.72 : 0.88))
            m.ao = 1
            if far || b - a < 0.16 || t - y < 0.16 { return }
            let i: Float = 0.035, s: Float = 0.040, z: Float = 0.026
            let o = [V3(a + i, y + i, 0.002), V3(b - i, y + i, 0.002), V3(b - i, t - i, 0.002), V3(a + i, t - i, 0.002)]
            let q = [V3(a + i + s, y + i + s, z), V3(b - i - s, y + i + s, z), V3(b - i - s, t - i - s, z), V3(a + i + s, t - i - s, z)]
            m.face(q[0].x, q[1].x, q[0].y, q[2].y, z, .wood, c)
            if close { for k in 0..<4 { m.quad(o[k], o[(k + 1) % 4], q[(k + 1) % 4], q[k], .wood, c) } }
        }
        func iron(_ body: () -> Void) {
            m.tint = 0
            body()
            m.tint = 1
        }
        func glass(_ a: Float, _ b: Float, _ y: Float, _ t: Float) { iron { m.face(a, b, y, t, 0.004, .glassWin, dark) } }
        func ring(_ x: Float, _ y: Float, _ r: Float, _ from: Float = 0, _ to: Float = 2 * .pi) {
            iron { m.band(V2(x, y), r - 0.008, r + 0.008, from, to, 0.022, close ? 14 : 7, .iron, Self.iron, depth: close ? 0.012 : 0) }
        }
        func bar(_ a: V2, _ b: V2, _ t: Float = 0.014) { iron { m.beam(V3(a.x, a.y, 0.022), V3(b.x, b.y, 0.022), t, .iron, Self.iron) } }
        /// upright bars held by two belts of rings
        func grille(_ a: Float, _ b: Float, _ y: Float, _ t: Float) {
            glass(a, b, y, t)
            if far { return }
            let n = max(3, Int(((b - a) / 0.095).rounded())), s = (b - a) / Float(n), belt = min(s * 1.15, (t - y) * 0.2)
            for k in 1..<n { bar(V2(a + s * Float(k), y), V2(a + s * Float(k), t)) }
            for q in [y + belt, t - belt] { bar(V2(a, q), V2(b, q)) }
            if close {
                for k in 0..<n {
                    let x = a + s * (Float(k) + 0.5)
                    for q in [y + belt / 2, t - belt / 2, (y + t) / 2] { ring(x, q, s * 0.40) }
                }
            }
        }
        /// two tall lyres of wrought iron
        func scrolls(_ a: Float, _ b: Float, _ y: Float, _ t: Float) {
            glass(a, b, y, t)
            if far { return }
            let x = (a + b) / 2, r = (b - a) * 0.24
            bar(V2(x, y), V2(x, t), 0.018)
            for s: Float in [-1, 1] {
                bar(V2(x + s * r * 1.92, y), V2(x + s * r * 1.92, t))
                var q = y + r
                while q + r < t {
                    ring(x + s * r * 0.96, q, r * 0.92, s > 0 ? -.pi / 2 : .pi / 2, s > 0 ? .pi : 2 * .pi)
                    if close { ring(x + s * r * 0.96, q + r * 0.12, r * 0.46, 0, 1.6 * .pi) }
                    q += r * 2
                }
            }
        }
        let side: Float = wide ? 0.115 : 0.085, foot: Float = 0.17
        if style > 4 {
            rail(-w, -w + 0.05, 0, h)
            rail(w - 0.05, w, 0, h)
            rail(-w + 0.05, w - 0.05, 0, 0.045)
            rail(-w + 0.05, w - 0.05, h - 0.05, h)
            if style == 5 {
                grille(-w + 0.05, w - 0.05, 0.045, h - 0.05)
            } else {
                rail(-0.04, 0.04, 0.045, h - 0.05)
                field(-w + 0.05, -0.04, 0.045, h - 0.05)
                field(0.04, w - 0.05, 0.045, h - 0.05)
            }
            return
        }
        if style == 4 {
            glass(-w, w, 0, h)
            for x in [-w, w - 0.05] { rail(x, x + 0.05, 0, h) }
            for y in [0, h - 0.06] { rail(-w + 0.05, w - 0.05, y, y + 0.06) }
            if !far { iron { m.beam(V3(w - 0.12, 0.75, 0.075), V3(w - 0.12, 1.55, 0.075), 0.028, .iron, V3(repeating: 0.5)) } }
            return
        }
        let a = -w + side, b = w - side, low = h * (style == 3 ? 0.20 : 0.31), lock: Float = 0.13
        rail(-w, a, 0, h)
        rail(b, w, 0, h)
        rail(a, b, 0, foot)
        rail(a, b, low, low + lock)
        rail(a, b, h - 0.12, h)
        field(a, b, foot, low)
        switch style {
        case 1: grille(a, b, low + lock, h - 0.12)
        case 3: scrolls(a, b, low + lock, h - 0.12)
        case 2:
            let q = h - 0.12 - (b - a)
            rail(a, b, q - 0.10, q)
            field(a, b, low + lock, q - 0.10)
            m.face(a, b, q, h - 0.12, 0.002, .wood, c * 0.88)
            let r = (b - a) * 0.38, y = q + (b - a) / 2
            iron {
                m.band(V2(0, y), 0, r, 0, 2 * .pi, 0.010, far ? 8 : 18, .glassWin, dark, depth: 0)
            }
            if !far {
                m.band(V2(0, y), r, r + 0.045, 0, 2 * .pi, proud, close ? 22 : 12, .wood, c, depth: close ? 0.03 : 0)
                for k in 0..<4 {
                    let t = Float(k) * .pi / 4, d = V2(cos(t), sin(t)) * r
                    bar(V2(0, y) - d, V2(0, y) + d)
                }
            }
        default:
            let q = low + lock + (h - 0.12 - low - lock) * 0.24
            rail(a, b, q, q + 0.09)
            field(a, b, low + lock, q)
            field(a, b, q + 0.09, h - 0.12)
        }
        if wide && style == 1 && !far { iron { m.bx(-w + 0.01, w - 0.01, 0.01, 0.15, proud, proud + 0.004, .gold, gold * 0.7) } }
    }

    func knob(_ m: Mesh) {
        let gold = V3(0.42, 0.30, 0.13)
        m.tint = 0
        m.bx(-0.024, 0.024, -0.09, 0.09, 0.03, 0.044, .gold, gold)
        m.pill(V3(0, 0, 0.085), V3(repeating: 0.032), .gold, gold, n: 2, seg: 8)
        m.beam(V3(0, 0, 0.04), V3(0, 0, 0.08), 0.018, .gold, gold)
        m.tint = 1
    }
}

extension TownFront {
    /// A piece of timber or stone in front of the plane z0, with its four edges.
    func board(_ m: Mesh, _ a: Float, _ b: Float, _ y: Float, _ t: Float, _ z0: Float, _ z1: Float, _ mat: M, _ c: V3) {
        pic(m, (a + b) / 2, b - a, y, t, z1, mat, c, (0, b - a, 0, t - y))
        for (s, sign) in [(a, Float(-1)), (b, 1)] {
            m.quad(P(s, y, z0), P(s, y, z1), P(s, t, z1), P(s, t, z0), mat, c * 0.92, n: v3(sign * run.dir(run.piece(s)), 0))
        }
        m.quad(P(a, t, z0), P(b, t, z0), P(b, t, z1), P(a, t, z1), mat, c, n: V3(0, 1, 0))
        m.quad(P(a, y, z0), P(b, y, z0), P(b, y, z1), P(a, y, z1), mat, c * 0.8, n: V3(0, -1, 0))
    }

    /// How high the arch over an entrance rises, 0 under a straight lintel.
    private func arched(_ i: FrontPlan.Item, _ d: FrontSurvey.Door) -> Float {
        min((hole(i).3 - i.foot) * 0.55, d.head == .round ? i.w / 2 : (d.head == .low ? i.w / 2 * 0.33 : 0))
    }

    func portal(_ m: Mesh, _ edge: Mesh?, _ s: inout Parts, _ i: FrontPlan.Item, _ d: FrontSurvey.Door) {
        let rise = arched(i, d)
        if d.barred { barred(m, edge, i, d, rise) } else { leaves(m, edge, &s, i, d, rise) }
        surround(m, edge, &s, i, d, rise)
    }

    /// The leaves stand back in the wall between timber posts. A crossbar carries a light where there is height for one.
    private func leaves(_ m: Mesh, _ edge: Mesh?, _ parts: inout Parts, _ i: FrontPlan.Item, _ d: FrontSurvey.Door, _ rise: Float) {
        let x = i.s, half = i.w / 2, y = i.foot, top = hole(i).3, stone = look.stone
        let colour = d.colour ?? V3(0.05, 0.06, 0.06), light = max((colour.x + colour.y + colour.z) / 3, 0.004)
        // Doors were photographed in the shade of their doorway. Dark paint is lighter than it looks there.
        let lift = light < 0.15 ? 0.85 + 0.022 / light : 1,
            paint = d.colour.map { TownFront.tint(TownFront.calm($0 * lift), .wood) } ?? look.paint
        let new = plan.observed?.wall == .concrete || plan.observed?.wall == .curtain
        let hash = Int(seed >> 13 & 1023) &+ Int(x * 7), grey = colour.max() < 0.09 && colour.max() - colour.min() < 0.02
        let style: Int
        if !d.gate && !d.carved && (new || (grey && look.family == .modern)) {
            style = 4
        } else if d.gate {
            style = (d.carved ? [0, 1, 2, 0] : [0, 0, 1, 0])[hash & 3]
        } else {
            style = (d.carved ? grey ? [3, 1, 3, 1] : [1, 2, 0, 1] : grey ? [1, 0, 1, 3] : [0, 1, 0, 2])[hash & 3]
        }
        guard let edge else {
            pic(m, x, i.w, min(y - 0.25, low - 0.6), top, 0.03, .wood, paint * 0.86, (0, i.w, 0, top - y))
            if style == 1 || style == 3 || style == 4 {
                pic(m, x, i.w * 0.76, y + (top - y) * 0.42, top - max(rise, 0.3), 0.034, .glassWin, V3(0.035, 0.04, 0.042), (0, 1, 0, 1))
            }
            return
        }
        if plan.broken(x, i.w) {
            // Leaves that follow a bend of the wall.
            intrados(m, x, half, y - 0.4, top, rise, 0.09, stone)
            pic(m, x, i.w, y - 0.4, top + 0.3, -0.08, .wood, paint, (0, i.w, 0, top - y))
            for (a, b) in [(y + 0.18, y + 0.92), (y + 1.06, top - rise - 0.75), (top - rise - 0.62, top - rise - 0.10)] where b - a > 0.2 {
                for side: Float in [-1, 1] {
                    pic(m, x + side * half * 0.5, half - 0.16, a, b, -0.065, .wood, paint * 0.82, (0, 1, 0, 1))
                    pic(m, x + side * half * 0.5, half - 0.30, a + 0.07, b - 0.07, -0.05, .wood, paint, (0, 1, 0, 1))
                }
            }
            return
        }
        let back: Float = d.gate ? -0.32 : -0.22, post: Float = 0.055, tall = top - rise - y
        intrados(m, x, half, y - 0.4, top, rise, -back, stone)
        board(m, x - half, x + half, y - 0.4, y + 0.025, back - 0.1, -0.01, .plain, stone * 0.7)
        if i.w > 5 {
            // A garage: one sheet of ribbed steel.
            pic(m, x, i.w, y, top, back, .wood, paint, (0, i.w, 0, top - y))
            for k in stride(from: x - half + 0.12, to: x + half, by: 0.24) {
                pic(edge, k, 0.05, y, top, back + 0.02, .wood, paint * 0.8, (0, 1, 0, 1))
            }
            return
        }
        for q in [x - half, x + half - post] { board(m, q, q + post, y, top - rise, back, back + 0.075, .wood, paint) }
        // How high the leaves are, and what is above them.
        var high = tall
        let single: Float = d.gate ? 3.55 : 2.72
        if tall > single && style != 4 { high = max(d.gate ? 2.5 : 2.1, min(tall - 0.42, tall * 0.79)) }
        let leaf = rise > 0 || high < tall ? high - 0.05 : high - post
        if high < tall || rise > 0 { board(m, x - half, x + half, y + high - 0.05, y + high + 0.06, back, back + 0.095, .wood, paint) }
        if high < tall {
            let a = y + high + 0.06, b = top - rise - (rise > 0 ? 0.04 : 0), kind = style == 0 ? 6 : 5,
                size = FrontPart.wingSize(kind, false)
            put(
                &parts, H.surveyed[.wing(kind, false)]!, x, i.w, a, V3((i.w - post * 2) / size.x, (b - a) / size.y, 1), paint, 0, out: back,
                height: b - a)
            if rise > 0 { board(m, x - half, x + half, b, b + 0.08, back, back + 0.08, .wood, paint) }
        } else if rise == 0 {
            board(m, x - half, x + half, top - post, top, back, back + 0.075, .wood, paint)
        }
        if rise > 0 { fan(m, edge, x, half, top, rise, back, paint, glass: style != 0 || hash & 4 == 0) }
        let n = i.w < 1.32 ? 1 : 2, wide = (i.w - post * 2) / Float(n), big = wide > 0.98, size = FrontPart.wingSize(style, big)
        for k in 0..<n {
            let q = x + (Float(k) - Float(n - 1) / 2) * wide
            put(
                &parts, H.surveyed[.wing(style, big)]!, q, wide, y + 0.03, V3((wide - 0.006) / size.x, (leaf - 0.03) / size.y, 1), paint, 0,
                out: back,
                height: leaf)
        }
        if style != 4 {
            for k in 0..<n {
                put(
                    &parts, H.surveyed[.knob]!, n == 1 ? x - half + 0.13 : x + (Float(k) - 0.5) * 0.13, 0.1, y + 1.06, V3(1, 1, 1),
                    FrontPart.white, 0, out: back)
            }
        }
        if n == 2 && style != 4 { board(m, x - 0.022, x + 0.022, y + 0.05, y + leaf, back + 0.03, back + 0.055, .wood, paint * 0.95) }
    }

    /// The half round above the crossbar: spokes over glass, or a sunk panel.
    private func fan(
        _ m: Mesh, _ edge: Mesh, _ x: Float, _ half: Float, _ top: Float, _ rise: Float, _ back: Float, _ paint: V3, glass: Bool
    ) {
        let y = top - rise, n = 14
        func at(_ k: Float, _ r: Float, _ z: Float) -> V3 {
            let t = k * .pi / Float(n)
            return P(x + cos(t) * half * r, y + sin(t) * rise * r, back + z)
        }
        pic(m, x, half * 2, y, top, back, glass ? .glassWin : .wood, glass ? V3(0.032, 0.036, 0.038) : paint * 0.86, (0, 1, 0, 1))
        let out = v3(-perp(run.dir(run.piece(x))), 0)
        func arc(_ r0: Float, _ r1: Float, _ z: Float) {
            for k in 0..<n {
                let a = Float(k), b = a + 1
                m.quad(at(a, r0, z), at(b, r0, z), at(b, r1, z), at(a, r1, z), .wood, paint, n: out)
                edge.quad(at(a, r0, 0), at(b, r0, 0), at(b, r0, z), at(a, r0, z), .wood, paint * 0.8)
            }
        }
        arc(max(0.8, 1 - 0.09 / half), 1, 0.07)
        if glass {
            for k in stride(from: Float(2), to: Float(n) - 1, by: 2) {
                edge.beam(at(k, 0.22, 0.03), at(k, 0.96, 0.03), 0.022, .iron, FrontPart.iron)
            }
            arc(0.20, 0.27, 0.05)
        } else {
            arc(0.62, 0.68, 0.035)
            board(m, x - 0.03, x + 0.03, y, y + rise * 0.62, back, back + 0.035, .wood, paint)
        }
    }

    /// How far the stone round an entrance may reach sideways and upwards.
    private func spare(_ i: FrontPlan.Item) -> (room: Float, above: Float) {
        let x = i.s, half = i.w / 2
        let left = plan.items.filter { $0.s < x - 0.01 }.map { $0.s + $0.w / 2 }.max() ?? 0
        let right = plan.items.filter { $0.s > x + 0.01 }.map { $0.s - $0.w / 2 }.min() ?? W
        let row = plan.observed?.row(1), slab1 = row?.balcony != nil && row?.balcony != FrontSurvey.Balcony.none && row?.balcony != .rail
        return (
            max(0, min(x - half - left, right - x - half, x - half, W - x - half) - 0.02),
            max(0, (v.floors.isEmpty ? v.eaves : v.y1) - hole(i).3 - (slab1 ? 0.30 : 0.06))
        )
    }

    /// Where a number plate lies flat on the cut stone itself: on the long block under the spring of an arch, or on the frieze over a lintel.
    func stoneSpot(_ i: FrontPlan.Item, _ d: FrontSurvey.Door, _ w: Float, _ h: Float, _ side: Float) -> (WallRect, Float)? {
        let (room, above) = spare(i), top = hole(i).3, rise = arched(i, d)
        guard d.carved else { return nil }
        if rise > 0 {
            let long = min(0.50, room, above), spring = top - rise, rows = max(1, Int(((spring - i.foot) / 0.46).rounded()))
            let block = (spring - i.foot) / Float(rows)
            guard min(room, above) > 0.16, long > w + 0.03, block > h + 0.04 else { return nil }
            return (WallRect(i.s + side * (i.w / 2 + 0.02 + w / 2), w, spring - block / 2 - h / 2, h), 0.062)
        }
        let head = min(d.gate ? 0.27 : 0.21, room, above), left = above - head, frieze = left > 0.52 ? min(0.30, left - 0.22) : 0
        guard room > 0.05, head > 0.08, frieze > h + 0.03, i.w > 2 * w + 0.4 else { return nil }
        return (WallRect(i.s + side * (0.17 + w / 2), w, top + head + (frieze - h) / 2, h), 0.035)
    }

    /// The cut stone round an entrance. It takes only the room that its neighbours and the floor above leave.
    private func surround(_ m: Mesh, _ edge: Mesh?, _ parts: inout Parts, _ i: FrontPlan.Item, _ d: FrontSurvey.Door, _ rise: Float) {
        let x = i.s, half = i.w / 2, y = i.foot, top = hole(i).3, far = edge == nil, stone = look.stone
        let hash = Int(seed >> 9 & 1023) &+ Int(x * 3), (room, above) = spare(i)
        if rise > 0 {
            if d.carved && !far && min(room, above) > 0.16 {
                arch(m, x, half, top, rise, far: false, carved: false, lining: false)
                wedges(m, x, half, y, top, rise, min(0.50, room, above), min(0.34, room, above * 0.8), stone)
            } else {
                arch(m, x, half, top, rise, far: far, carved: d.carved, lining: false)
            }
            if d.carved && above > 0.85 && room > 0.2 && hash % 3 == 0 {
                let w = half * 2 + min(0.5, room) * 2, t = top + 0.56
                if far {
                    pic(m, x, w, t, t + 0.13, 0.15, .plain, stone, (0, 1, 0, 1))
                } else {
                    put(&parts, H.surveyed[.hood(.flat)]!, x, w, t, V3(w / 1.36, 1, 1.2), stone, 0)
                }
            }
            return
        }
        guard d.carved, room > 0.05 else { return }
        let b = min(d.gate ? 0.27 : 0.21, room), head = min(b, above)
        for side: Float in [-1, 1] {
            let q = x + side * (half + b / 2)
            slab(m, q - b / 2, q + b / 2, y - 0.3, top + head, 0.05, stone)
            if let edge {
                slab(edge, q - b / 2 - 0.01, q + b / 2 + 0.01, y - 0.3, y + 0.42, 0.085, stone * 0.96)
                let e = x + side * (half + 0.028)
                slab(edge, e - 0.028, e + 0.028, y + 0.42, top + 0.056, 0.082, stone)
                let o = x + side * (half + b - 0.02)
                slab(edge, o - 0.02, o + 0.02, y + 0.42, top + head, 0.074, stone)
            }
        }
        guard head > 0.08 else { return }
        slab(m, x - half, x + half, top, top + head, 0.05, stone)
        if let edge {
            slab(edge, x - half, x + half, top, top + 0.056, 0.082, stone)
            slab(edge, x - half - b, x + half + b, top + head - 0.04, top + head, 0.074, stone)
        }
        // A cornice, on brackets where there is height for them.
        let left2 = above - head, w = half * 2 + b * 2
        guard left2 > 0.16 else { return }
        let frieze = left2 > 0.52 ? min(0.30, left2 - 0.22) : 0, t = top + head + frieze,
            peak = left2 - frieze > 0.62 && !d.gate && hash % 4 == 0
        if frieze > 0 { slab(m, x - half - b * 0.9, x + half + b * 0.9, top + head, t, 0.035, stone) }
        if far {
            pic(m, x, w + 0.1, t, t + 0.13, 0.15, .plain, stone, (0, 1, 0, 1))
            return
        }
        put(
            &parts, H.surveyed[.hood(peak ? (hash & 8 == 0 ? .triangle : .arch) : .flat)]!, x, w, t, V3((w + 0.10) / 1.36, 1, 1.35), stone,
            0)
        if frieze > 0.2 && hash % 4 < 3 {
            for side: Float in [-1, 1] {
                put(
                    &parts, H.surveyed[.bracket]!, x + side * (half + b * 0.5), 0.19, t,
                    V3(min(1.1, b / 0.2), (frieze + head * 0.8) / 0.52, 0.52), stone, 0)
            }
        }
        if left2 > 0.3 && hash % 3 == 1 && !peak {
            put(&parts, H.surveyed[.hood(.key)]!, x, 0.3, top, V3(1.1, (head + frieze) / 0.316, 0.9), stone, 0)
        }
    }

    /// Wedge-shaped stones round an arch, long and short in turn, and blocks bonded into the wall below them.
    private func wedges(
        _ m: Mesh, _ x: Float, _ half: Float, _ y: Float, _ top: Float, _ rise: Float, _ long: Float, _ short: Float, _ stone: V3
    ) {
        let spring = top - rise, out = v3(-perp(run.dir(run.piece(x))), 0), gap: Float = 0.010
        let length = Float.pi * (half + rise) / 2, n = max(5, Int(length / 0.42) / 2 * 2 + 1)
        for k in 0..<n {
            let key = k == n / 2, l = key || k % 2 == 1 ? long : short, z: Float = key ? 0.15 : k % 2 == 1 ? 0.062 : 0.048
            let a = Float(k) * .pi / Float(n), b = Float(k + 1) * .pi / Float(n), tone = stone * [1, 0.95, 0.98][k % 3]
            func at(_ t: Float, _ d: Float, _ z: Float, _ inset: Float) -> V3 {
                P(x + cos(t) * (half + d) - sin(t) * inset, spring + sin(t) * (rise + d) + cos(t) * inset, z)
            }
            let p = [at(a, 0, z, gap), at(b, 0, z, -gap), at(b, l, z, -gap), at(a, l, z, gap)]
            let q = [at(a, 0, 0, gap), at(b, 0, 0, -gap), at(b, l, 0, -gap), at(a, l, 0, gap)]
            m.quad(p[0], p[1], p[2], p[3], .plain, tone, n: out)
            let mid = (p[0] + p[1] + p[2] + p[3]) / 4
            for e in 0..<4 {
                let f = (e + 1) % 4, c = (p[e] + p[f]) / 2 - mid
                m.quad(p[e], p[f], q[f], q[e], .plain, tone * 0.9, n: simd_normalize(c - out * simd_dot(c, out)))
            }
        }
        let rows = max(1, Int(((spring - y) / 0.46).rounded())), h = (spring - y) / Float(rows)
        for k in 0..<rows {
            let l = (rows - k) % 2 == 1 ? long : short, z: Float = (rows - k) % 2 == 1 ? 0.062 : 0.048
            for side: Float in [-1, 1] {
                let a = x + side * half, b = x + side * (half + l)
                slab(
                    m, min(a, b), max(a, b), y + h * Float(k) + (k == 0 ? -0.3 : gap), y + h * Float(k + 1) - gap, z,
                    stone * [1, 0.96, 0.98][(k + (side > 0 ? 1 : 0)) % 3])
            }
        }
    }
}

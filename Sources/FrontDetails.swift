import Foundation
import simd

extension FrontSurvey {
    var hasNewWindows: Bool { rows.values.contains { $0.detailed } || !bays.isEmpty || setback != nil }
}

extension TownFront {
    /// The parts of the wall between two heights that no opening interrupts. A string course stops at a window that is taller than its place.
    func clearRuns(_ bottom: Float, _ top: Float) -> [(Float, Float)] {
        var cuts = plan.items.map(hole).filter { $0.2 < top - 0.01 && $0.3 > bottom + 0.01 }.map { ($0.0, $0.1) }
        for (k, f) in v.floors.enumerated() {
            guard let b = plan.observed, f.y + f.sill < top - 0.01, f.y + f.sill + f.tall > bottom + 0.01 else { continue }
            let r = b.row(k + 1), xs = r.axes?.centres(W) ?? plan.axes,
                frame: Float = r.frame ?? FrontSurvey.Frame.none == FrontSurvey.Frame.none ? 0 : 0.12
            for (j, x) in xs.enumerated() {
                let half = r.width(xs.count - j, plan.wide) / 2 + frame
                cuts.append((x - half, x + half))
            }
        }
        var runs = [(Float, Float)](), x: Float = 0
        for (a, z) in cuts.sorted(by: { $0.0 < $1.0 }) {
            if a - x > 0.05 { runs.append((x, a)) }
            x = max(x, z)
        }
        if W - x > 0.05 { runs.append((x, W)) }
        return runs
    }
    /// Whether a drain reaches the pavement. Above a shop or a door it ends in the wall.
    func pipeLands(_ x: Float) -> Bool { !plan.items.contains { abs($0.s - x) < $0.w / 2 + 0.07 } }
    func groundIndex(_ item: FrontPlan.Item) -> Int {
        1 + plan.items.filter { $0.kind == .window && $0.s > item.s }.count
    }
    func customRail(_ k: Int) -> Bool {
        guard let b = plan.observed else { return false }
        return b.row(k + 1).detailed || !b.bays.isEmpty || terrace == v.floors[k].y
    }
    /// How wide a shutter leaf can lie on the wall at either side of a window, and in how many layers. Leaves share the wall
    /// with those of the next window and stop at doors, shops, bays, drains, corner stones and the end of the wall.
    func leaves(_ r: FrontSurvey.Row, _ level: Int, _ x: Float, _ w: Float) -> [(width: Float, layers: Int)] {
        let axes = r.axes?.centres(W) ?? plan.axes, wall = plan.straight(x),
            stone = plan.observed?.corners == true ? quoinSize(0)?.0 ?? 0 : 0
        var a = max(wall.lowerBound, stone), b = min(wall.upperBound, W - stone)
        func stop(_ from: Float, _ to: Float, shared: Bool) {
            if to <= x {
                a = max(a, shared ? (to + x - w / 2) / 2 : to)
            } else if from >= x {
                b = min(b, shared ? (from + x + w / 2) / 2 : from)
            }
        }
        for (k, s) in axes.enumerated() where abs(s - x) > 0.05 {
            let half = r.width(axes.count - k, plan.wide) / 2
            stop(s - half, s + half, shared: true)
        }
        if level == 0 { for i in plan.items where i.kind != .window { stop(i.s - i.w / 2, i.s + i.w / 2, shared: false) } }
        for q in plan.observed?.bays ?? [] where q.rows.contains(level) {
            stop(W - q.x - q.width / 2, W - q.x + q.width / 2, shared: false)
        }
        for q in plan.observed?.pipes ?? [] { stop(W - q - 0.08, W - q + 0.08, shared: false) }
        return [x - w / 2 - a, b - x - w / 2].map { room in
            let free = room - 0.01
            return free >= w / 2 ? (w / 2, 1) : free >= w / 4 ? (w / 4, 2) : free >= 0.11 ? (free, 3) : (0, 0)
        }
    }
    func observedWindow(
        _ m: Mesh, _ edge: Mesh?, _ parts: inout Parts, _ r: FrontSurvey.Row, _ level: Int, _ j: Int,
        _ x: Float, _ w: Float, _ y: Float, _ h: Float, _ perch: Bool, _ rail: Bool
    ) {
        if r.window == .arcade { return arcade(m, edge, &parts, r, x, w, y, h) }
        let trim = r.trim.map { TownFront.tint($0, .plain) } ?? look.trim, colour = r.joinery ?? look.casing, white = FrontPart.white
        let blind = r.window == .blind || r.blind?.contains(j) == true
        let frame = r.frame ?? .none
        let wide = r.window == .ribbon || w > 3
        let sc = V3(w, h, 1), top = y + h, half = w / 2
        let open = r.shutters == true, fold = r.folding == true
        let leaf = open && !fold ? leaves(r, level, x, w) : []
        let fill = blind ? (plan.observed?.colour ?? look.trim) * 0.83 : V3(0.058, 0.086, 0.108)
        let full: (Float, Float, Float, Float) = (0, 1, 0, 1)
        let style = r.window == .studio ? 3 : r.panes == true ? 1 : wide ? 2 : r.panes == false ? 4 : 0
        let n = wide && style == 2 ? max(2, Int((w / 1.08).rounded())) : 1
        let step = w / Float(n)
        // Every window has its own curtains and its own evening: some rooms are lit, some are not.
        var chance = RNG(seed &+ UInt64(level * 40 + j) &* 977 &+ 21)
        let lamp = chance.f()
        if edge == nil {
            if frame != .none { pic(m, x, w + 0.24, y - 0.1, top + 0.12, 0.029, .plain, trim, full) }
            pic(m, x, w, y, top, 0.037, blind ? .flat : .glassWin, fill, full)
            if !blind {
                let bars = n == 1 ? (style == 3 ? 5 : 2) : n
                for k in 0...bars {
                    let a = x + (w - 0.05) * (Float(k) / Float(bars) - 0.5)
                    pic(m, a, 0.046, y, top, 0.041, .flat, colour, full)
                }
                if style == 1 || style == 3 {
                    for k in 1..<5 {
                        let a = y + h * Float(k) / 5
                        pic(m, x, w, a, a + 0.03, 0.043, .flat, colour, full)
                    }
                }
            }
            if r.bars == true { pic(m, x, w, y, top, 0.049, .rail, FrontPart.iron, full) }
            if open {
                for (k, s) in [Float(-1), 1].enumerated() where fold || leaf[k].layers > 0 {
                    let band = fold ? w * 0.10 : leaf[k].width
                    pic(m, x + s * (half + (fold ? -band : band) / 2), band, y, top, 0.052, .flat, (r.paint ?? look.blind) * 0.83, full)
                }
            }
        } else {
            put(&parts, H.surveyed[.jamb(frame)]!, x, w, y, sc, trim, 0, height: h)
            if blind {
                pic(m, x, w, y, top, -0.18, .flat, fill, full)
            } else {
                for i in 0..<n {
                    let t = x - half + step * (Float(i) + 0.5)
                    put(
                        &parts, H.surveyed[.sash(style)]!, t, step, y, V3(step, h, 1), colour / Self.albedo(.wood), lamp,
                        height: h)
                }
            }
            if r.bars == true { put(&parts, H.surveyed[.grille]!, x, w, y, sc, white, 0, height: h) }
            if open {
                let (k, sy) = Town.HouseKit.fit(h), paint = (r.paint ?? look.blind) / Self.albedo(.wood)
                if fold {
                    put(&parts, H.surveyed[.fold]!, x, w, y, sc, paint, 0, height: h)
                } else if leaf.allSatisfy({ $0.layers == 1 }) {
                    put(&parts, H.shut[k], x, w, y, V3(w / 1.08, sy, 1), paint, 0, out: 0.078, height: h)
                } else {
                    for (s, l) in zip([Float(-1), 1], leaf) where l.layers > 0 {
                        let at = x + s * (half + l.width / 2)
                        put(&parts, H.surveyed[.leaf(l.layers)]!, at, l.width, y, V3(l.width, h, 1), paint, 0, out: 0.05, height: h)
                    }
                }
            }
        }
        if let head = r.head, head != .straight {
            arch(
                m, x, half, top, min(h * 0.42, half * (head == .round ? 1 : 0.28)), far: edge == nil, carved: false,
                stone: trim)
        }
        if let hood = r.hood, hood != .none {
            let t = top + (frame == .none ? 0 : 0.052 * h)
            if edge == nil {
                pic(m, x, hood == .key ? 0.24 : w * 1.32, t, t + 0.15, 0.12, .plain, trim, full)
            } else {
                put(&parts, H.surveyed[.hood(hood)]!, x, w, t, V3(w, 1, 1), trim, 0)
            }
        }
        let pattern = r.pattern ?? .bars
        if perch {
            platform(m, &parts, x - half - 0.23, x + half + 0.23, y - 0.025, pattern, 0)
        } else if rail || r.balcony == .rail && r.selected(j) {
            let width = fold ? w * 0.78 : w
            let rise = min(h * 0.65, pattern == .stone ? 0.76 : 0.56)
            if edge == nil {
                pic(m, x, width, y, y + rise, 0.061, .rail, pattern == .stone ? trim : FrontPart.iron, full)
            } else {
                put(&parts, H.surveyed[.guardrail(pattern)]!, x, w, y, V3(width, rise, pattern == .stone ? 0.61 : 1), trim, 0, out: -0.052)
            }
        }
    }

    // Follow every piece of a chamfer. Mitres on the outer edge meet even on
    // short rounded corners. The end guards turn through ninety degrees.
    /// a railing between two places of the plan
    private func guardrail(_ m: Mesh, _ parts: inout Parts, _ a: V2, _ b: V2, _ y: Float, _ pattern: FrontSurvey.Pattern) {
        let length = dist(a, b)
        if length < 0.02 { return }
        let d = (b - a) / length, o = perp(d)
        if parts.painted {
            m.quad(
                v3(a, y), v3(b, y), v3(b, y + 0.94), v3(a, y + 0.94), pattern == .stone ? .plain : .rail,
                pattern == .stone ? look.trim * 0.69 : FrontPart.iron, uv: (V2(0, 1), V2(length / 2, 1), V2(length / 2, 0), .zero),
                n: v3(o, 0)
            )
            return
        }
        let n = max(1, Int((length / 1.23).rounded())), w = length / Float(n)
        for k in 0..<n {
            let p = a + d * (w * (Float(k) + 0.5))
            parts.m[H.surveyed[.guardrail(pattern)]!, default: []].append(
                .axes(v3(d * w, 0), V3(0, 0.94, 0), v3(o, 0), v3(p, y), tint: look.trim, seed: 0))
        }
    }
    /// A railing on the wall head. One of stone is held by a square post every few metres.
    private func parapet(_ m: Mesh, _ parts: inout Parts, _ pattern: FrontSurvey.Pattern) {
        let y = v.eaves + 0.12, out: Float = 0.06, cuts = run.s
        for (a, b) in zip(cuts, cuts.dropFirst()) { guardrail(m, &parts, run.at(b, off(y) + out), run.at(a, off(y) + out), y, pattern) }
        if pattern != .stone || parts.painted { return }
        slab(m, 0, W, v.eaves - 0.06, y, 0.16, look.trim)
        let n = max(1, Int((W / 4.4).rounded()))
        for k in 0...n {
            let x = min(max(W * Float(k) / Float(n), 0.2), W - 0.2)
            put(&parts, H.surveyed[.post]!, x, 0.36, y, V3(1, 1, 1), look.trim, 0, out: out)
        }
    }
    private func platform(
        _ m: Mesh, _ parts: inout Parts, _ left: Float, _ right: Float, _ y: Float, _ pattern: FrontSurvey.Pattern, _ start: Float
    ) {
        let left = max(left, 0), right = min(right, W)
        if right <= left { return }
        let front: Float = start + 0.60, paint = parts.painted
        func rail(_ a: V2, _ b: V2) { guardrail(m, &parts, a, b, y, pattern) }
        if paint {
            pic(m, (left + right) / 2, right - left, y - 0.19, y, front + 0.05, .plain, look.trim, (0, 1, 0, 1))
        } else if run.piece(left + 0.001) == run.piece(right - 0.001) && left > 0.001 && right < W - 0.001 {
            put(&parts, H.surveyed[.balcony]!, (left + right) / 2, right - left, y, V3(right - left, 1, 1), look.trim, 0, out: start)
        } else {
            slab(m, left, right, y - 0.19, y, front + 0.05, look.trim)
        }
        let cuts = [left] + run.s.filter { $0 > left && $0 < right } + [right]
        for (a, b) in zip(cuts, cuts.dropFirst()) { rail(run.at(b, off(y) + front), run.at(a, off(y) + front)) }
        rail(run.at(left, off(y) + front), run.at(left, off(y) + start))
        rail(run.at(right, off(y) + start), run.at(right, off(y) + front))
        if !paint && start == 0 {
            let n = max(1, Int((right - left) / 2.45))
            for j in 0...n {
                let x = left + 0.20 + (right - left - 0.40) * Float(j) / Float(n)
                // A bracket over a shop ends above its sign.
                let bottom = plan.items.lazy.filter { abs($0.s - x) < $0.w / 2 + 0.1 }.map { hole($0).3 + 0.05 }.filter { $0 < y }.max()
                let high = min(1, (y - 0.19 - (bottom ?? -.infinity)) / 0.52)
                if high < 0.25 { continue }
                put(&parts, H.surveyed[.bracket]!, x, 0.19, y - 0.19, V3(1, high, 1), look.trim, 0)
            }
        }
    }

    func portalTrim(_ m: Mesh, _ parts: inout Parts, _ i: FrontPlan.Item, _ d: FrontSurvey.Door) {
        let top = hole(i).3
        if d.arch && !d.carved {
            for side: Float in [-1, 1] {
                let x = i.s + side * (i.w / 2 + 0.045)
                slab(m, x - 0.045, x + 0.045, i.foot, top - min(i.w / 2, (top - i.foot) * 0.55), 0.068, look.stone)
            }
        }
        if d.canopy {
            if parts.painted {
                pic(m, i.s, i.w + 0.3, top - 0.15, top + 0.09, 0.28, .iron, FrontPart.iron, (0, 1, 0, 1))
            } else {
                put(&parts, H.surveyed[.canopy]!, i.s, i.w, top + 0.11, V3(i.w + 0.3, 1, 1), FrontPart.white, 0)
            }
        }
    }

    func paintedShop(_ m: Mesh, _ i: FrontPlan.Item, _ b: FrontSurvey.Shop) {
        let top = hole(i).3, full: (Float, Float, Float, Float) = (0, 1, 0, 1), k = shop(i)
        pic(m, i.s, i.w, i.foot - 0.35, top, 0.03, .flat, b.colour, full)
        pic(m, i.s, i.w - (b.surround == .stone ? 0.7 : 0.4), i.foot + 0.32, top - 0.66 * k, 0.04, .glassWin, V3(0.042, 0.061, 0.064), full)
        if let a = b.awning { pic(m, i.s, i.w, i.foot + 2.03 * k, i.foot + 2.65 * k, 0.45, .flat, a, full) }
    }

    func accents(_ m: Mesh, _ edge: Mesh?, _ s: inout Parts) {
        guard let b = plan.observed else { return }
        let paint = edge == nil, full: (Float, Float, Float, Float) = (0, 1, 0, 1)
        let stone = look.trim
        func strip(_ a: Float, _ e: Float, _ y: Float, _ t: Float, _ z: Float, _ mat: M, _ c: V3) {
            pic(m, (a + e) / 2, e - a, y, t, z, mat, c, full)
        }
        for (j, f) in v.floors.enumerated() {
            let r = b.row(j + 1)
            if terrace == f.y {
                platform(m, &s, 0, W, f.y - 0.025, r.pattern ?? .modern, 0)
            } else if f.bal && customRail(j) {
                for span in r.runs(W) {
                    let a = W - span.upperBound, end = W - span.lowerBound
                    var start = a
                    for bay in b.bays.filter({ $0.rows.contains(j + 1) }).sorted(by: { $0.x > $1.x }) {
                        let x = W - bay.x
                        if x + bay.width / 2 <= a || x - bay.width / 2 >= end { continue }
                        if x - bay.width / 2 - start > 0.4 { platform(m, &s, start, x - bay.width / 2, f.y, r.pattern ?? .rings, 0) }
                        start = x + bay.width / 2
                    }
                    if end - start > 0.4 { platform(m, &s, start, end, f.y, r.pattern ?? .rings, 0) }
                }
            }
        }
        for bay in b.bays {
            let x = W - bay.x, w = bay.width, dark = bay.surround == .iron
            let colour = dark ? V3(0.048, 0.075, 0.084) : stone
            for n in bay.rows {
                let f = v.floors[n - 1], y = f.y
                if paint {
                    pic(m, x, w, y, y + f.h, bay.depth, dark ? .iron : .plain, colour, full)
                    pic(m, x, w * 0.81, y + f.h * 0.22, y + f.h * 0.9, bay.depth + 0.02, .glassWin, V3(0.055, 0.08, 0.1), full)
                    for k in -1...1 { pic(m, x + Float(k) * w * 0.20, 0.07, y, y + f.h, bay.depth + 0.04, .plain, colour, full) }
                } else {
                    put(&s, H.surveyed[.oriel(bay.surround)]!, x, w, y, V3(w, f.h, bay.depth), colour, 0, height: f.h)
                }
                let row = b.row(n)
                let above = row.balcony == .running && row.runs(W).contains { $0.contains(bay.x) }
                if row.balcony == .single || above {
                    platform(m, &s, x - w * 0.36, x + w * 0.36, y, row.pattern ?? .rings, bay.depth)
                } else if row.balcony == .rail {
                    let z = bay.depth + 0.05, railY = y + f.h * (dark ? 0.11 : 0.23)
                    if paint {
                        pic(m, x, w * 0.64, railY, railY + 0.53, z, .rail, FrontPart.iron, full)
                    } else {
                        for sign: Float in [-1, 1] {
                            put(
                                &s, H.surveyed[.guardrail(row.pattern ?? .bars)]!, x + sign * w * 0.16, w * 0.32, railY,
                                V3(w * 0.32, 0.53, 1), stone, 0, out: z)
                        }
                    }
                }
            }
            let bottom = v.floors[bay.rows.lowerBound - 1].y
            slab(m, x - w / 2, x + w / 2, bottom - 0.14, bottom, bay.depth + 0.04, colour)
            if !paint {
                for sign: Float in [-1, 1] {
                    put(&s, H.surveyed[.bracket]!, x + sign * w * 0.31, 0.19, bottom - 0.14, V3(1.4, 1.3, bay.depth * 1.85), stone, 0)
                }
            }
        }
        columns(m, &s)
        if let o = b.overhang { eaves(m, edge, o) }
        if let p = b.parapet { parapet(m, &s, p) }
        for p in b.piers where p.order == nil {
            let x = W - p.x, y = v.foot + p.bottom, h = p.top - p.bottom
            if b.wall == .brick || b.wall == .pale {
                if paint {
                    pic(m, x, p.width, y, y + h, 0.126, look.wall, look.tone, full)
                } else {
                    slab(m, x - p.width / 2, x + p.width / 2, y, y + h, 0.126, look.tone, look.wall)
                }
            } else if paint {
                pic(m, x, p.width, y, y + h, 0.126, .plain, stone, full)
            } else {
                put(&s, H.surveyed[.pilaster]!, x, p.width, y, V3(p.width, h, 1), stone, 0, height: h)
            }
        }
        for band in b.bands {
            let y = v.foot + band.y, c = band.colour.map { TownFront.tint($0, .plain) } ?? stone
            for (a, z) in clearRuns(y, y + band.height) {
                if paint {
                    strip(a, z, y, y + band.height, 0.11, .plain, c)
                } else {
                    slab(m, a, z, y, y + band.height, 0.11, c)
                    if let edge { slab(edge, a, z, y + band.height * 0.7, y + band.height, 0.17, c) }
                }
            }
        }
        for part in b.ornaments {
            let kind = part.kind, y = v.foot + part.y, span = (part.end ?? part.x) - part.x
            let n = max(1, Int(span / part.width + 0.001)), w = part.width
            let onBand = b.bands.contains { part.y >= $0.y && part.y < $0.y + $0.height }
            for j in 0..<n {
                let x = W - part.x - (Float(j) + 0.5) * span / Float(n)
                if paint {
                    pic(m, x, w, y, y + w * kind.aspect, 0.21, .plain, stone * 0.8, full)
                } else {
                    put(&s, H.surveyed[.carving(kind)]!, x, w, y, V3(repeating: w), stone, 0, out: onBand ? 0.17 : 0.014)
                }
            }
        }
        for cap in b.caps {
            let x = W - cap.x, w = cap.width
            if paint {
                let n = cap.kind == .dome ? 8 : 2
                let h: Float
                switch cap.kind {
                case .dome: h = 0.65
                case .turret: h = 1.08
                case .gable: h = 0.52
                case .pediment: h = 0.24
                }
                let metal = cap.kind == .turret || cap.kind == .dome
                for i in 0..<n {
                    let a = Float(i) / Float(n) * 2 - 1, e = Float(i + 1) / Float(n) * 2 - 1
                    func point(_ t: Float) -> V3 {
                        let up = cap.kind == .dome ? sqrt(max(0, 1 - t * t)) : 1 - abs(t)
                        return P(x - t * w / 2, v.eaves + up * w * h, 0.12)
                    }
                    m.triangle(P(x, v.eaves - 0.04, 0.12), point(e), point(a), metal ? .zinc : .plain, metal ? look.rc : stone)
                }
            } else {
                put(&s, H.surveyed[.cap(cap.kind)]!, x, w, v.eaves, V3(repeating: w), stone, 0)
            }
        }
        if paint {
            for x in b.pipes { pic(m, W - x, 0.10, pipeLands(W - x) ? low : v.y1, v.eaves, 0.2, .iron, look.paint, full) }
        }
        for i in plan.items where i.shop?.arch == true {
            arch(m, i.s, i.w / 2, hole(i).3, min(0.76, i.w * 0.22), far: paint, carved: false, projection: 0.104)
        }
        if b.panels.isEmpty && b.grooves == nil { return }
        var holes = plan.items.map(hole)
        for p in panes() { holes.append((p.s - p.w / 2, p.s + p.w / 2, p.y, p.y + p.tall)) }
        // Slice only at the sills and heads inside the panel. A strip may run
        // behind many rows of windows but must never cover the glass.
        func cover(_ dest: Mesh, _ a: Float, _ e: Float, _ y: Float, _ t: Float, _ depth: Float, _ mat: M, _ c: V3) {
            let overlaps = holes.filter { $0.0 < e && $0.1 > a && $0.2 < t && $0.3 > y }.sorted { $0.0 < $1.0 }
            let ys = Set(overlaps.flatMap { [$0.2, $0.3] }.filter { $0 > y && $0 < t } + [y, t]).sorted()
            for (bottom, top) in zip(ys, ys.dropFirst()) {
                var x = a
                for h in overlaps where h.2 < top && h.3 > bottom {
                    if x < h.0 { pic(dest, (x + h.0) / 2, h.0 - x, bottom, top, depth, mat, c, full) }
                    x = max(x, h.1)
                }
                if x < e { pic(dest, (x + e) / 2, e - x, bottom, top, depth, mat, c, full) }
            }
        }
        for p in b.panels {
            let mat = p.wall.material
            cover(m, W - p.b, W - p.a, v.foot + p.bottom, v.foot + p.top, 0.010, mat, TownFront.tint(p.colour, mat))
        }
        if let rows = b.grooves {
            for n in 0...v.floors.count where rows.contains(n) {
                let y = n == 0 ? v.foot : v.floors[n - 1].y
                let top = n == v.floors.count ? v.top : v.floors[n].y
                for t in stride(from: y + 0.46, to: top - 0.06, by: 0.46) {
                    // A joint has the colour of the stone it is cut into, which a panel can change.
                    var x: Float = 0
                    func joint(_ to: Float, _ c: V3) {
                        if to <= x { return }
                        cover(edge ?? m, x, to, t, t + 0.024, 0.017, .flat, c * 0.48)
                        if let edge { cover(edge, x, to, t + 0.024, t + 0.045, 0.018, .flat, c) }
                        x = to
                    }
                    let own = b.colour ?? look.trim
                    for p in b.panels.sorted(by: { $0.b > $1.b }) where v.foot + p.bottom < t && v.foot + p.top > t {
                        joint(W - p.b, own)
                        joint(W - p.a, p.colour)
                    }
                    joint(W, own)
                }
            }
        }
    }
}

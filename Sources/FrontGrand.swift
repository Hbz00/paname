import Foundation
import simd

// The parts of grand buildings: columns, covered walks behind open arches, passages behind iron gates, deep eaves.
extension FrontPart {
    /// Columns are built from three dies, so that the foot and the head keep their shape on a shaft of any height.
    /// One metre is the diameter at the foot.
    func column(_ m: Mesh, _ level: Int) {
        let c = Self.white, close = level == 0, seg = [28, 14, 8][level]
        func round(_ p: [V2]) { m.lathe(V3(0, 0, 0), p, seg, .plain, c) }
        switch self {
        case .shaft(let fluted):
            let swell: [V2] = [V2(0.50, 0), V2(0.497, 0.33), V2(0.468, 0.7), V2(0.425, 1)]
            if fluted && close {
                // Twenty hollow flutes, each a ridge and a groove.
                let n = 40
                for (a, b) in zip(swell, swell.dropFirst()) {
                    for i in 0..<n {
                        func q(_ k: Int, _ r: V2) -> V3 {
                            let t = Float(k) * 2 * .pi / Float(n), f = r.x * (k % 2 == 0 ? 1 : 0.93)
                            return V3(cos(t) * f, r.y, sin(t) * f)
                        }
                        m.quad(q(i + 1, a), q(i, a), q(i, b), q(i + 1, b), .plain, c)
                    }
                }
            } else {
                round(level == 2 ? [swell[0], swell[3]] : swell)
            }
        case .glazing:
            m.tint = 0
            m.quad(
                V3(-0.5, 0, 0), V3(0.5, 0, 0), V3(0.5, 1, 0), V3(-0.5, 1, 0), .shopWin, V3(0, 0, 1),
                uv: (V2(0.18, 0), V2(0.82, 0), V2(0.82, 0.94), V2(0.18, 0.94)))
            m.tint = 1
        case .plinth:
            m.bx(-0.68, 0.68, 0, 0.16, -0.68, 0.68, .plain, c)
            round(
                close
                    ? [V2(0.66, 0.16), V2(0.69, 0.22), V2(0.66, 0.29), V2(0.56, 0.31), V2(0.55, 0.36), V2(0.59, 0.41), V2(0.5, 0.45)]
                    : [V2(0.67, 0.16), V2(0.62, 0.29), V2(0.5, 0.45)])
        case .capital(let order):
            switch order {
            case .doric:
                round([V2(0.425, 0), V2(0.45, 0.06), V2(0.43, 0.10), V2(0.46, 0.22), V2(0.62, 0.36)])
                m.bx(-0.64, 0.64, 0.36, 0.52, -0.64, 0.64, .plain, c)
            case .ionic:
                round([V2(0.425, 0), V2(0.47, 0.05), V2(0.43, 0.10), V2(0.52, 0.24), V2(0.52, 0.30)])
                m.bx(-0.60, 0.60, 0.24, 0.42, -0.46, 0.46, .plain, c)
                m.bx(-0.62, 0.62, 0.42, 0.52, -0.55, 0.55, .plain, c)
                if level < 2 {
                    // Four scrolls, seen as discs from the front and as rolls from the side.
                    for x: Float in [-0.55, 0.55] {
                        let n = close ? 14 : 8
                        for (r, z) in close ? [(Float(0.22), Float(0.50)), (0.15, 0.53), (0.07, 0.56)] : [(0.22, 0.50)] {
                            for i in 0..<n {
                                let a = Float(i) * 2 * .pi / Float(n), b = Float(i + 1) * 2 * .pi / Float(n)
                                func q(_ t: Float, _ z: Float) -> V3 { V3(x + cos(t) * r, 0.23 + sin(t) * r, z) }
                                m.triangle(V3(x, 0.23, z), q(a, z), q(b, z), .plain, c)
                                m.quad(q(a, z), q(a, r > 0.2 ? -z : z - 0.04), q(b, r > 0.2 ? -z : z - 0.04), q(b, z), .plain, c)
                            }
                        }
                    }
                }
            case .corinthian:
                round([V2(0.425, 0), V2(0.47, 0.04), V2(0.43, 0.08), V2(0.45, 0.55), V2(0.60, 0.98)])
                m.bx(-0.64, 0.64, 0.98, 1.10, -0.64, 0.64, .plain, c)
                if level < 2 {
                    // Two rings of leaves that curl outwards at the tip, and a scroll below each corner.
                    for (row, y) in [Float(0.06), 0.40].enumerated() {
                        for i in 0..<8 {
                            let t = (Float(i) + (row == 0 ? 0 : 0.5)) * .pi / 4, d = V3(cos(t), 0, sin(t)), e = V3(-sin(t), 0, cos(t))
                            func q(_ r: Float, _ h: Float, _ s: Float) -> V3 { d * r + e * s + V3(0, y + h, 0) }
                            let k: Float = 0.04 * Float(row)
                            m.quad(
                                q(0.46 + k, 0, 0.16), q(0.46 + k, 0, -0.16), q(0.53 + k, 0.33, -0.13), q(0.53 + k, 0.33, 0.13), .plain, c)
                            m.quad(
                                q(0.53 + k, 0.33, 0.13), q(0.53 + k, 0.33, -0.13), q(0.65 + k, 0.29, -0.06), q(0.65 + k, 0.29, 0.06),
                                .plain, c)
                        }
                    }
                    for x: Float in [-0.54, 0.54] {
                        for z: Float in [-0.54, 0.54] { m.pill(V3(x, 0.88, z), V3(0.13, 0.11, 0.13), .plain, c, n: 2, seg: close ? 7 : 5) }
                    }
                }
            }
        default: break
        }
    }
}

extension TownFront {
    func columns(_ m: Mesh, _ s: inout Parts) {
        guard let b = plan.observed else { return }
        let stone = look.trim,
            round = b.piers.filter { $0.order != nil }.sorted { abs($0.top - $1.top) < 0.1 ? $0.x < $1.x : $0.top < $1.top }
        if round.isEmpty { return }
        for p in round {
            let x = W - p.x, w = p.width, y = v.foot + p.bottom, top = v.foot + p.top, o = w * 0.36
            let foot = min(0.45, 0.45) * w, head = (p.order == .corinthian ? Float(1.10) : 0.52) * w
            if s.painted {
                pic(m, x, w * 0.92, y, top, o + w * 0.4, .plain, stone, (0, 1, 0, 1))
                continue
            }
            let u = V3(repeating: w)
            put(&s, H.surveyed[.plinth]!, x, w * 1.4, y, u, stone, 0, out: o)
            put(
                &s, H.surveyed[.shaft(p.fluted)]!, x, w, y + foot, V3(w, top - y - foot - head, w), stone, 0, out: o,
                height: top - y - foot - head)
            put(&s, H.surveyed[.capital(p.order!)]!, x, w * 1.3, top - head, u, stone, 0, out: o)
        }
        // They stand on one ledge and carry one beam.
        var k = 0
        while k < round.count {
            var e = k
            while e + 1 < round.count, abs(round[e + 1].top - round[k].top) < 0.1, abs(round[e + 1].bottom - round[k].bottom) < 0.1,
                round[e + 1].x - round[e].x < 6
            { e += 1 }
            let p = round[k], w = p.width, a = max(0, W - round[e].x - w * 0.72), z = min(W, W - p.x + w * 0.72)
            slab(m, a, z, v.foot + p.top, v.foot + p.top + w * 0.55, w * 0.90, stone)
            slab(m, a - 0.06, z + 0.06, v.foot + p.top + w * 0.55, v.foot + p.top + w * 0.72, w * 0.90 + 0.12, stone)
            if p.bottom > 0.9 {
                let deep: Float = e > k ? 0.34 : 0.2
                slab(m, a, z, v.foot + p.bottom - w * deep, v.foot + p.bottom, w * 1.10, stone)
                if e == k { slab(m, a + w * 0.2, z - w * 0.2, v.foot + p.bottom - w * 0.75, v.foot + p.bottom - w * deep, w * 0.62, stone) }
            } else {
                slab(m, a, z, low - 0.5, v.foot + p.bottom, w * 1.10, stone)
            }
            k = e + 1
        }
    }

    /// The space behind an opening without a door: floor, vault, both cheeks and what closes it at the back.
    private func hollow(
        _ m: Mesh, _ a: Float, _ b: Float, _ y: (Float, Float), _ top: Float, _ depth: Float, _ stone: V3, ends: (Bool, Bool)
    ) {
        let o = v3(-perp(run.dir(run.piece((a + b) / 2))), 0), side = v3(run.dir(run.piece((a + b) / 2)), 0)
        m.quad(P(b, y.1), P(a, y.0), P(a, y.0, -depth), P(b, y.1, -depth), .slabs, V3(0.40, 0.385, 0.36), n: V3(0, 1, 0))
        m.quad(P(a, top), P(b, top), P(b, top, -depth), P(a, top, -depth), .plain, stone * 0.62, n: V3(0, -1, 0))
        m.quad(P(b, y.1, -depth), P(a, y.0, -depth), P(a, top, -depth), P(b, top, -depth), .plain, stone * 0.55, n: o)
        // A lid against the sun, which would come in through the hollow house above.
        m.quad(
            P(b, top + 0.06, 0.02), P(a, top + 0.06, 0.02), P(a, top + 0.06, -depth - 0.4), P(b, top + 0.06, -depth - 0.4), .plain,
            stone * 0.3, n: V3(0, 1, 0))
        m.quad(
            P(a, y.0, -depth - 0.06), P(b, y.1, -depth - 0.06), P(b, top + 0.06, -depth - 0.06), P(a, top + 0.06, -depth - 0.06), .plain,
            stone * 0.3, n: -o)
        if ends.0 { m.quad(P(a, y.0, -depth), P(a, y.0), P(a, top), P(a, top, -depth), .plain, stone * 0.6, n: side) }
        if ends.1 { m.quad(P(b, y.1), P(b, y.1, -depth), P(b, top, -depth), P(b, top), .plain, stone * 0.6, n: -side) }
    }

    /// The side of the piers and arches that one sees from the covered walk.
    private func inner(
        _ m: Mesh, _ bay: CoveredWalk.Bay, _ x: Float, _ half: Float, _ y: Float, _ top: Float, _ rise: Float, _ roof: Float, _ stone: V3
    ) {
        let z = -CoveredWalk.thick, c = stone * 0.62, back = v3(perp(run.dir(run.piece(x))), 0), spring = top - rise
        func face(_ a: Float, _ b: Float, _ ya: Float, _ yb: Float) {
            if b - a > 0.01 { m.quad(P(a, ya, z), P(b, yb, z), P(b, roof, z), P(a, roof, z), .plain, c, n: back) }
        }
        face(bay.from, x - half, min(bay.y.x, y) - 0.05, min(bay.y.x, y) - 0.05)
        face(x + half, bay.to, min(bay.y.y, y) - 0.05, min(bay.y.y, y) - 0.05)
        let n = rise > 0 ? 14 : 1
        for k in 0..<n {
            let t = (Float(k) / Float(n), Float(k + 1) / Float(n))
            func arc(_ u: Float) -> (Float, Float) { (x - cos(u * .pi) * half, spring + sin(u * .pi) * rise) }
            let a = arc(t.0), b = arc(t.1)
            face(a.0, b.0, a.1, b.1)
        }
    }

    /// The cut face of a thick wall round an arched opening.
    func intrados(_ m: Mesh, _ x: Float, _ half: Float, _ y: Float, _ top: Float, _ rise: Float, _ depth: Float, _ c: V3) {
        for sign: Float in [-1, 1] {
            let s = x + sign * half
            m.quad(
                P(s, y), P(s, y, -depth), P(s, top - rise, -depth), P(s, top - rise), .plain, c * 0.86,
                n: v3(-sign * run.dir(run.piece(s)), 0))
        }
        let n = rise > 0 ? 14 : 1
        for k in 0..<n {
            func at(_ k: Int, _ z: Float) -> V3 {
                let t = Float(k) * .pi / Float(n)
                return P(x + cos(t) * half, top - rise + sin(t) * rise, z)
            }
            m.quad(at(k, 0), at(k, -depth), at(k + 1, -depth), at(k + 1, 0), .plain, c * 0.74)
        }
    }

    /// One bay of a covered walk. It reaches halfway to its neighbours, so all of them make one long passage with shops at its back.
    func arcade(_ m: Mesh, _ edge: Mesh?, _ s: inout Parts, _ r: FrontSurvey.Row, _ x: Float, _ w: Float, _ y: Float, _ h: Float) {
        let half = w / 2, top = y + h, rise: Float = r.head == .round ? half : r.head == .low ? half * 0.33 : 0, stone = look.stone
        if edge == nil {
            pic(m, x, w, y, top, 0.02, .flat, V3(0.075, 0.066, 0.056), (0, 1, 0, 1))
            if rise > 0 { arch(m, x, half, top, rise, far: true, carved: false) }
            return
        }
        guard let walk = CoveredWalk(0, run, plan), let bay = walk.bays.min(by: { abs($0.middle - x) < abs($1.middle - x) }) else { return }
        // The pavement falls along the street: the floor follows it from bay to bay, the ceiling is level.
        let feet = plan.items.filter { $0.kind == .window }
        let foot = feet.min { abs($0.s - x) < abs($1.s - x) }?.foot ?? y, high = feet.map(\.foot).max() ?? foot
        let depth = CoveredWalk.depth, roof = top + high - foot + 0.25, room = walk.back, a = bay.from, b = bay.to
        hollow(m, a, b, (bay.y.x, bay.y.y), roof, depth, stone, ends: (bay.first, bay.last))
        inner(m, bay, x, half, y, top, rise, roof, stone)
        // Where two ceilings meet, a rib hides that they are not equally high.
        for (s, on) in [(a, walk.onward.0), (b, walk.onward.1)] where on != .ends && (s < 0.01 || s > W - 0.01) {
            let p = P(s, roof), q = P(s, roof, -depth), n = simd_normalize(simd_cross(q - p, V3(0, 1, 0))), up = V3(0, 0.5, 0),
                c = stone * 0.6
            m.beam(p, q, 0.36, .plain, c)
            m.quad(p, q, q + up, p + up, .plain, c, n: n)
            m.quad(q, p, p + up, q + up, .plain, c, n: -n)
        }
        intrados(m, x, half, y, top, rise, 0.62, stone)
        if rise > 0 { arch(m, x, half, top, rise, far: false, carved: false) }
        // A lantern hangs in every bay.
        edge?.beam(P(x, roof, -depth / 2), P(x, roof - 0.7, -depth / 2), 0.02, .iron, Town.HouseKit.iron)
        edge?.pill(P(x, roof - 0.86, -depth / 2), V3(0.13, 0.18, 0.13), .lamp, V3(1, 0.86, 0.62), n: 2, seg: 8)
        // A shop at the back: a tall window with a fascia, bars of its own colour.
        let from = max(x - half, room.lowerBound + 0.12), to = min(x + half, room.upperBound - 0.12)
        if to - from < 1.1 { return }
        let x = (from + to) / 2, w = to - from
        let glass = min(3.1, h * 0.62), z = -depth + 0.03, paint = r.joinery ?? V3(0.05, 0.045, 0.04)
        let kind = [3, 11, 20, 1, 4, 3][Int(abs(x) * 7.3 + Float(seed & 15)) % 6]
        put(
            &s, H.surveyed[.glazing]!, x, w, y + 0.02, V3(w, glass, 1), FrontPart.white,
            (Float(kind) + 0.2 + 0.6 * (x * 0.37 - floor(x * 0.37))) / 32, out: z)
        pic(m, x, w + 0.3, y + glass, y + glass + 0.45, z + 0.05, .wood, paint, (0, 1, 0, 1))
        let n = max(2, Int((w / 0.95).rounded()))
        for k in 0...n { pic(m, x + w * (Float(k) / Float(n) - 0.5), 0.07, y, y + glass, z + 0.03, .iron, paint, (0, 1, 0, 1)) }
        pic(m, x, w, y, y + 0.35, z + 0.02, .wood, paint, (0, 1, 0, 1))
    }

    /// A carriage arch closed by iron bars: through them the passage and the lighter court at its end.
    func barred(_ m: Mesh, _ edge: Mesh?, _ i: FrontPlan.Item, _ d: FrontSurvey.Door, _ rise: Float) {
        let x = i.s, half = i.w / 2, y = i.foot, top = hole(i).3, stone = look.stone
        let iron = d.colour.map { TownFront.tint($0, .iron) } ?? Town.HouseKit.iron
        guard let edge else {
            pic(m, x, i.w, min(y - 0.25, low - 0.6), top, 0.03, .flat, V3(0.055, 0.05, 0.045), (0, 1, 0, 1))
            return
        }
        let depth: Float = 5
        hollow(m, x - half, x + half, (y + 0.02, y + 0.02), top, depth, stone, ends: (true, true))
        intrados(m, x, half, y, top, rise, 0.55, stone)
        // The court: pale walls, one door.
        pic(m, x, i.w * 0.72, y + 0.02, y + (top - y) * 0.74, -depth + 0.02, .plain, stone * 1.02, (0, 1, 0, 1))
        pic(m, x, min(1.1, i.w * 0.3), y + 0.02, y + 2.3, -depth + 0.04, .wood, look.paint * 0.8, (0, 1, 0, 1))
        let n = max(6, Int(i.w / 0.15)), z: Float = -0.30
        for k in 1..<n {
            let s = x - half + i.w * Float(k) / Float(n), u = (s - x) / half
            edge.beam(P(s, y + 0.05, z), P(s, top - rise + rise * sqrt(max(0, 1 - u * u)) - 0.02, z), 0.024, .iron, iron)
        }
        for t in [y + 0.10, y + 1.15, (top - rise + y) / 2 + 0.6, top - rise] {
            m.beam(P(x - half, t, z), P(x + half, t, z), 0.05, .iron, iron)
        }
        for s in [x - half + 0.03, x - 0.035, x + 0.035, x + half - 0.03] { m.beam(P(s, y, z), P(s, top - rise, z), 0.055, .iron, iron) }
        pic(m, x, i.w - 0.1, y + 0.03, y + 0.95, z - 0.01, .iron, iron, (0, 1, 0, 1))
    }

    /// Eaves that reach far over the wall: tiles above, boards on rafters below.
    func eaves(_ m: Mesh, _ edge: Mesh?, _ o: FrontSurvey.Overhang) {
        let wood = o.colour.map { TownFront.tint($0, .wood) } ?? V3(0.085, 0.052, 0.032), y = v.eaves + 0.10, fall = o.reach * 0.32
        let cuts = run.s
        for (a, b) in zip(cuts, cuts.dropFirst()) where b - a > 0.02 {
            let k = run.piece((a + b) / 2), out = v3(-perp(run.dir(k)), 0), l = (b - a) / 2
            m.quad(
                P(a, y - fall, o.reach), P(b, y - fall, o.reach), P(b, y), P(a, y), look.family == .modern ? .zinc : .tile, V3(1, 1, 1),
                uv: (V2(0, o.reach / 2), V2(l, o.reach / 2), V2(l, 0), V2(0, 0)), n: simd_normalize(out * 0.3 + V3(0, 1, 0)))
            m.quad(
                P(b, y - fall - 0.05, o.reach), P(a, y - fall - 0.05, o.reach), P(a, y - 0.05), P(b, y - 0.05), .wood, wood, n: V3(0, -1, 0)
            )
            m.quad(
                P(a, y - fall - 0.12, o.reach), P(b, y - fall - 0.12, o.reach), P(b, y - fall, o.reach), P(a, y - fall, o.reach), .wood,
                wood, n: out)
            guard let edge else { continue }
            let n = max(1, Int((b - a) / 0.62))
            for j in 0...n {
                let s = min(max(a + (b - a) * Float(j) / Float(n), a + 0.06), b - 0.06)
                edge.beam(P(s, y - 0.12), P(s, y - fall - 0.12, o.reach - 0.04), 0.11, .wood, wood * 0.9)
            }
        }
    }
}

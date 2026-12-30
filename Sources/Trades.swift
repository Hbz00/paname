import Foundation
import simd

/// The insides of the shops, one trade after the other.
extension Fit {
    private typealias G = Goods
    static let oak = V3(0.60, 0.42, 0.24), walnut = V3(0.24, 0.125, 0.060), white = V3(0.84, 0.82, 0.78), marble = V3(0.80, 0.78, 0.75),
        linen = V3(0.72, 0.65, 0.54)
    /// goods in a line from x0 to x1; from across the street only their mass is drawn
    func spread(
        _ g: [Good], _ x0: Float, _ x1: Float, _ y: Float, _ z: Float, gap: Float, dyes: [V3] = [V3(1, 1, 1)], yaw: Float = 0,
        turn: Float = 0.12, off: Float = 0.010, k: Float = 1, miss: Float = 0.03, mass: V3? = nil, tall: Float = 0.1, run: Bool = false
    ) {
        var x = x0 + gap / 2, i = r.i(max(g.count, 1)), n = 0
        while x < x1 - gap * 0.3 {
            if !r.chance(miss) {
                put(
                    run ? g[i % g.count] : r.pick(g), V3(x + r.r(-off, off), y, z + r.r(-off, off)), yaw + r.r(-turn, turn),
                    k: k * r.r(0.96, 1.04), dyes[(run ? n / 3 : r.i(dyes.count)) % dyes.count] * r.r(0.90, 1.08), upTo: 1)
            }
            x += gap
            n += 1
            if !run { i += 1 }
        }
        if let c = mass {
            for (u, v) in beside(x0, x1, y, z, z) { lod[2].slab(u, v, y, y + tall, z - gap * 0.4, z + gap * 0.4, 9, .felt, c) }
        }
    }
    func board(_ x0: Float, _ x1: Float, _ y: Float, _ z0: Float, _ z1: Float, _ m: M = .wood, _ c: V3, t: Float = 0.026) {
        for (u, v) in beside(x0, x1, y, z0, z1) { each { $0.slab(u, v, y - t, y, z0, z1, $1 == 2 ? 9 : 0.4, m, c, $1 == 2 ? 3 : 15) } }
    }
    /// shelves with uprights and a back, open to the shop
    func rack(
        _ x0: Float, _ x1: Float, _ ys: [Float], _ z0: Float, _ z1: Float, _ m: M, _ c: V3, top: Float, back: V3? = nil, div: Float = 1.0
    ) {
        let n = max(1, Int(((x1 - x0) / div).rounded()))
        for i in 0...n {
            let x = x0 + (x1 - x0) * Float(i) / Float(n)
            box(x - 0.015, x + 0.015, y0, top, z0, z1, m, c, 5)
        }
        for y in ys { board(x0, x1, y, z0, z1, m, c) }
        box(x0 - 0.02, x1 + 0.02, top, top + 0.07, z0, z1 + 0.03, m, c)
        if let b = back { box(x0, x1, y0, top, z0 - 0.01, z0 + 0.004, .felt, b, 1) }
    }
    /// steps that rise away from the window; gives the height and middle of every step
    func steps(_ x0: Float, _ x1: Float, _ y: Float, _ z: Float, _ n: Int, rise: Float, run: Float, _ m: M, _ c: V3) -> [(
        y: Float, z: Float
    )] {
        (0..<n).map { i in
            let t = y + rise * Float(i), b = z - run * Float(i)
            box(x0, x1, y - 0.02, t, b - run, b, m, c, 7)
            return (t, b - run / 2)
        }
    }
    /// selling counter with a glass front and a cold light inside
    func glassCase(
        _ x0: Float, _ x1: Float, _ zf: Float, deep: Float = 0.75, foot: Float = 0.62, high: Float = 1.22, _ m: M, _ c: V3,
        top: V3 = Fit.marble
    ) {
        box(x0, x1, y0, y0 + foot, zf - deep, zf, m, c, 7, s: true)
        box(x0, x1, y0 + foot, y0 + foot + 0.03, zf - deep, zf + 0.02, .lens, top, 7)
        box(x0, x1, y0 + high, y0 + high + 0.025, zf - deep, zf - 0.12, .lens, top, 15, upTo: 1)
        box(x0, x1, y0 + foot, y0 + high, zf - deep - 0.01, zf - deep, .felt, c * 0.8 + V3(0.1, 0.1, 0.1), 1)
        for l in 0..<2 {
            lod[l].quad(
                V3(x0, y0 + foot + 0.03, zf), V3(x1, y0 + foot + 0.03, zf), V3(x1, y0 + high, zf - 0.12), V3(x0, y0 + high, zf - 0.12),
                .pane, V3(0.5, 0.55, 0.5))
        }
        for x in [x0, x1] { box(x - 0.01, x + 0.01, y0 + foot, y0 + high, zf - 0.14, zf - 0.10, .chrome, V3(0.7, 0.7, 0.7), 5, upTo: 1) }
        // tongued boards
        each(1) { m2, l in
            m2.bx(x0, x1, self.y0, self.y0 + 0.09, zf, zf + 0.010, m, c * 0.5)
            m2.bx(x0, x1, self.y0 + foot - 0.035, self.y0 + foot, zf, zf + 0.022, m, c * 1.1)
            let n = max(3, Int((x1 - x0) / (l == 0 ? 0.105 : 0.21)))
            for i in 0..<n {
                let a = mix(x0, x1, (Float(i) + 0.08) / Float(n)), b = mix(x0, x1, (Float(i) + 0.92) / Float(n))
                m2.bx(a, b, self.y0 + 0.09, self.y0 + foot - 0.035, zf, zf + 0.012, m, c * (0.92 + 0.16 * abs(sin(Float(i) * 2.4))))
            }
        }
        var x = x0 + 0.4
        while x < x1 {
            lamps.append((V3(x, y0 + high - 0.05, zf - deep * 0.4), 0.10))
            x += 0.8
        }
    }
    func till(_ x: Float, _ y: Float, _ z: Float) {
        box(x - 0.14, x + 0.14, y, y + 0.10, z - 0.15, z + 0.12, .leather, V3(0.05, 0.05, 0.055), upTo: 1)
        box(x - 0.13, x + 0.13, y + 0.13, y + 0.34, z - 0.02, z + 0.0, .lens, V3(0.02, 0.022, 0.026), 23, upTo: 1)
    }
    /// planking, fluted or panelled front of a counter
    func counter(
        _ x0: Float, _ x1: Float, _ zf: Float, deep: Float = 0.6, high: Float = 0.98, _ m: M, _ c: V3, top: (M, V3), ribs: Bool = true
    ) {
        box(x0, x1, y0, y0 + high, zf - deep, zf, m, c, 7, s: true)
        box(x0 - 0.03, x1 + 0.03, y0 + high, y0 + high + 0.04, zf - deep, zf + 0.05, top.0, top.1, 15)
        if ribs {
            var x = x0 + 0.05
            while x < x1 - 0.3 {
                let e = min(x + 0.55, x1 - 0.05)
                each(1) { m2, l in
                    m2.bx(x, e, self.y0 + 0.12, self.y0 + 0.15, zf, zf + 0.014, m, c * 1.05)
                    m2.bx(x, e, self.y0 + high - 0.10, self.y0 + high - 0.07, zf, zf + 0.014, m, c * 1.05)
                    m2.bx(x, x + 0.03, self.y0 + 0.15, self.y0 + high - 0.10, zf, zf + 0.014, m, c * 1.05)
                    m2.bx(e - 0.03, e, self.y0 + 0.15, self.y0 + high - 0.10, zf, zf + 0.014, m, c * 1.05)
                }
                x += 0.62
            }
        }
    }

    /// shelves along a side wall (s -1 left, 1 right) from z0 back to z1, with goods on them
    func aisle(
        _ s: Float, _ z0: Float, _ z1: Float, _ ys: [Float], _ m: M, _ c: V3, _ sets: [([Good], Float, [V3])], deep: Float = 0.24,
        k: Float = 1
    ) {
        let X = s * w / 2
        for (i, y) in ys.enumerated() {
            let x0 = min(X, X - s * deep), x1 = max(X, X - s * deep)
            box(x0, x1, y - 0.024, y, z1, z0, m, c, 15)
            each(1) { q, _ in
                for z in [z0 - 0.06, (z0 + z1) / 2, z1 + 0.06] {
                    q.slab(
                        min(X, X - s * deep * 0.8), max(X, X - s * deep * 0.8), y - 0.07, y - 0.024, z - 0.01, z + 0.01, 9, .iron, Fit.iron,
                        31)
                }
            }
            let (g, gap, dyes) = sets[i % sets.count]
            if g.isEmpty { continue }
            var z = z0 - gap * 0.6
            while z > z1 + gap * 0.4 {
                if !r.chance(0.05) {
                    put(
                        r.pick(g), V3(X - s * deep * 0.5 + r.r(-0.012, 0.012), y, z), -s * .pi / 2 + r.r(-0.15, 0.15),
                        k: k * r.r(0.95, 1.05), r.pick(dyes), upTo: 1)
                }
                z -= gap
            }
            lod[2].slab(
                min(X, X - s * deep * 0.8), max(X, X - s * deep * 0.8), y, y + 0.16, z1 + 0.05, z0 - 0.05, 9, .felt,
                r.pick(dyes) * 0.5 + V3(0.10, 0.08, 0.05), 7)
        }
    }
    func fromagerie(_ st: Float) {
        room(wall: V3(0.80, 0.78, 0.70), floor: (.lens, V3(0.46, 0.42, 0.36)))
        fill = 0.30
        let a = -w / 2, b = w / 2, straw = V3(0.62, 0.48, 0.24)
        each { m, l in
            for (z, x0, x1) in [(-self.d + 0.012, a, b)] {
                let k = [0.15, 0.6, 9][l] as Float
                var y = self.y0
                while y < 2.0 {
                    m.sheet(
                        V3(x0, y, z), V3(x1, y, z), V3(x1, min(y + k, 2.0) - 0.006, z), V3(x0, min(y + k, 2.0) - 0.006, z), 0.3, .lens,
                        V3(0.80, 0.79, 0.74))
                    y += k
                }
            }
        }
        let s = steps(a + 0.05, b - 0.05, st, -0.06, 3, rise: 0.13, run: 0.33, .wood, Fit.oak)
        for (i, q) in s.enumerated() {
            box(a + 0.08, b - 0.08, q.y, q.y + 0.012, q.z - 0.14, q.z + 0.14, .felt, straw, 7)
            if i == 0 {
                spread(
                    [G.bloomy, G.washed, G.pyramid, G.fresh, G.log], a + 0.1, b - 0.1, q.y + 0.012, q.z + 0.05, gap: 0.135,
                    mass: V3(0.80, 0.74, 0.60), tall: 0.04)
                spread([G.bloomy, G.fresh, G.pyramid, G.washed], a + 0.16, b - 0.1, q.y + 0.012, q.z - 0.08, gap: 0.128)
                spread([G.bloomy, G.washed], a + 0.3, a + 1.4, q.y + 0.044, q.z - 0.08, gap: 0.128, miss: 0.35)
            } else if i == 1 {
                spread(
                    [G.wheelSoft, G.blue, G.tommeCut, G.red, G.tomme], a + 0.15, b - 0.1, q.y + 0.012, q.z, gap: 0.36, yaw: -0.5, turn: 0.5,
                    mass: V3(0.72, 0.60, 0.38), tall: 0.09)
            } else {
                spread(
                    [G.mountainCut, G.tomme, G.mountain, G.blue], a + 0.3, b - 0.2, q.y + 0.012, q.z, gap: 0.56, yaw: -0.9, turn: 0.3,
                    mass: V3(0.52, 0.36, 0.16), tall: 0.11)
                spread([G.tomme, G.tommeCut], a + 0.4, b - 0.4, q.y + 0.117, q.z - 0.02, gap: 0.56, yaw: -0.6, miss: 0.3)
            }
        }
        for i in 0..<Int(w / 0.3) {
            put(
                G.tags[[7, 9, 10, 8, 11, 35][i % 6]], V3(a + 0.2 + Float(i) * 0.3 + r.r(-0.03, 0.03), s[i % 2].y + 0.02, s[i % 2].z + 0.12),
                r.r(-0.15, 0.15))
        }
        glassCase(a + 1.35, b - 0.35, -2.55, .wood, V3(0.20, 0.27, 0.22))
        let cy = y0 + 0.65
        spread([G.wedge, G.bloomy, G.washed, G.blue], a + 1.45, b - 0.45, cy, -2.75, gap: 0.21, turn: 0.4, mass: V3(0.8, 0.66, 0.4))
        spread([G.wheelSoft, G.tommeCut, G.red], a + 1.5, b - 0.45, cy, -3.05, gap: 0.38, turn: 0.5)
        spread(
            [G.mountain, G.mountainCut, G.tomme], a + 1.6, b - 0.8, y0 + 1.245, -2.95, gap: 0.62, yaw: -0.8, turn: 0.3,
            mass: V3(0.5, 0.35, 0.16))
        spread([G.tomme], a + 1.6, b - 0.8, y0 + 1.35, -2.95, gap: 0.62, miss: 0.2)
        till(b - 0.62, y0 + 1.245, -2.95)
        let ys: [Float] = [0.75, 1.15, 1.55, 1.95, 2.35]
        rack(a + 0.2, b - 0.2, ys, -d + 0.02, -d + 0.42, .wood, Fit.oak, top: 2.62)
        for (i, y) in ys.enumerated() {
            if i < 3 {
                spread(
                    [G.mountain, G.tomme, G.mountainCut], a + 0.45, b - 0.4, y, -d + 0.24, gap: 0.64, mass: V3(0.45, 0.31, 0.15), tall: 0.11
                )
                spread([G.mountain, G.tomme], a + 0.45, b - 0.4, y + 0.107, -d + 0.24, gap: 0.64, miss: 0.35)
            } else {
                spread(
                    G.bottles + [G.jar], a + 0.3, b - 0.3, y, -d + 0.3, gap: 0.11, dyes: [V3(0.5, 0.2, 0.03), V3(0.3, 0.02, 0.03)],
                    mass: V3(0.10, 0.08, 0.05), tall: 0.26)
            }
        }
        for i in 0..<5 {
            let x = a + 0.7 + Float(i) * (w - 1.4) / 4
            if i % 2 == 0 {
                for k in 0..<3 { put(G.red, V3(x, 2.42 - Float(k) * 0.16, -0.55), Float(k), k: 0.55) }
                each { m, _ in m.beam(V3(x, 2.50, -0.55), V3(x, self.h, -0.55), 0.008, .felt, straw) }
            }
        }
        for i in 0..<3 {
            pendant(
                a + w * (Float(i) + 0.5) / 3, 2.35, -2.8, [V2(0.17, 0), V2(0.15, 0.05), V2(0.06, 0.13), V2(0.03, 0.16)], .paint,
                V3(0.05, 0.09, 0.07), glow: V3(1, 0.8, 0.5), 1.4)
        }
        spots(5, z: -0.42, 1.15)
        aisle(
            -1, -1.15, -d + 0.6, [0.95, 1.38, 1.81, 2.24], .wood, Fit.oak,
            [
                ([G.jar], 0.085, [V3(0.62, 0.34, 0.04), V3(0.40, 0.05, 0.03), V3(0.55, 0.42, 0.10)]),
                ([G.tomme, G.blue], 0.27, [V3(1, 1, 1)]), ([G.bottles[0], G.bottles[3], G.bottles[6]], 0.105, [V3(1, 1, 1)]),
                ([G.crock, G.jar], 0.16, [V3(0.62, 0.55, 0.42), V3(0.30, 0.14, 0.07), V3(0.20, 0.30, 0.34)])
            ])
        put(G.bunches[3], V3(a + 0.3, y0 + 0.0, -1.5))
        each { m, _ in m.card(V3(b - 0.02, 1.35, -1.2), V3(0, 0, -0.6), V3(0, 0.6, 0), .menu, 3) }
    }

    func boulangerie(_ st: Float) {
        room(wall: V3(0.88, 0.86, 0.78), floor: (.lens, V3(0.55, 0.46, 0.36)), dado: V3(0.40, 0.50, 0.45))
        let a = -w / 2, b = w / 2
        let s = steps(a + 0.05, b - 0.05, st, -0.05, 2, rise: 0.15, run: 0.34, .lens, Fit.marble)
        let trays: [(Good, [V3], Float, V3)] = [
            (G.tart, [V3(0.62, 0.02, 0.03)], 0.10, V3(0.6, 0.1, 0.08)), (G.tart, [V3(0.86, 0.66, 0.06)], 0.10, V3(0.85, 0.65, 0.1)),
            (G.eclair, [V3(0.09, 0.035, 0.015), V3(0.30, 0.14, 0.05)], 0.055, V3(0.2, 0.1, 0.05)),
            (G.croissant, [V3(1, 1, 1)], 0.15, V3(0.6, 0.3, 0.1)), (G.choco, [V3(1, 1, 1)], 0.122, V3(0.6, 0.3, 0.1)),
            (G.tart, [V3(0.10, 0.02, 0.10)], 0.10, V3(0.12, 0.04, 0.12)),
            (G.macaron, [V3(0.80, 0.42, 0.48), V3(0.55, 0.66, 0.32), V3(0.30, 0.13, 0.06), V3(0.90, 0.74, 0.32)], 0.05, V3(0.7, 0.5, 0.4))
        ]
        let tw: Float = 0.52, n = Int((w - 0.2) / (tw + 0.05))
        for (j, q) in s.enumerated() {
            for i in 0..<n {
                let x = a + 0.14 + (tw + 0.05) * Float(i), t = trays[(i * 3 + j * 2) % trays.count]
                let wood = t.0 === G.croissant || t.0 === G.choco, cakes = j == 1 && i % 3 == 1,
                    top: Float = wood && !cakes ? 0.013 : 0.0055
                put(G.trays[wood && !cakes ? 1 : 0], V3(x + tw / 2, q.y, q.z - 0.005))
                if cakes {
                    let c = (i / 3) * 2
                    put(G.cakes[c % 4], V3(x + 0.135, q.y + top, q.z), 0.3, V3(1, 1, 1), V3(0.62, 0.035, 0.035))
                    put(G.cakes[(c + 1) % 4], V3(x + 0.385, q.y + top, q.z), 1.1, V3(1, 1, 1), V3(0.62, 0.035, 0.035))
                    put(G.tags[32], V3(x + tw / 2, q.y, q.z + 0.15), k: 0.85)
                    continue
                }
                let turnd: Float = t.0 === G.eclair ? .pi / 2 : (t.0 === G.choco ? 0.62 : 0)
                for z in [q.z - 0.08, q.z + 0.06] {
                    spread(
                        [t.0], x + 0.01, x + tw - 0.01, q.y + top, z, gap: t.2, dyes: t.1, yaw: turnd, turn: 0.08, off: 0.004,
                        mass: z > q.z ? t.3 : nil, tall: 0.03)
                }
                put(G.tags[25 + (i * 3 + j * 2) % trays.count], V3(x + tw / 2, q.y, q.z + 0.15), k: 0.85)
            }
        }
        // tall baskets of baguettes behind the counter
        glassCase(a + 1.3, b - 0.3, -2.4, .wood, V3(0.34, 0.20, 0.10))
        let cy = y0 + 0.65
        spread([G.croissant], a + 1.4, a + 2.5, cy, -2.62, gap: 0.15, mass: V3(0.6, 0.3, 0.1))
        spread([G.choco], a + 1.4, a + 2.5, cy, -2.85, gap: 0.125, yaw: 0.6)
        spread(
            G.cakes, a + 2.65, b - 0.4, cy, -2.75, gap: 0.27, dyes: [V3(0.60, 0.035, 0.035)], turn: 3, off: 0.004, mass: V3(0.5, 0.3, 0.2))
        spread([G.jar], a + 1.4, a + 2.4, y0 + 1.245, -2.85, gap: 0.09, dyes: [V3(0.50, 0.03, 0.02), V3(0.70, 0.35, 0.03)])
        till(b - 0.7, y0 + 1.245, -2.8)
        let ys: [Float] = [1.32, 1.72, 2.12]
        for (i, y) in ys.enumerated() {
            board(a + 0.25, b - 0.25, y, -d + 0.02, -d + 0.42, .boards, V3(1.1, 0.8, 0.5))
            if i == 0 {
                spread(
                    [G.boule, G.country], a + 0.35, b - 0.35, y, -d + 0.24, gap: 0.31, yaw: 0.6, turn: 0.4, mass: V3(0.42, 0.22, 0.09),
                    tall: 0.12)
            } else if i == 1 {
                spread(
                    [G.batard, G.country, G.boule], a + 0.35, b - 0.35, y, -d + 0.24, gap: 0.30, yaw: 1.4, turn: 0.3,
                    mass: V3(0.42, 0.22, 0.09), tall: 0.1)
            } else {
                spread([G.boule, G.batard], a + 0.35, b - 0.35, y, -d + 0.24, gap: 0.34, turn: 0.5, mass: V3(0.42, 0.22, 0.09), tall: 0.1)
            }
        }
        for i in 0..<5 {
            let x = a + 0.6 + Float(i) * (w - 1.2) / 4
            box(x - 0.30, x + 0.30, y0 + 0.45, y0 + 0.80, -d + 0.05, -d + 0.38, .boards, V3(1.0, 0.72, 0.42), 7)
            for k in 0..<11 {
                put(
                    r.chance(0.7) ? G.baguette : G.ficelle,
                    V3(x - 0.25 + Float(k) * 0.05, y0 + 1.03 + r.r(-0.04, 0.04), -d + 0.24 + r.r(-0.07, 0.07)), 0, V3(1, 1, 1),
                    tip: simd_quatf(angle: 1.35 + r.r(-0.07, 0.10), axis: V3(0, 0, 1)), upTo: 1)
            }
            lod[2].slab(x - 0.28, x + 0.28, y0 + 0.8, y0 + 1.33, -d + 0.1, -d + 0.34, 9, .felt, V3(0.56, 0.32, 0.12))
        }
        aisle(
            -1, -0.95, -2.9, [1.12, 1.52, 1.92], .wood, Fit.oak,
            [
                ([G.jar], 0.084, [V3(0.50, 0.03, 0.02), V3(0.70, 0.35, 0.03), V3(0.16, 0.03, 0.10)]),
                ([G.gift], 0.17, [V3(0.62, 0.20, 0.16), V3(0.72, 0.62, 0.44), V3(0.16, 0.26, 0.24)]),
                ([G.crock], 0.17, [V3(0.66, 0.60, 0.50), V3(0.24, 0.12, 0.07)])
            ])
        for i in 0..<3 { globe(a + w * (Float(i) + 0.5) / 3, 2.72, -2.3, 0.12, 1.5) }
        spots(4, z: -0.5, 0.7)
    }

    func books(_ x0: Float, _ x1: Float, _ y: Float, _ z: Float, fill f: Float = 0.94) {  // standing backs, each its own height
        var x = x0
        var far = x0
        let deep: Float = 0.15
        while x < x1 - 0.03 {
            let t = r.r(0.016, 0.044), hh = r.r(0.17, 0.25), i = r.i(64), zz = z + r.r(-0.012, 0.012)
            if r.f() > f {
                x += r.r(0.04, 0.16)
                if r.chance(0.5) {
                    put(G.books[r.i(16)], V3(min(x + 0.075, x1 - 0.08), y, z), r.r(-0.1, 0.1), upTo: 1)
                    x += 0.16
                }
                continue
            }
            let u = Print.spine.uv(i), lean: Float = 0
            for l in 0..<2 {
                let m = lod[l]
                m.quad(V3(x, y, zz), V3(x + t, y, zz), V3(x + t + lean, y + hh, zz), V3(x + lean, y + hh, zz), .wares, V3(1, 1, 1), uv: u)
                if l == 0 {
                    m.quad(
                        V3(x, y + hh, zz), V3(x + t, y + hh, zz), V3(x + t, y + hh, zz - deep), V3(x, y + hh, zz - deep), .felt,
                        V3(0.82, 0.78, 0.66))
                }
            }
            x += t + 0.0015
        }
        while far < x1 - 0.05 {
            let u0 = V2(Float(r.i(32)) * 32 / 2048, 1), n = Float(min(0.62, x1 - far)), k = n / 0.62 * 0.45
            let v0 = Float(Print.spine.row.y) / 2048, v1 = v0 + 0.125
            lod[2].quad(
                V3(far, y, z), V3(far + n, y, z), V3(far + n, y + 0.21, z), V3(far, y + 0.21, z), .wares, V3(0.9, 0.9, 0.9),
                uv: (V2(u0.x, v1), V2(u0.x + k, v1), V2(u0.x + k, v0), V2(u0.x, v0)))
            far += 0.62
        }
    }

    func librairie(_ st: Float) {
        let g = V3(0.17, 0.085, 0.042)
        room(wall: V3(0.60, 0.53, 0.40), floor: (.boards, V3(0.62, 0.44, 0.28)))
        let a = -w / 2, b = w / 2
        let ys: [Float] = [0.42, 0.72, 1.02, 1.32, 1.62, 1.92, 2.22, 2.52]
        rack(a + 0.02, b - 0.02, ys, -d + 0.02, -d + 0.28, .wood, g, top: 2.84, div: 0.95)
        for y in ys {
            let n = max(1, Int(((w - 0.04) / 0.95).rounded())), p = (w - 0.04) / Float(n)
            for i in 0..<n { books(a + 0.04 + p * Float(i), a + p * Float(i + 1) - 0.01, y, -d + 0.24) }
        }
        // side walls lined with books too
        for s in [Float(-1), 1] {
            let keep = lod.map { $0.v.count }
            _ = keep
            let q = Fit(d - 1.1, 1, h, UInt64(77 + s))
            q.rack(-(d - 1.1) / 2, (d - 1.1) / 2, ys, -0.26, 0, .wood, g, top: 2.84, div: 0.9)
            let n = Int(((d - 1.1) / 0.9).rounded()), p = (d - 1.1) / Float(n)
            for y in ys {
                for i in 0..<n { q.books(-(d - 1.1) / 2 + p * Float(i) + 0.02, -(d - 1.1) / 2 + p * Float(i + 1) - 0.02, y, -0.03) }
            }
            for l in 0..<3 {
                lod[l].append(
                    q.lod[l],
                    simd_float4x4(
                        translationQuat: V3(s * (w / 2 - 0.27), 0, -0.85 - (d - 1.1) / 2),
                        simd_quatf(angle: -s * .pi / 2, axis: V3(0, 1, 0))))
            }
        }
        // window: new books on small stands over a cloth
        let s = steps(a + 0.04, b - 0.04, st, -0.05, 3, rise: 0.16, run: 0.24, .felt, V3(0.16, 0.025, 0.025))
        for (j, q) in s.enumerated() {
            var x = a + 0.2 + Float(j % 2) * 0.1
            while x < b - 0.12 {
                let i = r.i(16)
                if r.chance(0.12) {
                    for k in 0..<(2 + r.i(4)) {
                        put(
                            G.books[(i + k) % 16], V3(x + r.r(-0.01, 0.01), q.y + 0.011 + Float(k) * 0.022, q.z), r.r(-0.3, 0.3),
                            V3(1, 1, 1), tip: simd_quatf(angle: -.pi / 2, axis: V3(1, 0, 0)), upTo: 1)
                    }
                } else {
                    put(
                        G.books[i], V3(x, q.y + 0.004, q.z + 0.02), r.r(-0.10, 0.10), V3(1, 1, 1) * r.r(0.92, 1.16),
                        tip: simd_quatf(angle: -0.24, axis: V3(1, 0, 0)))
                }
                x += r.r(0.17, 0.24)
            }
        }
        // tables with flat piles
        for (cx, cz) in [(-w * 0.20, Float(-1.9)), (w * 0.22, Float(-2.5))] {
            let hw: Float = 0.72
            box(cx - hw, cx + hw, y0 + 0.70, y0 + 0.75, cz - 0.42, cz + 0.42, .wood, g * 1.7, 15, s: true)
            for (sx, sz) in [(-1, -1), (1, -1), (-1, 1), (1, 1)] as [(Float, Float)] {
                box(
                    cx + sx * (hw - 0.05) - 0.03, cx + sx * (hw - 0.05) + 0.03, y0, y0 + 0.70, cz + sz * 0.37 - 0.03, cz + sz * 0.37 + 0.03,
                    .wood, g * 1.7, 21)
            }
            for i in 0..<8 {
                for j in 0..<3 {
                    let n = 1 + r.i(7), id = r.i(16)
                    for k in 0..<n where k == n - 1 || k % 2 == 0 || n < 5 {
                        put(
                            G.books[id], V3(cx - hw + 0.11 + Float(i) * 0.18, y0 + 0.761 + Float(k) * 0.022, cz + 0.36 - Float(j) * 0.25),
                            r.r(-0.05, 0.05), V3(1, 1, 1), tip: simd_quatf(angle: -.pi / 2, axis: V3(1, 0, 0)), upTo: 1)
                    }
                }
            }
            lod[2].slab(cx - hw, cx + hw, y0 + 0.75, y0 + 0.86, cz - 0.4, cz + 0.4, 9, .felt, V3(0.55, 0.42, 0.32))
        }
        each(1) { m, l in
            m.beam(V3(b - 0.6, self.y0, -1.6), V3(b - 0.42, 2.7, -1.6 - 0.9), 0.045, .wood, Fit.oak)
            m.beam(V3(b - 0.6, self.y0, -2.0), V3(b - 0.42, 2.7, -2.9), 0.045, .wood, Fit.oak)
            for k in 1..<9 {
                let t = Float(k) / 9
                m.beam(
                    V3(b - 0.6 + 0.18 * t, self.y0 + 2.58 * t, -1.6 - 0.9 * t), V3(b - 0.6 + 0.18 * t, self.y0 + 2.58 * t, -2.0 - 0.9 * t),
                    0.03, .wood, Fit.oak)
            }
        }
        put(G.lampe, V3(-w * 0.20 + 0.5, y0 + 0.75, -2.15))
        lamp(V3(-w * 0.20 + 0.5, y0 + 1.35, -2.0), 0.4)
        for i in 0..<3 {
            pendant(
                a + w * (Float(i) + 0.5) / 3, 2.45, -2.1, [V2(0.16, 0), V2(0.155, 0.05), V2(0.07, 0.14), V2(0.03, 0.17)], .paint,
                V3(0.02, 0.07, 0.045), glow: V3(1, 0.75, 0.42), 1.5)
        }
        spots(5, z: -0.45, 0.65)
        put(G.plants[1], V3(b - 0.35, st + 0.33, -0.55), k: 0.8)
    }

    func cave(_ st: Float) {
        let g = V3(0.30, 0.17, 0.085)
        room(wall: V3(0.52, 0.45, 0.36), .ashlar, floor: (.lens, V3(0.30, 0.24, 0.20)), ceil: V3(0.50, 0.42, 0.32))
        fill = 0.30
        let a = -w / 2, b = w / 2
        // bins with lying bottles: only the ends show
        let cell: Float = 0.44, nx = Int((w - 0.1) / cell), ny = 6
        for i in 0...nx {
            let x = a + 0.05 + Float(i) * cell
            box(x - 0.014, x + 0.014, y0, y0 + Float(ny) * 0.42, -d, -d + 0.34, .boards, g * 2.4, 5)
        }
        for j in 0...ny { board(a + 0.05, a + 0.05 + Float(nx) * cell, y0 + Float(j) * 0.42 + 0.02, -d, -d + 0.34, .boards, g * 2.4) }
        for i in 0..<nx {
            for j in 0..<ny {
                let x = a + 0.05 + (Float(i) + 0.5) * cell, y = y0 + Float(j) * 0.42 + 0.02,
                    foil = r.pick([
                        V3(0.22, 0.012, 0.02), V3(0.03, 0.03, 0.035), V3(0.42, 0.30, 0.10), V3(0.04, 0.10, 0.06), V3(0.40, 0.37, 0.32)
                    ])
                for k in 0..<(r.chance(0.2) ? 7 : 12) {
                    let row = k / 4, cx = x - 0.15 + Float(k % 4) * 0.095 + (row % 2 == 1 ? 0.03 : 0), cy = y + 0.045 + Float(row) * 0.083
                    put(G.lying, V3(cx, cy, -d + 0.03), 0, foil)
                }
                lod[2].slab(x - 0.18, x + 0.18, y, y + 0.26, -d + 0.02, -d + 0.28, 9, .felt, V3(0.05, 0.035, 0.025))
            }
        }
        // window: cases, bottles standing in groups, a barrel
        let s = steps(a + 0.04, b - 0.04, st, -0.27, 3, rise: 0.17, run: 0.25, .boards, g * 2.2)
        for (j, q) in s.enumerated() {
            spread(
                Array(G.bottles[(j * 3)..<min(j * 3 + 4, 10)]), a + 0.12, b - 0.10, q.y, q.z + 0.04, gap: 0.118, turn: 0.25, miss: 0.08,
                mass: V3(0.06, 0.06, 0.03), tall: 0.28)
            if j < 2 { spread(G.bottles, a + 0.18, b - 0.10, q.y, q.z - 0.06, gap: 0.118, turn: 0.25, miss: 0.35) }
        }
        for i in 0..<Int(w / 0.45) { put(G.tags[2 + (i * 3) % 5], V3(a + 0.3 + Float(i) * 0.45, s[i % 2].y, s[i % 2].z + 0.11)) }
        func barrel(_ x: Float, _ z: Float) {
            each { m, l in
                m.lathe(
                    V3(x, self.y0, z),
                    [
                        V2(0.27, 0), V2(0.34, 0.22), V2(0.355, 0.44), V2(0.34, 0.66), V2(0.27, 0.88), V2(0.25, 0.88), V2(0.25, 0.86),
                        V2(0.001, 0.86)
                    ], [26, 12, 6][l], .boards, g * 2.2)
                if l < 2 {
                    for (y, r) in [(Float(0.08), Float(0.30)), (0.24, 0.348), (0.62, 0.350), (0.79, 0.302)] {
                        m.lathe(
                            V3(x, self.y0 + y, z), [V2(r - 0.002, -0.02), V2(r + 0.006, -0.02), V2(r + 0.006, 0.02), V2(r - 0.002, 0.02)],
                            l == 0 ? 26 : 12, .iron, V3(0.14, 0.13, 0.12))
                    }
                }
            }
        }
        refit { close in
            if !close { barrel(-w * 0.16, -1.9) }
            barrel(w * 0.26, -2.5)
            if !close {
                for i in 0..<5 {
                    put(G.bottles[i * 2], V3(-w * 0.16 + cos(Float(i) * 1.26) * 0.14, y0 + 0.88, -1.9 + sin(Float(i) * 1.26) * 0.14))
                }
            }
        }
        for i in 0..<4 {
            put(G.bottles[i * 2 + 1], V3(w * 0.26 + cos(Float(i) * 1.6) * 0.13, y0 + 0.88, -2.5 + sin(Float(i) * 1.6) * 0.13))
        }
        for i in 0..<3 {
            let x = b - 0.35, y = y0 + Float(i) * 0.20
            box(x - 0.27, x + 0.27, y, y + 0.19, -1.55, -1.15, .boards, g * 2.6 * r.r(0.85, 1.1), 7)
        }
        counter(a + 0.15, a + 1.45, -2.9, .wood, V3(0.13, 0.05, 0.03), top: (.zinc, V3(0.7, 0.7, 0.7)))
        till(a + 0.5, y0 + 1.02, -3.15)
        put(G.bottles[6], V3(a + 1.0, y0 + 1.02, -3.1))
        put(G.plants[3], V3(a + 1.25, y0 + 1.02, -3.2), k: 0.6)
        for i in 0..<3 {
            pendant(
                a + w * (Float(i) + 0.5) / 3, 2.35, -2.2, [V2(0.10, 0), V2(0.13, 0.05), V2(0.11, 0.16), V2(0.03, 0.22)], .gold,
                V3(0.70, 0.42, 0.18), glow: V3(1, 0.66, 0.32), 1.9)
        }
        spots(4, z: -0.6, 1.0)
        lamp(V3(-w * 0.25, h - 0.3, -3.1), 1.0)
        lamp(V3(w * 0.25, h - 0.3, -3.1), 1.0)
        for s in [Float(-1), 1] {
            aisle(
                s, -1.65, -d + 0.45, s < 0 ? [1.35, 1.78, 2.21] : [0.95, 1.36, 1.78, 2.21], .boards, g * 2.4,
                [
                    (Array(G.bottles[0..<4]), 0.105, [V3(1, 1, 1)]), (Array(G.bottles[4..<8]), 0.105, [V3(1, 1, 1)]),
                    (Array(G.bottles[6..<10]), 0.105, [V3(1, 1, 1)])
                ], deep: 0.20)
        }
    }

    func fleuriste(_ st: Float) {
        room(wall: V3(0.36, 0.42, 0.34), floor: (.lens, V3(0.36, 0.36, 0.34)))
        let a = -w / 2, b = w / 2, zinc = [V3(0.60, 0.61, 0.62), V3(0.50, 0.52, 0.50), V3(0.70, 0.69, 0.66)]
        func pail(_ x: Float, _ y: Float, _ z: Float, _ i: Int, _ k: Float = 1) {
            put(G.bucket, V3(x, y, z), r.r(0, 6), k: k, r.pick(zinc))
            put(G.bunches[i % 10], V3(x, y + 0.13 * k, z), r.r(0, 6), k: k * r.r(1.0, 1.15))
        }
        refit { close in
            let door = way
            if close { way = (0.80, 2.11, -1.40) }
            for (j, z) in [Float(-0.28), -0.68, -1.10].enumerated() {
                let y = st + Float(j) * 0.20
                box(a + 0.05, b - 0.05, y0, y, z - 0.20, z + 0.20, .boards, V3(0.42, 0.40, 0.35) * 1.6, 3)
                var x = a + 0.28 + Float(j % 2) * 0.12
                var i = j * 4
                while x < b - 0.2 {
                    pail(x, y, z, i + r.i(2), r.r(0.86, 1.05))
                    i += 1
                    x += r.r(0.31, 0.38)
                }
            }
            way = door
        }
        for i in 0..<Int(w / 0.8) {
            let x = a + 0.5 + Float(i) * 0.8
            put(i % 2 == 0 ? G.plants[1] : G.plants[0], V3(x, 2.35 + r.r(-0.1, 0.15), -0.7), r.r(0, 6), k: 1.2)
            put(G.planter, V3(x, 2.18, -0.7), k: 1.0, V3(0.52, 0.26, 0.15))
            each { m, _ in
                for s in [Float(-1), 1] { m.beam(V3(x + s * 0.10, 2.37, -0.7), V3(x, self.h, -0.7), 0.006, .felt, V3(0.55, 0.48, 0.36)) }
            }
        }
        counter(a + 0.5, a + 2.2, -2.7, .boards, V3(0.9, 0.7, 0.5), top: (.lens, Fit.marble))
        pail(a + 0.8, y0 + 1.02, -2.95, 1, 0.8)
        till(a + 1.7, y0 + 1.02, -2.95)
        each { m, l in
            m.lathe(
                V3(a + 1.25, self.y0 + 1.10, -3.0), [V2(0.001, -0.06), V2(0.06, -0.06), V2(0.06, 0.06), V2(0.001, 0.06)], [14, 8, 4][l],
                .felt, V3(0.55, 0.42, 0.28))
        }
        for (j, y) in [Float(0.5), 1.05, 1.6, 2.15].enumerated() {
            board(a + 0.15, b - 0.15, y, -d + 0.02, -d + 0.38, .boards, V3(0.8, 0.75, 0.62))
            var x = a + 0.35
            while x < b - 0.25 {
                if r.chance(0.35) {
                    put(
                        G.vase, V3(x, y, -d + 0.2), k: r.r(0.6, 1),
                        r.pick([V3(0.14, 0.24, 0.24), V3(0.70, 0.66, 0.58), V3(0.30, 0.10, 0.06), V3(0.05, 0.07, 0.14)]))
                } else {
                    put(G.planter, V3(x, y, -d + 0.2), k: 0.85, r.pick([V3(0.50, 0.25, 0.14), V3(0.72, 0.69, 0.62), V3(0.20, 0.25, 0.24)]))
                    put(
                        G.plants[(j + Int(x * 5) + 20) % 4 == 2 ? 0 : (j + Int(x * 5) + 20) % 4], V3(x, y + 0.13, -d + 0.2), r.r(0, 6),
                        k: 0.95)
                }
                x += r.r(0.3, 0.42)
            }
        }
        for (x, z) in [(b - 0.5, Float(-2.2)), (w * 0.12, -3.2), (b - 0.9, -3.1)] {
            put(G.planter, V3(x, y0, z), k: 1.7, V3(0.46, 0.44, 0.40))
            put(G.plants[2], V3(x, y0 + 0.28, z), r.r(0, 6), k: r.r(1.2, 1.5))
        }
        for i in 0..<2 { globe(a + w * (Float(i) + 0.5) / 2, 2.65, -2.2, 0.13, 1.7) }
        spots(4, z: -0.9, 1.0)
    }

    func cafe(_ st: Float, bistro: Bool) {
        let g = bistro ? V3(0.22, 0.09, 0.045) : V3(0.13, 0.055, 0.028)
        room(
            wall: bistro ? V3(0.70, 0.47, 0.15) : V3(0.74, 0.62, 0.42), floor: (.lens, V3(0.34, 0.28, 0.22)), ceil: V3(0.70, 0.62, 0.48),
            dado: g)
        let a = -w / 2, b = w / 2
        each { m, l in
            if l < 2 {
                let k: Float = 0.30
                for i in 0..<Int(self.w / k) {
                    for j in 0..<Int((self.d - 0.1) / k) where (i + j) % 2 == 0 {
                        let x = a + Float(i) * k, z = -Float(j) * k - 0.05
                        m.quad(
                            V3(x, self.y0 + 0.002, z), V3(x + k, self.y0 + 0.002, z), V3(x + k, self.y0 + 0.002, z - k),
                            V3(x, self.y0 + 0.002, z - k), .lens, bistro ? V3(0.30, 0.06, 0.035) : V3(0.07, 0.06, 0.055))
                    }
                }
            }
        }
        // bar with a zinc top, bottles and a mirror behind
        let bx0 = a + (bistro ? 0.4 : 1.6), bx1 = b - 0.5, zf = -d + 1.25
        counter(bx0, bx1, zf, deep: 0.55, high: 1.06, .wood, g, top: (.zinc, V3(0.85, 0.84, 0.80)))
        each(1) { m, l in m.beam(V3(bx0, self.y0 + 0.20, zf + 0.14), V3(bx1, self.y0 + 0.20, zf + 0.14), 0.035, .gold, Fit.brass) }
        box(bx0, bx1, 1.35, 2.55, -d + 0.02, -d + 0.03, .chrome, V3(0.62, 0.62, 0.60), 1)
        box(bx0 - 0.08, bx1 + 0.08, 2.55, 2.70, -d, -d + 0.10, .wood, g)
        for x in [bx0 - 0.08, bx1] { box(x, x + 0.08, 1.1, 2.55, -d, -d + 0.08, .wood, g) }
        for y in [Float(1.32), 1.72, 2.12] {
            board(bx0, bx1, y, -d + 0.03, -d + 0.20, .lens, V3(0.20, 0.22, 0.21), t: 0.014)
            spread(
                G.bottles, bx0 + 0.05, bx1 - 0.05, y, -d + 0.12, gap: 0.095, turn: 0.4, k: 0.95, miss: 0.08, mass: V3(0.12, 0.09, 0.04),
                tall: 0.26)
        }
        spread([G.cup], bx0 + 0.3, bx0 + 1.2, y0 + 1.10, zf - 0.38, gap: 0.09, dyes: [Fit.white], mass: Fit.white, tall: 0.05)
        spread([G.cup], bx0 + 0.3, bx0 + 1.2, y0 + 1.162, zf - 0.38, gap: 0.09, dyes: [Fit.white], miss: 0.2)
        let mx = bx1 - 0.7  // coffee machine
        box(mx - 0.38, mx + 0.38, y0 + 1.10, y0 + 1.50, zf - 0.50, zf - 0.08, .chrome, V3(0.66, 0.64, 0.60), 7)
        box(mx - 0.40, mx + 0.40, y0 + 1.50, y0 + 1.54, zf - 0.52, zf - 0.06, .gold, Fit.brass, 7)
        each(1) { m, l in
            for s in [Float(-0.2), 0.2] {
                m.cyl(V3(mx + s, self.y0 + 1.54, zf - 0.3), 0.05, 0.02, 10, .iron, Fit.iron)
                m.beam(V3(mx + s, self.y0 + 1.28, zf - 0.08), V3(mx + s, self.y0 + 1.26, zf + 0.08), 0.025, .wood, V3(0.05, 0.03, 0.02))
            }
        }
        spread([G.cup], mx - 0.3, mx + 0.3, y0 + 1.54, zf - 0.38, gap: 0.085, dyes: [Fit.white])
        refit { close in
            var x = bx0 + 0.45
            while x < bx1 - 0.3 {
                if r.chance(0.75) {
                    let z = zf + 0.42 + r.r(-0.04, 0.08)
                    if !close || abs(x - gap) > 0.65 { put(G.stool, V3(x, y0, z)) }
                }
                x += r.r(0.58, 0.75)
            }
        }
        // tables along the windows and a bench on the wall
        let red = bistro ? V3(0.30, 0.025, 0.02) : V3(0.055, 0.10, 0.075)
        for (s, on) in [(Float(-1), true), (1, bistro)] where on {
            let bz0: Float = -d + 1.9, bz1: Float = -0.9
            if bz1 - bz0 > 0.8 {
                box(s < 0 ? a + 0.03 : b - 0.50, s < 0 ? a + 0.50 : b - 0.03, y0 + 0.12, y0 + 0.46, bz0, bz1, .leather, red, 7)
                box(s < 0 ? a + 0.03 : b - 0.13, s < 0 ? a + 0.13 : b - 0.03, y0 + 0.46, y0 + 1.02, bz0, bz1, .leather, red, 7)
            }
        }
        var tables: [V2] = []
        var tx = a + 0.95
        while tx < b - 0.6 {
            tables.append(V2(tx, -0.75 + r.r(-0.05, 0.05)))
            tx += r.r(1.25, 1.45)
        }
        tx = a + 0.95
        while tx < b - 0.7 && d > 4.0 {
            tables.append(V2(tx, -2.0 + r.r(-0.1, 0.1)))
            tx += r.r(1.5, 1.8)
        }
        for q in tables where abs(q.x - gap) > 0.98 && !inWay(q.x, 0.5, q.y, 0.42) {
            put(G.bistroTable, V3(q.x, y0, q.y))
            for s in [Float(-1), 1] where r.chance(0.92) && abs(q.x + s * 0.52 - gap) > 0.62 && !inWay(q.x + s * 0.51, 0.5, q.y, 0.10) {
                let c = (x: q.x + s * r.r(0.46, 0.56), z: q.y + r.r(-0.06, 0.06), turn: -s * .pi / 2 + r.r(-0.25, 0.25))
                chairs.append(c)
                put(G.bentwood, V3(c.x, y0, c.z), c.turn)
            }
            let ty = y0 + 0.745
            if r.chance(0.6) {
                put(G.cup, V3(q.x - 0.10, ty, q.y + 0.06), k: 0.9, Fit.white)
                put(G.plate, V3(q.x + 0.09, ty, q.y - 0.05), k: 0.7, Fit.white)
            } else {
                put(G.bottles[r.i(10)], V3(q.x + 0.05, ty, q.y - 0.08))
                put(G.jar, V3(q.x - 0.1, ty, q.y), k: 0.6, V3(0.5, 0.05, 0.03))
            }
            if bistro {
                each { m, l in
                    m.lathe(
                        V3(q.x, ty, q.y), [V2(0.32, -0.16), V2(0.312, 0.001), V2(0.001, 0.002)], [24, 12, 7][l], .cloth,
                        V3(0.80, 0.77, 0.70))
                }
            }
        }
        each { m, l in
            m.card(V3(a + 0.035, 1.30, -1.0), V3(0, 0, -0.62), V3(0, 0.62, 0), bistro ? .menu : .board, 1)
            m.card(V3(b - 0.035, 1.40, -1.9), V3(0, 0, 0.62), V3(0, 0.62, 0), bistro ? .menu : .board, 0)
        }
        let n = Int(w / 1.7)
        for i in 0..<n {
            let x = a + w * (Float(i) + 0.5) / Float(n)
            if bistro {
                pendant(
                    x, 2.25, -1.1, [V2(0.20, 0), V2(0.18, 0.06), V2(0.07, 0.15), V2(0.03, 0.18)], .paint, V3(0.28, 0.03, 0.02),
                    glow: V3(1, 0.75, 0.42), 1.5)
            } else {
                globe(x, 2.60, -1.1, 0.13, 1.5)
            }
            globe(x, 2.50, zf + 0.1, 0.085, 1.1)
        }
    }

    func pharmacie(_ st: Float) {
        room(wall: V3(0.86, 0.87, 0.85), floor: (.lens, V3(0.66, 0.67, 0.65)), ceil: V3(0.88, 0.88, 0.87))
        fill = 0.52
        let a = -w / 2, b = w / 2, wh = V3(0.84, 0.85, 0.83),
            hue: [V3] = [
                V3(0.86, 0.86, 0.84), V3(0.10, 0.35, 0.28), V3(0.10, 0.28, 0.50), V3(0.78, 0.38, 0.14), V3(0.70, 0.74, 0.76),
                V3(0.64, 0.16, 0.22), V3(0.78, 0.70, 0.52), V3(0.36, 0.52, 0.24)
            ]
        func packs(_ x0: Float, _ x1: Float, _ y: Float, _ z: Float, _ hh: Float) {
            var x = x0
            while x < x1 - 0.05 {
                let c = r.pick(hue), c2 = r.pick(hue), sz = V3(r.r(0.045, 0.10), r.r(0.55, 0.95) * hh, 0.05), n = 2 + r.i(4)
                for _ in 0..<n where x < x1 - sz.x {
                    let p = V3(x + sz.x / 2, y, z + r.r(-0.008, 0.008))
                    each(1) { m, l in
                        if sz.x < 0.055 {
                            m.lathe(
                                p,
                                [
                                    V2(sz.x * 0.42, 0), V2(sz.x * 0.45, 0.005), V2(sz.x * 0.45, sz.y * 0.74), V2(sz.x * 0.2, sz.y * 0.80),
                                    V2(sz.x * 0.2, sz.y), V2(0.001, sz.y)
                                ], l == 0 ? 10 : 5, .lens, c)
                        } else {
                            m.bx(p.x - sz.x / 2, p.x + sz.x / 2, y, y + sz.y, p.z - 0.05, p.z, .wares, c)
                            let k = m.v.count - (l == 0 ? 20 : 20)
                            if k >= 0 {
                                for q in k..<m.v.count {
                                    m.v[q].u = 0.445
                                    m.v[q].v = 0.905
                                }
                            }
                        }
                        if l == 0 {
                            m.bx(
                                p.x - sz.x * 0.36, p.x + sz.x * 0.36, y + sz.y * 0.28, y + sz.y * 0.52,
                                p.z + (sz.x < 0.055 ? sz.x * 0.40 : 0), p.z + (sz.x < 0.055 ? sz.x * 0.46 : 0.0012), .felt, c2)
                        } else if sz.x >= 0.055 {
                            let u = sz.x * 0.36, z = p.z + 0.003
                            m.quad(
                                V3(p.x - u, y + sz.y * 0.28, z), V3(p.x + u, y + sz.y * 0.28, z), V3(p.x + u, y + sz.y * 0.52, z),
                                V3(p.x - u, y + sz.y * 0.52, z), .felt, c2)
                        }
                    }
                    x += sz.x + 0.006
                }
                x += 0.012
            }
            lod[2].slab(x0, x1, y, y + hh * 0.7, z - 0.05, z, 9, .felt, r.pick(hue) * 0.6 + V3(0.25, 0.25, 0.25))
        }
        let ys: [Float] = [0.45, 0.78, 1.11, 1.44, 1.77, 2.10]
        rack(a + 0.05, b - 0.05, ys, -d + 0.02, -d + 0.32, .lens, wh, top: 2.42, back: V3(0.72, 0.80, 0.76), div: 1.0)
        for y in ys { packs(a + 0.1, b - 0.1, y, -d + 0.27, 0.24) }
        for s in [Float(-1), 1] {
            let L = d - 1.6, q = Fit(L, 1, h, UInt64(171 + s))
            q.rack(-L / 2, L / 2, ys, -0.28, 0, .lens, wh, top: 2.42, back: V3(0.72, 0.80, 0.76), div: 1.0)
            let keep = lod
            _ = keep
            for y in ys {
                var x = -L / 2 + 0.04
                while x < L / 2 - 0.08 {
                    let c = r.pick(hue), ww = r.r(0.05, 0.10), hh = r.r(0.13, 0.23), n = 2 + r.i(3)
                    for _ in 0..<n where x < L / 2 - ww {
                        q.each(1) { m, _ in
                            m.bx(x, x + ww, y, y + hh, -0.24, -0.03, .lens, c)
                            m.bx(x + 0.008, x + ww - 0.008, y + hh * 0.3, y + hh * 0.55, -0.03, -0.029, .felt, V3(0.86, 0.86, 0.84))
                        }
                        x += ww + 0.006
                    }
                }
                q.lod[2].slab(-L / 2, L / 2, y, y + 0.17, -0.24, -0.03, 9, .felt, V3(0.55, 0.60, 0.58))
            }
            take(q, V3(s * (w / 2 - 0.30), 0, -1.0 - L / 2), simd_quatf(angle: -s * .pi / 2, axis: V3(0, 1, 0)))
        }
        refit { close in
            let front = -d + (close ? 1.30 : 1.5)
            counter(a + 1.2, b - 1.2, front, deep: close ? 0.40 : 0.6, .lens, wh, top: (.lens, V3(0.24, 0.42, 0.34)), ribs: false)
            till(-0.7, y0 + 1.02, -d + 1.2)
            till(0.9, y0 + 1.02, -d + 1.2)
            box(a + 1.2, b - 1.2, y0 + 0.40, y0 + 0.62, front, close ? -d + 1.305 : -d + 1.505, .felt, V3(0.05, 0.36, 0.20), 1)
            box(a + 0.04, b - 0.04, y0, st, close ? -0.19 : -0.62, -0.04, .lens, wh, 3)
            var x = a + 0.2, i = 0
            while x < b - 0.7 {
                if inWay(x + 0.31, st, -0.3, 0.30) {
                    x += 0.05
                    continue
                }
                let i2 = i
                if i % 2 == 0 {
                    let x0 = x, z: Float = close ? -0.12 : -0.34, back: Float = close ? -0.13 : -0.35
                    each { m, l in
                        m.quad(
                            V3(x0, st + 0.02, z), V3(x0 + 0.62, st + 0.02, z), V3(x0 + 0.62, st + 0.845, z),
                            V3(x0, st + 0.845, z), .gallery, V3(1, 1, 1), uv: Gallery.uv(self.pics[(i2 / 2) % self.pics.count]))
                        m.quad(
                            V3(x0 + 0.62, st + 0.02, back), V3(x0, st + 0.02, back), V3(x0, st + 0.845, back),
                            V3(x0 + 0.62, st + 0.845, back), .felt, wh)
                    }
                } else {
                    for (k, yy) in [Float(0.0), 0.24, 0.48].enumerated() {
                        let q = Float(k) * 0.09
                        box(
                            x + q, x + 0.6 - q, st, st + yy + 0.02, close ? -0.18 : -0.45 - q * 0.6,
                            close ? -0.04 - Float(k) * 0.03 : -0.12 - Float(k) * 0.10, .lens, V3(0.70, 0.80, 0.76), 7)
                        packs(x + q + 0.02, x + 0.58 - q, st + yy + 0.02, close ? -0.08 - Float(k) * 0.03 : -0.16 - Float(k) * 0.10, 0.20)
                    }
                }
                x += 0.74
                i += 1
            }
        }
        each { m, l in
            for k in 0..<3 {
                let z = -0.9 - Float(k) * (self.d - 1.4) / 3
                m.quad(
                    V3(a + 0.5, self.h - 0.01, z - 0.3), V3(b - 0.5, self.h - 0.01, z - 0.3), V3(b - 0.5, self.h - 0.01, z),
                    V3(a + 0.5, self.h - 0.01, z), .signal, V3(0.9, 0.97, 1))
            }
        }
        for k in 0..<3 { for j in 0..<4 { lamp(V3(a + w * (Float(j) + 0.5) / 4, h - 0.1, -1.05 - Float(k) * (d - 1.4) / 3), 1.35) } }
        for j in 0..<4 { lamp(V3(a + w * (Float(j) + 0.5) / 4, h - 0.25, -0.35), 1.3) }
    }

    func mode(_ st: Float, men: Bool) {
        let g = men ? V3(0.17, 0.09, 0.05) : V3(0.70, 0.66, 0.60)
        room(
            wall: men ? V3(0.10, 0.14, 0.13) : V3(0.80, 0.74, 0.68), floor: (.boards, men ? V3(0.5, 0.34, 0.22) : V3(0.95, 0.80, 0.62)),
            dado: men ? g : nil)
        let a = -w / 2, b = w / 2
        let dye =
            men
            ? [
                V3(0.035, 0.045, 0.075), V3(0.10, 0.10, 0.105), V3(0.22, 0.17, 0.11), V3(0.055, 0.075, 0.055), V3(0.16, 0.055, 0.05),
                V3(0.30, 0.30, 0.31)
            ]
            : [
                V3(0.62, 0.15, 0.09), V3(0.78, 0.68, 0.50), V3(0.10, 0.17, 0.26), V3(0.36, 0.42, 0.26), V3(0.80, 0.77, 0.72),
                V3(0.66, 0.42, 0.36), V3(0.06, 0.055, 0.06), V3(0.78, 0.55, 0.16)
            ]
        box(a + 0.04, b - 0.04, y0, st, -1.05, -0.04, .boards, men ? V3(0.4, 0.27, 0.17) : V3(1.0, 0.9, 0.76), 3)
        var x = a + 0.55, i = 0
        while x < b - 0.35 {
            put(
                G.forms[men ? 2 : i % 2], V3(x, st, -0.52 + r.r(-0.08, 0.08)), r.r(-0.45, 0.45),
                dye[(men ? [0, 2, 1, 4, 3] : [0, 2, 7, 3, 5, 4])[i % 5]])
            if i % 2 == 0 {
                put(
                    men ? G.shoe : G.handbag, V3(x + 0.42, st, -0.30), r.r(-0.5, 0.9),
                    r.pick([V3(0.20, 0.09, 0.04), V3(0.05, 0.03, 0.025), V3(0.42, 0.21, 0.08)]))
                if men { put(G.shoe, V3(x + 0.52, st, -0.33), r.r(0.2, 0.6), V3(0.10, 0.04, 0.02)) }
            }
            x += r.r(0.86, 1.0)
            i += 1
        }
        // rails along both walls, folded knitwear on a table, hats above
        for s in [Float(-1), 1] {
            let X = s * (w / 2 - 0.36), z1: Float = -d + 0.5, z0: Float = -1.4
            for y in [Float(1.78)] {
                each { m, _ in
                    m.beam(V3(X, y, z0), V3(X, y, z1), 0.026, .gold, Fit.brass)
                    m.beam(V3(X, y, z0 - 0.1), V3(X + s * 0.34, y, z0 - 0.1), 0.02, .gold, Fit.brass)
                    m.beam(V3(X, y, z1 + 0.1), V3(X + s * 0.34, y, z1 + 0.1), 0.02, .gold, Fit.brass)
                }
                var z = z0 - 0.05
                var c = r.pick(dye), k = r.i(4)
                while z > z1 {
                    if r.chance(0.22) {
                        c = r.pick(dye)
                        k = men ? r.pick([0, 2, 2, 3]) : r.pick([0, 1, 1, 2])
                    }
                    put(G.clothes[k], V3(X, y - 0.055, z), r.r(-0.10, 0.10), V3(1, 1, r.r(0.45, 0.7)), c * r.r(0.85, 1.1), upTo: 1)
                    z -= r.r(0.055, 0.10)
                }
                lod[2].slab(X - 0.2, X + 0.2, y - 0.95, y, z1, z0, 9, .felt, dye[1])
            }
            box(min(X - s * 0.16, X + s * 0.34), max(X - s * 0.16, X + s * 0.34), 2.05, 2.08, z1, z0, .wood, g, 15)
            var z = z0 - 0.25
            while z > z1 {
                put(r.chance(0.6) ? G.hat : G.jumper, V3(X + s * 0.1, 2.08, z), r.r(0, 6), k: 0.95, r.pick(dye), upTo: 1)
                z -= 0.42
            }
        }
        refit { close in
            let tx: Float = 0, tz: Float = close ? -2.42 : -2.2
            box(tx - 0.8, tx + 0.8, y0 + 0.72, y0 + 0.77, tz - 0.4, tz + 0.4, .wood, men ? g * 1.4 : Fit.oak, 15, s: true)
            for (sx, sz) in [(-1, -1), (1, -1), (-1, 1), (1, 1)] as [(Float, Float)] {
                box(
                    tx + sx * 0.74 - 0.03, tx + sx * 0.74 + 0.03, y0, y0 + 0.72, tz + sz * 0.34 - 0.03, tz + sz * 0.34 + 0.03, .wood,
                    men ? g * 1.4 : Fit.oak, 21)
            }
            for i in 0..<4 {
                let c = r.pick(dye)
                for k in 0..<(3 + r.i(4)) {
                    put(
                        G.jumper, V3(tx - 0.58 + Float(i) * 0.38, y0 + 0.77 + Float(k) * 0.043, tz + 0.1), r.r(-0.05, 0.05),
                        c * (k % 3 == 2 ? 0.7 : 1), upTo: 1)
                }
                lod[2].slab(
                    tx - 0.72 + Float(i) * 0.38, tx - 0.42 + Float(i) * 0.38, y0 + 0.77, y0 + 0.95, tz - 0.05, tz + 0.2, 9, .felt, c)
            }
        }
        // back wall: shelves of folded shirts, mirror, curtain of the fitting room
        for y in [Float(0.9), 1.3, 1.7, 2.1] {
            board(-0.9, 0.9, y, -d + 0.02, -d + 0.34, .wood, men ? g * 1.3 : Fit.oak)
            for i in 0..<5 {
                let c = r.pick(dye)
                for k in 0..<(2 + r.i(4)) { put(G.jumper, V3(-0.70 + Float(i) * 0.35, y + Float(k) * 0.043, -d + 0.18), 0, c, upTo: 1) }
                lod[2].slab(-0.85 + Float(i) * 0.35, -0.56 + Float(i) * 0.35, y, y + 0.14, -d + 0.05, -d + 0.3, 9, .felt, c)
            }
        }
        box(a + 0.44, a + 1.21, y0 + 0.05, 2.21, -d + 0.005, -d + 0.045, .gold, Fit.brass, 31)
        box(a + 0.5, a + 1.15, y0 + 0.1, 2.15, -d + 0.03, -d + 0.050, .chrome, V3(0.75, 0.75, 0.74), 1)
        each { m, l in
            let n = l == 0 ? 40 : 14, cu = men ? V3(0.22, 0.03, 0.035) : V3(0.62, 0.42, 0.36)
            if l < 2 {
                for i in 0..<n {
                    let t0 = Float(i) / Float(n), t1 = Float(i + 1) / Float(n), X0 = b - 1.35 + t0 * 0.95, X1 = b - 1.35 + t1 * 0.95
                    m.quad(
                        V3(X0, self.y0 + 0.03, -self.d + 0.10 + sin(t0 * 50) * 0.035),
                        V3(X1, self.y0 + 0.03, -self.d + 0.10 + sin(t1 * 50) * 0.035), V3(X1, 2.2, -self.d + 0.10 + sin(t1 * 50) * 0.025),
                        V3(X0, 2.2, -self.d + 0.10 + sin(t0 * 50) * 0.025), .cloth, cu)
                }
            } else {
                m.face(b - 1.35, b - 0.4, self.y0, 2.2, -self.d + 0.1, .cloth, cu)
            }
        }
        put(G.fauteuil, V3(-w * 0.3, y0, -d + 1.0), 0.5, V3(1, 1, 1), men ? V3(0.06, 0.12, 0.09) : V3(0.60, 0.30, 0.26))
        put(G.plants[2], V3(a + 0.55, y0 + 0.2, -1.4), k: 1.1)
        put(G.planter, V3(a + 0.55, y0, -1.4), k: 1.3, V3(0.62, 0.60, 0.55))
        for i in 0..<2 { globe(a + w * (Float(i) + 0.5) / 2, 2.62, -2.3, 0.15, 1.4) }
        spots(5, z: -1.0, 1.15)
    }

    func tabac(_ st: Float) {
        room(wall: V3(0.20, 0.31, 0.25), floor: (.lens, V3(0.40, 0.36, 0.32)), dado: V3(0.20, 0.09, 0.045))
        let a = -w / 2, b = w / 2, g = V3(0.20, 0.085, 0.04)
        // racks of papers in the window and on the walls
        func press(_ x0: Float, _ x1: Float, _ y: Float, _ z: Float, tilt: Float = 0.25) {
            var x = x0
            while x < x1 - 0.12 {
                let i = r.i(10), X = x, ww = r.r(0.19, 0.22)
                each { m, _ in m.card(V3(X, y, z), V3(ww, 0, 0), V3(0, 0.27, -0.27 * tilt), .press, i) }
                x += ww + 0.006
            }
        }
        for (j, y) in [st + 0.02, st + 0.31, st + 0.60].enumerated() {
            let z: Float = -0.20 - Float(j) * 0.11
            board(a + 0.05, b - 0.05, y, z - 0.12, z + 0.02, .wood, g)
            for (u, v) in beside(a + 0.05, b - 0.05, y, z, z) { press(u + 0.03, v - 0.03, y, z) }
        }
        for (j, y) in [Float(0.5), 0.82, 1.14, 1.46, 1.78].enumerated() {
            board(a + 0.05, a + w * 0.5, y, -d + 0.02, -d + 0.20 - Float(j) * 0.02, .wood, g)
            press(a + 0.08, a + w * 0.5, y, -d + 0.18 - Float(j) * 0.02)
        }
        // counter with sweets, behind it tins and boxes
        let cx0 = a + w * 0.54
        refit { close in
            counter(cx0, b - 0.1, -d + (close ? 1.23 : 1.45), deep: close ? 0.36 : 0.55, .wood, g, top: (.lens, V3(0.12, 0.07, 0.05)))
        }
        till(cx0 + 0.45, y0 + 1.02, -d + 1.15)
        spread(
            [G.jar], cx0 + 0.75, b - 0.2, y0 + 1.02, -d + 1.2, gap: 0.085,
            dyes: [V3(0.70, 0.08, 0.05), V3(0.85, 0.55, 0.05), V3(0.10, 0.36, 0.14), V3(0.80, 0.40, 0.50)], mass: V3(0.6, 0.3, 0.1))
        for y in [Float(1.05), 1.33, 1.61, 1.89, 2.17] {
            board(cx0, b - 0.08, y, -d + 0.02, -d + 0.22, .wood, g * 1.2)
            var x = cx0 + 0.03
            while x < b - 0.16 {
                let
                    c = r.pick([
                        V3(0.52, 0.40, 0.18), V3(0.20, 0.05, 0.04), V3(0.05, 0.11, 0.18), V3(0.64, 0.60, 0.50), V3(0.10, 0.18, 0.10),
                        V3(0.40, 0.20, 0.07)
                    ]), ww = r.r(0.07, 0.14)
                let X = x
                for _ in 0..<1 { box(X, X + ww, y, y + r.r(0.08, 0.20), -d + 0.05, -d + 0.18, .lens, c, 7, upTo: 1) }
                x += ww + 0.012
            }
            lod[2].slab(cx0, b - 0.1, y, y + 0.15, -d + 0.05, -d + 0.18, 9, .felt, V3(0.3, 0.2, 0.12))
        }
        // turning stand of postcards
        for x in [w * 0.05] {
            each(1) { m, l in
                m.cyl(V3(x, self.y0, -1.5), 0.02, 1.75, 8, .chrome, V3(0.6, 0.6, 0.6))
                m.lathe(V3(x, self.y0, -1.5), [V2(0.24, 0), V2(0.05, 0.04)], 12, .iron, Fit.iron)
                for s in 0..<4 {
                    let t = Mesh()
                    for j in 0..<6 {
                        for k in 0..<2 {
                            t.quad(
                                V3(-0.17 + Float(k) * 0.175, 0.55 + Float(j) * 0.20, 0.18),
                                V3(-0.01 + Float(k) * 0.175, 0.55 + Float(j) * 0.20, 0.18),
                                V3(-0.01 + Float(k) * 0.175, 0.67 + Float(j) * 0.20, 0.18),
                                V3(-0.17 + Float(k) * 0.175, 0.67 + Float(j) * 0.20, 0.18), .gallery, V3(1, 1, 1),
                                uv: Gallery.uv(Gallery.views[(s * 5 + j * 2 + k) % Gallery.views.count]))
                        }
                    }
                    m.append(
                        t,
                        simd_float4x4(translationQuat: V3(x, self.y0, -1.5), simd_quatf(angle: Float(s) * .pi / 2 + 0.4, axis: V3(0, 1, 0)))
                    )
                }
            }
        }
        for i in 0..<2 { globe(a + w * (Float(i) + 0.5) / 2, 2.6, -d * 0.55, 0.12, 1.6) }
        spots(4, z: -0.6, 0.8)
        aisle(
            -1, -1.0, -d + 0.4, [1.20, 1.50, 1.80, 2.10], .wood, g,
            [([G.gift, G.jar], 0.19, [V3(0.52, 0.40, 0.18), V3(0.20, 0.05, 0.04), V3(0.05, 0.11, 0.18), V3(0.10, 0.18, 0.10)])], deep: 0.18)
    }

    func antiquaire(_ st: Float) {
        room(wall: V3(0.24, 0.055, 0.045), floor: (.boards, V3(0.55, 0.36, 0.22)), ceil: V3(0.72, 0.68, 0.60))
        let a = -w / 2, b = w / 2
        each { m, l in
            let q = V3(0.42, 0.10, 0.07)
            m.quad(
                V3(a + 0.6, self.y0 + 0.008, -0.8), V3(b - 0.6, self.y0 + 0.008, -0.8), V3(b - 0.6, self.y0 + 0.008, -self.d + 0.8),
                V3(a + 0.6, self.y0 + 0.008, -self.d + 0.8), .cloth, q)
            if l == 0 {
                for k in 0..<3 {
                    let e = 0.12 + Float(k) * 0.16, c = [V3(0.62, 0.48, 0.28), V3(0.05, 0.08, 0.16), V3(0.60, 0.44, 0.24)][k]
                    for (x0, x1, z0, z1) in [
                        (a + 0.6 + e, b - 0.6 - e, -0.8 - e - 0.05, -0.8 - e),
                        (a + 0.6 + e, b - 0.6 - e, -self.d + 0.8 + e, -self.d + 0.85 + e),
                        (a + 0.6 + e, a + 0.65 + e, -self.d + 0.85 + e, -0.85 - e),
                        (b - 0.65 - e, b - 0.6 - e, -self.d + 0.85 + e, -0.85 - e)
                    ] {
                        m.quad(
                            V3(x0, self.y0 + 0.010, z1), V3(x1, self.y0 + 0.010, z1), V3(x1, self.y0 + 0.010, z0),
                            V3(x0, self.y0 + 0.010, z0), .cloth, c)
                    }
                }
            }
        }
        box(a + 0.04, b - 0.04, y0, st, -1.0, -0.28, .boards, V3(0.42, 0.28, 0.18), 3)
        func commode(_ x: Float, _ y: Float, _ z: Float) {
            let c = V3(0.32, 0.13, 0.045)
            each { m, l in
                m.body(
                    [
                        (y + 0.16, 0.46, 0.22), (y + 0.35, 0.52, 0.25), (y + 0.60, 0.53, 0.26), (y + 0.80, 0.50, 0.24),
                        (y + 0.82, 0.001, 0.001)
                    ], [28, 14, 6][l], .wood, c, sq: 5, at: V3(x, 0, z))
                m.slab(x - 0.55, x + 0.55, y + 0.82, y + 0.85, z - 0.27, z + 0.28, 0.4, .lens, V3(0.36, 0.18, 0.15), 15)
                for s in [Float(-1), 1] {
                    m.lathe(V3(x + s * 0.42, y, z + 0.18), [V2(0.015, 0), V2(0.035, 0.16)], l == 2 ? 4 : 7, .wood, c)
                    if l == 2 { continue }
                    for k in 0..<2 {
                        let yy = y + 0.36 + Float(k) * 0.26
                        m.bar(
                            Craft.curve(
                                [
                                    V3(x + s * 0.28 - 0.05, yy, z + 0.255), V3(x + s * 0.28, yy - 0.02, z + 0.28),
                                    V3(x + s * 0.28 + 0.05, yy, z + 0.255)
                                ], l == 0 ? 8 : 3), .gold, Fit.brass, seg: 6
                        ) { _ in V2(0.006, 0.006) }
                    }
                }
                if l < 2 { m.bx(x - 0.48, x + 0.48, y + 0.48, y + 0.488, z + 0.24, z + 0.262, .flat, c * 0.3) }
            }
        }
        put(G.fauteuil, V3(a + 0.62, st, -0.55), 0.5, V3(1, 1, 1), V3(0.12, 0.22, 0.17))
        commode(0.15, st, -0.62)
        put(G.lampe, V3(-0.12, st + 0.85, -0.62))
        lamp(V3(-0.12, st + 1.45, -0.45), 0.5)
        put(G.vase, V3(0.32, st + 0.85, -0.6), k: 0.9, V3(0.08, 0.14, 0.34))
        put(G.vase, V3(0.50, st + 0.85, -0.66), k: 0.62, V3(0.60, 0.56, 0.46))
        if w > 4.5 { put(G.fauteuil, V3(b - 0.7, st, -0.6), -0.5, V3(1, 1, 1), V3(0.34, 0.05, 0.05)) }
        put(G.mirror, V3(b - 1.45, st, -0.72), 0.1, k: 0.95)
        commode(a + 1.0, y0, -d + 0.4)
        put(G.teapot, V3(a + 0.8, y0 + 0.85, -d + 0.4), k: 1, V3(0.62, 0.60, 0.55))
        put(G.vase, V3(a + 1.25, y0 + 0.85, -d + 0.4), k: 1.1, V3(0.10, 0.26, 0.20))
        put(G.fauteuil, V3(b - 1.0, y0, -d + 0.9), -0.4, V3(1, 1, 1), V3(0.55, 0.42, 0.20))
        box(b - 2.3, b - 1.5, y0 + 0.72, y0 + 0.76, -d + 0.2, -d + 0.8, .wood, V3(0.26, 0.10, 0.04), 15)
        for s in [Float(-1), 1] {
            box(b - 1.9 + s * 0.34 - 0.02, b - 1.9 + s * 0.34 + 0.02, y0, y0 + 0.72, -d + 0.5, -d + 0.54, .wood, V3(0.26, 0.10, 0.04), 5)
        }
        put(G.lampe, V3(b - 1.9, y0 + 0.76, -d + 0.5))
        lamp(V3(b - 1.9, y0 + 1.36, -d + 0.65), 0.5)
        // chandelier
        let cx: Float = 0, cy: Float = 2.45, cz: Float = -d * 0.52
        each { m, l in
            m.lathe(
                V3(cx, cy - 0.18, cz),
                [V2(0.001, 0), V2(0.05, 0.04), V2(0.03, 0.10), V2(0.06, 0.20), V2(0.02, 0.32), V2(0.01, self.h - cy + 0.18)],
                [12, 7, 4][l], .gold, Fit.brass)
            for i in 0..<6 {
                let t = Float(i) * 1.047, e = V3(cos(t) * 0.36, 0, sin(t) * 0.36)
                if l < 2 {
                    m.bar(
                        Craft.curve([V3(cx, cy - 0.05, cz), V3(cx, cy - 0.16, cz) + e * 0.6, V3(cx, cy, cz) + e], l == 0 ? 8 : 4), .gold,
                        Fit.brass, seg: 5
                    ) { _ in V2(0.007, 0.007) }
                    m.lathe(V3(cx, cy, cz) + e, [V2(0.03, 0), V2(0.012, 0.01), V2(0.011, 0.08)], 7, .felt, V3(0.85, 0.82, 0.74))
                } else {
                    m.beam(V3(cx, cy - 0.05, cz), V3(cx, cy + 0.08, cz) + e, 0.016, .gold, Fit.brass)
                }
                m.lathe(
                    V3(cx, cy + 0.08, cz) + e, [V2(0.004, 0), V2(0.014, 0.022), V2(0.001, 0.06)], l == 0 ? 7 : 4, .signal, V3(1, 0.78, 0.45)
                )
            }
        }
        lamp(V3(cx, cy - 0.25, cz), 2.0)
        spots(3, z: -1.05, 1.0)
    }

    func chocolatier(_ st: Float) {
        let g = V3(0.10, 0.045, 0.028)
        room(wall: V3(0.66, 0.54, 0.42), floor: (.lens, V3(0.24, 0.16, 0.12)), dado: g)
        let a = -w / 2, b = w / 2,
            paper = [V3(0.11, 0.045, 0.03), V3(0.56, 0.25, 0.10), V3(0.05, 0.16, 0.18), V3(0.62, 0.52, 0.36), V3(0.34, 0.03, 0.045)]
        let s = steps(a + 0.04, b - 0.04, st, -0.05, 3, rise: 0.15, run: 0.23, .lens, V3(0.13, 0.06, 0.04))
        let dark = [V3(0.055, 0.020, 0.010), V3(0.12, 0.045, 0.018), V3(0.70, 0.58, 0.40), V3(0.07, 0.025, 0.012)]
        var x = a + 0.12
        while x < b - 0.35 {
            let X = x
            if beside(X, X + 0.34, s[0].y, s[0].z, s[0].z).first.map({ $0.1 - $0.0 < 0.33 }) ?? true {
                x += 0.05
                continue
            }
            box(X, X + 0.34, s[0].y, s[0].y + 0.022, s[0].z - 0.09, s[0].z + 0.08, .gold, V3(0.72, 0.54, 0.28), 7)
            for i in 0..<9 {
                for j in 0..<4 {
                    let n = j + Int(X * 7) + 20, t = n % 5
                    put(
                        G.pralines[t], V3(X + 0.025 + Float(i) * 0.036, s[0].y + 0.022, s[0].z + 0.06 - Float(j) * 0.036),
                        t == 0 || t == 2 ? r.r(-0.06, 0.06) : r.r(0, 6), k: 1,
                        (t == 3 ? V3(0.20, 0.090, 0.040) : dark[n % 4]) * r.r(0.92, 1.08), upTo: 0)
                }
            }
            lod[1].slab(X + 0.01, X + 0.33, s[0].y + 0.02, s[0].y + 0.034, s[0].z - 0.07, s[0].z + 0.07, 9, .lens, dark[1])
            lod[2].slab(X + 0.01, X + 0.33, s[0].y + 0.02, s[0].y + 0.034, s[0].z - 0.07, s[0].z + 0.07, 9, .lens, dark[1])
            x += 0.40
        }
        for j in 1..<3 {
            var x = a + 0.18
            while x < b - 0.12 {
                if r.chance(0.72) {
                    let n = 1 + r.i(3)
                    for k in 0..<n {
                        put(
                            G.gift, V3(x, s[j].y + Float(k) * 0.0715, s[j].z), r.r(-0.2, 0.2), V3(1, 1, 1) * (1 - Float(k) * 0.14),
                            paper[r.i(5)])
                    }
                    x += r.r(0.2, 0.26)
                } else {
                    put(G.jar, V3(x, s[j].y, s[j].z), k: 1.25, dark[r.i(4)])
                    x += 0.13
                }
            }
        }
        // two cones of truffles with raspberries between them
        for q in [a + w * 0.30, a + w * 0.78] where !inWay(q, 1, s[2].z, 0.12) {
            let N = 11, k: Float = 1.45, H: Float = 0.40
            each { m, l in
                m.lathe(
                    V3(q, s[2].y, s[2].z), [V2(l == 2 ? 0.125 : 0.098, 0), V2(0.006, H - 0.01)], l == 0 ? 20 : 9, .felt,
                    V3(0.075, 0.032, 0.014))
            }
            for i in 0..<N {
                let t = Float(i) / Float(N), R = 0.112 * (1 - t) + 0.004, n = i == N - 1 ? 1 : max(3, Int(2 * .pi * R / 0.0405)),
                    off = r.f() * 6
                for j in 0..<n {
                    let an = off + Float(j) / Float(n) * 2 * .pi, red = (i * 5 + j * 3) % 7 == 0
                    put(
                        red ? G.raspberry : G.pralines[3], V3(q + cos(an) * R, s[2].y + t * H + (red ? 0.004 : 0), s[2].z + sin(an) * R),
                        V3(1, 1, 1) * (red ? 1.55 : k * r.r(0.95, 1.05)), red ? V3(1, 1, 1) : V3(0.20, 0.090, 0.040) * r.r(0.8, 1.15), an)
                }
            }
            put(G.tags[34], V3(q + 0.03, s[2].y, s[2].z + 0.165), k: 0.8)
        }
        glassCase(a + 0.9, b - 0.3, -2.3, .wood, g)
        for z in [Float(-2.45), -2.62, -2.80] {
            spread(G.pralines, a + 1.0, b - 0.4, y0 + 0.655, z, gap: 0.045, dyes: dark, k: 1.25, mass: dark[1], tall: 0.02)
        }
        till(b - 0.6, y0 + 1.245, -2.7)
        spread([G.gift, G.jar], a + 1.0, b - 1.1, y0 + 1.245, -2.7, gap: 0.24, dyes: paper, mass: paper[1], tall: 0.08)
        let ys: [Float] = [0.6, 1.0, 1.4, 1.8, 2.2]
        rack(a + 0.15, b - 0.15, ys, -d + 0.02, -d + 0.30, .wood, g, top: 2.55, back: V3(0.50, 0.38, 0.26))
        for y in ys {
            spread([G.gift, G.gift, G.jar], a + 0.25, b - 0.25, y, -d + 0.17, gap: 0.21, dyes: paper, mass: paper[r.i(5)], tall: 0.1)
            spread([G.gift], a + 0.25, b - 0.25, y + 0.0715, -d + 0.17, gap: 0.21, dyes: paper, miss: 0.5)
        }
        for i in 0..<3 {
            pendant(
                a + w * (Float(i) + 0.5) / 3, 2.30, -2.5, [V2(0.11, 0), V2(0.13, 0.05), V2(0.10, 0.14), V2(0.03, 0.18)], .gold,
                V3(0.75, 0.50, 0.24), glow: V3(1, 0.74, 0.42), 1.3)
        }
        spots(4, z: -0.45, 0.9)
        for s in [Float(-1), 1] {
            aisle(
                s, -1.15, -d + 0.45, [1.12, 1.46, 1.80, 2.14], .wood, g,
                [([G.gift], 0.20, paper), ([G.jar, G.jar, G.gift], 0.17, dark), ([G.gift, G.jar], 0.20, paper)], deep: 0.22)
        }
    }

    func primeur() {  // open to the street: crates on a sloping stand that comes out onto the pavement
        room(wall: V3(0.78, 0.76, 0.66), floor: (.pave, V3(0.7, 0.68, 0.64)))
        let a = -w / 2, b = w / 2,
            kinds: [(Good, Float, Int, V3)] = [
                (G.orange, 0.075, 2, V3(0.86, 0.34, 0.03)), (G.apple, 0.074, 2, V3(0.52, 0.10, 0.04)),
                (G.lettuce, 0.21, 1, V3(0.24, 0.42, 0.08)), (G.tomato, 0.071, 2, V3(0.66, 0.05, 0.02)),
                (G.lemon, 0.066, 2, V3(0.88, 0.70, 0.05)), (G.aubergine, 0.072, 2, V3(0.05, 0.015, 0.06)),
                (G.peach, 0.072, 2, V3(0.80, 0.34, 0.12)), (G.green1, 0.073, 2, V3(0.42, 0.57, 0.08)),
                (G.plum, 0.045, 2, V3(0.12, 0.04, 0.15)), (G.potato, 0.068, 2, V3(0.48, 0.34, 0.18)), (G.leek, 0.20, 1, V3(0.4, 0.5, 0.3)),
                (G.banana, 0.115, 2, V3(0.86, 0.62, 0.06)), (G.melon, 0.148, 1, V3(0.6, 0.56, 0.33))
            ]
        func set(_ l: Int, _ g: Good, _ p: V3, _ q: simd_quatf) {
            let o = V3(1, 1, 1)
            if l == 1 {
                stamp(1, g.lod[2], p, q)
            } else {
                stands[0].append(Ware(g: g.lod[0], p: p, q: q, s: o, dye: o, show: 1))
                stands[0].append(Ware(g: g.lod[1], p: p, q: q, s: o, dye: o, show: 2))
            }
        }
        func across(_ s: Float) -> (V3, simd_quatf) {
            (
                V3(s * 0.20, s < 0 ? 0.065 : 0.100, s * 0.055),
                simd_quatf(angle: s * .pi / 2, axis: V3(0, 1, 0)) * simd_quatf(angle: -1.52, axis: V3(1, 0, 0))
            )
        }  // a bundle of leeks lies along the crate, the next one head to tail on top
        func crate(_ x: Float, _ y: Float, _ z: Float, _ tilt: Float, _ i: Int) {
            let q = simd_quatf(angle: tilt, axis: V3(1, 0, 0)), k = kinds[i % kinds.count]
            put(G.crate, V3(x, y, z), 0, V3(1, 1, 1), V3(1, 1, 1) * r.r(0.85, 1.1), tip: q)
            for l in 0..<2 {
                if k.0 === G.leek {
                    for s in [Float(-1), 1] {
                        let b = across(s)
                        set(l, k.0, q.act(b.0) + V3(x, y, z), q * b.1)
                    }
                    continue
                }
                for lay in 0..<k.2 {
                    var u = -0.235 + k.1 / 2 + (lay == 1 ? k.1 / 2 : 0)
                    while u < 0.235 - k.1 / 3 {
                        var v = -0.155 + k.1 / 2 + (lay == 1 ? k.1 / 2 : 0)
                        while v < 0.155 - k.1 / 3 {
                            if !(lay == 1 && r.chance(0.18)) {
                                let p = V3(
                                    u + r.r(-0.006, 0.006), 0.05 + Float(lay) * k.1 * 0.72 + (k.2 == 1 ? 0.03 : 0) + r.r(0, 0.008),
                                    v + r.r(-0.006, 0.006))
                                set(
                                    l, k.0, q.act(p) + V3(x, y, z),
                                    k.0 === G.aubergine
                                        ? q * simd_quatf(angle: -1.4, axis: V3(1, 0, 0))
                                        : k.0 === G.banana
                                            ? q * simd_quatf(angle: r.r(-0.35, 0.35) + Float(lay) * 0.5, axis: V3(0, 1, 0))
                                            : q
                                                * simd_quatf(
                                                    angle: r.r(0, 6.28), axis: simd_normalize(V3(r.r(-0.4, 0.4), 1, r.r(-0.4, 0.4)))))
                            }
                            v += k.0 === G.aubergine ? 0.150 : k.1
                        }
                        u += k.1
                    }
                }
            }
            let s = Mesh()
            s.slab(-0.23, 0.23, 0.03, 0.03 + k.1 * Float(k.2) * 0.8, -0.15, 0.15, 9, .felt, k.3, 3)
            lod[2].stamp(s, V3(x, y, z), q, V3(1, 1, 1), V3(1, 1, 1))
            if i % 2 == 0 { put(G.tags[12 + i % kinds.count], V3(x + r.r(-0.1, 0.1), y + 0.10, z + 0.15), r.r(-0.2, 0.2), k: 1.25) }
        }
        let n = Int((w - 0.2) / 0.52), x0 = -Float(n) * 0.26 + 0.26
        var i = 0
        for j in 0..<3 {
            for k in 0..<n {
                if hasGap(x0 + Float(k) * 0.52) { continue }
                crate(x0 + Float(k) * 0.52, 0.46 + Float(j) * 0.16, 0.62 - Float(j) * 0.37, 0.40, i * 5 + j * 4 + k)
                i += 1
            }
        }
        for k in 0..<n {
            let x = x0 + Float(k) * 0.52
            if hasGap(x) { continue }
            for z in [Float(0.72), -0.2] { box(x - 0.25, x - 0.21, 0, z > 0 ? 0.42 : 0.75, z - 0.04, z, .boards, V3(0.9, 0.7, 0.45), 21) }
            box(x - 0.26, x + 0.26, 0.05, 0.36, 0.70, 0.715, .felt, V3(0.05, 0.15, 0.08), 1)
        }
        for s in [Float(-1), 1] {
            for j in 0..<3 {
                let L = Int((d - 1.6) / 0.52)
                for k in 0..<L {
                    let z = -1.1 - Float(k) * 0.52
                    let q = Fit(1, 1, 1, UInt64(j * 9 + k))
                    _ = q
                    let X = s * (w / 2 - 0.25 - Float(2 - j) * 0.33), y = y0 + 0.42 + Float(j) * 0.18,
                        kk = kinds[(j * 4 + k * 3 + (s > 0 ? 6 : 0)) % kinds.count],
                        yaw = simd_quatf(angle: -s * .pi / 2, axis: V3(0, 1, 0))
                    put(G.crate, V3(X, y, z), -s * .pi / 2)
                    each { m, l in
                        let t = Mesh()
                        if l < 2 && kk.1 > 0.16 {
                            for u in [Float(-0.12), 0.11] {
                                if kk.0 === G.leek {
                                    let b = across(u < 0 ? -1 : 1)
                                    t.stamp(kk.0.lod[l + 1], b.0, b.1, V3(1, 1, 1), V3(1, 1, 1))
                                    continue
                                }
                                for v in [Float(-0.07), 0.08] {
                                    t.stamp(
                                        kk.0.lod[l + 1], V3(u, 0.06, v), simd_quatf(angle: u * 9 + v * 20, axis: V3(0, 1, 0)), V3(1, 1, 1),
                                        V3(1, 1, 1))
                                }
                            }
                        } else if l < 2 {
                            var u: Float = -0.20
                            while u < 0.21 {
                                var v: Float = -0.12
                                while v < 0.13 {
                                    self.stamp(
                                        l, kk.0.lod[min(l + 1, 2)], V3(X, y, z) + yaw.act(V3(u, 0.07, v)),
                                        yaw * simd_quatf(angle: u * 40, axis: V3(0, 1, 0)))
                                    v += max(kk.1, 0.06)
                                }
                                u += max(kk.1, 0.06)
                            }
                        } else {
                            t.slab(-0.23, 0.23, 0.03, 0.14, -0.15, 0.15, 9, .felt, kk.3, 3)
                        }
                        m.stamp(t, V3(X, y, z), yaw, V3(1, 1, 1), V3(1, 1, 1))
                    }
                }
            }
        }
        for y in [Float(1.35), 1.75, 2.15] {
            board(a + 0.3, b - 0.3, y, -d + 0.02, -d + 0.30, .boards, V3(0.9, 0.7, 0.46))
            spread(
                [G.jar, G.bottles[4], G.bottles[3], G.jar], a + 0.4, b - 0.4, y, -d + 0.16, gap: 0.10,
                dyes: [V3(0.62, 0.05, 0.02), V3(0.75, 0.46, 0.05), V3(0.25, 0.32, 0.06), V3(0.30, 0.03, 0.06)], mass: V3(0.4, 0.2, 0.06),
                tall: 0.12)
        }
        counter(-0.7, 0.7, -d + 1.1, deep: 0.5, .boards, V3(0.9, 0.7, 0.46), top: (.zinc, V3(0.7, 0.7, 0.7)), ribs: false)
        till(-0.3, y0 + 1.02, -d + 0.85)
        box(0.1, 0.45, y0 + 1.02, y0 + 1.12, -d + 0.7, -d + 1.0, .chrome, V3(0.6, 0.6, 0.6), upTo: 1)
        for i in 0..<4 {
            let x = a + w * (Float(i) + 0.5) / 4
            pendant(
                x, 2.35, -0.6, [V2(0.18, 0), V2(0.16, 0.04), V2(0.05, 0.12), V2(0.03, 0.15)], .paint, V3(0.04, 0.12, 0.07),
                glow: V3(1, 0.82, 0.55), 1.5)
        }
        for i in 0..<2 { globe(a + w * (Float(i) + 0.5) / 2, 2.6, -2.6, 0.1, 1.2) }
    }
    private func hasGap(_ x: Float) -> Bool { abs(x - gap) < 0.50 }

    func vaisselle(_ st: Float) {
        room(wall: V3(0.74, 0.78, 0.76), floor: (.boards, V3(0.8, 0.62, 0.44)))
        let a = -w / 2, b = w / 2,
            glaze = [
                V3(0.78, 0.76, 0.70), V3(0.06, 0.13, 0.30), V3(0.62, 0.30, 0.10), V3(0.24, 0.38, 0.30), V3(0.78, 0.60, 0.20),
                V3(0.46, 0.60, 0.62)
            ]
        let s = steps(a + 0.04, b - 0.04, st, -0.05, 3, rise: 0.17, run: 0.27, .wood, V3(0.62, 0.60, 0.54))
        func pile(_ g: Good, _ n: Int, _ dy: Float, _ p: V3, _ c: V3, _ k: Float = 1) {
            for i in 0..<n {
                put(
                    g, V3(p.x + r.r(-0.003, 0.003), p.y + Float(i) * dy * k, p.z), r.r(0, 6), k: k, c * r.r(0.93, 1.05),
                    upTo: i == n - 1 ? 2 : 1)
            }
        }
        for (j, q) in s.enumerated() {
            var x = a + 0.2
            while x < b - 0.15 {
                let c = r.pick(glaze)
                switch (r.i(6) + j) % 6 {
                case 0:
                    pile(G.plate, 4 + r.i(5), 0.010, V3(x, q.y, q.z), c)
                    x += 0.29
                case 1:
                    pile(G.bowl, 2 + r.i(3), 0.026, V3(x, q.y, q.z), c, 0.9)
                    x += 0.24
                case 2:
                    put(G.teapot, V3(x + 0.02, q.y, q.z), r.r(-0.5, 0.5), k: 1.05, c)
                    x += 0.27
                case 3:
                    put(G.pan, V3(x, q.y, q.z), r.r(-0.4, 0.3), k: 0.9)
                    put(G.pan, V3(x + 0.01, q.y + 0.09, q.z), r.r(-0.6, 0.3), k: 0.72)
                    x += 0.36
                case 4:
                    for k in 0..<3 { put(G.cup, V3(x + Float(k) * 0.085 - 0.05, q.y, q.z + Float(k % 2) * 0.05), r.r(0, 6), k: 1, c) }
                    x += 0.26
                default:
                    put(G.vase, V3(x, q.y, q.z), k: r.r(0.7, 1.0), c)
                    x += 0.22
                }
            }
        }
        let ys: [Float] = [0.55, 0.95, 1.35, 1.75, 2.15]
        rack(a + 0.1, b - 0.1, ys, -d + 0.02, -d + 0.34, .wood, V3(0.60, 0.62, 0.58), top: 2.52, back: V3(0.30, 0.40, 0.38))
        for y in ys {
            var x = a + 0.28
            while x < b - 0.25 {
                let c = r.pick(glaze), k = r.i(4)
                if k == 0 {
                    pile(G.plate, 6, 0.010, V3(x, y, -d + 0.18), c)
                    x += 0.29
                } else if k == 1 {
                    pile(G.bowl, 4, 0.026, V3(x, y, -d + 0.18), c)
                    x += 0.26
                } else if k == 2 {
                    put(G.teapot, V3(x, y, -d + 0.18), r.r(-0.6, 0.6), k: 1, c)
                    x += 0.28
                } else {
                    put(G.vase, V3(x, y, -d + 0.18), k: 0.85, c)
                    x += 0.22
                }
            }
        }
        each { m, _ in m.beam(V3(a + 0.4, 2.55, -1.05), V3(b - 0.4, 2.55, -1.05), 0.025, .iron, Fit.iron) }
        var x = a + 0.6
        while x < b - 0.4 {
            let q = simd_quatf(angle: .pi / 2, axis: V3(0, 0, 1))
            let scale = r.r(0.75, 1.15)
            for l in 0..<3 {
                if l > 0 { _ = r.r(0.75, 1.15) }
                stamp(l, G.pan.lod[l], V3(x, 2.20, -1.05), q, V3(1, 1, 1) * scale, V3(1, 1, 1))
            }
            x += r.r(0.28, 0.36)
        }
        box(-0.9, 0.9, y0 + 0.74, y0 + 0.78, -2.7, -1.9, .wood, Fit.oak, 15, s: true)
        for (sx, sz) in [(-1, -1), (1, -1), (-1, 1), (1, 1)] as [(Float, Float)] {
            box(sx * 0.84 - 0.03, sx * 0.84 + 0.03, y0, y0 + 0.74, -2.3 + sz * 0.34 - 0.03, -2.3 + sz * 0.34 + 0.03, .wood, Fit.oak, 21)
        }
        for i in 0..<3 {
            for z in [Float(-2.1), -2.5] {
                put(G.plate, V3(-0.6 + Float(i) * 0.6, y0 + 0.78, z), k: 1, glaze[1])
                put(G.bowl, V3(-0.6 + Float(i) * 0.6, y0 + 0.79, z), k: 0.7, glaze[0])
            }
        }
        put(G.vase, V3(0, y0 + 0.78, -2.3), k: 1, glaze[2])
        put(G.bunches[6], V3(0, y0 + 0.95, -2.3), k: 0.8)
        for i in 0..<3 {
            pendant(
                a + w * (Float(i) + 0.5) / 3, 2.30, -2.3, [V2(0.17, 0), V2(0.165, 0.04), V2(0.08, 0.13), V2(0.03, 0.16)], .lens,
                V3(0.74, 0.70, 0.62), glow: V3(1, 0.8, 0.5), 1.5)
        }
        spots(4, z: -0.55, 0.85)
        for s in [Float(-1), 1] {
            aisle(
                s, -1.15, -d + 0.5, [0.75, 1.12, 1.49, 1.86, 2.20], .wood, V3(0.60, 0.62, 0.58),
                [
                    ([G.vase, G.teapot], 0.27, glaze), ([G.bowl, G.cup, G.bowl], 0.19, glaze), ([G.teapot, G.crock], 0.25, glaze),
                    ([G.vase, G.crock], 0.24, glaze), ([G.bowl], 0.23, glaze)
                ], deep: 0.28)
        }
    }

    func opticien(_ st: Float) {
        room(wall: V3(0.82, 0.82, 0.80), floor: (.boards, V3(0.92, 0.78, 0.60)), ceil: V3(0.86, 0.86, 0.84))
        fill = 0.32
        let a = -w / 2, b = w / 2
        let
            glasses = Good { m, l in
                m.tint = 1
                for s in [Float(-1), 1] {
                    let c = V3(s * 0.033, 0.030, 0), n = [14, 8, 5][l]
                    m.bar(
                        (0...n).map {
                            let t = Float($0) / Float(n) * 6.283
                            return c + V3(cos(t) * 0.026, sin(t) * 0.022, 0)
                        }, .lens, V3(1, 1, 1), e: 2, seg: l == 0 ? 5 : 3
                    ) { _ in V2(0.0022, 0.0022) }
                    if l < 2 { m.beam(V3(s * 0.058, 0.036, 0), V3(s * 0.066, 0.034, -0.13), 0.004, .lens, V3(1, 1, 1)) }
                }
                m.beam(V3(-0.008, 0.034, 0), V3(0.008, 0.034, 0), 0.004, .lens, V3(1, 1, 1))
            },
            dye = [
                V3(0.03, 0.025, 0.022), V3(0.24, 0.10, 0.03), V3(0.60, 0.46, 0.22), V3(0.05, 0.09, 0.20), V3(0.42, 0.05, 0.06),
                V3(0.62, 0.62, 0.62)
            ]
        for k in 0..<4 {
            let y = st + 0.02 + Float(k) * 0.23, z: Float = -0.20 - Float(k) * 0.10
            if k > 0 {
                board(a + 0.1, b - 0.1, y, z - 0.12, z + 0.04, .lens, V3(0.74, 0.78, 0.78), t: 0.012)
            } else {
                box(a + 0.04, b - 0.04, y0, y, -0.6, -0.04, .lens, V3(0.72, 0.70, 0.66), 3)
            }
            spread([glasses], a + 0.15, b - 0.12, y, z, gap: 0.19, dyes: dye, turn: 0.25, k: 1.15, mass: V3(0.2, 0.15, 0.12), tall: 0.03)
        }
        for y in stride(from: Float(0.75), to: 2.2, by: 0.21) {
            for (x0, x1) in [(a + 0.2, -0.45), (0.45, b - 0.2)] {
                board(x0, x1, y, -d + 0.02, -d + 0.13, .lens, V3(0.80, 0.82, 0.82), t: 0.010)
                spread([glasses], x0, x1, y, -d + 0.10, gap: 0.17, dyes: dye, turn: 0.1, k: 1.1, mass: V3(0.3, 0.26, 0.22), tall: 0.03)
            }
        }
        box(-0.36, 0.36, 0.8, 2.1, -d + 0.02, -d + 0.03, .chrome, V3(0.75, 0.75, 0.74), 1)
        for x in [a + 0.2, 0.45] {
            for m in lod {
                m.quad(
                    V3(x, 2.24, -d + 0.03), V3(x + w / 2 - 0.65, 2.24, -d + 0.03), V3(x + w / 2 - 0.65, 2.28, -d + 0.03),
                    V3(x, 2.28, -d + 0.03), .signal, V3(1, 0.95, 0.85))
            }
        }
        box(-0.8, 0.8, y0 + 0.70, y0 + 0.74, -2.5, -1.9, .lens, V3(0.75, 0.74, 0.70), 15, s: true)
        for s in [Float(-1), 1] {
            box(s * 0.7 - 0.02, s * 0.7 + 0.02, y0, y0 + 0.70, -2.4, -2.0, .iron, Fit.iron, 5)
            put(G.bentwood, V3(s * 0.4, y0, s < 0 ? -1.55 : -2.95), s < 0 ? .pi : 0)
        }
        till(0.45, y0 + 0.74, -2.25)
        put(glasses, V3(-0.2, y0 + 0.74, -2.1), 0.3, k: 1.2, dye[1])
        put(G.plants[2], V3(b - 0.4, y0 + 0.2, -d + 0.7), k: 1.1)
        put(G.planter, V3(b - 0.4, y0, -d + 0.7), k: 1.3, V3(0.3, 0.32, 0.31))
        spots(4, z: -0.5, 0.9)
        spots(4, z: -2.3, 1.1)
        each { m, l in
            m.quad(
                V3(-0.22, st + 0.98, -0.62), V3(0.22, st + 0.98, -0.62), V3(0.22, st + 1.566, -0.62), V3(-0.22, st + 1.566, -0.62),
                .gallery, V3(1, 1, 1), uv: Gallery.uv(self.pics[1]))
        }
        for s in [Float(-1), 1] {
            for y in stride(from: Float(1.05), to: 2.0, by: 0.21) {
                aisle(s, -1.0, -d + 0.5, [y], .lens, V3(0.80, 0.82, 0.82), [([glasses], 0.18, dye)], deep: 0.12, k: 1.1)
            }
        }
    }

    func cordonnier(_ st: Float) {
        room(wall: V3(0.50, 0.40, 0.28), floor: (.boards, V3(0.45, 0.32, 0.22)), dado: V3(0.16, 0.08, 0.04))
        let a = -w / 2, b = w / 2,
            tan = [V3(0.28, 0.11, 0.035), V3(0.055, 0.03, 0.02), V3(0.42, 0.20, 0.07), V3(0.14, 0.03, 0.03), V3(0.03, 0.03, 0.035)]
        func pair(_ x: Float, _ y: Float, _ z: Float) {
            let c = r.pick(tan), t = r.r(-0.3, 0.3)
            put(G.shoe, V3(x - 0.045, y, z), t, k: 0.95, c)
            put(G.shoe, V3(x + 0.045, y, z - 0.015), t + r.r(-0.08, 0.08), k: 0.95, c)
        }
        let s = steps(a + 0.04, b - 0.04, st, -0.05, 3, rise: 0.17, run: 0.28, .wood, V3(0.24, 0.12, 0.06))
        for q in s {
            var x = a + 0.2
            while x < b - 0.12 {
                if r.chance(0.86) { pair(x, q.y, q.z) } else { put(G.jar, V3(x, q.y, q.z), k: 0.8, V3(0.05, 0.03, 0.02)) }
                x += r.r(0.23, 0.29)
            }
        }
        for y in [Float(0.6), 0.95, 1.3, 1.65, 2.0, 2.35] {
            board(a + 0.05, b - 0.05, y, -d + 0.02, -d + 0.32, .boards, V3(0.6, 0.42, 0.26))
            var x = a + 0.2
            while x < b - 0.12 {
                if r.chance(0.8) {
                    pair(x, y, -d + 0.18)
                } else {
                    put(G.carton, V3(x, y, -d + 0.17), 0, V3(0.2, 0.12, 0.28), V3(0.46, 0.34, 0.22))
                }
                x += 0.26
            }
        }
        counter(a + 0.5, b - 0.1, -d + 1.4, deep: 0.5, .wood, V3(0.20, 0.10, 0.05), top: (.leather, V3(0.12, 0.06, 0.035)))
        pair(a + 0.8, y0 + 1.02, -d + 1.15)
        each(1) { m, l in
            for i in 0..<14 {
                m.bx(
                    b - 0.045, b - 0.04, 1.3 + Float(i % 3) * 0.17, 1.42 + Float(i % 3) * 0.17, -0.9 - Float(i) * 0.09,
                    -0.86 - Float(i) * 0.09, .chrome, V3(0.7, 0.62, 0.4))
            }
        }
        globe(0, 2.55, -1.8, 0.11, 1.8)
        spots(2, z: -0.7, 0.9)
        aisle(
            -1, -1.05, -d + 0.45, [1.15, 1.48, 1.81, 2.14], .boards, V3(0.6, 0.42, 0.26),
            [([G.shoe], 0.12, tan), ([G.jar], 0.085, tan), ([G.shoe], 0.12, tan), ([G.handbag, G.shoe], 0.26, tan)], deep: 0.24)
        box(b - 0.038, b - 0.02, 1.24, 1.84, -2.20, -0.78, .wood, V3(0.13, 0.065, 0.03), 15)  // the board the keys hang on
    }

    func coiffeur(_ st: Float) {
        room(wall: V3(0.78, 0.70, 0.66), floor: (.lens, V3(0.56, 0.54, 0.52)))
        let a = -w / 2, b = w / 2, n = max(2, Int(w / 1.5)), tiles = V3(0.20, 0.33, 0.32)
        box(a, b, y0, 1.0, -d, -d + 0.015, .lens, tiles, 1)
        for i in 0..<n {
            let x = a + w * (Float(i) + 0.5) / Float(n)
            each { m, l in
                let k = [30, 14, 8][l]
                for j in 0..<k {
                    let t0 = Float(j) / Float(k) * 6.283, t1 = Float(j + 1) / Float(k) * 6.283
                    m.triangle(
                        V3(x, 1.65, -self.d + 0.05), V3(x + cos(t0) * 0.38, 1.65 + sin(t0) * 0.5, -self.d + 0.05),
                        V3(x + cos(t1) * 0.38, 1.65 + sin(t1) * 0.5, -self.d + 0.05), .chrome, V3(0.78, 0.78, 0.77))
                }
                m.band(V2(x, 1.65), 0.38, 0.41, 0, 6.283, -self.d + 0.06, k, .gold, Fit.brass)
            }
            board(x - 0.55, x + 0.55, 0.92, -d + 0.02, -d + 0.36, .lens, Fit.marble)
            spread(
                [G.jar, G.bottles[3], G.cup], x - 0.45, x - 0.05, 0.92, -d + 0.2, gap: 0.09, dyes: [V3(0.7, 0.5, 0.3), V3(0.2, 0.3, 0.3)],
                k: 0.8)
            let c = V3(0.07, 0.055, 0.05), z: Float = -d + 1.25
            box(x - 0.27, x + 0.27, y0 + 0.40, y0 + 0.54, z - 0.25, z + 0.25, .leather, c, 15)
            box(x - 0.25, x + 0.25, y0 + 0.54, y0 + 1.10, z + 0.20, z + 0.30, .leather, c, 31)
            for s in [Float(-1), 1] {
                box(x + s * 0.30 - 0.04, x + s * 0.30 + 0.04, y0 + 0.66, y0 + 0.71, z - 0.2, z + 0.2, .leather, c, 15, upTo: 1)
            }
            each { m, l in
                m.lathe(
                    V3(x, self.y0, z), [V2(0.24, 0), V2(0.22, 0.03), V2(0.05, 0.06), V2(0.05, 0.40)], [16, 9, 5][l], .chrome,
                    V3(0.7, 0.7, 0.7))
            }
        }
        box(a + 0.04, b - 0.04, y0, st, -0.5, -0.04, .lens, V3(0.74, 0.70, 0.66), 3)
        var x = a + 0.3
        while x < b - 0.2 {
            if r.chance(0.5) {
                put(G.plants[r.i(2)], V3(x, st + 0.14, -0.28), r.r(0, 6), k: 1)
                put(G.planter, V3(x, st, -0.28), k: 0.9, V3(0.74, 0.70, 0.64))
            } else {
                spread(G.bottles, x - 0.15, x + 0.2, st, -0.26, gap: 0.09, k: 0.7)
            }
            x += r.r(0.4, 0.55)
        }
        each { m, l in m.card(V3(a + 0.5, st + 0.32, -0.45), V3(0.55, 0, 0), V3(0, 0.7, 0), .poster, 0) }
        put(G.fauteuil, V3(b - 0.6, y0, -1.3), -0.9, V3(1, 1, 1), V3(0.42, 0.20, 0.18))
        for i in 0..<n { globe(a + w * (Float(i) + 0.5) / Float(n), 2.55, -d + 0.8, 0.11, 1.5) }
        spots(4, z: -1.0, 0.8)
    }
}

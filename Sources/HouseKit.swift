import Foundation
import simd

/// The repeated parts of the town's houses: windows, surrounds, shutters, railings, doors, gateways, shop fronts, dormers. The wall itself is not among them: every front has its own (TownFront), so nothing here is stretched to fill a gap.
/// Parts face +z, are centred on x and stand on y = 0; the wall's face is z = 0. Windows stand on their sill.
extension Town {
    final class HouseKit {
        static let tall: [Float] = [2.25, 1.86, 1.52, 1.22], wide: Float = 1.08  // openings; a part is scaled by at most about a tenth
        static let iron = V3(0.022, 0.023, 0.025), white = V3(1, 1, 1)
        let world: World
        var streets: StreetPlates?
        var surveyed: [FrontPart: Int] = [:]
        var addresses = TownFront.Book(), fittings = Fittings()
        // sash and frame: by kind, then by height
        var sash: [[Int]] = [], frame: [[Int]] = [], rail: [Int] = [], shut: [Int] = [], ajar: [Int] = [], closed: [Int] = [],
            perch: [Int] = [], bloom: [Int] = [], rafter = 0, broad: [Int] = [], band: [Int] = []
        var door: [Int] = [], gate: [[Int]] = [], barred = 0, grille = 0, light = 0, dormer: [Int] = [], pipe = 0, shoe = 0, corbel = 0,
            awning = [0, 0], step = 0, stack = 0, pots = 0, vent = 0, box = 0
        static let shopWide: [Float] = [2.35, 2.95, 3.70, 4.60, 5.75, 7.10]
        var shop: [[Int]] = [], panes: [[[Pane]]] = [], curtain = 0, card = 0, sheets = 0, paper = 0, roller = 0, easel = 0
        /// one pane of a shop front, for what hangs behind or on it: from, to, bottom, top, depth
        struct Pane { var a: Float, b: Float, y0: Float, y1: Float, z: Float }  // by kind, then by width
        private var words: [String: (id: Int, wide: Float)] = [:]
        init(_ w: World, preview: Bool = false) {
            world = w
            // Painted elevations use no instanced parts. Skip all uploads in the offline tool.
            if preview { return }
            windows()
            irons()
            doors()
            shops()
            roofs()
            footParts()
            var seen = Set<String>(), list: [(String, String)] = []
            for k in Trade.table.keys.sorted() {
                let t = Trade.table[k]!
                for n in t.words {
                    let f = t.font(n)
                    if seen.insert(f + "/" + n).inserted { list.append((n, f)) }
                }
            }
            let made = Many.map(list.count, part: 4) { [list] i in autoreleasepool { HouseKit.word(list[i].0, list[i].1) } }
            for (i, (s, f)) in list.enumerated() { words[f + "/" + s] = (world.add(made[i].0), made[i].1) }
            surveyParts()
        }

        /// a part in several versions, each drawn up to its distance
        func part(_ dist: [Float], shadow: Float = 60, _ f: (Mesh, Int) -> Void) -> Int {
            let l = dist.indices.map { i -> Geo in
                let m = Mesh()
                f(m, i)
                return m.geo()!
            }
            return world.add(Model(lods: l, dist: dist, shadow: shadow))
        }
        /// which height of window, and how much it is stretched
        static func fit(_ h: Float) -> (Int, Float) {
            let k = tall.indices.min { abs(log(tall[$0] / h)) < abs(log(tall[$1] / h)) }!
            return (k, h / tall[k])
        }
        static func shopFit(_ w: Float) -> (Int, Float) {
            let k = shopWide.indices.min { abs(log(shopWide[$0] / w)) < abs(log(shopWide[$1] / w)) }!
            return (k, w / shopWide[k])
        }

        // MARK: windows
        /// pane with a room behind it. The room is 3.6 m wide and 2.9 m high and knows where in it the pane is
        private func pane(_ m: Mesh, _ x0: Float, _ x1: Float, _ y0: Float, _ y1: Float, _ z: Float, low: Float = 0.42) {
            let t = m.tint, a = m.ao
            m.tint = 0
            m.ao = 0.85
            func u(_ x: Float) -> Float { clampf(0.5 + x / 3.6, 0, 1) }
            func v(_ y: Float) -> Float { clampf((y + low) / 2.95, 0, 1) }
            m.quad(
                V3(x0, y0, z), V3(x1, y0, z), V3(x1, y1, z), V3(x0, y1, z), .window, HouseKit.white,
                uv: (V2(u(x0), v(y0)), V2(u(x1), v(y0)), V2(u(x1), v(y1)), V2(u(x0), v(y1))))
            m.tint = t
            m.ao = a
        }
        /// two casements in their frame. rows: panes one above the other; cols: panes side by side in one leaf; light: a fixed light over the leaves
        private func casement(
            _ m: Mesh, _ l: Int, _ h: Float, rows: Int, cols: Int, light: Float = 0, w: Float = wide / 2, z: Float = -0.17
        ) {
            let c = V3(1, 1, 1), f: Float = 0.050, st: Float = 0.048, top = light > 0 ? h - light : h
            m.tint = 1
            pane(m, -w, w, 0, h, z - 0.012)
            if l == 0 {  // frame, leaves with their stiles, a rounded joint in the middle, thin bars
                m.bx(-w, -w + f, 0, h, z - 0.03, z + 0.035, .wood, c, top: false, bottom: false)
                m.bx(w - f, w, 0, h, z - 0.03, z + 0.035, .wood, c, top: false, bottom: false)
                m.bx(-w + f, w - f, h - f, h, z - 0.03, z + 0.035, .wood, c, top: false)
                m.bx(-w + f, w - f, 0, 0.045, z - 0.03, z + 0.05, .wood, c, bottom: false)
                if light > 0 {
                    m.bx(-w + f, w - f, top - 0.035, top + 0.035, z - 0.03, z + 0.045, .wood, c)
                    if cols > 1 || w > 0.6 {
                        m.bx(-0.014, 0.014, top + 0.035, h - f, z - 0.02, z + 0.012, .wood, c, top: false, bottom: false)
                    }
                }
                for s in [Float(-1), 1] {
                    let a = s > 0 ? Float(0.0) : -w + f, b = s > 0 ? w - f : Float(0.0)
                    m.bx(a, a + st, 0.045, top - 0.03, z - 0.02, z + 0.020, .wood, c, top: false, bottom: false)
                    m.bx(b - st, b, 0.045, top - 0.03, z - 0.02, z + 0.020, .wood, c, top: false, bottom: false)
                    m.bx(a + st, b - st, 0.045, 0.045 + 0.10, z - 0.02, z + 0.020, .wood, c, bottom: false)
                    m.bx(a + st, b - st, top - 0.035 - st, top - 0.03, z - 0.02, z + 0.020, .wood, c, top: false)
                    let y0: Float = 0.145, y1 = top - 0.035 - st, x0 = a + st, x1 = b - st
                    if rows > 1 {
                        for k in 1..<rows {
                            let y = y0 + (y1 - y0) * Float(k) / Float(rows)
                            m.bx(x0, x1, y - 0.011, y + 0.011, z - 0.012, z + 0.010, .wood, c)
                        }
                    }
                    if cols > 1 {
                        for k in 1..<cols {
                            let x = x0 + (x1 - x0) * Float(k) / Float(cols)
                            m.bx(x - 0.010, x + 0.010, y0, y1, z - 0.012, z + 0.010, .wood, c, top: false, bottom: false)
                        }
                    }
                }
                m.bx(-0.020, 0.020, 0.05, top - 0.03, z + 0.02, z + 0.034, .wood, c, top: false, bottom: false)
                m.tint = 0
                m.bx(-0.010, 0.010, 0.75, 0.88, z + 0.034, z + 0.060, .iron, V3(0.10, 0.09, 0.07))
                m.tint = 1
            } else {
                m.face(-w, -w + f + st, 0, h, z, .wood, c)
                m.face(w - f - st, w, 0, h, z, .wood, c)
                m.face(-w + f + st, w - f - st, h - f - st, h, z, .wood, c)
                m.face(-w + f + st, w - f - st, 0, 0.145, z, .wood, c)
                m.face(-0.055, 0.055, 0.145, h - f - st, z, .wood, c)
                if light > 0 { m.face(-w + f, w - f, top - 0.06, top + 0.04, z + 0.004, .wood, c) }
                if l == 1 {
                    if rows > 1 {
                        for k in 1..<rows {
                            let y = 0.145 + (top - 0.228) * Float(k) / Float(rows)
                            m.face(-w + f, w - f, y - 0.013, y + 0.013, z - 0.004, .wood, c)
                        }
                    }
                    if cols > 1 { for x in [-w / 2 - 0.0, w / 2] { m.face(x - 0.012, x + 0.012, 0.1, top - 0.05, z - 0.004, .wood, c) } }
                }
            }
        }
        /// the four sides of an opening, from the wall's face in to the window
        private func reveal(_ m: Mesh, _ h: Float, _ z: Float, _ mat: M, w: Float = wide / 2) {
            m.tint = 1
            m.ao = 0.66
            let c = HouseKit.white
            m.quad(V3(-w, 0, 0), V3(-w, 0, z), V3(-w, h, z), V3(-w, h, 0), mat, c)
            m.quad(V3(w, 0, z), V3(w, 0, 0), V3(w, h, 0), V3(w, h, z), mat, c)
            m.quad(V3(-w, h, 0), V3(-w, h, z), V3(w, h, z), V3(w, h, 0), mat, c * 0.85)
            m.ao = 0.9
            m.quad(V3(-w, 0, z), V3(-w, 0, 0), V3(w, 0, 0), V3(w, 0, z), .plain, c * 0.92)
            m.ao = 1
        }
        private func sill(_ m: Mesh, _ l: Int, _ w: Float, out: Float = 0.085, high: Float = 0.085) {
            if l == 0 {
                m.mould(
                    -w, w,
                    [
                        V2(0, -high), V2(out * 0.6, -high), V2(out * 0.72, -high * 0.55), V2(out, -high * 0.45), V2(out, -0.012),
                        V2(out - 0.012, 0), V2(0, 0.004)
                    ], .plain, HouseKit.white)
            } else if l == 1 {
                m.bx(-w, w, -high, 0, 0, out, .plain, HouseKit.white)
            } else {
                m.face(-w, w, -high, 0, out * 0.5, .plain, HouseKit.white)
            }
        }
        private func windows() {
            let w = HouseKit.wide / 2, one = HouseKit.white, D: [Float] = [26, 70, 178]
            // 0: tall panes, one to a leaf; 1: small panes, two by many; 2: without bars, renewed; 3: with a fixed light above
            sash = [
                (0..<4).map { k in part(D) { m, l in self.casement(m, l, HouseKit.tall[k], rows: [4, 3, 3, 2][k], cols: 1) } },
                (0..<4).map { k in part(D) { m, l in self.casement(m, l, HouseKit.tall[k], rows: [6, 5, 4, 3][k], cols: 2) } },
                (0..<4).map { k in part(D) { m, l in self.casement(m, l, HouseKit.tall[k], rows: 1, cols: 1) } },
                (0..<4).map { k in
                    part(D) { m, l in
                        self.casement(m, l, HouseKit.tall[k], rows: [3, 3, 2, 2][k], cols: 1, light: [0.52, 0.42, 0.34, 0.28][k])
                    }
                }
            ]
            // 0: only the opening in the plaster with a thin sill; 1: a flat band round it; 2: stone with an arched head; 3: moulded stone with a small cornice; 4: as 3 without its cornice
            func surround(_ kind: Int, _ k: Int) -> Int {
                part(D) { m, l in
                    let h = HouseKit.tall[k], stone: M = kind == 0 ? .plaster : .plain
                    self.reveal(m, h, -0.19, stone)
                    switch kind {
                    case 0: self.sill(m, l, w + 0.05, out: 0.06, high: 0.06)
                    case 1:
                        let b: Float = 0.135, t: Float = 0.022
                        for s in [Float(-1), 1] {
                            let x0 = s > 0 ? w : -w - b
                            if l < 2 {
                                m.bx(x0, x0 + b, 0, h + b, 0, t, .plaster, one, top: false, bottom: false)
                            } else {
                                m.face(x0, x0 + b, 0, h + b, 0.012, .plaster, one)
                            }
                        }
                        if l < 2 {
                            m.bx(-w - b, w + b, h, h + b, 0, t + 0.002, .plaster, one)
                        } else {
                            m.face(-w, w, h, h + b, 0.012, .plaster, one)
                        }
                        self.sill(m, l, w + b + 0.03)
                    case 2:
                        let b: Float = 0.17, t: Float = 0.028, rise: Float = 0.15, n = l == 0 ? 10 : 5
                        for s in [Float(-1), 1] {
                            let x0 = s > 0 ? w : -w - b
                            if l < 2 {
                                m.bx(x0, x0 + b, 0, h - rise + 0.02, 0, t, .plain, one, top: false, bottom: false)
                            } else {
                                m.face(x0, x0 + b, 0, h, 0.014, .plain, one)
                            }
                        }
                        // the lintel is cut as a flat arch: straight above, curved below
                        func y(_ x: Float) -> Float { h - rise * (x / w) * (x / w) }
                        for i in 0..<n {
                            let a = -w + 2 * w * Float(i) / Float(n), e = -w + 2 * w * Float(i + 1) / Float(n)
                            m.quad(
                                V3(a, y(a), t), V3(e, y(e), t), V3(e, h + b, t), V3(a, h + b, t), .plain, one,
                                uv: (V2(a, 1), V2(e, 1), V2(e, 0), V2(a, 0)), n: V3(0, 0, 1))
                            m.ao = 0.6
                            m.quad(
                                V3(e, y(e), t), V3(a, y(a), t), V3(a, y(a), -0.15), V3(e, y(e), -0.15), .plain, one * 0.9, n: V3(0, -1, 0))
                            m.ao = 1
                        }
                        for s in [Float(-1), 1] { m.face(s > 0 ? w : -w - b, s > 0 ? w + b : -w, h - rise, h + b, t, .plain, one) }
                        if l == 0 {
                            m.bx(-w - b, w + b, h + b - 0.001, h + b, 0, t, .plain, one, bottom: false)
                            m.mould(
                                -0.085, 0.085,
                                [V2(t, h - 0.03), V2(0.055, h - 0.02), V2(0.075, h + 0.10), V2(0.06, h + b + 0.05), V2(0, h + b + 0.06)],
                                .plain, one)
                        }
                        self.sill(m, l, w + b + 0.03)
                    default:
                        let b: Float = 0.165, t: Float = 0.040
                        for s in [Float(-1), 1] {
                            let x0 = s > 0 ? w : -w - b
                            if l < 2 {
                                m.bx(x0, x0 + b, 0, h + 0.02, 0, t, .plain, one, top: false, bottom: false)
                                if l == 0 {
                                    let q = s > 0 ? x0 + b - 0.045 : x0
                                    m.bx(q, q + 0.045, 0, h + b, t, t + 0.030, .plain, one)
                                    let r = s > 0 ? x0 : x0 + b - 0.022
                                    m.bx(r, r + 0.022, 0, h, t, t + 0.014, .plain, one)
                                }
                            } else {
                                m.face(x0, x0 + b, 0, h + 0.02, 0.02, .plain, one)
                            }
                        }
                        if l < 2 {
                            m.bx(-w - b, w + b, h + 0.02 - 0.02, h + b, 0, t, .plain, one)
                        } else {
                            m.face(-w - b, w + b, h, h + b, 0.02, .plain, one)
                        }
                        if l == 0 { m.bx(-w - b + 0.045, w + b - 0.045, h + b - 0.045, h + b, t, t + 0.030, .plain, one) }
                        if kind == 3 {
                            let y = h + b + 0.09
                            if l == 0 {
                                m.bx(-w - b, w + b, h + b, y, 0, 0.030, .plain, one, top: false)
                                m.mould(
                                    -w - b - 0.08, w + b + 0.08,
                                    [
                                        V2(0.03, y), V2(0.07, y + 0.02), V2(0.085, y + 0.055), V2(0.155, y + 0.075), V2(0.165, y + 0.115),
                                        V2(0.02, y + 0.145)
                                    ], .plain, one)
                            } else {
                                m.bx(-w - b - 0.06, w + b + 0.06, y, y + 0.12, 0, 0.14, .plain, one)
                            }
                        }
                        self.sill(m, l, w + b + 0.04, out: 0.11, high: 0.11)
                    }
                }
            }
            frame = (0..<5).map { kind in (0..<4).map { surround(kind, $0) } }
            // wide windows of younger houses: three metal leaves; the opening is 1.8 m
            broad = (0..<2).map { k in
                part(D) { m, l in
                    let W: Float = 0.9, h: Float = [1.5, 2.15][k], one = HouseKit.white, z: Float = -0.10
                    self.reveal(m, h, z, .plain, w: W)
                    m.tint = 1
                    self.pane(m, -W, W, 0, h, z - 0.01, low: 0.7)
                    let f: Float = 0.055
                    m.bx(-W, W, h - f, h, z - 0.02, z + 0.03, .iron, one)
                    m.bx(-W, W, 0, f, z - 0.02, z + 0.03, .iron, one)
                    for x in [-W + f / 2, -W / 3, W / 3, W - f / 2] {
                        m.bx(x - f / 2, x + f / 2, f, h - f, z - 0.02, z + 0.028, .iron, one, top: false, bottom: false)
                    }
                }
            }
        }

        // MARK: ironwork and shutters
        private func irons() {
            let w = HouseKit.wide / 2, I = HouseKit.iron, D: [Float] = [22, 62, 150]
            func bar(_ m: Mesh, _ a: V2, _ b: V2, _ t: Float, _ z: Float, _ l: Int) {
                if l == 0 {
                    m.beam(V3(a.x, a.y, z), V3(b.x, b.y, z), t, .iron, I)
                } else {
                    let d = norm(b - a), n = perp(d) * (t * (l == 1 ? 0.55 : 0.75))
                    m.quad(
                        V3(a.x - n.x, a.y - n.y, z), V3(a.x + n.x, a.y + n.y, z), V3(b.x + n.x, b.y + n.y, z), V3(b.x - n.x, b.y - n.y, z),
                        .iron, I, n: V3(0, 0, 1))
                }
            }
            func curl(_ m: Mesh, _ c: V2, _ r: Float, _ a0: Float, _ a1: Float, _ n: Int, _ z: Float, _ t: Float, _ l: Int) {
                let k = l == 0 ? n * 3 / 4 : max(2, n / 2)
                for i in 0..<k {
                    let a = mix(a0, a1, Float(i) / Float(k)), b = mix(a0, a1, Float(i + 1) / Float(k))
                    bar(m, c + V2(cos(a), sin(a)) * r, c + V2(cos(b), sin(b)) * r, t, z, l)
                }
            }
            // the grip: a wooden rail on a flat iron, let into both sides of the opening
            func grip(_ m: Mesh, _ y: Float, _ l: Int, wood: Bool) {
                m.tint = 0
                if l == 0 {
                    m.bx(-w, w, y - 0.012, y + 0.028, -0.075, -0.030, wood ? .wood : .iron, wood ? V3(0.085, 0.045, 0.022) : I, back: true)
                } else {
                    m.bx(-w, w, y - 0.012, y + 0.030, -0.075, -0.030, .iron, I)
                }
            }
            rail = [
                part(D, shadow: 60) { m, l in
                    m.tint = 0
                    grip(m, 0.44, l, wood: false)
                    bar(m, V2(-w, 0.07), V2(w, 0.07), 0.016, -0.052, l)
                    let n = l == 2 ? 6 : 9
                    for i in 0..<n {
                        let x = -w + 2 * w * (Float(i) + 0.5) / Float(n)
                        bar(m, V2(x, 0.07), V2(x, 0.43), 0.013, -0.052, l)
                    }
                },
                part(D, shadow: 60) { m, l in
                    m.tint = 0
                    grip(m, 0.46, l, wood: true)
                    for y in [Float(0.06), 0.34] { bar(m, V2(-w, y), V2(w, y), 0.016, -0.052, l) }
                    for i in 0..<4 {
                        let a = -w + 2 * w * Float(i) / 4, b = -w + 2 * w * Float(i + 1) / 4
                        bar(m, V2(a, 0.06), V2(b, 0.34), 0.012, -0.050, l)
                        bar(m, V2(b, 0.06), V2(a, 0.34), 0.012, -0.054, l)
                        if i > 0 { bar(m, V2(a, 0.06), V2(a, 0.45), 0.014, -0.052, l) }
                        if l == 0 { curl(m, V2((a + b) / 2, 0.20), 0.032, 0, 2 * .pi, 8, -0.046, 0.010, l) }
                    }
                },
                // wrought scrolls of the eighteenth century
                part([15, 62, 150]) { m, l in
                    m.tint = 0
                    grip(m, 0.62, l, wood: true)
                    bar(m, V2(-w, 0.06), V2(w, 0.06), 0.018, -0.052, l)
                    bar(m, V2(-w, 0.54), V2(w, 0.54), 0.016, -0.052, l)
                    for i in 0..<3 {
                        let c = -w + 2 * w * (Float(i) + 0.5) / 3, q = w / 3
                        if l < 2 {
                            for s in [Float(-1), 1] {
                                curl(
                                    m, V2(c + s * q * 0.46, 0.40), q * 0.42, s > 0 ? .pi : 0, s > 0 ? -.pi * 0.9 : .pi * 1.9, 12, -0.052,
                                    0.012, l)
                                curl(
                                    m, V2(c + s * q * 0.46, 0.18), q * 0.36, s > 0 ? .pi : 0, s > 0 ? .pi * 2.8 : -.pi * 1.8, 12, -0.052,
                                    0.012, l)
                                bar(m, V2(c, 0.40), V2(c, 0.18), 0.012, -0.052, l)
                            }
                        } else {
                            bar(m, V2(c - q * 0.6, 0.08), V2(c + q * 0.6, 0.52), 0.016, -0.052, l)
                            bar(m, V2(c + q * 0.6, 0.08), V2(c - q * 0.6, 0.52), 0.016, -0.052, l)
                        }
                        bar(m, V2(c - q, 0.06), V2(c - q, 0.54), 0.016, -0.052, l)
                    }
                    bar(m, V2(w - 0.01, 0.06), V2(w - 0.01, 0.54), 0.016, -0.052, l)
                },
                part(D, shadow: 60) { m, l in
                    m.tint = 0
                    grip(m, 0.40, l, wood: true)
                    bar(m, V2(-w, 0.21), V2(w, 0.21), 0.018, -0.052, l)
                },
                // cast ironwork of the boulevard houses, from the drawn sheet
                part(D, shadow: 60) { m, l in
                    m.tint = 0
                    m.quad(
                        V3(-w, 0.02, -0.045), V3(w, 0.02, -0.045), V3(w, 0.60, -0.045), V3(-w, 0.60, -0.045), .rail, I * 1.6,
                        uv: (V2(0.23, 0.97), V2(0.77, 0.97), V2(0.77, 0.39), V2(0.23, 0.39)))
                    grip(m, 0.60, l, wood: false)
                }
            ]
            // louvred shutters, folded back against the wall. The second set has one leaf half shut
            func leaf(_ m: Mesh, _ l: Int, _ h: Float, _ O: V3, _ X: V3, _ Z: V3) {
                let W: Float = w - 0.015, c = HouseKit.white, y0: Float = -0.01, y1 = h + 0.02
                func P(_ x: Float, _ y: Float, _ z: Float) -> V3 { O + X * x + V3(0, y, 0) + Z * z }
                func slab(_ a: Float, _ b: Float, _ y: Float, _ e: Float, _ z0: Float, _ z1: Float, _ c: V3) {
                    m.quad(P(a, y, z1), P(b, y, z1), P(b, e, z1), P(a, e, z1), .wood, c)
                    m.quad(P(b, y, z1), P(b, y, z0), P(b, e, z0), P(b, e, z1), .wood, c * 0.95)
                    m.quad(P(a, y, z0), P(a, y, z1), P(a, e, z1), P(a, e, z0), .wood, c * 0.95)
                    m.quad(P(a, e, z1), P(b, e, z1), P(b, e, z0), P(a, e, z0), .wood, c)
                    m.quad(P(b, y, z0), P(a, y, z0), P(a, e, z0), P(b, e, z0), .wood, c * 0.8)
                }
                if l == 2 {
                    slab(0, W, y0, y1, 0, 0.038, c * 0.86)
                    return
                }
                slab(0, 0.055, y0, y1, 0, 0.038, c)
                slab(W - 0.055, W, y0, y1, 0, 0.038, c)
                let mid = h * 0.46
                for y in [y0, mid, y1 - 0.075] { slab(0.055, W - 0.055, y, y + 0.075, 0, 0.038, c) }
                for (a, b) in [(y0 + 0.075, mid), (mid + 0.075, y1 - 0.075)] {
                    let n = l == 0 ? max(3, Int((b - a) / 0.058)) : max(2, Int((b - a) / 0.16)), g = (b - a) / Float(n)
                    m.ao = 0.7
                    m.quad(P(0.055, a, 0.006), P(W - 0.055, a, 0.006), P(W - 0.055, b, 0.006), P(0.055, b, 0.006), .wood, c * 0.35)
                    m.ao = 1
                    for k in 0..<n {
                        let y = a + g * Float(k)
                        m.quad(
                            P(0.055, y, 0.034), P(W - 0.055, y, 0.034), P(W - 0.055, y + g * 0.92, 0.010), P(0.055, y + g * 0.92, 0.010),
                            .wood, c * 0.93)
                    }
                }
            }
            func shutters(_ k: Int, _ half: Bool) -> Int {
                part([24, 60, 178]) { m, l in
                    m.tint = 1
                    let h = HouseKit.tall[k]
                    leaf(m, l, h, V3(w + 0.03, 0, 0.022), V3(1, 0, 0), V3(0, 0, 1))
                    if half {
                        let a: Float = 0.95
                        leaf(m, l, h, V3(-w - 0.02, 0, 0.03), V3(cos(a), 0, sin(a)), V3(-sin(a), 0, cos(a)) * 1)
                    } else {
                        leaf(m, l, h, V3(-w - 0.03 - (w - 0.015), 0, 0.022), V3(1, 0, 0), V3(0, 0, 1))
                    }
                    if l == 0 {
                        m.tint = 0
                        for s in [Float(-1), 1] {
                            for y in [h * 0.12, h * 0.85] {
                                m.bx(
                                    s > 0 ? w - 0.02 : -w - 0.05, s > 0 ? w + 0.05 : -w + 0.02, y, y + 0.025, 0.018, 0.026, .iron,
                                    HouseKit.iron)
                            }
                        }
                    }
                }
            }
            shut = (0..<4).map { shutters($0, false) }
            ajar = (0..<4).map { shutters($0, true) }
            // both leaves closed before the opening, and the dark behind them: without it the slit between them looks through the whole house
            closed = (0..<4).map { k in
                part([24, 60, 178]) { m, l in
                    m.tint = 1
                    for x in [-w + 0.004, Float(0.011)] { leaf(m, l, HouseKit.tall[k], V3(x, 0.02, -0.050), V3(1, 0, 0), V3(0, 0, 1)) }
                    m.tint = 0
                    m.face(-w, w, 0, HouseKit.tall[k], -0.12, .plain, V3(0.012, 0.011, 0.010))
                    m.tint = 1
                }
            }
            // a small balcony of its own before one window, 1.86 m wide: a slab on two consoles; the rail from the drawn sheet, or plain bars that swell
            perch = (0..<2).map { k in
                part([30, 80, 200]) { m, l in
                    let W: Float = 0.93, D: Float = 0.56, one = HouseKit.white
                    m.tint = 1
                    if l < 2 {
                        m.mould(
                            -W, W,
                            [
                                V2(0, -0.17), V2(D - 0.10, -0.17), V2(D - 0.05, -0.12), V2(D, -0.09), V2(D, -0.02), V2(D - 0.01, 0),
                                V2(0, 0)
                            ], .plain, one)
                    } else {
                        m.bx(-W, W, -0.16, 0, 0, D, .plain, one)
                    }
                    for x in [Float(-0.64), 0.64] {
                        if l == 0 {
                            m.mould(
                                x - 0.075, x + 0.075,
                                [
                                    V2(0.02, -0.62), V2(0.07, -0.60), V2(0.10, -0.50), V2(0.12, -0.38), V2(0.22, -0.30), V2(0.36, -0.26),
                                    V2(0.40, -0.17)
                                ], .plain, one)
                        } else {
                            m.bx(x - 0.075, x + 0.075, -0.50, -0.16, 0, 0.24, .plain, one)
                        }
                    }
                    m.tint = 0
                    let z = D - 0.045
                    if k == 0 || l == 2 {
                        m.quad(
                            V3(-W + 0.03, 0.05, z), V3(W - 0.03, 0.05, z), V3(W - 0.03, 0.96, z), V3(-W + 0.03, 0.96, z), .rail, I * 1.6,
                            uv: (V2(0, 0.97), V2(0.66, 0.97), V2(0.66, 0.03), V2(0, 0.03)))
                        for s in [Float(-1), 1] {
                            let x = s * (W - 0.03)
                            m.quad(
                                V3(x, 0.05, s > 0 ? z : 0), V3(x, 0.05, s > 0 ? 0 : z), V3(x, 0.96, s > 0 ? 0 : z),
                                V3(x, 0.96, s > 0 ? z : 0), .rail, I * 1.6, uv: (V2(0, 0.97), V2(0.28, 0.97), V2(0.28, 0.03), V2(0, 0.03)),
                                n: V3(s, 0, 0))
                        }
                    } else {
                        let n = l == 0 ? 15 : 9
                        func rod(_ x: Float, _ z: Float, _ o: V3) {
                            if l == 0 {
                                let b = V3(x, 0.07, z) + o * 0.02, c = V3(x, 0.30, z) + o * 0.07, e = V3(x, 0.62, z) + o * 0.01
                                for (p, q) in [(V3(x, 0.03, z), b), (b, c), (c, e), (e, V3(x, 0.96, z))] { m.beam(p, q, 0.013, .iron, I) }
                            } else {
                                m.beam(V3(x, 0.03, z), V3(x, 0.96, z), 0.016, .iron, I)
                            }
                        }
                        for i in 0..<n { rod(-W + 0.03 + (2 * W - 0.06) * Float(i) / Float(n - 1), z, V3(0, 0, 1)) }
                        for s in [Float(-1), 1] {
                            for i in 1..<(l == 0 ? 5 : 3) { rod(s * (W - 0.03), z * Float(i) / (l == 0 ? 5 : 3), V3(s, 0, 0)) }
                        }
                        m.bx(-W + 0.02, W - 0.02, 0.055, 0.075, z - 0.008, z + 0.008, .iron, I, back: true)
                    }
                    m.bx(-W + 0.01, W - 0.01, 0.955, 0.99, z - 0.022, z + 0.022, .iron, I, back: true)
                    for s in [Float(-1), 1] {
                        let x = s * (W - 0.03)
                        m.bx(x - 0.022, x + 0.022, 0.955, 0.99, 0, z, .iron, I)
                    }
                }
            }
            // other boxes on the sill than the red ones: a zinc trough with trailing green, lavender in a dark one, white flowers in clay
            bloom = (0..<3).map { k in
                let id = part([26, 64], shadow: 25) { m, l in
                    var r = RNG(UInt64(k) * 7 + 21)
                    let near = l == 0
                    m.tint = 0
                    let tub = [V3(0.34, 0.35, 0.36), V3(0.035, 0.050, 0.042), V3(0.24, 0.115, 0.070)][k]
                    m.bx(-0.5, 0.5, 0, 0.17, 0.02, 0.20, k == 0 ? .zinc : .iron, tub)
                    func card(_ p: V3, _ s: Float, _ turn: Float, _ lean: Float, _ cell: Int, _ c: V3, _ ao: Float) {
                        let x = V3(cos(turn), 0, -sin(turn)), f = V3(sin(turn), 0, cos(turn)),
                            y = simd_normalize(V3(0, cos(lean), 0) + f * sin(lean)), (u, e) = Foliage.leafUV(cell),
                            n = simd_normalize(simd_cross(x, y) + V3(0, 0.5, 0))
                        m.wind = 0.10
                        func v(_ a: Float, _ b: Float) -> UInt32 {
                            m.ao = ao * mix(0.55, 1, b)
                            return m.add(
                                p + x * (a * s) + y * (b * s), simd_normalize(n + x * a * 0.8), u + V2((a + 0.5) * e.x, (1 - b) * e.y), c)
                        }
                        let a = v(-0.5, 0), b = v(0.5, 0), c0 = v(0.5, 1), d = v(-0.5, 1)
                        m.tri(a, b, c0, .blade)
                        m.tri(a, c0, d, .blade)
                        m.wind = 0
                    }
                    let n = near ? 34 : 14
                    for i in 0..<n {
                        let q = Float(i) / Float(n - 1),
                            g = [V3(0.40, 0.52, 0.34), V3(0.50, 0.55, 0.50), V3(0.46, 0.58, 0.38)][k] * r.r(0.55, 0.95)
                        card(
                            V3(mix(-0.44, 0.44, q), r.r(0.10, 0.17), r.r(0.09, 0.19)), r.r(0.09, 0.155) * (near ? 1 : 1.5), r.r(-0.8, 0.8),
                            k == 0 && i % 2 == 0 ? r.r(1.7, 2.6) : r.r(-0.1, k == 1 ? 0.5 : 1.2), 6, g, 0.9)
                    }
                    if k > 0 {
                        for i in 0..<(near ? 16 : 8) {
                            let q = Float(i) / (near ? 15 : 7)
                            card(
                                V3(
                                    mix(-0.44, 0.44, q) + r.r(-0.03, 0.03), r.r(k == 1 ? 0.26 : 0.18, k == 1 ? 0.40 : 0.28), r.r(0.08, 0.20)
                                ), r.r(0.08, 0.13) * (near ? 1 : 1.3), r.r(-0.6, 0.6), r.r(-0.1, 0.6), 7,
                                k == 1 ? V3(0.26, 0.17, 0.52) : V3(0.80, 0.78, 0.74), 1)
                        }
                    }
                    m.ao = 1
                }
                world.models[id].lods.forEach { $0.leafy = true }
                return id
            }
            // ends of two rafters under a metre of eaves
            rafter = part([34, 95], shadow: 0) { m, l in
                m.tint = 1
                for x in l == 0 ? [Float(-0.25), 0.25] : [Float(0)] {
                    let h: Float = l == 0 ? 0.045 : 0.06
                    m.bx(x - h, x + h, -0.115, 0.01, 0, 0.36, .wood, HouseKit.white, top: false)
                }
            }
            // bars before a ground floor window: opening 1.05 x 1.55
            barred = part([26, 70, 170]) { m, l in
                let h: Float = 1.55, w: Float = 0.525
                self.reveal(m, h, -0.19, .plain, w: w)
                m.tint = 1
                if l < 2 {
                    m.tint = 0
                    self.casement(m, max(l, 1), h, rows: 3, cols: 1, w: w)
                    m.tint = 1
                } else {
                    self.pane(m, -w, w, 0, h, -0.17)
                }
                self.sill(m, l, w + 0.07)
                m.tint = 0
                let n = l == 2 ? 5 : 8
                for i in 0..<n {
                    let x = -w + 2 * w * (Float(i) + 0.5) / Float(n)
                    bar(m, V2(x, -0.02), V2(x, h + 0.02), 0.022, -0.02, l)
                }
                for y in [Float(0.28), 1.22] { m.bx(-w, w, y, y + 0.012, -0.034, -0.008, .iron, I) }
            }
        }

        // MARK: doors
        private func panel(_ m: Mesh, _ x0: Float, _ x1: Float, _ y0: Float, _ y1: Float, _ z: Float, _ l: Int, _ c: V3 = HouseKit.white) {
            if l > 0 {
                m.face(x0, x1, y0, y1, z + 0.004, .wood, c * 0.86)
                return
            }
            let b: Float = 0.035
            for (a, e, f, g) in [(x0, x1, y0, y0 + b), (x0, x1, y1 - b, y1), (x0, x0 + b, y0 + b, y1 - b), (x1 - b, x1, y0 + b, y1 - b)] {
                m.bx(a, e, f, g, z, z + 0.018, .wood, c)
            }
            m.ao = 0.75
            m.face(x0 + b, x1 - b, y0 + b, y1 - b, z + 0.002, .wood, c * 0.9)
            m.ao = 1
            if x1 - x0 > 0.24 && y1 - y0 > 0.24 {
                m.bx(x0 + b + 0.045, x1 - b - 0.045, y0 + b + 0.045, y1 - b - 0.045, z + 0.002, z + 0.013, .wood, c)
            }
        }
        /// house door 1.26 m wide and 2.72 m high with its surround; the leaf takes the tint, stone and iron keep their own colour
        private func houseDoor(_ m: Mesh, _ l: Int, _ kind: Int) {
            let w: Float = 0.63, h: Float = 2.72, z: Float = -0.24, leaf: Float = 2.10, stone = V3(0.80, 0.78, 0.74), one = HouseKit.white
            m.tint = 0
            m.ao = 0.6
            m.quad(V3(-w, -0.3, 0), V3(-w, -0.3, z), V3(-w, h, z), V3(-w, h, 0), .plain, stone)
            m.quad(V3(w, -0.3, z), V3(w, -0.3, 0), V3(w, h, 0), V3(w, h, z), .plain, stone)
            m.quad(V3(-w, h, 0), V3(-w, h, z), V3(w, h, z), V3(w, h, 0), .plain, stone * 0.8)
            m.ao = 1
            m.bx(-w, w, -0.35, 0.02, z - 0.05, 0.03, .plain, stone * 0.72)
            let b: Float = kind == 1 ? 0.20 : 0.15, t: Float = kind == 0 ? 0.03 : 0.045
            for s in [Float(-1), 1] {
                let x0 = s > 0 ? w : -w - b
                m.bx(x0, x0 + b, -0.35, h, 0, t, .plain, stone, top: false, bottom: false)
                if kind != 0 && l < 2 {
                    let q = s > 0 ? x0 + b - 0.05 : x0
                    m.bx(q, q + 0.05, 0, h + b, t, t + 0.025, .plain, stone)
                }
            }
            m.bx(-w - b, w + b, h, h + b, 0, t, .plain, stone)
            if kind == 1 {
                let y = h + b + 0.06
                m.bx(-w - b, w + b, h + b, y, 0, 0.03, .plain, stone)
                if l < 2 {
                    m.mould(
                        -w - b - 0.09, w + b + 0.09,
                        [V2(0.03, y), V2(0.08, y + 0.03), V2(0.10, y + 0.07), V2(0.20, y + 0.10), V2(0.21, y + 0.15), V2(0.02, y + 0.19)],
                        .plain, stone)
                } else {
                    m.bx(-w - b - 0.07, w + b + 0.07, y, y + 0.16, 0, 0.18, .plain, stone)
                }
            }
            m.tint = 1
            m.bx(-w, -w + 0.07, 0.02, h, z - 0.03, z + 0.04, .wood, one, top: false, bottom: false)
            m.bx(w - 0.07, w, 0.02, h, z - 0.03, z + 0.04, .wood, one, top: false, bottom: false)
            m.bx(-w + 0.07, w - 0.07, h - 0.07, h, z - 0.03, z + 0.04, .wood, one, top: false)
            m.bx(-w + 0.07, w - 0.07, leaf, leaf + 0.09, z - 0.03, z + 0.05, .wood, one)
            m.face(-w + 0.07, w - 0.07, 0.02, leaf, z, .wood, one)
            pane(m, -w + 0.07, w - 0.07, leaf + 0.09, h - 0.07, z - 0.01, low: -0.4)
            m.tint = 0
            if l < 2 {
                for i in 0..<5 {
                    let x = -w + 0.07 + (2 * w - 0.14) * (Float(i) + 0.5) / 5
                    m.beam(V3(x, leaf + 0.09, z + 0.02), V3(x, h - 0.07, z + 0.02), 0.014, .iron, HouseKit.iron)
                }
            }
            m.tint = 1
            if l < 2 {
                let x = w - 0.07
                if kind == 2 {
                    for s in [Float(-1), 1] {
                        let a = s > 0 ? Float(0.03) : -x + 0.05, e = s > 0 ? x - 0.05 : Float(-0.03)
                        panel(m, a + 0.02, e - 0.02, 0.18, 0.82, z, l)
                        panel(m, a + 0.02, e - 0.02, 0.94, 1.96, z, l)
                    }
                    m.bx(-0.02, 0.02, 0.03, leaf, z, z + 0.025, .wood, one * 0.92)
                } else {
                    panel(m, -x + 0.10, x - 0.10, 0.18, 0.76, z, l)
                    panel(m, -x + 0.10, x - 0.10, 0.88, 1.18, z, l)
                    panel(m, -x + 0.10, x - 0.10, 1.30, 1.96, z, l)
                }
                if l == 0 {
                    m.tint = 0
                    let g = V3(0.55, 0.40, 0.18), hx: Float = kind == 2 ? 0.08 : x - 0.05
                    m.bx(hx - 0.022, hx + 0.022, 1.00, 1.16, z, z + 0.012, .gold, g)
                    m.box(V3(hx, 1.08, z + 0.045), V3(0.045, 0.045, 0.045), .gold, g)
                    m.bx(-w - 0.13 - b, -w - 0.03 - b, 1.30, 1.52, 0.001, 0.018, .gold, V3(0.42, 0.36, 0.26))
                    for k in 0..<4 {
                        m.bx(
                            -w - 0.095 - b, -w - 0.065 - b, 1.34 + Float(k) * 0.045, 1.36 + Float(k) * 0.045, 0.018, 0.024, .iron,
                            V3(0.5, 0.5, 0.5))
                    }
                }
            }
        }
        /// gateway to a courtyard. kind 0: basket arch in stone; 1: straight lintel with a cornice; 2: half-round arch in dressed stone. The leaves take the tint
        private func gateway(_ m: Mesh, _ l: Int, _ w: Float, _ kind: Int) {
            let r = w / 2, h: Float = kind == 1 ? 3.15 : 3.30, rise: Float = kind == 0 ? 0.55 : (kind == 1 ? 0 : min(r, 1.25)),
                sp = h - rise, z: Float = -0.36, st = V3(0.82, 0.80, 0.76), one = HouseKit.white, n = l == 0 ? 16 : (l == 1 ? 10 : 6),
                b: Float = 0.26, H = h + 0.02
            m.tint = 0
            func y(_ x: Float) -> Float { rise <= 0 ? h : sp + rise * (max(0, 1 - pow(abs(x) / r, kind == 0 ? 2.6 : 2))).squareRoot() }
            for i in 0..<n {
                let a = -r * cos(Float(i) / Float(n) * .pi), e = -r * cos(Float(i + 1) / Float(n) * .pi)
                let ya = y(a), ye = y(e)
                if rise > 0 { m.quad(V3(a, ya, 0.05), V3(e, ye, 0.05), V3(e, H + b, 0.05), V3(a, H + b, 0.05), .plain, st, n: V3(0, 0, 1)) }
                m.ao = 0.55
                let nn = simd_normalize(V3(ye - ya, -(e - a), 0))
                m.quad(V3(e, ye, 0.05), V3(a, ya, 0.05), V3(a, ya, z), V3(e, ye, z), .plain, st, n: rise > 0 ? nn : V3(0, -1, 0))
                m.ao = 1
                m.tint = 1
                m.quad(
                    V3(a, sp - 0.06, z), V3(e, sp - 0.06, z), V3(e, ye, z), V3(a, ya, z), .wood, one * 0.92,
                    uv: (V2(a, 1), V2(e, 1), V2(e, 0), V2(a, 0)), n: V3(0, 0, 1))
                m.tint = 0
            }
            if rise <= 0 { m.bx(-r - b, r + b, h, h + b, 0, 0.05, .plain, st) }
            for s in [Float(-1), 1] {
                m.ao = 0.55
                m.quad(
                    V3(s * r, -0.4, s > 0 ? z : 0.05), V3(s * r, -0.4, s > 0 ? 0.05 : z), V3(s * r, sp, s > 0 ? 0.05 : z),
                    V3(s * r, sp, s > 0 ? z : 0.05), .plain, st, n: V3(-s, 0, 0))
                m.ao = 1
                let x0 = s > 0 ? r : -r - b
                m.bx(x0, x0 + b, -0.4, rise > 0 ? H + b : h, 0, 0.05, .plain, st, top: false, bottom: false)
                if l < 2 {
                    m.bx(s > 0 ? x0 - 0.02 : x0, s > 0 ? x0 + b : x0 + b + 0.02, -0.4, 0.62, 0.05, 0.08, .plain, st * 0.9)
                    if kind != 2 {
                        let q = s > 0 ? x0 + b - 0.06 : x0
                        m.bx(q, q + 0.06, 0.62, H + b, 0.05, 0.075, .plain, st)
                    } else {
                        for k in 0..<5 {
                            let y0 = 0.66 + Float(k) * 0.56
                            m.bx(x0, x0 + b, y0, y0 + 0.50, 0.05, 0.075, .plain, st)
                        }
                    }
                }
            }
            if l < 2 {
                let y = H + b
                m.bx(-r - b, r + b, y - 0.06, y, 0.05, 0.075, .plain, st)
                if kind != 2 {
                    m.mould(
                        -r - b - 0.12, r + b + 0.12,
                        [V2(0.03, y), V2(0.09, y + 0.03), V2(0.12, y + 0.09), V2(0.27, y + 0.13), V2(0.28, y + 0.19), V2(0.02, y + 0.24)],
                        .plain, st)
                }
                if rise > 0 {
                    m.mould(
                        -0.15, 0.15, [V2(0.05, h - 0.05), V2(0.12, h - 0.01), V2(0.16, h + 0.16), V2(0.10, H + b), V2(0.05, H + b + 0.01)],
                        .plain, st)
                }
            } else if kind != 2 {
                m.bx(-r - b - 0.10, r + b + 0.10, H + b, H + b + 0.20, 0, 0.22, .plain, st)
            }
            // two leaves, a small door let into the right one, a beam where the arch begins
            m.tint = 1
            m.face(-r, r, 0.03, sp - 0.05, z, .wood, one)
            m.bx(-r, r, sp - 0.12, sp + 0.03, z, z + 0.07, .wood, one)
            m.bx(-0.045, 0.045, 0.03, sp - 0.12, z, z + 0.05, .wood, one * 0.95)
            if l < 2 {
                for s in [Float(-1), 1] {
                    let a = s > 0 ? Float(0.09) : -r + 0.07, e = s > 0 ? r - 0.07 : Float(-0.09)
                    panel(m, a, e, 0.14, 0.86, z, l)
                    let q = (a + e) / 2
                    panel(m, a, q - 0.03, 1.00, sp - 0.30, z, l)
                    panel(m, q + 0.03, e, 1.00, sp - 0.30, z, l)
                }
                if rise > 0.2 {
                    m.bx(-0.035, 0.035, sp, h - 0.02, z, z + 0.04, .wood, one)
                } else {
                    m.bx(-r, r, sp - 0.05, h, z - 0.02, z + 0.02, .wood, one)
                }
                m.tint = 0
                m.bx(-r, r, -0.4, 0.03, z - 0.1, -0.02, .plain, st * 0.62)
                if l == 0 {
                    for s in [Float(-1), 1] {
                        m.lathe(
                            V3(s * 0.20, 1.18, z + 0.02), [V2(0.05, 0), V2(0.055, 0.03), V2(0.02, 0.05)], 8, .gold, V3(0.42, 0.30, 0.13))
                        m.band(V2(s * 0.20, 1.10), 0.045, 0.060, 0, 2 * .pi, z + 0.055, 10, .gold, V3(0.42, 0.30, 0.13), depth: 0.012)
                        m.lathe(
                            V3(s * (r - 0.05), -0.2, 0.02), [V2(0.15, 0), V2(0.14, 0.42), V2(0.08, 0.60), V2(0, 0.62)], 8, .plain, st * 0.7)
                    }
                }
            } else {
                m.tint = 0
                m.bx(-r, r, -0.4, 0.03, z, -0.02, .plain, st * 0.62)
            }
            m.tint = 0
        }
        static let gateWide: [Float] = [2.45, 3.10]
        private func doors() {
            let D: [Float] = [26, 70, 178]
            door = (0..<3).map { k in part(D) { m, l in self.houseDoor(m, l, k) } }
            gate = (0..<3).map { k in HouseKit.gateWide.map { w in part(D) { m, l in self.gateway(m, l, w, k) } } }
            // cellar grating low in a wall, vent in a gable
            grille = part([16, 36], shadow: 0) { m, l in
                m.tint = 0
                m.bx(-0.36, 0.36, 0, 0.30, 0, 0.02, .plain, V3(0.6, 0.58, 0.54))
                m.face(-0.30, 0.30, 0.05, 0.25, 0.021, .iron, V3(0.012, 0.012, 0.012))
                if l == 0 {
                    for i in 0..<9 {
                        let x = -0.28 + Float(i) * 0.07
                        m.bx(x - 0.007, x + 0.007, 0.05, 0.25, 0.021, 0.030, .iron, V3(0.05, 0.05, 0.05))
                    }
                }
            }
        }

        // MARK: roofs
        private func roofs() {
            let D: [Float] = [40, 110, 420], one = HouseKit.white, zinc = V3(0.82, 0.83, 0.85)
            func small(_ m: Mesh, _ l: Int, _ w: Float, _ y0: Float, _ y1: Float, _ z: Float) {
                let q = m.v.count
                self.casement(m, min(l, 1), y1 - y0, rows: 3, cols: 1, w: w, z: z)
                for i in q..<m.v.count { m.v[i].py += y0 }
                for i in q..<m.v.count where m.v[i].tint > 0 {
                    m.v[i].tint = 0
                    m.v[i].r *= 0.62
                    m.v[i].g *= 0.61
                    m.v[i].b *= 0.57
                }
            }
            // dormers stand in line with the wall or a little behind it. Their cheeks run 3 m back into the slope. 0: gable; 1: flat zinc lid; 2: round zinc hood
            dormer = (0..<3).map { k in
                part(D, shadow: 200) { m, l in
                    let w: Float = 0.62, h: Float = 1.60, back: Float = -3.0
                    m.tint = 1
                    for s in [Float(-1), 1] {
                        let a = s > 0 ? Float(0.45) : -w, b = s > 0 ? w : Float(-0.45)
                        m.bx(a, b, -0.35, h + 0.02, -0.14, 0.02, .plain, one, top: false)
                        m.tint = 0
                        m.quad(
                            V3(s * w, -0.35, s > 0 ? 0 : back), V3(s * w, -0.35, s > 0 ? back : 0), V3(s * w, h, s > 0 ? back : 0),
                            V3(s * w, h, s > 0 ? 0 : back), .zinc, zinc, uv: (V2(0, 2), V2(3, 2), V2(3, 0), V2(0, 0)))
                        m.tint = 1
                    }
                    m.bx(-w, w, -0.35, 0.20, -0.14, 0.021, .plain, one, bottom: false)
                    m.bx(-w - 0.04, w + 0.04, 0.13, 0.20, 0, 0.09, .plain, one)
                    m.bx(-w, w, h - 0.12, h + 0.02, -0.14, 0.021, .plain, one, top: false)
                    small(m, l, 0.45, 0.20, h - 0.12, -0.09)
                    m.tint = 1
                    switch k {
                    case 0:
                        let p: Float = 0.52, o: Float = 0.13
                        m.triangle(V3(-w, h, 0.021), V3(w, h, 0.021), V3(0, h + p, 0.021), .plain, one)
                        m.tint = 0
                        for s in [Float(-1), 1] {
                            let e = V3(s * (w + o), h - o * p / w, 0.14), t = V3(0, h + p + 0.03, 0.14), z = V3(0, 0, back - 0.14),
                                n = simd_normalize(V3(s * p, w, 0))
                            if s < 0 {
                                m.quad(e, t, t + z, e + z, .zinc, zinc, uv: (V2(0, 0), V2(0.9, 0), V2(0.9, 3), V2(0, 3)), n: n)
                            } else {
                                m.quad(t, e, e + z, t + z, .zinc, zinc, uv: (V2(0, 0), V2(0.9, 0), V2(0.9, 3), V2(0, 3)), n: n)
                            }
                            let d = V3(0, -0.10, 0)
                            if s < 0 {
                                m.quad(e + d, t + d, t, e, .plain, one * 0.72, n: V3(0, 0, 1))
                            } else {
                                m.quad(t + d, e + d, e, t, .plain, one * 0.72, n: V3(0, 0, 1))
                            }
                        }
                    case 1:
                        m.tint = 0
                        m.bx(-w - 0.13, w + 0.13, h + 0.02, h + 0.11, -0.2, 0.13, .zinc, zinc)
                        m.quad(
                            V3(-w - 0.13, h + 0.11, 0.13), V3(w + 0.13, h + 0.11, 0.13), V3(w + 0.13, h + 0.28, back),
                            V3(-w - 0.13, h + 0.28, back), .zinc, zinc, n: V3(0, 1, 0.05))
                        for s in [Float(-1), 1] {
                            m.quad(
                                V3(s * (w + 0.1), h - 0.02, s > 0 ? 0.13 : back), V3(s * (w + 0.1), h - 0.02, s > 0 ? back : 0.13),
                                V3(s * (w + 0.1), h + 0.2, s > 0 ? back : 0.13), V3(s * (w + 0.1), h + 0.12, s > 0 ? 0.13 : back), .zinc,
                                zinc)
                        }
                    default:
                        let n = l == 0 ? 12 : 6
                        m.band(V2(0, h - 0.02), 0.001, w, 0, .pi, 0.021, n, .plain, one)
                        m.band(V2(0, h - 0.02), w - 0.03, w + 0.10, 0, .pi, 0.10, n, .plain, one, depth: 0.1)
                        m.tint = 0
                        for i in 0..<n {
                            let a = Float(i) / Float(n) * .pi, b = Float(i + 1) / Float(n) * .pi, r = w + 0.08
                            m.quad(
                                V3(cos(a) * r, h + sin(a) * r, 0.07), V3(cos(a) * r, h + sin(a) * r, back),
                                V3(cos(b) * r, h + sin(b) * r, back), V3(cos(b) * r, h + sin(b) * r, 0.07), .zinc, zinc,
                                n: V3(cos((a + b) / 2), sin((a + b) / 2), 0))
                        }
                    }
                }
            }
            // one metre of rain pipe, and the cast iron shoe at its foot
            pipe = part([34, 95], shadow: 0) { m, l in
                m.tint = 0
                m.lathe(V3(0, 0, 0.085), [V2(0.05, 0), V2(0.05, 1)], l == 0 ? 10 : 5, .plain, V3(0.60, 0.585, 0.56))
                if l == 0 { m.bx(-0.075, 0.075, 0.48, 0.515, 0, 0.142, .iron, V3(0.30, 0.31, 0.32)) }
            }
            shoe = part([34, 80], shadow: 0) { m, l in
                m.tint = 1
                m.lathe(
                    V3(0, -0.3, 0.085), [V2(0.066, 0), V2(0.066, 1.95), V2(0.078, 1.96), V2(0.078, 2.02), V2(0.05, 2.03)], l == 0 ? 10 : 5,
                    .iron, one)
                if l == 0 { m.bx(-0.09, 0.09, 0.9, 0.94, 0, 0.155, .iron, one) }
            }
            // bracket under a balcony
            corbel = part([42, 120]) { m, l in
                m.tint = 1
                if l == 0 {
                    m.mould(
                        -0.11, 0.11,
                        [
                            V2(0.02, -0.78), V2(0.10, -0.76), V2(0.13, -0.66), V2(0.12, -0.52), V2(0.20, -0.42), V2(0.36, -0.36),
                            V2(0.50, -0.30), V2(0.52, -0.19)
                        ], .plain, one)
                } else {
                    m.bx(-0.11, 0.11, -0.6, -0.19, 0, 0.30, .plain, one)
                }
            }
            // a chimney stack, 1.6 m long and 2.4 m high up to its foot of pots at y = 0; and a row of clay pots on its ledge, 1.5 m long
            stack = part([900]) { m, l in
                m.tint = 1
                m.bx(-0.8, 0.8, -2.4, 0, -0.24, 0.24, .plaster, one, back: true, bottom: false)
            }
            pots = part([60, 160, 420]) { m, l in
                m.tint = 0
                m.bx(-0.80, 0.80, -0.12, 0, -0.31, 0.31, .plain, V3(0.52, 0.45, 0.38), back: true, bottom: l == 0)
                m.tint = 1
                for k in 0..<5 {
                    let x = -0.56 + Float(k) * 0.28, t: Float = [1, 0.92, 1.12, 0.98, 1.05][k]
                    m.lathe(
                        V3(x, 0, 0),
                        l == 0
                            ? [
                                V2(0.125, 0), V2(0.105, 0.10), V2(0.092, 0.46 * t), V2(0.115, 0.49 * t), V2(0.105, 0.55 * t),
                                V2(0.065, 0.55 * t), V2(0.065, 0.40 * t)
                            ] : (l == 1 ? [V2(0.12, 0), V2(0.10, 0.55 * t), V2(0, 0.55 * t)] : [V2(0.12, 0), V2(0.10, 0.55 * t)]),
                        l == 0 ? 9 : 4, .flat, one * [1, 0.8, 1.1, 0.7, 0.95][k])
                }
            }
        }

        // MARK: shop fronts
        /// kind 0: painted joinery set before the wall, panelled below; 1: large panes in thin metal; 2: panes set back between piers of stone under one beam. The joinery takes the tint; 3.25 m high to the top of its cornice
        static let shopTall: Float = 3.25, fascia: Float = 2.86
        private func front(_ m: Mesh, _ l: Int, _ w: Float, _ kind: Int, _ seed: UInt64) -> [Pane] {
            var out: [Pane] = []
            let W = w / 2, one = HouseKit.white
            var d = RNG(seed)
            m.tint = 1
            let doorW: Float = w < 2.5 ? 0.84 : 0.92
            func glass(_ a: Float, _ b: Float, _ y0: Float, _ y1: Float, _ z: Float) {
                m.tint = 0
                func u(_ x: Float) -> Float { w > 5.2 ? (x + W) / w : 0.5 + x / 5.2 }
                m.quad(
                    V3(a, y0, z), V3(b, y0, z), V3(b, y1, z), V3(a, y1, z), .shopWin, V3(u(dc), abs(u(dc + doorW / 2) - u(dc)), 1),
                    uv: (V2(u(a), y0 / 3.3), V2(u(b), y0 / 3.3), V2(u(b), y1 / 3.3), V2(u(a), y1 / 3.3)))
                m.tint = 1
            }
            // where the door is: in the middle, or at one end
            let end: Float = kind == 1 ? 0.07 : (kind == 2 ? 0.34 : 0.21), inner = W - end,
                place = w < 2.6 ? d.pick([Float(-1), 1]) : (w > 4.2 && d.chance(0.55) ? 0 : d.pick([Float(-1), 1])),
                dc = place * (inner - doorW / 2 - 0.05), top: Float = kind == 1 ? 2.72 : 2.62,
                base: Float = kind == 0 ? 0.62 : (kind == 1 ? 0.16 : 0.42), zg: Float = kind == 2 ? -0.22 : -0.05,
                mat: M = kind == 1 ? .iron : .wood, pier: M = kind == 2 ? .plain : mat
            // the wall behind is cut away: close what is left of it
            if kind != 1 { m.face(-W, W, top, HouseKit.shopTall, 0, mat, one * 0.6) }
            for s in [Float(-1), 1] {
                let a = s > 0 ? W - end : -W, b = a + end
                if kind == 2 {
                    m.tint = 0
                    let c = V3(0.80, 0.78, 0.74)
                    m.bx(a, b, -0.4, 2.62, -0.35, 0.03, .plain, c, top: false, bottom: false)
                    m.bx(a - 0.02, b + 0.02, -0.4, 0.45, 0, 0.055, .plain, c * 0.88)
                    m.bx(a - 0.03, b + 0.03, 2.44, 2.62, -0.35, 0.07, .plain, c)
                    m.tint = 1
                } else {
                    m.bx(a, b, -0.4, top + 0.02, -0.25, kind == 0 ? 0.10 : 0.05, pier, one, top: false, bottom: false)
                    if kind == 0 && l < 2 {
                        m.bx(a - 0.012, b + 0.012, -0.4, 0.16, 0.05, 0.125, .wood, one * 0.9)
                        m.bx(a - 0.012, b + 0.012, top - 0.14, top - 0.04, 0.05, 0.125, .wood, one)
                        if l == 0 {
                            panel(m, a + 0.035, b - 0.035, 0.24, 0.60, 0.10, 0)
                            panel(m, a + 0.035, b - 0.035, 0.70, top - 0.22, 0.10, 0)
                        }
                    }
                }
            }
            // board for the name, with its cornice
            switch kind {
            case 0:
                m.bx(-W, W, top, 3.08, -0.05, 0.115, .wood, one)
                if l == 0 {
                    m.mould(
                        -W - 0.03, W + 0.03,
                        [V2(0.115, 3.05), V2(0.15, 3.07), V2(0.17, 3.12), V2(0.28, 3.16), V2(0.29, 3.21), V2(0, 3.25)], .wood, one)
                    m.mould(
                        -W, W, [V2(0.115, top - 0.01), V2(0.145, top + 0.01), V2(0.145, top + 0.05), V2(0.115, top + 0.07)], .wood, one,
                        ends: false)
                } else {
                    m.bx(-W - 0.02, W + 0.02, 3.08, 3.25, -0.05, 0.25, .wood, one)
                }
            case 1:
                m.bx(-W, W, top, 3.18, -0.05, 0.09, .iron, one)
                if l < 2 { m.bx(-W, W, 3.18, 3.22, -0.05, 0.12, .iron, one * 0.8) }
                m.face(-W, W, 3.2, HouseKit.shopTall, 0.0, .plaster, one)
            default:
                m.bx(-W, W, top, 3.12, -0.3, 0.075, .wood, one)
                if l < 2 { m.bx(-W, W, 3.12, 3.20, -0.05, 0.13, .wood, one) }
                m.face(-W, W, 3.18, HouseKit.shopTall, 0.002, .plaster, V3(0.8, 0.8, 0.8))
            }
            // panes left and right of the door
            let da = dc - doorW / 2 - 0.05, db = dc + doorW / 2 + 0.05
            for (a, b) in [(-inner, da), (db, inner)] where b - a > 0.06 {
                if b - a < 0.24 {
                    m.bx(a, b, -0.4, top, -0.25, 0.05, mat, one, top: false, bottom: false)
                    continue
                }
                let low = d.chance(0.25) && kind == 1 ? Float(0.05) : base
                m.bx(
                    a, b, -0.4, low, -0.3, zg + 0.09, kind == 2 ? .plain : mat,
                    kind == 2 ? V3(0.72, 0.70, 0.67) : one * (kind == 0 ? 0.96 : 1))
                if kind == 0 {
                    m.bx(a, b, low, low + 0.045, -0.2, 0.085, .wood, one)
                    if l < 2 {
                        let n = max(1, Int(((b - a) / 0.85).rounded()))
                        for k in 0..<n {
                            let p = a + (b - a) * Float(k) / Float(n), q = a + (b - a) * Float(k + 1) / Float(n)
                            panel(m, p + 0.05, q - 0.05, 0.10, low - 0.07, zg + 0.09, l)
                        }
                    }
                }
                glass(a, b, low, top, zg)
                out.append(Pane(a: a + 0.03, b: b - 0.03, y0: low + 0.05, y1: kind == 1 ? top - 0.03 : 2.12, z: zg))
                let f: Float = kind == 1 ? 0.045 : 0.055, n = max(1, Int(((b - a) / (kind == 0 ? 1.05 : 1.6)).rounded()))
                for k in 0...n {
                    let x = a + (b - a) * Float(k) / Float(n), p = max(a, x - f / 2), q = min(b, x + f / 2)
                    if l < 2 {
                        m.bx(p, q, low, top, zg - 0.02, zg + 0.04, mat, one, top: false, bottom: false)
                    } else {
                        m.face(p, q, low, top, zg + 0.02, mat, one)
                    }
                }
                if kind != 1 {
                    m.bx(a, b, 2.12, 2.165, zg - 0.02, zg + 0.035, mat, one)
                    if l == 0 && kind == 0 {
                        let c = max(2, Int((b - a) / 0.34))
                        for k in 1..<c {
                            let x = a + (b - a) * Float(k) / Float(c)
                            m.bx(x - 0.012, x + 0.012, 2.165, top, zg - 0.01, zg + 0.02, .wood, one, top: false, bottom: false)
                        }
                    }
                }
            }
            // the door in its recess
            let z: Float = kind == 1 ? -0.10 : -0.42, a = da + 0.05, b = db - 0.05
            for (p, q) in [(da, a), (b, db)] {
                m.bx(p, q, -0.4, top, z, kind == 2 ? zg + 0.05 : 0.055, mat, one, top: false, bottom: false)
            }
            m.tint = 0
            m.bx(da, db, -0.4, 0.03, z - 0.05, 0.01, .plain, V3(0.52, 0.51, 0.49))
            m.tint = 1
            m.ao = 0.7
            m.quad(V3(a, top, 0), V3(a, top, z), V3(b, top, z), V3(b, top, 0), mat, one * 0.8)
            m.ao = 1
            m.bx(a, a + 0.09, 0.03, 2.12, z - 0.03, z + 0.03, mat, one, top: false, bottom: false)
            m.bx(b - 0.09, b, 0.03, 2.12, z - 0.03, z + 0.03, mat, one, top: false, bottom: false)
            m.bx(a, b, 2.10, 2.20, z - 0.03, z + 0.035, mat, one)
            m.bx(a + 0.09, b - 0.09, 0.03, kind == 1 ? 0.14 : 0.55, z - 0.03, z + 0.02, mat, one, bottom: false)
            if kind != 1 && l < 2 { panel(m, a + 0.13, b - 0.13, 0.12, 0.47, z + 0.02, l) }
            glass(a + 0.09, b - 0.09, kind == 1 ? 0.14 : 0.55, 2.10, z)
            glass(a, b, 2.20, top, z)
            if l == 0 {
                m.tint = 0
                let hx = place > 0 ? a + 0.13 : b - 0.13
                m.bx(hx - 0.012, hx + 0.012, 0.92, kind == 1 ? 1.62 : 1.24, z + 0.05, z + 0.072, .chrome, V3(0.55, 0.50, 0.42))
                m.bx(hx - 0.008, hx + 0.008, 0.95, 0.97, z + 0.02, z + 0.055, .chrome, V3(0.5, 0.5, 0.5))
                m.tint = 1
            }
            m.tint = 0
            return out
        }
        private func shops() {
            let D: [Float] = [24, 66, 178]
            panes = Array(repeating: Array(repeating: [], count: 6), count: 6)
            shop = (0..<6).map { v in
                HouseKit.shopWide.enumerated().map { k, w in
                    part(D) { m, l in
                        let q = self.front(m, l, w, v / 2, UInt64(v * 10 + k + 5))
                        if l == 0 { self.panes[v][k] = q }
                    }
                }
            }
            // what hangs on the panes, 1 m wide: half a curtain on its brass rod, a framed card, sheets in rows, brown paper over a shop to let, a rolled shutter, a board on the pavement
            curtain = part([22, 60], shadow: 0) { m, l in
                m.tint = 1
                let n = l == 0 ? 26 : 8, one = HouseKit.white
                func z(_ i: Int) -> Float { 0.012 + (i % 2 == 0 ? 0 : 0.016) }
                for i in 0..<n {
                    let a = -0.5 + Float(i) / Float(n), b = a + 1 / Float(n), c = one * (i % 2 == 0 ? 0.96 : 0.84)
                    m.quad(V3(a, 0, z(i)), V3(b, 0, z(i + 1)), V3(b, 1, z(i + 1)), V3(a, 1, z(i)), .canvas, c)
                }
                m.tint = 0
                if l == 0 { m.bx(-0.5, 0.5, 0.985, 1.012, 0.015, 0.036, .gold, V3(0.42, 0.29, 0.10)) }
            }
            card = part([20, 45], shadow: 0) { m, l in
                m.tint = 1
                if l == 0 {
                    m.bx(-0.5, 0.5, -0.5, 0.5, 0, 0.018, .wood, HouseKit.white)
                } else {
                    m.face(-0.5, 0.5, -0.5, 0.5, 0.012, .wood, HouseKit.white)
                }
                m.tint = 0
                m.face(-0.44, 0.44, -0.45, 0.45, 0.0195, .flat, V3(0.72, 0.70, 0.63))
                if l == 0 {
                    var d = RNG(4)
                    m.face(-0.24, 0.24, 0.33, 0.375, 0.0205, .flat, V3(0.10, 0.03, 0.03))
                    for k in 0..<13 {
                        let y = 0.26 - Float(k) * 0.05
                        m.face(-0.36, -0.36 + d.r(0.30, 0.56), y, y + 0.014, 0.0205, .flat, V3(0.10, 0.10, 0.10))
                        m.face(0.28, 0.36, y, y + 0.014, 0.0205, .flat, V3(0.12, 0.12, 0.12))
                    }
                }
            }
            sheets = part([20, 60], shadow: 0) { m, l in
                m.tint = 0
                var d = RNG(9)
                for r in 0..<4 {
                    for c in 0..<3 {
                        let x = (Float(c) - 1) * 0.31, y = 0.18 + Float(r) * 0.36
                        m.face(x - 0.13, x + 0.13, y - 0.16, y + 0.16, 0.006, .flat, V3(0.74, 0.74, 0.72))
                        if l == 0 {
                            m.face(
                                x - 0.11, x + 0.11, y - 0.01, y + 0.13, 0.0075, .flat, V3(d.r(0.12, 0.5), d.r(0.14, 0.4), d.r(0.12, 0.4)))
                            for k in 0..<3 {
                                let q = y - 0.045 - Float(k) * 0.035
                                m.face(x - 0.11, x - 0.11 + d.r(0.1, 0.2), q, q + 0.012, 0.0075, .flat, V3(0.12, 0.12, 0.12))
                            }
                        }
                    }
                }
            }
            paper = part([30, 90], shadow: 0) { m, l in
                m.tint = 1
                var d = RNG(5)
                let n = l == 0 ? 3 : 1
                for i in 0..<n {
                    for j in 0..<n {
                        let s = 1 / Float(n), a = -0.5 + Float(i) * s, y = Float(j) * s, z = 0.006 + 0.002 * Float((i + j) % 2),
                            t = d.r(-0.012, 0.012)
                        m.quad(
                            V3(a - 0.012, y + t, z), V3(a + s, y - t, z), V3(a + s, y + s - t, z), V3(a - 0.012, y + s + t, z), .flat,
                            HouseKit.white * d.r(0.86, 1))
                    }
                }
            }
            roller = part([26, 80], shadow: 0) { m, l in
                m.tint = 1
                if l > 0 {
                    m.face(-0.5, 0.5, 0, 1, 0.02, .iron, HouseKit.white * 0.9)
                    return
                }
                for k in 0..<26 {
                    let a = Float(k) / 26, b = a + 1.0 / 26
                    m.quad(
                        V3(-0.5, a, 0.014), V3(0.5, a, 0.014), V3(0.5, b - 0.008, 0.032), V3(-0.5, b - 0.008, 0.032), .iron, HouseKit.white)
                    m.quad(
                        V3(-0.5, b - 0.008, 0.032), V3(0.5, b - 0.008, 0.032), V3(0.5, b, 0.014), V3(-0.5, b, 0.014), .iron,
                        HouseKit.white * 0.55)
                }
            }
            easel = part([24, 60]) { m, l in
                m.tint = 0
                for s in [Float(-1), 1] {
                    m.quad(
                        V3(-0.30 * s, 0, 0.24 * s), V3(0.30 * s, 0, 0.24 * s), V3(0.30 * s, 1.08, 0.02 * s), V3(-0.30 * s, 1.08, 0.02 * s),
                        .wood, V3(0.10, 0.05, 0.02))
                    m.quad(
                        V3(-0.26 * s, 0.17, 0.215 * s), V3(0.26 * s, 0.17, 0.215 * s), V3(0.26 * s, 1.02, 0.042 * s),
                        V3(-0.26 * s, 1.02, 0.042 * s), .flat, V3(0.018, 0.020, 0.019))
                    if l == 0 {
                        for k in 0..<6 {
                            let y = 0.90 - Float(k) * 0.115, z = (0.24 - 0.22 * y / 1.08 + 0.010) * s,
                                w: Float = [0.17, 0.12, 0.20, 0.15, 0.19, 0.10][k]
                            m.quad(
                                V3(-w * s, y, z), V3(w * s, y, z), V3(w * s, y + 0.035, z - 0.007 * s),
                                V3(-w * s, y + 0.035, z - 0.007 * s), .flat, V3(0.55, 0.55, 0.52))
                        }
                    }
                }
            }
            // awning over 1 m of front, hung under the name board; plain and striped. Ends are straight, the skirt is cut in waves
            for st in 0..<2 {
                awning[st] = part([46, 130], shadow: 130) { m, l in
                    let n = l == 0 ? 8 : 4, cream = V3(0.72, 0.68, 0.58), top: Float = 2.66, low: Float = 2.20, z1: Float = 1.15
                    for k in 0..<n {
                        let a = -0.5 + Float(k) / Float(n), b = a + 1 / Float(n), alt = st == 1 && k % 2 == 1
                        m.tint = alt ? 0 : 1
                        let c = alt ? cream : HouseKit.white
                        m.quad(
                            V3(a, low, z1), V3(b, low, z1), V3(b, top, 0.13), V3(a, top, 0.13), .canvas, c,
                            uv: (V2(a, 1.2), V2(b, 1.2), V2(b, 0), V2(a, 0)))
                        m.quad(
                            V3(b, low - 0.006, z1), V3(a, low - 0.006, z1), V3(a, top - 0.006, 0.13), V3(b, top - 0.006, 0.13), .canvas,
                            c * 0.7)
                        let q = (a + b) / 2
                        m.quad(V3(a, low - 0.16, z1 + 0.005), V3(q, low - 0.20, z1 + 0.005), V3(q, low, z1), V3(a, low, z1), .canvas, c)
                        m.quad(V3(q, low - 0.20, z1 + 0.005), V3(b, low - 0.16, z1 + 0.005), V3(b, low, z1), V3(q, low, z1), .canvas, c)
                        m.quad(
                            V3(b, low - 0.16, z1), V3(a, low - 0.16, z1), V3(a, low, z1 - 0.005), V3(b, low, z1 - 0.005), .canvas, c * 0.7)
                    }
                    m.tint = 0
                    m.bx(-0.5, 0.5, low - 0.015, low + 0.012, z1 - 0.03, z1, .iron, V3(0.3, 0.3, 0.3))
                    m.bx(-0.5, 0.5, top - 0.02, top + 0.07, 0.10, 0.20, .iron, V3(0.35, 0.35, 0.35))
                }
            }
        }

        // MARK: words
        /// Cut the letters independently, but number the models in trade order.
        private static func word(_ s: String, _ font: String) -> (Model, Float) {
            var wide: Float = 1
            let g = (0..<3).map { l -> Geo in
                let m = Mesh()
                m.tint = 1
                wide = m.word(s, font, l)
                return m.geo()!
            }
            return (Model(lods: g, dist: [16, 45, 110], shadow: 0), wide)
        }
        /// a word that has been made
        func known(_ s: String, _ font: String) -> (id: Int, wide: Float)? { words[font + "/" + s] }
    }
}

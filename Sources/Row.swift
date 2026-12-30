import Foundation
import simd

/// Boulevard Saint-Germain between the two junctions: every house drawn up by hand and built piece by piece.
final class Row {
    let c: City, kit: HouseKit
    var r = RNG(1865)
    init(_ c: City) {
        self.c = c
        kit = HouseKit(c.world)
    }
    private struct Hole { var x0, x1, y0, y1: Float }

    // MARK: the plan. Houses from left to right as seen from the pavement in front of them
    private static func up(_ n: Int, _ h: Float, _ ow: Float, _ oh: Float, _ sill: Float, _ head: Int, bal: Int = 1, sh: Int = 0)
        -> [Storey]
    { Array(repeating: Storey(h: h, ow: ow, oh: oh, sill: sill, head: head, balcony: bal, shutters: sh), count: n) }
    static let warm = V3(0.80, 0.75, 0.65), grey = V3(0.70, 0.69, 0.66), pale = V3(0.90, 0.87, 0.80), honey = V3(0.82, 0.72, 0.56),
        chalk = V3(0.88, 0.86, 0.82)
    static let north: [House] = [
        House(
            W: 14.8, gh: 4.3,
            floors: [
                Storey(h: 2.65, ow: 1.12, oh: 1.62, sill: 0.62, head: 1, band: 0.10),
                Storey(h: 3.65, ow: 1.18, oh: 2.62, sill: 0.12, head: 2, balcony: 2),
                Storey(h: 3.35, ow: 1.16, oh: 2.30, sill: 0.42, head: 1, balcony: 1),
                Storey(h: 3.10, ow: 1.14, oh: 2.05, sill: 0.45, head: 1, balcony: 1),
                Storey(h: 2.95, ow: 1.12, oh: 2.35, sill: 0.10, head: 0, balcony: 2)
            ], bays: 5, col: V3(0.68, 0.64, 0.56), grime: 0.72, cells: [.shop("cafe", 8.6), .door(1.55, 0), .shop("opticien", 3.5)],
            number: 184, rail: 1, cornice: 2, mans: 3.0, dormer: 0),
        House(
            W: 9.2, gh: 3.45,
            floors: up(1, 2.95, 1.06, 1.92, 0.42, 6, sh: 1) + up(1, 2.80, 1.06, 1.78, 0.48, 6, sh: 1)
                + up(1, 2.60, 1.02, 1.50, 0.62, 6, sh: 1) + up(1, 2.35, 0.98, 1.22, 0.62, 6, sh: 1), bays: 4, wall: .plaster,
            col: V3(0.90, 0.86, 0.76), trim: V3(0.92, 0.90, 0.84), grime: 0.62, off: -0.09,
            cells: [.shop("fleuriste", 4.7), .door(1.05, 1), .shop("cordonnier", 2.5)], number: 182, rail: 0, frame: V3(0.72, 0.70, 0.66),
            shut: V3(0.50, 0.53, 0.52), cornice: 0, side: 0.22, mans: 1.9, pitch: 1.9, dormer: 2, dormerEvery: 2,
            doorCol: V3(0.05, 0.035, 0.03)),
        House(
            W: 16.4, gh: 4.5,
            floors: [
                Storey(h: 3.75, ow: 1.20, oh: 2.72, sill: 0.10, head: 3, balcony: 4, band: 0.16),
                Storey(h: 3.50, ow: 1.18, oh: 2.45, sill: 0.42, head: 2, balcony: 1),
                Storey(h: 3.10, ow: 1.16, oh: 2.02, sill: 0.45, head: 1, balcony: 1),
                Storey(h: 2.75, ow: 1.12, oh: 2.18, sill: 0.10, head: 0, balcony: 2)
            ], bays: 6, col: V3(0.93, 0.88, 0.77), grime: 0.40, off: 0.05,
            cells: [.shop("fromagerie", 5.3), .gate(3.1), .shop("librairie", 6.3)], number: 180, rail: 4, cornice: 1, quoins: 1, mans: 3.3,
            slate: true, dormer: 1, doorCol: V3(0.03, 0.055, 0.085)),
        House(
            W: 8.6, gh: 4.0,
            floors: [
                Storey(h: 3.05, ow: 1.10, oh: 2.02, sill: 0.42, head: 5, balcony: 1, band: 0.12),
                Storey(h: 3.05, ow: 1.10, oh: 2.02, sill: 0.42, head: 5, balcony: 1),
                Storey(h: 2.95, ow: 1.10, oh: 1.95, sill: 0.42, head: 5, balcony: 1),
                Storey(h: 2.85, ow: 1.08, oh: 1.85, sill: 0.45, head: 5, balcony: 1),
                Storey(h: 2.60, ow: 1.06, oh: 1.52, sill: 0.55, head: 5, balcony: 1)
            ], bays: 3, wall: .brick, col: V3(0.98, 0.94, 0.88), trim: V3(0.86, 0.82, 0.73), grime: 0.40,
            cells: [.shop("boulangerie", 5.7), .door(1.35, 2)], number: 178, rail: 4, frame: V3(0.30, 0.33, 0.29), cornice: 0, quoins: 2,
            mans: 2.4, slate: true, dormer: 1),
        House(
            W: 15.5, gh: 4.4,
            floors: [
                Storey(h: 3.45, ow: 1.18, oh: 2.52, sill: 0.10, head: 4, balcony: 3, band: 0.14),
                Storey(h: 3.30, ow: 1.18, oh: 2.25, sill: 0.42, head: 4, balcony: 1),
                Storey(h: 3.20, ow: 1.16, oh: 2.15, sill: 0.42, head: 1, balcony: 1),
                Storey(h: 3.05, ow: 1.16, oh: 2.02, sill: 0.42, head: 1, balcony: 1),
                Storey(h: 2.95, ow: 1.12, oh: 2.35, sill: 0.08, head: 0, balcony: 2)
            ], bays: 5, col: V3(0.80, 0.80, 0.78), grime: 0.48, off: 0.03, cells: [.shop("mode", 6.4), .door(1.75, 3), .shop("cave", 5.3)],
            number: 176, rail: 3, frame: V3(0.68, 0.66, 0.60), cornice: 2, pilaster: false, oriel: true, side: 0.30, mans: 2.9, dormer: 0,
            doorCol: V3(0.16, 0.075, 0.03))
    ]
    static let northEast = House(
        W: 9.7, gh: 4.3,
        floors: [
            Storey(h: 2.75, ow: 1.12, oh: 1.72, sill: 0.58, head: 1, band: 0.10),
            Storey(h: 3.45, ow: 1.18, oh: 2.52, sill: 0.12, head: 2, balcony: 2),
            Storey(h: 3.20, ow: 1.16, oh: 2.15, sill: 0.42, head: 1, balcony: 1),
            Storey(h: 3.05, ow: 1.12, oh: 2.02, sill: 0.42, head: 1, balcony: 1),
            Storey(h: 2.95, ow: 1.10, oh: 2.30, sill: 0.08, head: 0, balcony: 2)
        ], bays: 3, col: V3(0.80, 0.74, 0.62), grime: 0.55, cells: [.shop("pharmacie", 7.4)], rail: 1, cornice: 2, side: 1.0, mans: 3.0,
        dormer: 1)
    static let south: [House] = [
        House(
            W: 10.8, gh: 3.7,
            floors: up(1, 3.05, 1.08, 2.02, 0.42, 1, sh: 1) + up(1, 2.95, 1.08, 1.95, 0.42, 1, sh: 1)
                + up(1, 2.80, 1.04, 1.75, 0.48, 6, sh: 1) + up(1, 2.60, 1.02, 1.50, 0.55, 6, sh: 1), bays: 4, wall: .plaster,
            col: V3(0.84, 0.74, 0.60), trim: V3(0.86, 0.82, 0.72), grime: 0.72, off: -0.05,
            cells: [.shop("ferme", 3.5), .door(1.25, 1), .shop("chocolatier", 4.7)], number: 181, rail: 0, shut: V3(0.32, 0.36, 0.35),
            cornice: 0, side: 0.25, mans: 1.8, pitch: 1.9, dormer: 2, doorCol: V3(0.09, 0.025, 0.02)),
        House(
            W: 7.6, gh: 3.6,
            floors: up(1, 3.0, 1.08, 2.0, 0.42, 6, sh: 1) + up(1, 2.85, 1.06, 1.80, 0.48, 6, sh: 1)
                + up(1, 2.65, 1.02, 1.55, 0.55, 6, sh: 1), bays: 3, wall: .plaster, col: V3(0.93, 0.91, 0.86), trim: V3(0.80, 0.78, 0.72),
            grime: 0.5, off: 0.04, cells: [.shop("bistrot", 5.6), .door(1.05, 1)], number: 183, rail: 4, frame: V3(0.68, 0.67, 0.64),
            shut: V3(0.62, 0.63, 0.60), cornice: 0, quoins: 1, side: 0.25, mans: 2.1, pitch: 1.8, dormer: 2, dormerEvery: 1),
        House(
            W: 17.4, gh: 4.5,
            floors: [
                Storey(h: 2.75, ow: 1.14, oh: 1.72, sill: 0.55, head: 0, band: 0.10),
                Storey(h: 3.70, ow: 1.22, oh: 2.68, sill: 0.12, head: 3, balcony: 2),
                Storey(h: 3.35, ow: 1.18, oh: 2.30, sill: 0.42, head: 2, balcony: 1),
                Storey(h: 3.15, ow: 1.16, oh: 2.10, sill: 0.42, head: 1, balcony: 1),
                Storey(h: 2.95, ow: 1.12, oh: 2.35, sill: 0.08, head: 0, balcony: 2)
            ], bays: 6, col: V3(0.66, 0.63, 0.57), grime: 0.80, cells: [.shop("vaisselle", 5.6), .gate(3.2), .shop("tailleur", 6.0)],
            number: 185, rail: 1, cornice: 2, pilaster: true, mans: 3.1, dormer: 0, doorCol: V3(0.045, 0.085, 0.06)),
        House(
            W: 9.0, gh: 4.0,
            floors: up(1, 3.25, 1.12, 2.22, 0.42, 5) + up(1, 3.10, 1.12, 2.05, 0.42, 5) + up(1, 2.95, 1.10, 1.92, 0.42, 5)
                + up(1, 2.65, 1.06, 1.60, 0.50, 5), bays: 3, wall: .plaster, col: V3(0.80, 0.70, 0.50), trim: V3(0.84, 0.80, 0.70),
            grime: 0.5, off: 0.06, cells: [.shop("primeur", 5.7), .door(1.35, 2)], number: 187, rail: 2, frame: V3(0.60, 0.58, 0.52),
            shut: V3(0.30, 0.38, 0.36), cornice: 1, quoins: 1, mans: 2.8, slate: true, dormer: 1, doorCol: V3(0.02, 0.045, 0.09)),
        House(
            W: 13.6, gh: 4.3,
            floors: [
                Storey(h: 3.60, ow: 1.18, oh: 2.58, sill: 0.12, head: 2, balcony: 3, band: 0.12),
                Storey(h: 3.40, ow: 1.18, oh: 2.35, sill: 0.42, head: 1, balcony: 1),
                Storey(h: 3.15, ow: 1.16, oh: 2.10, sill: 0.42, head: 1, balcony: 1),
                Storey(h: 3.0, ow: 1.12, oh: 2.35, sill: 0.08, head: 0, balcony: 2)
            ], bays: 5, col: honey, grime: 0.4, off: -0.03, cells: [.shop("antiquaire", 6.6), .door(1.7, 0), .shop("disquaire", 3.6)],
            number: 189, rail: 2, cornice: 1, quoins: 2, mans: 3.2, slate: true, dormer: 0, doorCol: V3(0.10, 0.045, 0.02))
    ]
    static let southWest = House(
        W: 6.1, gh: 4.3,
        floors: [
            Storey(h: 3.60, ow: 1.18, oh: 2.58, sill: 0.12, head: 2, balcony: 3, band: 0.12),
            Storey(h: 3.40, ow: 1.18, oh: 2.35, sill: 0.42, head: 1, balcony: 1),
            Storey(h: 3.15, ow: 1.16, oh: 2.10, sill: 0.42, head: 1, balcony: 1),
            Storey(h: 3.0, ow: 1.12, oh: 2.35, sill: 0.08, head: 0, balcony: 2)
        ], bays: 2, col: honey * 0.96, grime: 0.45, cells: [.shop("tabac", 4.7)], rail: 2, cornice: 1, side: 0.7, mans: 3.2, slate: true,
        dormer: 1)

    /// takes over one side of a block when it belongs to the street; false: the general builder keeps it
    func side(_ ch: Chunk, _ A: V2, _ B: V2, _ B2: V2, _ A2: V2) -> Bool {
        func at(_ p: V2, _ x: Float, _ y: Float) -> Bool { dist(p, V2(x, y)) < 1.5 }
        var row: [House] = []
        if at(A, -11.3, 129.3) && at(B, -74.6, 116.4) {
            row = Row.north
        } else if at(A, -51, 150) && at(B, 6.1, 161.6) {
            row = Row.south
        } else if at(A, -2.6, 125) && at(B, -11.3, 129.3) {
            row = [Row.northEast]
        } else if at(A, -55.9, 153.7) && at(B, -51, 150) {
            row = [Row.southWest]
        } else {
            return false
        }
        let total = row.reduce(0) { $0 + $1.W }, L = dist(A, B)
        var s: Float = 0
        for (i, var h) in row.enumerated() {
            let k = L / total, w = h.W * k, t0 = s / L, t1 = (s + w) / L
            h.W = w
            build(
                ch, h, mix2(B, A, t1), mix2(B, A, t0), mix2(B2, A2, t0), mix2(B2, A2, t1), left: i > 0 ? height(row[i - 1]) : 14,
                right: i < row.count - 1 ? height(row[i + 1]) : 14)
            s += w
        }
        return true
    }
    /// ends of the modelled street, where its houses are lower than the general ones round the corner: those must show their party wall
    static func meets(_ p: V2) -> Bool {
        [V2(6.1, 161.6), V2(-55.9, 153.7), V2(-74.6, 116.4), V2(-2.6, 125)].contains { dist($0, p) < 1.5 }
    }
    private func height(_ h: House) -> Float { h.floors.reduce(h.gh) { $0 + $1.h } + 0.35 }

    // MARK: one house
    private func build(_ ch: Chunk, _ H: House, _ A: V2, _ B: V2, _ B2: V2, _ A2: V2, left: Float, right: Float) {
        let W = dist(A, B), t = (B - A) / W, out = -perp(t), ex = V3(out.y, 0, -out.x), mid = (A + B) / 2 + out * H.off,
            y0: Float = c.g(mid) + 0.16, S = Shell(), K = c.kit!, hw = W / 2
        var ys: [Float] = [H.gh]
        for f in H.floors { ys.append(ys.last! + f.h) }
        let y2 = ys.last!
        let trim = H.trim ?? H.col * 1.05, bw = (W - 0.5) / Float(H.bays), g0 = H.grime
        func bx(_ k: Int) -> Float { -W / 2 + 0.25 + bw * (Float(k) + 0.5) }
        func put(_ m: Int, _ x: Float, _ y: Float, _ z: Float = 0, _ sc: V3 = V3(1, 1, 1), _ tint: V3 = V3(1, 1, 1), turn: Float = 0) {
            let q = out * cos(turn) + V2(ex.x, ex.z) * sin(turn), e = V3(q.y, 0, -q.x)
            S.parts[m, default: []].append(
                SInst.axes(
                    e * sc.x, V3(0, sc.y, 0), V3(q.x, 0, q.y) * sc.z, V3(mid.x, y0 + y, mid.y) + ex * x + V3(out.x, 0, out.y) * z,
                    tint: tint, seed: r.f()))
        }
        func P(_ x: Float, _ y: Float, _ z: Float) -> V3 { V3(mid.x, y0 + y, mid.y) + ex * x + V3(out.x, 0, out.y) * z }

        // openings and where the rain and the soot go
        var holes: [Hole] = []
        for (f, s) in H.floors.enumerated() {
            for k in 0..<H.bays {
                holes.append(Hole(x0: bx(k) - s.ow / 2, x1: bx(k) + s.ow / 2, y0: ys[f] + s.sill, y1: ys[f] + s.sill + s.oh))
            }
        }
        var x = -hw + H.side
        let
            used: Float = H.cells.reduce(Float(0)) { (a: Float, q: Cell) -> Float in
                switch q {
                case .shop(_, let w), .door(let w, _), .gate(let w), .vent(let w): return a + w
                }
            },
            gap: Float = H.cells.count > 1 ? (W - H.side * 2 - used) / Float(H.cells.count - 1) : 0
        var street: [(Cell, Float, Float)] = []
        if H.cells.count == 1 { x = -used / 2 }
        for q in H.cells {
            let w: Float
            switch q {
            case .shop(_, let v), .door(let v, _), .gate(let v), .vent(let v): w = v
            }
            street.append((q, x, x + w))
            x += w + gap
        }
        let slabs: [(Float, Float, Float)] = H.floors.enumerated().flatMap { f, s -> [(Float, Float, Float)] in
            s.balcony == 2
                ? [(-hw, hw, ys[f])]
                : (s.balcony == 3
                    ? (0..<H.bays).map { (bx($0) - 0.9, bx($0) + 0.9, ys[f]) }
                    : (s.balcony == 4 ? [(bx(H.bays / 2 - 1) - 0.95, bx(H.bays / 2) + 0.95, ys[f])] : []))
        }
        let seedG = r.f() * 40
        func dirt(_ x: Float, _ y: Float) -> Float {
            var d: Float = 0.10 + 0.10 * Goods.wob(x * 0.35 + seedG, y * 0.25)
            d += 0.55 * smooth(1.3, 0.0, y) + 0.45 * smooth(y2 - 1.0, y2, y)
            for h in holes where y < h.y0 && y > h.y0 - 1.7 && x > h.x0 - 0.35 && x < h.x1 + 0.35 {
                let e = max(0, 1 - min(abs(x - h.x0 + 0.10), abs(x - h.x1 - 0.10)) / 0.28)
                d += (0.25 + 0.55 * e) * (1 - (h.y0 - y) / 1.7)
            }
            for s in slabs where y < s.2 && y > s.2 - 1.5 && x > s.0 - 0.2 && x < s.1 + 0.2 { d += 0.42 * (1 - (s.2 - y) / 1.5) }
            for f in ys where y < f && y > f - 0.6 { d += 0.16 * (1 - (f - y) / 0.6) }
            d += 0.35 * smooth(0.35, 0.0, hw - abs(x))
            return clampf(d * g0 * 2.0, 0, 1)
        }

        var lods: [Geo] = []
        for l in 0..<3 {
            let m = Mesh()
            func col(_ k: Float = 1) -> V3 { H.col * k }
            /// wall surface between two heights, cut up so that dirt can follow it
            func skin(_ a: Float, _ b: Float, _ y0: Float, _ y1: Float, _ z: Float, _ mat: M, _ cc: V3) {
                if b - a < 0.01 || y1 - y0 < 0.01 { return }
                let hs = holes.filter { $0.x0 < b && $0.x1 > a && $0.y0 < y1 && $0.y1 > y0 }
                func cut(_ v: [Float], _ st: Float) -> [Float] {
                    let q = v.sorted()
                    var o: [Float] = [q[0]]
                    for i in 1..<q.count {
                        let d = q[i] - o.last!
                        if d < 0.004 { continue }
                        let n = max(1, Int((d / st).rounded(.up))), s = o.last!
                        for k in 1...n { o.append(s + d * Float(k) / Float(n)) }
                    }
                    return o
                }
                let st: Float = [0.30, 0.55, 2.5][l], xs = cut([a, b] + hs.flatMap { [clampf($0.x0, a, b), clampf($0.x1, a, b)] }, st),
                    yy = cut([y0, y1] + hs.flatMap { [clampf($0.y0, y0, y1), clampf($0.y1, y0, y1)] }, st)
                var id: [UInt32] = []
                for y in yy {
                    for x in xs {
                        m.dirt = dirt(x, y)
                        id.append(m.add(V3(x, y, z), V3(0, 0, 1), V2(x, -y), cc))
                    }
                }
                m.dirt = 0
                for j in 0..<(yy.count - 1) {
                    for i in 0..<(xs.count - 1) {
                        let u = (xs[i] + xs[i + 1]) / 2, v = (yy[j] + yy[j + 1]) / 2
                        if hs.contains(where: { u > $0.x0 && u < $0.x1 && v > $0.y0 && v < $0.y1 }) { continue }
                        let k = UInt32(xs.count), a = id[j * xs.count + i]
                        m.tri(a, a + 1, a + k + 1, mat)
                        m.tri(a, a + k + 1, a + k, mat)
                    }
                }
            }
            func block(_ x0: Float, _ x1: Float, _ y0: Float, _ y1: Float, _ z0: Float, _ z1: Float, _ mat: M = .plain, _ cc: V3) {
                m.dirt = clampf(dirt((x0 + x1) / 2, (y0 + y1) / 2) * 0.8 + 0.1 * g0, 0, 1)
                m.bx(x0, x1, y0, y1, z0, z1, mat, cc)
                m.dirt = 0
            }
            func strip(_ x0: Float, _ x1: Float, _ p: [V2], _ cc: V3, d: Float = 0.5) {
                m.dirt = d * g0
                if l < 2 {
                    m.mould(x0, x1, p, .plain, cc)
                } else {
                    let lo = p.map(\.y).min()!, hi = p.map(\.y).max()!, o = p.map(\.x).max()!
                    m.bx(x0, x1, lo, hi, 0, o, .plain, cc)
                }
                m.dirt = 0
            }

            // street level: stone between the shops, laid in courses with open joints; the walls of an opening stand 5 mm behind the ends of the blocks
            let g1 = H.gh - 0.28, pm: M = H.stone0 ?? (H.wall == .brick ? .ashlar : H.wall), pc = H.wall == .brick ? trim : H.col
            func pier(_ a: Float, _ b: Float, _ lo: Float, _ hi: Float) {
                if b - a < 0.02 || hi - lo < 0.02 { return }
                if l == 0 && pm == .ashlar && lo < 0.1 {
                    let n = Int((hi / 0.42).rounded())
                    skin(a, b, lo, hi, -0.018, .plain, pc * 0.70)
                    for i in 0..<n {
                        let u = hi * Float(i) / Float(n) + 0.011, v = hi * Float(i + 1) / Float(n) - 0.011
                        m.dirt = dirt((a + b) / 2, (u + v) / 2)
                        let cc = pc * self.r.r(0.94, 1.05)
                        m.bx(a, b, u, v, -0.05, 0.0, pm, cc)
                    }
                    m.dirt = 0
                } else {
                    skin(a, b, lo, hi, 0, pm, pc)
                }
            }
            var e = -hw
            let keep = r
            for (q, a, b) in street {
                pier(e, a, 0, g1)
                e = b
                switch q {
                case .shop(let n, _):
                    let top = Shops.top(n)
                    pier(a, b, top, g1)
                    m.ao = 0.6
                    let A = a - 0.005, B = b + 0.005
                    m.quad(V3(A, 0, 0), V3(A, 0, -0.3), V3(A, top, -0.3), V3(A, top, 0), pm, pc * 0.8)
                    m.quad(V3(B, 0, -0.3), V3(B, 0, 0), V3(B, top, 0), V3(B, top, -0.3), pm, pc * 0.8)
                    m.ao = 1
                case .door(_, let k): door(m, l, H, a, b, k, g1, pm, pc, trim, pier)
                case .gate: gate(m, l, H, a, b, g1, pm, pc, trim, pier)
                case .vent: break
                }
            }
            pier(e, hw, 0, g1)
            if l < 2 { r = keep }
            var u = -hw
            for (_, a, b) in street {
                if a - u > 0.05 { block(u, a, 0, 0.42, 0, 0.045, .plain, pc * 0.86) }
                u = b
            }
            block(u, hw, 0, 0.42, 0, 0.045, .plain, pc * 0.86)
            strip(
                -hw, hw,
                [
                    V2(0, g1), V2(0.05, g1 + 0.02), V2(0.07, g1 + 0.09), V2(0.15, g1 + 0.13), V2(0.17, g1 + 0.20), V2(0.05, g1 + 0.25),
                    V2(0, g1 + 0.28)
                ], trim)
            m.dirt = 0.4 * g0
            for s in [Float(-1), 1] {
                m.quad(
                    V3(s * hw, 0, s < 0 ? -0.3 : 0), V3(s * hw, 0, s < 0 ? 0 : -0.3), V3(s * hw, y2, s < 0 ? 0 : -0.3),
                    V3(s * hw, y2, s < 0 ? -0.3 : 0), H.wall, H.col * 0.85)
            }
            m.dirt = 0

            // a blind behind the windows keeps the sun out of the house; so the frames need no shadows of their own
            m.quad(V3(-hw, g1, -0.68), V3(hw, g1, -0.68), V3(hw, y2, -0.68), V3(-hw, y2, -0.68), .flat, V3(0.03, 0.03, 0.03))
            // the wall above
            for (f, s) in H.floors.enumerated() {
                let a = ys[f], b = ys[f + 1]
                skin(-hw, hw, a, b, 0, s.wall ?? H.wall, col())
                if s.band > 0 {
                    strip(
                        -hw, hw,
                        [
                            V2(0, b - 0.22), V2(0.04, b - 0.20), V2(0.05, b - 0.12), V2(s.band, b - 0.07), V2(s.band, b - 0.01),
                            V2(0, b + 0.03)
                        ], trim)
                } else if f < H.floors.count - 1 && H.wall != .plaster && l < 2 {
                    strip(-hw, hw, [V2(0, b - 0.10), V2(0.035, b - 0.08), V2(0.045, b - 0.01), V2(0, b + 0.01)], trim)
                }
                for k in 0..<H.bays {
                    let cx = bx(k), w = s.ow / 2, lo = a + s.sill, hi = lo + s.oh
                    let dz: Float = -0.27
                    m.ao = 0.74
                    m.dirt = 0.35 * g0
                    m.quad(V3(cx - w, lo, 0), V3(cx - w, lo, dz), V3(cx - w, hi, dz), V3(cx - w, hi, 0), s.wall ?? H.wall, trim)
                    m.quad(V3(cx + w, lo, dz), V3(cx + w, lo, 0), V3(cx + w, hi, 0), V3(cx + w, hi, dz), s.wall ?? H.wall, trim)
                    m.quad(V3(cx - w, hi, 0), V3(cx - w, hi, dz), V3(cx + w, hi, dz), V3(cx + w, hi, 0), .plain, trim * 0.85)
                    m.quad(V3(cx - w, lo, dz), V3(cx - w, lo, 0), V3(cx + w, lo, 0), V3(cx + w, lo, dz), .plain, trim)
                    m.ao = 1
                    m.dirt = 0
                    dress(m, l, s, cx, lo, hi, trim, H, block, strip)
                }
            }
            if H.quoins > 0 && l < 2 {
                let q = H.quoins
                for s in [Float(-1), 1] {
                    var y = H.gh + 0.02, i = 0
                    while y < y2 - 0.35 {
                        let h: Float = 0.40, w: Float = i % 2 == 0 ? 0.62 : 0.42
                        block(
                            s < 0 ? -hw : hw - w, s < 0 ? -hw + w : hw, y + 0.010, y + h - 0.010, 0, q == 2 ? 0.035 : 0.055, .plain,
                            trim * (i % 3 == 1 ? 0.95 : 1))
                        y += h
                        i += 1
                    }
                }
            }
            if H.quoins == 2 && H.wall == .brick && l < 2 {
                for f in 0..<H.floors.count {
                    for dy in [Float(1.0), 1.9] {
                        for (a, b) in between(-hw + 0.62, hw - 0.62, f, holes, ys, dy) {
                            block(a, b, ys[f] + dy, ys[f] + dy + 0.13, 0, 0.012, .plain, trim)
                        }
                    }
                }
            }
            if H.pilaster && l < 2 {
                for k in 0...H.bays {
                    let px = -hw + 0.25 + bw * Float(k), a = ys[1], b = ys[3]
                    let c0 = clampf(px, -hw + 0.24, hw - 0.24)
                    block(c0 - 0.20, c0 + 0.20, a + 0.05, b - 0.42, 0, 0.075, .ashlar, trim)
                    block(c0 - 0.24, c0 + 0.24, a + 0.05, a + 0.34, 0, 0.11, .plain, trim)
                    strip(
                        c0 - 0.25, c0 + 0.25,
                        [
                            V2(0.075, b - 0.44), V2(0.10, b - 0.42), V2(0.09, b - 0.34), V2(0.15, b - 0.26), V2(0.15, b - 0.20),
                            V2(0, b - 0.18)
                        ], trim)
                    if l == 0 {
                        for i in 0..<5 {
                            m.ao = 0.75
                            block(
                                c0 - 0.15 + Float(i) * 0.075 - 0.010, c0 - 0.15 + Float(i) * 0.075 + 0.010, a + 0.42, b - 0.50, 0.075,
                                0.088, .plain, trim)
                            m.ao = 1
                        }
                    }
                }
            }
            for (a, b, y) in slabs {
                let a1 = max(a, -hw + 0.01), b1 = min(b, hw - 0.01), d: Float = 0.74
                m.dirt = 0.55 * g0
                if l < 2 {
                    m.mould(
                        a1, b1,
                        [
                            V2(0, y - 0.24), V2(d - 0.18, y - 0.22), V2(d - 0.08, y - 0.17), V2(d - 0.06, y - 0.11), V2(d + 0.02, y - 0.08),
                            V2(d + 0.02, y - 0.01), V2(d - 0.02, y + 0.01), V2(0, y + 0.02)
                        ], .plain, trim)
                } else {
                    m.bx(a1, b1, y - 0.22, y + 0.02, 0, d, .plain, trim)
                }
                let kk: Float = y < H.gh + 0.01 ? 0.48 : 1
                func dn(_ v: Float) -> Float {
                    y - 0.22 - (v - 0.22) * kk
                } /* over the shops the brackets are short: a sign board stands below them */
                let n = max(2, Int(((b1 - a1) / 1.35).rounded()) + 1)
                for i in 0..<n {
                    let cx = mix(a1 + 0.16, b1 - 0.16, Float(i) / Float(n - 1))
                    if l < 2 {
                        m.mould(
                            cx - 0.10, cx + 0.10,
                            [
                                V2(0, dn(0.98)), V2(0.05, dn(0.96)), V2(0.10, dn(0.86)), V2(0.07, dn(0.74)), V2(0.12, dn(0.58)),
                                V2(0.26, dn(0.44)), V2(0.46, dn(0.36)), V2(0.54, dn(0.28)), V2(0.52, dn(0.22)), V2(0, dn(0.22))
                            ], .plain, trim)
                        if l == 0 {
                            m.mould(
                                cx - 0.055, cx + 0.055,
                                [
                                    V2(0.05, dn(0.90)), V2(0.125, dn(0.84)), V2(0.10, dn(0.70)), V2(0.16, dn(0.54)), V2(0.30, dn(0.40)),
                                    V2(0.40, dn(0.36))
                                ], .plain, trim * 0.94)
                        }
                    } else {
                        m.bx(cx - 0.1, cx + 0.1, y - 0.7, y - 0.22, 0, 0.3, .plain, trim)
                    }
                }
                m.dirt = 0
            }
            // under the eaves
            if H.cornice > 0 && l < 2 {
                let n = Int(W / (H.cornice == 2 ? 0.46 : 0.24))
                m.dirt = 0.6 * g0
                for i in 0..<n {
                    let cx = -hw + W * (Float(i) + 0.5) / Float(n)
                    if H.cornice == 2 {
                        m.mould(
                            cx - 0.07, cx + 0.07,
                            [
                                V2(0, y2 - 0.46), V2(0.08, y2 - 0.44), V2(0.12, y2 - 0.34), V2(0.24, y2 - 0.22), V2(0.36, y2 - 0.12),
                                V2(0.36, y2 + 0.05), V2(0, y2 + 0.05)
                            ], .plain, trim)
                    } else {
                        m.bx(cx - 0.055, cx + 0.055, y2 - 0.12, y2 + 0.02, 0, 0.18, .plain, trim)
                    }
                }
                m.dirt = 0
                strip(-hw, hw, [V2(0, y2 - 0.62), V2(0.04, y2 - 0.60), V2(0.05, y2 - 0.50), V2(0, y2 - 0.47)], trim)
            }
            if l == 0 { small(m, H, street, W, ys, trim) }
            if let q = m.geo() { lods.append(q) }
        }
        let hid = c.world.add(Model(lods: lods, dist: [30, 75, 164], shadow: 170))
        put(hid, 0, 0)

        // windows, each in its own state
        for (f, s) in H.floors.enumerated() {
            let N = HouseKit.sizes[s.kind], sc = V3(s.ow / N.x, s.oh / N.y, 1), deck = s.balcony == 2 || s.balcony == 3 || (s.balcony == 4)
            for k in 0..<H.bays {
                let cx = bx(k), y = ys[f] + s.sill, d = r.f(), v = d < 0.66 ? 0 : (d < 0.80 ? 1 : (d < 0.87 ? 2 : 3)),
                    onDeck = deck && (s.balcony != 4 || abs(k * 2 + 1 - H.bays) <= 1)
                var shutIt = false
                if s.shutters > 0 {
                    let q = r.f()
                    shutIt = q > 0.90
                    put(
                        q < 0.76 ? kit.shutOpen[s.kind] : (q < 0.90 ? kit.shutHalf[s.kind] : kit.shutClosed[s.kind]), cx, y, 0.02, sc,
                        H.shut * r.r(0.88, 1.06))
                }
                put(kit.win[s.kind][shutIt ? 0 : v], cx, y, 0, sc, H.frame * r.r(0.9, 1.06))
                if !onDeck && s.sill > 0.2 {
                    put(kit.guardRail[H.rail], cx, y, 0, V3(s.ow / 1.12, s.sill > 0.5 ? 0.62 : 0.95, 1))
                } else if !onDeck {
                    put(kit.guardRail[H.rail], cx, y, 0, V3(s.ow / 1.12, 1.45, 1))
                }
                if r.chance(onDeck ? 0.22 : 0.20) {
                    put(
                        kit.box[r.i(3)], cx + r.r(-0.06, 0.06), onDeck ? ys[f] + 0.02 : y + (s.sill > 0.5 ? 0.02 : 0.06),
                        onDeck ? r.r(0.30, 0.44) : 0.0)
                }
                if s.balcony == 3 {
                    put(kit.balcony[H.rail], cx, ys[f] + 0.0, 0.70, V3(1.74 / 1.10, 1, 1))
                    rails(cx - 0.87, cx + 0.87, ys[f])
                }
            }
            func rails(_ a: Float, _ b: Float, _ y: Float) {
                put(kit.ends[H.rail], a, y, 0.36, V3(1.10, 1, 1), turn: -.pi / 2)
                put(kit.ends[H.rail], b, y, 0.36, V3(1.10, 1, 1), turn: .pi / 2)
            }
            if s.balcony == 2 || s.balcony == 4 {
                let a = s.balcony == 2 ? -hw + 0.04 : bx(H.bays / 2 - 1) - 0.92, b = s.balcony == 2 ? hw - 0.04 : bx(H.bays / 2) + 0.92,
                    n = max(1, Int(((b - a) / 1.10).rounded())), w = (b - a) / Float(n)
                for i in 0..<n { put(kit.balcony[H.rail], a + w * (Float(i) + 0.5), ys[f], 0.70, V3(w / 1.10, 1, 1)) }
                rails(a, b, ys[f])
                if s.balcony == 2 && r.chance(0.8) { for _ in 0..<2 { put(kit.box[r.i(3)], r.r(a + 0.6, b - 0.6), ys[f] + 0.02, 0.46) } }
            }
        }
        // rain pipe down to the pavement
        let px = H.pipeAt < 0 ? -hw + 0.11 : H.pipeAt
        put(kit.foot, px, 0)
        put(kit.pipe, px, 1.86, 0, V3(1, (H.gh - 1.86) / 3.15, 1))
        for (f, s) in H.floors.enumerated() { put(kit.pipe, px, ys[f], 0, V3(1, s.h / 3.15, 1)) }

        roof(ch, S, H, W, A + out * H.off, B + out * H.off, B2, A2, t, out, y0, y2, bw, left: left, right: right, trim, put)
        // from far away: drawn walls
        let far = S.far, k = City.farTone[0], a = A + out * H.off, b = B + out * H.off
        var cursor = -hw
        func backing(_ end: Float) {
            guard end > cursor else { return }
            let t = V2(ex.x, ex.z), base = mid - out * 0.05
            far.wall(
                base + t * end, base + t * cursor, y0, y0, y0 + H.gh, y0 + H.gh,
                out: out, H.wall == .brick ? .ashlar : H.wall, H.col * k)
        }
        for (q, x0, x1) in street {
            let p = mid + V2(ex.x, ex.z) * x1, q2 = mid + V2(ex.x, ex.z) * x0
            if case .shop(let n, _) = q {
                let real = Shops.plans[n]!.seedNo != 0
                if real {
                    backing(x0)
                    cursor = x1
                    S.shops.append(n)
                    if S.painted == nil { S.painted = Mesh() }
                }
                (real ? S.painted! : far).wall(
                    p, q2, y0, y0, y0 + H.gh, y0 + H.gh, out: out, .shop, Shops.paint(n), u0: 0, u1: 0.5, v0: 1, v1: 0)
            } else {
                far.wall(p, q2, y0, y0, y0 + H.gh, y0 + H.gh, out: out, .shop, H.col * k, u0: 0.5, u1: 1, v0: 1, v1: 0)
            }
        }
        backing(hw)
        far.wall(
            a, b, y0 + H.gh, y0 + H.gh, y0 + y2, y0 + y2, out: out, .facadeH, (H.wall == .brick ? V3(0.72, 0.52, 0.40) : H.col) * k, u0: 0,
            u1: Float(H.bays) / 4, v0: Float(H.floors.count) / 4, v1: 0)
        for (x0, x1, y) in slabs {
            let p = mid + V2(ex.x, ex.z) * x1 + out * 0.72, q = mid + V2(ex.x, ex.z) * x0 + out * 0.72
            far.wall(p, q, y0 + y, y0 + y, y0 + y + 0.9, y0 + y + 0.9, out: out, .iron, V3(0.10, 0.10, 0.10))
        }
        // the shops themselves
        for (q, x0, x1) in street {
            if case .shop(let n, _) = q {
                let cx = (x0 + x1) / 2, w = x1 - x0
                Shops.open(n, w, c, P(cx, 0, 0), ex, out)
            }
        }
        c.close(S, ch, [A, B], y0, y0 + y2 + H.mans, solid: y0 + y2 + 0.35)
    }
    private func between(_ a: Float, _ b: Float, _ f: Int, _ holes: [Hole], _ ys: [Float], _ dy: Float) -> [(Float, Float)] {
        let y = ys[f] + dy
        var o: [(Float, Float)] = [], x = a
        for h in holes.filter({ $0.y0 < y + 0.13 && $0.y1 > y }).sorted(by: { $0.x0 < $1.x0 }) {
            if h.x0 - 0.2 > x { o.append((x, h.x0 - 0.2)) }
            x = h.x1 + 0.2
        }
        if b > x { o.append((x, b)) }
        return o
    }

    /// what frames a window: jambs, lintel, cornice or pediment, sill
    private func dress(
        _ m: Mesh, _ l: Int, _ s: Storey, _ cx: Float, _ lo: Float, _ hi: Float, _ c: V3, _ H: House,
        _ block: (Float, Float, Float, Float, Float, Float, M, V3) -> Void, _ strip: (Float, Float, [V2], V3, Float) -> Void
    ) {
        let w = s.ow / 2, b: Float = s.head == 0 ? 0.13 : 0.18, z: Float = s.head == 6 ? 0.022 : 0.05
        if s.head == 5 {  // flat arch of wedge stones or bricks with a keystone, jambs toothed into the wall
            let n = 9, hh: Float = 0.30
            if l < 2 {
                for i in 0..<n {
                    let u0 = -1 + 2 * Float(i) / Float(n), u1 = -1 + 2 * Float(i + 1) / Float(n), key = i == n / 2,
                        top = hi + hh + (key ? 0.07 : 0), z1: Float = key ? 0.09 : 0.03, e: Float = 0.006
                    let a = V2(cx + u0 * w + e, hi), d = V2(cx + u1 * w - e, hi), g = V2(cx + u1 * (w + 0.16) - e, top),
                        f = V2(cx + u0 * (w + 0.16) + e, top), cc = c * (i % 2 == 0 ? 1 : 0.95)
                    m.dirt = 0.4 * H.grime
                    m.quad(V3(a.x, a.y, z1), V3(d.x, d.y, z1), V3(g.x, g.y, z1), V3(f.x, f.y, z1), .plain, cc, n: V3(0, 0, 1))
                    m.quad(V3(a.x, a.y, 0), V3(a.x, a.y, z1), V3(f.x, f.y, z1), V3(f.x, f.y, 0), .plain, cc)
                    m.quad(V3(d.x, d.y, z1), V3(d.x, d.y, 0), V3(g.x, g.y, 0), V3(g.x, g.y, z1), .plain, cc)
                    m.quad(V3(a.x, a.y, 0), V3(d.x, d.y, 0), V3(d.x, d.y, z1), V3(a.x, a.y, z1), .plain, cc * 0.8)
                }
                m.dirt = 0
                var y = lo, i = 0
                while y < hi - 0.05 {
                    let h = min(0.27, hi - y), t: Float = i % 2 == 0 ? 0.24 : 0.13
                    for sd in [Float(-1), 1] {
                        let p = cx + sd * w, q = cx + sd * (w + t)
                        block(min(p, q), max(p, q), y + 0.005, y + h - 0.005, 0, 0.028, .plain, c)
                    }
                    y += h
                    i += 1
                }
            } else {
                block(cx - w - 0.18, cx + w + 0.18, hi, hi + 0.3, 0, 0.04, .plain, c)
            }
        } else {
            for sd in [Float(-1), 1] {
                let p = cx + sd * w, q = cx + sd * (w + b)
                block(min(p, q), max(p, q), lo, hi + 0.01, 0, z, s.head == 6 ? .plaster : .plain, c)
                if l == 0 && s.head != 6 {
                    let u = cx + sd * (w + b - 0.035), v = cx + sd * (w + b)
                    block(min(u, v), max(u, v), lo, hi + b, z, z + 0.028, .plain, c)
                    let g = cx + sd * (w + 0.028)
                    block(min(p, g), max(p, g), lo, hi, z, z + 0.014, .plain, c)
                }
            }
            block(cx - w - b, cx + w + b, hi, hi + b, 0, z, s.head == 6 ? .plaster : .plain, c)
            if l == 0 && s.head != 6 { block(cx - w - b, cx + w + b, hi + b - 0.035, hi + b, z, z + 0.028, .plain, c) }
        }
        if s.head == 1 && l < 2 {
            m.dirt = 0.4 * H.grime
            m.mould(
                cx - 0.12, cx + 0.12,
                [V2(0.05, hi - 0.03), V2(0.09, hi), V2(0.13, hi + 0.13), V2(0.11, hi + b + 0.05), V2(0, hi + b + 0.06)], .plain, c)
            m.dirt = 0
        }
        if s.head >= 2 && s.head <= 4 {
            let y = hi + b, e = w + b + 0.16
            for sd in [Float(-1), 1] where l < 2 {
                let p = cx + sd * (w + b + 0.05)
                m.dirt = 0.4 * H.grime
                m.mould(
                    p - 0.075, p + 0.075,
                    [
                        V2(0, y - 0.42), V2(0.05, y - 0.40), V2(0.07, y - 0.30), V2(0.06, y - 0.16), V2(0.13, y - 0.02), V2(0.17, y + 0.08),
                        V2(0, y + 0.08)
                    ], .plain, c)
                m.dirt = 0
            }
            strip(
                cx - e, cx + e,
                [V2(0, y + 0.06), V2(0.07, y + 0.08), V2(0.09, y + 0.13), V2(0.19, y + 0.16), V2(0.21, y + 0.23), V2(0, y + 0.27)], c, 0.6)
            let yb = y + 0.26
            if s.head == 3 {
                let h: Float = 0.36
                m.dirt = 0.4 * H.grime
                m.triangle(V3(cx - e + 0.05, yb, 0.05), V3(cx + e - 0.05, yb, 0.05), V3(cx, yb + h, 0.05), .plain, c * 0.95)
                if l < 2 {
                    for sd in [Float(-1), 1] {
                        let a = V3(cx + sd * e, yb - 0.02, 0), t = V3(cx, yb + h, 0), n = simd_normalize(V3(sd * h, e, 0)) * 0.10
                        let q = [a, t, t + n * 1.1, a + n]
                        for (p, r) in [(Float(0.0), Float(0.15)), (0.5, 0.20)] {
                            let i0 = q[0] + (q[3] - q[0]) * p, i1 = q[1] + (q[2] - q[1]) * p, zz = V3(0, 0, r)
                            let lo2 = [i0, i1, q[2], q[3]]
                            m.quad(lo2[0] + zz, lo2[1] + zz, lo2[2] + zz, lo2[3] + zz, .plain, c, n: V3(0, 0, 1))
                            m.quad(lo2[3], lo2[2], lo2[2] + zz, lo2[3] + zz, .plain, c * 0.95, n: simd_normalize(n))
                            m.quad(lo2[0], lo2[1], lo2[1] + zz, lo2[0] + zz, .plain, c * 0.8, n: -simd_normalize(n))
                        }
                    }
                }
                m.dirt = 0
            }
            if s.head == 4 {
                let n = l == 0 ? 14 : 7, h: Float = 0.30, R = (e * e + h * h) / (2 * h), th = asin(min(e / R, 1))
                m.dirt = 0.4 * H.grime
                let o = V2(cx, yb + h - R)
                m.band(o, R - 0.12, R, .pi / 2 - th, .pi / 2 + th, 0.19, n, .plain, c, depth: 0.19)
                m.band(o, R * 0.5, R - 0.12, .pi / 2 - th * 0.96, .pi / 2 + th * 0.96, 0.04, 1, .plain, c * 0.95)
                if l == 0 { m.stamp(Row.shell, V3(cx, yb + 0.12, 0.05), simd_quatf(angle: 0, axis: V3(0, 1, 0)), V3(1, 1, 1), c) }
                m.dirt = 0
            }
        }
        if s.sill > 0.2 {
            m.dirt = 0.65 * H.grime
            let e = w + (s.head == 6 ? 0.10 : b + 0.03)
            if l < 2 {
                m.mould(
                    cx - e, cx + e,
                    [
                        V2(0, lo - 0.15), V2(0.05, lo - 0.13), V2(0.06, lo - 0.08), V2(0.12, lo - 0.06), V2(0.13, lo - 0.01),
                        V2(0, lo + 0.005)
                    ], .plain, c)
                if l == 0 && s.head != 6 && s.head != 5 {
                    for sd in [Float(-1), 1] {
                        let p = cx + sd * (e - 0.10)
                        m.mould(
                            p - 0.06, p + 0.06, [V2(0, lo - 0.36), V2(0.04, lo - 0.34), V2(0.05, lo - 0.24), V2(0.09, lo - 0.15)], .plain, c
                        )
                    }
                }
            } else {
                m.bx(cx - e, cx + e, lo - 0.13, lo, 0, 0.11, .plain, c)
            }
            m.dirt = 0
        }
    }
    /// carved shell with leaves for the arched pediments
    private static let shell: Mesh = {
        let m = Mesh()
        m.tint = 1
        for i in 0..<9 {
            let a = Float.pi * (0.08 + 0.84 * Float(i) / 8), d = V3(cos(a), sin(a), 0)
            m.bar([V3(0, -0.05, 0.02), d * 0.07 + V3(0, -0.05, 0.05), d * 0.15 + V3(0, -0.05, 0.03)], .plain, V3(1, 1, 1), e: 2, seg: 6) {
                V2(0.008 + 0.014 * $0, 0.012)
            }
        }
        for s in [Float(-1), 1] {
            m.bar(
                Craft.curve(
                    [V3(s * 0.10, -0.06, 0.02), V3(s * 0.24, -0.01, 0.05), V3(s * 0.38, -0.05, 0.03), V3(s * 0.46, -0.08, 0.01)], 9),
                .plain, V3(1, 1, 1), e: 2, seg: 6
            ) { V2(0.030 * (1 - $0 * 0.7), 0.016) }
        }
        return m
    }()

    // MARK: doors
    private typealias Pier = (Float, Float, Float, Float) -> Void
    /// front door of a house: 0 Haussmann double leaf with ironwork, 1 narrow old door, 2 painted door with a fanlight, 3 carved oak with whiplash iron
    private func door(
        _ m: Mesh, _ l: Int, _ H: House, _ a: Float, _ b: Float, _ k: Int, _ g1: Float, _ pm: M, _ pc: V3, _ tr: V3, _ pier: Pier
    ) {
        let w = b - a, cx = (a + b) / 2, H0: Float = [3.25, 2.55, 3.05, 3.35][k], fan: Float = [0.62, 0, 0.60, 0.70][k], z: Float = -0.24,
            c = H.doorCol, oh = H0 - fan
        pier(a, b, H0, g1)
        m.ao = 0.7
        m.dirt = 0.3
        m.quad(V3(a - 0.005, 0, 0), V3(a - 0.005, 0, z), V3(a - 0.005, H0, z), V3(a - 0.005, H0, 0), pm, pc)
        m.quad(V3(b + 0.005, 0, z), V3(b + 0.005, 0, 0), V3(b + 0.005, H0, 0), V3(b + 0.005, H0, z), pm, pc)
        m.quad(V3(a, H0, 0), V3(a, H0, z), V3(b, H0, z), V3(b, H0, 0), .plain, pc * 0.8)
        m.ao = 1
        m.bx(a, b, 0, 0.10, z, 0.09, .plain, pc * 0.8)
        m.dirt = 0
        for s in [Float(-1), 1] {
            let p = s < 0 ? a : b, q = p + s * 0.17
            m.dirt = 0.3
            m.bx(min(p, q), max(p, q), 0, H0 + 0.01, 0, 0.055, .plain, tr)
            if l == 0 { m.bx(min(p, q) - 0.02, max(p, q) + 0.02, 0, 0.36, 0, 0.085, .plain, tr * 0.92) }
        }
        m.bx(a - 0.17, b + 0.17, H0, H0 + 0.20, 0, 0.055, .plain, tr)
        if l < 2 && k != 1 {
            m.mould(
                a - 0.26, b + 0.26,
                [
                    V2(0.04, H0 + 0.20), V2(0.08, H0 + 0.22), V2(0.11, H0 + 0.28), V2(0.22, H0 + 0.31), V2(0.23, H0 + 0.37),
                    V2(0, H0 + 0.40)
                ], .plain, tr)
            for s in [Float(-1), 1] {
                let p = cx + s * (w / 2 + 0.085)
                m.mould(
                    p - 0.08, p + 0.08,
                    [V2(0, H0 - 0.22), V2(0.09, H0 - 0.16), V2(0.08, H0 + 0.02), V2(0.19, H0 + 0.24), V2(0, H0 + 0.24)], .plain, tr)
            }
        }
        m.dirt = 0
        let two = w > 1.2, leaves: [(Float, Float)] = two ? [(a + 0.05, cx), (cx, b - 0.05)] : [(a + 0.05, b - 0.05)]
        m.bx(a, a + 0.05, 0.10, H0, z - 0.06, z + 0.03, .wood, c)
        m.bx(b - 0.05, b, 0.10, H0, z - 0.06, z + 0.03, .wood, c)
        if fan > 0 {
            m.bx(a, b, oh, oh + 0.09, z - 0.05, z + 0.06, .wood, c)
            m.bx(a, b, H0 - 0.045, H0 + 0.01, z - 0.05, z + 0.03, .wood, c)
            m.quad(
                V3(a + 0.05, oh + 0.09, z - 0.02), V3(b - 0.05, oh + 0.09, z - 0.02), V3(b - 0.05, H0, z - 0.02),
                V3(a + 0.05, H0, z - 0.02), .glassWin, V3(0.045, 0.048, 0.05))
        }
        for (n, q) in leaves.enumerated() {
            m.bx(q.0 + 0.003, q.1 - 0.003, 0.11, oh, z - 0.05, z, .wood, c)
            if l > 1 { continue }
            let u = q.0 + 0.09, v = q.1 - 0.09, lw = v - u
            func raised(_ y0: Float, _ y1: Float) {
                m.nest(
                    u, v, y0, y1, z,
                    l == 0
                        ? [
                            V2(0, 0), V2(0.004, 0.022), V2(0.016, 0.026), V2(0.030, 0.010), V2(0.036, 0.001), V2(0.062, 0.001),
                            V2(0.066, 0.006), V2(0.104, 0.020)
                        ] : [V2(0, 0), V2(0.005, 0.024), V2(0.034, 0.002), V2(0.062, 0.002), V2(0.104, 0.020)], .wood, c * 1.05)
            }
            if k == 1 {
                raised(0.24, 0.95)
                raised(1.05, 1.55)
                raised(1.65, oh - 0.12)
            } else {
                raised(0.24, 0.62)
                raised(0.72, 1.18)
                let g0: Float = 1.30, g1 = oh - 0.14
                m.quad(
                    V3(u, g0, z + 0.002), V3(v, g0, z + 0.002), V3(v, g1, z + 0.002), V3(u, g1, z + 0.002), .glassWin,
                    V3(0.05, 0.052, 0.055))
                for (p, q, r, s) in [
                    (u - 0.03, v + 0.03, g0 - 0.03, g0), (u - 0.03, v + 0.03, g1, g1 + 0.03), (u - 0.03, u, g0, g1), (v, v + 0.03, g0, g1)
                ] { m.bx(p, q, r, s, z, z + 0.026, .wood, c * 1.06) }
                let t = Mesh()
                HouseKit.ironwork(t, l, k == 3 ? 3 : (k == 0 ? 1 : 0), lw, g1 - g0, 0, y0: 0.02, fine: 2)
                m.append(t, simd_float4x4(translationQuat: V3((u + v) / 2, g0, z + 0.03), simd_quatf(angle: 0, axis: V3(0, 1, 0))))
            }
            if n == leaves.count - 1 {
                let hx = q.0 + 0.045
                m.lathe(V3(hx, 1.10, z), [V2(0.001, 0), V2(0.001, 0)], 3, .gold, Fit.brass)
                let knob = Mesh()
                knob.lathe(
                    .zero, [V2(0.020, 0), V2(0.012, 0.025), V2(0.030, 0.045), V2(0.034, 0.065), V2(0.020, 0.082), V2(0.001, 0.086)],
                    l == 0 ? 12 : 6, .gold, Fit.brass)
                m.append(knob, simd_float4x4(translationQuat: V3(hx, 1.08, z), simd_quatf(angle: .pi / 2, axis: V3(1, 0, 0))))
                m.bx(hx - 0.02, hx + 0.02, 0.92, 1.0, z, z + 0.006, .gold, Fit.brass * 0.8)
            }
            if n == 0 && l == 0 {
                m.bx(q.1 - 0.46, q.1 - 0.20, 0.655, 0.695, z + 0.0, z + 0.014, .gold, Fit.brass)
                m.bx(q.0 + 0.05, q.1 - 0.05, 0.12, 0.21, z, z + 0.004, .gold, Fit.brass * 0.7)
            }
        }
        // both sit on the stone frame, clear of the shop fronts
        if l < 2 {
            plate(m, cx, H0 + 0.10, H.number, z: 0.055)
            m.bx(a - 0.15, a - 0.02, 1.22, 1.46, 0.055, 0.075, .chrome, V3(0.62, 0.60, 0.56))
            if l == 0 {
                for i in 0..<12 {
                    let x = a - 0.125 + Float(i % 3) * 0.032, y = 1.36 - Float(i / 3) * 0.030
                    m.bx(x, x + 0.020, y, y + 0.018, 0.075, 0.080, .iron, V3(0.10, 0.10, 0.10))
                }
                m.bx(a - 0.11, a - 0.06, 1.40, 1.45, 0.075, 0.079, .lens, V3(0.02, 0.02, 0.02))
            }
        }
    }
    /// enamel house number
    private func plate(_ m: Mesh, _ x: Float, _ y: Float, _ n: Int, z: Float = 0) {
        m.bx(x - 0.135, x + 0.135, y - 0.09, y + 0.09, z, z + 0.012, .lens, V3(0.55, 0.60, 0.50))
        m.bx(x - 0.125, x + 0.125, y - 0.08, y + 0.08, z + 0.012, z + 0.016, .lens, V3(0.010, 0.035, 0.16))
        m.text("\(n)", "GillSans-SemiBold", V3(x, y, z + 0.0165), cap: 0.095, maxW: 0.21, .felt, V3(0.88, 0.88, 0.86), l: 1)
    }
    /// carriage gate under a flat arch: two big leaves, a small door cut into the right one, iron guards at the foot
    private func gate(_ m: Mesh, _ l: Int, _ H: House, _ a: Float, _ b: Float, _ g1: Float, _ pm: M, _ pc: V3, _ tr: V3, _ pier: Pier) {
        let cx = (a + b) / 2, w = b - a, R = w / 2, spring: Float = 3.05, rise: Float = 0.62, top = min(spring + rise + 0.30, g1),
            z: Float = -0.34, c = H.doorCol, n = [18, 8, 5][l]
        pier(a, b, top, g1)
        func arc(_ u: Float) -> V2 {
            let t = Float.pi * u
            return V2(cx - cos(t) * R, spring + sin(t) * rise)
        }
        for i in 0..<n {
            let p = arc(Float(i) / Float(n)), q = arc(Float(i + 1) / Float(n))
            m.dirt = 0.35 * H.grime
            m.quad(V3(p.x, p.y, 0), V3(q.x, q.y, 0), V3(q.x, top, 0), V3(p.x, top, 0), pm, pc, n: V3(0, 0, 1))
            m.ao = 0.68
            m.quad(
                V3(p.x, p.y, 0), V3(p.x, p.y, z), V3(q.x, q.y, z), V3(q.x, q.y, 0), .plain, pc * 0.9,
                n: simd_normalize(V3(cx - (p.x + q.x) / 2, -0.8, 0)))
            m.ao = 1
            if l < 2 {
                let d0 = simd_normalize(V2((p.x - cx) * rise / R, (p.y - spring) * R / rise + 0.001)),
                    d1 = simd_normalize(V2((q.x - cx) * rise / R, (q.y - spring) * R / rise + 0.001))
                let p2 = p + d0 * 0.20, q2 = q + d1 * 0.20
                m.quad(V3(p.x, p.y, 0.05), V3(q.x, q.y, 0.05), V3(q2.x, q2.y, 0.05), V3(p2.x, p2.y, 0.05), .plain, tr, n: V3(0, 0, 1))
                m.quad(
                    V3(p2.x, p2.y, 0.05), V3(q2.x, q2.y, 0.05), V3(q2.x, q2.y, 0), V3(p2.x, p2.y, 0), .plain, tr,
                    n: V3((d0.x + d1.x) / 2, (d0.y + d1.y) / 2, 0))
                m.quad(
                    V3(p.x, p.y, 0), V3(q.x, q.y, 0), V3(q.x, q.y, 0.05), V3(p.x, p.y, 0.05), .plain, tr * 0.85,
                    n: V3(-(d0.x + d1.x) / 2, -(d0.y + d1.y) / 2, 0))
            }
            // fanlight: a wooden rim, and a sun of iron bars before the glass
            m.quad(
                V3(p.x, spring - 0.02, z - 0.03), V3(q.x, spring - 0.02, z - 0.03), V3(q.x, q.y, z - 0.03), V3(p.x, p.y, z - 0.03),
                .glassWin, V3(0.040, 0.043, 0.046), n: V3(0, 0, 1))
            if l < 2 {
                func sh(_ v: V2, _ k: Float) -> V2 { V2(cx + (v.x - cx) * k, spring + (v.y - spring) * k) }
                let k: Float = 0.90, p2 = sh(p, k), q2 = sh(q, k)
                m.quad(
                    V3(p2.x, p2.y, z + 0.03), V3(q2.x, q2.y, z + 0.03), V3(q.x, q.y, z + 0.03), V3(p.x, p.y, z + 0.03), .wood, c * 1.05,
                    uv: (V2(p.x, 0.1), V2(q.x, 0.1), V2(q.x, 0), V2(p.x, 0)), n: V3(0, 0, 1))
                m.quad(
                    V3(p2.x, p2.y, z - 0.03), V3(q2.x, q2.y, z - 0.03), V3(q2.x, q2.y, z + 0.03), V3(p2.x, p2.y, z + 0.03), .wood, c * 0.7)
                for k in [Float(0.34), 0.62] {
                    let e = sh(p, k), f = sh(q, k)
                    m.beam(V3(e.x, e.y, z), V3(f.x, f.y, z), 0.018, .iron, Fit.iron)
                }
                if i > 0 && (l == 1 || i % 2 == 0) {
                    let e = sh(p, 0.34), f = sh(p, 0.91)
                    m.beam(V3(e.x, e.y, z), V3(f.x, f.y, z), 0.016, .iron, Fit.iron)
                }
            }
        }
        m.ao = 0.7
        m.quad(V3(a - 0.005, 0, 0), V3(a - 0.005, 0, z), V3(a - 0.005, spring, z), V3(a - 0.005, spring, 0), pm, pc)
        m.quad(V3(b + 0.005, 0, z), V3(b + 0.005, 0, 0), V3(b + 0.005, spring, 0), V3(b + 0.005, spring, z), pm, pc)
        m.ao = 1
        for s in [Float(-1), 1] {
            let p = s < 0 ? a : b, q = p + s * 0.20
            m.bx(min(p, q), max(p, q), 0, spring, 0, 0.05, .plain, tr)
            m.bx(min(p, q) - 0.03, max(p, q) + 0.03, spring - 0.10, spring + 0.02, 0, 0.09, .plain, tr)
        }
        m.dirt = 0
        if l < 2 {
            m.mould(
                cx - 0.16, cx + 0.16,
                [
                    V2(0.05, spring + rise - 0.08), V2(0.12, spring + rise - 0.02), V2(0.16, spring + rise + 0.20),
                    V2(0.14, spring + rise + 0.34), V2(0, spring + rise + 0.36)
                ], .plain, tr)
        }
        m.bx(a, b, 0, 0.06, z - 0.1, 0.06, .plain, pc * 0.75)
        for (s, x0, x1) in [(0, a, cx), (1, cx, b)] {
            m.bx(x0 + 0.004, x1 - 0.004, 0.07, spring, z - 0.06, z, .wood, c)
            if l > 1 { continue }
            m.bx(x0, x1, spring - 0.10, spring + 0.02, z, z + 0.06, .wood, c * 1.05)
            let u = x0 + 0.14, v = x1 - 0.14
            for (y0, y1) in [(Float(0.30), Float(0.98)), (1.10, 1.36), (1.48, 2.10), (2.28, spring - 0.20)] {
                m.nest(
                    u, v, y0, y1, z,
                    l == 0
                        ? [
                            V2(0, 0), V2(0.004, 0.034), V2(0.016, 0.042), V2(0.034, 0.038), V2(0.048, 0.014), V2(0.056, 0.001),
                            V2(0.092, 0.001), V2(0.098, 0.008), V2(0.152, 0.034), V2(0.158, 0.028)
                        ] : [V2(0, 0), V2(0.006, 0.038), V2(0.034, 0.038), V2(0.056, 0.002), V2(0.092, 0.002), V2(0.152, 0.032)], .wood,
                    c * 1.06)
            }
            m.bx(x0 + 0.02, x1 - 0.02, 0.08, 0.24, z, z + 0.006, .iron, V3(0.055, 0.055, 0.058))
            if l == 0 {
                for k in 0..<7 {
                    let q = mix(x0 + 0.08, x1 - 0.08, Float(k) / 6)
                    m.bx(q - 0.008, q + 0.008, 0.152, 0.168, z + 0.006, z + 0.012, .iron, V3(0.10, 0.10, 0.10))
                }
                let ky: Float = 1.76, kx = (u + v) / 2
                m.bar(
                    (0...14).map {
                        let t = Float($0) / 14 * 2 * .pi
                        return V3(kx + sin(t) * 0.062, ky - 0.052 + cos(t) * 0.062, z + 0.052)
                    }, .gold, Fit.brass * 0.75, e: 2, seg: 7
                ) { _ in V2(0.009, 0.009) }
                let bo = Mesh()
                bo.lathe(
                    .zero, [V2(0.036, 0), V2(0.034, 0.012), V2(0.016, 0.022), V2(0.018, 0.034), V2(0.001, 0.040)], 14, .gold,
                    Fit.brass * 0.75)
                m.append(bo, simd_float4x4(translationQuat: V3(kx, ky + 0.02, z + 0.026), simd_quatf(angle: .pi / 2, axis: V3(1, 0, 0))))
            }
            let hx = s == 0 ? x1 - 0.07 : x0 + 0.07
            let kn = Mesh()
            kn.lathe(
                .zero, [V2(0.05, 0), V2(0.03, 0.02), V2(0.022, 0.05), V2(0.045, 0.07), V2(0.042, 0.095), V2(0.001, 0.10)], l == 0 ? 14 : 7,
                .gold, Fit.brass)
            m.append(kn, simd_float4x4(translationQuat: V3(hx, 1.22, z), simd_quatf(angle: .pi / 2, axis: V3(1, 0, 0))))
            if s == 1 && l == 0 {
                for (p, q, r, t) in [
                    (x0 + 0.036, x0 + 0.042, Float(0.07), Float(2.196)), (x1 - 0.076, x1 - 0.070, 0.07, 2.196),
                    (x0 + 0.036, x1 - 0.070, 2.190, 2.196)
                ] { m.bx(p, q, r, t, z, z + 0.0065, .flat, c * 0.10) }
            }
        }
        if l < 2 {
            m.nest(cx - 0.034, cx + 0.034, 0.07, spring - 0.10, z, [V2(0, 0), V2(0.003, 0.040), V2(0.014, 0.052)], .wood, c * 1.08)
        }
        for s in [Float(-1), 1] {
            let p = s < 0 ? a + 0.10 : b - 0.10
            m.lathe(
                V3(p, 0, 0.10),
                [V2(0.13, 0), V2(0.12, 0.10), V2(0.075, 0.22), V2(0.055, 0.46), V2(0.075, 0.50), V2(0.06, 0.58), V2(0.001, 0.61)],
                [16, 8, 5][l], .iron, V3(0.05, 0.05, 0.052))
        }
        if l < 2 {
            plate(m, b + 0.345, 2.35, H.number)
            m.bx(a - 0.42, a - 0.28, 1.20, 1.48, 0, 0.022, .gold, Fit.brass * 0.8)
            if l == 0 {
                for i in 0..<12 {
                    let x = a - 0.395 + Float(i % 3) * 0.034, y = 1.38 - Float(i / 3) * 0.032
                    m.bx(x, x + 0.020, y, y + 0.018, 0.022, 0.027, .chrome, V3(0.7, 0.7, 0.7))
                }
            }
        }
    }
    /// what collects on walls over the years: gratings, gas doors, cables, stickers, a memorial tablet
    private func small(_ m: Mesh, _ H: House, _ st: [(Cell, Float, Float)], _ W: Float, _ ys: [Float], _ tr: V3) {
        let hw = W / 2
        var gaps: [(Float, Float)] = [], e = -hw
        for (_, a, b) in st {
            if a - e > 0.30 { gaps.append((e, a)) }
            e = b
        }
        if hw - e > 0.30 { gaps.append((e, hw)) }
        for (i, g) in gaps.enumerated() {
            let c = (g.0 + g.1) / 2, w = min(g.1 - g.0 - 0.08, 0.34)
            if i % 2 == 0 {
                m.bx(c - w / 2, c + w / 2, 0.16, 0.36, 0.045, 0.055, .iron, V3(0.10, 0.10, 0.10))
                for k in 0..<6 {
                    m.bx(
                        c - w / 2 + 0.02, c + w / 2 - 0.02, 0.185 + Float(k) * 0.028, 0.195 + Float(k) * 0.028, 0.055, 0.064, .iron,
                        V3(0.16, 0.16, 0.155))
                }
            } else {
                m.bx(c - w / 2, c + w / 2, 0.46, 0.86, 0, 0.012, .paint, V3(0.52, 0.50, 0.44))
                m.bx(c + w / 2 - 0.05, c + w / 2 - 0.03, 0.64, 0.67, 0.012, 0.02, .iron, V3(0.05, 0.05, 0.05))
                m.text("GAZ", "GillSans-SemiBold", V3(c, 0.74, 0.0125), cap: 0.035, .felt, V3(0.55, 0.42, 0.05), l: 2)
            }
            if i == 1 && w > 0.2 {
                m.card(V3(c - 0.05, 1.50, 0.003), V3(0.09, 0.006, 0), V3(-0.006, 0.09, 0), .sleeve, 7)
                m.card(V3(c - 0.02, 1.34, 0.003), V3(0.07, -0.004, 0), V3(0.004, 0.07, 0), .label, 4)
            }
        }
        // cable along the ledge, dropping beside the rain pipe
        let y = H.gh + 0.045, k = V3(0.06, 0.06, 0.06)
        m.beam(V3(-hw + 0.24, y, 0.045), V3(hw - 0.1, y + 0.006, 0.045), 0.014, .iron, k)
        m.beam(V3(-hw + 0.25, y, 0.03), V3(-hw + 0.25, H.gh - 0.6, 0.03), 0.014, .iron, k)
        m.bx(-hw + 0.19, -hw + 0.31, H.gh - 0.78, H.gh - 0.6, 0, 0.06, .flat, V3(0.48, 0.47, 0.44))
        var x = -hw + 0.6
        while x < hw {
            m.bx(x - 0.01, x + 0.01, y - 0.014, y + 0.014, 0.02, 0.055, .iron, k)
            x += 1.1
        }
        if H.number == 180 || H.number == 189 {
            let c = (gaps.count > 1 ? (gaps[1].0 + gaps[1].1) / 2 : 0)
            _ = c
            m.bx(-0.42 + 0.0, 0.42, ys[0] + 0.16, ys[0] + 0.58, 0.0, 0.03, .lens, V3(0.70, 0.67, 0.60))
            for (i, s) in ["ICI VÉCUT", "ÉLOÏSE GARANCE", "botaniste et poète", "1861 – 1934"].enumerated() {
                m.text(
                    s, i == 1 ? "Baskerville-SemiBold" : "Baskerville", V3(0, ys[0] + 0.50 - Float(i) * 0.095, 0.031),
                    cap: i == 1 ? 0.045 : 0.032, maxW: 0.74, .flat, V3(0.10, 0.08, 0.05), l: 1)
            }
        }
    }

    // MARK: roof
    private func roof(
        _ ch: Chunk, _ S: Shell, _ H: House, _ W: Float, _ A: V2, _ B: V2, _ B2: V2, _ A2: V2, _ t: V2, _ out: V2, _ y0: Float, _ y2: Float,
        _ bw: Float, left: Float, right: Float, _ trim: V3, _ put: (Int, Float, Float, Float, V3, V3, Float) -> Void
    ) {
        let m = ch.base, K = c.kit!, y = y0 + y2, y3 = y + 0.35, g = H.grime
        m.dirt = 0.7 * g
        c.sweep(
            m, A, B, out, y - 0.02,
            H.cornice == 0
                ? [V2(0, 0), V2(0.08, 0.02), V2(0.10, 0.10), V2(0.20, 0.16), V2(0.24, 0.24), V2(0.24, 0.33), V2(0, 0.37)]
                : (H.cornice == 1
                    ? [V2(0, 0), V2(0.18, 0.02), V2(0.22, 0.09), V2(0.34, 0.15), V2(0.42, 0.24), V2(0.44, 0.34), V2(0, 0.37)]
                    : [V2(0, 0.02), V2(0.38, 0.04), V2(0.42, 0.10), V2(0.54, 0.16), V2(0.62, 0.25), V2(0.64, 0.35), V2(0, 0.38)]), .plain,
            trim)
        m.dirt = 0
        let dep = max((dist(A, A2) + dist(B, B2)) / 2, 1), mh = H.mans, f1 = min(H.pitch / dep, 0.5), f2 = min(0.5, 6 / dep),
            Am = mix2(A, A2, f1), Bm = mix2(B, B2, f1), Ar = mix2(A, A2, f2), Br = mix2(B, B2, f2), yr = y3 + mh + 1.0,
            sk: M = H.slate ? .slate : .zinc, us = r.r(0, 3), tone = r.r(0.80, 1.06) * (H.slate ? 1 : 0.80)
        m.quad(
            v3(B, y3), v3(A, y3), v3(Am, y3 + mh), v3(Bm, y3 + mh), sk, V3(1, 1, 1) * tone,
            uv: (V2(us, 3.3), V2(us + W, 3.3), V2(us + W, 0), V2(us, 0)))
        c.sweep(m, Am, Bm, out, y3 + mh, [V2(-0.02, -0.12), V2(0.08, -0.11), V2(0.11, 0.03), V2(-0.10, 0.07)], .zinc, V3(0.55, 0.56, 0.58))
        c.sweep(m, A, B, out, y3, [V2(0.10, 0.02), V2(0.30, 0.04), V2(0.33, 0.16), V2(0.05, 0.17)], .zinc, V3(0.60, 0.61, 0.63))
        func up(_ a: V3, _ b: V3, _ cc: V3, _ e: V3) {
            var n = simd_cross(b - a, e - a)
            if simd_length(n) < 1e-5 { n = simd_cross(cc - b, a - b) }
            let L = simd_length(n), h = simd_distance((a + b) / 2, (cc + e) / 2), uv = (V2(0, h), V2(W, h), V2(W, 0), V2(0, 0))
            n = L > 1e-6 ? n / L : V3(0, 1, 0)
            if n.y >= 0 {
                m.quad(a, b, cc, e, .zinc, V3(0.92, 0.93, 0.95) * tone, uv: uv, n: n)
            } else {
                m.quad(b, a, e, cc, .zinc, V3(0.92, 0.93, 0.95) * tone, uv: uv, n: -n)
            }
        }
        up(v3(Am, y3 + mh), v3(Bm, y3 + mh), v3(Br, yr), v3(Ar, yr))
        up(v3(Ar, yr), v3(Br, yr), v3(B2, y3 + 1.5), v3(A2, y3 + 1.5))
        if dist(A2, B2) > 0.5 { m.wall(A2, B2, y0 - 0.6, y0 - 0.6, y3 + 1.5, y3 + 1.5, out: perp(t), .plaster, H.col * 0.80) }
        for (P, Pm, Pr, P2, o, nb) in [(A, Am, Ar, A2, -t, right), (B, Bm, Br, B2, t, left)] {
            let yb = y0 + min(nb, y2) - 0.6, cc = H.col * V3(0.80, 0.78, 0.74)
            m.dirt = 0.16
            m.wall(P - out * 0.02, P2, yb, yb, y3, y3, out: o, .plaster, cc)
            if y3 - yb > 1.2 {
                let u = norm(P2 - P)
                for (s, w, k) in [(Float(2.6), Float(1.15), Float(0.93)), (4.4, 0.62, 1.05), (7.9, 1.30, 0.97)] where s < dep - 1 {
                    m.dirt = 0.30
                    m.box(v3(P + u * s + o * 0.02, (yb + y3) / 2), V3(0.16, y3 - yb, w), .plaster, cc * k, yaw: headingOf(u))
                }
                m.dirt = 0.05
                m.wall(
                    P + u * 5.4 + o * 0.012, P + u * 6.9 + o * 0.012, yb, yb, mix(yb, y3, 0.55), mix(yb, y3, 0.55), out: o, .plaster,
                    cc * V3(1.12, 1.10, 1.06))
                m.dirt = 0.16
            }
            let n3 = V3(o.x, 0, o.y), yt = y3 + mh
            for (p, q, r) in [
                (v3(P, y3), v3(P2, y3), v3(Pm, yt)), (v3(Pm, yt), v3(P2, y3), v3(Pr, yr)), (v3(Pr, yr), v3(P2, y3), v3(P2, y3 + 1.5))
            ] {
                let f = simd_dot(simd_cross(q - p, r - p), n3) >= 0, i0 = m.add(p, n3, .zero, cc), i1 = m.add(q, n3, .zero, cc),
                    i2 = m.add(r, n3, .zero, cc)
                f ? m.tri(i0, i1, i2, .plaster) : m.tri(i0, i2, i1, .plaster)
            }
            // coping that stands above both roofs
            let d = norm(P2 - P), q = P + d * 0.25 + o * 0.0, len = min(dep * 0.5, 6.0), top = yr + 0.35
            m.box(v3(q + d * len / 2, (y3 + top) / 2 - 0.1), V3(0.34, top - y3 + 0.2, len), .plaster, cc, yaw: headingOf(d))
            m.dirt = 0
        }
        for k in stride(from: H.dormerEvery == 2 ? 0 : 0, to: H.bays, by: H.dormerEvery) {
            let x = -W / 2 + 0.25 + bw * (Float(k) + 0.5) + (H.dormerEvery == 2 ? bw / 2 : 0)
            if x > W / 2 - 0.7 { continue }
            let back = -H.pitch * 0.12 - 0.05, sc: V3 = H.dormer == 2 ? V3(0.86, 0.80, 1) : V3(1, min(1.08, mh / 2.75), 1)
            put(H.dormer == 0 ? K.dormer : K.dormer2, x, y2 + 0.42, back, sc, trim, 0)
            let ex = V2(out.y, -out.x), q = (A + B) / 2 + ex * x + out * (back + 0.02), a = q - ex * 0.6, b = q + ex * 0.6, yb = y3 + 0.2,
                yt = y3 + 2.0 * sc.y
            S.far.wall(b, a, yb, yb, yt, yt, out: out, .plain, trim)
            S.far.wall(
                q + ex * 0.42 + out * 0.03, q - ex * 0.42 + out * 0.03, yb + 0.15, yb + 0.15, yt - 0.35, yt - 0.35, out: out, .glassWin,
                V3(0.04, 0.045, 0.05))
        }
        // chimney stacks with their pots, aerials; they rise out of the party wall, through the slope of the roof
        for i in 0..<H.stacks {
            let atA = i % 2 == 0, P = atA ? A : B, Q = atA ? A2 : B2, d = norm(Q - P), s: Float = atA ? 1 : -1,
                len: Float = i == 0 ? 2.9 : 2.1, hgt = r.r(1.3, 2.3), p = P + d * min(2.6 + Float(i) * 0.7, dep * 0.4) + t * s * 0.35,
                yy = yr - 0.3, yaw = headingOf(d), brick = r.chance(0.45)
            m.dirt = 0.75
            let foot = y3 + 0.25
            m.box(
                v3(p, (foot + yy + hgt) / 2), V3(0.55, yy + hgt - foot, len), brick ? .brick : .plaster,
                brick ? V3(0.95, 0.88, 0.8) : H.col * 0.82, yaw: yaw)
            m.dirt = 0.35
            m.box(v3(p, yy + hgt + 0.05), V3(0.68, 0.12, len + 0.14), .plain, H.col * 0.9, yaw: yaw)
            m.dirt = 0
            S.parts[K.pots, default: []].append(SInst.at(v3(p, yy + hgt + 0.1), yaw: yaw, scale: V3(1, r.r(0.85, 1.25), len / 2.9)))
            S.far.box(v3(p, yy + hgt + 0.35), V3(0.2, 0.5, len * 0.85), .flat, V3(0.36, 0.15, 0.08), yaw: yaw)
            if r.chance(0.7) {
                S.parts[kit.aerial[r.i(2)], default: []].append(SInst.at(v3(p + d * (len * 0.4), yy + hgt + 0.3), yaw: r.r(0, 6)))
            }
        }
        let mid = mix3(v3(Am, y3 + mh), v3(Bm, y3 + mh), 0.35), md = mix3(v3(Ar, yr), v3(Br, yr), 0.35), zz = simd_normalize(mid - md),
            xx = V3(out.y, 0, -out.x)
        S.parts[K.skylight, default: []].append(
            SInst.axes(xx, simd_normalize(simd_cross(zz, xx)), zz, mix3(mid, md, 0.45), tint: V3(1, 1, 1), seed: r.f()))
    }
}

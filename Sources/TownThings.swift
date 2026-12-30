import simd
import Foundation

/// Street furniture that only a real town needs: every piece stands where the plan has it. All of it is drawn by the hundred, so the far versions are a few triangles and most of it fades out within a hundred metres.
/// Everything stands on y = 0 and faces +z; wall lamps hang on a wall behind them, their light at y = 0.
struct TownThings {
    enum Kind: Int, CaseIterable {
        case wallOld, wallNew, mastLow, mastMid, mastHigh, mastTwin, spot, post, heavy, square, round, rail, crossed, hoop, bin, planter,
            stone, signal, walker, grate, fence, bench, poplar, chestnut, small, conifer, stallShut, stallOpen, stallPrints, lid, valve,
            twin, gully, cover, ring, ladder, bollard, rope, gangway, barge, house, launch
    }
    let id: [Int]
    subscript(_ k: Kind) -> Int { id[k.rawValue] }
    static let dark = V3(0.040, 0.050, 0.046), grey = V3(0.155, 0.165, 0.165), concrete = V3(0.62, 0.61, 0.57), glow = V3(1, 0.80, 0.54)
    static let masts: [(Kind, Float)] = [(.mastLow, 4.5), (.mastMid, 7), (.mastHigh, 10)]

    init(_ w: World) {
        let forms = Tree.models(TownThings.forms)
        id = Kind.allCases.map { k in
            switch k {
            case .wallOld: return w.add(Kit.craft([11, 40, 170], shadow: 40) { TownThings.lantern($0, $1) })
            case .wallNew: return w.add(Kit.craft([11, 40, 170], shadow: 40) { TownThings.wallNew($0, $1) })
            case .mastLow: return w.add(TownThings.mast(4.5, 1))
            case .mastMid: return w.add(TownThings.mast(7, 1))
            case .mastHigh: return w.add(TownThings.mast(10, 1))
            case .mastTwin: return w.add(TownThings.mast(10, 2))
            case .spot:
                return w.add(
                    Kit.craft([12, 50], shadow: 0) { m, l in
                        m.soft(V3(0, 0.12, 0), V3(0.13, 0.10, 0.08), l == 0 ? 0.02 : 0, .iron, TownThings.dark, pitch: -0.5)
                        m.card(V3(0, 0.155, 0.078), V3(0.10, 0, 0), V3(0, 0.066, -0.036), .lamp, (0, 0, 1, 1), V3(0.4, 0.33, 0.24))
                    })
            case .post:
                return w.add(
                    Kit.craft([8, 26, 85], shadow: 26) { m, l in
                        // hundreds of them line a street: from 26 m on, where one is 40 pixels high, only the outline is left
                        let c = V3(0.036, 0.034, 0.030), n = [16, 6, 4][l]
                        m.lathe(
                            .zero,
                            l > 0
                                ? (l == 2
                                    ? [V2(0.045, 0), V2(0.040, 1.02)]
                                    : [
                                        V2(0.055, 0), V2(0.041, 0.05), V2(0.041, 0.86), V2(0.049, 0.89), V2(0.036, 0.92), V2(0.045, 0.97),
                                        V2(0, 1.02)
                                    ])
                                : [
                                    V2(0.055, 0), V2(0.055, 0.03), V2(0.042, 0.05), V2(0.040, 0.86), V2(0.049, 0.875), V2(0.049, 0.90),
                                    V2(0.034, 0.92), V2(0.046, 0.955), V2(0.044, 0.985), V2(0.025, 1.01), V2(0, 1.02)
                                ], n, .iron, c)
                        if l == 2 { m.card(V3(0, 1.02, 0), V3(0.04, 0, 0), V3(0, 0, -0.04), .iron, (0, 0, 1, 1), c) }
                        if l > 0 {
                            m.lathe(.zero, [V2(0.0425, 0.70), V2(0.0425, 0.76)], n, .iron, V3(0.50, 0.50, 0.47))
                        } else {
                            m.lathe(
                                V3(0, 0.70, 0), [V2(0.0415, 0), V2(0.0425, 0.004), V2(0.0425, 0.056), V2(0.0415, 0.06)], n, .iron,
                                V3(0.50, 0.50, 0.47))
                        }
                    })
            case .heavy:
                return w.add(
                    Kit.craft([9, 28, 90], shadow: 30) { m, l in
                        m.lathe(
                            .zero,
                            l > 0
                                ? (l == 2
                                    ? [V2(0.17, 0), V2(0.13, 0.75), V2(0, 0.85)]
                                    : [
                                        V2(0.19, 0), V2(0.19, 0.10), V2(0.150, 0.13), V2(0.145, 0.62), V2(0.165, 0.67), V2(0.12, 0.78),
                                        V2(0, 0.845)
                                    ])
                                : [
                                    V2(0.19, 0), V2(0.19, 0.10), V2(0.165, 0.12), V2(0.145, 0.62), V2(0.165, 0.65), V2(0.165, 0.69),
                                    V2(0.14, 0.72), V2(0.11, 0.79), V2(0.05, 0.835), V2(0, 0.845)
                                ], [20, 9, 5][l], .iron, V3(0.036, 0.034, 0.030))
                    })
            case .square:
                return w.add(
                    Kit.craft([9, 28, 85], shadow: 26) { m, l in
                        m.soft(V3(0, 0.45, 0), V3(0.5, 0.45, 0.5), l == 0 ? 0.04 : 0, .plain, TownThings.concrete)
                    })
            case .round:
                return w.add(
                    Kit.craft([10, 30, 90], shadow: 30) { m, l in
                        m.lathe(
                            .zero,
                            l == 0
                                ? [V2(0.42, 0), V2(0.48, 0.05), V2(0.50, 0.30), V2(0.48, 0.44), V2(0.40, 0.50), V2(0, 0.52)]
                                : [V2(0.46, 0), V2(0.49, 0.38), V2(0, 0.51)], [22, 10, 6][l], .plain, TownThings.concrete)
                    })
            case .rail: return w.add(Kit.craft([10, 32, 100], shadow: 32) { m, l in TownThings.rail(m, l) })
            case .crossed: return w.add(Kit.craft([10, 32, 95], shadow: 32) { m, l in TownThings.crossed(m, l) })
            case .hoop: return w.add(Craft.hoopModel())
            case .bin: return w.add(Craft.binModel())
            case .signal: return w.add(Craft.signal())
            case .walker: return w.add(Craft.walkLight())
            case .grate: return w.add(Craft.grate())
            case .planter: return w.add(Kit.craft([14, 45, 130], shadow: 45) { TownThings.planter($0, $1) })
            case .stone:
                return w.add(
                    Kit.craft([9, 26, 75], shadow: 24) { m, l in
                        m.lathe(
                            .zero,
                            l == 2
                                ? [V2(0.16, 0), V2(0.10, 0.5), V2(0, 0.56)]
                                : [
                                    V2(0.175, 0), V2(0.17, 0.08), V2(0.145, 0.26), V2(0.12, 0.44), V2(0.085, 0.53), V2(0.03, 0.565),
                                    V2(0, 0.57)
                                ], [16, 8, 5][l], .plain, V3(0.56, 0.53, 0.47))
                    })
            case .fence: return w.add(TownThings.fence())
            case .bench: return w.add(TownThings.block())
            case .lid: return w.add(Craft.plate(0))
            case .valve: return w.add(Craft.plate(1))
            case .twin: return w.add(Craft.plate(2))
            case .gully: return w.add(Craft.drain())
            case .cover: return w.add(Craft.manhole())
            case .ring: return w.add(Kit.craft([9, 26, 70], shadow: 0) { TownBank.ring($0, $1) })
            case .ladder: return w.add(Kit.craft([12, 40, 120], shadow: 30) { TownBank.ladder($0, $1) })
            case .bollard: return w.add(Kit.craft([10, 30, 90], shadow: 35) { TownBank.bollard($0, $1) })
            case .rope: return w.add(Kit.craft([14, 45, 110], shadow: 40) { TownBank.rope($0, $1) })
            case .gangway: return w.add(Kit.craft([14, 45, 140], shadow: 60) { TownBank.gangway($0, $1) })
            case .barge: return w.add(Kit.craft([26, 75, 420], shadow: 140) { TownBank.barge($0, $1, home: false) })
            case .house: return w.add(Kit.craft([26, 75, 420], shadow: 140) { TownBank.barge($0, $1, home: true) })
            case .launch: return w.add(Kit.craft([18, 55, 260], shadow: 90) { TownBank.launch($0, $1) })
            case .poplar: return w.add(forms[0])
            case .chestnut: return w.add(forms[1])
            case .small: return w.add(forms[2])
            case .conifer: return w.add(forms[3])
            case .stallShut: return w.add(Kit.craft([12, 40, 130], shadow: 40) { TownThings.stall($0, $1, 0) })
            case .stallOpen: return w.add(Kit.craft([12, 40, 130], shadow: 40) { TownThings.stall($0, $1, 1) })
            case .stallPrints: return w.add(Kit.craft([12, 40, 130], shadow: 40) { TownThings.stall($0, $1, 2) })
            }
        }
    }

    /// a bookseller's box, two metres long, clamped to the parapet: green boards with a zinc lid. Open: rows of books, old prints and maps pinned to the lid. The parapet lies between z = 0 and 0.36, the pavement beyond it
    private static func stall(_ m: Mesh, _ l: Int, _ kind: Int) {
        let g = V3(0.018, 0.058, 0.036), w: Float = 1.0, y0: Float = 1.05, z0: Float = 0.03, z1: Float = 0.80
        var d = RNG(UInt64(kind) &* 71 &+ 9)
        func box(_ a: V3, _ b: V3, _ c: V3, _ k: M = .wood) { m.box((a + b) / 2, b - a, k, c) }
        let front: Float = 0.30, back: Float = 0.40
        if l == 2 && kind != 0 {
            box(V3(-w, y0 - 0.02, z0), V3(w, y0 + front, z1), g)
            m.quad(
                V3(-w, y0 + front, z0), V3(w, y0 + front, z0), V3(w, y0 + back, z0), V3(-w, y0 + back, z0), .wood, g * 0.9, n: V3(0, 0, -1))
        } else {
            box(V3(-w, y0, z1 - 0.03), V3(w, y0 + front, z1), g)
            box(V3(-w, y0, z0), V3(w, y0 + back, z0 + 0.03), g * 0.9)
            for s in [-w, w - 0.03] { box(V3(s, y0, z0), V3(s + 0.03, y0 + front, z1), g) }
            box(V3(-w, y0 - 0.02, z0), V3(w, y0 + 0.01, z1), g * 0.7)
        }
        for x in [Float(-0.7), 0.7] {
            if l < 2 { box(V3(x - 0.02, y0 - 0.34, 0.37), V3(x + 0.02, y0 - 0.02, 0.41), V3(0.04, 0.04, 0.04), .iron) }
            m.beam(V3(x, y0 - 0.32, 0.40), V3(x, y0 - 0.03, 0.74), 0.028, .iron, V3(0.04, 0.04, 0.04))
        }
        if kind == 0 {
            let a = V3(-w - 0.03, y0 + back + 0.03, z0 - 0.03), b = V3(w + 0.03, y0 + front + 0.03, z1 + 0.05)
            let q = [a, V3(b.x, a.y, a.z), b, V3(a.x, b.y, b.z)], n = simd_normalize(V3(0, b.z - a.z, a.y - b.y))
            m.quad(q[3], q[2], q[1], q[0], .zinc, g * 2.2, n: n)
            m.quad(q[3] - V3(0, 0.06, 0), q[2] - V3(0, 0.06, 0), q[2], q[3], .wood, g, n: V3(0, 0, 1))
            m.quad(q[1] - V3(0, 0.06, 0), q[0] - V3(0, 0.06, 0), q[0], q[1], .wood, g, n: V3(0, 0, -1))
            for s in [Float(-1), 1] {
                let x = s * b.x, v = [V3(x, a.y - 0.06, a.z), V3(x, b.y - 0.06, b.z), V3(x, b.y, b.z), V3(x, a.y, a.z)]
                m.quad(s > 0 ? v[1] : v[0], s > 0 ? v[0] : v[1], s > 0 ? v[3] : v[2], s > 0 ? v[2] : v[3], .wood, g, n: V3(s, 0, 0))
            }
            if l == 0 {
                for x in [Float(-0.45), 0.45] {
                    box(V3(x - 0.05, y0 + 0.13, z1), V3(x + 0.05, y0 + front + 0.02, z1 + 0.012), V3(0.05, 0.05, 0.045), .iron)
                    m.pill(V3(x, y0 + 0.12, z1 + 0.02), V3(0.025, 0.03, 0.014), .gold, V3(0.5, 0.4, 0.2), n: 3, seg: 8)
                }
            }
            return
        }
        // the lid stands open behind the books, two struts hold it
        let h: Float = 0.95, zt: Float = -0.10, yb = y0 + back, ln = simd_normalize(V3(0, z0 - zt, h))
        m.quad(
            V3(-w, yb, z0 + 0.02), V3(w, yb, z0 + 0.02), V3(w, yb + h, zt + 0.02), V3(-w, yb + h, zt + 0.02), .wood, g * 0.8,
            n: simd_normalize(V3(0, ln.y * 0.13, 1)))
        m.quad(
            V3(w, yb, z0 - 0.02), V3(-w, yb, z0 - 0.02), V3(-w, yb + h, zt - 0.02), V3(w, yb + h, zt - 0.02), .zinc, g * 2.0,
            n: V3(0, 0, -1))
        box(V3(-w, yb + h - 0.02, zt - 0.03), V3(w, yb + h + 0.02, zt + 0.03), g)
        if l < 2 {
            for s in [Float(-1), 1] {
                m.beam(V3(s * (w - 0.015), y0 + front, z1 - 0.12), V3(s * (w - 0.015), yb + h * 0.72, zt + 0.06), 0.022, .iron, g)
            }
        }
        func paper(_ x: Float, _ y: Float, _ a: Float, _ b: Float) {
            func at(_ u: Float, _ v: Float, _ o: Float) -> V3 {
                let k = (v - yb) / h
                return V3(u, v, mix(z0, zt, k) + 0.024 + o)
            }
            let c = d.pick([V3(0.60, 0.55, 0.43), V3(0.66, 0.63, 0.56), V3(0.50, 0.42, 0.29)]) as V3
            m.quad(at(x - a, y - b, 0), at(x + a, y - b, 0), at(x + a, y + b, 0), at(x - a, y + b, 0), .plain, c, n: V3(0, 0.1, 0.99))
            let sky = d.pick([V3(0.34, 0.42, 0.46), V3(0.46, 0.38, 0.26), V3(0.42, 0.40, 0.35), V3(0.20, 0.27, 0.32)]) as V3,
                land = d.pick([V3(0.13, 0.15, 0.08), V3(0.22, 0.12, 0.06), V3(0.09, 0.09, 0.10), V3(0.32, 0.09, 0.06)]) as V3,
                i: Float = 0.80, cut = y - b * i + b * i * 2 * d.r(0.25, 0.65)
            if l == 2 {
                m.quad(
                    at(x - a * i, y - b * i, 0.002), at(x + a * i, y - b * i, 0.002), at(x + a * i, y + b * i, 0.002),
                    at(x - a * i, y + b * i, 0.002), .plain, land, n: V3(0, 0.1, 0.99), col2: sky)
            } else {
                m.quad(
                    at(x - a * i, y - b * i, 0.002), at(x + a * i, y - b * i, 0.002), at(x + a * i, cut, 0.002), at(x - a * i, cut, 0.002),
                    .plain, land, n: V3(0, 0.1, 0.99))
                m.quad(
                    at(x - a * i, cut, 0.002), at(x + a * i, cut, 0.002), at(x + a * i, y + b * i, 0.002), at(x - a * i, y + b * i, 0.002),
                    .plain, sky, n: V3(0, 0.1, 0.99))
            }
            if d.chance(0.6) {
                let t = d.r(-0.5, 0.5) * a, k = d.r(0.12, 0.26) * a, up = d.r(0.2, 0.6) * b
                if l == 2 { return }
                m.quad(
                    at(x + t - k, cut - 0.01, 0.003), at(x + t + k, cut - 0.01, 0.003), at(x + t + k * 0.7, cut + up, 0.003),
                    at(x + t - k * 0.7, cut + up, 0.003), .plain, land * 1.6, n: V3(0, 0.1, 0.99))
            }
        }
        let rows = kind == 2 ? 2 : 1
        for r in 0..<rows {
            var x: Float = -w + 0.05
            let y = yb + (rows == 2 ? 0.25 + Float(r) * 0.44 : 0.56)
            while x < w - 0.16 {
                let a = d.r(0.09, 0.15), b = min(d.r(0.13, 0.21), rows == 2 ? 0.20 : 0.30)
                if x + 2 * a > w - 0.03 { break }
                if d.chance(0.92) { paper(x + a, y + d.r(-0.02, 0.02), a, b) }
                x += 2 * a + 0.03
            }
        }
        // the books, spine to the street, in three rows that rise towards the back
        let cloth = [
            V3(0.42, 0.36, 0.25), V3(0.16, 0.05, 0.035), V3(0.05, 0.09, 0.07), V3(0.05, 0.06, 0.12), V3(0.24, 0.13, 0.06),
            V3(0.50, 0.46, 0.38), V3(0.30, 0.20, 0.06), V3(0.09, 0.08, 0.075)
        ]
        for r in 0..<3 {
            let z = z1 - 0.10 - Float(r) * 0.22, base = y0 + 0.02 + Float(r) * 0.05
            if l == 2 {
                m.face(-w + 0.03, w - 0.03, base, base + 0.24, z, .plain, V3(0.22, 0.16, 0.10))
                m.quad(
                    V3(-w + 0.03, base + 0.24, z), V3(w - 0.03, base + 0.24, z), V3(w - 0.03, base + 0.24, z - 0.15),
                    V3(-w + 0.03, base + 0.24, z - 0.15), .plain, V3(0.52, 0.47, 0.37), n: V3(0, 1, 0))
                continue
            }
            var x = -w + 0.05
            while x < w - 0.08 {
                let t = l == 0 ? d.r(0.018, 0.052) : d.r(0.09, 0.17), hh = d.r(0.19, 0.29), c = (d.pick(cloth) as V3) * d.r(0.75, 1.25),
                    dp: Float = 0.15
                m.quad(V3(x, base, z), V3(x + t, base, z), V3(x + t, base + hh, z), V3(x, base + hh, z), .plain, c, n: V3(0, 0, 1))
                m.quad(
                    V3(x, base + hh, z), V3(x + t, base + hh, z), V3(x + t, base + hh, z - dp), V3(x, base + hh, z - dp), .plain,
                    l == 0 ? V3(0.52, 0.47, 0.37) : c * 0.6 + V3(0.2, 0.18, 0.14), n: V3(0, 1, 0))
                if l == 0 {
                    m.quad(
                        V3(x + t, base, z), V3(x + t, base, z - dp), V3(x + t, base + hh, z - dp), V3(x + t, base + hh, z), .plain, c * 0.8,
                        n: V3(1, 0, 0))
                    m.quad(
                        V3(x, base, z - dp), V3(x, base, z), V3(x, base + hh, z), V3(x, base + hh, z - dp), .plain, c * 0.8, n: V3(-1, 0, 0)
                    )
                    if t > 0.03 {
                        m.quad(
                            V3(x + 0.004, base + hh * 0.70, z + 0.001), V3(x + t - 0.004, base + hh * 0.70, z + 0.001),
                            V3(x + t - 0.004, base + hh * 0.82, z + 0.001), V3(x + 0.004, base + hh * 0.82, z + 0.001), .plain,
                            V3(0.56, 0.44, 0.20), n: V3(0, 0, 1))
                    }
                }
                x += t + (d.chance(0.04) ? 0.06 : 0.002)
            }
        }
    }

    /// trees that are not planes or limes. The same growth, other outlines
    static let forms: [TreeForm] = [
        TreeForm(
            seed: 101, lime: true, tall: 19, clear: 2.6, trunk: 0.24, side: 2.3, road: 2.4, house: 2.3, lean: 0.1, limbs: 7, leader: 0.92,
            shoots: 980, clump: 0.36),
        TreeForm(
            seed: 113, lime: true, tall: 12.6, clear: 2.9, trunk: 0.27, side: 4.9, road: 5.0, house: 4.6, lean: 0.2, limbs: 6, leader: 0.60,
            shoots: 1100, clump: 0.44),
        TreeForm(
            seed: 127, lime: true, tall: 6.4, clear: 1.9, trunk: 0.095, side: 2.3, road: 2.4, house: 2.2, lean: 0.2, limbs: 5, leader: 0.40,
            shoots: 420, clump: 0.36),
        TreeForm(
            seed: 139, lime: true, tall: 8.5, clear: 1.7, trunk: 0.13, side: 2.2, road: 2.2, house: 2.2, lean: 0.05, limbs: 7, leader: 0.95,
            shoots: 720, clump: 0.34)
    ]
    /// model, its height, and the tint of the leaves for a kind of tree of the plan
    func tree(_ sort: Int, _ C: TownKit, _ d: inout RNG) -> (Int, Float, V3) {
        func own(_ k: Kind, _ f: Int, _ t: V3) -> (Int, Float, V3) { (self[k], TownThings.forms[f].tall, t) }
        func old(_ r: Range<Int>, _ t: V3) -> (Int, Float, V3) {
            let i = r.lowerBound + d.i(r.count)
            return (C.trees[min(i, C.trees.count - 1)], TreeForm.all[min(i, C.trees.count - 1)].tall, t)
        }
        switch sort {
        case 1: return old(0..<6, V3(1, 1, 1))
        case 2: return own(.chestnut, 1, V3(0.80, 0.90, 0.72))
        case 3: return own(.poplar, 0, V3(1.0, 1.02, 0.86))
        case 4: return old(6..<8, V3(1, 1, 1))
        case 5: return own(.small, 2, d.f() < 0.4 ? V3(1.35, 0.80, 0.86) : V3(1.04, 1.0, 0.82))
        case 6: return own(.conifer, 3, V3(0.58, 0.72, 0.60))
        case 7: return own(.small, 2, V3(0.86, 0.98, 0.78))
        case 8: return own(.chestnut, 1, V3(1.02, 1.08, 0.86))
        case 9: return old(6..<8, V3(1.04, 0.98, 0.84))
        default: return old(5..<8, V3(1, 0.98, 0.9))
        }
    }

    // MARK: lamps
    /// the old lantern on a wall arm; its light at y = 0, 0.66 m from the wall
    private static func lantern(_ m: Mesh, _ l: Int) {
        let c = dark, z: Float = 0.62, f = l == 0
        if l < 2 {
            m.soft(V3(0, -0.25, 0.015), V3(0.055, 0.24, 0.015), f ? 0.008 : 0, .iron, c)
            m.bar(
                f
                    ? Craft.curve([V3(0, -0.42, 0.02), V3(0, -0.40, 0.24), V3(0, -0.34, 0.48), V3(0, -0.24, z)], 12)
                    : [V3(0, -0.42, 0.02), V3(0, -0.36, 0.40), V3(0, -0.24, z)], .iron, c, e: 2.4, seg: f ? 8 : 4
            ) { _ in V2(0.016, 0.016) }
            if f {
                m.bar(
                    Craft.curve([V3(0, -0.06, 0.02), V3(0, -0.10, 0.14), V3(0, -0.24, 0.20), V3(0, -0.36, 0.33)], 12), .iron, c, e: 2.4,
                    seg: 7
                ) { _ in V2(0.010, 0.010) }
            }
        } else {
            m.beam(V3(0, -0.46, 0), V3(0, -0.22, z), 0.05, .iron, c)
        }
        let b: Float = 0.105, t: Float = 0.185, y0: Float = -0.21, y1: Float = 0.20
        func k(_ i: Int, _ r: Float, _ y: Float) -> V3 {
            let a = (Float(i) + 0.5) * .pi / 2
            return V3(cos(a) * r * 1.4142, y, z + sin(a) * r * 1.4142)
        }
        m.pill(V3(0, -0.03, z), V3(0.05, 0.07, 0.05), .lamp, glow, n: 2.2, seg: f ? 14 : 5)
        for i in 0..<4 {
            let a = k(i, b, y0), q = k(i + 1, b, y0), u = k(i, t, y1), v = k(i + 1, t, y1)
            m.beam(a, u, 0.020, .iron, c)
            if l < 2 {
                m.beam(a, q, 0.018, .iron, c)
                m.beam(u, v, 0.028, .iron, c)
                let n = simd_normalize(simd_cross(u - a, q - a)), o = simd_normalize(V3(a.x + q.x, 0, a.z + q.z - 2 * z))
                m.quad(a, q, v, u, .glass, V3(1, 1, 1), n: simd_dot(n, o) > 0 ? n : -n)
            }
        }
        if l == 2 { for s in [Float(-1), 1] { m.card(V3(0, y0, z), V3(b, 0, s * b), V3(-s * 0.009, 0, 0.009), .iron, (0, 0, 1, 1), c) } }
        m.lathe(
            V3(0, y1, z),
            l == 2
                ? [V2(0.28, 0), V2(0, 0.38)]
                : [
                    V2(0.27, 0), V2(0.285, 0.025), V2(0.19, 0.075), V2(0.09, 0.17), V2(0.09, 0.22), V2(0.11, 0.24), V2(0.03, 0.31),
                    V2(0, 0.38)
                ], l == 0 ? 24 : 4, .iron, c)
    }
    /// a plain lamp of today on a wall arm
    private static func wallNew(_ m: Mesh, _ l: Int) {
        let c = grey, z: Float = 0.92
        m.soft(V3(0, -0.02, 0.02), V3(0.05, 0.13, 0.02), l == 0 ? 0.008 : 0, .iron, c)
        m.beam(V3(0, 0.02, 0.02), V3(0, 0.07, z - 0.2), 0.045, .iron, c)
        m.soft(V3(0, 0.07, z), V3(0.115, 0.036, 0.25), l == 0 ? 0.03 : 0, .iron, c)
        m.quad(
            V3(-0.085, 0.032, z - 0.2), V3(0.085, 0.032, z - 0.2), V3(0.085, 0.032, z + 0.2), V3(-0.085, 0.032, z + 0.2), .lamp, glow,
            n: V3(0, -1, 0))
    }
    /// a slim mast with one or two flat heads over the road
    private static func mast(_ H: Float, _ heads: Int) -> Model {
        Kit.craft([12, 45, 300], shadow: 90) { m, l in
            let c = grey, n = [20, 8, 4][l], r = 0.045 + H * 0.006, arm: Float = H > 6 ? 1.35 : 0.62
            m.lathe(
                .zero,
                l == 2
                    ? [V2(r * 1.3, 0), V2(0.035, H), V2(0, H + 0.02)]
                    : [
                        V2(r * 1.75, 0), V2(r * 1.75, 0.02), V2(r * 1.45, 0.05), V2(r * 1.45, 0.92), V2(r, 0.98), V2(0.036, H - 0.02),
                        V2(0.036, H + 0.05), V2(0, H + 0.06)
                    ], n, .iron, c)
            if l == 0 { m.soft(V3(0, 0.58, r * 1.42), V3(0.045, 0.17, 0.012), 0.006, .iron, c * 1.15) }
            for s in heads == 2 ? [Float(1), -1] : [1] {
                m.beam(V3(0, H - 0.06, 0), V3(0, H + 0.06, s * arm), 0.05, .iron, c)
                m.soft(V3(0, H + 0.07, s * (arm + 0.18)), V3(0.15, 0.042, 0.33), l == 0 ? 0.035 : 0, .iron, c)
                m.quad(
                    V3(-0.11, H + 0.026, s * (arm + 0.18) - 0.26), V3(0.11, H + 0.026, s * (arm + 0.18) - 0.26),
                    V3(0.11, H + 0.026, s * (arm + 0.18) + 0.26), V3(-0.11, H + 0.026, s * (arm + 0.18) + 0.26), .lamp, glow,
                    n: V3(0, -1, 0))
            }
        }
    }

    // MARK: barriers
    /// one metre of the plain town railing, posts included; stretched to the length of the plan
    private static func rail(_ m: Mesh, _ l: Int) {
        let c = V3(0.036, 0.042, 0.038), hi = V3(0.075, 0.080, 0.074)
        func t(_ a: V3, _ b: V3, _ w: Float) { if l == 0 { m.tube([a, b], w, .iron, c, seg: 9) } else { m.beam(a, b, w * 1.9, .iron, c) } }
        t(V3(-0.5, 0.97, 0), V3(0.5, 0.97, 0), 0.030)
        t(V3(-0.5, 0.55, 0), V3(0.5, 0.55, 0), 0.020)
        if l < 2 { t(V3(-0.5, 0.18, 0), V3(0.5, 0.18, 0), 0.020) }
        for x in [Float(-0.5), 0.5] {
            t(V3(x, 0, 0), V3(x, 0.98, 0), 0.031)
            if l == 0 {
                m.lathe(V3(x, 0, 0), [V2(0.075, 0), V2(0.075, 0.008), V2(0.040, 0.016), V2(0.038, 0.09), V2(0.032, 0.10)], 12, .iron, c)
                m.lathe(V3(x, 0.53, 0), [V2(0.031, 0), V2(0.038, 0.006), V2(0.038, 0.034), V2(0.031, 0.04)], 10, .iron, hi)
                m.pill(V3(x, 0.985, 0), V3(0.036, 0.030, 0.036), .iron, hi, n: 2, seg: 10)
            }
        }
        if l < 2 {
            for k in 0..<5 {
                let x = (Float(k) - 2) * 0.165
                m.beam(V3(x, 0.18, 0), V3(x, 0.55, 0), l == 0 ? 0.016 : 0.018, .iron, c)
            }
        }
    }
    /// the crossed barrier of Paris: a frame with a St Andrew's cross
    private static func crossed(_ m: Mesh, _ l: Int) {
        let c = V3(0.036, 0.034, 0.030), w: Float = 0.5
        func t(_ a: V3, _ b: V3, _ r: Float) { if l == 0 { m.tube([a, b], r, .iron, c, seg: 8) } else { m.beam(a, b, r * 1.8, .iron, c) } }
        for s in [Float(-1), 1] {
            t(V3(s * w, 0, 0), V3(s * w, 1.0, 0), 0.032)
            if l == 0 {
                m.lathe(
                    V3(s * w, 0, 0), [V2(0.080, 0), V2(0.080, 0.008), V2(0.044, 0.016), V2(0.040, 0.11), V2(0.032, 0.12)], 12, .iron, c)
                m.pill(V3(s * w, 1.03, 0), V3(0.044, 0.046, 0.044), .iron, c, n: 2, seg: 12)
            }
        }
        for y in l == 2 ? [Float(0.92)] : [0.92, 0.20] { t(V3(-w, y, 0), V3(w, y, 0), 0.024) }
        t(V3(-w, 0.20, 0), V3(w, 0.92, 0), 0.018)
        t(V3(-w, 0.92, 0), V3(w, 0.20, 0), 0.018)
        if l == 0 { m.pill(V3(0, 0.56, 0), V3(0.062, 0.062, 0.028), .iron, c, n: 2, seg: 14) }
    }
    /// a metre of fence for gardens and squares: upright bars with points, on a low stone base made by the ground
    private static func fence() -> Model {
        let c = V3(0.020, 0.040, 0.030), H: Float = 1.45
        func rails(_ m: Mesh) { for y in [Float(0.14), H - 0.18] { m.beam(V3(-0.5, y, 0), V3(0.5, y, 0), 0.034, .iron, c) } }
        var f = Kit.craft([11, 60, 170], shadow: 45) { m, l in
            rails(m)
            if l == 0 {
                for k in 0..<8 {
                    let x = -0.4375 + Float(k) * 0.125
                    m.lathe(
                        V3(x, 0, 0), [V2(0.009, 0), V2(0.009, H - 0.10), V2(0.020, H - 0.06), V2(0.012, H - 0.01), V2(0, H + 0.05)], 6,
                        .iron, c)
                }
                return
            }
            for s in [Float(1), -1] {
                m.quad(
                    V3(-0.5 * s, 0, 0), V3(0.5 * s, 0, 0), V3(0.5 * s, H + 0.04, 0), V3(-0.5 * s, H + 0.04, 0), .bars, c,
                    uv: (V2(s > 0 ? 0 : 1, 0), V2(s > 0 ? 1 : 0, 0), V2(s > 0 ? 1 : 0, H + 0.04), V2(s > 0 ? 0 : 1, H + 0.04)),
                    n: V3(0, 0, s))
            }
        }
        let t = Mesh()
        rails(t)
        for x in [Float(-0.375), -0.125, 0.125, 0.375] {
            t.quad(V3(x - 0.02, 0, 0), V3(x + 0.02, 0, 0), V3(x + 0.02, H, 0), V3(x - 0.02, H, 0), .iron, c, n: V3(0, 0, 1))
            t.quad(V3(x + 0.02, 0, 0), V3(x - 0.02, 0, 0), V3(x - 0.02, H, 0), V3(x + 0.02, H, 0), .iron, c, n: V3(0, 0, -1))
        }
        f.trace = t.geo()!
        f.soft = 3
        return f
    }
    /// a plain stone seat, a metre long
    private static func block() -> Model {
        Kit.craft([12, 40, 110], shadow: 30) { m, l in m.soft(V3(0, 0.22, 0), V3(0.5, 0.22, 0.5), l == 0 ? 0.02 : 0, .plain, concrete) }
    }
    /// a box of oak slats with a clipped bush; 1 x 1 m seen from above
    private static func planter(_ m: Mesh, _ l: Int) {
        let c = V3(0.20, 0.125, 0.070), g = V3(0.060, 0.125, 0.035)
        for s in 0..<4 {
            let a = Float(s) * .pi / 2, n = V3(sin(a), 0, cos(a)), u = V3(cos(a), 0, -sin(a))
            let k = l == 0 ? 5 : 1
            for i in 0..<k {
                let y0 = l == 2 ? 0 : 0.06 + Float(i) * 0.56 / Float(k), y1 = l == 2 ? 0.62 : y0 + 0.56 / Float(k) - (l == 0 ? 0.012 : 0)
                m.quad(
                    n * 0.48 - u * 0.48 + V3(0, y0, 0), n * 0.48 + u * 0.48 + V3(0, y0, 0), n * 0.48 + u * 0.48 + V3(0, y1, 0),
                    n * 0.48 - u * 0.48 + V3(0, y1, 0), .wood, c * (i % 2 == 0 ? 1 : 0.9), n: n)
            }
        }
        if l < 2 {
            for x in [Float(-0.48), 0.48] { for z in [Float(-0.48), 0.48] { m.box(V3(x, 0.33, z), V3(0.055, 0.66, 0.055), .iron, dark) } }
        }
        m.quad(
            V3(-0.47, 0.58, 0.47), V3(0.47, 0.58, 0.47), V3(0.47, 0.58, -0.47), V3(-0.47, 0.58, -0.47), .soil, V3(0.5, 0.45, 0.4),
            n: V3(0, 1, 0))
        // the bush: lumpy, darker inside, with loose leaves on it close up
        let n = [22, 11, 6][l], rows = [11, 6, 3][l]
        var r: [[V3]] = []
        for i in 0...rows {
            let v = Float(i) / Float(rows) * .pi, y = 0.96 - cos(v) * 0.42
            r.append(
                (0..<n).map { j in
                    let a = Float(j) / Float(n) * 2 * .pi,
                        q =
                            0.46 * pow(max(sin(v), 0), 0.55)
                            * (1 + (l < 2 ? 0.07 * sin(a * 5 + Float(i) * 1.7) + 0.05 * sin(a * 9 + Float(i) * 2.9) : 0))
                    return V3(cos(a) * q, y, -sin(a) * q)
                })
        }
        m.weave(r, .grass, wrap: true, uv: { i, j in V2(Float(j) / Float(n) * 1.4, Float(i) / Float(rows)) }) { i, j in
            (g * (0.75 + 0.35 * Float(i) / Float(rows)), 1)
        }
        if l == 0 {
            var d = RNG(77)
            for _ in 0..<240 {
                let a = d.r(0, 6.283), v = d.r(0.35, .pi * 0.98), q = 0.47 * pow(max(sin(v), 0), 0.55),
                    p = V3(cos(a) * q, 0.96 - cos(v) * 0.42, sin(a) * q), o = simd_normalize(V3(p.x, (p.y - 0.9) * 0.9, p.z)),
                    u = simd_normalize(simd_cross(o, V3(d.r(-1, 1), 1, d.r(-1, 1)))), w = simd_cross(u, o)
                let s = d.r(0.018, 0.034)
                m.quad(
                    p - u * s, p + o * s * 0.9 + w * s, p + u * s + o * s, p - w * s + o * s * 0.4, .plain, g * d.r(0.8, 1.7),
                    n: simd_normalize(o + V3(0, 0.5, 0)))
            }
        }
    }

    // MARK: putting them down
    /// where the light of a lamp of the plan is, its colour and how strong it shines. y: the ground there; nil where none is to be seen
    /// top: how high the wall is that carries it, for lamps down on the river bank: no lamp hangs higher than its wall, and one whose wall is too low stands on a mast of its own
    static func light(_ i: PlanItem, _ p: V2, _ y: Float, top: Float? = nil) -> (V3, V3)? {
        let k = i.sort & 7, old = i.sort >= 8, h = Float(i.size) / 100, d = headingVec(Float(i.turn) * .pi / 180),
            K = Float(clampf(Float(i.wide), 2000, 4500)), t = (K - 2000) / 2500, c = mix3(V3(1, 0.56, 0.24), V3(1, 0.86, 0.68), t)
        switch k {
        case 0 where mast(i, y, top): return (v3(p + d * 0.8, y + 4.5), c * 26)
        case 0:
            let H = min(h > 2.5 ? min(h, 9) : 5.2, (top ?? 99) - y - 0.7)
            return (v3(p + d * (old ? 0.62 : 0.92), y + H), c * (18 + H * 2.4))
        case 1:
            if old { return (v3(p, y + size(i) * (i.size >= 520 ? 5.65 : 4.65)), c * (i.size >= 520 ? 38 : 28)) }
            let H = max(h, 3.5)
            return (v3(p + d * (H > 6 ? 1.5 : 0.8), y + H), c * (12 + H * 4.4))
        case 2: return (v3(p, y + 3.7), c * 16)
        default: return nil
        }
    }
    static func mast(_ i: PlanItem, _ y: Float, _ top: Float?) -> Bool { i.level < 0 && i.sort & 7 == 0 && (top ?? -99) - y < 3.3 }
    /// the upper edge of the quay wall behind a lamp on the river bank
    static func wall(_ i: PlanItem, _ p: V2, _ lay: TownLay) -> Float? {
        if i.level >= 0 || i.sort & 7 != 0 { return nil }
        let d = headingVec(Float(i.turn) * .pi / 180), r = perp(d)
        var best: Float? = nil
        for s in [Float(0.3), 0.7, 1.2] {
            for o in [Float(0), -0.8, 0.8] {
                let q = p - d * s + r * o
                if let t = lay.top.find(q), lay.top.kind[t] != .open, lay.top.kind[t] != .water {
                    let h = lay.top.level(lay.top.y, t, q)
                    best = max(best ?? h, h)
                }
            }
        }
        return best
    }
    /// old posts come in two heights; how much each is stretched to that of the plan
    static func size(_ i: PlanItem) -> Float {
        let H: Float = i.size >= 520 ? 5.7 : 4.7
        return clampf(Float(i.size) / 100 / H, 0.86, 1.22)
    }

    func stand(_ t: PlanTile, _ h: TownHints, _ floor: TownFloor, _ C: TownKit, _ o: V2, _ put: (Int, V3, Float, V3, V3, Float) -> Void) {
        let G = floor.ground, lay = floor.lay, one = V3(1, 1, 1)
        func P(_ m: MM) -> V2 { V2(Float(m.x - t.lo.x) / 1000, Float(m.y - t.lo.y) / 1000) }
        // rails that stand across a strip for two-wheelers are racks to lock them to, drawn in the plan by both their sides: one hoop each, none where our bicycles bring their own
        let strips = t.items.filter { $0.kind == .slot }, rails = t.items.filter { $0.kind == .barrier && $0.sort != 2 }
        func rack(_ b: PlanItem) -> Int? {
            let p = P(b.p), v = headingVec(Float(b.turn) * .pi / 180)
            guard
                let s = strips.first(where: {
                    let q = p - P($0.p), u = headingVec(Float($0.turn) * .pi / 180)
                    return abs(simd_dot(q, u)) < Float($0.long) / 200 + 0.5 && abs(cross2(q, u)) < Float($0.wide) / 200 + 0.4
                        && abs(cross2(u, v)) > 0.4
                })
            else { return nil }
            if s.sort & 15 == 4 || s.sort & 15 == 5 { return 0 }
            return rails.contains { $0.id < b.id && $0.turn == b.turn && dist(P($0.p), p) < 0.5 } ? 0 : 1
        }
        for i in t.items {
            let p = P(i.p), low = i.level < 0
            var d = RNG(UInt64(i.id) &* 2 &+ 1)
            if i.id < TownRim.id && h.skip.contains(i.id) { continue }
            guard p.x >= 0, p.y >= 0, p.x < 256, p.y < 256, let y = lay.at(p, i.level) ?? lay.stand(p)?.0 else { continue }
            let yaw = Float(i.turn) * .pi / 180, w = Float(i.wide) / 100, L = Float(i.long) / 100, at = v3(p, y), g = lay.what(p),
                u = headingVec(yaw), side = yaw + .pi / 2
            func own(_ k: Kind, _ q: V3, _ a: Float, _ s: V3 = V3(1, 1, 1), _ c: V3 = V3(1, 1, 1)) { put(self[k], q, a, s, c, d.f()) }
            switch i.kind {
            case .tree:
                let (m, tall, tint) = tree(i.sort, C, &d), s = clampf(Float(i.size) / 100 / tall, 0.45, 1.75)
                let q0 = d.r(0.95, 1.06), hue = V3(d.r(0.94, 1.12), 1, d.r(0.86, 1.06)), col: V3 = tint * hue, lum = d.r(0.90, 1.08)
                put(m, at - V3(0, 0.02, 0), yaw, V3(s, s * q0, s), col * lum, d.f())
                G.post(p, clampf(w / 2, 0.10, 0.45), low: low)
                if !low, let g = g, i.id < TownRim.id, g == .walk || g == .square || g == .mixed || g == .isle {
                    own(.grate, at + V3(0, 0.004, 0), yaw)
                }
            case .lamp:
                let k = i.sort & 7, old = i.sort >= 8, H = Float(i.size) / 100, wall = TownThings.wall(i, p, lay)
                guard let l = TownThings.light(i, p, y, top: wall) else {
                    if k == 3 || k == 4 { own(.spot, at, yaw) }
                    continue
                }
                if TownThings.mast(i, y, wall) {
                    own(.mastLow, at, yaw)
                    G.post(p, 0.11, low: low)
                } else if k == 0 {
                    own(old ? .wallOld : .wallNew, V3(p.x, l.0.y, p.y), yaw)
                } else if k == 1 {
                    if old {
                        let s = TownThings.size(i)
                        put(C.lamps[i.size >= 520 ? 1 : 0], at, yaw, V3(1, s, 1), one, d.f())
                    } else {
                        let e = TownThings.masts.min { abs($0.1 - H) < abs($1.1 - H) }!
                        own(
                            H >= 8 && L >= 2 ? .mastTwin : e.0, at, yaw,
                            V3(1, clampf(max(H, 3.5) / (H >= 8 && L >= 2 ? 10 : e.1), 0.75, 1.3), 1))
                    }
                    G.post(p, old ? 0.17 : 0.11, low: low)
                }
            case .bench:
                put(C.bench, at, side, one, one, d.f())
                let q = u * 0.8
                G.line(p - q, p + q, y + 0.8, low: low)
            case .signal:
                if i.sort & 1 != 0 { own(.signal, at - V3(0, 0.13, 0), yaw) }
                if let w = h.look[i.id] { own(.walker, at, w) } else if i.sort & 1 == 0 { own(.signal, at - V3(0, 0.13, 0), yaw) }
                G.post(p, 0.09, low: low)
            case .post:
                let r = clampf(w / 2, 0.04, 0.6)
                switch i.sort {
                case 1: own(.heavy, at, yaw, V3(r / 0.17, 1, r / 0.17))
                case 2: own(.square, at, yaw, V3(r * 2, clampf(r * 2.4, 0.5, 1), r * 2))
                case 3: own(.round, at, yaw, V3(r * 2, 1.1, r * 2))
                default: own(.post, at, yaw)
                }
                G.post(p, r, low: low)
            case .barrier:
                let long = max(L, 0.4), one = i.sort == 2 ? nil : rack(i)
                if one == 0 { continue }
                if i.sort == 2 || one == 1 {
                    own(.hoop, at, yaw, V3(1, 1, clampf(long / 0.72, 0.7, 1.5)))
                } else {
                    let k: Kind = i.sort == 1 ? .crossed : .rail, n = max(1, Int((long / 1.5).rounded())), s = long / Float(n)
                    for j in 0..<n {
                        let q = p + u * ((Float(j) + 0.5) * s - long / 2)
                        own(k, v3(q, lay.at(q, i.level) ?? y), side, V3(s, 1, 1))
                    }
                }
                G.line(p - u * long / 2, p + u * long / 2, y + 1, low: low)
            case .bin:
                own(.bin, at, yaw + (g == .open ? 0 : .pi))
                G.post(p, 0.25, low: low)
            case .planter:
                own(.planter, at, side, V3(max(L, 0.6), clampf((L + w) / 2, 0.7, 1.15), max(w, 0.4)))
                let q = u * max(L / 2 - w / 2, 0)
                G.line(p - q, p + q, y + 1.2, low: low)
                G.post(p, max(w, 0.4) / 2, low: low)
            case .stone:
                own(.stone, at, yaw)
                G.post(p, 0.14, low: low)
            case .slot:
                let k = i.sort & 15, long = max(L, 1.2)
                if k == 4 || k == 5 {
                    // two places to a piece; a row is seldom full, and an empty rack shows its bare hoops
                    let n = max(1, Int(long / 1.45)), full = n == 1 ? 1 : d.r(0.35, 1)
                    for j in 0..<n {
                        let q = p + u * ((Float(j) + 0.5) * long / Float(n) - long / 2), b = floor.lay.stand(q)?.0 ?? y
                        if d.f() < full {
                            put(C.bikes, v3(q, b), side, one, one, d.f())
                            G.line(q - u * 0.6, q + u * 0.6, y + 0.8)
                        } else {
                            let r = perp(u) * 0.36
                            for s in [Float(-0.6), 0.6] {
                                own(.hoop, v3(q + u * s, b), side)
                                G.line(q + u * s - r, q + u * s + r, y + 0.8)
                            }
                        }
                    }
                } else if k == 9 {
                    for s in [Float(-0.8), 0, 0.8] {
                        let q = p + u * s * 1.6
                        own(.bench, v3(q, y), side, V3(1.15, 3.2, 1.0), V3(0.10, 0.22, 0.15))
                        G.post(q, 0.6)
                    }
                }
            case .mouth: mouth(p, u, max(L, 2), max(w, 1.4), y, floor)
            }
        }
        for l in t.lines where l.p.count > 1 {
            // Quay parapets come from the open edges of the upper sheet.
            let terrace = h.extended && l.kind == .parapet && l.step > 0 && l.p.allSatisfy { $0.y > 700_000 }
            if !terrace && l.kind != .wall && l.kind != .fence { continue }
            let q = l.p.map(P)
            for i in 0..<(l.closed ? q.count : q.count - 1) {
                let j = (i + 1) % q.count
                let levels = h.extended && l.y.count == q.count ? V2(Float(l.y[i]), Float(l.y[j])) / 100 : nil
                let b = l.boundary.map { FrontSurvey.book[$0] }
                border(
                    q[i], q[j], b.map { $0.boundary == .blind } ?? (l.kind == .wall), floor, put, levels: levels,
                    drop: terrace ? Float(l.step) / 100 : 0, observation: b)
            }
        }
    }

    /// stairs down to the metro or a car park: the ground is left open there, the steps go down four metres into the dark
    private func mouth(_ p: V2, _ u: V2, _ L: Float, _ W: Float, _ y: Float, _ f: TownFloor) {
        let r = perp(u), m = f.base, c = TownFloor.stone * 0.9, a = L / 2, b = W / 2, iron = V3(0.024, 0.060, 0.044)
        func at(_ s: Float, _ o: Float) -> V2 { p + u * s + r * o }
        func Y(_ s: Float, _ o: Float) -> Float { f.lay.stand(at(s, o))?.0 ?? y }
        let n = max(4, Int((L - 0.5) / 0.30)), run = (L - 0.5) / Float(n), h: Float = 0.165
        for k in 0..<n {
            let s0 = -a + 0.25 + Float(k) * run, top = y - Float(k) * h, dim = max(0.05, 1 - Float(k) * 0.055)
            m.quad(
                v3(at(s0, -b), top), v3(at(s0, b), top), v3(at(s0 + run, b), top), v3(at(s0 + run, -b), top), .slabs,
                V3(0.9, 0.88, 0.84) * dim, n: V3(0, 1, 0))
            m.wall(at(s0 + run, -b), at(s0 + run, b), top - h, top - h, top, top, out: u, .slabs, V3(0.7, 0.68, 0.64) * dim)
        }
        let deep = y - Float(n) * h
        for (A, B, o) in [(at(-a, -b), at(a, -b), r), (at(a, b), at(-a, b), -r), (at(a, -b), at(a, b), -u)] {
            m.wall(A, B, deep, deep, y + 0.02, y + 0.02, out: o, .tile, V3(0.72, 0.72, 0.70))
        }
        // a plinth of dressed stone with a cast-iron balustrade on three sides: posts on feet, a broad hand rail, bars between two rails, a ring in every bay
        let w: Float = 0.17, tall: Float = 0.36, light = V3(0.040, 0.092, 0.066)
        func bar(_ p: V2, _ q: V2, _ y0: Float, _ y1: Float, _ t: Float) {
            let n = perp(norm(q - p)) * t
            for g in [n, -n] { m.wall(p + g, q + g, y + y0, y + y0, y + y1, y + y1, out: norm(g), .iron, iron) }
            m.quad(v3(p - n, y + y1), v3(q - n, y + y1), v3(q + n, y + y1), v3(p + n, y + y1), .iron, light, n: V3(0, 1, 0))
        }
        for (A0, B0, ea, eb) in [(at(-a, -b), at(a, -b), Float(0), w), (at(a, -b), at(a, b), w, w), (at(a, b), at(-a, b), w, Float(0))] {
            let d = norm(B0 - A0), q = perp(d) * w, A = A0 - d * ea, B = B0 + d * eb, y0 = y - 0.25, y1 = y + tall
            for (g, k) in [(q, Float(1)), (-q, -1)] {
                m.wall(A + g, B + g, y0, y0, y1 - 0.07, y1 - 0.07, out: norm(g), .ashlar, c)
                m.wall(A + g * 1.18, B + g * 1.18, y1 - 0.07, y1 - 0.07, y1, y1, out: norm(g), .plain, c * 1.04)
                _ = k
            }
            m.quad(v3(A - q * 1.18, y1), v3(B - q * 1.18, y1), v3(B + q * 1.18, y1), v3(A + q * 1.18, y1), .plain, c * 1.05, n: V3(0, 1, 0))
            for (e, o) in [(A, -d), (B, d)] { m.wall(e - perp(o) * w, e + perp(o) * w, y0, y0, y1, y1, out: o, .plain, c) }
            f.ground.line(A0, B0, y + 1.3)
            bar(A0, B0, tall + 0.80, tall + 0.85, 0.040)
            bar(A0, B0, tall + 0.66, tall + 0.69, 0.014)
            bar(A0, B0, tall + 0.08, tall + 0.115, 0.016)
            let L = dist(A0, B0), n = max(1, Int((L / 1.15).rounded())), step = L / Float(n)
            for j in 0...n {
                let e = mix2(A0, B0, Float(j) / Float(n))
                m.lathe(
                    v3(e, y + tall), [V2(0.060, 0), V2(0.060, 0.03), V2(0.036, 0.06), V2(0.028, 0.40), V2(0.036, 0.74), V2(0.044, 0.80)], 8,
                    .iron, iron)
                m.pill(v3(e, y + tall + 0.90), V3(0.045, 0.055, 0.045), .iron, light, n: 2, seg: 8)
                if j == n { break }
                let nb = max(2, Int(step / 0.145))
                for i in 1..<nb {
                    let v = e + d * (step * Float(i) / Float(nb))
                    m.beam(v3(v, y + tall + 0.10), v3(v, y + tall + 0.67), 0.016, .iron, iron)
                }
                let h = e + d * (step / 2)
                for s in 0..<16 {
                    let t0 = Float(s) * .pi / 8, t1 = t0 + .pi / 8, R: Float = 0.050
                    m.beam(
                        v3(h + d * (cos(t0) * R), y + tall + 0.745 + sin(t0) * R),
                        v3(h + d * (cos(t1) * R), y + tall + 0.745 + sin(t1) * R), 0.013, .iron, light)
                }
            }
        }
        // the folding gate at the head of the steps is shut: nothing to visit down there
        let g = -a + 0.06, bars = max(6, Int(W / 0.13))
        f.ground.line(at(g, -b), at(g, b), y + 1.9)
        for z in [Float(0.10), 1.05, 1.80] { m.beam(v3(at(g, -b), y + z), v3(at(g, b), y + z), 0.035, .iron, iron) }
        for j in 1..<bars {
            let e = at(g, -b + W * Float(j) / Float(bars))
            m.beam(v3(e, y + 0.06), v3(e, y + 1.80), 0.020, .iron, iron)
        }
        // two standards with globes and a beam between them that carries the light
        for s in [-b, b] {
            let e = at(-a, s)
            m.lathe(
                v3(e, y),
                [
                    V2(0.17, 0), V2(0.17, 0.10), V2(0.13, 0.16), V2(0.12, 0.50), V2(0.085, 0.58), V2(0.060, 1.10), V2(0.052, 2.55),
                    V2(0.085, 2.62), V2(0.085, 2.68), V2(0.050, 2.74), V2(0.060, 2.86)
                ], 12, .iron, iron)
            m.lathe(v3(e, y + 1.10), [V2(0.060, 0), V2(0.085, 0.03), V2(0.085, 0.07), V2(0.057, 0.10)], 12, .iron, light)
            m.pill(v3(e, y + 3.02), V3(0.17, 0.19, 0.17), .lamp, V3(0.9, 0.62, 0.34), n: 2, seg: 32)
        }
        let N = 10
        for z in [Float(2.30), 2.52] {
            for j in 0..<N {
                let t0 = Float(j) / Float(N), t1 = Float(j + 1) / Float(N), h0 = z + 0.22 * sin(t0 * .pi), h1 = z + 0.22 * sin(t1 * .pi)
                m.beam(v3(at(-a, -b + W * t0), y + h0), v3(at(-a, -b + W * t1), y + h1), 0.045, .iron, iron)
                if z < 2.4 && j > 0 { m.beam(v3(at(-a, -b + W * t0), y + h0), v3(at(-a, -b + W * t0), y + h0 + 0.22), 0.022, .iron, light) }
            }
        }
        _ = Y
    }

    /// garden walls and fences, cut to pieces of this square
    private func border(
        _ a: V2, _ b: V2, _ solid: Bool, _ f: TownFloor, _ put: (Int, V3, Float, V3, V3, Float) -> Void,
        levels: V2?, drop: Float, observation: FrontSurvey?
    ) {
        let L = dist(a, b)
        if L < 0.05 { return }
        // Only the old one-metre fence model needs a joint at every metre.
        // The measured grille repeats in UV space across a full masonry section.
        let section: Float = (solid || observation != nil) ? 3 : 1
        let u = (b - a) / L, r = perp(u), n = max(1, Int((L / section).rounded(.up))), s = L / Float(n), m = f.base,
            yaw = atan2(-u.y, u.x), w: Float = solid ? 0.17 : 0.13
        for k in 0..<n {
            let p = a + u * (Float(k) * s), q = p + u * s, c = (p + q) / 2
            if c.x < -4 || c.y < -4 || c.x > 260 || c.y > 260 { continue }
            // Both squares use the same end heights, even across a kerb or tile seam.
            func level(_ p: V2, _ i: Int) -> Float? {
                if let v = levels { return mix(v.x, v.y, Float(i) / Float(n)) }
                return f.lay.stand(p)?.0 ?? f.lay.stand(c)?.0
            }
            guard let y0 = level(p, k), let y1 = level(q, k + 1) else { continue }
            let obstacle = observation.map { ($0.height ?? 0) + ($0.rail ?? 0) } ?? (drop > 0 ? 1.05 : (solid ? 2.2 : 1.7))
            f.ground.line(p, q, max(y0, y1) + obstacle)
            if c.x < 0 || c.y < 0 || c.x >= 256 || c.y >= 256 { continue }
            let material: M = observation?.wall?.material ?? (solid ? .ashlar : .plain)
            let saved = m.wind
            if observation != nil { m.wind = -1 }
            defer { m.wind = saved }
            let h: Float = observation?.height ?? (drop > 0 ? 1 : (solid ? 2.05 : 0.32)),
                col = observation?.colour.map { TownFront.tint($0, material) } ?? (solid ? TownFloor.stone * 0.96 : TownFloor.cap * 0.88)
            m.wall(p - r * w, q - r * w, y0 - drop - 0.4, y1 - drop - 0.4, y0 + h, y1 + h, out: -r, material, col)
            m.wall(q + r * w, p + r * w, y1 - drop - 0.4, y0 - drop - 0.4, y1 + h, y0 + h, out: r, material, col)
            let v = w + (solid ? 0.05 : 0.02), t: Float = solid ? 0.10 : 0.03
            for (e, g, o) in [(p - r * v, q - r * v, -r), (q + r * v, p + r * v, r)] {
                let ya = e == p - r * v ? y0 : y1, yb = ya == y0 ? y1 : y0
                m.wall(e, g, ya + h, yb + h, ya + h + t, yb + h + t, out: o, .plain, TownFloor.cap)
            }
            m.quad(
                v3(p - r * v, y0 + h + t), v3(q - r * v, y1 + h + t), v3(q + r * v, y1 + h + t), v3(p + r * v, y0 + h + t), .plain,
                TownFloor.cap, n: V3(0, 1, 0))
            let end: M = observation == nil ? .plain : material
            if k == 0 { m.wall(p + r * w, p - r * w, y0 - drop - 0.4, y0 - drop - 0.4, y0 + h, y0 + h, out: -u, end, col) }
            if k == n - 1 { m.wall(q - r * w, q + r * w, y1 - drop - 0.4, y1 - drop - 0.4, y1 + h, y1 + h, out: u, end, col) }
            if solid || drop > 0 { continue }
            if levels == nil && observation == nil {
                put(self[.fence], v3(c, (y0 + y1) / 2 + h + 0.02), yaw, V3(s, 1, 1), V3(1, 1, 1), 0.5)
                continue
            }
            let l = y0 + h + t, b = y1 + h + t, iron = V3(0.020, 0.040, 0.030)
            let rail = observation?.rail ?? 1.49, repeatX: Float = observation == nil ? 1 : s
            if observation?.boundary == .hedge {
                // Green core between the two iron faces, seated on the cap.
                let d = r * 0.075
                for sign: Float in [-1, 1] {
                    m.wall(p + sign * d, q + sign * d, l, b, l + rail - 0.1, b + rail - 0.1, out: r * sign, .grass, V3(0.16, 0.31, 0.11))
                }
                m.quad(
                    v3(p + d, l + rail - 0.1), v3(q + d, b + rail - 0.1), v3(q - d, b + rail - 0.1), v3(p - d, l + rail - 0.1), .grass,
                    V3(0.16, 0.31, 0.11), n: V3(0, 1, 0))
            }
            for z: Float in [0.14, observation == nil ? 1.27 : rail - 0.12] {
                m.beam(v3(p, l + z), v3(q, b + z), 0.034, .iron, iron)
            }
            for sign: Float in [1, -1] {
                let gap = observation?.boundary == .hedge ? r * sign * 0.09 : V2.zero
                let a = (sign > 0 ? p : q) + gap, e = (sign > 0 ? q : p) + gap, x = sign > 0 ? l : b, y = sign > 0 ? b : l
                m.quad(
                    v3(a, x), v3(e, y), v3(e, y + rail), v3(a, x + rail), .bars, iron,
                    uv: (V2(0, 0), V2(repeatX, 0), V2(repeatX, rail), V2(0, rail)), n: v3(r * sign, 0))
            }
        }
    }
}

import Foundation
import simd

/// One floor of a house. head: 0 plain opening, 1 flat frame, 2 frame with a cornice on brackets, 3 pediment, 4 arched pediment, 5 brick or stone arch with a keystone
struct Storey {
    // balcony: 0 none, 1 rail in the opening, 2 along the whole front, 3 one for each window, 4 one for the middle windows
    var h: Float, ow: Float, oh: Float, sill: Float, head = 1, balcony = 0, shutters = 0, wall: M? = nil, band: Float = 0
    var kind: Int { oh > 2.15 ? 0 : (oh > 1.75 ? 1 : (oh > 1.35 ? 2 : 3)) }
}
enum Cell { case shop(String, Float), door(Float, Int), gate(Float), vent(Float) }
/// Everything that makes one house itself.
struct House {
    var W: Float, gh: Float, floors: [Storey], bays: Int, wall: M = .ashlar, col = V3(0.80, 0.77, 0.71), trim: V3? = nil,
        grime: Float = 0.4, off: Float = 0, cells: [Cell] = [], number = 0
    var rail = 1, frame = V3(0.62, 0.60, 0.55), shut = V3(0.44, 0.47, 0.47), cornice = 1, quoins = 0, pilaster = false, oriel = false,
        side: Float = 0.36  // side: wall left of the first and right of the last thing at street level
    var mans: Float = 3.0, pitch: Float = 1.35, slate = false, dormer = 0, dormerEvery = 1, stacks = 2, pipeAt: Float = -1,
        doorCol = V3(0.03, 0.07, 0.05), stone0: M? = nil
}

/// Parts that are repeated along the modelled street: windows in several states, shutters, ironwork.
final class HouseKit {
    let world: World
    var win: [[Int]] = [], guardRail: [Int] = [], balcony: [Int] = [], ends: [Int] = [], shutOpen: [Int] = [], shutHalf: [Int] = [],
        shutClosed: [Int] = [], box: [Int] = [], aerial: [Int] = [], pipe = 0, foot = 0
    static let sizes: [V2] = [V2(1.16, 2.35), V2(1.10, 1.95), V2(1.04, 1.55), V2(0.86, 1.15)]
    init(_ w: World) {
        world = w
        build()
    }
    private func three(_ d: [Float], shadow: Float = 120, cast: Int = 0, _ f: (Mesh, Int) -> Void) -> Int {
        world.add(
            Model(
                lods: (0..<d.count).map {
                    let m = Mesh()
                    f(m, $0)
                    return m.geo()!
                }, dist: d, shadow: shadow, cast: cast))
    }
    /// a pair of casements. leaf angles left and right; 0 is shut
    private func casements(_ m: Mesh, _ l: Int, _ w: Float, _ h: Float, _ a0: Float, _ a1: Float, bars: Int, net: Int) {
        let z: Float = -0.20, f: Float = 0.045, c = V3(1, 1, 1), hw = w / 2, up = h > 2.2 ? h * 0.20 : 0, H = h - up
        m.tint = 1
        m.ao = 0.9
        for s in [Float(-1), 1] {
            let a = s < 0 ? -hw : hw - f
            m.bx(a, a + f, 0, h, z - 0.05, z + 0.025, .wood, c)
        }
        m.bx(-hw, hw, h - f, h, z - 0.05, z + 0.025, .wood, c)
        m.bx(-hw, hw, 0, 0.05, z - 0.05, z + 0.045, .wood, c)
        if up > 0 { m.bx(-hw + f, hw - f, H - 0.03, H + 0.045, z - 0.05, z + 0.035, .wood, c) }
        func uv(_ x: Float, _ y: Float) -> V2 { V2((x + 1.375) / 2.75, (y + 0.25) / 3.15) }
        func glass(_ x0: Float, _ x1: Float, _ y0: Float, _ y1: Float, _ zz: Float, _ t: V2) {
            m.tint = 0
            m.quad(
                V3(x0, y0, zz), V3(x1, y0, zz), V3(x1, y1, zz), V3(x0, y1, zz), .window, V3(t.x, t.y, 0.3),
                uv: (uv(x0, y0), uv(x1, y0), uv(x1, y1), uv(x0, y1)))
            m.tint = 1
        }
        var g = RNG(UInt64(w * 100 + h * 1000))
        if up > 0 {
            for s in [Float(-1), 1] {
                glass(s < 0 ? -hw + f : 0.02, s < 0 ? -0.02 : hw - f, H + 0.045, h - f, z - 0.01, V2(g.r(0.2, 0.8), g.r(0.2, 0.8)))
            }
            m.bx(-0.02, 0.02, H + 0.04, h - f, z - 0.02, z + 0.015, .wood, c)
        }
        for (s, an) in [(Float(-1), a0), (1, a1)] {
            let lw = hw - f - 0.004
            if an == 0 || l == 2 {
                let x0 = s < 0 ? -hw + f : 0.004, x1 = s < 0 ? -0.004 : hw - f, st: Float = 0.052
                let ph: Float = (H - 0.085) / Float(bars + 1),
                    ys: [Float] = (0...(bars + 1)).map { (k: Int) -> Float in 0.055 + ph * Float(k) }
                for i in 0...bars { glass(x0 + st, x1 - st, ys[i], ys[i + 1], z - 0.012, V2(g.r(0.1, 0.9), g.r(0.1, 0.9))) }
                if l < 2 {
                    m.bx(x0, x0 + st, 0.05, H - 0.03, z - 0.03, z + 0.012, .wood, c)
                    m.bx(x1 - st, x1, 0.05, H - 0.03, z - 0.03, z + 0.012, .wood, c)
                    m.bx(x0 + st, x1 - st, 0.05, 0.14, z - 0.03, z + 0.014, .wood, c)
                    m.bx(x0 + st, x1 - st, H - 0.085, H - 0.03, z - 0.03, z + 0.012, .wood, c)
                    for i in 1..<(bars + 1) { m.bx(x0 + st, x1 - st, ys[i] - 0.012, ys[i] + 0.012, z - 0.02, z + 0.006, .wood, c) }
                } else {
                    m.face(x0, x0 + st, 0.05, H, z, .wood, c)
                    m.face(x1 - st, x1, 0.05, H, z, .wood, c)
                    for i in 1..<(bars + 1) { m.face(x0, x1, ys[i] - 0.015, ys[i] + 0.015, z, .wood, c) }
                }
            } else {
                let t = Mesh()
                t.tint = 1
                let st: Float = 0.052
                t.bx(0, st, 0, H - 0.09, -0.02, 0.02, .wood, c, back: true)
                t.bx(lw - st, lw, 0, H - 0.09, -0.02, 0.02, .wood, c, back: true)
                t.bx(st, lw - st, 0, 0.09, -0.02, 0.02, .wood, c, back: true)
                t.bx(st, lw - st, H - 0.15, H - 0.09, -0.02, 0.02, .wood, c, back: true)
                for i in 1..<(bars + 1) {
                    let y = (H - 0.09) * Float(i) / Float(bars + 1)
                    t.bx(st, lw - st, y - 0.012, y + 0.012, -0.012, 0.012, .wood, c, back: true)
                }
                t.tint = 0
                for f2 in [Float(1), -1] {
                    let p = [V3(st, 0.09, 0), V3(lw - st, 0.09, 0), V3(lw - st, H - 0.15, 0), V3(st, H - 0.15, 0)]
                    f2 > 0
                        ? t.quad(p[0], p[1], p[2], p[3], .glassWin, V3(0.05, 0.055, 0.06))
                        : t.quad(p[1], p[0], p[3], p[2], .glassWin, V3(0.05, 0.055, 0.06))
                }
                var M4 = simd_float4x4(translationQuat: V3(s * (hw - f), 0.055, z), simd_quatf(angle: s < 0 ? an : -an, axis: V3(0, 1, 0)))
                if s > 0 { M4 = M4 * simd_float4x4(translationQuat: V3(-lw, 0, 0), simd_quatf(angle: 0, axis: V3(0, 1, 0))) }
                m.append(t, M4)
            }
        }
        if l < 2 && (a0 == 0 || a1 == 0) {
            m.bx(-0.03, 0.03, 0.05, H - 0.03, z + 0.008, z + 0.026, .wood, c)
            m.tint = 0
            m.bx(-0.010, 0.010, 0.62, 0.74, z + 0.026, z + 0.05, .gold, Fit.brass)
        }
        if a0 != 0 || a1 != 0 {
            m.tint = 0
            m.ao = 0.55
            let zb: Float = -0.62, wc = V3(0.62, 0.60, 0.55)
            m.quad(V3(-hw, 0, z), V3(-hw, 0, zb), V3(-hw, h, zb), V3(-hw, h, z), .flat, wc)
            m.quad(V3(hw, 0, zb), V3(hw, 0, z), V3(hw, h, z), V3(hw, h, zb), .flat, wc)
            m.quad(V3(-hw, h, z), V3(-hw, h, zb), V3(hw, h, zb), V3(hw, h, z), .flat, wc)
            m.ao = 1
            m.quad(
                V3(-hw, 0, zb), V3(hw, 0, zb), V3(hw, h, zb), V3(-hw, h, zb), .window, V3(0.5, 0.5, 0),
                uv: (uv(-hw, 0), uv(hw, 0), uv(hw, h), uv(-hw, h)))
            if net > 0 { for s in [Float(-1), 1] where s < 0 || net > 1 { HouseKit.net(m, l, s, hw, h, z) } }
        }
        m.ao = 1
        m.tint = 0
    }
    /// a net curtain drawn to one side, in folds that widen towards the hem
    private static func net(_ m: Mesh, _ l: Int, _ s: Float, _ hw: Float, _ h: Float, _ z: Float) {
        let n = l == 0 ? 36 : 9, R = l == 0 ? 3 : 1, c = V3(0.80, 0.77, 0.70)
        var rows: [[V3]] = [], fold: [Float] = []
        let ks: [Int] = s < 0 ? Array(0...n) : Array((0...n).reversed())
        for k in ks { fold.append(sin(Float(k) / Float(n) * 34)) }
        for j in 0...R {
            let y: Float = 0.06 + (h - 0.1) * Float(j) / Float(R), low: Float = 1 - y / h
            var row: [V3] = []
            for k in ks {
                let t = Float(k) / Float(n), x: Float = s * (hw - 0.02 - t * (hw * (0.55 + 0.25 * low))),
                    d: Float = sin(t * 34) * 0.022 + low * low * 0.10 * sin(t * 3)
                row.append(V3(x, y, z - 0.10 + d))
            }
            rows.append(row)
        }
        m.weave(rows, .canvas, wrap: false, uv: { V2(Float($1) * 0.03, Float($0) * 0.45) }) { _, k in (c, 0.82 + 0.18 * fold[k]) }
    }
    /// louvred shutter leaf from x0 to x1
    private func louvre(_ m: Mesh, _ l: Int, _ x0: Float, _ x1: Float, _ h: Float, solid: Float) {
        let c = V3(1, 1, 1), f: Float = 0.055
        if l == 2 {
            m.bx(x0, x1, 0, h, -0.018, 0.018, .wood, c * 0.85)
            return
        }
        m.bx(x0, x0 + f, 0, h, -0.018, 0.018, .wood, c, back: true)
        m.bx(x1 - f, x1, 0, h, -0.018, 0.018, .wood, c, back: true)
        for y in [Float(0), h * 0.47, h - 0.08] { m.bx(x0 + f, x1 - f, y, y + 0.08, -0.018, 0.018, .wood, c, back: true) }
        let from = solid * h * 0.47
        if solid > 0 { m.bx(x0 + f, x1 - f, 0.08, h * 0.47, -0.010, 0.010, .wood, c * 0.96, back: true) }
        let n = l == 0 ? 26 : 13
        for k in 0..<n {
            let y = 0.08 + (h - 0.16) * (Float(k) + 0.5) / Float(n), d = (h - 0.16) / Float(n) * 0.5
            if y < from { continue }
            m.ao = 0.8
            m.quad(
                V3(x0 + f, y - d, 0.014), V3(x1 - f, y - d, 0.014), V3(x1 - f, y + d * 1.1, -0.012), V3(x0 + f, y + d * 1.1, -0.012), .wood,
                c, col2: c * 0.72)
            if l == 0 {
                m.quad(
                    V3(x1 - f, y - d, 0.012), V3(x0 + f, y - d, 0.012), V3(x0 + f, y + d * 1.1, -0.014), V3(x1 - f, y + d * 1.1, -0.014),
                    .wood, c * 0.7)
            }
        }
        m.ao = 1
    }
    /// wrought iron, w wide and h high at depth z. Five patterns of different times
    static func ironwork(
        _ m: Mesh, _ l: Int, _ p: Int, _ w: Float, _ h: Float, _ z: Float, belly: Float = 0, y0: Float = 0.06, fine f: Int = 1
    ) {  // fine 2: for the grille of a front door, seen from arm's length
        let c = Fit.iron, hw = w / 2, X = V3(1, 0, 0), Y = V3(0, 1, 0), sg = l == 0 ? (f > 1 ? 9 : 4) : 3, e: Float = f > 1 ? 2.3 : 3,
            q = l == 0 ? 1 : 0
        func B(_ y: Float) -> Float { z + belly * pow(max(sin(clampf(1 - (y - y0) / (h - y0), 0, 1) * 2.6), 0), 1.5) }
        func path(_ a: [V3], _ r: V2) { m.bar(a.map { V3($0.x, $0.y, B($0.y)) }, .iron, c, e: e, seg: sg) { _ in r } }
        func stick(_ x: Float, _ a: Float, _ b: Float, _ t: Float = 0.013) {
            if belly > 0 {
                path((0...(l == 0 ? 7 : 4)).map { V3(x, mix(a, b, Float($0) / Float(l == 0 ? 7 : 4)), 0) }, V2(t / 2, t / 2))
            } else {
                m.beam(V3(x, a, z), V3(x, b, z), t, .iron, c)
            }
        }
        m.bx(-hw, hw, h - 0.012, h + 0.020, z - 0.026, z + 0.026, .iron, c, back: true)
        m.bx(-hw, hw, y0, y0 + 0.018, z - 0.010, z + 0.010, .iron, c, back: true)
        if l == 2 {
            m.quad(
                V3(-hw, y0, z), V3(hw, y0, z), V3(hw, h, z), V3(-hw, h, z), .rail, c * 1.6,
                uv: (V2(-hw / 2 + 0.5, 0.97), V2(hw / 2 + 0.5, 0.97), V2(hw / 2 + 0.5, 0.05), V2(-hw / 2 + 0.5, 0.05)))
            return
        }
        let H = h - y0
        switch p {
        case 0:
            let n = max(2, Int((w / 0.115).rounded()))
            for i in 0..<n { stick(-hw + w * (Float(i) + 0.5) / Float(n), y0, h - 0.14) }
            m.bx(-hw, hw, h - 0.145, h - 0.130, z - 0.008, z + 0.008, .iron, c, back: true)
            let k = max(2, Int((w / 0.13).rounded()))
            for i in 0..<k {
                let o = V3(-hw + w * (Float(i) + 0.5) / Float(k), h - 0.072, 0)
                path(
                    (0...(l == 0 ? 12 * f : 6)).map {
                        let t = Float($0) / Float(l == 0 ? 12 * f : 6) * 6.283
                        return o + X * (cos(t) * 0.050) + Y * (sin(t) * 0.050)
                    }, V2(0.005, 0.006))
            }
        case 1:
            let n = max(1, Int((w / 0.52).rounded())), cw = w / Float(n)
            for i in 0..<n {
                let cx = -hw + cw * (Float(i) + 0.5), s14 = l == 0 ? (f > 1 ? 48 : 19) : 11
                for s in [Float(-1), 1] {
                    let k = s * cw * 0.46
                    path(Craft.spiral(V3(cx + k * 0.50, y0 + H * 0.27, 0), X * s, Y, H * 0.20, H * 0.05, -1.7, 4.4, s14), V2(0.0065, 0.007))
                    path(
                        Craft.spiral(V3(cx + k * 0.50, y0 + H * 0.70, 0), X * s, -Y, H * 0.17, H * 0.045, -1.7, 4.4, s14), V2(0.0065, 0.007)
                    )
                    path(
                        Craft.curve(
                            [
                                V3(cx + k * 0.42, y0 + H * 0.08, 0), V3(cx + k * 0.05, y0 + H * 0.36, 0),
                                V3(cx + k * 0.10, y0 + H * 0.62, 0), V3(cx + k * 0.44, y0 + H * 0.86, 0)
                            ], l == 0 ? 8 * f : 4), V2(0.0065, 0.007))
                    stick(cx + s * cw * 0.5, y0, h, 0.014)
                }
                if l == 0 {
                    m.lathe(
                        V3(cx, y0 + H * 0.49, z - 0.012), [V2(0.001, 0), V2(0.030, 0.004), V2(0.022, 0.020), V2(0.001, 0.026)], 7, .iron, c)
                }
            }
        case 2:
            let n = max(2, Int((w / 0.125).rounded()))
            for i in 0..<n { stick(-hw + w * (Float(i) + 0.5) / Float(n), y0, h, 0.012) }
            let k = max(1, Int((w / 0.62).rounded()))
            for i in 0..<k {
                let cx = -hw + w * (Float(i) + 0.5) / Float(k)
                for s in [Float(-1), 1] {
                    path(
                        Craft.spiral(V3(cx + s * 0.10, y0 + H * 0.62, 0), X * s, Y, H * 0.13, H * 0.03, -2.4, 3.6, l == 0 ? 22 * f : 10),
                        V2(0.008, 0.007))
                    path(
                        Craft.spiral(V3(cx + s * 0.10, y0 + H * 0.30, 0), X * s, -Y, H * 0.13, H * 0.03, -2.4, 3.6, l == 0 ? 22 * f : 10),
                        V2(0.008, 0.007))
                }
            }
        case 3:
            let n = max(1, Int((w / 0.74).rounded())), cw = w / Float(n)
            for i in 0..<n {
                let cx = -hw + cw * (Float(i) + 0.5), k = l == 0 ? 34 * f : 13
                for s in [Float(-1), 1] {
                    path(
                        Craft.curve(
                            [
                                V3(cx, y0, 0), V3(cx + s * cw * 0.10, y0 + H * 0.30, 0), V3(cx + s * cw * 0.44, y0 + H * 0.46, 0),
                                V3(cx + s * cw * 0.36, y0 + H * 0.82, 0), V3(cx + s * cw * 0.14, y0 + H * 0.80, 0),
                                V3(cx + s * cw * 0.16, y0 + H * 0.60, 0)
                            ], k), V2(0.008, 0.009))
                    path(
                        Craft.curve(
                            [
                                V3(cx + s * cw * 0.5, y0, 0), V3(cx + s * cw * 0.40, y0 + H * 0.26, 0),
                                V3(cx + s * cw * 0.16, y0 + H * 0.16, 0), V3(cx + s * cw * 0.05, y0 + H * 0.55, 0), V3(cx, h, 0)
                            ], k), V2(0.006, 0.007))
                    stick(cx + s * cw * 0.5, y0, h, 0.014)
                }
            }
        default:
            let n = max(2, Int((w / 0.14).rounded()))
            for i in 0..<n {
                let x = -hw + w * (Float(i) + 0.5) / Float(n)
                stick(x, y0, h, 0.014)
                if l == 0 {
                    for y in [y0 + H * 0.5, y0 + H * 0.82] {
                        m.lathe(V3(x, y - 0.02, z), [V2(0.006, 0), V2(0.017, 0.012), V2(0.017, 0.026), V2(0.006, 0.04)], 5, .iron, c)
                    }
                }
            }
            m.bx(-hw, hw, y0 + H * 0.16, y0 + H * 0.16 + 0.014, z - 0.008, z + 0.008, .iron, c, back: true)
        }
        _ = q
    }
    private func build() {
        for (k, s) in HouseKit.sizes.enumerated() {
            let bars = [2, 2, 2, 1][k]
            var v: [Int] = []
            for (a, b, net) in [(Float(0), Float(0), 0), (0, 0.55, 1), (1.25, 1.35, 2), (0.30, 0, 0)] {
                v.append(three([26, 66, 164], shadow: 0) { casements($0, $1, s.x, s.y, a, b, bars: k == 3 ? 1 : bars, net: net) })
            }
            win.append(v)
            for (n, ang) in [Float(3.02), 2.0, 0.06].enumerated() {
                let id = three([24, 70, 164]) { m, l in
                    for sd in [Float(-1), 1] {
                        let t = Mesh()
                        t.tint = 1
                        louvre(t, l, 0, s.x / 2 - 0.005, s.y, solid: k == 1 ? 1 : 0)
                        let an = n == 1 && sd > 0 ? 3.05 : ang
                        var M4 = simd_float4x4(
                            translationQuat: V3(sd * s.x / 2, 0, n == 2 ? 0.0 : 0.03),
                            simd_quatf(angle: sd < 0 ? -an : an, axis: V3(0, 1, 0)))
                        if sd > 0 { M4 = M4 * simd_float4x4(translationQuat: V3(-s.x / 2, 0, 0), simd_quatf(angle: 0, axis: V3(0, 1, 0))) }
                        m.append(t, M4)
                    }
                }
                if n == 0 { shutOpen.append(id) } else if n == 1 { shutHalf.append(id) } else { shutClosed.append(id) }
            }
        }
        for p in 0..<5 {
            guardRail.append(three([15, 42, 164], shadow: 45, cast: 1) { HouseKit.ironwork($0, $1, p, 1.12, 0.62, -0.04, y0: 0.05) })
            balcony.append(
                three([15, 42, 164], shadow: 45, cast: 1) { HouseKit.ironwork($0, $1, p, 1.10, 0.96, 0, belly: p == 2 ? 0.16 : 0) })
            ends.append(three([15, 42, 164], shadow: 45, cast: 1) { HouseKit.ironwork($0, $1, p == 1 ? 0 : p, 0.62, 0.96, 0) })
        }
        for k in 0..<3 {
            box.append(
                three([20, 50], shadow: 30) { m, l in
                    var r = RNG(UInt64(40 + k))
                    let L: Float = 0.42
                    m.bx(-L, L, 0, 0.17, 0.02, 0.21, .felt, [V3(0.40, 0.18, 0.10), V3(0.10, 0.12, 0.10), V3(0.30, 0.30, 0.29)][k])
                    for i in 0..<(l == 0 ? 60 : 20) {
                        let p = V3(r.r(-L, L), 0.17 + r.r(-0.03, 0.12), 0.115 + r.r(-0.09, 0.09)),
                            d = simd_normalize(V3(r.r(-1, 1), r.r(-0.3, 1.1), r.r(-0.3, 1)))
                        if i % 3 == 0 && k < 2 {
                            Goods.bloom(
                                m, p + d * 0.08, simd_normalize(d + V3(0, 0.5, 0.3)), k == 0 ? 3 : 1, 0.030,
                                k == 0 ? V3(0.62, 0.03, 0.04) : V3(0.86, 0.80, 0.84), l == 0 ? 1 : 1, r.f() * 6)
                        } else {
                            Goods.leafy(m, p, d, r.r(0.09, 0.17), l == 0 ? 0.018 : 0.034, V3(0.055, 0.125, 0.030) * r.r(0.7, 1.4))
                        }
                    }
                })
        }
        // rain pipe: zinc lengths pushed into one another, held by iron collars; a cast-iron foot that spits onto the pavement
        pipe = three([14, 45, 110], shadow: 40, cast: 1) { m, l in
            let n = [14, 8, 5][l], z: Float = 0.105, c = V3(0.62, 0.64, 0.66), R: Float = 0.050
            if l == 2 {
                m.lathe(V3(0, 0, z), [V2(R, -0.01), V2(R, 3.16)], n, .zinc, c)
                return
            }
            var p = [V2(R, -0.01)]
            for k in 0..<3 {
                let y = 0.98 + Float(k) * 1.05
                p += [V2(R, y - 0.070), V2(R + 0.007, y - 0.062), V2(R + 0.007, y - 0.008), V2(R + 0.010, y), V2(R, y + 0.006)]
            }
            p.append(V2(R, 3.16))
            m.lathe(V3(0, 0, z), p, n, .zinc, c)
            for y in [Float(0.42), 2.52] {
                m.lathe(V3(0, y, z), [V2(R, 0), V2(R + 0.008, 0.002), V2(R + 0.008, 0.030), V2(R, 0.032)], n, .iron, V3(0.16, 0.16, 0.16))
                m.bx(-0.012, 0.012, y + 0.006, y + 0.026, 0, z - R, .iron, V3(0.16, 0.16, 0.16))
            }
        }
        foot = three([14, 45, 110], shadow: 40, cast: 1) { m, l in
            let n = [16, 9, 5][l], z: Float = 0.105, c = V3(0.20, 0.205, 0.21), R: Float = 0.060
            m.lathe(
                V3(0, 0, z),
                l == 2
                    ? [V2(R, 0.20), V2(R, 1.90)]
                    : [
                        V2(R, 0.24), V2(R + 0.012, 0.26), V2(R + 0.012, 0.31), V2(R, 0.33), V2(R, 1.00), V2(R + 0.008, 1.01),
                        V2(R + 0.008, 1.05), V2(R, 1.06), V2(R, 1.78), V2(R + 0.014, 1.80), V2(R + 0.014, 1.88), V2(R + 0.004, 1.90),
                        V2(R - 0.010, 1.90)
                    ], n, .iron, c)
            m.bar(
                Craft.curve([V3(0, 0.26, z), V3(0, 0.14, z + 0.015), V3(0, 0.075, z + 0.075), V3(0, 0.055, z + 0.15)], [9, 5, 3][l]), .iron,
                c, e: 2, seg: n
            ) { _ in V2(R, R) }
            if l < 2 {
                m.lathe(V3(0, 1.40, z), [V2(R, 0), V2(R + 0.010, 0.002), V2(R + 0.010, 0.040), V2(R, 0.042)], n, .iron, c * 0.8)
                m.bx(-0.05, 0.05, 1.405, 1.437, 0, z - R, .iron, c * 0.8)
            }
        }
        aerial = [
            three([40, 164], shadow: 60) { m, l in
                let c = V3(0.42, 0.42, 0.42)
                m.beam(V3(0, -0.4, 0), V3(0, 1.9, 0), 0.035, .iron, c)
                m.beam(V3(0, 1.75, -0.6), V3(0, 1.75, 0.55), 0.022, .iron, c)
                for i in 0..<9 {
                    let z = -0.55 + Float(i) * 0.13, h = 0.12 + Float(8 - i) * 0.02
                    m.beam(V3(-h, 1.75, z), V3(h, 1.75, z), 0.010, .iron, c)
                }
            },
            three([40, 164], shadow: 60) { m, l in
                let c = V3(0.42, 0.42, 0.42)
                m.beam(V3(0, -0.4, 0), V3(0, 2.6, 0), 0.04, .iron, c)
                for (y, n) in [(Float(2.45), 7), (1.9, 5)] {
                    m.beam(V3(-0.45, y, 0), V3(0.45, y, 0), 0.02, .iron, c)
                    for i in 0..<n {
                        let x = -0.42 + 0.84 * Float(i) / Float(n - 1)
                        m.beam(V3(x, y, -0.2), V3(x, y, 0.2), 0.010, .iron, c)
                    }
                }
            }
        ]
    }
}

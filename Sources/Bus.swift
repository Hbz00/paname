import CoreText
import Foundation
import simd

/// The city bus: low floor, three doors on the kerb side, one band of dark glass round the body, white with a jade wave that climbs to the tail.
enum BusCar {
    typealias P = CarForm.P
    typealias K = CarForm.K
    typealias Tri = CarForm.Tri
    static let wr: Float = 0.48, wf: Float = 3.30, wb: Float = -2.90, arch: Float = 0.560, ends: (Float, Float) = (5.70, -5.70)
    static let white = V3(0.62, 0.63, 0.62)  // the node's tint; colours of the paint are given against it
    private static let jade = V3(0.010, 0.205, 0.118) / white, mint = V3(0.21, 0.50, 0.385) / white, amber = V3(1, 0.34, 0.018),
        red = V3(1, 0.020, 0.010), warm = V3(1, 0.93, 0.80)
    private static let nose = Curve([
        (0.20, 5.560), (0.34, 5.655), (0.55, 5.695), (0.85, 5.700), (1.10, 5.690), (1.60, 5.650), (2.10, 5.585), (2.50, 5.505),
        (2.72, 5.435), (3.00, 5.320)
    ])
    private static let back = Curve([
        (0.20, -5.600), (0.40, -5.670), (0.80, -5.700), (1.45, -5.690), (2.20, -5.655), (2.70, -5.610), (3.00, -5.560)
    ])
    private static let roof = Curve([(-5.90, 2.770), (-4.00, 2.785), (3.50, 2.785), (4.60, 2.778), (5.20, 2.755), (5.90, 2.700)])

    private static func side(_ y: Float, _ z: Float) -> Float {
        let n = max(z - 4.0, 0) / 1.70, q = max(-z - 4.6, 0) / 1.10
        var x: Float = 1.275 - 0.060 * n * n * n - 0.022 * q * q * q
        let v = CarForm.plus(y - 1.05, 0.05)
        x -= 0.014 * v + 0.007 * v * v
        x -= 0.080 * CarForm.plus(0.56 - y, 0.05)
        // rubber lip of the wheel openings
        let r = min(len(V2(z - wf, y - wr)), len(V2(z - wb, y - wr)))
        if r < 0.68 { x += 0.013 * Assembly.ease(0.618, 0.606, r) }
        return x
    }
    private static func body(_ q: V3) -> Float {
        let x = q.x, y = q.y, z = q.z, u = x / 1.25, u2 = u * u, u6 = u2 * u2 * u2
        let a = x - side(y, z), f = (z - (nose(y) - 0.090 * u2 - 0.120 * u6)) * 0.95, r = (back(y) + 0.018 * u2 + 0.030 * u6) - z,
            t = (y - (roof(z) - 0.040 * u2)) * 0.98
        var d = CarForm.smax(a, f, 0.42)
        d = CarForm.smax(d, r, 0.17)
        d = CarForm.smax(d, t, 0.24)
        return CarForm.smax(d, 0.300 - y, 0.05)
    }
    static let hull = Hull(y0: 1.55, zf: 4.30, zb: -4.60, reach: 2.5) { body($0) }
    static func onFront(_ x: Float, _ y: Float) -> P { hull.point(hull.hit(V3(x, y, 4.2), V3(0, 0, 1), 2.0)) }
    static func onBack(_ x: Float, _ y: Float) -> P { hull.point(hull.hit(V3(x, y, -4.6), V3(0, 0, -1), 1.6)) }
    static func onSide(_ z: Float, _ y: Float) -> P { hull.side(z, y) }
    static func round(_ q: V3) -> V2 { V2(1.3 * atan2(q.x, q.z - 4.30), q.y) }
    static func onHead(_ a: Float, _ y: Float) -> P { hull.point(hull.hit(V3(0, y, 4.30), V3(sin(a / 1.3), 0, cos(a / 1.3)))) }

    // ---- outlines. Sides are drawn in (z, y)
    private static func pane(_ a: Float, _ b: Float, _ y0: Float, _ y1: Float, _ r: Float = 0.045) -> Line {
        Line(CarForm.loop([V3(a, y0, r), V3(b, y0, r), V3(b, y1, r), V3(a, y1, r)], 0.05))
    }
    private static let y0: Float = 1.000, y1: Float = 2.470, sill: Float = 1.050, head: Float = 2.375, signY: Float = 2.165
    struct Door {
        var a: Float, b: Float
        var mid: Float { (a + b) / 2 }
        var button: (Float, Float) { (b + 0.10, 1.30) }
    }
    static let doors = [Door(a: 4.030, b: 5.150), Door(a: -0.440, b: 0.860), Door(a: -4.850, b: -3.600)],
        doorY: (Float, Float) = (0.350, 2.440)
    static let doorO = doors.map { pane($0.a, $0.b, doorY.0, doorY.1, 0.030) }
    private static let leafs = doors.flatMap { d in
        [(d.a + 0.062, d.mid - 0.052), (d.mid + 0.052, d.b - 0.062)].map { pane($0.0, $0.1, doorY.0 + 0.105, doorY.1 - 0.085, 0.050) }
    }
    private static let
        bandR = Line(CarForm.loop([V3(-3.560, y0, 0.03), V3(3.990, y0, 0.03), V3(3.990, y1, 0.03), V3(-3.560, y1, 0.03)], 0.05)),
        bandT = Line(
            CarForm.loop([V3(-5.330, y0 + 0.30, 0.16), V3(-4.890, y0 + 0.02, 0.03), V3(-4.890, y1, 0.03), V3(-5.330, y1, 0.12)], 0.05))
    private static let bandL = Line(
        CarForm.loop(
            [
                V3(-5.330, y0 + 0.30, 0.16), V3(-4.860, y0, 0.10), V3(4.070, y0, 0.10), V3(4.230, 0.840, 0.10), V3(5.190, 0.840, 0.10),
                V3(5.120, y1, 0.10), V3(-5.330, y1, 0.12)
            ], 0.05))
    private static let panesR = [(2.455, 3.940), (0.915, 2.405), (-1.990, -0.500), (-3.510, -2.040)].map {
        pane($0.0, $0.1, sill, $0.0 > 2.4 ? signY : head)
    }
    private static let panesL =
        [(2.640, 4.060), (1.130, 2.590), (-0.380, 1.080), (-1.890, -0.430), (-3.400, -1.940), (-4.830, -3.450)].map {
            pane($0.0, $0.1, sill, head)
        } + [
            Line(
                CarForm.loop(
                    [V3(4.235, 0.915, 0.05), V3(5.095, 0.915, 0.05), V3(5.050, head, 0.05), V3(4.110, head, 0.05), V3(4.110, 1.060, 0.04)],
                    0.05))
        ]
    private static let vents = [
        (Float(0.915), Float(2.405), Float(-1)), (-1.990, -0.500, -1), (1.130, 2.590, 1), (-1.890, -0.430, 1), (-3.400, -1.940, 1)
    ]  // top parts that open
    private static let maskO = Line(
        CarForm.loop(
            [
                V3(-1, 0.985, 0.02), V3(0.900, 0.985, 0), V3(1.130, 1.030, 0.11), V3(1.140, 1.900, 0), V3(1.060, 2.600, 0.13),
                V3(0.800, 2.655, 0), V3(-1, 2.665, 0.02)
            ], 0.03))
    private static let screenO = Line(
        CarForm.loop(
            [
                V3(-1, 1.045, 0.02), V3(0.880, 1.045, 0), V3(1.075, 1.085, 0.09), V3(1.088, 1.800, 0), V3(1.050, 2.285, 0.08),
                V3(-1, 2.300, 0.02)
            ], 0.03))
    private static let headO = Line(
        CarForm.loop(
            [V3(0.735, 0.560, 0.045), V3(1.330, 0.600, 0.050), V3(1.420, 0.860, 0.045), V3(1.100, 0.800, 0), V3(0.700, 0.745, 0.050)], 0.010
        ))
    private static let slotO = Line(
        CarForm.loop([V3(-1, 0.590, 0.01), V3(0.610, 0.590, 0.035), V3(0.585, 0.715, 0.035), V3(-1, 0.715, 0.01)], 0.02))
    private static let bumperO = Line(
        CarForm.loop(
            [V3(-1, 0.10, 0.01), V3(1.9, 0.10, 0.01), V3(1.9, 0.385, 0.01), V3(1.10, 0.405, 0), V3(0.80, 0.440, 0), V3(-1, 0.445, 0.01)],
            0.03))
    private static let fogO = Line(
        (0..<32).map {
            let a = Float($0) / 32 * 2 * .pi
            return V2(1.000 + 0.050 * cos(a), 0.500 + 0.043 * sin(a))
        })
    private static let
        maskB = Line(CarForm.loop([V3(-1, 1.560, 0.02), V3(1.020, 1.560, 0.10), V3(1.000, 2.590, 0.12), V3(-1, 2.590, 0.02)], 0.03)),
        backO = Line(CarForm.loop([V3(-1, 1.620, 0.02), V3(0.955, 1.620, 0.07), V3(0.940, 2.260, 0.07), V3(-1, 2.260, 0.02)], 0.03))
    private static let
        hatchO = Line(CarForm.loop([V3(-1, 0.600, 0.02), V3(0.880, 0.600, 0.06), V3(0.880, 1.480, 0.06), V3(-1, 1.480, 0.02)], 0.03)),
        louvreO = Line(CarForm.loop([V3(-1, 0.980, 0.02), V3(0.700, 0.980, 0.05), V3(0.700, 1.320, 0.05), V3(-1, 1.320, 0.02)], 0.03))
    private static let tailO = Line(
        CarForm.loop([V3(0.935, 0.640, 0.05), V3(1.130, 0.640, 0.05), V3(1.120, 1.470, 0.05), V3(0.935, 1.470, 0.05)], 0.02))
    private static let sideVent = pane(-4.700, -3.640, 0.560, 0.880, 0.03)
    /// the wave: below this line the side is jade
    private static let wave = Curve([
        (-6.0, 3.60), (-5.40, 3.05), (-5.00, 2.30), (-4.50, 1.55), (-3.80, 1.08), (-2.80, 0.800), (-1.50, 0.620), (0.00, 0.520),
        (1.80, 0.452), (3.60, 0.445), (4.60, 0.470), (5.30, 0.500), (6.0, 0.515)
    ])

    struct Cuts {
        var c: CarCut, arch: [CarForm.Cut] = [], head: [CarForm.Cut] = [], tail: [CarForm.Cut] = [], mouth: [CarForm.Cut] = [],
            fog: [CarForm.Cut] = [], louvre: [CarForm.Cut] = []
    }
    enum C { static let jade = 40, mint = 41, rubber = 42, frame = 43, tread = 44 }
    static func archD(_ q: V3) -> Float { min(len(V2(q.z - wf, q.y - wr)), len(V2(q.z - wb, q.y - wr))) - arch }
    private static func xy(_ q: V3) -> V2 { V2(q.x, q.y) }
    private static func zy(_ q: V3) -> V2 { V2(q.z, q.y) }
    /// half the body, cut for one side. s: -1 the kerb side with the doors, 1 the driver's side
    static func cut(_ lod: Int, _ s: Float) -> Cuts {
        var o = Cuts(c: CarCut(hull, lod, [(30, 110, 18), (18, 64, 12), (14, 24, 16), (10, 10, 9)][lod], [72, 40, 20, 12][lod]))
        let p: Set<Int> = [K.paint], kerb = s < 0
        func flank(_ q: V3) -> Bool { q.x > 1.0 && q.z > -5.5 && q.z < 5.45 && q.y > 0.32 && q.y < 2.62 }
        func front(_ q: V3) -> Bool { q.z > 4.75 }
        func rear(_ q: V3) -> Bool { q.z < -5.45 }
        // distance to the wave
        func w(_ q: V3) -> Float {
            let g = (wave(q.z + 0.02) - wave(q.z - 0.02)) / 0.04
            return (q.y - wave(q.z)) / (1 + g * g).squareRoot()
        }
        let bands = kerb ? [bandR, bandT] : [bandL], panes = kerb ? panesR : panesL
        func band(_ q: V3) -> Float { bands.map { $0(zy(q)) }.min()! }
        func glass(_ q: V3) -> Float { panes.map { $0(zy(q)) }.min()! }
        func door(_ q: V3) -> Float { doorO.map { $0(zy(q)) }.min()! }
        func leaf(_ q: V3) -> Float { leafs.map { $0(zy(q)) }.min()! }
        if lod < 3 {
            let f: Float = [1, 2.4, 6][lod]
            o.c.refine(0.024 * f, 0.014, in: { $0.x > 0.9 && $0.y < 1.12 && $0.z < 4 && $0.z > -3.6 }, archD)
            if lod < 2 {
                let near: (V3) -> Bool = { $0.x > 0.9 && $0.y < 1.12 && $0.z < 4 && $0.z > -3.6 }
                o.c.refine(0.030 * f, 0.034, in: near) { archD($0) - 0.052 }
                o.c.trace(lod == 0 ? [0.0465, 0.0520, 0.0575] : [0.0465, 0.0575], in: near, archD)
            }
            if lod < 2 {
                let k: Float = lod == 0 ? 0.050 : 0.095
                o.c.refine(k, 0.010, in: flank) { min(abs(band($0)), abs(glass($0))) }
                if kerb { o.c.refine(k, 0.010, in: flank) { min(abs(door($0)), abs(leaf($0))) } }
            }
            o.c.refine(0.030 * f, 0.008, in: { front($0) && $0.y > 0.9 }) { min(abs(maskO(xy($0))), abs(screenO(xy($0)))) }
            o.c.refine(0.016 * f, 0.008, in: { $0.z > 4.6 && $0.y > 0.40 && $0.y < 0.95 }) { q in
                min(abs(headO(round(q))), min(abs(slotO(xy(q))), abs(fogO(round(q)))))
            }
            o.c.refine(0.030 * f, 0.008, in: rear) { q in min(abs(maskB(xy(q))), min(abs(backO(xy(q))), abs(tailO(xy(q))))) }
            if lod < 2 {
                o.c.refine(0.030 * f, 0.008, in: { $0.z > 4.6 && $0.y < 0.5 }) { bumperO(xy($0)) }
                o.c.refine(0.034 * f, 0.006, in: { rear($0) && $0.y < 1.6 }) { hatchO(xy($0)) }
                o.c.refine(0.040 * f, 0.040, in: { $0.z < -4.4 || $0.y < 0.9 }) { w($0) - 0.037 }
            }
        }
        o.arch = o.c.open(p, K.drop, near: { $0.x > 0.7 && $0.y < 1.10 }, archD)
        if lod < 3 { o.c.open(p, K.plastic, near: { $0.x > 0.9 && $0.y < 1.14 }) { archD($0) - 0.052 } }
        o.c.open(p, K.plastic, near: { $0.y < 0.90 && $0.z < 4.95 }) { $0.y - 0.338 }
        // front. The farthest version takes its big shapes from straight cuts: they stay clean on a coarse net
        func plain(_ to: Int, _ near: @escaping (V3) -> Bool, _ g: [(V3) -> Float]) {
            o.c.open(p, 60, near: near, g[0])
            for f in g.dropFirst() { o.c.open([60], K.paint, near: near) { -f($0) } }
            for i in o.c.s.indices where o.c.s[i].k == 60 { o.c.s[i].k = to }
        }
        if lod == 3 {
            plain(K.screen, { front($0) }, [{ $0.x - 1.120 }, { 0.990 - $0.y }, { $0.y - 2.650 }])
            plain(K.back, { $0.z < -4.8 }, [{ max($0.x - 1.010, $0.z + 5.2) }, { 1.565 - $0.y }, { $0.y - 2.585 }])
            plain(
                K.frit, { $0.z > 4.6 && $0.y < 1.4 }, [{ round($0).x - 1.38 }, { 0.72 - round($0).x }, { 0.575 - $0.y }, { $0.y - 0.80 }])
        } else {
            o.c.open(p, K.frit, near: { front($0) && $0.y > 0.9 && $0.x < 1.21 }) { maskO(xy($0)) }
            o.c.open([K.frit], K.screen, near: front) { screenO(xy($0)) }
        }
        func nh(_ q: V3) -> Bool { q.z > 4.6 && q.y > 0.5 && q.y < 0.93 }
        if lod == 0 { o.c.open(p, K.gap, near: nh) { headO(round($0)) - 0.0035 } }
        if lod < 3 { o.head = o.c.open([K.paint, K.gap], K.lamp, near: nh) { headO(round($0)) } }
        o.c.open(p, K.plastic, near: { $0.z > 4.40 && $0.y < 0.70 }) { max(bumperO(xy($0)), 4.72 - $0.z) }
        if lod < 3 {
            o.mouth = o.c.open(p, K.grille, near: { $0.z > 5.0 && $0.y > 0.5 && $0.y < 0.8 }) { slotO(xy($0)) }
            o.fog = o.c.open([K.paint, K.plastic], K.vent, near: { $0.z > 4.8 && $0.y < 0.6 }) { fogO(round($0)) }
        }
        // sides
        if lod < 2 {
            // one opening at a time: posts between them are narrower than the net
            if kerb {
                for d in doorO {
                    o.c.open(p, K.gap, near: flank) { d(zy($0)) - 0.004 }
                    o.c.open([K.gap], K.frit, near: flank) { d(zy($0)) }
                }
                o.c.open([K.frit], C.rubber, near: { q in flank(q) && door(q) < 0 && doors.contains { abs(q.z - $0.mid) < 0.3 } }) { q in
                    doors.map { abs(q.z - $0.mid) }.min()! - 0.030
                }
                for l in leafs { o.c.open([K.frit], K.glass, near: { flank($0) && door($0) < 0.02 }) { l(zy($0)) } }
                o.c.open([K.frit], C.rubber, near: { flank($0) && door($0) < 0 && $0.y < 0.5 }) { $0.y - doorY.0 - 0.050 }
            }
            for b in bands { o.c.open(p, K.frit, near: flank) { b(zy($0)) } }
            for g in panes { o.c.open([K.frit], K.glass, near: { q in flank(q) && (!kerb || door(q) > 0.01) }) { g(zy($0)) } }
        } else {  // far away straight cuts, which need no fine net
            func rect(_ from: Int, _ to: Int, _ a: Float, _ b: Float, _ y0: Float, _ y1: Float) {
                o.c.open([from], 60, near: { $0.x > 0.9 && $0.z < 5.5 && $0.z > -5.55 }) { a - $0.z }
                for g in [{ b - $0.z }, { $0.y - y0 }, { y1 - $0.y }] as [(V3) -> Float] { o.c.open([60], from, g) }
                for i in o.c.s.indices where o.c.s[i].k == 60 { o.c.s[i].k = to }
            }
            if kerb {
                rect(K.paint, K.frit, -3.560, 3.990, y0, y1)
                rect(K.paint, K.frit, -5.330, -4.890, y0 + 0.14, y1)
                for d in doors {
                    rect(K.paint, K.frit, d.a - 0.012, d.b + 0.012, doorY.0, doorY.1 + 0.015)
                    if lod == 2 {
                        for (a, b) in [(d.a + 0.062, d.mid - 0.052), (d.mid + 0.052, d.b - 0.062)] {
                            rect(K.frit, K.glass, a, b, doorY.0 + 0.105, doorY.1 - 0.085)
                        }
                    } else {
                        rect(K.frit, K.glass, d.a + 0.06, d.b - 0.06, doorY.0 + 0.10, head)
                    }
                }
            } else {
                rect(K.paint, K.frit, -5.330, 5.140, y0, y1)
                rect(K.paint, K.frit, 4.200, 5.170, 0.840, y0 + 0.01)
            }
            for (a, b, h) in kerb
                ? [(2.455, 3.940, signY), (0.915, 2.405, head), (-1.990, -0.500, head), (-3.510, -2.040, head)]
                : [
                    (2.640, 4.060, head), (1.130, 2.590, head), (-0.380, 1.080, head), (-1.890, -0.430, head), (-3.400, -1.940, head),
                    (-4.830, -3.450, head), (4.110, 5.070, head)
                ] as [(Float, Float, Float)]
            { rect(K.frit, K.glass, a, b, sill, h) }
        }
        if lod == 0 { o.c.press([K.glass]) { q in q.x > 1 && q.z < 5.3 ? 0.0035 : 0 } }
        // back
        do {
            if lod < 3 {
                o.c.open(p, K.frit, near: rear) { maskB(xy($0)) }
                o.c.open([K.frit], K.back, near: rear) { backO(xy($0)) }
            }
            o.tail = o.c.open(p, K.tail, near: rear) { tailO(xy($0)) }
            if lod < 3 { o.louvre = o.c.open(p, K.intake, near: rear) { louvreO(xy($0)) } }
        }
        if lod < 3 {
            if lod < 2 { o.c.gap(p, w: 0.0030, near: { rear($0) && $0.y < 1.6 }) { hatchO(xy($0)) } }
            if !kerb { o.louvre += o.c.open(p, K.intake, near: { flank($0) && $0.y < 1 }) { sideVent(zy($0)) } }
            // panels of the skirt, and the seam under the roof
            if lod < 2 {
                let lines: [Float] = kerb ? [2.10, 1.45, -1.12, -1.80, -5.02] : [4.15, 2.10, 0.95, -0.20, -1.35, -3.60, -4.78]
                for z in lines {
                    o.c.gap(p, w: 0.0024, near: { $0.x > 1.0 && $0.y > 0.338 && $0.y < 0.985 && abs($0.z - z) < 0.3 }) { $0.z - z }
                }
                o.c.gap(p, w: 0.0024, near: { q in q.x > 1.0 && abs(q.y - 0.985) < 0.2 && q.z < 4.0 && q.z > -4.9 && q.y < 1.2 }) {
                    $0.y - 0.982
                }
                o.c.gap(p, w: 0.0026, near: { $0.x > 0.9 && $0.y > 2.4 && $0.z < 5.0 && $0.z > -5.45 }) { $0.y - 2.560 }
                o.c.gap(p, w: 0.0026, near: { $0.z > 5.0 && $0.y > 0.4 && $0.y < 1.0 }) { $0.y - 0.925 }
            }
        }
        // paint: a wave in jade with a thin mint line above it
        func colour(_ q: V3) -> Bool { q.y < 3 }
        o.c.open(p, 50, near: colour) { w($0) - 0.074 }
        o.c.open([50], C.jade, near: colour, w)
        o.c.open([50], K.paint, near: colour) { 0.034 - w($0) }
        for i in o.c.s.indices where o.c.s[i].k == 50 { o.c.s[i].k = C.mint }
        return o
    }

    static func build(_ lod: Int, trace: Bool) -> Mesh {
        let m = Mesh(), far = lod == 3 || trace, g: M = far ? .glassWin : .glass, gc = far ? Assembly.farGlass : Assembly.clearTint,
            dark = V3(0.010, 0.010, 0.010), one = CarParts.one
        for s in [Float(1), -1] {
            let o = cut(lod, s), c = o.c, S = [s]
            m.tint = 1
            m.grime = Assembly.spray([wf, wb], wr, arch, top: 1.7)
            m.lay(c.of(K.paint), .paint, one, sides: S)
            m.lay(c.of(C.jade), .paint, jade, sides: S)
            m.lay(c.of(C.mint), .paint, mint, sides: S)
            m.tint = 0
            m.grime = nil
            m.lay(c.of(K.gap), .flat, Assembly.slot, sides: S)
            m.lay(c.of(K.plastic), .trim, CarParts.black, sides: S)
            m.lay(c.of(K.frit), .lens, CarParts.gloss, sides: S)
            m.lay(c.of(C.rubber), .trim, CarParts.black * 0.9, sides: S)
            m.lay(c.of(K.glass, K.screen, K.back), g, gc, sides: S)
            if s < 0 { wells(m, o.arch, lod) }
            // the inside of the body for traced light, see Assembly.shell
            if trace {
                let glass: Set<Int> = [K.glass, K.screen, K.back]
                m.lay(
                    c.s.filter { !glass.contains($0.k) && max($0.a.p.y, $0.b.p.y, $0.c.p.y) > floor }, .flat, V3(0.19, 0.195, 0.195),
                    sink: 0.012, flip: true, sides: S
                ) { p, _ in (p.y < 1.4 ? V3(0.19, 0.195, 0.195) : V3(0.46, 0.46, 0.445), 1) }
                if s > 0 {
                    m.quad(
                        V3(-1.22, floor, 5.40), V3(1.22, floor, 5.40), V3(1.22, floor, -5.50), V3(-1.22, floor, -5.50), .flat,
                        V3(0.115, 0.12, 0.122), n: V3(0, 1, 0))
                }
            }
            if far {
                m.lay(c.of(K.lamp), .lens, V3(0.045, 0.047, 0.050), sides: S)
                m.lay(c.of(K.tail), .lens, V3(0.10, 0.004, 0.004), sides: S)
                continue
            }
            m.lay(c.of(K.lamp), .lens, V3(0.012, 0.012, 0.013), sink: lod < 2 ? 0.080 : 0, sides: S)
            if lod < 2 {
                m.dirt = Panels.cover
                m.lay(c.of(K.lamp), .glass, gc, sides: S)
                m.dirt = 0
            }
            m.lay(c.of(K.tail), .lens, V3(0.012, 0.012, 0.013), sides: S)
            m.lay(c.of(K.grille), .flat, dark * 0.5, sink: 0.040, sides: S)
            m.lay(c.of(K.intake), .flat, dark * 0.5, sink: 0.045, sides: S)
            m.lay(c.of(K.vent), .trim, dark, sink: 0.040, sides: S)
            inside(m, lod == 2 ? c : cut(lod + 1, s).c, s)
        }
        for (a, b, x) in [
            (Float(-5.52), wb - 0.60, Float(1.05)), (wb - 0.60, wb + 0.60, 0.77), (wb + 0.60, wf - 0.60, 1.05),
            (wf - 0.60, wf + 0.60, 0.77), (wf + 0.60, 5.30, 1.05)
        ] { m.box(V3(0, 0.300, (a + b) / 2), V3(x * 2, 0.05, b - a), .flat, dark) }
        if far {
            roofUnits(m, 3)
            if !trace {
                mirrors(m, 3)
                lampsBody(m, 2)
                plates(m, 3)
            }
            return m
        }
        let o = cut(lod, 1)
        m.ao = 0.7
        if lod < 2 {
            rims(m, o.head, .lens, V3(0.05, 0.05, 0.052), 0.080)
            rims(m, o.fog, .trim, CarParts.black, 0.040)
        }
        rims(m, o.mouth, .trim, CarParts.black, 0.040)
        m.wall(o.louvre.filter { $0.0.p.z < -5.4 }, .trim, CarParts.black) { $0.n * -0.045 }
        m.wall(o.louvre.filter { $0.0.p.z >= -5.4 }, .trim, CarParts.black, sides: [1]) { $0.n * -0.045 }
        m.ao = 1
        lampsBody(m, lod)
        outside(m, lod)
        roofUnits(m, lod)
        mirrors(m, lod)
        cabin(m, lod)
        if lod < 2 { CarParts.swept(m, onFront, wipers) }
        return m
    }

    private static func rims(_ m: Mesh, _ t: [CarForm.Cut], _ k: M, _ c: V3, _ d: Float) { m.wall(t, k, c) { q in q.n * -d } }
    private static func wells(_ m: Mesh, _ cuts: [CarForm.Cut], _ lod: Int) {
        Assembly.wells(m, cuts, [wf, wb], wr, arch, inner: 0.78, lod)
    }
    /// what the skin looks like from inside: grey below the windows, light above
    private static func inside(_ m: Mesh, _ c: CarCut, _ s: Float) {
        var a = c.s
        CarForm.split(&a, [K.frit], 99) { q in q.z > 4.7 ? screenO(V2(q.x, q.y)) - 0.035 : 1 }
        CarForm.split(&a, [K.paint, K.plastic, C.jade, C.mint], nil) { $0.y - 1.4 }
        CarForm.split(&a, [K.paint, K.plastic, C.jade, C.mint, K.frit, C.rubber, K.gap], 99, near: { $0.y < 0.7 }) { $0.y - 0.40 }
        func mid(_ t: Tri) -> Float { (t.a.p.y + t.b.p.y + t.c.p.y) / 3 }
        let
            t = a.filter {
                $0.k != 99 && $0.k != K.glass && $0.k != K.screen && $0.k != K.back && $0.k != K.drop && $0.k != K.lamp
                    && ($0.a.p.y + $0.b.p.y + $0.c.p.y) > 1.2 && ($0.a.p.y < 2.70 || $0.a.p.x > 0.9)
            }, black: Set<Int> = [K.frit, C.rubber, K.gap]
        func dark(_ t: Tri) -> Bool { black.contains(t.k) && !(t.k == K.gap && mid(t) < 0.985) }
        m.ao = 0.8
        m.lay(t.filter(dark), .trim, V3(0.030, 0.031, 0.032), sink: 0.030, flip: true, sides: [s])
        m.lay(t.filter { !dark($0) && mid($0) < 1.4 }, .trim, V3(0.19, 0.195, 0.195), sink: 0.034, flip: true, sides: [s])
        m.lay(t.filter { !dark($0) && mid($0) >= 1.4 }, .trim, V3(0.46, 0.46, 0.445), sink: 0.034, flip: true, sides: [s])
        m.ao = 1
    }

    // ---- the lit letters
    static let line = "97", place = "PORTE SAINT-AUBIN"
    /// dots of a sign: rows from below, only where a letter covers the dot
    static func dots(_ s: String, _ font: String, rows: Int, track: Float = 0.10) -> (w: Int, runs: [(Int, Int, Int)]) {
        let f = CTFontCreateWithName(font as CFString, 1000, nil), k = 1 / Float(CTFontGetCapHeight(f))
        var g: [(CGPath, Float)] = [], x: Float = 0
        for u in s.utf16 {
            var c = u, q = CGGlyph(0), a = CGSize.zero
            CTFontGetGlyphsForCharacters(f, &c, &q, 1)
            CTFontGetAdvancesForGlyphs(f, .horizontal, &q, &a, 1)
            if let p = CTFontCreatePathForGlyph(f, q, nil) { g.append((p, x)) }
            x += Float(a.width) * k + track
        }
        let W = Int(ceil(x * Float(rows)))
        var o: [(Int, Int, Int)] = []  // row, first dot, length
        for r in 0..<rows {
            let y = (Float(r) + 0.5) / Float(rows)
            var from = -1
            for i in 0...W {
                let u = (Float(i) + 0.5) / Float(rows)
                let on =
                    i < W
                    && g.contains {
                        u >= $0.1 - 0.1 && u < $0.1 + 1.6
                            && $0.0.contains(CGPoint(x: Double((u - $0.1) / k), y: Double(y / k)), using: .winding)
                    }
                if on && from < 0 { from = i }
                if !on && from >= 0 {
                    o.append((r, from, i - from))
                    from = -1
                }
            }
        }
        return (W, o)
    }
    /// puts dots on the glass. at: point of the surface for x to the reader's right and y up
    private static func sign(
        _ m: Mesh, _ t: (w: Int, runs: [(Int, Int, Int)]), _ x0: Float, _ y0: Float, _ pitch: Float, _ lod: Int, _ at: (Float, Float) -> P
    ) {
        for (r, a, n) in t.runs {
            let y = y0 + (Float(r) + 0.5) * pitch, h = pitch * (lod == 0 ? 0.36 : 0.44)
            func put(_ u: Float, _ v: Float) {
                let a = at(x0 + u * pitch, y), b = at(x0 + v * pitch, y),
                    up = simd_normalize(simd_cross(a.n, simd_normalize(b.p - a.p))) * h, d: Float = lod == 0 ? 0.0120 : 0.016, o = a.n * d,
                    q = b.n * d
                m.quad(a.p + o - up, b.p + q - up, b.p + q + up, a.p + o + up, .signal, amber, n: a.n)
            }
            if lod == 0 {
                for i in a..<(a + n) { put(Float(i) + 0.14, Float(i) + 0.86) }
                // a dim bar behind each row of dots: its light fills the gaps, which are finer than a point of the picture a few steps away
                var i = a
                while i < a + n {
                    let e = min(i + 4, a + n), p = at(x0 + Float(i) * pitch, y), q = at(x0 + Float(e) * pitch, y),
                        up = simd_normalize(simd_cross(p.n, simd_normalize(q.p - p.p))) * (pitch * 0.5)
                    m.quad(
                        p.p + p.n * 0.0085 - up, q.p + q.n * 0.0085 - up, q.p + q.n * 0.0085 + up, p.p + p.n * 0.0085 + up, .signal,
                        amber * 0.34, n: p.n)
                    i = e
                }
            } else {
                var i = a
                while i < a + n {
                    let e = min(i + 8, a + n)
                    put(Float(i), Float(e))
                    i = e
                }
            }
        }
    }
    /// the dull black panel behind the dots, so that nothing mirrors in it
    private static func panel(_ m: Mesh, _ x0: Float, _ x1: Float, _ y0: Float, _ y1: Float, _ lod: Int, _ at: (Float, Float) -> P) {
        let n = lod == 0 ? 44 : 12, d: Float = lod == 0 ? 0.0035 : 0.009, k = V3(0.0045, 0.0045, 0.005)
        for i in 0..<n {
            for j in 0..<4 {
                func q(_ a: Int, _ b: Int) -> P { at(mix(x0, x1, Float(i + a) / Float(n)), mix(y0, y1, Float(j + b) / 4)) }
                let a = q(0, 0), b = q(1, 0), c = q(1, 1), e = q(0, 1)
                m.quad(a.p + a.n * d, b.p + b.n * d, c.p + c.n * d, e.p + e.n * d, .flat, k, n: a.n)
            }
        }
    }
    /// amber signs: front, kerb side and back
    static func display(_ lod: Int) -> Mesh {
        let m = Mesh(), n = dots(line, "HelveticaNeue-Bold", rows: 18),
            p = dots(place, "HelveticaNeue-CondensedBold", rows: 14, track: 0.14), l = min(lod, 1)
        func front(_ x: Float, _ y: Float) -> P {
            let q = onFront(abs(x), y)
            return x < 0 ? P(p: CarParts.X(q.p, -1), n: CarParts.X(q.n, -1)) : q
        }
        let gap: Float = 11, w = Float(n.w + p.w) + gap, d = min(1.60 / w, 0.0110), h = 2.485 - 9 * d
        panel(m, -w * d / 2 - 0.05, w * d / 2 + 0.05, h - 0.022, h + 18 * d + 0.022, l, front)
        sign(m, n, -w * d / 2, h, d, l, front)
        sign(m, p, (Float(n.w) + gap - w / 2) * d, h + 2 * d, d, l, front)
        // kerb side, in the head of the first window: the reader sees the nose of the bus on the right
        let e = min(1.36 / w, 0.0085), z0 = 3.198 - w * e / 2, h2 = 2.272 - 9 * e
        func kerb(_ x: Float, _ y: Float) -> P {
            let q = onSide(x, y)
            return P(p: CarParts.X(q.p, -1), n: CarParts.X(q.n, -1))
        }
        panel(m, z0 - 0.03, z0 + w * e + 0.03, h2 - 0.014, h2 + 18 * e + 0.014, l, kerb)
        sign(m, n, z0, h2, e, l, kerb)
        sign(m, p, z0 + (Float(n.w) + gap) * e, h2 + 2 * e, e, l, kerb)
        func rear(_ x: Float, _ y: Float) -> P {
            let q = onBack(abs(x), y)
            return x > 0 ? P(p: CarParts.X(q.p, -1), n: CarParts.X(q.n, -1)) : q
        }
        panel(m, -Float(n.w) * 0.0054 - 0.03, Float(n.w) * 0.0054 + 0.03, 2.305, 2.325 + 18 * 0.0108 + 0.020, l, rear)
        sign(m, n, -Float(n.w) * 0.0054, 2.325, 0.0108, l, rear)
        m.tint = 0
        for i in m.v.indices { m.v[i].tint = 1 }
        return m
    }

    // ---- outside
    private static let
        lampsAt: [(Float, V3)] = [
            (0.745, V3(0.30, 0.30, 0.31)), (0.905, V3(0.20, 0.006, 0.006)), (1.055, V3(0.20, 0.006, 0.006)), (1.205, V3(0.34, 0.12, 0.015)),
            (1.355, V3(0.20, 0.006, 0.006))
        ],
        projectors: [(Float, Float, Float)] = [(1.155, 0.690, 0.058), (0.975, 0.672, 0.046)]
    private static func lens(_ m: Mesh, _ q: P, _ s: Float, _ f: (Mesh) -> Void) {
        let b = Mesh()
        f(b)
        var t = simd_float4x4(simd_quatf(from: V3(0, 1, 0), to: CarParts.X(q.n, s)))
        t.columns.3 = V4(CarParts.X(q.p, s), 1)
        m.append(b, t)
    }
    private static func drl(_ lod: Int) -> [P] {
        let n = [20, 8, 4][min(lod, 2)]
        return Craft.curve([V3(0.760, 0.733, 0), V3(1.000, 0.768, 0), V3(1.200, 0.803, 0), V3(1.368, 0.832, 0)], n).map {
            onHead($0.x, $0.y)
        }
    }
    private static func lampsBody(_ m: Mesh, _ lod: Int) {
        let g = [32, 14, 7][min(lod, 2)]
        CarParts.guide(m, drl(lod), sink: 0.020, V2(0.0080, 0.0080), .lens, CarParts.clear, lod)
        if lod < 2 {
            for (a, y, r) in projectors {
                let q = onHead(a, y)
                CarParts.projector(m, q, simd_normalize(V3(q.n.x * 0.25, 0, 1)), r, sink: 0.030, lod)
            }
            CarParts.guide(
                m, (0...4).map { onHead(mix(1.270, 1.345, Float($0) / 4), mix(0.660, 0.760, Float($0) / 4)) }, sink: 0.022,
                V2(0.018, 0.005), .lens, V3(0.34, 0.15, 0.03), lod)
        }
        for s in [Float(1), -1] {
            for (y, c) in lampsAt {
                let q = onBack(1.030, y)
                lens(m, q, s) {
                    $0.turned(
                        .zero, [V2(0.066, -0.004), V2(0.065, 0.007), V2(0.060, 0.010), V2(0.057, 0.006)], g, .chrome, V3(0.30, 0.30, 0.31))
                    $0.turned(.zero, [V2(0.057, 0.006), V2(0.050, 0.011), V2(0.030, 0.014), V2(0.0004, 0.0148)], g, .lens, c)
                }
            }
            if lod < 2 {
                let q = onHead(1.000, 0.500)
                lens(m, q, s) {
                    $0.turned(
                        .zero, [V2(0.034, -0.030), V2(0.034, -0.010), V2(0.026, -0.005), V2(0.0004, -0.002)], g, .lens,
                        V3(0.24, 0.245, 0.25))
                }
            }
        }
    }
    /// small lamps: along the sides, on the roof edges, over the rear window
    private static func markers(_ m: Mesh, _ k: M, _ side: V3, _ front: V3, _ back: V3, _ lod: Int) {
        for s in [Float(1), -1] {
            for z in [Float(4.030), 1.80, -1.45, -3.520] {
                let q = onSide(z + (z > 4 ? -0.06 : 0), 0.900 - 0.02)
                m.pill(CarParts.X(q.p + q.n * 0.004, s), V3(0.008, 0.012, 0.042), k, side, n: 4, seg: lod == 0 ? 12 : 6)
            }
            let f = onFront(0.880, 2.700).p
            m.pill(CarParts.X(f, s), V3(0.045, 0.012, 0.010), k, front, n: 4, seg: 8)
            let b = onBack(0.980, 2.660).p
            m.pill(CarParts.X(b, s), V3(0.045, 0.014, 0.010), k, back, n: 4, seg: 8)
        }
    }
    private static func highStop(_ m: Mesh, _ k: M, _ c: V3, _ o: Float) {
        m.bar(
            (0...6).map {
                let q = onBack(abs(mix(-0.30, 0.30, Float($0) / 6)), 2.632)
                return V3(mix(-0.30, 0.30, Float($0) / 6), q.p.y, q.p.z - o)
            }, k, c, e: 4, seg: 8, side: V3(0, 1, 0)
        ) { _ in V2(0.013, 0.010) }
    }

    static let wipers = [
        CarParts.Wipe(a: V2(-0.930, 1.105), b: V2(0.000, 1.097), c: V2(0.022, 1.012), sweep: 1.46),
        CarParts.Wipe(a: V2(0.080, 1.117), b: V2(0.975, 1.102), c: V2(0.997, 1.014), sweep: 1.46)
    ]
    private static func plates(_ m: Mesh, _ lod: Int) {
        CarParts.plate(m, V3(0, 0.505, onFront(0, 0.505).p.z + 0.012), back: false, lod)
        CarParts.plate(m, V3(-0.34, 0.520, onBack(0.34, 0.520).p.z - 0.012), back: true, lod)
    }
    private static func outside(_ m: Mesh, _ lod: Int) {
        let fine = lod == 0, k = CarParts.black
        markers(m, .lens, V3(0.34, 0.12, 0.015), V3(0.40, 0.40, 0.40), V3(0.20, 0.006, 0.006), lod)
        highStop(m, .lens, V3(0.22, 0.006, 0.006), 0)
        plates(m, lod)
        // rubber edges down the middle of the doors, sills of the steps, handles inside the glass
        for d in doors {
            for e in [Float(-0.013), 0.013] {
                let n = fine ? 10 : 3
                m.bar(
                    (0...n).map {
                        let q = onSide(d.mid + e, mix(doorY.0 + 0.01, doorY.1 - 0.012, Float($0) / Float(n)))
                        return CarParts.X(q.p + q.n * 0.001, -1)
                    }, .trim, k * 0.8, e: 2.4, seg: fine ? 10 : 4, side: V3(0, 0, 1)
                ) { _ in V2(0.0118, 0.0075) }
            }
            // yellow edge of the step
            if lod < 2 {
                let q = onSide(d.mid, doorY.0 - 0.012)
                m.bar(
                    [V3(-q.p.x - 0.004, q.p.y, d.a + 0.02), V3(-q.p.x - 0.004, q.p.y, d.b - 0.02)], .trim, V3(0.42, 0.30, 0.02), e: 5,
                    seg: 8, side: V3(0, 1, 0)
                ) { _ in V2(0.010, 0.012) }
            }
            if fine {
                let q = onSide(d.button.0, d.button.1)
                m.pill(CarParts.X(q.p, -1), V3(0.010, 0.034, 0.034), .trim, V3(0.05, 0.05, 0.05), n: 5, seg: 14)
                m.pill(CarParts.X(q.p + q.n * 0.008, -1), V3(0.006, 0.020, 0.020), .trim, V3(0.012, 0.23, 0.10), n: 2, seg: 14)
            }
        }
        // frames of the parts of the windows that open
        if lod < 2 {
            for (a, b, s) in vents {
                m.bar(
                    [onSide(a + 0.004, 2.075), onSide((a + b) / 2, 2.075), onSide(b - 0.004, 2.075)].map {
                        CarParts.X($0.p - $0.n * 0.001, s)
                    }, .trim, k, e: 5, seg: fine ? 10 : 5, side: V3(0, 1, 0)
                ) { _ in V2(0.0135, 0.006) }
            }
        }
        // slats of the vents
        let nb = lod == 2 ? 3 : 8
        for i in 0..<nb {
            let y = mix(1.005, 1.295, (Float(i) + 0.5) / Float(nb))
            Assembly.bar(
                m, onBack, { _ in y }, 0.690, sink: 0.012, V2(0.0105, 0.016), .trim, V3(0.030, 0.031, 0.031), lod, n: fine ? 14 : 6)
            let u = mix(0.575, 0.865, (Float(i) + 0.5) / Float(nb))
            m.bar(
                (0...4).map {
                    let q = onSide(mix(-3.655, -4.685, Float($0) / 4), u)
                    return q.p - q.n * 0.012
                }, .trim, V3(0.030, 0.031, 0.031), e: 3.4, seg: fine ? 8 : 4, side: V3(0, 1, 0)
            ) { _ in V2(0.0100, 0.015) }
        }
        if lod < 2 {
            for i in 0..<3 {
                let y = 0.620 + Float(i) * 0.033
                Assembly.bar(
                    m, onFront, { _ in y }, 0.580, sink: 0.012, V2(0.0080, 0.012), .trim, V3(0.022, 0.022, 0.023), lod, n: fine ? 14 : 6)
            }
            // pulls on the engine cover, reflectors, tow cover, fuel flap
            for s in [Float(1), -1] {
                let q = onBack(0.55, 1.420).p
                m.pill(CarParts.X(q, s) - V3(0, 0, 0.004), V3(0.055, 0.016, 0.010), .trim, k, n: 5, seg: 12)
                let r = onBack(1.02, 0.500).p
                m.pill(CarParts.X(r, s), V3(0.050, 0.024, 0.008), .lens, V3(0.30, 0.006, 0.006), n: 6, seg: 12)
            }
            Assembly.flap(m, hull, z: -1.62, y: 0.80, V2(0.090, 0.080), s: -1)
            // lettering, cut from vinyl
            func kerb(_ s: Float, _ z: Float, _ y: Float) -> (V2) -> P {
                { q in
                    let p = onSide(z - s * q.x, y + q.y)
                    return P(p: CarParts.X(p.p, s), n: CarParts.X(p.n, s))
                }
            }
            let l = Lettering.cut(line, "HelveticaNeue-Bold", bend: fine ? 6 : 3)
            m.tint = 1
            for s in [Float(1), -1] { m.vinyl(l, size: 0.150, .paint, one * 1.02, lift: 0.0012, kerb(s, -5.12, 0.70)) }
            m.tint = 0
            let w = Lettering.cut("Entrée", "HelveticaNeue-Medium", bend: 3)
            m.vinyl(w, size: 0.040, .trim, V3(0.55, 0.55, 0.55), lift: 0.0045, kerb(-1, 4.86, 2.385))
            let x = Lettering.cut("Sortie", "HelveticaNeue-Medium", bend: 3)
            for d in doors.dropFirst() { m.vinyl(x, size: 0.040, .trim, V3(0.55, 0.55, 0.55), lift: 0.0045, kerb(-1, d.mid + 0.32, 2.385)) }
        }
    }
    private static let one = CarParts.one

    /// big mirrors on arms that reach forward from the roof
    private static func mirrors(_ m: Mesh, _ lod: Int) {
        for s in [Float(1), -1] {
            let hang = V3(s * 1.410, 1.965, 5.700)
            m.tint = 0
            let root = CarParts.X(onSide(5.02, 2.560).p, s)
            if lod == 3 {
                m.pill(hang, V3(0.110, 0.230, 0.055), .trim, CarParts.black, n: 4, seg: 6)
                m.bar([root, V3(s * 1.385, 2.530, 5.52), hang + V3(0, 0.15, 0)], .trim, CarParts.black, e: 2.6, seg: 4) { _ in
                    V2(0.036, 0.028)
                }
                continue
            }
            let n = [18, 8, 4][lod]
            m.bar(
                Craft.curve(
                    [
                        root - V3(s * 0.05, 0, 0.02), root + V3(s * 0.055, 0.010, 0.10), V3(s * 1.360, 2.560, 5.42),
                        V3(s * 1.408, 2.500, 5.63), V3(s * 1.412, 2.340, 5.702), hang + V3(0, 0.15, 0)
                    ], n), .trim, CarParts.black, e: 2.6, seg: [14, 8, 5][lod]
            ) { t in V2(0.034 - 0.010 * t, 0.024 - 0.004 * t) }
            m.pill(hang, V3(0.115, 0.235, 0.062), .trim, CarParts.black * 1.1, n: 4.6, seg: [26, 14, 7][lod])
            if lod < 2 {
                m.place(hang + V3(0, 0.055, -0.0600), yaw: .pi + s * 0.10) {
                    $0.slab(.zero, 0.096, 0.148, 0.004, 0.030, .chrome, V3(0.80, 0.82, 0.84), seg: 5)
                }
                m.place(hang + V3(0, -0.150, -0.0590), yaw: .pi + s * 0.10, pitch: 0.12) {
                    $0.slab(.zero, 0.094, 0.050, 0.004, 0.024, .chrome, V3(0.80, 0.82, 0.84), seg: 5)
                }
            }
        }
    }

    /// what sits on the roof: air conditioning, batteries, two hatches, an aerial
    private static func roofUnits(_ m: Mesh, _ lod: Int) {
        func pod(_ z0: Float, _ z1: Float, _ w: Float, _ h: Float, _ slope: Float) {
            let n = [16, 8, 4, 2][lod], sg = [36, 20, 12, 8][lod], y = roof((z0 + z1) / 2) - 0.045
            m.tint = 1
            // a flat cowl whose ends run down to the roof, with more rows on the slopes
            var zs: [Float] = []
            let a = min(z0, z1), b = max(z0, z1), ns = [8, 5, 3, 1][lod]
            for i in 0...ns { zs.append(a + slope * Float(i) / Float(ns)) }
            for i in 1...n { zs.append(mix(a + slope, b - slope, Float(i) / Float(n))) }
            for i in 1...ns { zs.append(b - slope + slope * Float(i) / Float(ns)) }
            let rows = zs.map { z -> [V3] in
                let e = min(z - a, b - z), k = Assembly.ease(-0.001, slope, e)
                return (0...sg).map { j in
                    let g = Float(j) / Float(sg) * .pi, c = cos(g), q = sin(g), p: Float = 2 / 5.5
                    return V3((c < 0 ? -1 : 1) * pow(abs(c), p) * w * (0.94 + 0.06 * k), y + pow(max(q, 0), p) * (h * k + 0.004), z)
                }
            }
            m.weave(rows, .paint, wrap: false, uv: { i, j in V2(Float(j), Float(i)) * 0.1 }) { _, _ in (one, 1) }
            m.tint = 0
        }
        pod(4.35, 1.95, 0.88, 0.250, 0.42)
        pod(0.55, -2.05, 0.92, 0.285, 0.30)
        pod(-2.60, -5.15, 0.88, 0.235, 0.36)
        if lod > 1 { return }
        let k = V3(0.030, 0.031, 0.032), g = lod == 0 ? 22 : 10
        for z in [Float(-0.20), -0.98] {
            let y = roof(z) - 0.045 + 0.2885
            m.turned(V3(0, y, z), [V2(0.300, -0.01), V2(0.300, 0.012), V2(0.285, 0.018), V2(0.275, 0.006)], g + 12, .trim, k)
            m.turned(V3(0, y, z), [V2(0.275, 0.006), V2(0.0004, 0.006)], g, .flat, V3(0.006, 0.006, 0.006))
            for i in 0..<6 {
                let r = 0.045 + Float(i) * 0.042
                m.turned(
                    V3(0, y + 0.009, z), [V2(r + 0.006, 0), V2(r + 0.006, 0.004), V2(r - 0.006, 0.004), V2(r - 0.006, 0)], g + 6, .trim, k)
            }
        }
        for s in [Float(1), -1] {
            for (a, b) in [(Float(3.80), Float(2.50)), (-3.05, -4.70)] {
                let q: Float = 0.848
                for i in 0..<5 {
                    let y = roof(a) + 0.020 + Float(i) * 0.030
                    m.bar([V3(s * (q + 0.034), y, a), V3(s * (q + 0.034), y, b)], .trim, k, e: 4, seg: 6, side: V3(0, 1, 0)) { _ in
                        V2(0.0085, 0.010)
                    }
                }
            }
        }
        m.tint = 1
        for z in [Float(1.25)] { m.pill(V3(0, roof(z) - 0.005, z), V3(0.36, 0.034, 0.30), .paint, one, n: 7, seg: 20) }
        m.tint = 0
        m.turned(
            V3(0.35, roof(4.75) - 0.012, 4.75), [V2(0.045, 0), V2(0.043, 0.030), V2(0.030, 0.050), V2(0.0004, 0.056)], g, .trim,
            CarParts.black)
        m.bar([V3(-0.35, 2.76, 4.70), V3(-0.35, 3.02, 4.60)], .trim, CarParts.black, e: 2, seg: 6) { _ in V2(0.005, 0.005) }
    }

    // ---- inside
    static let floor: Float = 0.375
    private static let step: Float = 0.600, pole = V3(0.42, 0.27, 0.012)
    /// seats: x, z, height of the floor, facing 1 forward, -1 backward, and whether passengers take it (over the rear wheels and above the rear step there is no floor for their feet)
    static let seats: [(Float, Float, Float, Float, Bool)] = {
        var o: [(Float, Float, Float, Float, Bool)] = []
        for z in [Float(1.90), 1.13, 0.36, -0.41, -1.18] { o += [(1.00, z, floor, 1, true), (0.555, z, floor, 1, true)] }
        o += [(1.00, -1.95, floor + 0.10, 1, true), (0.555, -1.95, floor + 0.10, 1, true)]
        for z in [Float(1.90), 1.13] { o += [(-1.00, z, floor, 1, true), (-0.555, z, floor, 1, true)] }
        o += [
            (-1.00, -1.18, floor, 1, true), (-0.555, -1.18, floor, 1, true), (-1.00, -1.95, floor + 0.10, 1, true),
            (-0.555, -1.95, floor + 0.10, 1, true)
        ]
        for x in [Float(1.00), 0.555, -1.00, -0.555] { o.append((x, -2.85, step + 0.26, 1, abs(x) < 0.8)) }
        o += [(1.00, -3.95, step, 1, true), (0.555, -3.95, step, 1, true)]
        for x in [Float(1.00), 0.52, 0.04, -0.44, -0.92] { o.append((x, -5.00, step + 0.02, 1, x > -0.9)) }
        return o
    }()
    private static func seat(_ m: Mesh, _ q: (Float, Float, Float, Float, Bool), _ lod: Int) {
        let cloth = V3(0.018, 0.085, 0.085), shell = V3(0.16, 0.165, 0.165), g = [12, 7, 5][lod], w: Float = 0.208
        m.place(V3(q.0, q.2, q.1), yaw: q.3 > 0 ? 0 : .pi) { b in
            b.pill(V3(0, 0.440, 0.02), V3(w, 0.036, 0.215), .canvas, cloth, n: 5, seg: g)
            b.pill(V3(0, 0.745, -0.225), V3(w, 0.300, 0.030), .canvas, cloth, n: 5, pitch: -0.16, seg: g)
            b.pill(V3(0, 0.990, -0.262), V3(w * 0.98, 0.048, 0.034), .canvas, V3(0.10, 0.33, 0.24), n: 5, pitch: -0.16, seg: g)
            if lod < 2 {
                b.pill(V3(0, 0.735, -0.258), V3(w + 0.008, 0.310, 0.022), .trim, shell, n: 5, pitch: -0.16, seg: g)
                b.pill(V3(0, 0.400, 0.00), V3(w * 0.9, 0.022, 0.20), .trim, shell, n: 5, seg: g)
                if q.2 < 0.8 { b.box(V3(0, 0.20, -0.02), V3(0.05, 0.40, 0.06), .trim, V3(0.05, 0.05, 0.05)) }
                b.bar(
                    Craft.curve(
                        [V3(-0.17, 1.020, -0.285), V3(-0.145, 1.055, -0.305), V3(0.145, 1.055, -0.305), V3(0.17, 1.020, -0.285)],
                        lod == 0 ? 10 : 4), .trim, pole, e: 2, seg: lod == 0 ? 8 : 4
                ) { _ in V2(0.0095, 0.0095) }
            }
        }
    }
    private static func cabin(_ m: Mesh, _ lod: Int) {
        let l = min(lod, 2), grey = V3(0.115, 0.12, 0.122), light = V3(0.50, 0.50, 0.485), g = [12, 7, 4][l]
        // floor, the higher part behind, ceiling
        func slab(_ x0: Float, _ x1: Float, _ z0: Float, _ z1: Float, _ y0: Float, _ y1: Float, _ k: Float = 1) {
            m.box(V3((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2), V3(x1 - x0, y1 - y0, z1 - z0), .flat, grey * k)
        }
        for (a, b, x) in [
            (Float(-5.45), wb - 0.60, Float(1.19)), (wb - 0.60, wb + 0.60, 0.755), (wb + 0.60, wf - 0.60, 1.19),
            (wf - 0.60, wf + 0.60, 0.755), (wf + 0.60, 4.90, 1.19), (4.90, 5.30, 0.95)
        ] { slab(-x, x, a, b, floor - 0.04, floor) }
        slab(-0.66, 1.19, -5.45, wb - 0.60, floor, step, 1.05)
        slab(-0.60, 0.755, wb - 0.60, -2.55, floor, step, 1.05)
        slab(-1.18, 1.18, -5.50, -4.80, step, step + 0.225, 0.9)
        for s in [Float(1), -1] {
            slab(min(s * 0.345, s * 0.755), max(s * 0.345, s * 0.755), wb - 0.60, -2.30, floor, step + 0.26, 0.95)
            slab(min(s * 0.345, s * 1.19), max(s * 0.345, s * 1.19), -2.30, -1.62, floor, floor + 0.10, 0.95)
        }
        m.ao = 0.85
        m.box(V3(0, 2.440, -0.35), V3(2.05, 0.03, 9.9), .flat, light)
        for s in [Float(1), -1] { m.box(V3(s * 0.62, 2.418, -0.45), V3(0.16, 0.022, 9.0), .trim, V3(0.72, 0.72, 0.70)) }
        m.ao = 1
        for s in [Float(1), -1] {
            for z in [wf, wb] {
                let x0 = s * 0.755, x1 = s * 1.235, a = z - 0.60, b = z + 0.60, t: Float = 1.060, c = V3(0.17, 0.175, 0.175)
                m.quad(V3(x0, t, a), V3(x1, t, a), V3(x1, t, b), V3(x0, t, b), .trim, c, n: V3(0, 1, 0))
                m.quad(V3(x0, floor, a), V3(x0, t, a), V3(x0, t, b), V3(x0, floor, b), .trim, c, n: V3(-s, 0, 0))
                for (q, k) in [(a, Float(-1)), (b, 1)] {
                    m.quad(V3(x0, floor, q), V3(x1, floor, q), V3(x1, t, q), V3(x0, t, q), .trim, c, n: V3(0, 0, k))
                }
            }
        }
        for q in seats { seat(m, q, l) }
        let pole = l == 2 ? pole * 0.8 : pole
        // poles from floor to ceiling, rails under the ceiling with straps
        for (x, z) in [
            (Float(-0.32), Float(2.30)), (0.32, 1.52), (-0.32, 0.98), (-0.30, -0.56), (0.32, 0.75), (0.32, -0.80), (-0.32, -1.55),
            (0.32, -2.35), (-0.32, -3.45), (-0.98, 0.95), (-0.98, -0.60), (-0.62, 3.93), (0.05, 0.10)
        ] {
            m.bar([V3(x, floor, z), V3(x, 2.43, z)], .trim, pole, e: 2, seg: g) { _ in V2(0.0165, 0.0165) }
            if l < 2 && abs(x) < 0.5 { m.pill(V3(x, 1.42, z), V3(0.030, 0.045, 0.030), .trim, V3(0.24, 0.012, 0.010), n: 5, seg: 8) }
        }
        for s in [Float(1), -1] {
            m.bar([V3(s * 0.34, 2.05, 2.30), V3(s * 0.34, 2.05, -3.45)], .trim, pole, e: 2, seg: g) { _ in V2(0.0155, 0.0155) }
            if l < 2 {
                for i in 0..<9 {
                    let z = 1.95 - Float(i) * 0.62
                    m.bar([V3(s * 0.34, 2.05, z), V3(s * 0.34, 1.90, z)], .trim, V3(0.02, 0.02, 0.02), e: 4, seg: 5) { _ in V2(0.012, 0.003)
                    }
                    m.turnedRing(V3(s * 0.34, 1.855, z), 0.045, 0.0065, l == 0 ? 14 : 8, V3(0.35, 0.36, 0.36))
                }
            }
        }
        if l < 2 {
            for (x, z) in [(Float(-0.62), Float(3.93)), (-0.98, 0.95), (-0.30, -0.56)] {
                m.pill(V3(x, 1.42, z + 0.05), V3(0.055, 0.095, 0.040), .trim, V3(0.10, 0.33, 0.24), n: 6, seg: 12)
                m.pill(V3(x, 1.445, z + 0.088), V3(0.036, 0.034, 0.005), .lens, V3(0.02, 0.03, 0.05), n: 6, seg: 10)
            }
        }
        // the driver's place: desk, wall and seat behind
        let dk = V3(0.022, 0.0225, 0.024)
        m.box(V3(0.60, 0.445, 4.36), V3(1.20, 0.15, 1.24), .trim, dk * 1.6)
        m.pill(driver + V3(0, -0.320, 0.02), V3(0.085, 0.170, 0.110), .trim, dk, n: 5, seg: g)
        m.pill(V3(0, 0.860, 5.300), V3(1.10, 0.110, 0.260), .trim, dk, n: 5, seg: g * 2)
        m.pill(V3(0.62, 0.960, 5.080), V3(0.50, 0.115, 0.190), .trim, dk, n: 4, pitch: 0.35, seg: g * 2)
        m.box(V3(0, 0.56, 5.30), V3(1.70, 0.46, 0.30), .trim, dk)
        m.box(V3(0.70, 1.10, 3.80), V3(1.02, 1.50, 0.035), .trim, V3(0.050, 0.052, 0.054))
        m.box(V3(0.20, 0.945, 4.22), V3(0.035, 0.85, 0.85), .trim, V3(0.050, 0.052, 0.054))
        m.bar([V3(0.20, 1.40, 3.80), V3(0.20, 1.40, 4.62), V3(0.20, 0.72, 4.66)], .trim, pole, e: 2, seg: g) { _ in V2(0.016, 0.016) }
        m.pill(driver + V3(0, -0.105, 0.05), V3(0.235, 0.070, 0.235), .canvas, dk * 1.3, n: 4.5, seg: g * 2)
        m.pill(driver + V3(0, 0.265, -0.225), V3(0.225, 0.360, 0.065), .canvas, dk * 1.3, n: 4, pitch: -0.14, seg: g * 2)
        m.pill(driver + V3(0, 0.680, -0.290), V3(0.130, 0.095, 0.045), .canvas, dk * 1.3, n: 3.4, pitch: -0.14, seg: g * 2)
        let wc = driver + rim.0
        m.bar([wc - V3(0, 0.02, 0), wc + V3(0, -0.36, 0.20)], .trim, dk, e: 3, seg: g) { _ in V2(0.045, 0.045) }
        if l < 2 {
            m.place(V3(0.62, 1.062, 5.010), yaw: .pi, pitch: 0.55) {
                $0.slab(.zero, 0.17, 0.060, 0.004, 0.02, .lens, V3(0.012, 0.016, 0.022))
            }
            m.pill(V3(0.10, 1.09, 5.05), V3(0.11, 0.08, 0.02), .lens, V3(0.012, 0.014, 0.018), n: 6, pitch: 0.4, seg: 12)
        }
    }
    /// where the driver sits, and the steering wheel seen from there: its middle, how far it leans, its radius
    static let driver = V3(0.62, 0.990, 4.330), rim: (V3, Float, Float) = (V3(0, 0.330, 0.470), .pi / 2 - 0.62, 0.215)

    // ---- what shines
    static func lights(_ part: Int, _ lod: Int) -> Mesh {
        let m = Mesh(), w = V3(1, 0.96, 0.90), halo: Float = lod == 0 ? 0.7 : 1.9
        func spot(_ y: Float, _ k: M, _ c: V3, _ ss: [Float]) {
            let q = onBack(1.030, y)
            for s in ss {
                lens(m, q, s) {
                    $0.turned(
                        .zero, [V2(0.055, 0.0085), V2(0.049, 0.0135), V2(0.030, 0.0165), V2(0.0004, 0.0175)], lod == 0 ? 18 : 8, k, c)
                }
            }
        }
        switch part {
        case 0:
            CarParts.guide(m, drl(1), sink: 0.0150, V2(0.0085, 0.0084), .head, w, 1)
            for (a, y, r) in projectors {
                let q = onHead(a, y)
                for s in [Float(1), -1] {
                    m.pill(CarParts.X(q.p - q.n * 0.020, s), V3(r * 0.92, r * 0.92, 0.010), .head, w * 0.8, n: 2, seg: 14)
                }
            }
            spot(lampsAt[1].0, .tail, red * 0.6, [1, -1])
            markers(m, .tail, amber * 0.45, V3(1, 0.95, 0.85) * 0.35, red * 0.5, 1)
            let at: Float = lod == 0 ? 2.405 : 2.402
            for s in [Float(1), -1] {
                m.quad(
                    V3(s * 0.62 - 0.075, at, -4.95), V3(s * 0.62 + 0.075, at, -4.95), V3(s * 0.62 + 0.075, at, 4.05),
                    V3(s * 0.62 - 0.075, at, 4.05), .lamp, warm * 0.30, n: V3(0, -1, 0))
            }
            if lod > 0 { lit(m) }
            m.tint = 1
            for s in [Float(1), -1] {
                let q = onHead(1.10, 0.68).p, t = onBack(1.03, 0.905).p
                Assembly.glow(m, CarParts.X(q, s) + V3(0, 0, 0.12), V3(0, 0, 1), V2(0.28, 0.24) * halo, V3(1, 0.90, 0.72))
                Assembly.glow(m, CarParts.X(t, s) - V3(0, 0, 0.08), V3(0, 0, -1), V2(0.17, 0.18) * halo, V3(0.55, 0.012, 0.006))
            }
            m.tint = 0
        case 1:
            spot(lampsAt[2].0, .signal, red, [1, -1])
            spot(lampsAt[4].0, .signal, red, [1, -1])
            highStop(m, .signal, red, 0.004)
            m.tint = 1
            for s in [Float(1), -1] {
                Assembly.glow(m, CarParts.X(onBack(1.030, 1.205).p, s) - V3(0, 0, 0.09), V3(0, 0, -1), V2(0.2, 0.1), V3(1.6, 0.034, 0.016))
            }
            m.tint = 0
        default:
            let s: Float = part == 2 ? 1 : -1
            spot(lampsAt[3].0, .signal, amber, [s])
            CarParts.guide(
                m, (0...4).map { onHead(mix(1.270, 1.345, Float($0) / 4), mix(0.660, 0.760, Float($0) / 4)) }, sink: 0.012,
                V2(0.018, 0.005), .signal, amber, 1, sides: [s])
            let q = onSide(4.0, 0.80)
            m.pill(CarParts.X(q.p + q.n * 0.004, s), V3(0.012, 0.020, 0.040), .signal, amber, n: 3, seg: 10)
        }
        return m
    }
    /// the lit windows of a bus so far away that its inside is no longer drawn: a bright line only under the ceiling, the green of the seats, yellow poles, some people against the light, and the driver behind the windscreen. As bright on average as the real inside at the distance where the two change over
    private static func lit(_ m: Mesh) {
        // so dark a colour is stored in few steps, so these are steps
        func c(_ r: Float, _ g: Float, _ b: Float) -> V3 {
            let q = V3(r, g, b) / 255
            return q * q
        }
        let dark = c(3, 3, 2), dim = c(5, 5, 4), warm = c(7, 7, 5), strip = c(15, 14, 11), green = c(3, 7, 6), pole = c(12, 9, 2),
            cloth = c(3, 3, 4), skin = c(9, 7, 5)
        func quad(_ p: [V3], _ n: V3, _ s: Float, _ lo: V3, _ hi: V3) {
            let v = p.enumerated().map { m.add(CarParts.X($0.1, s), CarParts.X(n, s), .zero, $0.0 < 2 ? lo : hi) },
                a =
                    simd_dot(
                        simd_cross(CarParts.X(p[1], s) - CarParts.X(p[0], s), CarParts.X(p[2], s) - CarParts.X(p[0], s)), CarParts.X(n, s))
                    > 0
            m.tri(v[0], v[a ? 1 : 2], v[a ? 2 : 1], .lamp)
            m.tri(v[0], v[a ? 2 : 3], v[a ? 3 : 2], .lamp)
        }
        func side(_ s: Float, _ a: Float, _ b: Float, _ lo: Float, _ hi: Float, _ k0: V3, _ k1: V3, _ out: Float = 0.004) {
            quad(
                [(a, lo), (b, lo), (b, hi), (a, hi)].map {
                    let h = onSide($0.0, $0.1)
                    return h.p + h.n * out
                }, V3(1, 0, 0), s, k0, k1)
        }
        func pane(_ s: Float, _ a: Float, _ b: Float, _ lo: Float, _ hi: Float, _ seats: Bool = true) {
            if lo < 1 { side(s, a, b, lo, 1.05, dim, dim) }
            let y = max(lo, 1.05), h: Float = seats ? 1.42 : 1.36
            side(s, a, b, y, h, seats ? green : dim, seats ? green : dark)
            side(s, a, b, h, 1.92, dark, dim)
            side(s, a, b, 1.92, hi - 0.10, dim, warm)
            side(s, a, b, hi - 0.10, hi, strip, strip)
            let z = mix(a, b, 0.62)
            side(s, z, z + 0.05, y, hi - 0.10, pole, pole, 0.007)
        }
        for (a, b) in [(Float(2.455), Float(3.940)), (0.915, 2.405), (-1.990, -0.500), (-3.510, -2.040)] {
            pane(-1, a, b, sill, a > 2.4 ? signY : head, a < 2.4)
        }
        for d in doors {
            pane(-1, d.a + 0.06, d.mid - 0.05, 0.46, 2.35, false)
            pane(-1, d.mid + 0.05, d.b - 0.06, 0.46, 2.35, false)
        }
        for (a, b) in [(Float(2.640), Float(4.060)), (1.130, 2.590), (-0.380, 1.080), (-1.890, -0.430), (-3.400, -1.940), (-4.830, -3.450)]
        { pane(1, a, b, sill, head, a < 2) }
        for (s, z, y) in [
            (Float(-1), Float(1.80), Float(0)), (-1, -1.18, 0.02), (-1, -2.85, 0.16), (-1, 0.20, 0.42), (1, 1.90, 0), (1, 0.36, 0.02),
            (1, -1.18, 0), (1, -3.95, 0.16), (1, 2.90, 0.44)
        ] {
            side(s, z - 0.24, z + 0.24, sill, 1.36 + y, cloth, cloth, 0.010)
            side(s, z - 0.10, z + 0.11, 1.38 + y, 1.62 + y, skin, cloth, 0.010)
        }
        /// the windscreen is bent, so everything behind it is drawn in small pieces
        func screen(_ a: Float, _ b: Float, _ lo: Float, _ hi: Float, _ k0: V3, _ k1: V3, _ out: Float = 0.012) {
            let n = Int(ceil((b - a) / 0.13)), u = Int(ceil((hi - lo) / 0.25))
            for i in 0..<n {
                for j in 0..<u {
                    func x(_ i: Int) -> Float { mix(a, b, Float(i) / Float(n)) }
                    let t0 = Float(j) / Float(u), t1 = Float(j + 1) / Float(u), y0 = mix(lo, hi, t0), y1 = mix(lo, hi, t1)
                    quad(
                        [(x(i), y0), (x(i + 1), y0), (x(i + 1), y1), (x(i), y1)].map {
                            let h = onFront(abs($0.0), $0.1)
                            return V3($0.0, h.p.y, h.p.z) + V3($0.0 < 0 ? -h.n.x : h.n.x, h.n.y, h.n.z) * out
                        }, V3(0, 0, 1), 1, mix3(k0, k1, t0), mix3(k0, k1, t1))
                }
            }
        }
        screen(-0.98, 0.20, 1.10, 1.46, dark, dark)
        screen(-0.98, 0.20, 1.46, 2.06, dark, dim)
        screen(0.20, 1.00, 1.10, 1.84, cloth, dark)
        screen(0.20, 1.00, 1.84, 2.06, dark, dim)
        screen(-0.98, 1.00, 2.06, 2.24, dim, warm)
        let near: Float = 0.018
        screen(-0.34, -0.06, 1.12, 1.42, green, green, near)
        screen(-0.02, 0.17, 1.12, 1.36, green, green, near)
        for x in [Float(-0.62), -0.36, 0.17] { screen(x, x + 0.035, 1.10, 2.16, pole, pole, near + 0.003) }
        screen(0.42, 0.82, 1.10, 1.47, c(4, 4, 5), c(5, 5, 6), near)
        screen(0.55, 0.69, 1.49, 1.71, skin, c(5, 4, 3), near)
        screen(-0.90, -0.68, 1.10, 1.62, cloth, cloth, near)
        screen(-0.85, -0.73, 1.64, 1.84, skin, cloth, near)
    }

    // ---- wheels: steel, with nuts in the open. The rear ones are twins, so their face lies deep
    static func wheel(_ m: Mesh, _ c: V3, twin: Bool, _ lod: Int, side: Float) {
        let w = CarParts.Rim(R: wr, hw: 0.150, rim: 0.286, design: 3), b = Mesh(), r = w.rim, h = w.hw, g = [80, 40, 18, 10][lod],
            st = V3(0.40, 0.405, 0.41)
        CarParts.tyre(b, w, lod)
        let face: [V2] =
            twin
            ? [
                V2(r + 0.002, h - 0.010), V2(r + 0.001, h - 0.001), V2(r - 0.010, h - 0.004), V2(r - 0.016, h - 0.016),
                V2(r - 0.022, h - 0.060), V2(r - 0.030, h - 0.110), V2(r - 0.060, h - 0.128), V2(0.190, h - 0.124), V2(0.105, h - 0.124)
            ]
            : [
                V2(r + 0.002, h - 0.010), V2(r + 0.001, h - 0.001), V2(r - 0.010, h - 0.004), V2(r - 0.016, h - 0.014),
                V2(r - 0.024, h - 0.034), V2(r - 0.050, h - 0.030), V2(0.200, h + 0.004), V2(0.180, h + 0.010), V2(0.105, h + 0.010)
            ]
        let yf = twin ? h - 0.124 : h + 0.010
        b.ao = twin ? 0.8 : 1
        b.turned(.zero, lod < 2 ? Craft.eased(face, 0.010) : face, g, .trim, st)
        b.ao = 1
        let hub: [V2] =
            twin
            ? [V2(0.105, yf - 0.004), V2(0.103, h - 0.050), V2(0.098, h - 0.030), V2(0.084, h - 0.022), V2(0.0004, h - 0.022)]
            : [V2(0.105, yf - 0.004), V2(0.090, yf + 0.022), V2(0.080, yf + 0.030), V2(0.0004, yf + 0.032)]
        b.turned(.zero, lod < 2 ? Craft.eased(hub, 0.008) : hub, max(g / 2, 8), .trim, twin ? V3(0.13, 0.13, 0.13) : V3(0.20, 0.205, 0.21))
        if lod < 2 {
            for k in 0..<10 {
                let a = (Float(k) + 0.5) / 10 * 2 * .pi
                b.turned(
                    V3(cos(a) * 0.1675, yf, -sin(a) * 0.1675),
                    [V2(0.0210, 0), V2(0.0205, 0.004), V2(0.0160, 0.005), V2(0.0155, 0.022), V2(0.0120, 0.026), V2(0.0004, 0.026)],
                    lod == 0 ? 12 : 6, .chrome, V3(0.26, 0.26, 0.27))
                let q = (Float(k)) / 10 * 2 * .pi, y = twin ? yf - 0.0005 : h - 0.0120
                if !twin || true {
                    let hole = Mesh()
                    hole.turned(
                        .zero, [V2(0.0245, -0.004), V2(0.0245, 0.0015), V2(0.0215, 0.0020), V2(0.0215, 0.0005), V2(0.0004, 0.0005)],
                        lod == 0 ? 16 : 8, .flat, V3(0.004, 0.004, 0.004))
                    let rr: Float = twin ? 0.2130 : 0.2170, tilt: Float = twin ? 0 : 0.62
                    var t = simd_float4x4(simd_quatf(angle: q, axis: V3(0, 1, 0)) * simd_quatf(angle: -tilt, axis: V3(0, 0, 1)))
                    let o = simd_quatf(angle: q, axis: V3(0, 1, 0)).act(V3(rr, y, 0))
                    t.columns.3 = V4(o, 1)
                    b.append(hole, t)
                }
            }
        }
        for s in side == 0 ? [Float(1), -1] : [side] {
            var t = simd_float4x4(simd_quatf(angle: s > 0 ? -.pi / 2 : .pi / 2, axis: V3(0, 0, 1)))
            t.columns.3 = V4(c, 1)
            m.append(b, t)
        }
    }
}

extension Mesh {
    /// a thin ring: grab loops and steering wheels. flat: lying in x and z, otherwise standing in y and z
    func turnedRing(_ c: V3, _ R: Float, _ r: Float, _ n: Int, _ col: V3, flat: Bool = false) {
        let g = n > 30 ? 10 : 6
        weave(
            (0...n).map { i in
                let a = Float(i) / Float(n) * 2 * .pi, d = flat ? V3(cos(a), 0, sin(a)) : V3(0, cos(a), sin(a)),
                    k = flat ? V3(0, 1, 0) : V3(1, 0, 0)
                return (0..<g).map { j in
                    let e = Float(j) / Float(g) * 2 * .pi * (flat ? 1 : 1)
                    return c + d * (R + cos(e) * r) + k * (sin(e) * r)
                }
            }, .trim, wrap: true, uv: { i, j in V2(Float(i) * 0.1, Float(j) * 0.1) }
        ) { _, _ in (col, 1) }
    }
}

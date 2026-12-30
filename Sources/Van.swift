import Foundation
import simd

/// The delivery van: tall box, short nose, black bumpers, sliding door, two doors at the back.
enum VanCar {
    typealias P = CarForm.P
    typealias K = CarForm.K
    static let wr: Float = 0.34, wf: Float = 1.60, wb: Float = -1.55, arch: Float = 0.390
    private static let nose = Curve([
        (0.12, 2.400), (0.22, 2.480), (0.34, 2.532), (0.52, 2.550), (0.72, 2.538), (0.88, 2.500), (0.98, 2.440), (1.06, 2.330),
        (1.20, 2.020)
    ])
    private static let back = Curve([
        (0.12, -2.460), (0.24, -2.525), (0.40, -2.548), (1.00, -2.546), (1.60, -2.528), (2.00, -2.500), (2.15, -2.478), (2.32, -2.430)
    ])
    private static let deck = Curve([
        (-2.60, 1.60), (0.90, 1.300), (1.30, 1.235), (1.70, 1.190), (1.95, 1.140), (2.15, 1.075), (2.35, 0.978), (2.50, 0.860),
        (2.60, 0.760)
    ])
    private static let roof = Curve([
        (-2.60, 2.195), (-2.20, 2.236), (-1.20, 2.250), (0.00, 2.250), (0.45, 2.238), (0.80, 2.180), (1.15, 2.030), (1.60, 1.720)
    ])
    /// pressed panels on the cargo sides: middle and half size (z, y)
    private static let panels: [(V2, V2)] = [
        (V2(-0.315, 1.655), V2(0.500, 0.300)), (V2(-1.615, 1.655), V2(0.600, 0.300)), (V2(-0.330, 0.835), V2(0.470, 0.150))
    ]
    private static func press(_ y: Float, _ z: Float) -> Float {
        var d: Float = 0
        for (c, h) in panels {
            let q = simd_abs(V2(z, y) - c) - h + 0.05, e = len(simd_max(q, .zero)) + min(max(q.x, q.y), 0) - 0.05
            if e < 0.012 { d += Assembly.ease(0.010, -0.010, e) }
        }
        return d
    }
    private static func side(_ y: Float, _ z: Float) -> Float {
        let n = max(z - 0.7, 0) / 1.85, q = max(-z - 1.6, 0) / 0.95
        var x: Float = 0.958 - 0.075 * n * n * n - 0.012 * q * q * q
        let v = CarForm.plus(y - 1.15, 0.035)
        x -= 0.058 * v + 0.046 * v * v
        x -= 0.075 * CarForm.plus(0.46 - y, 0.04)
        x -= 0.42 * CarForm.plus(0.275 - y, 0.012)
        var swell: Float = 0
        for w in [wf, wb] {
            let r = len(V2(z - w, (y - wr) * 0.94))
            if r < 0.70 {
                swell += 0.012 * Assembly.ease(0.66, 0.42, r)
                swell += 0.0045 * Assembly.ease(0.4285, 0.4225, len(V2(z - w, y - wr)))
            }
        }
        x += swell
        if z < 0.35 && z > -2.3 { x -= 0.0075 * press(y, z) }
        return x
    }
    private static func body(_ x: Float, _ y: Float, _ z: Float) -> Float {
        let u = x / 0.92, u2 = u * u, u6 = u2 * u2 * u2, a = (x - side(y, z)) * 0.96, f = (z - (nose(y) - 0.110 * u2 - 0.150 * u6)) * 0.92,
            r = ((back(y) + 0.012 * u2 + 0.030 * u6) - z) * 0.98
        var t = deck(z) - 0.045 * u2
        let line: Float = 0.60 - 0.10 * (z - 1.9)
        t += 0.014 * Assembly.ease(1.7, 2.0, z) * Assembly.ease(line + 0.03, line - 0.03, x) * smooth(2.5, 2.25, z)
        var d = CarForm.smax(a, f, 0.17)
        d = CarForm.smax(d, r, 0.085)
        d = CarForm.smax(d, (y - t) * 0.95, 0.080)
        return CarForm.smax(d, 0.190 - y, 0.05)
    }
    private static func box(_ x: Float, _ y: Float, _ z: Float) -> Float {
        let u = x / 0.8, u2 = u * u, a = (x - side(y, z)) * 0.96,
            ws: Float = 2.000 - 1.06 * (y - 1.12) + 0.12 * (y - 1.12) * (2.05 - y) - 0.115 * u2 - 0.040 * u2 * u2, f = (z - ws) * 0.690,
            r = ((back(y) + 0.012 * u2 + 0.030 * u2 * u2 * u2) - z) * 0.98
        let rib: Float =
            0.0045 * Assembly.ease(0.25, 0.05, z) * Assembly.ease(-2.35, -2.2, z) * Assembly.ease(0.62, 0.56, x)
            * smooth(-0.2, 0.7, cos(z * 2 * .pi / 0.36))
        let t = (y - (roof(z) - 0.040 * u2 + rib)) * 0.98
        var d = CarForm.smax(a, f, 0.085)
        d = CarForm.smax(d, r, 0.085)
        return CarForm.smax(CarForm.smax(d, t, 0.120), 1.02 - y, 0.04)
    }
    static let hull = Hull(y0: 1.05, zf: 1.55, zb: -1.95) { q in
        CarForm.smin(body(q.x, q.y, q.z), box(q.x, q.y, q.z), mix(0.0006, 0.022, Assembly.ease(0.75, 1.50, q.z)))
    }  // the flank is one sheet: a soft joint there would leave a ridge

    // ---- outlines
    static let dlo = Line(
        CarForm.loop([
            V3(1.742, 1.168, 0.035), V3(1.360, 1.560, 0), V3(1.010, 1.918, 0.055), V3(0.780, 1.968, 0), V3(0.445, 1.975, 0.040),
            V3(0.430, 1.550, 0), V3(0.425, 1.140, 0.045), V3(0.950, 1.118, 0), V3(1.300, 1.112, 0)
        ]))
    static let doorF = Line(
        CarForm.loop([
            V3(0.360, 0.335, 0.030), V3(0.362, 1.150, 0), V3(0.372, 2.035, 0.050), V3(0.800, 2.026, 0), V3(1.065, 1.955, 0.050),
            V3(1.300, 1.710, 0), V3(1.525, 1.475, 0.060), V3(1.528, 0.880, 0.050), V3(1.400, 0.800, 0), V3(1.240, 0.665, 0),
            V3(1.165, 0.500, 0), V3(1.150, 0.335, 0.030)
        ]))
    static let doorS = Line(
        CarForm.loop([
            V3(0.335, 0.335, 0.030), V3(0.337, 1.150, 0), V3(0.347, 2.035, 0.050), V3(-0.945, 2.045, 0.050), V3(-0.955, 1.000, 0),
            V3(-0.955, 0.335, 0.030)
        ]))
    static let bonnet = Line(
        CarForm.loop([
            V3(-1, 2.018, 0.02), V3(0, 2.018, 0), V3(0.350, 1.996, 0), V3(0.660, 1.926, 0), V3(0.780, 1.905, 0.040), V3(0.806, 2.040, 0),
            V3(0.780, 2.200, 0.060), V3(0.600, 2.330, 0), V3(0.350, 2.388, 0), V3(0.100, 2.402, 0), V3(-0.100, 2.402, 0.02),
            V3(-1, 2.402, 0.02)
        ]))
    static let rearO = Line(
        CarForm.loop([V3(-1, 0.500, 0.02), V3(0.790, 0.500, 0.050), V3(0.818, 1.200, 0), V3(0.768, 2.060, 0.070), V3(-1, 2.075, 0.02)]))
    static let backO = Line(
        CarForm.loop([V3(0.090, 1.400, 0.050), V3(0.665, 1.400, 0.055), V3(0.640, 1.905, 0.060), V3(0.090, 1.915, 0.050)]))
    static let headO = Line(
        CarForm.loop(
            [
                V3(0.585, 0.735, 0.024), V3(0.760, 0.742, 0), V3(0.900, 0.782, 0), V3(1.030, 0.890, 0), V3(1.135, 1.040, 0.022),
                V3(1.010, 1.030, 0), V3(0.830, 0.968, 0), V3(0.590, 0.880, 0.026)
            ], 0.008))
    static let tailO = Line(
        CarForm.loop(
            [
                V3(0.832, 0.760, 0.020), V3(0.985, 0.775, 0.024), V3(0.990, 1.080, 0), V3(0.978, 1.400, 0.030), V3(0.826, 1.425, 0.020),
                V3(0.836, 1.080, 0)
            ], 0.008))
    static let grilleO = Line(
        CarForm.loop(
            [
                V3(-1, 0.700, 0.01), V3(0.440, 0.704, 0), V3(0.548, 0.735, 0.022), V3(0.548, 0.850, 0.026), V3(0.350, 0.872, 0),
                V3(-1, 0.878, 0.01)
            ], 0.008))
    static let intakeO = Line(
        CarForm.loop(
            [V3(-1, 0.300, 0.01), V3(0.560, 0.300, 0.03), V3(0.600, 0.360, 0.02), V3(0.560, 0.440, 0.03), V3(-1, 0.446, 0.01)], 0.008))
    static let fogO = Line(
        (0..<40).map {
            let a = Float($0) / 40 * 2 * .pi
            return V2(0.735 + 0.052 * cos(a), 0.385 + 0.046 * sin(a))
        })
    static let bumperO = Line(
        CarForm.loop([V3(1.90, 0.05, 0.01), V3(3.0, 0.05, 0.01), V3(3.0, 0.585, 0.01), V3(2.30, 0.592, 0), V3(1.90, 0.640, 0.01)]))
    static func round(_ q: V3) -> V2 { q.z > 0 ? V2(1.0 * atan2(q.x, q.z - 1.65), q.y) : V2(1.0 * atan2(q.x, -q.z - 1.70), q.y) }
    static func onHead(_ a: Float, _ y: Float) -> P { hull.point(hull.hit(V3(0, y, 1.65), V3(sin(a), 0, cos(a)))) }
    static func onTail(_ a: Float, _ y: Float) -> P { hull.point(hull.hit(V3(0, y, -1.70), V3(sin(a), 0, -cos(a)))) }
    static func gScreen(_ q: V3) -> Float {
        let h = q.x / 0.6
        return CarForm.smax(CarForm.smax(q.x - (0.842 - 0.115 * (q.y - 1.15)), q.y - (2.010 - 0.034 * h * h), 0.10), 1.160 - q.y, 0.06)
    }
    static func belt(_ z: Float) -> Float { 1.092 + 0.016 * z }
    static let handles: [(Float, Float)] = [(0.485, 1.020), (0.205, 1.020)], plateAt = V3(-0.420, 0.735, 0)

    struct Cuts {
        var c: CarCut, arch: [CarForm.Cut] = [], head: [CarForm.Cut] = [], tail: [CarForm.Cut] = [], mouth: [CarForm.Cut] = [],
            fog: [CarForm.Cut] = []
    }
    static func cut(_ lod: Int) -> Cuts {
        var o = Cuts(c: CarCut(hull, lod, [(34, 84, 26), (22, 50, 16), (9, 20, 7), (5, 13, 5)][lod], [78, 44, 20, 13][lod]))
        let p: Set<Int> = [K.paint]
        func rf(_ q: V3) -> V2 { round(q) }
        func xy(_ q: V3) -> V2 { V2(q.x, q.y) }
        func zy(_ q: V3) -> V2 { V2(q.z, q.y) }
        func xz(_ q: V3) -> V2 { V2(q.x, q.z) }
        func archD(_ q: V3) -> Float { min(len(V2(q.z - wf, q.y - wr)), len(V2(q.z - wb, q.y - wr))) - arch }
        func between(_ y: Float) -> Float { y < 1.15 ? 0.3485 : 0.3495 + 0.0113 * (y - 1.15) }  // the pillar between the doors leans
        func flank(_ q: V3) -> Bool { q.x > 0.5 && q.z < 1.65 && q.z > -1.20 && q.y < 2.12 }
        func front(_ q: V3) -> Bool { q.z > 1.95 && q.y < 0.95 }
        func line(_ q: V3) -> Float { rearO(xy(q)) }
        if lod < 3 {
            let f: Float = [1, 2.3, 5.5][lod]
            o.c.refine(0.016 * f, 0.012, in: { $0.x > 0.5 && $0.y < 0.90 }, archD)
            o.c.refine(0.011 * f, 0.006, in: { $0.z > 1.70 && $0.x > 0.3 && $0.y > 0.62 && $0.y < 1.15 }) { headO(rf($0)) }
            o.c.refine(0.011 * f, 0.006, in: { $0.z < -2.0 && $0.x > 0.5 && $0.y > 0.68 && $0.y < 1.50 }) { tailO(rf($0)) }
            if lod == 0 {
                o.c.refine(0.020) { $0.z < -2.0 && $0.x > 0.6 && $0.y > 0.74 && $0.y < 1.44 && tailO(rf($0)) < 0 }
                o.c.refine(0.020) { $0.z > 1.70 && $0.x > 0.35 && $0.y > 0.7 && $0.y < 1.06 && headO(rf($0)) < 0 }
            }
            o.c.refine(0.011 * f, 0.005, in: { $0.z > 1.95 && $0.y > 0.2 && $0.y < 0.95 }) { q in
                min(abs(grilleO(xy(q))), min(abs(intakeO(xy(q))), lod < 2 ? abs(fogO(xy(q))) : 1))
            }
            o.c.refine(0.020 * f, 0.010, in: { $0.x > 0.5 && $0.y > 1.02 && $0.y < 2.05 && $0.z < 1.85 && $0.z > 0.3 }) { dlo(zy($0)) }
            o.c.refine(0.020 * f, 0.006, in: { $0.z < -2.2 && $0.y > 1.3 && $0.y < 2.0 }) { backO(xy($0)) }
            if lod < 2 {
                let k = 0.018 * f, w: Float = lod == 0 ? 0.007 : 0.004
                o.c.refine(k, 0.012, in: { $0.z > 0.6 && $0.y > 1.10 }) { abs(gScreen($0) + 0.021) - 0.021 }
                o.c.refine(k, w, in: { $0.z > 1.80 && $0.y > 0.80 }) { bonnet(xz($0)) }
                o.c.refine(k, w, in: { $0.z < -2.2 && $0.y > 0.4 }, line)
                o.c.refine(k, w, in: flank) { min(abs(doorF(zy($0))), abs(doorS(zy($0)))) }
                o.c.refine(k, w, in: { $0.z < -2.2 && $0.y > 0.48 && $0.y < 2.1 }) { $0.x }
                o.c.refine(k, 0.010, in: { q in q.x > 0.5 && q.z < 0.4 && q.z > -2.35 && q.y > 0.6 }) { q in
                    panels.map { (c, h) -> Float in
                        let e = simd_abs(V2(q.z, q.y) - c) - h + 0.05
                        return abs(len(simd_max(e, .zero)) + min(max(e.x, e.y), 0) - 0.05)
                    }.min()!
                }
            }
            if lod < 2 {
                o.c.refine(lod == 0 ? 0.015 : 0.034, 0.034, in: { $0.x > 0.6 && $0.z < 2.0 && $0.y > 1.03 && $0.y < 1.20 }) { $0.y - 1.115 }
                func pd(_ q: V3) -> Float {
                    panels.map { (c, h) -> Float in
                        let e = simd_abs(V2(q.z, q.y) - c) - h + 0.05
                        return len(simd_max(e, .zero)) + min(max(e.x, e.y), 0) - 0.05
                    }.min()!
                }
                o.c.trace(
                    lod == 0 ? [-0.010, -0.005, 0, 0.005, 0.010] : [-0.010, 0, 0.010],
                    in: { q in q.x > 0.5 && q.z < 0.4 && q.z > -2.35 && q.y > 0.6 && q.y < 2.02 }, pd)
            }
            if lod == 0 {
                let hs = handles
                o.c.refine(0.0075, 0.020, in: { $0.x > 0.6 && $0.y > 0.9 && $0.y < 1.14 }) { q in
                    hs.map { abs(CarParts.atCup(q, $0.0, $0.1)) }.min()!
                }
            }
            if lod < 2 {
                o.c.trace(
                    lod == 0 ? [0.0325, 0.0355, 0.0385] : [0.0315, 0.0395],
                    in: { q in q.x > 0.5 && q.y < 0.85 && min(abs(q.z - wf), abs(q.z - wb)) < 0.48 }, archD)
                o.c.trace(
                    lod == 0 ? [-0.024, -0.008, 0.008, 0.024] : [-0.036, -0.013, 0, 0.013, 0.036],
                    in: { $0.x > 0.6 && $0.z < 2.0 && $0.y > 1.0 && $0.y < 1.25 }
                ) { $0.y - 1.115 }
            }
        }
        // far off the face stays the same face
        if lod == 3 {
            o.c.refine(0.080, 0.012, in: { $0.z > 1.70 && $0.x > 0.3 && $0.y > 0.62 && $0.y < 1.15 }) { headO(rf($0)) }
            o.c.refine(0.090, 0.012, in: front) { q in min(abs(grilleO(xy(q))), abs(intakeO(xy(q)))) }
            o.c.refine(0.120, 0.012, in: { $0.z > 0.4 && $0.y > 1.14 }, gScreen)
        }
        o.arch = o.c.open(p, K.drop, near: { $0.x > 0.5 && $0.y < 0.82 }, archD)
        o.c.open(p, K.plastic, near: { $0.y < 0.36 }) { $0.y - 0.262 }
        o.c.open(p, K.plastic, near: { $0.z > 1.80 && $0.y < 0.75 }) { bumperO(zy($0)) }
        o.c.open(p, K.plastic, near: { $0.z < -1.90 && $0.y < 0.55 }) { CarForm.smax($0.y - 0.470, $0.z + 1.99, 0.03) }
        func scr(_ q: V3) -> Bool { q.z > 0.6 && q.y > 1.12 }
        if lod == 0 { o.c.open(p, K.gap, near: scr) { gScreen($0) - 0.0040 } }
        o.c.open([K.paint, K.gap], K.frit, near: scr, gScreen)
        o.c.open([K.frit], K.screen, near: { $0.z > 0.6 }) { gScreen($0) + 0.036 + 0.014 * smooth(1.70, 1.25, $0.y) }
        // the load is nobody's business: black glass
        func bk(_ q: V3) -> Bool { q.z < -2.2 && q.y > 1.35 && q.y < 1.96 }
        o.c.open(p, K.seal, near: bk) { backO(xy($0)) }
        o.c.open([K.seal], K.gloss, near: bk) { backO(xy($0)) + 0.014 }
        func up(_ q: V3) -> Bool { q.x > 0.5 && q.y > 1.08 && q.y < 2.02 && q.z < 1.85 && q.z > 0.38 }
        func fd(_ q: V3) -> Float { dlo(zy(q)) }
        o.c.open(p, K.seal, near: up, fd)
        o.c.open([K.seal], K.glass, near: up) { fd($0) + (lod > 1 ? 0.022 : 0.016) }
        if lod < 3 { o.c.open([K.glass], K.gloss, near: up) { abs($0.z - 1.478) - 0.024 } }
        if lod == 0 {
            o.c.press([K.seal]) {
                up($0) ? 0.0055 * smooth(0.0005, -0.0160, fd($0)) : 0.004 * smooth(0.0005, -0.014, backO(V2($0.x, $0.y)))
            }
            o.c.press([K.glass, K.gloss, K.back]) { q in up(q) && fd(q) < -0.01 ? 0.0055 : (bk(q) ? 0.004 : 0) }
        }
        func fh(_ q: V3) -> Float { headO(rf(q)) }
        func ft(_ q: V3) -> Float { tailO(rf(q)) }
        func nh(_ q: V3) -> Bool { q.z > 1.65 && q.x > 0.3 && q.y > 0.64 && q.y < 1.12 }
        func nt(_ q: V3) -> Bool { q.z < -1.95 && q.x > 0.5 && q.y > 0.70 && q.y < 1.48 }
        if lod == 0 {
            o.c.open(p, K.gap, near: nh) { fh($0) - 0.0032 }
            o.c.open(p, K.gap, near: nt) { ft($0) - 0.0032 }
        }
        o.head = o.c.open([K.paint, K.gap], K.lamp, near: nh, fh)
        o.tail = o.c.open([K.paint, K.gap], K.tail, near: nt, ft)
        let pp: Set<Int> = [K.paint, K.plastic]
        o.mouth += o.c.open(pp, K.grille, near: front) { grilleO(xy($0)) }
        o.mouth += o.c.open(pp, K.intake, near: front) { intakeO(xy($0)) }
        if lod < 3 { o.fog = o.c.open(pp, K.vent, near: front) { fogO(xy($0)) } }
        o.c.open(p, K.cowl, near: { $0.z > 1.56 && $0.z < 2.25 && $0.y > 1.02 && $0.y < 1.24 }) {
            max(CarForm.smax($0.z - 2.012 + 0.205 * $0.x * $0.x, $0.x - 0.755, 0.03), $0.y - 1.166)
        }
        if lod < 3 {
            o.c.gap(p, near: { $0.z > 1.80 && $0.y > 0.80 }) { bonnet(xz($0)) }
            o.c.gap([K.paint, K.plastic], near: { $0.z < -2.28 && $0.y > 0.49 }, line)
            o.c.gap([K.paint], w: 0.0034, near: { $0.z < -2.3 && $0.y > 0.50 && $0.y < 2.07 }) { $0.x }
            o.c.gap([K.paint, K.gloss, K.plastic], near: { flank($0) && $0.z > between($0.y) && $0.y > 0.30 }) { doorF(zy($0)) }
            o.c.gap([K.paint, K.plastic], near: { flank($0) && $0.z <= between($0.y) && $0.y > 0.30 }) { doorS(zy($0)) }
            if lod < 2 {
                o.c.gap(p, near: { $0.x > 0.5 && $0.z > 1.75 && $0.y > 0.60 && $0.y < 0.90 && round($0).x > 0.9 }) {
                    bumperO(zy($0)) - 0.0024
                }
            }
        }
        if lod == 0 {
            let hs = handles
            o.c.press([K.paint]) { q in q.x < 0.6 ? 0 : hs.reduce(Float(0)) { $0 + CarParts.cup(q, $1.0, $1.1) } }
        }
        return o
    }

    static let inside = Cabin(
        belt: 1.075, roof: 2.140, floor: 0.500, dash: 1.300, screen: 1.900, seat: 0.560, rear: nil, half: 0.800, end: 0.160, shelf: 0,
        tone: 0, sx: 0.44)
    static func build(_ lod: Int, trace: Bool) -> Mesh {
        let m = Mesh(), o = cut(lod), c = o.c, plain = lod == 0 && !trace ? cut(1).c : c, far = lod == 3 || trace, fine = lod == 0,
            white = CarParts.clear, red = V3(0.23, 0.006, 0.006), dark = V3(0.010, 0.010, 0.010)
        m.grime = Assembly.spray([wf, wb], wr, arch, top: 1.90)
        Assembly.skins(m, c, trace: trace)
        Assembly.wells(m, o.arch, [wf, wb], wr, arch, inner: 0.54, lod)
        m.box(V3(0, 0.250, 0.02), V3(1.56, 0.09, 2.20), .flat, dark)
        m.box(V3(0, 0.255, 2.10), V3(1.3, 0.06, 0.55), .flat, dark)
        m.box(V3(0, 0.27, -2.10), V3(1.3, 0.08, 0.60), .flat, dark)
        if lod >= 2 {
            let ry = hull.hit(V3(0, 1.05, 0.62), V3(0, 1, 0), 1.6)
            m.beam(ry, ry + V3(0, 0.26, -0.080), 0.005, .trim, CarParts.black)
        }
        if far {
            m.lay(c.of(K.tail), .lens, V3(0.13, 0.004, 0.004))
            m.lay(c.of(K.lamp), .lens, V3(0.075, 0.078, 0.082))
            m.lay(c.of(K.grille, K.intake, K.vent), .flat, V3(0.008, 0.008, 0.008))
            if trace {
                Assembly.shell(m, c, belt: belt, floor: 0.44, 0.16...2.05, half: 0.90)
                return m
            }
            CarParts.guide(m, headLine(3), sink: 0, V2(0.009, 0.005), .lens, white, 3)
            strips(m, 3)
            plates(m, 3)
            CarParts.mirror(m, at: V3(1.055, 1.330, 1.490), foot: .zero, size: V3(0.080, 0.150, 0.070), 3, capped: false)
            return m
        }
        Assembly.lampBox(m, c.of(K.lamp), o.head, depth: 0.060, lod, box: V3(0.030, 0.031, 0.033), edge: V3(0.075, 0.076, 0.080)) { q in
            let f = headO(round(q))
            return 0.060 * smooth(0.000, -0.014, f) + 0.004 * sin(round(q).x * 300) * smooth(-0.014, -0.022, f)
        }
        CarParts.guide(m, headLine(lod), sink: 0.018, V2(0.0060, 0.0060), .lens, white, lod)
        if lod < 2 {
            let q = onHead(0.735, 0.825)
            reflector(m, q, 0.062, lod)
            let r = onHead(0.905, 0.905)
            reflector(m, r, 0.040, lod)
        }
        Assembly.lampBox(m, c.of(K.tail), o.tail, depth: 0.030, lod, box: red, edge: red * 0.7) { q in
            let f = tailO(round(q))
            return 0.030 * smooth(0.000, -0.010, f) + 0.0022 * sin(q.y * 460) * smooth(-0.010, -0.016, f)
        }
        if lod < 2 {
            Assembly.ribs(m, { onTail($1, $0) }, { tailO(round($0)) }, u: 0.775...1.415, v: 0.82...1.0, 56, sink: 0.021, lod) { y, _ in
                y > 0.800 && y < 0.960 ? V3(0.33, 0.335, 0.34) : (y > 1.255 && y < 1.385 ? V3(0.30, 0.090, 0.012) : V3(0.19, 0.004, 0.004))
            }
        } else {
            for (y0, y1, col) in [(Float(0.800), Float(0.960), V3(0.42, 0.42, 0.42)), (1.255, 1.385, V3(0.40, 0.16, 0.03))] {
                CarParts.guide(
                    m, (0...6).map { onTail(0.900, mix(y0, y1, Float($0) / 6)) }, sink: 0.016, V2(0.052, 0.004), .lens, col, lod, round: 6)
            }
        }
        m.lay(c.of(K.grille), .flat, V3(0.005, 0.005, 0.005), sink: 0.050)
        m.lay(c.of(K.intake), .flat, V3(0.005, 0.005, 0.005), sink: 0.070)
        m.lay(c.of(K.vent), .trim, V3(0.012, 0.012, 0.012), sink: 0.030)
        m.ao = 0.75
        m.wall(o.mouth, .trim, CarParts.black) { q in q.n * (q.p.y > 0.6 ? -0.050 : -0.070) }
        m.wall(o.fog, .trim, CarParts.black) { q in q.n * -0.030 }
        m.ao = 1
        let at = { (x: Float, y: Float) -> P in hull.front(x, y) }
        for k in 0..<(lod == 2 ? 2 : 4) {
            let y = lod == 2 ? 0.755 + Float(k) * 0.065 : 0.7285 + Float(k) * 0.0395
            Assembly.bar(
                m, at, { _ in y }, Assembly.reach(grilleO, y, 0.2, 0.62).1, sink: 0.014, V2(0.0085, 0.012), .trim, V3(0.018, 0.018, 0.0185),
                lod)
        }
        for k in 0..<(lod == 2 ? 2 : 3) {
            let y = 0.333 + Float(k) * 0.040
            Assembly.bar(
                m, at, { _ in y }, Assembly.reach(intakeO, y, 0.3, 0.66).1, sink: 0.024, V2(0.0075, 0.012), .trim, V3(0.016, 0.016, 0.0165),
                lod)
        }
        if lod < 2 {
            for s in [Float(1), -1] {
                let q = hull.front(0.735, 0.385), b = Mesh()
                b.turned(
                    .zero, [V2(0.034, -0.012), V2(0.034, 0.000), V2(0.026, 0.0052), V2(0.0004, 0.008)], fine ? 28 : 12, .lens,
                    V3(0.22, 0.225, 0.23))
                var t = simd_float4x4(simd_quatf(from: V3(0, 1, 0), to: simd_normalize(V3(q.n.x * 0.5 * s, 0, 1))))
                let z = q.p - q.n * 0.020
                t.columns.3 = V4(z.x * s, z.y, z.z, 1)
                m.append(b, t)
            }
        }
        Assembly.lining(
            m, plain, belt: belt, doors: 0.40...1.52, roof: 2.20, floor: 0.40, rearCut: 0.12,
            away: { q in (q.z > 0.4 ? gScreen(q) : 0.1) + 0.012 }, rim: c)
        // the wall behind the seats follows the body
        let rows = (0...14).map { i -> [V3] in
            let y = mix(0.30, 2.185, Float(i) / 14), x = min(hull.side(0.13, y).p.x, hull.side(0.13, min(y + 0.03, 2.19)).p.x) - 0.018
            return [V3(max(x, 0.05), y, 0.13), V3(-max(x, 0.05), y, 0.13)]
        }
        for f in [Float(1), -1] {
            m.weave(
                rows.map { r in (f > 0 ? r : r.reversed()).map { $0 + V3(0, 0, f * 0.012) } }, .flat, wrap: false,
                uv: { i, j in V2(Float(j), Float(i)) * 0.1 }
            ) { _, _ in (V3(0.030, 0.030, 0.031), 1) }
        }
        m.box(V3(0, 0.36, 0.95), V3(1.62, 0.06, 1.72), .flat, dark)
        inside.build(m, hull, lod)
        trim(m, lod)
        return m
    }
    /// a bowl with a bulb, the simple kind
    private static func reflector(_ m: Mesh, _ q: P, _ r: Float, _ lod: Int) {
        let b = Mesh(), sg = lod == 0 ? 40 : 14, ch = V3(0.52, 0.525, 0.54)
        b.turned(
            .zero,
            [
                V2(r + 0.004, -0.010), V2(r + 0.004, 0.004), V2(r, 0.005), V2(r * 0.97, 0.000), V2(r * 0.80, -0.020), V2(r * 0.52, -0.036),
                V2(r * 0.24, -0.044)
            ], sg, .chrome, ch)
        b.turned(
            .zero, [V2(r * 0.24, -0.044), V2(r * 0.22, -0.022), V2(r * 0.14, -0.014), V2(0.0004, -0.012)], max(sg / 2, 8), .lens,
            V3(0.30, 0.31, 0.33))
        for s in [Float(1), -1] {
            var t = simd_float4x4(simd_quatf(from: V3(0, 1, 0), to: simd_normalize(V3(q.n.x * 0.22 * s, 0, 1))))
            let p = q.p - q.n * 0.030
            t.columns.3 = V4(p.x * s, p.y, p.z, 1)
            m.append(b, t)
        }
    }
    private static func headLine(_ lod: Int) -> [P] {
        let k = [72, 30, 9][min(lod, 2)]
        return CarParts.inside(
            Craft.curve(
                [
                    V3(0.604, 0.862, 0), V3(0.606, 0.772, 0), V3(0.630, 0.757, 0), V3(0.755, 0.761, 0), V3(0.888, 0.800, 0),
                    V3(1.012, 0.904, 0), V3(1.080, 1.000, 0)
                ], k
            ).map { V2($0.x, $0.y) }, headO, 0.0150
        ).map { onHead($0.x, $0.y) }
    }
    private static func plates(_ m: Mesh, _ lod: Int) {
        CarParts.plate(m, V3(0, 0.520, max(hull.front(0, 0.47).p.z, hull.front(0, 0.57).p.z) + 0.012), back: false, lod)
        CarParts.plate(m, V3(plateAt.x, plateAt.y, hull.back(0.42, plateAt.y).p.z - 0.010), back: true, lod)
    }
    /// rubbing strips screwed to the flanks, one to each door and panel
    private static func strips(_ m: Mesh, _ lod: Int) {
        let n = [20, 7, 2, 1][lod], y: Float = 0.565
        for (a, b) in [(Float(1.155), Float(0.374)), (0.324, -0.932), (-0.968, -1.118), (-1.985, -2.330)] {
            for s in [Float(1), -1] {
                m.bar(
                    (0...n).map {
                        let q = hull.side(mix(a, b, Float($0) / Float(n)), y)
                        return CarParts.X(q.p + q.n * 0.0035, s)
                    }, .trim, CarParts.black, e: 5, seg: [16, 8, 4, 4][lod], side: V3(0, 1, 0)
                ) { t in V2(0.043, 0.0075) }
            }
        }
    }
    static let wipers = [
        CarParts.Wipe(a: V2(-0.800, 1.228), b: V2(0.000, 1.205), c: V2(0.030, 1.165), sweep: 1.48),
        CarParts.Wipe(a: V2(-0.080, 1.246), b: V2(0.640, 1.215), c: V2(0.660, 1.160), sweep: 1.36)
    ]
    private static func trim(_ m: Mesh, _ lod: Int) {
        let h = hull, fine = lod == 0
        plates(m, lod)
        for (i, q) in handles.enumerated() { CarParts.handle(m, h, q.0, q.1, lod, lock: i == 0) }
        CarParts.mirror(
            m, at: V3(1.055, 1.330, 1.490), foot: h.side(1.480, 1.205).p, size: V3(0.084, 0.158, 0.060), lod, capped: false,
            upper: h.side(1.478, 1.415).p)
        strips(m, lod)
        // rail of the sliding door, hinges and bars of the rear doors
        let n = fine ? 24 : 8
        for s in [Float(1), -1] {
            m.bar(
                (0...n).map {
                    let q = h.side(mix(-0.990, -2.330, Float($0) / Float(n)), 1.160)
                    return CarParts.X(q.p + q.n * 0.0005, s)
                }, .trim, V3(0.010, 0.010, 0.0105), e: 5, seg: fine ? 10 : 5, side: V3(0, 1, 0)
            ) { _ in V2(0.0190, 0.0035) }
            if lod < 2 {
                for y in [Float(0.640), 1.250, 1.930] {
                    let q = h.back(0.815 - 0.03 * max(y - 1.2, 0), y)
                    m.tint = 1
                    m.pill(
                        CarParts.X(q.p + V3(0.004, 0, -0.008), s), V3(0.030, 0.024, 0.015), .paint, CarParts.one, n: 4, seg: fine ? 14 : 8)
                    m.tint = 0
                }
            }
        }
        if lod < 2 {
            let q = h.back(0.10, 1.020)
            m.pill(V3(0.105, 1.020, q.p.z - 0.008), V3(0.055, 0.030, 0.014), .trim, CarParts.black, n: 5, seg: 16)
            m.bar(
                [V3(0.065, 1.024, q.p.z - 0.026), V3(0.150, 1.024, q.p.z - 0.026)], .trim, CarParts.black * 1.2, e: 3.4, seg: 10,
                side: V3(0, 1, 0)
            ) { _ in V2(0.011, 0.007) }
            m.bar(
                (0...12).map { i in
                    let x = mix(-0.80, 0.80, Float(i) / 12), r = h.back(abs(x), 0.420)
                    return V3(x, 0.462, r.p.z - 0.020 + 0.03 * smooth(0.6, 0.8, abs(x)))
                }, .trim, CarParts.black, e: 4, seg: fine ? 14 : 6, side: V3(0, 1, 0)
            ) { _ in V2(0.020, 0.028) }
            let hi = h.back(0, 2.120)
            m.bar(
                (0...6).map { V3(mix(-0.13, 0.13, Float($0) / 6), 2.120, hi.p.z - 0.006) }, .lens, V3(0.22, 0.006, 0.006), e: 4, seg: 8,
                side: V3(0, 1, 0)
            ) { _ in V2(0.013, 0.010) }
            CarParts.swept(m, { h.front($0, $1) }, wipers)
        }
        if fine {
            for k in 0..<5 {
                let z0: Float = 1.990 - Float(k) * 0.008
                m.bar(
                    (0...16).map { i in
                        let x = mix(-0.62, 0.62, Float(i) / 16), q = h.top(abs(x), z0 - 0.205 * x * x)
                        return q.p * V3(0, 1, 1) + V3(x, 0.0015, 0)
                    }, .trim, CarParts.black, e: 3, seg: 5, side: V3(0, 0, 1)
                ) { _ in V2(0.0014, 0.0026) }
            }
            Assembly.flap(m, h, z: -1.260, y: 0.900, V2(0.080, 0.085), s: 1)
        }
        if lod < 2 {
            let ry = h.hit(V3(0, 1.05, 0.62), V3(0, 1, 0), 1.6)
            m.bar([ry, ry + V3(0, 0.05, -0.012), ry + V3(0, 0.26, -0.080)], .trim, CarParts.black, e: 2, seg: 8) { t in
                V2(0.0075 - 0.0055 * smooth(0, 0.3, t), 0.0075 - 0.0055 * smooth(0, 0.3, t))
            }
            Assembly.exhaust(m, V3(-0.55, 0.230, -2.470), 0.030)
        }
    }

    /// a tradesman's roof: three cross bars on feet, a ladder in two parts and a length of drain pipe
    static func rack(_ lod: Int) -> Mesh {
        let m = Mesh(), g = [12, 6, 4][min(lod, 2)], alu = V3(0.50, 0.505, 0.515), bars: [Float] = [-1.95, -0.95, 0.02], y: Float = 2.345
        for z in bars {
            m.bar([V3(-0.70, y, z), V3(0.70, y, z)], .alloy, alu * 0.55, e: 4, seg: g, side: V3(0, 0, 1)) { _ in V2(0.019, 0.013) }
            for s in [Float(1), -1] {
                let q = hull.top(0.66, z).p
                m.bar([V3(s * 0.66, q.y - 0.012, z), V3(s * 0.66, y, z)], .trim, CarParts.black, e: 4, seg: g, side: V3(0, 0, 1)) { t in
                    V2(0.034 - 0.014 * t, 0.012)
                }
            }
        }
        for (k, dz) in [Float(0), -0.16].enumerated() {
            let h = y + 0.045 + Float(k) * 0.062, w: Float = k == 0 ? 0.205 : 0.175, z0: Float = -2.32 + dz, z1: Float = 0.42 + dz
            for s in [Float(1), -1] {
                m.bar([V3(-0.34 + s * w, h, z0), V3(-0.34 + s * w, h, z1)], .alloy, alu, e: 4, seg: g, side: V3(0, 1, 0)) { _ in
                    V2(0.030, 0.011)
                }
                for z in [z0, z1] { m.box(V3(-0.34 + s * w, h, z), V3(0.028, 0.066, 0.030), .rubber, CarParts.black) }
            }
            if lod < 2 {
                let n = 10
                for i in 0..<n {
                    let z = z0 + 0.13 + Float(i) * 0.28
                    m.bar([V3(-0.34 - w, h, z), V3(-0.34 + w, h, z)], .alloy, alu * 0.9, e: 3, seg: max(g / 2, 4), side: V3(0, 0, 1)) { _ in
                        V2(0.013, 0.012)
                    }
                }
            }
        }
        m.bar([V3(0.28, y + 0.070, -2.20), V3(0.28, y + 0.070, 0.30)], .trim, V3(0.24, 0.245, 0.25), e: 2, seg: g * 2) { _ in
            V2(0.055, 0.055)
        }
        for z in [Float(-2.2005), 0.3005] { m.pill(V3(0.28, y + 0.070, z), V3(0.047, 0.047, 0.002), .flat, Assembly.slot, n: 2, seg: g) }
        for z in bars.dropFirst() {
            m.bar(
                [
                    V3(-0.60, y + 0.012, z + 0.05), V3(-0.56, y + 0.150, z + 0.05), V3(-0.12, y + 0.150, z + 0.05),
                    V3(-0.08, y + 0.012, z + 0.05)
                ], .cloth, V3(0.42, 0.13, 0.02), e: 4, seg: 4, side: V3(0, 0, 1)
            ) { _ in V2(0.013, 0.0015) }
        }
        return m
    }

    /// what a tradesman has cut from vinyl for his van: name, trade and number on both flanks and the rear door. Nobody real; the numbers are those kept free for fiction
    static let trades: [(name: String, font: String, size: Float, job: String, phone: String, a: V3, b: V3, rack: Bool)] = [
        (
            "TUYAUBERT & FILS", "AvenirNextCondensed-Heavy", 0.205, "Plomberie · Chauffage", "01 99 00 41 27", V3(0.012, 0.035, 0.150),
            V3(0.42, 0.035, 0.018), true
        ),
        (
            "VOLTIGE", "AvenirNext-HeavyItalic", 0.250, "Électricité générale", "01 99 00 68 05", V3(0.020, 0.022, 0.026),
            V3(0.62, 0.33, 0.012), false
        ),
        (
            "La Carotte Zébrée", "Baskerville-BoldItalic", 0.215, "Fruits & légumes, livrés le matin", "01 99 00 12 93",
            V3(0.014, 0.115, 0.032), V3(0.60, 0.17, 0.014), false
        ),
        (
            "ATELIER RABOTIN", "Didot-Bold", 0.170, "Menuiserie · Agencement", "01 99 00 57 30", V3(0.085, 0.032, 0.014),
            V3(0.30, 0.20, 0.095), true
        )
    ]
    static func livery(_ i: Int, _ lod: Int) -> Mesh {
        let q = min(lod, 2), t = trades[i], m = t.rack ? rack(lod) : Mesh(), up: Float = [0.0018, 0.0046, 0.0085][q], bend = [6, 3, 1][q],
            cell: Float = [0.17, 0.22, 0.9][q], h = hull, door = panels[0].0.x, side = panels[1].0.x
        func on(_ s: Float, _ z: Float, _ y: Float) -> (V2) -> P {
            { k in
                let r = h.side(z - s * k.x, y + k.y)
                return P(p: CarParts.X(r.p, s), n: CarParts.X(r.n, s))
            }
        }
        /// a band of colour from z0 to z1. Over a wheel its lower edge follows the arch
        func strip(_ s: Float, _ z0: Float, _ z1: Float, _ y: Float, _ k: Float, _ slant: Float, _ c: V3) {
            let n = max(2, Int(abs(z1 - z0) / [0.022, 0.06, 0.30][q])), h = max(1, Int(k / [0.022, 0.06, 0.18][q]))
            var rows: [[V3]] = []
            for i in 0...h {
                let t = 1 - Float(i) / Float(h)
                rows.append(
                    (0...n).map { j in
                        let z = mix(z0, z1, Float(j) / Float(n)) + slant * (t - 0.5), d = abs(z - wb), a = arch + 0.045,
                            lo = d < a ? max(y, wr + (a * a - d * d).squareRoot()) : y, r = on(s, z, mix(lo, y + k, t))(.zero)
                        return r.p + r.n * up
                    })
            }
            m.skin(rows, { _, _ in (.paint, c) }, outward: V3(0, 1, .infinity), mirror: false)
        }
        // every line keeps inside one flat panel: name and trade behind the wheel, the number on the sliding door. Letters that cross a pressed edge or a shut line tear
        let n = Lettering.cut(t.name, t.font, bend: bend, cell: cell),
            j = Lettering.cut(t.job, "AvenirNext-DemiBold", bend: max(bend / 2, 1), cell: cell * 2),
            f = Lettering.cut(t.phone, "AvenirNext-Bold", bend: max(bend / 2, 1), cell: cell * 2)
        for s in [Float(1), -1] {
            m.vinyl(n, size: min(t.size, 1.06 / n.w), .paint, t.a, lift: up, on(s, side, 1.660))
            m.vinyl(j, size: min(0.074, 1.02 / j.w), .paint, t.a, lift: up, on(s, side, 1.500))
            if q < 2 { m.vinyl(f, size: min(0.110, 0.82 / f.w), .paint, t.b, lift: up, on(s, door, 1.600)) }
            // a line through both panels, clear of their edges
            func both(_ y: Float, _ k: Float, _ c: V3) {
                strip(s, 0.165, -0.795, y, k, 0, c)
                strip(s, -1.035, -2.195, y, k, 0, c)
            }
            if i == 0 {
                both(1.852, 0.034, t.b)
            } else if i == 1 {
                for (k, w) in [(Float(0), Float(0.115)), (0.170, 0.055), (0.270, 0.025)] {
                    strip(s, 1.08 - k, 1.08 - k - w, 0.66, 0.36, -0.20, t.b)
                }
                strip(s, -0.985, -2.24, 0.700, 0.20, 0, t.b)
            } else if i == 2 {
                strip(s, 0.122, -0.782, 0.738, 0.194, 0, t.a)
                strip(s, -0.985, -2.26, 0.738, 0.194, 0, t.a)
            } else {
                both(1.440, 0.009, t.b)
                both(1.862, 0.009, t.b)
            }
        }
        if q < 2 {
            let r = { (x: Float, y: Float) -> (V2) -> P in { k in h.back(abs(x - k.x) < 0.003 ? 0.003 : x - k.x, y + k.y) } }
            m.vinyl(n, size: min(0.085, 0.58 / n.w), .paint, t.a, lift: up, r(0.440, 1.135))
            m.vinyl(f, size: 0.044, .paint, t.b, lift: up, r(0.440, 1.045))
        }
        return m
    }

    // wide blocks: at a light line's strength they burn out
    static func lights(_ part: Int, _ lod: Int) -> Mesh {
        let m = Mesh(), w = V3(1, 0.96, 0.90), red = V3(1, 0.020, 0.010), amber = V3(1, 0.36, 0.02)
        func cell(_ y0: Float, _ y1: Float, _ mt: M, _ c: V3, _ ss: [Float]) {
            CarParts.guide(
                m, (0...6).map { onTail(0.900, mix(y0, y1, Float($0) / 6)) }, sink: 0.010, V2(0.054, 0.005), mt, c * 0.35, 1, sides: ss,
                round: 6)
        }
        switch part {
        case 0:
            if lod == 0 { Cabin.screen(m, belt: 1.075, dash: 1.300) }
            CarParts.guide(m, headLine(min(lod, 1)), sink: 0.0150, V2(0.0064, 0.0062), .head, w, min(lod, 1))
            for s in [Float(1), -1] {
                let q = onHead(0.735, 0.825), p = CarParts.X(q.p - q.n * 0.030, s)
                m.pill(p, V3(0.046, 0.042, 0.010), .head, w * 0.9, n: 2.1, seg: 14)
            }
            cell(0.990, 1.050, .tail, red * 0.4, [1, -1])
            m.tint = 1
            let k: Float = lod == 0 ? 0.6 : 1.7
            for s in [Float(1), -1] {
                let q = onHead(0.735, 0.825).p, t = onTail(0.86, 1.02).p
                Assembly.glow(m, CarParts.X(q, s) + V3(0, 0, 0.10), V3(0, 0, 1), V2(0.26, 0.22) * k, V3(1, 0.90, 0.72))
                Assembly.glow(m, CarParts.X(t, s) - V3(0, 0, 0.08), V3(0, 0, -1), V2(0.16, 0.18) * k, V3(0.55, 0.012, 0.006))
            }
            m.tint = 0
        case 1:
            cell(1.080, 1.225, .signal, red, [1, -1])
            m.tint = 1
            for s in [Float(1), -1] {
                Assembly.glow(m, CarParts.X(onTail(0.86, 1.15).p, s) - V3(0, 0, 0.09), V3(0, 0, -1), V2(0.2, 0.2), V3(1.6, 0.034, 0.016))
            }
            m.tint = 0
            let hi = hull.back(0, 2.120)
            m.bar(
                (0...6).map { V3(mix(-0.125, 0.125, Float($0) / 6), 2.120, hi.p.z - 0.010) }, .signal, red, e: 4, seg: 8, side: V3(0, 1, 0)
            ) { _ in V2(0.0115, 0.010) }
        default:
            let s: Float = part == 2 ? 1 : -1
            cell(1.255, 1.385, .signal, amber, [s])
            let q = onHead(0.905, 0.905), p = CarParts.X(q.p - q.n * 0.030, s)
            m.pill(p, V3(0.030, 0.028, 0.010), .signal, amber, n: 2.1, seg: 12)
        }
        return m
    }
}

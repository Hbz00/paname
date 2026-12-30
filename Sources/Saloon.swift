import Foundation
import simd

/// The long saloon, also the taxi: three volumes, a thin line of light front and back.
enum SaloonCar {
    typealias P = CarForm.P
    typealias K = CarForm.K
    static let wr: Float = 0.33, wf: Float = 1.475, wb: Float = -1.425, arch: Float = 0.374
    private static let nose = Curve([
        (0.12, 2.200), (0.20, 2.270), (0.30, 2.320), (0.42, 2.345), (0.56, 2.343), (0.66, 2.318), (0.73, 2.262), (0.80, 2.150),
        (0.92, 1.90)
    ])
    private static let back = Curve([
        (0.12, -2.190), (0.22, -2.260), (0.34, -2.322), (0.48, -2.346), (0.60, -2.342), (0.655, -2.322), (0.70, -2.290), (0.80, -2.284),
        (0.92, -2.292), (1.00, -2.300), (1.06, -2.300)
    ])
    private static let deck = Curve([
        (-2.40, 1.052), (-2.25, 1.044), (-2.05, 1.034), (-1.75, 1.030), (-1.20, 1.012), (-0.50, 0.982), (0.30, 0.962), (0.95, 0.950),
        (1.25, 0.930), (1.60, 0.892), (1.90, 0.842), (2.10, 0.796), (2.25, 0.745), (2.35, 0.690)
    ])
    private static let roof = Curve([
        (-2.0, 1.05), (-1.60, 1.196), (-1.25, 1.306), (-0.90, 1.382), (-0.50, 1.432), (-0.15, 1.449), (0.15, 1.436), (0.40, 1.396),
        (0.70, 1.300), (1.10, 1.120)
    ])
    static func crease(_ z: Float) -> Float { 0.848 - 0.014 * z }
    private static func side(_ y: Float, _ z: Float) -> Float {
        let q = z / 2.35, q2 = q * q
        var x: Float = 0.870 - 0.058 * q2 * q2 - 0.010 * q2
        x -= 0.36 * CarForm.plus(y - crease(z), 0.0038)
        x -= 0.075 * CarForm.plus(0.52 - y, 0.04)
        x -= 0.42 * CarForm.plus(0.262 - y, 0.012)
        var free: Float = 1, swell: Float = 0
        for w in [wf, wb] {
            let r = len(V2(z - w, (y - wr) * 0.94))
            if r < 0.98 {
                free *= 1 - Assembly.ease(0.98, 0.50, r)
                swell += 0.020 * Assembly.ease(0.94, 0.39, r)
                swell += 0.0045 * Assembly.ease(0.4075, 0.4015, len(V2(z - w, y - wr)))
            }
        }
        let line: Float = 0.625 - 0.030 * z, g = (y - line) / 0.185, h = min(y, crease(z)) - 0.64
        x -= 0.0036 * exp(-g * g) * free * Assembly.ease(2.1, 1.1, abs(z))
        x += swell - 0.15 * h * h
        let k = (y - 0.356 + 0.024 * z) / 0.026
        x += 0.0085 * exp(-k * k) * free
        return x
    }
    static func step(_ z: Float) -> Float { 0.500 - 0.09 * (z - 1.1) }
    private static func body(_ x: Float, _ y: Float, _ z: Float) -> Float {
        let u = x / 0.86, u2 = u * u, u6 = u2 * u2 * u2
        let a = (x - side(y, z)) * 0.96
        let f = (z - (nose(y) - 0.115 * u2 - 0.135 * u6)) * 0.92, r = ((back(y) + 0.060 * u2 + 0.120 * u6) - z) * 0.95
        let hood = Assembly.ease(0.90, 1.30, z), line = step(z)
        var t = deck(z) - (0.030 + 0.022 * hood) * u2
        t += 0.011 * hood * Assembly.ease(line + 0.045, line - 0.045, x) * Assembly.ease(2.28, 1.85, z)
        var d = CarForm.smax(a, f, 0.16)
        d = CarForm.smax(d, r, 0.13)
        d = CarForm.smax(d, (y - t) * 0.97, mix(0.066, 0.030, Assembly.ease(-1.80, -2.15, z)))
        return CarForm.smax(d, 0.160 - y, 0.05)
    }
    private static func cabin(_ x: Float, _ y: Float, _ z: Float) -> Float {
        let v = y - 0.94, zz = abs(z + 0.30) / 1.55, u = x / 0.62, u2 = u * u
        let xs: Float = 0.800 - 0.27 * v - 0.46 * v * max(v, 0) - 0.080 * zz * zz * zz.squareRoot(), a = (x - xs) * 0.94
        let ws: Float = 1.085 - 1.62 * (y - 0.92) + 0.34 * (y - 0.92) * (1.40 - y) - 0.100 * u2 - 0.030 * u2 * u2, f = (z - ws) * 0.530
        let rg: Float = -1.880 + 2.25 * (y - 1.02) - 0.55 * (y - 1.02) * (1.36 - y) + 0.065 * u2 + 0.040 * u2 * u2 * u2,
            r = (rg - z) * 0.410
        let t = (y - (roof(z) - 0.040 * u2 * 0.84)) * 0.97
        var d = CarForm.smax(a, f, 0.070)
        d = CarForm.smax(d, r, 0.085)
        return CarForm.smax(CarForm.smax(d, t, 0.095), 0.86 - y, 0.04)
    }
    static let hull = Hull(y0: 0.64, zf: 1.46, zb: -1.56) { q in CarForm.smin(body(q.x, q.y, q.z), cabin(q.x, q.y, q.z), 0.018) }

    // ---- outlines, as in the hatchback
    static let dlo = Line(
        CarForm.loop([
            V3(0.790, 0.982, 0.030), V3(0.540, 1.150, 0), V3(0.290, 1.302, 0), V3(0.110, 1.352, 0), V3(-0.250, 1.369, 0),
            V3(-0.650, 1.348, 0), V3(-1.000, 1.281, 0), V3(-1.300, 1.166, 0), V3(-1.490, 1.066, 0.034), V3(-1.250, 1.034, 0),
            V3(-0.700, 1.012, 0), V3(-0.050, 0.998, 0)
        ]))
    static let doorF = Line(
        CarForm.loop([
            V3(0.915, 0.305, 0.055), V3(0.962, 0.60, 0), V3(0.945, 0.880, 0), V3(0.862, 0.976, 0.060), V3(0.565, 1.176, 0),
            V3(0.300, 1.340, 0), V3(0.100, 1.391, 0), V3(-0.146, 1.403, 0.012), V3(-0.122, 0.95, 0), V3(-0.112, 0.305, 0.014)
        ]))
    static let doorR = Line(
        CarForm.loop([
            V3(-0.112, 0.305, 0.014), V3(-0.122, 0.95, 0), V3(-0.146, 1.403, 0.012), V3(-0.480, 1.399, 0), V3(-0.820, 1.352, 0),
            V3(-1.090, 1.268, 0), V3(-1.215, 1.170, 0.045), V3(-1.205, 0.960, 0), V3(-1.105, 0.770, 0), V3(-1.010, 0.600, 0),
            V3(-0.960, 0.44, 0), V3(-0.935, 0.305, 0.055)
        ]))
    static let bonnet = Line(
        CarForm.loop([
            V3(-1, 1.086, 0.02), V3(0, 1.086, 0), V3(0.300, 1.064, 0), V3(0.580, 1.000, 0), V3(0.702, 0.982, 0.045), V3(0.744, 1.25, 0),
            V3(0.738, 1.58, 0), V3(0.690, 1.880, 0), V3(0.570, 2.068, 0), V3(0.400, 2.150, 0), V3(0.200, 2.184, 0), V3(-0.200, 2.184, 0.02),
            V3(-1, 2.184, 0.02)
        ]))
    static let boot = Line(
        CarForm.loop([
            V3(-1, 0.632, 0.02), V3(0.510, 0.632, 0.060), V3(0.582, 0.740, 0), V3(0.602, 0.880, 0), V3(0.604, 1.00, 0),
            V3(0.604, 1.9, 0.02), V3(-1, 1.9, 0.02)
        ]))
    /// the rear bumper meets the wing: up from the wheel arch, then level to the lamp
    static let rearJoint = Line(
        CarForm.loop([
            V3(-1.640, 0.40, 0.01), V3(-1.690, 0.600, 0), V3(-1.735, 0.735, 0.060), V3(-1.960, 0.786, 0.01), V3(-2.60, 0.786, 0.01),
            V3(-2.60, 0.40, 0.01)
        ]))
    static let headO = Line(
        CarForm.loop(
            [
                V3(0.468, 0.668, 0.012), V3(0.640, 0.654, 0), V3(0.860, 0.672, 0), V3(1.030, 0.712, 0), V3(1.170, 0.778, 0.012),
                V3(1.000, 0.779, 0), V3(0.800, 0.758, 0), V3(0.600, 0.729, 0), V3(0.460, 0.708, 0.012)
            ], 0.008))
    static let tailO = Line(
        CarForm.loop(
            [
                V3(-1, 0.868, 0.01), V3(0.572, 0.868, 0.030), V3(0.618, 0.788, 0.028), V3(0.780, 0.776, 0), V3(0.950, 0.796, 0.034),
                V3(1.110, 0.934, 0.014), V3(0.920, 0.950, 0), V3(0.500, 0.940, 0), V3(-1, 0.940, 0.01)
            ], 0.008))
    static let grilleO = Line(
        CarForm.loop(
            [
                V3(-1, 0.552, 0.01), V3(0.345, 0.552, 0.028), V3(0.428, 0.620, 0.018), V3(0.442, 0.690, 0.018), V3(0.300, 0.706, 0),
                V3(-1, 0.710, 0.01)
            ], 0.008))
    static let intakeO = Line(
        CarForm.loop(
            [
                V3(-1, 0.238, 0.01), V3(0.470, 0.238, 0.025), V3(0.545, 0.292, 0.025), V3(0.500, 0.396, 0.030), V3(0.360, 0.414, 0),
                V3(-1, 0.416, 0.01)
            ], 0.008))
    static let ventO = Line(
        CarForm.loop(
            [V3(0.622, 0.272, 0.018), V3(0.735, 0.302, 0.018), V3(0.752, 0.476, 0.016), V3(0.722, 0.508, 0.012), V3(0.672, 0.400, 0)], 0.006
        ))
    static let diffO = Line(
        CarForm.loop([V3(-1, 0.05, 0.01), V3(0.660, 0.05, 0.01), V3(0.672, 0.240, 0.05), V3(0.560, 0.332, 0.06), V3(-1, 0.350, 0.01)]))
    static func round(_ q: V3) -> V2 { q.z > 0 ? V2(1.0 * atan2(q.x, q.z - 1.40), q.y) : V2(0.95 * atan2(q.x, -q.z - 1.50), q.y) }
    static func onHead(_ a: Float, _ y: Float) -> P { hull.point(hull.hit(V3(0, y, 1.40), V3(sin(a), 0, cos(a)))) }
    static func onTail(_ a: Float, _ y: Float) -> P {
        let h = a / 0.95
        return hull.point(hull.hit(V3(0, y, -1.50), V3(sin(h), 0, -cos(h))))
    }
    static func gScreen(_ q: V3) -> Float {
        let h = q.x / 0.5
        return CarForm.smax(CarForm.smax(q.x - (0.712 - 0.350 * (q.y - 0.93)), q.y - (1.380 - 0.036 * h * h), 0.09), 0.962 - q.y, 0.05)
    }
    static func gBack(_ q: V3) -> Float {
        let h = q.x / 0.5
        return CarForm.smax(CarForm.smax(q.x - (0.606 - 0.330 * (q.y - 1.06)), q.y - (1.330 - 0.030 * h * h), 0.06), 1.066 - q.y, 0.05)
    }
    static func behind(_ q: V3) -> Float { (q.z > 0 ? gScreen(q) : q.z < -0.8 ? gBack(q) : 0.1) + 0.009 }
    static func pillar(_ q: V3) -> Float { abs(q.z + 0.128 + 0.050 * (q.y - 1.0)) - 0.046 }
    static func belt(_ z: Float) -> Float { 0.966 - 0.020 * z + 0.008 * z * z }
    static let handles: [(Float, Float)] = [(0.010, 0.882), (-0.985, 0.896)], plateY: Float = 0.752
    private static func plateDip(_ q: V3) -> Float {
        q.z > -1.9 ? 0 : 0.016 * Assembly.ease(0.322, 0.302, q.x) * Assembly.ease(0.088, 0.071, abs(q.y - plateY - 0.004))
    }

    struct Cuts {
        var c: CarCut, arch: [CarForm.Cut] = [], head: [CarForm.Cut] = [], tail: [CarForm.Cut] = [], mouth: [CarForm.Cut] = [],
            vent: [CarForm.Cut] = []
    }
    static func cut(_ lod: Int) -> Cuts {
        var o = Cuts(c: CarCut(hull, lod, [(34, 84, 30), (22, 50, 18), (9, 21, 8), (5, 14, 5)][lod], [66, 38, 18, 13][lod]))
        let p: Set<Int> = [K.paint]
        func rf(_ q: V3) -> V2 { round(q) }
        func xy(_ q: V3) -> V2 { V2(q.x, q.y) }
        func zy(_ q: V3) -> V2 { V2(q.z, q.y) }
        func xz(_ q: V3) -> V2 { V2(q.x, q.z) }
        func archD(_ q: V3) -> Float { min(len(V2(q.z - wf, q.y - wr)), len(V2(q.z - wb, q.y - wr))) - arch }
        func flank(_ q: V3) -> Bool { q.x > 0.42 && q.z < 1.05 && q.z > -1.30 }
        func front(_ q: V3) -> Bool { q.z > 1.80 && q.y < 0.76 }
        func bump(_ q: V3) -> Float { q.z > 0 ? q.z - 1.648 - 0.80 * (q.y - 0.660) : rearJoint(V2(q.z, q.y)) }
        if lod < 3 {
            let f: Float = [1, 2.3, 5.5][lod]
            o.c.refine(0.016 * f, 0.012, in: { $0.x > 0.45 && $0.y < 0.86 }, archD)
            o.c.refine(0.010 * f, 0.006, in: { $0.z > 1.45 && $0.x > 0.3 && $0.y > 0.55 && $0.y < 0.90 }) { headO(rf($0)) }
            o.c.refine(0.011 * f, 0.006, in: { $0.z < -1.6 && $0.y > 0.68 && $0.y < 1.04 }) { tailO(rf($0)) }
            if lod == 0 {
                o.c.refine(0.018) { $0.z < -1.6 && $0.y > 0.74 && $0.y < 0.98 && tailO(rf($0)) < 0 }
                o.c.refine(0.018) { $0.z > 1.45 && $0.x > 0.35 && $0.y > 0.6 && $0.y < 0.85 && headO(rf($0)) < 0 }
            }
            o.c.refine(0.011 * f, 0.005, in: { $0.z > 1.80 && $0.y > 0.15 && $0.y < 0.80 }) { q in
                min(abs(grilleO(xy(q))), min(abs(intakeO(xy(q))), lod < 2 ? abs(ventO(xy(q))) : 1))
            }
            o.c.refine(0.020 * f, 0.010, in: { $0.x > 0.4 && $0.y > 0.90 && $0.y < 1.44 && $0.z < 0.90 && $0.z > -1.60 }) { dlo(zy($0)) }
            if lod < 2 {
                let k = 0.016 * f, w: Float = lod == 0 ? 0.007 : 0.004
                o.c.refine(k, 0.012, in: { $0.z > 0 && $0.y > 0.93 }) { abs(gScreen($0) + 0.016) - 0.016 }
                o.c.refine(k, 0.012, in: { $0.z < -0.9 && $0.y > 1.03 }) { abs(gBack($0) + 0.011) - 0.011 }
                if lod == 0 { o.c.refine(0.020) { $0.x > 0.58 && abs($0.z) < 2.0 && $0.y > 0.40 && $0.y < 0.84 } }
                o.c.refine(k, w, in: { $0.z > 0.90 && $0.y > 0.60 }) { bonnet(xz($0)) }
                o.c.refine(k, w, in: { $0.z < -1.75 && $0.y > 0.55 }) { boot(xy($0)) }
                o.c.refine(k, w, in: { $0.z < -1.65 && $0.z > -1.95 && $0.y > 0.98 && $0.x < 0.65 }) { $0.z + 1.812 }
                o.c.refine(k, w, in: flank) { min(abs(doorF(zy($0))), abs(doorR(zy($0)))) }
                o.c.refine(k, w, in: { $0.x > 0.5 && abs($0.z) > 1.4 && $0.z > -2.05 && $0.y > 0.5 && $0.y < 0.9 }, bump)
            }
            if lod == 0 {
                let hs = handles
                o.c.refine(0.0075, 0.020, in: { $0.x > 0.6 && $0.y > 0.75 && $0.y < 1.0 }) { q in
                    hs.map { abs(CarParts.atCup(q, $0.0, $0.1)) }.min()!
                }
                o.c.refine(0.012, 0.012, in: { $0.z < -1.9 && $0.y > 0.6 && $0.y < 0.92 }) { q in
                    max(abs(q.x) - 0.312, abs(q.y - plateY - 0.004) - 0.080)
                }
                o.c.refine(0.010, 0.006, in: { $0.z < -1.7 && $0.y > 0.36 && $0.y < 0.48 }) { q in
                    let r = rf(q)
                    return max(abs(r.x - 0.70) - 0.095, abs(r.y - 0.418) - 0.010)
                }
            }
            if lod == 0 {
                o.c.trace([-0.010, 0, 0.010], in: { $0.z < -1.9 && $0.y > 0.6 && $0.y < 0.95 }) { q in
                    max(abs(q.x) - 0.312, abs(q.y - plateY - 0.004) - 0.0795)
                }
            }
            if lod < 2 {
                o.c.refine(lod == 0 ? 0.014 : 0.032, 0.026, in: { $0.x > 0.58 && abs($0.z) < 1.95 && $0.y > 0.76 && $0.y < 0.94 }) {
                    $0.y - crease($0.z)
                }
                let bon: (V3) -> Bool = { $0.z > 0.94 && $0.z < 2.28 && $0.x > 0.3 && $0.y > 0.70 }
                o.c.refine(lod == 0 ? 0.018 : 0.036, 0.048, in: bon) { $0.x - step($0.z) }
                o.c.trace(lod == 0 ? [-0.044, -0.022, 0, 0.022, 0.044] : [-0.040, 0, 0.040], in: bon) { $0.x - step($0.z) }
                o.c.trace(
                    lod == 0 ? [0.0275, 0.0305, 0.0335] : [0.0265, 0.0345],
                    in: { q in q.x > 0.45 && q.y < 0.78 && min(abs(q.z - wf), abs(q.z - wb)) < 0.46 }, archD)
                o.c.trace(lod == 0 ? [-0.010, -0.003, 0.003, 0.010] : [-0.012, 0, 0.012], in: { $0.x > 0.58 && abs($0.z) < 1.95 }) {
                    $0.y - crease($0.z)
                }
            }
        } else {
            o.c.refine(0.070, 0.012, in: { $0.z > 1.45 && $0.x > 0.3 && $0.y > 0.55 && $0.y < 0.90 }) { headO(rf($0)) }
            o.c.refine(0.080, 0.012, in: front) { q in min(abs(grilleO(xy(q))), min(abs(intakeO(xy(q))), abs(ventO(xy(q))))) }
            o.c.refine(0.095, 0.012, in: { $0.z > 0 && $0.y > 0.94 }, gScreen)
        }  // far off the face stays the same face
        o.arch = o.c.open(p, K.drop, near: { $0.x > 0.45 && $0.y < 0.80 }, archD)
        o.c.open(p, K.plastic, near: { $0.y < 0.35 }) { $0.y - 0.228 }
        func scr(_ q: V3) -> Bool { q.z > 0 && q.y > 0.94 }
        func bk(_ q: V3) -> Bool { q.z < -0.95 && q.y > 1.04 }
        if lod == 0 {
            o.c.open(p, K.gap, near: scr) { gScreen($0) - 0.0035 }
            o.c.open(p, K.gap, near: bk) { gBack($0) - 0.0035 }
        }
        o.c.open([K.paint, K.gap], K.frit, near: scr, gScreen)
        o.c.open([K.frit], K.screen, near: { $0.z > 0 }) { gScreen($0) + 0.028 + 0.008 * smooth(1.30, 1.02, $0.y) }
        o.c.open([K.paint, K.gap], K.frit, near: bk, gBack)
        o.c.open([K.frit], K.back, near: { $0.z < -0.9 }) { gBack($0) + 0.022 }
        func up(_ q: V3) -> Bool { q.x > 0.35 && q.y > 0.94 && q.y < 1.42 && q.z < 0.90 && q.z > -1.60 }
        func fd(_ q: V3) -> Float { dlo(zy(q)) }
        if lod < 3 { o.c.open(p, K.bright, near: up) { fd($0) - (lod == 0 ? 0.0085 : 0.010) } }
        o.c.open([K.paint, K.bright], K.seal, near: up, fd)
        o.c.open([K.seal], K.glass, near: up) { fd($0) + (lod > 1 ? 0.016 : 0.0105) }
        o.c.open([K.glass], K.gloss, near: up, pillar)
        if lod < 3 {
            o.c.open([K.glass], K.gloss, near: up) { 0.640 - $0.z }
            o.c.open([K.glass], K.gloss, near: up) { abs($0.z + 1.060 - 0.30 * ($0.y - 1.1)) - 0.020 }
        }
        if lod == 0 {
            o.c.open([K.gloss], K.gap, near: { up($0) && $0.z > -0.5 && $0.z < 0.2 }) { abs($0.z + 0.128 + 0.050 * ($0.y - 1.0)) - 0.0018 }
            o.c.press([K.seal]) { 0.0045 * smooth(0.0005, -0.0105, fd($0)) }
            o.c.press([K.glass, K.gloss, K.gap]) { up($0) && fd($0) < -0.005 ? 0.0045 : 0 }
        }
        func fh(_ q: V3) -> Float { headO(rf(q)) }
        func ft(_ q: V3) -> Float { tailO(rf(q)) }
        func nh(_ q: V3) -> Bool { q.z > 1.40 && q.x > 0.3 && q.y > 0.58 && q.y < 0.88 }
        func nt(_ q: V3) -> Bool { q.z < -1.55 && q.y > 0.70 && q.y < 1.02 }
        if lod == 0 {
            o.c.open(p, K.gap, near: nh) { fh($0) - 0.0030 }
            o.c.open(p, K.gap, near: nt) { ft($0) - 0.0024 }
        }
        o.head = o.c.open([K.paint, K.gap], K.lamp, near: nh, fh)
        o.tail = o.c.open([K.paint, K.gap], K.tail, near: nt, ft)
        if lod < 3 { o.c.open(p, K.bright, near: front) { grilleO(xy($0)) - 0.0075 } }
        o.mouth += o.c.open([K.paint, K.bright], K.grille, near: front) { grilleO(xy($0)) }
        o.mouth += o.c.open(p, K.intake, near: front) { intakeO(xy($0)) }
        o.vent = o.c.open(p, K.vent, near: front) { ventO(xy($0)) }
        o.c.open(p, K.plastic, near: { $0.z < -1.95 && $0.y < 0.45 }) { diffO(xy($0)) }
        o.c.open(p, K.cowl, near: { $0.z > 0.74 && $0.z < 1.3 && $0.y > 0.87 && $0.y < 1.04 }) {
            max(CarForm.smax($0.z - 1.081 + 0.255 * $0.x * $0.x, $0.x - 0.675, 0.03), $0.y - 0.968)
        }
        for e: Float in [-0.0095, 0, 0.0095] where lod < 3 {
            o.c.open(p, nil, near: { $0.z < -1.9 && $0.y < 0.55 && $0.x > 0.45 }) { rf($0).y - 0.418 - e }
        }  // first its edges and its middle: a strip narrower than the triangles would be missed
        if lod < 3 {
            o.c.open(p, K.reflector, near: { $0.z < -1.9 && $0.y < 0.55 }) {
                let r = rf($0)
                return CarForm.smax(abs(r.x - 0.70) - 0.095, abs(r.y - 0.418) - 0.0095, 0.008)
            }
            o.c.gap(p, near: { $0.z > 0.92 && $0.y > 0.66 }) { bonnet(xz($0)) }
            o.c.gap([K.paint, K.tail], near: { $0.z < -1.812 && $0.y > 0.58 }) { boot(xy($0)) }
            o.c.gap(p, near: { $0.z < -1.70 && $0.z > -1.95 && $0.y > 0.99 && $0.x < 0.604 }) { $0.z + 1.812 }
            o.c.gap([K.paint, K.gloss, K.bright], near: { flank($0) && $0.z > -0.20 }) { doorF(zy($0)) }
            o.c.gap([K.paint, K.gloss, K.bright], near: { flank($0) && doorF(zy($0)) > 0.0046 }) { doorR(zy($0)) }
            if lod < 2 {
                o.c.gap(
                    p, near: { $0.x > 0.55 && abs($0.z) > 1.45 && $0.y > ($0.z > 0 ? 0.55 : 0.50) && $0.y < 0.80 && $0.z > -2.02 }, bump)
            }
        }
        if lod == 0 {
            let hs = handles
            o.c.press([K.paint]) { q in q.x < 0.6 ? 0 : hs.reduce(Float(0)) { $0 + CarParts.cup(q, $1.0, $1.1) } }
            o.c.press([K.paint, K.gap]) { plateDip($0) }
        }
        return o
    }

    static func inside(_ taxi: Bool) -> Cabin {
        Cabin(
            belt: 0.960, roof: 1.412, floor: 0.255, dash: 0.600, screen: 1.040, seat: -0.120, rear: -1.055, half: 0.690, end: -1.76,
            shelf: 0.985, tone: taxi ? 1 : 2)
    }
    static func build(_ lod: Int, trace: Bool, taxi: Bool) -> Mesh {
        let m = Mesh(), o = cut(lod), c = o.c, plain = lod == 0 && !trace ? cut(1).c : c, far = lod == 3 || trace, fine = lod == 0,
            white = CarParts.clear, red = V3(0.13, 0.003, 0.003), dark = V3(0.010, 0.010, 0.010)
        m.grime = Assembly.spray([wf, wb], wr, arch, top: 1.00)
        Assembly.skins(m, c, trace: trace)
        Assembly.wells(m, o.arch, [wf, wb], wr, arch, inner: 0.47, lod)
        m.box(V3(0, 0.215, 0.02), V3(1.44, 0.09, 2.10), .flat, dark)
        m.box(V3(0, 0.22, 1.93), V3(1.2, 0.06, 0.52), .flat, dark)
        m.box(V3(0, 0.24, -1.92), V3(1.2, 0.08, 0.55), .flat, dark)
        if taxi { sign(m, lod) }
        if far {
            m.lay(c.of(K.tail), .lens, V3(0.13, 0.004, 0.004))
            m.lay(c.of(K.lamp), .lens, V3(0.045, 0.047, 0.050))
            m.lay(c.of(K.grille, K.intake, K.vent), .flat, V3(0.008, 0.008, 0.008))
            if trace {
                Assembly.shell(m, c, belt: belt, floor: 0.25, -1.80...1.90, half: 0.84)
                return m
            }
            for g in headLines(3) { CarParts.guide(m, g, sink: 0, V2(0.0080, 0.005), .lens, white, 3) }
            plates(m, 3)
            CarParts.mirror(m, at: V3(0.922, 1.050, 0.655), foot: .zero, 3)
            return m
        }
        Assembly.lampBox(m, c.of(K.lamp), o.head, depth: 0.050, lod, box: V3(0.017, 0.018, 0.020), edge: V3(0.045, 0.046, 0.050)) { q in
            let f = headO(round(q))
            return 0.050 * smooth(0.000, -0.012, f) + 0.0035 * sin(round(q).x * 330) * smooth(-0.012, -0.018, f)
        }
        for g in headLines(lod) { CarParts.guide(m, g, sink: 0.016, V2(0.0042, 0.0055), .lens, white, lod) }
        if lod < 2 {
            for (a, y) in [(Float(0.600), Float(0.6925)), (0.715, 0.7045), (0.830, 0.7200)] {
                let q = onHead(a, y)
                CarParts.projector(m, q, simd_normalize(V3(q.n.x * 0.30, -0.02, 1)), 0.0195, sink: 0.033, lod)
            }
        }
        if fine {
            CarParts.guide(
                m,
                (0...16).map {
                    let a = mix(0.90, 1.09, Float($0) / 16)
                    return onHead(a, 0.7355 + 0.20 * (a - 0.9))
                }, sink: 0.030, V2(0.0070, 0.0040), .chrome, V3(0.42, 0.38, 0.32), 0)
        }
        Assembly.lampBox(m, c.of(K.tail), o.tail, depth: 0.032, lod, box: red, edge: red * 0.7) { q in
            let f = tailO(round(q))
            return 0.032 * smooth(0.000, -0.010, f) + 0.0020 * sin(round(q).x * 420) * smooth(-0.010, -0.016, f)
        }
        for g in tailLines(lod) { CarParts.guide(m, g, sink: 0.013, V2(0.0058, 0.0055), .lens, V3(0.36, 0.010, 0.009), lod) }
        if lod < 2 {
            let deep = V3(0.19, 0.004, 0.004)
            Assembly.ribs(m, { onTail($0, $1) }, { tailO(round($0)) }, u: 0.63...1.09, v: 0.775...0.950, 46, sink: 0.022, lod) { a, y in
                y < 0.838 && a > 0.655 && a < 0.870
                    ? V3(0.33, 0.335, 0.34) : (y > 0.848 && y < 0.886 && a > 0.690 && a < 0.945 ? V3(0.30, 0.090, 0.012) : deep)
            }
            Assembly.ribs(m, { hull.back($0, $1) }, { tailO(round($0)) }, u: 0.0...0.57, v: 0.86...0.945, 58, sink: 0.022, lod) { _, _ in
                deep
            }
        } else {
            CarParts.guide(m, block(0.700, 0.930), sink: 0.020, V2(0.0170, 0.004), .lens, V3(0.32, 0.12, 0.03), lod, round: 6)
            CarParts.guide(
                m, (0...6).map { onTail(mix(0.665, 0.860, Float($0) / 6), 0.8080) }, sink: 0.020, V2(0.0170, 0.004), .lens,
                V3(0.40, 0.40, 0.40), lod, round: 6)
        }
        // front openings
        m.lay(c.of(K.grille), .flat, V3(0.005, 0.005, 0.005), sink: 0.045)
        m.lay(c.of(K.intake), .flat, V3(0.005, 0.005, 0.005), sink: 0.070)
        m.lay(c.of(K.vent), .trim, V3(0.010, 0.010, 0.010), sink: 0.035)
        m.ao = 0.75
        m.wall(o.mouth, .trim, CarParts.black) { q in q.n * (q.p.y > 0.5 ? -0.045 : -0.070) }
        m.wall(o.vent, .trim, CarParts.black) { q in q.n * -0.035 }
        m.ao = 1
        let at = { (x: Float, y: Float) -> P in hull.front(x, y) }
        for k in 0..<(lod == 2 ? 3 : 6) {
            let y = lod == 2 ? 0.585 + Float(k) * 0.045 : 0.5755 + Float(k) * 0.0222
            Assembly.bar(
                m, at, { _ in y }, Assembly.reach(grilleO, y, 0.2, 0.5).1, sink: 0.012, V2(0.0036, 0.0090), lod == 2 ? .trim : .chrome,
                lod == 2 ? V3(0.10, 0.10, 0.105) : V3(0.20, 0.20, 0.21), lod)
        }
        for k in 0..<(lod == 2 ? 2 : 4) {
            let y = lod == 2 ? 0.29 + Float(k) * 0.07 : 0.272 + Float(k) * 0.0365
            Assembly.bar(
                m, at, { _ in y }, Assembly.reach(intakeO, y, 0.3, 0.60).1, sink: 0.022, V2(0.0060, 0.011), .trim,
                V3(0.0175, 0.0175, 0.018), lod)
        }
        if fine {
            for i in -14...14 {
                let x = Float(i) * 0.029
                m.bar(
                    (0...4).map { k in
                        let y = mix(0.558, 0.702, Float(k) / 4), q = hull.front(abs(x), y)
                        return V3(x, y, q.p.z - 0.026)
                    }, .trim, V3(0.014, 0.014, 0.0145), e: 3.4, seg: 6
                ) { _ in V2(0.0020, 0.007) }
            }
            for s in [Float(1), -1] {
                for k in 0..<3 {
                    let y = 0.325 + Float(k) * 0.040, r = Assembly.reach(ventO, y, 0.58, 0.80, gap: 0.004), a = hull.front(r.0, y),
                        b = hull.front(r.1, y)
                    m.bar([a, b].map { CarParts.X($0.p - $0.n * 0.020, s) }, .trim, CarParts.black, e: 3.4, seg: 8, side: V3(0, 1, 0)) {
                        _ in V2(0.004, 0.009)
                    }
                }
            }
        }
        m.bar(
            (0...30).map { i in
                let x = mix(-0.66, 0.66, Float(i) / 30), q = hull.front(abs(x), 0.215)
                return V3(x, q.p.y, q.p.z + 0.010 - 0.028 * smooth(0.44, 0.66, abs(x)))
            }, .trim, CarParts.black, e: 3.4, seg: fine ? 12 : 5, side: V3(0, 1, 0)
        ) { _ in V2(0.0065, 0.018) }
        Assembly.lining(m, plain, belt: belt, doors: -1.74...1.00, roof: 1.43, floor: 0.27, rearCut: -1.80, away: behind, rim: c)
        inside(taxi).build(m, hull, lod)
        if fine {
            for x in [Float(0.235), 0.560] {
                Assembly.sensor(m, hull.front(x, x < 0.4 ? 0.440 : 0.560))
                Assembly.sensor(m, hull.back(x, 0.520))
            }
            Assembly.towing(m, hull.back(0.430, 0.440))
            Assembly.towing(m, hull.front(0.600, 0.470))
        }
        if lod < 2 {
            Assembly.emblem(m, hull.front(0, 0.632), 0.034, lod)
            Assembly.emblem(m, hull.back(0, 0.985), 0.026, lod)
        }
        trim(m, lod)
        return m
    }
    private static func headLines(_ lod: Int) -> [[P]] {
        let k = [72, 30, 9][min(lod, 2)]
        func line(_ q: [V3], _ d: Float) -> [P] {
            CarParts.inside(Craft.curve(q, k).map { V2($0.x, $0.y) }, headO, d).map { onHead($0.x, $0.y) }
        }
        return [
            line([V3(0.482, 0.6990, 0), V3(0.60, 0.7170, 0), V3(0.80, 0.7455, 0), V3(1.00, 0.7665, 0), V3(1.120, 0.7675, 0)], 0.0115),
            line([V3(0.486, 0.6805, 0), V3(0.64, 0.6680, 0), V3(0.86, 0.6860, 0), V3(1.00, 0.7160, 0), V3(1.045, 0.7330, 0)], 0.0130)
        ]
    }
    private static func tailLines(_ lod: Int) -> [[P]] {
        let k = [34, 12, 5][min(lod, 2)]
        let top = (0...k).map { i -> P in
            let a = mix(0, 1.075, Float(i) / Float(k))
            return a < 0.50 ? hull.back(a * 1.0, 0.9235) : onTail(a, 0.9235 + 0.006 * smooth(0.5, 0.9, a))
        }
        var r = [top]
        if lod < 2 {
            for a in [Float(0.655), 0.955] {
                r.append(
                    (0...6).map {
                        let t = Float($0) / 6
                        return onTail(a + 0.055 * t * (a > 0.8 ? 1 : 0), mix(0.812, 0.905, t))
                    })
            }
        }
        return r
    }
    private static func block(_ a: Float, _ b: Float) -> [P] { (0...8).map { onTail(mix(a, b, Float($0) / 8), 0.866) } }
    private static func plates(_ m: Mesh, _ lod: Int) {
        CarParts.plate(m, V3(0, 0.480, max(hull.front(0, 0.43).p.z, hull.front(0, 0.53).p.z) + 0.011), back: false, lod)
        CarParts.plate(
            m, V3(0, plateY, min(hull.back(0, plateY - 0.055).p.z, hull.back(0, plateY + 0.055).p.z) + (lod == 0 ? 0.008 : -0.011)),
            back: true, lod)
    }
    /// roof sign of a Paris taxi, its two small lamps underneath
    private static func sign(_ m: Mesh, _ lod: Int) {
        let y = hull.top(0, -0.12).p.y, seg = [20, 12, 8, 6][lod]
        m.pill(V3(0, y + 0.012, -0.12), V3(0.235, 0.018, 0.085), .trim, CarParts.black, n: 5, seg: seg)
        m.pill(V3(0, y + 0.080, -0.12), V3(0.215, 0.062, 0.066), .lens, V3(0.66, 0.65, 0.60), n: 9, seg: seg * 2)
        for s in [Float(1), -1] {
            let z = -0.12 + s * 0.0672, r = V3(s * 0.190, 0, 0), u = V3(0, 0.046, 0), c = V3(0, y + 0.080, z)
            m.quad(
                c - r - u, c + r - u, c + r + u, c - r + u, .decal, V3(0.72, 0.71, 0.68),
                uv: (V2(0.01, 0.97), V2(0.49, 0.97), V2(0.49, 0.58), V2(0.01, 0.58)), n: V3(0, 0, s))
        }
    }
    static let wipers = [
        CarParts.Wipe(a: V2(-0.610, 1.003), b: V2(0.040, 0.994), c: V2(0.055, 0.964), sweep: 1.48),
        CarParts.Wipe(a: V2(0.040, 1.016), b: V2(0.560, 0.998), c: V2(0.575, 0.962), sweep: 1.36)
    ]
    private static func trim(_ m: Mesh, _ lod: Int) {
        let h = hull, fine = lod == 0
        plates(m, lod)
        for (i, q) in handles.enumerated() { CarParts.handle(m, h, q.0, q.1, lod, lock: i == 0) }
        CarParts.mirror(m, at: V3(0.922, 1.050, 0.655), foot: h.side(0.715, 0.984).p, lod)
        if lod < 2 {
            CarParts.swept(m, { h.front($0, $1) }, wipers)
            Assembly.fin(m, h, -0.98, 0.64)
        }
        if fine {
            for k in 0..<6 {
                let z0: Float = 1.066 - Float(k) * 0.006
                m.bar(
                    (0...16).map { i in
                        let x = mix(-0.60, 0.60, Float(i) / 16), q = h.top(abs(x), z0 - 0.255 * x * x)
                        return q.p * V3(0, 1, 1) + V3(x, 0.0015, 0)
                    }, .trim, CarParts.black, e: 3, seg: 5, side: V3(0, 0, 1)
                ) { _ in V2(0.0012, 0.0022) }
            }
            for x in [Float(-0.30), 0.30] {
                let q = h.top(abs(x), 1.16)
                m.pill(V3(x, q.p.y + 0.004, 1.16), V3(0.017, 0.007, 0.011), .trim, CarParts.black, n: 3, seg: 12)
            }
            Assembly.flap(m, h, z: -1.560, y: 0.795, V2(0.080, 0.070), s: -1)
        }
        if lod < 2 { for s in [Float(1), -1] { Assembly.exhaust(m, V3(s * 0.52, 0.232, -2.235), 0.034) } }
    }

    /// the roof sign as the fare sees it: green when the taxi is free, red when it is taken
    static func fare(_ taken: Bool) -> Mesh {
        let m = Mesh()
        sign(m, taken ? V3(0.90, 0.030, 0.016) : V3(0.020, 0.62, 0.090))
        return m
    }
    /// the light inside the roof sign
    static func sign(_ m: Mesh, _ c: V3) {
        let y = hull.top(0, -0.12).p.y
        m.tint = 1
        for s in [Float(1), -1] {
            m.quad(
                V3(-s * 0.18, y + 0.045, -0.12 + s * 0.0704), V3(s * 0.18, y + 0.045, -0.12 + s * 0.0704),
                V3(s * 0.18, y + 0.119, -0.12 + s * 0.0704), V3(-s * 0.18, y + 0.119, -0.12 + s * 0.0704), .glowCard, c,
                uv: (V2(0.0226, 0.923), V2(0.4774, 0.923), V2(0.4774, 0.610), V2(0.0226, 0.610)), n: V3(0, 0, s))
        }
        m.tint = 0
    }
    static func lights(_ part: Int, _ lod: Int, taxi: Bool) -> Mesh {
        let m = Mesh(), w = V3(1, 0.96, 0.90), red = V3(1, 0.020, 0.010), amber = V3(1, 0.36, 0.02)
        switch part {
        case 0:
            if lod == 0 { Cabin.screen(m, belt: 0.960, dash: 0.600) }
            for g in headLines(min(lod, 1)) { CarParts.guide(m, g, sink: 0.0135, V2(0.0046, 0.0057), .head, w, min(lod, 1)) }
            for (a, y) in [(Float(0.600), Float(0.6925)), (0.715, 0.7045), (0.830, 0.7200)] {
                for s in [Float(1), -1] {
                    let q = onHead(a, y), p = CarParts.X(q.p - q.n * 0.020, s)
                    m.pill(p, V3(0.0125, 0.0100, 0.006), .head, w * 1.5, n: 2.2, seg: 10)
                }
            }
            CarParts.guide(m, tailLines(1)[0], sink: 0.0105, V2(0.0062, 0.0058), .tail, red, 1)
            if taxi {
                let y = hull.top(0, -0.12).p.y
                for s in [Float(1), -1] {
                    m.pill(V3(0, y + 0.028, -0.12 + s * 0.080), V3(0.045, 0.010, 0.010), .signal, V3(0.010, 0.010, 0.009), n: 4, seg: 10)
                }
            }
            m.tint = 1
            let k: Float = lod == 0 ? 0.6 : 1.7
            for s in [Float(1), -1] {
                let q = onHead(0.70, 0.710).p, t = onTail(0.80, 0.90).p
                Assembly.glow(m, CarParts.X(q, s) + V3(0, 0, 0.10), V3(0, 0, 1), V2(0.26, 0.20) * k, V3(1, 0.90, 0.72))
                Assembly.glow(m, CarParts.X(t, s) - V3(0, 0, 0.08), V3(0, 0, -1), V2(0.20, 0.13) * k, V3(0.55, 0.012, 0.006))
            }
            m.tint = 0
        case 1:
            for g in tailLines(1).dropFirst() { CarParts.guide(m, g, sink: 0.0100, V2(0.0066, 0.0060), .signal, red, 1) }
            CarParts.guide(m, block(0.66, 0.96), sink: 0.0120, V2(0.0080, 0.0050), .signal, red, 1, round: 6)
            m.tint = 1
            for s in [Float(1), -1] {
                Assembly.glow(m, CarParts.X(onTail(0.80, 0.866).p, s) - V3(0, 0, 0.09), V3(0, 0, -1), V2(0.2, 0.1), V3(1.6, 0.034, 0.016))
            }
            m.tint = 0
            m.bar(
                (0...8).map { i in
                    let x = mix(-0.17, 0.17, Float(i) / 8), q = hull.back(abs(x), 1.318)
                    return q.p * V3(0, 1, 1) + V3(x, -0.012, 0.030)
                }, .signal, red, e: 4, seg: 6, side: V3(0, 1, 0)
            ) { _ in V2(0.0070, 0.006) }
        default:
            let s: Float = part == 2 ? 1 : -1
            CarParts.guide(m, block(0.700, 0.930), sink: 0.0140, V2(0.0078, 0.005), .signal, amber, 1, sides: [s], round: 6)
            CarParts.guide(m, headLines(min(lod, 1))[0], sink: 0.0130, V2(0.0050, 0.0060), .signal, amber, min(lod, 1), sides: [s])
            m.pill(CarParts.X(V3(0.987, 1.053, 0.685), s), V3(0.026, 0.006, 0.016), .signal, amber, n: 2.5, seg: 8)
        }
        return m
    }
}

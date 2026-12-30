import Foundation
import simd

/// The low coupé: long bonnet, small cabin far back, a tail cut off short. Two seats, blades of light at the corners.
enum SportCar {
    typealias P = CarForm.P
    typealias K = CarForm.K
    static let wr: Float = 0.34, wf: Float = 1.325, wb: Float = -1.275, arch: Float = 0.378
    private static let nose = Curve([
        (0.08, 2.030), (0.15, 2.095), (0.24, 2.135), (0.36, 2.150), (0.46, 2.138), (0.54, 2.095), (0.60, 2.030), (0.68, 1.880),
        (0.80, 1.600)
    ])
    private static let back = Curve([
        (0.08, -1.900), (0.18, -1.985), (0.32, -2.070), (0.46, -2.110), (0.58, -2.112), (0.66, -2.096), (0.74, -2.100), (0.82, -2.128),
        (0.87, -2.146), (0.95, -2.150)
    ])
    private static let deck = Curve([
        (-2.30, 0.905), (-2.12, 0.893), (-1.95, 0.878), (-1.70, 0.876), (-1.30, 0.892), (-0.70, 0.884), (0.00, 0.858), (0.50, 0.838),
        (0.90, 0.812), (1.20, 0.774), (1.50, 0.722), (1.75, 0.664), (1.95, 0.602), (2.08, 0.546), (2.20, 0.480)
    ])
    private static let roof = Curve([
        (-2.10, 0.860), (-1.75, 0.960), (-1.40, 1.058), (-1.05, 1.138), (-0.70, 1.192), (-0.38, 1.216), (-0.12, 1.218), (0.10, 1.202),
        (0.35, 1.146), (0.70, 1.020), (1.00, 0.880)
    ])
    static func crease(_ z: Float) -> Float { 0.742 - 0.030 * z + 0.012 * z * z }
    private static func side(_ y: Float, _ z: Float) -> Float {
        let q = (z + 0.05) / 2.15, q2 = q * q
        var x: Float = 0.888 - 0.046 * q2 * q2 - 0.012 * q2 - 0.030 * max(z, 0) / 2.15 * q2
        x -= 0.44 * CarForm.plus(y - crease(z), 0.006)
        x -= 0.100 * CarForm.plus(0.44 - y, 0.05)
        x -= 0.42 * CarForm.plus(0.205 - y, 0.012)
        var free: Float = 1, swell: Float = 0
        for (w, h) in [(wf, Float(0.040)), (wb, 0.056)] {
            let r = len(V2((z - w) * 0.88, (y - wr) * 0.92))
            if r < 0.84 {
                free *= 1 - Assembly.ease(0.80, 0.46, r)
                swell += h * Assembly.ease(0.84, 0.38, r)
                swell += 0.0045 * Assembly.ease(0.4110, 0.4050, len(V2(z - w, y - wr)))
            }
        }
        // one long hollow along the door that fades towards the tail. Shallow and wide: a deeper one is a magnifying mirror and turns the street into scribbles
        let line: Float = 0.520 - 0.075 * z, g = (y - line) / 0.150
        x -= 0.017 * exp(-g * g) * smooth(1.00, 0.30, z) * smooth(-1.02, -0.36, z)
        x += swell
        let k = (y - 0.262 + 0.010 * z) / 0.034
        x += 0.011 * exp(-k * k) * free
        return x
    }
    private static func body(_ x: Float, _ y: Float, _ z: Float) -> Float {
        let u = x / 0.90, u2 = u * u, u6 = u2 * u2 * u2
        let a = (x - side(y, z)) * 0.95
        let f = (z - (nose(y) - 0.170 * u2 - 0.200 * u6)) * 0.92, r = ((back(y) + 0.070 * u2 + 0.150 * u6) - z) * 0.95
        let hood = Assembly.ease(0.75, 1.15, z)
        var t = deck(z) - (0.026 + 0.016 * hood) * u2
        // wings stand above the wheels, the bonnet lies between them
        let zf = (z - wf - 0.02) / 0.46, zr = (z - wb + 0.02) / 0.55
        t += 0.036 * exp(-zf * zf) * Assembly.ease(0.46, 0.74, x) + 0.030 * exp(-zr * zr) * Assembly.ease(0.52, 0.78, x)
        t -= 0.010 * hood * Assembly.ease(0.52, 0.30, x) * smooth(2.05, 1.70, z)
        var d = CarForm.smax(a, f, 0.17)
        d = CarForm.smax(d, r, 0.10)
        d = CarForm.smax(d, (y - t) * 0.97, mix(0.085, 0.022, Assembly.ease(-1.60, -2.02, z)))
        return CarForm.smax(d, 0.128 - y, 0.05)
    }
    private static func cabin(_ x: Float, _ y: Float, _ z: Float) -> Float {
        let v = y - 0.84, zz = abs(z + 0.25) / 1.45, u = x / 0.58, u2 = u * u
        let xs: Float = 0.752 - 0.40 * v - 0.62 * v * max(v, 0) - 0.120 * zz * zz * zz.squareRoot(), a = (x - xs) * 0.92
        let ws: Float = 0.905 - 1.88 * (y - 0.82) + 0.40 * (y - 0.82) * (1.18 - y) - 0.115 * u2 - 0.035 * u2 * u2, f = (z - ws) * 0.470
        let t = (y - (roof(z) - 0.034 * u2)) * 0.95
        var d = CarForm.smax(a, f, 0.065)
        return CarForm.smax(CarForm.smax(CarForm.smax(d, t, 0.090), 0.76 - y, 0.04), -1.98 - z, 0.04)
    }
    static let hull = Hull(y0: 0.52, zf: 1.30, zb: -1.40) { q in CarForm.smin(body(q.x, q.y, q.z), cabin(q.x, q.y, q.z), 0.020) }

    // ---- outlines
    static let dlo = Line(
        CarForm.loop([
            V3(0.530, 0.876, 0.026), V3(0.330, 0.984, 0), V3(0.130, 1.080, 0), V3(-0.050, 1.128, 0), V3(-0.300, 1.146, 0),
            V3(-0.600, 1.126, 0), V3(-0.880, 1.068, 0), V3(-1.120, 0.985, 0.022), V3(-1.000, 0.938, 0), V3(-0.650, 0.906, 0),
            V3(-0.100, 0.884, 0)
        ]))
    static let door = Line(
        CarForm.loop([
            V3(0.640, 0.262, 0.050), V3(0.700, 0.500, 0), V3(0.700, 0.700, 0), V3(0.628, 0.860, 0.050), V3(0.365, 1.005, 0),
            V3(0.150, 1.113, 0), V3(-0.040, 1.166, 0), V3(-0.300, 1.184, 0), V3(-0.500, 1.174, 0.030), V3(-0.572, 1.000, 0),
            V3(-0.640, 0.820, 0), V3(-0.640, 0.640, 0), V3(-0.590, 0.450, 0), V3(-0.560, 0.262, 0.050)
        ]))
    static let bonnet = Line(
        CarForm.loop([
            V3(-1, 0.905, 0.02), V3(0, 0.905, 0), V3(0.300, 0.884, 0), V3(0.560, 0.828, 0), V3(0.668, 0.815, 0.045), V3(0.690, 1.080, 0),
            V3(0.660, 1.380, 0), V3(0.585, 1.640, 0), V3(0.460, 1.800, 0), V3(0.300, 1.872, 0), V3(0.120, 1.892, 0),
            V3(-0.120, 1.892, 0.02), V3(-1, 1.892, 0.02)
        ]))
    static let boot = Line(
        CarForm.loop([
            V3(-1, 0.622, 0.02), V3(0.470, 0.622, 0.050), V3(0.575, 0.700, 0), V3(0.600, 0.840, 0), V3(0.602, 1.00, 0),
            V3(0.602, 1.9, 0.02), V3(-1, 1.9, 0.02)
        ]))
    static let headO = Line(
        CarForm.loop(
            [
                V3(0.500, 0.474, 0.014), V3(0.620, 0.482, 0), V3(0.800, 0.520, 0), V3(0.985, 0.590, 0), V3(1.150, 0.690, 0.012),
                V3(1.010, 0.664, 0), V3(0.820, 0.606, 0), V3(0.640, 0.556, 0), V3(0.505, 0.534, 0.014)
            ], 0.008))
    static let bandO = Line(
        CarForm.loop(
            [
                V3(-1, 0.672, 0.01), V3(0.500, 0.672, 0), V3(0.820, 0.690, 0), V3(1.110, 0.772, 0.012), V3(0.980, 0.790, 0),
                V3(0.700, 0.784, 0), V3(-1, 0.782, 0.01)
            ], 0.008))
    static let tailO = Line(
        CarForm.loop(
            [
                V3(0.330, 0.706, 0.016), V3(0.600, 0.708, 0), V3(0.820, 0.718, 0), V3(1.046, 0.766, 0.010), V3(0.900, 0.771, 0),
                V3(0.640, 0.758, 0), V3(0.300, 0.754, 0.016)
            ], 0.008))
    static let intakeO = Line(
        CarForm.loop(
            [
                V3(-1, 0.196, 0.01), V3(0.470, 0.196, 0.030), V3(0.610, 0.236, 0.030), V3(0.560, 0.352, 0.035), V3(0.380, 0.400, 0),
                V3(-1, 0.408, 0.01)
            ], 0.008))
    static let ventO = Line(
        CarForm.loop(
            [V3(0.690, 0.224, 0.016), V3(0.800, 0.262, 0.016), V3(0.812, 0.430, 0.014), V3(0.770, 0.440, 0.012), V3(0.722, 0.330, 0)], 0.006
        ))
    static let diffO = Line(
        CarForm.loop([
            V3(-1, 0.03, 0.01), V3(0.700, 0.03, 0.01), V3(0.710, 0.215, 0.05), V3(0.560, 0.330, 0.07), V3(0.300, 0.352, 0),
            V3(-1, 0.355, 0.01)
        ]))
    static func round(_ q: V3) -> V2 { q.z > 0 ? V2(1.0 * atan2(q.x, q.z - 1.18), q.y) : V2(0.95 * atan2(q.x, -q.z - 1.28), q.y) }
    static func onHead(_ a: Float, _ y: Float) -> P { hull.point(hull.hit(V3(0, y, 1.18), V3(sin(a), 0, cos(a)))) }
    static func onTail(_ a: Float, _ y: Float) -> P {
        let h = a / 0.95
        return hull.point(hull.hit(V3(0, y, -1.28), V3(sin(h), 0, -cos(h))))
    }
    static func gScreen(_ q: V3) -> Float {
        let h = q.x / 0.5
        return CarForm.smax(CarForm.smax(q.x - (0.672 - 0.460 * (q.y - 0.84)), q.y - (1.152 - 0.030 * h * h), 0.09), 0.856 - q.y, 0.05)
    }
    static func gBack(_ q: V3) -> Float {
        let h = q.x / 0.5, t = smooth(-0.80, -1.70, q.z)
        return CarForm.smax(CarForm.smax(q.x - mix(0.470, 0.545, t), q.z + 0.845 - 0.050 * h * h, 0.09), -1.715 - 0.03 * h * h - q.z, 0.09)
    }
    /// negative where the printed border of a window covers the lining
    static func behind(_ q: V3) -> Float { (q.z > 0 ? gScreen(q) : q.z < -0.7 ? gBack(q) : 0.1) + 0.010 }
    static func belt(_ z: Float) -> Float { 0.862 - 0.020 * z + 0.010 * z * z }
    static let handles: [(Float, Float)] = [(-0.470, 0.772)], plateY: Float = 0.520
    private static func plateDip(_ q: V3) -> Float {
        q.z > -1.7 ? 0 : 0.018 * Assembly.ease(0.326, 0.306, q.x) * Assembly.ease(0.090, 0.073, abs(q.y - plateY - 0.004))
    }

    struct Cuts {
        var c: CarCut, arch: [CarForm.Cut] = [], head: [CarForm.Cut] = [], tail: [CarForm.Cut] = [], mouth: [CarForm.Cut] = [],
            vent: [CarForm.Cut] = []
    }
    static func cut(_ lod: Int) -> Cuts {
        var o = Cuts(c: CarCut(hull, lod, [(38, 84, 32), (24, 50, 20), (10, 22, 9), (6, 14, 6)][lod], [66, 38, 18, 13][lod]))
        let p: Set<Int> = [K.paint]
        func rf(_ q: V3) -> V2 { round(q) }
        func xy(_ q: V3) -> V2 { V2(q.x, q.y) }
        func zy(_ q: V3) -> V2 { V2(q.z, q.y) }
        func xz(_ q: V3) -> V2 { V2(q.x, q.z) }
        func archD(_ q: V3) -> Float { min(len(V2(q.z - wf, q.y - wr)), len(V2(q.z - wb, q.y - wr))) - arch }
        func flank(_ q: V3) -> Bool { q.x > 0.40 && q.z < 0.80 && q.z > -0.80 }
        func front(_ q: V3) -> Bool { q.z > 1.60 && q.y < 0.50 }
        func bump(_ q: V3) -> Float { q.z > 0 ? q.z - 1.500 - 0.30 * (q.y - 0.6) : q.z + 1.600 + 0.12 * (q.y - 0.6) }
        func scr(_ q: V3) -> Bool { q.z > 0 && q.y > 0.83 }
        func bk(_ q: V3) -> Bool { q.z < -0.72 && q.y > 0.88 && q.x < 0.66 }
        if lod < 3 {
            let f: Float = [1, 2.3, 5.5][lod]
            o.c.refine(0.016 * f, 0.012, in: { $0.x > 0.45 && $0.y < 0.82 }, archD)
            o.c.refine(0.010 * f, 0.006, in: { $0.z > 1.30 && $0.x > 0.3 && $0.y > 0.42 && $0.y < 0.76 }) { headO(rf($0)) }
            o.c.refine(0.011 * f, 0.006, in: { $0.z < -1.5 && $0.y > 0.62 && $0.y < 0.84 }) { q in min(abs(tailO(rf(q))), abs(bandO(rf(q))))
            }
            if lod == 0 {
                o.c.refine(0.016) { $0.z < -1.5 && $0.y > 0.68 && $0.y < 0.80 && tailO(rf($0)) < 0 }
                o.c.refine(0.016) { $0.z > 1.30 && $0.x > 0.35 && $0.y > 0.44 && $0.y < 0.72 && headO(rf($0)) < 0 }
            }
            o.c.refine(0.011 * f, 0.005, in: { $0.z > 1.60 && $0.y > 0.13 && $0.y < 0.50 }) { q in
                min(abs(intakeO(xy(q))), lod < 2 ? abs(ventO(xy(q))) : 1)
            }
            o.c.refine(0.018 * f, 0.010, in: { $0.x > 0.35 && $0.y > 0.84 && $0.y < 1.18 && $0.z < 0.66 && $0.z > -1.25 }) { dlo(zy($0)) }
            o.c.refine(0.018 * f, 0.008, in: scr, gScreen)
            o.c.refine(0.018 * f, 0.008, in: bk, gBack)
            // whatever mirrors the street needs many true directions
            if lod < 2 {
                let k = 0.016 * f, w: Float = lod == 0 ? 0.007 : 0.004
                o.c.refine(lod == 0 ? 0.017 : 0.034) {
                    $0.x > 0.58 && $0.z > -1.05 && $0.z < 1.02 && abs($0.y - 0.520 + 0.075 * $0.z) < 0.25
                }
                o.c.refine(lod == 0 ? 0.017 : 0.036) { $0.z > 0.72 && $0.z < 2.02 && $0.y > 0.50 && $0.x < 0.84 }
                o.c.refine(k, w, in: { $0.z > 0.70 && $0.y > 0.50 }) { bonnet(xz($0)) }
                o.c.refine(k, w, in: { $0.z < -1.70 && $0.y > 0.55 }) { boot(xy($0)) }
                o.c.refine(k, w, in: { $0.z < -1.65 && $0.z > -1.95 && $0.y > 0.80 && $0.x < 0.65 }) { $0.z + 1.790 }
                o.c.refine(k, w, in: { $0.x > 0.5 && abs($0.z) > 1.35 && $0.y > 0.35 && $0.y < 0.8 }, bump)
                o.c.refine(k, w, in: { $0.z < -1.4 && $0.y < 0.42 }) { diffO(xy($0)) }
            }
            o.c.refine(0.016 * f, lod == 0 ? 0.007 : 0.004, in: flank) { door(zy($0)) }
            if lod == 0 {
                let hs = handles
                o.c.refine(0.0075, 0.020, in: { $0.x > 0.6 && $0.y > 0.66 && $0.y < 0.88 }) { q in
                    hs.map { abs(CarParts.atCup(q, $0.0, $0.1)) }.min()!
                }
                o.c.refine(0.012, 0.012, in: { $0.z < -1.7 && $0.y > 0.40 && $0.y < 0.66 }) { q in
                    max(abs(q.x) - 0.316, abs(q.y - plateY - 0.004) - 0.082)
                }
                o.c.trace([-0.010, 0, 0.010], in: { $0.z < -1.7 && $0.y > 0.40 && $0.y < 0.66 }) { q in
                    max(abs(q.x) - 0.316, abs(q.y - plateY - 0.004) - 0.0815)
                }
            }
            if lod < 2 {
                o.c.refine(lod == 0 ? 0.014 : 0.032, 0.026, in: { $0.x > 0.58 && abs($0.z) < 1.80 && $0.y > 0.66 && $0.y < 0.92 }) {
                    $0.y - crease($0.z)
                }
                o.c.trace(
                    lod == 0 ? [0.0270, 0.0300, 0.0330] : [0.0260, 0.0340],
                    in: { q in q.x > 0.45 && q.y < 0.78 && min(abs(q.z - wf), abs(q.z - wb)) < 0.46 }, archD)
                o.c.trace(lod == 0 ? [-0.012, -0.004, 0.004, 0.012] : [-0.012, 0, 0.012], in: { $0.x > 0.58 && abs($0.z) < 1.80 }) {
                    $0.y - crease($0.z)
                }
            }
        } else {
            o.c.refine(0.075, 0.012, in: { $0.z > 1.30 && $0.x > 0.3 && $0.y > 0.42 && $0.y < 0.76 }) { headO(rf($0)) }
            o.c.refine(0.085, 0.012, in: front) { min(abs(intakeO(xy($0))), abs(ventO(xy($0)))) }
            o.c.refine(0.095, 0.012, in: scr, gScreen)
        }  // far off the face stays the same face
        o.arch = o.c.open(p, K.drop, near: { $0.x > 0.45 && $0.y < 0.80 }, archD)
        o.c.open(p, K.plastic, near: { $0.y < 0.30 }) { $0.y - 0.176 }
        if lod == 0 {
            o.c.open(p, K.gap, near: scr) { gScreen($0) - 0.0035 }
            o.c.open(p, K.gap, near: bk) { gBack($0) - 0.0035 }
        }
        o.c.open([K.paint, K.gap], K.frit, near: scr, gScreen)
        o.c.open([K.frit], K.screen, near: { $0.z > 0 }) { gScreen($0) + ($0.y < 0.95 ? 0.034 : 0.026) }
        o.c.open([K.paint, K.gap], K.frit, near: bk, gBack)
        o.c.open([K.frit], K.back, near: { $0.z < -0.6 }) { gBack($0) + 0.026 }
        func up(_ q: V3) -> Bool { q.x > 0.30 && q.y > 0.84 && q.y < 1.18 && q.z < 0.66 && q.z > -1.25 }
        func fd(_ q: V3) -> Float { dlo(zy(q)) }
        func pillar(_ q: V3) -> Float { abs(q.z + 0.560 - 0.42 * (q.y - 1.0)) - 0.034 }
        o.c.open(p, K.seal, near: up, fd)
        o.c.open([K.seal], K.glass, near: up) { fd($0) + (lod > 1 ? 0.016 : 0.0105) }
        o.c.open([K.glass], K.gloss, near: up, pillar)
        if lod < 3 { o.c.open([K.glass], K.gloss, near: up) { 0.400 - $0.z } }
        if lod == 0 {
            o.c.press([K.seal]) { 0.0045 * smooth(0.0005, -0.0105, fd($0)) }
            o.c.press([K.glass, K.gloss]) { up($0) && fd($0) < -0.01 ? 0.0045 : 0 }
        }
        func fh(_ q: V3) -> Float { headO(rf(q)) }
        func ft(_ q: V3) -> Float { tailO(rf(q)) }
        func fb(_ q: V3) -> Float { bandO(rf(q)) }
        func nh(_ q: V3) -> Bool { q.z > 1.25 && q.x > 0.3 && q.y > 0.42 && q.y < 0.76 }
        func nt(_ q: V3) -> Bool { q.z < -1.40 && q.y > 0.62 && q.y < 0.86 }
        if lod == 0 {
            o.c.open(p, K.gap, near: nh) { fh($0) - 0.0030 }
            o.c.open(p, K.gap, near: nt) { fb($0) - 0.0022 }
        }
        o.head = o.c.open([K.paint, K.gap], K.lamp, near: nh, fh)
        o.c.open([K.paint, K.gap], K.gloss, near: nt, fb)
        o.tail = o.c.open([K.gloss], K.tail, near: nt, ft)
        o.mouth = o.c.open(p, K.intake, near: front) { intakeO(xy($0)) }
        o.vent = o.c.open(p, K.vent, near: front) { ventO(xy($0)) }
        o.c.open(p, K.plastic, near: { $0.z < -1.70 && $0.y < 0.48 }) { diffO(xy($0)) }
        o.c.open(p, K.cowl, near: { $0.z > 0.55 && $0.z < 1.1 && $0.y > 0.76 && $0.y < 0.90 }) {
            CarForm.smax($0.z - 0.900 + 0.255 * $0.x * $0.x, $0.x - 0.640, 0.03)
        }
        if lod < 3 {
            o.c.open(p, K.reflector, near: { $0.z < -1.6 && $0.y < 0.46 && $0.x > 0.4 }) {
                let r = rf($0)
                return CarForm.smax(abs(r.x - 0.86) - 0.070, abs(r.y - 0.392) - 0.0085, 0.008)
            }
            o.c.gap(p, near: { $0.z > 0.74 && $0.y > 0.54 }) { bonnet(xz($0)) }
            o.c.gap([K.paint, K.gloss], near: { $0.z < -1.790 && $0.y > 0.56 }) { boot(xy($0)) }
            o.c.gap(p, near: { $0.z < -1.68 && $0.z > -1.95 && $0.y > 0.80 && $0.x < 0.602 }) { $0.z + 1.790 }
            o.c.gap([K.paint, K.gloss], near: { flank($0) && $0.y > 0.25 }) { door(zy($0)) }
            if lod < 2 {
                o.c.gap(
                    p,
                    near: {
                        $0.x > 0.55 && abs($0.z) > 1.35 && $0.y > ($0.z > 0 ? 0.50 : 0.42) && $0.y < ($0.z > 0 ? 0.64 : 0.70) && $0.z > -1.8
                    }, bump)
            }
        }
        if lod == 0 {
            let hs = handles
            o.c.press([K.paint]) { q in q.x < 0.6 ? 0 : hs.reduce(Float(0)) { $0 + CarParts.cup(q, $1.0, $1.1) } }
            o.c.press([K.paint, K.gap]) { plateDip($0) }
        }
        return o
    }

    static let inside = Cabin(
        belt: 0.852, roof: 1.186, floor: 0.160, dash: 0.425, screen: 0.830, seat: -0.300, rear: nil, half: 0.650, end: -0.800, shelf: 0,
        tone: 1, sx: 0.355, rim: 0.085, sit: 0.205, back: 0.520, lean: 0.44, wall: 0.10)
    static func build(_ lod: Int, trace: Bool) -> Mesh {
        let m = Mesh(), o = cut(lod), c = o.c
        var plain = lod == 0 && !trace ? cut(1).c : c
        if lod == 0 { plain.s.removeAll { $0.k == K.seal } }
        let far = lod == 3 || trace, fine = lod == 0, white = CarParts.clear, red = V3(0.15, 0.003, 0.003), dark = V3(0.010, 0.010, 0.010)
        m.grime = Assembly.spray([wf, wb], wr, arch, top: 0.90)
        Assembly.skins(m, c, trace: trace)
        Assembly.wells(m, o.arch, [wf, wb], wr, arch, inner: 0.56, lod)
        m.box(V3(0, 0.165, 0.02), V3(1.50, 0.07, 1.78), .flat, dark)
        m.box(V3(0, 0.170, 1.78), V3(1.15, 0.05, 0.44), .flat, dark)
        m.box(V3(0, 0.185, -1.74), V3(1.15, 0.06, 0.40), .flat, dark)
        if far {
            m.lay(c.of(K.tail), .lens, V3(0.13, 0.004, 0.004))
            m.lay(c.of(K.lamp), .lens, V3(0.045, 0.047, 0.050))
            m.lay(c.of(K.intake, K.vent), .flat, V3(0.008, 0.008, 0.008))
            if trace {
                Assembly.shell(m, c, belt: belt, floor: 0.16, -1.70...1.10, half: 0.80)
                return m
            }
            CarParts.guide(m, blade(3), sink: 0, V2(0.0080, 0.005), .lens, white, 3)
            plates(m, 3)
            mirrors(m, 3)
            return m
        }
        Assembly.lampBox(m, c.of(K.lamp), o.head, depth: 0.046, lod, box: V3(0.014, 0.0145, 0.016), edge: V3(0.030, 0.031, 0.034)) { q in
            let f = headO(round(q))
            return 0.046 * smooth(0.000, -0.012, f) + 0.0030 * sin(round(q).x * 260) * smooth(-0.012, -0.018, f)
        }
        CarParts.guide(m, blade(lod), sink: 0.014, V2(0.0050, 0.0060), .lens, white, lod)
        if lod < 2 {
            for (a, y) in eyes {
                let q = onHead(a, y)
                CarParts.projector(m, q, simd_normalize(V3(q.n.x * 0.30, -0.02, 1)), 0.0145, sink: 0.028, lod)
            }
            CarParts.guide(m, wink(), sink: 0.018, V2(0.0052, 0.004), .lens, CarParts.clear, lod)
        }
        Assembly.lampBox(m, c.of(K.tail), o.tail, depth: 0.030, lod, box: red, edge: red * 0.7) { q in
            let f = tailO(round(q))
            return 0.030 * smooth(0.000, -0.010, f) + 0.0018 * sin(round(q).x * 480) * smooth(-0.010, -0.016, f)
        }
        CarParts.guide(m, tailLine(lod), sink: 0.012, V2(0.0052, 0.0050), .lens, V3(0.46, 0.014, 0.012), lod)
        if lod < 2 { CarParts.guide(m, stop(), sink: 0.018, V2(0.0062, 0.004), .lens, V3(0.16, 0.040, 0.010), lod, round: 6) }
        // front openings
        m.lay(c.of(K.intake), .flat, V3(0.005, 0.005, 0.005), sink: 0.080)
        m.lay(c.of(K.vent), .trim, V3(0.010, 0.010, 0.010), sink: 0.040)
        m.ao = 0.75
        m.wall(o.mouth, .trim, CarParts.black) { q in q.n * -0.080 }
        m.wall(o.vent, .trim, CarParts.black) { q in q.n * -0.040 }
        m.ao = 1
        let at = { (x: Float, y: Float) -> P in hull.front(x, y) }
        for k in 0..<(lod == 2 ? 2 : 4) {
            let y = lod == 2 ? 0.262 + Float(k) * 0.080 : 0.2330 + Float(k) * 0.0410
            Assembly.bar(
                m, at, { _ in y }, Assembly.reach(intakeO, y, 0.3, 0.70).1, sink: 0.026, V2(0.0048, 0.013), .trim,
                V3(0.0175, 0.0175, 0.018), lod)
        }
        if fine {
            for i in -18...18 {
                let x = Float(i) * 0.030, top = 0.396 - 0.10 * abs(x) * abs(x)
                m.bar(
                    (0...4).map { k in
                        let y = mix(0.205, top - 0.05 * smooth(0.42, 0.56, abs(x)), Float(k) / 4), q = hull.front(abs(x), y)
                        return V3(x, y, q.p.z - 0.044)
                    }, .trim, V3(0.012, 0.012, 0.0125), e: 3.4, seg: 6
                ) { _ in V2(0.0018, 0.007) }
            }
            for s in [Float(1), -1] {
                for k in 0..<2 {
                    let y = 0.312 + Float(k) * 0.050, r = Assembly.reach(ventO, y, 0.66, 0.86, gap: 0.004), a = hull.front(r.0, y),
                        b = hull.front(r.1, y)
                    m.bar([a, b].map { CarParts.X($0.p - $0.n * 0.022, s) }, .trim, CarParts.black, e: 3.4, seg: 8, side: V3(0, 1, 0)) {
                        _ in V2(0.004, 0.010)
                    }
                }
            }
        }
        // lip under the nose, fins of the diffuser
        m.bar(
            (0...34).map { i in
                let x = mix(-0.74, 0.74, Float(i) / 34), q = hull.front(abs(x), 0.166)
                return V3(x, 0.1420, q.p.z + 0.012 - 0.038 * smooth(0.50, 0.74, abs(x)))
            }, .trim, CarParts.black, e: 4, seg: fine ? 12 : 5, side: V3(0, 1, 0)
        ) { t in
            let k = smooth(0.80, 1, abs(2 * t - 1))
            return V2(mix(0.0055, 0.0020, k), mix(0.030, 0.006, k))
        }
        if lod < 2 {
            for x in [Float(-0.27), -0.09, 0.09, 0.27] {
                let q = hull.back(abs(x), 0.300), r = hull.back(abs(x), 0.165)
                m.bar(
                    [q.p, mix3(q.p, r.p, 0.5) - V3(0, 0, 0.010), r.p].map { V3(x, $0.y, $0.z - 0.004) }, .trim, CarParts.black, e: 4,
                    seg: 8, side: V3(1, 0, 0)
                ) { _ in V2(0.0050, 0.024) }
            }
        }
        Assembly.lining(m, plain, belt: belt, doors: -0.62...0.70, roof: 1.204, floor: 0.17, rearCut: -0.80, away: behind, rim: c)
        inside.build(m, hull, lod)
        // luggage floor under the rear window, a bar between the seats and it
        m.box(V3(0, 0.800, -1.250), V3(1.16, 0.03, 0.92), .seat, V3(0.022, 0.022, 0.023))
        m.box(V3(0, 0.825, -0.800), V3(1.20, 0.07, 0.03), .leather, V3(0.018, 0.018, 0.019))
        if lod < 2 {
            for s in [Float(1), -1] {
                m.bar(
                    Craft.curve(
                        [
                            V3(s * 0.17, 0.82, -0.785), V3(s * 0.185, 1.000, -0.790), V3(s * 0.25, 1.050, -0.790),
                            V3(s * 0.42, 1.050, -0.790), V3(s * 0.485, 1.000, -0.790), V3(s * 0.50, 0.82, -0.785)
                        ], fine ? 20 : 8), .alloy, V3(0.36, 0.365, 0.375), e: 2, seg: fine ? 10 : 6
                ) { _ in V2(0.0125, 0.0125) }
            }
        }
        trim(m, lod)
        return m
    }
    private static let eyes: [(Float, Float)] = [(0.620, 0.5180), (0.735, 0.5420), (0.850, 0.5750)]
    private static func blade(_ lod: Int) -> [P] {
        let k = [24, 9, 4][min(lod, 2)]
        return Craft.curve(
            [V3(0.514, 0.4860, 0), V3(0.620, 0.4935, 0), V3(0.800, 0.5315, 0), V3(0.975, 0.5980, 0), V3(1.100, 0.6700, 0)], k
        ).map { onHead($0.x, $0.y) }
    }
    private static func wink() -> [P] {
        (0...8).map {
            let a = mix(0.900, 1.040, Float($0) / 8)
            return onHead(a, 0.6080 + 0.36 * (a - 0.9))
        }
    }
    private static func tailLine(_ lod: Int) -> [P] {
        let k = [26, 10, 4][min(lod, 2)]
        return Craft.curve([V3(0.318, 0.7420, 0), V3(0.600, 0.7465, 0), V3(0.840, 0.7560, 0), V3(1.010, 0.7660, 0)], k).map {
            onTail($0.x, $0.y)
        }
    }
    private static func stop() -> [P] {
        (0...8).map {
            let t = Float($0) / 8
            return onTail(mix(0.420, 0.800, t), mix(0.7200, 0.7280, t * t))
        }
    }
    private static func plates(_ m: Mesh, _ lod: Int) {
        CarParts.plate(m, V3(0, 0.345, max(hull.front(0, 0.30).p.z, hull.front(0, 0.40).p.z) + 0.010), back: false, lod)
        CarParts.plate(
            m, V3(0, plateY, min(hull.back(0, plateY - 0.055).p.z, hull.back(0, plateY + 0.055).p.z) + (lod == 0 ? 0.009 : -0.007)),
            back: true, lod)
    }
    private static func mirrors(_ m: Mesh, _ lod: Int) {
        CarParts.mirror(m, at: V3(0.945, 0.955, 0.360), foot: hull.side(0.420, 0.872).p, size: V3(0.100, 0.056, 0.074), lod)
    }
    static let wipers = [
        CarParts.Wipe(a: V2(-0.560, 0.893), b: V2(0.030, 0.884), c: V2(0.045, 0.856), sweep: 1.46),
        CarParts.Wipe(a: V2(0.040, 0.905), b: V2(0.520, 0.888), c: V2(0.535, 0.854), sweep: 1.34)
    ]
    private static func trim(_ m: Mesh, _ lod: Int) {
        let h = hull, fine = lod == 0
        plates(m, lod)
        for q in handles { CarParts.handle(m, h, q.0, q.1, lod, lock: true) }
        mirrors(m, lod)
        if lod < 2 {
            CarParts.swept(m, { h.front($0, $1) }, wipers)
            Assembly.emblem(m, h.front(0, 0.500), 0.026, lod)
        }
        if fine { Assembly.sensor(m, h.back(0.610, 0.470)) }
        if fine {
            for k in 0..<6 {
                let z0: Float = 0.886 - Float(k) * 0.006
                m.bar(
                    (0...16).map { i in
                        let x = mix(-0.56, 0.56, Float(i) / 16), q = h.top(abs(x), z0 - 0.255 * x * x)
                        return q.p * V3(0, 1, 1) + V3(x, 0.0015, 0)
                    }, .trim, CarParts.black, e: 3, seg: 5, side: V3(0, 0, 1)
                ) { _ in V2(0.0012, 0.0022) }
            }
            Assembly.flap(m, h, z: -1.300, y: 0.800, V2(0.062, 0.050), s: -1)
        }
        if lod < 2 {
            for s in [Float(1), -1] { for d in [Float(0), 0.098] { Assembly.exhaust(m, V3(s * (0.430 + d), 0.236, -1.965), 0.040) } }
        }
    }

    static func lights(_ part: Int, _ lod: Int) -> Mesh {
        let m = Mesh(), w = V3(1, 0.96, 0.90), red = V3(1, 0.020, 0.010), amber = V3(1, 0.36, 0.02)
        switch part {
        case 0:
            if lod == 0 { Cabin.screen(m, belt: 0.852, dash: 0.425) }
            CarParts.guide(m, blade(1), sink: 0.0115, V2(0.0054, 0.0062), .head, w, 1)
            for (a, y) in eyes {
                for s in [Float(1), -1] {
                    let q = onHead(a, y), p = CarParts.X(q.p - q.n * 0.017, s)
                    m.pill(p, V3(0.0110, 0.0095, 0.006), .head, w * 1.5, n: 2.2, seg: 10)
                }
            }
            CarParts.guide(m, tailLine(1), sink: 0.0095, V2(0.0056, 0.0053), .tail, red, 1)
            m.tint = 1
            let k: Float = lod == 0 ? 0.6 : 1.7
            for s in [Float(1), -1] {
                let q = onHead(0.72, 0.540).p, t = onTail(0.70, 0.745).p
                Assembly.glow(m, CarParts.X(q, s) + V3(0, 0, 0.10), V3(0, 0, 1), V2(0.26, 0.20) * k, V3(1, 0.90, 0.72))
                Assembly.glow(m, CarParts.X(t, s) - V3(0, 0, 0.08), V3(0, 0, -1), V2(0.20, 0.13) * k, V3(0.55, 0.012, 0.006))
            }
            m.tint = 0
        case 1:
            m.tint = 1
            for s in [Float(1), -1] {
                Assembly.glow(m, CarParts.X(onTail(0.70, 0.745).p, s) - V3(0, 0, 0.09), V3(0, 0, -1), V2(0.2, 0.1), V3(1.6, 0.034, 0.016))
            }
            m.tint = 0
            CarParts.guide(m, tailLine(1), sink: 0.0085, V2(0.0060, 0.0056), .signal, red, 1)
            CarParts.guide(m, stop(), sink: 0.0110, V2(0.0070, 0.0050), .signal, red, 1, round: 6)
            m.bar(
                (0...8).map { i in
                    let x = mix(-0.16, 0.16, Float(i) / 8), q = hull.top(abs(x), -0.868)
                    return q.p * V3(0, 1, 1) + V3(x, -0.004, 0)
                }, .signal, red, e: 4, seg: 6, side: V3(0, 0, 1)
            ) { _ in V2(0.0080, 0.006) }
        default:
            let s: Float = part == 2 ? 1 : -1
            CarParts.guide(m, stop(), sink: 0.0120, V2(0.0070, 0.005), .signal, amber, 1, sides: [s], round: 6)
            CarParts.guide(m, wink(), sink: 0.0120, V2(0.0062, 0.0050), .signal, amber, 1, sides: [s])
            m.pill(CarParts.X(V3(1.008, 0.958, 0.392), s), V3(0.024, 0.0055, 0.014), .signal, amber, n: 2.5, seg: 8)
        }
        return m
    }
}

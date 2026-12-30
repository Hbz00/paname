import Foundation
import simd

/// The everyday hatchback: its surface, its outlines and its lamps.
enum HatchCar {
    typealias P = CarForm.P
    typealias K = CarForm.K
    static let wr: Float = 0.30, wf: Float = 1.225, wb: Float = -1.175, arch: Float = 0.346,
        rim = CarParts.Rim(R: 0.30, hw: 0.1025, rim: 0.2125, design: 0)
    // ---- the surface
    private static let nose = Curve([
        (0.12, 1.735), (0.20, 1.800), (0.30, 1.838), (0.42, 1.850), (0.54, 1.846), (0.63, 1.822), (0.70, 1.780), (0.78, 1.700),
        (0.90, 1.480)
    ])
    private static let back = Curve([
        (0.12, -1.720), (0.22, -1.785), (0.34, -1.836), (0.48, -1.850), (0.60, -1.848), (0.655, -1.832), (0.700, -1.782), (0.80, -1.772),
        (0.92, -1.752), (1.02, -1.720)
    ])
    private static let deck = Curve([
        (-1.85, 0.985), (-1.40, 0.985), (-0.60, 0.962), (0.20, 0.944), (0.80, 0.928), (1.05, 0.905), (1.30, 0.868), (1.52, 0.818),
        (1.70, 0.752), (1.85, 0.670)
    ])
    private static let roof = Curve([
        (-1.85, 1.372), (-1.45, 1.424), (-1.00, 1.460), (-0.50, 1.478), (-0.10, 1.468), (0.20, 1.426), (0.60, 1.300), (1.0, 1.10)
    ])
    static func crease(_ z: Float) -> Float { 0.803 - 0.024 * z }
    private static func side(_ y: Float, _ z: Float) -> Float {
        let q = z / 1.85, q2 = q * q
        var x: Float = 0.813 - 0.052 * q2 * q2
        x -= 0.34 * CarForm.plus(y - crease(z), 0.0042)
        x -= 0.075 * CarForm.plus(0.52 - y, 0.04)
        x -= 0.42 * CarForm.plus(0.265 - y, 0.012)
        // a hollow along the doors that gives way to the swell over each wheel, and a small step above the sill
        var free: Float = 1, swell: Float = 0
        for w in [wf, wb] {
            let r = len(V2(z - w, (y - wr) * 0.94))
            if r < 0.92 {
                free *= 1 - Assembly.ease(0.92, 0.46, r)
                swell += 0.022 * Assembly.ease(0.88, 0.36, r)
                swell += 0.0045 * Assembly.ease(0.3795, 0.3735, len(V2(z - w, y - wr)))
            }
        }
        let g = (y - 0.600) / 0.180, h = min(y, crease(z)) - 0.62
        x -= 0.0034 * exp(-g * g) * free * Assembly.ease(1.7, 0.9, abs(z))
        x += swell - 0.16 * h * h  // shallow and long: a deeper hollow is a magnifying mirror and turns the street into swirls
        let k = (y - 0.352 + 0.030 * z) / 0.028
        x += 0.0075 * exp(-k * k) * free
        return x
    }
    /// where the raised middle of the bonnet falls to its sides
    static func step(_ z: Float) -> Float { 0.505 - 0.10 * (z - 0.95) }
    private static func body(_ x: Float, _ y: Float, _ z: Float) -> Float {
        let u = x / 0.8, u2 = u * u, u6 = u2 * u2 * u2
        let a = (x - side(y, z)) * 0.96
        let f = (z - (nose(y) - 0.085 * u2 - 0.125 * u6)) * 0.92, r = ((back(y) + 0.070 * u2 + 0.110 * u6) - z) * 0.94
        let hood = Assembly.ease(0.75, 1.10, z), line = step(z)
        var t = deck(z) - (0.030 + 0.022 * hood) * u2
        t += 0.010 * hood * Assembly.ease(line + 0.045, line - 0.045, x) * Assembly.ease(1.80, 1.45, z)
        var d = CarForm.smax(a, f, 0.17)
        d = CarForm.smax(d, r, 0.15)
        d = CarForm.smax(d, (y - t) * 0.97, 0.070)
        return CarForm.smax(d, 0.165 - y, 0.05)
    }
    private static func cabin(_ x: Float, _ y: Float, _ z: Float) -> Float {
        let v = y - 0.93, zz = abs(z + 0.30) / 1.25, u = x / 0.6, u2 = u * u
        let xs: Float = 0.766 - 0.25 * v - 0.44 * v * max(v, 0) - 0.055 * zz * zz * zz.squareRoot()
        let a = (x - xs) * 0.94
        let ws: Float = 0.925 - 1.46 * (y - 0.90) + 0.32 * (y - 0.90) * (1.42 - y) - 0.095 * u2 - 0.030 * u2 * u2, f = (z - ws) * 0.565
        let rg: Float = -1.752 + 0.50 * (y - 0.96) - 0.25 * (y - 0.96) * (1.42 - y) + 0.070 * u2 + 0.045 * u2 * u2 * u2, r = (rg - z) * 0.89
        let t = (y - (roof(z) - 0.042 * u2 * 0.84)) * 0.98
        var d = CarForm.smax(a, f, 0.075)
        d = CarForm.smax(d, r, 0.085)
        return CarForm.smax(CarForm.smax(d, t, 0.105), 0.86 - y, 0.04)
    }
    static let hull = Hull(y0: 0.62, zf: 0.98, zb: -1.12) { q in CarForm.smin(body(q.x, q.y, q.z), cabin(q.x, q.y, q.z), 0.016) }

    // ---- the spoiler: a piece of its own that carries the roof on over the rear window. It starts in the shut line of the tailgate, ends on the pillars and is closed all round
    private static let lipZ: Float = -1.4425, lipX: Float = 0.516
    /// height of the roof across the car, just behind the shut line
    private static let lipRoof = Curve(
        (0...26).map {
            let x = Float($0) * 0.0208
            return (x, hull.top(x, lipZ).p.y)
        })
    private static func lipEnd(_ x: Float) -> Float { -1.665 + 0.1983 * x * x }
    private static func lipTop(_ x: Float, _ z: Float) -> Float { lipRoof(min(x, 0.5408)) + roof(z) - roof(lipZ) }
    /// up: how far it lies above the roof skin it covers
    private static func lip(_ q: V3, _ up: Float) -> Float {
        let x = abs(q.x), zb = lipEnd(x), t = lipTop(x, q.z) + up, thick: Float = 0.026 + 0.30 * max(q.z - zb, 0)
        var d = CarForm.smax((q.y - t) * 0.98, (zb - q.z) * 0.97, 0.013)
        d = CarForm.smax(d, (t - thick - q.y) * 0.95, 0.008)
        d = CarForm.smax(d, x + 0.22 * (q.y - 1.38) - lipX, 0.020)
        return max(d, q.z - lipZ)
    }
    /// a point of its rear face, for the third brake light
    private static func lipFace(_ x: Float, _ up: Float) -> P {
        let y = lipTop(abs(x), lipEnd(abs(x))) + up - 0.0135
        var a: Float = -1.60, b: Float = -1.72
        for _ in 0..<18 {
            let m = (a + b) / 2
            if lip(V3(x, y, m), up) < 0 { a = m } else { b = m }
        }
        return P(p: V3(x, y, a), n: V3(0, 0, -1))
    }
    static func spoiler(_ m: Mesh, _ lod: Int) {
        let q = min(lod, 3), up: Float = [0.0012, 0.0022, 0.0045, 0.006][q],
            (nx, na, nr) = [(12, 14, 60), (6, 7, 26), (3, 4, 13), (2, 3, 10)][q], xe: Float = 0.400
        let f: (V3) -> Float = { lip($0, up) }
        func normal(_ p: V3) -> V3 {
            let e: Float = 0.001
            return simd_normalize(
                V3(
                    f(p + V3(e, 0, 0)) - f(p - V3(e, 0, 0)), f(p + V3(0, e, 0)) - f(p - V3(0, e, 0)),
                    f(p + V3(0, 0, e)) - f(p - V3(0, 0, e))))
        }
        var st = (0...nx).map { (xe * Float($0) / Float(nx), Float(0)) }
        for i in 1...na { st.append((xe, Float(i) / Float(na) * .pi / 2)) }
        let net = st.map { (x, a) -> [P] in
            let o = V3(x, lipTop(x, -1.50) + up - 0.030, -1.500), fan = nr * 6
            let ring = (0...fan).map { k -> P in
                let t = -0.9 + Float(k) / Float(fan) * 2 * .pi, r = V3(0, sin(t), cos(t)) * cos(a) + V3(sin(a), 0, 0)
                var lo: Float = 0, hi: Float = 0.32
                for _ in 0..<20 {
                    let c = (lo + hi) / 2
                    if f(o + r * c) < 0 { lo = c } else { hi = c }
                }
                var p = o + r * lo
                if x == 0 { p.x = 0 }
                return P(p: p, n: normal(p))
            }
            var w: [Float] = [0]
            for k in 1...fan {
                w.append(
                    w[k - 1] + simd_distance(ring[k].p, ring[k - 1].p) + 0.022 * acos(clampf(simd_dot(ring[k].n, ring[k - 1].n), -1, 1)))
            }
            var k = 1
            return (0...nr).map { j in
                let t = w[fan] * Float(j) / Float(nr)
                while k < fan && w[k] < t { k += 1 }
                let u = clampf((t - w[k - 1]) / max(w[k] - w[k - 1], 1e-7), 0, 1)
                return P(p: mix3(ring[k - 1].p, ring[k].p, u), n: simd_normalize(mix3(ring[k - 1].n, ring[k].n, u)))
            }
        }
        let h = hull
        m.tint = 1
        m.lay(Hull.stitch(net, wrap: false).filter { t in max(h.at(t.a.p), h.at(t.b.p), h.at(t.c.p)) > -0.006 }, .paint, CarParts.one)
        m.tint = 0
    }

    // ---- outlines: side view (z, y), front and back (x, y), bonnet from above (x, z), lamps (distance round the corner, y). A third number rounds a corner; 0 sweeps through
    static let dlo = Line(
        CarForm.loop([
            V3(0.632, 0.969, 0.030), V3(0.360, 1.166, 0), V3(0.105, 1.334, 0), V3(-0.020, 1.366, 0), V3(-0.30, 1.374, 0),
            V3(-0.70, 1.364, 0), V3(-1.02, 1.322, 0), V3(-1.190, 1.236, 0.050), V3(-1.226, 1.092, 0.040), V3(-0.95, 1.018, 0),
            V3(-0.30, 0.990, 0)
        ]))
    static let doorF = Line(
        CarForm.loop([
            V3(0.752, 0.300, 0.055), V3(0.803, 0.60, 0), V3(0.784, 0.880, 0), V3(0.700, 0.968, 0.060), V3(0.420, 1.168, 0),
            V3(0.128, 1.366, 0), V3(-0.030, 1.403, 0), V3(-0.186, 1.407, 0.012), V3(-0.160, 0.95, 0), V3(-0.150, 0.300, 0.014)
        ]))
    static let doorR = Line(
        CarForm.loop([
            V3(-0.150, 0.300, 0.014), V3(-0.160, 0.95, 0), V3(-0.186, 1.407, 0.012), V3(-0.500, 1.406, 0), V3(-0.900, 1.380, 0),
            V3(-1.092, 1.292, 0.075), V3(-1.100, 1.04, 0), V3(-1.010, 0.860, 0), V3(-0.822, 0.655, 0), V3(-0.752, 0.44, 0),
            V3(-0.722, 0.300, 0.055)
        ]))
    static let bonnet = Line(
        CarForm.loop([
            V3(-1, 0.927, 0.02), V3(0, 0.927, 0), V3(0.30, 0.8955, 0), V3(0.56, 0.818, 0), V3(0.668, 0.796, 0.045), V3(0.706, 1.08, 0),
            V3(0.694, 1.34, 0), V3(0.628, 1.540, 0), V3(0.460, 1.660, 0), V3(0.22, 1.698, 0), V3(-0.22, 1.698, 0.02), V3(-1, 1.698, 0.02)
        ]))
    static let gate = Line(
        CarForm.loop([
            V3(-1, 0.668, 0.02), V3(0.560, 0.668, 0.060), V3(0.628, 0.780, 0), V3(0.640, 0.900, 0), V3(0.612, 1.060, 0),
            V3(0.548, 1.290, 0), V3(0.530, 1.40, 0), V3(0.530, 1.9, 0.02), V3(-1, 1.9, 0.02)
        ]))
    static let headO = Line(
        CarForm.loop(
            [
                V3(0.470, 0.662, 0.014), V3(0.640, 0.653, 0), V3(0.850, 0.688, 0), V3(1.030, 0.746, 0), V3(1.140, 0.814, 0.013),
                V3(0.990, 0.811, 0), V3(0.790, 0.779, 0), V3(0.600, 0.733, 0), V3(0.464, 0.694, 0.013)
            ], 0.008))
    static let tailO = Line(
        CarForm.loop(
            [
                V3(0.402, 0.872, 0), V3(0.440, 0.944, 0.020), V3(0.640, 0.974, 0), V3(0.880, 0.994, 0), V3(1.052, 0.997, 0.020),
                V3(1.010, 0.918, 0), V3(0.885, 0.842, 0), V3(0.700, 0.808, 0), V3(0.500, 0.820, 0)
            ], 0.008))
    static let grilleO = Line(
        CarForm.loop(
            [
                V3(-1, 0.648, 0.01), V3(0.415, 0.651, 0), V3(0.450, 0.670, 0.010), V3(0.446, 0.692, 0.010), V3(0.405, 0.704, 0),
                V3(-1, 0.706, 0.01)
            ], 0.008))
    static let intakeO = Line(
        CarForm.loop(
            [
                V3(-1, 0.292, 0.01), V3(0.430, 0.292, 0.030), V3(0.512, 0.336, 0.022), V3(0.468, 0.468, 0.034), V3(0.380, 0.500, 0),
                V3(-1, 0.504, 0.01)
            ], 0.008))
    static let ventO = Line(
        CarForm.loop(
            [V3(0.590, 0.300, 0.016), V3(0.644, 0.318, 0.016), V3(0.672, 0.470, 0), V3(0.654, 0.512, 0.014), V3(0.612, 0.476, 0.014)], 0.006
        ))
    static let diffO = Line(
        CarForm.loop([V3(-1, 0.05, 0.01), V3(0.600, 0.05, 0.01), V3(0.612, 0.262, 0.04), V3(0.500, 0.336, 0.05), V3(-1, 0.346, 0.01)]))
    static func round(_ q: V3) -> V2 { q.z > 0 ? V2(0.9 * atan2(q.x, q.z - 0.95), q.y) : V2(0.85 * atan2(q.x, -q.z - 1.0), q.y) }
    static func onHead(_ a: Float, _ y: Float) -> P {
        let h = a / 0.9
        return hull.point(hull.hit(V3(0, y, 0.95), V3(sin(h), 0, cos(h))))
    }
    static func onTail(_ a: Float, _ y: Float) -> P {
        let h = a / 0.85
        return hull.point(hull.hit(V3(0, y, -1.0), V3(sin(h), 0, -cos(h))))
    }
    static func gScreen(_ q: V3) -> Float {
        let h = q.x / 0.5
        return CarForm.smax(CarForm.smax(q.x - (0.676 - 0.330 * (q.y - 0.93)), q.y - (1.392 - 0.040 * h * h), 0.09), 0.950 - q.y, 0.05)
    }
    static func gBack(_ q: V3) -> Float {
        CarForm.smax(CarForm.smax(q.x - (0.598 - 0.290 * (q.y - 1.0)), q.y - 1.338, 0.08), 1.038 - q.y, 0.07)
    }
    /// negative where the printed border of a window covers the lining
    static func behind(_ q: V3) -> Float { (q.z > 0 ? gScreen(q) : q.z < -1 ? gBack(q) : 0.1) + 0.010 }
    static func pillar(_ q: V3) -> Float { abs(q.z + 0.170 + 0.045 * (q.y - 1.0)) - 0.046 }
    static func belt(_ z: Float) -> Float { 0.952 - 0.022 * z + 0.018 * z * z }
    static let handles: [(Float, Float)] = [(-0.040, 0.862), (-0.812, 0.886)], plateY: Float = 0.768
    private static func plateDip(_ q: V3) -> Float {
        q.z > -1.4 ? 0 : 0.017 * Assembly.ease(0.322, 0.302, q.x) * Assembly.ease(0.088, 0.071, abs(q.y - plateY - 0.004))
    }

    struct Cuts {
        var c: CarCut, arch: [CarForm.Cut] = [], side: [CarForm.Cut] = [], head: [CarForm.Cut] = [], tail: [CarForm.Cut] = [],
            mouth: [CarForm.Cut] = [], vent: [CarForm.Cut] = []
    }
    static func cut(_ lod: Int) -> Cuts {
        var o = Cuts(c: CarCut(hull, lod, [(34, 72, 30), (22, 42, 18), (9, 18, 7), (5, 12, 5)][lod], [66, 38, 18, 13][lod]))
        let p: Set<Int> = [K.paint]
        func rf(_ q: V3) -> V2 { round(q) }
        func xy(_ q: V3) -> V2 { V2(q.x, q.y) }
        func zy(_ q: V3) -> V2 { V2(q.z, q.y) }
        func xz(_ q: V3) -> V2 { V2(q.x, q.z) }
        func archD(_ q: V3) -> Float { min(len(V2(q.z - wf, q.y - wr)), len(V2(q.z - wb, q.y - wr))) - arch }
        func flank(_ q: V3) -> Bool { q.x > 0.42 && q.z < 0.9 && q.z > -1.2 }
        func front(_ q: V3) -> Bool { q.z > 1.35 && q.y < 0.75 }
        func bump(_ q: V3) -> Float { q.z > 0 ? q.z - 1.335 - 0.25 * (q.y - 0.7) : q.z + 1.395 }
        if lod < 3 {
            let f: Float = [1, 2.3, 5.5][lod], F: (V3) -> Bool = { $0.z > 1.0 }, B: (V3) -> Bool = { $0.z < -1.2 }
            o.c.refine(0.016 * f, 0.012, in: { $0.x > 0.45 && $0.y < 0.80 }, archD)
            o.c.refine(0.010 * f, 0.006, in: { F($0) && $0.x > 0.3 && $0.y > 0.55 && $0.y < 0.92 }) { headO(rf($0)) }
            o.c.refine(0.011 * f, 0.006, in: { B($0) && $0.x > 0.3 && $0.y > 0.72 && $0.y < 1.10 }) { tailO(rf($0)) }
            if lod == 0 {
                o.c.refine(0.018) { $0.z < -1.2 && $0.x > 0.35 && $0.y > 0.78 && $0.y < 1.02 && tailO(rf($0)) < 0 }
                o.c.refine(0.018) { $0.z > 1.1 && $0.x > 0.35 && $0.y > 0.6 && $0.y < 0.85 && headO(rf($0)) < 0 }
            }
            o.c.refine(0.011 * f, 0.005, in: { $0.z > 1.35 && $0.y > 0.2 && $0.y < 0.80 }) { q in
                min(abs(grilleO(xy(q))), min(abs(intakeO(xy(q))), lod < 2 ? abs(ventO(xy(q))) : 1))
            }
            o.c.refine(0.020 * f, 0.010, in: { $0.x > 0.4 && $0.y > 0.88 && $0.y < 1.44 && $0.z < 0.74 && $0.z > -1.35 }) { dlo(zy($0)) }
            if lod < 2 {
                let k = 0.016 * f, w: Float = lod == 0 ? 0.007 : 0.004
                o.c.refine(k, 0.012, in: { $0.z > 0 && $0.y > 0.92 }) { abs(gScreen($0) + 0.017) - 0.017 }
                o.c.refine(k, 0.012, in: { $0.z < -1.2 && $0.y > 1.0 }) { abs(gBack($0) + 0.015) - 0.015 }
                o.c.refine(k, w, in: { $0.z < -1.3 && $0.y > 1.30 }) { $0.z + 1.440 }
                o.c.refine(k, w, in: { $0.z > 0.75 && $0.y > 0.60 && $0.y < 1.0 }) { bonnet(xz($0)) }
                o.c.refine(k, w, in: { $0.z < -1.25 && $0.y > 0.55 && $0.y < 1.42 }) { gate(xy($0)) }
                o.c.refine(k, w, in: { $0.x > 0.42 && $0.z < 0.9 && $0.z > -1.2 }) { min(abs(doorF(zy($0))), abs(doorR(zy($0)))) }
                o.c.refine(k, w, in: { $0.x > 0.5 && abs($0.z) > 1.1 && $0.y > 0.5 && $0.y < 0.9 }, bump)
            }
            if lod == 0 {
                let hs = handles
                o.c.refine(0.0075, 0.020, in: { $0.x > 0.6 && $0.y > 0.75 && $0.y < 1.0 }) { q in
                    hs.map { abs(CarParts.atCup(q, $0.0, $0.1)) }.min()!
                }
                o.c.refine(0.012, 0.012, in: { $0.z < -1.5 && $0.y > 0.6 && $0.y < 0.95 }) { q in
                    max(abs(q.x) - 0.312, abs(q.y - plateY - 0.004) - 0.080)
                }
                o.c.refine(0.010, 0.006, in: { $0.z < -1.3 && $0.y > 0.36 && $0.y < 0.48 }) { q in
                    let r = rf(q)
                    return max(abs(r.x - 0.66) - 0.080, abs(r.y - 0.420) - 0.012)
                }
            }
            if lod == 0 {
                o.c.trace([-0.010, 0, 0.010], in: { $0.z < -1.5 && $0.y > 0.6 && $0.y < 0.95 }) { q in
                    max(abs(q.x) - 0.312, abs(q.y - plateY - 0.004) - 0.0795)
                }
            }
            if lod < 2 {
                o.c.refine(lod == 0 ? 0.014 : 0.032, 0.026, in: { $0.x > 0.55 && abs($0.z) < 1.55 && $0.y > 0.70 && $0.y < 0.92 }) {
                    $0.y - crease($0.z)
                }
                if lod == 0 { o.c.refine(0.020) { $0.x > 0.55 && abs($0.z) < 1.72 && $0.y > 0.40 && $0.y < 0.80 } }
                let bon: (V3) -> Bool = { $0.z > 0.78 && $0.z < 1.80 && $0.x > 0.3 && $0.y > 0.66 }
                o.c.refine(lod == 0 ? 0.018 : 0.036, 0.048, in: bon) { $0.x - step($0.z) }
                o.c.trace(lod == 0 ? [-0.044, -0.022, 0, 0.022, 0.044] : [-0.040, 0, 0.040], in: bon) { $0.x - step($0.z) }
                o.c.trace(
                    lod == 0 ? [0.0275, 0.0305, 0.0335] : [0.0265, 0.0345],
                    in: { $0.x > 0.45 && $0.y < 0.75 && abs(abs($0.z) - 1.2) < 0.45 }, archD)
                o.c.trace(lod == 0 ? [-0.010, -0.003, 0.003, 0.010] : [-0.012, 0, 0.012], in: { $0.x > 0.55 && abs($0.z) < 1.55 }) {
                    $0.y - crease($0.z)
                }
            }
        }
        // far off the face stays the same face
        if lod == 3 {
            o.c.refine(0.070, 0.012, in: { $0.z > 0.95 && $0.x > 0.3 && $0.y > 0.55 && $0.y < 0.92 }) { headO(rf($0)) }
            o.c.refine(0.070, 0.012, in: front) { q in min(abs(grilleO(xy(q))), min(abs(intakeO(xy(q))), abs(ventO(xy(q))))) }
            o.c.refine(0.095, 0.012, in: { $0.z > 0 && $0.y > 0.93 }, gScreen)
        }
        o.arch = o.c.open(p, K.drop, near: { $0.x > 0.45 && $0.y < 0.75 }, archD)
        o.c.open(p, K.plastic, near: { $0.y < 0.35 }) { $0.y - 0.232 }
        // glass: a rubber line, a black printed border, then the clear part
        func scr(_ q: V3) -> Bool { q.z > 0 && q.y > 0.93 }
        func bk(_ q: V3) -> Bool { q.z < -1.3 && q.y > 1.0 }
        if lod == 0 {
            o.c.open(p, K.gap, near: scr) { gScreen($0) - 0.0035 }
            o.c.open(p, K.gap, near: bk) { gBack($0) - 0.0035 }
        }
        o.c.open([K.paint, K.gap], K.frit, near: scr, gScreen)
        o.c.open([K.frit], K.screen, near: { $0.z > 0 }) { gScreen($0) + 0.030 + 0.010 * smooth(1.30, 1.02, $0.y) }
        o.c.open([K.paint, K.gap], K.frit, near: bk, gBack)
        o.c.open([K.frit], K.back, near: { $0.z < -1.0 }) { gBack($0) + 0.030 }
        func up(_ q: V3) -> Bool { q.x > 0.35 && q.y > 0.93 && q.y < 1.42 && q.z < 0.75 && q.z > -1.32 }
        func fd(_ q: V3) -> Float { dlo(zy(q)) }
        o.side = o.c.open(p, K.seal, near: up, fd)
        o.c.open([K.seal], K.glass, near: up) { fd($0) + (lod > 1 ? 0.018 : 0.0125) }
        o.c.open([K.glass], K.gloss, near: up, pillar)
        if lod < 3 {
            o.c.open([K.glass], K.gloss, near: up) { 0.488 - $0.z }
            o.c.open([K.glass], K.seal, near: up) { abs($0.z + 0.915) - 0.012 }
        }
        if lod == 0 {
            o.c.open([K.gloss], K.gap, near: up) { abs($0.z + 0.170 + 0.045 * ($0.y - 1.0)) - 0.0018 }
            o.c.press([K.seal]) { 0.0045 * smooth(0.0005, -0.0125, fd($0)) }
            o.c.press([K.glass, K.gloss, K.gap]) { up($0) && fd($0) < -0.01 ? 0.0045 : 0 }
        }
        // lamps and openings
        func fh(_ q: V3) -> Float { headO(rf(q)) }
        func ft(_ q: V3) -> Float { tailO(rf(q)) }
        func nh(_ q: V3) -> Bool { q.z > 0.95 && q.y > 0.58 && q.y < 0.90 }
        func nt(_ q: V3) -> Bool { q.z < -1.0 && q.y > 0.74 && q.y < 1.06 }
        if lod == 0 {
            o.c.open(p, K.gap, near: nh) { fh($0) - 0.0032 }
            o.c.open(p, K.gap, near: nt) { ft($0) - 0.0026 }
        }
        o.head = o.c.open([K.paint, K.gap], K.lamp, near: nh, fh)
        o.tail = o.c.open([K.paint, K.gap], K.tail, near: nt, ft)
        o.mouth += o.c.open(p, K.grille, near: front) { grilleO(xy($0)) }
        o.mouth += o.c.open(p, K.intake, near: front) { intakeO(xy($0)) }
        o.vent = o.c.open(p, K.vent, near: front) { ventO(xy($0)) }
        o.c.open(p, K.plastic, near: { $0.z < -1.45 && $0.y < 0.45 }) { diffO(xy($0)) }
        o.c.open(p, K.cowl, near: { $0.z > 0.60 && $0.z < 1.1 && $0.y > 0.86 && $0.y < 1.02 }) {
            max(CarForm.smax($0.z - 0.922 + 0.350 * $0.x * $0.x, $0.x - 0.640, 0.03), $0.y - 0.956)
        }
        for e: Float in [-0.012, 0, 0.012] where lod < 3 {
            o.c.open(p, nil, near: { $0.z < -1.4 && $0.y < 0.55 && $0.x > 0.42 }) { rf($0).y - 0.420 - e }
        }  // first its edges and its middle: a strip narrower than the triangles would be missed
        if lod < 3 {
            o.c.open(p, K.reflector, near: { $0.z < -1.4 && $0.y < 0.55 }) {
                let r = rf($0)
                return CarForm.smax(abs(r.x - 0.66) - 0.080, abs(r.y - 0.420) - 0.012, 0.008)
            }
            // shut lines
            o.c.gap(p, near: { $0.z > 0.77 && $0.y > 0.66 && $0.y < 0.97 }) { bonnet(xz($0)) }
            o.c.gap([K.paint, K.tail], near: { $0.z < -1.440 && $0.y > 0.60 && $0.x < 0.66 }) { gate(xy($0)) }
            if lod < 2 { o.c.gap(p, near: { $0.z < -1.2 && $0.y > 1.30 && $0.x < 0.531 }) { $0.z + 1.440 } }
            o.c.gap([K.paint, K.gloss], near: { flank($0) && $0.z > -0.24 }) { doorF(zy($0)) }
            o.c.gap([K.paint, K.gloss], near: { flank($0) && doorF(zy($0)) > 0.0046 }) { doorR(zy($0)) }
            if lod < 2 { o.c.gap(p, near: { $0.x > 0.55 && abs($0.z) > 1.15 && $0.y > 0.545 && $0.y < ($0.z > 0 ? 0.775 : 0.90) }, bump) }
        }
        if lod == 0 {
            let hs = handles
            o.c.press([K.paint]) { q in q.x < 0.6 ? 0 : hs.reduce(Float(0)) { $0 + CarParts.cup(q, $1.0, $1.1) } }
            o.c.press([K.paint, K.gap]) { plateDip($0) }
        }
        return o
    }

    static let inside = Cabin(
        belt: 0.948, roof: 1.442, floor: 0.265, dash: 0.46, screen: 0.90, seat: -0.215, rear: -0.985, half: 0.655, end: -1.58, shelf: 0.955,
        wall: 0.10)
    static func build(_ lod: Int, trace: Bool) -> Mesh {
        let m = Mesh(), o = cut(lod), c = o.c, plain = lod == 0 && !trace ? cut(1).c : c, far = lod == 3 || trace, fine = lod == 0,
            white = CarParts.clear, red = V3(0.24, 0.006, 0.006)
        m.grime = Assembly.spray([wf, wb], wr, arch, top: 1.15)
        spoiler(m, trace ? 3 : lod)
        Assembly.skins(m, c, trace: trace)
        Assembly.wells(m, o.arch, [wf, wb], wr, arch, inner: 0.42, lod)
        m.box(V3(0, 0.215, 0.02), V3(1.36, 0.09, 1.72), .flat, V3(0.010, 0.010, 0.010))
        m.box(V3(0, 0.22, 1.52), V3(1.1, 0.06, 0.40), .flat, V3(0.010, 0.010, 0.010))
        m.box(V3(0, 0.24, -1.50), V3(1.1, 0.08, 0.42), .flat, V3(0.010, 0.010, 0.010))
        if far {
            m.lay(c.of(K.tail), .lens, V3(0.13, 0.004, 0.004))
            m.lay(c.of(K.lamp), .lens, V3(0.045, 0.047, 0.050))
            m.lay(c.of(K.grille, K.intake, K.vent), .flat, V3(0.008, 0.008, 0.008))
            if trace {
                Assembly.shell(m, c, belt: belt, floor: 0.25, -1.55...1.60, half: 0.80)
                return m
            }
            CarParts.guide(m, guideLine(3), sink: 0, V2(0.0085, 0.005), .lens, white, 3)
            plates(m, 3)
            CarParts.mirror(m, at: V3(0.872, 1.045, 0.50), foot: .zero, 3)
            return m
        }
        // headlamp
        Assembly.lampBox(m, c.of(K.lamp), o.head, depth: 0.050, lod, box: V3(0.020, 0.021, 0.023), edge: V3(0.050, 0.051, 0.054)) { q in
            let f = headO(round(q))
            return 0.050 * smooth(0.000, -0.012, f) + 0.004 * sin(q.y * 520) * smooth(-0.012, -0.018, f)
        }
        CarParts.guide(m, guideLine(lod), sink: 0.017, V2(0.0052, 0.0060), .lens, white, lod)
        if lod < 2 {
            for (a, y, r) in [(Float(0.640), Float(0.6995), Float(0.0225)), (0.790, 0.7345, 0.0215)] {
                let q = onHead(a, y)
                CarParts.projector(m, q, simd_normalize(V3(q.n.x * 0.30, -0.02, 1)), r, sink: 0.030, lod)
            }
        }
        if fine {
            for k in 0..<9 {
                let a = 0.905 + Float(k) * 0.0165, y0 = 0.718 + (a - 0.905) * 0.40,
                    q = [onHead(a, y0 + 0.004), onHead(a, y0 + 0.036 - 0.02 * (a - 0.905))]
                CarParts.guide(m, q, sink: 0.036, V2(0.0060, 0.0050), .chrome, V3(0.42, 0.40, 0.36), 0)
            }
            CarParts.guide(
                m,
                (0...16).map {
                    let a = mix(0.50, 1.10, Float($0) / 16)
                    return onHead(a, 0.699 + 0.178 * (a - 0.5))
                }, sink: 0.041, V2(0.0020, 0.010), .chrome, V3(0.30, 0.30, 0.31), 0)
        }
        // tail lamp
        Assembly.lampBox(m, c.of(K.tail), o.tail, depth: 0.034, lod, box: red, edge: red * 0.7) { q in
            let f = tailO(round(q))
            return 0.034 * smooth(0.000, -0.010, f) + 0.0022 * sin(q.y * 640) * smooth(-0.010, -0.016, f)
        }
        for g in tailLines(lod) { CarParts.guide(m, g, sink: 0.014, V2(0.0062, 0.0055), .lens, V3(0.36, 0.010, 0.009), lod) }
        if lod < 2 {
            Assembly.ribs(m, { onTail($0, $1) }, { tailO(round($0)) }, u: 0.41...1.05, v: 0.80...1.0, 62, sink: 0.024, lod) { a, y in
                let d = abs(y - blockY(a))
                return a > 0.490 && a < 0.655 && d < 0.021
                    ? V3(0.33, 0.335, 0.34) : (a > 0.730 && a < 0.950 && d < 0.0155 ? V3(0.30, 0.090, 0.012) : V3(0.19, 0.004, 0.004))
            }
        } else {
            for (a0, a1, col) in tailBlocks {
                CarParts.guide(
                    m,
                    (0...8).map {
                        let a = mix(a0, a1, Float($0) / 8)
                        return onTail(a, blockY(a))
                    }, sink: 0.021, V2(0.0170, 0.004), .lens, col, lod, round: 6)
            }
        }
        // mouths
        m.lay(c.of(K.grille), .flat, CarParts.gloss, sink: 0.030)
        m.lay(c.of(K.intake), .flat, V3(0.005, 0.005, 0.005), sink: 0.070)
        m.lay(c.of(K.vent), .trim, V3(0.010, 0.010, 0.010), sink: 0.035)
        m.ao = 0.75
        m.wall(o.mouth, .trim, CarParts.black) { q in q.n * (q.p.y > 0.6 ? -0.030 : -0.070) }
        m.wall(o.vent, .trim, CarParts.black) { q in q.n * -0.035 }
        m.ao = 1
        let at = { (x: Float, y: Float) -> P in hull.front(x, y) }
        Assembly.bar(m, at, { _ in 0.677 }, 0.436, sink: 0.008, V2(0.0075, 0.0045), .lens, CarParts.gloss * 1.5, lod)
        Assembly.bar(m, at, { _ in 0.677 }, 0.420, sink: 0.0032, V2(0.0018, 0.0020), .chrome, V3(0.55, 0.55, 0.57), lod)
        for k in 0..<(lod == 2 ? 3 : 5) {
            let y = lod == 2 ? 0.345 + Float(k) * 0.055 : 0.327 + Float(k) * 0.0372
            Assembly.bar(
                m, at, { _ in y }, Assembly.reach(intakeO, y, 0.3, 0.55).1, sink: 0.022, V2(0.0062, 0.011), .trim,
                V3(0.0175, 0.0175, 0.018), lod)
        }
        if fine {
            for i in -6...6 {
                let x = Float(i) * 0.070
                m.bar(
                    (0...6).map { k in
                        let y = mix(0.300, 0.492, Float(k) / 6), q = hull.front(abs(x), y)
                        return V3(x, y, q.p.z - 0.034)
                    }, .trim, V3(0.012, 0.012, 0.0125), e: 3.4, seg: 6
                ) { _ in V2(0.0035, 0.009) }
            }
            for s in [Float(1), -1] {
                for k in 0..<3 {
                    let y = 0.355 + Float(k) * 0.042, r = Assembly.reach(ventO, y, 0.55, 0.72, gap: 0.004), a = hull.front(r.0, y),
                        b = hull.front(r.1, y)
                    m.bar([a, b].map { CarParts.X($0.p - $0.n * 0.020, s) }, .trim, CarParts.black, e: 3.4, seg: 8, side: V3(0, 1, 0)) {
                        _ in V2(0.004, 0.009)
                    }
                }
            }
        }
        m.bar(
            (0...30).map { i in
                let x = mix(-0.60, 0.60, Float(i) / 30), q = hull.front(abs(x), 0.226)
                return q.p * V3(0, 1, 1) + V3(x, 0, 0.004 - 0.026 * smooth(0.40, 0.60, abs(x)))
            }, .trim, CarParts.black, e: 3.4, seg: lod == 0 ? 12 : 5, side: V3(0, 1, 0)
        ) { _ in V2(0.0065, 0.018) }
        if fine {
            for x in [Float(0.250), 0.600] { Assembly.sensor(m, hull.back(x, 0.470)) }
            Assembly.sensor(m, hull.front(0.655, 0.585))
            Assembly.towing(m, hull.back(0.470, 0.395))
            Assembly.towing(m, hull.front(0.500, 0.560))
        }
        if lod < 2 {
            Assembly.emblem(m, hull.front(0, 0.745), 0.030, lod)
            Assembly.emblem(m, hull.back(0, 0.925), 0.028, lod)
        }
        // inside
        Assembly.lining(m, plain, belt: belt, doors: -1.56...0.84, roof: 1.46, floor: 0.27, rearCut: -1.70, away: behind, rim: c)
        inside.build(m, hull, lod)
        trim(m, lod)
        return m
    }
    private static func guideLine(_ lod: Int) -> [P] {
        let k = CarForm.loop(
            [
                V3(0.4835, 0.702, 0.0), V3(0.482, 0.683, 0), V3(0.494, 0.6735, 0), V3(0.56, 0.667, 0), V3(0.64, 0.6655, 0),
                V3(0.745, 0.680, 0), V3(0.86, 0.7045, 0), V3(0.960, 0.735, 0), V3(1.030, 0.762, 0), V3(1.095, 0.799, 0)
            ], [0.005, 0.012, 0.06][min(lod, 2)])
        let n = k.firstIndex { $0.x > 1.09 } ?? k.count - 1
        return CarParts.inside(Array(k[0...n]), headO, 0.0125).map { onHead($0.x, $0.y) }
    }
    private static func tailLines(_ lod: Int) -> [[P]] {
        let k = [48, 20, 6][min(lod, 2)]
        func line(_ q: [V3], _ n: Int) -> [P] { Craft.curve(q, n).map { onTail($0.x, $0.y) } }
        let
            top = line(
                [
                    V3(0.425, 0.889, 0), V3(0.452, 0.926, 0), V3(0.545, 0.945, 0), V3(0.70, 0.963, 0), V3(0.88, 0.976, 0),
                    V3(1.005, 0.979, 0)
                ], k),
            low = line([V3(0.500, 0.838, 0), V3(0.62, 0.826, 0), V3(0.76, 0.836, 0), V3(0.88, 0.862, 0), V3(0.968, 0.908, 0)], k)
        return [top, low]
    }
    private static let tailBlocks: [(Float, Float, V3)] = [(0.500, 0.650, V3(0.40, 0.40, 0.40)), (0.735, 0.945, V3(0.34, 0.13, 0.03))]
    private static func blockY(_ a: Float) -> Float { 0.868 + 0.115 * max(a - 0.5, 0) * max(a - 0.5, 0) * 1.6 }
    private static func plates(_ m: Mesh, _ lod: Int) {
        CarParts.plate(m, V3(0, 0.576, max(hull.front(0, 0.515).p.z, hull.front(0, 0.58).p.z) + 0.011), back: false, lod)
        CarParts.plate(
            m, V3(0, plateY, min(hull.back(0, plateY - 0.055).p.z, hull.back(0, plateY + 0.055).p.z) + (lod == 0 ? 0.008 : -0.015)),
            back: true, tilt: 0.10, lod)
    }

    static let wipers = [
        CarParts.Wipe(a: V2(-0.585, 0.990), b: V2(0.030, 0.982), c: V2(0.045, 0.952), sweep: 1.48),
        CarParts.Wipe(a: V2(0.030, 1.004), b: V2(0.520, 0.985), c: V2(0.535, 0.950), sweep: 1.36)
    ]
    /// handles, mirrors, rear wiper, aerial, exhaust
    private static func trim(_ m: Mesh, _ lod: Int) {
        let h = hull, fine = lod == 0
        plates(m, lod)
        for (i, q) in handles.enumerated() { CarParts.handle(m, h, q.0, q.1, lod, lock: i == 0) }
        CarParts.mirror(m, at: V3(0.872, 1.040, 0.500), foot: h.side(0.560, 0.968).p, lod)
        if lod < 2 {
            for s in [Float(1), -1] {
                let n = fine ? 40 : 14
                m.bar(
                    (0...n).map { i in
                        let z = mix(0.600, -1.150, Float(i) / Float(n)),
                            y = z > -0.3 ? mix(0.9905, 0.9715, (z + 0.3) / 0.93) : mix(0.9905, 1.074, pow((-0.3 - z) / 0.90, 1.6))
                        let q = h.side(z, y - 0.004)
                        return CarParts.X(q.p + q.n * 0.0015, s)
                    }, .lens, CarParts.gloss, e: 3, seg: fine ? 8 : 4, side: V3(0, 1, 0)
                ) { _ in V2(0.0068, 0.0030) }
            }
        }
        if lod < 2 {
            CarParts.swept(m, { h.front($0, $1) }, wipers)
            let rq = h.back(0, 1.062)
            m.bar(
                [rq.p + rq.n * 0.014, h.back(0.12, 1.080).p + rq.n * 0.018, h.back(0.27, 1.104).p + rq.n * 0.013], .trim, CarParts.black,
                e: 3, seg: 8, side: V3(0, 1, 0)
            ) { t in V2(0.0095 - 0.004 * t, 0.0055) }
            m.bar(
                (0...8).map {
                    let q = h.back(mix(0.06, 0.36, Float($0) / 8), mix(1.070, 1.117, Float($0) / 8))
                    return q.p + q.n * 0.005
                }, .trim, CarParts.black * 0.8, e: 3, seg: 6, side: V3(0, 1, 0)
            ) { _ in V2(0.0045, 0.0050) }
            m.pill(rq.p + rq.n * 0.008, V3(0.024, 0.024, 0.015), .trim, CarParts.black, n: 2.4, seg: fine ? 18 : 10)
        }
        if fine {
            for k in 0..<6 {
                let y = 0.9115 + Float(k) * 0.0055
                m.bar(
                    (0...14).map { i in
                        let x = mix(-0.62, 0.62, Float(i) / 14), q = h.top(abs(x), 0.907 - Float(k) * 0.005 - 0.350 * x * x)
                        return V3(x, q.p.y + 0.0015 + 0 * y, q.p.z)
                    }, .trim, CarParts.black, e: 3, seg: 5, side: V3(0, 0, 1)
                ) { _ in V2(0.0012, 0.0022) }
            }
            for x in [Float(-0.28), 0.28] {
                let q = h.top(abs(x), 1.00)
                m.pill(V3(x, q.p.y + 0.004, 1.00), V3(0.017, 0.007, 0.011), .trim, CarParts.black, n: 3, seg: 12)
            }
            // lid pull and number plate lamps above the plate
            m.bar(
                (0...12).map { i in
                    let x = mix(-0.20, 0.20, Float(i) / 12), q = h.back(abs(x), 0.8385)
                    return V3(x, 0.8385, q.p.z - 0.004)
                }, .lens, CarParts.gloss * 1.4, e: 3.4, seg: 12, side: V3(0, 1, 0)
            ) { _ in V2(0.0110, 0.0120) }
            Assembly.flap(m, h, z: -1.255, y: 0.800, V2(0.078, 0.070), s: -1)
        }
        if lod < 2 {
            m.bar(
                (0...12).map { i in lipFace(mix(-0.18, 0.18, Float(i) / 12), fine ? 0.0012 : 0.0022).p + V3(0, 0, 0.0052) }, .lens,
                V3(0.20, 0.006, 0.005), e: 4, seg: fine ? 10 : 6, side: V3(0, 1, 0)
            ) { _ in V2(0.0058, 0.0065) }
            Assembly.fin(m, h, -1.22, 0.62)
            Assembly.exhaust(m, V3(-0.44, 0.222, -1.725), 0.029)
        }
    }

    /// what shines: head and tail lamps, and separately the brake lights and indicators. 0 drive, 1 brake, 2 left, 3 right
    static func lights(_ part: Int, _ lod: Int) -> Mesh {
        let m = Mesh(), w = V3(1, 0.96, 0.90), red = V3(1, 0.020, 0.010), amber = V3(1, 0.36, 0.02)
        switch part {
        case 0:
            if lod == 0 { Cabin.screen(m, belt: 0.948, dash: 0.46) }
            CarParts.guide(m, guideLine(min(lod, 1)), sink: 0.0145, V2(0.0056, 0.0062), .head, w, min(lod, 1))
            for (a, y) in [(Float(0.640), Float(0.6995)), (0.790, 0.7345)] {
                for s in [Float(1), -1] {
                    let q = onHead(a, y), p = CarParts.X(q.p - q.n * 0.018, s)
                    m.pill(p, V3(0.016, 0.0125, 0.006), .head, w * 1.5, n: 2.2, seg: 10)
                }
            }
            CarParts.guide(m, tailLines(min(lod, 1))[0], sink: 0.0115, V2(0.0066, 0.0058), .tail, red, min(lod, 1))
            CarParts.guide(m, [onBack(0.12, 0.8245), onBack(0.09, 0.8245)], sink: -0.006, V2(0.004, 0.004), .head, w * 0.10, 1)
            m.tint = 1
            let k: Float = lod == 0 ? 0.6 : 1.7
            for s in [Float(1), -1] {
                let q = onHead(0.700, 0.715).p, t = onTail(0.72, 0.955).p
                Assembly.glow(m, CarParts.X(q, s) + V3(0, 0, 0.10), V3(0, 0, 1), V2(0.26, 0.20) * k, V3(1, 0.90, 0.72))
                Assembly.glow(m, CarParts.X(t, s) - V3(0, 0, 0.08), V3(0, 0, -1), V2(0.20, 0.13) * k, V3(0.55, 0.012, 0.006))
            }
            m.tint = 0
        case 1:
            m.tint = 1
            for s in [Float(1), -1] {
                Assembly.glow(m, CarParts.X(onTail(0.72, 0.930).p, s) - V3(0, 0, 0.09), V3(0, 0, -1), V2(0.2, 0.1), V3(1.6, 0.034, 0.016))
            }
            m.tint = 0
            for g in tailLines(1) { CarParts.guide(m, g, sink: 0.0105, V2(0.0070, 0.0060), .signal, red, 1) }
            m.bar(
                (0...12).map { i in lipFace(mix(-0.17, 0.17, Float(i) / 12), 0.0012).p + V3(0, 0, 0.0040) }, .signal, red, e: 4, seg: 6,
                side: V3(0, 1, 0)
            ) { _ in V2(0.0044, 0.0065) }
        default:
            let s: Float = part == 2 ? 1 : -1
            CarParts.guide(
                m,
                (0...8).map {
                    let a = mix(tailBlocks[1].0, tailBlocks[1].1, Float($0) / 8)
                    return onTail(a, blockY(a))
                }, sink: 0.014, V2(0.0090, 0.005), .signal, amber, 1, sides: [s], round: 6)
            CarParts.guide(m, guideLine(min(lod, 1)), sink: 0.0140, V2(0.0060, 0.0064), .signal, amber, min(lod, 1), sides: [s])
            m.pill(CarParts.X(V3(0.939, 1.043, 0.530), s), V3(0.026, 0.006, 0.016), .signal, amber, n: 2.5, seg: 8)
        }
        return m
    }
    private static func onBack(_ x: Float, _ y: Float) -> P { hull.back(x, y) }
}

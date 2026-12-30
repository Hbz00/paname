import Foundation
import simd

/// The patrol car: the long saloon in white, with bands and lettering cut from vinyl, a light bar, aerials and blue flashers in the grille.
enum PoliceCar {
    typealias P = CarForm.P
    typealias K = CarForm.K
    /// the saloon is a little longer than a patrol car's place in traffic, so it is drawn a touch shorter
    // against the white of the paint, so that a wreck burns black all over
    static let squash: Float = 0.975, blue = V3(0.0085, 0.026, 0.165) / 0.64, red = V3(0.40, 0.011, 0.013) / 0.64
    private static let hull = SaloonCar.hull, barZ: Float = -0.150, roofY = hull.top(0, barZ).p.y
    private static var short: simd_float4x4 {
        var t = matrix_identity_float4x4
        t.columns.2.z = squash
        return t
    }
    static let wheels = (SaloonCar.wf * squash, SaloonCar.wb * squash)

    static func build(_ lod: Int, trace: Bool) -> Mesh {
        let b = SaloonCar.build(lod, trace: trace, taxi: false), m = Mesh()
        // the saloon's brown leather becomes plain dark cloth
        for i in b.v.indices {
            let q = b.v[i]
            if q.b > 0.05 && q.r > q.b * 1.25 && q.r < q.b * 2.3 && q.r < 0.24 && abs(q.pz) < 1.8 {
                let g = (q.r + q.g + q.b) * 0.075
                b.v[i].r = g
                b.v[i].g = g
                b.v[i].b = g * 1.12
            }
        }
        livery(b, lod)
        bar(b, lod)
        if !trace { extras(b, lod) }
        m.append(b, short)
        return m
    }

    // ---- vinyl
    private static func lean(_ q: V3) -> Float { q.z + 0.55 * (q.y - 0.60) }
    private static func livery(_ m: Mesh, _ lod: Int) {
        let lift: Float = [0.0006, 0.0010, 0.0030, 0.0070][lod]
        var t = SaloonCar.cut(lod).c.of(K.paint).filter { $0.a.p.y < 1.0 }
        func side(_ q: V3) -> Bool { q.x > 0.50 && q.z < 1.25 && q.z > -1.72 && q.y > 0.22 }
        func tail(_ q: V3) -> Bool { q.z < -1.70 && q.y > 0.40 && q.y < 0.70 }
        // cut by one edge after another, so that even a band narrower than the triangles of the body stays whole
        func lay(_ k: Int, _ near: (V3) -> Bool, _ e: [(V3) -> Float]) {
            CarForm.split(&t, [0], 60, near: near, e[0])
            for g in e.dropFirst() { CarForm.split(&t, [60], 0) { -g($0) } }
            for i in t.indices where t[i].k == 60 { t[i].k = k }
        }
        // a band along the doors runs into broad slashes that lean with the rear pillar; everything stays under the crease
        func slash(_ c: Float, _ w: Float) -> [(V3) -> Float] {
            [{ lean($0) - c - w }, { c - w - lean($0) }, { $0.y - SaloonCar.crease($0.z) + 0.016 }]
        }
        func low(_ q: V3) -> Float { q.y + 0.014 * q.z }
        let ends: [(V3) -> Float] = [{ lean($0) - 0.985 }, { -0.70 - lean($0) }]
        lay(1, side, slash(-0.790, 0.170))
        lay(2, side, slash(-1.028, 0.034))
        lay(1, side, slash(-1.100, 0.014))
        lay(1, side, [{ low($0) - 0.514 }, { 0.422 - low($0) }] + ends)
        if lod < 3 { lay(2, side, [{ low($0) - 0.410 }, { 0.388 - low($0) }] + ends) }
        lay(1, tail, [{ $0.y - 0.622 }, { 0.522 - $0.y }])
        if lod < 3 { lay(2, tail, [{ $0.y - 0.512 }, { 0.498 - $0.y }]) }
        m.tint = 1
        m.grime = Assembly.spray([SaloonCar.wf, SaloonCar.wb], SaloonCar.wr, SaloonCar.arch, top: 1.00)
        m.lay(t.filter { $0.k == 1 }, .paint, blue, sink: -lift)
        m.lay(t.filter { $0.k == 2 }, .paint, red, sink: -lift)
        m.grime = nil
        let word = Lettering.cut("POLICE", bend: [7, 4, 2, 1][lod], cell: [0.22, 0.4, 0.9, 2][lod]), h = hull,
            up: Float = [lift + 0.0004, 0.0030, 0.0130, 0.0240][lod]  // the coarser skin cuts corners, so letters stand further out
        for s in [Float(1), -1] {
            m.vinyl(word, size: 0.170, .paint, blue, lift: up) { q in
                let p = h.side(0.395 - s * q.x, 0.598 + q.y)
                return P(p: CarParts.X(p.p, s), n: CarParts.X(p.n, s))
            }
        }
        m.vinyl(word, size: 0.150, .paint, blue, lift: up) { q in h.top(q.x, 1.720 - q.y) }
        if lod < 3 { m.vinyl(word, size: 0.058, .paint, V3(0.96, 0.96, 0.96), lift: up * 2) { q in h.back(-q.x, 0.543 + q.y) } }
        if lod < 2 {
            m.vinyl(Lettering.cut("17", bend: 5), size: 0.070, .paint, red, lift: up) { q in h.back(0.455 - q.x, 0.724 + q.y) }
            m.vinyl(Lettering.cut("75 214", "AvenirNext-DemiBold", bend: 5), size: 0.190, .paint, V3(0.018, 0.018, 0.020), lift: up) { q in
                h.top(-q.x, -1.020 + q.y)
            }
        }
        m.tint = 0
    }

    // ---- the light bar: a flat dark tray, two blue lenses with their lamps behind, a white middle
    private static let y0 = roofY + 0.040
    private static func lens(_ m: Mesh, _ s: Float, _ mt: M, _ c: V3, _ lod: Int, grow: Float = 0) {
        let n = [22, 12, 6, 4][lod], sg = [26, 16, 8, 6][lod]
        m.bar((0...n).map { V3(s * mix(0.148, 0.590, Float($0) / Float(n)), y0 + 0.041, barZ) }, mt, c, e: 4.2, seg: sg, side: V3(0, 0, 1))
        { t in
            let k = clampf((t - 0.80) / 0.20, 0, 1), e = (1 - 0.55 * k * k)
            return V2(0.116 * e + grow, 0.0290 * (1 - 0.16 * k * k) + grow)
        }
    }
    private static let cells: [Float] = [0.212, 0.330, 0.448]
    private static func bar(_ m: Mesh, _ lod: Int) {
        let sg = [28, 16, 8, 6][lod], tray = V3(0.013, 0.013, 0.014)
        m.tint = 0
        m.bar(
            [V3(-0.605, y0, barZ), V3(-0.57, y0, barZ), V3(0.57, y0, barZ), V3(0.605, y0, barZ)], .trim, tray, e: 5, seg: sg,
            side: V3(0, 0, 1)
        ) { t in V2(t < 0.02 || t > 0.98 ? 0.070 : 0.124, 0.0145) }
        for s in [Float(1), -1] {
            lens(m, s, .lens, V3(0.0065, 0.022, 0.150), lod)
            if lod < 3 { m.pill(V3(s * 0.500, roofY + 0.008, barZ), V3(0.040, 0.024, 0.075), .trim, tray, n: 4, seg: sg) }
        }
        m.pill(V3(0, y0 + 0.040, barZ), V3(0.142, 0.0285, 0.114), .trim, V3(0.50, 0.505, 0.51), n: 7, seg: sg)
        if lod > 1 { return }
        // straps over the roof edge, lamp cells seen through the lens, ribs of the lens, a small word front and back
        for s in [Float(1), -1] {
            for f in [Float(1), -1] {
                for x in cells {
                    m.place(V3(s * x, y0 + 0.041, barZ + f * 0.1158), yaw: f > 0 ? 0 : .pi) { q in
                        q.slab(.zero, 0.052, 0.0195, 0.004, 0.006, .chrome, V3(0.035, 0.085, 0.44))
                        if lod == 0 {
                            for k in -1...1 {
                                q.pill(
                                    V3(Float(k) * 0.033, 0, 0.0005), V3(0.0105, 0.0105, 0.0035), .lens, V3(0.16, 0.24, 0.50), n: 2, seg: 12)
                            }
                        }
                    }
                }
            }
            if lod == 0 {
                for k in 0..<13 {
                    let x = 0.165 + Float(k) * 0.0295
                    m.bar(
                        [V3(s * x, y0 + 0.0702, barZ - 0.098), V3(s * x, y0 + 0.0706, barZ), V3(s * x, y0 + 0.0702, barZ + 0.098)], .lens,
                        V3(0.009, 0.030, 0.19), e: 2.4, seg: 6, side: V3(1, 0, 0)
                    ) { _ in V2(0.0032, 0.0016) }
                }
            }
        }
        for f in [Float(1), -1] {
            m.vinyl(Lettering.cut("POLICE", bend: 4), size: 0.026, .trim, blue * 0.64) { q in
                P(p: V3(f * q.x, y0 + 0.028 + q.y, barZ + f * 0.1142), n: V3(0, 0, f))
            }
        }
    }

    /// roof aerials, flashers behind the grille bars
    private static func extras(_ m: Mesh, _ lod: Int) {
        let g = [16, 10, 6, 5][lod], k = V3(0.012, 0.012, 0.013)
        if lod < 3 {
            let a = hull.top(0.30, -0.86).p
            m.turned(a, [V2(0.030, -0.004), V2(0.029, 0.006), V2(0.014, 0.018), V2(0.006, 0.022)], g, .trim, k)
            m.bar([a + V3(0, 0.018, 0), a + V3(0, 0.12, -0.012), a + V3(0, 0.46, -0.075)], .trim, k, e: 2, seg: max(g / 2, 4)) { t in
                V2(0.0034, 0.0034) * (1 - 0.45 * t)
            }
            let b = hull.top(0.30, -0.62).p
            m.turned(
                CarParts.X(b, -1), [V2(0.046, -0.004), V2(0.045, 0.012), V2(0.036, 0.026), V2(0.0004, 0.031)], g, .trim,
                V3(0.42, 0.42, 0.42))
        }
        if lod < 2 { for s in [Float(1), -1] { m.pill(flasher(s), V3(0.042, 0.0135, 0.008), .lens, V3(0.02, 0.05, 0.26), n: 5, seg: g) } }
    }
    private static func flasher(_ s: Float) -> V3 { V3(s * 0.255, 0.631, hull.front(0.255, 0.631).p.z - 0.004) }

    // ---- light
    /// what shines on one side when the blue lights are on. 0 right, 1 left; seen from afar it blooms
    static func beacon(_ side: Int, _ lod: Int) -> Mesh {
        let b = Mesh(), s: Float = side == 0 ? -1 : 1, hot = V3(0.10, 0.34, 1), m = Mesh()
        lens(b, s, .signal, V3(0.004, 0.020, 0.20), max(lod, 1), grow: 0.0012)
        for f in [Float(1), -1] {
            for x in cells {
                b.place(V3(s * x, y0 + 0.041, barZ + f * 0.1190), yaw: f > 0 ? 0 : .pi) {
                    $0.slab(.zero, 0.050, 0.0175, 0.003, 0.006, .signal, hot)
                }
            }
        }
        b.pill(flasher(s) + V3(0, 0, 0.004), V3(0.040, 0.012, 0.008), .signal, hot, n: 5, seg: 10)
        b.tint = 1
        Assembly.glow(b, V3(s * 0.33, y0 + 0.135, barZ), V3(0, 1, 0), V2(0.4, 0.2), V3(0.10, 0.36, 2.0))  // one glare that turns to the eye
        for i in b.v.indices { b.v[i].tint = 1 }
        m.append(b, short)
        return m
    }
    static func lights(_ part: Int, _ lod: Int) -> Mesh {
        let m = Mesh()
        m.append(SaloonCar.lights(part, lod, taxi: false), short)
        return m
    }
}

extension Vehicle {
    /// blue lights: two quick flashes on the right, then two on the left. -1 dark, 0 right, 1 left
    func flash(_ time: Float) -> Int {
        if !siren || dead || kind != .police { return -1 }
        let t = (time * 1.9 + Float(id) * 0.37).truncatingRemainder(dividingBy: 1), u = (t * 2).truncatingRemainder(dividingBy: 1)
        return u < 0.26 || (u > 0.42 && u < 0.68) ? (t < 0.5 ? 0 : 1) : -1
    }
}

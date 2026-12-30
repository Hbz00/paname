import AppKit
import simd

/// Parts every vehicle shares: wheels, mirrors, handles, wipers, lamps, plates.
enum CarParts {
    typealias P = CarForm.P
    typealias Tri = CarForm.Tri
    static let black = V3(0.0145, 0.0145, 0.0152), gloss = V3(0.008, 0.008, 0.009), silver = V3(0.60, 0.61, 0.63), one = V3(1, 1, 1)
    static func X(_ v: V3, _ s: Float) -> V3 { V3(v.x * s, v.y, v.z) }

    // ---- wheels. The axle is y while they are made, the outer face looks up
    /// size of a wheel: tyre radius, half its width, rim radius
    struct Rim { var R: Float, hw: Float, rim: Float, design: Int }
    static func wheel(_ m: Mesh, _ c: V3, _ w: Rim, _ lod: Int, side: Float) {
        let b = Mesh()
        tyre(b, w, lod)
        if lod == 3 { disc(b, w) } else { rim(b, w, lod) }
        for s in side == 0 ? [Float(1), -1] : [side] {
            var t = simd_float4x4(simd_quatf(angle: s > 0 ? -.pi / 2 : .pi / 2, axis: V3(0, 0, 1)))
            t.columns.3 = V4(c, 1)
            m.append(b, t)
        }
    }
    /// far away: a tyre and a plain bright face
    private static func disc(_ b: Mesh, _ w: Rim) {
        b.turned(.zero, [V2(w.rim, w.hw - 0.012), V2(w.rim * 0.90, w.hw - 0.030), V2(0.0004, w.hw - 0.030)], 12, .alloy, silver * 0.42)
    }

    /// sidewall with bead, rim guard and fine ribs; tread with grooves and blocks
    static func tyre(_ b: Mesh, _ w: Rim, _ lod: Int) {
        let R = w.R, h = w.hw, r0 = w.rim - 0.003, seg = [132, 56, 26, 14][lod], wall = V3(0.0175, 0.0177, 0.0180)
        if lod >= 2 {
            let p = [V2(r0, h - 0.010), V2(mix(r0, R, 0.45), h + 0.001), V2(R - 0.012, h - 0.006), V2(R, h - 0.028)]
            var pr = p.map { V2($0.x, -$0.y) }
            if lod == 3 { pr = [pr[0], pr[2], pr[3]] }
            pr += lod == 3 ? [p[3], p[2], p[0]] : p.reversed()
            b.turned(.zero, pr, seg, .tyre, wall * 1.1)
            return
        }
        let H = R - r0,
            ctl: [V3] = [
                V3(r0 - 0.003, h - 0.016, 0), V3(r0 + 0.004, h - 0.0085, 0), V3(r0 + 0.011, h - 0.0035, 0), V3(r0 + 0.017, h - 0.0012, 0),
                V3(r0 + 0.0225, h - 0.0042, 0), V3(r0 + H * 0.42, h - 0.0005, 0), V3(r0 + H * 0.60, h - 0.0010, 0),
                V3(R - 0.018, h - 0.0060, 0), V3(R - 0.0095, h - 0.0125, 0), V3(R - 0.0038, h - 0.0215, 0), V3(R - 0.0010, h - 0.0350, 0),
                V3(R, h - 0.060, 0)
            ]
        let side = Craft.curve(ctl, lod == 0 ? 28 : 14).map { V2($0.x, $0.y) }, _ = seg
        let fine = lod == 0, ns = side.count, cutAt = side.firstIndex { $0.x > R - 0.0115 } ?? ns - 1
        func grid(_ p: [V2], _ us: [Float], _ f: @escaping (Float, V2) -> Float) {
            let n = p.count, C = us.count,
                rows = (0..<n).map { i -> [V3] in
                    let q = p[i], e = norm(p[min(i + 1, n - 1)] - p[max(i - 1, 0)]), nn = V2(e.y, -e.x)
                    return us.map { u in
                        let k = q + nn * f(u, q), a = u * 2 * .pi
                        return V3(cos(a) * k.x, k.y, -sin(a) * k.x)
                    }
                }
            b.weave(rows, .tyre, wrap: true, uv: { i, j in V2(us[j % C] * 6 + (j == C ? 6 : 0), p[i].x * 2 + p[i].y * 2) }) { i, j in
                let q = p[i], d = f(us[j], q), tr = smooth(R - 0.010, R - 0.002, q.x)
                return (mix3(wall, V3(0.029, 0.0285, 0.0275), tr) * (d < -0.001 ? 0.35 : 1), d < -0.001 ? 0.3 : 1)
            }
        }
        // sidewalls: rim guard, fine ribs, a raised band of moulded marks
        func mould(_ u: Float, _ q: V2) -> Float {
            if !fine { return 0 }
            let t = (q.x - r0) / H
            if t < 0.36 || t > 0.80 { return 0 }
            if t > 0.74 || t < 0.42 { return 0.00035 * (0.5 + 0.5 * cos((q.x - r0) * 2 * .pi / 0.0034)) }
            let arc = u * 2 - floor(u * 2)
            if t > 0.50 && t < 0.66 && arc > 0.12 && arc < 0.38 {
                let j = u * 50
                return 0.0008 * (j - floor(j) < 0.66 ? 1 : 0)
            }
            return 0
        }
        let round = (0..<(fine ? 100 : 44)).map { Float($0) / Float(fine ? 100 : 44) }, outer = Array(side[0...cutAt])
        grid(outer.map { V2($0.x, -$0.y) }, round) { u, q in mould(u, q) }
        grid(outer.reversed(), round) { u, q in mould(u, q) }
        // tread: three grooves round, slots across the shoulders
        let g1: Float = h * 0.36
        var tp = side[cutAt...].map { V2($0.x, -$0.y) }
        let y0 = side[ns - 1].y
        var ys: [Float] = []
        for g in [-g1, Float(0), g1] { ys += [g - 0.0050, g - 0.0042, g + 0.0042, g + 0.0050] }
        ys += fine ? [-g1 * 0.5, g1 * 0.5, -g1 - 0.016, g1 + 0.016] : []
        tp += ys.filter { abs($0) < y0 - 0.001 }.sorted().map { V2(R, $0) }
        tp += side[cutAt...].reversed()
        let blocks = fine ? 50 : 44,
            us = (0..<blocks).flatMap { b in
                (fine ? [Float(0.02), 0.455, 0.470, 0.530, 0.545] : [Float(0)]).map { (Float(b) + $0) / Float(blocks) }
            }
        grid(tp, us) { u, q in
            let a = abs(q.y)
            if a < g1 + 0.006 {
                for g in [Float(0), g1] where abs(a - g) < 0.0046 { return -0.0062 }
                return 0
            }
            if !fine || a < g1 + 0.0065 { return 0 }
            let k = u * Float(blocks), f = abs(k - floor(k) - 0.5)
            return f < 0.036 ? -0.0030 * smooth(R - 0.0125, R - 0.006, q.x) : 0
        }
    }

    /// one spoke, swept from the hub outwards. f: angle, half width, height and depth for t 0...1
    static func spoke(
        _ b: Mesh, _ a0: Float, _ r0: Float, _ r1: Float, _ n: Int, _ m: M, _ face: V3, _ wall: V3, crown: Float = 0.0015,
        _ f: (Float) -> V4
    ) {
        var L: [[V3]] = [], F: [[V3]] = [], R: [[V3]] = []
        let ch: Float = 0.0024
        for i in 0...n {
            let t = Float(i) / Float(n), r = mix(r0, r1, t), q = f(t), w = q.y, y = q.z, d = q.w
            func at(_ u: Float, _ y: Float) -> V3 {
                let g = a0 + q.x + u / r
                return V3(cos(g) * r, y, -sin(g) * r)
            }
            L.append([at(w - 0.001, y - d), at(w, y - ch)])
            R.append([at(-w, y - ch), at(-w + 0.001, y - d)])
            let c = min(ch, w * 0.4)
            F.append([
                at(w, y - ch), at(w - c * 0.30, y - ch * 0.25), at(w - c, y), at(w * 0.35, y - crown), at(-w * 0.35, y - crown),
                at(-w + c, y), at(-w + c * 0.30, y - ch * 0.25), at(-w, y - ch)
            ])
        }
        func u(_ i: Int, _ j: Int) -> V2 { V2(Float(i) * 0.02, Float(j) * 0.01) }
        b.weave(F, m, wrap: false, uv: u) { _, _ in (face, 1) }
        b.weave(L, m, wrap: false, uv: u) { _, j in (wall, j == 0 ? 0.35 : 0.9) }
        b.weave(R, m, wrap: false, uv: u) { _, j in (wall, j == 1 ? 0.35 : 0.9) }
    }

    /// the metal part. design 0: five double spokes, 1: ten slim spokes, 2: wheel cover on steel, 3: painted steel of a van, 4: five broad two-tone blades, 5: five forked spokes
    static func rim(_ b: Mesh, _ w: Rim, _ lod: Int) {
        let r = w.rim, yL = w.hw - 0.0065, fine = lod == 0, seg = [96, 44, 20][lod], n = [18, 9, 4][lod], steel = w.design == 3,
            cover = w.design == 2
        let col = steel ? V3(0.20, 0.205, 0.21) : (cover ? V3(0.36, 0.365, 0.375) : (w.design == 4 ? V3(0.62, 0.63, 0.65) : silver)),
            dark = w.design == 4 ? V3(0.055, 0.056, 0.060) : col * (cover ? 0.8 : 0.62), mt: M = cover || steel ? .trim : .alloy
        // brown dust from the brakes: thick towards the hub and in the corners, wiped off along the outer edge
        let from = b.v.count
        defer {
            for i in from..<b.v.count {
                let q = b.v[i], p = V2(q.px, q.pz) / r, d = simd_length(p)
                if q.r < 0.05 { continue }
                let a =
                    clampf(
                        0.62 - 0.42 * smooth(0.35, 0.95, d) + 0.22 * sin(p.x * 9 + q.py * 60) * sin(p.y * 8 + 2) + 0.25 * (1 - q.a), 0, 1)
                    * (steel ? 0.8 : 0.62)
                b.v[i].r *= 1 - 0.42 * a
                b.v[i].g *= 1 - 0.52 * a
                b.v[i].b *= 1 - 0.62 * a
            }
        }
        // lip and barrel
        b.turned(
            .zero,
            [
                V2(r - 0.001, yL - 0.014), V2(r + 0.0010, yL - 0.007), V2(r + 0.0002, yL - 0.0015), V2(r - 0.0030, yL),
                V2(r - 0.0075, yL - 0.0004), V2(r - 0.0105, yL - 0.0022), V2(r - 0.0125, yL - 0.0060)
            ], seg, mt, col)
        b.ao = 0.55
        b.turned(
            .zero, [V2(r - 0.0125, yL - 0.0060), V2(r - 0.0165, yL - 0.030), V2(r - 0.0235, yL - 0.055), V2(r - 0.0235, -w.hw + 0.020)],
            max(seg / 2, 16), .alloy, V3(0.16, 0.16, 0.165))
        b.ao = 0.2
        b.turned(.zero, [V2(r - 0.020, -w.hw + 0.022), V2(0.0004, -w.hw + 0.022)], 16, .flat, V3(0.006, 0.006, 0.006))
        b.ao = 1
        // brake disc: worn ring, rusty hat
        let rd = r * 0.715, yd: Float = 0.004
        if !cover {
            b.ao = 0.75
            b.turned(
                .zero, [V2(rd, yd - 0.022), V2(rd, yd - 0.001), V2(rd - 0.0015, yd), V2(rd - 0.010, yd)], max(seg / 2, 16), .alloy,
                V3(0.22, 0.17, 0.135))
            b.turned(.zero, [V2(rd - 0.010, yd), V2(rd * 0.56, yd)], max(seg / 2, 16), .alloy, V3(0.42, 0.415, 0.41))
            b.turned(
                .zero,
                [
                    V2(rd * 0.56, yd), V2(rd * 0.53, yd + 0.002), V2(rd * 0.50, yd + 0.018), V2(rd * 0.30, yd + 0.020),
                    V2(0.0004, yd + 0.020)
                ], 24, .trim, V3(0.085, 0.060, 0.046))
            b.ao = 1
        }
        let r1 = r - 0.0100, yF = yL - 0.0045
        func flare(_ t: Float, _ L: Float, _ a: Float, _ k: Float) -> Float { a * exp(-(1 - t) * L / 0.0075) + k * exp(-t * L / 0.010) }
        switch w.design {
        case 0:
            let rh = r * 0.17, L = r1 - rh
            for k in 0..<5 {
                let a = Float(k) / 5 * 2 * .pi
                for s in [Float(-1), 1] {
                    spoke(b, a, rh, r1, n, mt, col, dark) { t in
                        let g = 0.155 + 0.030 * t * t
                        return V4(
                            s * (g + 0.10 * (1 - t) * (1 - t)), 0.0092 + 0.0026 * t + flare(t, L, 0.010, 0.006),
                            yF - 0.022 + 0.022 * t * t * (3 - 2 * t) + 0.003 * sin(t * .pi), 0.030 - 0.010 * t)
                    }
                }
            }
        case 1:
            let rh = r * 0.20, L = r1 - rh
            for k in 0..<10 {
                let a = Float(k) / 10 * 2 * .pi
                spoke(b, a, rh, r1, n, mt, col, dark, crown: 0.0008) { t in
                    V4(
                        0.05 * t, 0.0074 + 0.0012 * t + flare(t, L, 0.012, 0.005),
                        yF - 0.030 + 0.030 * smooth(0, 1, t) + 0.002 * sin(t * .pi), 0.026 - 0.008 * t)
                }
            }
        case 4:
            let rh = r * 0.18, L = r1 - rh
            for k in 0..<5 {
                let a = Float(k) / 5 * 2 * .pi
                spoke(b, a, rh, r1, n, mt, col, dark, crown: 0.0035) { t in
                    V4(
                        0.10 * t * t, 0.0190 + 0.012 * t * t + flare(t, L, 0.014, 0.010), yF - 0.016 + 0.016 * smooth(0, 1, t),
                        0.032 - 0.010 * t)
                }
                for s in [Float(-1), 1] {
                    spoke(b, a + .pi / 5 + s * 0.13, r * 0.42, r1, n, mt, dark, dark, crown: 0) { t in
                        V4(-s * 0.12 * (1 - t) * (1 - t), 0.0040 + flare(t, L, 0.008, 0), yF - 0.020 + 0.014 * t, 0.020)
                    }
                }
            }
        case 5:
            let rh = r * 0.18, r2 = r * 0.33, L = r1 - r2
            for k in 0..<5 {
                let a = Float(k) / 5 * 2 * .pi
                spoke(b, a, rh, r * 0.56, n, mt, col, dark, crown: 0.0020) { t in
                    V4(0, 0.0225 - 0.0045 * t, yF - 0.0165 + 0.0095 * t, 0.030 - 0.004 * t)
                }
                for s in [Float(-1), 1] {
                    spoke(b, a, r2, r1, n, mt, col, dark, crown: 0.0014) { t in
                        V4(
                            s * (0.040 + 0.215 * powf(t, 1.25)), 0.0098 + 0.0022 * t * t + flare(t, L, 0.012, 0),
                            yF - 0.0135 + 0.0135 * smooth(0, 1, t), 0.027 - 0.009 * t)
                    }
                }
            }
        case 2:
            let rh = r * 0.30, L = r1 - rh
            for k in 0..<9 {
                let a = Float(k) / 9 * 2 * .pi
                spoke(b, a, rh, r1, n, mt, col, dark, crown: 0.0012) { t in
                    let q = mix(rh, r1, t)
                    return V4(
                        0.16 * t, q * .pi / 9 * mix(0.99, 0.66, smooth(0.10, 0.75, t)) + flare(t, L, 0.012, 0),
                        yF - 0.004 + 0.009 * sin(t * .pi * 0.62), 0.012)
                }
            }
            b.ao = 0.3
            b.turned(.zero, [V2(r1, yF - 0.030), V2(0.0004, yF - 0.030)], 24, .flat, V3(0.010, 0.010, 0.011))
            b.ao = 1
        default:  // pressed steel with round windows
            let hole = fine ? 10 : 0
            b.turned(
                .zero,
                Craft.eased(
                    [
                        V2(r1 - 0.002, yF - 0.034), V2(r * 0.80, yF - 0.040), V2(r * 0.70, yF - 0.026), V2(r * 0.52, yF - 0.024),
                        V2(r * 0.46, yF - 0.036), V2(r * 0.30, yF - 0.036), V2(0.0004, yF - 0.036)
                    ], 0.010), seg, mt, col)
            for k in 0..<max(hole, 8) where lod < 2 {
                let a = Float(k) / Float(max(hole, 8)) * 2 * .pi, q = r * 0.755
                b.turned(
                    V3(cos(a) * q, yF - 0.0315, -sin(a) * q), [V2(0.0165, -0.006), V2(0.0165, 0), V2(0.0145, 0.0004), V2(0.0004, 0.0004)],
                    fine ? 18 : 8, .flat, V3(0.008, 0.008, 0.008))
            }
        }
        // hub: pad, bolts in their wells, cap
        let yh = yF - (w.design == 3 ? 0.036 : (w.design == 1 ? 0.030 : (w.design >= 4 ? 0.016 : (cover ? 0.004 : 0.022)))),
            rh = r * (cover ? 0.31 : (w.design == 1 ? 0.235 : 0.215))
        let hs = max(seg / 2, 14)
        if !steel {
            b.turned(
                .zero,
                Craft.eased(
                    [
                        V2(rh + 0.004, yh - 0.026), V2(rh, yh - 0.004), V2(rh - 0.007, yh + 0.0006), V2(rh * 0.62, yh + 0.0012),
                        V2(rh * 0.60, yh - 0.002)
                    ], 0.003), hs, mt, col)
        }
        let rc = steel ? r * 0.30 : rh * 0.60
        b.turned(
            .zero,
            Craft.eased(
                [
                    V2(rc, yh - 0.004), V2(rc - 0.0005, yh + 0.006), V2(rc * 0.86, yh + 0.0105), V2(rc * 0.40, yh + 0.0120),
                    V2(0.0004, yh + 0.0122)
                ], 0.004), hs, steel ? .trim : .lens, steel ? black : V3(0.030, 0.031, 0.034))
        if fine && !steel {
            b.turned(
                V3(0, yh + 0.0119, 0), [V2(rc * 0.62, 0), V2(rc * 0.60, 0.0008), V2(rc * 0.50, 0.0008), V2(rc * 0.48, 0)], 32, .chrome,
                V3(0.6, 0.6, 0.62))
        }
        if lod < 2 {
            let nb = 5, q = steel ? r * 0.385 : rh * 0.80
            for k in 0..<nb {
                let a = (Float(k) + 0.5) / Float(nb) * 2 * .pi, c = V3(cos(a) * q, yh, -sin(a) * q)
                if !steel {
                    b.ao = 0.4
                    b.turned(c, [V2(0.0098, 0.0006), V2(0.0094, 0.0016), V2(0.0004, 0.0016)], fine ? 18 : 8, .trim, V3(0.02, 0.02, 0.02))
                    b.ao = 1
                }
                if fine {
                    b.turned(
                        c, [V2(0.0074, 0.0004), V2(0.0072, 0.0046), V2(0.0058, 0.0062), V2(0.0004, 0.0062)], 6, .chrome,
                        V3(0.34, 0.34, 0.36))
                }
            }
            if fine {
                let a: Float = 0.93, c = V3(cos(a) * (r - 0.020), yL - 0.012, -sin(a) * (r - 0.020))
                b.turned(c, [V2(0.0038, -0.004), V2(0.0038, 0.010), V2(0.0030, 0.0125), V2(0.0004, 0.0125)], 10, .trim, black)
            }
        }
    }
    /// clamp over the brake disc; it belongs to the car, not to the turning wheel
    static func caliper(_ m: Mesh, _ c: V3, _ w: Rim, front: Bool) {
        for s in [Float(1), -1] {
            let rd = w.rim * 0.60, a: Float = front ? 2.75 : 0.40, o = V3(s * (abs(c.x) + 0.004), c.y + sin(a) * rd, c.z + cos(a) * rd)
            m.place(o, pitch: -a) { b in
                b.pill(.zero, V3(0.032, 0.058, 0.028), .trim, V3(0.10, 0.098, 0.095), n: 4.5, seg: 12)
                b.pill(V3(s * 0.020, 0, 0), V3(0.016, 0.044, 0.020), .trim, V3(0.12, 0.118, 0.115), n: 4, seg: 10)
            }
        }
    }

    // ---- on the doors
    /// mirror: painted cap, dark lower half and arm, glass, small lamp. `at` = its middle on the left side, `foot` = where the arm leaves the door.
    /// Without a cap it is the tall black one of a van: two arms (the second from `upper`) and a wide-angle glass below
    static func mirror(
        _ m: Mesh, at: V3, foot: V3, size: V3 = V3(0.104, 0.068, 0.080), _ lod: Int, chromeless: Bool = true, capped: Bool = true,
        upper: V3? = nil
    ) {
        if lod == 3 {
            m.tint = capped ? 1 : 0
            for s in [Float(1), -1] { m.pill(X(at, s), size * V3(1, 1, 0.7), capped ? .paint : .trim, capped ? one : black, n: 3, seg: 6) }
            m.tint = 0
            return
        }
        let h = size, back: Float = -h.z * 0.56
        func f(_ q: V3) -> Float {
            let k = V3(q.x, q.y, q.z - 0.12 * q.x + 0.10 * abs(q.y))
            let e = Solid.egg(k, h, 2.75)
            return CarForm.smax(e, back - q.z, 0.007)
        }
        var t = Solid.pod(V3(-h.x * 0.45, 0, 0), V3(h.x * 0.45, 0, 0), [(16, 14, 60), (8, 6, 28), (4, 3, 14)][lod], reach: 0.18, f)
        let seam: (V3) -> Float = { q in q.y + 0.30 * h.y - 0.10 * q.x + 0.12 * q.z }
        for i in t.indices { t[i].k = capped ? 0 : 1 }
        if capped {
            CarForm.split(&t, [0], 1, seam)
            if lod == 0 { CarForm.split(&t, [0], 3) { seam($0) - 0.0022 } }
        }
        CarForm.split(&t, [0, 1, 3], 1) { $0.z - back - 0.0065 }
        if lod < 2 && capped {
            CarForm.split(&t, [0], 2) { q in
                max(abs(q.y + 0.004 - 0.07 * q.x) - (0.0052 + 0.002 * q.x / h.x), max(-(q.x - h.x * 0.25), -q.z - 0.014))
            }
        }
        for s in [Float(1), -1] {
            let b = Mesh()
            b.tint = 1
            b.lay(t.filter { $0.k == 0 }, .paint, one, sides: [1])
            b.tint = 0
            b.lay(t.filter { $0.k == 1 }, .trim, black, sides: [1])
            b.lay(t.filter { $0.k == 3 }, .flat, V3(0.003, 0.003, 0.003), sides: [1])
            b.lay(t.filter { $0.k == 2 }, .lens, V3(0.30, 0.29, 0.27), sides: [1])
            if lod < 2 && !capped {
                b.place(V3(0, 0, back - 0.0004), yaw: .pi) { g in
                    for (y, k) in [(h.y * 0.24, h.y * 0.60), (-h.y * 0.62, h.y * 0.22)] {
                        g.slab(V3(0, y, 0.0002), h.x * 0.84, k + 0.004, 0.003, 0.016, .trim, V3(0.006, 0.006, 0.006), seg: 6)
                        g.slab(V3(0, y, 0.0016), h.x * 0.80, k, 0.002, 0.014, .chrome, V3(0.80, 0.82, 0.84), seg: 6)
                    }
                }
            } else if lod < 2 {
                b.place(V3(0, 0, back - 0.0004), yaw: .pi) { g in
                    g.slab(V3(0, 0, 0.0002), h.x * 0.86, h.y * 0.84, 0.003, h.y * 0.42, .trim, V3(0.006, 0.006, 0.006), seg: 6)
                    g.slab(V3(0, 0, 0.0016), h.x * 0.82, h.y * 0.79, 0.002, h.y * 0.40, .chrome, V3(0.80, 0.82, 0.84), seg: 6)
                }
            }
            for i in b.v.indices where s < 0 {
                b.v[i].px *= -1
                b.v[i].nx *= -1
            }
            if s < 0 {
                for k in b.idx.indices {
                    var q = b.idx[k]
                    for i in stride(from: 0, to: q.count, by: 3) { q.swapAt(i + 1, i + 2) }
                    b.idx[k] = q
                }
            }
            var x = simd_float4x4(simd_quatf(angle: s * 0.10, axis: V3(0, 1, 0)))
            x.columns.3 = V4(X(at, s), 1)
            m.append(b, x)
            if let u = upper {
                for (f, y) in [(foot, -h.y * 0.56), (u, h.y * 0.56)] {
                    let j = at + V3(-h.x * 0.70, y, 0.004)
                    m.bar(
                        Craft.curve(
                            [f + V3(-0.02, 0, 0), f + V3(0.020, 0, 0.004), mix3(f, j, 0.6) + V3(0, 0, 0.006), j + V3(0.02, 0, 0)].map {
                                X($0, s)
                            }, lod == 0 ? 12 : 4), .trim, black, e: 3, seg: lod == 0 ? 14 : 6, side: V3(0, 1, 0)
                    ) { t in V2(0.026 - 0.010 * smooth(0, 0.35, t), 0.018 - 0.005 * smooth(0, 0.35, t)) }
                }
                continue
            }
            let j = at + V3(-h.x * 0.55, -h.y * 0.62, -0.004)
            m.bar(
                Craft.curve(
                    [foot + V3(-0.02, 0, 0), foot + V3(0.018, 0.004, 0), mix3(foot, j, 0.6) + V3(0, -0.006, 0), j + V3(0.012, 0.014, 0)].map
                    { X($0, s) }, lod == 0 ? 14 : 5), .trim, black, e: 3.2, seg: lod == 0 ? 16 : 7, side: V3(0, 0, 1)
            ) { t in V2(0.040 - 0.012 * t, 0.017 - 0.005 * t) }
            if lod == 0 {
                m.bar(
                    [foot + V3(-0.012, 0, 0), foot + V3(0.004, 0.001, 0)].map { X($0, s) }, .trim, black, e: 4, seg: 18, side: V3(0, 0, 1)
                ) { _ in V2(0.052, 0.024) }
            }
        }
    }
    /// how deep the cup behind a handle goes, for `press`
    static func cup(_ q: V3, _ z: Float, _ y: Float) -> Float {
        let e = V2((q.z - z) / 0.050, (q.y - y) / 0.027), d = len(e)
        return d >= 1 ? 0 : 0.017 * (1 - d * d) * (1 - d * d) * (1 + 2 * d * d)
    }
    static func atCup(_ q: V3, _ z: Float, _ y: Float) -> Float { len(V2((q.z - z) / 0.050, (q.y - y) / 0.027)) * 0.027 - 0.012 }
    /// a pull handle over its cup
    static func handle(_ m: Mesh, _ h: Hull, _ z: Float, _ y: Float, _ lod: Int, lock: Bool, bright: Bool = false) {
        let off: [Float] = [-0.003, 0.0085, 0.0145, 0.0165, 0.0165, 0.0145, 0.0085, -0.003], w: Float = 0.088, zc = z + 0.004
        for s in [Float(1), -1] {
            let path = off.indices.map { i -> V3 in
                let t = Float(i) / 7, q = h.side(zc + w * (1 - 2 * t) * (i == 0 || i == 7 ? 0.985 : 1), y + 0.003 * (1 - 2 * t))
                return X(q.p + q.n * off[i], s)
            }
            m.tint = bright ? 0 : 1
            m.bar(
                Craft.curve(path, [28, 10, 5][min(lod, 2)]), bright ? .chrome : .paint, bright ? V3(0.55, 0.55, 0.57) : one, e: 3.4,
                seg: [14, 8, 4][min(lod, 2)], side: V3(0, 1, 0)
            ) { t in V2(0.0118 + 0.0022 * sin(t * .pi), 0.0052 + 0.0012 * sin(t * .pi)) }
            m.tint = 0
            if lod == 0 {
                m.bar(
                    [
                        path[2] - V3(s * 0.0064, 0, 0), path[3] - V3(s * 0.0066, 0, 0), path[4] - V3(s * 0.0066, 0, 0),
                        path[5] - V3(s * 0.0064, 0, 0)
                    ], .trim, black, e: 3, seg: 8, side: V3(0, 1, 0)
                ) { _ in V2(0.0100, 0.0020) }
                let q = h.side(zc - w - 0.021, y - 0.0025)
                m.tint = bright ? 0 : 1
                m.bar(
                    [X(q.p - q.n * 0.003, s), X(q.p + q.n * 0.0088, s)], bright ? .chrome : .paint, bright ? V3(0.55, 0.55, 0.57) : one,
                    e: 3, seg: 18, side: V3(0, 0, 1)
                ) { _ in V2(0.0165, 0.0112) }
                m.tint = 0
                if lock && s > 0 {
                    let k = Mesh()
                    k.turned(
                        .zero, [V2(0.0072, 0), V2(0.0070, 0.0012), V2(0.0058, 0.0016), V2(0.0004, 0.0014)], 22, .chrome,
                        V3(0.42, 0.42, 0.43))
                    k.box(V3(0, 0.0015, 0), V3(0.0012, 0.0006, 0.0070), .flat, V3(0.002, 0.002, 0.002))
                    var t = simd_float4x4(simd_quatf(from: V3(0, 1, 0), to: q.n))
                    t.columns.3 = V4(q.p + q.n * 0.0110, 1)
                    m.append(k, t)
                }
            }
        }
    }

    // ---- glass and lamps
    /// where a wiper rests, blade from a to b and arm pivoting at c, and how far it turns
    struct Wipe {
        var a: V2, b: V2, c: V2, sweep: Float
        /// height on the screen gained per metre along the glass
        func lift(_ on: (Float, Float) -> P) -> Float { 0.25 / simd_distance(on(abs(c.x), c.y + 0.25).p, on(abs(c.x), c.y).p) }
        /// a point of the blade once the wiper has turned by `t` of its way
        func turn(_ q: V2, _ t: Float, _ k: Float) -> V2 {
            let d = V2(q.x - c.x, (q.y - c.y) / k), s = sin(t * sweep), o = cos(t * sweep)
            return V2(c.x + d.x * o + d.y * s, c.y + (d.y * o - d.x * s) * k)
        }
        /// how far the wiper has turned when it passes this spot, and how deep inside its way the spot lies, in metres, negative outside
        func passes(_ q: V2, _ k: Float) -> (Float, Float) {
            let d = V2(q.x - c.x, (q.y - c.y) / k), r = simd_length(d), e = V2(a.x - c.x, (a.y - c.y) / k),
                f = V2(b.x - c.x, (b.y - c.y) / k)
            let t = (atan2(d.y, -d.x) - atan2(e.y, -e.x)) / sweep
            return (clampf(t, 0, 1), min(min(simd_length(e) - r, r - simd_length(f)), min(t, 1 - t) * sweep * r + 0.012))
        }
    }
    /// marks on the glass of the windscreen which part the wipers keep clean, see fsForward: red how far the wiper has turned there, green how deep inside its way
    static func swept(_ m: Mesh, _ on: (Float, Float) -> P, _ w: [Wipe]) {
        let k = w.map { $0.lift(on) }, low = w.map(\.c.y).min()! - 0.01
        for i in Swift.Set(m.idx[M.glass.rawValue]) {
            let q = m.v[Int(i)]
            if abs(q.nz) < 0.25 || q.py < low || q.pz < 0 {
                m.v[Int(i)].wind = 0
                continue
            }
            let b = zip(w, k).map { $0.passes(V2(q.px, q.py), $1) }.max { $0.1 < $1.1 }!
            m.v[Int(i)].wind = 1
            m.v[Int(i)].r = b.0
            m.v[Int(i)].g = clampf(0.5 + b.1 * 2.5, 0, 1)
        }
    }
    /// a wiper lying on the glass. `on` = point of the screen at x, y; blade from a to b, arm pivoting at c
    static func wiper(_ m: Mesh, _ on: (Float, Float) -> P, _ a: V2, _ b: V2, _ c: V2, _ lod: Int) {
        let n = lod == 0 ? 16 : 5, sg = lod == 0 ? 8 : 5
        func at(_ q: V2, _ o: Float) -> V3 {
            let p = on(abs(q.x), q.y)
            return V3(q.x, p.p.y, p.p.z) + V3((q.x < 0 ? -1 : 1) * p.n.x, p.n.y, p.n.z) * o
        }
        let u = simd_normalize(at(b, 0) - at(a, 0)), mid = mix2(a, b, 0.5),
            up = simd_normalize(simd_cross(X(on(abs(mid.x), mid.y).n, mid.x < 0 ? -1 : 1), u))
        m.bar((0...n).map { at(mix2(a, b, Float($0) / Float(n)), 0.0035) }, .trim, black * 0.7, e: 4, seg: sg, side: up) { _ in
            V2(0.0022, 0.0038)
        }
        m.bar((0...n).map { at(mix2(a, b, Float($0) / Float(n)), 0.0105) }, .trim, black, e: 2.4, seg: sg, side: up) { t in
            let k = min(t, 1 - t)
            return V2(0.0068 * (0.65 + 0.35 * smooth(0, 0.08, k)), 0.0042)
        }
        let j = mix2(a, b, 0.50), e = at(j, 0.021), p0 = at(c, 0.014), p1 = mix3(p0, e, 0.24) + on(abs(c.x), c.y).n * 0.012
        m.bar([at(mix2(a, b, 0.455), 0.0155), at(mix2(a, b, 0.545), 0.0155)], .trim, black, e: 4, seg: sg, side: up) { _ in
            V2(0.0080, 0.0050)
        }
        m.bar(Craft.curve([p0, p1, mix3(p1, e, 0.6), e], lod == 0 ? 14 : 4), .trim, black, e: 4, seg: sg, side: up) { t in
            V2(0.0125 - 0.0075 * smooth(0, 0.35, t), 0.0062 - 0.0030 * smooth(0, 0.4, t))
        }
        if lod == 0 {
            let nn = on(abs(c.x), c.y).n, k = Mesh()
            k.turned(.zero, [V2(0.0155, -0.012), V2(0.0150, 0.004), V2(0.0120, 0.0085), V2(0.0004, 0.0095)], 18, .trim, black)
            var t = simd_float4x4(simd_quatf(from: V3(0, 1, 0), to: V3(c.x < 0 ? -nn.x : nn.x, nn.y, nn.z)))
            t.columns.3 = V4(p0, 1)
            m.append(k, t)
        }
    }

    /// a light guide that is off: clear plastic before a dark bowl, it lives from its reflections
    static let clear = V3(0.105, 0.110, 0.118)
    /// a light guide: a milky bar behind the lamp glass
    static func guide(
        _ m: Mesh, _ p: [P], sink: Float, _ w: V2, _ mt: M, _ c: V3, _ lod: Int, sides: [Float] = [1, -1], round: Float = 3.4
    ) {
        let sink = lod > 1 ? 0 : sink, N = p.count, seg = lod == 0 ? 12 : 4, q = min(w.x, w.y)
        if N < 2 { return }
        func sp(_ x: Float) -> Float { (x < 0 ? -1 : 1) * pow(abs(x), 2 / round) }
        for s in sides {
            // it lies flat behind the glass all along, so it turns with it
            let u = p.map { X($0.p - $0.n * sink, s) }, n = p.map { X($0.n, s) }
            var rows: [[V3]] = [], ls: [Float] = [], L: Float = 0
            for i in 0..<N {
                let T = simd_normalize(u[min(i + 1, N - 1)] - u[max(i - 1, 0)]), S = simd_normalize(simd_cross(n[i], T)),
                    U = simd_cross(T, S)
                if i > 0 { L += simd_distance(u[i], u[i - 1]) }
                func ring(_ k: Float, _ o: Float) {
                    rows.append(
                        (0..<seg).map { j in
                            let a = (Float(j) + 0.5) / Float(seg) * 2 * .pi
                            let r: V3 = S * (sp(cos(a)) * w.x) + U * (sp(sin(a)) * w.y)
                            return u[i] + T * o + r * k
                        })
                    ls.append(L + o)
                }
                if i == 0 {
                    ring(0.001, -q * 0.55)
                    ring(0.72, -q * 0.40)
                }
                ring(1, 0)
                if i == N - 1 {
                    ring(0.72, q * 0.40)
                    ring(0.001, q * 0.55)
                }
            }
            m.weave(rows, mt, wrap: true, uv: { i, j in V2(Float(j) / Float(seg) * 0.2, ls[i]) }) { _, _ in (c, 1) }
        }
    }
    /// a line on a lamp, kept `d` clear of the outline so that it does not run through the wall of the bowl, and smoothed again afterwards
    static func inside(_ c: [V2], _ l: Line, _ d: Float) -> [V2] {
        let e: Float = 0.001
        var o = c.map { q0 -> V2 in
            var q = q0
            for _ in 0..<6 {
                let f = l(q) + d
                if f <= 0 { break }
                let g = V2(l(q + V2(e, 0)) - l(q - V2(e, 0)), l(q + V2(0, e)) - l(q - V2(0, e))), k = simd_length(g)
                if k < 1e-7 { break }
                q -= g / k * f
            }
            return q
        }
        let turns = max(1, c.count / 6)
        for _ in 0..<turns {
            let a = o
            for i in 1..<max(o.count - 1, 1) { o[i] = (a[i - 1] + a[i] * 2 + a[i + 1]) * 0.25 }
        }
        return o
    }
    /// a projector: bezel, dark throat and a round lens. `q` on the lamp glass, looking along `f`
    static func projector(_ m: Mesh, _ q: P, _ f: V3, _ r: Float, sink: Float, _ lod: Int) {
        let b = Mesh(), sg = lod == 0 ? 36 : 12
        b.turned(
            .zero,
            Craft.eased(
                [V2(r * 1.42, -0.020), V2(r * 1.40, 0.004), V2(r * 1.30, 0.0065), V2(r * 1.16, 0.002), V2(r * 1.02, -0.012)], 0.002), sg,
            .chrome, V3(0.34, 0.345, 0.36))
        b.turned(.zero, [V2(r * 1.05, -0.012), V2(r * 0.98, -0.013), V2(r * 0.98, -0.020)], sg, .trim, V3(0.01, 0.01, 0.01))
        let k = lod == 0 ? 9 : 4
        b.turned(
            .zero,
            (0...k).map {
                let a = Float($0) / Float(k) * 1.02
                return V2(max(cos(a + 0.55) / cos(0.55) * r, 0.0004), (sin(a + 0.55) - sin(0.55)) * r * 0.95 - 0.013)
            }, sg, .lens, V3(0.040, 0.045, 0.056))
        for s in [Float(1), -1] {
            let d = simd_normalize(X(f, s))
            var t = simd_float4x4(simd_quatf(from: V3(0, 1, 0), to: d))
            t.columns.3 = V4(X(q.p - q.n * sink, s), 1)
            m.append(b, t)
        }
    }

    // ---- plates
    static let plateW: Float = 0.260, plateH: Float = 0.0555
    /// French plate in its holder. The number comes from the car itself
    static func plate(_ m: Mesh, _ c: V3, back: Bool, tilt: Float = 0, _ lod: Int) {
        m.place(c, yaw: back ? .pi : 0, pitch: tilt) { b in
            let w = plateW, h = plateH
            b.dirt = Panels.holder
            if lod < 2 { b.slab(V3(0, 0, -0.002), w + 0.0065, h + 0.0065, 0.010, 0.008, .trim, black, seg: lod == 0 ? 4 : 2) }
            let z: Float = 0.0006
            b.quad(
                V3(-w, -h, z), V3(w, -h, z), V3(w, h, z), V3(-w, h, z), .plate,
                uv: (V2(0, 0.115), V2(0.5, 0.115), V2(0.5, 0.010), V2(0, 0.010)), n: V3(0, 0, 1))
            if lod == 0 {
                for s in [Float(-1), 1] {
                    b.place(V3(s * 0.135, 0, z), pitch: .pi / 2) { k in
                        k.turned(
                            .zero, [V2(0.0052, 0), V2(0.0050, 0.0012), V2(0.0036, 0.0020), V2(0.0004, 0.0022)], 14, .trim,
                            V3(0.50, 0.50, 0.49))
                    }
                }
            }
        }
    }
}

extension Textures {
    /// sixteen French plates, in a town sixty-four: blue bands, stars, numbers with letters that real plates never use
    func plates() -> CGImage {
        var
            n = [
                "PO-075-IA", "BI-318-UK", "GO-642-IE", "UA-907-OC", "DI-251-OM", "FU-486-IZ", "EO-139-UB", "KI-770-OS", "HU-524-IP",
                "AO-863-UT", "CI-097-OV", "RU-415-IN", "TO-632-UG", "VI-204-OD", "NU-558-IW", "JO-981-UE"
            ], cols = 2
        if Town.wanted {
            var d = RNG(75)
            let all = Array("ABCDEFGHJKLMNPQRSTVWXYZ"), odd = Array("IOU")
            func pair() -> String {
                let a = String(all[d.i(all.count)]), b = String(odd[d.i(3)])
                return d.chance(0.5) ? a + b : b + a
            }
            cols = 4
            while n.count < 64 { n.append(pair() + "-\(101 + d.i(889))-" + pair()) }
        }
        return tex(cols * 512, n.count / cols * 128) { c in
            for (i, t) in n.enumerated() {
                let x = CGFloat(i % cols) * 512, y = CGFloat(i / cols) * 128
                c.r(x, y, 512, 128, col(0.90, 0.905, 0.90))
                for s in [CGFloat(0), 462] { c.r(x + s, y, 50, 128, col(0.03, 0.12, 0.47)) }
                c.text("F", x + 25, y + 98, 44, col(0.95, 0.95, 0.95), font: "HelveticaNeue-Bold", maxW: 40)
                c.text(
                    i % 3 == 0 ? "92" : (i % 5 == 1 ? "94" : "75"), x + 487, y + 98, 34, col(0.95, 0.95, 0.95), font: "HelveticaNeue-Bold",
                    maxW: 40)
                for k in 0..<12 {
                    let a = Double(k) / 12 * 2 * .pi
                    c.r(x + 25 + CGFloat(cos(a)) * 13.5 - 2, y + 32 + CGFloat(sin(a)) * 13.5 - 2, 4, 4, col(0.98, 0.82, 0.10))
                }
                c.text(t, x + 256, y + 97, 104, col(0.020, 0.020, 0.022), font: "DINCondensed-Bold", maxW: 384)
            }
        }
    }
}

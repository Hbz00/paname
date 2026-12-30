import Foundation
import simd

/// What you see through the windows: dashboard, wheel, seats, floor, door cards, mirror, belts.
struct Cabin {
    var belt: Float, roof: Float, floor: Float, dash: Float, screen: Float, seat: Float, rear: Float?, half: Float
    /// back wall of the cabin (z), and the height of the shelf or bench top in front of it
    var end: Float, shelf: Float = 0, tone = 0, sx: Float = 0.37
    /// the steering wheel: its middle (`rim` under the belt) and how far it leans. The hands of the driver ask for it
    var rim: Float = 0.045
    var wheel: (V3, Float) { (V3(sx, belt - rim, dash - 0.215), 0.42) }
    /// how the front seats stand: height over the floor, length and lean of the back
    var sit: Float = 0.265, back: Float = 0.60, lean: Float = 0.34
    /// how far under the belt the wall behind the dashboard ends: more under a low bonnet
    var wall: Float = 0.03
    static let cloths: [(V3, V3)] = [
        (V3(0.040, 0.041, 0.045), V3(0.085, 0.088, 0.095)), (V3(0.022, 0.022, 0.023), V3(0.034, 0.034, 0.036)),
        (V3(0.17, 0.125, 0.085), V3(0.21, 0.16, 0.11))
    ]
    private static func pod(_ a: V3, _ b: V3, _ lod: Int, _ r: Float, _ f: (V3) -> Float) -> [CarForm.Tri] {
        Solid.pod(a, b, [(9, 8, 40), (5, 4, 20), (2, 2, 10)][min(lod, 2)], reach: r, f)
    }

    /// one seat, hips at the origin, facing +z. wide: half its width; two or three heads for a bench
    static func seat(_ m: Mesh, _ lod: Int, _ w: Float, lean: Float, heads: [Float], tone: Int, back h: Float = 0.60, bench: Bool = false) {
        let (dark, light) = cloths[tone], mt: M = tone == 0 ? .seat : .leather, k = w / 0.235, bol: Float = bench ? 0.012 : 0.030
        func cushion(_ q: V3) -> Float {
            let dip: Float = 0.016 * exp(-(q.x / (w * 0.6)) * (q.x / (w * 0.6))) * smooth(-0.1, 0.1, q.z)
            let a = Solid.box(q - V3(0, -0.060 + 0.030 * q.z - dip, 0.205), V3(w - 0.02, 0.070, 0.265), 0.055), x = abs(q.x),
                b = Solid.rod(V3(x, q.y, q.z), V3(w - 0.040, -0.030, 0.02), V3(w - 0.034, -0.026, 0.40), 0.045 + bol * 0.5)
            return CarForm.smin(a, b, 0.045)
        }
        func rest(_ q: V3) -> Float {
            let t = q.y / h, nar: Float = bench ? 1 : 1 - 0.16 * smooth(0.45, 1, t), x = abs(q.x) / nar,
                hollow: Float = 0.014 * exp(-(x / (w * 0.55)) * (x / (w * 0.55))) * smooth(0, 0.3, t)
            let
                a = Solid.box(
                    V3(x, q.y, q.z) - V3(0, h * 0.49, -0.055 - hollow - 0.020 * sin(t * 3)), V3(w - 0.02, h * 0.51, 0.052), 0.050),
                b = Solid.rod(V3(x, q.y, q.z), V3(w - 0.036, 0.10, -0.018), V3(w - 0.044, h * 0.76, -0.030), 0.036 + bol * 0.6)
            return CarForm.smin(a, b, 0.045)
        }
        // lighter panels in the middle, darker sides, a stitched line between
        func cloth(_ q: V3, _ n: V3) -> (V3, Float) {
            let x = abs(q.x), e = w - 0.085, k2 = smooth(e + 0.004, e - 0.004, x), s = exp(-pow((x - e) / 0.0035, 2))
            let top = max(n.y, n.z)
            return (mix3(dark, light, k2 * smooth(0.0, 0.3, top)) * (1 - 0.6 * s * (lod == 0 ? 1 : 0)), 1)
        }
        m.lay(
            pod(V3(-w * 0.62, -0.05, 0.20), V3(w * 0.62, -0.05, 0.20), lod, 0.42 * max(k * 0.5, 1), cushion), mt, dark, sides: [1],
            shade: cloth)
        m.place(.zero, pitch: -lean) { b in
            b.lay(
                pod(V3(-w * 0.62, h * 0.45, -0.05), V3(w * 0.62, h * 0.45, -0.05), lod, 0.48 * max(k * 0.5, 1), rest), mt, dark, sides: [1],
                shade: cloth)
            for x in heads {
                let c = V3(x, h + (bench ? 0.080 : 0.135), -0.060)
                b.lay(
                    pod(V3(-0.06, 0, 0) + c, V3(0.06, 0, 0) + c, lod, 0.16) { q in
                        let z = q.z - c.z - 0.012 * cos((q.x - x) * 16)
                        return Solid.box(V3(q.x - x, q.y - c.y, z), V3(0.122 - 0.10 * abs(q.y - c.y), 0.082, 0.045), 0.040)
                    }, mt, dark, sides: [1],
                    shade: { q, n in (mix3(dark, light, smooth(0.095, 0.085, abs(q.x - x)) * smooth(0, 0.4, n.z)), 1) })
                if lod < 2 {
                    for s in [Float(-1), 1] {
                        b.bar(
                            [V3(x + s * 0.045, h - 0.03, -0.062), V3(x + s * 0.045, h + (bench ? 0.03 : 0.08), -0.060)], .chrome,
                            V3(0.45, 0.45, 0.46), e: 2, seg: 8
                        ) { _ in V2(0.0055, 0.0055) }
                    }
                }
            }
        }
    }

    /// three-spoke wheel, its middle at the origin, facing the driver at -z
    static func steering(_ b: Mesh, _ lod: Int) {
        let k = CarParts.black, n = lod == 0 ? 56 : 20, r: Float = 0.183
        let ring = (0..<n).map { i -> [V3] in
            let a = Float(i) / Float(n) * 2 * .pi, flat: Float = 1 - 0.05 * pow(max(-sin(a), 0), 6)
            let g: Float = 0.0142 + 0.0022 * exp(-pow(sin(a) - 0.35, 2) * 30)
            return (0..<(lod == 0 ? 12 : 6)).map { j in
                let t = Float(j) / Float(lod == 0 ? 12 : 6) * 2 * .pi, q = r * flat + cos(t) * g
                return V3(cos(a) * q, sin(a) * q, sin(t) * g * 1.15)
            }
        }
        b.weave(ring + [ring[0]], .leather, wrap: true, uv: { V2(Float($0) * 0.02, Float($1) * 0.01) }) { _, _ in (k * 1.1, 1) }
        b.lay(
            Cabin.pod(V3(-0.02, 0, 0.012), V3(0.02, 0, 0.012), lod, 0.13) { q in
                Solid.box(q - V3(0, 0.002, 0.014), V3(0.072 - 0.12 * max(-q.y, 0), 0.056, 0.030), 0.026)
            }, .trim, k, sides: [1])
        for (a, w) in [(Float(0.10), Float(0.019)), (.pi - 0.10, 0.019), (-.pi / 2, 0.021)] {
            let d = V3(cos(a), sin(a), 0)
            b.bar(
                [d * 0.050 + V3(0, 0, 0.020), d * 0.115 + V3(0, 0, 0.014), d * 0.178], .trim, k, e: 3.4, seg: lod == 0 ? 12 : 6,
                side: V3(-sin(a), cos(a), 0)
            ) { t in V2(w * (1 - 0.35 * t), 0.0085) }
            if lod == 0 {
                b.bar(
                    [d * 0.082 + V3(0, 0, 0.0055), d * 0.158 + V3(0, 0, -0.0035)], .alloy, V3(0.42, 0.42, 0.44), e: 3, seg: 8,
                    side: V3(-sin(a), cos(a), 0)
                ) { t in V2(0.0065 * (1 - 0.3 * t), 0.0022) }
            }
        }
    }

    /// its far edge follows the inside of the body, or it would lie on the bonnet
    /// the screen in the middle of the dashboard, lit while someone drives at night: a map in dark colours, a road across it
    static func screen(_ m: Mesh, belt: Float, dash: Float) {
        m.place(V3(-0.005, belt + 0.022, dash - 0.030), yaw: .pi, pitch: -0.12) { q in
            q.slab(V3(0, 0, 0.0012), 0.114, 0.063, 0.010, 0.006, .signal, V3(0.010, 0.016, 0.026))
            for (a, b, w, c) in [
                (V2(-0.11, -0.030), V2(0.11, 0.022), Float(0.0035), V3(0.075, 0.085, 0.10)),
                (V2(-0.035, -0.060), V2(0.012, 0.060), 0.0026, V3(0.075, 0.085, 0.10)),
                (V2(0.012, -0.0015), V2(0.11, 0.022), 0.0045, V3(0.02, 0.12, 0.30))
            ] {
                let u = simd_normalize(V2(a.y - b.y, b.x - a.x)) * w, z: Float = 0.0018
                q.quad(
                    V3(a.x - u.x, a.y - u.y, z), V3(b.x - u.x, b.y - u.y, z), V3(b.x + u.x, b.y + u.y, z), V3(a.x + u.x, a.y + u.y, z),
                    .signal, c, n: V3(0, 0, 1))
            }
        }
    }
    func dashboard(_ m: Mesh, _ h: Hull, _ lod: Int) {
        let nx = [56, 24, 10][min(lod, 2)], ns = [30, 15, 7][min(lod, 2)], H = half, col = V3(0.0205, 0.0205, 0.0215),
            low = tone == 2 ? V3(0.12, 0.09, 0.062) : V3(0.030, 0.030, 0.032), dz = dash, b = belt
        let sec: [(Float, Float, Float)] = [
            (0.24, -0.37, 0), (0.13, -0.33, 0), (0.075, -0.23, 0), (0.045, -0.155, 0), (0.012, -0.090, 0.10), (-0.006, -0.050, 0.45),
            (0.002, -0.016, 0.95), (0.035, 0.002, 1.0), (0.11, 0.012, 0.75), (screen - dz - 0.12, 0.010, 0.15),
            (screen - dz + 0.10, -0.035, 0)
        ]
        func at(_ x: Float) -> [V3] {
            let u = abs(x) / H, e = u * u * u * u, hood = exp(-pow((x - sx) / 0.165, 4)), mid = exp(-pow(x / 0.17, 4))
            let p = sec.enumerated().map { (i, q) -> V3 in
                V3(
                    x, b + q.1 + 0.058 * hood * q.2 - 0.010 * e,
                    dz + q.0 + 0.060 * e - 0.028 * hood * q.2 - 0.030 * mid * (i < 6 && i > 0 ? 1 : 0))
            }
            return Craft.curve(p, ns).map { q in
                if q.z < dz + 0.10 { return q }
                let f = h.front(abs(x), max(q.y, b + 0.014)).p.z - 0.014
                return V3(q.x, q.y, min(q.z, max(f, dz + 0.10)))
            }
        }
        m.weave((0...nx).map { at(mix(-H, H, Float($0) / Float(nx))) }, .trim, wrap: false, uv: { V2(Float($0) * 0.05, Float($1) * 0.05) })
        { _, j in (Float(j) / Float(ns) < 0.42 ? low : col, 1) }
        if lod >= 2 { return }
        // instruments under the hood, screen in the middle, vents, trim strip, knobs
        m.place(V3(sx, b + 0.005, dz - 0.006), yaw: .pi, pitch: -0.25) { q in
            q.slab(.zero, 0.135, 0.048, 0.02, 0.022, .lens, V3(0.006, 0.007, 0.009))
            if lod == 0 {
                for x in [Float(-0.075), 0.075] { q.ring(V3(x, 0, 0.0008), 0.037, 0.0014, .trim, V3(0.20, 0.20, 0.21), seg: 30) }
            }
        }
        m.place(V3(-0.005, b + 0.022, dz - 0.030), yaw: .pi, pitch: -0.12) { q in
            q.slab(.zero, 0.122, 0.071, 0.010, 0.010, .lens, V3(0.006, 0.0065, 0.008))
            q.slab(V3(0, 0, -0.008), 0.127, 0.076, 0.010, 0.012, .trim, V3(0.012, 0.012, 0.013))
            q.place(V3(0, 0, -0.019), yaw: .pi) { $0.slab(.zero, 0.127, 0.076, 0.002, 0.012, .trim, V3(0.012, 0.012, 0.013)) }
        }
        func face(_ x: Float, _ v: Float) -> (V3, Float) {
            let r = at(x), i = min(Int(v * Float(ns)), ns - 1), p = r[i], q = r[i + 1]
            return (mix3(p, q, v * Float(ns) - Float(i)), atan2(-(q.z - p.z), q.y - p.y))
        }
        if lod == 0 {
            for x in [-H + 0.13, Float(-0.155), 0.155, H - 0.13] {
                let (p, a) = face(x, 0.485)
                m.place(p + V3(0, 0.004, -0.004), yaw: .pi, pitch: -a * 0.6 - 0.05) { q in
                    q.slab(.zero, 0.060, 0.026, 0.010, 0.008, .flat, V3(0.004, 0.004, 0.004))
                    for k in 0..<4 {
                        q.bar(
                            [V3(-0.056, -0.0165 + Float(k) * 0.011, 0.003), V3(0.056, -0.0165 + Float(k) * 0.011, 0.003)], .trim, col * 1.2,
                            e: 3, seg: 6, side: V3(0, 1, 0)
                        ) { _ in V2(0.0014, 0.0045) }
                    }
                    q.bar([V3(0, -0.02, 0.0055), V3(0, 0.02, 0.0055)], .trim, col, e: 3, seg: 6) { _ in V2(0.0035, 0.003) }
                }
            }
            m.bar(
                (0...30).map { i in
                    let (p, _) = face(mix(-H + 0.05, 0.12, Float(i) / 30), 0.395)
                    return p - V3(0, 0, 0.0005)
                }, tone == 2 ? .wood : .alloy, tone == 2 ? V3(0.20, 0.11, 0.05) : V3(0.36, 0.365, 0.38), e: 3.4, seg: 8, side: V3(0, 1, 0)
            ) { _ in V2(0.0085, 0.0030) }
            for x in [Float(-0.065), 0, 0.065] {
                let (p, a) = face(x, 0.30)
                m.place(p, pitch: .pi + .pi / 2 - a) { q in
                    q.turned(
                        .zero, [V2(0.0225, -0.004), V2(0.0215, 0.012), V2(0.0190, 0.0165), V2(0.0004, 0.0165)], 28, .trim,
                        V3(0.028, 0.028, 0.030))
                    q.turned(.zero, [V2(0.0245, -0.002), V2(0.0245, 0.0018), V2(0.0215, 0.0024)], 28, .chrome, V3(0.4, 0.4, 0.42))
                }
            }
        }
        // wheel, column, stalks
        let (hub, tilt) = wheel, ax = V3(0, -sin(tilt), cos(tilt))
        m.place(hub, pitch: tilt) { Cabin.steering($0, lod) }
        m.bar([hub + ax * 0.045, hub + ax * 0.10, hub + ax * 0.24], .trim, col, e: 3.4, seg: lod == 0 ? 14 : 7, side: V3(1, 0, 0)) { t in
            V2(0.046 + 0.018 * t, 0.040 + 0.02 * t)
        }
        if lod == 0 {
            for s in [Float(-1), 1] {
                m.bar(
                    [hub + ax * 0.075, hub + ax * 0.070 + V3(s * 0.09, 0.010, 0), hub + ax * 0.055 + V3(s * 0.165, 0.028, 0)], .trim, col,
                    e: 2.4, seg: 8, side: V3(0, 1, 0)
                ) { t in V2(0.0065 + 0.004 * smooth(0.6, 0.8, t), 0.0060) }
            }
        }
    }

    func build(_ m: Mesh, _ h: Hull, _ lod: Int) {
        let far = lod >= 2, dark = V3(0.0175, 0.0175, 0.0185), carpet = V3(0.018, 0.018, 0.019), z1 = screen + 0.02
        dashboard(m, h, lod)
        for x in [sx, -sx] {
            m.place(V3(x, floor + sit, seat)) { Cabin.seat($0, lod, 0.235, lean: lean, heads: [0], tone: tone, back: back) }
        }
        if let r = rear {
            m.place(V3(0, floor + 0.265, r)) {
                Cabin.seat(
                    $0, lod, half - 0.055, lean: 0.38, heads: far ? [-0.37, 0.37] : [-0.38, 0, 0.38], tone: tone, back: 0.56, bench: true)
            }
        }
        // closed tub: floor, tunnel, walls in front and behind
        // it stays under the bonnet, which falls away to the sides
        m.box(V3(0, floor - 0.02, (z1 + end) / 2), V3(half * 2 + 0.10, 0.04, z1 - end), .flat, carpet)
        let nw = far ? 4 : 14
        for i in 0..<nw {
            let xa = mix(-half - 0.05, half + 0.05, Float(i) / Float(nw)), xb = mix(-half - 0.05, half + 0.05, Float(i + 1) / Float(nw))
            func up(_ x: Float) -> Float { min(belt - wall, h.top(abs(x), z1).p.y - 0.025) }
            m.quad(V3(xb, floor, z1), V3(xa, floor, z1), V3(xa, up(xa), z1), V3(xb, up(xb), z1), .flat, carpet, n: V3(0, 0, -1))
        }
        let top = shelf > 0 ? shelf : belt
        m.quad(
            V3(-half - 0.05, floor, end), V3(half + 0.05, floor, end), V3(half + 0.05, top, end), V3(-half - 0.05, top, end), .flat, carpet,
            n: V3(0, 0, 1))
        if shelf > 0, let r = rear {
            m.box(V3(0, shelf, (r - 0.30 + end) / 2), V3(half * 2 - 0.02, 0.022, r - 0.30 - end), .seat, V3(0.030, 0.030, 0.032))
        }
        if far { return }
        // console, gear lever, hand brake, arm rest
        let zc = seat + 0.30
        m.lay(
            Cabin.pod(V3(0, floor + 0.08, zc - 0.38), V3(0, floor + 0.08, dash + 0.02), lod, 0.42) { q in
                let t = smooth(zc - 0.4, dash, q.z)
                return Solid.box(
                    q - V3(0, floor + 0.09 + 0.05 * t, (zc - 0.38 + dash + 0.04) / 2),
                    V3(0.095, 0.115 + 0.05 * t, (dash + 0.04 - zc + 0.38) / 2 + 0.03), 0.030)
            }, .trim, dark, sides: [1])
        let g = V3(0, floor + 0.245, seat + 0.42)
        m.bar([g, g + V3(0, 0.05, -0.006), g + V3(0, 0.115, -0.014)], .leather, dark, e: 2.2, seg: 10) { t in
            V2(0.030 * (1 - t) + 0.007, 0.034 * (1 - t) + 0.007)
        }
        m.pill(g + V3(0, 0.135, -0.016), V3(0.021, 0.028, 0.021), .trim, dark * 1.3, n: 2.4, seg: 14)
        m.bar(
            [V3(0.045, floor + 0.19, seat + 0.26), V3(0.045, floor + 0.235, seat + 0.14), V3(0.045, floor + 0.265, seat + 0.07)], .leather,
            dark, e: 2.4, seg: 10
        ) { t in V2(0.013 + 0.003 * t, 0.013 + 0.003 * t) }
        m.pill(V3(0, floor + 0.27, seat - 0.03), V3(0.075, 0.035, 0.13), .leather, dark, n: 4, seg: 14)
        // door cards: arm rest, pull, pocket
        for (za, zb) in rear == nil ? [(dash - 0.02, seat - 0.12)] : [(dash - 0.04, seat - 0.12), (seat - 0.36, (rear ?? 0) - 0.02)] {
            let n = lod == 0 ? 14 : 6
            for s in [Float(1), -1] {
                func at(_ y: Float, _ o: Float, _ t: Float) -> V3 {
                    let z = mix(za, zb, t)
                    return V3(s * (h.side(z, y).p.x - o), y, z)
                }
                let y = floor + 0.41
                m.bar(
                    (0...n).map {
                        let t = Float($0) / Float(n)
                        return at(y - 0.03 * smooth(0.55, 0.0, t), 0.085, t)
                    }, .leather, dark * 1.25, e: 3.2, seg: lod == 0 ? 12 : 6, side: V3(0, 1, 0)
                ) { t in V2(0.030, 0.036 * smooth(0, 0.14, min(t, 1 - t) + 0.03)) }
                m.bar(
                    (0...n).map { at(floor + 0.09, 0.075, Float($0) / Float(n)) }, .trim, dark, e: 3.6, seg: lod == 0 ? 12 : 6,
                    side: V3(0, 1, 0)
                ) { t in V2(0.065, 0.030 * smooth(0, 0.10, min(t, 1 - t) + 0.03)) }
                if lod == 0 {
                    let p = at(belt - 0.115, 0.068, 0.10), q = at(belt - 0.115, 0.068, 0.24)
                    m.bar([p, mix3(p, q, 0.5) - V3(s * 0.012, 0, 0), q], .chrome, V3(0.45, 0.45, 0.46), e: 2.6, seg: 8, side: V3(0, 1, 0)) {
                        _ in V2(0.009, 0.004)
                    }
                }
            }
        }
        // mirror on the screen, sun visors, belts
        let zs = h.front(0, roof - 0.075).p
        m.place(zs + V3(0, -0.045, -0.055), pitch: 0.12) { b in
            b.lay(
                Cabin.pod(V3(-0.08, 0, 0), V3(0.08, 0, 0), lod, 0.18) { q in
                    CarForm.smax(Solid.egg(q, V3(0.122, 0.036, 0.026), 3), -0.010 - q.z, 0.004)
                }, .trim, dark, sides: [1])
            b.place(V3(0, 0, -0.0105), yaw: .pi) { $0.slab(.zero, 0.113, 0.029, 0.002, 0.024, .chrome, V3(0.7, 0.71, 0.73)) }
            b.bar([V3(0, 0.01, 0.015), V3(0, 0.030, 0.045)], .trim, dark, e: 2, seg: 8) { _ in V2(0.012, 0.012) }
        }
        let vz = h.front(0.33, roof - 0.075).p.z - 0.085
        for s in [Float(1), -1] {
            let q = h.top(0.33, vz).p, r = h.top(0.33, vz - 0.10).p
            m.place(V3(s * 0.33, q.y - 0.042, vz), pitch: atan2(r.y - q.y, 0.10)) { b in
                b.pill(.zero, V3(0.165, 0.008, 0.066), .trim, V3(0.17, 0.165, 0.155), n: 5, seg: 14)
            }
        }
        for s in [Float(1), -1] {
            for z in [seat - 0.36] {
                let y1 = roof - 0.28, a = V3(s * (h.side(z, y1).p.x - 0.045), y1, z), b = V3(s * (sx + 0.215), floor + 0.20, z + 0.12)
                m.bar([a, b], .seat, V3(0.022, 0.022, 0.023), e: 6, seg: 6, side: V3(0, 0, 1)) { _ in V2(0.023, 0.0010) }
                m.pill(a, V3(0.012, 0.034, 0.022), .trim, dark, n: 4, seg: 10)
            }
        }
    }
}

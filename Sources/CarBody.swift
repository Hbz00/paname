import simd
import Foundation

/// Car bodies grown from a few proportions: a curved wall round the car, bonnet and boot, a glazed cabin, lamps and trim laid on the skin.
struct CarShape {
    var L: Float, W: Float, H: Float, sill: Float, belt: Float
    var top: [(Float, Float)]  // shoulder height along z / half length, rear to front
    var nf: Float = 4.2, nr: Float = 5.5, ns: Float = 5  // squareness of the plan, front and rear
    var nose: Float = 0.12, tail: Float = 0.08, crown: Float = 0.05, tuck: Float = 0.06, lean: Float = 0.07
    var cab: (Float, Float, Float, Float)  // z / half length: rear glass foot, rear roof, front roof, windscreen foot
    var rw: Float, wheelR: Float, wf: Float, wr: Float, pillars: [Float] = [], cargo = false, bus = false, ar: Float = 1.17
    var hl: Float { L / 2 }
    var hw: Float { W / 2 }

    static func of(_ k: Kind) -> CarShape {
        let s = Spec.all[k]!, wf = s.base / 2 + (k == .bus ? 0.4 : 0.05), wr = -s.base / 2
        func S(_ sill: Float, _ belt: Float, _ top: [(Float, Float)], _ cab: (Float, Float, Float, Float), _ rw: Float) -> CarShape {
            CarShape(L: s.L, W: s.W, H: s.H, sill: sill, belt: belt, top: top, cab: cab, rw: rw, wheelR: s.wheelR, wf: wf, wr: wr)
        }
        switch k {
        case .hatch:
            var c = S(
                0.23, 0.90, [(-1, 0.90), (-0.7, 0.93), (0.2, 0.89), (0.5, 0.86), (0.8, 0.78), (1, 0.66)], (-0.93, -0.70, 0.10, 0.55), 0.76)
            c.pillars = [-0.18, -0.70]
            c.nf = 3.4
            c.nr = 4.4
            c.nose = 0.14
            c.tail = 0.06
            return c
        case .sport:
            var c = S(
                0.15, 0.77,
                [(-1, 0.80), (-0.62, 0.86), (-0.35, 0.83), (0.05, 0.77), (0.45, 0.785), (0.62, 0.775), (0.85, 0.64), (1, 0.50)],
                (-0.72, -0.22, 0.05, 0.46), 0.70)
            c.pillars = [-0.26]
            c.nf = 2.9
            c.nr = 4.2
            c.nose = 0.26
            c.tail = 0.10
            c.tuck = 0.09
            c.lean = 0.12
            c.crown = 0.06
            c.ar = 1.09
            return c
        case .van:
            var c = S(0.26, 1.15, [(-1, 1.17), (0.4, 1.15), (0.72, 1.10), (0.88, 0.98), (1, 0.82)], (-0.992, -0.975, 0.46, 0.80), 0.90)
            c.pillars = [0.18]
            c.cargo = true
            c.nf = 4.2
            c.nr = 14
            c.nose = 0.16
            c.tail = 0.02
            c.lean = 0.03
            return c
        case .bus:
            var c = S(0.30, 1.12, [(-1, 1.12), (1, 1.12)], (-0.985, -0.975, 0.955, 0.985), 0.95)
            c.pillars = [-0.70, -0.42, -0.14, 0.14, 0.42, 0.72]
            c.bus = true
            c.nf = 9
            c.nr = 14
            c.ns = 14
            c.nose = 0.03
            c.tail = 0.02
            c.lean = 0.01
            c.tuck = 0.03
            c.crown = 0
            return c
        case .police:
            var c = S(
                0.24, 0.91, [(-1, 0.92), (-0.7, 0.95), (0.2, 0.90), (0.5, 0.88), (0.8, 0.80), (1, 0.68)], (-0.93, -0.68, 0.10, 0.50), 0.77)
            c.pillars = [-0.16, -0.62]
            c.nf = 3.6
            return c
        default:
            var c = S(
                0.22, 0.89, [(-1, 0.86), (-0.88, 0.94), (-0.62, 0.94), (0.2, 0.90), (0.5, 0.87), (0.8, 0.78), (1, 0.64)],
                (-0.74, -0.38, 0.10, 0.47), 0.75)
            c.pillars = [-0.15, -0.55]
            c.nf = 3.5
            c.nr = 4.4
            c.nose = 0.16
            c.tail = 0.10
            return c
        }
    }
    static func curve(_ p: [(Float, Float)], _ x: Float) -> Float {  // monotone enough cubic through the points
        if x <= p[0].0 { return p[0].1 }
        if x >= p[p.count - 1].0 { return p[p.count - 1].1 }
        var i = 0
        while x > p[i + 1].0 { i += 1 }
        func sl(_ k: Int) -> Float {
            k <= 0 || k >= p.count - 1
                ? 0.5 * (p[min(k + 1, p.count - 1)].1 - p[max(k - 1, 0)].1) / max(p[min(k + 1, p.count - 1)].0 - p[max(k - 1, 0)].0, 0.01)
                : (p[k + 1].1 - p[k - 1].1) / (p[k + 1].0 - p[k - 1].0)
        }
        let h = p[i + 1].0 - p[i].0, t = (x - p[i].0) / h, t2 = t * t, t3 = t2 * t
        return (2 * t3 - 3 * t2 + 1) * p[i].1 + (t3 - 2 * t2 + t) * h * sl(i) + (-2 * t3 + 3 * t2) * p[i + 1].1 + (t3 - t2) * h * sl(i + 1)
    }
    func shoulder(_ z: Float) -> Float { CarShape.curve(top, z / hl) }
    /// plan outline: s 0-1 across the front from the centre, 1-2 along the side, 2-3 across the back
    func plan(_ s: Float) -> V2 {
        let kf = pow(0.5, 1 / nf), kr = pow(0.5, 1 / nr)
        if s < 1 {
            let x = max(s, 0) * kf
            return V2(x * hw, hl * pow(1 - pow(x, nf), 1 / nf))
        }
        if s > 2 {
            let x = (3 - min(s, 3)) * kr
            return V2(x * hw, -hl * pow(1 - pow(x, nr), 1 / nr))
        }
        let z = mix(kf, -kr, s - 1), n = z > 0 ? nf : nr
        return V2(hw * pow(1 - pow(abs(z), n), 1 / n), z * hl)
    }
    func sAt(_ z: Float) -> Float {
        let kf = pow(0.5, 1 / nf), kr = pow(0.5, 1 / nr)
        return 1 + (kf - z / hl) / (kf + kr)
    }
    func planN(_ s: Float) -> V2 {
        let a = plan(s - 0.004), b = plan(s + 0.004), t = norm(s < 0.004 ? V2(1, 0) : (s > 2.996 ? V2(-1, 0) : b - a))
        return V2(-t.y, t.x).x < -0.3 ? V2(t.y, -t.x) : V2(-t.y, t.x)
    }
    static let round: Float = 0.055
    /// point on the body side
    func wall(_ s: Float, _ y: Float) -> V3 {
        let p = plan(s), n = planN(s), t = shoulder(p.y), ym = mix(sill, t, 0.46), fr = max(0, n.y), bk = max(0, -n.y)
        var d: Float = 0
        if y < ym {
            let k = (ym - y) / max(ym - sill, 0.01)
            d = tuck * k * k * (1 + fr * 0.7)
        } else {
            let k = (y - ym) / max(t - ym, 0.01)
            d = lean * k * k * (1 - fr) * (1 - bk) + nose * pow(k, 1.6) * fr + tail * pow(k, 1.6) * bk
            if !bus && !cargo { d += 0.012 * smooth(0.55, 0.62, k) * (1 - fr) }
        }
        // flared arches
        for w in [wf, wr] {
            let q = V2(p.y - w, y - wheelR)
            let r = len(q)
            d -= 0.022 * smooth(wheelR * 1.62, wheelR * 1.2, r) * (1 - fr) * (1 - bk)
        }
        let a = clampf((y - (t - CarShape.round)) / CarShape.round, 0, 1)
        d += CarShape.round * (1 - (1 - a * a).squareRoot())
        return V3(p.x - n.x * d, y, p.y - n.y * d)
    }
    func wallN(_ s: Float, _ y: Float) -> V3 {
        let e: Float = 0.004, a = wall(max(s - e, 0), y), b = wall(min(s + e, 3), y), c = wall(s, y - e), d = wall(s, y + e)
        var n = simd_cross(b - a, d - c)
        if s < 0.02 || s > 2.98 { n.x = 0 }
        let p = planN(s)
        if n.x * p.x + n.z * p.y < 0 { n = -n }
        return simd_length(n) > 1e-9 ? simd_normalize(n) : V3(p.x, 0, p.y)
    }
    /// lower edge of the side, cut round the wheels
    func low(_ z: Float) -> Float {
        var y = sill
        for w in [wf, wr] {
            let R = wheelR * ar, q = abs(z - w)
            if q < R { y = max(y, wheelR + (R * R - q * q).squareRoot()) }
        }
        return y
    }
    func deck(_ s: Float, _ k: Float) -> V3 {
        let p = plan(s), e = wall(s, shoulder(p.y))
        return V3(e.x * (1 - k), e.y + crown * (1 - (1 - k) * (1 - k)) * smooth(0, 0.8, e.x / hw), e.z)
    }
    /// cabin outline at height v (0 belt, 1 roof edge): f 0-1 across the windscreen, 1-2 side, 2-3 rear glass
    func cabin(_ f: Float, _ v: Float) -> V3 {
        let zf = mix(cab.3, cab.2, v) * hl, zb = mix(cab.0, cab.1, v) * hl, bow = 0.035 * sin(v * .pi), zc = (zf + zb) / 2,
            hz = (zf - zb) / 2, base = hw * (bus ? 0.985 : (cargo ? 0.955 : 0.90)), hx = mix(base, hw * rw, pow(v, 1.25)),
            n = cargo && f >= 1 ? 13 : ns, k = pow(0.5, 1 / n), nF: Float = bus ? 14 : 3.6, kF = pow(0.5, 1 / nF)
        let y = mix(belt - 0.03, H - 0.075, v)
        let l = bow * (bus ? 0 : 1)
        if f < 1 {
            let x = f * k
            return V3(x * hx, y, zc + (hz + l) * mix(pow(1 - pow(x, n), 1 / n), pow(1 - pow(x * kF / k, nF), 1 / nF), 0.6))
        }
        if f > 2 {
            let x = (3 - f) * k
            return V3(x * hx, y, zc - (hz + l * 0.6) * mix(pow(1 - pow(x, n), 1 / n), pow(1 - pow(x * kF / k, nF), 1 / nF), 0.5))
        }
        let z0 = cabin(0.99999, v), z1 = cabin(2.00001, v), t = f - 1
        let bulge = 0.025 * sin(t * .pi) * (bus ? 0 : 1)
        return V3(mix(z0.x, z1.x, t) + bulge + (hx - z0.x) * pow(sin(t * .pi), 0.35), y, mix(z0.z, z1.z, t))
    }
    func roof(_ f: Float, _ k: Float) -> V3 {
        let e = cabin(f, 1), c = V3(0, 0, (cab.1 + cab.2) / 2 * hl), q = 1 - k
        return V3(e.x * q, H - 0.075 + 0.075 * (1 - pow(q, bus ? 14 : 5)).squareRoot(), mix(c.z, e.z, q))
    }
}

/// grid of points turned into a smooth skin, mirrored left and right
extension Mesh {
    func skin(_ p: [[V3]], _ mats: (Int, Int) -> (M, V3)?, outward c: V3, mirror: Bool = true, uv: Float = 1) {
        let R = p.count, C = p[0].count
        var n = p.map { $0.map { _ in V3(0, 0, 0) } }
        for i in 0..<(R - 1) {
            for j in 0..<(C - 1) {
                var q = simd_cross(p[i + 1][j + 1] - p[i][j], p[i + 1][j] - p[i][j + 1])
                let m = (p[i][j] + p[i + 1][j + 1]) * 0.5
                if simd_dot(q, m - V3(c.x, c.y, c.z == .infinity ? m.z * 0.6 : c.z)) < 0 { q = -q }
                n[i][j] += q
                n[i + 1][j] += q
                n[i + 1][j + 1] += q
                n[i][j + 1] += q
            }
        }
        for s in mirror ? [Float(1), -1] : [1] {
            var ids: [Int: [UInt32]] = [:]
            func id(_ i: Int, _ j: Int, _ m: M, _ col: V3) -> UInt32 {
                let k = m.rawValue * 64 + Int(col.x * 13 + col.y * 29) % 64
                if ids[k] == nil { ids[k] = Array(repeating: .max, count: R * C) }
                let o = ids[k]![i * C + j]
                if o != .max { return o }
                var q = n[i][j]
                if abs(p[i][j].x) < 1e-4 && mirror { q.x = 0 }
                let l = simd_length(q)
                q = l > 1e-10 ? q / l : V3(0, 1, 0)
                let a = add(V3(p[i][j].x * s, p[i][j].y, p[i][j].z), V3(q.x * s, q.y, q.z), V2(p[i][j].z, p[i][j].y) * uv, col)
                ids[k]![i * C + j] = a
                return a
            }
            for i in 0..<(R - 1) {
                for j in 0..<(C - 1) {
                    guard let (m, col) = mats(i, j) else { continue }
                    let a = id(i, j, m, col), b = id(i + 1, j, m, col), cc = id(i + 1, j + 1, m, col), d = id(i, j + 1, m, col)
                    let
                        q =
                            simd_cross(p[i + 1][j] - p[i][j], p[i + 1][j + 1] - p[i][j])
                            + simd_cross(p[i + 1][j + 1] - p[i][j], p[i][j + 1] - p[i][j]),
                        nn = n[i][j] + n[i + 1][j + 1] + n[i + 1][j] + n[i][j + 1]
                    if (simd_dot(q, nn) > 0) == (s > 0) {
                        tri(a, b, cc, m)
                        tri(a, cc, d, m)
                    } else {
                        tri(a, cc, b, m)
                        tri(a, d, cc, m)
                    }
                }
            }
        }
    }
    /// soft-edged box, for seats, mirrors, lamps
    func pill(_ c: V3, _ h: V3, _ m: M, _ col: V3, n e: Float = 4, yaw: Float = 0, pitch: Float = 0, seg: Int = 12) {
        let q = simd_quatf(angle: yaw, axis: V3(0, 1, 0)) * simd_quatf(angle: pitch, axis: V3(1, 0, 0))
        func sp(_ x: Float) -> Float { (x < 0 ? -1 : 1) * pow(abs(x), 2 / e) }
        let rows = seg / 2 + 1
        var ids: [[UInt32]] = []
        for i in 0...rows {
            let b = Float(i) / Float(rows) * .pi - .pi / 2
            ids.append(
                (0...seg).map { j in
                    let a = Float(j) / Float(seg) * 2 * .pi
                    let p = V3(sp(cos(b)) * sp(cos(a)) * h.x, sp(sin(b)) * h.y, sp(cos(b)) * sp(sin(a)) * h.z)
                    let k = V3(p.x / h.x, p.y / h.y, p.z / h.z)
                    var nn = V3(
                        (k.x < 0 ? -1 : 1) * pow(abs(k.x), e - 1) / h.x, (k.y < 0 ? -1 : 1) * pow(abs(k.y), e - 1) / h.y,
                        (k.z < 0 ? -1 : 1) * pow(abs(k.z), e - 1) / h.z)
                    nn = simd_length(nn) > 1e-9 ? simd_normalize(nn) : V3(0, 1, 0)
                    return add(c + q.act(p), q.act(nn), V2(p.x + p.z, p.y), col)
                })
        }
        for i in 0..<rows {
            for j in 0..<seg {
                tri(ids[i][j], ids[i + 1][j], ids[i + 1][j + 1], m)
                tri(ids[i][j], ids[i + 1][j + 1], ids[i][j + 1], m)
            }
        }
    }
    func ring(_ c: V3, _ r: Float, _ t: Float, _ m: M, _ col: V3, seg: Int = 18, tilt: Float = 0) {
        let q = simd_quatf(angle: tilt, axis: V3(1, 0, 0))
        func p(_ a: Float, _ b: Float) -> (V3, V3) {
            let n = V3(cos(a) * cos(b), sin(a) * cos(b), sin(b))
            return (c + q.act(V3(cos(a) * r, sin(a) * r, 0) + n * t), q.act(n))
        }
        var pr: [UInt32] = []
        for i in 0...seg {
            let a = Float(i) / Float(seg) * 2 * .pi
            let row = (0...6).map { j -> UInt32 in
                let (x, n) = p(a, Float(j) / 6 * 2 * .pi)
                return add(x, n, .zero, col)
            }
            if !pr.isEmpty {
                for j in 0..<6 {
                    tri(pr[j], row[j], row[j + 1], m)
                    tri(pr[j], row[j + 1], pr[j + 1], m)
                }
            }
            pr = row
        }
    }
}

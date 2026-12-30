import Foundation
import simd

/// Carved stone for the monuments: walls of cut blocks, cornices with dentils, columns, traceried windows, statues.
extension City {
    /// quad turned so that its front looks along `n`
    private func face(
        _ m: Mesh, _ a: V3, _ b: V3, _ c: V3, _ d: V3, _ n: V3, _ mat: M, _ col: V3,
        _ uv: (V2, V2, V2, V2) = (V2(0, 1), V2(1, 1), V2(1, 0), V2(0, 0))
    ) {
        let w = simd_cross(b - a, d - a) + simd_cross(d - c, b - c)
        if simd_dot(w, n) < 0 { m.quad(a, d, c, b, mat, col, uv: (uv.0, uv.3, uv.2, uv.1)) } else { m.quad(a, b, c, d, mat, col, uv: uv) }
    }
    /// a box that knows what it is: a long flat one becomes a moulded cornice, a big one a wall of cut stone on a plinth
    func block(_ m: Mesh, _ c: V3, _ s: V3, _ mat: M, _ col: V3 = V3(1, 1, 1), yaw: Float = 0) {
        stand(rect(V2(c.x, c.z), s.x, s.z, yaw), c.y - s.y / 2, c.y + s.y / 2)
        let light = col.x + col.y + col.z > 1.2, long = max(s.x, s.z), short = min(s.x, s.z)
        guard mat == .plain || mat == .dressed, light else {
            m.box(c, s, mat, col, yaw: yaw)
            return
        }
        if s.y >= 0.5 && s.y <= 1.7 && long > 8 && short > 2.5 {
            let cs = cos(yaw), sn = sin(yaw), y0 = c.y - s.y * 0.5
            func at(_ x: Float, _ y: Float, _ z: Float) -> V3 { V3(c.x + x * cs + z * sn, y, c.z - x * sn + z * cs) }
            let h = s.y
            m.box(at(0, y0 + h * 0.14, 0), V3(s.x - 0.75, h * 0.28, s.z - 0.75), .plain, col * 0.98, yaw: yaw)
            m.box(at(0, y0 + h * 0.39, 0), V3(s.x - 0.50, h * 0.22, s.z - 0.50), .plain, col * 0.94, yaw: yaw)
            m.box(at(0, y0 + h * 0.66, 0), V3(s.x - 0.12, h * 0.32, s.z - 0.12), .plain, col, yaw: yaw)
            m.box(at(0, y0 + h * 0.91, 0), V3(s.x + 0.06, h * 0.18, s.z + 0.06), .plain, col * 1.03, yaw: yaw)
            for (L, D, turn) in [(s.x, s.z, false), (s.z, s.x, true)] {
                let n = min(70, Int((L - 0.6) / 0.62))
                if n < 3 { continue }
                for k in 0..<n {
                    let u = -L * 0.5 + 0.45 + (L - 0.9) * Float(k) / Float(n - 1)
                    for sd in [Float(-1), 1] {
                        let w = sd * (D * 0.5 - 0.17)
                        m.box(
                            turn ? at(w, y0 + h * 0.40, u) : at(u, y0 + h * 0.40, w),
                            turn ? V3(0.24, h * 0.20, 0.30) : V3(0.30, h * 0.20, 0.24), .plain, col, yaw: yaw)
                    }
                }
            }
        } else if s.y > 3.2 && short > 2.2 {
            m.box(c, s, .dressed, col, yaw: yaw)
            if s.y > 8 && c.y - s.y * 0.5 < 3 {
                pier(m, V3(c.x, c.y - s.y * 0.5 + 0.55, c.z), V3(s.x + 0.07, 1.1, s.z + 0.07), .plain, col * 0.95, yaw: yaw)
            }
        } else {
            m.box(c, s, mat, col, yaw: yaw)
        }
    }
    /// tall slim cylinders are columns: base, swelling shaft, leafy capital
    func shaft(_ m: Mesh, _ c: V3, _ r: Float, _ h: Float, _ seg: Int, _ mat: M, _ col: V3, r2: Float? = nil) {
        stand(
            (0..<(r > 2 ? 20 : 8)).map {
                let a = Float($0) / (r > 2 ? 10 : 4) * .pi
                return V2(c.x, c.z) + V2(cos(a), sin(a)) * r * (h / r > 9 && r < 1.8 ? 1.42 : 1.02)
            }, c.y, c.y + h)
        guard mat == .plain, col.x > 0.5, h / r > 9, r < 1.8 else {
            m.cyl(c, r, h, seg, mat == .plain && r > 3 && col.x > 0.5 ? .dressed : mat, col, r2: r2)
            return
        }
        let t = r2 ?? r * 0.86, b = r * 0.55, k = r * 1.75
        m.box(c + V3(0, b * 0.25, 0), V3(r * 2.7, b * 0.5, r * 2.7), .plain, col)
        var p: [V2] = [
            V2(r * 1.32, b * 0.5), V2(r * 1.36, b * 0.72), V2(r * 1.22, b * 0.95), V2(r * 1.10, b * 1.05), V2(r * 1.14, b * 1.25),
            V2(r * 1.02, b * 1.45)
        ]
        for i in 0...6 {
            let q = Float(i) / 6
            p.append(V2(mix(r, t, q) + sin(q * .pi) * r * 0.025, mix(b * 1.5, h - k, q)))
        }
        p += [
            V2(t * 1.10, h - k), V2(t * 1.10, h - k * 0.94), V2(t * 1.0, h - k * 0.90), V2(t * 1.04, h - k * 0.55),
            V2(t * 1.20, h - k * 0.30), V2(t * 1.42, h - k * 0.14)
        ]
        m.lathe(c, p, max(seg, 18), .plain, col)
        for (tier, n) in [(0, 8), (1, 8)] {
            for i in 0..<n {
                let a = (Float(i) + Float(tier) * 0.5) / Float(n) * 2 * .pi, d = V3(cos(a), 0, sin(a)),
                    y = h - k * (tier == 0 ? 0.88 : 0.58), lh = k * 0.40, e = V3(-d.z, 0, d.x) * (t * 0.30),
                    q0 = c + V3(0, y, 0) + d * t * 1.02, q1 = q0 + V3(0, lh * 0.75, 0) + d * t * 0.12,
                    q2 = q0 + V3(0, lh, 0) + d * t * 0.42, q3 = q0 + V3(0, lh * 0.74, 0) + d * t * 0.52
                face(m, q0 - e, q0 + e, q1 + e, q1 - e, d, .plain, col * 0.96)
                face(m, q1 - e, q1 + e, q2 + e * 0.8, q2 - e * 0.8, d + V3(0, -0.5, 0), .plain, col)
                face(m, q2 - e * 0.8, q2 + e * 0.8, q3 + e * 0.3, q3 - e * 0.3, d, .plain, col)
            }
        }
        m.box(c + V3(0, h - k * 0.07, 0), V3(t * 3.0, k * 0.14, t * 3.0), .plain, col)
    }
    /// opening outline in (along, up): straight sides, then a round, pointed or flat head
    private func outline(_ w: Float, _ h: Float, _ pointed: Bool, grow: Float = 0) -> [V2] {
        let a = w * 0.5 + grow
        if !pointed { return [V2(-a, 0), V2(-a, h + grow), V2(a, h + grow), V2(a, 0)] }
        var o = [V2(-a, 0)]
        let R = w * 1.02 + grow, cx = R - a
        let top = acos(clampf(cx / R, -1, 1))
        for i in 0...7 {
            let t = top * Float(i) / 7
            o.append(V2(cx - R * cos(t), h + R * sin(t)))
        }
        for i in (0..<7).reversed() {
            let t = top * Float(i) / 7
            o.append(V2(R * cos(t) - cx, h + R * sin(t)))
        }
        o.append(V2(a, 0))
        return o
    }
    /// moulding that follows an outline; steps are (distance from the opening, projection from the wall)
    private func mould(
        _ m: Mesh, _ P: (Float, Float, Float) -> V3, _ out: V3, _ w: Float, _ h: Float, _ pointed: Bool, _ pr: [V2], _ mat: M, _ c: V3
    ) {
        for j in 0..<(pr.count - 1) {
            let A = outline(w, h, pointed, grow: pr[j].x), B = outline(w, h, pointed, grow: pr[j + 1].x), mid = V2(0, h * 0.6)
            for i in 0..<(A.count - 1) {
                let k = (A[i] + A[i + 1]) * 0.5, d = norm(k - mid), dp = pr[j + 1].y - pr[j].y, dx = pr[j + 1].x - pr[j].x,
                    side = P(d.x, d.y, 0) - P(0, 0, 0)
                let n = out * dx - side * dp * (1)
                face(
                    m, P(A[i].x, A[i].y, pr[j].y), P(A[i + 1].x, A[i + 1].y, pr[j].y), P(B[i + 1].x, B[i + 1].y, pr[j + 1].y),
                    P(B[i].x, B[i].y, pr[j + 1].y), n, mat, c)
            }
        }
    }
    private func fill(_ m: Mesh, _ P: (Float, Float, Float) -> V3, _ out: V3, _ o: [V2], _ d: Float, _ mat: M, _ c: V3, _ k: Float = 1) {
        let ids = o.map { m.add(P($0.x, $0.y, d), out, $0 * k, c) }
        let ci = m.add(P(0, o.map(\.y).max()! * 0.55, d), out, V2(0, o.map(\.y).max()! * 0.55) * k, c)
        for i in 0..<o.count {
            let j = (i + 1) % o.count
            let a = P(o[i].x, o[i].y, d), b = P(o[j].x, o[j].y, d), q = P(0, o.map(\.y).max()! * 0.55, d)
            if simd_dot(simd_cross(a - q, b - q), out) > 0 { m.tri(ci, ids[i], ids[j], mat) } else { m.tri(ci, ids[j], ids[i], mat) }
        }
    }
    func windowsRow(
        _ m: Mesh, _ a: V2, _ b: V2, _ y: Float, _ w: Float, _ h: Float, _ n: Int, out: V2, pointed: Bool = false,
        col c: V3 = V3(0.10, 0.12, 0.16), frame: V3 = V3(0.80, 0.75, 0.66)
    ) {
        let t = norm(b - a), o3 = V3(out.x, 0, out.y), door = c.x > c.z * 2
        for i in 0..<n {
            let p = mix2(a, b, (Float(i) + 0.5) / Float(n))
            func P(_ x: Float, _ u: Float, _ d: Float) -> V3 { v3(p + t * x + out * d, y + u) }
            let f = clampf(w * 0.11, 0.10, 0.30), d = clampf(w * 0.16, 0.14, 0.42)
            stand([V2(-1, -0.1), V2(1, -0.1), V2(1, 1), V2(-1, 1)].map { p + t * ($0.x * (w / 2 + f * 1.8)) + out * ($0.y * d) }, y, y + h)
            mould(
                m, P, o3, w, h, pointed,
                [
                    V2(0, 0.03), V2(0, d * 0.7), V2(f * 0.45, d * 0.8), V2(f * 0.5, d), V2(f, d), V2(f * 1.05, d * 0.55),
                    V2(f * 1.7, d * 0.5), V2(f * 1.75, 0)
                ], .plain, frame)
            if !door {
                pier(
                    m, P(0, -0.10, d * 0.6), V3(abs(t.x) > 0.7 ? w + f * 4 : d * 1.5, 0.2, abs(t.x) > 0.7 ? d * 1.5 : w + f * 4), .plain,
                    frame, yaw: abs(t.x) > 0.7 ? -atan2(t.y, t.x) : .pi / 2 - atan2(t.y, t.x) + .pi / 2 * 0)
            }
            if door {
                fill(m, P, o3, outline(w, h, pointed), 0.05, .boards, V3(0.20, 0.10, 0.055))
                m.beam(P(0, 0, 0.09), P(0, h, 0.09), 0.09, .iron, V3(0.03, 0.03, 0.03))
                for q in stride(from: Float(0.5), to: h, by: 1.15) {
                    for s in [Float(-1), 1] {
                        m.beam(P(s * w * 0.48, q, 0.08), P(s * w * 0.10, q, 0.08), 0.07, .iron, V3(0.03, 0.03, 0.032))
                    }
                }
            } else if pointed {
                fill(m, P, o3, outline(w, h, true), 0.05, .vitrail, V3(1, 1, 1), 0.5)
                let bar = clampf(w * 0.055, 0.06, 0.16)
                if w > 1.25 {
                    m.beam(P(0, 0, 0.12), P(0, h + w * 0.05, 0.12), bar, .plain, frame)
                    for s in [Float(-1), 1] {
                        let ow = w * 0.5, oo = outline(ow, h - w * 0.10, true).dropFirst().dropLast()
                        let q = Array(oo)
                        for k in 0..<(q.count - 1) {
                            m.beam(
                                P(q[k].x + s * w * 0.25, q[k].y, 0.12), P(q[k + 1].x + s * w * 0.25, q[k + 1].y, 0.12), bar * 0.9, .plain,
                                frame)
                        }
                    }
                    let R = w * 0.19, cy = h + w * 0.47
                    for k in 0..<10 {
                        let a0 = Float(k) / 10 * 2 * .pi, a1 = Float(k + 1) / 10 * 2 * .pi
                        m.beam(P(cos(a0) * R, cy + sin(a0) * R, 0.12), P(cos(a1) * R, cy + sin(a1) * R, 0.12), bar * 0.9, .plain, frame)
                    }
                }
                for q in stride(from: Float(0.9), to: h, by: 0.9) {
                    m.beam(P(-w * 0.5, q, 0.08), P(w * 0.5, q, 0.08), 0.035, .iron, V3(0.03, 0.03, 0.03))
                }
            } else {
                fill(m, P, o3, outline(w, h, false), 0.05, .glassWin, c * 0.4)
                let wd = V3(0.62, 0.61, 0.57)
                m.beam(P(0, 0, 0.09), P(0, h, 0.09), 0.10, .plain, wd)
                for s in [Float(-0.5), 0.5] { m.beam(P(s * w * 0.95, 0, 0.09), P(s * w * 0.95, h, 0.09), 0.08, .plain, wd) }
                let r = max(2, Int(h / 0.9))
                for k in 0...r {
                    m.beam(
                        P(-w * 0.5, h * Float(k) / Float(r), 0.08), P(w * 0.5, h * Float(k) / Float(r), 0.08),
                        k == 0 || k == r ? 0.10 : 0.045, .plain, wd)
                }
                m.beam(P(-w * 0.5 - f * 2.2, h + f * 2.4, d * 0.5), P(w * 0.5 + f * 2.2, h + f * 2.4, d * 0.5), d * 1.1, .plain, frame)
            }
        }
    }
    /// great round window: stepped ring, petals and leaded glass
    func rose(_ m: Mesh, _ f: V2, _ out: V2, _ r: V2, _ y: Float, _ R: Float, _ c: V3, petals: Int = 12) {
        let o3 = V3(out.x, 0, out.y)
        func P(_ a: Float, _ q: Float, _ d: Float) -> V3 { v3(f + out * d + r * (cos(a) * q), y + sin(a) * q) }
        let N = 48
        for i in 0..<N {
            let a = Float(i) / Float(N) * 2 * .pi, b = Float(i + 1) / Float(N) * 2 * .pi, md = P((a + b) / 2, 1, 0) - P(0, 0, 0)
            for (q0, d0, q1, d1) in [
                (R, 0.06, R, 0.5), (R, 0.5, R * 1.06, 0.62), (R * 1.06, 0.62, R * 1.13, 0.62), (R * 1.13, 0.62, R * 1.15, 0.35),
                (R * 1.15, 0.35, R * 1.22, 0.30), (R * 1.22, 0.30, R * 1.23, 0)
            ] as [(Float, Float, Float, Float)] {
                face(m, P(a, q0, d0), P(b, q0, d0), P(b, q1, d1), P(a, q1, d1), o3 * (q1 - q0) + md * (d0 - d1), .plain, c)
            }
            face(
                m, P(a, 0.001, 0.07), P(b, 0.001, 0.07), P(b, R, 0.07), P(a, R, 0.07), o3, .vitrail, V3(1, 1, 1),
                (V2(0, 0), V2(0, 0), V2(cos(b), sin(b)) * R * 0.5, V2(cos(a), sin(a)) * R * 0.5))
        }
        func ring(_ cx: Float, _ cy: Float, _ q: Float, _ t: Float, _ n: Int) {
            func Q(_ a: Float) -> V3 { v3(f + out * 0.2 + r * (cx + cos(a) * q), y + cy + sin(a) * q) }
            for i in 0..<n { m.beam(Q(Float(i) / Float(n) * 2 * .pi), Q(Float(i + 1) / Float(n) * 2 * .pi), t, .plain, c) }
        }
        ring(0, 0, R * 0.20, 0.20, 16)
        ring(0, 0, R * 0.56, 0.12, 28)
        for k in 0..<petals {
            let a = Float(k) / Float(petals) * 2 * .pi, h = a + .pi / Float(petals)
            m.beam(P(a, R * 0.20, 0.2), P(a, R * 0.60, 0.2), 0.13, .plain, c)
            m.beam(P(h, R * 0.56, 0.2), P(h, R * 0.72, 0.2), 0.10, .plain, c)
            m.beam(P(a, R * 0.60, 0.2), P(a, R, 0.2), 0.12, .plain, c)
            ring(cos(h) * R * 0.84, sin(h) * R * 0.84, R * 0.15, 0.09, 10)
            ring(cos(h) * R * 0.44, sin(h) * R * 0.44, R * 0.095, 0.07, 8)
        }
    }
    /// robed human figures, carved once and repeated
    func statue(_ m: Mesh, _ p: V3, _ h: Float, _ mat: M, _ c: V3, yaw: Float? = nil, pose: Int? = nil) {
        let k = (pose ?? abs(Int(p.x * 7 + p.z * 13))) % 4, key = k * 100 + mat.rawValue
        let id: Int
        if let q = figures[key] {
            id = q
        } else {
            id = world.add(Model(lods: Carving.done(k).map { Carving.cast($0, mat) }, dist: [45, 420], shadow: 120))
            figures[key] = id
        }
        place(id, p, yaw ?? look.r(0, 6.28), scale: V3(1, 1, 1) * (h / 1.9), tint: c)
    }
}

/// The statues: four poses, each near and far. They are carved beside everything else from the first moment of loading, in no particular stuff; the stone or the gilding comes when one is put up.
enum Carving {
    private static let group = DispatchGroup(), lock = NSLock()
    private static var made: [Int: Mesh] = [:]
    static func begin() {
        for k in 0..<4 {
            for l in 0..<2 {
                DispatchQueue.global(qos: .userInitiated).async(group: group) {
                    let m = figure(k, l == 0 ? 0.021 : 0.045, l + 1)
                    lock.lock()
                    made[k * 2 + l] = m
                    lock.unlock()
                }
            }
        }
    }
    static func done(_ k: Int) -> [Mesh] {
        guard group.wait(timeout: .now() + 120) == .success else { GPU.stop("carving timed out") }
        lock.lock()
        defer { lock.unlock() }
        return [made[k * 2]!, made[k * 2 + 1]!]
    }
    static func clear() {
        guard group.wait(timeout: .now() + 120) == .success else { GPU.stop("carving timed out") }
        made = [:]
    }
    /// the same figure in another stuff
    static func cast(_ m: Mesh, _ mat: M) -> Geo {
        let q = Mesh()
        q.v = m.v
        q.idx[mat.rawValue] = m.idx[M.plain.rawValue]
        return q.geo()!
    }
    static func figure(_ pose: Int, _ cell: Float, _ lod: Int) -> Mesh {
        var l = Look()
        l.skirt = true
        l.longHair = pose % 2 == 0
        l.style = pose % 2 == 0 ? 3 : 1
        l.build = 1.06
        let (a, sk) = Sculptor(l).build(lod), m = Mesh()
        m.tint = 1
        let turn: (Float, Float) = [(2.35, 0.1), (0.15, 0.15), (1.2, 0.25), (0.3, 1.9)][pose],
            bend: (Float, Float) = [(0, 0.5), (0.9, 0.7), (0.2, 0.4), (0.8, 0.1)][pose]
        for (i, x) in a.v.enumerated() {
            var p = V3(x.px, x.py, x.pz), n = V3(x.nx, x.ny, x.nz), wl: Float = 0, wr: Float = 0, fl: Float = 0, fr: Float = 0
            for j in 0..<4 {
                let b = sk[i * 8 + j], w = Float(sk[i * 8 + 4 + j]) / 255
                if b == 3 || b == 4 { wl += w }
                if b == 5 || b == 6 { wr += w }
                if b == 4 { fl += w }
                if b == 6 { fr += w }
            }
            for (w, f, s, an, be) in [(wl, fl, Float(1), turn.0, bend.0), (wr, fr, -1, turn.1, bend.1)] where w > 0.01 {
                let el = V3(0.235 * s, 1.15, 0), sh = V3(0.19 * s, 1.42, 0)
                if f > 0.01 {
                    let q = simd_quatf(angle: -be * f, axis: V3(1, 0, 0))
                    p = el + q.act(p - el)
                    n = q.act(n)
                }
                let q = simd_quatf(angle: an * w * s, axis: V3(0, 0, 1))
                p = sh + q.act(p - sh)
                n = q.act(n)
            }
            m.ao = x.a
            _ = m.add(p + V3(0, 0.10, 0), n, V2(p.x, p.y), V3(1, 1, 1))
        }
        for ix in a.idx {
            var k = 0
            while k + 2 < ix.count {
                m.tri(ix[k], ix[k + 1], ix[k + 2], .plain)
                k += 3
            }
        }
        let sd = Float(pose) * 1.7
        let r = Field.mesh(
            { p in
                let y = clampf(p.y / 1.12, 0, 1), an = atan2(p.x, p.z), rr = mix(0.285, 0.165, pow(y, 0.55)),
                    fold = sin(an * 9 + sd + y * 2.2) * 0.020 + sin(an * 15 - y * 3 + sd * 2) * 0.008
                let d = simd_length(V2(p.x, p.z * 1.22)) - rr - fold * (1.1 - y * 0.7), q = p - V3(0, 1.0, 0)
                let sash = abs(simd_dot(q, simd_normalize(V3(0.55, 1, 0.1)))) - 0.07
                return max(min(d, max(d - 0.018, sash)) * 0.8, max(p.y - 1.16, 0.0 - p.y))
            }, V3(-0.36, -0.04, -0.34), V3(0.36, 1.22, 0.34), cell)
        let base = UInt32(m.v.count)
        for i in r.p.indices {
            m.ao = r.ao[i]
            _ = m.add(r.p[i] + V3(0, 0.10, 0), r.n[i], .zero, V3(1, 1, 1))
        }
        var k = 0
        while k < r.i.count {
            m.tri(base + r.i[k], base + r.i[k + 1], base + r.i[k + 2], .plain)
            k += 3
        }
        m.ao = 1
        m.box(V3(0, 0.05, 0), V3(0.62, 0.10, 0.56), .plain)
        return m
    }
}

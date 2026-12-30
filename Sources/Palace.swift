import Foundation
import simd

/// The survey gives the courtyard walls as well as the perimeter. Keep both, even behind the gate.
enum Palace {
    private static let stone = V3(0.89, 0.813, 0.68), shadow = V3(0.48, 0.411, 0.335)
    private static let slate = V3(0.32, 0.39, 0.49), lead = V3(0.165, 0.197, 0.234), gilt = V3(0.98, 0.63, 0.19)
    private static let glass = V3(0.053, 0.087, 0.11)
    static func height(_ h: PlanHouse) -> Int? {
        guard let flags = h.more?.flags, flags & PlanMore.monument != 0, let p = h.rings.first?.first, (1110000...1420000).contains(p.x),
            (765000...932000).contains(p.y)
        else { return nil }
        switch h.id {
        // The earlier cut uses the same number for a different survey.
        case 105921 where h.tall == 2163: return 2140
        case 126519: return 1110
        case 77560: return 1290
        default: return nil
        }
    }

    private static let openings = [V2(1.35, 5.21), V2(8.49, 5.49), V2(16.04, 2.91)]

    /// A bay is four metres wide, with its front towards +z. The two windows share a pier with the next pair.
    static func bay(_ m: Mesh, _ l: Int) {
        let s = Monument.Site(m: m, o: .zero, u: V2(1, 0), g: 0, near: l == 0)
        func block(_ x: Float, _ y: Float, _ w: Float, _ h: Float, _ z: Float, _ d: Float, _ c: V3) {
            m.box(V3(x, y, z), V3(w, h, d), .plain, c)
        }
        func face(_ x: Float, _ y: Float, _ w: Float, _ h: Float, _ z: Float, _ c: V3, _ mat: M = .plain) {
            m.wall(V2(x - w / 2, z), V2(x + w / 2, z), y, y, y + h, y + h, out: V2(0, 1), mat, c)
        }
        if l < 2 {
            for k in 0..<(l == 0 ? 32 : 12) {
                let y = Float(k) * 0.61
                let c = stone * (k % 3 == 0 ? 0.97 : 1)
                if l == 0 { s.face(V2(-2, 0.036), V2(2, 0.036), V2(0, 1), y, y + 0.59, .ashlar, c) }
                face(0, y, 4, 0.052, 0.043, shadow * 0.74)
                for sign in [Float(-1), 1] {
                    let w: Float = k < 12 ? 0.91 : k % 2 == 0 ? 1.11 : 0.83
                    let x = (2 - w * 0.5) * sign
                    if l == 0 {
                        block(x, y + 0.32, w, 0.54, 0.111, k < 12 ? 0.28 : 0.132, c)
                    } else {
                        face(x, y + 0.054, w, 0.54, 0.25, c)
                    }
                }
            }
        }
        for (i, p) in openings.enumerated() {
            let y = p.x, h = p.y, w: Float = i == 2 ? 1.52 : 1.83
            let r = w / 2, spring = i == 0 ? h - r : h
            // Keep the opening in front of the survey wall. The reveal runs from 0.14 to 0.37.
            let z: Float = 0.14, lip: Float = 0.37
            func point(_ x: Float, _ dy: Float, _ depth: Float) -> V3 { V3(x, y + dy, depth) }
            func uv(_ x: Float, _ dy: Float) -> V2 { V2(x / w + 0.5, Float(i * 2) + dy / h) }
            let top = l == 2 ? h : spring
            m.dirt = 1
            m.quad(
                point(-r, 0, z), point(r, 0, z), point(r, top, z), point(-r, top, z), .glassWin, glass,
                uv: (uv(-r, 0), uv(r, 0), uv(r, top), uv(-r, top)))
            m.dirt = 0
            if l == 2 {
                face(0, y + h + 0.45, 4, 0.29, 0.17, shadow)
                continue
            }
            for sign: Float in [-1, 1] {
                let x = sign * r
                m.quad(point(x, 0, z), point(x, 0, lip), point(x, spring, lip), point(x, spring, z), .plain, shadow, n: V3(-sign, 0, 0))
                if l == 0 {
                    block(x + sign * 0.108, y + spring / 2, 0.216, spring, 0.19, 0.36, stone)
                } else {
                    face(x + sign * 0.108, y, 0.216, spring, lip, stone)
                }
            }
            if i == 0 {
                let count = l == 0 ? 14 : 8
                for j in 0..<count {
                    let a = Float(j) * .pi / Float(count), b = Float(j + 1) * .pi / Float(count)
                    func arch(_ angle: Float, _ radius: Float, _ depth: Float) -> V3 {
                        point(radius * cos(angle), spring + radius * sin(angle), depth)
                    }
                    let q = arch(a, r, lip), t = arch(b, r, lip)
                    let c = j % 2 == 0 ? stone : stone * 0.9
                    m.quad(q, arch(a, r + 0.216, lip), arch(b, r + 0.216, lip), t, .plain, c)
                    let p0 = arch(a, r, z), p1 = arch(b, r, z)
                    m.quad(p0, q, t, p1, .plain, shadow)
                    m.dirt = 1
                    let centre = m.add(point(0, spring, z), V3(0, 0, 1), uv(0, spring), glass)
                    let left = m.add(p0, V3(0, 0, 1), uv(p0.x, p0.y - y), glass)
                    let right = m.add(p1, V3(0, 0, 1), uv(p1.x, p1.y - y), glass)
                    m.tri(centre, left, right, .glassWin)
                    m.dirt = 0
                }
                block(0, y + h + 0.08, 0.39, 0.47, 0.31, 0.32, stone)
            } else {
                block(0, y + h + 0.12, w + 0.56, 0.24, 0.22, 0.32, stone)
            }
            block(0, y - 0.075, w + 0.52, 0.15, 0.24, 0.46, stone)
            if l == 0 {
                let paint = V3(0.43, 0.39, 0.31)
                for j in -2...2 {
                    let x = Float(j) * (r - 0.037) * 0.5
                    let height = spring + (i == 0 ? sqrt(max(0, r * r - x * x)) : 0)
                    block(x, y + height / 2, j % 2 == 0 ? 0.073 : 0.035, height, 0.163, 0.058, paint)
                }
                let panes = i == 2 ? 5 : 9
                for k in 1..<panes {
                    let dh = Float(k) * h / Float(panes)
                    let reach = sqrt(max(0, r * r - pow(max(0, dh - spring), 2)))
                    block(0, y + dh, 2 * reach, k % 3 == 0 ? 0.077 : 0.035, 0.157, 0.042, paint)
                }
                s.band(V2(-1.21, 0), V2(1.21, 0), V2(0, 1), y - 0.33, 0.43, 0.17)
                if i == 1 {
                    for sign in [Float(-1), 1] {
                        m.beam(V3(1.35 * sign, y + h + 0.25, 0.34), V3(0, y + h + 0.91, 0.34), 0.17, .dressed, stone)
                    }
                }
            }
        }
        if l == 2 {
            face(0, 19.94, 4, 0.82, 0.18, shadow)
            face(0, 20.76, 4, 0.23, 0.25, stone)
            return
        }
        for x: Float in [-1.66, 1.66] {
            block(x, 11.31, 0.465, 7.15, 0.17, 0.38, stone)
            if l == 0 {
                for y: Float in [7.99, 14.61] {
                    block(x, y, 0.62, 0.32, 0.21, 0.47, stone)
                    block(x, y + 0.19, 0.67, 0.09, 0.23, 0.52, stone)
                }
            }
        }
        for y: Float in [0.62, 7.1, 14.94, 19.29] {
            s.band(V2(-2, 0), V2(2, 0), V2(0, 1), y, 0.54, 0.45)
            if l == 0 { block(0, y - 0.08, 4, 0.117, 0.17, 0.35, shadow) }
        }
        block(0, 20.89, 4, 0.2, 0.29, 0.56, stone)
        block(1.8, 20.32, 0.39, 1.13, 0.33, 0.45, stone)
        if l == 0 {
            for j in 0..<8 {
                let x = Float(j) * 0.45 - 1.57
                m.lathe(
                    V3(x, 19.73, 0.37), [V2(0.145, 0), V2(0.079, 0.16), V2(0.148, 0.4), V2(0.071, 0.82), V2(0.14, 1.09)], 7, .plain, stone)
            }
        } else {
            face(0, 19.74, 4, 1.03, 0.14, shadow)
            for j in 0..<8 { face(Float(j) * 0.45 - 1.57, 19.74, 0.185, 1.08, 0.36, stone) }
        }
    }

    static func shutters(_ m: Mesh, _ l: Int) {
        let paint = V3(0.175, 0.194, 0.162)
        for sign: Float in [-1, 1] {
            let yaw = sign < 0 ? Float(0.31) : -0.14
            let axis = V3(cos(yaw), 0, -sin(yaw)), out = V3(-axis.z, 0, axis.x)
            let hinge = V3(sign * 0.795, 0, 0.405)
            func point(_ x: Float, _ y: Float, _ z: Float) -> V3 { hinge + axis * (sign * x) + out * z + V3(0, y, 0) }
            if l == 2 {
                m.quad(point(0, 0, 0), point(0.74, 0, 0), point(0.74, 2.91, 0), point(0, 2.91, 0), .wood, paint, n: out)
                continue
            }
            m.box(point(0.37, 1.455, 0), V3(0.74, 2.91, 0.052), .wood, paint * 0.44, yaw: yaw)
            for x: Float in [0.044, 0.696] {
                m.box(point(x, 1.455, 0.03), V3(0.088, 2.91, 0.05), .wood, paint, yaw: yaw)
            }
            for y: Float in [0.06, 1.26, 2.85] {
                m.box(point(0.37, y, 0.03), V3(0.65, 0.12, 0.05), .wood, paint, yaw: yaw)
            }
            let count = l == 0 ? 42 : 16
            for i in 0..<count {
                let a = Float(i) * 2.91 / Float(count), b = a + 2.56 / Float(count)
                m.quad(point(0.085, a, 0.047), point(0.655, a, 0.047), point(0.655, b, 0.027), point(0.085, b, 0.027), .wood, paint, n: out)
            }
        }
    }

    static func bays(_ h: PlanHouse, _ local: (MM) -> V2, _ put: (V2, Float, Float, V3) -> Void) {
        guard let cm = height(h) else { return }
        let g = Float(h.base) / 100, scale = Float(cm) / 2140
        func row(_ a: V2, _ b: V2, _ out: V2) {
            let w = dist(a, b)
            guard w > 2.42 else { return }
            let n = max(1, Int((w / 4.06).rounded()))
            for j in 0..<n {
                let p = mix2(a, b, (Float(j) + 0.5) / Float(n))
                put(p, g, headingOf(out), V3(w / Float(n) / 4, scale, 1))
            }
        }
        for (k, ring) in h.rings.enumerated() {
            let r = ring.map(local)
            for i in r.indices {
                let a = r[i], b = r[(i + 1) % r.count], o = -perp(norm(b - a))
                if h.sides[k][i].kind == .party { continue }
                row(a, b, o)
            }
        }
        if h.id == 105921 {
            let u = norm(V2(1, 0.045))
            let front = local(MM(1365550, 916770))
            row(front - u * 8.3, front + u * 8.3, perp(u))
            for x in [Float(1335.16), 1408.8] {
                let p = local(MM(Int(x * 1000), x < 1400 ? 773380 : 776900))
                row(p - u * 7.83, p + u * 7.83, -perp(u))
            }
        }
    }

    static func draw(_ m: Mesh, _ h: PlanHouse, _ local: (MM) -> V2, near: Bool) {
        guard let tall = height(h) else { return }
        let g = Float(h.base) / 100, e = g + Float(tall) / 100
        func site(_ x: Float, _ z: Float, _ tilt: Float = 0.045) -> Monument.Site {
            Monument.Site(m: m, o: local(MM(Int(x * 1000), Int(z * 1000))), u: norm(V2(1, tilt)), g: g, near: near)
        }
        if !near {
            bays(h, local) { p, y, yaw, size in
                let a = headingVec(yaw), u = perp(a) * size.x
                m.dirt = 1
                for (i, f) in openings.enumerated() {
                    let b = y + f.x * size.y, t = b + f.y * size.y
                    let v = Float(i * 2), x = u * (i == 2 ? 0.76 : 0.915)
                    m.wall(p - x + a * 0.14, p + x + a * 0.14, b, b, t, t, out: a, .glassWin, glass, v0: v, v1: v + 1)
                }
                m.dirt = 0
            }
        }
        // A hipped roof with a short ridge, raised lead seams and tall paired flues.
        func roof(_ s: Monument.Site, _ w: Float, _ d: Float, _ rise: Float, _ stacks: Bool, gallery: Bool = false) {
            let a = w / 2, b = d / 2
            let u = max(a - b * 0.62, a * 0.26), v = max(b - a * 0.62, b * 0.26)
            s.box(-a, a, -b, b, e - 0.51, e + 0.06, .dressed, stone)
            s.cornice(-a, a, -b, b, e - 0.53, [V2(0, 0), V2(0.36, 0.25), V2(0.36, 0.51), V2(0, 0.64)], stone)
            let corners = [V2(-1, -1), V2(1, -1), V2(1, 1), V2(-1, 1)]
            func point(_ i: Int, _ top: Bool) -> V3 {
                let p = corners[i % 4] * (top ? V2(u, v) : V2(a, b))
                return v3(s.at(p.x, p.y), e + (top ? rise : 0.07))
            }
            for i in 0..<4 {
                let p = point(i, false), q = point(i + 1, false), r = point(i + 1, true), t = point(i, true)
                let n = simd_normalize(simd_cross(t - p, q - p))
                m.quad(
                    p, q, r, t, .slate, slate, uv: (V2(0, rise), V2(simd_distance(p, q), rise), V2(simd_distance(r, t), 0), V2.zero), n: n)
                m.beam(p, t, 0.19, .zinc, lead)
                m.beam(t, r, 0.23, .zinc, lead)
                let front = gallery && i == 2
                if front || near && stacks {
                    if front || i == 2 {
                        let seams = front ? 22 : 10
                        for k in 1..<seams {
                            let f = Float(k) / Float(seams)
                            m.beam(mix3(p, q, f) + n * 0.026, mix3(t, r, f) + n * 0.026, 0.067, .zinc, lead)
                        }
                    }
                    let mid = (p + q) / 2, axis = simd_normalize(q - p)
                    let facing = simd_normalize(V3(n.x, 0, n.z))
                    let centres: [Float] = front ? [-19.3, -15.5, -11.7, 11.7, 15.5, 19.3] : [-3.67, 0, 3.67]
                    for j in centres {
                        let c = mid + axis * j - facing * 0.58
                        let yaw = atan2(facing.x, facing.z)
                        m.box(c + V3(0, 1.33, 0), V3(1.54, 2.8, 1.38), .dressed, stone, yaw: yaw)
                        m.box(c + V3(0, 1.41, 0) + facing * 0.71, V3(1, 1.73, 0.08), .glassWin, glass, yaw: yaw)
                        let pane = c + facing * 0.76
                        m.box(pane + V3(0, 1.41, 0), V3(0.081, 1.73, 0.05), .plain, stone, yaw: yaw)
                        m.box(pane + V3(0, 1.51, 0), V3(1, 0.091, 0.06), .plain, stone, yaw: yaw)
                        m.box(pane + V3(0, 0.47, 0), V3(1.88, 0.16, 0.37), .dressed, stone, yaw: yaw)
                        for k: Float in [-1, 1] {
                            m.beam(
                                c + axis * k * 0.99 + V3(0, 2.65, 0) + facing * 0.77, c + V3(0, 3.43, 0) + facing * 0.77, 0.2, .plain, stone
                            )
                        }
                    }
                }
            }
            s.box(-u, u, -v, v, e + rise - 0.12, e + rise, .zinc, lead, top: .zinc)
            if stacks {
                for side: Float in [-1, 1] {
                    let x = side * u, z = side * v
                    s.box(x - 1.06, x + 1.06, z - 0.5, z + 0.5, e + rise * 0.39, e + rise + 1.23, .ashlar, stone)
                    s.box(x - 1.2, x + 1.2, z - 0.63, z + 0.63, e + rise + 1.18, e + rise + 1.53, .dressed, stone)
                    if near {
                        for dx: Float in [-0.59, 0, 0.59] {
                            m.cyl(v3(s.at(x + dx, z), e + rise + 1.5), 0.21, 0.58, 8, .brick, V3(0.6, 0.33, 0.21))
                        }
                    }
                }
            }
        }
        if h.id == 77560 {
            roof(site(1157, 873.85), 72, 14.6, 4, false)
            roof(site(1126.9, 846), 17.8, 35, 5.25, true)
        } else if h.id == 126519 {
            roof(site(1274.7, 789, -0.026), 41, 25.2, 6.75, true)
            roof(site(1207.6, 823.7), 36, 25.5, 6.8, true)
            roof(site(1216.4, 797, -0.04), 18, 24, 5, false)
        } else {
            for side: Float in [-1, 1] {
                let x = 1365.5 + side * 34.42
                roof(site(x, 914.51 + side * 1.54), 19.33, 20.8, 10.7, true)
                roof(site(1368 + side * 34.35, 854.1 + side * 1.56), 18.9, 20.2, 8.25, true)
                roof(site(1369.9 + side * 34.4, 817.25 + side * 1.55), 9.8, 54, 5.2, false)
                let p = site(1371.98 + side * 36.82, side < 0 ? 773.38 : 776.9)
                p.box(-7.83, 7.83, 0, 4, g - 1, e, .ashlar, stone)
                roof(site(1371.6 + side * 36.82, side < 0 ? 781.6 : 785.1), 15.9, 16.7, 9.15, true)
            }
            roof(site(1366.2, 905.5), 49, 13.6, 5.46, false, gallery: true)
            roof(site(1367.8, 854.2), 51, 13, 5, false)
            roof(site(1371.6, 786.6), 58, 7.28, 3.6, false)
            clock(site(1365.55, 916.77), e)
            gate(site(1372, 779.32), e)
        }
        for door in h.more?.spots ?? [] where door.ring == 0 {
            let r = h.rings[0], a = local(r[door.side]), b = local(r[(door.side + 1) % r.count])
            let u = norm(b - a), o = -perp(u), p = a + u * (Float(door.at) / 100) + o * 0.44
            let jamb = Monument.Site(m: m, o: p, u: u, g: g, near: near)
            jamb.arch(
                p, o, Float(door.wide) / 100 + 0.52, g - 0.37, g + (h.id == 105921 ? 6.38 : 4.3), frame: 0.37, out: 0.42, .wood,
                Monument.wood, lead: false)
        }
    }

    private static func clock(_ s: Monument.Site, _ e: Float) {
        let m = s.m
        s.box(-8.3, 8.3, -4.5, 0, s.g - 1, e, .ashlar, stone)
        for side: Float in [-1, 1] {
            for x: Float in [7.4, 8] { s.column(side * x, 0.47, s.g + 7.93, s.g + 14.96, 0.29) }
        }
        s.cornice(
            -9, 9, -3, 0.43, e - 1.02, [V2(0, 0), V2(0.35, 0.32), V2(0.35, 0.68), V2(0.82, 0.9), V2(0.82, 1.22), V2(-0.5, 1.29)], stone)
        func p(_ x: Float, _ y: Float, _ z: Float) -> V3 { v3(s.at(x, z), e + y) }
        m.triangle3(p(-9, 0, 0.84), p(9, 0, 0.84), p(0, 5.9, 0.84), .dressed, stone, v3(s.v, 0))
        for sign: Float in [-1, 1] {
            let a = p(sign * 9.35, 0, 1.25), b = p(0, 6.1, 1.25)
            m.quad(a, b, p(0, 6.1, -5.1), p(sign * 9.35, 0, -5.1), .slate, slate, n: simd_normalize(v3(s.u * sign * 0.65, 1)))
            m.beam(a, b, 0.47, .dressed, stone)
            m.beam(p(sign * 8.55, 0, 1), p(0, 5.48, 1), 0.13, .plain, shadow)
        }
        // Two reclining figures fit the slope behind the projecting rakes.
        for sign: Float in [-1, 1] {
            func at(_ x: Float, _ y: Float) -> V3 { p(sign * x, y, 1.12) }
            func fold(_ x: Float, _ y: Float, _ u: Float, _ v: Float, _ r: Float) {
                m.tube([at(x, y), at(u, v)], r, .plain, stone * 0.88, seg: s.near ? 6 : 4)
            }
            m.pill(at(3.29, 1.15), V3(0.63, 0.83, 0.34), .dressed, stone, n: 3, seg: 9)
            m.pill(at(3.01, 2.28), V3(0.34, 0.43, 0.31), .plain, stone, n: 3, seg: 9)
            m.pill(at(3.14, 2.52), V3(0.364, 0.28, 0.35), .plain, shadow, n: 3, seg: 8)
            fold(3.58, 1.72, 4.27, 1.24, 0.17)
            fold(4.27, 1.24, 4.54, 0.43, 0.137)
            fold(2.97, 1.72, 2.39, 1.16, 0.164)
            fold(2.39, 1.16, 1.71, 1.87, 0.132)
            fold(3.38, 0.66, 4.69, 0.92, 0.36)
            fold(4.69, 0.92, 6.2, 0.41, 0.24)
            fold(3.43, 0.51, 5.46, 0.36, 0.22)
            if s.near {
                for i in 0...3 {
                    let x = Float(i) * 0.16
                    m.beam(p(sign * (2.96 + x), 1.67, 1.43), p(sign * (3.3 + x), 0.61, 1.44), 0.069, .plain, stone)
                }
            }
        }
        func hand(_ a: Float, _ r: Float, _ z: Float) -> V3 { p(sin(a) * r, 2.46 + cos(a) * r, z) }
        let n = s.near ? 32 : 16
        for k in 0..<n {
            let a = 2 * Float.pi * Float(k) / Float(n), b = 2 * Float.pi * Float(k + 1) / Float(n)
            m.triangle3(hand(a, 1.69, 1.07), hand(b, 1.69, 1.07), hand(0, 0, 1.07), .plain, lead * 0.33, v3(s.v, 0))
            m.beam(hand(a, 1.73, 1.09), hand(b, 1.73, 1.09), 0.14, .gold, gilt)
        }
        for k in 0..<12 {
            let a = Float(k) * Float.pi / 6
            m.beam(hand(a, 1.22, 1.12), hand(a, 1.56, 1.12), k % 3 == 0 ? 0.159 : 0.097, .gold, gilt)
        }
        for a: Float in [-0.96, 1.16] { m.beam(hand(a, 0, 1.16), hand(a, a < 0 ? 0.94 : 1.36, 1.16), 0.15, .gold, gilt) }
    }

    private static func gate(_ s: Monument.Site, _ e: Float) {
        let m = s.m, g = s.g
        let n = s.near ? 24 : 12
        s.box(-6.68, 6.68, -0.38, 11.9, g - 1, e, .ashlar, stone)
        for sign: Float in [-1, 1] {
            for x: Float in [3.98, 5.91] {
                s.column(sign * x, -0.85, g + 0.5, g + 8.8, 0.54)
                s.column(sign * x, -0.85, g + 9.7, e - 2, 0.46)
            }
            for j in 0..<11 {
                s.box(
                    sign * 4.87 - 1.64, sign * 4.87 + 1.64, -0.94, -0.26, g + 0.79 * Float(j), g + 0.79 * Float(j) + 0.72, .dressed, stone)
            }
        }
        for y in [g + 8.73, e - 1.95, e - 0.81] {
            s.cornice(-6.7, 6.7, -0.76, 11.9, y, [V2(0, 0), V2(0.22, 0.37), V2(0.83, 0.61), V2(0.83, 0.92), V2(-0.2, 1)], stone)
        }
        s.arch(s.at(0, -0.51), -s.v, 5.4, g - 0.64, g + 8.03, frame: 0.61, out: 0.75, .wood, Monument.wood, lead: false)
        s.arch(s.at(0, -0.51), -s.v, 3.77, g + 10, g + 17.87, frame: 0.53, out: 0.44, .glassWin, glass, lead: true)
        for i in -4...4 {
            let x = Float(i) * 0.53
            m.beam(v3(s.at(x, -0.57), g), v3(s.at(x, -0.57), g + 5.56), 0.074, .iron, lead)
        }
        let base = v3(s.at(0, 5.73), e)
        let dome = [
            V2(6.69, 0), V2(6.88, 0.64), V2(6.47, 1.15), V2(6.31, 2.97), V2(5.81, 4.61), V2(4.86, 6.37), V2(3.63, 7.69), V2(1.85, 8.68)
        ]
        m.lathe(base, dome, n, .slate, slate, uRep: 9)
        for j in 0..<8 {
            let d = headingVec(Float(j) * Float.pi / 4)
            func rib(_ p: V2) -> V3 { base + v3(d * p.x, p.y) }
            for (p, q) in zip(dome, dome.dropFirst()) { m.beam(rib(p), rib(q), 0.169, .zinc, lead) }
            m.cyl(base + v3(d * 1.49, 9.16), 0.13, 2.42, 6, .plain, stone)
        }
        m.lathe(
            base,
            [
                V2(1.81, 8.55), V2(1.98, 9.1), V2(1.99, 9.3), V2(1.21, 9.36), V2(1.21, 11.54), V2(2, 11.66), V2(1.86, 11.95),
                V2(1.4, 12.73), V2(0.48, 13.54), V2(0.12, 14.09)
            ], n, .zinc, lead)
        m.pill(base + V3(0, 14.15, 0), V3(repeating: 0.38), .gold, gilt, n: 2, seg: 10)
        m.beam(base + V3(0, 13.82, 0), base + V3(0, 16.84, 0), 0.076, .gold, gilt)
    }
}

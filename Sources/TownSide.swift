import simd

/// Walls that never were meant to be looked at: the backs of houses round their yards, and bare sides that stand over a lower neighbour. Old render in patches, soot, flues, pipes and a few small windows where somebody needed one.
/// From afar such a wall is a flat sheet in the square it stands in; near by this lies over it, a finger's breadth in front, together with the fronts of the quarter.
struct SideWall {
    /// what all walls of a house share
    final class House {
        let look: HouseLook
        init(_ l: HouseLook) { look = l }
    }
    let house: House
    var look: HouseLook { house.look }
    var a: V2, b: V2, o: V2, y0: Float, up: Float, eaves: Float, ya: Float, yb: Float, yard: Bool, seen = false,
        stacks: [HouseLook.Stack] = [], room: Float = 0  // room: how many metres of free ground lie before it
    func build(_ m: Mesh, _ e: Mesh) {
        let a = a + o * 0.012, b = b + o * 0.012
        if yard {
            look.yard(m, e, a, b, o, y0, up, eaves, ya, yb, door: door)
        } else {
            look.side(m, stacks, a, b, o, y0, up, ya, yb, seen: seen)
        }
    }
}
extension HouseLook {
    /// render of the walls away from the street: cheaper, older, seldom painted
    var rear: V3 {
        var e = RNG(seed &+ 6007)
        return simd_min((tone + (V3(0.66, 0.64, 0.60) - tone) * e.r(0.15, 0.75)) * e.r(0.70, 0.92), V3(1, 1, 1))
    }
    // Along a wall, from a to b, one goes from right to left as seen from outside: triangles made by hand run that way round.
    /// how clouded and how dirty a wall is at a place along it
    private func skin(_ x: Float, _ y: Float) -> Float {
        let p = Float(seed & 1023) * 0.37, a = sin(x * 0.83 + p) * sin(y * 0.61 + p * 1.7),
            b = sin(x * 2.1 + y * 1.3 + p) * sin(y * 1.9 - x * 0.7)
        return 0.93 + 0.075 * a + 0.04 * b
    }

    /// the wall itself in pieces, close together where soot gathers under the roof and at the foot, so that clouds and stains can follow
    private func coat(_ m: Mesh, _ a: V2, _ b: V2, _ o: V2, _ y0: Float, _ ya: Float, _ yb: Float, _ mat: M, _ c: V3) {
        let W = dist(a, b), H = max(ya, yb) - y0
        if W < 0.02 || H < 0.02 { return }
        let d = (b - a) / W, nx = max(1, Int((W / 4.2).rounded(.up))), mids = H > 7 ? max(1, Int(((H - 3.4) / 6).rounded())) : 0,
            ny = H < 2 ? 1 : (H < 4 ? 2 : 3 + mids), worn = 0.35 + 0.65 * wear, n = v3(o, 0)
        var ids: [UInt32] = []
        ids.reserveCapacity((nx + 1) * (ny + 1))
        for i in 0...nx {
            let x = W * Float(i) / Float(nx), top = mix(ya, yb, x / W)
            for j in 0...ny {
                let
                    y =
                        j == 0
                        ? y0 : (j == ny ? top : (ny < 3 ? mix(y0, top, 0.55) : mix(y0 + 1.8, top - 1.6, Float(j - 1) / Float(ny - 2)))),
                    k = skin(x, y)
                var g: Float = (0.96 - k) * 1.6
                g += 0.42 * smooth(top - 1.6, top, y)
                g += 0.18 * smooth(y0 + 1.8, y0, y)
                m.dirt = g * worn < 0.08 ? 0 : min(g * worn, 0.85)
                ids.append(m.add(v3(a + d * x, y), n, V2(x, -y), c * k))
            }
        }
        m.dirt = 0
        for i in 0..<nx {
            for j in 0..<ny {
                let p = ids[i * (ny + 1) + j], q = ids[(i + 1) * (ny + 1) + j]
                m.tri(p, q + 1, q, mat)
                m.tri(p, p + 1, q + 1, mat)
            }
        }
    }

    /// window drawn on one sheet: opening of the third drawn front
    private func pane(_ m: Mesh, _ at: (Float, Float) -> V2, _ x: Float, _ y: Float, _ w: Float, _ h: Float, _ o: V2, _ cell: Int) {
        let i = Float(cell % 4), j = Float(cell / 4 % 4), u0 = (i + 0.5 - 0.1855) / 4, u1 = (i + 0.5 + 0.1855) / 4,
            v1 = (j + 1 - 0.80 / 2.95) / 4, v0 = v1 - 0.549 / 4
        m.quad(
            v3(at(x - w / 2, 0.016), y), v3(at(x + w / 2, 0.016), y), v3(at(x + w / 2, 0.016), y + h), v3(at(x - w / 2, 0.016), y + h),
            .facadeM, V3(1, 1, 1), uv: (V2(u0, v1), V2(u1, v1), V2(u1, v0), V2(u0, v0)), n: v3(o, 0))
    }
    /// a flat box on the wall: its front, darker below, and its top
    private func slab(
        _ m: Mesh, _ at: (Float, Float) -> V2, _ d: V2, _ o: V2, _ x0: Float, _ x1: Float, _ y0: Float, _ y1: Float, _ z: Float, _ mat: M,
        _ c: V3
    ) {
        m.quad(v3(at(x0, z), y0), v3(at(x1, z), y0), v3(at(x1, z), y1), v3(at(x0, z), y1), mat, c * 0.72, n: v3(o, 0), col2: c)
        m.quad(v3(at(x0, z), y1), v3(at(x1, z), y1), v3(at(x1, 0), y1), v3(at(x0, 0), y1), mat, c, n: V3(0, 1, 0))
    }
    /// a round pipe up the wall
    private func pipe(_ m: Mesh, _ at: (Float, Float) -> V2, _ d: V2, _ o: V2, _ x: Float, _ y0: Float, _ y1: Float, _ r: Float, _ c: V3) {
        if y1 - y0 < 0.3 { return }
        let l = at(x - r, 0.02), k = at(x + r, 0.02), u = at(x - r * 0.5, r * 2.2), w = at(x + r * 0.5, r * 2.2), f = at(x, r * 2.2)
        for (p, q, n) in r < 0.1 ? [(l, f, -d + o), (f, k, d + o)] : [(l, u, -d + o * 0.6), (u, w, o), (w, k, d + o * 0.6)] {
            m.quad(v3(p, y0), v3(q, y0), v3(q, y1), v3(p, y1), .plain, c, n: simd_normalize(v3(n, 0)))
        }
        var y = y0 + 1.6
        while y < y1 - 0.4 {
            m.quad(
                v3(at(x - r * 1.5, r * 2.4), y), v3(at(x + r * 1.5, r * 2.4), y), v3(at(x + r * 1.5, r * 2.4), y + 0.06),
                v3(at(x - r * 1.5, r * 2.4), y + 0.06), .plain, c * 0.9, n: v3(o, 0))
            y += 4.2
        }
    }
    /// mended or fallen render: a place of any shape whose edges run out into the wall
    private func patch(
        _ m: Mesh, _ at: (Float, Float) -> V2, _ o: V2, _ e: inout RNG, _ x: Float, _ y: Float, _ w: Float, _ h: Float,
        _ box: (Float, Float, Float, Float), _ z: Float, _ mat: M, _ c: V3
    ) {
        let k = 8 + e.i(4), n = v3(o, 0), p0 = e.r(0, 6.28), sq = e.r(0.35, 0.9), wall = rear
        var inner: [UInt32] = [], outer: [UInt32] = []
        func put(_ u: Float, _ v: Float, _ q: Float) -> UInt32 {
            let px = clampf(x + u * w, box.0, box.1), py = clampf(y + v * h, box.2, box.3), b = wall * skin(px, py)
            return m.add(v3(at(px, z), py), n, V2(px, -py), b + (c - b) * q)
        }
        let mid = put(0, 0, 1)
        for i in 0..<k {
            let t = p0 + Float(i) / Float(k) * 2 * .pi, u = cos(t), v = sin(t), l = pow(pow(abs(u), 2 / sq) + pow(abs(v), 2 / sq), -sq / 2),
                r = l * e.r(0.62, 1.0), s = r + e.r(0.10, 0.42)
            inner.append(put(u * r, v * r, e.r(0.75, 1)))
            outer.append(put(u * s, v * s, 0))
        }
        for i in 0..<k {
            let j = (i + 1) % k
            m.tri(mid, inner[j], inner[i], mat)
            m.tri(inner[i], inner[j], outer[j], mat)
            m.tri(inner[i], outer[j], outer[i], mat)
        }
    }
    /// ivy that has climbed from the ground: big dark shoots close to the wall, small light ones over them. It leaves the windows free
    private func ivy(
        _ m: Mesh, _ at: (Float, Float) -> V2, _ o: V2, _ W: Float, _ y0: Float, _ top: Float, _ e: inout RNG,
        _ holes: [(Float, Float, Float, Float)]
    ) {
        let H = min(top - y0 - 0.3, e.r(3.5, 10)), w = min(W * 0.48, e.r(1.2, 3.4)), x = e.r(w, max(w, W - w))
        if H < 2 { return }
        let green = V3(0.25, 0.235, 0.27) * e.r(0.8, 1.1), fwd = v3(o, 0), side = v3(at(1, 0) - at(0, 0), 0), lean = e.r(-0.5, 0.5),
            p1 = e.r(0, 6)
        m.wind = 0.04
        for l in 0..<2 {
            let n = min(Int(w * H * (l == 0 ? 7 : 5)), l == 0 ? 170 : 120)
            for i in 0..<n {
                let v = l == 0 ? (Float(i) + 0.5) / Float(n) : e.f() * 0.98,
                    half = w * (1 - 0.55 * v * v) * (0.72 + 0.28 * sin(v * 9 + p1)),
                    px = clampf(x + lean * w * v + e.r(-1, 1) * half, 0.12, W - 0.12), py = y0 + 0.05 + v * H,
                    s = l == 0 ? e.r(0.95, 1.45) : e.r(0.45, 0.75), turn = e.r(-1.1, 1.1), k = e.i(8)
                if holes.contains(where: { px > $0.0 - s * 0.36 && px < $0.1 + s * 0.36 && py > $0.2 - s * 0.55 && py < $0.3 + s * 0.30 }) {
                    continue
                }
                let c = green * (l == 0 ? e.r(0.40, 0.62) : e.r(0.75, 1.2)), ax = simd_normalize(side * cos(turn) + V3(0, sin(turn), 0)),
                    ay = simd_normalize(V3(0, cos(turn), 0) - side * sin(turn) + fwd * (l == 0 ? 0.06 : e.r(0.12, 0.40))),
                    p = v3(at(px, l == 0 ? 0.03 + 0.03 * e.f() : 0.08 + 0.08 * e.f()), py),
                    nn = simd_normalize(fwd + V3(0, 0.45, 0) + side * e.r(-0.3, 0.3))
                var q: [UInt32] = []
                for (a, b) in [(Float(-0.5), Float(0)), (0.5, 0), (0.5, 1), (-0.5, 1)] {
                    m.ao = l == 0 ? 0.6 : mix(0.7, 1, b)
                    q.append(
                        m.add(
                            p + ax * (a * s) + ay * ((b - 0.3) * s), nn,
                            Foliage.cardUV(1, false, k, V2(a * Foliage.shootBox.0, Foliage.shootBox.1 + b * Foliage.shootBox.0)), c))
                }
                m.tri(q[0], q[2], q[1], .foliage)
                m.tri(q[0], q[3], q[2], .foliage)
            }
        }
        m.wind = 0
        m.ao = 1
    }

    /// back of a house over its yard: y0 its foot below ground, up: the ground
    func yard(
        _ m: Mesh, _ edge: Mesh, _ a: V2, _ b: V2, _ o: V2, _ y0: Float, _ up: Float, _ eaves: Float, _ ya: Float, _ yb: Float,
        door: Float? = nil
    ) {
        let W = dist(a, b)
        if W < 0.02 { return }
        let d = (b - a) / W, c = rear
        func at(_ x: Float, _ z: Float) -> V2 { a + d * x + o * z }
        coat(m, a, b, o, y0, ya, yb, .plaster, c)
        let H = eaves - up
        if W < 1.4 || H < 2.6 { return }
        // e: the same all round the yard, g: this wall
        var e = RNG(seed &+ 3301), g = RNG(seed &+ UInt64(abs(a.x * 17 + a.y * 5 + b.x * 3)) &+ 71)
        let fl = max(1, Int((H / 3.1).rounded())), h = H / Float(fl), great = family == .stone || family == .civic || family == .modern,
            w0 = e.r(0.92, 1.18), t0 = min(e.r(1.35, 1.95), h - 1.05), step = e.r(2.25, 3.3), framed = e.chance(great ? 0.8 : 0.45),
            closed = !great && e.chance(0.30), frame = simd_min(c * 1.22, V3(1, 1, 1))
        _ = e.f()
        let wood = e.pick([V3(0.56, 0.54, 0.49), V3(0.62, 0.61, 0.58), V3(0.34, 0.36, 0.36), V3(0.105, 0.070, 0.045)]) * e.r(0.85, 1.1),
            iron = e.chance(0.45)
        var x: Float = W < 2.4 ? W / 2 : g.r(0.95, 1.35), col = 0, holes: [(Float, Float, Float, Float)] = []
        let n = max(1, Int(((W - 2 * x) / step).rounded()) + 1), gap = n > 1 ? (W - 2 * x) / Float(n - 1) : 0
        while col < n {
            var r = g.f()
            let way = door.map { n == 1 || abs($0 - x) <= gap / 2 } ?? false
            if way { r = 0.5 }
            let small = !great && n > 1 && r < 0.24, stair = small && r < 0.11, blank = !great && n > 2 && r > 0.90,
                w = small ? g.r(0.45, 0.62) : min(w0, W - 0.5), t = small ? g.r(0.62, 1.0) : t0,
                px = clampf(x + (great ? 0 : g.r(-0.14, 0.14)), w / 2 + 0.15, max(W - w / 2 - 0.15, w / 2 + 0.15))
            if way { self.way(m, at, d, o, clampf(px, 0.95, W - 0.95), up, room: min(h, H - 0.2), broad: great && W > 5, &g) }
            if !blank {
                for f in 0..<fl {
                    if !great && g.chance(0.06) { continue }
                    let foot = up + h * Float(f), y = foot + (stair ? h * 0.5 + 0.6 : (small ? 1.45 : 0.88))
                    if y + t > eaves - 0.12 || (f == 0 && (small || way)) { continue }
                    if closed && !small && f > 0 {
                        let s = g.f()
                        if s < 0.86 {
                            m.quad(
                                v3(at(px - w, 0.012), y), v3(at(px + w, 0.012), y), v3(at(px + w, 0.012), y + t),
                                v3(at(px - w, 0.012), y + t), .wood, blind * 0.72, n: v3(o, 0))
                        }
                        if s < 0.14 { continue }
                    }
                    holes.append((px - w / 2, px + w / 2, y, y + t))
                    _ = g.i(3)
                    casement(m, edge, at, d, o, px, y, w, t, wood, framed && !small ? frame : nil, barred: f == 0 && iron, &g)
                    slab(m, at, d, o, px - w / 2 - 0.10, px + w / 2 + 0.10, y - 0.09, y - 0.005, 0.085, .plain, frame * 0.94)
                    if small && !stair && g.chance(0.6) {
                        m.quad(
                            v3(at(px + 0.42, 0.02), y + t - 0.18), v3(at(px + 0.60, 0.02), y + t - 0.18), v3(at(px + 0.60, 0.02), y + t),
                            v3(at(px + 0.42, 0.02), y + t), .iron, V3(0.10, 0.10, 0.10), n: v3(o, 0))
                    }
                    // a kitchen breathes through a grating under its window
                    if !small && f > 0 && g.chance(0.12) {
                        let q = px + g.r(-0.25, 0.25)
                        m.quad(
                            v3(at(q - 0.10, 0.02), y - 0.48), v3(at(q + 0.10, 0.02), y - 0.48), v3(at(q + 0.10, 0.02), y - 0.30),
                            v3(at(q - 0.10, 0.02), y - 0.30), .iron, V3(0.13, 0.13, 0.125), n: v3(o, 0))
                    }
                }
            }
            if small && !stair && fl > 1 {
                pipe(m, at, d, o, min(px + w / 2 + 0.22, W - 0.1), up, up + h * Float(fl) - 0.5, 0.055, c * 0.72)
            }
            x += gap
            col += 1
            if gap <= 0 { break }
        }
        if g.chance(0.7) {
            pipe(m, at, d, o, g.chance(0.5) ? 0.16 : W - 0.16, up, eaves - 0.05, 0.05, g.chance(0.5) ? V3(0.40, 0.42, 0.43) : c * 0.80)
        }
        for _ in 0..<(wear > 0.45 ? 1 + g.i(3) : 0) {
            let k = g.chance(0.6) ? g.r(0.76, 0.90) : g.r(1.04, 1.16),
                q = simd_min((c + (V3(0.64, 0.62, 0.58) - c) * g.r(0.1, 0.6)) * k, V3(1, 1, 1))
            patch(
                m, at, o, &g, g.r(0, W), up + g.r(0, H), g.r(0.4, 1.5), g.r(0.4, 1.6), (0.03, W - 0.03, up, eaves - 0.1), 0.005, .plaster, q
            )
        }
        if wear > 0.5 && !great && holes.isEmpty && g.chance(0.4) { bare(m, at, o, W, up, eaves, &g) }
        if W > 3 && !great && g.chance(0.035) { ivy(m, at, o, W, up, eaves, &g, holes) }
        // the gutter
        slab(m, at, d, o, 0, W, eaves - 0.02, eaves + 0.09, 0.13, .zinc, V3(0.55, 0.55, 0.54))
    }

    /// bare side wall. s: chimney stacks along it; seen: people look at it from a street, so somebody once broke windows into it
    func side(_ m: Mesh, _ s: [Stack], _ a: V2, _ b: V2, _ o: V2, _ y0: Float, _ up: Float, _ ya: Float, _ yb: Float, seen: Bool) {
        let W = dist(a, b), low = min(ya, yb), H = low - y0
        if W < 0.02 { return }
        let d = (b - a) / W, c = rear
        func at(_ x: Float, _ z: Float) -> V2 { a + d * x + o * z }
        coat(m, a, b, o, y0, ya, yb, .plaster, c)
        if W < 2.2 || H < 2.4 { return }
        var g = RNG(seed &+ UInt64(abs(a.x * 13 + a.y * 7)) &+ 911)
        func free(_ x0: Float, _ x1: Float) -> Bool {
            !s.contains {
                let r = $0.c - a, x = simd_dot(r, d), h = $0.long * 0.42 + 0.08
                return abs(simd_dot(r, o)) < 0.6 && x + h > x0 && x - h < x1
            }
        }
        func top(_ x: Float) -> Float { mix(ya, yb, clampf(x / W, 0, 1)) }
        let box = (Float(0.04), W - 0.04, y0 + 0.02, low - 0.16), n = v3(o, 0)
        // the house that once leaned against it: line of its roof, and the paint of its rooms
        if W > 5 && H > 6 && g.chance(seen ? 0.34 : 0.16) {
            let h1 = H * g.r(0.42, 0.66), peak = g.r(0.35, 0.65) * W, rise = min(W * 0.26, H * 0.24),
                p = [V2(0.05, y0 + h1), V2(peak, y0 + h1 + rise), V2(W - 0.05, y0 + h1 * g.r(0.86, 1.05))], tar = c * V3(0.42, 0.40, 0.38)
            let rooms = max(2, Int(W / g.r(2.8, 4))), floors = max(1, Int(h1 / 2.8))
            if g.chance(0.55) {
                let hues = [V3(0.66, 0.70, 0.70), V3(0.78, 0.68, 0.50), V3(0.76, 0.66, 0.62), V3(0.66, 0.70, 0.60), V3(0.80, 0.78, 0.72)]
                for f in 0..<floors {
                    for r in 0..<rooms where g.chance(0.7) {
                        let x0 = W * Float(r) / Float(rooms) + 0.12, x1 = W * Float(r + 1) / Float(rooms) - 0.10,
                            q0 = y0 + h1 * 0.92 * Float(f) / Float(floors) + 0.12,
                            q1 = y0 + h1 * 0.92 * Float(f + 1) / Float(floors) - 0.14, k = g.r(0.68, 0.88),
                            q = (c * 0.45 + g.pick(hues) * 0.55) * k, s0 = g.r(-0.05, 0.05), s1 = g.r(-0.2, 0.05)
                        m.dirt = 0.5
                        m.quad(
                            v3(at(x0, 0.004), q0), v3(at(x1, 0.004), q0 + s0), v3(at(x1, 0.004), q1), v3(at(x0, 0.004), q1 + s1), .plaster,
                            q, n: n)
                        m.dirt = 0
                    }
                }
            }
            for i in 0..<2 {
                let u = p[i], v = p[i + 1]
                m.quad(
                    v3(at(u.x, 0.012), u.y), v3(at(v.x, 0.012), v.y), v3(at(v.x, 0.012), v.y + 0.16), v3(at(u.x, 0.012), u.y + 0.16),
                    .plaster, tar, n: n)
            }
        }
        // render that was mended, and places where it fell off the rubble
        for i in 0..<(seen ? min(6, Int(W * H / 24) + 1) : min(4, Int(W * H / 34) + 1)) {
            let raw = g.chance(0.16) && wear > 0.4
            if raw {
                bare(m, at, o, W, y0, low, &g)
                continue
            }
            let k = g.chance(0.6) ? g.r(0.74, 0.89) : g.r(1.04, 1.16),
                q = simd_min((c + (V3(0.66, 0.64, 0.60) - c) * g.r(0.1, 0.7)) * k, V3(1, 1, 1))
            patch(m, at, o, &g, g.r(0, W), y0 + g.r(0, H), g.r(0.5, 2.2), g.r(0.5, 2.0), box, 0.006 + Float(i) * 0.002, .plaster, q)
            _ = g.f()
        }
        // smoke that came through the wall along old flues: dark in the middle, lost at the edges
        for _ in 0..<(g.chance(0.6) ? 1 + g.i(2) : 0) {
            var x = g.r(0.6, W - 0.6)
            let y1 = y0 + H * g.r(0.0, 0.45), parts = 5, wd = g.r(0.22, 0.40), dark = g.r(0.50, 0.72)
            if !free(x - wd, x + wd) { continue }
            var last: [UInt32] = []
            for j in 0...parts {
                let y = mix(y1, top(x) - 0.12, Float(j) / Float(parts)), f = smooth(0, 0.35, Float(j) / Float(parts)),
                    w = wd * g.r(0.75, 1.2)
                var row: [UInt32] = []
                for (u, z) in [(Float(-1), Float(0)), (-0.35, 1), (0.35, 1), (1, 0)] {
                    let px = clampf(x + u * w, 0.03, W - 0.03), k = c * skin(px, y)
                    row.append(m.add(v3(at(px, 0.022), y), n, V2(px, -y), k * (1 - z * f * (1 - dark))))
                }
                if j > 0 {
                    for i in 0..<3 {
                        m.tri(last[i], row[i + 1], last[i + 1], .plaster)
                        m.tri(last[i], row[i], row[i + 1], .plaster)
                    }
                }
                last = row
                x = clampf(x + g.r(-0.12, 0.12), 0.4, W - 0.4)
            }
        }
        // windows somebody needed: one above the other for a stair or for kitchens, or anywhere
        var holes: [(Float, Float, Float, Float)] = []
        let fl = max(1, Int(H / 3.0)), rows = seen ? 1 + g.i(W > 7 ? 3 : 2) : (g.chance(0.35) ? 1 : 0)
        for r in 0..<rows {
            let w = g.pick([Float(0.5), 0.6, 0.72, 0.95]), t = min(w * g.r(1.25, 1.75), 1.6),
                px = clampf(W * (Float(r) + g.r(0.25, 0.75)) / Float(rows), 0.7, W - 0.7), cell = g.i(16)
            if !free(px - w / 2 - 0.15, px + w / 2 + 0.15) { continue }
            for f in 0..<fl where g.chance(seen ? 0.78 : 0.5) {
                let y = y0 + H * (Float(f) + g.r(0.36, 0.44)) / Float(fl)
                if y + t > top(px) - 0.4 || y < up + 1.4 { continue }
                holes.append((px - w / 2, px + w / 2, y, y + t))
                pane(m, at, px, y, w, t, o, cell &+ f &* 5)
                slab(m, at, d, o, px - w / 2 - 0.07, px + w / 2 + 0.07, y - 0.08, y - 0.005, 0.07, .plain, c * 1.1)
            }
        }
        // gratings, the duct of a kitchen, ties, a rain pipe
        for _ in 0..<(seen ? 1 + g.i(4) : g.i(2)) {
            let px = g.r(0.4, W - 0.4), y = y0 + g.r(0.8, H - 0.5), w = g.pick([Float(0.10), 0.14, 0.20])
            if free(px - w, px + w) {
                m.quad(
                    v3(at(px - w / 2, 0.026), y), v3(at(px + w / 2, 0.026), y), v3(at(px + w / 2, 0.026), y + w),
                    v3(at(px - w / 2, 0.026), y + w), .iron, V3(0.12, 0.115, 0.11), n: n)
            }
        }
        if W > 4 && g.chance(0.16) {
            let px = g.r(0.8, W - 0.8)
            if free(px - 0.3, px + 0.3) { pipe(m, at, d, o, px, y0 + H * g.r(0, 0.3), top(px) + 0.5, 0.13, V3(0.56, 0.57, 0.58)) }
        }
        if W > 3 && g.chance(0.28) {
            let y = y0 + H * g.r(0.4, 0.75), iron = V3(0.10, 0.085, 0.075)
            for px in [g.r(0.5, 0.9), W - g.r(0.5, 0.9)] where free(px - 0.2, px + 0.2) {
                let q = at(px, 0.035)
                for t in [Float(0.785), 2.356] {
                    let u: V3 = v3(d * cos(t) * 0.24, sin(t) * 0.24), k: V3 = v3(-d * sin(t) * 0.028, cos(t) * 0.028), p = v3(q, y),
                        e = u + k, w = u - k
                    m.quad(p - e, p + w, p + e, p - w, .iron, iron, n: n)
                }
            }
        }
        let px = g.chance(0.5) ? Float(0.24) : W - 0.24
        if g.chance(0.5), free(px - 0.1, px + 0.1) { pipe(m, at, d, o, px, y0, top(px) - 0.05, 0.05, V3(0.40, 0.42, 0.43)) }
        if y0 < up + 0.6 && W > 3 && g.chance(0.06) { ivy(m, at, o, W, max(y0, up - 0.1), low, &g, holes) }
        // a course of flat stones or a strip of zinc on top
        let z = g.chance(0.5), k = z ? V3(0.55, 0.56, 0.57) : c * 0.98
        m.quad(
            v3(at(0, 0.05), ya - 0.10), v3(at(W, 0.05), yb - 0.10), v3(at(W, 0.05), yb + 0.02), v3(at(0, 0.05), ya + 0.02),
            z ? .zinc : .plain, k, n: n)
        m.quad(
            v3(at(0, 0), ya - 0.10), v3(at(W, 0), yb - 0.10), v3(at(W, 0.05), yb - 0.10), v3(at(0, 0.05), ya - 0.10), .plain, k * 0.5,
            n: V3(0, -1, 0))
        m.quad(
            v3(at(0, 0.05), ya + 0.02), v3(at(W, 0.05), yb + 0.02), v3(at(W, -0.02), yb + 0.02), v3(at(0, -0.02), ya + 0.02),
            z ? .zinc : .plain, k, n: V3(0, 1, 0))
    }
}

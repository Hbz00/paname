import AppKit
import Metal
import simd

/// Leaves and flowers, drawn once at launch. Single leaves serve the trees close by; pictures of leafy shoots and whole boughs, put together from the very same single leaves, serve those further away.
final class Foliage {
    static let shared = Foliage()
    /// one leaf: corners at the stalk, right, tip and left of a square whose diagonal is the middle rib, folded along that rib
    // sky: how free each corner is of the leaves above it in the same shoot
    struct Blade { var s: V3, r: V3, t: V3, l: V3, n: V3, nr: V3, nl: V3, cell: Int, tone: V3, sky = V4(1, 1, 1, 1) }
    /// leaves on twigs. x to the side, y along the twig, z up through the leaves. `hull`: eight corners round everything, `cover`: square metres hidden behind it
    struct Shoot { var blades: [Blade] = [], twigs: [(V3, V3, Float)] = [], hull: [V2] = [], cover: Float = 0 }
    // side of the window that is pictured, and where it starts along the twig
    static let cell = 256, shootBox: (Float, Float) = (0.98, -0.03), boughBox: (Float, Float) = (2.3, -0.12)
    private(set) var shoots: [[Shoot]] = [[], []], boughs: [[Shoot]] = [[], []]  // plane, lime
    private var art: [Level] = [], artN: [Level] = [], sheet: [Level] = [], sheetN: [Level] = []

    /// the same picture at half, a quarter ... of its size; colours are linear and already multiplied by how much of the point is covered
    struct Level { var w: Int, h: Int, px: [V4] }

    init() {
        (art, artN) = Foliage.drawings()
        for sp in 0..<2 {
            shoots[sp] = (0..<8).map { Foliage.shoot($0, sp == 1) }
            boughs[sp] = (0..<8).map { Foliage.bough($0, shoots[sp]) }
        }
        let C = Foliage.cell, W = C * 8, H = C * 4
        var c = [V4](repeating: .zero, count: W * H), n = [V4](repeating: V4(0, 0, 1, 1), count: W * H)
        let lock = NSLock()
        var hulls: [Int: ([V2], Float)] = [:]
        c.withUnsafeMutableBufferPointer { cp in
            n.withUnsafeMutableBufferPointer { np in
                let co = cp.baseAddress!, no = np.baseAddress!
                DispatchQueue.concurrentPerform(iterations: 32) { i in
                    let sp = i / 16, far = i % 16 > 7, k = i % 8, (box, y0) = far ? Foliage.boughBox : Foliage.shootBox
                    let (a, b, hull, cover) = self.picture(far ? self.boughs[sp][k] : self.shoots[sp][k], box, y0)
                    lock.lock()
                    hulls[i] = (hull, cover)
                    lock.unlock()
                    for y in 0..<C {
                        for x in 0..<C {
                            let o = ((i / 8) * C + y) * W + k * C + x
                            co[o] = a[y * C + x]
                            no[o] = b[y * C + x]
                        }
                    }
                }
            }
        }
        for (i, h) in hulls {
            let sp = i / 16, k = i % 8
            if i % 16 > 7 {
                boughs[sp][k].hull = h.0
                boughs[sp][k].cover = h.1
            } else {
                shoots[sp][k].hull = h.0
                shoots[sp][k].cover = h.1
            }
        }
        (sheet, sheetN) = Foliage.shrink(c, n, W, H, 8, 4)
    }
    /// where a leaf, shoot or bough lies in its picture; v runs down
    static func leafUV(_ c: Int) -> (V2, V2) { (V2(Float(c % 4) / 4, Float(c / 4) / 2), V2(0.25, 0.5)) }
    static func cardUV(_ sp: Int, _ far: Bool, _ k: Int, _ p: V2) -> V2 {
        let (box, y0) = far ? boughBox : shootBox
        return V2(
            (Float(k) + clampf(p.x / box + 0.5, 0.004, 0.996)) / 8,
            (Float(sp * 2 + (far ? 1 : 0)) + 1 - clampf((p.y - y0) / box, 0.004, 0.996)) / 4)
    }
    /// how a shoot arches over: height of the leaves above its base
    static func sag(_ p: V2, _ far: Bool) -> Float {
        far ? 0.22 - 0.20 * p.x * p.x - 0.11 * p.y * p.y : 0.07 - 0.34 * p.x * p.x - 0.20 * p.y * p.y
    }

    func install(_ m: Materials) {
        m.set(.blade, (up(m, art, true), up(m, artN, false)), Materials.F.leaf | Materials.F.cut, rough: 0.5, sss: 1)
        m.set(.foliage, (up(m, sheet, true), up(m, sheetN, false)), Materials.F.leaf | Materials.F.cut, rough: 0.5, sss: 1)
        if M.count > M.clipped.rawValue {
            let (leaf, veins) = Self.palmate()
            m.set(.palmate, (up(m, leaf, true), up(m, veins, false)), Materials.F.leaf | Materials.F.cut, rough: 0.5, sss: 1)
            let (a, b) = clipped(leaf[1])
            m.set(.clipped, (up(m, a, true), up(m, b, false)), Materials.F.leaf | Materials.F.cut, rough: 0.5, sss: 1)
        }
        art = []
        artN = []
        sheet = []
        sheetN = []
    }
    // Five or seven leaflets meet at one stalk. Each rolls away from its own midrib.
    private static func palmate() -> ([Level], [Level]) {
        let side = 128
        var colour = [V4](repeating: .zero, count: side * side * 2), normal = colour
        for cell in 0...1 {
            let pairs = 2 + cell
            for j in -pairs...pairs {
                let a = Float(j) * (cell == 0 ? 0.61 : 0.49)
                let axis = V2(sin(a), cos(a)), across = V2(axis.y, -axis.x)
                let length: Float = 0.735 - abs(a) * 0.206
                let width: Float = (cell == 0 ? 0.124 : 0.103) * (1 - 0.21 * abs(a))
                for y in 0..<side {
                    for x in 0..<side {
                        let p = (V2(Float(x), Float(y)) + 0.5) / Float(side)
                        let q = V2(p.x - 0.5, 0.779 - p.y)
                        let i = (2 * y + cell) * side + x
                        if j == 0 && abs(q.x) < 0.009 && q.y < 0.03 && p.y < 0.997 {
                            colour[i] = V4(0.16, 0.133, 0.046, 1)
                            normal[i] = V4(0, 0, 0.85, 1)
                        }
                        let t = simd_dot(q, axis) / length
                        if t <= 0 || t >= 1 { continue }
                        let s = simd_dot(q, across) / width
                        let tooth = t * 17 - abs(s) * 1.3
                        let edge = sin(.pi * t) * (0.68 + 0.68 * t) + 0.068 * (tooth - floor(tooth))
                        if abs(s) > edge { continue }
                        let veinPhase = t * 9 - abs(s) * 1.12
                        let vein = abs(veinPhase - round(veinPhase))
                        let rib = smooth(0.077, 0.01, abs(s)) + 0.36 * smooth(0.115, 0.03, vein)
                        let shade = 0.68 + t * 0.31 + s * 0.11 + 0.11 * sin(a * 9)
                        let c = V3(0.057, 0.131, 0.048) * shade + V3(0.067, 0.087, 0.036) * rib
                        colour[i] = V4(c, 1)
                        let tilt = across * (s * 0.38) + axis * (t - 0.5) * 0.32
                        normal[i] = V4(tilt.x, -tilt.y, 0.61 + 0.38 * t, 1)
                    }
                }
            }
        }
        return shrink(colour, normal, side * 2, side, 2, 1)
    }

    // The same palmate leaves form the backing behind the live twigs.
    private func clipped(_ leaf: Level) -> ([Level], [Level]) {
        var g = RNG(7750)
        var patch = Shoot()
        // A shared tone keeps each hand of leaves visible in the smaller copies.
        for i in 0..<121 {
            let x = Float(i % 11) + g.r(-0.41, 0.41)
            let y = Float(i / 11) + g.r(-0.41, 0.41)
            let p = V3((x - 5) * 0.221, (y - 5) * 0.221, g.r(-0.21, 0.21))
            let light = g.r(0.61, 1.39)
            let turn = g.r(0, 6.283)
            for j in 0..<4 {
                let a = turn + Float(j) * 1.57 + g.r(-0.36, 0.36)
                let x = V3(cos(a), sin(a), g.r(-0.45, 0.45))
                let y = V3(-sin(a), cos(a), g.r(-0.52, 0.33))
                let size = g.r(0.192, 0.232)
                let w = x * (size * 0.5), h = y * size
                let n = simd_normalize(simd_cross(x, y))
                let tint = V3(repeating: light * g.r(0.91, 1.18))
                patch.blades.append(
                    Blade(
                        s: p - w, r: p + w, t: p + w + h, l: p - w + h, n: n,
                        nr: simd_normalize(n + x * 0.38), nl: simd_normalize(n - x * 0.38), cell: g.i(2), tone: tint))
            }
        }
        let (c, n, _, _) = picture(patch, 2.78, -1.39, leaf: leaf)
        return Self.shrink(c, n, Self.cell, Self.cell, 1, 1)
    }

    private func up(_ m: Materials, _ l: [Level], _ colour: Bool) -> UInt32 {
        let d = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: colour ? .rgba8Unorm_srgb : .rgba8Unorm, width: l[0].w, height: l[0].h, mipmapped: true)
        d.mipmapLevelCount = l.count
        d.usage = .shaderRead
        d.storageMode = .shared
        let t = GPU.need(GPU.dev.makeTexture(descriptor: d))
        func e(_ x: Float) -> UInt8 {
            let c = clampf(x, 0, 1)
            return UInt8((c < 0.0031308 ? c * 12.92 : 1.055 * pow(c, 1 / 2.4) - 0.055) * 255 + 0.5)
        }
        func u(_ x: Float) -> UInt8 { UInt8(clampf(x, 0, 1) * 255 + 0.5) }
        for (k, q) in l.enumerated() {
            var b = [UInt8](repeating: 0, count: q.w * q.h * 4)
            b.withUnsafeMutableBufferPointer { p in
                let o = p.baseAddress!
                q.px.withUnsafeBufferPointer { s in
                    for i in 0..<(q.w * q.h) {
                        let c = s[i]
                        if colour {
                            o[i * 4] = e(c.x)
                            o[i * 4 + 1] = e(c.y)
                            o[i * 4 + 2] = e(c.z)
                        } else {
                            o[i * 4] = u(c.x * 0.5 + 0.5)
                            o[i * 4 + 1] = u(c.y * 0.5 + 0.5)
                            o[i * 4 + 2] = u(c.z)
                        }
                        o[i * 4 + 3] = u(c.w)
                    }
                }
            }
            t.replace(region: MTLRegionMake2D(0, 0, q.w, q.h), mipmapLevel: k, withBytes: b, bytesPerRow: q.w * 4)
        }
        let r = m.add(t)
        m.exact.insert(r)
        return r
    }

    // MARK: smaller and smaller copies
    static let edge: Float = 0.42  // the shaders cut where less than this is covered
    /// halves a picture again and again. Leaves would melt away or clot together as they shrink, so every copy is given back the share of covered points the full picture has, cell by cell; empty points take the colour of their neighbours
    static func shrink(_ c: [V4], _ n: [V4], _ w: Int, _ h: Int, _ nx: Int, _ ny: Int) -> ([Level], [Level]) {
        var a = [Level(w: w, h: h, px: c)], b = [Level(w: w, h: h, px: n)]
        while a.last!.w > 1 || a.last!.h > 1 {
            let s = a.last!, t = b.last!, W = max(1, s.w / 2), H = max(1, s.h / 2)
            var x = [V4](repeating: .zero, count: W * H), y = x
            for j in 0..<H {
                for i in 0..<W {
                    var q = V4.zero, r = V4.zero
                    for (dx, dy) in [(0, 0), (1, 0), (0, 1), (1, 1)] {
                        let o = min(j * 2 + dy, s.h - 1) * s.w + min(i * 2 + dx, s.w - 1), k = s.px[o]
                        q += k
                        r += t.px[o] * (k.w + 0.002)
                    }
                    x[j * W + i] = q / 4
                    let l = q.w + 0.008
                    y[j * W + i] = r / l
                }
            }
            a.append(Level(w: W, h: H, px: x))
            b.append(Level(w: W, h: H, px: y))
        }
        var gain = [Float](repeating: 1, count: nx * ny)
        let cw = w / nx, ch = h / ny
        var want = gain
        func share(_ l: Level, _ i: Int, _ k: Float) -> Float {
            let x0 = (i % nx) * l.w / nx, y0 = (i / nx) * l.h / ny, a = l.w / nx, b = l.h / ny
            var s = 0
            for y in y0..<(y0 + b) { for x in x0..<(x0 + a) where l.px[y * l.w + x].w * k >= edge { s += 1 } }
            return Float(s) / Float(a * b)
        }
        for i in 0..<(nx * ny) { want[i] = share(a[0], i, 1) }
        // colour first, from the smallest copy up, while the cover is still true
        var out = a
        for k in stride(from: a.count - 1, through: 0, by: -1) {
            let l = a[k]
            for j in 0..<l.h {
                for i in 0..<l.w {
                    let o = j * l.w + i, q = l.px[o]
                    var e = q.w > 0.02 ? q / q.w : V4.zero
                    if q.w <= 0.02, k + 1 < a.count {
                        let u = out[k + 1]
                        e = u.px[min(j / 2, u.h - 1) * u.w + min(i / 2, u.w - 1)]
                    }
                    e.w = q.w
                    out[k].px[o] = e
                }
            }
        }
        for k in 1..<a.count {
            let l = a[k]
            if cw >> k >= 8 && ch >> k >= 8 {
                for i in 0..<(nx * ny) {
                    var lo: Float = 0.3, hi: Float = 6
                    for _ in 0..<12 {
                        let m = (lo + hi) / 2
                        if share(l, i, m) < want[i] { lo = m } else { hi = m }
                    }
                    gain[i] = (lo + hi) / 2
                }
            }
            for j in 0..<l.h {
                for i in 0..<l.w {
                    let g = gain[min(j * ny / l.h, ny - 1) * nx + min(i * nx / l.w, nx - 1)]
                    out[k].px[j * l.w + i].w = min(1, l.px[j * l.w + i].w * g)
                }
            }
        }
        return (out, b)
    }

    // MARK: putting leaves together
    private static func shoot(_ seed: Int, _ lime: Bool) -> Shoot {
        var g = RNG(UInt64(900 + seed * 13 + (lime ? 500 : 0))), s = Shoot()
        func at(_ p: V2, _ z: Float = 0) -> V3 { V3(p.x, p.y, sag(p, false) + z) }
        let old = !lime && seed == 5 ? 9 : -1
        var count = 0
        func leaf(_ p: V2, _ an: Float, _ d: Float, _ young: Bool) {
            let pitch = g.r(-0.15, 0.55), roll = g.r(-0.55, 0.55), fold = g.r(0.12, 0.36), u = V3(sin(an), cos(an), 0), Z = V3(0, 0, 1)
            let a = simd_normalize(u * cos(pitch) - Z * sin(pitch)), n0 = simd_normalize(simd_cross(simd_cross(a, Z), a))
            let side0 = simd_cross(a, n0), w = side0 * cos(roll) + n0 * sin(roll), n = simd_cross(w, a)
            let o = at(p, g.r(-0.035, 0.045)), mid = o + a * d * 0.5, e = d * 0.5
            let y = young ? V3(1.16, 1.12, 1.08) : V3(1, 1, 1), b = g.r(0.84, 1.14)
            s.blades.append(
                Blade(
                    s: o, r: mid + (w * cos(fold) + n * sin(fold)) * e, t: o + a * d - n * d * g.r(0.02, 0.12),
                    l: mid + (n * sin(fold) - w * cos(fold)) * e, n: n, nr: simd_normalize(n * cos(fold) - w * sin(fold)),
                    nl: simd_normalize(n * cos(fold) + w * sin(fold)), cell: count == old ? 3 : (lime ? 4 + g.i(2) : (young ? 2 : g.i(2))),
                    tone: V3(g.r(0.92, 1.12), 1, g.r(0.8, 1.15)) * y * b))
            count += 1
        }
        func axis(_ a: V2, _ an0: Float, _ len: Float, _ n: Int) {
            var p = a, an = an0
            let bend = g.r(-0.3, 0.3)
            for i in 0..<n {
                let q = p + V2(sin(an), cos(an)) * len / Float(n)
                s.twigs.append((at(p), at(q), mix(0.0048, 0.0022, Float(i) / Float(n))))
                p = q
                an += bend / Float(n)
                let last = i == n - 1
                leaf(
                    p, an + (last ? g.r(-0.3, 0.3) : (i % 2 == 0 ? 1 : -1) * g.r(0.6, 1.25)),
                    (last ? 0.72 : 1) * (lime ? g.r(0.17, 0.23) : g.r(0.145, 0.225)), last)
            }
        }
        axis(V2(0, 0), g.r(-0.12, 0.12), 0.68, 8)
        let k: Float = seed % 2 == 0 ? 1 : -1
        axis(V2(0, 0.10), k * g.r(0.75, 1.05), g.r(0.30, 0.40), 5)
        axis(V2(0, 0.25), -k * g.r(0.7, 1.0), g.r(0.28, 0.38), 5)
        if seed % 3 != 0 { axis(V2(0, 0.41), k * g.r(0.6, 0.85), 0.24, 3) }
        for i in s.blades.indices {
            let b = s.blades[i], mid = (b.s + b.t) * 0.5
            func free(_ p: V3) -> Float {
                let q = p + (mid - p) * 0.35
                var f: Float = 1
                for (j, o) in s.blades.enumerated() where j != i {
                    func inside(_ a: V3, _ b: V3, _ c: V3) -> Bool {
                        func e(_ a: V3, _ b: V3) -> Bool { (b.x - a.x) * (q.y - a.y) - (b.y - a.y) * (q.x - a.x) < 0 }
                        let x = e(a, b), y = e(b, c), z = e(c, a)
                        return x == y && y == z
                    }
                    let m = (o.s + o.t) * 0.5
                    if m.z > mid.z + 0.004 && (inside(o.s, o.r, o.t) || inside(o.s, o.t, o.l)) { f *= 0.55 }
                }
                return f
            }
            s.blades[i].sky = V4(free(b.s), free(b.r), free(b.t), free(b.l))
        }
        return s
    }
    private static func bough(_ seed: Int, _ all: [Shoot]) -> Shoot {
        var g = RNG(UInt64(1700 + seed * 31)), s = Shoot()
        func at(_ p: V2) -> V3 { V3(p.x, p.y, sag(p, true)) }
        var p = V2(0, 0), an = g.r(-0.1, 0.1)
        let n = 10, bend = g.r(-0.35, 0.35)
        for i in 0..<n {
            let q = p + V2(sin(an), cos(an)) * 0.135
            s.twigs.append((at(p), at(q), mix(0.013, 0.004, Float(i) / Float(n))))
            p = q
            an += bend / Float(n)
            let last = i == n - 1, sd: Float = (i + seed) % 2 == 0 ? 1 : -1, a = an + (last ? 0 : sd * g.r(0.5, 1.25)), tx = g.r(-0.5, 0.5),
                ty = g.r(-0.6, 0.6), k = g.r(0.85, 1.05), e = last ? p : p + V2(sin(a), cos(a)) * g.r(0.02, 0.26)
            let y = simd_normalize(V3(sin(a), cos(a), sin(tx))), z0 = V3(sin(ty), 0, cos(ty)), z = simd_normalize(z0 - y * simd_dot(z0, y)),
                x = simd_cross(y, z), o = at(e)
            s.twigs.append((at(p), o, 0.006))
            func T(_ v: V3) -> V3 { o + (x * v.x + y * v.y + z * v.z) * k }
            func R(_ v: V3) -> V3 { x * v.x + y * v.y + z * v.z }
            let sh = all[(i * 3 + seed) % 8], br = g.r(0.88, 1.10)
            for b in sh.blades {
                s.blades.append(
                    Blade(s: T(b.s), r: T(b.r), t: T(b.t), l: T(b.l), n: R(b.n), nr: R(b.nr), nl: R(b.nl), cell: b.cell, tone: b.tone * br))
            }
            for w in sh.twigs { s.twigs.append((T(w.0), T(w.1), w.2)) }
        }
        return s
    }

    /// draws a shoot flat onto one cell of the sheet: colour and cover, slope and how deep each leaf lies under the others. Also returns the eight corners round it and its area
    private func picture(_ s: Shoot, _ box: Float, _ y0: Float, leaf: Level? = nil) -> ([V4], [V4], [V2], Float) {
        let C = Foliage.cell, SS = leaf == nil ? 3 : 2, N = C * SS, k = Float(N) / box
        var z = [Float](repeating: -99, count: N * N), col = [V3](repeating: .zero, count: N * N),
            nor = [V3](repeating: V3(0, 0, 1), count: N * N)
        func px(_ p: V3) -> V2 { V2((p.x / box + 0.5) * Float(N), (1 - (p.y - y0) / box) * Float(N)) }
        func tri(_ a: V3, _ b: V3, _ c: V3, _ f: (Float, Float, Float) -> (V3, V3)?) {
            let A = px(a), B = px(b), D = px(c), ar = cross2(B - A, D - A)
            if abs(ar) < 1e-5 { return }
            let x0 = max(0, Int(min(A.x, B.x, D.x))), x1 = min(N - 1, Int(max(A.x, B.x, D.x)) + 1), ya = max(0, Int(min(A.y, B.y, D.y))),
                yb = min(N - 1, Int(max(A.y, B.y, D.y)) + 1)
            if x0 > x1 || ya > yb { return }
            for y in ya...yb {
                for x in x0...x1 {
                    let P = V2(Float(x) + 0.5, Float(y) + 0.5), u = cross2(B - P, D - P) / ar, v = cross2(D - P, A - P) / ar, w = 1 - u - v
                    if u < 0 || v < 0 || w < 0 { continue }
                    let h = a.z * u + b.z * v + c.z * w, o = y * N + x
                    if h <= z[o] { continue }
                    if let (q, m) = f(u, v, w) {
                        z[o] = h
                        col[o] = q
                        nor[o] = m
                    }
                }
            }
        }
        for (a, b, r) in s.twigs {
            let d = b - a, l = simd_normalize(V3(d.y, -d.x, 0) + V3(1e-6, 0, 0)), e = max(r, box / Float(C) * 0.42)
            let q = V3(0.115, 0.085, 0.05)
            let f: (Float) -> (V3, V3) = { t in (q, simd_normalize(l * t + V3(0, 0, 0.6))) }
            tri(a - l * e, a + l * e, b + l * e) { u, v, w in f(v + w - u) }
            tri(a - l * e, b + l * e, b - l * e) { u, v, w in f(v - u - w) }
        }
        let size = simd_distance(s.blades[0].s, s.blades[0].t) * 0.707 * k,
            lv = max(0, min(art.count - 3, Int(log2(Float(Foliage.cell) / size) + 0.3))), im = leaf ?? art[lv], cw = leaf?.h ?? (im.w / 4)
        im.px.withUnsafeBufferPointer { src in
            for b in s.blades {
                let cl = b.cell == 3 ? 0 : b.cell, cx = (cl % 4) * cw, cy = (cl / 4) * cw
                func get(_ u: Float, _ v: Float) -> V3? {
                    let q = src[(cy + min(cw - 1, Int(v * Float(cw)))) * im.w + cx + min(cw - 1, Int(u * Float(cw)))]
                    return q.w < 0.5 ? nil : V3(q.x, q.y, q.z) * b.tone
                }
                tri(b.s, b.r, b.t) { u, v, w in get(v + w, u + v).map { ($0, simd_normalize(b.n * (u + w) + b.nr * v)) } }
                tri(b.s, b.t, b.l) { u, v, w in get(v, u).map { ($0, simd_normalize(b.n * (u + v) + b.nl * w)) } }
            }
        }
        // how much hangs over each point
        var c = [V4](repeating: .zero, count: C * C), n = [V4](repeating: V4(0, 0, 1, 1), count: C * C), hid = 0
        var ext = [Float](repeating: -9, count: 8)
        let ring = (0..<10).map { i -> (Int, Int) in
            let r = 0.012 + 0.075 * (Float(i) / 9), a = Float(i) * 2.39996
            return (Int(cos(a) * r * k), Int(sin(a) * r * k))
        }
        for y in 0..<C {
            for x in 0..<C {
                var q = V3.zero, m = V3.zero, a: Float = 0, t: Float = 0
                for j in 0..<SS {
                    for i in 0..<SS {
                        let X = x * SS + i, Y = y * SS + j, o = Y * N + X
                        if z[o] < -50 { continue }
                        var oc: Float = 0
                        for (dx, dy) in ring {
                            let xx = X + dx, yy = Y + dy
                            if xx < 0 || yy < 0 || xx >= N || yy >= N { continue }
                            oc += clampf((z[yy * N + xx] - z[o] - 0.012) / 0.07, 0, 1)
                        }
                        oc /= 10
                        q += col[o] * (1 - 0.45 * oc)
                        m += nor[o]
                        t += 1 - 0.8 * oc
                        a += 1
                    }
                }
                if a > 0 {
                    hid += Int(a)
                    let f = Float(SS * SS)
                    c[y * C + x] = V4(q / f, a / f)
                    m /= a
                    n[y * C + x] = V4(m.x, -m.y, t / a, 1)
                    let p = V2((Float(x) + 0.5) / Float(C) - 0.5, 0) * box + V2(0, y0 + (1 - (Float(y) + 0.5) / Float(C)) * box)
                    if a > 2 {
                        for e in 0..<8 {
                            let w = Float(e) * .pi / 4
                            ext[e] = max(ext[e], p.x * cos(w) + p.y * sin(w))
                        }
                    }
                }
            }
        }
        let hull = (0..<8).map { i -> V2 in
            let a = Float(i) * .pi / 4, b = a + .pi / 4, p = ext[i] + 0.006, q = ext[(i + 1) % 8] + 0.006,
                det = cos(a) * sin(b) - sin(a) * cos(b)
            return V2((p * sin(b) - q * sin(a)) / det, (q * cos(a) - p * cos(b)) / det)
        }
        return (c, n, hull, Float(hid) / (k * k))
    }

    // MARK: single leaves
    /// four leaves of a plane tree (two full grown, one young, one turning), two sprigs of lime, geranium leaves and a geranium flower; second picture: slope of the blade in x and y, shine in z
    private static func drawings() -> ([Level], [Level]) {
        let S = 512, W = S * 4, H = S * 2
        func paint(_ h: Bool) -> [UInt8] {
            var b = [UInt8](repeating: 0, count: W * H * 4)
            b.withUnsafeMutableBytes { p in
                let c = GPU.need(
                    CGContext(
                        data: p.baseAddress!, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
                c.translateBy(x: 0, y: CGFloat(H))
                c.scaleBy(x: 1, y: -1)
                c.setLineCap(.round)
                c.setLineJoin(.round)
                for i in 0..<8 {
                    c.saveGState()
                    c.clip(to: CGRect(x: (i % 4) * S, y: (i / 4) * S, width: S, height: S))
                    c.translateBy(x: CGFloat((i % 4) * S), y: CGFloat((i / 4) * S))
                    one(c, i, CGFloat(S), h)
                    c.restoreGState()
                }
            }
            return b
        }
        let a = paint(false), q = paint(true), w = W / 2, hh = H / 2
        var c = [V4](repeating: .zero, count: w * hh), n = c
        let lin = (0..<256).map { i -> Float in
            let x = Float(i) / 255
            return x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4)
        }
        for y in 0..<hh {
            for x in 0..<w {
                var s = V4.zero, hs = V4.zero
                for (dx, dy) in [(0, 0), (1, 0), (0, 1), (1, 1)] {
                    let o = ((y * 2 + dy) * W + x * 2 + dx) * 4, al = Int(a[o + 3])
                    if al > 0 {
                        func l(_ k: Int) -> Float { lin[min(255, Int(a[o + k]) * 255 / al)] }
                        let f = Float(al) / 255
                        s += V4(l(0) * f, l(1) * f, l(2) * f, f)
                    }
                    hs += V4(Float(q[o]), Float(q[o + 1]), 0, Float(q[o + 3])) / 255
                }
                c[y * w + x] = s / 4
                n[y * w + x] = hs / 4
            }
        }
        // height becomes slope
        var m = n
        for y in 0..<hh {
            for x in 0..<w {
                func at(_ i: Int, _ j: Int) -> Float {
                    let k = n[clamp(j, hh) * w + clamp(i, w)]
                    return k.w > 0.5 ? k.x / k.w : n[y * w + x].x / max(n[y * w + x].w, 0.01)
                }
                func clamp(_ i: Int, _ e: Int) -> Int { min(max(i, 0), e - 1) }
                let dx = at(x - 1, y) - at(x + 1, y), dy = at(x, y - 1) - at(x, y + 1)
                let v = simd_normalize(V3(dx * 3.2, dy * 3.2, 1))
                let k = n[y * w + x]
                m[y * w + x] = V4(v.x, v.y, k.w > 0.02 ? k.y / k.w : 0.5, 1)
            }
        }
        return shrink(c, m, w, hh, 4, 2)
    }

    private static func one(_ c: CGContext, _ i: Int, _ S: CGFloat, _ h: Bool) {
        var g = RNG(UInt64(60 + i))
        func rr(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * CGFloat(g.f()) }
        /// from now on (0,0) is the stalk end and (0,1) the tip, x to the right
        func along(_ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat) {
            let ux = x1 - x0, uy = y1 - y0
            c.concatenate(CGAffineTransform(a: -uy, b: ux, c: ux, d: uy, tx: x0, ty: y0))
        }
        func blade(
            _ p: CGPath, _ base: CGColor, _ dark: CGColor, _ light: CGColor, _ spots: Int, _ veins: [(CGPoint, CGPoint, CGFloat)],
            _ vein: CGColor, shine: CGFloat = 0.46
        ) {
            c.saveGState()
            c.addPath(p)
            c.setFillColor(h ? col(0.5, shine, 0) : base)
            c.fillPath()
            c.addPath(p)
            c.clip()
            if h {
                for (a, b, w) in veins {
                    for k in 0..<4 {
                        c.line(a.x, a.y, b.x, b.y, w * (5 - CGFloat(k)) * 1.6, col(0.5 - 0.09 * CGFloat(k), shine + 0.03, 0, 0.55))
                    }
                }
            } else {
                for _ in 0..<spots {
                    let x = rr(-0.5, 0.5), y = rr(0, 1), r = rr(0.02, 0.12)
                    c.ell(x - r, y - r * 0.8, r * 2, r * 1.6, (g.chance(0.55) ? dark : light).copy(alpha: rr(0.05, 0.20))!)
                }
                for (a, b, w) in veins {
                    let n = 5
                    for k in 0..<n {
                        let t0 = CGFloat(k) / CGFloat(n), t1 = CGFloat(k + 1) / CGFloat(n)
                        c.line(
                            a.x + (b.x - a.x) * t0, a.y + (b.y - a.y) * t0, a.x + (b.x - a.x) * t1, a.y + (b.y - a.y) * t1,
                            w * (1.15 - t0 * 0.8), vein)
                    }
                }
            }
            c.restoreGState()
        }
        func P(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
        /// a margin through these points, teeth pointed, bays between them rounded
        func margin(_ r: [(CGFloat, CGFloat)], _ j: CGFloat) -> CGPath {
            let p = CGMutablePath()
            func side(_ s: CGFloat, _ q: [(CGFloat, CGFloat)]) {
                var last = p.currentPoint
                for (k, e) in q.enumerated() {
                    let end = k == q.count - 1, t = end ? P(0, e.1) : P(s * e.0 + rr(-j, j), e.1 + rr(-j, j)),
                        m = P((last.x + t.x) / 2, (last.y + t.y) / 2)
                    p.addQuadCurve(to: t, control: P(m.x * 0.955, m.y + (0.45 - m.y) * 0.045))
                    last = t
                }
            }
            p.move(to: P(0, r[0].1))
            side(1, Array(r.dropFirst()))
            let back = Array(r.dropLast().reversed())
            side(-1, back)
            p.closeSubpath()
            return p
        }
        let m: CGFloat = 5
        if i < 4 {  // plane tree: five pointed lobes, coarse teeth
            along(m, S - m, S - m, m)
            let k: CGFloat = [0, 0.045, 0.02, 0.01][i]
            let r: [(CGFloat, CGFloat)] = [
                (0, 0.135), (0.055, 0.118), (0.15, 0.165), (0.225, 0.238), (0.315, 0.330), (0.285, 0.375), (0.36, 0.43), (0.348, 0.468),
                (0.462, 0.548), (0.365, 0.578), (0.345, 0.640), (0.27 - k, 0.612 - k * 0.6), (0.172 - k, 0.598 - k),
                (0.20 - k * 0.5, 0.685), (0.262, 0.748), (0.190, 0.772), (0.188, 0.852), (0.105, 0.868), (0, 0.995)
            ]
            let j = P(0, 0.135), s: CGFloat = 1
            var v: [(CGPoint, CGPoint, CGFloat)] = [(j, P(0, 0.97), 0.013)]
            for q in [s, -s] {
                v += [(j, P(q * 0.44, 0.545), 0.011), (P(q * 0.02, 0.15), P(q * 0.295, 0.328), 0.008)]
                for (y, x, z) in [(0.34, 0.15, 0.50), (0.47, 0.155, 0.63), (0.60, 0.20, 0.735), (0.72, 0.15, 0.84), (0.83, 0.07, 0.92)]
                    as [(CGFloat, CGFloat, CGFloat)]
                { v.append((P(0, y), P(q * x, z), 0.0055)) }
                for (t, x, z) in [(0.35, 0.10, 0.36), (0.45, 0.32, 0.33), (0.6, 0.23, 0.55), (0.62, 0.36, 0.42), (0.8, 0.34, 0.62)]
                    as [(CGFloat, CGFloat, CGFloat)]
                { v.append((P(q * 0.44 * t, 0.135 + 0.41 * t), P(q * x, z), 0.005)) }
            }
            c.line(
                0, 0.0, 0, 0.15, 0.017,
                h ? col(0.5, 0.5, 0) : [col(0.45, 0.47, 0.26), col(0.45, 0.47, 0.26), col(0.55, 0.60, 0.32), col(0.62, 0.50, 0.24)][i])
            let tone: [(CGColor, CGColor, CGColor, CGColor)] = [
                (col(0.280, 0.385, 0.175), col(0.19, 0.29, 0.11), col(0.38, 0.47, 0.23), col(0.50, 0.56, 0.33, 0.8)),
                (col(0.265, 0.370, 0.180), col(0.18, 0.27, 0.12), col(0.36, 0.45, 0.24), col(0.48, 0.55, 0.33, 0.8)),
                (col(0.355, 0.460, 0.205), col(0.28, 0.38, 0.15), col(0.45, 0.54, 0.27), col(0.57, 0.62, 0.36, 0.75)),
                (col(0.50, 0.50, 0.20), col(0.36, 0.42, 0.17), col(0.45, 0.36, 0.17), col(0.44, 0.50, 0.24, 0.9))
            ]
            blade(margin(r, 0.011), tone[i].0, tone[i].1, tone[i].2, i == 3 ? 60 : 34, v, tone[i].3)
        } else if i < 6 {  // lime: heart-shaped leaves on a thin stalk
            along(m, S - m, S - m, m)
            let st = h ? col(0.5, 0.5, 0) : col(0.40, 0.36, 0.20)
            c.line(0, 0, 0.01, 0.62, 0.012, st)
            func heart(_ x: CGFloat, _ y: CGFloat, _ a: CGFloat, _ z: CGFloat, _ t: CGFloat) {
                c.saveGState()
                c.translateBy(x: x, y: y)
                c.rotate(by: -a)
                c.scaleBy(x: z, y: z)
                c.line(0, 0, 0, 0.2, 0.03, st)
                var r: [(CGFloat, CGFloat)] = [(0, 0.20), (0.12, 0.13), (0.27, 0.16)]
                for q in 0..<9 {
                    let t = CGFloat(q) / 9, y = 0.24 + t * 0.62, x = 0.43 * pow(sin(.pi * (0.36 + 0.60 * t)), 0.8)
                    r.append((x, y))
                    r.append((x * 0.965, y + 0.035))
                }
                r.append((0.05, 0.92))
                r.append((0, 1.03))
                var v: [(CGPoint, CGPoint, CGFloat)] = [(P(0, 0.2), P(0, 0.97), 0.022)]
                for q in [CGFloat(1), -1] {
                    for (y0, x, y1) in [(0.20, 0.36, 0.30), (0.30, 0.37, 0.50), (0.44, 0.30, 0.68), (0.60, 0.18, 0.82)]
                        as [(CGFloat, CGFloat, CGFloat)]
                    { v.append((P(0, y0), P(q * x, y1), 0.012)) }
                }
                blade(
                    margin(r, 0.006), col(0.30 * t, 0.41 * t, 0.17 * t), col(0.2, 0.3, 0.1), col(0.4, 0.5, 0.22), 14, v,
                    col(0.50, 0.57, 0.31, 0.8))
                c.restoreGState()
            }
            heart(0, 0.10, -0.95, 0.40, 0.92)
            heart(0, 0.20, 0.95, 0.41, 0.98)
            heart(0, 0.42, -0.72, i == 4 ? 0.40 : 0.36, 1.05)
            if i == 5 { heart(0, 0.47, 0.75, 0.37, 1.0) }
            heart(0.01, 0.57, 0.05, 0.42, 1.12)
        } else if i == 6 {  // geranium leaves: round, scalloped, a dark ring inside
            c.concatenate(CGAffineTransform(a: S, b: 0, c: 0, d: -S, tx: S / 2, ty: S))
            for (x, y, z, t) in [
                (-0.26, 0.40, 0.20, 0.8), (0.27, 0.36, 0.20, 0.8), (0.02, 0.62, 0.21, 0.88), (-0.27, 0.72, 0.17, 0.95),
                (0.29, 0.68, 0.18, 0.95), (-0.02, 0.33, 0.21, 1.0), (0.03, 0.83, 0.15, 1.08), (-0.17, 0.55, 0.16, 1.06),
                (0.17, 0.50, 0.15, 1.1)
            ] as [(CGFloat, CGFloat, CGFloat, CGFloat)] {
                c.line(x * 0.3, 0.02, x, y, 0.012, h ? col(0.5, 0.5, 0) : col(0.34, 0.42, 0.20))
                c.saveGState()
                c.translateBy(x: x, y: y)
                c.rotate(by: rr(-0.9, 0.9))
                let p = CGMutablePath()
                for k in 0...48 {
                    let a = CGFloat(k) / 48 * 2 * .pi, w = z * (0.93 + 0.07 * cos(a * 9)) * (1 - 0.55 * exp(-pow((a - .pi) / 0.22, 2)))
                    let q = P(sin(a) * w, cos(a) * w)
                    k == 0 ? p.move(to: q) : p.addLine(to: q)
                }
                p.closeSubpath()
                var v: [(CGPoint, CGPoint, CGFloat)] = []
                for k in -3...3 {
                    let a = CGFloat(k) * 0.72
                    v.append((P(0, 0), P(sin(a) * z * 0.9, cos(a) * z * 0.9), 0.006))
                }
                blade(p, col(0.27 * t, 0.42 * t, 0.17 * t), col(0.2, 0.3, 0.1), col(0.4, 0.5, 0.2), 10, v, col(0.42, 0.54, 0.28, 0.6))
                if !h {
                    c.addPath(p)
                    c.clip()
                    c.setLineWidth(z * 0.20)
                    c.setStrokeColor(col(0.16, 0.20, 0.09, 0.30))
                    c.strokeEllipse(in: CGRect(x: -z * 0.55, y: -z * 0.55, width: z * 1.1, height: z * 1.1))
                }
                c.restoreGState()
            }
        } else {  // geranium flower: a ball of five-petalled blossoms, pale so that the vertex colour can tint it
            c.concatenate(CGAffineTransform(a: S, b: 0, c: 0, d: -S, tx: S / 2, ty: S))
            c.line(0, 0, 0, 0.5, 0.022, h ? col(0.5, 0.5, 0) : col(0.36, 0.40, 0.22))
            for k in 0..<34 {
                let a = CGFloat(k) * 2.39996, q = (CGFloat(33 - k) / 33).squareRoot() * 0.34, x = cos(a) * q, y = 0.58 + sin(a) * q * 0.92,
                    z = rr(0.085, 0.115), t = 0.70 + 0.28 * CGFloat(k) / 33, tw = rr(0, 6)
                for e in 0..<5 {
                    let b = tw + CGFloat(e) * 1.2566, px = x + cos(b) * z * 0.52, py = y + sin(b) * z * 0.52, w = z * 0.42
                    let l = t * rr(0.88, 1.06)
                    c.ell(px - w, py - w, w * 2, w * 2, h ? col(0.35 + 0.35 * t, 0.55, 0) : col(l, l * 0.97, l * 0.97))
                }
                c.ell(x - z * 0.14, y - z * 0.14, z * 0.28, z * 0.28, h ? col(0.45, 0.5, 0) : col(t * 0.75, t * 0.62, t * 0.6))
            }
        }
    }
}

import Metal
import simd
import Foundation

/// The outside of a whole head of hair as one thin skin. Close by it lies hidden between the strips and closes the gaps between them; from a few steps away it is the hair itself, with one clean outline, while the strips thin out and vanish.
/// It is found by filling a box of small cells with all strips, softening that, and drawing a surface where it is half full.
struct Mane {
    /// sixteen bytes a point. Must match HDot in 36_hair.metal. `show`: how far above the scalp, so that it fades out at the hairline; `deep`: how thick the hair is below it, so that it can step back when one comes close; `run`: how close to the lower ends, where only the strips themselves are seen close by; `free`: how freely it swings with the head
    struct Dot {
        var x: Float16, y: Float16, z: Float16, n: UInt16, t: UInt16, tone: UInt8, ao: UInt8, show: UInt8, deep: UInt8, run: UInt8,
            free: UInt8
    }
    var dot: [Dot] = [], tri: [UInt16] = []
    /// how the surface of this hairdo looks: 0 strands, 1 curls that can be told apart, 2 tight coils, 3 ropes, 4 strands cut short: such hair lies on the skin of the head all over, from the crown to the nape
    static func kind(_ s: Hair.Style) -> Int {
        switch s {
        case .afro, .afroShort: return 2
        case .curly, .curlyShort: return 1
        case .locs: return 3
        case .crop, .part, .quiff, .pixie: return 4
        default: return 0
        }
    }

    static func unoct(_ q: UInt16) -> V3 {
        let x = max(Float(Int8(bitPattern: UInt8(q & 255))) / 127, -1), y = max(Float(Int8(bitPattern: UInt8(q >> 8))) / 127, -1),
            z = 1 - abs(x) - abs(y), t = max(-z, 0)
        return simd_normalize(V3(x + (x >= 0 ? -t : t), y + (y >= 0 ? -t : t), z))
    }
    static func oct(_ m: V3) -> UInt16 {
        let e = m / (abs(m.x) + abs(m.y) + abs(m.z))
        var h = V2(e.x, e.y)
        if e.z < 0 { h = V2((1 - abs(e.y)) * (e.x >= 0 ? 1 : -1), (1 - abs(e.x)) * (e.y >= 0 ? 1 : -1)) }
        let a = UInt16(UInt8(bitPattern: Int8(clampf(h.x, -1, 1) * 127))), b = UInt16(UInt8(bitPattern: Int8(clampf(h.y, -1, 1) * 127)))
        return a | b << 8
    }

    /// `h`: size of a cell in metres
    init?(_ g: Hair.Groom, _ s: Hair.Skull, _ h: Float) {
        let list = (g.long + g.short + g.locks).filter { $0.look != .single && $0.look != .stub && $0.p.count > 2 }
        if list.count < 40 { return nil }
        var lo = V3(repeating: 9), hi = V3(repeating: -9)
        for q in list {
            for p in q.p {
                lo = simd_min(lo, p)
                hi = simd_max(hi, p)
            }
        }
        lo -= V3(repeating: 4 * h)
        hi += V3(repeating: 4 * h)
        let nx = Int((hi.x - lo.x) / h) + 1, ny = Int((hi.y - lo.y) / h) + 1, nz = Int((hi.z - lo.z) / h) + 1, sx = 1, sy = nx,
            sz = nx * ny, N = nx * ny * nz
        if N > 1_500_000 { return nil }
        // cells: how much hair, which way it runs, light or dark, how far along
        var D = [Float](repeating: 0, count: N), T = [V4](repeating: V4(repeating: 0), count: N)
        let kind = Mane.kind(g.w.style)
        var probes: [(V3, Float)] = []
        func put(_ D: UnsafeMutableBufferPointer<Float>, _ T: UnsafeMutableBufferPointer<V4>, _ at: V3, _ e: Float, _ what: V4) {
            let c: V3 = (at - lo) / h, x = Int(c.x), y = Int(c.y), z = Int(c.z), fx: Float = c.x - Float(x), fy: Float = c.y - Float(y),
                fz: Float = c.z - Float(z), o: Int = z * sz + y * sy + x
            for k in 0..<8 {
                let gx: Float = k & 1 == 0 ? 1 - fx : fx, gy: Float = k & 2 == 0 ? 1 - fy : fy, gz: Float = k & 4 == 0 ? 1 - fz : fz,
                    w: Float = e * gx * gy * gz, i: Int = o + (k & 1) + (k & 2 == 0 ? 0 : sy) + (k & 4 == 0 ? 0 : sz)
                D[i] += w
                T[i] += what * w
            }
        }
        D.withUnsafeMutableBufferPointer { D in
            T.withUnsafeMutableBufferPointer { T in
                for q in list {
                    let n = q.p.count, tone: Float = q.tone < 0 ? q.id : q.tone,
                        last: Float = q.look == .rope || q.look == .coil || q.look == .braid ? 1 : 0.90,
                        round: Float = q.look == .rope || q.look == .braid ? 2 : (q.look == .lock ? 1.7 : 1)
                    for i in 1..<n {
                        let a = q.p[i - 1], b = q.p[i], L = simd_distance(a, b)
                        if L < 1e-6 { continue }
                        let d: V3 = (b - a) / L, u0 = simd_cross(d, q.root), ul = simd_length(u0),
                            u: V3 = ul > 1e-4 ? u0 / ul : V3(1, 0, 0), m = max(1, Int(L / (h * 0.7) + 0.5)), what = V4(d.x, d.y, d.z, tone)
                        for j in 0..<m {
                            let f: Float = (Float(j) + 0.5) / Float(m), v: Float = (Float(i - 1) + f) / Float(n - 1)
                            if v > last { continue }
                            let w: Float = q.w * mix(1, q.tip, v * v), full: Float = w * L / Float(m) * round, p: V3 = a + (b - a) * f
                            if j == 0 && i % 2 == 1 && v > 0.15 && v < 0.85 { probes.append((p, full)) }
                            if w > h {
                                for k in 0..<3 { put(D, T, p + u * ((Float(k) - 1) * w * 0.33), full / 3, what) }
                            } else {
                                put(D, T, p, full, what)
                            }
                        }
                    }
                }
                // softened twice along every axis
                var D2 = [Float](repeating: 0, count: N), T2 = [V4](repeating: V4(repeating: 0), count: N)
                for _ in 0..<2 {
                    for st in [sx, sy, sz] {
                        D2.withUnsafeMutableBufferPointer { E in
                            T2.withUnsafeMutableBufferPointer { U in
                                for i in st..<(N - st) {
                                    E[i] = (D[i - st] + D[i] * 2 + D[i + st]) * 0.25
                                    U[i] = (T[i - st] + T[i] * 2 + T[i + st]) * 0.25
                                }
                                for i in st..<(N - st) {
                                    D[i] = E[i]
                                    T[i] = U[i]
                                }
                            }
                        }
                    }
                }
            }
        }
        func cell(_ p: V3) -> Int {
            let c = (p - lo) / h
            return Int(c.z + 0.5) * sz + Int(c.y + 0.5) * sy + Int(c.x + 0.5)
        }
        func field(_ F: [Float], _ p: V3) -> Float {
            let c = simd_clamp((p - lo) / h, V3(repeating: 0), V3(Float(nx) - 1.01, Float(ny) - 1.01, Float(nz) - 1.01)), x = Int(c.x),
                y = Int(c.y), z = Int(c.z), f = c - V3(Float(x), Float(y), Float(z)), o = z * sz + y * sy + x
            return mix(
                mix(mix(F[o], F[o + 1], f.x), mix(F[o + sy], F[o + sy + 1], f.x), f.y),
                mix(mix(F[o + sz], F[o + sz + 1], f.x), mix(F[o + sz + sy], F[o + sz + sy + 1], f.x), f.y), f.z)
        }
        // half full: a little less than what surrounds the thinner fifth of all strips
        let level = probes.map { (D[cell($0.0)], $0.1) }.sorted { $0.0 < $1.0 }, all = level.reduce(Float(0)) { $0 + $1.1 }
        var sum: Float = 0, full: Float = 1
        for q in level {
            sum += q.1
            if sum > all * (kind == 3 ? 0.12 : 0.20) {
                full = q.0
                break
            }
        }
        full = max(full * 0.62, 1e-9)
        // hair, and the skull under it
        let c = s.c, bottom = c.y - 0.122, near: Float = kind == 4 ? 0.0014 : -0.0035
        var F = [Float](repeating: 0, count: N)
        F.withUnsafeMutableBufferPointer { F in
            D.withUnsafeBufferPointer { D in
                for z in 0..<nz {
                    for y in 0..<ny {
                        for x in 0..<nx {
                            let i = z * sz + y * sy + x
                            var f = min(D[i] / full, 3)
                            let q = lo + V3(Float(x), Float(y), Float(z)) * h - c
                            if q.y > bottom - c.y {
                                let l = simd_length(q)
                                if l < 0.135 { f = max(f, 1 + (g.g.radius(q / max(l, 1e-4)) + near - l) / h * 0.6) }
                            }
                            F[i] = f
                        }
                    }
                }
                // what is closed in is full
                var open = [Bool](repeating: false, count: N), todo = [Int]()
                todo.reserveCapacity(N / 4)
                open.withUnsafeMutableBufferPointer { O in
                    for z in 0..<nz {
                        for y in 0..<ny {
                            for x in 0..<nx where x == 0 || y == 0 || z == 0 || x == nx - 1 || y == ny - 1 || z == nz - 1 {
                                let i = z * sz + y * sy + x
                                O[i] = true
                                F[i] = min(F[i], 0.5)
                                if x > 0 && y > 0 && z > 0 && x < nx - 1 && y < ny - 1 && z < nz - 1 { todo.append(i) }
                            }
                        }
                    }
                    todo.append(sz + sy + 1)
                    O[sz + sy + 1] = true
                    while let i = todo.popLast() {
                        for d in [1, -1, sy, -sy, sz, -sz] {
                            let j = i + d
                            if j < 0 || j >= N || O[j] || F[j] >= 1 { continue }
                            O[j] = true
                            todo.append(j)
                        }
                    }
                    for i in 0..<N where !O[i] && F[i] < 1 { F[i] = 1.3 }
                }
            }
        }
        // one point in every cell that the surface runs through, in the middle of where it cuts the cell's edges
        var id = [Int32](repeating: -1, count: N), P: [V3] = []
        let corner = [0, 1, sy, sy + 1, sz, sz + 1, sz + sy, sz + sy + 1],
            edge = [(0, 1), (2, 3), (4, 5), (6, 7), (0, 2), (1, 3), (4, 6), (5, 7), (0, 4), (1, 5), (2, 6), (3, 7)]
        for z in 0..<(nz - 1) {
            for y in 0..<(ny - 1) {
                let row = z * sz + y * sy
                for x in 0..<(nx - 1) {
                    let o = row + x
                    var m = 0
                    for k in 0..<8 where F[o + corner[k]] >= 1 { m |= 1 << k }
                    if m == 0 || m == 255 { continue }
                    var at = V3(0, 0, 0), n: Float = 0
                    for (a, b) in edge where (m >> a & 1) != (m >> b & 1) {
                        let fa = F[o + corner[a]], fb = F[o + corner[b]], t = clampf((1 - fa) / (fb - fa), 0, 1),
                            pa = V3(Float(a & 1), Float(a >> 1 & 1), Float(a >> 2)), pb = V3(Float(b & 1), Float(b >> 1 & 1), Float(b >> 2))
                        at += pa + (pb - pa) * t
                        n += 1
                    }
                    id[o] = Int32(P.count)
                    P.append(lo + (V3(Float(x), Float(y), Float(z)) + at / n) * h)
                }
            }
        }
        var quads: [SIMD4<Int32>] = []
        for z in 1..<(nz - 1) {
            for y in 1..<(ny - 1) {
                let row = z * sz + y * sy
                for x in 1..<(nx - 1) {
                    let o = row + x, a = F[o] >= 1
                    for (d, e, f) in [(1, sy, sz), (sy, sz, 1), (sz, 1, sy)] where (F[o + d] >= 1) != a {
                        let q = SIMD4(id[o - e - f], id[o - f], id[o], id[o - e])
                        if q.min() < 0 { continue }
                        quads.append(a ? q : SIMD4(q.w, q.z, q.y, q.x))
                    }
                }
            }
        }
        // smooth out the steps of the cells
        var ring = [V4](repeating: V4(repeating: 0), count: P.count)
        for _ in 0..<2 {
            for i in ring.indices { ring[i] = V4(repeating: 0) }
            for q in quads {
                for k in 0..<4 {
                    let a = Int(q[k]), b = Int(q[(k + 1) & 3])
                    ring[a] += V4(P[b], 1)
                    ring[b] += V4(P[a], 1)
                }
            }
            for i in P.indices where ring[i].w > 0 { P[i] = mix3(P[i], V3(ring[i].x, ring[i].y, ring[i].z) / ring[i].w, 0.5) }
        }
        var nor = [V3](repeating: V3(0, 0, 0), count: P.count)
        for q in quads {
            let n = simd_cross(P[Int(q.z)] - P[Int(q.x)], P[Int(q.w)] - P[Int(q.y)])
            for k in 0..<4 { nor[Int(q[k])] += n }
        }
        for _ in 0..<2 {
            var m = nor
            for q in quads {
                for k in 0..<4 {
                    let a = Int(q[k]), b = Int(q[(k + 1) & 3])
                    m[a] += nor[b] * 0.5
                    m[b] += nor[a] * 0.5
                }
            }
            nor = m
        }
        // how open to the light: hair, head and shoulders in a wide ball before the surface
        var O = [Float](repeating: 0, count: N)
        for z in 0..<nz {
            for y in 0..<ny {
                for x in 0..<nx {
                    let i = z * sz + y * sy + x, p = lo + V3(Float(x), Float(y), Float(z)) * h
                    O[i] =
                        F[i] >= 1 || (p.y < c.y - 0.05 && simd_length(g.g.push(p, 0, true)) > 0)
                            || (p.y < c.y - 0.05 && p.y > c.y - 0.20 && simd_length(V2(p.x, p.z - s.neck.z - 0.01)) < 0.055) ? 1 : 0
                }
            }
        }
        let wide = max(1, Int(0.020 / h + 0.5))
        for _ in 0..<2 {
            for st in [sx, sy, sz] {
                let k = 1 / Float(2 * wide + 1)
                var E = O
                for i in (st * wide)..<(N - st * wide) {
                    var a: Float = 0
                    for j in -wide...wide { a += O[i + j * st] }
                    E[i] = a * k
                }
                O = E
            }
        }
        // only what is hair stays
        // short hair ends where its roots end, not where it gets thin
        var seen = [Int32](repeating: -1, count: P.count), show = [Float](repeating: 0, count: P.count)
        for i in P.indices {
            let hair = smooth(0.30, 0.80, field(D, P[i]) / full), q = P[i] - c, l = simd_length(q)
            show[i] = hair * (q.y > -0.10 && l < 0.15 ? smooth(-0.0010, 0.0055, l - g.g.radius(q / max(l, 1e-4))) : 1)
            if kind == 4 && l < 0.15 && q.y > -0.125 {
                show[i] =
                    Wardrobe.hatY(g.w) < 1 && Wardrobe.under(g.w, q) > 0.003
                    ? 0 : max(l - g.g.radius(q / max(l, 1e-4)) > 0.006 ? show[i] : 0, smooth(0.002, 0.017, g.g.inside(q / max(l, 1e-4))))
            }
        }
        var kept: [SIMD4<Int32>] = []
        for q in quads where max(show[Int(q.x)], show[Int(q.y)], show[Int(q.z)], show[Int(q.w)]) > 0.03 { kept.append(q) }
        func u8(_ f: Float) -> UInt8 { UInt8(clampf(f, 0, 1) * 255 + 0.5) }
        for q in kept {
            for k in 0..<4 {
                let i = Int(q[k])
                if seen[i] >= 0 { continue }
                if dot.count >= 65535 { return nil }
                seen[i] = Int32(dot.count)
                let p = P[i], nl = simd_length(nor[i]), n = nl > 1e-12 ? nor[i] / nl : V3(0, 1, 0), z = T[cell(p - n * h * 0.5)],
                    w = max(D[cell(p - n * h * 0.5)], 1e-12)
                var t = V3(z.x, z.y, z.z) / w
                t = t - n * simd_dot(t, n)
                let tl = simd_length(t)
                t = tl > 1e-3 ? t / tl : simd_normalize(simd_cross(n, V3(1, 0, 0.1)))
                var thick: Float = 0
                for j in 1...6 {
                    let a = p - n * Float(j) * 0.0025, v = a - c, l = simd_length(v)
                    if field(F, a) < 1 || (v.y > -0.10 && l < 0.15 && l < g.g.radius(v / max(l, 1e-4)) + 0.002) { break }
                    thick = Float(j) * 0.0025
                }
                let o: V3 = p - c, ao: Float = 1 - 0.80 * smooth(0.18, 0.80, field(O, p + n * 0.022))
                var a = Dot(
                    x: Float16(o.x), y: Float16(o.y), z: Float16(o.z), n: Mane.oct(n), t: Mane.oct(t), tone: 0, ao: 0, show: 0, deep: 0,
                    run: 0, free: 0)
                a.tone = u8(z.w / w)
                a.ao = u8(ao)
                a.show = u8(show[i])
                a.deep = u8(thick / 0.020)
                a.free = u8(g.free(p))
                if kind < 2 && (o.y < -0.06 || simd_length(o) > 0.15) {
                    let q = p - n * 0.006 - V3(0, 0.024, 0)
                    a.run = u8(1 - smooth(0.15, 0.95, field(D, q) / full))
                }
                dot.append(a)
            }
        }
        for q in kept {
            let a = UInt16(seen[Int(q.x)]), b = UInt16(seen[Int(q.y)]), d = UInt16(seen[Int(q.z)]), e = UInt16(seen[Int(q.w)])
            if simd_distance_squared(P[Int(q.x)], P[Int(q.z)]) < simd_distance_squared(P[Int(q.y)], P[Int(q.w)]) {
                tri += [a, b, d, a, d, e]
            } else {
                tri += [a, b, e, b, d, e]
            }
        }
    }
    init(dot: [Dot], tri: [UInt16]) {
        self.dot = dot
        self.tri = tri
    }
}

/// the same, ready for the graphics chip
struct ManeGeo {
    let dot: (MTLBuffer, Int), tri: (MTLBuffer, Int), dots: Int, count: Int
    init(_ m: Mane) {
        dots = m.dot.count
        count = m.tri.count
        dot = m.dot.withUnsafeBytes { GPU.store($0.baseAddress!, $0.count) }
        tri = m.tri.withUnsafeBytes { GPU.store($0.baseAddress!, $0.count) }
    }
}

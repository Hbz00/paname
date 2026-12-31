import Foundation
import Metal
import simd

final class Mesh {
    var v: [Vtx] = []
    var idx: [[UInt32]] = Array(repeating: [], count: M.allCases.count)
    var isEmpty: Bool { v.isEmpty }
    var faces: Int { idx.reduce(0) { $0 + $1.count } / 3 }
    var ao: Float = 1, wind: Float = 0, tint: Float = 0, dirt: Float = 0, lamp: Float = 0  // stamped on every vertex added from now on

    var joinery = false
    var grime: ((V3, V3) -> Float)?  // road dirt, stored where leaves keep their play in the wind
    @inline(__always) func add(_ p: V3, _ n: V3, _ uv: V2, _ c: V3) -> UInt32 {
        v.append(
            Vtx(
                px: p.x, py: p.y, pz: p.z, nx: n.x, ny: n.y, nz: n.z, u: uv.x, v: uv.y, r: c.x, g: c.y, b: c.z, a: ao, wind: wind,
                tint: tint, dirt: dirt, lamp: lamp))
        return UInt32(v.count - 1)
    }
    @inline(__always) func tri(_ a: UInt32, _ b: UInt32, _ c: UInt32, _ m: M) {
        idx[m.rawValue].append(a)
        idx[m.rawValue].append(b)
        idx[m.rawValue].append(c)
    }
    /// a,b,c,d in counter-clockwise order seen from the front.
    func quad(
        _ a: V3, _ b: V3, _ c: V3, _ d: V3, _ m: M, _ col: V3 = V3(1, 1, 1),
        uv: (V2, V2, V2, V2) = (V2(0, 1), V2(1, 1), V2(1, 0), V2(0, 0)), n: V3? = nil, col2: V3? = nil
    ) {
        var nn = n ?? simd_cross(b - a, d - a)
        if n == nil {
            if simd_length_squared(nn) < 1e-10 { nn = simd_cross(c - b, a - b) }
            let l = simd_length(nn)
            nn = l > 1e-8 ? nn / l : V3(0, 1, 0)
        }
        let c2 = col2 ?? col
        let i0 = add(a, nn, uv.0, col), i1 = add(b, nn, uv.1, col)
        let i2 = add(c, nn, uv.2, c2), i3 = add(d, nn, uv.3, c2)
        if n != nil {  // make the winding agree with the requested normal
            let w = simd_cross(b - a, d - a) + simd_cross(d - c, b - c)
            if simd_dot(w, nn) < 0 {
                tri(i0, i2, i1, m)
                tri(i0, i3, i2, m)
                return
            }
        }
        tri(i0, i1, i2, m)
        tri(i0, i2, i3, m)
    }
    func triangle(_ a: V3, _ b: V3, _ c: V3, _ m: M, _ col: V3) {
        var nn = simd_cross(b - a, c - a)
        let l = simd_length(nn)
        nn = l > 1e-8 ? nn / l : V3(0, 1, 0)
        tri(add(a, nn, V2(0, 1), col), add(b, nn, V2(1, 1), col), add(c, nn, V2(0.5, 0), col), m)
    }
    /// Upward facing quad from 2D points with world-space uv.
    func flat(
        _ a: V2, _ b: V2, _ c: V2, _ d: V2, _ y: (Float, Float, Float, Float), _ m: M, _ col: V3 = V3(1, 1, 1), scale: Float = 0.2,
        along: V2? = nil
    ) {
        // ensure upward normal: for positive (x,z) orientation triangle order must be reversed
        let up = V3(0, 1, 0)
        func T(_ p: V2) -> V2 {
            guard let k = along else { return p * scale }
            let q = p - a
            return V2(simd_dot(q, k), simd_dot(q, perp(k))) * scale
        }
        let i0 = add(v3(a, y.0), up, T(a), col), i1 = add(v3(b, y.1), up, T(b), col)
        let i2 = add(v3(c, y.2), up, T(c), col), i3 = add(v3(d, y.3), up, T(d), col)
        if cross2(b - a, c - a) >= 0 { tri(i0, i2, i1, m) } else { tri(i0, i1, i2, m) }
        if cross2(c - a, d - a) >= 0 { tri(i0, i3, i2, m) } else { tri(i0, i2, i3, m) }
    }
    func flatPoly(_ p: [V2], _ y: (V2) -> Float, _ m: M, _ col: V3 = V3(1, 1, 1), scale: Float = 0.2) {
        if p.count < 3 { return }
        let up = V3(0, 1, 0)
        let c = polyCentroid(p)
        let ic = add(v3(c, y(c)), up, c * scale, col)
        let ids = p.map { add(v3($0, y($0)), up, $0 * scale, col) }
        for i in 0..<p.count {
            let j = (i + 1) % p.count
            // each triangle faces up by itself, also where the outline bends back
            let z = cross2(p[i] - c, p[j] - c)
            if abs(z) < 1e-7 { continue }
            if z > 0 { tri(ic, ids[j], ids[i], m) } else { tri(ic, ids[i], ids[j], m) }
        }
    }
    /// vertical wall under segment a->b, front face towards `out`
    func wall(
        _ a: V2, _ b: V2, _ ya: Float, _ yb: Float, _ ta: Float, _ tb: Float, out: V2, _ m: M, _ col: V3 = V3(1, 1, 1),
        u0: Float = 0, u1: Float = 1, v0: Float = 1, v1: Float = 0, bottom: V3? = nil
    ) {
        let n = V3(out.x, 0, out.y)
        let cb = bottom ?? col
        // front face CCW as seen from outside
        let d = b - a
        let flip = d.y * out.x - d.x * out.y < 0  // seen from outside, b must be right of a
        let ua = flip ? u0 : u1, ub = flip ? u1 : u0  // text must read left to right from outside
        let i0 = add(v3(a, ya), n, V2(ua, v0), cb), i1 = add(v3(b, yb), n, V2(ub, v0), cb)
        let i2 = add(v3(b, tb), n, V2(ub, v1), col), i3 = add(v3(a, ta), n, V2(ua, v1), col)
        if flip {
            tri(i0, i1, i2, m)
            tri(i0, i2, i3, m)
        } else {
            tri(i0, i2, i1, m)
            tri(i0, i3, i2, m)
        }
    }

    func box(_ c: V3, _ s: V3, _ m: M, _ col: V3 = V3(1, 1, 1), yaw: Float = 0, uvScale: Float = 1) {
        let h = s * 0.5
        let cs = cos(yaw), sn = sin(yaw)
        func P(_ x: Float, _ y: Float, _ z: Float) -> V3 {
            let X = x * h.x, Z = z * h.z
            return V3(c.x + X * cs + Z * sn, c.y + y * h.y, c.z - X * sn + Z * cs)
        }
        func face(_ a: V3, _ b: V3, _ cc: V3, _ d: V3) {
            let w = simd_distance(a, b) * uvScale, hh = simd_distance(b, cc) * uvScale
            quad(a, b, cc, d, m, col, uv: (V2(0, hh), V2(w, hh), V2(w, 0), V2(0, 0)))
        }
        face(P(-1, -1, 1), P(1, -1, 1), P(1, 1, 1), P(-1, 1, 1))
        face(P(1, -1, -1), P(-1, -1, -1), P(-1, 1, -1), P(1, 1, -1))
        face(P(1, -1, 1), P(1, -1, -1), P(1, 1, -1), P(1, 1, 1))
        face(P(-1, -1, -1), P(-1, -1, 1), P(-1, 1, 1), P(-1, 1, -1))
        face(P(-1, 1, 1), P(1, 1, 1), P(1, 1, -1), P(-1, 1, -1))
        face(P(-1, -1, -1), P(1, -1, -1), P(1, -1, 1), P(-1, -1, 1))
    }
    /// square beam between two points
    func beam(_ a: V3, _ b: V3, _ t: Float, _ m: M, _ col: V3) {
        var d = b - a
        let l = simd_length(d)
        if l < 1e-4 { return }
        d /= l
        let ref = abs(d.y) > 0.95 ? V3(1, 0, 0) : V3(0, 1, 0)
        let s = simd_normalize(simd_cross(ref, d)) * (t * 0.5), u = simd_normalize(simd_cross(d, s)) * (t * 0.5)
        let am: V3 = a - s, ap: V3 = a + s, bm: V3 = b - s, bp: V3 = b + s
        let p: [V3] = [am - u, ap - u, ap + u, am + u]
        let q: [V3] = [bm - u, bp - u, bp + u, bm + u]
        for i in 0..<4 {
            let j = (i + 1) % 4
            quad(p[i], p[j], q[j], q[i], m, col)
        }
    }
    /// surface of revolution. profile from bottom to top (radius, height)
    func lathe(
        _ c: V3, _ prof: [V2], _ seg: Int, _ m: M, _ col: V3, from: Float = 0, to: Float = 2 * .pi, flatShade: Bool = false, uRep: Float = 1
    ) {
        if seg == 4 {  // square plan, flat shaded; radius = half width
            for k in 0..<(prof.count - 1) {
                let a = prof[k], b = prof[k + 1]
                for i in 0..<4 {
                    let t0 = Float(i) * .pi / 2 + .pi / 4, t1 = t0 + .pi / 2
                    let d0 = V3(cos(t0), 0, sin(t0)) * 1.4142, d1 = V3(cos(t1), 0, sin(t1)) * 1.4142
                    let ya = V3(0, a.y, 0), yb = V3(0, b.y, 0)
                    quad(c + d1 * a.x + ya, c + d0 * a.x + ya, c + d0 * b.x + yb, c + d1 * b.x + yb, m, col)
                }
            }
            return
        }
        for k in 0..<(prof.count - 1) {
            let a = prof[k], b = prof[k + 1]
            let dn = V2(b.y - a.y, a.x - b.x)
            let l = simd_length(dn)
            if l < 1e-6 { continue }
            let nn = dn / l
            var prev: (UInt32, UInt32)? = nil
            for i in 0...seg {
                let t = from + (to - from) * Float(i) / Float(seg)
                let cs = cos(t), sn = sin(t)
                let n = V3(cs * nn.x, nn.y, sn * nn.x)
                let u = Float(i) / Float(seg) * uRep
                let p0 = add(c + V3(cs * a.x, a.y, sn * a.x), n, V2(u, 1), col)
                let p1 = add(c + V3(cs * b.x, b.y, sn * b.x), n, V2(u, 0), col)
                if let q = prev {
                    tri(q.0, q.1, p1, m)
                    tri(q.0, p1, p0, m)
                }
                prev = (p0, p1)
            }
        }
    }
    func cyl(_ c: V3, _ r: Float, _ h: Float, _ seg: Int, _ m: M, _ col: V3, r2: Float? = nil) {
        lathe(c, [V2(r, 0), V2(r2 ?? r, h), V2(0, h)], seg, m, col)
    }
    /// Arch infill: rectangular panel of width |b-a| from ySpring to yTop with a (half-ellipse) hole, extruded by `depth` along `dir`.
    func arch(_ a: V3, _ b: V3, rise: Float, top: Float, dir: V3, _ m: M, _ col: V3, pointed: Bool = false, seg: Int = 12) {
        let w = simd_distance(a, b)
        let ax = (b - a) / w
        let mid = (a + b) * 0.5
        var pts: [V3] = []
        for i in 0...seg {
            let t = Float(i) / Float(seg)
            var x: Float, y: Float
            if pointed {
                let s = t * 2 - 1
                x = s
                y = pow(max(0, 1 - pow(abs(s), 1.6)), 0.75)
            } else {
                let an = Float.pi * (1 - t)
                x = cos(an)
                y = sin(an)
            }
            pts.append(mid + ax * (x * w * 0.5) + V3(0, y * rise, 0))
        }
        for i in 0..<seg {
            let p = pts[i], q = pts[i + 1]
            let pt = V3(p.x, a.y + top, p.z), qt = V3(q.x, a.y + top, q.z)
            quad(p, q, qt, pt, m, col)
            quad(q, p, pt, qt, m, col)
            quad(q + dir, p + dir, pt + dir, qt + dir, m, col)
            quad(p + dir, q + dir, qt + dir, pt + dir, m, col)
            quad(p, p + dir, q + dir, q, m, col * 0.8)
            quad(p, q, q + dir, p + dir, m, col * 0.8)
        }
    }

    /// upload. `fars` (one per building) are drawn only from a distance but are always visible to ray tracing
    func geo(fars: [Mesh] = [], _ ranges: inout [Range<Int>], skin: [UInt8]? = nil, lent: Bool = false, over: (Geo, Int)? = nil) -> Geo? {
        if v.isEmpty && fars.allSatisfy({ $0.v.isEmpty }) { return nil }
        // counted first, so that everything is written once, straight to where it stays
        func kind(_ t: M, _ far: Bool) -> Int { far ? 1 : (M.cutouts.contains(t) ? 2 : (M.blends.contains(t) ? 3 : 0)) }
        let all = [self] + fars, ms = M.allCases
        var n = [0, 0, 0, 0], rs: [Range<Int>] = []
        for (k, m) in all.enumerated() {
            let a = n[1]
            for t in ms { n[kind(t, k > 0)] += m.idx[t.rawValue].count }
            if k > 0 { rs.append(a + n[0]..<n[1] + n[0]) }
        }
        ranges = rs
        let made = Geo(all.reduce(0) { $0 + $1.v.count }, (n[0], n[1], n[2], n[3]), skin: skin, lent: lent, over: over) { p, i in
            var base = 0, at = [0, n[0], n[0] + n[1], n[0] + n[1] + n[2]], mat: [UInt8] = []
            for (k, m) in all.enumerated() {
                let N = m.v.count
                mat.removeAll(keepingCapacity: true)
                mat.append(contentsOf: repeatElement(UInt8(M.plain.rawValue), count: N))
                mat.withUnsafeMutableBufferPointer { mat in
                    for t in ms {
                        let l = m.idx[t.rawValue]
                        if l.isEmpty { continue }
                        let q = kind(t, k > 0), o = at[q], b = UInt32(base), c = UInt8(t.rawValue)
                        l.withUnsafeBufferPointer {
                            for j in 0..<$0.count {
                                let x = $0[j]
                                mat[Int(x)] = c
                                i[o + j] = x + b
                            }
                        }
                        at[q] += l.count
                    }
                    m.v.withUnsafeBufferPointer { for j in 0..<N { p[base + j] = Geo.pack($0[j], Int(mat[j])) } }
                }
                base += N
            }
        }
        return made
    }
    /// packed vertices and the three index lists, for joining with scanned pieces
    func raw() -> ([PV], [UInt32], [UInt32], [UInt32]) {
        var mat = [UInt8](repeating: UInt8(M.plain.rawValue), count: v.count), o: [UInt32] = [], c: [UInt32] = [], b: [UInt32] = []
        for t in M.allCases {
            let ii = idx[t.rawValue]
            for i in ii { mat[Int(i)] = UInt8(t.rawValue) }
            if M.cutouts.contains(t) { c += ii } else if M.blends.contains(t) { b += ii } else { o += ii }
        }
        return (v.indices.map { Geo.pack(v[$0], Int(mat[$0])) }, o, c, b)
    }
    /// the same picture from fewer corners: those that are alike to the last bit become one. For paint, where two in five are
    func welded() -> Geo? {
        if v.isEmpty { return nil }
        var (all, o, c, b) = raw(), known: [SIMD4<UInt64>: UInt32] = [:], to = [UInt32](repeating: 0, count: all.count), kept: [PV] = []
        known.reserveCapacity(all.count)
        all.withUnsafeBytes {
            let bits = $0.bindMemory(to: (UInt64, UInt64, UInt64, UInt64).self)
            for (i, q) in bits.enumerated() {
                let k = SIMD4(q.0, q.1, q.2, q.3)
                if let j = known[k] {
                    to[i] = j
                } else {
                    to[i] = UInt32(kept.count)
                    known[k] = to[i]
                    kept.append(all[i])
                }
            }
        }
        for i in o.indices { o[i] = to[Int(o[i])] }
        for i in c.indices { c[i] = to[Int(c[i])] }
        for i in b.indices { b[i] = to[Int(b[i])] }
        all = []
        return Geo(kept, o, c, b, lent: true)
    }
    func geo(skin: [UInt8]? = nil, lent: Bool = false, over: (Geo, Int)? = nil) -> Geo? {
        var r: [Range<Int>] = []
        return geo(fars: [], &r, skin: skin, lent: lent, over: over)
    }
    func append(_ m: Mesh, _ t: simd_float4x4 = matrix_identity_float4x4) {
        let base = UInt32(v.count),
            n = simd_transpose(
                simd_inverse(
                    simd_float3x3(
                        V3(t.columns.0.x, t.columns.0.y, t.columns.0.z), V3(t.columns.1.x, t.columns.1.y, t.columns.1.z),
                        V3(t.columns.2.x, t.columns.2.y, t.columns.2.z))))
        for var q in m.v {
            let p = t * V4(q.px, q.py, q.pz, 1), k = simd_normalize(n * V3(q.nx, q.ny, q.nz))
            q.px = p.x
            q.py = p.y
            q.pz = p.z
            q.nx = k.x
            q.ny = k.y
            q.nz = k.z
            v.append(q)
        }
        for i in idx.indices { idx[i] += m.idx[i].map { $0 + base } }
    }
}

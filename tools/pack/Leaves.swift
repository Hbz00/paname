import Foundation
import simd

/// Foliage made of scanned leaves: a picture of one leafy spray, and thousands of such sprays spread over a tree where its real leaves were.
enum Leaves {
    /// draws a twig with leaves taken from a sheet of `grid` x `grid` scanned leaves; returns colour + opacity and normal + roughness + occlusion
    static func spray(_ col: Pix, _ opa: Pix, _ nor: Pix, _ rgh: Pix, grid: Int, size W: Int, seed: UInt64) -> (Pix, Pix) {
        var c = Pix(w: W, h: W, v: [UInt8](repeating: 0, count: W * W * 4)), n = Pix(w: W, h: W, v: [UInt8](repeating: 0, count: W * W * 4)), r = RNG(seed); let fw = Float(W)
        for i in 0..<(W * W) { n.v[i * 4] = 128; n.v[i * 4 + 1] = 128; n.v[i * 4 + 2] = 150; n.v[i * 4 + 3] = 255 }
        func put(_ x: Int, _ y: Int, _ q: V3, _ nx: Float, _ ny: Float, _ ro: Float, _ ao: Float) { guard x >= 0, y >= 0, x < W, y < W else { return }; let k = (y * W + x) * 4; c.v[k] = toS(q.x); c.v[k + 1] = toS(q.y); c.v[k + 2] = toS(q.z); c.v[k + 3] = 255; n.v[k] = UInt8(clampf(nx * 127 + 128, 0, 255)); n.v[k + 1] = UInt8(clampf(ny * 127 + 128, 0, 255)); n.v[k + 2] = UInt8(clampf(ro * 255, 0, 255)); n.v[k + 3] = UInt8(clampf(ao * 255, 0, 255)) }
        func twig(_ a: V2, _ b: V2, _ w0: Float, _ w1: Float) { let L = simd_distance(a, b) * fw, d = simd_normalize(b - a), s = V2(-d.y, d.x); for i in 0...Int(L * 1.5) { let t = Float(i) / (L * 1.5), p = (a + (b - a) * t) * fw, w = (w0 + (w1 - w0) * t) * fw; for j in stride(from: -w, through: w, by: 0.6) { let q = p + s * j; put(Int(q.x), Int(q.y), V3(0.13, 0.095, 0.05) * (1 - abs(j / w) * 0.4), s.x * j / w * 0.7, s.y * j / w * 0.7, 0.8, 1) } } }
        /// one leaf: stalk at `p`, growing towards `d`
        func leaf(_ p: V2, _ d: V2, _ len: Float, _ shade: Float) {
            let k = r.i(grid * grid), cx = k % grid, cy = k / grid, cw = col.w / grid, ch = col.h / grid, L = len * fw, s = V2(-d.y, d.x), wide = r.r(0.80, 1.05), tone = V3(r.r(0.80, 1.20), r.r(0.90, 1.10), r.r(0.6, 1.1)) * shade, lean = V2(r.r(-0.35, 0.35), r.r(-0.35, 0.35)); let m = p * fw + d * L * 0.5, R = Int(L * 0.75)
            for y in (Int(m.y) - R)...(Int(m.y) + R) { for x in (Int(m.x) - R)...(Int(m.x) + R) { let o = V2(Float(x), Float(y)) - p * fw, u = simd_dot(o, s) / (L * wide), v = simd_dot(o, d) / L; if v < 0 || v > 1 || abs(u) > 0.5 { continue }
                let sx = cx * cw + min(cw - 1, Int((u + 0.5) * Float(cw))), sy = cy * ch + min(ch - 1, Int((1 - v) * Float(ch))), q = (min(sy, col.h - 1) * col.w + min(sx, col.w - 1)) * 4; if opa.v[q] < 128 { continue }
                let a = Float(nor.v[q]) / 127.5 - 1, b = Float(nor.v[q + 1]) / 127.5 - 1, nn = V2(s.x, s.y) * a + V2(d.x, d.y) * b      // green points up the picture, towards the tip
                put(x, y, V3(toLin[Int(col.v[q])], toLin[Int(col.v[q + 1])], toLin[Int(col.v[q + 2])]) * tone, nn.x * 0.8 + lean.x, -nn.y * 0.8 + lean.y, Float(rgh.v[q]) / 255, 0.55 + 0.45 * shade) } } }
        let a = V2(0.5, 0.995), b = V2(0.52, 0.10); var ends: [(V2, V2, Float)] = []
        for i in 0..<9 { let t = Float(i) / 9 * 0.86 + 0.06, p = a + (b - a) * t, side: Float = i % 2 == 0 ? 1 : -1, an = side * r.r(0.75, 1.15) * (1 - t * 0.35), L = (0.42 - abs(t - 0.45) * 0.30) * r.r(0.85, 1.1), d = V2(sin(an), -cos(an)); ends.append((p, d, L)) }
        ends.append((a + (b - a) * 0.80, V2(0.02, -1), 0.16))
        // back leaves first and darker, then the twigs, then the front ones
        for pass in 0..<2 { let sh: Float = pass == 0 ? 0.62 : 1.0; if pass == 1 { twig(a, b, 0.0055, 0.0022); for e in ends { twig(e.0, e.0 + e.1 * e.2, 0.0030, 0.0014) } }
            for e in ends { let k = max(2, Int(e.2 / 0.075)); for j in 0...k { let t = Float(j) / Float(k), p = e.0 + e.1 * e.2 * (0.18 + 0.82 * t); if pass == 0 && r.chance(0.25) { continue }; let side: Float = (j + pass) % 2 == 0 ? 1 : -1, an = j == k && pass == 1 ? r.r(-0.3, 0.3) : side * r.r(0.55, 1.15), d = V2(e.1.x * cos(an) - e.1.y * sin(an), e.1.x * sin(an) + e.1.y * cos(an)); leaf(p, d, r.r(0.125, 0.175), sh * r.r(0.85, 1.05)) } } }
        return (c, n) }

    struct Card { var o: V3, x: V3, y: V3, n: V3, ao: Float, tint: V3 }
    /// spreads `want` sprays over the places where the scanned tree had leaves
    static func canopy(_ pts: [V3], _ want: Int, _ size: Float, _ seed: UInt64) -> [Card] {
        guard pts.count > 10 else { return [] }; var r = RNG(seed), lo = pts[0], hi = lo; for p in pts { lo = simd_min(lo, p); hi = simd_max(hi, p) }; let c = pts.reduce(V3(0, 0, 0), +) / Float(pts.count) - V3(0, (hi.y - lo.y) * 0.08, 0), ext = simd_max((hi - lo) * 0.5, V3(0.5, 0.5, 0.5))
        var step = size * 1.4, take: [V3] = []; var ord = pts; for i in stride(from: ord.count - 1, to: 0, by: -1) { ord.swapAt(i, r.i(i + 1)) }
        for _ in 0..<14 { var seen: Set<SIMD3<Int32>> = []; take = []; for p in ord { let k = SIMD3<Int32>(Int32(floor(p.x / step)), Int32(floor(p.y / step)), Int32(floor(p.z / step))); if seen.insert(k).inserted { take.append(p); if take.count >= want { break } } }; if take.count >= want { break }; step *= 0.86 }
        // how much foliage lies above and outside each spray decides how dark it is
        var cell: [SIMD3<Int32>: Float] = [:]; let q: Float = 0.6; for p in pts { cell[SIMD3<Int32>(Int32(floor(p.x / q)), Int32(floor(p.y / q)), Int32(floor(p.z / q))), default: 0] += 1 }; let full = max(1, cell.values.sorted()[cell.count * 8 / 10])
        return take.map { p in
            let rel = (p - c) / ext, dir = simd_normalize(rel + V3(0, 0.02, 0)); var cover: Float = 0; for u in [V3(0, 1, 0), simd_normalize(V3(dir.x, 0.7, dir.z)), simd_normalize(dir + V3(0, 0.2, 0))] { for k in 1...4 { let s = p + u * q * Float(k); cover += min(1, (cell[SIMD3<Int32>(Int32(floor(s.x / q)), Int32(floor(s.y / q)), Int32(floor(s.z / q)))] ?? 0) / full) } }
            let rnd = simd_normalize(V3(r.r(-1, 1), r.r(-0.6, 1), r.r(-1, 1)) + V3(0, 0.01, 0)), f = simd_normalize(dir * 0.7 + rnd * 0.9 + V3(0, 0.25, 0)); let grow = simd_normalize(dir * 0.8 + V3(r.r(-0.6, 0.6), r.r(-0.5, 0.5), r.r(-0.6, 0.6))); let x = simd_normalize(simd_cross(grow, f)), y = simd_cross(f, x), s = size * r.r(0.8, 1.2)
            return Card(o: p, x: x * s, y: y * s, n: simd_normalize(dir + V3(0, 0.30, 0) + f * 0.45), ao: clampf(1 - cover / 12 * 0.62, 0.36, 1), tint: V3(r.r(0.85, 1.15), r.r(0.92, 1.08), r.r(0.8, 1.1)) * r.r(0.85, 1.1)) } }
}

import simd
import Metal

/// What a shoe takes from the light of sky and street where it meets the ground. The maps of the sun do not know it in the shade, and traced light is too coarse for the gap under a sole: without it people float.
struct SolePrint { var a, b, c: V4 }

extension SolePrint {
    static let most = 384, far: Float = 42
    /// both shoes of somebody at `w`, and the weak wide shade of the legs over them
    static func add(
        _ s: (V4, V4, V4, V4), _ w: simd_float4x4, _ d: Float, _ size: Float, to out: UnsafeMutablePointer<SolePrint>, _ n: inout Int
    ) {
        guard n + 3 <= most else { return }
        let fade = 1 - smooth(far * 0.7, far, d)
        func at(_ p: V4) -> V4 {
            let q = w * V4(p.x, p.y, p.z, 1)
            return V4(q.x, q.y, q.z, max(p.w, 0) * size)
        }
        let p = [at(s.0), at(s.1), at(s.2), at(s.3)]
        for i in 0..<2 where min(p[i * 2].w, p[i * 2 + 1].w) < 0.16 {
            out[n] = SolePrint(a: p[i * 2], b: p[i * 2 + 1], c: V4(0.045 * size, 0.060, 0.84 * fade, 0.42))
            n += 1
        }
        let l = (p[0] + p[1]) / 2, r = (p[2] + p[3]) / 2, h = min(l.w, r.w)
        if h < 0.4 {
            var a = l, b = r
            a.w = h
            b.w = h
            out[n] = SolePrint(a: a, b: b, c: V4(0.11 * size, 0.42, 0.50 * fade, 0.20))
            n += 1
        }
    }
}

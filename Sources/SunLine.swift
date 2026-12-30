import Foundation
import Metal
import simd

/// Which things can throw a shadow at all. Seen from the sun, the walls of the houses raise a skyline; what stays under it behind them lies in their shadow already,
/// and its own would change nothing. In the evening that is nearly everything on the street: cars, people, trees, furniture.
/// One table for each shadow map: the highest wall seen from the sun, for every stripe of the map and every 8 m of depth.
final class SunLine {
    private static let bins = 1024, slices = 164, deep: Float = 8
    /// so far behind a wall something must stand to be hidden by it: the sun shines through a shop window onto what lies behind it
    private static let room: Float = 14
    /// so far behind the middle of its box (away from the sun) a map is read: half its depth
    static let reach: Float = 300
    private var line = [Float](repeating: -1e9, count: bins * slices)
    private var sx = V3.zero, sy = V3.zero, L = V3.zero, x0: Float = 0, y0: Float = 0, R: Float = 1, z0: Float = 0, far: Float = 0,
        step: Float = 1, lined = false

    /// the box of a map with its middle at `c` and half its width `R`, under a sun in the direction `l`. `wall`: with the skyline, otherwise only the box
    func aim(_ ws: [World], _ s: (V3, V3, V3), _ c: V3, _ R: Float, reach: Float, wall: Bool, open: Int = -1) {
        (sx, sy, L) = s
        self.R = R
        x0 = simd_dot(c, sx)
        y0 = simd_dot(c, sy)
        let z = simd_dot(c, L)
        far = z - reach
        z0 = z + Float(SunLine.slices) * SunLine.deep - reach
        step = 2 * R / Float(SunLine.bins)
        lined = wall
        if !wall { return }
        let N = SunLine.bins, S = SunLine.slices, k = 1 / step, edge = x0 - R
        line.withUnsafeMutableBufferPointer { t in
            for i in 0..<(N * S) { t[i] = -1e9 }
            for w in ws {
                let o = w.shift
                for (ci, cell) in w.bldCells.enumerated() {
                    let (center, cr) = w.bldBounds[ci], cc = center + o
                    if abs(simd_dot(cc, sx) - x0) > R + cr || simd_dot(cc, L) + cr < far { continue }
                    for bi in cell {
                        // Sunlight can enter through the same opening as the camera sees.
                        if bi == open && w === ws.first { continue }
                        let b = w.blds[bi], a = v3(b.a, b.top) + o, e = v3(b.b, b.top) + o
                        var p = V2(simd_dot(a, sx), simd_dot(a, sy)), q = V2(simd_dot(e, sx), simd_dot(e, sy))
                        if p.x > q.x { swap(&p, &q) }
                        if q.x < edge || p.x > x0 + R || q.x - p.x < 0.01 { continue }
                        // from this slice on everything lies behind the whole wall
                        let low =
                            min(simd_dot(a, L), simd_dot(e, L)) - max(b.top - 2 * b.center.y + b.hi - 1, 0) * max(L.y, 0) - SunLine.room
                        let n = max(Int(((z0 - low) / SunLine.deep).rounded(.up)), 0)
                        if n >= S { continue }
                        let i0 = max(Int(((p.x - edge) * k - 0.5).rounded(.up)), 0),
                            i1 = min(Int(((q.x - edge) * k - 0.5).rounded(.down)), N - 1)
                        if i0 > i1 { continue }
                        let g = (q.y - p.y) / (q.x - p.x)
                        for i in i0...i1 {
                            let y = p.y + g * (edge + (Float(i) + 0.5) * step - p.x), j = n * N + i
                            if y > t[j] { t[j] = y }
                        }
                    }
                }
            }
            for i in N..<(N * S) {
                let y = t[i - N]
                if y > t[i] { t[i] = y }
            }
        }
    }

    /// can this ball throw a shadow into the map that is not there already?
    func casts(_ p: V3, _ r: Float) -> Bool {
        let x = simd_dot(p, sx) - x0, y = simd_dot(p, sy) - y0, z = simd_dot(p, L) + r
        if abs(x) > R + r || abs(y) > R + r || z < far { return false }
        if !lined { return true }
        let s = min(Int((z0 - z) / SunLine.deep), SunLine.slices - 1)
        if z0 < z || s < 0 { return true }
        let k = 1 / step, i0 = max(Int(((x - r + R) * k).rounded(.down)), 0),
            i1 = min(Int(((x + r + R) * k).rounded(.down)), SunLine.bins - 1), top = y0 + min(y + r, R)
        return line.withUnsafeBufferPointer { t in
            var i = s * SunLine.bins + i0
            let e = s * SunLine.bins + i1
            while i <= e {
                if t[i] < top { return true }
                i += 1
            }
            return false
        }
    }

    /// For the light pass: the skyline over the ground around the eye, 40 slices of it, everywhere the lowest within 3 m and 3 m lower: what stays under it lies deep in the shadow, further from its edge than any soft edge reaches, and needs no look into the shadow maps.
    /// In front of the lines stand the directions they are counted in (`deepShade` in 40_light).
    static let ground: Float = 160, rows = 40, bytes = 64 + bins * rows * 4
    func shade(_ b: MTLBuffer, _ on: Bool) {
        let h = b.contents().bindMemory(to: V4.self, capacity: 4)
        h[3] = V4(on ? 1 : 0, 0, 0, 0)
        if !on { return }
        let N = SunLine.bins, skip = SunLine.slices - SunLine.rows, n = N * SunLine.rows, w = Int((3 / step).rounded(.up)) * 2 + 1
        h[0] = V4(sx, x0 - R)
        h[1] = V4(sy, 1 / step)
        h[2] = V4(L, z0 - Float(skip) * SunLine.deep)
        let o = (b.contents() + 64).bindMemory(to: Float.self, capacity: n)
        line.withUnsafeBufferPointer { t in for i in 0..<n { o[i] = t[skip * N + i] - 3 } }
        // the lowest of `w` neighbours, by doubling: 1, 2, 4 ... to the left, then moved back to the middle
        for r in 0..<SunLine.rows {
            let q = o + r * N
            var have = 1
            while have < w {
                let d = min(have, w - have)
                for i in 0..<(N - d) { q[i] = min(q[i], q[i + d]) }
                for i in (N - d)..<N { q[i] = -1e9 }
                have += d
            }
            memmove(q + w / 2, q, (N - w / 2) * 4)
            for i in 0..<(w / 2) { q[i] = -1e9 }
        }
    }
}

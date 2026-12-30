import simd
import Foundation

/// The land beyond the last squares that are made: one wide sheet under everything, in the mixed colours of roofs, walls and trees. Seen from a hill or a roof the town then goes on to the horizon instead of stopping in front of a grey strip.
enum TownPlain {
    static func make(_ lo: V2, _ hi: V2, drop: Float = 9, _ height: (V2) -> Float) -> World {
        // a line every 100 m over the town and 3 km round it, then wider and wider
        func lines(_ a: Float, _ b: Float) -> [Float] {
            var v = Array(stride(from: a - 3000, through: b + 3000, by: 100)), d: Float = 100
            while d < 9000 {
                d *= 1.2
                v.append(v.last! + d)
                v.insert(v[0] - d, at: 0)
            }
            return v
        }
        let x = lines(lo.x, hi.x), z = lines(lo.y, hi.y), m = Mesh(), w = World(), mid = (lo + hi) * 0.5
        var d = RNG(77)
        let mix: [(Float, V3)] = [
            (0.34, V3(0.42, 0.44, 0.46)), (0.36, V3(0.46, 0.41, 0.34)), (0.16, V3(0.16, 0.21, 0.09)), (0.14, V3(0.44, 0.25, 0.18))
        ]
        // leaning every way, as walls and roofs do, and much darker than a roof: in a real town half of everything lies in the shade of the rest, here nothing does
        for b in z {
            for a in x {
                var c = V3(0, 0, 0), s: Float = 0
                for (k, q) in mix {
                    let e = k * pow(d.f(), 2.5) + 0.01
                    c += q * e
                    s += e
                }
                let t = d.r(0, 2 * .pi)
                _ = m.add(
                    V3(a - mid.x, height(V2(a, b)) - drop, b - mid.y), simd_normalize(V3(cos(t), 0.75, sin(t))), V2(a, b),
                    c / s * d.r(0.24, 0.42))
            }
        }
        let n = UInt32(x.count)
        for j in 0..<UInt32(z.count - 1) {
            for i in 0..<n - 1 {
                let k = j * n + i
                m.tri(k, k + n, k + 1, .flat)
                m.tri(k + 1, k + n, k + n + 1, .flat)
            }
        }
        w.origin = V3(mid.x, 0, mid.y)
        if let g = m.geo() {
            g.grid(25)
            g.casts = 0
            w.chunks = [g]
            w.bound = (g.center, g.radius)
        }
        return w
    }
}

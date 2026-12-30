import simd

/// The wall round the large town: cut stone with piers and a coping, over lawns, streets and water alike.
extension TownEdge {
    /// for one square; `y`: ground, `what`: kind of ground, both by place in the square
    static func build(_ s: Sides, _ m: Mesh, _ g: TileGround, y: (V2) -> Float, what: (V2) -> Ground?) {
        let S: Float = 256, t = thick, stone = V3(0.80, 0.77, 0.70), cap = V3(0.84, 0.82, 0.77)
        // from a to b with the town on the left, as the walls one bumps into want it
        for (side, a, b) in [
            (Sides.west, V2(0, 0), V2(0, S)), (.east, V2(S, S), V2(S, 0)), (.north, V2(S, 0), V2(0, 0)), (.south, V2(0, S), V2(S, S))
        ] where s.contains(side) {
            let u = norm(b - a), i = -perp(u), k = 32, step = S / Float(k), n = V3(i.x, 0, i.y)  // i: towards the town
            func q(_ s: Float, _ d: Float) -> V2 { a + u * s + i * d }
            for e in 0..<k {
                let s0 = Float(e) * step, s1 = s0 + step, h0 = y(q(s0, 0)), h1 = y(q(s1, 0)),
                    water = [0.1, 0.5, 0.9].contains { what(q(s0 + step * $0, t + 0.3)) == .open }, l0 = water ? min(h0, -7) : h0 - 0.5,
                    l1 = water ? min(h1, -7) : h1 - 0.5, w0 = h0 + wall, w1 = h1 + wall
                m.wall(q(s0, t), q(s1, t), l0, l1, w0, w1, out: i, .ashlar, stone)
                m.wall(q(s0, 0), q(s1, 0), l0, l1, w0, w1, out: -i, .ashlar, stone)
                let c0 = w0 + 0.16, c1 = w1 + 0.16, f = t + 0.07
                m.quad(v3(q(s0, f), w0), v3(q(s1, f), w1), v3(q(s1, f), c1), v3(q(s0, f), c0), .plain, cap, n: n)
                m.quad(v3(q(s0, f), w0), v3(q(s1, f), w1), v3(q(s1, t), w1), v3(q(s0, t), w0), .plain, cap * 0.8, n: V3(0, -1, 0))
                m.quad(v3(q(s0, f), c0), v3(q(s1, f), c1), v3(q(s1, -0.07), c1), v3(q(s0, -0.07), c0), .plain, cap, n: V3(0, 1, 0))
                m.quad(v3(q(s0, -0.07), w0), v3(q(s1, -0.07), w1), v3(q(s1, -0.07), c1), v3(q(s0, -0.07), c0), .plain, cap, n: -n)
                g.wall(q(s0, t), q(s1, t), max(w0, w1))
                if e % 2 == 0 {
                    let c = s0 + step / 2, r: Float = 0.42, d = t + 0.14, h = (h0 + h1) / 2, lo = min(l0, l1), hi = h + wall + 0.30
                    m.wall(q(c - r, d), q(c + r, d), lo, lo, hi, hi, out: i, .ashlar, stone * 1.03)
                    m.wall(q(c - r, 0), q(c - r, d), lo, lo, hi, hi, out: -u, .ashlar, stone)
                    m.wall(q(c + r, 0), q(c + r, d), lo, lo, hi, hi, out: u, .ashlar, stone)
                    m.quad(v3(q(c - r, d), hi), v3(q(c + r, d), hi), v3(q(c + r, 0), hi), v3(q(c - r, 0), hi), .plain, cap, n: V3(0, 1, 0))
                }
            }
        }
    }
}

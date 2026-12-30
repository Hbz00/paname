import simd

extension StreetPlates {
    static let green = V3(0.008, 0.073, 0.036), blue = V3(0.006, 0.027, 0.13), rim = V3(0.77, 0.82, 0.71)
    mutating func makeModels(_ h: Town.HouseKit) {
        for name in Set(byFront.values.flatMap { $0.map(\.name) }).sorted() {
            models[name] = h.part([16, 55], shadow: 0) { m, l in Self.board(m, name, l == 0) }
        }
        for (i, district) in StreetInk.districts.enumerated() {
            crowns[district] = h.part([16, 55], shadow: 0) { m, l in Self.arch(m, StreetInk.limit + i, l == 0) }
        }
    }

    private static func board(_ m: Mesh, _ name: Int, _ close: Bool) {
        let aged = name % 5 == 0
        if close {
            m.soft(V3(0, 0.2, 0.008), V3(0.45, 0.2, 0.008), 0.005, .trim, green)
            for side: Float in [-1, 1] {
                m.soft(V3(0.436 * side, 0.2, 0.021), V3(0.014, 0.196, 0.009), 0.004, .trim, green)
                m.soft(V3(0, 0.2 + 0.186 * side, 0.021), V3(0.424, 0.014, 0.009), 0.004, .trim, green)
            }
            let rust = V3(0.19, 0.06, 0.019)
            for x: Float in [-0.435, 0.435] {
                for y: Float in [0.023, 0.377] {
                    m.pill(V3(x, y - 0.002, 0.030), V3(0.011, 0.014, 0.002), .iron, rust * (aged ? 1 : 0.52), n: 2, seg: 6)
                    m.pill(V3(x, y, 0.032), V3(0.008, 0.008, 0.004), .chrome, V3(0.50, 0.44, 0.35), n: 2, seg: 6)
                    m.face(x - 0.005, x + 0.005, y - 0.001, y + 0.001, 0.0363, .iron, Craft.mast)
                }
            }
            if aged {
                var rng = RNG(UInt64(name))
                for _ in 0..<13 {
                    let x = rng.r(-0.4, 0.4), y: Float = rng.chance(0.4) ? 0.396 : 0.004
                    m.triangle(
                        V3(x, y, 0.031), V3(x + (y > 0.2 ? -1 : 1) * rng.r(0.007, 0.025), y, 0.031),
                        V3(x + 0.003, y + (0.2 - y) * 0.065, 0.031), .iron, rust)
                }
            }
        } else {
            m.face(-0.45, 0.45, 0, 0.4, 0.016, .trim, green)
        }
        m.face(-0.423, 0.423, 0.027, 0.373, 0.018, .trim, rim)
        // Bow the sheet just enough to catch a moving highlight.
        let count = close ? 6 : 1
        var previous: (UInt32, UInt32)?
        for i in 0...count {
            let u = Float(i) / Float(count), x = 2 * u - 1, z = 0.020 + 0.006 * (1 - x * x)
            let n = simd_normalize(V3(x * 0.029, 0, 1)), c = aged ? blue * 1.35 : blue
            let a = m.add(V3(x * 0.417, 0.033, z), n, StreetInk.uv(name, u, 1), c)
            let b = m.add(V3(x * 0.417, 0.367, z), n, StreetInk.uv(name, u, 0), c)
            if let (l, r) = previous {
                m.tri(l, a, b, .gallery)
                m.tri(l, b, r, .gallery)
            }
            previous = (a, b)
        }
    }

    private static func arch(_ m: Mesh, _ slot: Int, _ close: Bool) {
        let n = close ? 16 : 6
        func height(_ x: Float) -> Float { 0.510 - 0.11 * x * x }
        for i in 0..<n {
            let a = Float(i) * 2 / Float(n) - 1, b = Float(i + 1) * 2 / Float(n) - 1
            let l = V3(a * 0.22, height(a), 0.022), r = V3(b * 0.22, height(b), 0.022)
            m.quad(V3(l.x, 0.397, l.z), V3(r.x, 0.397, r.z), r, l, .trim, green)
            if close { m.quad(l, r, V3(r.x, r.y, 0), V3(l.x, l.y, 0), .trim, green) }
            let u = V3(a * 0.185, height(a * 0.84) - 0.014, 0.024), v = V3(b * 0.185, height(b * 0.84) - 0.014, 0.024)
            func uv(_ p: V3) -> V2 { StreetInk.uv(slot, 0.5 + p.x / 0.37, (0.496 - p.y) / 0.095) }
            let y = V3(u.x, 0.401, u.z), z = V3(v.x, 0.401, v.z)
            m.quad(y, z, v, u, .gallery, blue, uv: (uv(y), uv(z), uv(v), uv(u)))
        }
    }
}

extension TownFront {
    func streetNames(_ s: inout Parts) {
        guard let signs = H.streets, let plates = signs.byFront[entry] else { return }
        for p in plates {
            let r = p.rect, scale = V3(p.scale, p.scale, 1)
            for model in [signs.models[p.name], signs.crowns[p.district]].compactMap({ $0 }) {
                put(&s, model, r.mid, r.width, r.bottom, scale, V3(repeating: 1), 0, out: 0.001, height: r.top - r.bottom)
            }
        }
    }
}

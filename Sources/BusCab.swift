import simd

/// The cab belongs to the bus mesh. Only its wheel turns with the driver's hands.
enum BusCab {
    private static let rim = BusCar.rim, ax = V3(0, -simd.sin(rim.1), simd.cos(rim.1))
    static let wheel: [Geo] = (0..<3).map { l in
        let m = Mesh(), dk = V3(0.022, 0.0225, 0.024), g = [12, 7, 4][l]
        m.place(.zero, pitch: rim.1 - .pi / 2) { b in
            b.turnedRing(.zero, rim.2, 0.0145, [40, 20, 10][l], dk * 0.8, flat: true)
            b.pill(V3(0, -0.012, 0), V3(0.062, 0.020, 0.050), .trim, dk, n: 3, seg: g)
            for a in [Float(0), 2.6, 3.68] {
                b.bar(
                    [V3(sin(a + 1.57) * 0.05, -0.008, cos(a + 1.57) * 0.05), V3(sin(a + 1.57) * 0.21, -0.002, cos(a + 1.57) * 0.21)], .trim,
                    dk, e: 3, seg: 6
                ) { _ in V2(0.015, 0.008) }
            }
        }
        return m.geo()!
    }
    static func node() -> Node {
        let b = Node(geometry: wheel[0])
        b.lods = [(12, wheel[1]), (26, wheel[2])]
        b.castsShadow = false
        b.simdPosition = BusCar.driver + rim.0
        return b
    }
    static func turn(_ a: Float) -> simd_quatf { simd_quatf(angle: a, axis: ax) }
}

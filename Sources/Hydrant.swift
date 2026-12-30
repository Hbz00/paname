import simd

extension Craft {
    /// A red cast-iron fire hydrant. Only the pieces test places one.
    static func hydrant() -> Model {
        // A mesh is a list of corners and triangles. Work in metres with y up and the pavement at zero.
        // pieces sets the node on the kerb and looks towards the cap on the +z side.
        Kit.craft([8, 25, 65], shadow: 25) { mesh, level in
            // Keep this example below 500 triangles up close and 100 far away.
            // Drop the collar bolts first. The last mesh also casts the traced silhouette.
            let sides = [14, 10, 6][level]
            let red = V3(0.48, 0.022, 0.012), dark = V3(0.035, 0.032, 0.03)
            // The material controls reflections. The three numbers tint it in linear red, green and blue.
            let profile: [V2] = [
                V2(0.16, 0), V2(0.16, 0.07), V2(0.11, 0.10), V2(0.11, 0.67),
                V2(0.135, 0.69), V2(0.135, 0.73), V2(0.08, 0.79), V2(0, 0.80)
            ]
            mesh.lathe(.zero, profile, sides, .paint, red)
            if level == 2 { return }
            mesh.bar([V3(0, 0.49, 0.06), V3(0, 0.49, 0.20)], .iron, dark, e: 2, seg: sides) { _ in V2(0.076, 0.076) }
            mesh.box(V3(0, 0.49, 0.24), V3(0.055, 0.055, 0.04), .iron, dark)
            mesh.cyl(V3(0, 0.78, 0), 0.041, 0.06, 6, .iron, dark)
            if level == 0 {
                for i in 0..<4 {
                    let angle = Float(i) * .pi / 2
                    mesh.cyl(V3(0.136 * cos(angle), 0.065, 0.136 * sin(angle)), 0.013, 0.035, 6, .iron, dark)
                }
            }
        }
    }
}

import simd

/// Only the close body gets extra edges. The street mesh also feeds the contact solver.
enum Panels {
    static let budget = 5200

    // The unused wall dirt byte identifies parts whose edges meet in the rest mesh.
    static let lid: Float = 1 / 255, cover: Float = 2 / 255, holder: Float = 3 / 255, wing: Float = 4 / 255

    static let inner: Float = 8 / 255, lower: Float = 9 / 255, badge: Float = 10 / 255

    // Sample the actual shut line every five centimetres. Its ends turn back towards the wheels.
    static func leadingEdge(_ k: Kind) -> [V4] {
        let hood: Line
        switch k {
        case .hatch: hood = HatchCar.bonnet
        case .van: hood = VanCar.bonnet
        case .sport: hood = SportCar.bonnet
        default: hood = SaloonCar.bonnet
        }
        let scale: Float = k == .police ? PoliceCar.squash : 1
        var edge = [V4](repeating: .zero, count: 4)
        var last = nose(k).y
        for i in 0..<16 {
            let x = Float(i) * 0.05
            var front: Float = 0
            for j in hood.p.indices {
                let a = hood.p[j], b = hood.p[(j + 1) % hood.p.count]
                if (a.x > x) != (b.x > x) {
                    front = max(front, mix(a.y, b.y, (x - a.x) / (b.x - a.x)))
                }
            }
            if front > 0 { last = front * scale }
            edge[i / 4][i % 4] = last
        }
        return edge
    }

    // Hinge, leading edge, bumper clip and half width in the finished model.
    static func nose(_ k: Kind) -> V4 {
        let w = Spec.all[k]!.W * 0.5
        switch k {
        case .hatch: return V4(0.927, 1.698, 0.638, w)
        case .sport: return V4(0.905, 1.892, 0.458, w)
        case .van: return V4(2.018, 2.402, 0.690, w)
        case .police: return V4(1.086 * PoliceCar.squash, 2.184 * PoliceCar.squash, 0.625, w)
        default: return V4(1.086, 2.184, 0.625, w)
        }
    }

    static func stamp(_ m: Mesh, _ k: Kind) {
        if k == .scooter { return }
        for i in m.idx[M.plate.rawValue] { m.v[Int(i)].dirt = 6 / 255 }
        // The inner door card bends smoothly behind the creases of the steel skin.
        for mat in [M.leather, .trim] {
            for index in m.idx[mat.rawValue] {
                let i = Int(index), v = m.v[i]
                if v.dirt == 0 && (mat == .leather || v.px * v.nx < -0.24) { m.v[i].dirt = 7 / 255 }
            }
        }
        let nose = nose(k), scale: Float = k == .police ? PoliceCar.squash : 1
        if k != .bus {
            let hood: Line, door: Line
            switch k {
            case .hatch: (hood, door) = (HatchCar.bonnet, HatchCar.doorF)
            case .sport: (hood, door) = (SportCar.bonnet, SportCar.door)
            case .van: (hood, door) = (VanCar.bonnet, VanCar.doorF)
            default: (hood, door) = (SaloonCar.bonnet, SaloonCar.doorF)
            }
            for mat in [M.paint, .flat] {
                for index in m.idx[mat.rawValue] {
                    let i = Int(index), v = m.v[i], x = abs(v.px)
                    if v.pz < nose.x - 0.95 || v.py < 0.36 || v.dirt != 0 { continue }
                    let cut = hood(V2(x, v.pz / scale))
                    if mat == .flat && abs(cut) < 0.016 && v.py > nose.z + 0.060 && v.pz > nose.x - 0.16 {
                        m.v[i].dirt = cut < 0 ? inner : lower
                    } else if v.py > nose.z + 0.045 && v.pz > nose.x - 0.16 && cut < 0 {
                        m.v[i].dirt = lid
                    } else if x > nose.w - 0.12 && v.pz < nose.x && v.py < 0.91 {
                        let gap = door(V2(v.pz / scale, v.py))
                        if gap > 0 && gap < 0.08 { m.v[i].dirt = wing }
                    }
                }
            }
        }
        // Map each curved lamp cover from rim to rim, including the part that wraps round the wing.
        for end in [Float(-1), 1] {
            let glass = m.idx[M.glass.rawValue].filter {
                let v = m.v[Int($0)]
                return v.dirt == cover && v.pz * end > 0
            }
            guard !glass.isEmpty else { continue }
            func along(_ v: Vtx) -> Float { abs(v.px) - abs(v.pz) }
            var a: Float = 100, b: Float = -100
            for i in glass {
                let u = along(m.v[Int(i)])
                a = min(a, u)
                b = max(b, u)
            }
            var low = [Float](repeating: 100, count: 33), high = low.map { -$0 }
            func unit(_ v: Vtx) -> Float { (along(v) - a) / max(0.001, b - a) }
            for i in glass {
                let v = m.v[Int(i)], j = Int((unit(v) * 32).rounded())
                for t in max(0, j - 1)...min(32, j + 1) {
                    low[t] = min(low[t], v.py)
                    high[t] = max(high[t], v.py)
                }
            }
            for i in glass {
                let v = m.v[Int(i)], u = unit(v), j = Int((u * 32).rounded())
                m.v[Int(i)].u = u
                m.v[Int(i)].v = (v.py - low[j]) / max(0.001, high[j] - low[j])
            }
        }
    }

    static func refine(_ m: Mesh, _ k: Kind) {
        let spec = Spec.all[k]!
        var left = min(budget, m.faces / 10)
        func point(_ i: UInt32) -> V3 {
            let a = m.v[Int(i)]
            return V3(a.px, a.py, a.pz)
        }
        func middle(_ i: UInt32, _ j: UInt32) -> UInt32 {
            let a = m.v[Int(i)], b = m.v[Int(j)], p = (point(i) + point(j)) * 0.5
            let d = V3(a.nx + b.nx, a.ny + b.ny, a.nz + b.nz)
            let n = simd_length_squared(d) > 1e-6 ? simd_normalize(d) : V3(a.nx, a.ny, a.nz)
            m.v.append(
                Vtx(
                    px: p.x, py: p.y, pz: p.z, nx: n.x, ny: n.y, nz: n.z,
                    u: (a.u + b.u) * 0.5, v: (a.v + b.v) * 0.5, r: (a.r + b.r) * 0.5, g: (a.g + b.g) * 0.5, b: (a.b + b.b) * 0.5,
                    a: (a.a + b.a) * 0.5, wind: (a.wind + b.wind) * 0.5, tint: a.tint, dirt: (a.dirt + b.dirt) * 0.5,
                    lamp: (a.lamp + b.lamp) * 0.5))
            return UInt32(m.v.count - 1)
        }
        for material in [M.plate, .paint, .glass, .lens, .chrome, .trim, .flat] {
            let t = material.rawValue
            // Decide by edge alone so adjacent faces agree even across a UV seam.
            func score(_ a: V3, _ b: V3) -> Float {
                let l = simd_distance_squared(a, b)
                if l < 0.0081 { return 0 }
                let p = (a + b) * 0.5
                if p.y > 1.45 || p.y < 0.16 { return 0 }
                let end = abs(p.z) > spec.L * 0.5 - 0.35
                if material == .trim || material == .flat || material == .chrome {
                    if !end && abs(p.x) < spec.W * 0.46 { return 0 }
                    return l > (k == .bus ? 0.13 : 0.045) ? l : 0
                }
                return end || l > 0.0169 ? l : 0
            }
            var i = 0
            while i < m.idx[t].count && left > 0 {
                let a = point(m.idx[t][i]), b = point(m.idx[t][i + 1]), c = point(m.idx[t][i + 2])
                let u = score(a, b), v = score(b, c), w = score(c, a)
                if max(u, v, w) == 0 {
                    i += 3
                    continue
                }
                let j = u >= max(v, w) ? 0 : v >= w ? 1 : 2
                let x = m.idx[t][i + j], y = m.idx[t][i + (j + 1) % 3], z = m.idx[t][i + (j + 2) % 3]
                let h = middle(x, y)
                m.idx[t][i + (j + 1) % 3] = h
                m.tri(h, y, z, material)
                left -= 1
            }
        }
    }
}

import simd

extension Parcel {
    // All four models stand on y = 0, including on the passenger seat.
    var size: V3 {
        switch self {
        case .letters: return V3(0.274, 0.062, 0.177)
        case .meal: return V3(0.194, 0.265, 0.135)
        case .cake: return V3(0.338, 0.156, 0.292)
        case .crate: return V3(0.398, 0.245, 0.284)
        }
    }
    var heavy: Bool { self == .cake || self == .crate }
    func contact(_ side: Float) -> V3 {
        if self == .meal { return V3(0, size.y + 0.083, 0) }
        return V3(side * size.x / 2, min(size.y / 2, 0.036), 0)
    }
    func model() -> Geo? {
        let m = Mesh(), x = size.x / 2, h = size.y, z = size.z / 2
        let paper = V3(0.86, 0.81, 0.69), kraft = V3(0.45, 0.255, 0.11), wine = V3(0.34, 0.021, 0.045)
        func sheet(_ p: V3, _ s: V3, _ c: V3) { m.box(p, s, .felt, c, uvScale: 6) }
        func label(_ at: V3) {
            sheet(at, V3(0.105, 0.001, 0.068), paper)
            for i in 0..<3 {
                sheet(at + V3(-0.011, 0.0007, 0.009 * Float(i)), V3(i == 0 ? 0.049 : 0.06, 0.0005, 0.002), V3(0.1, 0.12, 0.14))
            }
            sheet(at + V3(0.034, 0.001, -0.016), V3(0.023, 0.001, 0.019), wine)
        }
        switch self {
        case .crate:
            sheet(V3(0, h / 2 - 0.002, 0), V3(size.x, h - 0.004, size.z), kraft)
            for side: Float in [-1, 1] {
                sheet(V3(0, h - 0.002, side * z / 2), V3(size.x, 0.004, z - 0.003), kraft * 1.08)
                sheet(V3(side * (x + 0.001), h - 0.036, 0), V3(0.002, 0.072, 0.046), V3(0.62, 0.39, 0.19))
            }
            sheet(V3(0, h + 0.001, 0), V3(size.x, 0.002, 0.046), V3(0.62, 0.39, 0.19))
            label(V3(-0.07, h + 0.001, 0.077))
        case .cake:
            sheet(V3(0, h / 2, 0), size, V3(0.86, 0.74, 0.71))
            sheet(V3(0, h - 0.019, 0), V3(size.x + 0.006, 0.04, size.z + 0.006), paper)
            sheet(V3(0, h / 2, 0), V3(0.018, h + 0.006, size.z + 0.008), wine)
            sheet(V3(0, h / 2, 0), V3(size.x + 0.008, h + 0.007, 0.018), wine)
            for s: Float in [-1, 1] {
                var p = V3(0, h + 0.01, 0)
                for q in [V3(0.043 * s, h + 0.04, 0), V3(0.055 * s, h + 0.018, 0), V3(0, h + 0.009, 0)] {
                    m.beam(p, q, 0.011, .felt, wine)
                    p = q
                }
            }
        case .letters:
            for i in 0..<10 {
                sheet(V3(0, (Float(i) + 0.5) * h / 10, 0), V3(size.x, h / 10 - 0.0003, size.z), i % 3 == 0 ? paper : V3(0.64, 0.69, 0.72))
            }
            label(V3(0.031, h + 0.001, 0))
            sheet(V3(-0.064, h / 2, 0), V3(0.012, h + 0.004, size.z + 0.003), wine)
        case .meal:
            sheet(V3(0, h / 2, 0), size, kraft * 1.25)
            sheet(V3(0, h - 0.015, 0), V3(size.x + 0.003, 0.031, size.z + 0.003), kraft)
            sheet(V3(0, h * 0.54, z + 0.001), V3(0.11, 0.065, 0.002), paper)
            sheet(V3(0, h * 0.54, z + 0.003), V3(0.072, 0.012, 0.002), wine)
            for s: Float in [-1, 1] {
                let handle = contact(s) + V3(0, 0, s * 0.007)
                for k: Float in [-1, 1] {
                    m.beam(V3(k * 0.062, h - 0.02, s * z), handle + V3(k * 0.034, 0, 0), 0.009, .felt, paper)
                }
                m.beam(handle - V3(0.034, 0, 0), handle + V3(0.034, 0, 0), 0.01, .felt, paper)
            }
        }
        return m.geo()
    }
}

extension Body {
    // Solve after the door, gait and arm smoothing have finished moving the shoulders.
    func supportParcel() {
        guard let (kind, parcel) = delivery, let q = stand else { return }
        let scale = node.simdScale.x, o = q.out, arms = q.limbs
        let navel = o.round(o.hip + 0.105, 0, 0)
        let front = mix3(rig.at(1, navel), rig.at(rig.chest, navel), smooth(o.hip + 0.04, o.hip + 0.32, navel.y))
        let bag = kind == .meal
        let axis = rig.palette[rig.chest].columns.2
        let yaw = simd_quatf(angle: atan2(axis.x, axis.z), axis: V3(0, 1, 0))
        let offset = bag ? V3(arms.arms[1].s * 0.34, -0.42, 0.055) : V3(0, 0, 0.05 + kind.size.z / 2)
        let centre = front * scale + yaw.act(offset)
        parcel.simdOrientation = yaw
        parcel.simdPosition = centre
        for k in 0..<2 where !bag || k == 1 {
            let a = arms.arms[k]
            let palm = (centre + yaw.act(kind.contact(a.s))) / scale
            reach[k] = (palm, 1)
            clasp[k] = .parcel
            let f = bag ? V3(0, -1, 0) : V3(0, -0.1, 1)
            let turn = yaw * Limbs.basis(f, V3(-a.s, 0, 0)) * a.ih
            let wrist = palm - turn.act(a.hf) * (a.wide * 0.95) - turn.act(a.hn) * 0.022
            let grip: Grip = bag ? .rod : .flat
            let put = Limbs.Put(p: wrist, q: turn, e: yaw.act(V3(a.s * 0.44, -1, -0.6)), g: grip)
            arms.arm(rig, k, put, 1)
            arms.close(rig, k, grip, 1)
        }
        if bag { parcel.simdPosition = q.palm(rig, 1) * scale - kind.contact(0) }
    }
}

extension TownJobs {
    /// what she has with her: from a delivery, or for the story
    var load: Parcel? { current?.kind ?? g.story?.load }
    func carry() {
        let p = g.player, fig = p.fig
        if parcel == nil, let kind = load { parcel = Node(geometry: wrapping[kind]) }
        guard let n = parcel else { return }
        let parent = load == nil ? nil : (p.vehicle?.shell ?? fig.node)
        guard n.parent !== parent else { return }
        if n.parent === fig.node {
            fig.scan?.delivery = nil
            for k in 0..<2 where fig.scan?.clasp[k] == .parcel {
                fig.scan?.clasp[k] = .free
                fig.reach(k, nil)
            }
        }
        n.removeFromParentNode()
        guard let parent, let kind = load else {
            parcel = nil
            return
        }
        parent.addChildNode(n)
        n.simdScale = V3(repeating: 1)
        n.simdOrientation = simd_quatf(angle: 0, axis: V3(0, 1, 0))
        if let v = p.vehicle {
            if let seat = CarDriver.seats[v.kind] {
                n.simdPosition = V3(-seat.x, seat.y + 0.012, seat.z + 0.215)
            } else {
                n.simdPosition = V3(0, v.bike >= 0 ? 0.99 : 0.90, -0.54)
                n.simdScale = V3(repeating: 0.8)
            }
        } else {
            n.simdPosition = V3(0, 1, 0.19 + kind.size.z / 2)
            fig.scan?.delivery = (kind, n)
            fig.scan?.supportParcel()
        }
    }
}

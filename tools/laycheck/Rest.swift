import Foundation
import simd

/// Measure the displayed skin once, on the last frame before getting up.
enum Rest {
    static let samples = Set((ProcessInfo.processInfo.environment["LAY_VIEWS"] ?? "").split(separator: ",").compactMap { Int($0) })

    static func record(_ id: Int, _ b: Body, _ skin: FallSkin, _ floor: FallGround, _ back: Bool) {
        let g = b.rig, l = b.limbs!, m = b.node.place, palette = g.palette
        let hip = g.spot(0), degrees: Float = 180 / .pi
        var gap = SIMD16<Float>(repeating: 10)
        var load = FallLoad()
        let draw = samples.contains(id)
        var cloud = [V4]()
        for v in skin.points {
            let local = v.at(palette), p = m * local
            let h = p.y - floor.high(V2(p.x, p.z))
            load.sample(v, h, g, l)
            let k = v.side
            switch v.part {
            case .hips: gap[1] = min(gap[1], h)
            case .torso, .back:
                if v.p.y >= g.pivot[g.chest].y - 0.08 { gap[0] = min(gap[0], h) } else { gap[8] = min(gap[8], h) }
            case .forearm, .upperArm:
                let elbow = g.pivot[l.arms[k].fore]
                if simd_length(v.p - V4(elbow, 1)) < 0.09 { gap[2 + k] = min(gap[2 + k], h) }
            case .shoe:
                let foot = l.legs[k]
                let i = v.p.z < g.pivot[foot.foot].z + 0.045 ? 4 : 6
                gap[i + k] = min(gap[i + k], h)
            default: break
            }
            if draw {
                cloud.append(V4(local.x - hip.x, local.y - hip.y, local.z - hip.z, Float(v.part.rawValue)))
            }
        }
        let z = load.gaps
        if draw {
            for i in -120...120 {
                let a = Float(i) * 0.01
                let p = m * V4(hip + V3(0, 0, a), 1)
                cloud.append(V4(0, (floor.high(V2(p.x, p.z)) - p.y) / b.node.simdScale.x, a, -1))
            }
            let file = URL(fileURLWithPath: ".out/lay/\(FallCheck.seed)-\(id).bin")
            try! cloud.withUnsafeBytes { try Data($0).write(to: file) }
        }
        for i in 0..<9 where z[i] > 0.015 { print("bad rest", id, i, z[i]) }
        var values: [Float] = [z[0], gap[0], gap[8], gap[1], gap[2], gap[3], z[7], z[8], z[9], z[10], z[3], z[4]]
        func bend(_ a: Int, _ j: Int, _ e: Int) -> Float {
            let u = simd_normalize(g.spot(j) - g.spot(a)), v = simd_normalize(g.spot(e) - g.spot(j))
            return acos(clampf(simd_dot(u, v), -1, 1)) * degrees
        }
        var toes = false
        for k in 0..<2 {
            let a = l.arms[k], f = l.legs[k]
            let d = g.plain(g.parent[f.thigh]).inverse.act(g.spot(f.calf) - g.spot(f.thigh))
            let angle = atan2(d.z, -d.y) * degrees
            let knee = bend(f.thigh, f.calf, f.foot), elbow = bend(a.upper, a.fore, a.hand)
            if angle < -20.01 || angle > 110.01 || knee > 140.01 || elbow > 145.01 { print("bad hinge", id, k, angle, knee, elbow) }
            values += [knee, elbow]
            if gap[6 + k] <= 0.015 && gap[4 + k] > gap[6 + k] + 0.03 { toes = true }
        }
        let face = g.plain(g.chest).inverse * g.plain(g.head)
        let look = face.act(V3(0, 0, 1))
        let yaw = atan2(look.x, look.z) * degrees, nod = asin(clampf(-look.y, -1, 1)) * degrees
        let tilt = acos(clampf(face.act(V3(0, 1, 0)).y, -1, 1)) * degrees
        if max(abs(yaw), abs(nod)) > 40.01 || tilt > 45.01 { print("bad neck", id, yaw, nod, tilt) }
        for i in g.bones.indices where g.bones[i].name.hasPrefix("Bip01 Spine") {
            let turn = 2 * acos(min(1, abs(simd_dot(g.plain(i), g.plain(g.parent[i]))))) * degrees
            if turn > 12.01 { print("bad spine", id, turn) }
        }
        values += [yaw, nod, tilt, toes ? 1 : 0, g.palette[g.chest].columns.0.y]
        // Remove heading and translation. Compare corresponding limbs within each facing.
        for i in l.legs.map(\.calf) + l.legs.map(\.foot) + l.arms.map(\.fore) + l.arms.map(\.hand) {
            let p = g.spot(i) - hip
            values += [p.x, p.y, p.z]
        }
        print("pose", id, back ? 1 : 0, values.map { String($0) }.joined(separator: " "))
    }
}

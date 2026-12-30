import simd

/// Compare attachments in the parent's own frame. A rigid turn must measure zero.
final class FallAudit {
    struct Peak {
        var value: Float = 0
        var at = "-"
        mutating func take(_ x: Float, _ label: @autoclosure () -> String) {
            if x > value {
                value = x
                at = label()
            }
        }
    }
    var leg = Peak(), arm = Peak(), joint = Peak(), motion = Peak(), reversals = Peak()
    var trial = ""
    var hipBack = Peak(), hipForward = Peak(), knee = Peak(), elbow = Peak(), spine = Peak(), neck = Peak(), carrying = Peak(),
        loadedKnee = Peak()
    var limp = [Peak](repeating: Peak(), count: 5), misses = [Int](repeating: 0, count: 5), kneeMiss = 0, handMiss = 0
    var heads = [Set<Int>(), Set<Int>()], arms = [Set<Int>(), Set<Int>()]
    private var noPlant = 0
    private var attachments = [Int]()
    private var raw = [V3]()
    private var previous = [V3]()
    private var direction = [V3]()
    private var turns = [[Int]]()
    private var resting = false

    func start(_ g: Rig, _ l: Limbs, _ name: String) {
        trial = name
        attachments = l.legs.map(\.thigh) + l.arms.map(\.upper) + [g.head]
        for i in g.bones.indices {
            let name = g.bones[i].name
            if name.hasPrefix("Bip01 Spine") || name == "Bip01 Neck" { attachments.append(i) }
        }
        raw = Array(repeating: .zero, count: g.parent.count)
        previous = raw
        direction = raw
        turns = Array(repeating: [], count: raw.count)
        resting = false
    }

    private func offset(_ g: Rig, _ i: Int) -> V3 {
        let j = g.parent[i]
        return g.plain(j).inverse.act(g.spot(i) - g.spot(j))
    }

    func capture(_ g: Rig) {
        for i in attachments { raw[i] = offset(g, i) }
    }

    func check(_ b: Body, _ tick: Int, rest: Bool) {
        guard let l = b.limbs else { return }
        let g = b.rig, m = b.node.place, size = b.node.simdScale.x
        func label(_ i: Int) -> String { "\(trial) frame \(tick) \(g.bones[i].name)" }
        func error(_ i: Int, _ j: Int, _ length: Float) -> Float { abs(simd_distance(g.spot(i), g.spot(j)) - length) * size }
        for a in l.arms {
            arm.take(error(a.upper, a.fore, a.la), label(a.upper))
            arm.take(error(a.fore, a.hand, a.lb), label(a.fore))
        }
        for a in l.legs {
            leg.take(error(a.thigh, a.calf, a.a), label(a.thigh))
            leg.take(error(a.calf, a.foot, a.b), label(a.calf))
        }
        for i in attachments { joint.take(simd_distance(offset(g, i), raw[i]) * size, label(i)) }
        if rest {
            for i in g.parent.indices {
                let p = m * V4(g.spot(i), 1), x = V3(p.x, p.y, p.z)
                let d = x - previous[i]
                previous[i] = x
                guard resting else { continue }
                motion.take(simd_length(d), label(i))
                if simd_length(d) > 0.0005 {
                    if simd_dot(direction[i], d) < 0 {
                        turns[i].removeAll { $0 <= tick - 60 }
                        turns[i].append(tick)
                        reversals.take(Float(turns[i].count), label(i))
                    }
                    direction[i] = d
                }
            }
        }
        resting = rest
    }
}

/// The projection of the mass along the body must lie between bearing points.
struct FallBalance {
    let axis: V2, center: V2
    var groups: Int = 0
    var lo: Float = 10, hi: Float = -10
    var balanced: Bool { groups.nonzeroBitCount >= 2 && lo <= 0 && hi >= 0 }

    init(_ b: Body, _ l: Limbs) {
        let g = b.rig, m = b.node.place
        func at(_ i: Int) -> V2 {
            let p = m * V4(g.spot(i), 1)
            return V2(p.x, p.z)
        }
        axis = norm(at(g.chest) - at(0))
        // Use the same mass distribution as Tumble.
        var total = at(g.head) * 5
        for k in 0..<2 {
            let a = l.arms[k], f = l.legs[k]
            total += at(f.thigh) * 11 + at(a.upper) * 10
            total += at(a.fore) * 2.4 + at(a.hand) + at(a.fingers[2][1]) * 0.5
            total += at(f.calf) * 5 + at(f.foot) * 2.6 + at(f.toe) * 0.8
        }
        center = total / 71.6
    }

    mutating func touch(_ v: FallSkin.Point, _ p: V2, _ b: Body, _ l: Limbs, _ back: Bool) {
        let shoulder = b.rig.pivot[l.arms[v.side].upper]
        let high = abs(v.p.y - shoulder.y) < 0.1 && abs(v.p.x) > 0.08
        switch v.part {
        case .upperArm where high: groups |= 1
        case .back, .torso: groups |= high ? 1 : 2
        case .hips: groups |= 4
        case .shoe where !back || v.p.z < b.rig.pivot[l.legs[v.side].foot].z + 0.045: groups |= 8
        default: return
        }
        let d = simd_dot(p - center, axis)
        lo = min(lo, d)
        hi = max(hi, d)
    }
}

// Measure the finished skin independently of the sparse points used by the solver.
struct FallLoad {
    var gaps = SIMD16<Float>(repeating: 10)
    mutating func sample(_ v: FallSkin.Point, _ gap: Float, _ g: Rig, _ l: Limbs) {
        let k = v.side
        switch v.part {
        case .head: gaps[0] = min(gaps[0], gap)
        case .calf, .thigh:
            if v.part == .calf { gaps[1 + k] = min(gaps[1 + k], gap) }
            if abs(v.p.y - g.pivot[l.legs[k].calf].y) < 0.07 { gaps[9 + k] = min(gaps[9 + k], gap) }
        case .shoe: gaps[3 + k] = min(gaps[3 + k], gap)
        case .forearm: gaps[5 + k] = min(gaps[5 + k], gap)
        case .hand: gaps[7 + k] = min(gaps[7 + k], gap)
        default: break
        }
    }
}

extension FallAudit {
    func load(_ b: Body, _ l: Limbs, _ hit: FallLoad, _ final: Bool, _ rise: Float, _ back: Bool) {
        let g = b.rig
        let z = hit.gaps
        if final {
            func hinge(_ i: Int, _ j: Int, _ k: Int) -> Float {
                acos(clampf(simd_dot(simd_normalize(g.spot(j) - g.spot(i)), simd_normalize(g.spot(k) - g.spot(j))), -1, 1)) * 57.29578
            }
            for k in 0..<2 {
                let a = l.arms[k], f = l.legs[k]
                let d = g.plain(g.parent[f.thigh]).inverse.act(g.spot(f.calf) - g.spot(f.thigh))
                let angle = atan2(d.z, -d.y) * 57.29578
                hipForward.take(angle, trial)

                hipBack.take(-angle, trial)
                knee.take(hinge(f.thigh, f.calf, f.foot), trial)
                elbow.take(hinge(a.upper, a.fore, a.hand), trial)
            }
            for i in attachments where g.bones[i].name.hasPrefix("Bip01 Spine") {
                spine.take(2 * acos(min(1, abs(simd_dot(g.plain(i), g.plain(g.parent[i]))))) * 57.29578, trial)
            }
            let face = g.plain(g.chest).inverse * g.plain(g.head)
            let look = face.act(V3(0, 0, 1))
            let yaw = atan2(look.x, look.z) * 57.29578
            let nod = asin(clampf(-look.y, -1, 1)) * 57.29578
            neck.take(max(abs(yaw), abs(nod)), trial)
            let arm = g.plain(g.chest).inverse.act(g.spot(l.arms[0].hand) - g.spot(l.arms[0].upper))
            let side = back ? 1 : 0
            heads[side].insert(Int((yaw / 10).rounded()))
            arms[side].insert(Int((arm.y * 10).rounded()))
            for i in 0..<9 {
                let j = (i + 1) / 2
                limp[j].take(z[i], trial)
                if z[i] > 0.015 { misses[j] += 1 }
            }

        }
        if rise >= 0 && !back {
            let k = l.legs[1].calf
            if b.bed.on == k {
                let side = b.surface?.supportingKnee ?? 1
                loadedKnee.take(z[9 + side], "\(trial) \(rise)")
                if z[9 + side] > 0.015 { kneeMiss += 1 }
            }
            let shoulder = (g.spot(l.arms[0].upper) + g.spot(l.arms[1].upper)) / 2
            let over = max(g.spot(k).z, g.spot(l.legs[0].calf).z)
            // A support must remain planted until the leading knee comes through or the feet take over.
            if shoulder.z > over && (b.bed.on == k || rise >= 0.10 && min(z[3], z[4]) > 0.015) {
                carrying.take(min(z[7], z[8]), "\(trial) \(rise)")
                if min(z[7], z[8]) > 0.015 { handMiss += 1 }
                if !((b.bed.hand[0] != nil && z[7] <= 0.015) || (b.bed.hand[1] != nil && z[8] <= 0.015)) { noPlant += 1 }
            }
        }
    }
    func report() {
        for (name, p) in zip(
            [
                "hip back", "hip forward", "knee", "elbow", "spine", "neck", "carrying", "loaded knee", "head", "shin", "foot", "forearm",
                "hand"
            ], [hipBack, hipForward, knee, elbow, spine, neck, carrying, loadedKnee] + limp)
        { SelfTest.log("peak \(name) \(p.value) \(p.at)") }
        SelfTest.log("misses \(misses) hands \(handMiss) knees \(kneeMiss) styles \(heads.map{$0.count}) \(arms.map{$0.count})")
        SelfTest.check(misses.reduce(0, +) == 0, "limp contact")
        SelfTest.check(
            hipBack.value <= 20.01 && hipForward.value <= 110.01 && knee.value <= 140.01 && elbow.value <= 145.01 && spine.value <= 12.01
                && neck.value <= 40.01, "resting joint limits")
        SelfTest.check((heads + arms).allSatisfy { $0.count >= 4 }, "arm and head variation on front and back")
        SelfTest.check(
            handMiss == 0 && kneeMiss == 0 && noPlant == 0, "carrying hands and knees (\(noPlant) frames without a planted hand)")
    }
}

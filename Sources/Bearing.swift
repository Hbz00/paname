import simd

/// How somebody holds the trunk while standing, and what keeps it like that in recorded starts, stops and turns.
/// The performers threw themselves into these: up to 30 degrees forward with bent knees, for a quick turn or the first step. In a street that looks like a bow.
struct Bearing {
    /// degrees forward (as radians) of the bones that matter, and how high the hips are
    let pelvis: Float, chest: Float, head: Float, height: Float

    /// what a person may lean further than while standing, in radians; the nearer to it, the more is held back
    private struct Leeway {
        let pelvis: Float, chest: Float, head: Float
        static let step = Leeway(pelvis: 0.07, chest: 0.12, head: 0.20), turn = Leeway(pelvis: 0.05, chest: 0.08, head: 0.16)
    }
    /// how far the hips may sink, in metres: enough for a first step, too little for a squat
    private static let sink: Float = 0.018

    init(_ q: [simd_quatf], _ r: [SIMD3<Float>], _ bones: [String], _ a: StrideAxes) {
        let n = bones.count
        var sum = SIMD4<Float>(0, 0, 0, 0)
        for f in r.indices {
            let p = Bearing.lean(q, f * n, bones, a)
            sum += SIMD4(p.pelvis, p.chest, p.head, r[f].y)
        }
        sum /= Float(r.count)
        pelvis = sum.x
        chest = sum.y
        head = sum.z
        height = sum.w
    }

    /// Straightens a whole way of walking by the same angles in every picture. What is ordinary stays; whoever was recorded hurrying or playing an old man was bent double with bent knees, and keeps a third of what is beyond ordinary.
    func straighten(_ q: inout [simd_quatf], _ r: inout [SIMD3<Float>], _ bones: [String], _ a: StrideAxes) {
        let mean = Bearing(q, r, bones, a), n = bones.count
        /// how far something has to come back that is `x` away from ordinary, when `free` is still ordinary
        func back(_ x: Float, _ free: Float, _ keep: Float) -> Float {
            abs(x) <= free ? 0 : (free - abs(x)) * (1 - keep) * (x < 0 ? -1 : 1)
        }
        let
            up = Bearing.spread(
                bones, back(mean.pelvis - pelvis, 0.12, 0.3), back(mean.chest - chest, 0.10, 0.35), back(mean.head - head, 0.14, 0.5)),
            rise = -back(height - mean.height, 0.04, 0.3)
        for f in r.indices {
            Strides.tip(&q, f * n, a.parent, up)
            r[f].y += rise
        }
    }
    /// the angles for every bone: the back takes the way from the pelvis to the chest in steps, the arms and legs keep the direction they had
    private static func spread(_ bones: [String], _ low: Float, _ high: Float, _ top: Float) -> [Float] {
        bones.map {
            switch $0.dropFirst(6) {
            case "Pelvis": return low
            case "Spine": return low + (high - low) / 3
            case "Spine1": return low + (high - low) * 2 / 3
            case "Spine2", "L Clavicle", "R Clavicle": return high
            case "Neck": return (high + top) / 2
            case "Head": return top
            default: return 0
            }
        }
    }

    /// Brings the trunk of a start, a stop or a turn up towards the standing one.
    func steady(_ q: inout [simd_quatf], _ r: inout [SIMD3<Float>], _ bones: [String], _ a: StrideAxes, turning: Bool) {
        let n = bones.count, most = turning ? Leeway.turn : Leeway.step
        func back(_ p: Float, _ calm: Float, _ m: Float) -> Float { calm + m * tanh((p - calm) / m) - p }
        for f in r.indices {
            let p = Bearing.lean(q, f * n, bones, a), low = back(p.pelvis, pelvis, most.pelvis), high = back(p.chest, chest, most.chest),
                top = back(p.head, head, most.head)
            Strides.tip(&q, f * n, a.parent, Bearing.spread(bones, low, high, top))
            r[f].y = height - Bearing.sink * tanh((height - r[f].y) / Bearing.sink)
        }
    }

    /// how far forward pelvis, chest and head are in one picture whose first bone is number `at`
    private static func lean(_ q: [simd_quatf], _ at: Int, _ bones: [String], _ a: StrideAxes) -> (pelvis: Float, chest: Float, head: Float)
    {
        var g = [simd_quatf]()
        g.reserveCapacity(bones.count)
        for i in bones.indices {
            let p = a.parent[i]
            g.append(p < 0 ? q[at + i] : g[p] * q[at + i])
        }
        func pitch(_ name: String) -> Float {
            guard let i = bones.firstIndex(of: "Bip01 " + name) else { return 0 }
            let up = (g[i] * simd_quatf(vector: a.rest[i]).inverse).act(SIMD3(0, 1, 0))
            return atan2(up.z, up.y)
        }
        return (pitch("Pelvis"), pitch("Spine2"), pitch("Head"))
    }
}

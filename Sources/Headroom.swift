import simd
import Foundation

/// How much room there is over the heads in a car. The roof is measured on the finished body: the lowest surface over each place, every 10 cm.
enum Headroom {
    /// the outermost points of a head as it is drawn, with hair, hat and headphones, in 33 directions
    static func crown(_ s: Cast.Soup, _ hair: HairGeo?, _ y: Float) -> [V3] {
        var D = [V3(0, 1, 0)]
        for (e, n) in [(Float(0.15), 10), (0.6, 12), (1.05, 10)] {
            for i in 0..<n {
                let a = Float(i) / Float(n) * 2 * .pi
                D.append(V3(sin(a) * cos(e), sin(e), cos(a) * cos(e)))
            }
        }
        var best = [Float](repeating: -1e9, count: D.count), at = [V3](repeating: V3(0, y + 0.2, 0), count: D.count)
        func see(_ p: V3) {
            if p.y < y + 0.05 { return }
            for i in D.indices {
                let d = simd_dot(p, D[i])
                if d > best[i] {
                    best[i] = d
                    at[i] = p
                }
            }
        }
        for v in s.v { see(V3(v.px, v.py, v.pz)) }
        hair?.points(see)
        return at
    }
    /// the lining of each roof: its height along the middle of the car from z -1.0 on, every 10 cm, and how far it falls away to the side, every 10 cm. Taken from `measured`; a test holds them together
    private static let roofs: [Kind: ([Float], [Float])] = [
        .hatch: (
            [1.436, 1.441, 1.446, 1.450, 1.452, 1.454, 1.454, 1.453, 1.450, 1.444, 1.429, 1.399, 1.355, 1.300],
            [0, 0.001, 0.004, 0.009, 0.016, 0.054, 0.140, 0.30]
        ),
        .sedan: (
            [1.332, 1.352, 1.373, 1.387, 1.398, 1.408, 1.416, 1.421, 1.424, 1.425, 1.422, 1.414, 1.390, 1.340],
            [0, 0.001, 0.003, 0.008, 0.014, 0.027, 0.070, 0.235]
        ),
        .sport: (
            [1.123, 1.140, 1.155, 1.168, 1.178, 1.185, 1.191, 1.194, 1.195, 1.193, 1.187, 1.170, 1.141, 1.103],
            [0, 0.001, 0.004, 0.009, 0.017, 0.046, 0.120, 0.30]
        ),
        .van: (
            [2.249, 2.248, 2.250, 2.252, 2.249, 2.248, 2.252, 2.251, 2.248, 2.248, 2.250, 2.246, 2.220, 2.200],
            [0, 0.001, 0.003, 0.006, 0.011, 0.016, 0.024, 0.034]
        )
    ]
    static func roof(_ k: Kind) -> ((V3) -> Float)? {
        guard let (c, d) = roofs[k == .taxi || k == .police ? .sedan : k] else { return nil }
        func at(_ l: [Float], _ u: Float) -> Float {
            let f = clampf(u, 0, Float(l.count) - 1.001), i = Int(f)
            return mix(l[i], l[i + 1], f - Float(i))
        }
        return { p in at(c, (p.z / (k == .police ? PoliceCar.squash : 1) + 1) * 10) - at(d, abs(p.x) * 10) }
    }
    static let nx = 9, nz = 16, step: Float = 0.10, z0: Float = -1.0
    static func measured(_ k: Kind) -> [Float] {
        var T: [(V3, V3, V3)] = []
        do {
            let m = CarModels.shape(k, 0, false)
            func p(_ i: UInt32) -> V3 {
                let q = m.v[Int(i)]
                return V3(q.px, q.py, q.pz)
            }
            for l in m.idx { for t in stride(from: 0, to: l.count, by: 3) { T.append((p(l[t]), p(l[t + 1]), p(l[t + 2]))) } }
        }
        let from: Float = k == .van ? 1.6 : (k == .sport ? 0.98 : 1.18)
        var r = [Float](repeating: 9, count: nx * nz)
        for (a, b, c) in T where max(a.y, b.y, c.y) > from {
            let D = (b.x - a.x) * (c.z - a.z) - (b.z - a.z) * (c.x - a.x)
            if abs(D) < 1e-9 { continue }
            for z in 0..<nz {
                for x in 0..<nx {
                    let X = Float(x) * step, Z = z0 + Float(z) * step, u = ((X - a.x) * (c.z - a.z) - (Z - a.z) * (c.x - a.x)) / D,
                        w = ((b.x - a.x) * (Z - a.z) - (b.z - a.z) * (X - a.x)) / D
                    if u < 0 || w < 0 || u + w > 1 { continue }
                    let y = a.y + (b.y - a.y) * u + (c.y - a.y) * w
                    if y > from { r[z * nx + x] = min(r[z * nx + x], y) }
                }
            }
        }
        return r
    }
    /// everybody who may drive, in every car they may drive, straight on and in a bend: nothing of head, hair or hat may be above the lining as it is drawn
    static func check() -> [(Bool, String)] {
        // the highest of the four corners: mirrors and head rests are lower and not a roof
        var out: [(Bool, String)] = []
        for k in [Kind.hatch, .sedan, .taxi, .police, .sport, .van] {
            let R = measured(k), f = roof(k)!
            func real(_ p: V3) -> Float {
                let X = clampf(abs(p.x) / step, 0, Float(nx) - 1.01), Z = clampf((p.z - z0) / step, 0, Float(nz) - 1.01), i = Int(X),
                    j = Int(Z)
                var m: Float = 0
                for (a, b) in [(i, j), (i + 1, j), (i, j + 1), (i + 1, j + 1)] {
                    let y = R[b * nx + a]
                    if y < 8 { m = max(m, y) }
                }
                return m < 1e-3 ? f(p) : min(m, f(p) + 0.03)
            }
            var worst: [(Float, String)] = [], n = 0, tips: [(Float, String)] = []
            for w in k == .police ? [Crowd.cop] : Riders.drivers(k) + [Crowd.zelie] {
                guard let b = Body(w) else { continue }
                b.node.simdScale = V3(1, 1, 1) * w.tall
                for side in [Float(1), -1] {
                    guard let p = Perch.of(k, side) else { continue }
                    b.node.simdPosition = V3(p.hip.x, p.floor, p.hip.z)
                    var q = Body.Saddle(), m: Float = -1
                    for i in 0..<240 {
                        b.ride(p, &q, steer: 0.35 * sin(Float(i) / 40), speed: 7, near: false, 1 / 60)
                        if i % 6 != 0 { continue }
                        let at = b.node.simdPosition
                        for c in b.stand!.out.crown {
                            let v = b.rig.at(b.headBone, c) * w.tall + at
                            m = max(m, v.y - real(v))
                        }
                    }
                    n += 1
                    worst.append((m, w.name + (side > 0 ? "" : " beside")))
                    tips.append((q.tip, w.name + String(format: " %.2f", (b.stand!.out.rise) * w.tall)))
                }
            }
            worst.sort { $0.0 > $1.0 }
            tips.sort { $0.0 > $1.0 }
            out.append(
                (
                    worst[0].0 < 0.004,
                    "\(k): \(n) seats, highest point against the lining "
                        + worst.prefix(6).map { String(format: "%.0f mm ", $0.0 * 1000) + $0.1 }.joined(separator: ", ") + "; lying back "
                        + tips.prefix(6).map { String(format: "%.2f ", $0.0) + $0.1 }.joined(separator: ", ")
                ))
        }
        if let b = Body(Crowd.zelie) {
            for p in [Perch.scooter, .bicycle(0, racer: false, down: 0, 1)] {
                var q = Body.Saddle()
                b.telephone(true)
                b.hand.isHidden = true
                b.ride(p, &q, steer: 0, speed: 3, near: false, 1 / 60)
                out.append((b.hands.isEmpty && !b.hand.isHidden, "both hands free on the \(p.floor > 0 ? "scooter" : "bicycle")"))
            }
        }
        return out
    }
}

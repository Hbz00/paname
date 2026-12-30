import Foundation
import simd

/// `drive rider`: does whoever rides the scooter hold it? The skin as it is drawn against the grips and the board, picture by picture: standing, creeping with the bars right over, leaning, braking, at full speed. No pictures
extension SelfTest {
    /// points of the drawn person that hang on some bones, in the resting body, with their weights
    struct Patch {
        var p: [V3] = [], i: [SIMD4<UInt8>] = [], w: [SIMD4<UInt8>] = []
        init(_ g: Geo, _ bones: Set<Int>) {
            guard let (b, o) = g.skin else { return }
            let v = g.vb.contents() + g.vo, s = b.contents() + o
            for k in 0..<g.vn {
                let i = s.load(fromByteOffset: k * 8, as: SIMD4<UInt8>.self), w = s.load(fromByteOffset: k * 8 + 4, as: SIMD4<UInt8>.self)
                var t = 0
                for j in 0..<4 where bones.contains(Int(i[j])) { t += Int(w[j]) }
                if t > 200 {
                    let q = v.load(fromByteOffset: k * MemoryLayout<PV>.stride, as: PV.self)
                    p.append(V3(q.px, q.py, q.pz))
                    self.i.append(i)
                    self.w.append(w)
                }
            }
        }
        func now(_ r: Rig, _ M: simd_float4x4) -> [V3] {
            p.indices.map { k in
                var q = V4(0, 0, 0, 0)
                for j in 0..<4 where w[k][j] > 0 { q += r.palette[Int(i[k][j])] * V4(p[k], 1) * (Float(w[k][j]) / 255) }
                let x = M * (q / max(q.w, 0.01))
                return V3(x.x, x.y, x.z)
            }
        }
    }
    /// the sewn cloth around both shoulders, and the threads of it that lie between two triangles
    struct Shoulders {
        var tri: [SIMD3<Int>] = [], p: [V3] = [], i: [SIMD4<UInt8>] = [], w: [SIMD4<UInt8>] = [], pairs: [(Int, Int, Int, Int)] = []
        init(_ g: Geo, _ joints: [V3]) {
            guard let (b, o) = g.skin else { return }
            let v = g.vb.contents() + g.vo, s = b.contents() + o
            var number: [SIMD3<Int32>: Int] = [:], at: [UInt32: Int] = [:]
            func point(_ k: UInt32) -> Int {
                if let a = at[k] { return a }
                let q = v.load(fromByteOffset: Int(k) * MemoryLayout<PV>.stride, as: PV.self), x = V3(q.px, q.py, q.pz),
                    key = SIMD3<Int32>(Int32((x.x * 8000).rounded()), Int32((x.y * 8000).rounded()), Int32((x.z * 8000).rounded()))
                if let a = number[key] {
                    at[k] = a
                    return a
                }
                number[key] = p.count
                at[k] = p.count
                p.append(x)
                i.append(s.load(fromByteOffset: Int(k) * 8, as: SIMD4<UInt8>.self))
                w.append(s.load(fromByteOffset: Int(k) * 8 + 4, as: SIMD4<UInt8>.self))
                return p.count - 1
            }
            let ix = g.order(g.opaque)
            var edge: [SIMD2<Int>: (Int, Int)] = [:]
            for t in stride(from: 0, to: ix.count, by: 3) {
                let q = v.load(fromByteOffset: Int(ix[t]) * MemoryLayout<PV>.stride, as: PV.self), x = V3(q.px, q.py, q.pz),
                    kind = q.aux >> 28
                if kind == 0 || !joints.contains(where: { simd_distance($0, x) < 0.17 }) { continue }
                let a = point(ix[t]), b = point(ix[t + 1]), c = point(ix[t + 2])
                if a == b || b == c || a == c { continue }
                tri.append(SIMD3(a, b, c))
                for (m, n) in [(a, b), (b, c), (c, a)] {
                    let e = SIMD2(min(m, n), max(m, n))
                    if let was = edge.removeValue(forKey: e) {
                        pairs.append((e.x, e.y, was.0, tri.count - 1))
                    } else {
                        edge[e] = (tri.count - 1, 0)
                    }
                }
            }
        }
        /// how much cloth lies folded back on itself, as metres of crease, and the longest a thread is stretched
        func folded(_ r: Rig) -> (Float, Float) {
            let P = p.indices.map { k in
                var q = V4(0, 0, 0, 0)
                for j in 0..<4 where w[k][j] > 0 { q += r.palette[Int(i[k][j])] * V4(p[k], 1) * (Float(w[k][j]) / 255) }
                return V3(q.x, q.y, q.z) / max(q.w, 0.01)
            }
            func n(_ P: [V3], _ t: Int) -> V3 {
                let q = tri[t], c = simd_cross(P[q.y] - P[q.x], P[q.z] - P[q.x])
                return c / max(simd_length(c), 1e-9)
            }
            var long: Float = 0, most: Float = 0
            for (a, b, s, t) in pairs {
                let l = simd_distance(P[a], P[b])
                most = max(most, l / max(simd_distance(p[a], p[b]), 0.004))
                if simd_dot(n(p, s), n(p, t)) > 0.3 && simd_dot(n(P, s), n(P, t)) < -0.2 { long += l }
            }
            return (long, most)
        }
    }
    static func rider() {
        begin()
        g.missions.clean()
        g.fixedRain = 0
        put(g.walkSpot(Street.at(60, 11)), 0)
        drop(.scooter, Street.at(60, 2))
        guard let v = g.player.vehicle, let b = g.player.fig.scan, let geo = b.node.geometry else {
            check(false, "on the scooter")
            return
        }
        let r = b.rig
        func kin(_ n: String) -> Set<Int> {
            let k = r.index("Bip01 " + n)!
            return Set(
                r.bones.indices.filter {
                    var q = $0
                    while q >= 0 {
                        if q == k { return true }
                        q = r.parent[q]
                    }
                    return false
                })
        }
        let hands = ["L Hand", "R Hand"].map { Patch(geo, kin($0)) }, feet = ["L Foot", "R Foot"].map { Patch(geo, kin($0)) }
        if hands[0].p.count < 50 || feet[0].p.count < 50 {
            check(false, "skin of hands and feet: \(hands[0].p.count), \(feet[0].p.count) points")
            return
        }
        let cloth = Shoulders(geo, ["L UpperArm", "R UpperArm"].map { r.pivot[r.index("Bip01 " + $0)!] })
        var folds: Float = 0, pulled: Float = 0
        check(cloth.tri.count > 500, "sewn cloth at the shoulders: \(cloth.tri.count) triangles")
        let list: [(String, Float, Float, Float)] = [
            ("standing", 0, 0, 0), ("creeping, bars to the right", 6, 1, 0.3), ("creeping, bars to the left", 6, -1, 0.3),
            ("bend at 45", 45, 0.6, 0.4), ("full lean to the right at 50", 50, 1, 0.4), ("full lean to the left at 50", 50, -1, 0.4),
            ("braking from 60", 60, 0, -1), ("full gas", 20, 0, 1), ("at 90", 90, 0, 0.6)
        ]
        var worst = V4(0, 0, 0, 0), down: Float = 9, turned: Float = 0, jump: Float = 0, place = "", knock: Float = 0
        for (n, kmh, turn, gas) in list {
            let sp = kmh / 3.6
            v.pos = Street.at(78 - sp * 1.4, turn == 0 ? 2 : -4)
            v.heading = headingOf(Street.d)
            v.vel = v.fwd * sp
            v.yaw = 0
            v.steer = 0
            v.c.lean = 0
            v.c.settle { g.city.under($0, 0) }
            v.old = v.c
            v.hands = Hands()
            g.stepLeft = 0
            v.health = 100
            g.popT = 1e6
            for o in g.vehicles where o !== v { o.node.removeFromParentNode() }
            g.vehicles = [v]
            for q in g.peds { g.removePed(q) }
            g.peds = []
            // whoever is still getting on, or closes the hands, does not hold the bars yet
            var gap = V4(0, 0, 0, 0), signed = V2(9, -9), t = 0, last: [V3] = [], bars: Float = 0, crease: Float = 0
            sim(
                kmh == 0 ? 2.2 : abs(turn) == 1 && kmh > 20 ? 0.9 : 1.4,
                each: {
                    g.input.rt = max(gas, 0)
                    g.input.lt = max(-gas, 0)
                    g.input.lx = turn
                    t += 1
                    if g.player.mount != nil { t = min(t, 15) }
                    if t < 32 {
                        last = []
                        return
                    }
                    let c = cloth.folded(r)
                    folds = max(folds, c.0)
                    pulled = max(pulled, c.1)
                    crease = max(crease, c.0)
                    let M = g.player.fig.node.local * b.node.local
                    bars = max(bars, abs(v.steer))
                    var now: [V3] = []
                    for i in 0..<2 {
                        let (P, ax) = Scooter.grip(i == 0 ? 1 : -1, v.shownBars)
                        var near: Float = 9, touch = 0
                        for q in hands[i].now(r, M) {
                            let d = q - P, a = simd_dot(d, ax)
                            if abs(a) > 0.055 { continue }
                            let e = simd_length(d - ax * a) - 0.0168
                            near = min(near, e)
                            if e < 0.012 { touch += 1 }
                        }
                        gap[0] = max(gap[0], abs(near))
                        signed = V2(min(signed.x, near), max(signed.y, near))
                        if touch < 8 { gap[0] = max(gap[0], 0.05) }
                        now.append(P)
                        let F = feet[i].now(r, M), W = v.shell.local, low: Float
                        if i == 0 && abs(v.speed) < 0.3 {
                            low = F.map { q in
                                let w = W * V4(q, 1)
                                return w.y
                            }.min()!
                            if kmh == 0 && t > 45 {
                                down = min(
                                    down,
                                    max(
                                        0,
                                        0.05
                                            - abs(
                                                low
                                                    - (City.ground(v.pos - perp(v.fwd) * 0.33) + g.curbHeight(v.pos - perp(v.fwd) * 0.33)
                                                        - v.y))))
                                gap[3] = max(
                                    gap[3],
                                    abs(low - (City.ground(v.pos - perp(v.fwd) * 0.33) + g.curbHeight(v.pos - perp(v.fwd) * 0.33) - v.y)))
                            }
                        } else if abs(v.speed) > 1.6 {
                            low = F.map(\.y).min()!
                            gap[1] = max(gap[1], abs(low - 0.3235))
                            let c = F.reduce(V3(0, 0, 0), +) / Float(F.count)
                            gap[2] = max(gap[2], max(abs(c.x) - 0.146, max(-0.09 - c.z, c.z - 0.27)))
                        }
                    }
                    if let h = r.index("Bip01 Head") {
                        let c = M * r.globals[h].columns.3
                        now.append(V3(c.x, c.y, c.z))
                    }
                    if last.count == now.count {
                        for k in now.indices {
                            let far = simd_distance(now[k], last[k])
                            if v.c.daze > 0 {
                                knock = max(knock, far) /* a kerb throws the body and strikes the bars */
                            } else if far > jump {
                                jump = far
                                place = "\(k < 2 ? "hand" : "head"), \(n)"
                            }
                        }
                    }
                    last = now
                })
            g.input.clear()
            log(
                String(
                    format:
                        "   \(n): %.0f km/h, bars %.0f deg: skin of a hand to its grip %.1f...%.1f cm, soles to the board %.1f cm, middle of a foot %.1f cm over its edge, standing foot %.1f cm off the ground, arms and legs short by %.1f cm, jacket folded over along %.1f cm",
                    v.speed * 3.6, bars * 57.3, signed.x * 100, signed.y * 100, gap[1] * 100, max(0, gap[2]) * 100, gap[3] * 100,
                    (g.astride?.missed ?? 9) * 100, crease * 100))
            worst = simd_max(worst, gap)
            turned = max(turned, bars)
        }
        check(
            worst[0] < 0.010,
            String(format: "hands hold the grips: %.1f cm at worst, bars turned up to %.0f degrees", worst[0] * 100, turned * 57.3))
        check(worst[1] < 0.015 && worst[2] <= 0, String(format: "feet stand flat on the board: %.1f cm at worst", worst[1] * 100))
        check(worst[3] < 0.02, String(format: "at a halt the left foot is on the ground: %.1f cm", worst[3] * 100))
        check(jump < 0.03, String(format: "nothing jumps: %.1f cm in a picture at worst (%@)", jump * 100, place))
        check(
            knock < 0.07,
            String(format: "a kerb throws the body and strikes the bars, but nothing leaps: %.1f cm in a picture at worst", knock * 100))
        /* torn open behind the arm it was 206 cm and 9.2 times */ check(
            folds < 1.35 && pulled < 5,
            String(
                format:
                    "the jacket is not torn at the shoulders in full lean: folded over along %.0f cm, a thread %.1f times as long at most",
                folds * 100, pulled))
        g.exitCar(force: true)
    }
}

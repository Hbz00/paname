import Foundation
import simd

extension Pose {
    /// on one knee beside somebody, both hands forward
    static let kneel: Pose = {
        var p = Pose()
        p.act = .kneel
        p.hipsY = -0.44
        p.hips = V3(0.10, 0, 0)
        p.lL = V3(-1.52, 0, 0.10)
        p.kL = 1.50
        p.lR = V3(-0.02, 0, -0.06)
        p.kR = 1.62
        p.spine = V3(0.50, 0, 0)
        p.head = V3(0.12, 0, 0)
        p.aL = V3(-1.05, 0, 0.10)
        p.aR = V3(-0.90, 0, -0.06)
        p.eL = -0.55
        p.eR = -0.42
        return p
    }()
}

extension Body {
    /// where the lips are, and where the wrist of this hand is, in the space hands reach in
    var lips: V3? {
        if mouthBone < 0 { return nil }
        let c = rig.globals[mouthBone].columns.3
        return V3(c.x, c.y, c.z)
    }
    func wrist(_ k: Int) -> V3 {
        let c = rig.globals[palm[k].bone].columns.3
        return V3(c.x, c.y, c.z)
    }
    func elbow(_ k: Int) -> V3 { limbs.map { rig.spot($0.arms[k].fore) } ?? .zero }
}
extension Figure {
    /// brings what the hand holds to the lips; `d` is where its middle should be, seen from them. The hand looks for the mouth again and again, because heads move
    func sup(_ k: Int, _ d: V3) {
        guard let b = scan, let m = b.lips else { return }
        let u = b.level[k].simdPosition - b.elbow(k), l = simd_length(u)
        b.reach[k] = (
            m + d - (l > 1e-3 ? u / l : V3(0, 1, 0))
                * 0.085 /* a hand that is told where to go holds its thing so far beyond, see Body.stretch */,
            1
        )
    }
}

extension Life {
    /// somebody lies there. Once the first fright is over a few people come: one kneels down, one telephones, others stand in a loose half circle and look, and after a while they go on
    func aftermath() {
        for p in g.peds where p.role == .civ && p.out && p.timer < 1 && !troubles.contains(where: { $0.who === p }) {
            troubles.append(Trouble(at: p.pos, who: p, want: g.sky.hour > 7 && g.sky.hour < 22 ? 4 + rng.i(3) : 2 + rng.i(2)))
        }
        for i in troubles.indices {
            troubles[i].t += 0.1
            let mid = troubles[i].who.pos
            // whoever has not got there after a while gives up, and somebody else may
            for k in 0..<6 {
                if let p = troubles[i].by[k] {
                    if p.removed || p.mind?.errand != .watch {
                        troubles[i].by[k] = nil
                    } else if p.mind!.mode != .rest {
                        troubles[i].late[k] += 0.1
                        if troubles[i].late[k] > 16 {
                            let m = p.mind!
                            m.errand = .none
                            land(p, m)
                            troubles[i].by[k] = nil
                        }
                    }
                }
            }
            if troubles[i].t < 2.2 || troubles[i].t > 45 || g.level > 1 || !rng.chance(0.25) { continue }
            func free(_ q: V2, _ r: Float) -> Bool {
                g.city.resolve(q, r) == nil && !g.city.insideBuilding(q) && !g.vehicles.contains { $0.contains(q, 0.4) }
                    && (!g.city.roads.onRoad(q) || g.city.roads.onRoad(mid))
            }
            func place(_ k: Int, _ o: Float) -> V2? {
                for t in [0, 1, -1, 2] as [Float] {
                    let u = headingVec(o + [0.2, 0.75, -0.6, 1.4, -1.3, 0.1][k] + t * 0.25),
                        q = mid + u * [0.92, 2.1, 1.85, 2.3, 2.0, 2.9][k]
                    if free(q, 0.28) && (k == 0 || free(q + u * 0.8, 0.27)) { return q }
                }
                return nil
            }
            // the side with most room, chosen once
            if troubles[i].side == nil {
                var best = -1
                for a in 0..<10 {
                    let o = Float(a) * 0.628, n = (0..<6).reduce(0) { $0 + (place($1, o) == nil ? 0 : ($1 == 0 ? 2 : 1)) }
                    if n > best {
                        best = n
                        troubles[i].side = o
                    }
                }
            }
            guard let k = (0..<min(troubles[i].want, 6)).first(where: { troubles[i].by[$0] == nil && place($0, troubles[i].side!) != nil }),
                let q = place(k, troubles[i].side!)
            else { continue }
            guard
                let p = g.peds.filter({ p in
                    guard p.state == .walk, p.role == .civ, !p.mission, p.spot < 0, let m = p.mind,
                        m.mode == .way || m.mode == .wait || m.mode == .rest, m.errand != .watch, !m.own, m.lapse == nil, !m.across
                    else { return false }
                    let d = dist(p.pos, mid)
                    return d > 1.5 && d < 45 && g.city.raycast(p.pos, mid) > 0.93 && (g.city.roads.onRoad(mid) || !crosses(p.pos, mid))
                }).min(by: { dist($0.pos, mid) < dist($1.pos, mid) })
            else { continue }
            forget(p)
            guard let m = adopt(p, any: true) else { continue }
            troubles[i].by[k] = p
            troubles[i].late[k] = 0
            m.trip = nil
            m.errand = .watch
            m.part = k
            m.goal = q
            m.face = headingOf(mid - q)
            m.rest = rng.r(26, 48)
            m.done = nil
            m.turnTo = p.heading
            m.pace = max(m.pace, 1.75)
            if let w = m.way, let (a, _) = w.project(q) {
                m.goalA = a
                let d = w.gap(m.a, a)
                if m.mode == .way && abs(d) > 4 && !w.barred(m.a, abs(d), d >= 0 ? 1 : -1) {
                    m.dir = d >= 0 ? 1 : -1
                    continue
                }
            }
            m.legs = [q]
            m.route = []
            m.then = .rest
            m.mode = .legs
            m.halts = true
        }
        troubles.removeAll { $0.t > 70 || $0.who.removed }
    }
    /// is there a roadway between these two places?
    private func crosses(_ a: V2, _ b: V2) -> Bool {
        let n = max(2, Int(dist(a, b) / 2))
        for i in 1..<n where g.city.roads.onRoad(mix2(a, b, Float(i) / Float(n))) { return true }
        return false
    }
}

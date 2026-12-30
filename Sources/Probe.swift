import simd
import Foundation

/// What lies inside what: the drawn surface of a dressed body, asked point by point. For tests.
struct Probe {
    let s: Fitting.Skin, arm: [Float], part: [UInt8]
    private var bins: [[(V3, V3, V3, Bool)]], sleeves: [[(V3, V3, V3)]]
    static let step: Float = 0.02
    /// `arm`: how much of a point is carried by an arm. The trunk is every outer surface that is not
    init?(_ node: Node, _ who: Persona) {
        // the inside of a coat has the number of a weave that hooded jumpers have
        let lining: UInt8 = who.outfit.contains { $0.over && $0.weave == 10 } ? 99 : 10
        // the ends of a scarf lie over a hand as they like
        let loose = who.outfit.first { $0.kind == .scarf }.map { UInt8($0.weave) } ?? 98
        guard let s = Fitting.skin(node), let g = node.geometry, let sk = g.skin, let rig = node.rig else { return nil }
        self.s = s
        let b = (sk.0.contents() + sk.1).bindMemory(to: UInt8.self, capacity: g.vn * 8),
            parts = Set(
                rig.bones.indices.filter { i in ["UpperArm", "Forearm", "Hand", "Finger"].contains { rig.bones[i].name.contains($0) } })
        arm = (0..<g.vn).map { i in
            var t: Float = 0
            for j in 0..<4 where parts.contains(Int(b[i * 8 + j])) { t += Float(b[i * 8 + 4 + j]) / 255 }
            return t
        }
        part = (0..<g.vn).map { i in
            var m = 0
            for j in 1..<4 where b[i * 8 + 4 + j] > b[i * 8 + 4 + m] { m = j }
            return b[i * 8 + m]
        }
        bins = Array(repeating: [], count: 110)
        sleeves = Array(repeating: [], count: 110)
        for t in stride(from: 0, to: s.idx.count, by: 3) {
            let q = (0..<3).map { Int(s.idx[t + $0]) }
            if s.kind[q[0]] != 0 && s.kind[q[0]] != 4
                || s.kind[q[0]] == 4
                    && (s.sub[q[0]] == lining || s.sub[q[0]] == loose && q.allSatisfy { abs(s.p[$0].x) < 0.15 && s.p[$0].z > 0 })
            {
                continue
            }
            let mine = q.contains { arm[$0] > 0.35 }
            let a = s.p[q[0]], b = s.p[q[1]], c = s.p[q[2]], y0 = min(a.y, b.y, c.y), y1 = max(a.y, b.y, c.y)
            for i in max(0, Int((y0 + 0.1) / Probe.step))...min(109, max(0, Int((y1 + 0.1) / Probe.step))) {
                if mine { sleeves[i].append((a, b, c)) } else { bins[i].append((a, b, c, s.kind[q[0]] == 4)) }
            }
        }
    }
    /// how far it is outwards from `p` to the surface that shuts it in; nil when it lies free. `made`: only what was sewn
    func shut(_ p: V3, _ d: V3, far: Float = 0.12, made: Bool = false) -> Float? {
        let i = Int((p.y + 0.1) / Probe.step)
        if i < 0 || i >= bins.count { return nil }
        var best = far, inside = false
        for (a, b, c, m) in bins[i] where m || !made {
            let u = b - a, v = c - a, n = simd_cross(u, v), k = simd_dot(n, d)
            if abs(k) < 1e-9 { continue }
            let t = simd_dot(n, a - p) / k
            if t < 0 || t >= best { continue }
            let q = p + d * t - a, uu = simd_dot(u, u), uv = simd_dot(u, v), vv = simd_dot(v, v), qu = simd_dot(q, u), qv = simd_dot(q, v),
                D = uu * vv - uv * uv
            if D < 1e-14 { continue }
            let x = (vv * qu - uv * qv) / D, y = (uu * qv - uv * qu) / D
            if x < -1e-4 || y < -1e-4 || x + y > 1.0001 { continue }
            best = t
            inside = k > 0
        }
        return inside || (made && best < far) ? best : nil
    }
    /// can `p` be seen from outside? Yes when two of three looks along `d` and to both sides of it meet no cloth
    func open(_ p: V3, _ d: V3) -> Bool {
        let i = Int((p.y + 0.1) / Probe.step)
        if i < 0 || i >= bins.count { return true }
        var free = 0
        for w in [Float(0), 0.7, -0.7] {
            let e = simd_quatf(angle: w, axis: V3(0, 1, 0)).act(d)
            func hit(_ a: V3, _ b: V3, _ c: V3) -> Bool {
                let u = b - a, v = c - a, h = simd_cross(e, v), k = simd_dot(u, h)
                if abs(k) < 1e-10 { return false }
                let s = p - a, x = simd_dot(s, h) / k
                if x < 0 || x > 1 { return false }
                let q = simd_cross(s, u), y = simd_dot(e, q) / k
                if y < 0 || x + y > 1 { return false }
                let t = simd_dot(v, q) / k
                return t > 0.0005 && t < 0.15
            }
            if !bins[i].contains(where: { hit($0.0, $0.1, $0.2) }) && !sleeves[i].contains(where: { hit($0.0, $0.1, $0.2) }) { free += 1 }
        }
        return free > 1
    }
}

extension Fitting {
    /// one person in one stance: share of the forearms and palms that is inside the clothes (12 mm are cloth giving way; upper arms lie against the side and are counted on their own from 30 mm on), how deep the deepest point lies, and how much of a hand that belongs in a pocket is in it. nil: this person never stands like that
    static func arms(_ b: Body, _ base: Node, _ name: String, frames: Int = 80) -> (
        bad: Float, up: Float, tips: Float, deep: Float, hidden: Float, top: Float, at: String, thumb: Float
    )? {
        for i in 0..<frames { b.apply(.idle(Float(i) / 60), .idle(Float(i) / 60), speed: 0, scene: nil, 1 / 60, 13, gaze: nil, at: base) }
        guard b.stance == name, let st = b.stand?.st, let L = b.limbs, let q = Probe(b.node, b.who) else { return nil }
        let g = b.rig, hip = g.spot(1)
        var thumb: Float = 0, seen = 0, bad = 0, seenU = 0, badU = 0, seenF = 0, badF = 0, at = "", deep: Float = 0, in0 = 0, all0 = 0
        let holds = [st.l, st.r]
        for i in stride(from: 0, to: q.s.p.count, by: 3) where q.arm[i] > 0.9 && q.s.kind[i] != 5 {
            let p = q.s.p[i]
            let near = g.bones[Int(q.part[i])].name.hasPrefix(String(g.bones[L.arms[0].hand].name.prefix(7))) ? 0 : 1
            let a = L.arms[near], S = g.spot(a.upper), W = g.spot(a.hand), f = g.turn(a.hand).act(a.hf), out = simd_dot(p - W, f)
            if simd_distance(p, S) < a.la * 0.75 { continue }
            var d = V3(p.x - hip.x, 0, p.z - hip.z)
            if simd_length(d) < 0.02 { continue }
            d = simd_normalize(d)
            let r = q.shut(p - q.s.n[i] * 0.004, d)
            if holds[near] == .jeans || holds[near] == .coat, out > 0.035 {
                if q.s.kind[i] == 8 {
                    all0 += 1
                    if r != nil || !q.open(p, d) { in0 += 1 }
                }
                continue
            }
            if holds[near].inside { if out > (holds[near] == .jeans || holds[near] == .coat ? -0.10 : -0.02) { continue } }
            let tip = g.bones[Int(q.part[i])].name.contains("Finger"), up = q.part[i] == UInt8(a.upper)
            if tip { seenF += 1 } else if up { seenU += 1 } else { seen += 1 }
            if let r = r, tip, !holds[near].inside, r < 0.06 { thumb = max(thumb, r) }
            if let r = r, r > (up ? 0.030 : 0.012) {
                if tip { badF += 1 } else if up { badU += 1 } else { bad += 1 }
                if r > deep {
                    deep = r
                    at =
                        g.bones[Int(q.part[i])].name.replacingOccurrences(of: "Bip01 ", with: "")
                        + String(format: " %.0f", (p.y - hip.y) * 100)
                }
            }
        }
        // trousers may not come out over a top that lies on them
        var sewn = [Float](repeating: 9, count: 24)
        func slot(_ p: V3) -> Int { min(23, Int((atan2(p.x - hip.x, p.z - hip.z) / (2 * .pi) + 0.5) * 24)) }
        let short = b.who.outfit.contains { $0.kind == .knit || $0.kind == .jacket || $0.kind == .puffer }
        var out = 0, legs = 0
        if short {
            for i in q.s.p.indices
            where q.s.kind[i] == 4 && q.arm[i] < 0.05 && (q.s.sub[i] != 10 || b.who.outfit.contains { $0.over && $0.weave == 10 })
                && q.s.p[i].y > hip.y - 0.4
            {
                let k = slot(q.s.p[i])
                sewn[k] = min(sewn[k], q.s.p[i].y)
            }
            for i in q.s.p.indices where q.s.kind[i] == 0 && q.s.sub[i] == 2 && q.arm[i] < 0.05 {
                let p = q.s.p[i], k = slot(p)
                if p.y < max(sewn[k], sewn[(k + 1) % 24], sewn[(k + 23) % 24]) + 0.004 || sewn[k] > 5 { continue }
                var d = q.s.n[i]
                d.y = 0
                if simd_length(d) < 0.3 { continue }
                d = simd_normalize(d)
                if (b.who.outfit.first { $0.over }?.open ?? 0) > 0 && atan2(abs(p.x - hip.x), p.z - hip.z) < 0.9 { continue }
                legs += 1
                if q.shut(p - d * 0.001, d, far: 0.4, made: true) == nil { out += 1 }
            }
        }
        return (
            Float(bad) / Float(max(seen, 1)), Float(badU) / Float(max(seenU, 1)), Float(badF) / Float(max(seenF, 1)), deep,
            all0 == 0 ? 1 : Float(in0) / Float(all0), Float(out) / Float(max(legs, 1)), at, thumb
        )
    }
    /// everybody in every stance: a line for each kind of fault, and the worst of each
    static func stances(_ ws: [Persona], only: [String]? = nil) -> [(Bool, String)] {
        var digit: [(Float, String)] = [], arm: [(Float, String)] = [], uppers: [(Float, String)] = [], tips: [(Float, String)] = [],
            hand: [(Float, String)] = [], top: [(Float, String)] = [], n = 0, kinds: [String: Int] = [:]
        let bodies = ws.compactMap { w -> (Body, Node)? in
            guard let b = Body(w) else { return nil }
            let base = Node()
            b.node.simdScale = V3(1, 1, 1) * w.tall
            base.addChildNode(b.node)
            return (b, base)
        }
        Visage.eye = V3(0, 1.5, 3)
        var folded: [String] = [], tried = 0, held = 0
        for q in Stance.idle where q.l.strap && (only?.contains(q.name) ?? true) {
            let count = Body.count
            defer { Body.count = count }
            for w in ws where q.fits(w, Cast.shared?.outline(w) ?? Outline()) > 0 {
                for side in (q.r == .strapPack ? [2] : [0, 1]) {
                    tried += 1
                    Body.count = side
                    let who = w.name + " " + q.name + [" L", " R", " LR"][side]
                    guard let b = Body(w), let st = b.stand else {
                        folded.append(who)
                        continue
                    }
                    let base = Node()
                    base.addChildNode(b.node)
                    b.node.simdScale = V3(repeating: w.tall)
                    let pose = Stance(name: q.name, l: side == 1 ? .free : q.l, r: side == 0 ? .free : q.l)
                    st.idle(10)
                    b.apply(.idle(0), .idle(0), speed: 0, scene: nil, 1 / 60, 13, at: base)
                    if !st.clears(b.rig, pose) { continue }
                    st.restart()
                    st.idle(10)
                    st.take(pose)
                    for frames in [1, 30, 49] {
                        guard let x = arms(b, base, q.name, frames: frames) else {
                            if b.stance != "loose" { folded.append(who) }
                            break
                        }
                        held += 1
                        kinds[q.name, default: 0] += 1
                        n += 1
                        let line = who + String(format: " %.0f mm ", x.deep * 1000) + x.at
                        arm.append((x.bad, line))
                        uppers.append((x.up, line))
                        tips.append((x.tips, line))
                        digit.append((x.thumb, line))
                        for (i, a) in st.limbs.arms.enumerated() where side == 2 || side == i {
                            let g = b.rig, S = g.spot(a.upper), K = g.spot(a.fore), W = g.spot(a.hand)
                            if !(simd_distance(S, W) >= st.limbs.folded(st.out, i) - 0.001
                                && simd_dot(simd_normalize(K - S), simd_normalize(W - K)) >= -0.767)
                            {
                                folded.append(who)
                            }
                        }
                    }
                }
            }
        }
        for q in Stance.idle where !q.l.strap && (only?.contains(q.name) ?? true) {
            Stand.only = q.name
            var r = [(bad: Float, up: Float, tips: Float, deep: Float, hidden: Float, top: Float, at: String, thumb: Float)?](
                repeating: nil, count: bodies.count)
            r.withUnsafeMutableBufferPointer { p in
                let u = UncheckedBox(p)
                DispatchQueue.concurrentPerform(iterations: bodies.count) { i in
                    bodies[i].0.stand?.restart()
                    u.v[i] = arms(bodies[i].0, bodies[i].1, q.name)
                }
            }
            for (i, x) in r.enumerated() {
                guard let x = x else { continue }
                n += 1
                kinds[q.name, default: 0] += 1
                let who = bodies[i].0.who.name + " " + q.name
                let line = who + String(format: " %.0f mm ", x.deep * 1000) + x.at
                arm.append((x.bad, line))
                uppers.append((x.up, line))
                tips.append((x.tips, line))
                digit.append((x.thumb, line))
                if x.hidden < 1 {
                    hand.append(
                        (
                            1 - x.hidden,
                            who + (bodies[i].0.stand.map { ($0.st.l.inside ? " left" : "") + ($0.st.r.inside ? " right" : "") } ?? "")
                        ))
                }
                if x.top > 0 { top.append((x.top, who)) }
            }
        }
        Stand.only = nil
        func worst(_ l: [(Float, String)]) -> String {
            l.sorted { $0.0 > $1.0 }.prefix(14).map { String(format: "%.1f %% ", $0.0 * 100) + $0.1 }.joined(separator: ", ")
        }
        let a = arm.map(\.0).max() ?? 0, u = uppers.map(\.0).max() ?? 0, f = tips.map(\.0).max() ?? 0, h = hand.map(\.0).max() ?? 0,
            t = top.map(\.0).max() ?? 0
        return [
            (
                folded.isEmpty && (tried == 0 || held > 0),
                "\(tried) strap poses, \(held) samples, folded: " + folded.joined(separator: ", ")
            ), (a < 0.10, "\(n) ways of standing, forearms and palms inside the clothes: " + worst(arm)),
            (u < 0.60, "upper arms inside the clothes: " + worst(uppers)), (f < 0.24, "fingers inside the clothes: " + worst(tips)),
            (
                (digit.map(\.0).max() ?? 0) < 0.045,
                "the deepest finger or thumb: "
                    + digit.sorted { $0.0 > $1.0 }.prefix(14).map { String(format: "%.0f mm ", $0.0 * 1000) + $0.1 }.joined(separator: ", ")
            ), (h < 0.20, "hands in pockets that show: " + (hand.isEmpty ? "none" : worst(hand))),
            (t < 0.05, "trousers through a top above its hem: " + (top.isEmpty ? "none" : worst(top))),
            (
                kinds.count >= 10,
                "stances and how many people take them: "
                    + kinds.sorted { $0.value > $1.value }.map { "\($0.key) \($0.value)" }.joined(separator: ", ")
            )
        ]
    }

    /// starting, stopping and turning on the way: how far the lowest edge of a coat or a skirt comes up, and how fast it moves against the body
    static func hems(_ ws: [Persona]) -> [(Bool, String)] {
        guard let cast = Cast.shared else { return [] }
        let l = ws.filter { w in cast.flaps(w).contains { $0.kind != .scarf } }
        let bodies = l.map { Body($0) }
        var up = [(Float, String)](repeating: (0, ""), count: l.count), out = up
        up.withUnsafeMutableBufferPointer { a in
            out.withUnsafeMutableBufferPointer { o in
                let u = UncheckedBox(a), v = UncheckedBox(o)
                DispatchQueue.concurrentPerform(iterations: l.count) { i in
                    guard let b = bodies[i], let k = cast.flaps(l[i]).firstIndex(where: { $0.kind != .scarf }) else { return }
                    let f = cast.flaps(l[i])[k], base = Node()
                    b.node.simdScale = V3(1, 1, 1) * l[i].tall
                    base.addChildNode(b.node)
                    let edge = ((f.rows - 1) * f.cols)..<(f.rows * f.cols), rest = edge.map { f.p[$0].y }
                    for (what, pace, turn) in [
                        ("start", { (t: Float) in 1.4 * smooth(1.0, 1.4, t) }, Float(0)),
                        ("fast start", { (t: Float) in 3.6 * smooth(1.0, 1.6, t) }, 0),
                        ("stop", { (t: Float) in 1.4 * smooth(2.0, 1.6, t) }, 0), ("turn", { (t: Float) in 1.4 }, 1.6)
                    ] as [(String, (Float) -> Float, Float)] {
                        walk(b, base, 3, pace, turn: turn) { n, _ in
                            if n < 45 { return }
                            let p = b.cloth(k)
                            if p.count < edge.upperBound { return }
                            let hip = b.rig.spot(1)
                            for (j, x) in edge.enumerated() {
                                let h = p[x].y - rest[j], d = simd_length(V2(p[x].x - hip.x, p[x].z - hip.z))
                                if h > u.v[i].0 { u.v[i] = (h, l[i].name + " " + what) }
                                if d > v.v[i].0 { v.v[i] = (d, l[i].name + " " + what) }
                            }
                        }
                    }
                }
            }
        }
        func say(_ q: [(Float, String)]) -> String {
            q.sorted { $0.0 > $1.0 }.prefix(5).map { String(format: "%.0f cm ", $0.0 * 100) + $0.1 }.joined(separator: ", ")
        }
        let h = up.map(\.0).max() ?? 0, d = out.map(\.0).max() ?? 0
        var gap: Float = 9, who = "", skirts = 0
        for (i, w) in l.enumerated() where cast.flaps(w).contains(where: { $0.kind == .skirt }) {
            skirts += 1
            guard let b = bodies[i] else { continue }
            let base = Node()
            base.addChildNode(b.node)
            b.level[0].addChildNode(Node())
            b.settle()
            walk(b, base, 2, { min(1.4, $0 * 2) }, turn: 0.5) { _, _ in
                guard let c = b.swing?.hem(b.rig) else { return }
                let p = b.level[0].simdPosition
                for x in c.p where abs(x.z - p.z) < 0.125 && x.y > p.y - 0.52 && x.y < p.y + 0.03 {
                    let d = p.x - x.x
                    if d < gap {
                        gap = d
                        who = w.name
                    }
                }
            }
        }
        return
            (skirts == 0
            ? [] : [(gap >= 0.055 && gap < 9, String(format: "shopping beside the skirt, least room %.0f mm %@", gap * 1000, who))]) + [
                (
                    h < 0.20 && d < 0.75,
                    "\(l.count) coats and skirts at a start, a stop and a turn, the hem comes up by at most " + say(up)
                        + "; and stands off the hips by at most " + say(out)
                )
            ]
    }
    /// standing at ease: the weight over the feet, and the leg that carries it nearly straight
    static func balance(_ ws: [Persona]) -> [(Bool, String)] {
        var off: [(Float, String)] = [], knee: [(Float, String)] = [], n = 0
        Visage.eye = V3(0, 1.5, 3)
        for w in ws {
            guard let b = Body(w), let l = b.limbs else { continue }
            let base = Node()
            b.node.simdScale = V3(1, 1, 1) * w.tall
            base.addChildNode(b.node)
            var calm = 0
            for z in 0..<400 where z < 150 || calm < 40 {
                calm = b.motion?.s.contains { $0.way == .step } == true ? 0 : calm + 1
                b.apply(.idle(Float(z) / 60), .idle(Float(z) / 60), speed: 0, scene: nil, 1 / 60, 13, gaze: nil, at: base)
            }
            n += 1
            let g = b.rig, c = l.weight(g) + g.spot(0),
                f = l.legs.map { q -> (V3, V3, V3, V3) in (g.spot(q.thigh), g.spot(q.calf), g.spot(q.foot), g.spot(q.toe)) },
                load = b.stand?.load ?? 0, i = load >= 0 ? 0 : 1, x = [f[0].2.x, f[1].2.x], heel = min(f[0].2.z, f[1].2.z) - 0.05,
                toe = max(f[0].3.z, f[1].3.z) + 0.03
            // sideways: between the feet, and near the one that carries; front to back: between heel and toe
            let lo = min(x[0], x[1]), hi = max(x[0], x[1])
            var e = max(lo - c.x, c.x - hi, heel - c.z, c.z - toe, 0)
            if abs(load) > 0.6 { e = max(e, abs(c.x - x[i]) - 0.105) }
            off.append(
                (
                    e,
                    w.name + " " + b.stance
                        + (e > 0.01
                            ? String(
                                format: " (load %.1f, over %.0f/%.0f, feet %.0f %.0f, heel %.0f, toe %.0f)", load, c.x * 1000, c.z * 1000,
                                x[0] * 1000, x[1] * 1000, heel * 1000, toe * 1000) : "")
                ))
            let a = simd_normalize(f[i].1 - f[i].0), d = simd_normalize(f[i].2 - f[i].1)
            knee.append((acos(clampf(simd_dot(a, d), -1, 1)) * 180 / .pi, w.name + " " + b.stance))
        }
        func say(_ q: [(Float, String)], _ s: Float, _ t: String) -> String {
            q.sorted { $0.0 > $1.0 }.prefix(5).map { String(format: "%.0f \(t) ", $0.0 * s) + $0.1 }.joined(separator: ", ")
        }
        return [
            ((off.map(\.0).max() ?? 9) < 0.02, "\(n) people at ease, the weight beside what carries it by at most " + say(off, 1000, "mm")),
            ((knee.map(\.0).max() ?? 99) < 22, "the knee that carries is bent by at most " + say(knee, 1, "degrees"))
        ]
    }
    /// long hair that lies on collar and shoulders stays on them in every stance and wherever its wearer looks: share of the points near the cloth that were free at rest and lie under it now
    static func tresses(_ ws: [Persona]) -> [(Bool, String)] {
        guard let cast = Cast.shared else { return [] }
        let l = ws.filter { [.bob, .long, .wavy, .curly, .locs].contains($0.style) }
        Visage.eye = V3(0, 1.5, 3)
        var res: [(Float, String)] = []
        let lock = NSLock(), looks: [V3?] = [nil, V3(2, 1.7, 1.2), V3(-2, 1.7, 1.2), V3(0, 0.6, 1.2), V3(0.3, 3.4, 2)]
        for (z, q) in (["", "arms crossed", "hand on hip", "hands behind", "texting", "collar", "hands in front"]).enumerated() {
            Stand.only = q.isEmpty ? nil : q
            let bodies = l.map { Body($0) }
            DispatchQueue.concurrentPerform(iterations: l.count) { i in
                let w = l[i]
                guard let h = cast.hair(w), let b = bodies[i] else { return }
                let base = Node()
                b.node.simdScale = V3(1, 1, 1) * w.tall
                base.addChildNode(b.node)
                var pts: [V3] = []
                h.points { pts.append($0) }
                let mid = b.rig.pivot[Int(h.bones.y)], top = mid.y + 0.11, low = mid.y - 0.20
                guard let P = Probe(b.node, w) else { return }
                func away(_ p: V3, _ c: V3) -> V3 { simd_normalize(V3(p.x - c.x, 0, p.z - c.z + 1e-4)) }
                var near: [V3] = []
                for j in stride(from: 0, to: pts.count, by: max(1, pts.count / 9000)) {
                    let p = pts[j]
                    if p.y > top || p.y < low { continue }
                    let d = away(p, mid)
                    if P.shut(p, d, made: true) == nil && P.shut(p, d * -1, far: 0.05, made: true) != nil { near.append(p) }
                }
                if near.count < 40 { return }
                let look = looks[(z + i) % looks.count]
                for t in 0..<130 {
                    b.apply(.idle(Float(t) / 60), .idle(Float(t) / 60), speed: 0, scene: nil, 1 / 60, 13, gaze: look, at: base)
                }
                guard let N = Probe(b.node, w) else { return }
                let H = b.rig.palette[Int(h.bones.x)], K = b.rig.palette[Int(h.bones.y)], S = b.rig.palette[Int(h.bones.z)],
                    c = b.rig.spot(Int(h.bones.y))
                var bad = 0
                for p in near {
                    let y = h.carried(p), v = V4(p, 1), q0: V4 = (H * v) * y.x, q1: V4 = (K * v) * y.y, q2: V4 = (S * v) * y.z,
                        q: V4 = q0 + q1 + q2, x = V3(q.x, q.y, q.z)
                    if let r = N.shut(x, away(x, c), made: true), r > 0.002 { bad += 1 }
                }
                lock.lock()
                res.append(
                    (
                        Float(bad) / Float(near.count),
                        w.name + " " + b.stance + ["", " looks left", " looks right", " looks down", " looks up"][(z + i) % looks.count]
                    ))
                lock.unlock()
            }
        }
        Stand.only = nil
        res.sort { $0.0 > $1.0 }
        var m: Float = 0
        for x in res { m += x.0 / Float(res.count) }
        return [
            (
                res.count > 20 && res[0].0 < 0.15,
                "long hair in \(res.count) cases, under the collar it lay on: mean " + String(format: "%.1f %%, ", m * 100)
                    + res.prefix(8).map { String(format: "%.0f %% ", $0.0 * 100) + $0.1 }.joined(separator: ", ")
            )
        ]
    }
}

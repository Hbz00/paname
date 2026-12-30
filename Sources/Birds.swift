import Foundation
import simd

/// Pigeons on the boulevard: they walk about, peck between the slabs, and take off when somebody comes too close.
extension Craft {
    private static let sky = V3(0.205, 0.225, 0.255), soot = V3(0.020, 0.021, 0.024), rose = V3(0.36, 0.090, 0.075)
    /// rings of skin from tail to breast: (z, y, half width, half height)
    private static func hull(_ m: Mesh, _ st: [V4], _ seg: Int, _ mat: M = .cloth, _ col: (Int, Float) -> V3) {
        m.weave(
            st.map { s in
                (0..<seg).map { j in
                    let a = Float(j) / Float(seg) * 2 * .pi
                    return V3(cos(a) * s.z, s.y + sin(a) * s.w, s.x)
                }
            }, mat, wrap: true, uv: { i, j in V2(Float(j) / Float(seg) * 0.2, st[i].x) }
        ) { i, j in (col(i, sin(Float(j) / Float(seg) * 2 * .pi)), 1) }
    }
    static func pigeon(flying: Bool) -> Geo {
        let m = Mesh(), seg = 12
        hull(
            m,
            [
                V4(-0.176, 0.080, 0.001, 0.001), V4(-0.172, 0.081, 0.024, 0.004), V4(-0.150, 0.086, 0.027, 0.006),
                V4(-0.115, 0.097, 0.028, 0.011), V4(-0.075, 0.110, 0.038, 0.027), V4(-0.035, 0.119, 0.049, 0.041),
                V4(0.005, 0.126, 0.054, 0.049), V4(0.040, 0.134, 0.050, 0.050), V4(0.068, 0.146, 0.041, 0.043),
                V4(0.088, 0.158, 0.029, 0.031), V4(0.100, 0.165, 0.014, 0.016), V4(0.103, 0.167, 0.001, 0.001)
            ], seg
        ) { i, up in i < 2 ? soot : i > 6 ? mix3(sky * 0.72, V3(0.105, 0.070, 0.115), Float(i - 6) / 4) : sky * (up > 0.2 ? 1.0 : 0.80) }
        if !flying {
            for s in [Float(-1), 1] {
                let n = 9
                m.weave(
                    (0...n).map { i in
                        let t = Float(i) / Float(n), c = V3(s * (0.040 - 0.022 * t * t), 0.146 - 0.050 * t, 0.058 - 0.205 * t),
                            k = sin(min(1, t * 3.2 + 0.12) * .pi / 2) * (1 - 0.86 * smooth(0.55, 1, t))
                        return (0..<8).map { j in
                            let a = Float(j) / 8 * 2 * .pi * -1
                            return c + V3(cos(a) * 0.017 * k, sin(a) * 0.036 * k, 0)
                        }
                    }, .cloth, wrap: true, uv: { i, j in V2(Float(j) * 0.03, Float(i) * 0.03) }
                ) { i, j in ([sky * 1.05, sky * 1.10, sky * 1.12, sky * 1.12, soot, sky * 1.08, soot, sky * 0.7, soot, soot][i], 1) }
            }
        }
        for s in [Float(-1), 1] {
            if flying {
                m.tube([V3(s * 0.016, 0.092, -0.02), V3(s * 0.016, 0.082, -0.075)], 0.0035, .vinyl, rose, seg: 5)
            } else {
                m.tube(
                    [V3(s * 0.018, 0.095, 0.008), V3(s * 0.019, 0.048, -0.004), V3(s * 0.020, 0.006, 0.006)], 0.0034, .vinyl, rose, seg: 6)
                for a in [Float(-0.5), 0, 0.5, 3.14] {
                    m.tube(
                        [
                            V3(s * 0.020, 0.005, 0.006),
                            V3(s * 0.020 + sin(a) * 0.026, 0.0025, 0.006 + cos(a) * (abs(a) > 2 ? 0.014 : 0.028))
                        ], 0.0026, .vinyl, rose, seg: 5)
                }
            }
        }
        return m.geo()!
    }
    /// neck and head, turning about the foot of the neck
    static func pigeonHead() -> Geo {
        let m = Mesh(),
            q: [(V3, Float, V3)] = [
                (V3(0, -0.012, -0.012), 0.026, V3(0.085, 0.060, 0.105)), (V3(0, 0.012, 0.002), 0.0265, V3(0.085, 0.050, 0.100)),
                (V3(0, 0.032, 0.009), 0.0215, V3(0.030, 0.085, 0.060)), (V3(0, 0.050, 0.013), 0.0180, V3(0.040, 0.095, 0.075)),
                (V3(0, 0.066, 0.018), 0.0185, sky * 0.62), (V3(0, 0.080, 0.022), 0.0175, sky * 0.66),
                (V3(0, 0.091, 0.024), 0.0115, sky * 0.7), (V3(0, 0.095, 0.024), 0.001, sky * 0.7)
            ]
        m.weave(
            q.map { s in
                (0..<12).map { j in
                    let a = Float(j) / 12 * 2 * .pi
                    return s.0 + V3(cos(a) * s.1, 0, -sin(a) * s.1 * 1.12)
                }
            }, .cloth, wrap: true, uv: { i, j in V2(Float(j) * 0.02, Float(i) * 0.02) }
        ) { i, _ in (q[i].2, 1) }
        m.bar([V3(0, 0.072, 0.036), V3(0, 0.069, 0.048), V3(0, 0.063, 0.058)], .vinyl, V3(0.030, 0.026, 0.026), e: 2, seg: 6) { t in
            V2(0.0046, 0.0040) * (1 - 0.6 * t)
        }
        m.pill(V3(0, 0.0755, 0.042), V3(0.0042, 0.0028, 0.0050), .vinyl, V3(0.62, 0.60, 0.57), n: 2, seg: 6)
        for s in [Float(-1), 1] {
            m.pill(V3(s * 0.0162, 0.076, 0.026), V3(0.0026, 0.0040, 0.0040), .vinyl, V3(0.60, 0.17, 0.02), n: 2, seg: 8)
            m.pill(V3(s * 0.0180, 0.076, 0.0262), V3(0.0016, 0.0021, 0.0021), .vinyl, V3(0.008, 0.008, 0.008), n: 2, seg: 6)
        }
        return m.geo()!
    }
    /// an open wing from the shoulder outwards along x
    static func pigeonWing(_ s: Float) -> Geo {
        let m = Mesh(), n = 7
        func P(_ t: Float, _ u: Float) -> V3 {
            let lead = 0.050 + 0.050 * sin(t * .pi * 0.9) - 0.060 * t * t, chord = 0.150 * (1 - 0.72 * t * t)
            return V3(s * 0.33 * t, 0.012 * sin(u * .pi) * (1 - t) + 0.02 * t, lead - chord * u)
        }
        for side in [Float(1), -1] {
            var id: [[UInt32]] = []
            for i in 0...n {
                id.append(
                    (0...4).map { j in
                        let t = Float(i) / Float(n), u = Float(j) / 4
                        return m.add(
                            P(t, u) - V3(0, side < 0 ? 0.002 : 0, 0), V3(0, side, 0), V2(t * 0.3, u * 0.1),
                            (j == 4 || i >= n - 1 ? soot * 1.6 : j == 3 && i > 1 ? soot : sky * (side > 0 ? 1.1 : 1.5)))
                    })
            }
            for i in 0..<n {
                for j in 0..<4 {
                    let q = [id[i][j], id[i + 1][j], id[i + 1][j + 1], id[i][j + 1]]
                    if s * side > 0 {
                        m.tri(q[0], q[1], q[2], .cloth)
                        m.tri(q[0], q[2], q[3], .cloth)
                    } else {
                        m.tri(q[0], q[2], q[1], .cloth)
                        m.tri(q[0], q[3], q[2], .cloth)
                    }
                }
            }
        }
        return m.geo()!
    }
}

final class Flock {
    private final class Bird {
        let body = Node(), head = Node(), wings = [Node(), Node()]
        var p: V2, y: Float = 0, h: Float, home: V2, to: V2, t: Float, peck: Float = 0, step: Float = 0, v = V3(0, 0, 0), up = false,
            gone: Float = 0, inWorld = false, g: RNG
        var street: V2?
        init(_ p: V2, _ i: Int) {
            g = RNG(UInt64(i) * 131 + 7)
            home = p
            self.p = p + V2(g.r(-1.2, 1.2), g.r(-0.7, 0.7))
            to = self.p
            h = g.r(0, 6.283)
            t = g.r(0, 3)
        }
    }
    private var birds: [Bird] = [], geo: (stand: Geo, fly: Geo, head: Geo, wing: [Geo])!
    /// where they like to be: crumbs near the benches, the cafés and the kiosk
    private static let spots: [(Float, Float, Int)] = [
        (90.2, -10.9, 6), (62.8, -12.9, 4), (113.5, -10.4, 4), (39.6, 11.0, 5), (97.8, 10.9, 5), (56.8, 10.1, 3), (22.6, -11.0, 4)
    ]
    // Check the whole pecking area once, including the edges of narrow road triangles.
    static func places(_ anchors: [V2], _ origin: V2, _ ground: TileGround, _ street: TownStreet?) -> [V2] {
        var homes: [V2] = []
        let top = ground.lay.top, radius: Float = 1.9
        func free(_ p: V2) -> Bool {
            let q = p - origin
            guard min(q.x, q.y) > radius, max(q.x, q.y) < 256 - radius,
                let t = top.find(q), top.kind[t] == .square || top.kind[t] == .walk,
                !homes.contains(where: { dist($0, p) < 31 }), street?.table(p, margin: radius) != true,
                !anchors.contains(where: { dist($0, p) < 2.9 })
            else { return false }
            var point = q, normal = V2.zero
            if ground.push(&point, radius, &normal) { return false }
            var clear = true
            top.touch(q - radius, q + radius) { j in
                if !clear || top.kind[j] == .square || top.kind[j] == .walk { return }
                for k in 0..<3 {
                    let a = top.p(j, k), b = top.p(j, (k + 1) % 3)
                    if dist(closestOnSeg(a, b, q).0, q) <= radius { clear = false }
                }
            }
            return clear
        }
        for a in anchors where !homes.contains(where: { dist($0, a) < 23 }) {
            let angle = Float(SoundScene.hash(a, 0) % 997) * 0.0063
            for i in 0..<16 {
                let p = a + headingVec(angle + Float(i) * 2.4) * (i < 8 ? 4 : 8)
                if free(p) {
                    homes.append(p)
                    break
                }
            }
        }
        return homes
    }

    func prepare() {
        if geo != nil { return }
        geo = (
            Craft.pigeon(flying: false), Craft.pigeon(flying: true), Craft.pigeonHead(), [Craft.pigeonWing(1), Craft.pigeonWing(-1)]
        )
    }
    private func add(_ p: V2, _ i: Int) {
        let b = Bird(p, i)
        b.body.geometry = geo.stand
        b.head.geometry = geo.head
        b.head.simdPosition = V3(0, 0.160, 0.084)
        b.body.addChildNode(b.head)
        for k in 0..<2 {
            b.wings[k].geometry = geo.wing[k]
            b.wings[k].isHidden = true
            b.wings[k].simdPosition = V3(k == 0 ? 0.03 : -0.03, 0.150, 0.0)
            b.body.addChildNode(b.wings[k])
        }
        let k = b.g.f()
        let tone = k < 0.12 ? V3(1.5, 1.05, 0.78) : V3(1, 1, 1) * (k < 0.3 ? 0.62 : b.g.r(0.85, 1.15))
        for n in [b.body, b.head, b.wings[0], b.wings[1]] { n.tint = tone }
        birds.append(b)
    }
    var visible: [V2] { birds.compactMap { $0.inWorld ? $0.p : nil } }
    private var last = V2(repeating: 1e6), revision = -1
    private var walkers: [V2] = [], moving: [V2] = []
    private func gather(_ town: Town, _ c: V2) {
        guard dist(c, last) > 6 || revision != town.revision else { return }
        last = c
        revision = town.revision
        let nearby = TownSenses.near(town, .flock, c, 74)
        birds.removeAll { b in
            if nearby.contains(b.home) { return false }
            if b.inWorld { b.body.removeFromParentNode() }
            return true
        }
        // Keep groups intact while their neighbours come into view.
        for p in nearby.sorted(by: { dist($0, c) < dist($1, c) }) {
            if birds.count >= 31 { break }
            if birds.contains(where: { dist($0.home, p) < 18 }) { continue }
            let seed = Int(SoundScene.hash(p, 0))
            let count = min(4 + seed % 3, 31 - birds.count)
            if count < 3 { break }
            for i in 0..<count { add(p, seed + i) }
        }
    }
    func update(_ G: Game, _ dt: Float) {
        let c = V2(G.camPos.x, G.camPos.z), town = City.town
        let roost = G.rain > (town == nil ? 0.5 : 0) || G.sky.hour > 21.3 || G.sky.hour < 6
        if roost || (town == nil && dist(c, Street.at(75, 0)) > 150) {
            for b in birds where b.inWorld {
                b.body.removeFromParentNode()
                b.inWorld = false
            }
            return
        }
        if let town {
            gather(town, c)
            if birds.isEmpty { return }
            // Read each passer-by and vehicle once for the whole flock.
            walkers.removeAll(keepingCapacity: true)
            moving.removeAll(keepingCapacity: true)
            for p in G.peds where dist(p.pos, c) < 63 { walkers.append(p.pos) }
            for v in G.vehicles where len(v.vel) > 1 && dist(v.pos, c) < 66 { moving.append(v.pos) }
        } else if geo == nil {
            prepare()
            var i = 0
            for s in Flock.spots {
                for _ in 0..<s.2 {
                    i += 1
                    add(Street.at(s.0, s.1), i)
                }
            }
        }
        for b in birds {
            let far = dist(b.p, c)
            if b.gone > 0 {
                b.gone -= dt
                if b.gone <= 0 {
                    if far < 28 && G.inView(b.home) {
                        b.gone = 4
                    } else {
                        b.up = false
                        b.p = b.home + V2(b.g.r(-1.2, 1.2), b.g.r(-0.7, 0.7))
                        b.to = b.p
                        b.t = b.g.r(0, 2)
                        b.body.geometry = geo.stand
                        for w in b.wings { w.isHidden = true }
                    }
                }
                continue
            }
            if far > 62 {
                if b.inWorld {
                    b.body.removeFromParentNode()
                    b.inWorld = false
                }
                continue
            }
            if !b.inWorld {
                G.scene.rootNode.addChildNode(b.body)
                b.inWorld = true
            }
            if !b.up {
                var away = V2(0, 0)
                func fear(_ q: V2, _ r: Float) {
                    let d = dist(q, b.p)
                    if d < r { away += (b.p - q) / max(d, 0.05) }
                }
                fear(G.player.pos, 1.5 + min(len(G.player.velocity), 5) * 0.5)
                if town != nil {
                    for p in walkers where abs(p.x - b.p.x) < 2 { fear(p, 0.75) }
                    for p in moving where abs(p.x - b.p.x) < 6 { fear(p, 3.2) }
                } else {
                    for q in G.peds where abs(q.pos.x - b.p.x) < 2 { fear(q.pos, 0.75) }
                    for v in G.vehicles where len(v.vel) > 1 && abs(v.pos.x - b.p.x) < 6 { fear(v.pos, 3.2) }
                }
                if away != V2(0, 0) {
                    let q = norm(away + V2(b.g.r(-0.4, 0.4), b.g.r(-0.4, 0.4)))
                    b.up = true
                    b.t = 0
                    G.audio.scene?.wings(b.p)
                    b.v = V3(q.x * 2.2, 2.6, q.y * 2.2)
                    if town != nil {
                        let r = G.city.roads
                        b.street =
                            r.nearestEdge(b.home).map { near in
                                let edge = r.edges[near.0]
                                return norm(r.nodes[edge.b].p - r.nodes[edge.a].p)
                            } ?? q
                    }
                    b.body.geometry = geo.fly
                    for w in b.wings { w.isHidden = false }
                }
            }
            if b.up {
                b.t += dt
                let street = b.street ?? Street.d
                let along = street * (simd_dot(V2(b.v.x, b.v.z), street) > 0 ? 1 : -1) * 7.5
                b.v += (V3(along.x, 2.9, along.y) - b.v) * min(1, dt * 1.1)
                b.p += V2(b.v.x, b.v.z) * dt
                b.y += b.v.y * dt
                b.h = headingOf(norm(V2(b.v.x, b.v.z)))
                let f = sin(b.t * 48 + Float(b.g.s % 7)) * 0.95 + 0.25
                for k in 0..<2 { b.wings[k].simdOrientation = simd_quatf(angle: k == 0 ? f : -f, axis: V3(0, 0, 1)) }
                b.head.simdOrientation = simd_quatf(angle: 0.7, axis: V3(1, 0, 0))
                b.head.simdPosition = V3(0, 0.155, 0.090)
                b.body.simdPosition = V3(b.p.x, b.y, b.p.y)
                b.body.simdOrientation = simd_quatf(angle: b.h, axis: V3(0, 1, 0)) * simd_quatf(angle: -0.35, axis: V3(1, 0, 0))
                if b.t > 9 {
                    b.body.removeFromParentNode()
                    b.inWorld = false
                    b.gone = 22
                }
                continue
            }
            b.t -= dt
            let d = b.to - b.p, L = len(d)
            var bob: Float = 0
            if L > 0.05 {
                let w = headingOf(d / L)
                var e = w - b.h
                while e > .pi { e -= 2 * .pi }
                while e < -.pi { e += 2 * .pi }
                b.h += clampf(e, -5 * dt, 5 * dt)
                if abs(e) < 0.6 {
                    let next = b.p + headingVec(b.h) * min(L, 0.26 * dt)
                    if town == nil || dist(next, b.home) < 1.75 { b.p = next } else { b.to = b.home }
                    b.step += dt * 15
                    let x = b.step / 6.283
                    bob = (x - floor(x) < 0.7 ? 0.7 - (x - floor(x)) * 2 : (x - floor(x) - 0.85) * 4.6) * 0.016
                }
                b.peck = max(0, b.peck - dt * 6)
            } else if b.t > 0 {
                b.peck = min(1, b.peck + dt * 5)
            } else {
                let far = b.g.chance(0.5)
                b.to = far ? b.home + V2(b.g.r(-1.5, 1.5), b.g.r(-0.8, 0.8)) : b.p + V2(b.g.r(-0.3, 0.3), b.g.r(-0.3, 0.3))
                if town != nil && dist(b.to, b.home) >= 1.75 { b.to = b.home }
                b.t = b.g.r(0.8, 4)
            }
            let nod = b.peck * (0.55 + 0.45 * sin(b.t * 13 + b.h)) * (sin(b.t * 1.9 + b.h * 3) > -0.2 ? 1 : 0.12)
            b.y = town?.lay(b.p).flatMap { $0.0.stand($0.1)?.0 } ?? (City.ground(b.p) + G.curbHeight(b.p))
            b.body.simdPosition = V3(b.p.x, b.y, b.p.y)
            b.body.simdOrientation = simd_quatf(angle: b.h, axis: V3(0, 1, 0)) * simd_quatf(angle: 0.26 * nod, axis: V3(1, 0, 0))
            b.head.simdPosition = V3(0, 0.160 - 0.030 * nod, 0.084 + bob + 0.010 * nod)
            b.head.simdOrientation =
                simd_quatf(angle: sin(b.t * 0.9 + b.h) * 0.5 * (1 - b.peck), axis: V3(0, 1, 0))
                * simd_quatf(angle: 2.05 * nod, axis: V3(1, 0, 0))
        }
    }
}

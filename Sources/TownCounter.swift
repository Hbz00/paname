import Foundation
import simd

extension TownJobs {
    // Stationer, pastry cook, bistro cook, wine merchant, second cook and baker.
    static func uniforms(_ looks: [Look]) -> [Look] {
        let flour = V3(0.67, 0.64, 0.58), blue = V3(0.038, 0.061, 0.095), green = V3(0.04, 0.10, 0.071)
        let aprons = [flour, flour, blue, V3(0.045, 0.022, 0.028), green, V3(0.21, 0.135, 0.087)]
        return [40, 2, 7, 5, 24, 11].enumerated().map { i, id in
            var look = looks[id % looks.count]
            guard i > 0, var w = look.persona else { return look }
            w.name += "-counter-\(i)"
            w.outfit.removeAll { $0.kind != .glasses && $0.kind != .trainers }
            w.pattern = 0
            let shirt = i == 3 ? V3(0.34, 0.38, 0.42) : (i == 4 ? V3(0.56, 0.43, 0.32) : flour)
            w.dye[0] = shirt
            w.dye[1] = shirt
            w.dye[5] = shirt
            w.outfit.append(Wear(kind: .apron, col: aprons[i], weave: i == 1 ? 10 : 1, len: 0.41, soil: [0, 1, 2, 0, 2, 1][i]))
            look.who = w
            return look
        }
    }

    func prepare() {
        for (d, _) in district.counters {
            posts.append(g.city.spots.count)
            g.city.spots.append(Spot(p: d.stand, h: headingOf(d.out), scene: "", prop: -1))
        }
        let ivory = V3(0.93, 0.87, 0.71)
        for d in district.counters.map({ $0.0 }) + [district.garage].compactMap({ $0 }) {
            let gate = d.number > 0
            let colour = gate ? V3(0.17, 0.031, 0.022) : V3(0.013, 0.102, 0.095)
            let m = Mesh(), steel = V3(0.078, 0.085, 0.092)
            // The rail is bolted to both door jambs, clear of the transom glass.
            let end = d.jamb
            m.bx(-end, end, -0.023, 0.023, -0.072, -0.034, .iron, steel)
            for s: Float in [-1, 1] {
                let x = end * s
                m.bx(x - 0.018, x + 0.018, -0.052, 0.052, -0.37, -0.04, .iron, steel)
                m.box(V3(x, 0, -0.034), V3(0.024, 0.024, 0.012), .chrome, ivory)
            }
            m.bx(-0.33, 0.33, -0.114, 0.114, -0.04, 0.012, .iron, ivory)
            m.face(-0.318, 0.318, -0.103, 0.103, 0.014, .iron, colour)
            for x in [Float(-0.30), 0.30] {
                m.box(V3(x, 0, 0.016), V3(0.017, 0.017, 0.007), .chrome, ivory)
            }
            m.text(gate ? "GARAGE" : "COURSES", "HelveticaNeue-Bold", V3(0, 0, 0.016), cap: 0.087, maxW: 0.54, .iron, ivory, l: 2)
            let n = Node(geometry: m.geo())
            n.simdPosition = v3(d.p + d.out * 0.15, d.y + 2.4)
            n.simdOrientation = simd_quatf(angle: headingOf(d.out), axis: V3(0, 1, 0))
            n.castsShadow = false
            n.isHidden = true
            signs.append(n)
            g.scene.rootNode.addChildNode(n)
        }
        for (d, _) in district.counters { hangFlag(d) }
        for kind in Parcel.allCases { wrapping[kind] = kind.model() }
    }

    /// A second sign stands out from the wall over the awning, which hides the one on the door from everywhere but the threshold.
    private func hangFlag(_ d: TownDoor) {
        let m = Mesh(), steel = V3(0.078, 0.085, 0.092), ivory = V3(0.93, 0.87, 0.71), petrol = V3(0.013, 0.102, 0.095)
        // Seen from its front: x runs along the arm, half of the plate's thickness lies behind.
        m.bx(-0.36, 0.36, -0.125, 0.125, -0.012, 0.012, .iron, ivory)
        m.face(-0.345, 0.345, -0.11, 0.11, 0.014, .iron, petrol)
        m.text("COURSES", "HelveticaNeue-Bold", V3(0, 0, 0.016), cap: 0.10, maxW: 0.60, .iron, ivory, l: 2)
        let plate = m.geo()
        for side: Float in [-1, 1] {
            let n = Node(geometry: plate)
            n.simdPosition = v3(d.p + d.out * 0.62 + perp(d.out) * side * 0.012, d.y + Self.flagHeight)
            n.simdOrientation = simd_quatf(angle: headingOf(perp(d.out) * side), axis: V3(0, 1, 0))
            n.castsShadow = side > 0
            n.isHidden = true
            signs.append(n)
            g.scene.rootNode.addChildNode(n)
        }
        let arm = Mesh()
        arm.bx(-0.014, 0.014, 0.135, 0.163, 0, 1.0, .iron, steel)
        arm.bx(-0.05, 0.05, 0.05, 0.25, 0, 0.014, .iron, steel)
        for z: Float in [0.34, 0.90] { arm.bx(-0.006, 0.006, 0.11, 0.14, z - 0.006, z + 0.006, .iron, steel) }
        let n = Node(geometry: arm.geo())
        n.simdPosition = v3(d.p, d.y + Self.flagHeight)
        n.simdOrientation = simd_quatf(angle: headingOf(d.out), axis: V3(0, 1, 0))
        n.isHidden = true
        signs.append(n)
        g.scene.rootNode.addChildNode(n)
    }
    private static let flagHeight: Float = 3.12

    func attend() {
        let p = g.player.pos
        for n in signs { n.isHidden = dist(p, V2(n.simdPosition.x, n.simdPosition.z)) > 65 }
        var wanted: [Int: TownDoor] = [:]
        for (i, c) in district.counters.enumerated() where open(c.1) && dist(p, c.0.p) < 45 { wanted[i] = c.0 }
        if let door = current?.door, dist(p, door.p) < 45 { wanted[-1] = door }
        for (i, q) in staff where q.removed || q.state != .stand || wanted[i].map({ dist($0.stand, q.pos) > 2 }) ?? true {
            staff[i] = nil
            nearby.remove(i)
            greetings[i] = nil
            q.mission = false
            guard !q.removed else { continue }
            q.fig.reach(1, nil)
            if q.state == .stand {
                if dist(q.pos, p) > 40 || q.fig.node.isHidden {
                    g.removePed(q)
                } else {
                    g.leaveSpot(q)
                    q.state = .walk
                }
            }
        }
        for (i, d) in wanted where staff[i] == nil {
            let who = i < 0 ? d.number % g.looks.count : 300 + i
            let q = g.spawnPed(.civ, d.stand, headingOf(d.out), who: who)
            q.settle(i < 0 ? -1 : posts[i], Spot(p: d.stand, h: headingOf(d.out), scene: "", prop: -1), phone: nil)
            q.mission = true
            q.y = town.stand(d.stand, d.y)
            staff[i] = q
        }
    }

    func tend(_ dt: Float) {
        for (i, q) in staff where i >= 0 && !q.removed && q.state == .stand {
            let d = district.counters[i].0, distance = dist(g.player.pos, d.stand)
            if distance < 3 && nearby.insert(i).inserted { greetings[i] = g.time }
            if distance > 4 { nearby.remove(i) }
            let t = g.time + Float(i) * 11
            let phase = t.truncatingRemainder(dividingBy: 67)
            // Town shop interiors are painted. Hide the keeper once past the sill.
            let inside = distance > 6 && phase > 57 && phase < 65
            let facing = headingOf(d.out) + (inside ? .pi : 0.09 * sin(t * 0.84))
            q.heading += clampf(wrapPi(facing - q.heading), -dt * 5, dt * 5)
            let goal: Float = inside ? -0.12 : 0.78
            let at = simd_dot(q.pos - d.p, d.out)
            let step = abs(wrapPi(facing - q.heading)) < 0.55 ? clampf(goal - at, -dt * 0.8, dt * 0.8) : 0
            let depth = at + step
            q.pos = d.p + d.out * depth
            q.fig.node.isHidden = depth < 0.05
            q.speed = abs(step) / max(dt, 0.001)
            let age = g.time - (greetings[i] ?? -10)
            if age < 1.6 && distance < 4 {
                q.fig.reach(1, V3(-0.31, 1.39 + 0.045 * sin(age * 9), 0.31))
            } else {
                q.fig.reach(1, nil)
            }
        }
    }
}

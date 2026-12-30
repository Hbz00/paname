import Foundation
import simd

/// It begins to rain, and it stops: umbrellas go up and come down again, those without one hurry or step under an awning.
extension Life {
    /// an umbrella in the hand: rolled up and hanging, or open; `k` from 0 to 1
    final class Brolly {
        let hang = Node(), cloth: Node, stick = Thing.node(.stick)
        var k: Float = 0, up = false, dip: Float = 0, idle: Float = 0
        init(_ n: Node) {
            cloth = n
            hang.addChildNode(n)
            hang.addChildNode(stick)
            pose()
        }
        func pose() {
            let lift = smooth(0, 0.42, k), o = smooth(0.36, 1, k)
            cloth.simdOrientation = simd_quatf(angle: .pi * (1 - lift), axis: V3(1, 0, 0))
            cloth.simdScale = V3(mix(0.11, 1, o), mix(0.72, 1, o), mix(0.11, 1, o))
            stick.simdOrientation = cloth.simdOrientation
            stick.simdScale = V3(1, mix(0.72, 1, o), 1)
            stick.isHidden = o > 0.95
        }
    }
    /// gives somebody an umbrella, open at once if they come from where it has been raining all along
    func shield(_ p: Ped, open: Bool) {
        guard let m = p.mind else { return }
        if m.brolly == nil || m.brolly!.hang.parent == nil {
            let b = Brolly(Thing.node(rng.pick([.brolly, .brolly, .brolly, .brollyRed, .brollyGreen, .brollyClear])))
            m.brolly = b
            p.fig.carry(b.hang, 1, .umbrella)
        }
        let b = m.brolly!
        b.up = true
        b.idle = 0
        if open {
            b.k = 1
            b.pose()
        }
        hold(p, b)
    }
    func hold(_ p: Ped, _ b: Brolly) {
        p.fig.reach(1, b.up || b.k > 0.3 ? V3(-0.155, 1.17 - 0.21 * b.dip, 0.235 + 0.03 * b.dip) / p.fig.tall : nil)
    }

    /// ten times a second
    func weather(_ dt: Float) {
        let r = g.rain
        if g.fresh {
            raining = r > 0.15
            return
        }
        if !raining && r > 0.12 || raining && r < 0.07 {
            raining.toggle()
            for p in g.peds { if let m = p.mind { m.wetAt = raining ? rng.r(1.2, 12) : rng.r(3, 26) } }
        }
        for p in g.peds {
            guard let m = p.mind, p.role == .civ, !p.removed, p.state == .walk else { continue }
            if m.wetAt >= 0, !m.own {
                m.wetAt -= dt
                if m.wetAt < 0 { raining ? caught(p, m) : dry(p, m) }
            }
            guard let b = m.brolly else { continue }
            if b.hang.parent == nil {
                m.brolly = nil
                continue
            }
            let to: Float = b.up ? 1 : 0
            if b.k != to {
                let was = b.k
                b.k = clampf(b.k + (b.up ? dt * 1.25 : -dt * 1.05), 0, 1)
                b.pose()
                if (was > 0.3) != (b.k > 0.3) { hold(p, b) }
            }
            if b.k == 0 && !b.up {
                b.idle += dt
                if b.idle > 14 + Float(p.serial % 5) * 9 && !g.seen(p.pos, 1.2) {
                    p.fig.carry(nil, 1)
                    m.brolly = nil
                }
                continue
            }
            // too low a roof: a parasol in the way
            if simd_distance_squared(p.pos, g.player.pos) < 2500 {
                var near: Float = parasol(p.pos, 2.15) ? 1 : 0
                if m.town != nil && b.up {
                    self.near(p.pos, 1.3) { o in
                        if o.serial < p.serial && o.mind?.brolly?.up == true { near = 1 }
                    }
                    if let town = City.town, dist(town.shy(p.pos, 0.78), p.pos) > 0.03 { near = 1 }
                }
                if b.dip != near {
                    b.dip = clampf(b.dip + (near > b.dip ? dt : -dt) * 2.5, 0, 1)
                    hold(p, b)
                }
            }
        }
    }
    /// nobody should meet themselves: of two alike less than 70 m apart, the one out of sight turns into somebody who is nowhere near
    func unlike() {
        var at: [[V2]] = Array(repeating: [], count: g.looks.count)
        for p in g.peds where !p.removed && p.lookId >= 0 && p.lookId < at.count { at[p.lookId].append(p.pos) }
        var worst: Ped? = nil, wd: Float = 70
        for p in g.peds where !p.removed && p.role == .civ && !p.mission && p.lookId >= 0 && p.lookId < at.count && at[p.lookId].count > 1 {
            guard let m = p.mind, m.hidden > 0.3, m.scene == nil, !m.own, m.lapse == nil, m.mode == .way || m.mode == .legs,
                p.state == .walk
            else { continue }
            var d: Float = 1e9
            for q in at[p.lookId] {
                let e = simd_distance(q, p.pos)
                if e > 0.01 { d = min(d, e) }
            }
            if d < wd {
                wd = d
                worst = p
            }
        }
        guard let p = worst else { return }
        var best: Float = 0
        for (i, a) in at.enumerated() where i != p.lookId { best = max(best, a.reduce(Float(400)) { min($0, dist($1, p.pos)) }) }
        if best > wd + 15 { become(p) }
    }
    private func parasol(_ q: V2, _ r: Float) -> Bool {
        if roofs == nil { roofs = City.town?.street?.roofs }
        if roofs == nil {
            var d: [Int: [V2]] = [:]
            for x in g.city.props where x.kind == 3 { d[City.key(x.p, 6), default: []].append(x.p) }
            roofs = d
        }
        for x in [Float(-6), 0, 6] {
            for y in [Float(-6), 0, 6] {
                for k in roofs![City.key(q + V2(x, y), 6)] ?? [] where simd_distance_squared(k, q) < r * r { return true }
            }
        }
        return false
    }
    private func caught(_ p: Ped, _ m: Mind) {
        if m.scene != nil || m.errand == .smoke || m.errand == .watch {
            m.rest = min(m.rest, 0.9)
            m.wetAt = 1.4
            return
        }
        if m.town != nil && m.errand == .seat {
            m.rest = min(m.rest, 0.85)
            m.wetAt = 1.8
            return
        }
        if m.errand == .shelter || m.errand == .seat { return }
        let roll = Float((p.serial &* 7919) % 100) / 100
        if roll < 0.64 || m.brolly != nil {
            shield(p, open: false)
            if m.pace < 1.7 { m.pace *= 1.08 }
            return
        }
        if roll < 0.84, m.mode == .way, m.friend == nil, !m.led, m.link == nil, m.lapse == nil, seekCover(m) { return }
        m.pace = min(m.pace * 1.32, 1.95)
        m.hurry = true
    }
    private func dry(_ p: Ped, _ m: Mind) {
        if let b = m.brolly { b.up = false }
        if let route = m.town {
            route.cover = false
            if route.destination?.kind == .shelter && m.mode == .way { m.trip = nil }
        }
        if m.hurry {
            m.hurry = false
            m.pace /= 1.32
        }
        if m.errand == .shelter { m.rest = min(m.rest, rng.r(1, 9)) }
    }
    /// under the next awning
    func seekCover(_ m: Mind) -> Bool {
        if let route = m.town {
            if route.crossing { return false }
            route.cover = true
            m.trip = nil
            return true
        }
        let c = m.way.covers.filter { k in
            let d = m.way.gap(m.a, k.0) * m.dir
            return d > 3 && d < 60 && !g.peds.contains { $0.mind?.errand == .shelter && dist($0.mind!.goal, k.1) < 0.7 }
        }
        if c.isEmpty { return false }
        let k = c[rng.i(min(c.count, 8))]
        m.errand = .shelter
        m.door = -1
        m.goalA = k.0
        m.goal = k.1
        m.face = headingOf(k.2) + rng.r(-0.4, 0.4)
        m.rest = rng.r(35, 120)
        m.part = rng.i(3)
        m.done = nil
        m.route = []
        return true
    }
}

import Foundation
import simd

/// What frightens people besides a shot, and how those behave who cannot simply run: in a shop, on a chair, under the wheels.
extension Life {
    /// furniture flies: whoever sits, talks or walks close by jumps up and runs; not for a chair that somebody on foot has bumped into. Ten times a second
    func uproar() {
        if g.broken.count == flown.count { return }
        if g.broken.count < flown.count { flown = [] }
        for o in g.props.values where o.loose && flown.insert(o.prop.id).inserted {
            let hard = len(o.v) > 8
            if hard || g.vehicles.contains(where: { $0.awake && dist($0.pos, o.p) < $0.hl + 2 }) { alarm(o.p, hard ? 8 : 4.5) }
        }
        flown.formUnion(g.broken)
    }

    /// the modelled shop this place lies in
    func roomAt(_ q: V2) -> Int? {
        g.city.rooms.firstIndex { r in
            let d = q - r.p, z = simd_dot(d, r.out)
            return z < -0.12 && z > -r.d && abs(simd_dot(d, r.t)) < r.half
        }
    }
    /// a visitor or a waiter in a shop does not run through the glass: hands up first, and when it is quiet again out by the door. Nil for everybody else
    func penned(_ p: Ped) -> Pose? {
        guard let k = roomAt(p.pos) else { return nil }
        let r = g.city.rooms[k]
        guard p.fear == 0,
            let i = g.city.doors.indices.first(where: {
                let D = g.city.doors[$0], d = D.p - r.p
                return D.real && abs(simd_dot(d, r.out)) < 0.4 && abs(simd_dot(d, r.t)) < r.half + 0.3
            }), let m = adopt(p, any: true)
        else {
            p.fear = 0
            p.state = .hands
            p.timer = 5
            p.speed = 0
            return .hands
        }
        let D = g.city.doors[i], w = m.way!, u = w.room(m.a, -1.5, m.dir < 0)
        p.state = .walk
        p.timer = 0
        p.calm = g.time + 14
        m.trip = nil
        m.errand = .none
        m.route = []
        m.halts = false
        m.thru = true
        m.door = i
        m.then = .join
        m.mode = .legs
        m.legs = [D.p - D.out * 0.45, D.p + D.out * 1.50, w.at(m.a, u.map { clampf(-1.2, $0.0, $0.1) } ?? 0)]
        m.turnTo = headingOf(m.legs[0] - p.pos)
        return .idle(g.time)
    }

    /// somebody with a rucksack does not begin the day on a chair: it would stick in the back of the chair, and the straps would stand in the air
    static func packed(_ look: Int) -> Bool {
        look >= 0 && look < Crowd.everyone.count && Crowd.everyone[look].outfit.contains { $0.kind == .pack }
    }
    /// is there a chair just here, or the inside of a café, where guests come from?
    func chair(_ p: V2) -> Bool {
        (g.city.spotGrid[City.key(p, 40)] ?? []).contains { g.city.spots[$0].scene == "sit" && dist(g.city.spots[$0].p, p) < 0.1 }
            || g.city.cafes.contains {
                if $0.door < 0 { return false }
                let D = g.city.doors[$0.door], d = p - D.p
                return simd_dot(d, D.out) < -0.4 && simd_length_squared(d) < 7
            }
    }
}

extension Game {
    /// how much higher the eye has to be, while the player drives, to look over a vehicle it would otherwise sit in: the police right behind
    func over(_ e: V3, _ own: Vehicle) -> Float {
        var up: Float = 0
        let q = V2(e.x, e.z)
        for v in vehicles where v !== own && v.kind != .scooter && dist(v.pos, q) < v.hl + 3 {
            let d = q - v.pos, gap = max(abs(simd_dot(d, v.fwd)) - v.hl, abs(simd_dot(d, perp(v.fwd))) - v.hw)
            up = max(up, (v.y + v.spec.H + (v.kind == .police ? 0.62 : 0.42) - e.y) * smooth(1.6, 0.35, gap))
        }
        return up
    }
    /// what the eye would be in, or nearly, is not drawn for as long: an umbrella closer than 60 cm, and whoever it looks out of
    func unveil(_ e: V3) {
        for n in veiled {
            n.isHidden = false
            n.shadowOnly = false
        }
        veiled.removeAll(keepingCapacity: true)
        let q = V2(e.x, e.z)
        for p in peds where !p.removed && simd_distance_squared(p.pos, q) < 1.7 && !p.fig.node.isHidden {
            let d = dist(p.pos, q), h = e.y - p.y
            var hide: [Node] = []
            if let b = p.mind?.brolly, b.k > 0.5, d < 1.15, h > 1.2 && h < 2.9 { hide.append(b.hang) }
            if d < 0.5, h > -0.2 && h < 2.0, let n = p.fig.scan?.node { hide.append(n) }
            for n in hide where !n.isHidden {
                // A customer between the lens and the wall still blocks the light.
                n.shadowOnly = n.rig != nil && city.interiors.contains { $0.containsLens(e) && $0.containsLens(v3(p.pos, p.y + 1)) }
                n.isHidden = true
                veiled.append(n)
            }
        }
    }
}

import Foundation
import simd

/// A lane runs from the far side of one junction to the stop line of the next.
/// Both turns use the same endpoints, including any adjustment for clearance.
final class TownRoutes {
    enum Size: CaseIterable {
        case rider, car, van, bus
        init(_ kind: Kind?) {
            switch kind {
            case .scooter: self = .rider
            case .bus: self = .bus
            case .van: self = .van
            default: self = .car
            }
        }
        var radius: Float {
            switch self {
            case .rider: return 0.45
            case .car: return 0.95
            case .bus, .van: return 1.25
            }
        }
        // At half-metre spacing the closest point of a chord may be 25 cm from either sample.
        var clearance: Float { (radius * radius + 0.25 * 0.25).squareRoot() + 0.001 }
        var large: Kind? { self == .van ? .van : (self == .bus ? .bus : nil) }
    }
    struct Lane: Hashable {
        let edge: Int, from: Int, number: Int, size: Size
        func direction(_ r: Roads) -> V2 { norm(r.nodes[r.other(edge, from)].p - r.nodes[from].p) }
    }
    struct Turn: Hashable {
        let incoming: Lane, outgoing: Lane
    }
    private(set) var streets: [Lane: [V2]] = [:], turns: [Turn: [V2]] = [:]
    private(set) var refused = Set<Turn>()

    init(_ city: City, _ town: Town, _ clearance: TownClearance) {
        let fitter = Fitter(town: town, clearance: clearance)
        let r = city.roads
        var queue: [Lane] = []
        func add(_ l: Lane) {
            if streets[l] != nil { return }
            let e = l.edge, n = r.other(e, l.from), d = l.direction(r)
            let shift = perp(d) * (l.size == .rider ? 0.43 : 0)
            let a = Driver.lanePoint(r, e, from: l.from, Driver.sb(city, e, l.from) + 1.5, l.number) + shift
            let b = Driver.lanePoint(r, e, from: l.from, r.edgeLen(e) - Driver.sb(city, e, n) - 1.5, l.number) + shift
            streets[l] = fitter.street(a, b, d, l.size)
            queue.append(l)
        }
        for (i, e) in r.edges.enumerated() where !e.dead {
            for from in [e.a, e.b] where from == e.a || !e.oneway {
                for size in Size.allCases {
                    if let k = size.large, let cost = r.exits[k], cost[2 * i + (from == e.a ? 0 : 1)] != 0 { continue }
                    for lane in Driver.offs(e).indices { add(Lane(edge: i, from: from, number: lane, size: size)) }
                }
            }
        }
        // Include the return at a blind end even when the incoming street was one way.
        var keys: [Turn] = []
        var i = 0
        while i < queue.count {
            let l = queue[i], n = r.other(l.edge, l.from)
            i += 1
            var exits = r.nodes[n].edges.filter { $0 != l.edge && (!r.edges[$0].oneway || r.edges[$0].a == n) }
            if let k = l.size.large, let cost = r.exits[k] {
                func distance(_ e: Int) -> Float { cost[2 * e + (r.edges[e].a == n ? 0 : 1)] }
                let fit = exits.filter { distance($0).isFinite && Driver.corner(r, l.edge, n, $0, k) }
                if let best = fit.map(distance).min() { exits = fit.filter { distance($0) == best } }
            }
            if exits.isEmpty { exits = [l.edge] }
            for e in exits {
                for lane in Driver.offs(r.edges[e]).indices {
                    let next = Lane(edge: e, from: n, number: lane, size: l.size)
                    add(next)
                    keys.append(Turn(incoming: l, outgoing: next))
                }
            }
        }
        var failed: [Turn] = []
        func fit(_ key: Turn) -> Bool {
            let l = key.incoming, next = key.outgoing
            let a = streets[l]!.last!, b = streets[next]!.first!
            let control = Self.control(a, b, l.direction(r), next.direction(r))
            if let path = fitter.turn(a, b, control, l.size) {
                turns[key] = path
                return true
            }
            turns[key] = Self.curve(a, b, control)
            return false
        }
        for key in keys {
            if !fit(key) { failed.append(key) }
        }
        // On opposite sides of a row of posts, move a shared endpoint and check its other turns too.
        for key in failed {
            let l = key.incoming, next = key.outgoing
            let a = streets[l]!.last!, b = streets[next]!.first!
            let width = l.size.clearance
            search: for step in 1...32 {
                for sign: Float in [-1, 1] {
                    for incoming in [true, false] {
                        let lane = incoming ? l : next
                        let end = incoming ? 1 : 0
                        var path = streets[lane]!
                        let shift = perp(lane.direction(r)) * (sign * Float(step) * 0.25)
                        path[end] += shift
                        if !fitter.clear(path, width, onRoad: true) { path[1 - end] += shift }
                        if !fitter.clear(path, width, onRoad: true) { continue }
                        let start = incoming ? path[end] : a, finish = incoming ? b : path[end]
                        if fitter.clear([start, finish], width, onRoad: true) {
                            streets[lane] = path
                            break search
                        }
                    }
                }
            }
        }
        if !failed.isEmpty {
            let changed = Set(failed.flatMap { [$0.incoming, $0.outgoing] })
            failed.removeAll()
            for key in keys where changed.contains(key.incoming) || changed.contains(key.outgoing) {
                if !fit(key) { failed.append(key) }
            }
            refused = Set(failed)
            var open = Set(keys.filter { !refused.contains($0) }.map(\.incoming))
            // Some mixed streets join the road across paving. Keep this option for the last exit.
            for key in failed where !open.contains(key.incoming) {
                let a = streets[key.incoming]!.last!, b = streets[key.outgoing]!.first!
                if let path = fitter.crossing(a, b, key.incoming.size.clearance) {
                    turns[key] = path
                    refused.remove(key)
                    open.insert(key.incoming)
                }
            }
            // Keep one connection even on an impossible survey. The audit must still see it.
            for key in failed {
                if open.insert(key.incoming).inserted { refused.remove(key) }
            }
        }
    }

    /// A newly placed driver must start on the same side of a barrier as the rest of the lane.
    func place(_ p: V2, _ roads: Roads, _ edge: Int, _ from: Int, _ number: Int, _ kind: Kind) -> V2 {
        let lane = Lane(edge: edge, from: from, number: number, size: Size(kind))
        guard let path = streets[lane] else { return p }
        let d = lane.direction(roads), a = path[0], b = path[1]
        let t = clampf(simd_dot(p - a, d) / max(simd_dot(b - a, d), 0.01), 0, 1)
        let side = perp(d), shift = simd_dot(mix2(a, b, t) - p, side)
        return abs(shift) > 0.001 ? p + side * shift : p
    }

    private struct Fitter {
        let town: Town, clearance: TownClearance
        func clear(_ path: [V2], _ r: Float, onRoad: Bool = false) -> Bool {
            TownRoutes.walk(path) { p in
                for body in clearance.near(p) where body.gap(p) < r { return false }
                return !onRoad || town.what(p).map(TownLay.drive.contains) == true
            }
        }

        /// Move a short link as a whole. At a corner the steering looks several metres beyond it.
        func street(_ a: V2, _ b: V2, _ d: V2, _ size: Size) -> [V2] {
            let line = [a, b], r = size.clearance
            if clear(line, r + 0.09) { return line }
            let side = perp(d)
            for margin: Float in [max(1.35, r + 0.2), r + 0.08, r] {
                for step in 1...32 {
                    for sign: Float in [-1, 1] {
                        let shift = side * (sign * Float(step) * 0.125)
                        let path = [a + shift, b + shift]
                        if clear(path, margin, onRoad: true) { return path }
                    }
                }
            }
            return line
        }

        func turn(_ a: V2, _ b: V2, _ control: V2, _ size: Size) -> [V2]? {
            let r = size.clearance, first = TownRoutes.curve(a, b, control)
            if clear(first, r + 0.08) { return first }
            let mid = (a + b) / 2, side = perp(norm(b - a))
            for margin: Float in [r + 0.12, r] {
                for k: Float in [0.65, 1.35, 0.3, 0, 1.7] {
                    let path = TownRoutes.curve(a, b, mix2(mid, control, k))
                    if clear(path, margin, onRoad: true) { return path }
                }
                for step in 1...36 {
                    for sign: Float in [-1, 1] {
                        let path = TownRoutes.curve(a, b, mid + side * (sign * Float(step) * 0.25))
                        if clear(path, margin, onRoad: true) { return path }
                    }
                }
            }
            if clear(first, r) { return first }
            // An island can force the bend to start or finish beyond the middle of the crossing.
            let along = norm(b - a)
            for i in 1...48 {
                for j in [1, -1, 2, -2, 3, -3] {
                    for sign: Float in [-1, 1] {
                        let c = mid + along * (Float(j) * min(4, dist(a, b) * 0.5)) + side * (Float(i) * sign * 0.35)
                        let path = TownRoutes.curve(a, b, c)
                        if clear(path, r + 0.05, onRoad: true) { return path }
                    }
                }
            }
            return nil
        }

        func crossing(_ a: V2, _ b: V2, _ r: Float) -> [V2]? {
            let mid = (a + b) / 2, side = perp(norm(b - a))
            var best: [V2]?, cost = Float.infinity
            for i in -36...36 {
                let path = TownRoutes.curve(a, b, mid + side * (Float(i) * 0.25))
                var length: Float = 0, last = a
                let free = TownRoutes.walk(path) { p in
                    guard let g = town.what(p) else { return false }
                    let road = TownLay.drive.contains(g)
                    if !road && g != .square && g != .walk && g != .isle { return false }
                    length += dist(last, p) * (road ? 1 : 5)
                    last = p
                    return length < cost && !clearance.near(p).contains { $0.gap(p) < r + 0.04 }
                }
                if free {
                    best = path
                    cost = length
                }
            }
            return best
        }

    }

    static func control(_ a: V2, _ b: V2, _ d: V2, _ f: V2) -> V2 {
        let den = cross2(d, f)
        if abs(den) > 0.25 {
            let t = cross2(b - a, f) / den
            if t > 0 && t < 60 { return a + d * t }
        }
        return (a + b) * 0.5
    }

    static func curve(_ a: V2, _ b: V2, _ control: V2) -> [V2] {
        [a]
            + (1...4).map {
                let t = Float($0) / 5
                return mix2(mix2(a, control, t), mix2(control, b, t), t)
            } + [b]
    }
}

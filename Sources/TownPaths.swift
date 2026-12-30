import Foundation
import simd

/// A block wraps at its end. A town walker changes strips at a graph vertex.
protocol Pavement {
    func along(_ a: Float) -> V2
    func across(_ a: Float) -> V2
    func at(_ a: Float, _ u: Float) -> V2
    func wrap(_ a: Float) -> Float
    func tier(_ a: Float, _ u: Float, _ back: Bool) -> UInt8
    func room(_ a: Float, _ u: Float, _ back: Bool, _ least: UInt8) -> (Float, Float)?
}
extension Way: Pavement {}

struct TownPlace {
    var kind: Mind.Errand, name: String, point: V2, face: Float
    var trade = 0, cafe = -1, prop = -1, seat: V2?
    var from = -1, to = -1, foot = V2.zero

    // The survey gives the trade, without individual opening hours.
    static func hours(_ trade: Int) -> (from: Float, to: Float) {
        switch trade {
        case 0, 57: return (0, 24)
        case 9, 12, 20, 40, 45: return (6.5, 21)
        case 50...55: return (7.5, 24.5)
        case 5, 56: return (16, 26)
        default: return (9, 19.5)
        }
    }
    func open(_ h: Float) -> Bool {
        if kind == .bus { return h >= 5.5 || h < 1 }
        let t = Self.hours(trade)
        return h >= t.from && h < t.to || h + 24 < t.to
    }
}

/// Made on the tile worker. Only values, never a reference back to the tile, travel with a walker.
final class TownPaths {
    var widths: [Int: [UInt16]] = [:], places: [Int: [TownPlace]] = [:], doors: [TownPlace] = []
    var bytes = 0, under = Set<Int>()
    static func key(_ p: V2) -> Int { PlanFile.key(Int(floor(p.x / 256)), Int(floor(p.y / 256))) }
    static func letter(_ f: TownFront) -> (V2, V2)? {
        guard f.first, f.inUse, f.entry.house % 21 == 0, f.walk > 2, f.W > 4,
            !f.plan.items.contains(where: { $0.kind != .window && $0.s - $0.w / 2 < 1.2 })
        else { return nil }
        return (f.run.at(0.72, 0.07), -perp(f.run.dir(0)))
    }
    static func shelter() -> Model {
        Kit.craft([20, 65], shadow: 45) { m, l in
            Thing.post.build(m, l)
            let paint = V3(0.035, 0.085, 0.078)
            for x: Float in [-1.1, 1.1] { m.box(V3(x, 1.14, 0), V3(0.07, 2.28, 0.07), .iron, paint) }
            m.box(V3(0, 2.3, 0.49), V3(2.56, 0.09, 1.3), .iron, paint)
            m.box(V3(0, 2.14, 0), V3(2.22, 0.24, 0.08), .plain, V3(0.7, 0.72, 0.65))
            if l == 0 { m.box(V3(-0.8, 1.49, 0), V3(0.5, 0.82, 0.06), .plain, V3(0.6, 0.63, 0.6)) }
        }
    }

    init(
        _ piece: TilePiece, _ tile: PlanTile, _ walk: TownWalk, _ street: TownStreet, _ garden: TownGarden?,
        _ seats: (cafes: [Terrasse], spots: [V2])
    ) {
        let origin = V2(Float(tile.x), Float(tile.z)) * 256, key = PlanFile.key(tile.x, tile.z), ground = piece.ground
        func clear(_ p: V2) -> Bool {
            var a = p - origin, n = V2.zero
            if min(a.x, a.y) < 0 || max(a.x, a.y) >= 256 { return true }
            guard let g = ground.what(a), g != .road && g != .house && g != .hedge && g != .water && g != .open && g != .none,
                !street.blocked(p)
            else { return false }
            return !ground.push(&a, 0.31, &n)
        }
        for i in walk.starts[key] ?? [] {
            for w in walk.at[i] where w.kind == 0 {
                let a = walk.p[i], b = walk.p[w.to], n = max(1, Int(ceil(dist(a, b)))), d = perp(norm(b - a))
                var masks = [UInt16](repeating: 0, count: n + 1)
                let side = min(7, max(3, Int(w.wide * 2)))
                for j in 0...n {
                    let p = mix2(a, b, Float(j) / Float(n))
                    for k in -side...side where clear(p + d * (Float(k) * 0.22)) { masks[j] |= 1 << (7 + k) }
                }
                widths[i * walk.p.count + w.to] = masks
                bytes += 56 + masks.count * 2
            }
        }
        func offer(_ place: TownPlace) {
            guard let edge = walk.nearest(place.point, limit: 6), Self.key(walk.p[edge.a]) == key else { return }
            let n = max(1, Int(ceil(dist(place.point, edge.foot) * 3)))
            for j in 0..<n where !clear(mix2(place.point, edge.foot, Float(j) / Float(n))) { return }
            var q = place
            q.from = edge.a
            q.to = edge.b
            q.foot = edge.foot
            places[q.from, default: []].append(q)
            if q.kind == .door { doors.append(q) }
            bytes += 128
        }
        var awnings: [(V2, V2, Float)] = []
        for f in piece.plans where f.inUse {
            for i in f.plan.items where i.kind == .door || i.kind == .gate || i.kind == .shop && i.trade > 2 && i.trade != 7 {
                let shop = i.kind == .shop, d = -perp(f.run.dir(f.run.piece(i.s))), h = headingOf(-d)
                let p = origin + f.run.at(i.s, 0.56)
                offer(TownPlace(kind: .door, name: shop ? "shop" : "home", point: p, face: h, trade: i.trade))
                if !shop { continue }
                let q = p + perp(d) * min(1, i.w * 0.28)
                offer(
                    TownPlace(
                        kind: i.trade == 40 ? .stall : .window, name: i.trade == 40 ? "news" : "window", point: q, face: h, trade: i.trade))
                if f.awned(i) {
                    awnings.append((p, d, i.w / 2))
                    offer(TownPlace(kind: .shelter, name: "awning", point: q, face: headingOf(d)))
                }
            }
            if let (p, d) = Self.letter(f) {
                offer(TownPlace(kind: .stall, name: "letter box", point: origin + p + d * 0.87, face: headingOf(-d)))
            }
        }
        for i in street.terracesByTile[key] ?? [] {
            let t = seats.cafes[i]
            for j in t.first..<t.last {
                let p = seats.spots[j]
                if awnings.contains(where: {
                    let v = p - $0.0
                    return abs(simd_dot(v, $0.1)) < 0.56 && abs(simd_dot(v, perp($0.1))) < $0.2
                }) {
                    under.insert(j)
                }
            }
            let depth = (t.first..<t.last).reduce(Float(0)) { max($0, simd_dot(seats.spots[$1] - t.mid, t.out)) }
            offer(TownPlace(kind: .seat, name: "café", point: t.mid + t.out * (depth + 0.86), face: headingOf(-t.out), trade: 54, cafe: i))
        }
        for i in tile.items where i.kind == .bench && i.level == 0 {
            let p = TownMend.m(i.p), h = Float(i.turn) * .pi / 180 + .pi / 2, d = headingVec(h)
            offer(TownPlace(kind: .seat, name: "bench", point: p + d * 0.82, face: h, seat: p + d * 0.06))
        }
        for seat in garden?.upright[key] ?? [] {
            let p = seat.place, d = headingVec(seat.heading)
            offer(TownPlace(kind: .seat, name: "chair", point: p + d * 0.78, face: seat.heading, seat: p))
        }
        for (p, d) in street.stops[key] ?? [] {
            offer(TownPlace(kind: .bus, name: "bus", point: p + d * 0.67, face: headingOf(d)))
        }
        for (p, _, h, k) in street.stalls[key] ?? [] where k > 0 {
            offer(TownPlace(kind: .stall, name: "books", point: p + headingVec(h) * 1.15, face: h + .pi, trade: 38))
        }
        for i in walk.starts[key] ?? [] where walk.at[i].contains(where: { $0.garden }) {
            let p = walk.p[i]
            for j in 0..<8 {
                let h = Float(j) * .pi / 4
                if ground.what(p - origin + headingVec(h) * 9) == .water {
                    offer(TownPlace(kind: .pause, name: "basin", point: p, face: h))
                    break
                }
            }
        }
    }
}

extension Ped {
    /// on the way over a street, alone or beside a friend
    var overRoad: Bool {
        guard state == .walk, let r = (mind?.friend ?? self).mind?.town else { return false }
        return r.crossing && r.admitted
    }
}
final class TownRoute: Pavement {
    var nodes: [Int] = [], destination: TownPlace?, masks: [UInt16] = []
    var start = V2.zero, d = V2.zero, length: Float = 0, crossing = false, admitted = false, cover = false
    var anchor = V2.zero, still: Float = 0, queued: Float = 0
    var edge = TownWalk.Way(to: -1, wide: 0, kind: 0)
    init() { nodes.reserveCapacity(96) }
    func along(_ a: Float) -> V2 { d }
    func across(_ a: Float) -> V2 { perp(d) }
    func at(_ a: Float, _ u: Float) -> V2 { start + d * a + perp(d) * u }
    func wrap(_ a: Float) -> Float { min(length, a) }
    func mask(_ a: Float) -> UInt16 {
        if crossing { return 0x03e0 }
        if masks.isEmpty || length <= 0 { return 0x0080 }
        let i = Int((clampf(a / length, 0, 1) * Float(masks.count - 1)).rounded())
        return masks[i]
    }
    func tier(_ a: Float, _ u: Float, _ back: Bool) -> UInt8 {
        let k = Int((u / 0.22).rounded()) + 7
        return k >= 0 && k < 15 && mask(a) & (1 << k) != 0 ? 2 : 0
    }
    func room(_ a: Float, _ u: Float, _ back: Bool, _ least: UInt8) -> (Float, Float)? {
        let bits = mask(a)
        if bits == 0 { return nil }
        var i = 0, score: Float = -.infinity, best = (Float(0), Float(0))
        while i < 15 {
            if bits & (1 << i) == 0 {
                i += 1
                continue
            }
            let j = i
            while i < 14 && bits & (2 << i) != 0 { i += 1 }
            let lo = Float(j - 7) * 0.22, hi = Float(i - 7) * 0.22, value = hi - lo - abs(clampf(u, lo, hi) - u)
            if value > score {
                score = value
                best = (lo, hi)
            }
            i += 1
        }
        return best
    }
}

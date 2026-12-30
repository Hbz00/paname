import Foundation
import simd

/// The walking line need not be parallel to the kerb. Follow the actual edge
/// of the two ground triangles, then check every bin against the walking map.
struct BinPlan {
    struct Place: Equatable {
        let p: V2, heading: Float, yellow: Bool
    }
    struct Group: Equatable {
        let p: V2, road: V2, places: Range<Int>
    }
    var places = [Place](), groups = [Group](), metres: Float = 0
    var cells = [Int: [Int]]()

    /// In addition to the collision survey, keep the approaches clear.
    struct Space {
        let town: Town, walk: TownWalk, walls: TownClearance
        private var cells = [Int: [TownClearance.Body]]()

        init(_ t: Town, _ city: City, _ walls: TownClearance) {
            town = t
            walk = t.walk!
            self.walls = walls
            for a in walk.p.indices {
                for w in walk.at[a] where w.to > a && w.kind != 0 {
                    leave(walk.p[a], walk.p[w.to], w.kind == 1 ? 2.6 : 1.6)
                }
            }
            for w in t.file.paths where w.flags & (PlanPath.gate | PlanPath.stairs) != 0 {
                leave(walk.p[w.a], walk.p[w.b], 2)
            }
            for tile in t.ready.values {
                for h in tile.houses where h.home {
                    for s in h.more?.spots ?? [] where s.kind == .gate && h.rings.indices.contains(s.ring) {
                        let ring = h.rings[s.ring], a = TownMend.m(ring[s.side])
                        let d = norm(TownMend.m(ring[(s.side + 1) % ring.count]) - a), p = a + d * (Float(s.at) / 100)
                        leave(p, p - perp(d) * 10, Float(s.wide) / 200 + 0.65)
                    }
                }
                for i in tile.items where i.level >= 0 {
                    let p = TownMend.m(i.p), d = headingVec(Float(i.turn) * .pi / 180)
                    switch i.kind {
                    case .tree: leave(p, p, 1.55)
                    case .signal: leave(p, p + d * 16, 2.2)
                    case .mouth: leave(p, p, max(2.5, Float(i.long) / 200 + 1))
                    case .slot, .barrier, .bench, .planter:
                        let u = d * (Float(i.long) / 200)
                        leave(p - u, p + u, Float(i.wide) / 200 + 0.55)
                    default: leave(p, p, i.kind == .post ? 0.7 : 1)
                    }
                }
            }
            for s in city.signals { leave(s.p, s.p + headingVec(s.h) * 18, 2.6) }
            for s in city.slots {
                let u = headingVec(s.h) * 2.3
                leave(s.p - u, s.p + u, 1.44)
            }
            for p in city.props { leave(p.p, p.p, 1.1) }
            if let street = t.street {
                for (p, _) in street.stops.values.joined() { leave(p, p, 4.5) }
            }
        }
        private mutating func leave(_ a: V2, _ b: V2, _ r: Float) {
            let lo = floor((simd_min(a, b) - r) / 8), hi = floor((simd_max(a, b) + r) / 8)
            for x in Int(lo.x)...Int(hi.x) {
                for z in Int(lo.y)...Int(hi.y) {
                    cells[PlanFile.key(x, z), default: []].append(.init(a: a, b: b, radius: r, wall: false))
                }
            }
        }
        func room(_ p: V2) -> Bool {
            guard let line = walk.nearest(p) else { return false }
            // The furthest corner is just over forty centimetres from the centre.
            return dist(line.foot, p) >= 1.76 && town.what(p) == .walk
        }
        func clear(_ p: V2, _ road: V2) -> Bool {
            let k = floor(p / 8)
            for b in cells[PlanFile.key(Int(k.x), Int(k.y))] ?? [] where b.gap(p) < 0 { return false }
            for b in walls.near(p) where b.gap(p) < 0.68 { return false }
            if town.street?.table(p, margin: 0.75) == true { return false }
            let u = perp(road)
            for i in -1...1 {
                let a = p + u * (0.32 * Float(i)), g = town.what(a + road * 0.68)
                if g != .road && g != .setts { return false }
                for j in -1...1 where town.what(a + road * (0.36 * Float(j))) != .walk { return false }
            }
            return true
        }
    }

    static func make(_ space: Space) -> BinPlan {
        var plan = BinPlan(), rng = RNG(6135), choices = [(V2, V2)]()
        for key in space.town.lays.keys.sorted() {
            let l = space.town.lays[key]!, top = l.top, o = V2(Float(l.x), Float(l.z)) * 256
            for t in 0..<top.count where top.kind[t] == .walk {
                let area = Int(top.area[t])
                if l.real.indices.contains(area) && !l.real[area] { continue }
                for e in 0..<3 {
                    let j = Int(top.nb[t * 3 + e])
                    guard j >= 0, top.kind[j] == .road || top.kind[j] == .setts else { continue }
                    let a = top.p(t, e) + o, b = top.p(t, (e + 1) % 3) + o, length = dist(a, b)
                    if length < 0.05 { continue }
                    let d = (b - a) / length, road = -perp(d), n = max(1, Int(ceil(length / 1.5)))
                    for k in 0..<n {
                        let p = mix2(a, b, (Float(k) + 0.5) / Float(n)) - road * 0.46
                        guard space.room(p) else { continue }
                        plan.metres += length / Float(n)
                        choices.append((p, road))
                    }
                }
            }
        }
        // Draw without replacement. The grid also serves to find the nearby groups in play.
        var occupied = [Int: [V2]]()
        func near(_ p: V2) -> Bool {
            for x in -1...1 {
                for z in -1...1 {
                    let k = City.key(p + V2(Float(x), Float(z)) * 27, 27)
                    if occupied[k]?.contains(where: { dist(p, $0) < 26.25 }) == true { return true }
                }
            }
            return false
        }
        let target = Int((plan.metres / 70).rounded())
        // Selection order is already random across the whole district.
        var askew = 0, yellow = 0
        while !choices.isEmpty && plan.groups.count < target {
            let i = rng.i(choices.count)
            choices.swapAt(i, choices.count - 1)
            let (p, road) = choices.removeLast()
            if near(p) || !space.clear(p, road) { continue }
            let n = 1 + rng.i(3), start = plan.places.count
            func at(_ k: Int) -> V2 { p + perp(road) * (0.62 * (Float(k) - Float(n - 1) / 2)) }
            guard (0..<n).allSatisfy({ space.room(at($0)) && space.clear(at($0), road) }) else { continue }
            if plan.groups.count % 5 == 0 { askew = plan.groups.count + rng.i(5) }
            let odd = plan.groups.count == askew ? rng.i(n) : -1
            for j in 0..<n {
                let angle = headingOf(-road) + (j == odd ? (rng.chance(0.5) ? 1 : -1) * rng.r(0.09, 0.17) : 0)
                if plan.places.count % 3 == 0 { yellow = plan.places.count + rng.i(3) }
                plan.places.append(Place(p: at(j), heading: angle, yellow: plan.places.count == yellow))
            }
            occupied[City.key(p, 27), default: []].append(p)
            plan.cells[City.key(p, 60), default: []].append(plan.groups.count)
            plan.groups.append(Group(p: p, road: road, places: start..<plan.places.count))
        }
        return plan
    }
}

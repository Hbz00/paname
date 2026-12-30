import Foundation
import simd

/// Which kind of front a house has. It follows from the year in the plan, never from dice.
/// low: sheds and houses of one storey; old: before 1800, lime plaster; plain: 1801 to 1850; stone: the boulevard house to 1939; modern: later; civic: monuments and public buildings
enum Family: Int {
    case low, old, plain, stone, modern, civic
    init(_ h: PlanHouse, tall: Float) {
        if let m = h.more, m.flags & PlanMore.monument != 0 {
            self = .civic
        } else if tall < 5.2 {
            self = .low
        } else {
            self = h.age == 1 ? .old : (h.age == 2 ? .plain : (h.age == 3 || h.age == 5 ? .stone : (h.age == 99 ? .old : .modern)))
        }
    }
    /// what wall it has seen from afar: which of the three drawn sheets fits, and how its ground floor is built
    var sheet: Int { self == .stone || self == .civic || self == .modern ? 0 : 2 }
}

/// One stretch of street front, straight or slightly bent: neighbouring sides of the outline that bend by less than about 12 degrees are one front, and the tiny pieces of round corners belong to the front beside them.
/// Positions along it are metres from its first corner; seen from the street that corner is on the right.
struct FrontRun {
    struct Piece { var ring: Int, side: Int, at: Float, long: Float }
    // from, to: direction of the front that goes on before the first and after the last corner; nil where a wall or yard begins
    var p: [V2], s: [Float] = [0], pieces: [Piece] = [], from: V2? = nil, to: V2? = nil
    var W: Float { s.last! }
    func dir(_ k: Int) -> V2 { norm(p[min(k, p.count - 2) + 1] - p[min(k, p.count - 2)]) }
    /// number of the piece at a place
    func piece(_ x: Float) -> Int {
        var k = 0
        while k < s.count - 2 && x > s[k + 1] { k += 1 }
        return k
    }
    /// direction in which a thing standing `z` off the wall moves at corner k: the bisector, longer the sharper the corner
    func mitre(_ k: Int) -> V2 {
        let a = k == 0 ? from ?? dir(0) : dir(k - 1), b = k == p.count - 1 ? to ?? dir(k - 1) : dir(k), o = -perp(norm(a + b))
        return o / max(simd_dot(o, -perp(a)), 0.5)
    }
    func at(_ x: Float, _ z: Float = 0) -> V2 {
        for (k, q) in s.enumerated() where abs(q - x) < 1e-3 { return p[k] + mitre(k) * z }
        let k = piece(x)
        return p[k] + dir(k) * (x - s[k]) - perp(dir(k)) * z
    }
    /// how much the front bends at its inner corners, degrees
    func bend(_ k: Int) -> Float { k <= 0 || k >= p.count - 1 ? 0 : acos(clampf(simd_dot(dir(k - 1), dir(k)), -1, 1)) * 180 / .pi }

    /// all fronts of a house
    static func of(_ rings: [[V2]], _ kind: [[PlanSide.Kind]]) -> [FrontRun] {
        var out: [FrontRun] = []
        for (r, q) in rings.enumerated() {
            let n = q.count
            if n < 3 { continue }
            func on(_ i: Int) -> Bool { kind[r][(i + n) % n] == .street }
            func D(_ i: Int) -> V2 { norm(q[(i + 1 + n) % n] - q[(i + n) % n]) }
            func L(_ i: Int) -> Float { dist(q[(i + n) % n], q[(i + 1 + n) % n]) }
            // chains of street sides
            // a house that stands alone begins at its sharpest corner
            var chains: [[Int]] = []
            if let gap = (0..<n).first(where: { !on($0) }) {
                var cur: [Int] = []
                for k in 1...n {
                    let i = (gap + k) % n
                    if on(i) {
                        cur.append(i)
                    } else {
                        if !cur.isEmpty { chains.append(cur) }
                        cur = []
                    }
                }
            } else if n > 2 {
                let c = (0..<n).max { a, b in simd_dot(D(a - 1), D(a)) > simd_dot(D(b - 1), D(b)) }!
                chains = [(0..<n).map { ($0 + c) % n }]
            }
            for c in chains {
                let whole = c.count == n
                // cut where the front turns; what is shorter than 1.3 m then joins the longer neighbour
                var groups: [[Int]] = [], turned: Float = 0
                for i in c {
                    if let l = groups.last?.last {
                        let b = asin(clampf(cross2(D(l), D(i)), -1, 1)) * 180 / .pi, sharp = simd_dot(D(l), D(i)) < 0
                        if !sharp && abs(b) < 12 && abs(turned + b) < 32 {
                            groups[groups.count - 1].append(i)
                            turned += b
                            continue
                        }
                    }
                    groups.append([i])
                    turned = 0
                }
                func long(_ g: [Int]) -> Float { g.reduce(0) { $0 + L($1) } }
                while groups.count > 1,
                    let k = groups.indices.filter({ long(groups[$0]) < 1.3 }).min(by: { long(groups[$0]) < long(groups[$1]) })
                {
                    let a: Float = k > 0 ? long(groups[k - 1]) : -1, b: Float = k < groups.count - 1 ? long(groups[k + 1]) : -1
                    if a >= b { groups[k - 1] += groups[k] } else { groups[k + 1] = groups[k] + groups[k + 1] }
                    groups.remove(at: k)
                }
                for (k, g) in groups.enumerated() {
                    var f = FrontRun(p: [q[g[0]]])
                    for i in g {
                        let l = L(i)
                        if l < 1e-4 { continue }
                        f.pieces.append(Piece(ring: r, side: i, at: f.W, long: l))
                        f.p.append(q[(i + 1) % n])
                        f.s.append(f.W + l)
                    }
                    if f.p.count < 2 { continue }
                    if k > 0 { f.from = D(groups[k - 1].last!) } else if whole { f.from = D(c.last!) }
                    if k < groups.count - 1 { f.to = D(groups[k + 1][0]) } else if whole { f.to = D(c[0]) }
                    out.append(f)
                }
            }
        }
        return out
    }
}

/// Heights of a house that are the same all round it, so that floors stay level whatever the street does.
struct HouseLevels {
    // foot: pavement in the middle of its fronts; y1: where the ground floor ends; top: underside of the cornice
    var family: Family, foot: Float, y1: Float, eaves: Float, top: Float, floors: [Floor] = []
    // of one storey: its floor, height, window sill above the floor, height of the window; bal: a balcony runs along it
    struct Floor { var y: Float, h: Float, sill: Float, tall: Float, bal = false }
    /// pavement: lowest, middle and highest along the fronts
    init(_ h: PlanHouse, low: Float, mid: Float, high: Float) {
        eaves = Float(h.base + h.tall) / 100
        foot = mid
        let H = eaves - mid
        family = Family(h, tall: H)
        let f = family
        if f == .low {
            y1 = eaves - 0.12
            top = y1
            return
        }
        let crown: Float = [0, 0.22, 0.30, 0.42, 0.10, 0.45][f.rawValue]
        top = eaves - crown
        var n = h.floors - 1
        let want: Float = [0, 3.30, 3.55, 4.05, 3.60, 4.60][f.rawValue], most: Float = f == .civic ? 6.5 : (f == .stone ? 3.7 : 3.6),
            least: Float = f == .civic ? 2.9 : 2.35, usual: Float = [0, 2.82, 2.95, 3.12, 3.05, 4.6][f.rawValue]
        var g = min(want, H * 0.46)
        g = max(g, high - mid + 2.45)
        if H - crown - g < 2.1 {
            family = f == .civic ? .civic : .low
            y1 = f == .civic ? top : eaves - 0.12
            if f != .civic { top = y1 }
            return
        }
        // the plan's number of floors where it can be true, otherwise as many as fit
        func each(_ k: Int, _ g: Float) -> Float { (H - crown - g) / Float(max(k, 1)) }
        if n < 1 || each(n, g) > most || each(n, max(g * 0.88, 2.7)) < least { n = max(1, Int((each(1, g) / usual).rounded())) }
        while n > 1 && each(n, g) < 2.2 { n -= 1 }
        if each(n, g) < 2.6 && g > 3 { g = max(g - (2.6 - each(n, g)) * Float(n), max(2.75, high - mid + 2.45)) }
        if n == 1 && each(1, g) > most { g = min(H - crown - most, g + 1.2) }
        y1 = mid + g
        let m = each(n, g), slope: Float = min(f == .old ? 0.15 : (f == .plain ? 0.11 : (f == .stone ? 0.06 : 0)), max(0, 1 - 2.25 / m))
        var y = y1
        for k in 0..<n {
            let u = n > 1 ? Float(k) / Float(n - 1) * 2 - 1 : 0, hh = m * (1 - slope * u), t: Float
            switch f {
            case .old: t = clampf(hh * 0.67, 1.05, 2.35)
            case .plain: t = clampf(hh * 0.66, 1.05, 2.25)
            case .stone: t = clampf(hh * 0.70, 1.10, 2.45)
            case .modern: t = clampf(hh * 0.52, 0.9, 1.7)
            default: t = min(hh * 0.66, 3.3)
            }
            var q = Floor(y: y, h: hh, sill: (hh - t) * (f == .modern ? 0.62 : 0.46), tall: t)
            if f == .stone && n >= 4 && hh > 2.75 && (k == 1 || (k == n - 1 && n > 4)) {
                q.bal = true
                q.sill = 0.12
                q.tall = min(hh - 0.55, 2.45)
            }
            floors.append(q)
            y += hh
        }
    }
}

/// What stands where in one front. Pure numbers: the drawn version, the built one and the checks all read the same.
struct FrontPlan {
    /// How a covered walk goes on beyond either end of this front: round the corner of the house, or straight into the next house.
    enum Onward { case ends, corner, straight }
    var onward = (Onward.ends, Onward.ends)
    var observed: FrontSurvey?
    struct Item {
        enum Kind { case shop, gate, door, window }
        // s: its middle, w: its width, foot: height of the pavement before it
        var kind: Kind, s: Float, w: Float, foot: Float, trade = 0, entry: FrontSurvey.Door? = nil, shop: FrontSurvey.Shop? = nil
    }
    // axes: middles of the windows above, wide: their opening; feet: pavement at every corner; blinds: there is room for shutters
    var run: FrontRun, axes: [Float] = [], wide: Float = 1.1, items: [Item] = [], feet: [Float] = [], blinds = false
    /// The stretch between two corners of the front that holds this place.
    func straight(_ x: Float) -> ClosedRange<Float> {
        let bends = (1..<max(run.p.count - 1, 1)).filter { run.bend($0) > 0.6 }.map { run.s[$0] }
        return ((bends.last { $0 <= x } ?? -0.09) + 0.09)...((bends.first { $0 > x } ?? run.W + 0.09) - 0.09)
    }
    /// lies a corner of the front inside this opening?
    func broken(_ x: Float, _ w: Float) -> Bool {
        for k in 1..<max(run.p.count - 1, 1) where abs(run.s[k] - x) < w / 2 + 0.08 && run.bend(k) > 0.6 { return true }
        return false
    }

    init(_ f: FrontRun, _ v: HouseLevels, spots: [PlanSpot], known: Bool, cls: Int, look: inout RNG, foot: (V2) -> Float) {
        run = f
        let W = f.W, F = v.family
        feet = f.p.indices.map { foot(f.p[$0] + f.mitre($0) * 0.35) }
        func ground(_ x: Float) -> Float { foot(f.at(clampf(x, 0, W), 0.35)) }
        // windows: as many as fit at the distance this kind of house has
        let step: Float = [0, look.r(2.05, 2.55), look.r(2.25, 2.7), look.r(2.45, 2.8), look.r(2.9, 3.6), 3.45][F.rawValue]
        wide = [1, look.r(0.98, 1.16), look.r(1.04, 1.16), 1.16, look.r(1.5, 2.1), look.r(1.35, 1.6)][F.rawValue]
        let jump = look.f(), uneven = F == .old && look.chance(0.6)
        if !v.floors.isEmpty && W > wide + 0.62 {
            let n = max(1, Int((W / step + (W < 6 ? 0.25 : 0)).rounded(.down))), gap = W / Float(n)
            var last: Float = -9
            for k in 0..<n {
                var x = gap * (Float(k) + 0.5)
                if uneven && n > 1 { x += (sin(jump * 40 + Float(k) * 2.4)) * min(0.24, gap * 0.10) }
                x = clampf(x, wide / 2 + 0.3, W - wide / 2 - 0.3)
                var best: Float? = nil
                for t in 0..<20 {
                    let d = Float((t + 1) / 2) * 0.09 * (t % 2 == 0 ? 1 : -1), q = x + d
                    if q - wide / 2 > max(0.26, last + 0.28) && q + wide / 2 < W - 0.26 && !broken(q, wide) {
                        best = q
                        break
                    }
                }
                if let b = best {
                    axes.append(b)
                    last = b + wide / 2
                }
            }
            blinds =
                !axes.isEmpty && axes[0] - wide > 0.05 && W - axes.last! - wide > 0.05
                && zip(axes, axes.dropFirst()).allSatisfy { $1 - $0 > wide * 2 + 0.10 }
        }
        // the ground floor as the plan has it
        for q in spots {
            guard let p = f.pieces.first(where: { $0.ring == q.ring && $0.side == q.side }) else { continue }
            let w0 = Float(q.wide) / 100
            var w = min(w0, W - 0.16), x = p.at + Float(q.at) / 100
            switch q.kind {
            case .door: w = min(w, 1.35)
            case .gate: w = min(w, 3.5)
            case .shop: break
            }
            x = clampf(x, w / 2 + 0.08, max(W - w / 2 - 0.08, w / 2 + 0.08))
            if w < 0.7 { continue }
            items.append(
                Item(kind: q.kind == .shop ? .shop : (q.kind == .gate ? .gate : .door), s: x, w: w, foot: ground(x), trade: q.trade))
        }
        // where the plan says nothing of a house: shops as the street has them, and a way in
        if !known && F != .low && W > 2.2 {
            let n = max(1, Int((W / 4.6).rounded())), c = W / Float(n), like: Float = cls >= 2 ? 0.86 : (cls == 1 ? 0.6 : 0.3)
            for k in 0..<n {
                let x = c * (Float(k) + 0.5)
                if look.chance(like) {
                    items.append(
                        Item(
                            kind: .shop, s: x, w: min(c - 0.3, 6.5), foot: ground(x),
                            trade: Int(look.pick([9, 38, 50, 54, 42, 21, 12, 16, 17, 31, 49, 59]) as Float)))
                } else if k == 0 || look.chance(0.3) {
                    let g = c > 3.4 && look.chance(0.5)
                    items.append(Item(kind: g ? .gate : .door, s: x, w: g ? 2.7 : 1.3, foot: ground(x)))
                }
            }
        }
        items.sort { $0.s < $1.s }
        var k = 1
        while k < items.count {
            let a = items[k - 1].s + items[k - 1].w / 2 + 0.06, b = items[k].s - items[k].w / 2
            if b < a {
                let cut = a - b
                if items[k].kind == .shop {
                    items[k].w -= cut
                    items[k].s += cut / 2
                } else {
                    items[k - 1].w -= cut
                    items[k - 1].s -= cut / 2
                }
                if items[k].w < 0.7 {
                    items.remove(at: k)
                    continue
                }
                if items[k - 1].w < 0.7 {
                    items.remove(at: k - 1)
                    k = max(k - 1, 1)
                    continue
                }
            }
            k += 1
        }
        // windows between them, under those above where that is possible
        if F != .low && !(F == .old && W < 1.9) {
            let w: Float = F == .civic ? wide : min(wide, 1.05)
            var add: [Item] = []
            for x in axes where !items.contains(where: { abs($0.s - x) < $0.w / 2 + w / 2 + 0.22 }) && v.y1 - ground(x) > 2.6 {
                add.append(Item(kind: .window, s: x, w: w, foot: ground(x)))
            }
            items = (items + add).sorted { $0.s < $1.s }
        }
    }
}

import simd
import Foundation

/// The life of a real street: how many people are about, depending on its shops and its width, and the tables outside its cafés.
struct TownStreet {
    static let cell: Float = 40
    // tables outside, and before how many houses
    private(set) var shops: [Int: Float] = [:], eats: [Int: Float] = [:], tables = 0, houses = 0
    private(set) var cafes: [Int: [V2]] = [:]
    private(set) var terracesByTile: [Int: [Int]] = [:], furniture: [Int: [(V2, Float)]] = [:]
    private(set) var terraceOf: [Int: Int] = [:]
    private(set) var roofs: [Int: [V2]] = [:]
    private(set) var stops: [Int: [(V2, V2)]] = [:]
    private(set) var zigzags: [TownBay] = []
    // ground taken by tables: middle, direction along the wall, half length, half depth
    private var set: [Int: [(V2, V2, Float, Float)]] = [:]
    static let terraces: Set<Int> = [50, 52, 54, 55, 53]

    /// done: the squares of the town; free: how the ground is; walk: to keep the ways of the walkers clear; things: what stands about
    init(_ city: City, _ done: [(PlanTile, TownLay)], walk: TownWalk, name: (V2) -> String, what: (V2) -> Ground?) {
        func m(_ q: MM) -> V2 { V2(Float(Double(q.x) / 1000), Float(Double(q.y) / 1000)) }
        var things: [Int: [V2]] = [:]
        for (t, _) in done {
            for i in t.items where i.level == 0 && i.id < TownRim.id && ![.lamp].contains(i.kind) || i.kind == .lamp && i.sort & 7 != 0 {
                let p = m(i.p), d = headingVec(Float(i.turn) * .pi / 180), L = Float(i.long) / 200
                for s in L > 0.6 ? [-L, 0, L] : [0] {
                    let q = p + d * s
                    things[City.key(q, 4), default: []].append(q)
                }
            }
        }
        func near(_ q: V2, _ r: Float) -> Bool {
            for x in -1...1 {
                for z in -1...1 {
                    if (things[City.key(q + V2(Float(x), Float(z)) * 4, 4)] ?? []).contains(where: { dist($0, q) < r }) { return true }
                }
            }
            return false
        }
        for (t, _) in done.sorted(by: { ($0.0.x, $0.0.z) < ($1.0.x, $1.0.z) }) {
            for h in t.houses where h.home {
                for s in h.more?.spots ?? [] where s.kind == .shop && s.ring < h.rings.count && s.trade > 2 {
                    let r = h.rings[s.ring], a = m(r[s.side]), b = m(r[(s.side + 1) % r.count]), d = norm(b - a), o = -perp(d),
                        c = a + d * (Float(s.at) / 100), w = Float(s.wide) / 100, k = City.key(c, TownStreet.cell),
                        eat = (50...55).contains(s.trade)
                    shops[k, default: 0] += eat ? 1.6 : 1
                    if eat { eats[k, default: 0] += 1 }
                    var g = RNG(UInt64(truncatingIfNeeded: h.id) &* 131 &+ UInt64(s.at))
                    if !TownStreet.terraces.contains(s.trade) || w < 2 || abs(s.steps) > 1 || !g.chance(s.trade == 53 ? 0.35 : 0.92) {
                        continue
                    }
                    let on: Set<Ground> = [.walk, .square, .mixed]
                    var deep: Float = 0
                    while deep < 9, on.contains(what(c + o * (deep + 0.3)) ?? .none) { deep += 0.3 }
                    if deep < 2.7 { continue }
                    // one row along the wall on a normal pavement, more of them where there is room; always two metres left to pass
                    let rows = deep > 7.5 ? 3 : (deep > 5.4 ? 2 : 1), slim = deep < 3.3, first: Float = slim ? 0.42 : 0.78,
                        step: Float = 1.42, n = max(1, Int((w + 0.5) / 1.75))
                    let firstSeat = city.spots.count, firstProp = city.props.count
                    var made = 0
                    // the way to the door
                    for j in 0..<rows {
                        for i in 0..<n {
                            let x = (Float(i) - Float(n - 1) / 2) * 1.75
                            if w > 3.4 && n % 2 == 1 && i == n / 2 && j == 0 && n > 1 { continue }
                            let q = c + d * x + o * (first + Float(j) * step), all = [q, q - d * 0.62, q + d * 0.62]
                            if all.contains(where: {
                                !on.contains(what($0) ?? .none) || !on.contains(what($0 + o * 0.35) ?? .none) || near($0, 0.62)
                            }) || dist(walk.spot(q), q) < 0.75 {
                                continue
                            }
                            city.props.append(Prop(kind: 0, p: q, yaw: g.r(-0.2, 0.2), id: city.props.count))
                            cafes[PlanFile.key(Int(floor(q.x / 256)), Int(floor(q.y / 256))), default: []].append(q)
                            made += 1
                            for e in [Float(-1), 1] {
                                let p = q + d * e * 0.62, h = headingOf(-d * e)
                                city.spots.append(Spot(p: p, h: h, scene: "sit", prop: city.props.count))
                                city.props.append(Prop(kind: 1, p: p, yaw: h + g.r(-0.08, 0.08), id: city.props.count))
                            }
                        }
                    }
                    if made == 0 { continue }
                    let tile = TownPaths.key(c)
                    terracesByTile[tile, default: []].append(city.cafes.count)
                    city.cafes.append(
                        Terrasse(mid: c, t: d, out: o, first: firstSeat, last: city.spots.count, door: city.doors.count, reach: 0))
                    city.doors.append(
                        Door(p: c, out: o, y: 0, wide: 1, high: 2.3, paint: .zero, cafe: true, times: TownPlace.hours(s.trade)))
                    tables += made
                    houses += 1
                    let half = Float(rows - 1) * step / 2
                    for e in stride(from: -w / 2, through: w / 2, by: 1.5) {
                        set[City.key(c + d * e + o * (first + half), 4), default: []].append(
                            (c + d * e + o * (first + half), d, 0.95, half + 0.55))
                    }
                    if rows > 1 && made > 2 {
                        // Between pairs of chairs, clear of both aisles.
                        for i in stride(from: 1, to: n, by: 2) {
                            let q = c + d * ((Float(i) - Float(n) / 2) * 1.75) + o * (first + step)
                            if on.contains(what(q) ?? .none) && !near(q, 0.5) {
                                city.props.append(Prop(kind: 3, p: q, yaw: g.f(), id: city.props.count))
                            }
                        }
                    } else if !slim && g.chance(0.5) {
                        // The menu boards leave room for a person between them and the wall: a door may lie right behind.
                        for e in [Float(-1), 1] {
                            let q = c + d * e * (w / 2 + 0.1) + o * 1.15
                            if on.contains(what(q) ?? .none) && !near(q, 0.6) && dist(walk.spot(q), q) > 0.7 {
                                city.props.append(Prop(kind: 5, p: q, yaw: headingOf(o), id: city.props.count))
                            }
                        }
                    }
                    for i in firstProp..<city.props.count where city.props[i].kind != 5 { terraceOf[i] = city.cafes.count - 1 }
                }
            }
        }
        // Bus lanes are surveyed, stops are not. Space shelters along the wider streets.
        var halts: [V2] = []
        let parked = done.flatMap { t, _ in t.items.filter { $0.kind == .slot }.map { V2(Float($0.p.x), Float($0.p.y)) / 1000 } }
        for e in city.roads.edges where !e.dead && e.cls >= 2 {
            let a = city.roads.nodes[e.a].p, b = city.roads.nodes[e.b].p
            if dist(a, b) < 24 { continue }
            let along = norm(b - a)
            for sign: Float in [-1, 1] {
                let out = perp(along) * sign, q = mix2(a, b, 0.5) + out * (e.w / 2 + 1.7)
                guard !halts.contains(where: { dist($0, q) < 135 }), dist(walk.spot(q), q) < 3 else { continue }
                func clear(_ p: V2) -> Bool {
                    let g = what(p)
                    return (g == .walk || g == .square) && !near(p, 0.8) && !table(p)
                }
                if clear(q) && clear(q + along * 1.25) && clear(q - along * 1.25) && clear(q - out * 0.75) {
                    halts.append(q)
                    stops[TownPaths.key(q), default: []].append((q, -out))
                    if let z = zigzag(q, along, out, what, parked) { zigzags.append(z) }
                }
            }
        }
        books(city, done, name: name, free: { [.walk, .square, .mixed].contains(what($0) ?? .none) && !near($0, 0.7) })
        for p in city.props {
            if p.kind == 3 { roofs[City.key(p.p, 6), default: []].append(p.p) }
            let radius: Float = p.kind == 0 ? 0.58 : (p.kind == 1 ? 0.44 : 0.36)
            for x in -1...1 {
                for y in -1...1 { furniture[City.key(p.p + V2(Float(x), Float(y)) * 4, 4), default: []].append((p.p, radius)) }
            }
        }
    }
    /// Where a bus halts beside its shelter: along a straight kerb, as far as no cars are parked there.
    private func zigzag(_ shelter: V2, _ along: V2, _ out: V2, _ what: (V2) -> Ground?, _ parked: [V2]) -> TownBay? {
        func kerb(_ s: Float) -> Float? {
            stride(from: Float(0), to: 6, by: 0.05).first { what(shelter + along * s - out * $0) == .road }
        }
        guard let foot = kerb(0) else { return nil }
        let near = parked.map { $0 - shelter }.filter { abs(simd_dot($0, out)) < foot + 3.5 }.map { abs(simd_dot($0, along)) }.min() ?? 99
        for half: Float in [9, 7, 5] where half + 2.8 < near {
            let ends = [-half, -half / 2, half / 2, half].map(kerb)
            if ends.allSatisfy({ $0.map { abs($0 - foot) < 0.25 } ?? false }) {
                return TownBay(
                    id: Int(abs(shelter.x * 7 + shelter.y * 13)), kind: TownBay.halt, foot: shelter - out * foot, way: along, out: out,
                    wide: 2.5,
                    half: half)
            }
        }
        return nil
    }
    func blocked(_ q: V2) -> Bool {
        for (p, r) in furniture[City.key(q, 4)] ?? [] where simd_distance_squared(q, p) < r * r { return true }
        return false
    }
    /// the boxes of the booksellers on the parapets of the left bank, by square: place on the outer edge of the parapet, height of the pavement, heading, 0 shut, 1 or 2 open
    private(set) var stalls: [Int: [(V2, Float, Float, Int)]] = [:], boxes = 0
    private mutating func books(_ city: City, _ done: [(PlanTile, TownLay)], name: (V2) -> String, free: (V2) -> Bool) {
        let on: Set<Ground> = [.walk, .square, .mixed]
        for (t, L) in done.sorted(by: { ($0.0.x, $0.0.z) < ($1.0.x, $1.0.z) }) {
            let T = L.top, o = V2(Float(t.x), Float(t.z)) * 256
            for k in 0..<T.count where !T.under[k] && on.contains(T.kind[k]) {
                for e in 0..<3 {
                    let nb = Int(T.nb[k * 3 + e])
                    if nb < 0 || T.kind[nb] != .open { continue }
                    let A = T.p(k, e), B = T.p(k, (e + 1) % 3), W = dist(A, B)
                    if W < 2.4 { continue }
                    let d = (B - A) / W, out = -perp(d), mid = (A + B) / 2, ya = T.y[k * 3 + e], yb = T.y[k * 3 + (e + 1) % 3]
                    if out.y > -0.2 { continue }
                    guard let q = L.low.find(mid + out * 0.3), (ya + yb) / 2 - L.low.level(L.low.y, q, mid + out * 0.3) > 1.6 else {
                        continue
                    }
                    let street = name(mid + o - out * 4)
                    if !street.hasPrefix("Quai") || street.contains("Horloge") || street.contains("Orf") { continue }
                    // eight metres and a bit for every seller, four boxes each; some have not come today
                    let n = Int((W - 0.2) / 2.08)
                    for j in 0..<n {
                        let s = (W - Float(n) * 2.08) / 2 + (Float(j) + 0.5) * 2.08, p = A + d * s + o, along = simd_dot(p, d),
                            g = Int((along / 8.9).rounded(.down))
                        var r = RNG(UInt64(truncatingIfNeeded: g &* 7919 &+ Int(p.y / 30) &* 31) &+ 17)
                        if along - Float(g) * 8.9 > 8.4 || !r.chance(0.80) { continue }
                        let open = r.chance(0.56), kind = open ? 1 + (Int(along / 2.08) & 1) : 0, inn = -out
                        stalls[PlanFile.key(t.x, t.z), default: []].append((p, mix(ya, yb, s / W), headingOf(inn), kind))
                        boxes += 1
                        if !open { continue }
                        var u = RNG(UInt64(boxes) &* 37 &+ 5)
                        let a = p + inn * 1.12
                        if !free(a) { continue }
                        if u.chance(0.30) {
                            city.spots.append(Spot(p: a, h: headingOf(out) + u.r(-0.25, 0.25), scene: "listen", prop: -1))
                        } else if u.chance(0.20) {
                            let c = p + inn * 1.35 + d * 0.9
                            if free(c) {
                                let h = headingOf(inn) + u.r(-0.5, 0.5)
                                city.spots.append(Spot(p: c, h: h, scene: "sit", prop: city.props.count))
                                city.props.append(Prop(kind: 1, p: c, yaw: h, id: city.props.count))
                            }
                        }
                    }
                }
            }
        }
    }
    /// is this place taken by tables?
    func table(_ p: V2) -> Bool { table(p, margin: 0) }
    func table(_ p: V2, margin: Float) -> Bool {
        let n = margin > 0 ? 2 : 1
        for x in -n...n {
            for z in -n...n {
                for q in set[City.key(p + V2(Float(x), Float(z)) * 4, 4)] ?? [] {
                    let e = p - q.0
                    if abs(simd_dot(e, q.1)) < q.2 + margin && abs(simd_dot(e, perp(q.1))) < q.3 + margin { return true }
                }
            }
        }
        return false
    }
    private func sum(_ m: [Int: Float], _ p: V2, _ n: Int) -> Float {
        var s: Float = 0
        for x in -n...n { for z in -n...n { s += m[City.key(p + V2(Float(x), Float(z)) * TownStreet.cell, TownStreet.cell)] ?? 0 } }
        return s
    }
    /// how many people are out within ninety metres. By day the shops draw them, in the evening the tables
    func crowd(_ p: V2, wide: Bool, _ hour: Float) -> Int {
        let day = smooth(6.5, 10, hour) * (1 - smooth(19, 21.5, hour)),
            eve = smooth(17.5, 19.5, hour) + (hour < 3 ? 1 - smooth(0, 2.5, hour) : 0), late: Float = hour > 2 && hour < 6 ? 0.35 : 1
        return Int(
            clampf(
                (8 + (0.26 * sum(shops, p, 2) + (wide ? 16 : 0)) * day + (1.5 * sum(eats, p, 2) + (wide ? 9 : 0)) * eve * (1 - day * 0.6))
                    * late, 5, 74))
    }
    /// how many of a hundred chairs are taken: few in the morning and in the rain, most at noon and in the evening
    func guests(_ hour: Float, _ rain: Float) -> Int {
        let h = hour < 4 ? hour + 24 : hour
        return Int(
            (14 + 52 * smooth(10.5, 12.5, h) * (1 - 0.45 * smooth(14, 15.5, h)) + 34 * smooth(17, 19, h) - 70 * smooth(23.5, 25.5, h))
                * (1 - 0.75 * rain))
    }
    /// 0...1: how likely one is to meet somebody just here
    func lively(_ p: V2) -> Float { min(1, 0.16 + 0.055 * sum(shops, p, 0) + 0.012 * sum(shops, p, 1)) }
}

import Metal
import simd
import Foundation
import QuartzCore

/// Check the town beyond the usual test sites.
extension SelfTest {
    static func hunt(_ t: Town, _ P: [String]) -> Bool {
        let w = TownPlaces.of(t)
        func arg(_ i: Int, _ d: Int) -> Int { P.count > i ? Int(P[i]) ?? d : d }
        switch P.first ?? "" {
        case "hmend": hmend(t)
        case "hexit": hexit(t)
        case "hram": hram(t)
        case "hstatic": hstatic(t)
        case "hwalk":
            var q = w
            q.walks = spots(t, arg(1, 36), UInt64(arg(2, 71)), 80)
            log("places: " + q.walks.map { String(format: "%.0f,%.0f", $0.x, $0.y) }.joined(separator: " "))
            walks(t, q)
        case "hcrash":
            var q = w
            q.crash = spots(t, arg(1, 40), 72, 80)
            crash(t, q)
        case "hflow":
            var q = w
            q.traffic = spots(t, arg(1, 20), UInt64(arg(2, 73)), 110)
            flow(t, q, pics: false)
        case "hroutes":
            var q = w
            q.legs = ways(t, arg(2, 14), UInt64(arg(3, 74)))
            routes(t, q, P.count > 1 ? P[1] : "empty")
        case "hpolice": hpolice(t)
        case "hsave": hsave(t)
        case "hrespawn": hrespawn(t)
        case "hlong": hlong(t, Float(arg(1, 150)))
        case "hjumps": hjumps(t)
        case "hspeed": hspeed(t, w, P)
        case "hdrive": hdrive(t, P)
        case "hbox": hbox(t)
        case "hpush": hpush(t)
        case "hjam": hjam(t, V2(Float(arg(1, 1565)), Float(arg(2, 480))), Float(arg(3, 90)))
        case "hcop": hcop(t, V2(Float(arg(1, 1233)), Float(arg(2, 43))))
        case "hgrid": hgrid(t, V2(Float(arg(1, 1679)), Float(arg(2, 109))))
        default: return false
        }
        return true
    }
    /// the ground round a place as letters, one for every 60 cm: # where something solid keeps a car's width away, and the streets that run there
    static func hgrid(_ t: Town, _ c: V2) {
        begin()
        t.arrive(c, whole: true)
        let
            k: [Ground: String] = [
                .road: ".", .cross: "=", .setts: ":", .walk: "w", .isle: "i", .square: "q", .open: "o", .house: "H", .yard: "y", .lawn: "l",
                .sand: "s", .stairs: "/", .water: "~", .quay: "u", .mixed: "m", .hedge: "h", .flowerBed: "f", .sport: "r", .cemetery: "c",
                .gardenSteps: "S", .none: "?"
            ],
            R = g.city.roads
        for z in stride(from: Float(-14), through: 14, by: 0.6) {
            var r = ""
            for x in stride(from: Float(-20), through: 20, by: 0.6) {
                let p = c + V2(x, z), n = t.graph.nearest(p)?.2 ?? 99
                r += t.push(p, 0.2).map { dist($0.0, p) > 0.01 } ?? false ? "#" : (n < 0.35 ? "+" : (t.what(p).flatMap { k[$0] } ?? "?"))
            }
            log(String(format: "%7.1f ", c.y + z) + r)
        }
        for (i, e) in R.edges.enumerated() {
            let a = R.nodes[e.a].p, b = R.nodes[e.b].p
            if dist(closestOnSeg(a, b, c).0, c) < 16 {
                log(
                    String(
                        format: "street %d class %d %.1f, %.1f to %.1f, %.1f wide %.1f, lane middle %.2f half %.2f%@%@", i, e.cls, a.x, a.y,
                        b.x, b.y, e.wide, e.shift, e.half, e.oneway ? " one way" : "", e.dead ? " shut" : ""))
            }
        }
    }

    /// Sample street midpoints away from the usual sites and from each other.
    static func spots(_ t: Town, _ n: Int, _ seed: UInt64, _ apart: Float) -> [V2] {
        let R = g.city.roads, w = TownPlaces.real(t), old = w.walks + w.traffic + w.crash
        var live = R.edges.indices.filter { !R.edges[$0].dead && t.graph.level[R.edges[$0].a] >= 0 && t.graph.level[R.edges[$0].b] >= 0 },
            d = RNG(seed), o: [V2] = [], gap = apart
        while o.count < n && gap > 10 {
            for i in stride(from: live.count - 1, to: 0, by: -1) { live.swapAt(i, d.i(i + 1)) }
            for i in live where o.count < n {
                let p = (R.nodes[R.edges[i].a].p + R.nodes[R.edges[i].b].p) * 0.5
                if !t.known(p) || old.contains(where: { dist($0, p) < 45 }) || o.contains(where: { dist($0, p) < gap }) { continue }
                o.append(p)
            }
            gap *= 0.8
        }
        return o
    }
    static func ways(_ t: Town, _ n: Int, _ seed: UInt64) -> [TownPlaces.Leg] {
        let q = spots(t, n * 2 + 6, seed, 60), f = TownGraph.Finder(t.graph)
        var o: [TownPlaces.Leg] = []
        for i in 0..<(q.count / 2) where o.count < n {
            let a = q[i], b = q[q.count - 1 - i]
            if dist(a, b) < 250 { continue }
            guard let w = f.way(a, b), w.count > 3 else {
                check(false, "NO WAY from \(a) to \(b)")
                continue
            }
            o.append(
                (
                    String(format: "%.0f,%.0f (%@) to %.0f,%.0f (%@)", a.x, a.y, street(t, a), b.x, b.y, street(t, b)), a, b,
                    i % 2 == 0 ? 13 : 9
                ))
        }
        return o
    }
    static func bare() {
        g.peds.forEach { g.removePed($0) }
        g.peds.removeAll()
        for v in g.vehicles { v.node.removeFromParentNode() }
        g.vehicles.removeAll()
        g.popT = 99
    }

    /// what the cars that stand still wait for
    static func touch(_ v: Vehicle) -> String {
        for (o, r) in v.circles {
            let p = v.pos + v.fwd * o
            if let z = g.city.resolve(p, r + 0.12) {
                let at = p - z.1 * r
                return String(format: "a wall %.2f m at %.1f along, from %.1f, %.1f", dist(z.0, p), o, at.x, at.y) + " ("
                    + (City.town?.walls(at, 0.6) ?? "") + ")"
            }
        }
        return "nothing"
    }
    static func hjam(_ t: Town, _ p: V2, _ secs: Float) {
        begin()
        g.player.hp = 1e6
        g.fixedRain = 0
        Driver.tell = true
        defer { Driver.tell = false }
        put(g.walkSpot(p), 0)
        var s: Float = 0, next: Float = 20
        sim(
            secs,
            each: {
                s += 1 / 60
                g.player.hp = 1e6
                if s >= next {
                    next += 15
                    log(String(format: "%.0f s: %d cars", s, g.vehicles.filter { $0.driver?.mode == .cruise }.count))
                    let R = g.city.roads
                    for v in g.vehicles.sorted(by: { ($0.driver?.idle ?? 0) > ($1.driver?.idle ?? 0) }) {
                        guard let d = v.driver, d.mode == .cruise, d.idle > 6 else { continue }
                        let red =
                            d.path.prefix(8).first { $0.signal >= 0 }.map {
                                "light \(g.lightState($0.node, $0.signal)) at \(Int(dist(v.pos, $0.p))) m"
                            } ?? "no light"
                        let q = d.path.first?.p ?? v.pos
                        log(
                            String(
                                format:
                                    "   car %d at %.1f, %.1f (%.2f) stands %.0f s, %.1f m/s, throttle %.1f, tries %d, busy %@ %.0f s, next point %.1f m %.2f rad off, edge %d class %d %@; ",
                                v.id, v.pos.x, v.pos.y, v.heading, d.idle, v.speed, v.throttle, d.tries, d.busy ? "yes" : "no", d.busyT,
                                dist(q, v.pos), wrapPi(headingOf(q - v.pos) - v.heading), d.edge, d.edge >= 0 ? R.edges[d.edge].cls : -1,
                                d.edge >= 0 && R.edges[d.edge].oneway ? "one way" : "two ways") + red + "; " + d.why + "; touches "
                                + touch(v)
                                + (g.vehicles.contains {
                                    $0 !== v && dist($0.pos, v.pos) < v.hl + $0.hl && $0.contains(v.pos + v.fwd * v.hl, 0.3)
                                } ? ", a car at its nose" : ""))
                    }
                }
            })
    }
    /// does any wall reach further than it should? Every square metre of free ground is asked with the width of a person and of a car
    /// what was set right in the plan, how lively the streets are, how long the start takes
    static func hmend(_ t: Town) {
        let c = t.mended
        log(
            "plan set right: \(c.reduce(0) { $0 + $1.sunk }) houses lay under their pavement, \(c.reduce(0) { $0 + $1.seen }) yard sides seen from a street, \(c.reduce(0) { $0 + $1.bank }) corners of the bank too high (\(c.reduce(0) { $0 + $1.left }) left)"
        )
        log(
            "streets that posts close to cars: \(TownMend.shutAt.count): "
                + TownMend.shutAt.prefix(30).map { String(format: "%.0f,%.0f %.1f m", $0.0.x, $0.0.y, $0.1) }.joined(separator: "; "))
        for k in ["sunk", "slope", "guess", "yard", "bank"] {
            let a = c.flatMap(\.at).filter { $0.0 == k }.sorted { $0.2 > $1.2 }
            log(
                "   \(k) \(a.count): " + a.prefix(24).map { String(format: "%.0f,%.0f %.2f", $0.1.x, $0.1.y, $0.2) }.joined(separator: "; ")
            )
        }
        for (n, lo, hi) in [("sunk house", V2(895, 95), V2(935, 175)), ("Ferou", V2(1100, 690), V2(1140, 742))] {
            for h in t.planned(lo, hi) {
                log(
                    "   \(n) \(h.id) home \(h.home) base \(h.base) tall \(h.tall) flags \(h.more?.flags ?? -1): "
                        + zip(h.rings, h.sides).flatMap { r, q in
                            zip(r.indices, q).map { i, s -> String in
                                let a = TownMend.m(r[i]), b = TownMend.m(r[(i + 1) % r.count]), L = dist(a, b),
                                    out = L > 0.05 ? -perp((b - a) / L) : .zero, p = (a + b) / 2 + out * 0.6
                                return String(
                                    format: "%.0f,%.0f %@ %.1f m %@ %.2f", a.x, a.y, "\(s.kind)", L, t.what(p).map { "\($0)" } ?? "-",
                                    City.ground(p))
                            }
                        }.joined(separator: " | "))
            }
        }
        // no roof lies on the ground: the wall of every house stands clear of the pavement before it
        do {
            var n = 0, low = 0, at = Trouble()
            let all = t.planned(t.box.0, t.box.1)
            do {
                for h in all where h.home && h.id < TownRim.id && Monument.of(h) == nil {
                    for (r, s) in zip(h.rings, h.sides) {
                        for i in r.indices where s[i].kind == .street {
                            let a = TownMend.m(r[i]), b = TownMend.m(r[(i + 1) % r.count])
                            if dist(a, b) < 3 { continue }
                            let m = (a + b) / 2 - perp((b - a) / dist(a, b)) * 0.8
                            guard t.known(m) else { continue }
                            n += 1
                            let top = Float(h.base + h.tall) / 100
                            if top - City.ground(m) < 2.2 {
                                low += 1
                                at.add(m, String(format: "%.1f m", top - City.ground(m)))
                            }
                        }
                    }
                }
            }
            check(low * 200 < n, "walls of houses stand clear of the pavement: \(low) of \(n) street sides lower than 2.2 m " + at.text(12))
        }
        do {
            var k = [String: Int]()
            for q in t.tiles.values {
                let w = q.world
                for (i, g) in (w.chunks + w.details).enumerated() {
                    let r = (g.opaque.count + g.cut.count + g.blend.count) / 3
                    k["\(min(i, 5)) casts \(g.casts)", default: 0] += r
                }
            }
            log(
                "grounds: "
                    + TilePiece.made.sorted { $0.value > $1.value }.prefix(24).map { "\($0.key) \($0.value / 1000)k" }.joined(
                        separator: ", "))
            log(
                "triangles in \(t.tiles.count) squares: "
                    + k.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value / 1000)k" }.joined(separator: ", "))
        }
        log("start: " + t.parts.map { String(format: "%@ %.2f s", $0.0, $0.1) }.joined(separator: ", "))
        if let s = t.street {
            log("\(s.tables) tables outside \(s.houses) houses, \(s.boxes) boxes of booksellers")
            for (n, p) in [
                ("Saint-Germain", V2(1170, 287)), ("Saint-Germain east", V2(1330, 370)), ("Buci", V2(1399, 268)),
                ("Dauphine", V2(1541, 131)), ("Canettes", V2(1108, 470)), ("Dragon", V2(894, 333)), ("Odeon", V2(1473, 672)),
                ("Visconti", V2(1233, 43)), ("Ferou", V2(1129, 740)), ("Saint-Michel", V2(1866, 300))
            ] {
                log(
                    "   \(n): "
                        + [8, 11, 14, 17, 20, 22, 1].map {
                            "\($0) h \(s.crowd(p, wide: (t.graph.nearest(p, cars: true, reach: 1)).map { t.graph.edges[$0.0].cls >= 2 } ?? false, Float($0)))"
                        }.joined(separator: ", ") + String(format: ", lively %.2f", s.lively(p)))
            }
        }
    }
    static func hpush(_ t: Town) {
        begin()
        whole(t)
        bare()
        let (lo, hi) = t.box
        var n = 0, far = [0, 0], at = [Trouble(), Trouble()], top: (Float, V2) = (0, .zero), worst: [(Float, V2, V2)] = []
        var y = lo.y + 0.5
        while y < hi.y {
            var x = lo.x + 0.5
            while x < hi.x {
                let p = V2(x, y)
                x += 1
                guard t.known(p), let k = t.what(p), k != .house, k != .hedge, k != .water, k != .open else { continue }
                n += 1
                for (i, r) in [Float(0.34), 0.92].enumerated() {
                    if let z = g.city.resolve(p, r) {
                        let d = dist(z.0, p)
                        if d > r + 0.06 {
                            far[i] += 1
                            at[i].add(p, word(k) + " " + street(t, p))
                            if i == 0 && !worst.contains(where: { dist($0.1, p) < 12 }) { worst.append((d, p, z.0)) }
                            if d > top.0 { top = (d, p) }
                        }
                    }
                }
            }
            y += 1
        }
        log(
            "free ground: \(n) m2; moved by more than its own radius: a person on \(far[0]) m2, a car on \(far[1]) m2; most "
                + String(format: "%.2f m at %.1f, %.1f", top.0, top.1.x, top.1.y))
        for (k, w) in worst.sorted(by: { $0.0 > $1.0 }).prefix(14).enumerated() {
            log(
                String(
                    format: "   %d: %.2f m at %.1f, %.1f to %.1f, %.1f; border %@; ", k, w.0, w.1.x, w.1.y, w.2.x, w.2.y,
                    t.edge.back(w.1, 0.92) == nil ? "no" : "yes") + t.walls(w.1, 1.0))
        }
        log("   persons: " + at[0].text(10))
        log("   cars: " + at[1].text(10))
        check(far[0] * 10_000 < n && far[1] * 5000 < n, "walls push only what touches them")
    }

    struct Edge {
        let q: V2, u: V2, n: V2, what: String  // n points towards the playable side.
        let along: ClosedRange<Float>, height: ClosedRange<Float>

        // At a bend the line continues past the end of the wall.
        func crossed(_ a: V2, _ ya: Float, _ b: V2, _ yb: Float) -> Bool {
            let x = simd_dot(a - q, n), y = simd_dot(b - q, n)
            guard x >= 0, y < 0 else { return false }
            let t = x / (x - y)
            return along.contains(simd_dot(mix2(a, b, t) - q, u)) && height.contains(mix(ya, yb, t) + 0.3)
        }
    }
    /// every wall one could be on the wrong side of, looked at every few metres
    static func thins(_ t: Town, every: Float) -> [Edge] {
        var o: [Edge] = []
        for p in t.tiles.values {
            let b = V2(p.origin.x, p.origin.z)
            for w in p.ground.walls where w.thin && !w.low {
                let L = dist(w.a, w.b)
                if L < (t.file.wholeSixth ? 0.20 : 1.2) { continue }
                let u = (w.b - w.a) / L, m = perp(u)
                let k = max(1, Int(L / every))
                for i in 0..<k {
                    let q = b + mix2(w.a, w.b, (Float(i) + 0.5) / Float(k)), a = q + m * 0.7, c = q - m * 0.7, ka = t.what(a),
                        kc = t.what(c)
                    if t.inside(a) || t.inside(c) { continue }
                    func wet(_ k: Ground?) -> Bool { k == .water || k == .open }
                    let n: V2, what: String
                    if t.known(a) != t.known(c) && !wet(ka) && !wet(kc) {
                        n = t.known(a) ? m : -m
                        what = "rim"
                    } else if wet(ka) != wet(kc) {
                        n = wet(kc) ? m : -m
                        what = ka == .water || kc == .water ? "basin" : "river"
                    } else {
                        continue
                    }
                    let start = -dist(q, b + w.a)
                    o.append(Edge(q: q, u: u, n: n, what: what, along: start...(start + L), height: min(w.lo, w.top)...w.top))
                }
            }
        }
        return o
    }
    static func set(_ k: Kind, _ c: V2, _ h: Float) -> Vehicle {
        let v = g.spawnCar(k, 4, c, h)
        v.mission = true
        g.player.vehicle = v
        g.player.pos = c
        return v
    }
    static func fits(_ v: Vehicle) -> Bool {
        v.circles.allSatisfy {
            let c = v.pos + v.fwd * $0.0
            guard let z = g.city.resolve(c, $0.1) else { return true }
            return dist(z.0, c) < 0.03
        } && !g.city.insideBuilding(v.pos)
    }

    /// waits for the squares round a place: a test that jumps about is quicker than the loader, and where no square is there are no walls yet
    static func ready(_ t: Town, _ p: V2) {
        autoreleasepool {
            for q in [V2(-24, -24), V2(24, -24), V2(-24, 24), V2(24, 24)] where t.lay(p + q) != nil && !t.here(p + q) {
                t.arrive(p, whole: true)
                return
            }
        }
    }
    static func whole(_ t: Town) {
        t.loadSurvey()
        if t.rim?.outline != nil {
            check(t.ready.keys.allSatisfy { t.tiles[$0] != nil }, "all surveyed squares have collision ground")
        }
    }

    /// getting out of a car beside a fence, a parapet, a house
    static func hexit(_ t: Town) {
        var total = 0, through = 0, excluded = 0, stayed = 0
        begin()
        g.player.hp = 1e6
        g.fixedRain = 0
        whole(t)
        bare()
        let e = thins(t, every: 9)
        if t.file.wholeSixth { check(e.contains { $0.what == "basin" }, "basin rims included in exit tests") }
        log(
            "\(e.filter { $0.what == "rim" }.count) places along the fence round the district, \(e.filter { $0.what == "river" }.count) along the river"
        )
        // The first settling at the wall may have put the wheels under a bridge.
        func park(_ v: Vehicle) {
            v.y = City.ground(v.pos)
            v.land(g.city, g.wet)
            g.player.pos = v.pos
            g.player.y = v.y
        }
        func discard(_ v: Vehicle) {
            g.player.vehicle = nil
            v.swing?.shut()
            g.doors.removeAll { $0.v === v }
            g.removeCar(v)
        }
        func unsafe(_ v: Vehicle, _ p: V2) -> Bool {
            guard let y = t.tread(p, v.y) else { return true }
            return abs(y - v.y) > 1.2 || t.ray(v.pos, p, v.y + 0.3, y + 0.3) < 0.999
        }
        for kind in [Kind.hatch, .sport, .van, .scooter] {
            cut(kind)
            if kind != .scooter {
                check(CarDoor.of(kind, g.models) != nil && CarDoor.of(kind, g.models, -1) != nil, "both doors ready for \(kind)")
            }
            for what in (t.file.wholeSixth ? ["rim", "river", "basin"] : ["rim", "river"]) {
                for gap: Float in [0.02, 0.2, 0.35] {
                    var n = 0, bad = 0, outside = 0, refused = 0, at = Trouble()
                    for q in e where q.what == what {
                        for s: Float in [1, -1] {
                            let h = headingOf(q.u * s), v = set(kind, q.q, h), rad = v.circles.map(\.1).max()!
                            defer { discard(v) }
                            v.pos = q.q + q.n * (rad + gap)
                            guard fits(v), let k = t.what(v.pos),
                                [.road, .cross, .setts, .mixed, .walk, .square, .isle, .sand, .lawn, .sport].contains(k)
                            else { continue }
                            guard t.known(v.pos), t.ashore(v.pos) else {
                                outside += 1
                                continue
                            }
                            park(v)
                            g.exitCar()
                            if g.player.vehicle != nil { g.exitCar() }
                            guard g.player.vehicle == nil else {
                                refused += 1
                                continue
                            }
                            n += 1
                            let p = g.player.pos
                            if q.crossed(v.pos, v.y, p, g.player.y) || unsafe(v, p) {
                                bad += 1
                                at.add(p, word(t.what(p)) + (t.known(p) ? "" : ", unknown ground"))
                            }
                        }
                    }
                    check(
                        n > 0 && bad == 0,
                        "\(kind), " + String(format: "side %.2f m off the wall (%@): ", gap, what)
                            + "\(bad) of \(n) times one stands on the other side, \(outside) starts outside, \(refused) stayed in"
                            + (bad > 0 ? ": " + at.text(10) : ""))
                    total += n
                    through += bad
                    excluded += outside
                    stayed += refused
                }
            }
        }
        log("excluded \(excluded) unsurveyed starts and \(stayed) attempts where the driver stayed in")
        check(total > 0 && through == 0, "getting out beside a wall never leads through it: \(through) of \(total)")
        // Touch the wall at a flat angle at 12 m/s, brake, get out.
        for what in ["rim", "river"] {
            var d = RNG(5), n = 0, bad = 0, outside = 0, at = Trouble(), first: V2? = nil, h0: Float = 0
            for q in e.filter({ $0.what == what }) where n < 160 && d.f() < (what == "rim" ? 0.7 : 0.35) {
                for s: Float in [1, -1] {
                    ready(t, q.q)
                    let start = q.q + q.n * 3.2 - q.u * s * 6
                    let v = set(.hatch, start, headingOf(q.u * s))
                    defer { discard(v) }
                    guard fits(v), let k = t.what(start), TownLay.drive.contains(k) || k == .walk,
                        t.ray(start, q.q + q.n * 0.6, City.ground(start) + 0.4, City.ground(start) + 0.4) >= 0.999
                    else { continue }
                    guard t.known(start), t.ashore(start) else {
                        outside += 1
                        continue
                    }
                    let dir = norm(q.u * s - q.n * 0.42)
                    v.heading = headingOf(dir)
                    park(v)
                    v.vel = dir * 12
                    g.popT = 99
                    // Follow the actual level travelled. A parapet overhead cannot block a route along the quay.
                    var last = v.pos, height = v.y, cut = false
                    func step() {
                        g.popT = 99
                        if dist(v.pos, last) > 0.02 {
                            if q.crossed(last, height, v.pos, v.y) || t.ray(last, v.pos, height + 0.3, v.y + 0.3) < 0.999 {
                                cut = true
                            }
                            last = v.pos
                            height = v.y
                        }
                    }
                    sim(0.6, each: step)
                    sim(4, [1], until: { len(v.vel) < 1 }, each: step)
                    step()
                    g.exitCar()
                    if g.player.vehicle != nil { g.exitCar(force: true) }
                    n += 1
                    let p = g.player.pos
                    if q.crossed(v.pos, v.y, p, g.player.y) || unsafe(v, p)
                        || (cut && simd_dot(p - q.q, q.n) < 0 && dist(p, q.q) < 25)
                    {
                        bad += 1
                        at.add(p, word(t.what(p)))
                        log(
                            String(
                                format:
                                    "   wrong side: wall %.2f,%.2f outwards %.2f,%.2f; car %.2f,%.2f (y %.2f) heading %.2f; player %.2f,%.2f (y %.2f), ground at car %.2f, at player %.2f, ",
                                q.q.x, q.q.y, q.n.x, q.n.y, v.pos.x, v.pos.y, v.y, v.heading, p.x, p.y, g.player.y, City.ground(v.pos),
                                City.ground(p))
                                + "way out \(g.wayOut(v).map { "\($0)" } ?? "none"), free sight \(g.city.raycast(v.pos, p, y0: v.y + 0.3, y1: g.player.y + 0.3)), walls "
                                + t.walls(v.pos, 2.6))
                        if first == nil {
                            first = p
                            h0 = v.heading
                        }
                    }
                }
            }
            log("touching the wall at a flat angle (\(what)): \(outside) starts outside, \(bad) of \(n) on the other side " + at.text(10))
            check(n > 0 && bad == 0, "after touching the wall (\(what)) one gets out on this side: \(bad) of \(n)")
            // what then? run about for 40 s
            if let p = first {
                g.player.pos = p
                g.player.y = City.ground(p)
                g.input.shift = true
                var on = Tally(), far: Float = 0, low: Float = 99
                for k in 0..<8 {
                    g.yaw = h0 + Float(k) * .pi / 4
                    g.sinceMouse = 9
                    sim(
                        5, [13],
                        each: {
                            g.popT = 99
                            on.add(word(t.what(g.player.pos)) + (t.known(g.player.pos) ? "" : " (unknown)"))
                            far = max(far, dist(p, g.player.pos))
                            low = min(low, g.player.y)
                        })
                }
                g.input.shift = false
                log(
                    String(format: "   from %.1f, %.1f running 40 s in eight directions: up to %.0f m away, on ", p.x, p.y, far) + on.text
                        + String(format: "; street %.1f, lowest %.1f m, health %.0f", City.ground(p), low, g.player.hp))
            }
        }
    }

    /// straight at fences and parapets, at the pictures a second the game really makes
    static func hram(_ t: Town) {
        let only = ProcessInfo.processInfo.environment["RAM"]  // for one case alone: "scooter 22"
        var trace: [String] = [], shownTraces = 0, total = 0, through = 0, path: [V2] = [], openings = 0
        begin()
        g.player.hp = 1e6
        g.fixedRain = 0
        whole(t)
        bare()
        let all = thins(t, every: 14)
        func go(_ secs: Float, _ dt: Float, _ v: Vehicle) {
            var s: Float = 0
            while s < secs {
                autoreleasepool {
                    g.popT = 99
                    g.tick(dt)
                    s += dt
                    v.health = 100
                    path.append(v.pos)
                    if only != nil {
                        trace.append(
                            String(
                                format:
                                    "      %.3f s  %.2f,%.2f  y %.2f ground %.2f  speed %.1f  heading %.2f  lean %.2f pitch %.2f  %@ %@", s,
                                v.pos.x, v.pos.y, v.node.simdPosition.y, City.ground(v.pos), simd_length(v.vel), v.heading, v.lean,
                                v.c.pitch, v.fallen ? "down" : "up", g.player.vehicle === v ? "ridden" : "alone"))
                    }
                }
            }
        }
        for (kind, speeds) in [(Kind.sport, [Float(20), 35, 50]), (.hatch, [15, 30]), (.scooter, [12, 22, 32])] {
            for sp in speeds {
                if let w = only, w != "\(kind) \(Int(sp))" { continue }
                for (fps, dt) in [(60, Float(1) / 60), (30, Float(1) / 30)] {
                    var line = "\(kind) at \(Int(sp)) m/s, \(fps) pictures a second:"
                    for what in ["rim", "river"] {
                        var n = 0, bad = 0, at = Trouble()
                        for q in all where q.what == what {
                            let back: Float = 9
                            for a: Float in [0, 0.5] {
                                let dir = norm(-q.n + q.u * a), s = q.q - dir * back
                                ready(t, q.q)
                                trace = []
                                path = [s]
                                let v = set(kind, s, headingOf(dir))
                                if !fits(v) || !(t.what(s).map { TownLay.drive.contains($0) || $0 == .walk || $0 == .square } ?? false)
                                    || !t.known(s)
                                    || g.city.raycast(s, q.q - dir * 0.5, y0: City.ground(s) + 0.4, y1: City.ground(s) + 0.4) < 0.999
                                {
                                    g.player.vehicle = nil
                                    g.removeCar(v)
                                    continue
                                }
                                v.vel = dir * sp
                                go(back / sp + 0.35, dt, v)
                                n += 1
                                let p = v.pos
                                if simd_dot(p - q.q, q.n) < -0.05 && abs(simd_dot(p - q.q, q.u)) < 12
                                    && (what == "rim" ? !t.known(p) : (t.what(p) == .water || t.what(p) == .open))
                                {
                                    // Beside its end, where a stair or a ramp goes down to the quay, everybody may pass.
                                    func side(_ x: V2) -> Float { simd_dot(x - q.q, q.n) }
                                    if let i = path.indices.dropFirst().last(where: { side(path[$0 - 1]) >= 0 && side(path[$0]) < 0 }) {
                                        let k = side(path[i - 1]) / (side(path[i - 1]) - side(path[i])), x = mix2(path[i - 1], path[i], k)
                                        let y = City.ground(x + q.n * 0.8) + 0.4
                                        if g.city.raycast(x + q.n * 0.8, x - q.n * 0.8, y0: y, y1: y) > 0.999 {
                                            openings += 1
                                            g.player.vehicle = nil
                                            g.removeCar(v)
                                            continue
                                        }
                                    }
                                    bad += 1
                                    at.add(p, word(t.what(p)))
                                    if only != nil && shownTraces < 6 && simd_dot(p - q.q, q.n) < -1 {
                                        shownTraces += 1
                                        trace.forEach { log($0) }
                                    }
                                    if only != nil {
                                        log(
                                            String(
                                                format:
                                                    "   %@ through: %.2f m behind the line, %.1f m along, at %.1f,%.1f, %.2f above the ground there, speed %.1f, rider %@",
                                                what, -simd_dot(p - q.q, q.n), simd_dot(p - q.q, q.u), p.x, p.y,
                                                v.node.simdPosition.y - City.ground(p), simd_length(v.vel),
                                                g.player.vehicle == nil ? "thrown off" : "on it"))
                                    }
                                }
                                if g.player.vehicle != nil { g.player.vehicle = nil }
                                g.removeCar(v)
                            }
                        }
                        total += n
                        through += bad
                        line += " \(what) \(bad) of \(n) through" + (bad > 0 ? " (" + at.text(4) + ")" : "") + ";"
                    }
                    log(line)
                }
            }
        }
        log("\(openings) went down by an opening beside the parapet")
        check(through == 0, "nothing drives through fence or parapet: \(through) of \(total)")
    }

    /// what the plan promises against what one bumps into, over the whole district
    static func hstatic(_ t: Town) {
        begin()
        whole(t)
        bare()
        let R = g.city.roads
        // lanes in which something solid stands
        var n = 0, bad = 0, at = Trouble(), why: [Int: String] = [:]
        for i in R.edges.indices where !R.edges[i].dead {
            let e = R.edges[i], L = R.edgeLen(i)
            if t.graph.level[e.a] < 0 || t.graph.level[e.b] < 0 { continue }
            for from in e.oneway ? [e.a] : [e.a, e.b] {
                for lane in Driver.offs(e).indices {
                    var s: Float = 0.5
                    while s < L {
                        let q = Driver.lanePoint(g.city, i, from: from, s, lane)
                        n += 1
                        if let z = g.city.resolve(q, 0.86), dist(z.0, q) > 0.12 {
                            bad += 1
                            at.add(q, e.name + (e.oneway ? "" : ", two ways"))
                            let k = City.key(q, 20)
                            if why[k] == nil {
                                why[k] =
                                    String(format: "%.1f,%.1f pushed %.2f m; on %@; ", q.x, q.y, dist(z.0, q), word(t.what(q)))
                                    + t.walls(q, 1.0)
                            }
                        }
                        s += 1
                    }
                }
            }
        }
        log("lanes with something solid within 0.86 m of their middle: \(bad) of \(n) m, in \(at.n.count) places: " + at.text(20))
        for (k, _) in at.n.sorted(by: { $0.value.1 > $1.value.1 }).prefix(14) { log("      " + (why[k] ?? "")) }
        // paths of the plan a player cannot walk
        var pn = 0, pb = 0, pat = Trouble(), pw: [Int: String] = [:], by = Tally()
        let S = t.file.stops
        for p in t.file.paths {
            let a0 = S[p.a], b0 = S[p.b]
            if a0.level < 0 || b0.level < 0 || p.flags & (PlanPath.gate | PlanPath.yard) != 0 { continue }
            let a = V2(Float(Double(a0.p.x) / 1000), Float(Double(a0.p.y) / 1000)),
                b = V2(Float(Double(b0.p.x) / 1000), Float(Double(b0.p.y) / 1000))
            if !t.known(a) || !t.known(b) || dist(a, b) < 0.3 { continue }
            pn += 1
            if g.city.raycast(a, b, y0: City.ground(a) + 0.35, y1: City.ground(b) + 0.35) < 0.999 {
                pb += 1
                let m = (a + b) * 0.5,
                    kind = p.flags & PlanPath.door != 0 ? "to a door" : (p.flags & PlanPath.crossing != 0 ? "crossing" : "pavement")
                by.add(kind)
                if kind != "to a door" {
                    pat.add(m, kind)
                    pw[City.key(m, 20)] = String(format: "%.1f,%.1f to %.1f,%.1f (%@)", a.x, a.y, b.x, b.y, kind)
                }
            }
        }
        log("ways for walkers of the plan with a wall or fence across: \(pb) of \(pn) (" + by.text + "): " + pat.text(20))
        for (k, _) in pat.n.sorted(by: { $0.value.1 > $1.value.1 }).prefix(10) { log("      " + (pw[k] ?? "")) }
        // house walls one can walk through; things one can walk through
        var hn = 0, hb = 0, hat = Trouble(), things = Tally(), pass = Tally(), pasAt: [String: Trouble] = [:]
        for (x, z) in t.file.places {
            guard let q = t.file.tile(x, z) else { continue }
            for h in q.houses where h.home {
                for (j, r) in h.rings.enumerated() {
                    for i in r.indices where h.sides[j][i].kind != .party {
                        let a = V2(Float(Double(r[i].x) / 1000), Float(Double(r[i].y) / 1000)), b0 = r[(i + 1) % r.count],
                            b = V2(Float(Double(b0.x) / 1000), Float(Double(b0.y) / 1000)), L = dist(a, b)
                        if L < 1.5 { continue }
                        let o = -perp(norm(b - a)), m = max(1, Int(L / 3))
                        for k in 0..<m {
                            let p = mix2(a, b, (Float(k) + 0.5) / Float(m)), out = p + o * 0.7
                            if t.what(out) == .house || t.what(p - o * 0.5) != .house { continue }
                            hn += 1
                            let y = City.ground(out) + 0.5
                            if g.city.raycast(out, p - o * 0.7, y0: y, y1: y) >= 0.999 {
                                hb += 1
                                hat.add(p, street(t, p))
                            }
                        }
                    }
                }
            }
            for i in q.items where i.level >= 0 && !t.skip.contains(i.id) {
                let p = V2(Float(Double(i.p.x) / 1000), Float(Double(i.p.y) / 1000))
                if !t.known(p) || i.kind == .slot { continue }
                let k = "\(i.kind) \(i.sort)"
                things.add(k)
                if g.city.resolve(p, 0.25) == nil {
                    pass.add(k)
                    pasAt[k, default: Trouble()].add(p, street(t, p))
                }
            }
        }
        log("outer walls of houses one can walk through: \(hb) of \(hn) looks: " + hat.text(16))
        log("things of the plan: " + things.text)
        log("   of these one can walk through: " + pass.text)
        for (k, v) in pasAt.sorted(by: { pass.n[$0.key]! > pass.n[$1.key]! }).prefix(12) { log("      \(k): " + v.text(3)) }
        // gaps in the fence round the district
        let (lo, hi) = t.box
        var gaps = Trouble(), len: Float = 0, gapN = 0
        let st: Float = 0.5
        var y = lo.y + 2
        while y < hi.y - 2 {
            var x = lo.x + 2
            while x < hi.x - 2 {
                let p = V2(x, y)
                if t.known(p) {
                    for d in [V2(st, 0), V2(0, st), V2(-st, 0), V2(0, -st)] where !t.known(p + d) {
                        len += st
                        let a = p - norm(d) * 0.4, b = p + d + norm(d) * 0.6
                        if t.inside(a) || t.inside(b) || t.what(b) == .water || t.what(a) == .water || t.what(a) == .open
                            || t.what(b) == .open || !t.known(a) || t.known(b)
                        {
                            continue
                        }
                        let e = City.ground(p) + 0.4
                        if g.city.raycast(a, b, y0: e, y1: e) >= 0.999 {
                            gapN += 1
                            gaps.add(p, word(t.what(a)) + " to " + word(t.what(b)) + " " + street(t, p))
                        }
                    }
                }
                x += st
            }
            y += st
        }
        log(String(format: "border of the known ground: about %.0f m; without a wall in %d looks: ", len, gapN) + gaps.text(16))
        // slots standing on pavements or across lanes, cars parked in houses
        var ps = Tally(), sat = Trouble()
        for s in g.city.slots {
            let k = word(t.what(s.p))
            ps.add(k)
            if t.inside(s.p) { sat.add(s.p, "in a house") }
        }
        log("parking places stand on: " + ps.text + "; " + sat.text())
    }

    static func hrespawn(_ t: Town) {
        begin()
        let q = spots(t, 220, 77, 30)
        var n = 0, out = 0, house = 0, solid = 0, at = Trouble(), kinds = Tally(), far: [Float] = [], late = 0
        whole(t)
        for p in q {
            t.arrive(p)
            g.player.pos = p
            g.overKind = 1
            g.respawn()
            let e = g.player.pos
            n += 1
            far.append(dist(p, e))
            let k = t.what(e)
            kinds.add(word(k))
            if !t.known(e) {
                out += 1
                at.add(e, "outside, from " + String(format: "%.0f,%.0f", p.x, p.y))
            }
            if t.inside(e) {
                house += 1
                at.add(e, "in a house")
            }
            if let z = g.city.resolve(e, 0.3), dist(z.0, e) > 0.3 {
                solid += 1
                at.add(e, "inside something solid")
            }
            if k == nil { late += 1 }
        }
        far.sort()
        log(
            "after dying at \(n) places: outside the district \(out), in a house \(house), stuck in something \(solid), nothing underfoot \(late); on "
                + kinds.text + String(format: "; middle %.0f m away, farthest %.0f; ", far[far.count / 2], far.last!) + at.text(16))
        check(
            out + house + solid + late == 0,
            "one always wakes up on free ground inside the district: \(out + house + solid + late) of \(n) not")
        // ten deaths in a row from the start: where does it lead?
        g.player.pos = g.walkSpot(t.start)
        var s = "ten times in a row from the start: "
        for _ in 0..<10 {
            g.overKind = 1
            g.respawn()
            s += String(format: "%.0f,%.0f%@ ", g.player.pos.x, g.player.pos.y, t.known(g.player.pos) ? "" : " (outside)")
        }
        log(s)
    }

    static func hsave(_ t: Town) {
        begin()
        let keep = Game.saveOverride
        Game.saveOverride = URL(fileURLWithPath: out + "/save-hunt/save.json")
        defer {
            Game.saveOverride = keep
            g.testing = true
        }
        let P = g.player
        if let jobs = g.errands {
            jobs.progress.welcome.stage = 5
            jobs.progress.found = [1, 3]
            jobs.progress.completed = 7
            jobs.progress.recent = [["15 Rue Saint-Sulpice"]]
        }
        // places to save at: street, bridge, courtyard, river bank, in a car, outside the fence, at night
        var bank: V2? = nil
        whole(t)
        let (a, b) = t.box
        var y = a.y
        while y < b.y && bank == nil {
            var x = a.x + 300
            while x < b.x {
                let p = V2(x, y)
                if t.known(p), let (l, q) = t.lay(p),
                    l.what(q) == .quay || (l.what(q) == .open && l.low.find(q).map { l.low.kind[$0] } == .quay)
                {
                    bank = p
                    break
                }
                x += 3
            }
            y += 3
        }
        var list: [(String, V2, Float)] = [
            ("street", g.walkSpot(V2(1311, 420)), 22.5), ("bridge", V2(1680, -110), 6.2), ("quay", V2(1600, 10), 17.5)
        ]
        if let q = bank { list.append(("river bank", q, 20)) }
        for (n, p, h) in list {
            t.arrive(p, whole: true)
            P.pos = p
            P.y = City.ground(p)
            g.sky.hour = h
            P.money = 777
            P.hp = 40
            g.testing = false
            g.save()
            g.errands?.reset(TownProgress())
            P.pos = V2(1000, 0)
            g.sky.hour = 3
            P.money = 1
            P.hp = 100
            g.load()
            g.testing = true
            g.mode = .menu
            g.input.hit("return")
            g.tick(1 / 60)
            g.missions.cooldown = 9999
            sim(0.5)
            log(
                String(
                    format:
                        "saved at %@ %.1f, %.1f at %.1f h, height %.1f; opened again at %.1f, %.1f (%.1f m away), %.1f h, height %.1f, money %d, health %.0f, on %@",
                    n, p.x, p.y, h, City.ground(p), P.pos.x, P.pos.y, dist(p, P.pos), g.sky.hour, P.y, P.money, P.hp, word(t.what(P.pos))))
            if let progress = g.errands?.progress {
                check(
                    progress.found == [1, 3] && progress.recent == [["15 Rue Saint-Sulpice"]] && progress.completed == 7
                        && progress.welcome.finished, "Discoveries, deliveries and welcome survive a restart")
            }
            check(abs(g.sky.hour - h) < 0.3, "the hour of the saved game comes back")
            check(dist(P.pos, p) < 25 && P.money == 777, "place and money come back")
        }
        /// saves at p and opens the game again; how far away that is
        func reopen(_ p: V2, _ h: Float) -> Float {
            t.arrive(p, whole: true)
            P.pos = p
            P.y = City.ground(p)
            g.sky.hour = h
            g.testing = false
            g.save()
            P.pos = V2(1000, 0)
            g.load()
            g.testing = true
            g.mode = .menu
            g.input.hit("return")
            g.tick(1 / 60)
            return dist(P.pos, p)
        }
        // as close to a wall as one can walk
        let open = g.walkSpot(V2(1311, 420))
        t.arrive(open, whole: true)
        var leaning = 0, far: Float = 0
        for i in 0..<16 {
            t.arrive(open, whole: true)
            let d = headingVec(Float(i) * .pi / 8)
            guard let s = (1...80).first(where: { g.city.resolve(open + d * Float($0) * 0.1, 0.34, y: City.ground(open)) != nil }) else {
                continue
            }
            let p = open + d * (Float(s) - 1) * 0.1
            guard t.what(p) == .walk || t.what(p) == .square else { continue }
            leaning += 1
            far = max(far, reopen(p, 14))
        }
        check(leaning > 2 && far < 0.5, String(format: "saved against a wall in %d places: opened at most %.2f m away", leaning, far))
        if t.file.wholeSixth {
            // The strollers leave at night, but the gates stay open.
            for h: Float in [14, 23] {
                let far = reopen(V2(1354, 1105), h)
                check(far < 0.5, String(format: "saved in the garden at %.0f h: opened %.2f m away, on %@", h, far, word(t.what(P.pos))))
            }
        }
        // in a car
        let q = g.roadSpot(V2(1311, 420))
        t.arrive(q.0, whole: true)
        let v = set(.sport, q.0, q.1)
        sim(0.2)
        g.testing = false
        g.save()
        g.testing = true
        g.player.vehicle = nil
        g.removeCar(v)
        g.testing = false
        g.load()
        g.testing = true
        g.mode = .menu
        g.input.hit("return")
        g.tick(1 / 60)
        log(String(format: "saved in a car: on foot %.1f m from there, on %@", dist(P.pos, q.0), word(t.what(P.pos))))
        // new game from the pause
        g.mode = .play
        g.missions.cooldown = 9999
        put(g.walkSpot(V2(1700, 650)), 0)
        g.mode = .paused
        g.input.hit("n")
        g.tick(1 / 60)
        check(g.mode == .paused && g.saving.confirming, "new game waits for confirmation")
        g.input.hit("n")
        g.tick(1 / 60)
        if let progress = g.errands?.progress {
            check(progress.found.isEmpty && progress.recent.isEmpty && !progress.welcome.finished, "New game clears town progress")
        }
        check(g.mode == .play && P.money == 80, "the second N starts a new game")
        log(
            String(
                format: "new game: at %.0f, %.0f (start %.0f, %.0f), money %d, %.1f h", P.pos.x, P.pos.y, t.start.x, t.start.y, P.money,
                g.sky.hour))
        if t.file.wholeSixth {
            reopenExamples(t)
            awkward(t)
        }
    }

    private static func reopenExamples(_ t: Town) {
        let language = french, oldReport = g.page.previousReport
        defer {
            french = language
            g.page.previousReport = oldReport
        }
        do {
            // A second copy from this map would win against an example from the smaller one.
            try? FileManager.default.removeItem(at: TownSaving.previous(Game.saveURL))
            for (i, json) in examples.enumerated() {
                try Data(json.utf8).write(to: Game.saveURL)
                g.load()
                g.mode = .menu
                g.input.hit("return")
                g.tick(1 / 60)
                let p = g.player
                check(
                    p.money == [118, 219, 320][i] && t.ashore(p.pos) && g.city.resolve(p.pos, 0.34, y: p.y) == nil,
                    "legacy example \(i) opens on clear ground")
                let from = p.pos
                sim(0.85, [13])
                check(dist(from, p.pos) > 0.5, "can walk away from example \(i)")
            }
            let url = Game.saveURL
            try Data(examples[2].utf8).write(to: TownSaving.previous(url))
            try Data().write(to: url)
            g.mode = .menu
            g.load()
            check(g.saving.recovery == .previous && g.player.money == 320, "recover a damaged save")
            g.page.previousReport = url.deletingLastPathComponent().appendingPathComponent("Paname-report.txt")
            for (name, fr) in [("fr", true), ("en", false)] {
                french = fr
                shot("save_recovered_\(name)")
            }
        } catch { check(false, "reopening the three saves: \(error)") }
    }

    private static func awkward(_ t: Town) {
        guard let walk = t.walk, let jobs = g.errands, let door = jobs.district.doors.first else {
            return check(false, "Paris pavements and doors loaded")
        }
        let player = g.player, hour = g.sky.hour
        defer {
            g.freeAfter = 0
            g.sky.hour = hour
        }
        // Use the plan itself to locate the two levels, islands and gate corners.
        func ground(_ kind: Ground, near anchor: V2, lower: Bool = false) -> V2? {
            var best: V2?, distance = Float.infinity
            for tile in t.lays.values {
                let layer = lower ? tile.low : tile.top
                let offset = V2(Float(tile.x), Float(tile.z)) * 256
                for i in layer.kind.indices where layer.kind[i] == kind {
                    let centre = (layer.p(i, 0) + layer.p(i, 1) + layer.p(i, 2)) / 3
                    let p = centre + offset, d = dist(p, anchor)
                    guard d < distance, (lower || t.known(p)) else { continue }
                    best = p
                    distance = d
                }
            }
            return best
        }
        var garden: V2?, gate: V2?
        for e in t.file.paths where e.flags & PlanPath.gate != 0 {
            let a = walk.p[e.a], b = walk.p[e.b]
            if e.flags == PlanPath.gate | PlanPath.yard && e.wide == 220 && dist(a, b) < 1 && a.y < 1325 {
                let p = b + norm(b - a) * 3
                if garden == nil || dist(p, V2(1344, 1295)) < dist(garden!, V2(1344, 1295)) { garden = p }
            } else if t.what(a) == .yard || t.what(b) == .yard {
                let p = t.what(a) == .yard ? a : b
                if gate == nil || dist(p, t.start) < dist(gate!, t.start) { gate = p + perp(norm(b - a)) * 0.6 }
            }
        }
        let river = V2(1575, -70)
        let bridge = t.bridges.filter { !$0.iron }.min { dist($0.a, river) < dist($1.a, river) }
        let steps = ground(.stairs, near: river, lower: true) ?? ground(.stairs, near: river)
        let garage = jobs.district.garage
        let places: [(String, V2?)] = [
            ("parked", door.p + door.out * 0.18), ("stairs", steps), ("garden", garden),
            ("island", ground(.isle, near: t.start)), ("gate", gate), ("bridge", bridge.map { $0.a + $0.d * ($0.long / 2) }),
            ("bank", ground(.quay, near: river, lower: true)), ("garage", garage?.p),
            ("crossing", ground(.cross, near: t.start)), ("car", g.roadSpot(t.start).0)
        ]
        g.heat = 0
        g.sky.hour = 23
        player.hp = 100
        bare()
        g.mode = .paused
        let before = player.pos
        g.heat = 1
        g.input.hit("free")
        g.tick(1 / 60)
        check(g.freeIssue == .wanted && player.pos == before && g.mode == .paused, "police prevent escape")
        let language = french
        for (name, fr) in [("fr", true), ("en", false)] {
            french = fr
            shot("save_wanted_\(name)")
        }
        french = language
        g.heat = 0
        player.pos = t.box.0 - 1000
        check(g.freeMe() == .blocked && g.freeAfter == 0, "no pavement within reach")
        for (i, entry) in places.enumerated() {
            let name = entry.0
            guard let start = entry.1 else {
                check(false, "missing surveyed fixture \(name)")
                continue
            }
            t.arrive(start)
            player.pos = start
            player.y = (name == "bank" || name == "stairs") ? t.bed(start) ?? t.height(start) : t.stand(start, .infinity)
            if name == "parked" {
                for sign: Float in [-1, 1] {
                    let axis = perp(door.out)
                    let car = g.spawnCar(.hatch, 1, door.p + door.out * 1.1 + axis * (sign * 2.35), headingOf(axis))
                    car.vel = .zero
                }
            }
            let ride = name == "car" ? set(.sedan, start, 0) : nil
            ride?.vel = headingVec(ride?.heading ?? 0) * 25
            g.mode = .paused
            g.freeAfter = 0
            let money = player.money, hp = player.hp
            g.input.hit("free")
            g.tick(1 / 60)
            let q = player.pos, y = player.y, d = dist(q, start)
            log("Free me \(name) from \(start) to \(q), \(d) m")
            check(g.mode == .play && player.vehicle == nil && player.onGround && money == player.money && hp == player.hp, name)
            check(
                d <= 60 && (t.what(q) == .walk || t.what(q) == .square) && t.ashore(q)
                    && abs(t.stand(q, .infinity) - y) < 0.2 && !t.inside(q) && g.city.resolve(q, 0.34, y: y) == nil
                    && !g.vehicles.contains(where: { $0.contains(q, 0.34) && abs($0.y - y) < 2 }), "free pavement at \(name)")
            if name == "garden" {
                let edge = walk.nearest(q)
                check(edge.map { !walk.garden($0.a, $0.b) } == true, "outside the closed garden")
            }
            check(g.freeAfter > 0 && g.freeMe(now: g.freeAfter - 0.01) == .wait && player.pos == q, "cooldown at \(name)")
            let heading = headingVec(player.heading)
            if let ride { check(len(ride.vel) < 0.1 && player.downT <= 0, "the car she left stands still") }
            shot("free_\(name)")
            sim(0.85, [13], each: { g.popT = 99 })
            check(simd_dot(player.pos - q, heading) > 0.5 && t.ashore(player.pos), "walk straight out of \(name)")
            if player.vehicle != nil { g.exitCar(force: true) }
            bare()
        }
    }

    /// where the officers go who should arrest somebody at a place
    static func hcop(_ t: Town, _ p: V2) {
        begin()
        let P = g.player
        P.hp = 100
        put(g.walkSpot(p), 0)
        sim(2)
        g.crime(10, P.pos)
        let t0 = g.time
        log(String(format: "player at %.1f, %.1f", P.pos.x, P.pos.y))
        for _ in 0..<15 {
            sim(5, until: { P.gone }, each: { if g.heat < 6 { g.heat = 10 } })
            log(
                String(format: "%3.0f s: ", g.time - t0)
                    + g.vehicles.filter { $0.kind == .police && $0.siren }.map {
                        String(format: "car %.0f,%.0f %.1f m/s%@", $0.pos.x, $0.pos.y, len($0.vel), $0.driver == nil ? " empty" : "")
                    }.joined(separator: " | ") + " ; "
                    + g.peds.filter { $0.role == .cop && !$0.out }.map { o in
                        String(format: "officer %.1f,%.1f %.1f m/s way ", o.pos.x, o.pos.y, o.speed)
                            + o.navPath.prefix(4).map { String(format: "%.0f,%.0f", $0.x, $0.y) }.joined(separator: " ")
                    }.joined(separator: " | "))
            if P.gone {
                log("arrested")
                return
            }
        }
    }

    private static func near4(_ p: V2) -> Int { g.vehicles.filter { dist($0.pos, p) < 4 }.count }
    private static func q0(_ p: Ped) -> V2 { p.pos }
    static func hpolice(_ t: Town) {
        begin()
        let P = g.player,
            q = [
                V2(1311, 420), V2(1233, 43), V2(1871, 288), V2(1465, 720), V2(1690, -110), V2(870, 640), V2(1100, 590), V2(1650, 330),
                V2(950, -120), V2(1750, 600)
            ]
        // CHASE=3 runs only that chase and tells where everybody is
        let only = ProcessInfo.processInfo.environment["CHASE"].flatMap { Int($0) }
        var got = 0, cars = 0, offs = Tally(), wrong = 0, looks = 0, houses = 0, at = Trouble()
        for p in q where only == nil {
            g.vehicles.filter { $0.kind == .police }.forEach { g.removeCar($0) }
            g.peds.filter { $0.role == .cop }.forEach { $0.out = true }
            g.heat = 0
            g.copTimer = 0
            P.hp = 100
            put(g.walkSpot(p), 0)
            sim(2)
            g.crime(10, P.pos)
            let t0 = g.time
            var first: Float = -1, near: Float = 1e9, foot: Float = -1, most = 0
            sim(
                75, until: { P.gone },
                each: {
                    let c = g.vehicles.filter { $0.kind == .police && $0.siren }
                    most = max(most, c.count)
                    if first < 0 && !c.isEmpty { first = g.time - t0 }
                    for v in c {
                        near = min(near, dist(v.pos, P.pos))
                        if v.driver != nil && len(v.vel) > 2 {
                            looks += 1
                            let k = t.what(v.pos)
                            if !(k.map { driven.contains($0) } ?? false) { offs.add(word(k)) }
                            if within(t, v) {
                                houses += 1
                                at.add(v.pos, "police in a house")
                            }
                        }
                    }
                    if foot < 0 && g.peds.contains(where: { $0.role == .cop && !$0.out }) { foot = g.time - t0 }
                    if g.heat < 6 { g.heat = 10 }
                    let T = Int((g.time - t0) * 60)
                    if ProcessInfo.processInfo.environment["COPS"] != nil, T % 600 == 599 {
                        let l = g.peds.filter { $0.role == .cop && !$0.out }.sorted { dist($0.pos, P.pos) < dist($1.pos, P.pos) }.prefix(3)
                        log(
                            String(format: "      %.0f s, heat %.0f, player %.1f,%.1f y %.1f: ", g.time - t0, g.heat, P.pos.x, P.pos.y, P.y)
                                + l.map {
                                    String(format: "%.1f m away at %.1f,%.1f y %.1f, ", dist($0.pos, P.pos), $0.pos.x, $0.pos.y, $0.y)
                                        + "\($0.state) hp \(Int($0.hp)) sees \(g.city.raycast($0.pos, P.pos, y0: $0.y + 1.5, y1: P.y + 1.5) > 0.99) flat \(g.city.raycast($0.pos, P.pos)) speed \($0.speed) heading \($0.heading) path \($0.navPath.prefix(3).map { q in String(format: "%.1f,%.1f", q.x, q.y) }) detour \(g.detour($0.pos, norm(($0.navPath.first ?? P.pos) - $0.pos), $0.y)) wants \(norm(($0.navPath.first ?? P.pos) - $0.pos)) pushed \(g.city.resolve($0.pos + headingVec($0.heading) * 0.05, 0.32, y: $0.y).map { "\($0.0)" } ?? "no") walls \(t.walls($0.pos, 1.2)) cars \(near4(q0($0)))"
                                }.joined(separator: " | ") + "; cars \(c.count): "
                                + c.map {
                                    String(format: "%.0f m %.1f m/s", dist($0.pos, P.pos), len($0.vel)) + ($0.driver == nil ? " empty" : "")
                                }.joined(separator: ", "))
                    }
                })
            let ok = P.gone && g.overKind == 0
            if ok { got += 1 }
            if most > 0 { cars += 1 }
            log(
                String(
                    format:
                        "crime at %.0f, %.0f (%@): first police car after %.1f s, nearest %.0f m, officer on foot after %.1f s, %@ after %.0f s",
                    p.x, p.y, street(t, p), first, near, foot, ok ? "arrested" : (P.gone ? "dead" : "NOT arrested"), g.time - t0))
            g.heat = 0
            sim(6, until: { !P.gone })
        }
        if only == nil {
            check(cars >= 9, "police comes: \(cars) of \(q.count) places")
            check(got >= 7, "arrests: \(got) of \(q.count)")
            check(offs.sum * 10 < looks, "police cars keep to the roadway: beside it in \(offs.sum) of \(looks) looks")
        }
        log("police cars off the roadway in \(offs.sum) of \(looks) looks (" + offs.text + "), in a house \(houses) " + at.text(6))
        _ = wrong
        wrong = 0
        var all: [Int] = []
        let places = [
            V2(1250, 312), V2(1500, 150), V2(1880, 330), V2(1000, -240), V2(1465, 720), V2(868, 640), V2(400, 1220), V2(1310, 1100),
            V2(771, 942), V2(1640, -100)
        ]
        for (n, p) in places.enumerated() where only == nil || only == n {
            g.rng = RNG(UInt64(n * 77 + 5))
            g.vehicles.filter { $0.kind == .police }.forEach { g.removeCar($0) }
            g.peds.filter { $0.role == .cop }.forEach { $0.out = true }
            g.heat = 0
            g.copTimer = 0
            P.hp = 1e5
            put(g.walkSpot(p), 0)
            // Traffic may stand right against the door. Then a few metres further on.
            for off in [V2.zero, V2(14, 0), V2(0, 14), V2(-14, 0)] where P.vehicle == nil { drop(.sport, p + off) }
            g.heat = 60
            guard let v = P.vehicle else {
                check(false, "no car at \(p)")
                continue
            }
            let bot = Driver(.flee, seed: 5)
            if let e = g.city.roads.nearestEdge(v.pos) { bot.start(g.city, e.0, to: g.city.roads.edges[e.0].b, lane: 0) }
            bot.limit = 23
            var hit = 0, tot = 0, most = 0, way: Float = 0, last = v.pos
            sim(
                30, until: { P.gone },
                each: {
                    v.health = 100
                    if P.vehicle === v {
                        bot.drive(v, g, 1 / 60)
                        botKeys(v)
                    }
                    var near: Float = 1e9, c = 0
                    for o in g.vehicles where o.kind == .police && o.siren {
                        near = min(near, dist(o.pos, v.pos))
                        c += 1
                    }
                    most = max(most, c)
                    if only != nil && tot % 120 == 0 {
                        log(
                            String(format: "%3d s car %.0f,%.0f %.0f m/s; ", tot / 60, v.pos.x, v.pos.y, len(v.vel))
                                + g.vehicles.filter { $0.kind == .police && $0.siren }.map { o in
                                    let w = g.city.roads.route(o.pos, v.pos)
                                    return String(
                                        format: "#%d %.0f,%.0f %.0f m, road %.0f, %.0f m/s%@", o.id, o.pos.x, o.pos.y, dist(o.pos, v.pos),
                                        zip(w, w.dropFirst()).reduce(Float(0)) { $0 + dist($1.0, $1.1) }, len(o.vel),
                                        o.driver == nil ? " empty" : "")
                                }.joined(separator: " | "))
                    }
                    tot += 1
                    if near < 60 { hit += 1 }
                    way += dist(v.pos, last)
                    last = v.pos
                })
            for k in [UInt16(13), 1, 0, 2, 49] { g.input.key(k, false) }
            g.input.lx = 0
            g.input.rt = 0
            g.input.lt = 0
            all.append(hit * 100 / max(tot, 1))
            log(
                String(
                    format: "chase from %.0f, %.0f: %.0f m driven, police within 60 m %d %% of the time, up to %d cars", p.x, p.y, way,
                    all.last!, most))
            g.heat = 0
            if P.vehicle != nil { g.exitCar(force: true) }
            g.removeCar(v)
            sim(6, until: { !P.gone })
        }
        let m = all.reduce(0, +) / max(all.count, 1)
        if only != nil { return }
        check(m > 30, "police keep up on average: \(all) mean \(m)%")
        check(
            all.filter { $0 < 8 }.count < 4,
            "police reach nearly everybody who drives off: \(all.filter { $0 < 8 }.count) of \(all.count) got away unchased")
    }

    /// the same crossing for minutes: does traffic lock up?
    static func hlong(_ t: Town, _ secs: Float) {
        begin()
        g.player.hp = 1e6
        g.fixedRain = 0
        for p in [V2(1565, 480), V2(1427, -133), V2(1468, 465), V2(1240, 640), V2(1780, 60), V2(880, 330)] {
            put(g.walkSpot(p), 0)
            var still: [Int: Float] = [:], jam = Trouble(), line = "", parts: [Float] = [], s: Float = 0, n = 0, next: Float = 30,
                tt: Float = 0, longest: Float = 0, down = 0, hurt = Set<Int>(), where0 = V2(0, 0), who = ""
            sim(
                secs,
                each: {
                    tt += 1 / 60
                    if Int(tt * 60) % 30 != 0 { return }
                    for v in g.vehicles where v.driver?.mode == .cruise {
                        n += 1
                        let q = len(v.vel)
                        s += q
                        if v.health < 97 { hurt.insert(v.id) }
                        if q < 0.4 {
                            still[v.id, default: 0] += 0.5
                            if still[v.id]! > longest {
                                longest = still[v.id]!
                                where0 = v.pos
                                who = street(t, v.pos)
                            }
                            if still[v.id]! == 40 { jam.add(v.pos, street(t, v.pos)) }
                        } else {
                            still[v.id] = 0
                        }
                    }
                    if tt >= next {
                        parts.append(s / Float(max(1, n)))
                        line += String(format: " %.1f", parts.last!)
                        s = 0
                        n = 0
                        next += 30
                    }
                })
            down = g.peds.filter { $0.out }.count
            log(
                String(format: "%.0f s at %.0f, %.0f (%@): mean speed every 30 s", secs, p.x, p.y, street(t, p)) + line
                    + String(
                        format: "; longest standstill %.0f s at %.0f, %.0f (%@); stood 40 s or more: ", longest, where0.x, where0.y, who)
                    + (jam.n.isEmpty ? "nobody" : jam.text(6)) + "; damaged \(hurt.count), people down \(down)")
            if parts.count > 1 {
                check(
                    parts.last! >= parts[0] / 2,
                    String(
                        format: "traffic keeps moving at %.0f, %.0f: %.1f m/s in the first half minute, %.1f in the last", p.x, p.y,
                        parts[0], parts.last!))
            }
        }
    }

    static func hjumps(_ t: Town) {
        begin()
        g.fixedRain = 0
        g.sky.hour = 14
        let W = 2784, H = 1604, tx = target(W, H)
        r.resize(W, H, sharp)
        var m: [Double] = []
        let P = [V2(1311, 420), V2(800, -250), V2(1880, 790), V2(1700, -180), V2(800, 780), V2(1500, 150)]
        log(String(format: "before: %.0f MB", footprint()))
        for k in 0..<30 {
            let p = P[k % P.count] + V2(Float(k / 6) * 12, Float(k / 6) * -9)
            let t0 = CACurrentMediaTime()
            put(g.walkSpot(p), Float(k))
            let first = CACurrentMediaTime() - t0
            let h = there(t, g.player.pos)
            t.arrive(g.player.pos, whole: true)
            let all = CACurrentMediaTime() - t0
            for _ in 0..<90 {
                autoreleasepool {
                    g.tick(1 / 60)
                    r.render(g.scene, time: g.time, dt: 1 / 60, hud: g.hud, target: tx, wait: true)
                }
            }
            m.append(footprint())
            log(
                String(
                    format:
                        "   jump %d to %.0f, %.0f: %.2f s to begin, %.2f s whole, memory %.0f MB, chip %.0f MB, pages %.0f MB held, %d vehicles, %d people, ",
                    k + 1, p.x, p.y, first, all, m.last!, Double(GPU.dev.currentAllocatedSize) / 1e6, Double(Pages.shared.held) / 1e6,
                    g.vehicles.count, g.peds.count) + "at the first picture " + h.text)
        }
        for i in 1..<5 {
            let a = m[(i * 6)..<(i * 6 + 6)]
            log(String(format: "   round %d: middle %.0f MB, most %.0f MB", i + 1, a.sorted()[3], a.max()!))
        }
        check(
            m.suffix(6).max()! - m[6..<12].max()! < 120,
            String(
                format: "memory does not grow from the second round to the fifth: %.0f MB to %.0f MB", m[6..<12].max()!, m.suffix(6).max()!)
        )
    }

    static func hspeed(_ t: Town, _ w: TownPlaces, _ P: [String]) {
        var q = w
        q.speed = [
            ("Saint-Michel, night and rain", V2(1871, 288), 2.6, 0, 22.5, 1),
            ("Pont Neuf, night and rain, to the south bank", V2(1690, -110), 0.5, 0, 22.5, 1),
            ("Odeon crossing, night and rain", V2(1471, 430), 1.2, 0, 22.5, 1),
            ("Boulevard Saint-Germain east, dusk", V2(1700, 505), -1.2, 0, 20.5, 0),
            ("Rue de Rennes to the church", V2(900, 600), 2.5, 0, 10, 0),
            ("Quai des Grands Augustins to the east", V2(1700, 120), 0.9, 0, 15, 0)
        ]
        speed(t, q, P)
    }

    static func hdrive(_ t: Town, _ P: [String]) {
        begin()
        g.fixedRain = 0
        g.sky.hour = 14
        g.sky.stale = true
        let f = TownGraph.Finder(t.graph),
            T = [V2(1880, 330), V2(1690, 805), V2(1311, 768), V2(868, 640), V2(800, 40), V2(880, -300), V2(1700, -180), V2(1465, 720)],
            part = P.count > 1 ? Int(P[1])! : 0, U = Array(T[(part * 2)...(part * 2 + 2)].map { $0 }),
            track = Track(zip(U, U.dropFirst()).flatMap { f.way($0, $1) ?? [] })
        t.arrive(track.p[0], whole: true)
        t.forget()
        let W = 2784, H = 1604
        let o = fast(track, speed: 45, W: W, H: H, name: "own round")
        log(
            "   late squares in \(t.lateSquares) looks, late fronts in \(t.lateFronts); \(t.swapped) pieces shown; loading step: longest \(String(format: "%.2f", t.slowestStep)) ms, swapping in \(String(format: "%.2f", t.slowestSwap)) ms; "
                + t.summary)
        check(o.over(25) == 0, "no picture over 25 ms: \(o.over(25)); over 16.7: \(o.over(16.7)) of \(o.work.count)")
        check(t.lateSquares + t.lateFronts == 0, "nothing came late")
    }

    /// what a car can and cannot leave: from every rim street and bridge full throttle in five directions
    static func hbox(_ t: Town) {
        begin()
        g.player.hp = 1e6
        g.fixedRain = 0
        var n = 0, out = 0, wet = 0, at = Trouble()
        let e = thins(t, every: 60)
        _ = e
        whole(t)
        for p in spots(t, 60, 91, 60) {
            for a in 0..<6 {
                t.arrive(p)
                bare()
                let v = set(a % 2 == 0 ? .sport : .scooter, p, Float(a) * 1.047 + 0.3)
                if !fits(v) {
                    g.player.vehicle = nil
                    g.removeCar(v)
                    continue
                }
                n += 1
                var o = false, u = false
                sim(
                    7, [13],
                    each: {
                        g.popT = 99
                        v.health = 100
                        let k = t.what(v.pos)
                        if !t.known(v.pos) && k != .house { o = true }
                        if k == .water || k == .open { u = true }
                    })
                if o {
                    out += 1
                    at.add(v.pos, "outside")
                }
                if u {
                    wet += 1
                    at.add(v.pos, "over the river")
                }
                g.player.vehicle = nil
                g.removeCar(v)
            }
        }
        log("full throttle for 7 s in \(n) directions: outside the known ground \(out), over the river \(wet): " + at.text(12))
    }
}

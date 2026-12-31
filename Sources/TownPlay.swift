import Metal
import simd
import Foundation
import QuartzCore

/// Is the large town fit to be played? Walking, driving, traffic, people, how far one gets, and what a picture costs, at the places of TownPlaces.
/// town senses | hums | chart | foot | names | walks | cover | crash | routes[:empty|:parked|:traffic] | flow | reach | turns | speed.
/// Names and speed take pictures.
extension SelfTest {
    /// counts by word, most frequent first
    struct Tally {
        var n: [String: Int] = [:]
        mutating func add(_ k: String, _ c: Int = 1) { n[k, default: 0] += c }
        var sum: Int { n.values.reduce(0, +) }
        var text: String { n.sorted { ($1.value, $0.key) < ($0.value, $1.key) }.map { "\($0.key) \($0.value)" }.joined(separator: ", ") }
    }
    /// places where something went wrong, gathered in squares of 20 m, worst first
    struct Trouble {
        var n: [Int: (V2, Int, String)] = [:]
        mutating func add(_ p: V2, _ s: String) {
            let k = City.key(p, 20)
            if let o = n[k] { n[k] = (o.0, o.1 + 1, o.2) } else { n[k] = (p, 1, s) }
        }
        func text(_ m: Int = 8) -> String {
            n.values.sorted { $0.1 > $1.1 }.prefix(m).map { String(format: "%.0f,%.0f (%d x %@)", $0.0.x, $0.0.y, $0.1, $0.2) }.joined(
                separator: "; ")
        }
    }
    static func word(_ k: Ground?) -> String { k.map { "\($0)" } ?? "nothing" }
    /// ground a car may be on, and ground for people
    static let driven: Set<Ground> = [.road, .setts, .cross, .mixed],
        walked: Set<Ground> = [.walk, .square, .yard, .mixed, .quay, .stairs, .lawn, .sand, .flowerBed, .sport, .cemetery, .gardenSteps]
    /// is a car in a house? Its corners may touch: the body meets walls as a row of circles
    static func within(_ t: Town, _ v: Vehicle) -> Bool {
        t.inside(v.pos) || t.inside(v.pos + v.fwd * (v.hl - 0.3)) || t.inside(v.pos - v.fwd * (v.hl - 0.3))
    }
    static func street(_ t: Town, _ p: V2) -> String {
        t.graph.nearest(p, reach: 1).map {
            let n = t.graph.edges[$0.0].name
            return t.graph.names.indices.contains(Int(n)) ? t.graph.names[Int(n)] : ""
        } ?? ""
    }

    static func play(_ t: Town, _ P: [String]) -> Bool {
        let w = TownPlaces.of(t)
        trace(t)
        switch P.first ?? "" {
        case "chart": chart(t)
        case "foot": townFoot(t, w)
        case "names": townNames(t)
        case "walks": walks(t, w)
        case "cover": cover(t)
        case "crash": crash(t, w)
        case "routes": routes(t, w, P.count > 1 ? P[1] : "traffic")
        case "flow": flow(t, w, pics: false)
        case "life": townLife(t, P)
        case "reach": reach(t)
        case "back": back(t)
        case "speed": speed(t, w, P)
        case "trip": trip(t, w)
        case "lanes": lanes(t)
        case "heavy": heavy(t, P)
        case "trailer": trailer(t, P.dropFirst().joined(separator: ":"))
        case "ways": ways(t, w, P)
        case "same": same(t, P)
        // Extra checks for a surveyed district.
        case "long": hlong(t, 180)
        case "exits": hexit(t)
        case "police": hpolice(t)
        case "push": hpush(t)
        case "ram": hram(t)
        case "wake": hrespawn(t)
        case "senses": senses(t)
        case "hums": hums(t)
        case "saves": hsave(t)
        case "plan": hmend(t)
        case "open": open(t)
        case "turns": townTurns(t)
        case "faults": faults(t, P.count > 1 ? P[1] : "slots")
        default: return hunt(t, P)
        }
        return true
    }

    static func senses(_ t: Town) {
        begin()
        g.audio.filled.wait()
        let s = SoundScene(g, g.audio)
        townSaving()
        guard !t.invented else { return check(false, "town senses needs the Paris plan") }

        // Locate a bank independently from the visible lower surface.
        var bank: (V2, V2)?
        let conti = V2(1370, -160)
        for lay in t.lays.values {
            let low = lay.low, origin = V2(Float(lay.x), Float(lay.z)) * 256
            for i in low.kind.indices where low.kind[i] == .water && lay.real[Int(low.area[i])] {
                for j in 0..<3 {
                    let n = Int(low.nb[i * 3 + j])
                    guard n >= 0, low.kind[n] != .water, low.kind[n] != .stairs, lay.real[Int(low.area[n])] else { continue }
                    let a = low.p(i, j), b = low.p(i, (j + 1) % 3), p = origin + (a + b) / 2
                    if dist(a, b) > 2 && dist(p, conti) < (bank.map { dist($0.0, conti) } ?? 200) {
                        bank = (p, -perp(norm(b - a)))
                    }
                }
            }
        }
        func water(_ p: V2) -> Float {
            s.ear = p
            guard let (source, level) = s.river() else { return 0 }
            return loud(level) * Space.fall(dist(source, p))
        }
        if let (p, inland) = bank {
            let peak = water(p), back = water(p + inland * 12)
            check(peak > back && back > 0, "the Seine is loudest at the surveyed bank near Quai de Conti \(p)")
            check(water(p + V2(0, 400)) == 0, "silent 400 m inland")
        } else {
            check(false, "found the surveyed bank near Quai de Conti")
        }
        check(water(V2(830, 635)) == 0, "silent at the old river")

        // One listener 300 m from each tower. Check the actual hits sent to the mixer.
        let abbey = V2(1125.5, 233.5), church = V2(1165, 581), half = (church - abbey) / 2
        s.ear = abbey + half + perp(norm(half)) * sqrt(90000 - simd_length_squared(half))
        let mx = s.mx, first = Int(mx.frame.pointee.hits)
        s.bells(12.999)
        s.bells(13)
        s.bells(13.001)
        let hits = (first..<Int(mx.frame.pointee.hits)).map { mx.hit[$0] }
        let audible = hits.filter { $0.level * Space.fall(dist($0.p, s.ear)) > loud(42) }
        check(hits.count == 2 && audible.count == 2, "both towers sound once at one o'clock, audible at 300 m")
        if let a = audible.first(where: { $0.p == abbey }), let b = audible.first(where: { $0.p == church }) {
            check(b.rate < a.rate && b.echo > a.echo, "Saint-Sulpice sounds deeper and heavier than Saint-Germain")
        } else {
            check(false, "both bells come from the right churches")
        }

        g.rain = 0
        g.sky.hour = 14
        let square = V2(1073, 588)
        for (name, center) in [("Saint-Sulpice", square), ("Saint-Germain", V2(1160, 263))] {
            t.arrive(center)
            let homes = s.near(.flock, center, 150)
            guard let home = homes.min(by: { dist($0, center) < dist($1, center) }) else {
                check(false, "pigeons within 150 m of \(name)")
                continue
            }
            func free(_ p: V2) -> Bool { (t.what(p) == .square || t.what(p) == .walk) && t.street?.table(p) != true }
            g.camPos = v3(home - V2(0, 6), City.ground(home) + 2)
            g.flock.update(g, 1 / 60)
            let day = g.flock.visible
            check(day.filter { dist($0, home) < 2 }.count >= 3, "\(day.count) pigeons by day near \(name), closest group at \(home)")
            check(homes.allSatisfy(free) && day.allSatisfy(free), "off roads and outside terraces at \(name)")
            var samples = 0
            let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
            for i in 0..<600 {
                g.flock.update(g, 1 / 60)
                samples += s.tread(home)
                for j in 0..<10 { samples += s.near(.cover, home + V2(Float(j), 0), 4).count }
                if i % 30 == 0 {
                    samples += s.near(.tree, home, 28).count
                    if let bank, water(bank.0) > 0 { samples += 1 }
                }
                s.bells(13.001)
                g.saving.update(g, 1 / 60)
            }
            let ms = Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start) / 600e6
            check(ms < 0.05, String(format: "%@ pigeons and sound queries, %.4f ms per picture (%d)", name, ms, samples))
            g.sky.hour = 23
            g.flock.update(g, 1 / 60)
            check(g.flock.visible.isEmpty, "no pigeons at night")
            g.sky.hour = 14
            g.flock.update(g, 1 / 60)
            check(!g.flock.visible.isEmpty, "pigeons return in daylight")
            g.rain = 0.3
            g.flock.update(g, 1 / 60)
            check(g.flock.visible.isEmpty, "no pigeons in rain")
            g.rain = 0
        }

        let homes = Set(s.near(.flock, square, 150))
        guard let tree = s.near(.tree, square, 200).first, let cover = s.near(.cover, square, 200).first,
            let grate = s.near(.grate, square, 200).first
        else { return check(false, "trees, covers and gratings loaded") }
        check(s.tread(cover) == 3 && s.tread(grate) == 3, "footsteps sound on both kinds of iron")
        t.step(square + V2(3000, 0), .zero, all: true)
        check(
            s.near(.tree, tree, 1).isEmpty && s.tread(cover) != 3 && s.tread(grate) != 3 && s.near(.flock, square, 150).isEmpty,
            "the old tiles take their trees, iron and pigeon groups with them")
        t.arrive(square)
        check(
            s.near(.tree, tree, 1).contains(tree) && s.tread(cover) == 3 && s.tread(grate) == 3
                && homes == Set(s.near(.flock, square, 150)),
            "trees, iron and the same groups return after reloading")
        sensesSeen(t, s)
    }

    /// What numbers cannot tell: birds from close by on both squares, and the pause screen with its question in both languages.
    private static func sensesSeen(_ t: Town, _ s: SoundScene) {
        let hud = noHud, tongue = french
        defer {
            noHud = hud
            french = tongue
            g.mode = .play
        }
        noHud = true
        g.rain = 0
        g.fixedRain = 0
        g.sky.hour = 14
        g.sky.stale = true
        for (name, center) in [("sulpice", V2(1073, 588)), ("germain", V2(1160, 263))] {
            guard let home = s.near(.flock, center, 150).min(by: { dist($0, center) < dist($1, center) }) else { continue }
            put(g.walkSpot(home + V2(9, 4)), headingOf(home - V2(9, 4)))
            t.arrive(home, whole: true)
            sim(3)
            for (view, back, up) in [("near", Float(2.6), Float(0.9)), ("square", 11, 2.2)] {
                let eye = home - V2(0.5, 0.86) * back
                g.scene.cam.pos = v3(eye, City.ground(eye) + up)
                g.scene.cam.look = v3(home, City.ground(home) + 0.1)
                g.scene.cam.fieldOfView = 50
                g.camPos = g.scene.cam.pos
                g.atmosphere(0)
                g.flock.update(g, 1 / 60)
                g.scene.cut = true
                shot("pigeons_\(name)_\(view)", 40)
            }
        }
        noHud = false
        put(t.start, 0.6)
        for (name, fr) in [("fr", true), ("en", false)] {
            french = fr
            g.mode = .paused
            g.tick(1 / 60)
            shot("pause_\(name)")
            g.input.hit("n")
            g.tick(1 / 60)
            shot("pause_\(name)_question")
            g.input.hit("cancel")
            g.tick(1 / 60)
        }
    }

    static func townSaving() {
        let gate = TownSaving()
        func press(_ now: Double, _ key: String = "n", paused: Bool = true) -> Bool {
            gate.restart(key.isEmpty ? [] : [key], paused: paused, now: now)
        }
        check(!press(0) && gate.confirming && !press(1, "other") && !gate.confirming, "another key cancels the restart")
        check(!press(2) && !press(3, "", paused: false) && !gate.confirming, "leaving pause cancels the restart")
        check(!press(4) && !press(9, "") && !gate.confirming && !press(10) && press(14.9), "only a second N within five seconds restarts")

        // Exercise the clock without scheduling a write.
        let p = g.player, was = g.testing
        defer { g.testing = was }
        g.testing = true
        check(!gate.due(g, 60), "no saves in tests")
        g.mode = .paused
        let money = p.money
        g.input.hit("n")
        g.tick(1 / 60)
        check(g.mode == .paused && g.saving.confirming && p.money == money, "first N keeps the game and displays the warning")
        g.input.hit("cancel")
        g.tick(1 / 60)
        check(!g.saving.confirming, "an unbound key cancels")
        g.testing = false
        check(!gate.due(g, 60), "pause does not advance the clock")
        g.mode = .play
        check(!gate.due(g, 59), "no early save")
        g.heat = 2
        check(!gate.due(g, 1), "wait while wanted")
        g.heat = 0
        p.onGround = false
        check(!gate.due(g, 1), "wait in midair")
        p.onGround = true
        p.gone = true
        check(!gate.due(g, 1), "wait while gone")
        p.gone = false
        if let v = g.vehicles.first {
            let velocity = v.vel
            p.vehicle = v
            v.vel = V2(9, 0)
            check(!gate.due(g, 1), "wait in a moving vehicle")
            v.vel = velocity
            p.vehicle = nil
        }
        check(gate.due(g, 0) && !gate.due(g, 59) && gate.due(g, 1), "save once when safe, then every minute")
    }

    /// how long the game takes to open: from its first line to the first picture that can be played. Players accept a minute; nothing in the
    /// game may be made worse only to start sooner
    static func open(_ t: Town) {
        log(
            String(format: "opened in %.2f s: ", Game.opened)
                + Game.laps.map { String(format: "%@ %.2f", $0.0, $0.1) }.joined(separator: ", ") + "; of it "
                + t.parts.map { String(format: "%@ %.2f", $0.0, $0.1) }.joined(separator: ", "))
        check(Game.opened < 60, String(format: "the game opens within a minute: %.2f s", Game.opened))
    }

    // MARK: what the plan promises and what the game makes of it
    /// lanes, short pieces, parking places, lights and the rounds of the walkers, counted with the very functions the game uses. Ground is looked at in the squares that are loaded: all of a district, the middle of a big town
    static func chart(_ t: Town) {
        begin()
        let R = g.city.roads, c = g.city, (a, b) = t.box
        whole(t)
        let live = R.edges.indices.filter { !R.edges[$0].dead }
        func km(_ q: [Int]) -> Float { q.reduce(0) { $0 + R.edgeLen($1) } / 1000 }
        log(
            String(
                format: "streets for cars: %d pieces, %.1f km, of it one way %.1f km; traffic can appear on %d pieces, %.1f km", live.count,
                km(live), km(live.filter { R.edges[$0].oneway }), live.filter { R.edgeLen($0) >= (R.edges[$0].half > 0 ? 7 : 34) }.count,
                km(live.filter { R.edgeLen($0) >= (R.edges[$0].half > 0 ? 7 : 34) })))
        var back = 0, tot = 0, beside = 0, raised = 0, by = Tally(), bad = Trouble()
        for i in live {
            let e = R.edges[i], L = R.edgeLen(i)
            if c.setback[i].0 + 1.5 >= L - c.setback[i].1 - 1.5 { back += 1 }
            for from in e.oneway ? [e.a] : [e.a, e.b] {
                let d = norm(R.nodes[R.other(i, from)].p - R.nodes[from].p)
                for lane in Driver.offs(e).indices {
                    var s: Float = 0.5
                    while s < L {
                        let q = Driver.lanePoint(c, i, from: from, s, lane)
                        for o: Float in [-0.9, 0.9] {
                            guard let k = t.what(q + perp(d) * o) else { continue }
                            tot += 1
                            if k == .walk, i < t.graph.edges.count, Int(t.graph.edges[i].flags) & PlanEdge.over != 0 {
                                raised += 1
                                continue
                            }
                            if !driven.contains(k) {
                                beside += 1
                                by.add(word(k))
                                bad.add(q, e.name)
                            }
                        }
                        s += 1
                    }
                }
            }
        }
        var jumps: [String] = [], pairs = 0
        for i in live {
            let e = R.edges[i], d = norm(R.nodes[e.b].p - R.nodes[e.a].p)
            for j in R.nodes[e.b].edges where j != i && !R.edges[j].dead {
                let o = R.edges[j], out = o.a == e.b, q = norm(R.nodes[o.b].p - R.nodes[o.a].p) * (out ? 1 : -1)
                if o.oneway && !out || o.oneway != e.oneway || simd_dot(q, d) < 0.9 { continue }
                pairs += 1
                let by = abs((out ? o.shift : -o.shift) - e.shift)
                if by > 5 {
                    let p = R.nodes[e.b].p
                    jumps.append(String(format: "%.1f m at %.0f,%.0f", by, p.x, p.y))
                }
            }
        }
        // the camera is kept off house walls square by square: its place right at a border between two squares
        do {
            let (lo, hi) = t.box
            var n = 0, bad = 0
            func ask(_ p: V2) {
                for r: Float in [0.42, 0.55] {
                    n += 1
                    let q = t.shy(p, r)
                    if !(dist(p, q) < 2) { bad += 1 }
                }
            }
            for off: Float in [-0.5, -0.3, -0.1, -0.02, 0, 0.02, 0.1, 0.3, 0.5] {
                var b = ceil(lo.x / 256) * 256
                while b < hi.x {
                    var y = lo.y
                    while y < hi.y {
                        ask(V2(b + off, y))
                        y += 0.1
                    }
                    b += 256
                }
                b = ceil(lo.y / 256) * 256
                while b < hi.y {
                    var x = lo.x
                    while x < hi.x {
                        ask(V2(x, b + off))
                        x += 0.1
                    }
                    b += 256
                }
            }
            check(bad == 0, "the camera finds its place at the borders of the squares: \(bad) of \(n) wrong")
        }
        log(
            "kerb islands that lead nowhere, taken out of the walking map: \(t.walk?.isles ?? 0); kerbs between lanes: \(t.walk?.kerbs ?? 0); \(Int(t.walk?.metres ?? 0)) m of ways left"
        )
        log(
            "lanes that jump more than 5 m sideways from one piece of street to the next, straight on: \(jumps.count) of \(pairs): "
                + jumps.prefix(20).joined(separator: "; "))
        check(back == 0, "way points of a piece lie in the order of driving: \(back) of \(live.count) pieces send a car back")
        check(
            Float(beside) < Float(tot) * (t.rim?.outline == nil ? 0.002 : 0.005),
            String(format: "lanes lie on the roadway: %.2f %% of the wheel tracks do not (", Float(beside) / Float(max(tot, 1)) * 100)
                + by.text + "; besides, \(raised) of \(tot) where the plan leads the street over a pavement that runs on). Worst: "
                + bad.text())
        let tight = live.filter { !R.edges[$0].oneway && Driver.offs(R.edges[$0])[0] < 1 },
            turns = tight.filter { R.edges[$0].stretch >= 0 }
        check(
            km(tight) - km(turns) < 0.5,
            String(
                format:
                    "two cars can pass each other where both directions are allowed: not on %.1f km of %.1f km (lanes less than 2 m apart); on %.1f km of these cars take turns, in %d stretches",
                km(tight), km(live.filter { !R.edges[$0].oneway }), km(turns), R.inside.count))
        var inLane = 0, kinds = Tally(), at = Trouble()
        for s in c.slots {
            guard let n = t.graph.nearest(s.p, cars: true, reach: 1) else { continue }
            let e = R.edges[n.0], p = R.nodes[e.a].p, d = norm(R.nodes[e.b].p - p), f = headingVec(s.h), o = simd_dot(s.p - p, perp(d)),
                half = abs(simd_dot(f, perp(d))) * (s.kind == 3 ? 0.95 : 2.1) + abs(simd_dot(perp(f), perp(d))) * (s.kind == 3 ? 0.4 : 0.9)
            let u = simd_dot(s.p - p, d)
            if u < 0 || u > R.edgeLen(n.0) { continue }
            if Driver.tracks(e).contains(where: { abs($0 - o) < half + 0.9 }) {
                inLane += 1
                kinds.add(e.oneway ? "one way" : "two ways")
                at.add(s.p, e.name)
            }
        }
        var pierced = 0, pierceAt = Trouble(), cells: [Int: [V2]] = [:]
        for (x, z) in t.file.places {
            for i in t.file.tile(x, z)?.items ?? []
            where [.tree, .signal, .post].contains(i.kind) && i.level == 0 && !t.skip.contains(i.id) {
                let q = V2(Float(Double(i.p.x) / 1000), Float(Double(i.p.y) / 1000))
                cells[City.key(q, 8), default: []].append(q)
            }
        }
        for s in c.slots where s.kind != 3 {
            let f = headingVec(s.h), r = perp(f)
            var hit = false
            for x in -1...1 {
                for z in -1...1 {
                    let k = City.key(s.p + V2(Float(x), Float(z)) * 8, 8)
                    for q in cells[k] ?? [] {
                        let e = q - s.p
                        if abs(simd_dot(e, f)) < 2.35 && abs(simd_dot(e, r)) < 0.95 { hit = true }
                    }
                }
            }
            if hit {
                pierced += 1
                pierceAt.add(s.p, street(t, s.p))
            }
        }
        log("railings in the middle of the roadway left out: \(t.stray)")
        check(
            pierced == 0,
            "no tree, post or signal stands inside a parked car: \(pierced) of \(c.slots.count) places (\(t.freed.0) moved a step, \(t.freed.1) left empty) "
                + pierceAt.text())
        check(
            inLane < c.slots.count / 100,
            "parked cars leave the lanes free: \(inLane) of \(c.slots.count) places reach into one (\(kinds.text)). Worst: " + at.text())
        var hard = Tally(), later = Tally(), hardAt = Trouble(), laterAt = Trouble()
        for (x, z) in t.file.places {
            guard let q = t.file.tile(x, z) else { continue }
            for i in q.items {
                if [.slot, .bench, .mouth].contains(i.kind) || t.skip.contains(i.id) || i.kind == .lamp && i.sort & 7 != 1 { continue }
                let p = V2(Float(Double(i.p.x) / 1000), Float(Double(i.p.y) / 1000))
                guard let n = t.graph.nearest(p, cars: true, reach: 1) else { continue }
                let e = R.edges[n.0], a = R.nodes[e.a].p, d = norm(R.nodes[e.b].p - a), s = simd_dot(p - a, d), o = simd_dot(p - a, perp(d))
                if e.dead || s < 0 || s > R.edgeLen(n.0) { continue }
                if Driver.tracks(e).contains(where: { abs($0 - o) < 1.05 }) {
                    if i.kind == .tree || i.kind == .lamp || t.rim != nil {
                        hard.add("\(i.kind)")
                        hardAt.add(p, e.name)
                    } else {
                        later.add("\(i.kind)")
                        laterAt.add(p, e.name)
                    }
                }
            }
        }
        check(hard.sum == 0, "nothing solid stands in a lane: " + hard.text + " at " + hardAt.text())
        log(
            t.rim != nil
                ? "   things of the plan left out because no car would get past: \(t.skip.count)"
                : "   as soon as they are built, these would stand in lanes: " + later.text + "; most at " + laterAt.text())
        var on = Tally(), m = 0, ends = 0
        for b in c.blocks where b.loop.count > 2 {
            for i in b.loop.indices {
                let p = b.loop[i], q = b.loop[(i + 1) % b.loop.count], n = max(1, Int(dist(p, q)))
                if t.inside(p) { ends += 1 }
                for k in 0..<n {
                    if let w = t.what(mix2(p, q, Float(k) / Float(n))) {
                        on.add(word(w))
                        m += 1
                    }
                }
            }
        }
        check(
            Float(on.n["house"] ?? 0) < Float(m) * 0.002 && (t.rim?.outline == nil || ends < 10),
            "the rounds of the walkers keep out of houses: \(m) m on " + on.text + "; \(ends) corners in a house")
        let fold = R.nodes.indices.filter { n in
            let e = R.nodes[n].edges
            return e.count == 2 && TownMend.folds(R.nodes[R.other(e[0], n)].p, R.nodes[n].p, R.nodes[R.other(e[1], n)].p)
        }
        check(
            fold.isEmpty,
            "no street folds back on itself: \(fold.count) places"
                + fold.prefix(5).map { String(format: " %.0f,%.0f", R.nodes[$0].p.x, R.nodes[$0].p.y) }.joined())
        let plan = t.file.nodes.indices.filter { t.file.nodes[$0].lights }, mine = R.nodes.indices.filter { R.nodes[$0].lights }
        if !plan.isEmpty {
            let same = mine.filter { t.file.nodes[$0].lights }.count, own = Set(plan.map { R.nodes[$0].group }),
                out = mine.filter { !t.file.nodes[$0].lights && own.contains(R.nodes[$0].group) }.count
            check(
                same == plan.count && mine.count - out == plan.count,
                "traffic lights where the plan has them: \(plan.count) in the plan, \(mine.count - out) in the game, \(same) the same; besides, \(out) where a street comes onto one of these junctions"
            )
        }
        var area = Tally(), y = a.y + 2
        while y < b.y {
            var x = a.x + 2
            while x < b.x {
                if let k = t.what(V2(x, y)) { area.add(word(k), 16) }
                x += 4
            }
            y += 4
        }
        if t.rim == nil {
            check((area.n["none"] ?? 0) < area.sum / 50, "no empty ground inside the wall, m2: " + area.text)
        } else {
            log(
                "   ground of the squares of the district, with the invented land outside its fence (whether one gets there: see reach), m2: "
                    + area.text)
            let houses = t.ready.values.flatMap(\.houses).filter { $0.home && TownMend.outlines[$0.id] != nil }
            for (id, entry) in TownMend.outlines {
                check(houses.contains { $0.id == id && TownMend.unchanged($0) }, "unchanged rings of \(entry.0) (\(id))")
            }
            if t.rim?.outline != nil, let w = t.walk {
                for p in [V2(1354, 1105), V2(1300, 1075), V2(1250, 985)] {
                    let q = w.spot(p)
                    check(dist(q, p) < 40 && t.ashore(q), "garden path near \(p) at \(q)")
                }
            }
            if let w = t.walk { log(String(format: "   walking map: %.1f km of pavement and crossings", w.metres / 1000)) }
        }
    }

    // MARK: on foot
    /// what else can hold her there: things, people, vehicles, her own state
    private static func holding(_ e: V2) -> String {
        let P = g.player
        var s = " health \(P.hp) down \(P.downT) tumble \(P.tumble != nil) mode \(g.mode); ground"
        for k in 0..<8 {
            let q = e + headingVec(Float(k) * .pi / 4) * 0.4, floor = City.ground(q) + g.curbHeight(q)
            let ray = g.city.raycast(e, q, y0: P.y + 0.3, y1: P.y + 0.3), out = g.city.resolve(q, 0.34, y: P.y).map { dist($0.0, q) } ?? 0
            s += String(format: " %d:%.2f/%.2f ray %.2f out %.2f,", k * 45, floor, City.town?.stand(q, .infinity) ?? -99, ray, out)
        }
        s += " going \(P.going != nil) side \(String(describing: P.side)) wants \(String(describing: P.drive.wants)) against \(P.against)"
        City.town?.near(e, 0.8) { q, i in
            let c = q.shapes[i], h = q.span[i]
            s += String(format: " solid %.2f,%.2f round %.2f from %.2f to %.2f", c.c.x, c.c.y, c.R, h.x - P.y, h.y - P.y)
        }
        if let q = g.shop {
            let a = q.local(e)
            s += String(format: " shop %.2f,%.2f of %.2f takes ", a.x, a.y, q.x) + "\(q.name) \(q.takesStep(e)) opening \(q.opening)"
        }
        for p in g.city.props where dist(p.p, e) < 1.6 { s += String(format: " prop %d %.2f,%.2f", p.kind, p.p.x, p.p.y) }
        for p in g.peds where dist(p.pos, e) < 1.6 { s += String(format: " person %.2f,%.2f", p.pos.x, p.pos.y) }
        for v in g.vehicles where dist(v.pos, e) < 4 { s += String(format: " \(v.kind) %.2f,%.2f", v.pos.x, v.pos.y) }
        return s
    }
    /// sixteen directions from every place, running; then the way back out of wherever one has ended
    static func walks(_ t: Town, _ w: TownPlaces) {
        begin()
        g.player.hp = 1e6
        g.fixedRain = 0
        var inside = 0, runs = 0, inAt = Trouble(), stuck = Trouble(), into = Tally(), over = Trouble(), jump: Float = 0,
            went: [Float] = [], start = 0
        for p in w.walks {
            let q = g.walkSpot(p)
            put(q, 0)
            if t.inside(q) {
                start += 1
                log("   the place \(q) is inside a house")
            }
            g.peds.forEach { g.removePed($0) }
            g.peds.removeAll()
            for v in g.vehicles where v.driver != nil { g.removeCar(v) }
            var free = 0, far: Float = 0
            for k in 0..<16 {
                runs += 1
                func at(_ p: V2, _ h: Float) {
                    g.player.pos = p
                    g.player.y = City.ground(p) + g.curbHeight(p)
                    g.player.velocity = .zero
                    g.player.downT = 0
                    g.yaw = h
                    g.sinceMouse = 9
                }
                at(q, Float(k) * .pi / 8)
                g.input.shift = true
                var y = g.player.y, last: Ground? = t.what(q)
                sim(
                    4, [13],
                    each: {
                        g.popT = 99
                        if t.inside(g.player.pos) {
                            inside += 1
                            inAt.add(g.player.pos, street(t, q))
                        }
                        jump = max(jump, abs(g.player.y - y))
                        y = g.player.y
                        let k = t.what(g.player.pos)
                        if k != last {
                            if k == .open || k == .water || k == .hedge || k == Ground.none || k == nil
                                || (t.rim != nil && !t.known(g.player.pos))
                            {
                                into.add(word(k))
                                over.add(g.player.pos, word(k))
                            }
                            last = k
                        }
                    })
                let e = g.player.pos, s = dist(e, q)
                went.append(s)
                far = max(far, s)
                if s > 6 { free += 1 }
                var out = false
                var tried: [String] = []
                for a: Float in [1, 0.5, -0.5, 0.75, -0.75, 0.25, -0.25, 0] {
                    at(e, Float(k) * .pi / 8 + a * .pi)
                    sim(1.0, [13], each: { g.popT = 99 })
                    tried.append(String(format: "%.0f:%.2f", (Float(k) / 8 + a) * 180, dist(g.player.pos, e)))
                    if dist(g.player.pos, e) > 2 {
                        out = true
                        break
                    }
                }
                if !out {
                    stuck.add(e, street(t, e))
                    log(
                        String(format: "   stuck at %.2f, %.2f (height %.2f): degrees and metres ", e.x, e.y, g.player.y)
                            + tried.joined(separator: " ") + "; " + t.walls(e, 1) + holding(e))
                }
                g.input.shift = false
            }
            log(
                String(
                    format: "   from %.0f, %.0f (%@): %d of 16 directions lead further than 6 m, the longest %.0f m", q.x, q.y,
                    street(t, q), free, far))
        }
        // In between the wall of a café and its menu boards, from either side, and out again.
        var boards = 0, shut = Trouble()
        g.input.shift = false
        // from square to square, so that each is loaded once
        func square(_ p: V2) -> Int { Int(floor(p.x / 256)) * 1000 + Int(floor(p.y / 256)) }
        for b in g.city.props.filter({ $0.kind == 5 }).sorted(by: { square($0.p) < square($1.p) }) {
            let out = headingVec(b.yaw), along = perp(out)
            put(b.p + out * 1.2, b.yaw)
            for side: Float in [-1, 1] {
                let from = b.p + along * side * 1.0 + out * 0.5, to = b.p - out * 0.9
                if t.inside(from) || t.what(from) == nil { continue }
                boards += 1
                g.peds.forEach { g.removePed($0) }
                g.peds.removeAll()
                for v in g.vehicles where v.driver != nil { g.removeCar(v) }
                func run(_ p: V2, _ h: Float, _ s: Float) {
                    g.player.pos = p
                    g.player.y = t.stand(p, .infinity)
                    g.player.velocity = .zero
                    g.player.downT = 0
                    g.yaw = h
                    g.sinceMouse = 9
                    sim(s, [13], each: { g.popT = 99 })
                }
                run(from, headingOf(to - from), 1.2)
                let e = g.player.pos
                let free = [Float(0), 0.25, -0.25, 0.5, -0.5, 0.75, -0.75, 1].contains { a in
                    run(e, b.yaw + a * .pi, 1.3)
                    return dist(g.player.pos, e) > 1.2
                }
                if !free {
                    shut.add(e, street(t, e))
                    log(String(format: "   caught at %.2f, %.2f; ", e.x, e.y) + t.walls(e, 0.9))
                }
            }
        }
        check(shut.n.isEmpty, "\(boards) ways in behind menu boards also lead out" + (shut.n.isEmpty ? "" : "; not at " + shut.text()))
        went.sort()
        check(!w.walks.isEmpty && start == 0, "\(w.walks.count) starting places lie in the open")
        check(runs > 0 && inside == 0, "\(runs) runs of 4 s against walls and streets: inside a house in \(inside) steps " + inAt.text())
        check(stuck.n.isEmpty, "nobody gets stuck" + (stuck.n.isEmpty ? "" : ": " + stuck.text()))
        check(into.sum == 0, "nobody leaves the ground of the town: " + (into.sum == 0 ? "never" : into.text + " at " + over.text()))
        log(
            String(
                format: "   way covered: middle %.0f m, longest %.0f m; largest step of the feet between two pictures %.0f cm",
                went[went.count / 2], went.last!, jump * 100))
    }

    /// after an arrest one comes to again elsewhere: outdoors, and able to walk away?
    static func back(_ t: Town) {
        begin()
        let keep = Game.saveOverride
        Game.saveOverride = URL(fileURLWithPath: out + "/save-back/save.json")
        defer { Game.saveOverride = keep }
        var d = RNG(11), n = 0, house = 0, locked = 0, at = Trouble()
        let R = g.city.roads, live = R.edges.indices.filter { !R.edges[$0].dead }
        for _ in 0..<60 {
            let e = R.edges[live[d.i(live.count)]], p = g.walkSpot((R.nodes[e.a].p + R.nodes[e.b].p) * 0.5)
            if t.inside(p) { continue }
            n += 1
            put(p, 0)
            g.overKind = 0
            g.respawn()
            let q = g.player.pos
            sim(0.2, each: { g.popT = 99 })
            if !t.inside(q) { continue }
            house += 1
            at.add(q, street(t, p))
            var out = false
            for k in 0..<8 {
                g.player.pos = q
                g.player.velocity = .zero
                g.player.downT = 0
                g.yaw = Float(k) * .pi / 4
                g.sinceMouse = 9
                g.input.shift = true
                sim(3, [13], each: { g.popT = 99 })
                g.input.shift = false
                if !t.inside(g.player.pos) {
                    out = true
                    break
                }
            }
            if !out { locked += 1 }
        }
        check(
            house == 0,
            "after an arrest one comes to outdoors: \(house) of \(n) times inside a house, \(locked) times with no way out in eight directions; "
                + at.text())
    }

    /// from the middle of the town over every square metre one can get to on foot: does it reach all house doors, does it lead out of the town?
    static func reach(_ t: Town) {
        begin()
        let (a, b) = t.box
        whole(t)
        if t.rim?.outline == nil { t.arrive(t.start, whole: false) }
        let W = Int(b.x - a.x), H = Int(b.y - a.y)
        var seen = [Bool](repeating: false, count: W * H), q = [Int](), on = Tally(), edge = Trouble(), t0 = CACurrentMediaTime()
        let s = g.walkSpot(t.start), k0 = Int(s.y - a.y) * W + Int(s.x - a.x)
        func at(_ k: Int) -> V2 { a + V2(Float(k % W) + 0.5, Float(k / W) + 0.5) }
        seen[k0] = true
        q.append(k0)
        var i = 0
        var free = [Int8](repeating: -1, count: W * H)
        // a square metre is free when a person fits somewhere in it. Two levels: on the river bank below the street other walls count, and the way there leads over stairs and ramps only
        var ys: [Float] = [t.stand(s, City.ground(s))], low = [Bool](repeating: false, count: W * H), wet = Trouble(), slips = 0, by = [-1]
        var ps = [s]
        func spot(_ k: Int, _ y: Float, _ deep: Bool) -> V2? {
            if !deep && free[k] == 0 { return nil }
            let p = at(k)
            func no() -> V2? {
                if !deep { free[k] = 0 }
                return nil
            }
            if !deep && t.inside(p) { return no() }
            guard let z = g.city.resolve(p, 0.34, y: y) else { return p }
            if dist(z.0, p) > 0.6 || !deep && t.inside(z.0) { return no() }
            if let w = g.city.resolve(z.0, 0.3, y: y), dist(w.0, z.0) > 0.15 { return no() }
            return z.0
        }
        // the ground of the lower level, if one is down there
        func down(_ p: V2, _ y: Float) -> Ground? {
            guard let (l, q) = t.lay(p) else { return nil }
            if l.what(q) == .open || (l.stand(q)?.0 ?? y) > y + 1.6 { return l.low.find(q).map { l.low.kind[$0] } ?? .open }
            return nil
        }
        while i < q.count {
            let k = q[i], p = ps[i], y = ys[i]
            i += 1
            let g0 = down(p, y) ?? t.what(p)
            on.add(word(g0))
            if g0 == .water || g0 == .open { wet.add(p, word(g0)) }
            for (dx, dz) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                let x = k % W + dx, z = k / W + dz
                if x < 0 || z < 0 || x >= W || z >= H { continue }
                let n = z * W + x, h0 = t.stand(at(n), y), d0 = down(at(n), h0) != nil
                if d0 ? low[n] : seen[n] { continue }
                guard let e = spot(n, h0 < y - 1 ? y : h0, d0) else { continue }
                let h = t.stand(e, y), deep = down(e, h) != nil
                if h > y + 1.2 || (deep ? low[n] : seen[n]) { continue }
                if g.city.raycast(p, e, y0: y + 0.3, y1: (h < y - 1 ? y : h) + 0.3) < 0.999 { continue }
                if deep { low[n] = true } else { seen[n] = true }
                if slips < 6, g0 != .water, g0 != .open, g0 != Ground.none, let g1 = down(e, h) ?? t.what(e),
                    g1 == .water || g1 == .open || g1 == Ground.none
                {
                    slips += 1
                    var back = "", j = i - 1
                    for _ in 0..<5 {
                        j = by[j]
                        if j < 0 { break }
                        back += String(format: " < %.1f, %.1f (%.2f)", at(q[j]).x, at(q[j]).y, ys[j])
                    }
                    log(
                        String(
                            format: "      into the water or beyond the plan from %.1f, %.1f (%@, %.2f) to %.1f, %.1f (%.2f); came", p.x,
                            p.y, word(g0), y, e.x, e.y, h) + back + "; walls: " + t.walls(p, 1.6))
                }
                q.append(n)
                ys.append(h)
                ps.append(e)
                by.append(i - 1)
                let g1 = t.what(e)
                if !deep && t.known(p) && !t.known(e) && g1 != .water && g1 != .open { edge.add(e, street(t, e)) }
            }
        }
        log("   of it on the river bank: \(low.reduce(0) { $0 + ($1 ? 1 : 0) }) m2")
        log(
            String(format: "reached on foot from %.0f, %.0f: %d m2 in %.1f s, by ground: ", s.x, s.y, q.count, CACurrentMediaTime() - t0)
                + on.text)
        let gone = (on.n["none"] ?? 0) + (on.n["nothing"] ?? 0)
        if t.rim?.outline != nil {
            check(edge.n.isEmpty, "no crossing onto invented ground " + edge.text())
            check((on.n["hedge"] ?? 0) == 0, "no walk through hedges")
            for p in [V2(1354, 1105), V2(1300, 1075), V2(1250, 985)] {
                let q = g.walkSpot(p) - a
                check(seen[Int(q.y) * W + Int(q.x)], "reached the garden path near \(p) through a gate")
            }
        }
        check(
            gone < 500,
            "one cannot walk out of the district: \(gone) m2 of unknown ground can be walked on, first reached at " + edge.text(12))
        check(
            (on.n["open"] ?? 0) + (on.n["water"] ?? 0) < 20,
            "nobody walks on air or on the river: \((on.n["open"] ?? 0) + (on.n["water"] ?? 0)) m2 at " + wet.text())
        // doors
        var doors = 0, got = 0, shut = Trouble(), rim = 0, yards = (0, 0)
        for (x, z) in t.file.places {
            guard let p = t.file.tile(x, z) else { continue }
            for h in p.houses where h.home {
                for m in h.more?.spots ?? [] where m.kind != .shop {
                    let r = h.rings[m.ring], u = V2(Float(Double(r[m.side].x) / 1000), Float(Double(r[m.side].y) / 1000)),
                        v0 = r[(m.side + 1) % r.count], v = V2(Float(Double(v0.x) / 1000), Float(Double(v0.y) / 1000)), d = norm(v - u),
                        e = u + d * Float(m.at) / 100 + -perp(d) * 1.0
                    let front = h.sides[m.ring][m.side].kind == .street
                    if front { doors += 1 } else { yards.1 += 1 }
                    var ok = false
                    for dz in -1...1 {
                        for dx in -1...1 {
                            let x = Int(e.x - a.x) + dx, z = Int(e.y - a.y) + dz
                            if x >= 0 && z >= 0 && x < W && z < H && seen[z * W + x] { ok = true }
                        }
                    }
                    if !front {
                        if ok { yards.0 += 1 }
                    } else if ok {
                        got += 1
                    } else if t.what(e) == Ground.none || (t.rim != nil && !t.known(e)) {
                        rim += 1
                    } else {
                        shut.add(e, street(t, e))
                    }
                }
            }
        }
        if doors > 0 {
            check(
                got + rim > doors * 98 / 100,
                "doors on streets one can walk to: \(got) of \(doors), \(rim) more stand at the rim (in courtyards \(yards.0) of \(yards.1)); the others most at "
                    + shut.text(10))
        }
        let kinds: [Ground] = [.walk, .yard, .square, .lawn, .sand, .stairs, .cross, .mixed, .flowerBed, .sport, .cemetery, .gardenSteps]
        var all = [Ground: Int](), miss = [Ground: Int]()
        for z in 0..<H {
            for x in 0..<W {
                let k = z * W + x
                if let g = t.what(at(k)), kinds.contains(g), t.rim == nil || t.known(at(k)) {
                    all[g, default: 0] += 1
                    if !seen[k] && spot(k, City.ground(at(k)), false) != nil { miss[g, default: 0] += 1 }
                }
            }
        }
        log("   free ground nobody gets to: " + kinds.map { "\($0) \(miss[$0] ?? 0) of \(all[$0] ?? 0) m2" }.joined(separator: ", "))
    }

    // MARK: at the wheel
    /// full throttle against whatever comes
    static func crash(_ t: Town, _ w: TownPlaces) {
        begin()
        g.player.hp = 1e6
        var through = 0, bad = Trouble()
        for (i, p) in w.crash.enumerated() {
            put(g.walkSpot(p), 0)
            drop(.sport, p)
            guard let v = g.player.vehicle else {
                check(false, "enter a car at place \(i)")
                continue
            }
            let a = v.pos
            sim(
                7, [13, i % 2 == 0 ? 0 : 2],
                each: {
                    if within(t, v) {
                        through += 1
                        bad.add(v.pos, street(t, v.pos))
                    }
                })
            log(
                "   car \(i): \(Int(dist(a, v.pos))) m away after 7 s of full throttle in a bend, health \(Int(v.health)), on \(word(t.what(v.pos)))"
            )
            g.exitCar(force: true)
        }
        check(!w.crash.isEmpty && through < 4, "cars stay outside houses: nose, middle or tail inside in \(through) steps " + bad.text())
    }

    /// the ways the map shows, driven by the wheel at a sensible speed: on empty streets, past parked cars, in traffic
    static func routes(_ t: Town, _ w: TownPlaces, _ how: String) {
        begin()
        g.player.hp = 1e6
        g.fixedRain = 0
        var all = 0, done = 0, hurt: Float = 0
        let f = TownGraph.Finder(t.graph)
        // WAY=part of a name, WAYS=how often: one way by itself, in other traffic each time
        let only = ProcessInfo.processInfo.environment["WAY"], again = Int(ProcessInfo.processInfo.environment["WAYS"] ?? "") ?? 1
        requireNames([how], ["empty", "parked", "traffic"])
        guard again > 0 else { return check(false, "positive route repeat count") }
        for (n, a, b, top) in (0..<again).flatMap({ _ in w.legs }) where only == nil || n.contains(only!) {
            all += 1
            guard let q = f.way(a, b), q.count > 3 else {
                check(false, "a way for " + n)
                continue
            }
            let way = Array(q[1..<(q.count - 1)]), k = Track(way), (p, d) = k.at(1)
            put(p, headingOf(d))
            func clear() {
                for v in g.vehicles
                where v !== g.player.vehicle && (how == "empty" || (how == "parked" && v.driver != nil) || dist(v.pos, p) < 9 && g.time < 0)
                { v.node.removeFromParentNode() }
                g.vehicles.removeAll { $0.node.parent == nil }
            }
            for v in g.vehicles where dist(v.pos, p) < 9 { v.node.removeFromParentNode() }
            g.vehicles.removeAll { $0.node.parent == nil }
            let v = g.spawnCar(.hatch, 4, p, headingOf(d))
            v.mission = true
            g.player.pos = p - perp(d) * (v.hw + 0.8)
            g.yaw = headingOf(d)
            g.input.hit("use")
            sim(0.05)
            if g.player.vehicle == nil { g.input.hit("use") }
            sim(7, until: { g.player.vehicle === v && g.player.mount == nil }, each: { g.popT = 99 })
            if g.player.vehicle !== v {
                g.letGo()
                g.player.vehicle = v
                v.driver = nil
            }
            v.pos = p
            v.heading = headingOf(d)
            // a careful driver on the way the map shows: on the right half of streets for both directions, slow in bends, braking behind others as the traffic does
            let bot = Driver(.cruise, seed: 5), R = g.city.roads
            g.autopilot = bot
            Driver.tell = ProcessInfo.processInfo.environment["QUIET"] == nil
            var at: Float = 1, side: Float = 0, s: Float = 0, time: Float = 0, slow: Float = 0, off = Tally(), offAt = Trouble(),
                hits = Trouble(), life = v.health, near = Trouble(), wall = 0, inside = 0, backs = 0, was = false, last = v.pos,
                up: Float = 0, knock: Float = -9
            // where the lane lies along the way, looked at in advance as the traffic does
            var line: [Float] = (0...Int(k.length / 2)).map { i in
                let (c, d) = k.at(Float(i) * 2)
                var best: (Float, Float) = (9, 0)
                for j in t.graph.near(c, 8) {
                    let E = R.edges[j]
                    if E.dead { continue }
                    let a = R.nodes[E.a].p, b = R.nodes[E.b].p, dd = simd_dot(norm(b - a), d), o = dist(closestOnSeg(a, b, c).0, c)
                    if abs(dd) < 0.8 || o > best.0 - 0.01 || E.oneway && dd < 0 { continue }
                    best = (o, (E.oneway ? 0 : Driver.offs(E)[0]) + (dd > 0 ? E.shift : -E.shift))
                }
                return best.1
            }
            for _ in 0..<2 where line.count > 2 {
                line = line.indices.map { (line[max($0 - 1, 0)] + line[$0] * 2 + line[min($0 + 1, line.count - 1)]) / 4 }
            }
            var own: Float = 0  // how long it follows a way round something of its own, as the traffic does
            func lead() {
                at = min(k.length, (0..<30).map { at + Float($0) * 0.5 }.min { dist(k.at($0).0, v.pos) < dist(k.at($1).0, v.pos) }!)
                if let e = t.graph.nearest(v.pos, cars: true, reach: 1) {
                    bot.edge = e.0
                    bot.to = R.edges[e.0].b
                    let E = R.edges[e.0], along = simd_dot(R.nodes[E.b].p - R.nodes[E.a].p, k.at(at).1) >= 0
                    bot.to = along ? E.b : E.a
                    side = line[min(Int(at / 2), line.count - 1)]
                }
                if bot.repath >= 7 {
                    own = 7
                    bot.repath = 0
                }
                if own > 0 && bot.path.count > 1 {
                    own -= 1 / 60
                    return
                }
                bot.path = (0..<10).map { j in
                    let x = at + 3 + Float(j) * 2.5, (p, d) = k.at(x), ang = acos(clampf(simd_dot(k.at(x - 4).1, k.at(x + 4).1), -1, 1))
                    return WP(
                        p: p + perp(d) * line[min(Int(x / 2), line.count - 1)],
                        v: min(top, ang < 0.35 ? 99 : clampf(11.5 - 3.6 * ang, 4.2, 11)))
                }
            }
            lead()
            sim(
                k.length / 2.2 + 40, until: { at > k.length - 10 || g.player.vehicle !== v },
                each: {
                    g.heat = 0
                    clear()
                    lead()
                    if how == "empty" {
                        g.popT = 99
                        for q in g.peds { g.removePed(q) }
                        g.peds.removeAll()
                    }
                    time += 1 / 60
                    s += dist(v.pos, last)
                    last = v.pos
                    if v.speed < 0.5 && time > 3 {
                        slow += 1 / 60
                        if Int(slow * 60) % 30 == 0 {
                            let o = g.obstacle(v, v.fwd, 9, pedsOnly: false),
                                who =
                                    o == nil
                                    ? "nothing ahead"
                                    : g.peds.contains(where: {
                                        dist($0.pos, v.pos) < 7 && simd_dot($0.pos - v.pos, v.fwd) > 0
                                            && abs(simd_dot($0.pos - v.pos, perp(v.fwd))) < v.hw + 0.7
                                    }) ? "a person" : "a car"
                            near.add(v.pos, who)
                            if Int(slow * 60) % 1800 == 1770 {
                                log("      row in front: " + row(bot.blocker, v))
                                log(
                                    String(format: "      stands at %.1f, %.1f heading %.2f: ", v.pos.x, v.pos.y, v.heading) + who
                                        + (g.vehicles.filter { $0 !== v && dist($0.pos, v.pos) < 12 && simd_dot($0.pos - v.pos, v.fwd) > 0 }
                                            .min { dist($0.pos, v.pos) < dist($1.pos, v.pos) }.map { o in
                                                String(
                                                    format:
                                                        " (%.1f ahead, %.2f to the right, half %.2f x %.2f, turned %.2f, slot %d, driver %@, %.1f m/s)",
                                                    simd_dot(o.pos - v.pos, v.fwd), simd_dot(o.pos - v.pos, perp(v.fwd)), o.hl, o.hw,
                                                    wrapPi(o.heading - v.heading), o.slot ?? -1, o.driver == nil ? "no" : "yes", len(o.vel))
                                            } ?? "") + String(format: ", lane %.2f of %.2f", side, R.edges[bot.edge].half) + ", wants "
                                        + String(format: "%.1f %.1f", bot.path.first?.p.x ?? 0, bot.path.first?.p.y ?? 0) + ", walls: "
                                        + t.walls(v.pos, 2.6))
                            }
                        }
                    }
                    if (bot.reverse > 0) != was {
                        was.toggle()
                        if was { backs += 1 }
                    }
                    if v.health < life - 0.5, time - knock > 1 {
                        knock = time
                        hits.add(v.pos, street(t, v.pos))
                        hurt += life - v.health
                        wall += 1
                    }
                    v.health = 100
                    life = 100
                    let c = v.corners()
                    if within(t, v) { inside += 1 }
                    for q in c {
                        let k = t.what(q)
                        if !(k.map { driven.contains($0) } ?? false) {
                            off.add(word(k))
                            offAt.add(q, word(k))
                        }
                    }
                    if let e = t.graph.nearest(v.pos, cars: true, reach: 1), t.graph.level[Int(t.graph.edges[e.0].a)] < 0 { up += 1 / 60 }
                })
            g.autopilot = nil
            let there = at > k.length - 10
            if there { done += 1 }
            log(
                String(
                    format:
                        "%@ (%@): %@ %.0f of %.0f m in %.0f s, %.1f m/s; standing %.1f s, %d times back, %d knocks, in a house in %d steps; corners beside the roadway %.1f %%",
                    n, how, there ? "arrived," : "NOT arrived,", s, k.length, time, s / max(time, 0.1), slow, backs, wall, inside,
                    Float(off.sum) / Float(max(1, Int(time * 240))) * 100) + (off.sum > 0 ? " (" + off.text + ") at " + offAt.text(4) : "")
                    + (wall > 0 ? "; knocks at " + hits.text(4) : "") + (slow > 1 ? "; stands at " + near.text(3) : "")
                    + (up > 0 ? String(format: "; %.0f s on the river bank", up) : ""))
            if g.player.vehicle != nil { g.exitCar(force: true) }
            g.removeCar(v)
        }
        check(all > 0 && done == all, "\(done) of \(all) ways driven to the end (\(how))")
    }

    /// who stands in front of whom, from the player's car to the head of the queue, and what each of them says it waits for
    static func row(_ first: Vehicle?, _ v: Vehicle) -> String {
        var o = first, seen: [Int] = [], s: [String] = []
        while let c = o, s.count < 8 {
            if seen.contains(c.id) {
                s.append("back to \(c.id): a circle")
                break
            }
            seen.append(c.id)
            if c === v {
                s.append("the player's car: a circle")
                break
            }
            let q = c.pos - v.pos
            s.append(
                String(
                    format: "%d %@ at %.0f, %.0f (%.1f ahead, %.1f right, turned %.2f) ", c.id, "\(c.kind)", c.pos.x, c.pos.y,
                    simd_dot(q, v.fwd), simd_dot(q, perp(v.fwd)), wrapPi(c.heading - v.heading))
                    + (c.driver.map {
                        String(format: "stands %.0f s, '%@'", $0.idle, $0.why) + ($0.busy ? ", holds a junction" : "")
                            + ($0.giving != nil ? ", gives way" : "")
                    } ?? "no driver"))
            o = c.driver?.blocker
        }
        return s.isEmpty ? "nobody, it says '\(g.autopilot?.why ?? "")'" : s.joined(separator: " | ")
    }

    // MARK: traffic and people
    static func flow(_ t: Town, _ w: TownPlaces, pics: Bool, secs: Float = 16) {
        begin()
        g.player.hp = 1e6
        g.fixedRain = 0
        var n = 0, sum: Float = 0, off = 0, down = 0, feet = 0, inside = 0, ones = 0, wrong = 0, rear = 0, under = 0,
            still: [Int: Float] = [:], worst: Float = 0, hurt = Set<Int>(), ever = Set<Int>(), backs = Set<Int>()
        var on = Tally(), offAt = Trouble(), wrongAt = Trouble(), rearAt = Trouble(), hurtAt = Trouble(), standAt = Trouble(),
            why = Tally(), walk = Tally(), roadAt = Trouble(), houseAt = Trouble(), lost: [ObjectIdentifier: (V2, Float)] = [:],
            fixed = Trouble(), overRoad = 0, atCross = 0, cars: [Int] = [], people: [Int] = []
        let level = t.graph.level, half: Float = 0.5
        // Use the driver's signal horizon. A queue can outlast its light.
        func waiting(_ v: Vehicle) -> String? {
            var car: Vehicle? = v
            var seen = Set<Int>()
            while let q = car, seen.insert(q.id).inserted, let driver = q.driver {
                if driver.path.prefix(8).contains(where: { $0.signal >= 0 && g.lightState($0.node, $0.signal) != 0 }) {
                    return q === v ? "red light" : "queue at red light"
                }
                if driver.waiting { return "oncoming traffic" }
                if driver.giving != nil { return "giving way" }
                car = driver.blocker
            }
            return nil
        }
        var reasons = [Int: String](), unknown = [Int: Float](), unexplained = 0
        let comte = V2(1257, 1322)
        func visitors() -> Int {
            g.peds.filter {
                $0.role == .civ && $0.state == .walk && !$0.out && dist($0.pos, g.player.pos) <= 90
                    && t.walk?.garden($0.way.0, $0.way.1) == true
            }.count
        }
        guard !w.traffic.isEmpty else { return check(false, "places to watch traffic") }
        for (i, p) in w.traffic.enumerated() {
            put(g.walkSpot(p), Float(i))
            still = [:]
            reasons = [:]
            unknown = [:]
            lost = [:]
            sim(
                secs,
                each: {
                    if g.time.truncatingRemainder(dividingBy: half) >= 0.0167 { return }
                    for v in g.vehicles where v.driver?.mode == .cruise {
                        n += 1
                        ever.insert(v.id)
                        let s = len(v.vel)
                        sum += s
                        let k = t.what(v.pos)
                        on.add(word(k))
                        if !(k.map { driven.contains($0) } ?? (City.town == nil)) {
                            off += 1
                            offAt.add(v.pos, word(k))
                        }
                        if v.driver!.reverse > 0 { backs.insert(v.id) }
                        if v.health < 97, hurt.insert(v.id).inserted { hurtAt.add(v.pos, street(t, v.pos)) }
                        let e = v.driver!.edge
                        if e >= 0, level[g.city.roads.edges[e].a] < 0 || level[g.city.roads.edges[e].b] < 0 { under += 1 }
                        if let q = t.graph.nearest(v.pos, cars: true, reach: 1), s > 1.5 {
                            let e = g.city.roads.edges[q.0]
                            if e.oneway && q.2 < e.w / 2 {
                                ones += 1
                                let a = g.city.roads.nodes[e.a].p, b = g.city.roads.nodes[e.b].p
                                if simd_dot(norm(b - a), v.vel) < -0.5 * s && dist(q.1, a) > 1 && dist(q.1, b) > 1
                                    && !t.graph.near(v.pos, 14).contains(where: {
                                        let o = g.city.roads.edges[$0], a = g.city.roads.nodes[o.a].p, b = g.city.roads.nodes[o.b].p
                                        return !o.dead && dist(v.pos, closestOnSeg(a, b, v.pos).0) < o.w / 2
                                            && abs(simd_dot(norm(b - a), norm(v.vel))) > 0.4
                                            && (!o.oneway || simd_dot(norm(b - a), v.vel) > 0)
                                    })
                                {
                                    if simd_dot(v.fwd, v.vel) < 0 {
                                        rear += 1
                                        rearAt.add(v.pos, e.name)
                                    } else {
                                        wrong += 1
                                        wrongAt.add(v.pos, e.name)
                                    }
                                }
                            }
                        }
                        if s < 0.4 {
                            still[v.id, default: 0] += half
                            worst = max(worst, still[v.id]!)
                            if let reason = waiting(v) {
                                reasons[v.id] = reason
                                unknown[v.id] = 0
                            } else {
                                unknown[v.id, default: 0] += half
                            }
                            if unknown[v.id] == 10 {
                                unexplained += 1
                            }
                            if still[v.id]! == 10 {
                                let r: String
                                if let reason = reasons[v.id] {
                                    r = reason
                                } else {
                                    r =
                                        v.driver?.blocker.map { $0.slot != nil ? "a parked car in the way" : "a car ahead" }
                                        ?? "nothing in the way"
                                }
                                why.add(r)
                                standAt.add(v.pos, r)
                            }
                        } else {
                            still[v.id] = 0
                            reasons[v.id] = nil
                            unknown[v.id] = nil
                        }
                    }
                    for q in g.peds where !q.out && q.role == .civ && q.state == .walk {
                        feet += 1
                        let k = t.what(q.pos)
                        walk.add(word(k))
                        if k == .house {
                            inside += 1
                            houseAt.add(q.pos, street(t, q.pos))
                            if inside % 16 == 1 {
                                log(
                                    String(format: "      in a house at %.2f, %.2f, on the way ", q.pos.x, q.pos.y)
                                        + (t.walk?.tell(q) ?? ""))
                            }
                        }
                        if k == .cross || k == .road && t.walk?.kind(q) == "beside the stripes" {
                            atCross += 1
                        } else if k.map({ driven.contains($0) && $0 != .mixed && $0 != .setts }) ?? false {
                            overRoad += 1
                            if overRoad % 10 == 1 {
                                log(
                                    String(format: "      on the roadway at %.2f, %.2f, on the way ", q.pos.x, q.pos.y)
                                        + (t.walk?.tell(q) ?? ""))
                            }
                            roadAt.add(q.pos, t.walk.map { $0.kind(q) } ?? "no walking map")
                        }
                        let o = ObjectIdentifier(q)
                        if let l = lost[o], dist(l.0, q.pos) < 1 {
                            if g.time - l.1 > 6 {
                                fixed.add(q.pos, word(k))
                                lost[o] = (q.pos, g.time + 1000)
                            }
                        } else {
                            lost[o] = (q.pos, g.time)
                        }
                    }
                })
            down += g.peds.filter { $0.out }.count
            cars.append(g.vehicles.filter { $0.driver != nil }.count)
            people.append(g.peds.count)
            log(
                "place \(i) at \(Int(p.x)), \(Int(p.y)): \(cars.last!) moving, \(g.vehicles.filter { $0.slot != nil }.count) parked, \(people.last!) people"
            )
            if t.file.wholeSixth && p == comte && TownWalk.openGarden(g.sky.hour) {
                let count = visitors()
                check(count >= 25, "garden paths within 90 m of rue Auguste-Comte, dry: \(count) walkers")
            }
            if pics && i < 3 { shot("town_life\(i)") }
        }
        let N = Float(max(1, n)), F = Float(max(1, feet))
        log(
            String(
                format:
                    "traffic: %d cars seen, mean speed %.1f m/s, beside the roadway %.2f%%, damaged %d, driven back %d, longest standstill %.1f s; people: %.2f%% inside walls, %d down",
                ever.count, sum / N, Float(off) / N * 100, hurt.count, backs.count, worst, Float(inside) / F * 100, down))
        log("   cars on: " + on.text + ". Beside the roadway at " + offAt.text())
        log("   stood 10 s or more: " + (why.sum == 0 ? "nobody" : why.text + ", at " + standAt.text(12)))
        if !hurt.isEmpty { log("   damaged at " + hurtAt.text(12)) }
        log(
            "   people on: " + walk.text + "; stood on one spot for 6 s although walking: \(fixed.n.values.reduce(0) { $0 + $1.1 }) at "
                + fixed.text())
        check(sum / N > 3, String(format: "traffic flows (%.1f m/s)", sum / N))
        check(Float(off) / N < 0.03, String(format: "traffic stays on the road (%.1f %% beside it)", Float(off) / N * 100))
        check(wrong * 200 < max(ones, 1), "one-way streets: against the direction in \(wrong) of \(ones) looks " + wrongAt.text(5))
        check(rear * 100 < max(ones, 1), "one-way streets: rolling backwards, backing off, in \(rear) of \(ones) looks " + rearAt.text(5))
        check(under == 0, "no cars over the river bank: \(under) looks")
        check(hurt.count * 20 < ever.count, "ordinary traffic does not crash: \(hurt.count) of \(ever.count) cars damaged")
        check(
            unexplained < 1 + ever.count / 50,
            "nobody stands without a reason for 10 s: \(unexplained) times")
        check(down < 4, "people survive ordinary traffic (\(down) down)")
        check(Float(inside) / F < 0.005, String(format: "nobody walks through walls (%.1f %%) ", Float(inside) / F * 100) + houseAt.text())
        let safe =
            t.file.wholeSixth
            ? feet > 0 && overRoad * 200 <= feet
            : t.invented || Float(overRoad) < Float(overRoad + atCross) * 0.2 || Float(overRoad) / F < 0.01
        check(
            safe,
            "people cross at crossings: on the roadway \(overRoad) of \(feet) looks "
                + String(format: "(%.3f %%), on a crossing %.1f %%; ", Float(overRoad) / F * 100, Float(atCross) / F * 100)
                + roadAt.text(6))
        check(
            cars.min()! > 6 && people.min()! > 8,
            "there is life everywhere: at least \(cars.min()!) moving cars and \(people.min()!) people")
        if t.file.wholeSixth {
            let hour = g.sky.hour, rain = g.rain
            defer {
                g.sky.hour = hour
                g.rain = rain
            }
            g.sky.hour = 14
            g.rain = 0
            put(g.walkSpot(comte), 0)
            let dry = visitors()
            g.rain = 1
            g.populate()
            let wet = visitors()
            check(dry >= 25 && wet > 0 && wet < dry, "garden walkers within 90 m: \(dry) dry, \(wet) in rain")
            g.rain = 0
            for h: Float in [21.5, 0, 7.49, 7.5] {
                g.sky.hour = h
                for _ in 0..<16 { g.populate() }
                let n = visitors()
                check(h == 7.5 ? n >= 25 : n == 0, "garden walkers at \(h) h: \(n)")
            }
        }
    }

    /// Edges in the road where cars drive, felt every 5 cm along lines half a metre apart over the full width of every street. Asphalt
    /// that jumps from one height to another is a fault, and so is a kerb much higher than a kerb. What lies behind the fence round the
    /// district does not count.
    static func lanes(_ t: Town) {
        begin()
        SelfTest.whole(t)
        let G = t.graph
        var metres: Float = 0, kerbs = 0, steps: [(rise: Float, at: V2, what: String)] = [], tall = steps
        for e in G.edges where e.cars {
            let a = G.p[Int(e.a)], b = G.p[Int(e.b)], d = norm(b - a), side = V2(-d.y, d.x), name = e.name >= 0 ? G.names[Int(e.name)] : "?"
            for off in stride(from: 0.3 - e.wide / 2, through: e.wide / 2 - 0.3, by: 0.5) {
                var before: (y: Float, kind: Ground)?, s: Float = 0
                while s < e.len {
                    let p = a + d * s + side * off, y = City.ground(p) + t.lift(p), kind = t.what(p) ?? .none
                    if let u = before, abs(y - u.y) > 0.03, t.known(p), t.known(p - d * 0.05) {
                        let kinds = [u.kind, kind], rise = abs(y - u.y)
                        if kinds.allSatisfy(TownLay.drive.contains) {
                            steps.append((rise, p, "\(u.kind) to \(kind), \(name)"))
                        } else if kinds.contains(where: TownLay.drive.contains), kinds.contains(where: TownLay.raised.contains) {
                            kerbs += 1
                            if rise > 0.25 { tall.append((rise, p, "\(u.kind) to \(kind), \(name)")) }
                        }
                    }
                    before = (y, kind)
                    s += 0.05
                }
                metres += e.len
            }
        }
        log(
            String(
                format: "lanes: %.0f km of lanes, %d kerbs, %d of them too tall, %d jumps in the asphalt", metres / 1000, kerbs, tall.count,
                steps.count))
        for (what, list) in [("jump", steps), ("kerb", tall)] {
            for q in list.sorted(by: { $0.rise > $1.rise }).prefix(40) {
                log(String(format: "  %@ %.1f cm at %.1f, %.1f  %@", what, q.rise * 100, q.at.x, q.at.y, q.what))
            }
        }
        check(steps.isEmpty, "the asphalt never jumps by more than 3 cm (\(steps.count))")
        check(tall.isEmpty, "no kerb in a street is taller than 25 cm (\(tall.count))")
    }

    // MARK: what a picture costs
    /// the player stands at a place and looks round; three rounds over all places in turn, so that a disturbance spoils one round only. speed:<width>:<height>[:part of a place's name: only there, and longer]
    /// From one busy place to the next at 30 m/s without a jump, so the town comes and goes as it does for a player in a fast car.
    /// Says when memory rises, how high it gets on the road, what is still in use once the car has stopped, and what a jump back takes on top
    static func trip(_ t: Town, _ w: TownPlaces) {
        begin()
        g.player.hp = 1e6
        g.fixedRain = 0
        let tx = target(2784, 1604)
        r.resize(2784, 1604, sharp)
        var at = w.speed[0].1, frame = 0, work: [Double] = [], most = Memory.Fill(), own = 0.0, place = "", view: [Double] = []
        put(g.walkSpot(at), 0)
        t.arrive(at)
        func stand(_ pictures: Int) {
            for _ in 0..<pictures {
                autoreleasepool {
                    g.tick(1 / 60)
                    r.render(g.scene, time: g.time, dt: 1 / 60, hud: g.hud, target: tx, wait: true)
                }
            }
        }
        stand(90)
        var mark = Memory.fill()
        log("trip: at the start " + mark.text)
        t.forget()
        let set = CACurrentMediaTime()
        for stop in w.speed.dropFirst().map(\.1) {
            let h = headingOf(stop - at)
            while dist(at, stop) > 1 {
                let began = CACurrentMediaTime()
                at += norm(stop - at) * min(0.5, dist(at, stop))
                autoreleasepool {
                    g.player.pos = at
                    g.yaw = h
                    g.tick(1 / 60)
                    if frame % 2 == 0 { r.render(g.scene, time: g.time, dt: 1 / 30, hud: g.hud, target: tx, wait: true) }
                }
                frame += 1
                let took = CACurrentMediaTime() - began
                work.append(took * 1000)
                if frame % 6 == 0 {
                    let f = Memory.fill(), here = String(format: "%.0f s, at %.0f, %.0f", CACurrentMediaTime() - set, at.x, at.y)
                    if f.foot > mark.foot + 100 {
                        log("trip: risen after \(here) to " + f.text)
                        mark = f
                    }
                    if f.foot > most.foot { (most, place) = (f, here) }
                    own = max(own, f.own)
                    view.append(t.view * 100)
                }
                // never faster than a player, or the town could not follow
                if took < 1 / 60 { usleep(UInt32((1 / 60 - took) * 1e6)) }
            }
        }
        let late = (t.lateSquares, t.lateFronts)
        view.sort()
        log("trip: highest on the road after \(place): " + most.text)
        log(
            String(
                format:
                    "trip: %d of %d steps over 16.7 ms, %d over 25 ms, longest %.0f ms; %.0f %% of the view in the middle, at least %.0f",
                work.filter { $0 > 16.7 }.count, work.count, work.filter { $0 > 25 }.count, work.max()!, view[view.count / 2], view[0]))
        stand(300)
        log("trip: 300 pictures after the car has stopped " + Memory.fill().text)
        // and back in one jump, as after an arrest
        put(g.walkSpot(w.speed[0].1), 0)
        t.arrive(g.player.pos)
        sim(1)
        let m = Memory.foot()
        log(String(format: "trip: after the jump back %.0f MB (most %.0f in all); ", m.now, m.peak) + t.summary)
        check(late == (0, 0), "nothing came late: squares in \(late.0) looks, fronts in \(late.1)")
        check(own < 4000, String(format: "the game's own memory stays below 4000 MB on the road (%.0f)", own))
        check(m.peak < 6500, String(format: "a drive through the whole district stays below 6500 MB (%.0f)", m.peak))
    }
    static func speed(_ t: Town, _ all: TownPlaces, _ P: [String]) {
        begin()
        var w = all
        let one = P.count > 3
        if one { w.speed = w.speed.filter { $0.0.contains(P[3]) } }
        guard !w.speed.isEmpty else { return check(false, "no matching speed test place") }
        let W = P.count > 1 ? Int(P[1])! : 2784, H = P.count > 2 ? Int(P[2])! : 1604, tx = target(W, H)
        noHud = false
        r.resize(W, H, sharp)
        var gpu = [[Double]](repeating: [], count: w.speed.count), quarter = gpu, prep = gpu, step = gpu,
            stat = [String](repeating: "", count: w.speed.count), mem = [Double](repeating: 0, count: w.speed.count), passes = stat,
            shapes = [[String: String]](repeating: [:], count: w.speed.count)
        for round in 0..<(one ? 9 : 3) {
            for (i, (_, p, h, up, hr, wet)) in w.speed.enumerated() {
                g.sky.hour = hr
                g.fixedRain = wet
                g.sky.stale = true
                let q = g.walkSpot(p)
                put(q, h)
                t.arrive(q, whole: true)
                sim(0.5)
                var now: [Double] = []
                func look() {
                    if up > 0 {
                        let e = v3(q, City.ground(q) + up)
                        g.scene.cam.pos = e
                        g.scene.cam.look = e + v3(headingVec(h) * 60, -1)
                        g.scene.cam.fieldOfView = 62
                        g.camPos = e
                        g.atmosphere(0)
                    }
                }
                for f in 0..<110 {
                    autoreleasepool {
                        let a = CACurrentMediaTime()
                        g.yaw = h + Float(f) * 0.01
                        g.tick(1 / 60)
                        let b = CACurrentMediaTime()
                        look()
                        r.render(g.scene, time: g.time, dt: 1 / 60, hud: g.hud, target: tx, wait: true)
                        let c = CACurrentMediaTime()
                        usleep(500)
                        if f > 30 {
                            step[i].append((b - a) * 1000)
                            prep[i].append((c - b) * 1000 - r.gpuMS)
                            now.append(r.gpuMS)
                        }
                    }
                }
                gpu[i] += now
                now.sort()
                quarter[i].append(now[now.count / 4])
                stat[i] = r.stats
                mem[i] = max(mem[i], footprint())
                if round == 0 {
                    r.prof = true
                    r.passMS = [:]
                    r.tris = [:]
                    for _ in 0..<24 {
                        autoreleasepool {
                            g.tick(1 / 60)
                            look()
                            r.render(g.scene, time: g.time, dt: 1 / 60, hud: g.hud, target: tx, wait: true)
                        }
                    }
                    r.prof = false
                    shapes[i] = r.tris
                    passes[i] = r.passMS.map { ($0.key, $0.value.sorted()[$0.value.count / 2]) }.sorted { $0.1 > $1.1 }.prefix(
                        t.rim == nil ? 9 : 30
                    ).map { "\($0.0) \(String(format: "%.2f", $0.1))" }.joined(separator: ", ")
                }
            }
        }
        var worst = 0.0
        for (i, v) in w.speed.enumerated() {
            let a = gpu[i].sorted(), c = prep[i].sorted(), s = step[i].sorted()
            worst = max(worst, quarter[i].min()!)
            log(
                String(
                    format:
                        "speed %dx%d at %.3f, %@: chip best quarter %.2f, middle %.2f, 95%% %.1f ms; preparing %.1f; game step middle %.1f, 95%% %.1f ms; memory %.0f MB; ",
                    W, H, sharp, v.0, quarter[i].min()!, a[a.count / 2], a[a.count * 95 / 100], c[c.count / 2], s[s.count / 2],
                    s[s.count * 95 / 100], mem[i]) + stat[i])
            log("   " + passes[i])
            if t.rim != nil { for (k, n) in shapes[i].sorted(by: { $0.key < $1.key }) { log("      " + k + " " + n) } }
        }
        check(worst < 16.7, String(format: "every place within 16.7 ms (worst best quarter %.1f)", worst))
        log(memory() + "; " + t.summary)
    }
}

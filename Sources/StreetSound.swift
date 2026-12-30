import Foundation
import AVFoundation
import QuartzCore
import simd

/// `--test <folder> street [names]`: plays the game at fixed places without a loudspeaker, writes what would be heard and measures it.
extension SelfTest {
    /// groups that can be heard alone
    static let groups: [(String, UInt32)] = [
        ("traffic", 1), ("far town", 2), ("rain", 4), ("near life", 256), ("own car", 16), ("leaves", 32), ("own roof", 512),
        ("horns, bells, own steps", 1024)
    ]
    static var solos: [Mixer] = [], took: [Double] = [], thought: [Double] = []
    static let L = buf(1024), R = buf(1024), X = buf(1024), Y = buf(1024)
    /// plays on for some seconds and returns the mix and every group alone, the latter without the slow hand on the volume
    static func record(_ secs: Float, keys: [UInt16] = [], solo: Bool = true, _ each: @escaping (Float) -> Void = { _ in }) -> (
        Sound, [Sound]
    ) {
        let m = g.audio.mixer
        if solo && solos.isEmpty {
            for q in groups {
                let x = Mixer(seed: 75)
                x.only = q.1
                x.hand = 1
                if let n = m.levels { x.tuned(n) }
                for k in 0..<2 { if let c = g.audio.bank.all(.murmur, k).first { x.crowd(k, c) } }
                solos.append(x)
            }
        }
        m.twins = solo ? solos : []
        var o = Sound(), parts = [Sound](repeating: Sound(), count: solo ? solos.count : 0), t: Float = 0
        sim(
            secs, keys,
            each: {
                if t > 0 {
                    let a = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
                    m.render(L, R, 735)
                    took.append(Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - a) / 1000 * 512 / 735)
                    o.l.append(contentsOf: UnsafeBufferPointer(start: L, count: 735))
                    o.r.append(contentsOf: UnsafeBufferPointer(start: R, count: 735))
                    if solo {
                        for (i, x) in solos.enumerated() {
                            x.render(X, Y, 735)
                            parts[i].l.append(contentsOf: UnsafeBufferPointer(start: X, count: 735))
                            parts[i].r.append(contentsOf: UnsafeBufferPointer(start: Y, count: 735))
                        }
                    }
                }
                each(t)
                t += 1 / 60
            })
        m.twins = []
        return (o, parts)
    }
    static func place(_ p: V2, _ h: Float, _ hour: Float, _ rain: Float) {
        // the police of the scene before may just have led her away
        if g.mode == .over { g.respawn() }
        if g.player.vehicle != nil { g.exitCar(force: true) }
        g.autopilot = nil
        g.player.downT = 0
        g.player.hp = 1e6
        g.heat = 0
        g.sky.hour = hour
        g.fixedRain = rain
        g.popT = 0
        for q in g.peds where !q.mission { g.removePed(q) }
        g.peds.removeAll { $0.removed }
        g.fresh = true
        solos = []
        put(p, h)
        for _ in 0..<30 { g.populate() }
        g.fresh = false
    }

    static func street(_ names: String) {
        let want = names.isEmpty ? [] : names.split(separator: ",").map(String.init)
        var requested = Set(want)
        func on(_ n: String) -> Bool {
            requested.remove(n)
            return want.isEmpty || want.contains(n)
        }
        begin()
        g.audio.filled.wait()
        g.missions.lines = []
        let R0 = g.city.roads
        // the terrace with the most chairs near the boulevard; the middle of the nearest quiet street
        let chairs = g.city.spots.dropFirst(g.city.staffed)
        var seat = V2(-57, 125), most = 0
        for s in chairs where s.scene == "sit" && dist(s.p, V2(-57, 125)) < 120 {
            let n = chairs.filter { $0.scene == "sit" && dist($0.p, s.p) < 6 }.count
            if n > most {
                most = n
                seat = s.p
            }
        }
        let mid = { (e: RoadEdge) -> V2 in mix2(R0.nodes[e.a].p, R0.nodes[e.b].p, 0.5) }, big = R0.edges.filter { $0.cls >= 2 }
        let quiet =
            R0.edges.filter { e in
                e.cls == 0 && !e.dead && dist(R0.nodes[e.a].p, R0.nodes[e.b].p) > 40
                    && {
                        let q = mid(e), u = perp(norm(R0.nodes[e.b].p - R0.nodes[e.a].p)) * 30
                        return g.city.raycast(q, q + u) + g.city.raycast(q, q - u) < 0.62
                    }() && !big.contains { b in dist(closestOnSeg(R0.nodes[b.a].p, R0.nodes[b.b].p, mid(e)).0, mid(e)) < 60 }
            }.min { dist(mid($0), V2(-57, 125)) < dist(mid($1), V2(-57, 125)) }.map(mid) ?? V2(0, 0)
        let along = headingOf(Street.d)
        var table: [String] = [], loudness: [String: Float] = [:]
        func heard() {
            let h = g.audio.scene!.heard.sorted { $0.value.1 > $1.value.1 }
            if !h.isEmpty {
                log(
                    "      short sounds (times, loudest at the ear): "
                        + h.map { String(format: "\($0.key) %d %.0f", $0.value.0, $0.value.1) }.joined(separator: ", "))
            }
            g.audio.scene!.heard = [:]
            g.audio.scene!.record = true
        }
        func show(_ n: String, _ s: Sound, _ parts: [Sound], _ lo: Float, _ hi: Float) {
            s.write(out + "/\(n).wav")
            if parts.count > 3 && ProcessInfo.processInfo.environment["PARTS"] != nil {
                for (q, p) in zip(groups, parts) { p.write(out + "/\(n)-\(q.0.replacingOccurrences(of: " ", with: "")).wav") }
            }
            let hand = 20 * log10f(g.audio.mixer.hand)
            log("\(n): " + s.line)
            heard()
            if !parts.isEmpty {
                log(
                    "      in dB(A) at the ear: "
                        + zip(groups, parts).map { q, p in
                            let x = p.lufs
                            return x < -60 ? "\(q.0) -" : String(format: "\(q.0) %.0f (loudest %.0f)", x + 93, p.top + 93)
                        }.joined(separator: ", ") + String(format: "; volume hand %+.1f dB", hand))
            }
            let l = s.lufs
            loudness[n] = l
            check(l >= lo && l <= hi, String(format: "\(n) %.1f LUFS (%.0f to %.0f)", l, lo, hi))
            let tp = 20 * log10(s.truePeak)
            check(tp <= -1, String(format: "\(n) peaks at %.1f dBFS (-1)", tp))
            check(s.finite, "\(n) finite")
            table.append(String(format: "%-20s", (n as NSString).utf8String!) + String(format: "%7.1f LUFS", l))
        }
        /// every sound but the short ones, put together again from the groups
        func others(_ q: [Sound]) -> Sound {
            var o = Sound(l: [Float](repeating: 0, count: q[0].l.count), r: [Float](repeating: 0, count: q[0].l.count))
            for (i, p) in q.enumerated() where i != 3 {
                for j in o.l.indices {
                    o.l[j] += p.l[j]
                    o.r[j] += p.r[j]
                }
            }
            return o
        }
        func scene(
            _ n: String, _ p: V2, _ h: Float, _ hour: Float, _ rain: Float, _ lo: Float, _ hi: Float, near: Float = 0, still: Float = 0,
            _ secs: Float = 40, _ f: () -> Void = {}
        ) {
            if !on(n) { return }
            place(p, h, hour, rain)
            f()
            if ProcessInfo.processInfo.environment["TAPE"] != nil {
                let t = Tape(g.audio.bank)
                g.audio.mixer.tape = { t.take($0) }
                sim(6 + secs)
                g.audio.mixer.tape = nil
                try? t.d.write(to: URL(fileURLWithPath: out + "/\(n).tape"))
                log("tape \(n): \(t.d.count / 1024) KB")
                return
            }
            g.audio.scene?.record = true
            _ = record(6, solo: false)
            let S = g.audio.scene!
            S.heard = [:]
            let sp0 = S.spoken, c0 = S.clinks, a0 = S.asked, f0 = g.audio.mixer.fate, k0 = S.steps.count, l0 = S.log.count
            let (s, q) = record(secs)
            show(n, s, q, lo, hi)
            if still < 0 {
                let u = s.spread.1
                check(u < still, String(format: "\(n): in the quietest tenth %.1f LUFS (under %.0f)", u, still))
            }
            if !q.isEmpty {
                let o = others(q), a = q[3].stands(over: o)
                log(
                    String(
                        format: "      near life can be made out in %.0f %% of the time, is as loud as the rest in %.0f %%", a,
                        q[3].stands(over: o, 0)))
                if near > 0 { check(a >= near, String(format: "\(n): near life can be made out in %.0f %% of the time (%.0f)", a, near)) }
            }
            let f1 = g.audio.mixer.fate, wished = S.asked - a0, came = f1.0 - f0.0, under = f1.1 - f0.1
            log("      short sounds: \(wished) wished, \(came) sounded, \(under) drowned")
            check(Float(came + under) > Float(wished) * 0.9, "\(n): no short sound gets lost")
            log(
                String(
                    format:
                        "      far town %.0f dB(A), echo %.2f s at %.3f, open %.2f, %.0f m wide; looks [%@]; %d steps, %d phrases, %d cups; ",
                    S.level, S.mxRoom.rt, S.mxRoom.level, S.open, S.width, S.look.map { "\(Int($0))" }.joined(separator: " "),
                    S.steps.count - k0, S.spoken - sp0, S.clinks - c0) + S.log[l0...].map(\.1).joined(separator: ", ") + "; tables at "
                    + S.tables.map { String(format: "%.0f m (%d)", dist($0.who[0].pos, S.ear), $0.who.count) }.joined(separator: ", "))
        }
        scene("boulevard_morning", V2(-57, 125), along, 9.5, 0, -26, -20)
        scene("boulevard_rainnight", V2(-57, 125), along, 22.5, 1, -27, -21)
        // three places on the block itself, morning, evening and a night in the rain
        for (n, s, d, hour, rain, near) in [
            ("block_west", Float(62), Float(-10), Float(11), Float(0), Float(40)), ("block_middle", 95, 10, 11, 0, 40),
            ("block_east", 130, -10, 11, 0, 40), ("block_evening", 95, 10, 17.5, 0, 40), ("block_rainnight", 95, 10, 22.5, 1, 15)
        ] { scene(n, Street.at(s, d), along, hour, rain, -27, -20, near: near) }
        let way = g.walkSpot(seat), stand = seat + norm(way - seat + V2(0.01, 0)) * 2.2
        if on("terrace") && most == 0 { stop("no terrace to test") }
        scene("terrace", stand, headingOf(norm(seat - stand)), 16, 0, -27, -20)
        // one car or a talking passer-by decides the average of a quiet street; that it is one is heard in the quietest tenth (on the boulevard -30 to -32)
        if (on("side_day") || on("side_night")) && quiet == .zero { stop("no quiet side street to test") }
        scene("side_day", g.walkSpot(quiet), 0, 15, 0, -34, -23, still: -32.5)
        scene("side_night", g.walkSpot(quiet), 0, 23, 0, -44, -23, still: -38)
        if let a = loudness["boulevard_morning"], loudness["side_night"] != nil {
            // nobody about, no car: only the town itself
            place(g.walkSpot(quiet), 0, 23, 0)
            _ = record(20, solo: false) { _ in deserted(quiet) }
            let b = record(15, solo: false) { _ in deserted(quiet) }.0.lufs
            check(a - b >= 12, String(format: "an empty side street at night lies %.1f dB below the boulevard (12)", a - b))
        }
        // the most open spot at the water within half a kilometre
        var bank = V2(-125, 58), sky: Float = 0
        if on("quay") {
            let V = Roads.river
            for i in 0..<(V.count - 1) {
                let a = V2(V[i].0, V[i].1), b = V2(V[i + 1].0, V[i + 1].1), u = norm(b - a)
                for k in stride(from: Float(0), to: 1, by: 0.1) {
                    for s in [Float(-1), 1] {
                        let c = mix2(a, b, k), p = c + perp(u) * s * (mix(V[i].2, V[i + 1].2, k) + 8)
                        if dist(p, V2(-57, 125)) > 600 || g.city.insideBuilding(p) { continue }
                        var o: Float = 0
                        for h in 0..<12 { o += g.city.raycast(p, p + headingVec(Float(h) / 12 * 2 * .pi) * 60) }
                        if o > sky + 0.01 {
                            sky = o
                            bank = p
                        }
                    }
                }
            }
        }
        scene("quay", bank, 0, 17, 0, -32, -21)
        scene("montmartre", g.walkSpot(V2(-125, -890)), 0, 11, 0, -36, -23)
        scene("champs", g.walkSpot(V2(-800, -505)), 0, 18, 0, -26, -18)
        // the densest stand of trees that no road crosses
        var wood = V2(-265, 200), thick = 0
        if on("park") {
            if g.audio.scene == nil { _ = record(0.1, solo: false) }
            for l in g.audio.scene!.trees.values where l.count > thick {
                let c = l.reduce(V2(0, 0), +) / Float(l.count)
                if dist(c, V2(-57, 125)) > 1200 { continue }
                if let e = R0.nearestEdge(c)?.0 {
                    let x = R0.edges[e]
                    if dist(closestOnSeg(R0.nodes[x.a].p, R0.nodes[x.b].p, c).0, c) > 26 && !g.city.insideBuilding(c) {
                        thick = l.count
                        wood = c
                    }
                }
            }
            log("park with \(thick) trees at \(wood)")
        }
        scene("park", wood, 0, 10, 0, -38, -25)
        scene("dawn", V2(-57, 125), along, 4.6, 0, -40, -26)
        // walking along the boulevard
        if on("walk") {
            place(Street.at(62, -10), along, 11, 0)
            _ = record(3, solo: false)
            let S = g.audio.scene!
            S.record = true
            let k0 = S.steps.count, t0 = S.t
            var legs = 0, ph = g.player.fig.scan?.motion?.landed ?? Int(g.player.fig.phase / .pi)
            let (s, q) = record(20, keys: [13]) { _ in
                around()
                let x = g.player.fig.scan?.motion?.landed ?? Int(g.player.fig.phase / .pi)
                // small steps on the spot, as in front of a wall, are not heard and do not count
                if x != ph {
                    if len(g.player.velocity) > 0.5 { legs += 1 }
                    ph = x
                }
            }
            let own = S.steps[k0...].filter(\.own), rate = Float(own.count) / (S.t - t0)
            show("walk", s, q, -29, -19)
            log(
                String(format: "      own steps %.2f a second, ground: ", rate)
                    + Dictionary(grouping: own, by: \.kind).map {
                        "\(["slabs", "asphalt", "cobbles", "iron", "gravel", "grass", "boards", "shop floor"][$0.key]) \($0.value.count)"
                    }.joined(separator: ", "))
            check(abs(own.count - legs) <= 2 && legs > 20, "steps go with the legs (\(own.count) heard, \(legs) seen)")
        }
        if on("others") { soles(along) }
        if on("doors") { latches(V2(-700, -455)) }
        if on("spots") { spots(along) }
        // the own car on the longest straight road, with nobody else about: no horns, no crash, no other car
        let speeds: [(String, Float, Float, Float)] = [
            ("car_0", 0, -40, -29), ("car_30", 8.3, -34, -26), ("car_50", 13.9, -30, -23), ("car_80", 22.2, -26, -18)
        ]
        for rain in [Float(0), 1] {
            let runs = speeds.map { (rain > 0 ? $0.0 + "_rain" : $0.0, $0.1, $0.2, $0.3) }.filter {
                on($0.0) || (rain > 0 ? on("car_rain") : on("car"))
            }
            if runs.isEmpty { continue }
            var best: (Float, V2, V2) = (0, .zero, .zero)
            for (i, e) in R0.edges.enumerated() where e.cls >= 2 && !e.dead {
                for from in e.oneway ? [e.a] : [e.a, e.b] {
                    let a = Driver.lanePoint(g.city, i, from: from, 12, 0), d = norm(R0.nodes[R0.other(i, from)].p - R0.nodes[from].p)
                    var k: Float = 0
                    while k < 520 && [Float(-1.2), 0, 1.2].allSatisfy({ R0.onRoad(a + d * k + perp(d) * $0) }) { k += 4 }
                    if k > best.0 { best = (k, a, d) }
                }
            }
            guard best.0 > 0 else { stop("no straight road for sound tests") }
            log(String(format: "straight road of %.0f m at (%.0f, %.0f)", best.0, best.1.x, best.1.y))
            var own: [Float] = [], roof: [Float] = []
            for (n, v, lo, hi) in runs {
                place(g.walkSpot(best.1), 0, rain > 0 ? 22 : 14, rain)
                drop(.sedan, best.1, 5)
                guard let c = g.player.vehicle else {
                    check(false, "enter the car")
                    continue
                }
                c.restyle(2)
                g.audio.tune(0)
                c.pos = best.1
                c.heading = headingOf(best.2)
                c.vel = .zero
                c.health = 100
                func alone() {
                    g.popT = 99
                    g.heat = 0
                    g.vehicles.removeAll { o in
                        if o !== c {
                            o.node.removeFromParentNode()
                            return true
                        }
                        return false
                    }
                    for q in g.peds { g.removePed(q) }
                    g.peds.removeAll { $0.removed }
                }
                alone()
                _ = record(2.5, solo: false) { _ in alone() }
                if v > 0 {
                    let d = Driver(.race, seed: 3)
                    d.limit = v
                    d.follow([c.pos + best.2 * (best.0 - 8)])
                    g.autopilot = d
                    _ = record(v > 14 ? 8 : 5, solo: false) { _ in alone() }
                }
                let S = g.audio.scene!
                S.heard = [:]
                S.record = true
                var sum: Float = 0, k: Float = 0
                let (s, q) = record(v > 14 ? 9 : 14) { _ in
                    sum += abs(c.speed)
                    k += 1
                    alone()
                }
                let odd = S.heard.keys.filter { ["horn", "crash", "crunch", "shards", "scrape", "body"].contains($0) }
                show(n, s, q, lo, hi)
                let x = q[4].lufs + 93
                own.append(x)
                roof.append(q[6].lufs + 93)
                log(
                    String(
                        format: "      the own car alone %.1f dB(A) at the ear, %.0f km/h on average, health %.0f", x, sum / k * 3.6,
                        c.health))
                check(
                    odd.isEmpty && c.health > 99.5 && abs(sum / k - v) < 2,
                    "\(n): nothing but the car (\(odd.joined(separator: ", ")), \(Int(sum / k * 3.6)) km/h)")
                g.autopilot = nil
            }
            if own.count == 4 {
                check(
                    own[1] - own[0] > 5 && own[2] > own[1] + 2 && own[3] > own[2] + 2,
                    "the own car grows with speed: \(own.map { String(format: "%.1f", $0) }.joined(separator: ", ")) dB(A)")
            }
            if rain > 0 && roof.count == 4 {
                check(
                    roof.min()! > 44 && roof.max()! - roof.min()! < 9,
                    "rain on the own roof while driving: \(roof.map { String(format: "%.1f", $0) }.joined(separator: ", ")) dB(A)")
            }
        }
        // full throttle through the gears, for the picture of the engine
        if on("gears") {
            place(g.walkSpot(V2(-700, -455)), 0, 14, 0)
            drop(.hatch, V2(-700, -455), 5)
            g.player.vehicle?.restyle(2)
            g.vehicles.removeAll { v in
                if v !== g.player.vehicle {
                    v.node.removeFromParentNode()
                    return true
                }
                return false
            }
            g.popT = 99
            _ = record(2, solo: false)
            g.audio.scene!.trace = []
            let (s, q) = record(9, keys: [13]) { _ in g.popT = 99 }
            show("gears", s, q, -30, -14)
            let T = g.audio.scene!.trace
            var up = 0
            for i in 1..<max(2, T.count) where T.count > 1 && T[i].1 > T[i - 1].1 { up += 1 }
            log(
                "      revs each half second: "
                    + stride(from: 0, to: T.count, by: 30).map { "\(Int(T[$0].0))/\(T[$0].1 + 1)" }.joined(separator: " "))
            check(up >= 2 && up <= 5, "\(up) changes of gear")
        }
        // a van passes the crossing
        if on("crossing_van") {
            place(Street.at(79.3, -9), headingOf(Street.r), 10, 0)
            let d = Street.d, h = headingOf(d)
            g.vehicles.removeAll { v in
                v.node.removeFromParentNode()
                return true
            }
            g.popT = 99
            let v = g.spawnCar(.van, 0, Street.at(20, -2.1), h)
            v.mission = true
            v.manned = true
            v.wake()
            _ = record(2, solo: false) { _ in
                g.popT = 99
                v.pos = Street.at(20, -2.1)
                v.vel = .zero
            }
            var near: (Float, Float) = (1e9, 0)
            let (s, q) = record(11) { t in
                g.popT = 99
                v.pos = Street.at(20 + 11 * t, -2.1)
                v.vel = d * 11
                v.heading = h
                let e = dist(v.pos, g.audio.scene!.ear)
                if e < near.0 { near = (e, t) }
            }
            show("crossing_van", s, q, -34, -15)
            let c = q[0].evened(4), at = Float(c.indices.max { c[$0] < c[$1] } ?? 0) * 0.1 + 0.05
            check(abs(at - near.1) < 0.35, String(format: "the van is loudest at %.1f s, nearest (%.1f m) at %.1f s", at, near.0, near.1))
        }
        // police with its siren goes by, then a crash and a shot
        if on("siren") {
            place(Street.at(60, -9), along, 10, 0)
            let v = g.spawnCar(.police, 0, Street.at(0, 40), 0)
            v.mission = true
            v.siren = true
            v.wake()
            let (s, q) = record(14) { t in
                v.pos = Street.at(-110 + 18 * t, 2.1)
                v.vel = Street.d * 18
                v.heading = along
                if abs(t - 9) < 0.005 { g.audio.scene!.crash(at: Street.at(66, 3), 14) }
                if abs(t - 11.5) < 0.005 { g.audio.oneShot(.shot, at: Street.at(64, -8)) }
            }
            show("siren", s, q, -26, -10)
        }
        // a siren comes from far off, passes, and drives out of the town
        if on("siren_far") {
            place(Street.at(150, -9), along, 23, 0)
            func alone(_ v: Vehicle?) {
                g.popT = 99
                g.heat = 0
                g.vehicles.removeAll { o in
                    if o !== v {
                        o.node.removeFromParentNode()
                        return true
                    }
                    return false
                }
            }
            alone(nil)
            for q in g.peds { g.removePed(q) }
            g.peds.removeAll { $0.removed }
            _ = record(8, solo: false) { _ in alone(nil) }
            let v = g.spawnCar(.police, 0, Street.at(-430, 2.1), along)
            v.mission = true
            v.siren = true
            v.manned = true
            v.wake()
            var ds: [Float] = [], gone = false
            let (s, q) = record(40) { t in
                alone(gone ? nil : v)
                v.health = 100
                v.pos = Street.at(-430 + 22 * t, 2.1)
                v.vel = Street.d * 22
                v.heading = along
                ds.append(dist(v.pos, g.audio.scene?.ear ?? .zero))
                if t > 37 { gone = true }
            }
            show("siren_far", s, q, -30, -8)
            func halves(_ x: Sound) -> [Float] {
                let p = x.power
                return stride(from: 0, to: p.count - 4, by: 5).map { Sound.lu(p[$0..<($0 + 5)].reduce(0, +) / 5) }
            }
            let a = halves(q[0]).map { $0 + 93 }, m = halves(s)
            var up: Float = 0, down: Float = 0
            for i in 1..<m.count {
                up = max(up, m[i] - m[i - 1])
                down = max(down, m[i - 1] - m[i])
            }
            let first = a.firstIndex { $0 > 40 } ?? 0
            log(
                "      distance:siren dB(A)/all LUFS "
                    + stride(from: 0, to: m.count, by: 2).map {
                        String(format: "%.0f:%.0f/%.0f", ds[min(ds.count - 1, $0 * 30)], a[$0], m[$0])
                    }.joined(separator: " "))
            check(
                ds[min(ds.count - 1, first * 30)] > 300,
                String(format: "a siren is first heard at %.0f m", ds[min(ds.count - 1, first * 30)]))
            check(
                up < 6 && down < 6,
                String(format: "it comes and goes without a step: at most %.1f dB up and %.1f dB down in half a second", up, down))
        }
        // a job begins, is done, and another one fails: each has its short piece of music
        if on("jobs") {
            place(Street.at(60, -9), along, 10, 0)
            let M = g.missions!, index = M.index, money = g.player.money
            func piece(_ n: String, _ act: () -> Void) {
                act()
                _ = record(0.5)
                let x = g.audio.mixer, there = x.streams.map { $0.pack.reel("sting.\(n)") >= 0 } ?? false
                let heard = (0..<2).contains { k in
                    let r = Int(x.frame.pointee.feeds[Feeds.stings + k].reel)
                    return r >= 0 && x.streams!.pack.index.reels[r].name.hasPrefix("sting.\(n)")
                }
                check(heard == there, "a job, \(n): \(there ? "its piece of music sounds" : "no recording, the signal of the game stays")")
            }
            piece("mission") { M.start(M.list[0]) }
            piece("done") { M.finish() }
            piece("failed") {
                M.start(M.list[0])
                M.fail("test")
            }
            M.index = index
            g.player.money = money
        }
        // how soon the same recording comes back: two minutes on the terrace, then the own steps
        if on("repeats") {
            place(stand, headingOf(norm(seat - stand)), 16, 0)
            _ = record(4, solo: false)
            let S = g.audio.scene!
            S.record = true
            let n0 = S.picks.count
            sim(120)
            let l = S.picks[n0...].compactMap { p in g.audio.bank.whose(p.clip).map { ($0.0, $0.1, p.t) } }
            place(Street.at(62, -10), along, 11, 0)
            _ = record(1, solo: false)
            let n1 = S.picks.count
            sim(
                16,
                each: {
                    g.input.ly = 0.42
                    around()
                })
            g.input.ly = 0
            sim(8, [13], each: around)
            g.input.shift = true
            sim(8, [13], each: around)
            g.input.shift = false
            let w = S.picks[n1...].compactMap { p in g.audio.bank.whose(p.clip).map { ($0.0, $0.1, p.t) } }
            for (n, keys, l, need) in [
                ("voices", [Snd.man, .woman], l, Float(25)), ("cups", [.cup], l, 25), ("cutlery", [.cutlery], l, 25),
                ("own steps walking", [.walk], w, 2.5), ("own steps running", [.run], w, 1.4)
            ] {
                var last: [String: Float] = [:], gaps: [Float] = [], kinds = Set<String>(), c = 0
                for x in l where keys.contains(where: { $0.rawValue == x.0 / 32 }) {
                    let id = "\(x.0)/\(x.1)"
                    c += 1
                    kinds.insert(id)
                    if let o = last[id] { gaps.append(x.2 - o) }
                    last[id] = x.2
                }
                gaps.sort()
                let mid = gaps.isEmpty ? 999 : gaps[gaps.count / 2], low = gaps.isEmpty ? 999 : gaps[gaps.count / 10]
                check(
                    c > 5 && mid >= need,
                    String(
                        format: "\(n): %d sounded out of %d recordings; the same one again after %.0f s (middle), %.1f s (shortest tenth)",
                        c, kinds.count, mid, low))
            }
        }
        if let missing = requested.first { stop("unknown street check \(missing)", unknown: true) }
        if !took.isEmpty {
            let c = took.sorted(), m = c.reduce(0, +) / Double(c.count)
            check(
                m < 1740,
                String(
                    format: "sound costs %.0f us for 512 samples on average, %.0f at worst of 100: %.1f %% of one core", m,
                    c[c.count * 99 / 100], m / 116.1))
            let w = g.audio.scene!.cost.sorted()
            if !w.isEmpty {
                log(
                    String(
                        format: "listening to the street costs the game %.3f ms a picture on average, %.3f at worst of 100, most %.2f",
                        w.reduce(0, +) / Double(w.count), w[w.count * 99 / 100], w.last!))
            }
        }
        for l in table { log(l) }
    }

    /// takes every car and everybody away from here, picture by picture
    static func deserted(_ p: V2) {
        g.popT = 99
        g.vehicles.removeAll { v in
            if dist(v.pos, p) > 200 { return false }
            v.node.removeFromParentNode()
            return true
        }
        for q in g.peds where !q.mission { g.removePed(q) }
        g.peds.removeAll { $0.removed }
    }
    /// whoever walks against a table or a tree turns until the way is free
    static func around() {
        stuck = len(g.player.velocity) < 0.6 ? stuck + 1 : 0
        if stuck == 45 { (g.yaw, stuck) = (g.yaw + 2.2, 0) }
    }
    private static var stuck = 0
    /// Steps of other people against the feet in the picture: an ankle that swings forward and suddenly stands still, and a step that is heard.
    static func soles(_ along: Float) {
        place(V2(-57, 125), along, 11, 0)
        _ = record(4, solo: false)
        let S = g.audio.scene!
        S.record = true
        /// one person: where both ankles are, whether they are on their way, when they came to rest, and how many pictures nothing moved
        struct Walk { var at: [V2], swings = [false, false], rests: [Float] = [], still = 0, frozen: Float = -9 }
        var walks: [ObjectIdentifier: Walk] = [:], beats: [(who: ObjectIdentifier, t: Float)] = [], n = S.steps.count
        _ = record(30, solo: false) { t in
            for p in g.peds where !p.out && dist(p.pos, S.ear) < 19 {
                guard let m = p.fig.scan?.motion, m.leads else { continue }
                let id = ObjectIdentifier(p), now = m.s.map { V2($0.a.x, $0.a.z) }
                guard var w = walks[id] else {
                    walks[id] = Walk(at: now)
                    continue
                }
                // whoever is far off or hidden is drawn only now and then, and cannot be measured by the picture
                w.still = now == w.at ? w.still + 1 : 0
                if w.still > 1 { w.frozen = t }
                for i in 0..<2 {
                    let v = dist(now[i], w.at[i]) * 60
                    if w.swings[i] && v < 0.12 { w.rests.append(t) }
                    w.swings[i] = v > 1 || w.swings[i] && v >= 0.12
                }
                w.at = now
                walks[id] = w
            }
            for s in S.steps[n...] where !s.own {
                guard let p = g.peds.first(where: { $0.pos == s.p }), let w = walks[ObjectIdentifier(p)], t - w.frozen > 0.5 else {
                    continue
                }
                if p.fig.scan?.motion?.leads == true { beats.append((ObjectIdentifier(p), t)) }
            }
            n = S.steps.count
        }
        var off: [Float] = []
        for b in beats where b.t > 0.5 && b.t < 29.5 {
            guard let w = walks[b.who], w.frozen < b.t - 0.5 || w.frozen > b.t + 0.2 else { continue }
            guard let l = w.rests.min(by: { abs($0 - b.t) < abs($1 - b.t) }) else { continue }
            off.append(b.t - l)
        }
        let near = off.filter { abs($0) < 0.034 }.count, mid = off.isEmpty ? 9 : off.sorted()[off.count / 2]
        check(
            off.count > 40 && near * 10 >= off.count * 9 && abs(mid) < 0.03,
            "steps of \(Set(beats.map(\.who)).count) others: \(near) of \(off.count) within two pictures of a foot that comes to rest, in the middle \(Int(mid * 1000)) ms late"
        )
    }
    /// The bang of a car door against the door in the picture, and what follows it.
    static func latches(_ p: V2) {
        for (n, inside) in [("getting in", true), ("getting out", false)] {
            if inside {
                place(g.walkSpot(p), 0, 14, 0)
                _ = record(1, solo: false)
                drop(.sedan, p, 5)
            }
            let S = g.audio.scene!
            S.record = true
            S.heard = [:]
            let l0 = S.log.count
            guard let v = g.player.vehicle else { return check(false, "\(n): there is a car") }
            // she has just got in, and the door still stands open
            if !inside { g.exitCar() }
            var shut: Float = -1, was = false
            let t0 = S.t
            _ = record(4, solo: false) { _ in
                let open = g.doors.contains { $0.v === v }
                if was && !open { shut = S.t }
                was = open
            }
            let bang = S.log[l0...].first { $0.1 == "bang" }?.0 ?? -9, starter = S.log[l0...].first { $0.1 == "starter" }?.0
            check(
                shut > 0 && abs(bang - shut) < 0.05 && (S.heard["door"]?.0 ?? 0) >= (inside ? 1 : 2),
                String(
                    format: "\(n): the door is shut after %.2f s and bangs %.0f ms later (50), \(S.heard["door"]?.0 ?? 0) sounds",
                    shut - t0, (bang - shut) * 1000))
            if inside, let q = starter { check(q > bang, String(format: "the starter follows the bang after %.2f s", q - bang)) }
        }
    }
    /// what goes on sounding at a spot: a car alarm, a burning car, a bicycle that rolls, water
    static func spots(_ along: Float) {
        place(Street.at(60, -9), along, 11, 0)
        _ = record(2, solo: false)
        let S = g.audio.scene!, m = g.audio.mixer
        func on(_ s: Snd, _ sub: Int = 0) -> [Emitter] {
            (0..<Int(m.frame.pointee.slots)).map { m.slot[$0] }.filter { $0.kind == .loop && $0.key == Int32(Bank.key(s, sub)) }
        }
        let v = g.spawnCar(.sport, 0, Street.at(66, -2), along)
        v.mission = true
        check(on(.alarm).isEmpty && on(.fire).isEmpty, "at first no alarm and no fire")
        S.alarm(v, 3)
        let (_, a) = record(2)
        check(on(.alarm).count == 1 && a[0].lufs + 93 > 62, String(format: "a car alarm 9 m away: %.0f dB(A)", a[0].lufs + 93))
        _ = record(2, solo: false)
        check(on(.alarm).isEmpty, "it ends")
        v.dead = true
        v.burning = 0.1
        _ = record(1, solo: false)
        let e = on(.fire)
        check(e.count == 1 && dist(e[0].p, v.pos) < 0.5, "a burning car crackles where it stands")
        v.burning = 15
        _ = record(0.5, solo: false)
        check(on(.fire).isEmpty, "burnt out, it is silent")
        // fountains, wherever this town has them
        let l = S.near(.pool, S.ear, 4000)
        if let p = l.min(by: { dist($0, S.ear) < dist($1, S.ear) }) {
            place(g.walkSpot(p + V2(6, 0)), 0, 23, 0)
            let (_, q) = record(5)
            check(
                on(.water).count > 0 && q[1].lufs > -70,
                String(format: "a fountain at (%.0f, %.0f): %.0f dB(A) from %.0f m", p.x, p.y, q[1].lufs + 93, dist(p, S.ear)))
        } else {
            log("this town has no fountain")
        }
        var rolls = 0, seen = 0
        place(Street.at(60, -9), along, 11, 0)
        _ = record(40, solo: false) { _ in
            rolls = max(rolls, on(.freewheel).count)
            seen = max(seen, g.life.riders.all.filter { $0.v.bike >= 0 && dist($0.v.pos, S.ear) < 22 }.count)
        }
        log("      in 40 s \(seen) bicycles at once within 22 m, \(rolls) of them heard rolling")
    }

    /// The way to the loudspeaker without a loudspeaker: the same node inside a sound engine that renders into memory. No device is opened.
    static func through() {
        let e = AVAudioEngine(), m = Mixer(), f = AVAudioFormat(standardFormatWithSampleRate: Double(SR), channels: 2)!
        m.hand = 1
        m.frame.pointee.bed = SIMD4(repeating: loud(62))
        m.commit()
        do {
            try e.enableManualRenderingMode(.offline, format: f, maximumFrameCount: 1024)
            let n = Audio.source(m, f)
            e.attach(n)
            e.connect(n, to: e.mainMixerNode, format: f)
            try e.start()
            let b = AVAudioPCMBuffer(pcmFormat: f, frameCapacity: 1024)!
            var s = Sound()
            for k in 0..<200 {
                let c = AVAudioFrameCount([512, 471, 1024, 256][k % 4])
                if try e.renderOffline(c, to: b) != .success { break }
                s.l.append(contentsOf: UnsafeBufferPointer(start: b.floatChannelData![0], count: Int(b.frameLength)))
                s.r.append(contentsOf: UnsafeBufferPointer(start: b.floatChannelData![1], count: Int(b.frameLength)))
                m.commit()
            }
            e.stop()
            check(
                s.finite && s.lufs > -40 && s.lufs < -20 && s.clicks() == 0,
                String(format: "through the sound system: %.1f s, %.1f LUFS, %d clicks", s.secs, s.lufs, s.clicks()))
        } catch { check(false, "through the sound system: \(error)") }
    }
    /// Headphones in and out, and a loudspeaker that will not start, again without a device: the whole of `Audio` runs, its last step writes into memory.
    static func change() {
        let a = Audio(silent: false, memory: true)
        a.filled.wait()
        func hear() -> Float {
            a.mixer.frame.pointee.bed = SIMD4(repeating: loud(62))
            let b = AVAudioPCMBuffer(pcmFormat: a.engine.manualRenderingFormat, frameCapacity: 1024)!
            var s = Sound()
            for _ in 0..<60 {
                a.mixer.commit()
                if (try? a.engine.renderOffline(1024, to: b)) != .success { return -99 }
                s.l.append(contentsOf: UnsafeBufferPointer(start: b.floatChannelData![0], count: 1024))
                s.r.append(contentsOf: UnsafeBufferPointer(start: b.floatChannelData![1], count: 1024))
            }
            return s.lufs
        }
        func wait(_ q: Double) { RunLoop.main.run(until: Date().addingTimeInterval(q)) }
        let l0 = hear()
        a.engine.stop()
        let dead = !a.engine.isRunning
        NotificationCenter.default.post(name: .AVAudioEngineConfigurationChange, object: a.engine)
        wait(0.3)
        let l1 = hear()
        check(
            dead && a.changes == 1 && a.engine.isRunning && l0 > -40 && abs(l1 - l0) < 3,
            String(format: "sound returns after the output changes (%.1f, then %.1f LUFS)", l0, l1))
        a.engine.stop()
        var n = 0
        a.ignite = {
            n += 1
            if n < 3 { throw NSError(domain: "test", code: -10875) }
            try a.engine.start()
        }
        a.resume()
        wait(2.5)
        let l2 = hear()
        check(
            a.engine.isRunning && a.trouble.count == 2 && l2 > -40,
            String(format: "a loudspeaker that fails twice is reported (%d lines) and tried again (%.1f LUFS)", a.trouble.count, l2))
        a.shutdown()
    }
    /// every sound the game can wish for is heard, on foot
    static func wishes() {
        begin()
        g.audio.filled.wait()
        place(V2(-57, 125), headingOf(Street.d), 11, 0)
        _ = record(1)
        for s in Audio.S.allCases where s != .door && s != .step {
            let b0 = g.audio.mixer.fate.0
            g.audio.oneShot(s)
            let (_, q) = record(0.5)
            let top = max(q[3].peak, q[7].peak)
            check(g.audio.mixer.fate.0 > b0 && top > 0.002, String(format: "wish \(s): peak %.3f", top))
        }
        // doors and steps come from what really happens: getting in, walking
        let S = g.audio.scene!
        S.record = true
        let k0 = S.steps.count
        _ = record(2, keys: [13], solo: false)
        check(S.steps.count > k0 + 2, "steps while walking")
        S.heard = [:]
        drop(.sedan, V2(-700, -455), 5)
        _ = record(2.5, solo: false)
        check(g.player.vehicle != nil && S.heard["door"]?.0 == 2, "getting in: the latch and the door")
        S.heard = [:]
        g.exitCar(force: true)
        _ = record(2.5, solo: false)
        check(S.heard["door"]?.0 == 2, "getting out: the latch and the door")
    }

    /// the radio and the plain signals, without a device
    static func sound() {
        let c0 = CACurrentMediaTime(), a = Audio(silent: true), c1 = CACurrentMediaTime()
        a.filled.wait()
        let c2 = CACurrentMediaTime()
        let w = SoundScene(g, a), c3 = CACurrentMediaTime()
        _ = w
        log(
            String(
                format:
                    "start: sounds %.1f ms, the listener in the street %.1f ms on the game's thread; the store of sounds %.2f s beside it",
                (c1 - c0) * 1000, (c3 - c2) * 1000, c2 - c0))
        a.broadcast()
        through()
        change()
        wishes()
        let t0 = Date()
        while a.stations.contains(where: { $0 == nil }) && Date().timeIntervalSince(t0) < 60 {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        for k in 0..<3 {
            guard let b = a.stations[k] else {
                check(false, "radio \(k) composed")
                continue
            }
            let n = b.n
            var s = Sound()
            s.l = (0..<n).map { Float(b.l[$0]) / 32767 }
            s.r = (0..<n).map { Float(b.r[$0]) / 32767 }
            check(s.finite && s.peak > 0.1 && s.peak <= 1, String(format: "radio %d: %.0f s, peak %.2f", k, s.secs, s.peak))
            a.tune(k + 1)
            let m = Mixer()
            m.hand = 1
            m.station(k, b.l, b.r, n)
            m.frame.pointee.station = Int32(k + 1)
            m.frame.pointee.radio = 0.289
            var o = Sound()
            for _ in 0..<300 {
                m.commit()
                m.render(L, R, 735)
                o.l.append(contentsOf: UnsafeBufferPointer(start: L, count: 735))
            }
            var best: Float = 0, gain: Float = 0
            for d in 80..<96 {
                let x = o.l[(22050 + d)..<(200000 + d)], y = s.l[22050..<200000], c = Sound.corr(x, y)
                if c > best {
                    best = c
                    var p: Float = 0, q: Float = 0
                    for i in 0..<x.count {
                        p += x[x.startIndex + i] * x[x.startIndex + i]
                        q += y[y.startIndex + i] * y[y.startIndex + i]
                    }
                    gain = (p / q).squareRoot()
                }
            }
            check(
                best > 0.99 && abs(20 * log10(gain / 0.289)) < 0.1,
                String(format: "radio %d comes out as composed: match %.4f, level %+.2f dB", k, best, 20 * log10(gain / 0.289)))
        }
        for s in Audio.S.allCases {
            let b = a.effect(s)
            var p: Float = 0
            for i in 0..<Int(b.frameLength) { p = max(p, abs(b.floatChannelData![0][i])) }
            check(p > 0.02 && p <= 1, String(format: "signal \(s): peak %.2f", p))
        }
    }
}

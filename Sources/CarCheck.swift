import Foundation
import Metal
import QuartzCore
import simd

/// Vehicles as the player meets them, in real time: `cars cam+take+bump+near+cost`. The eye beside a bus, taking over a bus full of people, what touches first in a bump, when the finest versions are there, and what a vehicle at arm's length costs
extension SelfTest {
    static func meet(_ what: String) {
        let env = ProcessInfo.processInfo.environment
        begin()
        g.missions.lines = []
        g.missions.clean()
        g.missions.cooldown = 9999
        noHud = true
        g.fixedRain = env["RAIN"].flatMap { Float($0) } ?? 0
        g.sky.hour = env["HOUR"].flatMap { Float($0) } ?? 10
        g.weather(0)
        g.sky.stale = true
        g.player.hp = 1e6
        let P = g.player, at = V2(-60, 125), on = Set(what.split(separator: "+").map(String.init))
        requireNames(Array(on), ["cam", "take", "bump", "step", "times", "near", "cost"])
        func alone(_ k: Kind?, _ c: Int = 4) -> Vehicle {
            P.vehicle = nil
            put(at, 0)
            clear()
            let s = g.roadSpot(at), v = g.spawnCar(k ?? .hatch, c, s.0, s.1)
            v.mission = true
            if k == nil {
                v.node.isHidden = true
                v.pos += V2(0, 500)
                v.place()
            }
            return v
        }
        func clear() {
            g.vehicles.removeAll {
                $0.node.removeFromParentNode()
                return true
            }
            for q in g.peds { g.removePed(q) }
            g.peds.removeAll()
        }
        func others(_ v: Vehicle) {
            g.vehicles.removeAll {
                if $0 !== v && dist($0.pos, v.pos) < 60 {
                    $0.node.removeFromParentNode()
                    return true
                }
                return false
            }
        }
        func now(_ n: String, _ frames: Int = 1) {
            r.resize(big, big * 5 / 8, sharp)
            r.save(g.scene, time: g.time, hud: nil, to: out + "/" + n + ".jpg", frames: frames)
        }
        func eye(_ e: V2, _ up: Float, _ to: V2, _ aim: Float, _ fov: Float) {
            let y = City.ground(e)
            g.scene.cam.pos = v3(e, y + up)
            g.scene.cam.look = v3(to, City.ground(to) + aim)
            g.scene.cam.fieldOfView = fov
            g.camPos = g.scene.cam.pos
            g.scene.cut = true
        }
        if on.contains("cam") {
            var bad = 0, all = 0, close: Float = 9
            for k in [Kind.bus, .van, .hatch] {
                let v = alone(k)
                v.driver = nil
                let f = v.fwd, R = perp(f)
                for side in [Float(-1), 1] {
                    for along in [Float(-0.8), -0.3, 0.2, 0.75] {
                        for turn in 0..<12 {
                            P.pos = v.pos + R * side * (v.hw + 0.7) + f * along * v.hl
                            P.y = City.ground(P.pos)
                            g.yaw = v.heading + Float(turn) / 12 * 2 * .pi
                            g.pitch = [0.10, 0.45, -0.15][turn % 3]
                            g.sinceMouse = 0
                            g.camDist = 4
                            for _ in 0..<40 {
                                g.sinceMouse = 0
                                g.camera(1 / 60)
                            }
                            let c = g.scene.cam.pos, q = V2(c.x, c.z)
                            all += 1
                            let head = v3(P.pos, P.y + 1.62)
                            if v.contains(q, 0.05) && c.y > v.y && c.y < v.y + v.spec.H
                                || (0..<40).contains(where: {
                                    let m = mix3(head, c, Float($0) / 40)
                                    return v.contains(V2(m.x, m.z), -0.05) && m.y < v.y + v.spec.H - 0.05
                                })
                            {
                                bad += 1
                            }
                            close = min(close, simd_distance(c, v3(P.pos, P.y + 1.6)))
                            if k == .bus && side < 0 && along == 0.75 && (turn == 2 || turn == 5) {
                                g.atmosphere(0)
                                shot("cam_\(k)_\(turn)", 20)
                            }
                        }
                    }
                }
            }
            check(
                bad == 0,
                String(
                    format:
                        "the eye of whoever stands beside a vehicle stays outside it: inside in %d of %d places, nearest to the player %.2f m",
                    bad, all, close))
        }
        if on.contains("take") {
            let v = alone(.bus)
            v.driver = Driver(.cruise, seed: v.id)
            v.driver!.limit = 0
            let s = v.pos
            P.pos = s - perp(v.fwd) * (v.hw + 1.2) + v.fwd * 4.2
            P.heading = headingOf(perp(v.fwd))
            g.yaw = v.heading + 0.9
            g.pitch = 0.1
            g.sinceMouse = 0
            func hold() {
                g.sinceMouse = 0
                v.vel = .zero
                others(v)
            }
            live(0.5, hold)
            now("take_0")
            let shell = v.shell.geometry, load = v.riders, driver = g.riders.driver(v)?.who.name
            let asked = Date()
            while CarDoor.of(.bus, g.models) == nil && -asked.timeIntervalSinceNow < 5 { usleep(4000) }
            g.input.hit("use")
            sim(7, until: { P.vehicle === v }, each: hold)
            check(
                P.vehicle === v && v.shell.lodSource === shell
                    && g.doors.contains {
                        $0.v === v && $0.cut.side < 0 && $0.node.lodSource === shell && $0.node.lods.count == v.shell.lods.count
                    }, "the player boards through the front bus door")
            if let driver {
                check(
                    g.peds.filter { $0.fig.scan?.who.name == driver && $0.fig.scan?.turnTo?.out == true }.count == 1,
                    "one driver leaves from the seat")
            }
            var stays = true
            func riding() {
                hold()
                let seated = g.riders.driver(v)
                if v.riders !== load || load?.isHidden != false || !P.fig.node.isHidden || (seated != nil) == (v.body?.isHidden == false) {
                    stays = false
                }
            }
            for (i, t) in [Float(0.05), 0.55, 0.6, 0.8, 1.2, 2.0].enumerated() {
                live(t, riding)
                now("take_\(i + 1)")
            }
            check(
                stays && P.mount == nil && v.shell.geometry === shell && v.shell.lodSource == nil,
                "one driver and the same passengers throughout boarding")
            g.input.rt = 1
            live(3, { others(v) })
            g.input.rt = 0
            now("take_7")
            g.exitCar(force: true)
        }
        if on.contains("bump") {
            for k in [Kind.bus, .police, .sport] {
                let v = alone(k)
                v.driver = nil
                let o = g.spawnCar(.sedan, 2, v.pos + v.fwd * (v.hl + 5.5), v.heading)
                P.pos = v.pos - v.fwd * 25
                P.vehicle = v
                for _ in 0..<Int(3.4 / Chassis.h) {
                    v.throttle = 0
                    v.vel = v.fwd * 1.2
                    _ = v.step(g.city, 0)
                    if Vehicle.collide(v, o, g.city) > 0 { break }
                }
                v.vel = .zero
                o.vel = .zero
                v.place()
                o.place()
                var tip: Float = 0
                for q in CarModels.shape(k, 1, false).v where q.py < 1.4 { tip = max(tip, q.pz) }
                let gap = dist(v.pos, o.pos) - tip - 2.36
                check(gap > -0.08, String(format: "%@ and the car ahead touch with their bumpers: %.2f m apart", "\(k)", gap))
                let mid = v.pos + v.fwd * v.hl
                eye(mid - perp(v.fwd) * 4.2 + v.fwd * 0.3, 1.3, mid, 0.75, 50)
                P.vehicle = nil
                g.atmosphere(0)
                shot("bump_\(k)", 20)
            }
        }
        // the last change of shape: just before and just after it, as large as each other. `now` leaves out the metres in which both are drawn
        if on.contains("step") {
            for (hr, w, n) in [(Float(10), Float(0), "day"), (22.5, 0, "night")] where env["ONLY"].map({ $0 == n }) ?? true {
                g.sky.hour = hr
                g.fixedRain = w
                g.weather(0)
                g.sky.stale = true
                for k in (env["KINDS"] ?? "police,sedan,sport,hatch,van,bus").split(separator: ",").compactMap({ q in
                    Kind.allCases.first { "\($0)" == q }
                }) {
                    let v = alone(k, 0)
                    v.driver = Driver(.cruise, seed: 7)
                    let D: Float = k == .bus ? 60 : 46, f = v.fwd, R = perp(f)
                    for (i, d) in [D * 0.86, D * 0.95, D * 1.03].enumerated() {
                        let to = v.pos, e = to + norm(f - R * (k == .bus ? 0.24 : 0.35)) * d
                        P.pos = e
                        eye(e, 1.7, to, k == .bus ? 1.55 : 0.75, 2 * atan((k == .bus ? 3.0 : 2.0) / d) * 180 / .pi)
                        g.atmosphere(0)
                        if !v.shell.isHidden { shot("step_\(k)_\(n)_\(i)", 24) }
                    }
                }
            }
        }
        if on.contains("times") {
            for (n, w) in [
                ("police", CarModels.What.body(.police, 0)), ("bus", .body(.bus, 0)), ("sport", .body(.sport, 0)), ("van", .body(.van, 0)),
                ("hatch", .body(.hatch, 0)), ("sedan", .body(.sedan, 0)), ("wheel", .wheel(.sedan, 0, 0)), ("driver", .driver(0, 1, 0)),
                ("rider", .rider(1, 0))
            ] as [(String, CarModels.What)] {
                let a = CACurrentMediaTime(), m = CarModels.make(w), b = CACurrentMediaTime(), q = m.raw(), c = CACurrentMediaTime(),
                    o = CarOrder.tidy(q, group: true), e = CACurrentMediaTime()
                var kept = -1.0
                if env["PANAME_NEAR"] != nil, case .body = w {
                    _ = NearStore.get(w) { o }
                    let t = CACurrentMediaTime()
                    var hit = true
                    let r = NearStore.get(w) {
                        hit = false
                        return o
                    }
                    kept = CACurrentMediaTime() - t
                    check(
                        hit && o.0.count == r.0.count && o.1 == r.1 && o.2 == r.2 && o.3 == r.3,
                        "\(n) comes back from disk as it was, in \(Int(kept * 1000)) ms")
                }
                log(
                    String(
                        format: "%@: shape %.2f s, packing %.2f s, order %.2f s, %d corners, %d triangles", n, b - a, c - b, e - c,
                        o.0.count, (o.1.count + o.2.count + o.3.count) / 3))
            }
        }
        // how long a kind is seen in its street version after one starts to walk up to it from far away, each of them new
        if on.contains("near") {
            for k in [Kind.police, .bus, .sport, .van] {
                let v = alone(k)
                v.driver = Driver(.cruise, seed: v.id)
                let g0 = v.shell.geometry!, stand = v.shell.lods[0].1, a = CACurrentMediaTime()
                var d: Float = 30, first = -1.0, part = 0, seen: Float = 0
                func ready() -> Bool { g0.vb !== stand.vb || g0.vo != stand.vo }
                if ready() {
                    first = 0
                    seen = d
                }
                while CACurrentMediaTime() - a < 20 {
                    d = max(1.6, d - 4.5 / 60)
                    let e = v.pos + v.fwd * (v.hl + d) - perp(v.fwd) * 1.2
                    eye(e, 1.65, v.pos + v.fwd * v.hl * 0.6, k == .bus ? 1.6 : 0.8, 55)
                    g.scene.cut = false
                    g.atmosphere(1 / 60)
                    g.time += 1 / 60
                    usleep(14500)
                    if first < 0 && ready() {
                        first = CACurrentMediaTime() - a
                        seen = d
                    }
                    if d <= 1.6 && part == 0 {
                        part = 1
                        now("near_\(k)_a", 10)
                    }
                    if first >= 0 && part == 1 { break }
                }
                log(
                    String(
                        format: "%@: finest body after %.1f s, %.1f m away, near store %.0f MB", "\(k)", first, seen,
                        Double(g.models.nearSize) / 1e6))
                if k != .bus { check(first >= 0 && seen > 1.7, "the finest \(k) is there before one stands in front of it") }
                g.models.settle(g.vehicles, g.scene.cam.pos)
                now("near_\(k)_b", 10)
            }
        }
        if on.contains("cost") {
            let W = 2784, H = 1604,
                d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: W, height: H, mipmapped: false)
            d.usage = [.renderTarget, .shaderRead]
            d.storageMode = .private
            let tx = GPU.need(r.dev.makeTexture(descriptor: d))
            r.resize(W, H, sharp)
            var best: [String: Double] = [:], pass: [String: [String: Double]] = [:]
            for (hr, w, n) in [(Float(11), Float(0), "day"), (22.5, 1, "night")] {
                g.sky.hour = hr
                g.fixedRain = w
                g.weather(0)
                g.sky.stale = true
                for _ in 0..<(env["ROUNDS"].flatMap { Int($0) } ?? 3) {
                    for q in (env["ONLY"] ?? "none,hatch,police,bus,bus-people,bus-lights,bus-glass").split(separator: ",").map(String.init)
                    {
                        let k = Kind.allCases.first { "\($0)" == q.split(separator: "-")[0] }, v = alone(k)
                        if k != nil { v.driver = Driver(.cruise, seed: 7) }
                        let s = g.roadSpot(at), f = headingVec(s.1), R = perp(f)
                        let e = s.0 - R * ((k == nil ? 0.9 : v.hw) + 3) + f * 1
                        P.pos = e - R * 3
                        var ms: [Double] = []
                        r.passMS = [:]
                        func frame(_ keep: Bool) {
                            autoreleasepool {
                                g.time += 1 / 60
                                eye(e, 1.7, s.0 + f * 1, 1.0, 61)
                                g.scene.cut = false
                                g.atmosphere(1 / 60)
                                if q == "bus-people" { v.riders?.isHidden = true }
                                if q == "bus-lights" {
                                    g.scene.lights.removeAll { dist(V2($0.pos.x, $0.pos.z), v.pos) < 5.4 && $0.pos.y > v.y + 1.2 }
                                }
                                r.render(g.scene, time: g.time, dt: 1 / 60, hud: nil, target: tx, wait: true)
                                if keep { ms.append(r.gpuMS) }
                            }
                        }
                        frame(false)
                        g.models.settle(g.vehicles, g.scene.cam.pos)
                        let glass = v.shell.geometry!.blend
                        if q == "bus-glass" { v.shell.geometry!.blend = 0..<0 }
                        for i in 0..<70 { frame(i > 20) }
                        r.prof = true
                        for _ in 0..<25 { frame(false) }
                        r.prof = false
                        v.shell.geometry!.blend = glass
                        ms.sort()
                        let key = n + " " + q
                        best[key] = min(best[key] ?? 99, ms[ms.count / 4])
                        for (p, l) in r.passMS {
                            let m = l.sorted()[l.count / 4]
                            pass[key, default: [:]][p] = min(pass[key]?[p] ?? 99, m)
                        }
                    }
                }
            }
            for (k, b) in best.sorted(by: { $0.key < $1.key }) {
                let zero = pass[k.split(separator: " ")[0] + " none"] ?? [:]
                log(
                    String(format: "cost %@ %.1f ms", k.padding(toLength: 18, withPad: " ", startingAt: 0), b) + "  against none: "
                        + pass[k]!.map { ($0.key, $0.value - (zero[$0.key] ?? 0)) }.filter { abs($0.1) > 0.04 }.sorted { $0.1 > $1.1 }.map {
                            String(format: "%@ %+.2f", $0.0, $0.1)
                        }.joined(separator: ", "))
            }
        }
    }
}

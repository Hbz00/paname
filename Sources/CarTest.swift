import simd
import Foundation
import QuartzCore

/// Close-ups of vehicles: `own "hatch:4:front+rear+side;van:0:d30+n.front"`. Kind, paint number, then views; "n." in front of a view takes it at night, "b." with the brakes on, "i." or "j." turning right or left at walking pace, which must start the indicators, "o." with one of the town at the wheel instead of the player, "s." with the blue lights on, "x." burnt out (for good, so last), "e." a bus without passengers. A view of your own: "@a_b_up_aim_fov_to_tb", metres ahead of and to the right of the middle of the car, height, then the point looked at
extension SelfTest {
    static func cars(_ what: String) {
        let env = ProcessInfo.processInfo.environment, day = env["HOUR"].flatMap { Float($0) } ?? 16.5,
            all = ["front", "rear", "side", "nose"]
        let rainy = env["RAIN"] != nil
        begin()
        g.missions.lines = []
        g.missions.clean()
        g.missions.cooldown = 9999
        noHud = true
        g.fixedRain = env["RAIN"].flatMap { Float($0) } ?? 0
        g.sky.stale = true
        let at =
            env["STAGE"].map {
                let q = $0.split(separator: ",").map { Float($0) ?? 0 }
                return V2(q[0], q[1])
            } ?? V2(-95, 118)
        for s in what.split(separator: ";") {
            let f = s.split(separator: ":").map(String.init)
            guard let k = Kind.allCases.first(where: { "\($0)" == f[0] }) else {
                check(false, "no such vehicle \(f[0])")
                continue
            }
            let paint = f.count > 1 ? Int(f[1]) ?? 4 : 4, views = f.count > 2 ? f[2].split(separator: "+").map(String.init) : all
            g.sky.hour = day
            g.missions.clean()
            g.missions.cooldown = 9999
            if g.player.vehicle != nil { g.exitCar(force: true) }
            g.vehicles.removeAll {
                $0.node.removeFromParentNode()
                return true
            }
            for q in g.peds { g.removePed(q) }
            g.peds.removeAll()
            put(at, 0)
            drop(k, g.roadSpot(at).0, paint)
            if let y = f.count > 3 ? Int(f[3]) : nil, let v = g.player.vehicle { v.restyle(y) }
            sim(1.2)
            guard let v = g.player.vehicle else {
                check(false, "could not enter \(k)")
                continue
            }
            for z in g.vehicles where z !== v && dist(z.pos, v.pos) < 14 + v.hl { z.node.isHidden = true }
            g.player.fig.node.isHidden = k != .scooter
            g.models.settle([v], v3(v.pos, v.y))
            let B = g.models.bodies[k.rawValue * 2]!
            log("\(k): body \(B.lods.map { $0.tris }) at \(B.dist), wheel \(g.models.wheels[k.rawValue * 8]!.lods.map { $0.tris })")
            if env["PARTS"] != nil {
                let m = CarModels.shape(k, 0, false)
                for l in 0..<3 {
                    let a = CarModels.shape(k, l, false).raw(), t0 = CACurrentMediaTime(), b = CarOrder.tidy(a)
                    log(
                        String(
                            format: "  version %d: corners %d to %d, worked out per triangle %.2f to %.2f, in %.0f ms", l, a.0.count,
                            b.0.count, CarOrder.cost(a.1), CarOrder.cost(b.1), (CACurrentMediaTime() - t0) * 1000))
                }
                log(
                    "  "
                        + M.allCases.map { ($0, m.idx[$0.rawValue].count / 3) }.filter { $0.1 > 0 }.sorted { $0.1 > $1.1 }.map {
                            "\($0.0) \($0.1)"
                        }.joined(separator: ", "))
            }
            let w = v.fwd, r = perp(v.fwd), L = v.hl, W = v.hw, H = v.spec.H, big = max(1, H / 1.6)
            var turn: Float = 0
            func snap(_ n: String, _ a: Float, _ b: Float, _ up: Float, _ aim: Float, _ fov: Float, _ to: Float = 0, _ tb: Float = 0) {
                let e = v.pos + w * a + r * b, t = v.pos + w * to + r * tb
                g.scene.cam.pos = v3(e, v.y + up)
                g.scene.cam.look = v3(t, v.y + aim)
                g.scene.cam.fieldOfView = fov
                g.camPos = g.scene.cam.pos
                for z in g.vehicles where z !== v && dist(z.pos, e) < 5 + z.hl { z.node.isHidden = true }
                let was = (v.steer, v.vel)
                if turn != 0 {
                    v.steer = turn
                    v.vel = v.fwd * 4
                    while (g.time * 1.45).truncatingRemainder(dividingBy: 1) > 0.3 { g.time += 0.02 }
                }
                g.atmosphere(0)
                if turn != 0 { check(v.turnNodes.filter { $0?.isHidden == false }.count == 1, "one indicator is lit") }
                g.scene.cut = true
                shot(n, 40)
                (v.steer, v.vel) = was
            }
            for q in views {
                var n = q, night = false, stop = false
                turn = 0
                v.siren = false
                Vehicle.guests = true
                g.player.vehicle = v
                v.driver = nil
                while n.dropFirst().first == "." {
                    if n.hasPrefix("n.") { night = true }
                    if n.hasPrefix("b.") { stop = true }
                    if n.hasPrefix("e.") { Vehicle.guests = false }
                    if n.hasPrefix("o.") {
                        g.player.vehicle = nil
                        v.driver = Driver(.cruise, seed: v.id)
                    }
                    if n.hasPrefix("i.") { turn = 0.3 }
                    if n.hasPrefix("j.") { turn = -0.3 }
                    if n.hasPrefix("s."), k == .police, !v.dead {
                        v.siren = true
                        for _ in 0..<30 where v.flash(g.time) < 0 { g.time += 0.02 }
                    }
                    if n.hasPrefix("x."), !v.dead {
                        v.dead = true
                        v.driver = nil
                        v.wreck()
                        g.models.settle([v], v3(v.pos, v.y))
                    }
                    n = String(n.dropFirst(2))
                }
                let hr = night ? 22 : day
                if g.sky.hour != hr {
                    g.sky.hour = hr
                    g.sky.stale = true
                }
                v.brakeNode?.isHidden = !stop
                let id = "\(k)_\(q)" + (f.count > 3 ? "_\(f[3])" : "")
                switch n {
                case "front": snap(id, L + 2.15 * big, W + 2.05 * big, 1.45 * big, H * 0.42, 44)
                case "rear": snap(id, -L - 2.15 * big, W + 2.05 * big, 1.5 * big, H * 0.44, 44)
                case "left": snap(id, L + 2.15 * big, -W - 2.05 * big, 1.45 * big, H * 0.42, 44)
                case "side": snap(id, 0, W + 2.6 * L, 1.15 * big, H * 0.45, 44)
                case "nose": snap(id, L + 1.2 * big, 0.9 * big, 0.95 * big, H * 0.40, 42, L - 0.45)
                case "head": snap(id, L + 0.9 * big, 0, H * 0.55, H * 0.40, 60)
                case "tail": snap(id, -L - 1.6 * big, 0.5, 0.95 * big, H * 0.42, 50, -L)
                case "lamp": snap(id, L + 0.75, W * 0.9 + 0.35, 0.95 * big, H * 0.42, 34, L - 0.15, W * 0.7)
                case "taillamp": snap(id, -L - 0.75, W * 0.9 + 0.35, 1.0 * big, H * 0.50, 34, -L + 0.15, W * 0.7)
                case "wheel":
                    let p = CarModels.wheelPos(k)[0].z
                    snap(id, p + 0.45, W + 1.05, 0.62, v.spec.wheelR, 40, p, W)
                case "door": snap(id, 0.75, W + 1.35, 1.25 * big, 0.80 * big, 44, 0.05, W)
                case "cabin": snap(id, 0.55, W + 0.85, H * 0.95, H * 0.60, 48, 0.0, 0)
                // the windscreen, with the wipers half way or up
                case "screen", "up":
                    if n == "up" || rainy {
                        for _ in 0..<600 where !(n == "up" ? 2.42...2.46 : 2.24...2.28).contains(v.shell.sweep) { v.wipe(1, 1 / 60) }
                    }
                    if k == .bus {
                        snap(id, 8.8, 1.3, 2.5, 1.75, 40, 5.6, 0)
                    } else {
                        snap(id, L + 0.2, 0.75 * big, H * 1.25, H * 0.78, 46, 0.55 * L)
                    }
                case "dash": snap(id, L * 0.55, 0.75, H * 1.12, H * 0.62, 44, -0.2, -0.15)
                case "top": snap(id, L * 0.6, W + 1.6 * big, H + 2.4 * big, H * 0.4, 48)
                case "low": snap(id, L + 1.6 * big, W + 1.0 * big, 0.28, H * 0.36, 48)
                case "chase": snap(id, -L - 5.2, 0, 2.1 * big, 1.0 * big, 60, 3)
                case "wake":
                    let to = v.pos
                    v.pos -= v.fwd * 13
                    for _ in 0..<65 {
                        v.vel = v.fwd * 12
                        v.pos += v.vel / 60
                        g.atmosphere(1 / 60)
                        g.stepParticles(1 / 60)
                    }
                    v.pos = to
                    v.vel = V2(0, 0)
                    snap(id, -L - 5.0, 2.6, 1.5 * big, 0.6 * big, 50, 1)  // the mist behind the wheels in the rain
                case "d10": snap(id, 10, 3.4, 1.65, 0.8, 34)
                case "r10": snap(id, -10, 3.4, 1.65, 0.8, 34)
                case "d30": snap(id, 30, 3.4, 1.65, 0.8, 18)
                case "r30": snap(id, -30, 3.4, 1.65, 0.8, 18)
                case "d80": snap(id, 80, 3.4, 1.65, 0.8, 9)
                case "r80": snap(id, -80, 3.4, 1.65, 0.8, 9)
                default:
                    let f = n.dropFirst().split(separator: "_").map { Float($0) ?? 0 }
                    if n.hasPrefix("@") && f.count > 4 {
                        snap(id, f[0], f[1], f[2], f[3], f[4], f.count > 5 ? f[5] : 0, f.count > 6 ? f[6] : 0)
                    } else {
                        check(false, "no such view \(q)")
                    }
                }
            }
        }
    }

    /// the lettering of the vans lies on the paint everywhere: corners, middles of edges and middles of triangles, so nothing of it sinks where the skin is pressed
    static func letters() {
        var n = 0, low: Float = 9, under = 0
        check(BusCar.build(3, trace: false).idx[M.plate.rawValue].count == 12, "the distant bus has both number plates")
        for i in VanCar.trades.indices {
            for l in 0..<2 {
                let m = VanCar.livery(i, l), x = m.idx[M.paint.rawValue]
                func p(_ k: Int) -> V3 {
                    let q = m.v[Int(x[k])]
                    return V3(q.px, q.py, q.pz)
                }
                for k in stride(from: 0, to: x.count, by: 3) {
                    let a = p(k), b = p(k + 1), c = p(k + 2)
                    let ab: V3 = (a + b) * 0.5, bc: V3 = (b + c) * 0.5, ca: V3 = (c + a) * 0.5, mid: V3 = (ab + c * 0.5) / 1.5,
                        all: [V3] = [a, b, c, ab, bc, ca, mid]
                    for q in all {
                        let h = VanCar.hull.at(q)
                        n += 1
                        low = min(low, h)
                        if h < 0.0004 { under += 1 }
                    }
                }
            }
        }
        check(
            under == 0,
            String(format: "no letter on a van lies below its paint: %d of %d points, the lowest %.1f mm above it", under, n, low * 1000))
    }
}

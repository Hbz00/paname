import AppKit
import Metal
import simd
import Foundation

/// A sceptic's own sequences: `step nums:a,b` writes numbers, `step pics:a,b` film strips as the player sees them and from the side.
extension SelfTest {
    struct Try {
        var name: String, set: () -> Void, keys: (Float) -> Void, end: Float, from: Float = 0, every: Float = 0.1, count: Int = 12,
            side: Float = 1, wide: Float = 36, far: Float = 3.4, low: Bool = false, hour: Float = 11, rain: Float = 0,
            sideAt: (() -> (V2, Float))? = nil
    }
    static var car: Vehicle! = nil, camYaw: Float = 0, rnd = RNG(5), toggled: Float = 0, down: [UInt16] = [], uses = 0, nextUse: Float = 0
    static let KW: UInt16 = 13, KS: UInt16 = 1, KA: UInt16 = 0, KD: UInt16 = 2, SP: UInt16 = 49
    /// the soles of the shoes as they are drawn, which are not always those of the scan somebody comes from
    static var shoes: [String: [[Lab.Sole]]] = [:]
    static func drawn(_ name: String, _ n: Node) -> [[Lab.Sole]] {
        if let s = shoes[name] { return s }
        let s = Lab.soles(n)
        shoes[name] = s
        return s
    }
    static func mark(_ body: Body, _ name: String) -> String {
        let b = body, rig = b.rig
        var W = b.node.local, up = b.node.parent
        while let q = up {
            W = q.local * W
            up = q.parent
        }
        var B: [String] = [], R: [String] = []
        for k in marks {
            guard let i = rig.index("Bip01 " + k) else { continue }
            let m = W * rig.globals[i], c = m.columns.3, q = simd_normalize(simd_quatf(m))
            B.append("[\(n(c.x)),\(n(c.y)),\(n(c.z))]")
            R.append("[\(n(q.vector.x)),\(n(q.vector.y)),\(n(q.vector.z)),\(n(q.vector.w))]")
        }
        var S: [String] = []
        for s in drawn(name, b.node) {
            S.append(
                "["
                    + s.map { x in
                        var p = V4(0, 0, 0, 0)
                        for q in 0..<4 { p += rig.palette[x.b[q]] * V4(x.v, 1) * x.w[q] }
                        p.w = 1
                        let w = W * p
                        return "[\(n(w.x)),\(n(w.y)),\(n(w.z)),\(n(Floor.high(V2(w.x, w.z))))]"
                    }.joined(separator: ",") + "]")
        }
        let way = b.motion.map { m in m.s.map { "\"\($0.way)\"" }.joined(separator: ",") } ?? ""
        return
            "\"B\":[\(B.joined(separator: ","))],\"R\":[\(R.joined(separator: ","))],\"S\":[\(S.joined(separator: ","))],\"W\":[\(way)],\"turn\":\(b.turnTo == nil ? 0 : 1),\"L\":[\(rig.layers.map { "[\"\($0.clip.name)\",\(n($0.weight * $0.share))]" }.joined(separator: ","))]"
    }
    static func stamp(_ t: Float) {
        let P = g.player
        var body = P.fig.scan!, seat = 0
        if let v = P.vehicle, v.kind != .scooter {
            if let b = g.riders.driver(v) {
                body = b
                seat = 1
            } else {
                seat = 2
            }
        }
        let c = car.map { v in "[\(n(v.pos.x)),\(n(v.y)),\(n(v.pos.y)),\(n(v.heading)),\(n(v.hw)),\(n(v.hl)),\(n(v.speed))]" } ?? "null",
            d = g.doors.first.map { n($0.a.x) } ?? "0"
        write(
            "{\"s\":\"\(scen)\",\"t\":\(n(t)),\"p\":[\(n(P.pos.x)),\(n(P.y)),\(n(P.pos.y))],\"h\":\(n(P.heading)),\"v\":[\(n(P.velocity.x)),\(n(P.velocity.y))],\"air\":\(P.onGround ? 0 : 1),\"veh\":\(P.vehicle == nil ? 0 : 1),\"seat\":\(seat),\"go\":\(P.going == nil ? 0 : 1),\"mount\":\(P.mount == nil ? 0 : 1),\"door\":\(d),\"car\":\(c),\"cam\":[\(n(g.scene.cam.pos.x)),\(n(g.scene.cam.pos.y)),\(n(g.scene.cam.pos.z)),\(n(g.yaw))],\"look\":[\(n(g.lookAt.x)),\(n(g.lookAt.y)),\(n(g.lookAt.z))],"
                + mark(body, "f08") + "}")
    }
    static var shots: [[(Fitting.Skin, V3, Float, Float)]] = [], ring: [(Fitting.Skin, V3, Float, Float)] = [], after = 0,
        was: [simd_quatf] = []
    /// keeps the last pictures and, when an arm bone turns by more than 100 degrees from one picture to the next, the ones after it too
    static func watch(_ t: Float) {
        guard g.player.vehicle == nil, let b = g.player.fig.scan, let s = Fitting.skin(b.node, lod: 1) else { return }
        let q = ["L Forearm", "R Forearm", "L Hand", "R Hand"].compactMap { b.rig.index("Bip01 " + $0) }.map {
            simd_normalize(simd_quatf(b.rig.globals[$0]))
        }
        ring.append((s, V3(g.player.pos.x, g.player.y - Floor.high(g.player.pos), g.player.pos.y), g.player.heading, t))
        if ring.count > 9 { ring.removeFirst() }
        if after > 0 {
            after -= 1
            if after == 0 { shots.append(ring) }
        } else if was.count == q.count, let m = zip(q, was).map({ 2 * acos(min(1, abs(simd_dot($0.vector, $1.vector)))) }).max(), m > 1.75 {
            after = 4
            log(String(format: "flip %.2f s %.0f deg", t, m * 57.3))
        }
        was = q
    }
    static func press(_ k: [UInt16], _ shift: Bool = false) {
        hold(k)
        g.input.shift = shift
    }
    static func moment(_ t: Float, _ a: Float) -> Bool { abs(t - a) < 1 / 120 }
    static var kerbP = V2(0, 0), kerbO = V2(0, 1), wallP = V2(0, 0), wallN = V2(0, 1)
    static func find() {
        let c = Street.at(100, 0)
        var bk: Float = 1e9
        for b in g.city.blocks where dist(b.center, c) < 260 {
            let sg: Float = polyArea(b.curb) >= 0 ? 1 : -1
            for i in b.curb.indices {
                let p = b.curb[i], q = b.curb[(i + 1) % b.curb.count], L = dist(p, q)
                if L < 8 { continue }
                for k in stride(from: Float(4), to: L - 4, by: 1) {
                    let m = mix2(p, q, k / L)
                    var o = perp(norm(q - p)) * -sg
                    if !polyContains(b.curb, m + o * 0.1) { o = -o }
                    if g.curbHeight(m + o * 0.1) < 0.155 || g.curbHeight(m - o * 0.1) > 0.01 || dist(m, c) > bk { continue }
                    let e = norm(q - p)
                    if stride(from: Float(-3.5), to: 2.7, by: 0.3).allSatisfy({ s in
                        stride(from: Float(-3), to: 3.1, by: 1).allSatisfy { g.city.resolve(m + o * s + e * $0, 0.4) == nil }
                    }) {
                        bk = dist(m, c)
                        kerbP = m
                        kerbO = o
                    }
                }
            }
        }
        var foundWall = false
        for s in stride(from: Float(90), to: 130, by: 1) {
            let a = Street.at(s, 9), b = Street.at(s, 40), t = g.city.raycast(a, b)
            if t < 1 {
                let h = a + (b - a) * t
                let l = (-3...3).map { q -> Float in g.city.raycast(a + Street.d * Float(q), b + Street.d * Float(q)) }
                if l.allSatisfy({ abs($0 - t) < 0.01 }),
                    stride(from: Float(0.5), to: 4, by: 0.5).allSatisfy({ g.city.resolve(h - Street.r * $0, 0.3) == nil })
                {
                    foundWall = true
                    wallP = h
                    wallN = -Street.r
                    break
                }
            }
        }
        guard bk < 1e9 && foundWall else { stop("no clear kerb or wall for this test") }
        log("kerb \(kerbP) up \(kerbO); wall \(wallP) out \(wallN)")
    }
    static func here(_ p: V2, _ h: Float) {
        for q in g.peds { g.removePed(q) }
        g.peds.removeAll()
        for v in g.vehicles { v.node.removeFromParentNode() }
        g.vehicles.removeAll()
        g.player.pos = p
        g.player.y = Floor.high(p)
        g.player.heading = h
        g.yaw = h
        g.pitch = 0.12
        g.sinceMouse = 9
        g.player.velocity = .zero
        g.player.drive.place(h)
        g.player.fig.scan?.settle()
        g.camDist = 4
    }
    static func auto(_ k: Kind, _ p: V2, _ h: Float, _ lock: Bool = true) {
        car = g.spawnCar(k, 4, p, h)
        car.mission = true
        g.models.settle([car], v3(p, car.y))
        if CarDoor.has(k) {
            var i = 0
            while (CarDoor.of(k, g.models) == nil || k != .bus && CarDoor.of(k, g.models, -1) == nil) && i < 300 {
                usleep(20000)
                i += 1
            }
        }
    }
    static func tries() -> [Try] {
        let c = Street.at(100, 0), h = headingOf(Street.d), kh = headingOf(kerbO)
        var t: [Try] = []
        // 1 nervous fingers
        for seed in 1...3 {
            t.append(
                Try(
                    name: "nerves\(seed)",
                    set: {
                        here(c, h)
                        rnd = RNG(UInt64(seed) * 77)
                        toggled = 0
                        down = []
                    },
                    keys: { x in
                        if x >= toggled {
                            toggled = x + rnd.r(0.05, 0.30)
                            let k = [KW, KA, KS, KD][rnd.i(4)]
                            if let i = down.firstIndex(of: k) { down.remove(at: i) } else { down.append(k) }
                            if down.count > 2 { down.removeFirst() }
                            press(down, rnd.chance(0.3))
                        }
                    }, end: 14, from: 1, every: 0.08, count: 14, wide: 38, far: 3.8))
        }
        t.append(
            Try(
                name: "zigzag", set: { here(c, h) }, keys: { x in press(Int(x / 0.25) % 2 == 0 ? [KW, KA] : [KW, KD]) }, end: 6, from: 2,
                every: 0.0667, count: 12))
        t.append(
            Try(
                name: "adad", set: { here(c, h) }, keys: { x in press(Int(x / 0.35) % 2 == 0 ? [KA] : [KD]) }, end: 6, from: 2,
                every: 0.0667, count: 12))
        t.append(
            Try(
                name: "taptap", set: { here(c, h) },
                keys: { x in
                    let k = Int(x / 0.8), f = x - Float(k) * 0.8
                    press(f < 0.09 ? [[KW, KA, KS, KD, KS, KW, KD, KA][k % 8]] : [])
                }, end: 8, from: 0, every: 0.0667, count: 14))
        // 2 circles: the camera is turned with the mouse while W is held
        for (nm, w, sh, st) in [
            ("circle90", Float(90), false, Float(0)), ("circle200", 200, false, 0), ("circlesprint", 100, true, 0),
            ("circlewalk", 100, false, 0.36), ("spot", 400, false, 0.2)
        ] {
            t.append(
                Try(
                    name: nm, set: { here(c, h) },
                    keys: { x in
                        g.yaw = wrapPi(g.yaw + w * .pi / 180 / 60)
                        if st > 0 { g.input.ly = st } else { press([KW], sh) }
                    }, end: 6, from: 3, every: 0.0667, count: 12))
        }
        // 3 stopping while turning
        t.append(
            Try(
                name: "stopturn", set: { here(c, h) },
                keys: { x in
                    press(
                        x < 1.5
                            ? [KW]
                            : (x < 1.65 ? [KD] : (x < 3 ? [] : (x < 4.5 ? [KW] : (x < 4.7 ? [KS] : (x < 6 ? [] : (x < 7 ? [KA] : [])))))),
                        x > 3 && x < 4.6)
                }, end: 8.5, from: 1.45, every: 0.0667, count: 13))
        t.append(
            Try(
                name: "sprintcorner", set: { here(c - Street.d * 12, h) },
                keys: { x in press(x < 2.2 ? [KW] : (x < 3.2 ? [KD] : (x < 4.2 ? [KS] : [])), true) }, end: 5.5, from: 2.15, every: 0.0667,
                count: 13))
        t.append(
            Try(
                name: "slow", set: { here(c, h) }, keys: { x in g.input.ly = x < 2 ? 0.08 : (x < 5 ? 0.14 : (x < 8 ? 0.22 : 0)) }, end: 9,
                from: 5.2, every: 0.12, count: 12))
        // 4 walls
        let wh = headingOf(-wallN), wt = perp(wallN)
        t.append(
            Try(
                name: "wallhead", set: { here(wallP + wallN * 2.4, wh) },
                keys: { x in press(x < 3 ? [KW] : (x < 3.3 ? [KS] : (x < 6 ? [KW] : [])), x > 3.3) }, end: 7, from: 0.45, every: 0.0833,
                count: 14, far: 3.0))
        t.append(
            Try(
                name: "wallslide", set: { here(wallP + wallN * 1.6 - wt * 2, headingOf(norm(-wallN + wt * 1.0))) },
                keys: { x in press([KW], x > 2.5) }, end: 4, from: 0.6, every: 0.1, count: 12, far: 3.0))
        t.append(
            Try(
                name: "wallgraze", set: { here(wallP + wallN * 0.9 - wt * 3, headingOf(norm(-wallN * 0.3 + wt))) },
                keys: { x in g.input.ly = 0.36 }, end: 4, from: 1.4, every: 0.1, count: 12, far: 3.0))
        // 5 kerbs on the slant, along the edge, at speed, jumping
        for (nm, ang, st, sh) in [
            ("kerb45walk", Float(45), Float(0.36), false), ("kerb70walk", 70, 0.36, false), ("kerb45jog", 45, 1, false),
            ("kerb20sprint", 20, 1, true)
        ] {
            t.append(
                Try(
                    name: nm,
                    set: {
                        let f = headingVec(kh + ang * .pi / 180)
                        here(kerbP - f * (nm.contains("walk") ? 2.2 : 4), headingOf(f))
                    },
                    keys: { x in
                        g.input.ly = st
                        g.input.shift = sh
                    }, end: nm.contains("walk") ? 3.6 : 2, from: nm.contains("walk") ? 1.0 : 0.7, every: nm.contains("walk") ? 0.1 : 0.05,
                    count: 13, far: 2.8, low: true))
            t.append(
                Try(
                    name: nm + "down",
                    set: {
                        let f = -headingVec(kh + ang * .pi / 180)
                        here(kerbP - f * (nm.contains("walk") ? 1.8 : 2.6), headingOf(f))
                    },
                    keys: { x in
                        g.input.ly = st
                        g.input.shift = sh
                    }, end: nm.contains("walk") ? 3.6 : 2, from: nm.contains("walk") ? 0.8 : 0.45, every: nm.contains("walk") ? 0.1 : 0.05,
                    count: 13, far: 2.8, low: true))
        }
        t.append(
            Try(
                name: "kerbedge",
                set: {
                    let f = perp(kerbO)
                    here(kerbP - f * 2.5 + kerbO * 0.03, headingOf(f))
                }, keys: { x in g.input.ly = 0.36 }, end: 3.6, from: 1, every: 0.1, count: 13, far: 2.8, low: true))
        t.append(
            Try(
                name: "kerbstop", set: { here(kerbP - kerbO * 1.2, kh) }, keys: { x in g.input.ly = x < 0.93 ? 0.36 : 0 }, end: 3,
                from: 0.8, every: 0.12, count: 12, far: 2.8, low: true))
        t.append(
            Try(
                name: "kerbjump", set: { here(kerbP - kerbO * 4, kh) },
                keys: { x in press(moment(x, 0.85) || moment(x, 0.8667) ? [KW, SP] : [KW]) }, end: 2.4, from: 0.8, every: 0.0833, count: 13,
                far: 3.2))
        t.append(
            Try(name: "hops", set: { here(c, h) }, keys: { x in press(x < 4 ? [KW, SP] : []) }, end: 5, from: 1, every: 0.1, count: 12))
        // 6 stairs
        let up = headingOf(V2(0, -1))
        t.append(
            Try(
                name: "stairsup", set: { here(V2(-125, -858), up) }, keys: { x in g.input.ly = 0.36 }, end: 5, from: 2, every: 0.12,
                count: 12, far: 3.0, low: true))
        t.append(
            Try(
                name: "stairsdown", set: { here(V2(-125, -880), up + .pi) }, keys: { x in g.input.ly = 0.36 }, end: 5, from: 2, every: 0.12,
                count: 12, far: 3.0, low: true))
        t.append(
            Try(
                name: "stairsjogup", set: { here(V2(-125, -856), up) }, keys: { x in press([KW], x > 2.5) }, end: 4, from: 1.2,
                every: 0.0667, count: 12, far: 3.2, low: true))
        t.append(
            Try(
                name: "stairsjogdown", set: { here(V2(-125, -885), up + .pi) }, keys: { x in press([KW], x > 2.5) }, end: 4, from: 1.2,
                every: 0.0667, count: 12, far: 3.2, low: true))
        t.append(
            Try(
                name: "stairsslant", set: { here(V2(-122.5, -860), up - 0.6) }, keys: { x in g.input.ly = 0.36 }, end: 4, from: 1.5,
                every: 0.12, count: 12, far: 3.0, low: true))
        t.append(
            Try(
                name: "stairsstop", set: { here(V2(-125, -860), up) },
                keys: { x in press(x < 1.4 ? [KW] : (x > 2.6 && x < 2.7 ? [KD] : (x > 3.6 && x < 3.7 ? [KS] : []))) }, end: 5, from: 1.35,
                every: 0.2, count: 13, far: 3.0, low: true))
        // 7 aiming, blows, bread
        t.append(
            Try(
                name: "aimwalk",
                set: {
                    here(c, h)
                    g.player.hasPistol = true
                    g.player.ammo = 30
                    g.setWeapon(.pistol)
                },
                keys: { x in
                    g.input.mouseR = x > 0.3 && x < 6
                    press(x < 1.5 ? [KW] : (x < 2.7 ? [KA] : (x < 3.9 ? [KS] : (x < 5 ? [KD, KS] : (x < 6 ? [] : [KW])))))
                    if moment(x, 7) { g.setWeapon(.fists) }
                }, end: 7.5, from: 0.25, every: 0.4, count: 14))
        t.append(
            Try(
                name: "aimspin",
                set: {
                    here(c, h)
                    g.player.hasPistol = true
                    g.player.ammo = 30
                    g.setWeapon(.pistol)
                },
                keys: { x in
                    g.input.mouseR = true
                    press([])
                    if x > 1 { g.yaw = wrapPi(g.yaw + 2.0 / 60) }
                    if x > 4.9 {
                        g.input.mouseR = false
                        g.setWeapon(.fists)
                    }
                }, end: 5, from: 1, every: 0.12, count: 12))
        t.append(
            Try(
                name: "punchrun", set: { here(c, h) },
                keys: { x in
                    press(x < 3 ? [KW] : [])
                    if moment(x, 1.5) || moment(x, 1.95) || moment(x, 2.4) || moment(x, 4) || moment(x, 4.4) { g.input.hit("attack") }
                }, end: 6, from: 1.45, every: 0.0667, count: 14))
        t.append(
            Try(
                name: "fallkerb", set: { here(kerbP - kerbO * 1.0, kh) },
                keys: { x in
                    press(x > 2.6 ? [KW] : [])
                    if moment(x, 0.5) {
                        g.player.downT = 1.6
                        g.player.velocity = kerbO * 5
                    }
                }, end: 4, from: 0.5, every: 0.18, count: 14))
        // 8 cars
        func side(_ s: Float, _ back: Float) -> V2 { c - perp(Street.d) * s + Street.d * back }
        func use(_ x: Float, _ at: [Float]) { for a in at where moment(x, a) { g.input.hit("use") } }
        t.append(
            Try(
                name: "carten",
                set: {
                    here(side(1.9, 0), h)
                    auto(.hatch, c, h)
                    uses = 0
                    nextUse = 0.3
                },
                keys: { x in
                    if x >= nextUse {
                        g.input.hit("use")
                        uses += 1
                        nextUse = x + 1.6
                        if uses % 2 == 0 { nextUse = x + 1.3 }
                    }
                }, end: 30, from: 0.3, every: 0.12, count: 14, wide: 44, far: 4.6))
        t.append(
            Try(
                name: "carright",
                set: {
                    here(side(-1.75, -0.3), h)
                    auto(.hatch, c, h)
                }, keys: { x in use(x, [0.3, 4.2]) }, end: 6.5, from: 0.3, every: 0.25, count: 14, side: -1, wide: 56, far: 5.6))
        t.append(
            Try(
                name: "carfront",
                set: {
                    here(c + Street.d * 3.1, h + .pi)
                    auto(.sedan, c, h)
                }, keys: { x in use(x, [0.3, 4.2]) }, end: 6.5, from: 0.3, every: 0.25, count: 14, wide: 56, far: 5.6))
        t.append(
            Try(
                name: "carrightW",
                set: {
                    here(side(-1.75, -0.3), h - 1.57)
                    auto(.hatch, c, h)
                },
                keys: { x in
                    press(x > 0.2 ? [KW] : [])
                    use(x, [0.3])
                }, end: 4.5, from: 0.3, every: 0.25, count: 14, side: -1, wide: 56, far: 5.6))
        t.append(
            Try(
                name: "carcancel",
                set: {
                    here(side(2.6, -1.8), h)
                    auto(.hatch, c, h)
                },
                keys: { x in
                    use(x, [0.3, 3.0])
                    press(x > 0.75 && x < 1.4 ? [KS] : (x > 3.45 && x < 3.6 ? [KA] : []))
                }, end: 5.0, from: 0.3, every: 0.12, count: 14, wide: 50, far: 5.0))
        t.append(
            Try(
                name: "carmash",
                set: {
                    here(side(1.9, -0.6), h)
                    auto(.hatch, c, h)
                }, keys: { x in use(x, [0.3, 0.5, 0.9, 1.1, 1.3, 1.5, 1.8, 2.0]) }, end: 4, from: 0.3, every: 0.1, count: 14, wide: 48,
                far: 4.8))
        for (nm, k) in [("van", Kind.van), ("taxi", .taxi), ("police", .police), ("sport", .sport), ("bus", .bus)] {
            t.append(
                Try(
                    name: nm,
                    set: {
                        here(side((Spec.all[k]!.W / 2 + 0.9) * (k == .bus ? -1 : 1), k == .bus ? 3.5 : -0.4), h)
                        auto(k, c, h)
                    }, keys: { x in use(x, [0.3, 2.8]) }, end: 4.6, from: 0.3, every: 0.12, count: 14, wide: 50, far: k == .bus ? 6 : 5))
        }
        t.append(
            Try(
                name: "carwallL",
                set: {
                    let v = wallP + wallN * (Spec.all[.hatch]!.W / 2 + 0.55), f = perp(wallN), hd = headingOf(f)
                    let left = simd_dot(-perp(f), -wallN) > 0
                    here(v + wallN * 1.7, hd)
                    auto(.hatch, v, left ? hd : hd + .pi)
                    log("wall on the driver's side: \(simd_dot(-perp(car.fwd), -wallN) > 0)")
                }, keys: { x in use(x, [0.3, 3.2]) }, end: 5.2, from: 0.3, every: 0.2, count: 14, wide: 52, far: 5.2,
                sideAt: { (wallP, headingOf(perp(wallN))) }))
        t.append(
            Try(
                name: "carwallexit",
                set: {
                    let v = wallP + wallN * (Spec.all[.hatch]!.W / 2 + 0.55), f = perp(wallN), hd = headingOf(f)
                    let left = simd_dot(-perp(f), -wallN) > 0
                    here(v + wallN * 1.7, hd)
                    auto(.hatch, v, left ? hd : hd + .pi)
                },
                keys: { x in
                    if moment(x, 0.3) { g.board(car) }
                    use(x, [2.2])
                }, end: 4, from: 2.15, every: 0.1, count: 14, wide: 52, far: 5.2))
        t.append(
            Try(
                name: "carroll",
                set: {
                    here(side(1.7, -0.6), h)
                    auto(.hatch, c, h)
                },
                keys: { x in
                    use(x, [0.3, 4.2])
                    press(x > 1.3 && x < 4.1 ? [KW] : [])
                }, end: 6, from: 1.0, every: 0.12, count: 6, wide: 50, far: 5))
        t.append(
            Try(
                name: "carrollout",
                set: {
                    here(side(1.7, -0.6), h)
                    auto(.hatch, c, h)
                },
                keys: { x in
                    use(x, [0.3, 3.0])
                    press(x > 1.3 && x < 2.95 ? [KW] : (x > 3.2 ? [KW] : []))
                }, end: 5, from: 2.95, every: 0.1, count: 14, wide: 50, far: 5))
        // stolen from somebody who drives past
        t.append(
            Try(
                name: "carstolen",
                set: {
                    here(side(1.9, 0.2), h)
                    auto(.hatch, c, h)
                    car.driver = Driver(.cruise, seed: 3)
                    car.mission = false
                },
                keys: { x in
                    if x < 0.3 { car.vel = .zero }
                    use(x, [0.3])
                }, end: 2.4, from: 0.3, every: 0.1, count: 14, wide: 50, far: 5))
        // 9 the scooter
        t.append(
            Try(
                name: "bikeL",
                set: {
                    here(side(1.5, 0), h)
                    auto(.scooter, c, h)
                }, keys: { x in use(x, [0.3, 3.0]) }, end: 4.6, from: 0.3, every: 0.12, count: 14, side: 1, wide: 42, far: 3.8))
        t.append(
            Try(
                name: "bikeR",
                set: {
                    here(side(-1.5, 0.4), h + 2.2)
                    auto(.scooter, c, h)
                }, keys: { x in use(x, [0.3, 3.0]) }, end: 4.6, from: 0.3, every: 0.12, count: 14, side: -1, wide: 42, far: 3.8))
        t.append(
            Try(
                name: "bikeRoff",
                set: {
                    here(side(-1.5, 0.4), h + 2.2)
                    auto(.scooter, c, h)
                }, keys: { x in use(x, [0.3, 3.0]) }, end: 4.6, from: 2.95, every: 0.1, count: 14, side: -1, wide: 42, far: 3.8))
        t.append(
            Try(
                name: "bikego",
                set: {
                    here(side(1.0, 0), h)
                    auto(.scooter, c, h)
                },
                keys: { x in
                    use(x, [0.3, 6.6])
                    press(x < 0.9 ? [] : (x < 2.4 ? [KW] : (x < 3.6 ? [KW, KA] : (x < 4.6 ? [KW, KD] : (x < 5.6 ? [KS] : [])))))
                }, end: 8, from: 0.9, every: 0.42, count: 14, side: 1, wide: 42, far: 3.8))
        t.append(
            Try(
                name: "biketen",
                set: {
                    here(side(1.5, 0), h)
                    auto(.scooter, c, h)
                    uses = 0
                    nextUse = 0.3
                },
                keys: { x in
                    if x >= nextUse {
                        g.input.hit("use")
                        uses += 1
                        nextUse = x + (uses % 2 == 0 ? 1.0 : 1.4)
                    }
                }, end: 24, from: 0.3, every: 0.12, count: 2, wide: 44, far: 4.6))
        // consecutive pictures of single moments, near
        t.append(
            Try(
                name: "flipkerb",
                set: {
                    let f = -headingVec(kh + 45 * .pi / 180)
                    here(kerbP - f * 1.8, headingOf(f))
                }, keys: { x in g.input.ly = 0.36 }, end: 0.7, from: 0.32, every: 0.01666, count: 10, side: -1, wide: 24, far: 3.0))
        t.append(
            Try(
                name: "flipstop", set: { here(c, h) },
                keys: { x in
                    press(
                        x < 1.5
                            ? [KW]
                            : (x < 1.65 ? [KD] : (x < 3 ? [] : (x < 4.5 ? [KW] : (x < 4.7 ? [KS] : (x < 6 ? [] : (x < 7 ? [KA] : [])))))),
                        x > 3 && x < 4.6)
                }, end: 8, from: 7.58, every: 0.01666, count: 10, side: -1, wide: 24, far: 3.0))
        t.append(
            Try(
                name: "frontnear",
                set: {
                    here(c + Street.d * 3.1, h + .pi)
                    auto(.sedan, c, h)
                }, keys: { x in if moment(x, 0.3) { g.input.hit("use") } }, end: 2.6, from: 1.45, every: 0.0667, count: 14, wide: 34,
                far: 4.4))
        t.append(
            Try(
                name: "falljump", set: { here(kerbP - kerbO * 1.0, kh) },
                keys: { x in
                    if moment(x, 0.5) {
                        g.player.downT = 1.6
                        g.player.velocity = kerbO * 5
                    }
                }, end: 2.4, from: 1.42, every: 0.0333, count: 14))
        t.append(
            Try(
                name: "legsnerves",
                set: {
                    here(c, h)
                    rnd = RNG(UInt64(1) * 77)
                    toggled = 0
                    down = []
                },
                keys: { x in
                    if x >= toggled {
                        toggled = x + rnd.r(0.05, 0.30)
                        let k = [KW, KA, KS, KD][rnd.i(4)]
                        if let i = down.firstIndex(of: k) { down.remove(at: i) } else { down.append(k) }
                        if down.count > 2 { down.removeFirst() }
                        press(down, rnd.chance(0.3))
                    }
                }, end: 7.2, from: 6.6, every: 0.0333, count: 13))
        t.append(
            Try(
                name: "legsadad", set: { here(c, h) }, keys: { x in press(Int(x / 0.35) % 2 == 0 ? [KA] : [KD]) }, end: 4, from: 3.45,
                every: 0.0333, count: 13))
        t.append(
            Try(
                name: "legscircle", set: { here(c, h) },
                keys: { x in
                    g.yaw = wrapPi(g.yaw + 100 * .pi / 180 / 60)
                    g.input.ly = 0.36
                }, end: 2.6, from: 1.95, every: 0.0333, count: 13))
        t.append(
            Try(
                name: "legsturn", set: { here(c, h) },
                keys: { x in
                    press(
                        x < 1.5
                            ? [KW]
                            : (x < 1.65 ? [KD] : (x < 3 ? [] : (x < 4.5 ? [KW] : (x < 4.7 ? [KS] : (x < 6 ? [] : (x < 7 ? [KA] : [])))))),
                        x > 3 && x < 4.6)
                }, end: 6.6, from: 5.98, every: 0.0333, count: 13))
        // sixty starts from standing, each after another while: what do hands do?
        for (nm, st, sh) in [("startsjog", Float(1), false), ("startswalk", 0.36, false), ("startssprint", 1, true)] {
            t.append(
                Try(
                    name: nm,
                    set: {
                        here(c, h)
                        rnd = RNG(991)
                        toggled = 1
                        uses = 0
                    },
                    keys: { x in
                        if x >= toggled {
                            uses += 1
                            toggled = x + (uses % 2 == 1 ? 1.0 : rnd.r(0.4, 5))
                            g.player.pos = c
                            g.player.drive.place(g.player.heading)
                            g.player.velocity = .zero
                            g.yaw = g.player.heading + rnd.r(-3.1, 3.1)
                        }
                        g.input.ly = uses % 2 == 1 ? st : 0
                        g.input.shift = sh
                    }, end: 110))
        }
        t += doorTries()
        // every way round into a car
        for (i, ang) in [Float(0), 45, 90, 135, 180, 225, 270, 315].enumerated() {
            t.append(
                Try(
                    name: "round\(i)",
                    set: {
                        let f = headingVec(h + ang * .pi / 180), a = abs(simd_dot(f, Street.d)), b = abs(simd_dot(f, perp(Street.d))),
                            d = min(2.95 / max(a, 0.01), 1.75 / max(b, 0.01))
                        here(c + f * d, h + ang * .pi / 180 + .pi)
                        auto(.hatch, c, h)
                    },
                    keys: { x in
                        if moment(x, 0.3) { g.input.hit("use") }
                        if moment(x, 5) { g.input.hit("use") }
                    }, end: 7, from: 0.3, every: 0.2, count: 14, wide: 50, far: 5))
        }
        // night and rain
        let base = t
        for (nm, new, hr, rn) in [
            ("nerves1", "nightnerves", Float(22.5), Float(1)), ("carten", "nightcar", 22.5, 1), ("bikego", "nightbike", 22.5, 1)
        ] {
            if var q = base.first(where: { $0.name == nm }) {
                q.name = new
                q.hour = hr
                q.rain = rn
                if nm == "carten" { q.end = 3.4 }
                t.append(q)
            }
        }
        return t
    }
    static func pic(_ e: V3, _ t: V3, _ fov: Float, _ w: Int, _ h: Int, _ warm: Bool) -> CGImage {
        r.resize(w, h, 1)
        aim(e, t, fov)
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]
        d.storageMode = .shared
        let x = GPU.need(r.dev.makeTexture(descriptor: d))
        if warm { for _ in 0..<16 { autoreleasepool { r.render(g.scene, time: g.time, dt: 0.4, hud: nil, target: x) } } }
        for i in 0..<8 { autoreleasepool { r.render(g.scene, time: g.time, dt: 1 / 60, hud: nil, target: x, wait: i == 7) } }
        var px = [UInt8](repeating: 0, count: w * h * 4)
        x.getBytes(&px, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        let c = CGContext(
            data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
        return c.makeImage()!
    }
    static func film(_ s: [[(CGImage, String)]], _ name: String) {
        let w = s[0].map { $0.0.width }.max()!, hs = s.map { $0[0].0.height },
            c = CGContext(
                data: nil, width: w * s[0].count, height: hs.reduce(0, +), bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
        var y = c.height
        for (j, row) in s.enumerated() {
            y -= hs[j]
            for (i, q) in row.enumerated() {
                c.draw(q.0, in: CGRect(x: i * w, y: y, width: w, height: hs[j]))
                if !q.1.isEmpty {
                    (q.1 as NSString).draw(
                        at: CGPoint(x: i * w + 6, y: y + hs[j] - 22),
                        withAttributes: [
                            .font: NSFont.boldSystemFont(ofSize: 15), .foregroundColor: NSColor.white,
                            .backgroundColor: NSColor.black.withAlphaComponent(0.6)
                        ])
                }
            }
        }
        NSGraphicsContext.restoreGraphicsState()
        SelfTest.writeJPEG(c.makeImage()!, 0.88, out + "/\(name).jpg")
        log("film \(name)")
    }
    static func step(_ a: String) {
        let f = a.split(separator: ":").map(String.init), pics = f.first == "pics", draws = f.first == "draw",
            only = f.count > 1 ? f[1].split(separator: ",").map(String.init) : []
        if let mode = f.first { requireNames([mode], ["nums", "numbers", "pics", "draw", "folk"]) }
        FileManager.default.createFile(atPath: out + "/step.jsonl", contents: nil)
        file = FileHandle(forWritingAtPath: out + "/step.jsonl")
        begin()
        g.missions.lines = []
        g.missions.cooldown = 1e9
        g.missions.waypoint = nil
        noHud = true
        g.dayRate = 0
        g.sky.hour = 11
        g.fixedRain = 0
        g.sky.stale = true
        put(Street.at(100, 0), headingOf(Street.d))
        find()
        if f.first == "folk" {
            requireNames(only, ["night", "pics", "near", "draw", "far", "turns"])
            folk(only)
            return
        }
        let rate = ProcessInfo.processInfo.environment["RATE"].flatMap { Float($0) } ?? 60, dt: Float = 1 / rate
        var first = true, all = tries()
        requireNames(only, all.map(\.name) + ["flips"])
        if !only.isEmpty { all = only.compactMap { o in all.first { $0.name == o } } }
        for k in all {
            let startOffset = file?.offsetInFile ?? 0
            scen = k.name
            if g.player.vehicle != nil { g.exitCar(force: true) }
            car = nil
            for d in g.doors { d.shut() }
            g.doors.removeAll()
            g.player.going = nil
            g.player.downT = 0
            g.player.fell = 0
            g.player.hp = 100
            g.heat = 0
            g.setWeapon(.fists)
            hold([])
            g.input.shift = false
            g.input.ly = 0
            g.input.lx = 0
            g.input.mouseR = false
            g.popT = 1e9
            g.player.onGround = true
            g.player.vy = 0
            let hr = k.hour, rn = k.rain
            if g.sky.hour != hr || g.fixedRain != rn {
                g.sky.hour = hr
                g.fixedRain = rn
                g.sky.stale = true
                first = true
            }
            k.set()
            for (i, o) in g.props where dist(o.p, g.player.pos) < 14 {
                o.node.removeFromParentNode()
                g.props[i] = nil
                g.broken.insert(i)
            }
            for _ in 0..<90 { g.tick(dt) }
            g.player.drive.effort = 0
            var pen: [(Fitting.Skin, V3, Float, Float)] = []
            var t: Float = 0, next = k.from, A: [(CGImage, String)] = [], B: [(CGImage, String)] = []
            while t < k.end {
                k.keys(t)
                g.tick(dt)
                g.heat = 0
                g.player.hp = 100
                if g.player.vehicle != nil || k.name.hasPrefix("car") { for p in g.peds where !k.name.hasPrefix("carstolen") { _ = p } }
                stamp(t)
                if only.contains("flips") { watch(t) }
                if draws, pen.count < k.count, t >= next - 0.004, g.player.vehicle == nil, let b = g.player.fig.scan,
                    let s = Fitting.skin(b.node, lod: 1)
                {
                    next += k.every
                    pen.append((s, V3(g.player.pos.x, g.player.y - Floor.high(g.player.pos), g.player.pos.y), g.player.heading, t))
                }
                if pics && A.count < k.count && t >= next - 0.004 {
                    next += k.every
                    let P = g.player, keep = (g.scene.cam.pos, g.scene.cam.look, g.scene.cam.fieldOfView, g.camPos)
                    var c0 = v3(P.pos, P.y), hd = P.heading
                    if let v = P.vehicle ?? (k.name.hasPrefix("car") || car != nil ? car : nil) {
                        c0 = v3(v.pos, v.y)
                        hd = v.heading
                    }
                    if let s = k.sideAt { hd = s().1 }
                    // the way the player sees it, cut to the middle; and from the side
                    let F = keep.2 * .pi / 180, tall = 2 * atan(tan(F / 2) * 0.72) * 180 / .pi
                    A.append((pic(keep.0, keep.1, tall, 300, 340, first), String(format: "%.2f s  %.1f m/s", t, len(P.velocity))))
                    first = false
                    let s = (k.sideAt == nil ? -perp(headingVec(hd)) * k.side : wallN),
                        q = c0 + v3(s, 0) * k.far + V3(0, k.low ? 0.75 : 1.1, 0)
                    B.append((pic(q, c0 + V3(0, k.low ? 0.55 : 0.88, 0), k.wide, 300, 340, false), ""))
                    (g.scene.cam.pos, g.scene.cam.look, g.scene.cam.fieldOfView) = (keep.0, keep.1, keep.2)
                    g.camPos = keep.3
                    Visage.eye = keep.0
                    g.scene.cut = true
                }
                t += dt
            }
            if let v = Optional(shots), !v.isEmpty {
                for (i, x) in v.prefix(6).enumerated() where x.count > 5 {
                    Lab.out = out
                    Lab.strip(
                        Lab.Take(
                            name: "flip_\(k.name)_\(i)", secs: k.end, keys: [],
                            view: ProcessInfo.processInfo.environment["VIEW"].flatMap { Float($0) } ?? 0.5, frames: x.count), x,
                        g.player.fig.tall, g.player.fig.scan!.limbs!)
                }
                shots = []
            }
            was = []
            ring = []
            if draws && !pen.isEmpty {
                Lab.out = out
                Lab.strip(
                    Lab.Take(
                        name: k.name, secs: k.end, keys: [], view: ProcessInfo.processInfo.environment["VIEW"].flatMap { Float($0) } ?? 0.5,
                        frames: pen.count), pen, g.player.fig.tall, g.player.fig.scan!.limbs!)
                log("drawn \(k.name)")
            }
            if pics && !A.isEmpty { film([A, B], k.name) }
            check((file?.offsetInFile ?? 0) > startOffset, "recorded \(k.name)")
        }
        file?.closeFile()
    }

    /// Per-picture turns in the street, including a first close picture after a skipped update.
    private static func streetTurns() {
        var old: [Int: (Int, [simd_quatf])] = [:], pairs = 0, service = 0, faults = 0, worst: Float = 0, at = ""
        g.input.ly = 0.36
        for i in 0..<1200 {
            g.yaw = wrapPi(g.yaw + 0.9 / 60)  // look round, so that everybody comes into view and leaves it again
            g.tick(1 / 60)
            g.player.hp = 100
            for p in g.peds where !p.removed && !p.fig.node.isHidden && (p.state == .walk || p.state == .stand) && p.fig.scene != "sit" {
                guard let b = p.fig.scan, let l = b.limbs else { continue }
                let d = simd_distance(p.fig.node.simdPosition, Visage.eye)
                if d > 16 { continue }
                // somebody beside or behind the camera moves only every few pictures, and nobody sees it; they count from the picture in which they come into view
                let seen = g.life.often(p.fig.node.simdPosition, d * d) == 1
                let joints = l.arms.flatMap { [$0.fore, $0.hand] } + l.legs.map(\.foot), q = joints.map { b.rig.turn($0) }
                defer { old[p.serial] = (i, q) }
                guard d <= 10, seen, let (frame, before) = old[p.serial], frame == i - 1 else { continue }
                pairs += 1
                if b.who.name.hasPrefix("waiter") { service += 1 }
                for k in q.indices {
                    let a = 2 * acos(min(1, abs(simd_dot(q[k].vector, before[k].vector)))) * 180 / Float.pi
                    if a > 25 {
                        faults += 1
                        if faults < 13 {
                            log(
                                String(
                                    format: "turn too fast: %d %@ %@ %.0f state %@ d %.1f", i, "\(p.serial) \(b.who.name)",
                                    b.rig.bones[joints[k]].name, a, "\(p.state)", d))
                        }
                    }
                    if a > worst {
                        worst = a
                        at = "\(b.who.name) \(b.rig.bones[joints[k]].name) frame \(i)"
                    }
                }
            }
        }
        g.input.ly = 0
        file?.closeFile()
        check(
            pairs > 0 && faults == 0,
            String(
                format: "within 10 m, %d pairs of pictures (%d serving), %d turns over 25 degrees, worst %.2f ", pairs, service, faults,
                worst) + at)
    }
    /// passers-by, each followed for some seconds; the player walks along so that they come near and go away
    static func folk(_ o: [String]) {
        let night = o.contains("night"), pics = o.contains("pics")
        if night {
            g.sky.hour = 22.5
            g.fixedRain = 1
            g.sky.stale = true
        }
        if o.contains("near") {
            near(o.contains("draw"))
            return
        }
        let p = Street.at(o.contains("far") ? 30 : 60, -11.2)
        g.fresh = true
        put(p, headingOf(Street.d))
        for _ in 0..<60 { g.populate() }
        g.fresh = false
        g.popT = 0
        sim(5)
        let c0 = g.player.pos
        let who = g.peds.filter { $0.role == .civ && $0.fig.scan != nil && dist($0.pos, c0) < 32 }.sorted {
            dist($0.pos, c0) < dist($1.pos, c0)
        }
        check(!who.isEmpty, "found people to follow")
        log("people \(g.peds.count) followed \(who.count)")
        if o.contains("turns") {
            streetTurns()
            return
        }
        var ids: [Int: String] = [:]
        for q in who { ids[q.serial] = q.fig.scan!.who.body }
        if !pics {
            g.input.ly = 0.36
            for i in 0..<1200 {
                g.tick(1 / 60)
                g.player.hp = 100
                let e = V2(g.camPos.x, g.camPos.z)
                for q in who where !q.removed {
                    write(
                        "{\"s\":\"folk\",\"t\":\(n(Float(i) / 60)),\"id\":\(q.serial),\"look\":\(q.lookId),\"st\":\"\(q.state)\",\"sp\":\(n(q.speed)),\"p\":[\(n(q.pos.x)),\(n(q.y)),\(n(q.pos.y))],\"h\":\(n(q.heading)),\"d\":\(n(dist(q.pos, e))),"
                            + mark(q.fig.scan!, ids[q.serial]!) + "}")
                }
            }
            g.input.ly = 0
            file?.closeFile()
            return
        }
        // film strips: ten moments, 0.12 s apart, from the side
        var first = true
        let W = who.filter { $0.state == .walk && $0.speed > 0.5 }.prefix(20)
        var rows: [Int: [(CGImage, String)]] = [:]
        for i in 0..<70 {
            g.tick(1 / 60)
            if i % 7 != 0 { continue }
            for (k, w) in W.enumerated() where !w.removed {
                let c = v3(w.pos, w.y), f = headingVec(w.heading), a = c + v3(perp(f), 0) * 2.7 + V3(0, 1.15, 0)
                let keep = Visage.eye
                rows[k, default: []].append(
                    (pic(a, c + V3(0, 0.9, 0), 40, 200, 320, first), i == 0 ? "\(w.lookId) \(String(format: "%.1f", w.speed)) m/s" : ""))
                first = false
                Visage.eye = keep
            }
        }
        let R = rows.keys.sorted().compactMap { rows[$0]!.count == 10 ? rows[$0]! : nil }
        for j in stride(from: 0, to: R.count, by: 4) { film(Array(R[j..<min(j + 4, R.count)]), "folk\(night ? "night" : "")\(j / 4)") }
    }

    /// twenty walkers one after the other, the eye 3 m beside each, so that every one is posed for every picture
    static func near(_ draw: Bool) {
        let p = Street.at(60, -11.2)
        g.fresh = true
        put(p, headingOf(Street.d))
        for _ in 0..<60 { g.populate() }
        g.fresh = false
        g.popT = 0
        sim(5)
        var done = Set<Int>(), looks = Set<Int>(), n0 = 0
        while done.count < 20, n0 < 60 {
            n0 += 1
            guard
                let w = g.peds.filter({
                    $0.role == .civ && $0.fig.scan != nil && $0.state == .walk && $0.speed > 0.5 && !done.contains($0.serial)
                        && dist($0.pos, g.player.pos) < 90
                }).min(by: {
                    (looks.contains($0.lookId) ? 200 : 0) + dist($0.pos, g.player.pos) < (looks.contains($1.lookId) ? 200 : 0)
                        + dist($1.pos, g.player.pos)
                })
            else {
                sim(1)
                continue
            }
            done.insert(w.serial)
            looks.insert(w.lookId)
            let body = w.fig.scan!.who.body
            var pen: [(Fitting.Skin, V3, Float, Float)] = []
            for i in 0..<330 {
                if w.removed { break }
                let f = headingVec(w.heading), c = v3(w.pos, w.y + 1), e = c + v3(perp(f), 0.2) * 3
                Visage.eye = e
                g.scene.cam.pos = e
                g.scene.cam.look = c
                g.tick(1 / 60)
                g.player.hp = 100
                if i >= 30, !w.removed {
                    write(
                        "{\"s\":\"near\",\"t\":\(n(Float(i) / 60)),\"id\":\(w.serial),\"look\":\(w.lookId),\"st\":\"\(w.state)\",\"sp\":\(n(w.speed)),\"p\":[\(n(w.pos.x)),\(n(w.y)),\(n(w.pos.y))],\"h\":\(n(w.heading)),\"d\":3,"
                            + mark(w.fig.scan!, body) + "}")
                }
                if draw, i >= 90, i % 5 == 0, pen.count < 13, let s = Fitting.skin(w.fig.scan!.node, lod: 1) {
                    pen.append((s, V3(w.pos.x, w.y - Floor.high(w.pos), w.pos.y), w.heading, Float(i) / 60))
                }
            }
            log("walker \(w.serial) look \(w.lookId) body \(body)")
            if draw, pen.count == 13, let L = w.fig.scan!.limbs {
                Lab.out = out
                Lab.strip(Lab.Take(name: "walker\(done.count)", secs: 2, keys: [], view: -1.0, frames: 13), pen, w.fig.tall, L)
            }
        }
        check(!done.isEmpty, "found a nearby walker")
        file?.closeFile()
    }
}

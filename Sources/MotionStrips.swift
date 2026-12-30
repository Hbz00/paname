import AppKit
import Metal
import simd
import Foundation

/// Measures and photographs how the player and passers-by move. `motion numbers` or `motion strips:a,b,c`
extension SelfTest {
    static let marks = [
        "Pelvis", "Spine2", "Neck", "Head", "L UpperArm", "L Forearm", "L Hand", "R UpperArm", "R Forearm", "R Hand", "L Thigh", "L Calf",
        "L Foot", "L Toe0", "R Thigh", "R Calf", "R Foot", "R Toe0"
    ]
    struct Sole { var v: V3, b: SIMD4<Int>, w: V4 }
    static var soles: [String: [[Sole]]] = [:]
    static func sole(_ body: String, _ rig: Rig) -> [[Sole]] {
        if let s = soles[body] { return s }
        guard let m = Scans.shared?.person(body, 0) else { return [[], []] }
        var out: [[Sole]] = []
        for side in ["L", "R"] {
            let f = Set(["Foot", "Toe0", "Toe0Nub"].compactMap { rig.index("Bip01 \(side) \($0)") })
            var c: [Sole] = []
            for i in m.v.indices {
                let (j, w) = m.sk[i]
                let b = SIMD4(Int(j & 255), Int(j >> 8 & 255), Int(j >> 16 & 255), Int(j >> 24)),
                    k = V4(Float(w & 255), Float(w >> 8 & 255), Float(w >> 16 & 255), Float(w >> 24)) / 255
                var top = 0
                for q in 1..<4 where k[q] > k[top] { top = q }
                if f.contains(b[top]) { c.append(Sole(v: V3(m.v[i].px, m.v[i].py, m.v[i].pz), b: b, w: k)) }
            }
            let low = c.map(\.v.y).min() ?? 0
            let l = c.filter { $0.v.y < low + 0.025 }
            guard let heel = l.min(by: { $0.v.z < $1.v.z }), let tip = l.max(by: { $0.v.z < $1.v.z }) else {
                out.append([])
                continue
            }
            let bz = rig.pivot[rig.index("Bip01 \(side) Toe0")!].z, ball = l.filter { abs($0.v.z - bz) < 0.03 }
            out.append([heel, ball.min { $0.v.x < $1.v.x } ?? tip, ball.max { $0.v.x < $1.v.x } ?? tip, tip])
        }
        soles[body] = out
        log(
            "soles \(body): "
                + out.map { $0.map { String(format: "(%.3f %.3f %.3f)", $0.v.x, $0.v.y, $0.v.z) }.joined(separator: " ") }.joined(
                    separator: " | "))
        return out
    }
    static func n(_ x: Float) -> String { String(format: "%.4f", x) }
    static func row(_ f: Figure, _ body: String) -> String {
        guard let b = f.scan else { return "" }
        let rig = b.rig
        var W = b.node.local, up = b.node.parent
        while let q = up {
            W = q.local * W
            up = q.parent
        }
        var B: [String] = [], R: [String] = []
        for k in marks {
            guard let i = rig.index("Bip01 " + k) else { continue }
            let m = W * rig.globals[i], c = m.columns.3, q = simd_normalize(simd_quatf(rig.globals[i])),
                p = simd_normalize(simd_quatf(rig.globals[max(rig.parent[i], 0)])), l = p.inverse * q
            B.append("[\(n(c.x)),\(n(c.y)),\(n(c.z))]")
            R.append("[\(n(l.vector.x)),\(n(l.vector.y)),\(n(l.vector.z)),\(n(l.vector.w))]")
        }
        var S: [String] = []
        for s in sole(body, rig) {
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
        return
            "\"B\":[\(B.joined(separator: ","))],\"R\":[\(R.joined(separator: ","))],\"S\":[\(S.joined(separator: ","))],\"L\":[\(rig.layers.map { "[\"\($0.clip.name)\",\(n($0.weight)),\(n($0.time / $0.clip.length))]" }.joined(separator: ","))]"
    }
    static var file: FileHandle?, tick = 0, scen = ""
    static func write(_ s: String) { file?.write((s + "\n").data(using: .utf8)!) }
    static func note(_ t: Float, _ keys: String) {
        let P = g.player
        write(
            "{\"s\":\"\(scen)\",\"t\":\(n(t)),\"k\":\"\(keys)\",\"p\":[\(n(P.pos.x)),\(n(P.y)),\(n(P.pos.y))],\"h\":\(n(P.heading)),\"v\":[\(n(P.velocity.x)),\(n(P.velocity.y))],\"g\":\(n(Floor.high(P.pos))),\"air\":\(P.onGround ? 0 : 1),\"veh\":\(P.vehicle == nil ? 0 : 1),"
                + row(P.fig, "f08") + "}")
    }

    struct Take {
        var name: String, at: V2, face: Float, warm: Float, before: [UInt16], shift = false, stick: Float = 0,
            events: [(Float, () -> Void)], from: Float, every: Float, count: Int, end: Float, side: Float = 1, wide: Float = 34,
            far: Float = 3.4
    }
    static func hold(_ k: [UInt16]) { for c: UInt16 in [13, 1, 0, 2, 49] { g.input.key(c, k.contains(c)) } }
    static func takes() -> [Take] {
        let c = Street.at(100, 0), h = headingOf(Street.d), W: UInt16 = 13, S: UInt16 = 1, D: UInt16 = 2
        // a place where the kerb is free
        var kerb = Street.at(100, 6), kd = Street.r, bk: Float = 1e9
        for b in g.city.blocks where dist(b.center, c) < 260 {
            let sg: Float = polyArea(b.curb) >= 0 ? 1 : -1
            for i in b.curb.indices {
                let p = b.curb[i], q = b.curb[(i + 1) % b.curb.count], L = dist(p, q)
                if L < 3 { continue }
                for k in stride(from: Float(1.5), to: L - 1.4, by: 1) {
                    let m = mix2(p, q, k / L)
                    var o = perp(norm(q - p)) * -sg
                    if !polyContains(b.curb, m + o * 0.1) { o = -o }
                    if g.curbHeight(m + o * 0.1) < 0.155 || g.curbHeight(m - o * 0.1) > 0.01 || dist(m, c) > bk { continue }
                    if stride(from: Float(-3.5), to: 2.7, by: 0.3).allSatisfy({ g.city.resolve(m + o * $0, 0.5) == nil }) {
                        bk = dist(m, c)
                        kerb = m
                        kd = o
                    }
                }
            }
        }
        if bk == 1e9 { check(false, "no clear kerb for motion tests") }
        log("kerb at \(kerb), height \(g.curbHeight(kerb))")
        let kh = headingOf(kd)
        var hillP = V2(0, 0), hillH: Float = 0
        for b in g.city.blocks {
            for i in b.loop.indices {
                let p = b.loop[i], q = b.loop[(i + 1) % b.loop.count], m = mix2(p, q, 0.5)
                let d = dist(p, q)
                if d < 14 { continue }
                let gr = (City.ground(q) - City.ground(p)) / d
                if abs(gr) > abs(hillH) && g.city.resolve(m, 0.5) == nil {
                    hillH = gr
                    hillP = gr > 0 ? p : q
                    if gr > 0 { hillD = norm(q - p) } else { hillD = norm(p - q) }
                }
            }
        }
        if hillH == 0 { check(false, "no slope for motion tests") }
        log("steepest pavement \(hillH) at \(hillP)")
        func go(_ k: [UInt16], _ shift: Bool = false) -> () -> Void {
            {
                hold(k)
                g.input.shift = shift
            }
        }
        var t: [Take] = []
        t.append(
            Take(
                name: "start", at: c, face: h, warm: 2, before: [], events: [(0, go([W]))], from: -0.0167, every: 0.0833, count: 10,
                end: 1.6))
        t.append(
            Take(name: "stop", at: c, face: h, warm: 2, before: [W], events: [(0, go([]))], from: -0.0167, every: 0.1, count: 10, end: 2.0))
        t.append(
            Take(
                name: "turn90", at: c, face: h, warm: 2, before: [W], events: [(0, go([D]))], from: -0.0167, every: 0.0667, count: 10,
                end: 1.2))
        t.append(
            Take(
                name: "aside", at: c, face: h, warm: 2, before: [], events: [(0, go([D])), (0.5, go([]))], from: -0.0167, every: 0.0667,
                count: 13, end: 1.5))
        t.append(
            Take(
                name: "about", at: c, face: h, warm: 2, before: [], events: [(0, go([S])), (0.12, go([]))], from: -0.0167, every: 0.0667,
                count: 10, end: 1.5))
        t.append(
            Take(
                name: "reverse", at: c, face: h, warm: 2, before: [W], events: [(0, go([S]))], from: -0.0167, every: 0.0667, count: 10,
                end: 1.4))
        t.append(
            Take(
                name: "sprint", at: c - Street.d * 22, face: h, warm: 1, before: [W], events: [(0, go([W], true)), (3, go([]))], from: 1.5,
                every: 0.0333, count: 10, end: 4.6))
        t.append(
            Take(
                name: "sprintstop", at: c - Street.d * 22, face: h, warm: 1, before: [W], events: [(0, go([W], true)), (2.5, go([]))],
                from: 2.4833, every: 0.1, count: 10, end: 4.0))
        t.append(
            Take(
                name: "walk", at: c - Street.d * 6, face: h, warm: 1.5, before: [], stick: 0.36, events: [], from: 0.0, every: 0.1,
                count: 10, end: 5, far: 3.2))
        t.append(
            Take(
                name: "speeds", at: c - Street.d * 40, face: h, warm: 1, before: [], stick: 0.2,
                events: (1...16).map { i in (Float(i) * 0.5, { g.input.ly = 0.2 + Float(i) * 0.05 }) }, from: 2.4, every: 0.1, count: 10,
                end: 9))
        t.append(
            Take(
                name: "kerbup", at: kerb - kd * 2.6, face: kh, warm: 1, before: [], stick: 0, events: [(0, { g.input.ly = 0.36 })],
                from: 1.45, every: 0.1, count: 10, end: 3.4, far: 2.8))
        t.append(
            Take(
                name: "kerbdown", at: kerb + kd * 1.6, face: kh + .pi, warm: 1, before: [], stick: 0, events: [(0, { g.input.ly = 0.36 })],
                from: 0.8, every: 0.1, count: 10, end: 3.0, far: 2.8))
        t.append(
            Take(
                name: "kerbstand", at: kerb + kd * 0.02, face: kh + .pi / 2, warm: 1, before: [], events: [], from: 0, every: 0.2, count: 2,
                end: 0.6, far: 2.8))
        t.append(
            Take(
                name: "slopeup", at: hillP, face: headingOf(hillD), warm: 1, before: [], stick: 0.36, events: [], from: 0, every: 0.1,
                count: 10, end: 3))
        t.append(
            Take(
                name: "slopestand", at: hillP + hillD * 3, face: headingOf(hillD) + .pi / 2, warm: 2, before: [], events: [], from: 0,
                every: 0.2, count: 2, end: 0.6))
        t.append(
            Take(
                name: "stairs", at: V2(-125, -858), face: headingOf(V2(0, -1)), warm: 1, before: [], stick: 0.36, events: [], from: 0,
                every: 0.15, count: 10, end: 3))
        t.append(
            Take(
                name: "jump", at: c, face: h, warm: 1, before: [W], events: [(0, go([W, 49])), (0.1, go([W]))], from: -0.0167, every: 0.1,
                count: 10, end: 1.6))
        t.append(
            Take(
                name: "fall", at: c, face: h, warm: 1, before: [],
                events: [
                    (
                        0,
                        {
                            g.player.downT = 1.6
                            g.player.velocity = Street.d * 5
                        }
                    )
                ], from: -0.0167, every: 0.2, count: 11, end: 3))
        t.append(
            Take(
                name: "punch", at: c, face: h, warm: 1, before: [], events: [(0, { g.input.hit("attack") })], from: -0.0167, every: 0.05,
                count: 10, end: 1))
        t.append(
            Take(
                name: "aim", at: c, face: h, warm: 1, before: [],
                events: [
                    (
                        0,
                        {
                            g.player.hasPistol = true
                            g.player.ammo = 30
                            g.setWeapon(.pistol)
                            g.input.mouseR = true
                        }
                    ),
                    (
                        1,
                        {
                            g.input.mouseR = false
                            g.setWeapon(.fists)
                        }
                    )
                ], from: -0.0167, every: 0.0667, count: 10, end: 1.4))
        t.append(
            Take(
                name: "carin", at: c, face: h, warm: 1, before: [], events: [(0, { g.input.hit("use") }), (1.9, { g.input.hit("use") })],
                from: -0.0333, every: 0.1333, count: 11, end: 3.4, side: 1, wide: 46, far: 4.6))
        t.append(
            Take(
                name: "carout", at: c, face: h, warm: 1, before: [], events: [(0, { g.input.hit("use") }), (1.9, { g.input.hit("use") })],
                from: 1.8667, every: 0.1333, count: 11, end: 3.4, side: 1, wide: 46, far: 4.6))
        t.append(
            Take(
                name: "carwalk", at: c, face: h, warm: 1, before: [], events: [(0, { g.input.hit("use") })], from: -0.0333, every: 0.25,
                count: 11, end: 3.2, side: 1, wide: 50, far: 5.4))
        t.append(
            Take(
                name: "bikein", at: c, face: h, warm: 1, before: [],
                events: [
                    (0, { g.input.hit("use") }), (1.2, go([W])), (3.2, go([W, D])), (4.2, go([S])), (5.5, go([])),
                    (6.0, { g.input.hit("use") })
                ], from: -0.0333, every: 0.1333, count: 13, end: 6.4, side: -1, wide: 46, far: 3.8))
        t.append(
            Take(
                name: "bikeoff", at: c, face: h, warm: 1, before: [], events: [(0, { g.input.hit("use") }), (2.2, { g.input.hit("use") })],
                from: 2.1667, every: 0.1, count: 13, end: 3.6, side: -1, wide: 46, far: 3.8))
        t.append(
            Take(
                name: "bikeride", at: c, face: h, warm: 1, before: [],
                events: [(0, { g.input.hit("use") }), (1.0, go([W])), (3.0, go([W, D])), (4.0, go([S])), (5.0, go([]))], from: 0.8,
                every: 0.55, count: 10, end: 6.4, side: -1, wide: 46, far: 3.8))
        return t
    }
    static var hillD = V2(0, 1)

    static func motion(_ a: String) {
        let f = a.split(separator: ":").map(String.init), strips = f.first == "strips",
            only = f.count > 1 ? Set(f[1].split(separator: ",").map(String.init)) : []
        FileManager.default.createFile(atPath: out + "/motion.jsonl", contents: nil)
        file = FileHandle(forWritingAtPath: out + "/motion.jsonl")
        begin()
        g.missions.lines = []
        g.missions.cooldown = 1e9
        g.missions.waypoint = nil
        noHud = true
        g.sky.hour = 11
        g.dayRate = 0
        g.fixedRain = 0
        g.sky.stale = true
        if f.first == "crowd" {
            requireNames(Array(only), ["strips"])
            crowd(strips: only.contains("strips"))
            return
        }
        let dt: Float = 1 / 60
        var first = true
        if let mode = f.first { requireNames([mode], ["numbers", "strips"]) }
        let courses = takes()
        requireNames(Array(only), courses.map(\.name))
        for k in courses where only.isEmpty || only.contains(k.name) {
            let startOffset = file?.offsetInFile ?? 0
            scen = k.name
            if g.player.vehicle != nil { g.exitCar(force: true) }
            for p in g.peds { g.removePed(p) }
            g.peds.removeAll()
            for v in g.vehicles { v.node.removeFromParentNode() }
            g.vehicles.removeAll()
            g.player.downT = 0
            g.player.hp = 100
            g.heat = 0
            g.setWeapon(.fists)
            put(k.at, k.face)
            g.popT = 1e9
            for p in g.peds { g.removePed(p) }
            g.peds.removeAll()
            for v in g.vehicles { v.node.removeFromParentNode() }
            g.vehicles.removeAll()
            for (i, o) in g.props where dist(o.p, k.at) < 26 {
                o.node.removeFromParentNode()
                g.props[i] = nil
                g.broken.insert(i)
            }
            g.player.pos = k.at
            g.player.y = Floor.high(k.at)
            g.player.velocity = .zero
            hold([])
            g.input.shift = false
            g.input.ly = 0
            g.input.lx = 0
            if k.name.hasPrefix("car") || k.name.hasPrefix("bike") {
                let v = g.spawnCar(
                    k.name.hasPrefix("car") ? .hatch : .scooter, 4,
                    k.at
                        + (k.name == "carwalk"
                            ? headingVec(k.face) * 3.7 - perp(headingVec(k.face)) * 0.2 : perp(headingVec(k.face)) * 1.6),
                    k.face)
                v.mission = true
                g.models.settle([v], v3(v.pos, v.y))
                if k.name.hasPrefix("car") {
                    var n = 0
                    while CarDoor.of(v.kind, g.models) == nil && n < 200 {
                        usleep(20000)
                        n += 1
                    }
                }
            }
            hold(k.before)
            g.input.ly = k.stick
            var t = -k.warm, ev = 0, shots: [(CGImage, String)] = [], next = k.from, taken = 0
            while t < k.end {
                if ev < k.events.count && t >= k.events[ev].0 - 0.001 {
                    k.events[ev].1()
                    ev += 1
                }
                g.sinceMouse = 0
                g.tick(dt)
                t += dt
                if t > -0.3 || k.name == "walk" { note(t, "\(ev)") }
                if strips && taken < k.count && t - dt >= next - 0.004 {
                    next += k.every
                    taken += 1
                    let P = g.player, sp = len(P.velocity), c0 = v3(P.pos, P.y),
                        keep = (g.scene.cam.pos, g.scene.cam.look, g.scene.cam.fieldOfView)
                    let e = keep.0, lk = c0 + V3(0, k.name.hasPrefix("kerb") ? 0.55 : 0.92, 0)
                    let s = -perp(headingVec(k.face)) * k.side, q = c0 + v3(s, 0) * k.far + V3(0, 1.0, 0)
                    let A = snap(e, lk, k.wide == 34 ? 30 : 40, first),
                        B = snap(q, V3(c0.x, k.name.hasPrefix("kerb") ? City.ground(P.pos) + 0.75 : c0.y + 0.88, c0.z), k.wide, false)
                    first = false
                    let lab = String(format: "%+.2f s  %.1f m/s", t - dt, sp)
                    shots.append((A, lab))
                    shots.append((B, ""))
                    (g.scene.cam.pos, g.scene.cam.look, g.scene.cam.fieldOfView) = keep
                    g.camPos = keep.0
                    Visage.eye = keep.0
                    g.scene.cut = true
                }
            }
            check((file?.offsetInFile ?? 0) > startOffset, "recorded \(k.name)")
            if strips && shots.isEmpty { stop("no frames for \(k.name)") }
            if strips { sheet(shots, rows: 2, k.name) }
            g.input.ly = 0
            hold([])
        }
        file?.closeFile()
    }
    static let sw = 288, sh = 400
    static func snap(_ e: V3, _ t: V3, _ fov: Float, _ warm: Bool) -> CGImage {
        r.resize(sw, sh, 1)
        aim(e, t, fov)
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: sw, height: sh, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]
        d.storageMode = .shared
        let x = GPU.need(r.dev.makeTexture(descriptor: d))
        if warm { for _ in 0..<16 { autoreleasepool { r.render(g.scene, time: g.time, dt: 0.4, hud: nil, target: x) } } }
        for i in 0..<10 { autoreleasepool { r.render(g.scene, time: g.time, dt: 1 / 60, hud: nil, target: x, wait: i == 9) } }
        var px = [UInt8](repeating: 0, count: sw * sh * 4)
        x.getBytes(&px, bytesPerRow: sw * 4, from: MTLRegionMake2D(0, 0, sw, sh), mipmapLevel: 0)
        let c = CGContext(
            data: &px, width: sw, height: sh, bitsPerComponent: 8, bytesPerRow: sw * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
        return c.makeImage()!
    }
    static func sheet(_ s: [(CGImage, String)], rows: Int, _ name: String) {
        let n = max(1, s.count / rows),
            c = CGContext(
                data: nil, width: n * sw, height: rows * sh, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
        for (i, q) in s.enumerated() {
            let x = i / rows * sw, y = (rows - 1 - i % rows) * sh
            c.draw(q.0, in: CGRect(x: x, y: y, width: sw, height: sh))
            if !q.1.isEmpty {
                (q.1 as NSString).draw(
                    at: CGPoint(x: x + 8, y: y + sh - 24),
                    withAttributes: [
                        .font: NSFont.boldSystemFont(ofSize: 16), .foregroundColor: NSColor.white,
                        .backgroundColor: NSColor.black.withAlphaComponent(0.6)
                    ])
            }
        }
        NSGraphicsContext.restoreGraphicsState()
        SelfTest.writeJPEG(c.makeImage()!, 0.88, out + "/strip_\(name).jpg")
        log("strip \(name)")
    }

    /// does the height people stand on agree with the kerbs that are drawn?
    static func heights(_ city: City) {
        let t0 = CACurrentMediaTime(), c = Curbs(city)
        log(String(format: "map of the kerbs made in %.0f ms", (CACurrentMediaTime() - t0) * 1000))
        _ = c
        let R = city.rims
        func drawn(_ q: V2) -> Bool { R.contains { r in dist(r[0], q) < 400 && polyContains(r, q) } }
        func near(_ q: V2) -> Bool {
            R.contains { r in dist(r[0], q) < 400 && r.indices.contains { dist(closestOnSeg(r[$0], r[($0 + 1) % r.count], q).0, q) < 0.02 }
            }
        }
        var all = 0, bad = 0, old = 0
        for s in stride(from: Float(-6), to: 156, by: 0.5) {
            for w in stride(from: Float(-16), to: 16, by: 0.5) {
                let q = Street.at(s, w), d = drawn(q)
                all += 1
                if d != (city.raised(q) > 0.001) && !near(q) { bad += 1 }
                if d == city.roads.onRoad(q) { old += 1 }
            }
        }
        log(
            "boulevard: height and drawn kerbs differ on \(Float(bad) / 4) of \(Float(all) / 4) square metres (by the width of the streets: \(Float(old) / 4))"
        )
        all = 0
        bad = 0
        old = 0
        for (k, nd) in city.roads.nodes.enumerated() where nd.edges.count >= 3 && k % 6 == 0 && dist(nd.p, City.hill) > 280 {
            let bs = R.filter { dist($0[0], nd.p) < 400 }
            if bs.count < 3 { continue }
            for a in 0..<24 {
                for r2 in stride(from: Float(2), to: 14, by: 1) {
                    let q = nd.p + headingVec(Float(a) / 24 * 2 * .pi) * r2, d = bs.contains { polyContains($0, q) }
                    all += 1
                    if d != (city.raised(q) > 0.001) { bad += 1 }
                    if d == city.roads.onRoad(q) { old += 1 }
                }
            }
        }
        log("junctions of the town: \(bad) of \(all) places differ (by the width of the streets: \(old))")
        let ps = (0..<4096).map { Street.at(Float($0 % 150), Float($0 / 150) - 14) }
        let t1 = CACurrentMediaTime()
        var h: Float = 0
        for _ in 0..<20 { for p in ps { h += city.raised(p) } }
        log(
            String(
                format: "one look at the height: %.0f ns (%.0f)", (CACurrentMediaTime() - t1) / Double(20 * ps.count) * 1e9,
                h / Float(ps.count)))
    }
    static func crowd(strips: Bool) {
        heights(g.city)
        let p = Street.at(75, -11)
        g.fresh = true
        put(p, headingOf(Street.d))
        for _ in 0..<60 { g.populate() }
        g.fresh = false
        sim(6)
        g.cost = [0, 0, 0, 0]
        var ticks = 0
        let c0 = g.player.pos
        var follow: [Ped] = []
        for q in g.peds.filter({ $0.role == .civ && $0.fig.scan != nil && dist($0.pos, c0) < 14 }).sorted(by: {
            dist($0.pos, c0) < dist($1.pos, c0)
        }).prefix(16) { follow.append(q) }
        check(!follow.isEmpty, "people within reach")
        log("people \(g.peds.count), within 14 m \(follow.count)")
        for q in follow {
            let w = q.fig.scan!.rig
            log("  \(q.lookId) state \(q.state) pace \(q.pace) tall \(q.fig.tall) clip \(w.layers.map { $0.clip.name })")
        }
        var pairs = (0, 0), dtSum = 0.0
        for i in 0..<480 {
            let a = CACurrentMediaTime()
            g.tick(1 / 60)
            dtSum += CACurrentMediaTime() - a
            ticks += 1
            if i % 60 == 59 {
                let W = g.peds.filter { $0.fig.scan?.walks == true && $0.state == .walk && dist($0.pos, V2(g.camPos.x, g.camPos.z)) < 40 }
                for (a, p) in W.enumerated() {
                    for q in W[(a + 1)...] where dist(p.pos, q.pos) < 6 {
                        let e = p.fig.scan!.walkPhase - q.fig.scan!.walkPhase
                        pairs.0 += 1
                        if abs(e - e.rounded()) < 0.10 { pairs.1 += 1 }
                    }
                }
            }
            if i < 360 {
                for q in follow where !q.removed {
                    write(
                        "{\"s\":\"crowd\",\"t\":\(n(Float(i) / 60)),\"id\":\(q.serial),\"look\":\(q.lookId),\"st\":\"\(q.state)\",\"sp\":\(n(q.speed)),\"tall\":\(n(q.fig.tall)),\"p\":[\(n(q.pos.x)),\(n(q.y)),\(n(q.pos.y))],\"h\":\(n(q.heading)),\"d\":\(n(dist(q.pos, V2(g.camPos.x, g.camPos.z)))),\"g\":\(n(Floor.high(q.pos))),"
                            + row(
                                q.fig,
                                q.fig.scan.map { _ in g.looks.indices.contains(q.lookId) ? g.looks[q.lookId].person ?? "f05" : "f05" }
                                    ?? "f05") + "}")
                }
            }
        }
        log(
            String(
                format:
                    "game side: %.2f ms a tick; people deciding %.3f, bodies %.3f, drivers %.3f, filling %.3f ms; %d people; pairs of walkers within 6 m with the same foot down together: %.0f %% of %d (chance 20 %%)",
                dtSum / Double(ticks) * 1000, g.cost[0] / Double(ticks) * 1000, g.cost[1] / Double(ticks) * 1000,
                g.cost[2] / Double(ticks) * 1000, g.cost[3] / Double(ticks) * 1000, g.peds.count,
                Double(pairs.1) / Double(max(pairs.0, 1)) * 100, pairs.0))
        file?.closeFile()
        if !strips { return }
        // three walkers, each followed from the side and from behind
        let walkers = g.peds.filter { $0.role == .civ && $0.speed > 0.8 && dist($0.pos, c0) < 40 && !$0.removed }.sorted {
            dist($0.pos, c0) < dist($1.pos, c0)
        }.prefix(3)
        var first = true
        for (k, w) in walkers.enumerated() {
            var s: [(CGImage, String)] = []
            for i in 0..<60 {
                let c = v3(w.pos, w.y), f = headingVec(w.heading)
                Visage.eye = c + V3(0, 1.5, 3)
                g.tick(1 / 60)
                if i % 6 == 0 {
                    let c2 = v3(w.pos, w.y)
                    s.append(
                        (
                            snap(c2 - v3(f, 0) * 3.2 + V3(0, 1.5, 0), c2 + V3(0, 0.95, 0), 36, first),
                            String(format: "%.2f s  %.1f m/s", Float(i) / 60, w.speed)
                        ))
                    first = false
                    s.append((snap(c2 + v3(perp(f), 0) * 3.2 + V3(0, 1.1, 0), c2 + V3(0, 0.9, 0), 36, false), "look \(w.lookId)"))
                }
                _ = c
            }
            sheet(s, rows: 2, "crowd\(k)")
        }
    }
}

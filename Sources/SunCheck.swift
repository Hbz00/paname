import Metal
import simd
import Foundation

/// Hunts lost and wrong shadows under a low sun: fast turns in six places, a fast ride, the way from sun to lamps, jumps of the clock, death and coming back, the first second.
/// Every picture goes small and grey into one file. Run it twice with the same SEED, with everything and with some parts off (CFG), and compare the files picture by picture. PICK=name:number,... writes those pictures whole.
enum SunCheck {
    static var g: Game { SelfTest.g }
    static var r: Renderer { SelfTest.r }
    static let places: [(String, V2, V2)] = [
        ("quay", V2(-125, 58), V2(-30, -15)), ("champs", V2(-800, -505), V2(-900, -540)), ("parvis", V2(-55, -90), V2(-30, -22)),
        ("latin", V2(-40, 190), V2(-20, 240)), ("square", V2(290, -20), V2(362, -8)), ("hill", V2(-125, -890), V2(-125, -960)),
        ("street", V2(-57, 128), V2(20, 150))
    ].filter { q in Measure.env("PLACES").map { $0.split(separator: ",").contains(Substring(q.0)) } ?? true }
    static func run(_ a: String) {
        let on = Set(a.split(separator: ",").map(String.init))
        func want(_ n: String) -> Bool { on.isEmpty || on.contains(n) }
        let W = 1280, H = 736, tx = Measure.screen(W, H, true), url = URL(fileURLWithPath: SelfTest.out + "/grey.raw")
        FileManager.default.createFile(atPath: url.path, contents: nil)
        let file = try! FileHandle(forWritingTo: url), pick = Set((Measure.env("PICK") ?? "").split(separator: ",").map(String.init))
        var names: [String] = []
        SelfTest.noHud = true
        func shot(_ n: String, _ k: Int) {
            let s = SelfTest.Shot(tx)
            var o = [UInt8](repeating: 0, count: W / 2 * (H / 2))
            for y in 0..<(H / 2) {
                for x in 0..<(W / 2) {
                    var q = 0
                    for (dx, dy) in [(0, 0), (1, 0), (0, 1), (1, 1)] {
                        let i = ((y * 2 + dy) * W + x * 2 + dx) * 4
                        q += Int(s.px[i]) * 18 + Int(s.px[i + 1]) * 183 + Int(s.px[i + 2]) * 54
                    }
                    o[y * W / 2 + x] = UInt8(q / 1020)
                }
            }
            file.write(Data(o))
            names.append("\(n):\(k)")
            if pick.contains("\(n):\(k)") { s.write("\(n)_\(k)") }
        }
        func draw(_ n: String, _ k: Int, _ dt: Float = 1 / 60) {
            autoreleasepool { r.render(g.scene, time: g.time, dt: dt, hud: nil, target: tx, wait: true) }
            if k >= 0 { shot(n, k) }
        }
        func calm(_ n: String) { for i in 0..<30 { draw(n, -1, i < 16 ? 0.4 : 1 / 60) } }
        func go(_ p: V2, _ yaw: Float, _ hour: Float) {
            g.sky.hour = hour
            g.fixedRain = 0
            g.sky.stale = true
            g.missions.clean()
            g.missions.lines = []
            g.missions.cooldown = 9999
            g.heat = 0
            g.player.hp = 1e6
            SelfTest.put(g.walkSpot(p), yaw)
            SelfTest.sim(1.5)
            g.scene.cut = true
        }
        // the first second, as after the start of the game
        SelfTest.requireNames(Array(on), ["start", "turn", "walk", "ride", "fade", "jump", "death"])
        if want("start") {
            g.savedHour = 19.3
            g.player.pos = V2(-125, 58)
            g.yaw = headingOf(V2(95, -73))
            g.fixedRain = 0
            g.input.hit("return")
            for k in 0..<60 {
                g.tick(1 / 60)
                draw("start", k)
            }
        } else {
            SelfTest.begin()
        }
        g.missions.cooldown = 9999
        if want("turn") {
            for (n, p, l) in places {
                for h in [Float(6.7), 19.6] {
                    let y0 = headingOf(l - p)
                    go(p, y0, h)
                    let q = V2(g.player.pos.x, g.player.pos.y)
                    g.player.fig.node.isHidden = true
                    func eye(_ y: Float) {
                        g.tick(1 / 60)
                        SelfTest.eyeAt(q, y, 1.7, 0.02)
                    }
                    eye(y0)
                    calm(n)
                    for k in 0..<60 {
                        eye(y0 + Float(min(k, 40)) * 9 * .pi / 180)
                        draw("turn \(n) \(h)", k)
                    }
                    g.player.fig.node.isHidden = false
                }
            }
        }
        // the player on foot, with the shadow of the figure before the camera
        if want("walk") {
            for (n, p, l) in places where n != "latin" {
                go(p, headingOf(l - p), 18.3)
                calm(n)
                g.input.key(13, true)
                for k in 0..<90 {
                    g.tick(1 / 60)
                    draw("walk \(n)", k)
                }
                g.input.key(13, false)
            }
        }
        // at the wheel, as fast as the car goes
        if want("ride") {
            for (n, p, h) in [("street", V2(-10, 141), Float(18.8)), ("quay", V2(-125, 58), 19.4), ("champs", V2(-800, -505), 7.0)] {
                go(p, 0, h)
                SelfTest.drop(.sport, p)
                guard let v = g.player.vehicle else {
                    SelfTest.check(false, "no car")
                    continue
                }
                v.vel = v.fwd * 24
                calm(n)
                g.input.rt = 1
                for k in 0..<120 {
                    v.health = 100
                    g.tick(1 / 60)
                    draw("ride \(n)", k)
                }
                g.input.rt = 0
                g.exitCar(force: true)
            }
        }
        // from the last sun to the lamps, and from the lamps to the first sun
        if want("fade") {
            for (n, h0, h1) in [("evening", Float(20.0), Float(20.85)), ("morning", 5.5, 6.4)] {
                let (_, p, l) = places[0]
                go(p, headingOf(l - p), h0)
                calm(n)
                for k in 0..<200 {
                    g.sky.hour = h0 + (h1 - h0) * Float(k) / 200
                    g.tick(1 / 60)
                    draw("fade \(n)", k)
                }
            }
        }
        if want("jump") {
            let (_, p, l) = places[1]
            go(p, headingOf(l - p), 12)
            calm("jump")
            for (i, h) in [Float(19.7), 6.5, 13, 22, 19.9, 20.3].enumerated() {
                g.sky.hour = h
                for k in 0..<30 {
                    g.tick(1 / 60)
                    draw("jump \(i) to \(h)", k)
                }
            }
        }
        if want("death") {
            go(V2(-800, -505), -1.9, 19.4)
            calm("death")
            for k in 0..<10 {
                g.tick(1 / 60)
                draw("death before", k)
            }
            g.over(1)
            for k in 0..<20 {
                g.tick(1 / 60)
                draw("death", k)
            }
            g.overT = 4.19
            for k in 0..<90 {
                g.tick(1 / 60)
                draw("death after", k)
            }
        }
        try? file.close()
        try? names.joined(separator: "\n").write(toFile: SelfTest.out + "/names.txt", atomically: true, encoding: .utf8)
        SelfTest.check(!names.isEmpty, "sun pictures recorded")
        SelfTest.log("SUN \(names.count) pictures")
    }
    /// The same hunt in a world that stands still, so that nothing but the way of drawing differs: every case is drawn the old way twice and the new way once, in one run. WITHOUT=30.32.33 are the parts the old way lacks.
    /// A car that is pushed along by hand and the player's figure bring moving shadows; the camera turns, rides, jumps from place to place, and the clock runs or jumps.
    static func frozen(_ a: String) {
        let on = Set(a.split(separator: ",").map(String.init))
        func want(_ n: String) -> Bool { on.isEmpty || on.contains(n) }
        let W = 1280, H = 736, w = W / 2, h = H / 2, tx = Measure.screen(W, H, true),
            old = Measure.parse(Measure.env("WITHOUT") ?? "30.32.33")[0].1
        SelfTest.noHud = true
        SelfTest.begin()
        g.missions.lines = []
        g.missions.cooldown = 9999
        g.fixedRain = 0
        func grey() -> [UInt8] {
            let s = SelfTest.Shot(tx)
            var o = [UInt8](repeating: 0, count: w * h)
            s.px.withUnsafeBufferPointer { q in
                for y in 0..<h {
                    for x in 0..<w {
                        var t = 0
                        for (dx, dy) in [(0, 0), (1, 0), (0, 1), (1, 1)] {
                            let i = ((y * 2 + dy) * W + x * 2 + dx) * 4
                            t += Int(q[i]) * 18 + Int(q[i + 1]) * 183 + Int(q[i + 2]) * 54
                        }
                        o[y * w + x] = UInt8(t / 1020)
                    }
                }
            }
            return o
        }
        func gap(_ p: [UInt8], _ q: [UInt8]) -> (Float, Float, Int, Int, Int) {
            var m: Float = 0, top: Float = 0, x0 = 0, y0 = 0, n = 0
            for by in 0..<(h / 8) {
                for bx in 0..<(w / 8) {
                    var t = 0, u = 0
                    for y in 0..<8 {
                        for x in 0..<8 {
                            let i = (by * 8 + y) * w + bx * 8 + x, d = Int(q[i]) - Int(p[i])
                            t += d
                            u += abs(d)
                        }
                    }
                    m += Float(u)
                    let b = Float(t) / 64
                    if abs(b) > 4 { n += 1 }
                    if abs(b) > abs(top) {
                        top = b
                        x0 = bx * 16 + 8
                        y0 = by * 16 + 8
                    }
                }
            }
            return (m / Float(w * h), top, x0, y0, n)
        }
        SelfTest.requireNames(Array(on), ["turn", "ride", "fade", "jump", "place"])
        var bad = 0, all = 0
        /// `step` puts the camera, the clock and the moving things where they belong at picture `k`
        func play(_ n: String, _ count: Int, _ step: (Int) -> Void) {
            let time = g.time
            var film: [[[UInt8]]] = []
            step(0)
            for (turn, c) in [old, old, old, ~0].enumerated() {
                Renderer.cfg = c
                r.frame = 4096
                r.exposure = 0.3
                r.reset = true
                g.sky.stale = true
                var out: [[UInt8]] = []
                for k in -40..<(turn == 0 ? 1 : count) {
                    step(max(k, 0))
                    g.atmosphere(0)
                    autoreleasepool {
                        r.render(g.scene, time: time + Float(k + 40) / 60, dt: k < -20 ? 0.4 : 1 / 60, hud: nil, target: tx, wait: true)
                    }
                    if k >= 0 && turn > 0 { out.append(grey()) }
                }
                if turn > 0 { film.append(out) }
            }
            var worst: (Int, (Float, Float, Int, Int, Int)) = (0, (0, 0, 0, 0, 0)), noise: Float = 0, blocks = 0, held = 0, mean: Float = 0,
                meanN: Float = 0, line = ""
            for k in 0..<count {
                let o = gap(film[0][k], film[1][k]), q = gap(film[0][k], film[2][k])
                noise = max(noise, abs(o.1))
                blocks += o.4
                mean += q.0 / Float(count)
                meanN += o.0 / Float(count)
                if abs(q.1) > abs(worst.1.1) { worst = (k, q) }
                if q.4 > 0 {
                    held += 1
                    line += String(format: " %d:%+.0f(%d,%d)x%d", k, q.1, q.2, q.3, q.4)
                }
            }
            all += 1
            let odd = abs(worst.1.1) > max(noise * 1.5, 4)
            if odd { bad += 1 }
            SelfTest.log(
                String(
                    format:
                        "%@ %@: mean %.2f (twice old %.2f), worst %+.1f at %d,%d picture %d (twice old %.1f), pictures with blocks off by 4: %d of %d",
                    odd ? "LOOK" : "same", n, mean, meanN, worst.1.1, worst.1.2, worst.1.3, worst.0, noise, held, count) + (odd ? line : "")
            )
            if odd {
                for (i, c) in [old, ~0].enumerated() {
                    Renderer.cfg = c
                    r.frame = 4096
                    r.exposure = 0.3
                    r.reset = true
                    g.sky.stale = true
                    for k in -40...worst.0 {
                        step(max(k, 0))
                        g.atmosphere(0)
                        autoreleasepool {
                            r.render(g.scene, time: time + Float(k + 40) / 60, dt: k < -20 ? 0.4 : 1 / 60, hud: nil, target: tx, wait: true)
                        }
                    }
                    SelfTest.Shot(tx).write("\(n.replacingOccurrences(of: " ", with: "_"))_\(i == 0 ? "old" : "new")")
                }
            }
            Renderer.cfg = ~0
        }
        func scene(_ p: V2, _ yaw: Float, _ hour: Float) {
            g.sky.hour = hour
            g.sky.stale = true
            g.missions.clean()
            g.player.hp = 1e6
            SelfTest.put(g.walkSpot(p), yaw)
            SelfTest.sim(1.5)
        }
        let hours = (Measure.env("HOURS") ?? "6.4,19.7,20.3").split(separator: ",").compactMap { Float($0) }
        if want("turn") {
            for (n, p, l) in places {
                for t in hours {
                    let y0 = headingOf(l - p)
                    scene(p, y0, t)
                    let q = V2(g.player.pos.x, g.player.pos.y) - headingVec(y0) * 3
                    play("turn \(n) \(t)", 60) { k in
                        g.sky.hour = t
                        SelfTest.eyeAt(q, y0 + Float(min(k, 40)) * 9 * .pi / 180, 1.7, 0.02)
                    }
                }
            }
        }
        // a car pushed along at 40 m/s, the camera behind it; and the figure of the player at 5 m/s
        if want("ride") {
            for (n, p, l) in places where ["street", "quay", "champs", "square"].contains(n) {
                for t in Measure.env("HOURS") == nil ? [Float(7), 18.6, 19.7] : hours {
                    let d = norm(l - p), y0 = headingOf(d)
                    scene(p, y0, t)
                    let c = g.spawnCar(.sport, 4, p, y0), f = g.player.fig.node, was = f.simdPosition
                    func at(_ q: V2) -> V3 { v3(q, City.ground(q)) }
                    let base = c.node.simdPosition.y - City.ground(p)
                    play("ride \(n) \(t)", 90) { k in
                        let s = Float(k) / 60 * 40, q = p + d * (7 + s)
                        g.sky.hour = t
                        c.node.simdPosition = at(q) + V3(0, base, 0)
                        SelfTest.eyeAt(p + d * s, y0, 2.4, -0.06)
                    }
                    c.node.removeFromParentNode()
                    g.vehicles.removeAll { $0 === c }
                    play("figure \(n) \(t)", 60) { k in
                        let s = Float(k) / 60 * 5
                        g.sky.hour = t
                        f.simdPosition = at(p + d * (4 + s))
                        SelfTest.eyeAt(p + d * s, y0, 1.7, -0.06)
                    }
                    f.simdPosition = was
                }
            }
        }
        if want("fade") {
            for (n, h0, h1) in [("evening", Float(20.0), Float(20.85)), ("morning", 5.4, 6.3)] {
                for (pn, p, l) in places where ["quay", "street", "champs"].contains(pn) {
                    scene(p, headingOf(l - p), h0)
                    play("fade \(n) \(pn)", 170) { k in
                        g.sky.hour = h0 + (h1 - h0) * Float(k) / 170
                        SelfTest.eyeAt(p, headingOf(l - p), 1.7, 0.02)
                    }
                }
            }
        }
        if want("jump") {
            let t = [Float(12), 19.7, 6.5, 13, 22, 19.9, 20.3]
            for (pn, p, l) in places where ["quay", "champs", "square"].contains(pn) {
                scene(p, headingOf(l - p), 12)
                play("jump \(pn)", 175) { k in
                    g.sky.hour = t[k / 25]
                    SelfTest.eyeAt(p, headingOf(l - p), 1.7, 0.02)
                }
            }
        }
        // from place to place, as after a death: with a cut and without one
        if want("place") {
            for cut in [true, false] {
                scene(places[0].1, 0, 19.5)
                play("place \(cut ? "cut" : "no cut")", 140) { k in
                    let (_, p, l) = places[k / 20]
                    g.sky.hour = 19.5
                    if cut && k % 20 == 0 { g.scene.cut = true }
                    SelfTest.eyeAt(p, headingOf(l - p), 1.7, 0.02)
                }
            }
        }
        SelfTest.check(all > 0 && bad == 0, "stable frozen views")
        SelfTest.log("FROZEN \(bad) of \(all) cases to look at")
    }
    /// "hill,6.4,0,200,392;…": which triangles lie between the sun and the point behind a pixel (1280 x 736) of the place, turned by so many degrees, and what the skyline of the houses says there
    static func between(_ a: String) {
        SelfTest.begin()
        g.missions.cooldown = 9999
        g.fixedRain = 0
        let W = g.city.world
        func hits(_ o: V3, _ d: V3, _ far: Float) -> [(Float, String)] {
            var l: [(Float, String)] = []
            for (gi, k) in W.chunks.enumerated() {
                let v = k.center - o, t = simd_dot(v, d)
                if t < -k.radius || t > far + k.radius || simd_length(v - d * t) > k.radius { continue }
                let vb = k.vb.contents() + k.vo, ib = k.order(0..<k.blend.upperBound)
                func P(_ i: UInt32) -> V3 {
                    let q = (vb + Int(i) * 32).assumingMemoryBound(to: Float.self)
                    return V3(q[0], q[1], q[2])
                }
                for (n, rg) in [("opaque", k.opaque), ("cut", k.cut), ("far wall", k.extra)] {
                    for t in stride(from: rg.lowerBound, to: rg.upperBound, by: 3) {
                        let a = P(ib[t]), b = P(ib[t + 1]), c = P(ib[t + 2]), e1 = b - a, e2 = c - a, h = simd_cross(d, e2),
                            det = simd_dot(e1, h)
                        if abs(det) < 1e-9 { continue }
                        let s = o - a, u = simd_dot(s, h) / det, q = simd_cross(s, e1), w = simd_dot(d, q) / det, m = simd_dot(e2, q) / det
                        if u < 0 || w < 0 || u + w > 1 || m < 0.02 || m > far { continue }
                        l.append(
                            (
                                m,
                                "\(String(format: "%.1f", m)) m \(n) \(M(rawValue: Int((vb + Int(ib[t]) * 32).assumingMemoryBound(to: PV.self).pointee.aux & 255)).map { "\($0)" } ?? "?") \(det > 0 ? "front" : "back") at height \(String(format: "%.1f", (o + d * m).y)), ground \(String(format: "%.1f", City.ground(V2((o + d * m).x, (o + d * m).z))))"
                            ))
                    }
                }
            }
            return l.sorted { $0.0 < $1.0 }
        }
        for q in a.split(separator: ";") {
            let f = q.split(separator: ",").map(String.init), v = f.dropFirst().compactMap { Float($0) }
            guard v.count >= 2, let (_, p, l) = places.first(where: { $0.0 == f.first }) else {
                SelfTest.stop("unknown or incomplete view \(q)", unknown: true)
            }
            let y0 = headingOf(l - p)
            g.sky.hour = v[0]
            SelfTest.put(g.walkSpot(p), y0)
            SelfTest.sim(1.5)
            g.sky.hour = v[0]
            g.sky.weather(wet: 0, rain: 0)
            SelfTest.eyeAt(V2(g.player.pos.x, g.player.pos.y) - headingVec(y0) * 3, y0 + v[1] * .pi / 180, 1.7, 0.02)
            let c = g.scene.cam, e = c.pos, fw = simd_normalize(c.look - e), rt = simd_normalize(simd_cross(fw, V3(0, 1, 0))),
                up = simd_cross(rt, fw), k = tan(Float(62) * .pi / 360),
                d = simd_normalize(fw + rt * ((v[2] / 1280 * 2 - 1) * k * 1280 / 736) + up * ((1 - v[3] / 736 * 2) * k)), s = g.sky.lightDir
            SelfTest.log("BETWEEN \(q): eye \(e), sun \(s)")
            guard let h = hits(e, d, 900).first else {
                SelfTest.check(false, "nothing there")
                continue
            }
            let o = e + d * h.0 - d * 0.05
            SelfTest.check(h.0.isFinite, "hit in view \(q)")
            SelfTest.log("  sees \(h.1), point \(o)")
            for x in hits(o, s, 1500).prefix(14) { SelfTest.log("  to the sun: " + x.1) }
            for b in W.blds {
                let A = b.a, B = b.b, r = V2(s.x, s.z), n = B - A, P = V2(o.x, o.z), den = r.x * n.y - r.y * n.x
                if abs(den) < 1e-6 { continue }
                let w = A - P, t = (w.x * n.y - w.y * n.x) / den, u = (w.x * r.y - w.y * r.x) / den
                if t > 0 && u >= 0 && u <= 1 && o.y + s.y * t < b.top {
                    SelfTest.log(
                        String(
                            format: "  house wall %.1f m away, ray at %.1f, wall top %.1f, foot %.1f, ground %.1f", t, o.y + s.y * t, b.top,
                            2 * b.center.y - (b.hi - 1), City.ground(P + r * t)))
                }
            }
        }
    }
}

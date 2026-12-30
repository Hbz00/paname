import Metal
import simd
import Foundation
import AppKit

/// Looks for faults that show only from one picture to the next: after the camera has jumped, in smoke, in wet reflections, in panes, in leaves while the clock stands still.
extension SelfTest {
    private struct Pic {
        let px: [UInt8], w: Int, h: Int
        init(_ t: MTLTexture) {
            var p = [UInt8](repeating: 0, count: t.width * t.height * 4)
            t.getBytes(&p, bytesPerRow: t.width * 4, from: MTLRegionMake2D(0, 0, t.width, t.height), mipmapLevel: 0)
            (px, w, h) = (p, t.width, t.height)
        }
        func lum(_ x: Int, _ y: Int) -> Float {
            let i = (y * w + x) * 4
            return Float(px[i + 2]) * 0.2126 + Float(px[i + 1]) * 0.7152 + Float(px[i]) * 0.0722
        }
        var mean: Float {
            var s: Float = 0, n: Float = 0
            for y in stride(from: 0, to: h, by: 3) {
                for x in stride(from: 0, to: w, by: 3) {
                    s += lum(x, y)
                    n += 1
                }
            }
            return s / n
        }
        /// how much fine drawing there is
        var detail: Float {
            var s: Float = 0
            for y in stride(from: 1, to: h - 1, by: 2) {
                for x in stride(from: 1, to: w - 1, by: 2) {
                    s += abs(4 * lum(x, y) - lum(x - 1, y) - lum(x + 1, y) - lum(x, y - 1) - lum(x, y + 1))
                }
            }
            return s / Float(w * h / 4)
        }
        /// share of points that differ by more than 4 of 255, mean difference, and the squares of 16 points that differ most, darker and brighter
        func against(_ o: Pic) -> String {
            var s: Float = 0, n = 0, lo: Float = 0, hi: Float = 0
            for by in 0..<(h / 16) {
                for bx in 0..<(w / 16) {
                    var b: Float = 0
                    for y in 0..<16 {
                        for x in 0..<16 {
                            let d = lum(bx * 16 + x, by * 16 + y) - o.lum(bx * 16 + x, by * 16 + y)
                            b += d
                            s += abs(d)
                            if abs(d) > 4 { n += 1 }
                        }
                    }
                    lo = min(lo, b / 256)
                    hi = max(hi, b / 256)
                }
            }
            let c = Float((w / 16) * (h / 16) * 256)
            return String(format: "mean %.2f, %.1f %% of points by more than 4, squares %+.0f to %+.0f", s / c, Float(n) / c * 100, lo, hi)
        }
        func write(_ n: String) {
            var p = px
            let c = CGContext(
                data: &p, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
            SelfTest.writeJPEG(c.makeImage()!, 0.94, out + "/" + n + ".jpg")
        }
    }
    private static func canvas() -> MTLTexture {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: r.OW, height: r.OH, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]
        d.storageMode = .shared
        return r.dev.makeTexture(descriptor: d)!
    }
    /// draws `n` pictures one after the other as the game does, two on their way at a time, and gives back those in `keep`
    private static func reel(_ n: Int, keep: [Int], dt: Float = 1 / 60, _ step: (Int) -> Void) -> [Pic] {
        let x = canvas()
        var kept: [MTLTexture] = []
        for k in 0..<n {
            step(k)
            var t = x
            if keep.contains(k) {
                t = canvas()
                kept.append(t)
            }
            autoreleasepool { r.render(g.scene, time: g.time, dt: dt, hud: nil, target: t, wait: k == n - 1) }
        }
        return kept.map(Pic.init)
    }
    private static func rest(_ n: Int = 40) {
        r.frame = 960
        g.scene.cut = true
        g.sky.stale = true
        _ = reel(30, keep: [], dt: 0.4) { _ in }
        _ = reel(n, keep: []) { _ in }
    }
    private static func eye(_ p: V2, _ yaw: Float, _ pitch: Float = -0.06, _ up: Float = 1.75) {
        let e = v3(p, City.ground(p) + up)
        g.scene.cam.pos = e
        g.scene.cam.look = e + v3(headingVec(yaw), pitch) * 10
        g.scene.cam.fieldOfView = 62
        g.camPos = e
        g.atmosphere(1 / 60)
    }
    private static func scene(_ p: V2, _ yaw: Float, _ hour: Float, _ rain: Float) {
        g.sky.hour = hour
        g.fixedRain = rain
        g.sky.stale = true
        put(p, yaw)
        sim(1)
        eye(p, yaw)
    }

    /// parts to look at, with commas between them: cuts, panes, smoke, wet, wind; or quit alone
    static func glitch(_ a: String) {
        let on = Set(a.split(separator: ",").map(String.init))
        func want(_ n: String) -> Bool { on.isEmpty || on.contains(n) }
        r.resize(big, big * 5 / 8, sharp)
        noHud = true
        // leaves while the upscaler is still getting ready
        if on == ["quit"] {
            begin()
            _ = reel(8, keep: []) { _ in }
            r.resize(big - 160, (big - 160) * 5 / 8, sharp)
            for _ in 0..<2 { r.render(g.scene, time: g.time, dt: 1 / 60, hud: nil, target: canvas()) }
            return
        }
        requireNames(Array(on), ["cuts", "panes", "smoke", "wet", "wind"])
        if want("cuts") { jumps() }
        if g.mode == .menu { begin() }
        g.missions.lines = []
        g.missions.cooldown = 9999
        g.player.fig.node.isHidden = true
        if want("panes") { panes() }
        if want("smoke") { puffs() }
        if want("wet") { mirrors() }
        if want("wind") { leaves() }
    }
    /// title -> street, and death -> hospital, as the game does it
    private static func jumps() {
        let keep = [0, 1, 2, 3, 4, 6, 8, 12, 30, 120]
        func judge(_ n: String, _ p: [Pic], _ first: Int) {
            for (i, k) in keep.enumerated() where k < 30 || k == 120 { p[i].write("\(n)_\(k)") }
            let end = p.last!.mean
            log("\(n): brightness " + zip(keep, p).map { "\($0):\(Int($1.mean + 0.5))" }.joined(separator: " "))
            let late = zip(keep, p).filter { $0.0 >= first }.map { abs($0.1.mean / end - 1) }.max()!
            check(
                late < 0.12, String(format: "\(n): from picture \(first) on the brightness is right (off by %.0f %% at most)", late * 100))
            let over = p.map { $0.mean / end - 1 }.max()!
            check(over < 0.12, String(format: "\(n): no picture is too bright (%.0f %%)", over * 100))
        }
        g.fixedRain = 0
        g.mode = .menu
        _ = reel(70, keep: []) { _ in g.tick(1 / 60) }
        g.savedHour = 11
        g.player.pos = V2(-57, 125)
        g.input.hit("return")
        judge("begin", reel(121, keep: keep) { _ in g.tick(1 / 60) }, 12)
        g.missions.cooldown = 9999
        g.sky.hour = 12
        g.sky.stale = true
        put(g.walkSpot(V2(-800, -505)), -1.9)
        _ = reel(60, keep: []) { _ in g.tick(1 / 60) }
        g.over(1)
        _ = reel(20, keep: []) { _ in g.tick(1 / 60) }
        g.overT = 4.19
        judge("respawn", reel(121, keep: keep) { _ in g.tick(1 / 60) }, 12)
    }
    /// a row of points at eye level that lights up in a window
    private static func panes() {
        for (n, p, yaw, h) in [("shops", V2(-57, 125), Float(1.4), Float(11)), ("front", V2(-40, 128), 3.14, 14)] {
            scene(p, yaw, h, 0)
            eye(p, yaw, -0.02)
            rest(20)
            let x = canvas()
            var last: Pic? = nil, hits = 0, top: Float = 0, at = 0, peak: Pic? = nil
            for _ in 0..<150 {
                autoreleasepool { r.render(g.scene, time: g.time, dt: 1 / 60, hud: nil, target: x, wait: true) }
                let q = Pic(x)
                if let l = last {
                    var most: Float = 0, row = 0
                    for y in 0..<q.h {
                        var s: Float = 0
                        for c in stride(from: 0, to: q.w, by: 2) { s += max(0, q.lum(c, y) - l.lum(c, y) - 12) }
                        s /= Float(q.w / 2)
                        if s > most {
                            most = s
                            row = y
                        }
                    }
                    if most > 2.5 { hits += 1 }
                    if most > top {
                        top = most
                        at = row
                        peak = q
                    }
                }
                last = q
            }
            peak!.write("panes_\(n)")
            check(
                hits == 0,
                String(
                    format: "panes, \(n): \(hits) of 150 pictures with a row that lights up; strongest %.2f, at row \(at) of \(last!.h)",
                    top))
        }
    }
    /// how much a puff changes from one picture to the next. Without smoke first, to know where the smoke is
    private static func puffs() {
        let p = V2(-40, 139), d = headingVec(1.4), base = City.ground(p)
        scene(p, 1.4, 14, 0)
        let t0 = g.time
        for (n, kind, rate) in [("tyre", Game.FX.tyre, Float(0.5)), ("smoke", .smoke, 0.25)] {
            var seq: [[Pic]] = []
            for with in [false, true] {
                g.scene.parts = []
                g.rng = RNG(77)
                eye(p, 1.4, -0.12)
                rest(10)
                seq.append(
                    reel(100, keep: Array(88..<100)) { k in
                        g.time = t0 + Float(k) / 60
                        if with && g.rng.chance(rate) { g.fx(kind, v3(p + d * (5 + Float(k) * 0.03), base + 0.1)) }
                        for i in g.scene.parts.indices {
                            var q = g.scene.parts[i]
                            q.age += 1 / 60
                            q.p += q.v / 60
                            q.v *= 1 - min(q.drag / 60, 1)
                            q.v.y -= q.g / 60
                            g.scene.parts[i] = q
                        }
                        g.scene.parts.removeAll { $0.age >= $0.life }
                        eye(p, 1.4, -0.12)
                    })
            }
            var t = [Float(0), 0], c = 0, big = 0
            for i in 1..<12 {
                for y in stride(from: 0, to: seq[0][0].h, by: 2) {
                    for x in stride(from: 0, to: seq[0][0].w, by: 2) {
                        if abs(seq[1][i].lum(x, y) - seq[0][i].lum(x, y)) < 5 { continue }
                        c += 1
                        for q in 0..<2 { t[q] += abs(seq[q][i].lum(x, y) - seq[q][i - 1].lum(x, y)) }
                        if abs(seq[1][i].lum(x, y) - seq[1][i - 1].lum(x, y)) > 8 { big += 1 }
                    }
                }
            }
            for k in 4..<8 { seq[1][k].write("\(n)_\(k)") }
            let m = Float(max(c, 1))
            check(
                Float(big) / m < 0.02,
                String(
                    format:
                        "\(n): inside the smoke a point changes by %.2f from picture to picture (%.2f without smoke), %.1f %% of points by more than 8",
                    t[1] / m, t[0] / m, Float(big) / m * 100))
        }
        g.scene.parts = []
    }
    /// the last picture of a movement on wet ground against the same place at rest: what differs is left over from earlier pictures
    private static func mirrors() {
        r.blurOn = false
        let q = V2(-60, 139)
        for (n, h, turn, go, car) in [
            ("still", Float(22.5), Float(0), Float(0), false), ("turn", 22.5, 200, 0, false), ("drive", 22.5, 0, 14, false),
            ("passing", 22.5, 0, 0, true), ("dusk", 20.2, 0, 0, true)
        ] {
            scene(q, 1.4, h, 0)
            r.wet = 1
            g.wet = 1
            let c = car ? g.spawnCar(.sedan, 4, q, 0) : nil, side = perp(headingVec(1.4))
            g.vehicles.removeAll { o in
                if c != nil, o !== c!, dist(o.pos, q) < 25 {
                    o.node.removeFromParentNode()
                    return true
                }
                return false
            }
            func pose(_ k: Int) {
                let s = Float(k) / 60
                if let c = c {
                    c.heading = headingOf(side)
                    c.pos = q + headingVec(1.4) * 8 + side * (s * 12 - 3.2)
                    c.y = City.ground(c.pos)
                    c.place()
                }
                eye(q + headingVec(1.4) * go * s, 1.4 + turn * .pi / 180 * s)
                r.wet = 1
            }
            pose(0)
            rest(2)
            pose(0)
            rest(60)
            let a = reel(24, keep: [23]) { pose($0) }[0],
                b = reel(90, keep: [84, 85, 86, 87, 88, 89], dt: 0) { _ in } /* no time for the eye to change */
            a.write("wet_\(n)_moving")
            b.last!.write("wet_\(n)_rest")
            var f: Float = 0
            for i in 1..<b.count {
                var s: Float = 0
                for y in stride(from: 0, to: a.h, by: 2) {
                    for x in stride(from: 0, to: a.w, by: 2) { s += abs(b[i].lum(x, y) - b[i - 1].lum(x, y)) }
                }
                f += s / Float(a.w * a.h / 4) / 5
            }
            log(
                "wet, \(n): moving against rest " + a.against(b.last!)
                    + String(format: "; at rest a point changes by %.3f from picture to picture", f))
            if let c = c {
                c.node.removeFromParentNode()
                g.vehicles.removeAll { $0 === c }
            }
        }
        r.blurOn = true
    }
    /// leaves in the wind while the game is paused, and in the slow motion after a fall
    private static func leaves() {
        let p = V2(-48, 128)
        for (n, h, rain) in [("dry", Float(10), Float(0)), ("rain", 14, 1)] {
            scene(p, 1.2, h, rain)
            eye(p, 1.2, 0.45)
            let T = g.time + 3
            var line = ""
            for (m, step) in [("play", Float(1) / 60), ("paused", 0), ("slow", 0.35 / 60)] {
                g.time = T - 70 * step
                rest(1)
                let x = reel(70, keep: [68, 69]) { _ in g.time += step }
                x[1].write("wind_\(n)_\(m)")
                line += String(format: "  \(m) %.2f", x[1].detail)
            }
            log("leaves, \(n): fine drawing" + line)
        }
    }
}

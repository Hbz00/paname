import Metal
import AppKit
import simd

/// Measurements for the speed work: the old and the new way of drawing in one run, side by side in time and in the picture.
/// A bit of `Renderer.cfg` is one speed-up; a cleared bit draws the old way.
enum Measure {
    static var g: Game { SelfTest.g }
    static var r: Renderer { SelfTest.r }
    static func log(_ s: String) { SelfTest.log(s) }
    static func env(_ n: String) -> String? { ProcessInfo.processInfo.environment[n] }
    static func screen(_ w: Int, _ h: Int, _ shared: Bool) -> MTLTexture {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]
        d.storageMode = shared ? .shared : .private
        r.resize(w, h, SelfTest.sharp)
        return GPU.need(r.dev.makeTexture(descriptor: d))
    }
    /// "all" is every speed-up, "none" is none, "3" is all but bit 3, "+3" is only bit 3
    static func parse(_ a: String) -> [(String, Int)] {
        a.split(separator: ",").map { q in
            let s = String(q)
            if s == "all" { return (s, ~0) }
            if s == "none" { return (s, 0) }
            if s.hasPrefix("+") { return (s, 1 << Int(s.dropFirst())!) }
            return ("-" + s, ~s.split(separator: ".").reduce(0) { $0 | 1 << Int($1)! })
        }
    }

    /// "all,3,none": time of each way, taken in turn so that a slow spell of the Mac hits all of them. AT=day,night,low PLACE=x,z,yaw ROUNDS PROF
    static func study(_ a: String) {
        SelfTest.begin()
        let tx = screen(2784, 1604, false), ways = parse(a.isEmpty ? "all,none" : a), rounds = env("ROUNDS").flatMap { Int($0) } ?? 3
        func one() {
            autoreleasepool {
                g.tick(1 / 60)
                r.render(g.scene, time: g.time, dt: 1 / 60, hud: g.hud, target: tx, wait: true)
            }
        }
        let at = env("PLACE")?.split(separator: ",").compactMap { Float($0) } ?? [-57, 125, 1.4],
            yaws: [(String, Float)] =
                at.count > 2 && env("PLACE") != nil
                ? [("ahead", at[2]), ("right", at[2] + 1.5), ("back", at[2] + 3.1)] : [("east", 1.4), ("house", 2.3), ("west", 4.5)]
        func quarter(_ v: [Double]) -> Double {
            let s = v.sorted()
            return s.isEmpty ? 0 : s[s.count / 4]
        }
        for (n, hr, w) in [("day", Float(11), Float(0)), ("low", 18.6, 0), ("night", 22.5, 1)] where (env("AT") ?? "day,night").contains(n)
        {
            g.fixedRain = w
            g.sky.hour = hr
            put(at, at[2])
            SelfTest.sim(0.5)
            var all: [[Double]] = ways.map { _ in [] }, allC = all, floor = 1e9
            for (yn, yaw) in yaws {
                var ms: [[[Double]]] = ways.map { _ in Array(repeating: [], count: 8) }, cpu: [[Double]] = ways.map { _ in [] }
                for _ in 0..<24 {
                    g.yaw = yaw
                    g.sinceMouse = 0
                    one()
                }
                var done = 0, tries = 0
                while done < rounds && tries < rounds * 3 {
                    tries += 1
                    var round: [[(Int, Double, Double)]] = ways.map { _ in [] }
                    for k in 0..<ways.count {
                        let i = (k + tries) % ways.count
                        Renderer.cfg = ways[i].1
                        for f in 0..<24 {
                            g.yaw = yaw
                            g.sinceMouse = 0
                            let ph = Int(r.frame % 8), a = CACurrentMediaTime()
                            one()
                            let t = (CACurrentMediaTime() - a) * 1000
                            if f >= 8 { round[i].append((ph, r.lastMS, t - r.lastMS)) }
                        }
                    }
                    let level = quarter(round.flatMap { $0.map(\.1) })
                    floor = min(floor, level)
                    if level > floor * 1.3 {
                        log(String(format: "   %@ %@: a round at %.1f ms thrown away, the Mac was busy", n, yn, level))
                        continue
                    }
                    done += 1
                    for i in ways.indices {
                        for (p, m, c) in round[i] {
                            ms[i][p].append(m)
                            cpu[i].append(c)
                            all[i].append(m)
                            allC[i].append(c)
                        }
                    }
                }
                for (i, (name, _)) in ways.enumerated() {
                    func lo(_ p: [Int]) -> String { String(format: "%.2f", quarter(p.flatMap { ms[i][$0] })) }
                    let v = ms[i].flatMap { $0 }.sorted()
                    if v.isEmpty { continue }
                    log(
                        String(
                            format: "%@ %@ %@: quarter %.2f median %.2f processor %.2f", n, yn, name, quarter(v), v[v.count / 2],
                            quarter(cpu[i])) + "   by shadow map: 0 \(lo([7]))  0+1 \(lo([0, 2, 4, 6]))  0+2 \(lo([1, 5]))  0+3 \(lo([3]))")
                }
                if env("PROF") != nil {
                    for (name, c) in ways {
                        Renderer.cfg = c
                        for _ in 0..<8 { one() }
                        r.prof = true
                        r.passMS = [:]
                        r.tris = [:]
                        for _ in 0..<24 {
                            g.yaw = yaw
                            one()
                        }
                        r.prof = false
                        for (k, v) in r.tris.sorted(by: { $0.key < $1.key }) { log("   \(name) " + k + " " + v) }
                        log(
                            "   \(name): "
                                + r.passMS.map { ($0.key, quarter($0.value)) }.sorted { $0.1 > $1.1 }.filter { $0.1 > 0.02 }.map {
                                    "\($0.0) \(String(format: "%.2f", $0.1))"
                                }.joined(separator: ", "))
                    }
                }
            }
            for (i, (name, _)) in ways.enumerated() where !all[i].isEmpty {
                let v = all[i].sorted()
                log(
                    String(
                        format: "%@ ALL %@: quarter %.2f median %.2f mean %.2f, processor %.2f", n, name, quarter(v), v[v.count / 2],
                        v.reduce(0, +) / Double(v.count), quarter(allC[i])))
            }
        }
        Renderer.cfg = ~0
    }
    private static func put(_ at: [Float], _ h: Float) { SelfTest.put(g.walkSpot(V2(at[0], at[1])), h) }

    typealias Pic = [UInt8]
    struct Gap { var mean = 0.0, worst = 0.0, x = 0, y = 0, loud = 0 }
    /// mean difference of two pictures, and the 16-pixel block that differs most, out of 255
    static func gap(_ a: Pic, _ b: Pic, _ W: Int, _ H: Int) -> Gap {
        var o = Gap(), tot = 0.0
        a.withUnsafeBufferPointer { a in
            b.withUnsafeBufferPointer { b in
                for by in 0..<(H / 16) {
                    for bx in 0..<(W / 16) {
                        var s = 0
                        for y in (by * 16)..<(by * 16 + 16) {
                            var i = (y * W + bx * 16) * 4
                            for _ in 0..<16 {
                                s += abs(Int(a[i]) - Int(b[i])) + abs(Int(a[i + 1]) - Int(b[i + 1])) + abs(Int(a[i + 2]) - Int(b[i + 2]))
                                i += 4
                            }
                        }
                        let m = Double(s) / 768
                        tot += m
                        if m > 6 { o.loud += 1 }
                        if m > o.worst {
                            o.worst = m
                            o.x = bx * 16 + 8
                            o.y = by * 16 + 8
                        }
                    }
                }
            }
        }
        o.mean = tot / Double((W / 16) * (H / 16))
        return o
    }
    /// the places around the worst block, one picture beside the other and their difference six times stronger
    static func crop(_ ps: [Pic], _ W: Int, _ H: Int, _ x: Int, _ y: Int, _ path: String) {
        let w = 360, h = 280, n = ps.count + 1, x0 = min(max(x - w / 2, 0), W - w), y0 = min(max(y - h / 2, 0), H - h)
        var px = Pic(repeating: 255, count: w * n * h * 4)
        for j in 0..<h {
            for i in 0..<w {
                let s = ((y0 + j) * W + x0 + i) * 4
                for c in 0..<3 {
                    for (k, p) in ps.enumerated() { px[(j * w * n + k * w + i) * 4 + c] = p[s + c] }
                    px[(j * w * n + (n - 1) * w + i) * 4 + c] = UInt8(
                        min(255, abs(Int(ps[ps.count - 1][s + c]) - Int(ps[ps.count - 2][s + c])) * 6))
                }
            }
        }
        write(&px, w * n, h, path)
    }
    static func write(_ px: inout Pic, _ w: Int, _ h: Int, _ path: String) {
        let c = CGContext(
            data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
        SelfTest.writeJPEG(c.makeImage()!, 0.92, path)
    }

    /// "3": a frozen scene drawn old, old again and new (all bits, against all but bit 3): standing, walking, driving, turning. VIEWS=east,west HOURS=11,18.6,22.5
    private static func shops() { for p in g.peds where !p.removed && g.indoors(p.spot) { g.tend(p, 0) } }
    static func compare(_ a: String) {
        SelfTest.begin()
        g.missions.lines = []
        SelfTest.noHud = true
        let W = SelfTest.big, H = W * 1604 / 2784 / 16 * 16, tx = screen(W, H, true)
        // "each:9,12": today's picture twice, then once without each of these parts
        let many = a.hasPrefix("each:"), q = parse(many ? String(a.dropFirst(5)) : a), old = many ? ~0 : q[0].1,
            news = many ? q : [q.count > 1 ? q[1] : ("", ~0)]
        var flagged = 0, rows = 0
        let views: [(String, V2, V2, Float, Float)] = [
            ("east", V2(-57, 128), V2(20, 150), 1.8, 4), ("west", V2(-10, 141), V2(-128, 118), 1.8, 6),
            ("shops", V2(-40, 134), V2(-31, 122), 1.7, 1.5), ("roof", V2(-57, 128), V2(-74, -75), 34, 20),
            ("quay", V2(-120, 40), V2(-74, -75), 7, 22), ("high", V2(-20, 143), V2(-320, -300), 60, 0),
            ("champs", V2(-800, -505), V2(-900, -540), 1.8, 4), ("latin", V2(-40, 190), V2(-20, 240), 1.8, 4),
            ("parvis", V2(-55, -90), V2(-30, -22), 1.8, 4), ("square", V2(290, -20), V2(362, -8), 1.8, 4),
            ("hill", V2(-125, -890), V2(-125, -960), 1.8, 6), ("river", V2(-150, -10), V2(-40, -22), 1.8, 4),
            ("palace", V2(-245, -250), V2(-245, -320), 1.8, 4), ("plain", V2(-900, -118), V2(-995, -118), 1.8, 10)
        ]
        let want = (env("VIEWS") ?? "east,west,shops,roof,quay,high").split(separator: ",").map(String.init),
            hours = (env("HOURS") ?? "11,18.6,22.5").split(separator: ",").compactMap { Float($0) }
        for hr in hours {
            for (vn, e, l, h, ah) in views where want.contains(vn) {
                g.sky.hour = hr
                g.fixedRain = hr > 21 ? 1 : 0
                SelfTest.put(g.walkSpot(e), headingOf(l - e))
                SelfTest.sim(1.2)
                let time = g.time
                var sets: [[(String, Pic)]] = []
                for (turn, c) in ([old, old, old] + news.map { $0.1 }).enumerated() {
                    Renderer.cfg = c
                    var p = v3(e, h), dir = simd_normalize(v3(l, ah) - p), out: [(String, Pic)] = [], k = 0
                    r.frame = 4096
                    r.exposure = 0.3
                    r.reset = true
                    g.sky.stale = true
                    func one(_ dt: Float = 1 / 60) {
                        autoreleasepool {
                            g.scene.cam.pos = p
                            g.scene.cam.look = p + dir * 40
                            g.scene.cam.fieldOfView = 62
                            g.camPos = p
                            shops()
                            r.render(g.scene, time: time + Float(k) / 60, dt: dt, hud: nil, target: tx, wait: true)
                            k += 1
                        }
                    }
                    func grab(_ n: String) {
                        var px = Pic(repeating: 0, count: W * H * 4)
                        tx.getBytes(&px, bytesPerRow: W * 4, from: MTLRegionMake2D(0, 0, W, H), mipmapLevel: 0)
                        out.append((n, px))
                    }
                    // the first round only gets the light and the exposure of this hour going
                    g.camPos = p
                    g.atmosphere(0)
                    for i in 0..<70 { one(i < 20 ? 0.4 : 1 / 60) }
                    if turn == 0 { continue }
                    grab("still")
                    let fl = simd_normalize(V3(dir.x, 0, dir.z))
                    for i in 0..<60 {
                        p += fl * 0.023
                        one()
                        if i == 25 { grab("walk1") }
                    }
                    grab("walk2")
                    for i in 0..<60 {
                        p += fl * 0.23
                        one()
                        if i == 25 { grab("drive1") }
                    }
                    grab("drive2")
                    for i in 0..<60 {
                        let c = cos(Float(0.01)), s = sin(Float(0.01))
                        dir = V3(dir.x * c + dir.z * s, dir.y, dir.z * c - dir.x * s)
                        one()
                        if i == 25 { grab("turn1") }
                    }
                    grab("turn2")
                    sets.append(out)
                }
                for (j, nw) in news.enumerated() {
                    for i in sets[0].indices {
                        let n = sets[0][i].0 + nw.0, a = sets[0][i].1, b = sets[1][i].1, c = sets[2 + j][i].1, oo = gap(a, b, W, H),
                            on = gap(a, c, W, H), on2 = gap(b, c, W, H), w = min(on.worst, on2.worst)
                        rows += 1
                        let bad = w > max(oo.worst * 1.5, 3) || on.mean > max(oo.mean * 1.5, 0.05)
                        if bad { flagged += 1 }
                        log(
                            String(
                                format:
                                    "%@ %4.1f h %@ %@: old/old mean %.3f worst %.1f, old/new mean %.3f worst %.1f at %d,%d, blocks off by 6: %d against %d",
                                bad ? "LOOK" : "same", hr, vn, n, oo.mean, oo.worst, on.mean, on.worst, on.x, on.y, on.loud, oo.loud))
                        if bad { crop([a, b, c], W, H, on.x, on.y, SelfTest.out + "/c_\(Int(hr))_\(vn)_\(n).jpg") }
                    }
                }
            }
        }
        Renderer.cfg = ~0
        log("\(flagged) of \(rows) comparisons to look at")
    }

    /// at least `n` numbers with commas between them, and nothing that is not a number
    private static func numbers<T: LosslessStringConvertible>(_ q: Substring, _ n: Int) -> [T]? {
        let p = q.split(separator: ",", omittingEmptySubsequences: false), v = p.compactMap { T($0.trimmingCharacters(in: .whitespaces)) }
        return v.count == p.count && v.count >= n ? v : nil
    }
    /// the views for `truth`; nil if there are none or one of them cannot be drawn
    static func views(_ a: String) -> [[Float]]? {
        let l = a.split(separator: ";"),
            v = l.compactMap { q -> [Float]? in
                guard let v: [Float] = numbers(q, 8), v.allSatisfy(\.isFinite), V2(v[0], v[1]) != V2(v[2], v[3]), (0...24).contains(v[4]),
                    (0...1).contains(v[5])
                else { return nil }
                return v
            }
        return v.isEmpty || v.count < l.count ? nil : v
    }
    /// the parts "x,y,w,h;…" of a picture this large; nil if one does not lie in it
    static func parts(_ a: String, _ W: Int, _ H: Int) -> [[Int]]? {
        let l = a.split(separator: ";"),
            v = l.compactMap { q -> [Int]? in
                guard let c: [Int] = numbers(q, 4), c.count == 4, c[2] > 0, c[3] > 0, c[2] <= W, c[3] <= H, (0...W - c[2]).contains(c[0]),
                    (0...H - c[3]).contains(c[1])
                else { return nil }
                return c
            }
        return v.count < l.count ? nil : v
    }

    /// "x,z,look x,look z,hour,rain,height,look height;…": the same frozen view as a reference picture (every point its own long gathered light, drawn four times as fine) and as the game draws it, whole and without the parts in WITHOUT=11,…. CROP=x,y,w,h in the 1392 wide picture, blown up; says how far each lies from the reference. CAR: a sports car stands at the point looked at
    static func truth(_ a: String) {
        let W = 1392, H = 800
        guard let views = views(a) else {
            SelfTest.check(false, "truth cannot draw the views \"\(a)\"")
            return
        }
        guard let crops = parts(env("CROP") ?? "", W, H) else {
            SelfTest.check(false, "CROP=\(env("CROP") ?? "") does not lie in a picture of \(W) x \(H)")
            return
        }
        SelfTest.begin()
        g.missions.lines = []
        SelfTest.noHud = true
        let ways: [(String, Int)] = [("game", ~0)] + parse(env("WITHOUT") ?? "11")
        // every view for itself: on foot, and the car of the view before is gone
        for (vi, v) in views.enumerated() {
            let e = V2(v[0], v[1]), l = V2(v[2], v[3])
            if let old = g.player.vehicle {
                g.exitCar(force: true)
                g.removeCar(old)
                SelfTest.sim(1)
            }
            g.sky.hour = v[4]
            g.fixedRain = v[5]
            SelfTest.put(g.walkSpot(e), headingOf(l - e))
            if env("CAR") != nil && !SelfTest.drop(.sport, l) {
                SelfTest.check(false, "truth view \(vi) has no car of its own")
                continue
            }
            SelfTest.sim(1.2)
            let time = g.time, p = v3(e, v[6]), dir = simd_normalize(v3(l, v[7]) - p)
            var out: [(String, Pic)] = []
            g.scene.cam.pos = p
            g.camPos = p
            shops()
            g.models.settle(g.vehicles, p)
            func shoot(_ w: Int, _ h: Int, _ s: Float, _ frames: Int, _ grabs: Int, _ cfg: Int, _ truth: Bool) -> Pic {
                Renderer.cfg = cfg
                Renderer.truth = truth
                defer {
                    Renderer.truth = false
                    Renderer.cfg = ~0
                }
                let tx = screen(w, h, true)
                r.resize(w, h, s)
                r.frame = 4096
                r.exposure = 0.3
                r.reset = true
                g.sky.stale = true
                g.camPos = p
                g.atmosphere(0)
                var sum = [Float](repeating: 0, count: W * H * 3), k = 0
                let f = w / W
                for i in 0..<(80 + frames * grabs) {
                    autoreleasepool {
                        g.scene.cam.pos = p
                        g.scene.cam.look = p + dir * 40
                        g.scene.cam.fieldOfView = 62
                        g.camPos = p
                        r.render(g.scene, time: time + Float(k) / 60, dt: i < 40 ? 0.4 : 1 / 60, hud: nil, target: tx, wait: true)
                        k += 1
                    }
                    if i >= 80, (i - 79) % frames == 0 {
                        guard !GPU.lost else { GPU.stop("lost reference picture") }
                        var px = Pic(repeating: 0, count: w * h * 4)
                        tx.getBytes(&px, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
                        for y in 0..<H * f {
                            for x in 0..<W * f {
                                let o = (y * w + x) * 4, t = ((y / f) * W + x / f) * 3
                                for c in 0..<3 { sum[t + c] += Float(px[o + c]) }
                            }
                        }
                    }
                }
                let n = Float(grabs * f * f)
                var pic = Pic(repeating: 255, count: W * H * 4)
                for i in 0..<W * H { for c in 0..<3 { pic[i * 4 + c] = UInt8(min(255, sum[i * 3 + c] / n + 0.5)) } }
                return pic
            }
            _ = shoot(W, H, 0.667, 20, 1, ~0, false)
            if env("LOOK") == nil { out.append(("reference", shoot(W * 2, H * 2, 1, 300, 6, ~(1 << 28 | 1 << 11), true))) }
            for w in ways { out.append((w.0, shoot(W, H, 0.667, 60, 4, w.1, false))) }
            for (n, o) in out {
                var o = o
                write(&o, W, H, SelfTest.out + "/t\(vi)_\(n).jpg")
            }
            // no CROP: the four places where they differ most
            var spots = crops
            if crops.isEmpty, out.count > 2 {
                var old = out[out.count - 1].1
                for _ in 0..<4 {
                    let e = gap(out[out.count - 2].1, old, W, H), x0 = min(max(e.x - 40, 0), W - 80), y0 = min(max(e.y - 50, 0), H - 100)
                    log(String(format: "TRUTH view %d: with and without differ most at %d,%d by %.1f", vi, e.x, e.y, e.worst))
                    spots.append([x0, y0, 80, 100])
                    for y in y0..<y0 + 100 {
                        for x in x0..<x0 + 80 { for k in 0..<4 { old[(y * W + x) * 4 + k] = out[out.count - 2].1[(y * W + x) * 4 + k] } }
                    }
                }
            }
            for (ci, c) in spots.enumerated() {
                let m = max(1, 400 / c[2]), cw = c[2] * m, ch = c[3] * m
                var px = Pic(repeating: 255, count: cw * out.count * ch * 4)
                for (j, o) in out.enumerated() {
                    for y in 0..<ch {
                        for x in 0..<cw {
                            let s = ((c[1] + y / m) * W + c[0] + x / m) * 4, d = (y * cw * out.count + j * cw + x) * 4
                            for k in 0..<4 { px[d + k] = o.1[s + k] }
                        }
                    }
                }
                write(&px, cw * out.count, ch, SelfTest.out + "/t\(vi)_crop\(ci).jpg")
                if out[0].0 == "reference" {
                    for o in out.dropFirst() {
                        var d: Float = 0, sg: Float = 0
                        for y in c[1]..<c[1] + c[3] {
                            for x in c[0]..<c[0] + c[2] {
                                let s = (y * W + x) * 4
                                for k in 0..<3 {
                                    let e = Float(o.1[s + k]) - Float(out[0].1[s + k])
                                    d += abs(e)
                                    sg += e
                                }
                            }
                        }
                        let n = Float(c[2] * c[3] * 3)
                        log(
                            String(
                                format: "TRUTH view %d crop %d, %@: %.2f of 255 away from the reference, %+.2f brighter", vi, ci, o.0,
                                d / n, sg / n))
                    }
                }
            }
            if out[0].0 == "reference" {
                for o in out.dropFirst() {
                    let e = gap(out[0].1, o.1, W, H)
                    log(
                        String(
                            format: "TRUTH view %d, %@: mean %.3f, worst block %.1f at %d,%d, %d blocks off by 6", vi, o.0, e.mean, e.worst,
                            e.x, e.y, e.loud))
                }
            }
        }
    }

    /// a car that has stood still for two seconds moves off in a scene that is frozen otherwise: its shadow has to go with it at once, whether resting things are kept in the still shadow maps (part 26) or not
    static func leaving() {
        SelfTest.begin()
        g.missions.lines = []
        SelfTest.noHud = true
        let W = 1392, H = 800, tx = screen(W, H, true)
        g.sky.hour = 14
        g.fixedRain = 0
        let at = V2(-3, 141), eye = V2(-15, 138)
        SelfTest.put(g.walkSpot(eye), 1.5)
        SelfTest.drop(.sport, at)
        SelfTest.sim(1.5)
        var sets: [[Pic]] = []
        let time = g.time
        guard let v = g.player.vehicle else {
            SelfTest.check(false, "LEAVING no car")
            return
        }
        let from = v.node.simdPosition, when = [0, 1, 2, 3, 5, 8, 13, 20, 40, 79], p = v3(eye, 5), aim = from + V3(3, 0, 0)
        log("LEAVING \(v.kind) at \(from)")
        g.scene.cam.pos = p
        g.camPos = p
        shops()
        g.models.settle(g.vehicles, p)
        for (turn, c) in [~0, ~(1 << 26), ~(1 << 26), ~0].enumerated() {
            Renderer.cfg = c
            r.frame = 4096
            r.exposure = 0.3
            r.reset = true
            g.sky.stale = true
            g.camPos = p
            g.atmosphere(0)
            var out: [Pic] = []
            for i in 0..<220 {
                autoreleasepool {
                    let f = i - 140
                    v.node.simdPosition = from + V3(f >= 0 ? Float(f + 1) * 0.1 : 0, 0, 0)
                    g.scene.cam.pos = p
                    g.scene.cam.look = aim
                    g.scene.cam.fieldOfView = 62
                    g.camPos = p
                    r.render(g.scene, time: time, dt: i < 40 ? 0.4 : 1 / 60, hud: nil, target: tx, wait: true)
                    if when.contains(f) {
                        guard !GPU.lost else { GPU.stop("lost leaving picture") }
                        var px = Pic(repeating: 0, count: W * H * 4)
                        tx.getBytes(&px, bytesPerRow: W * 4, from: MTLRegionMake2D(0, 0, W, H), mipmapLevel: 0)
                        out.append(px)
                    }
                }
            }
            if turn > 0 { sets.append(out) }
        }
        for (i, f) in when.enumerated() {
            let o = gap(sets[0][i], sets[1][i], W, H), n = gap(sets[0][i], sets[2][i], W, H)
            log(
                String(
                    format: "LEAVING picture %d of the drive: twice without %.3f, worst %.1f; without and with %.3f, worst %.1f at %d,%d",
                    f, o.mean, o.worst, n.mean, n.worst, n.x, n.y))
            if [0, 5, 40].contains(f) {
                var c = sets[2][i]
                write(&c, W, H, SelfTest.out + "/leave_\(f).jpg")
                crop([sets[0][i], sets[2][i]], W, H, n.x, n.y, SelfTest.out + "/leave_\(f)c.jpg")
            }
        }
        Renderer.cfg = ~0
    }

    /// a film with people, cars and a moving sun: "name,x,z,look x,look z,hour,rain,height,pitch,speed,clock". With SEED two runs are alike. FRAMES, EVERY
    static func film(_ a: String) {
        SelfTest.begin()
        g.missions.lines = []
        SelfTest.noHud = true
        let W = SelfTest.big, H = W * 1604 / 2784, tx = screen(W, H, true), n = env("FRAMES").flatMap { Int($0) } ?? 240,
            every = env("EVERY").flatMap { Int($0) } ?? 24
        for q in a.split(separator: ";") {
            let f = q.split(separator: ",").map(String.init), v = f.dropFirst().map { Float($0) ?? 0 }
            g.sky.hour = v[4]
            g.fixedRain = v[5]
            g.sky.stale = true
            g.dayRate = v.count > 9 ? v[9] / 60 : 1 / 60
            var p = v3(V2(v[0], v[1]), City.ground(V2(v[0], v[1])) + v[6])
            let to = V2(v[2], v[3]), dir = simd_normalize(v3(to, p.y + v[7]) - p), fl = simd_normalize(V3(dir.x, 0, dir.z)),
                sp = v.count > 8 ? v[8] / 60 : 0
            SelfTest.put(g.walkSpot(V2(v[0], v[1])), headingOf(to - V2(v[0], v[1])))
            SelfTest.sim(2)
            r.frame = 4096
            r.exposure = 0.3
            r.reset = true
            for k in 0..<(n + 40) {
                autoreleasepool {
                    g.tick(1 / 60)
                    if k >= 40 { p += fl * sp }
                    g.camPos = p
                    g.scene.cam.pos = p
                    g.scene.cam.look = p + dir * 40
                    g.scene.cam.fieldOfView = 62
                    shops()
                    g.atmosphere(0)
                    r.render(g.scene, time: g.time, dt: k < 16 ? 0.4 : 1 / 60, hud: nil, target: tx, wait: true)
                    if k >= 40 && (k - 40) % every == 0 {
                        var px = Pic(repeating: 0, count: W * H * 4)
                        tx.getBytes(&px, bytesPerRow: W * 4, from: MTLRegionMake2D(0, 0, W, H), mipmapLevel: 0)
                        write(&px, W, H, SelfTest.out + String(format: "/%@_%03d.jpg", f[0], k - 40))
                    }
                }
            }
        }
        g.dayRate = 1 / 60
    }
    /// "x,z,h,look x,look z,look h,px,py,w,h": which triangles of the ground and the houses lie behind a point of a picture
    static func ray(_ a: String) {
        let v = a.split(separator: ",").compactMap { Float($0) }, e = v3(V2(v[0], v[1]), v[2]),
            f = simd_normalize(v3(V2(v[3], v[4]), v[5]) - e), rt = simd_normalize(simd_cross(f, V3(0, 1, 0))), up = simd_cross(rt, f),
            k = tan(Float(62) * .pi / 360)
        let d = simd_normalize(f + rt * ((v[6] / v[8] * 2 - 1) * k * v[8] / v[9]) + up * ((1 - v[7] / v[9] * 2) * k))
        var hits: [(Float, String)] = []
        for (gi, g) in g.city.world.chunks.enumerated() where simd_distance(g.center, e) - g.radius < 200 {
            let vb = g.vb.contents() + g.vo, ib = g.order(0..<g.blend.upperBound)
            func P(_ i: UInt32) -> V3 {
                let q = (vb + Int(i) * 32).assumingMemoryBound(to: Float.self)
                return V3(q[0], q[1], q[2])
            }
            for (n, rg) in [("opaque", g.opaque), ("cut", g.cut), ("extra", g.extra)] {
                for t in stride(from: rg.lowerBound, to: rg.upperBound, by: 3) {
                    let a = P(ib[t]), b = P(ib[t + 1]), c = P(ib[t + 2]), e1 = b - a, e2 = c - a, h = simd_cross(d, e2),
                        det = simd_dot(e1, h)
                    if abs(det) < 1e-9 { continue }
                    let s = e - a, u = simd_dot(s, h) / det, q = simd_cross(s, e1), w = simd_dot(d, q) / det, l = simd_dot(e2, q) / det
                    if u < -0.01 || w < -0.01 || u + w > 1.01 || l < 0.1 { continue }
                    let pv = (vb + Int(ib[t]) * 32).assumingMemoryBound(to: PV.self).pointee
                    hits.append(
                        (
                            l,
                            "\(String(format: "%.3f", l)) m chunk \(gi) \(n) \(t) material \(M(rawValue: Int(pv.aux & 255)).map { "\($0)" } ?? "?") colour \(String(pv.c, radix: 16)) \(det > 0 ? "front" : "back") \(a) \(b) \(c) square \(g.cells.firstIndex { $0.0.contains(t) } ?? -1)"
                        ))
                }
            }
        }
        for h in hits.sorted(by: { $0.0 < $1.0 }).prefix(14) { log(h.1) }
    }
    /// no group of triangles that is left out as looking away may hold one that faces the eye
    static func groups() {
        SelfTest.begin()
        g.models.settle()
        var dice = RNG(5), bad = 0, gone = 0, all = 0
        let list =
            g.city.world.models.flatMap(\.lods) + g.models.bodies.sorted { $0.key < $1.key }.flatMap(\.value.lods)
            + g.models.fours.sorted { $0.key < $1.key }.flatMap(\.value.lods)
        for k in list where !k.groups.isEmpty {
            let v = (k.vb.contents() + k.vo).assumingMemoryBound(to: PV.self), o = k.order(k.opaque)
            func P(_ i: Int) -> V3 {
                let q = v[Int(o[i])]
                return V3(q.px, q.py, q.pz)
            }
            var a0 = 0, g0 = 0, b0 = 0
            for _ in 0..<12 {
                let w = dice.r(0, 6.283), e = k.center + V3(cos(w), dice.r(-0.1, 0.3), sin(w)) * k.radius * dice.r(1, 4)
                for c in k.groups {
                    a0 += c.r.count / 3
                    if c.away(e) {
                        g0 += c.r.count / 3
                        for t in stride(from: c.r.lowerBound, to: c.r.upperBound, by: 3) {
                            let a = P(t), n = simd_cross(P(t + 1) - a, P(t + 2) - a), l = simd_length(n)
                            if l > 1e-9, simd_dot(n / l, e - a) > 1e-4 { b0 += 1 }
                        }
                    }
                }
            }
            log(
                "mesh \(k.gid): \(k.opaque.count / 3) triangles in \(k.groups.count) groups, \(g0 * 100 / max(a0, 1)) % left out as looking away, \(b0) wrongly, covers all: \(k.groups.reduce(0) { $0 + $1.r.count } == k.opaque.count)"
            )
            bad += b0
            gone += g0
            all += a0
        }
        SelfTest.check(all > 0 && bad == 0, "triangle groups face the right way")
        log("groups: \(gone * 100 / max(all, 1)) % left out, \(bad) triangles wrongly")
    }
    /// both brightness meters on the same picture
    static func meters() {
        SelfTest.begin()
        g.missions.lines = []
        SelfTest.noHud = true
        let tx = screen(1280, 800, true)
        r.resize(1280, 800, 0.667)
        for (n, x, z, h, rain) in [
            ("day", Float(-57), Float(128), Float(11), Float(0)), ("low sun", -57, 128, 18.6, 0), ("rainy night", -57, 128, 22.5, 1),
            ("night, shops", -20, 131, 22.5, 0), ("quay", 0, -60, 11, 0), ("under the trees", -40, 131, 14, 0)
        ] {
            g.sky.hour = h
            g.fixedRain = rain
            g.sky.stale = true
            r.reset = true
            SelfTest.put(g.walkSpot(V2(x, z)), 1.4)
            SelfTest.sim(1)
            for f in 0..<40 {
                autoreleasepool {
                    g.tick(1 / 60)
                    g.atmosphere(0)
                    r.render(g.scene, time: g.time, dt: 1 / 60, hud: nil, target: tx, wait: true)
                    _ = f
                }
            }
            let m = r.meters()
            log(String(format: "METER %@: %.9f and %.9f, apart by %.3f%%", n, m.0, m.1, abs(m.1 / m.0 - 1) * 100))
        }
    }
    /// every lamp that lights a point must be in the list of the square that holds the point
    static func lamps() {
        SelfTest.begin()
        g.missions.lines = []
        SelfTest.noHud = true
        let tx = screen(1280, 800, true)
        g.sky.hour = 22.5
        g.fixedRain = 1
        g.sky.stale = true
        r.resize(1280, 800, 0.667)
        for (n, x, z) in [("street", Float(-57), Float(128)), ("shops", -20, 131), ("crossing", 25, 140), ("quay", 0, -60)] {
            SelfTest.put(g.walkSpot(V2(x, z)), 1.4)
            SelfTest.sim(1.5)
            for way in [~0, ~(1 << 5)] {
                Renderer.cfg = way
                var bad = 0, lit = 0, len: Float = 0
                for f in 0..<20 {
                    autoreleasepool {
                        g.tick(1 / 60)
                        g.atmosphere(0)
                        r.render(g.scene, time: g.time, dt: 1 / 60, hud: nil, target: tx, wait: true)
                        let m = r.missing(g.scene, points: 60)
                        bad += m.0
                        lit += m.1
                        len = m.2
                        _ = f
                    }
                }
                SelfTest.check(lit > 0 && bad == 0, "lamp coverage at \(n)")
                log(
                    String(
                        format: "LAMPS %@ %@: %d of %d lit points without their lamp, %.1f lamps in a square", n,
                        way == ~0 ? "by shape" : "by reach", bad, lit, len))
            }
        }
        Renderer.cfg = ~0
    }
    /// changes the sharpness every two seconds while the camera walks: how long the pictures around a change take, and how much they jump
    static func steps() {
        SelfTest.begin()
        g.missions.lines = []
        SelfTest.noHud = true
        let W = 2784, H = 1600, tx = screen(W, H, true), scales = Sharpness.scales, home = Sharpness.home
        for (n, hr) in [("day", Float(11)), ("low", 18.6), ("night", 22.5)] {
            g.sky.hour = hr
            g.fixedRain = hr > 21 ? 1 : 0
            g.sky.stale = true
            r.resize(W, H, scales[home])
            SelfTest.put(g.walkSpot(V2(-57, 128)), 1.4)
            SelfTest.sim(1)
            var p = v3(V2(-57, 128), 1.8), q = home, changed = 0, last = Pic(), usual: [Double] = [], jump: [Double] = []
            let dir = simd_normalize(V3(0.96, 0.03, 0.27))
            r.reset = true
            for f in 0..<760 {
                autoreleasepool {
                    if f >= 160 && (f - 160) % 120 == 0 { q = home + [-1, 0, 1, 0, -home, 0][(f - 160) / 120 % 6] }
                    g.tick(1 / 60)
                    p += dir * 0.023
                    g.camPos = p
                    g.scene.cam.pos = p
                    g.scene.cam.look = p + dir * 40
                    g.scene.cam.fieldOfView = 62
                    shops()
                    g.atmosphere(0)
                    let t0 = CACurrentMediaTime(), was = r.scale
                    r.resize(W, H, scales[q], calm: Renderer.on(4))
                    if r.scale != was { changed = f }
                    let since = f - changed
                    r.render(g.scene, time: g.time, dt: f < 20 ? 0.4 : 1 / 60, hud: nil, target: tx, wait: true)
                    let ms = (CACurrentMediaTime() - t0) * 1000
                    if f > 120 && (since < 12 || since % 10 == 9 || f < 160) {
                        var px = Pic(repeating: 0, count: W * H * 4)
                        tx.getBytes(&px, bytesPerRow: W * 4, from: MTLRegionMake2D(0, 0, W, H), mipmapLevel: 0)
                        let e = last.isEmpty ? Gap() : gap(last, px, W, H)
                        func light(_ p: Pic) -> Double {
                            var s = 0
                            for i in stride(from: 1, to: p.count, by: 404) { s += Int(p[i]) }
                            return Double(s) / Double(p.count / 404)
                        }
                        if since >= 12 || f < 160 {
                            usual.append(ms)
                            if f < 160 { jump.append(e.mean) }
                        } else {
                            log(
                                String(
                                    format:
                                        "%@ to %.3f, picture %2d after: %.1f ms, graphics %.1f ms, away from the picture before %.2f (usual %.2f), brightness %.1f to %.1f",
                                    n, scales[q], since, ms, r.lastMS, e.mean, jump.sorted()[jump.count / 2],
                                    last.isEmpty ? 0 : light(last), light(px))
                                    + String(format: ", usual time %.1f", usual.sorted()[usual.count / 2]))
                            if since < 6 || since == 11 {
                                var c = px
                                write(&c, W, H, SelfTest.out + String(format: "/%@_%d_%02d.jpg", n, (f - 160) / 120, since))
                            }
                        }
                        last = px
                    }
                }
            }
        }
    }
    /// memory while somebody stands on the boulevard and looks round, for so many seconds: "60". Run it with MEM=1. HOUR, RAIN
    static func mem(_ a: String) {
        SelfTest.begin()
        let secs = Double(a) ?? 60,
            d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: 2784, height: 1740, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]
        d.storageMode = .private
        r.resize(2784, 1740, SelfTest.sharp)
        let tx = GPU.need(r.dev.makeTexture(descriptor: d))
        g.sky.hour = env("HOUR").flatMap { Float($0) } ?? 11
        g.fixedRain = env("RAIN").flatMap { Float($0) } ?? 0
        put([-57, 125], 1.4)
        let t0 = CACurrentMediaTime()
        var next = 1.0, worst = 0.0, n = 0, slow = 0
        while CACurrentMediaTime() - t0 < secs {
            let b = CACurrentMediaTime()
            autoreleasepool {
                g.yaw += 0.01
                g.tick(1 / 60)
                r.render(g.scene, time: g.time, dt: 1 / 60, hud: g.hud, target: tx, wait: true)
            }
            let ms = (CACurrentMediaTime() - b) * 1000
            if n > 30 {
                worst = max(worst, ms)
                if ms > 40 { slow += 1 }
            }
            n += 1
            usleep(1000)
            if CACurrentMediaTime() - t0 > next {
                Memory.mem(String(format: "street %.0f s", next))
                next = next < 10 ? next + 9 : (next < 60 ? next + 25 : next + 60)
            }
        }
        Memory.mem("street end")
        log(String(format: "%d pictures, longest %.0f ms, %d over 40 ms", n, worst, slow))
    }
    /// compares two folders of pictures by name
    static func differ(_ a: String, _ b: String) {
        func load(_ p: String) -> (Pic, Int, Int)? {
            guard let s = NSBitmapImageRep(data: (try? Data(contentsOf: URL(fileURLWithPath: p))) ?? Data())?.cgImage else { return nil }
            let w = s.width, h = s.height
            var px = Pic(repeating: 0, count: w * h * 4)
            let c = CGContext(
                data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
            c.draw(s, in: CGRect(x: 0, y: 0, width: w, height: h))
            return (px, w, h)
        }
        var compared = 0
        for n in ((try? FileManager.default.contentsOfDirectory(atPath: a)) ?? []).sorted() where n.hasSuffix(".jpg") && !n.hasPrefix("d_")
        {
            guard let p = load(a + "/" + n), let q = load(b + "/" + n), p.1 == q.1, p.2 == q.2 else {
                SelfTest.check(false, "cannot compare \(n)")
                continue
            }
            compared += 1
            let o = gap(p.0, q.0, p.1, p.2)
            log(String(format: "%@: mean %.3f worst %.1f at %d,%d, blocks off by 6: %d", n, o.mean, o.worst, o.x, o.y, o.loud))
            if o.worst > 6 { crop([p.0, q.0], p.1, p.2, o.x, o.y, SelfTest.out + "/d_" + n) }
        }
        SelfTest.check(compared > 0, "compared \(compared) pictures")
    }
}

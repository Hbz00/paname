import AppKit
import Metal
import simd
import QuartzCore

// The views and rides with which the city was searched for picture faults, so that every finding can be looked at again.
/// A sweep over the whole city. `@file` holds one job a line, see `sweep`.
extension SelfTest {
    struct Shot {
        var px: [UInt8], w: Int, h: Int, b: [Float]
        init(_ t: MTLTexture) {
            w = t.width
            h = t.height
            px = [UInt8](repeating: 0, count: w * h * 4)
            t.getBytes(&px, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
            let W = w, H = h, bw = w / 16, bh = h / 16
            var o = [Float](repeating: 0, count: bw * bh)
            px.withUnsafeBufferPointer { p in
                for y in 0..<H {
                    let by = y / 16
                    if by >= bh { break }
                    var i = y * W * 4
                    for x in 0..<(bw * 16) {
                        let B: Int = Int(p[i]) * 18
                        let G: Int = Int(p[i + 1]) * 183
                        let R: Int = Int(p[i + 2]) * 54
                        let q: Int = by * bw + x / 16
                        o[q] += Float(B + G + R)
                        i += 4
                    }
                }
            }
            for i in o.indices { o[i] /= 255 * 256 }
            b = o
        }
        func write(_ n: String) {
            var p = px
            let c = CGContext(
                data: &p, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
            SelfTest.writeJPEG(c.makeImage()!, 0.9, out + "/" + n + ".jpg")
        }
        /// strongly green, magenta, fully black, fully white points in thousandths; and whole squares of 16 that are dead black
        func odd() -> String {
            var gr = 0, mg = 0, bl = 0, wh = 0, cy = 0
            px.withUnsafeBufferPointer { p in
                var i = 0
                while i < p.count {
                    let B = Int(p[i]), G = Int(p[i + 1]), R = Int(p[i + 2])
                    if G > 90 && G * 10 > 15 * max(R, B) { gr += 1 }
                    if min(R, B) > 90 && min(R, B) * 10 > 16 * G { mg += 1 }
                    if G > 120 && B > 120 && min(G, B) > 2 * R { cy += 1 }
                    if R + G + B < 4 { bl += 1 }
                    if R + G + B > 760 { wh += 1 }
                    i += 4
                }
            }
            let n = w * h
            func k(_ a: Int) -> Int { a * 1000 / n }
            return "green \(k(gr)) magenta \(k(mg)) cyan \(k(cy)) black \(k(bl)) white \(k(wh)) deadsquares \(b.filter { $0 < 0.4 }.count)"
        }
    }
    static func paper() -> MTLTexture {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: r.OW, height: r.OH, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]
        d.storageMode = .shared
        return r.dev.makeTexture(descriptor: d)!
    }
    static func eyeAt(_ p: V2, _ yaw: Float, _ up: Float, _ pitch: Float, _ fov: Float = 62) {
        let e = v3(p, City.ground(p) + up)
        g.scene.cam.pos = e
        g.scene.cam.look = e + v3(headingVec(yaw), pitch) * 10
        g.scene.cam.fieldOfView = fov
        g.camPos = e
        g.yaw = yaw
        g.atmosphere(1 / 60)
    }
    static func still(
        _ n: String, _ p: V2, _ yaw: Float, _ hour: Float, _ rain: Float, _ up: Float = 1.7, _ pitch: Float = 0.02, _ x: MTLTexture,
        long: Bool = false
    ) {
        if abs(g.sky.hour - hour) > 0.2 || g.fixedRain != rain {
            g.sky.hour = hour
            g.fixedRain = rain
            g.sky.stale = true
        }
        g.missions.clean()
        g.missions.cooldown = 9999
        put(p, yaw)
        sim(0.7)
        g.player.fig.node.isHidden = true
        eyeAt(p, yaw, up, pitch)
        g.sky.weather(wet: g.wet, rain: g.rain)
        g.scene.cut = true
        for _ in 0..<12 { autoreleasepool { r.render(g.scene, time: g.time, dt: 0.4, hud: nil, target: x) } }
        for i in 0..<22 { autoreleasepool { r.render(g.scene, time: g.time, dt: 1 / 60, hud: nil, target: x, wait: i == 21) } }
        var lo: [Float] = [], hi: [Float] = [], last: Shot!
        for _ in 0..<6 {
            autoreleasepool { r.render(g.scene, time: g.time, dt: 1 / 60, hud: nil, target: x, wait: true) }
            last = Shot(x)
            if lo.isEmpty {
                lo = last.b
                hi = last.b
            } else {
                for i in lo.indices {
                    lo[i] = min(lo[i], last.b[i])
                    hi[i] = max(hi[i], last.b[i])
                }
            }
        }
        let bw = last.w / 16
        var fl: [(Float, Int)] = []
        for i in lo.indices where hi[i] - lo[i] > 4 { fl.append((hi[i] - lo[i], i)) }
        fl.sort { $0.0 > $1.0 }
        if fl.count > 5 || long {
            let i = fl.first?.1 ?? 0
            var row: [String] = [], a: Shot = last, b: Shot = last
            for _ in 0..<(long ? 40 : 8) {
                autoreleasepool { r.render(g.scene, time: g.time, dt: 1 / 60, hud: nil, target: x, wait: true) }
                let q = Shot(x)
                row.append("\(Int(q.b[i]))")
                if q.b[i] < a.b[i] { a = q }
                if q.b[i] > b.b[i] { b = q }
            }
            a.write(n + "_lo")
            b.write(n + "_hi")
            log("  square at \(i % bw * 16 + 8),\(i / bw * 16 + 8) from picture to picture: " + row.joined(separator: " "))
        }
        last.write(n)
        log(
            String(format: "view %@ at %.1f,%.1f yaw %.2f hour %.1f%@ ", n, p.x, p.y, yaw, hour, g.city.insideBuilding(p) ? " INSIDE" : "")
                + last.odd() + " flicker \(fl.count) "
                + fl.prefix(4).map { String(format: "(%d,%d %.0f)", $0.1 % bw * 16 + 8, $0.1 / bw * 16 + 8, $0.0) }.joined())
    }
    /// moves along a line of points and watches for squares that change at one picture only
    static func ride(_ n: String, _ hour: Float, _ rain: Float, _ speed: Float, _ up: Float, _ side: Float, _ pts: [V2], _ x: MTLTexture) {
        g.sky.hour = hour
        g.fixedRain = rain
        g.sky.stale = true
        g.missions.clean()
        g.missions.cooldown = 9999
        var len: [Float] = [0]
        for i in 1..<pts.count { len.append(len[i - 1] + dist(pts[i - 1], pts[i])) }
        func at(_ s: Float) -> (V2, V2) {
            var i = 1
            while i < pts.count - 1 && len[i] < s { i += 1 }
            let d = norm(pts[i] - pts[i - 1])
            return (pts[i - 1] + d * (s - len[i - 1]) + perp(d) * side, d)
        }
        var (p, d) = at(0)
        put(p, headingOf(d))
        sim(1.2)
        g.player.fig.node.isHidden = true
        var yaw = headingOf(d)
        eyeAt(p, yaw, up, -0.02)
        g.scene.cut = true
        for _ in 0..<12 { autoreleasepool { r.render(g.scene, time: g.time, dt: 0.4, hud: nil, target: x) } }
        var ring: [Shot] = [], s: Float = 0, k = 0, tile = 0, nextTile: Float = 0, events: [(Int, Float, V2, Int, Int, String)] = [],
            saved = 0, lastSave = -99
        let slow = len.last!
        while s < slow {
            s += speed / 60
            (p, d) = at(s)
            yaw += wrapPi(headingOf(d) - yaw) * 0.10
            g.player.pos = p + perp(d) * 7
            g.player.velocity = .zero
            g.player.hp = 100
            g.yaw = yaw
            g.tick(1 / 60)
            g.player.fig.node.isHidden = true
            eyeAt(p, yaw, up, -0.02)
            autoreleasepool { r.render(g.scene, time: g.time, dt: 1 / 60, hud: nil, target: x, wait: true) }
            k += 1
            ring.append(Shot(x))
            if ring.count > 4 { ring.removeFirst() }
            if s >= nextTile {
                tile += 1
                nextTile += slow / 12
                ring.last!.write("\(n)_t\(tile)")
            }
            if ring.count == 4 && k > 20 {
                let a = ring[0].b, b = ring[1].b, c = ring[2].b, e = ring[3].b, bw = ring[0].w / 16
                var pop: [(Float, Int)] = [], flash: [(Float, Int)] = []
                for i in a.indices {
                    let q = abs(c[i] - b[i])
                    if q > 9 && abs(b[i] - a[i]) < q * 0.25 && abs(e[i] - c[i]) < q * 0.25 { pop.append((q, i)) }
                    if q > 9 && abs(e[i] - b[i]) < q * 0.3 && abs(b[i] - a[i]) < q * 0.3 { flash.append((q, i)) }
                }
                for (w, l) in [("pop", pop), ("flash", flash)] where l.count >= 5 {
                    let l = l.sorted { $0.0 > $1.0 }, (_, i) = l[0]
                    events.append((l.count, l[0].0, p, i % bw * 16 + 8, i / bw * 16 + 8, w))
                    if saved < 9 && k - lastSave > 8 {
                        saved += 1
                        lastSave = k
                        ring[1].write("\(n)_e\(saved)a")
                        ring[2].write("\(n)_e\(saved)b")
                        ring[3].write("\(n)_e\(saved)c")
                        log(
                            String(
                                format: "  %@ %@ e%d at %.1f,%.1f yaw %.2f: %d squares, strongest %.0f at pixel %d,%d", n, w, saved, p.x,
                                p.y, yaw, l.count, l[0].0, i % bw * 16 + 8, i / bw * 16 + 8))
                    }
                }
            }
        }
        log(
            "ride \(n): \(k) pictures, \(events.count) sudden changes, the worst: "
                + events.sorted { $0.0 > $1.0 }.prefix(8).map {
                    String(format: "%@ %d sq %.0f at %.0f,%.0f px %d,%d", $0.5, $0.0, $0.1, $0.2.x, $0.2.y, $0.3, $0.4)
                }.joined(separator: "; "))
    }
    /// things that stand where they should not, by calculation, with a picture of the first few of every sort
    static func audit(_ pictures: Int, _ x: MTLTexture) {
        let c: City = g.city, R = c.roads
        var bad: [String: [(V2, Float, String)]] = [:]
        func note(_ k: String, _ p: V2, _ s: Float, _ t: String = "") { bad[k, default: []].append((p, s, t)) }
        let water = R.faces.filter { $0.kind == .water }.map { R.pts($0) }
        func wet(_ p: V2) -> Bool { water.contains { polyContains($0, p) } && !R.onRoad(p) }
        func depth(_ p: V2) -> Float {
            var best: Float = 0
            for i in c.colGrid[City.key(p, City.gs)] ?? [] where c.cols[i].kind == 0 {
                let q = c.polys[c.cols[i].poly]
                if c.polyTop[c.cols[i].poly] > 6 && polyContains(q, p) {
                    var e: Float = 1e9
                    for k in q.indices { e = min(e, dist(p, closestOnSeg(q[k], q[(k + 1) % q.count], p).0)) }
                    best = max(best, e)
                }
            }
            return best
        }
        func lane(_ p: V2) -> Float {
            var best: Float = -1e9
            if let e = R.nearestEdge(p) { best = R.edges[e.0].w * 0.5 - dist(p, e.1) }
            return best
        }
        var nm: [Int: String] = [
            c.mLamp[0]: "lamp", c.mLamp[1]: "biglamp", c.mBench: "bench", c.mMorris: "column", c.mFountain: "fountain", c.mKiosk: "kiosk",
            c.mMetro: "metro", c.mBikes: "bikes", c.mSignal: "signal", c.mBollard: "bollard", c.mCabinet: "cabinet"
        ]
        for t in c.mTree { nm[t] = "tree" }
        var count: [String: Int] = [:]
        for (_, _, l) in c.world.cells {
            for q in l {
                guard let n = nm[q.model] else { continue }
                count[n, default: 0] += 1
                let p = V2(q.p.x, q.p.z)
                let k = depth(p)
                if k > 0.3 { note("\(n) in a building", p, k) }
                let o = lane(p)
                if o > 0.4 && n != "grate" { note("\(n) on the road", p, o) }
                if wet(p) { note("\(n) over water", p, 1) }
                let dy = q.p.y - City.ground(p)
                if dy > 0.35 || dy < -0.2 { note("\(n) off the ground", p, abs(dy), String(format: "%.2f", dy)) }
            }
        }
        for s in c.slots {
            let k = depth(s.p)
            if k > 0 { note("parked car in a building", s.p, k) }
            if wet(s.p) { note("parked car over water", s.p, 1) }
            let f = headingVec(s.h)
            for t in [Float(-2), 0, 2] {
                if let q = c.resolve(s.p + f * t, 0.7) {
                    note("parked car against something", s.p, dist(q.0, s.p + f * t))
                    break
                }
            }
            if lane(s.p) < 0.2 { note("parked car off the road", s.p, -lane(s.p)) }
        }
        for q in c.props {
            let k = depth(q.p)
            if k > 0.3 { note("prop \(q.kind) in a building", q.p, k) }
            if lane(q.p) > 0.3 { note("prop \(q.kind) on the road", q.p, lane(q.p)) }
            if wet(q.p) { note("prop over water", q.p, 1) }
        }
        for q in c.spots {
            let k = depth(q.p)
            if k > 0.3 { note("person's place in a building", q.p, k, q.scene) }
            if lane(q.p) > 0.3 { note("person's place on the road", q.p, lane(q.p), q.scene) }
        }
        for b in c.blocks {
            for i in b.loop.indices {
                let a = b.loop[i], e = b.loop[(i + 1) % b.loop.count], n = max(1, Int(dist(a, e) / 2))
                for k in 0..<n {
                    let p = mix2(a, e, Float(k) / Float(n))
                    let z = depth(p)
                    if z > 0.35 { note("walkers go through a building", p, z) }
                    if lane(p) > 0.8 { note("walkers go along the road", p, lane(p)) }
                    if wet(p) { note("walkers over water", p, 1) }
                }
            }
        }
        for (i, e) in R.edges.enumerated() where !e.dead {
            let a = R.nodes[e.a].p, b = R.nodes[e.b].p, L = dist(a, b), d = norm(b - a)
            for o in Driver.offs(e) {
                for (s0, dd) in e.oneway ? [(a, d)] : [(a, d), (b, -d)] {
                    var t: Float = 3
                    while t < L - 3 {
                        let p = s0 + dd * t + perp(dd) * o
                        if let q = c.resolve(p, 0.95) {
                            let m = dist(q.0, p)
                            if m > 0.12 { note("traffic runs into something", p, m, "\(e.name) \(i)") }
                        }
                        t += 1.5
                    }
                }
            }
        }
        // buildings of different blocks that reach into each other, and buildings on the road
        for (i, b) in c.blocks.enumerated() where b.kind == .block {
            for k in b.facade.indices {
                let a = b.facade[k], e = b.facade[(k + 1) % b.facade.count], n = max(1, Int(dist(a, e) / 3))
                for j in 0..<n {
                    let p = mix2(a, e, Float(j) / Float(n))
                    if lane(p) > 0.3 { note("house on the road", p, lane(p), "block \(i)") }
                    for (o, z) in c.blocks.enumerated() where o != i && z.kind == .block && dist(z.center, b.center) < 260 {
                        if polyContains(z.facade, p) { note("two houses in one place", p, 1, "blocks \(i) \(o)") }
                    }
                }
            }
        }
        log(
            "audit: \(count.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", ")), \(c.slots.count) parking places, \(c.props.count) props, \(c.spots.count) places for people"
        )
        for (k, l) in bad.sorted(by: { $0.key < $1.key }) {
            let l = l.sorted { $0.1 > $1.1 }
            var far: [(V2, Float, String)] = []
            for q in l where !far.contains(where: { dist($0.0, q.0) < 25 }) { far.append(q) }
            log(
                "audit \(k): \(l.count) in \(far.count) places: "
                    + far.prefix(12).map { String(format: "%.1f,%.1f (%.1f%@)", $0.0.x, $0.0.y, $0.1, $0.2.isEmpty ? "" : " " + $0.2) }
                    .joined(separator: " "))
            for (i, q) in far.prefix(pictures).enumerated() {
                var best = q.0 + V2(8, 0), bs: Float = -1
                for a in 0..<16 {
                    let h = Float(a) * .pi / 8
                    for dd in [Float(6), 9] {
                        let e = q.0 + headingVec(h) * dd
                        if c.insideBuilding(e) { continue }
                        let v = c.raycast(e, q.0) * (dd == 9 ? 1.05 : 1) + (R.onRoad(e) ? 0.02 : 0)
                        if v > bs {
                            bs = v
                            best = e
                        }
                    }
                }
                still(
                    "a_" + k.replacingOccurrences(of: " ", with: "_").replacingOccurrences(of: "'", with: "") + "_\(i)", best,
                    headingOf(q.0 - best), 13, 0, 1.9, -0.09, x)
            }
        }
    }
    /// lines: V,name,x,z,compass degrees,hour,rain[,eye height,pitch]   P,name,x,z,hour,rain (nearest pavement, along it both ways)   D,name,hour,rain,speed,eye height,right of the middle,x0,z0,x1,z1…   A,pictures of every sort
    static func sweep(_ a: String) {
        begin()
        g.missions.lines = []
        noHud = true
        g.player.fig.node.isHidden = true
        r.resize(big, big * 5 / 8, sharp)
        let x = paper()
        let text =
            a.hasPrefix("@")
            ? (try? String(contentsOfFile: String(a.dropFirst()), encoding: .utf8)) ?? "" : a.replacingOccurrences(of: ";", with: "\n")
        let t0 = CACurrentMediaTime()
        for q in text.split(separator: "\n") where !q.hasPrefix("#") {
            let f = q.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            func v(_ i: Int, _ d: Float = 0) -> Float { i < f.count ? Float(f[i]) ?? d : d }
            switch f[0] {
            case "V": still(f[1], V2(v(2), v(3)), .pi - v(4) * .pi / 180, v(5), v(6), v(7, 1.7), v(8, 0.02), x)
            case "F": still(f[1], V2(v(2), v(3)), v(4), v(5), v(6), v(7, 1.7), v(8, 0.03), x, long: true)
            case "P":
                let p0 = V2(v(2), v(3))
                var bd: Float = 1e9, b = p0, d = V2(1, 0)
                for k in g.city.blocks {
                    for i in k.loop.indices {
                        let s = k.loop[i], e = k.loop[(i + 1) % k.loop.count], c = closestOnSeg(s, e, p0).0
                        if dist(c, p0) < bd {
                            bd = dist(c, p0)
                            b = c
                            d = norm(e - s)
                        }
                    }
                }
                still(f[1] + "_a", b, headingOf(d), v(4), v(5), 1.7, 0.03, x)
                still(f[1] + "_b", b, headingOf(-d), v(4), v(5), 1.7, 0.03, x)
            case "D":
                guard f.count >= 11 else { stop("a drive needs two places") }
                var pts: [V2] = []
                var i = 7
                while i + 1 < f.count {
                    pts.append(V2(v(i), v(i + 1)))
                    i += 2
                }
                ride(f[1], v(2), v(3), v(4), v(5), v(6), pts, x)
            case "A": audit(Int(v(1)), x)
            case "G": audit2(x)
            case "S": glide(f[1], v(2), v(3), v(4), V2(v(5), v(6)), V2(v(7), v(8)), v(9), x)
            default: stop("unknown sweep row \(q)", unknown: true)
            }
        }
        log(String(format: "sweep took %.1f s", CACurrentMediaTime() - t0))
    }
}

/// Second set of checks, by calculation and by a slow glide with the clock standing still.
extension SelfTest {
    static func audit2(_ x: MTLTexture) {
        let c: City = g.city, R = c.roads
        func look(_ n: String, _ q: V2, _ from: V2, _ d: Float, _ up: Float = 1.7, _ pitch: Float = 0.02, hour: Float = 13) {
            let e = q + norm(from - q) * d
            still(n, e, headingOf(q - e), hour, 0, up, pitch, x)
        }
        // sides of a building line too short for a house: `building` returns without a wall
        var gap: [(V2, Float, V2)] = []
        for b in c.blocks where b.kind == .block {
            for i in b.facade.indices {
                let a = b.facade[i], e = b.facade[(i + 1) % b.facade.count], L = dist(a, e)
                if L < 0.4 && L > 0.04 {
                    let m = (a + e) * 0.5
                    gap.append((m, L, m + norm(m - b.center) * 10))
                }
            }
        }
        gap.sort { $0.1 > $1.1 }
        log(
            "holes between corner houses: \(gap.count): "
                + gap.prefix(40).map { String(format: "%.1f,%.1f (%.2f)", $0.0.x, $0.0.y, $0.1) }.joined(separator: " "))
        for (i, q) in gap.prefix(4).enumerated() { look("g_hole\(i)", q.0, q.2, 7, 1.7, 0.25) }
        // trees that stand inside the steps of a metro entrance, in kiosks, in columns
        var tr: [V2] = [], me: [V2] = []
        for (_, _, l) in c.world.cells {
            for q in l {
                if c.mTree.contains(q.model) { tr.append(V2(q.p.x, q.p.z)) }
                if q.model == c.mMetro { me.append(V2(q.p.x, q.p.z)) }
            }
        }
        var hit: [(V2, Float)] = []
        for m in me { for t in tr where dist(t, m) < 2.4 { hit.append((t, dist(t, m))) } }
        log(
            "metro entrances \(me.count), trees inside them \(hit.count): "
                + hit.prefix(30).map { String(format: "%.1f,%.1f (%.1f)", $0.0.x, $0.0.y, $0.1) }.joined(separator: " "))
        for (i, q) in hit.prefix(2).enumerated() {
            var b = q.0 + V2(5, 0), bs: Float = -1
            for a in 0..<12 {
                let e = q.0 + headingVec(Float(a) * .pi / 6) * 5
                if !c.insideBuilding(e) {
                    var s: Float = 9
                    for k in c.world.cells {
                        for w in k.2 where w.model != c.mGrate {
                            let dd = dist(V2(w.p.x, w.p.z), e)
                            if dd < s { s = dd }
                        }
                    }
                    if s > bs {
                        bs = s
                        b = e
                    }
                }
            }
            look("g_metro\(i)", q.0, b, 5, 1.7, -0.12)
        }
        // streets that are half asphalt, half setts
        var half: [(V2, Float)] = []
        for (i, e) in R.edges.enumerated() where !e.dead && R.facesOfEdge[i].count == 2 {
            let k = R.facesOfEdge[i].map { f -> Bool in c.style(polyCentroid(R.pts(R.faces[f]))) == 2 },
                kinds = R.facesOfEdge[i].map { R.faces[$0].kind }
            if k[0] != k[1] && !kinds.contains(.water) {
                let a = R.nodes[e.a].p, b = R.nodes[e.b].p
                half.append(((a + b) * 0.5, dist(a, b)))
            }
        }
        log(
            "streets half asphalt half setts \(half.count), together \(Int(half.map { $0.1 }.reduce(0, +))) m: "
                + half.prefix(14).map { String(format: "%.0f,%.0f", $0.0.x, $0.0.y) }.joined(separator: " "))
        // kerbs that fold back on themselves at a corner
        var fold: [(V2, Float)] = []
        for o in c.rims {
            let r = City.Rim(o)
            for i in o.indices {
                let j = (i + 1) % o.count, e = o[j] - o[i]
                if len(e) < 0.01 { continue }
                for off in [City.stoneW, City.rampD] {
                    let k = simd_dot(r.at(j, off) - r.at(i, off), norm(e))
                    if k < -0.01 {
                        fold.append((o[i], -k))
                        break
                    }
                }
            }
        }
        var far: [(V2, Float)] = []
        for q in fold.sorted(by: { $0.1 > $1.1 }) where !far.contains(where: { dist($0.0, q.0) < 6 }) { far.append(q) }
        log(
            "kerbs that fold back: \(fold.count) in \(far.count) corners: "
                + far.prefix(60).map { String(format: "%.0f,%.0f (%.2f)", $0.0.x, $0.0.y, $0.1) }.joined(separator: " "))
        // crossings on slopes: how far the flat piece of road under a stripe lies below the stripe
        var hill: [(Crossing, Float)] = []
        for k in c.crossings where c.g(k.p) > 0.5 {
            let s = perp(k.d)
            var w: Float = 0
            for o in stride(from: -k.w * 0.5, through: k.w * 0.5, by: 1) {
                let q = k.p + s * o
                let m = (c.g(q - k.d * 3.5) + c.g(q + k.d * 3.5)) * 0.5
                w = max(w, c.g(q) - m)
            }
            hill.append((k, w))
        }
        hill.sort { $0.1 > $1.1 }
        log(
            "crossings on the hill \(hill.count): "
                + hill.prefix(20).map { String(format: "%.1f,%.1f (%.3f)", $0.0.p.x, $0.0.p.y, $0.1) }.joined(separator: " "))
        for (i, k) in hill.prefix(3).enumerated() { still("g_zebra\(i)", k.0.p + k.0.d * 7, headingOf(-k.0.d), 13, 0, 1.6, -0.12, x) }
    }
    /// glides very slowly with the clock standing still: what jumps here jumps because of its distance, not because it moves. keeps the strongest
    static func glide(_ n: String, _ hour: Float, _ rain: Float, _ step: Float, _ a: V2, _ b: V2, _ side: Float, _ x: MTLTexture) {
        let d = norm(b - a), L = dist(a, b), yaw = headingOf(d)
        g.missions.clean()
        g.missions.cooldown = 9999
        g.sky.hour = hour
        g.fixedRain = rain
        g.sky.stale = true
        put(a, yaw)
        sim(1)
        g.player.fig.node.isHidden = true
        eyeAt(a + perp(d) * side, yaw, 1.7, 0.04)
        g.scene.cut = true
        for _ in 0..<30 { autoreleasepool { r.render(g.scene, time: g.time, dt: 1 / 60, hud: nil, target: x) } }
        var ring: [Shot] = [], s: Float = 0, k = 0, times: [Int: Int] = [:], best: [(Float, Int, V2, Int, Shot, Shot)] = [], all = 0
        while s < L {
            s += step
            let p = a + d * s + perp(d) * side
            eyeAt(p, yaw, 1.7, 0.04)
            autoreleasepool { r.render(g.scene, time: g.time, dt: 1 / 60, hud: nil, target: x, wait: true) }
            k += 1
            ring.append(Shot(x))
            if ring.count > 6 { ring.removeFirst() }
            if ring.count < 6 || k < 20 { continue }
            let q0 = ring[0].b, q1 = ring[1].b, q4 = ring[4].b, q5 = ring[5].b
            var hit: [(Float, Int)] = []
            for i in q0.indices {
                let j = abs(q4[i] - q1[i])
                if j > 6 && abs(q1[i] - q0[i]) < j * 0.2 && abs(q5[i] - q4[i]) < j * 0.25 {
                    times[i, default: 0] += 1
                    if times[i]! < 12 { hit.append((j, i)) }
                }
            }
            if hit.count >= 3 {
                all += 1
                let w = hit.map { $0.0 }.reduce(0, +), m = hit.max { $0.0 < $1.0 }!
                if let o = best.firstIndex(where: { dist($0.2, p) < 0.4 }) {
                    if best[o].0 < w { best[o] = (w, hit.count, p, m.1, ring[1], ring[4]) }
                } else {
                    best.append((w, hit.count, p, m.1, ring[1], ring[4]))
                }
                best.sort { $0.0 > $1.0 }
                if best.count > 6 { best.removeLast() }
            }
        }
        let bw = (ring.last?.w ?? 1280) / 16
        for (i, e) in best.enumerated() {
            e.4.write("\(n)_j\(i)a")
            e.5.write("\(n)_j\(i)b")
            log(
                String(
                    format: "  %@ jump %d at %.1f,%.1f yaw %.2f: %d squares, strongest at pixel %d,%d", n, i, e.2.x, e.2.y, yaw, e.1,
                    e.3 % bw * 16 + 8, e.3 / bw * 16 + 8))
        }
        log("glide \(n): \(k) pictures, \(all) with a jump")
    }
}

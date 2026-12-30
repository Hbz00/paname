import Foundation
import Metal
import AppKit
import simd

/// Pictures of the bike at speed, measured.
extension SelfTest.Shot {
    func lum(_ i: Int) -> Float { Float(px[i * 4]) * 0.07 + Float(px[i * 4 + 1]) * 0.72 + Float(px[i * 4 + 2]) * 0.21 }
}
extension SelfTest {
    static func frame(_ x: MTLTexture, _ dt: Float = 1 / 60, wait: Bool = false) {
        autoreleasepool { r.render(g.scene, time: g.time, dt: dt, hud: nil, target: x, wait: wait) }
    }
    static func write(_ s: Shot, _ x0: Int, _ y0: Int, _ w: Int, _ h: Int, _ name: String) {
        var q = [UInt8](repeating: 0, count: w * h * 4)
        for y in 0..<h { for x in 0..<(w * 4) { q[y * w * 4 + x] = s.px[(y + y0) * s.w * 4 + x0 * 4 + x] } }
        let c = CGContext(
            data: &q, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
        SelfTest.writeJPEG(c.makeImage()!, 0.93, out + "/" + name + ".jpg")
    }
    /// `bike [list]`: is the bike with its rider as sharp while the street rushes by as when it stands? `list`: speed in km/h, turn (0 straight, -1...1), how far round the bike the camera stands in degrees (0 behind, 90 beside it), for how many seconds it has been turning (0.65: just gone over; 1.8: steady in the bend) ; ... The moving picture is compared with the same one after 34 pictures standing still
    static func bikeBlur(_ a: String) {
        if a == "film" || a.hasPrefix("film:") { return bikeFilm(String(a.dropFirst(5))) }
        let list =
            a.isEmpty
            ? "20,0;50,0;90,0;20,0.5,0,1.8;50,0.5,0,1.8;90,0.5,0,1.8;50,1,0,1.8;50,1,0,0.25;50,1,0,0.35;50,1,0,0.45;50,1;80,1,0,0.25;80,1,0,0.4;80,1;50,0.5;90,0.5;50,0,40;90,0,40;50,0,85;90,0,85;50,0.5,85,1.8"
            : a
        let env = ProcessInfo.processInfo.environment
        begin()
        g.missions.lines = []
        noHud = true
        g.fixedRain = env["RAIN"] != nil ? 1 : 0
        g.sky.hour = env["HOUR"].flatMap { Float($0) } ?? 11
        g.sky.stale = true
        put(g.walkSpot(Street.at(60, 11)), 0)
        drop(.scooter, Street.at(60, 2))
        guard let v = g.player.vehicle else {
            check(false, "on the bike")
            return
        }
        func clear() {
            g.popT = 1e6
            g.vehicles.removeAll { o in
                if o !== v {
                    o.node.removeFromParentNode()
                    return true
                }
                return false
            }
            for q in g.peds { g.removePed(q) }
            g.peds.removeAll()
        }
        clear()
        g.models.settle([v], v.node.simdPosition)
        let W = big, H = big * 5 / 8,
            d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: W, height: H, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]
        d.storageMode = .shared
        let x = GPU.need(r.dev.makeTexture(descriptor: d)), x2 = GPU.need(r.dev.makeTexture(descriptor: d))
        r.resize(W, H, sharp)
        let dt: Float = 1 / (env["HZ"].flatMap { Float($0) } ?? 60)
        for item in list.split(separator: ";") {
            let q = item.components(separatedBy: ",")
            guard (2...4).contains(q.count), q.allSatisfy({ Float($0)?.isFinite == true }) else {
                stop("invalid bike run \(item)", unknown: true)
            }
            let kmh = Float(q[0])!, turn = Float(q[1])!, sp = kmh / 3.6,
                side = q.count > 2 ? Float(q[2])! : 0,
                tag = "\(q[0])_\(turn == 0 ? "straight" : "corner")" + (side == 0 ? "" : "_\(q[2])") + (q.count > 3 ? "_\(q[3])s" : "")
            let held = q.count > 3 ? Float(q[3])! : 0.65, n = 27 + Int((held / dt).rounded()), fixes = GPU.fixes
            g.scene.parts = []
            v.pos = Street.at(74 - sp * Float(n) * dt, turn == 0 ? 2 : -4)
            v.heading = headingOf(Street.d)
            v.vel = v.fwd * sp
            v.yaw = 0
            v.steer = 0
            v.c.lean = 0
            v.c.settle { g.city.under($0, 0) }
            v.old = v.c
            v.hands = Hands()
            g.stepLeft = 0
            v.health = 100
            g.player.hp = 100
            g.yaw = v.heading
            g.pitch = 0.13
            g.cam = Chase(yaw: v.heading, y: v.y)
            g.sinceMouse = 9
            g.camDist = 4.6 + sp * 0.045
            g.fov = 60 + clampf(sp * 0.52, 0, 22)
            g.scene.cut = true
            g.shake = 0
            clear()
            g.rng = RNG(7)
            for k in 0..<n {
                g.input.rt = sp == 0 ? 0 : clampf(0.5 * (sp - v.speed) + 0.12, 0, 1)
                g.input.lx = k > 26 ? turn : 0
                if side != 0 {
                    g.yaw = v.heading - side / 57.2958
                    g.sinceMouse = 0
                }
                g.tick(dt)
                if k == n - 1 { r.bare = x2 }
                frame(x, dt, wait: k >= n - 3)
            }
            g.input.rt = 0
            g.input.lx = 0
            g.input.rt = 0
            g.input.lx = 0
            r.bare = nil
            guard !GPU.lost && GPU.fixes == fixes else {
                check(false, "lost moving bike picture")
                return
            }
            let mov = Shot(x), bare = Shot(x2), mot = r.grab("mot", 2), parts = g.scene.parts.count
            g.scene.parts = []
            for k in 0..<34 { frame(x, k < 10 ? 0.4 : dt, wait: k == 33) }
            guard !GPU.lost && GPU.fixes == fixes else {
                check(false, "lost still bike picture")
                return
            }
            let sti = Shot(x), d1 = r.grab("depC", 1)
            v.node.isHidden = true
            for k in 0..<32 { frame(x, dt, wait: k == 31) }
            v.node.isHidden = false
            guard !GPU.lost && GPU.fixes == fixes else {
                check(false, "lost background picture")
                return
            }
            let d0 = r.grab("depC", 1)
            frame(x, dt)
            // feet and wheels are looked at on their own: fork, springs and stands are thin, and the street rushes past right behind them
            let eye = g.scene.cam.pos, cf = simd_normalize(g.scene.cam.look - eye), cr = simd_normalize(simd_cross(cf, V3(0, 1, 0))),
                cu = simd_cross(cr, cf), zoom = Float(H) / 2 / tan(g.scene.cam.fieldOfView * .pi / 360)
            func spot(_ p: V3, _ R: Float) -> V3 {
                let d = p - eye, z = max(simd_dot(d, cf), 0.1)
                return V3(Float(W) / 2 + simd_dot(d, cr) / z * zoom, Float(H) / 2 - simd_dot(d, cu) / z * zoom, R / z * zoom)
            }
            func home(_ n: Node, _ p: V4) -> V3 {
                var m = p, q: Node? = n
                while let k = q {
                    m = k.local * m
                    q = k.parent
                }
                return V3(m.x, m.y, m.z)
            }
            var round: [(V3, Int)] = v.wheels.map { (spot(home($0, V4(0, 0, 0, 1)), v.spec.wheelR + 0.05), 1) }
            if let b = g.player.fig.scan {
                for f in ["L", "R"] {
                    if let i = b.rig.index("Bip01 \(f) Foot"), let t = b.rig.index("Bip01 \(f) Toe0") {
                        round.append((spot(home(b.node, (b.rig.globals[i].columns.3 + b.rig.globals[t].columns.3) / 2), 0.13), 0))
                    }
                }
            }
            // detail in motion, detail standing, difference, points; what the blur changes on whatever stands still in the picture: points, all points
            var part = [V4](repeating: V4(0, 0, 0, 0), count: 2), eaten = [V2](repeating: V2(0, 0), count: 3)
            // the bike and its rider: where the picture without them is further away
            let w = r.W, h = r.H
            var small = [Bool](repeating: false, count: w * h)
            for i in small.indices { small[i] = d1[i] > d0[i] * 1.004 + 1e-9 && i % w > w / 4 && i % w < w * 3 / 4 }
            do {
                var lab = [Int32](repeating: 0, count: w * h), best = 0, bl: Int32 = 0, nl: Int32 = 0
                for i in small.indices where small[i] && lab[i] == 0 {
                    nl += 1
                    var st = [i], n = 0
                    lab[i] = nl
                    while let k = st.popLast() {
                        n += 1
                        let a = k % w, b = k / w
                        for dy in -1...1 {
                            for dx in -1...1 {
                                let u = a + dx, o = b + dy
                                if u < 0 || o < 0 || u >= w || o >= h { continue }
                                let q = o * w + u
                                if small[q] && lab[q] == 0 {
                                    lab[q] = nl
                                    st.append(q)
                                }
                            }
                        }
                    }
                    if n > best {
                        best = n
                        bl = nl
                    }
                }
                for i in small.indices { small[i] = lab[i] == bl && bl > 0 }
            }
            var D = [Int32](repeating: 0, count: W * H), x0 = W, x1 = 0, y0 = H, y1 = 0
            for y in 0..<H {
                for z in 0..<W where small[y * h / H * w + z * w / W] {
                    D[y * W + z] = 9999
                    x0 = min(x0, z)
                    x1 = max(x1, z)
                    y0 = min(y0, y)
                    y1 = max(y1, y)
                }
            }
            if x1 <= x0 + 8 {
                check(false, "\(tag): no bike in the picture")
                continue
            }
            x0 = max(2, x0)
            y0 = max(2, y0)
            x1 = min(W - 3, x1)
            y1 = min(H - 3, y1)
            for y in y0...y1 {
                for z in x0...x1 {
                    let i = y * W + z
                    if D[i] > 0 { D[i] = min(D[i], D[i - 1] + 3, D[i - W] + 3, D[i - W - 1] + 4, D[i - W + 1] + 4) }
                }
            }
            for y in stride(from: y1, through: y0, by: -1) {
                for z in stride(from: x1, through: x0, by: -1) {
                    let i = y * W + z
                    if D[i] > 0 { D[i] = min(D[i], D[i + 1] + 3, D[i + W] + 3, D[i + W + 1] + 4, D[i + W - 1] + 4) }
                }
            }
            let edge: [Int32] = [1, 13, 25, 43, 73, 20000]
            var lm = [Float](repeating: 0, count: 5), ls = lm, df = lm, cn = lm, sm = lm, ss = lm, near = lm, own: [Float] = [],
                every = V2(0, 0), still = [Bool](repeating: false, count: W * H)
            let K: Float = min(0.6, 0.0075 / dt)
            for y in y0...y1 {
                for z in x0...x1 {
                    let i = y * W + z
                    if D[i] < 1 { continue }
                    let b = edge.lastIndex { $0 <= D[i] }!
                    cn[b] += 1
                    sm[b] += mov.lum(i)
                    ss[b] += sti.lum(i)
                    func e(_ s: Shot) -> Float { abs(4 * s.lum(i) - s.lum(i - 1) - s.lum(i + 1) - s.lum(i - W) - s.lum(i + W)) }
                    // the turning tyre is meant to be soft: it counts only in the second number
                    func mv(_ a: Int, _ c: Int) -> Float {
                        let k = (min(max(c, 0), H - 1) * h / H * w + min(max(a, 0), W - 1) * w / W) * 2
                        if abs(mot[k]) >= 1.5 || abs(mot[k + 1]) >= 1.5 { return -1 }
                        return simd_length(V2(mot[k] * Float(W), mot[k + 1] * Float(H)))
                    }
                    let o = mv(z, y)
                    if o < 0 { continue }
                    if (z + y) % 5 == 0 { own.append(o) }
                    if D[i] >= 6 {
                        let a = e(mov), c = e(sti)
                        if o * K < 1.2 {
                            lm[b] += a
                            ls[b] += c
                            still[i] = true
                        }
                        every += V2(a, c)
                    }
                    if o * K < 1.2, max(mv(z - 10, y - 10), mv(z + 10, y - 10), mv(z - 10, y + 10), mv(z + 10, y + 10)) * K > 1.2 {
                        near[b] += 1
                    }
                }
            }
            if own.isEmpty {
                check(false, "\(tag): no valid movement on the bike")
                continue
            }
            let gain = ss.reduce(0, +) / max(1, sm.reduce(0, +))
            for y in y0...y1 {
                for z in x0...x1 {
                    let i = y * W + z
                    if D[i] < 1 { continue }
                    let b = edge.lastIndex { $0 <= D[i] }!, e = abs(mov.lum(i) * gain - sti.lum(i))
                    df[b] += e
                    let eat = V2(abs(mov.lum(i) - bare.lum(i)) > 8 ? 1 : 0, 1)
                    if still[i] { eaten[2] += eat }
                    for (c, k) in round where simd_length_squared(V2(Float(z) - c.x, Float(y) - c.y)) < c.z * c.z && still[i] {
                        part[k] += V4(
                            abs(4 * mov.lum(i) - mov.lum(i - 1) - mov.lum(i + 1) - mov.lum(i - W) - mov.lum(i + W)),
                            abs(4 * sti.lum(i) - sti.lum(i - 1) - sti.lum(i + 1) - sti.lum(i - W) - sti.lum(i + W)), e, 1)
                        eaten[k] += eat
                        break
                    }
                }
            }
            own.sort()
            func row(_ f: (Int) -> String) -> String { (0..<5).map(f).joined(separator: " ") }
            let area: Float = max(1, cn.reduce(0, +)), med: Float = own[own.count / 2], hi: Float = own[own.count * 95 / 100]
            var t: String =
                "\(tag) at \(Int(v.speed * 3.6)) km/h, lean \(Int(v.lean * 57.3)), smoke \(parts), size \(x1 - x0) x \(y1 - y0) px"
            t += String(
                format:
                    ", skid %.1f, own movement median %.1f 95%% %.1f px | bands from the edge 0-4, 4-8, 8-14, 14-24, 24+ px | detail left ",
                v.skid, med, hi)
            t += row { b in
                let k: Float = lm[b] / max(1, ls[b]) * 100
                return String(format: "%.0f%%", k)
            }
            t += " | difference "
            t += row { b in
                let k: Float = df[b] / max(1, cn[b])
                return String(format: "%.1f", k)
            }
            t += " | still parts smeared "
            t += row { b in
                let k: Float = near[b] / max(1, cn[b]) * 100
                return String(format: "%.0f%%", k)
            }
            t += " | area "
            t += row { b in
                let k: Float = cn[b] / area * 100
                return String(format: "%.0f%%", k)
            }
            // the hub of a turning wheel counts among what stands still, and may be soft
            let al: Float = lm.reduce(0, +) / max(1, ls.reduce(0, +)) * 100, ad: Float = df.reduce(0, +) / area
            t += String(
                format: " | all detail %.0f%%, with the turning wheels %.0f%%, difference %.2f", al, every.x / max(1, every.y) * 100, ad)
            let low = part.map { $0.x / max(1, $0.y) * 100 }
            t += String(
                format: " | feet %.0f%% difference %.1f, forks springs stands %.0f%% difference %.1f", low[0],
                part[0].z / max(1, part[0].w), low[1], part[1].z / max(1, part[1].w))
            log(t)
            let ate = eaten.map { $0.x / max(1, $0.y) * 100 }
            check(
                ate[2] < 2 && ate[0] < 2 && ate[1] < 10,
                String(
                    format:
                        "\(tag): the blur of the street changes %.1f %% of bike and rider, %.1f %% of the shoes, %.1f %% of fork, springs and stands",
                    ate[2], ate[0], ate[1]))
            /* while the bike is just going over every point of it moves on a circle, and the picture is put together from pictures in which it stood at other angles: a little softer for that half second */
            if dt < 0.02 && g.sky.night < 0.5 && g.wet == 0 {
                check(
                    al >= (turn != 0 && held < 1 ? (abs(turn) > 0.9 ? 57 : 62) : 70),
                    String(format: "and they keep %.0f %% of the detail of a standing picture", al))
            }
            let cx = (x0 + x1) / 2, cy = (y0 + y1) / 2, s = min(H, max(y1 - y0, x1 - x0) * 5 / 4)
            let ox = min(max(cx - s / 2, 0), W - s), oy = min(max(cy - s / 2, 0), H - s)
            write(mov, ox, oy, s, s, tag + "_crop")
            write(bare, ox, oy, s, s, tag + "_bare")
            write(sti, ox, oy, s, s, tag + "_still")
        }
    }

    // MARK: film
    /// One stretch on the bike as the player drives it. `view`: where the second camera stands, degrees round the bike (0 behind, 90 on its right, 180 ahead); `at`: moments that are kept, seconds after the warm-up; `warm`: pictures before that; a second camera closer than 2 m looks at the shoulders
    struct Ridden {
        var name: String, p: V2, h: Float, v0: Float, view: Float, far: Float = 4.6, high: Float? = nil, warm = 54, at: [Float],
            only: String? = nil, drive: (Float, Vehicle) -> (Float, Float)
    }
    /// a crossing where one street leaves the other at a right angle: node, direction in, direction out, half a street's width
    static func crossing(_ left: Bool) -> (V2, V2, V2, Float)? {
        let R = g.city.roads
        var best: (V2, V2, V2, Float)? = nil, most: Float = 0
        for n in R.nodes.indices {
            let E = R.edges.filter { $0.a == n || $0.b == n }
            for e in E {
                for f in E {
                    let p = R.nodes[n].p, a = R.nodes[e.a == n ? e.b : e.a].p, b = R.nodes[f.a == n ? f.b : f.a].p, u = norm(p - a),
                        v = norm(b - p)
                    if dist(a, p) < 62 || dist(b, p) < 45 || abs(simd_dot(u, v)) > 0.12 || (cross2(u, v) < 0) != left || City.ground(p) != 0
                        || City.ground(a) != 0
                    {
                        continue
                    }
                    let w = min(e.w, f.w), s = min(w, 17) - dist(p, Street.b) * 0.004
                    if s > most {
                        most = s
                        best = (p, u, v, w / 2)
                    }
                }
            }
        }
        return best
    }
    /// a flat house front with nothing standing in the way: a point in front of its wall, the direction out of it
    static func facade() -> (V2, V2)? {
        for x in stride(from: Float(20), to: 260, by: 0.5) {
            for s in [Float(1), -1] {
                let n = norm(Street.at(x, 0) - Street.at(x, s))
                func free(_ d: Float, _ w: Float) -> Bool {
                    [Float(-w), 0, w].allSatisfy { g.city.resolve(Street.at(x + $0, s * d), 0.5) == nil }
                }
                guard let far = stride(from: Float(9), to: 24, by: 0.1).first(where: { !free($0, 0) }), far > 11.5,
                    !g.city.spots.contains(where: { dist($0.p, Street.at(x, s * far)) < 3.5 }),
                    stride(from: far - 7.5, to: far - 0.6, by: 0.25).allSatisfy({ free($0, 1.2) }),
                    stride(from: Float(-0.45), through: 0.45, by: 0.15).allSatisfy({ d in
                        g.city.resolve(Street.at(x + d, s * (far - 0.08)), 0.5) == nil
                            && g.city.resolve(Street.at(x + d, s * (far + 0.08)), 0.5) != nil
                    })
                else { continue }
                return (Street.at(x, s * (far + 0.5)), n)
            }
        }
        return nil
    }
    /// a stretch of kerb with nothing behind it that one could run into: along the street, which side, how far from the middle
    static func stone(clear: Bool = false) -> (Float, Float, Float)? {
        for i in 30..<(clear ? 260 : 90) {
            for s in [Float(1), -1] {
                let x = Float(i)
                if g.city.under(Street.at(x, s * 9), 0).kerb >= 0 { continue }
                var free = true
                for k in 0..<28 {
                    let d = Float(k) * 0.5
                    if g.city.resolve(Street.at(x + d, s * min(d, 10.5)), 0.7) != nil {
                        free = false
                        break
                    }
                }
                if clear {
                    for k in 0..<23 {
                        let d = Float(k) * 0.5
                        if g.city.resolve(Street.at(x, s * d), 0.8) != nil || g.city.resolve(Street.at(x + d * 0.24, s * d), 0.8) != nil {
                            free = false
                        }
                    }
                }
                if !free { continue }
                var e: Float = 3
                while e < 12 && g.city.under(Street.at(x, s * e), 0).kerb >= 0 { e += 0.05 }
                return (x, s, e)
            }
        }
        return nil
    }
    /// `bike film[:name,name...]`: strips of pictures of the ride, from the player's camera and from beside it or ahead of it, and everything that moves as a table. SHOT=960 for the width of a picture, TAG for the names
    static func bikeFilm(_ a: String) {
        let env = ProcessInfo.processInfo.environment, tag = env["TAG"].map { $0 + "_" } ?? "",
            want = a.split(separator: ",").map(String.init)
        begin()
        GameRig.ground(g)
        g.missions.lines = []
        noHud = true
        g.fixedRain = env["RAIN"] != nil ? 1 : 0
        g.sky.hour = env["HOUR"].flatMap { Float($0) } ?? 11
        g.sky.stale = true
        put(g.walkSpot(Street.at(60, 11)), 0)
        drop(.scooter, Street.at(60, 2))
        guard let v = g.player.vehicle else {
            check(false, "on the bike")
            return
        }
        func clear() {
            g.popT = 1e6
            g.vehicles.removeAll { o in
                if o !== v {
                    o.node.removeFromParentNode()
                    return true
                }
                return false
            }
            for q in g.peds { g.removePed(q) }
            g.peds.removeAll()
        }
        clear()
        g.models.settle([v], v.node.simdPosition)
        let W = big, H = big * 5 / 8,
            d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: W, height: H, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]
        d.storageMode = .shared
        let x = GPU.need(r.dev.makeTexture(descriptor: d))
        r.resize(W, H, sharp)
        let dt: Float = 1 / 60, H0 = headingOf(Street.d)
        func hold(_ k: Float) -> (Vehicle) -> Float { { v in clampf((k / 3.6 - v.speed) * 0.6 + 0.08, -0.3, 1) } }
        let lane: Float = 3
        var takes: [Ridden] = []
        takes.append(
            Ridden(name: "away", p: Street.at(22, lane), h: H0, v0: 0, view: 90, at: [0, 0.1, 0.25, 0.45, 0.7, 1.1, 1.8, 2.8]) { _, _ in
                (1, 0)
            })
        takes.append(
            Ridden(name: "slalom", p: Street.at(40, 0), h: H0, v0: 45, view: 172, at: [0, 0.1, 0.2, 0.35, 0.7, 0.9, 1.0, 1.1, 1.25, 1.6]) {
                t, v in (hold(45)(v), t < 0.8 ? 1 : t < 1.7 ? -1 : t < 2.6 ? 1 : 0)
            })
        takes.append(
            Ridden(name: "brake", p: Street.at(50, lane), h: H0, v0: 60, view: 90, at: [0, 0.1, 0.25, 0.5, 0.9, 1.4, 1.9, 2.3]) { t, v in
                (v.speed > 0.35 ? -1 : 0, 0)
            })
        takes.append(
            Ridden(name: "stop", p: Street.at(50, lane), h: H0, v0: 22, view: 200, far: 4.2, at: [0, 0.8, 1.3, 1.7, 2.1, 3.0, 3.6, 4.2]) {
                t, v in t < 3.1 ? (v.speed > 0.3 ? -0.45 : 0, 0) : (0.7, 0)
            })
        if let (n, u, w, half) = crossing(true) {
            // keeps to the right of both streets
            let R: Float = min(half * 1.25, 11), q = half * 0.42, s0 = n + perp(u) * q - u * 30, inn = n + perp(u) * q + perp(w) * q
            let c = inn - u * R + w * R
            log("corner at \(n), radius \(R)")
            func path(_ p: V2, _ ahead: Float) -> V2 {
                let s = simd_dot(p - inn, u)
                var l = s < -R ? s + R : 0
                if s >= -R {
                    let r = p - c, a = atan2(simd_dot(r, u), -simd_dot(r, w))
                    l = a < .pi / 2 ? max(a, 0) * R : .pi / 2 * R + simd_dot(p - inn, w) - R
                }
                l += ahead
                if l < 0 { return inn - u * (R - l) }
                if l < .pi / 2 * R {
                    let a = l / R
                    return c + u * (sin(a) * R) - w * (cos(a) * R)
                }
                return inn + w * (R + l - .pi / 2 * R)
            }
            takes.append(
                Ridden(name: "corner", p: s0, h: headingOf(u), v0: 40, view: 160, at: [0, 1.6, 2.6, 3.0, 3.4, 3.8, 4.3, 4.8, 5.5]) { t, v in
                    let to = path(v.pos, max(3.6, v.speed * 0.72)) - v.pos, e = wrapPi(v.heading - headingOf(to)),
                        delta = atan(2 * v.spec.base * sin(clampf(e, -1.5, 1.5)) / max(len(to), 2)), far = dist(v.pos, inn),
                        out = simd_dot(v.pos - inn, w) > R * 0.6
                    return (
                        clampf(((out ? 45 : 27) / 3.6 - v.speed) * (out ? 0.8 : far > R + 9 ? 0.05 : 0.5), -0.8, 1),
                        Hands.thumb(clampf(delta / v.lock, -1, 1))
                    )
                })
        }
        takes.append(
            Ridden(
                name: "sweep", p: GameRig.site + V2(-60, 0), h: 0, v0: 80, view: 165, far: 5.2,
                at: [0, 0.1, 0.25, 0.5, 0.9, 1.6, 2.4, 2.6, 2.9, 3.4]
            ) { t, v in (hold(80)(v), t < 2.4 ? 1 : 0) })
        // gas -2 is the hand brake: a slide held for a second and caught, and one held far too long
        takes.append(
            Ridden(name: "slide", p: Street.at(50, 0), h: H0, v0: 55, view: 165, far: 5.2, at: [0, 0.2, 0.45, 0.7, 1.0, 1.2, 1.4, 1.8]) {
                t, v in t < 1 ? (-2, 1) : (0.3, 0)
            })
        takes.append(
            Ridden(
                name: "fall", p: Street.at(40, 0), h: H0, v0: 75, view: 150, far: 6, at: [0.6, 1.2, 1.6, 1.9, 2.1, 2.3, 2.6, 3.2],
                only: "chase"
            ) { t, v in (-2, 1) })
        // falls: fast against a front, fast up a kerb, and tipped over in a slow bend
        let falling: [Float] = [0.25, 0.32, 0.38, 0.45, 0.52, 0.60, 0.70, 0.82, 0.96, 1.15, 1.4, 1.8, 2.4, 3.0, 3.5, 4.0]
        if let (q, n) = facade() {
            for v0 in [Float(40), 60] {
                takes.append(
                    Ridden(
                        name: "front\(Int(v0))", p: q + n * (1.2 + v0 / 3.6 * 0.3), h: headingOf(V2(0, 0) - n), v0: v0, view: -90, far: 5.6,
                        warm: 8, at: falling
                    ) { t, v in (t < 0.25 ? hold(v0)(v) : 0, 0) })
            }
        }
        if let (x, s, edge) = stone(clear: true) {
            let across: V2 = norm(Street.at(x, s) - Street.at(x, 0)), f = norm(across * 0.97 + Street.d * 0.24)
            takes.append(
                Ridden(
                    name: "kerb80", p: Street.at(x, s * edge) - f * (80 / 3.6 * 0.3), h: headingOf(f), v0: 80, view: s > 0 ? -60 : 60,
                    far: 6, warm: 8, at: falling
                ) { t, v in (t < 0.25 ? hold(80)(v) : 0, 0) })
        }
        for (n, s) in [("tip20", Float(1)), ("tip20l", -1)] {
            takes.append(
                Ridden(name: n, p: Street.at(50, 0), h: H0, v0: 20, view: 180 - 35 * s, far: 5, at: falling.map { $0 + 0.2 }) { t, v in
                    if t > 0.4 && v.manned && !v.fallen { v.c.flung = 1 }
                    return (hold(20)(v), s * 0.6)
                })
        }
        // full lean from close by and ahead, to both sides: the outer shoulder, where a jacket tears first
        for (n, s) in [("shoulderR", Float(1)), ("shoulderL", -1)] {
            takes.append(
                Ridden(name: n, p: Street.at(30, -4 * s), h: H0, v0: 50, view: 180 + s * 18, far: 1.75, at: [0.3, 0.7, 1.1]) { t, v in
                    (hold(50)(v), t < 1.2 ? s : 0)
                })
        }
        // full lean from behind and above: the back of the far shoulder, where the sleeve is set in, and the collar under the scarf
        for (n, s) in [("backR", Float(1)), ("backL", -1)] {
            for (m, turn) in [("", Float(0)), ("side", s * 40)] {
                takes.append(
                    Ridden(
                        name: n + m, p: Street.at(30, -4 * s), h: H0, v0: 50, view: turn == 0 ? 0.5 : turn, far: 1.35, high: 1.05,
                        at: [0.35, 0.8, 1.15], only: "side"
                    ) { t, v in (hold(50)(v), t < 1.2 ? s : 0) })
            }
            takes.append(
                Ridden(
                    name: "scarf" + (s > 0 ? "R" : "L"), p: Street.at(30, -4 * s), h: H0, v0: 50, view: 180 - 35 * s, far: 1.35, high: 0.75,
                    at: [0.35, 0.8, 1.15], only: "side"
                ) { t, v in (hold(50)(v), t < 1.2 ? s : 0) })
        }
        // the kerb: at a slant and slowly enough to get up; along it; fast and straight on
        if let (x, s, edge) = stone() {
            let across: V2 = norm(Street.at(x, s) - Street.at(x, 0))
            log("kerb \(edge) m from the middle at \(x)")
            func aim(_ deg: Float) -> (V2, Float) {
                let f = Street.d * cos(deg / 57.2958) + across * sin(deg / 57.2958)
                return (f, headingOf(f))
            }
            for (n, deg, v0) in [("kerb", Float(45), Float(25)), ("graze", 13, 35), ("kerbfast", 80, 50)] {
                let (f, h) = aim(deg), lead: Float = v0 / 3.6 * 0.35
                takes.append(
                    Ridden(
                        name: n, p: Street.at(x, s * edge) - f * lead, h: h, v0: v0, view: s > 0 ? -60 : 60, warm: 20,
                        at: [0.2, 0.35, 0.45, 0.55, 0.7, 0.9, 1.2, 1.6]
                    ) { t, v in (hold(v0)(v), 0) })
            }
        }
        if let (q, n) = facade() {
            log("house front at \(q)")
            for (name, v0) in [("wall20", Float(20)), ("wall40", 40)] {
                takes.append(
                    Ridden(
                        name: name, p: q + n * (1.5 + v0 / 3.6 * 0.3), h: headingOf(V2(0, 0) - n), v0: v0, view: -90, warm: 8,
                        at: [0.2, 0.35, 0.45, 0.6, 0.8, 1.1, 1.5, 2.2]
                    ) { t, v in (t < 0.3 ? hold(v0)(v) : 0, 0) })
            }
        }
        takes.append(
            Ridden(name: "reverse", p: Street.at(60, lane), h: H0, v0: 0, view: 90, at: [0.2, 0.6, 1.0, 1.4, 1.8, 2.2, 2.6, 3.0]) { t, v in
                (-1, t > 1.6 ? 1 : 0)
            })
        takes.append(
            Ridden(name: "crawl", p: Street.at(50, lane), h: H0, v0: 3, view: 90, at: [0.2, 0.5, 0.8, 1.1, 1.4, 1.7, 2.0, 2.3]) { t, v in
                (hold(3)(v), 0)
            })
        requireNames(want, takes.map(\.name))
        for k in takes
        where want.isEmpty
            ? k.name != "fall" && !k.name.hasPrefix("front") && !k.name.hasPrefix("tip") && k.name != "kerb80" : want.contains(k.name)
        {
            for (cam, turn) in [("chase", Float(0)), ("side", k.view)] where k.only ?? cam == cam {
                let sp = k.v0 / 3.6, warm = k.warm, f = headingVec(k.h)
                v.pos = k.p - f * (sp * Float(warm) * dt)
                v.heading = k.h
                v.vel = f * sp
                v.yaw = 0
                v.steer = 0
                v.c.lean = 0
                v.c.settle { g.city.under($0, 0) }
                v.old = v.c
                v.hands = Hands()
                g.stepLeft = 0
                v.health = 100
                g.player.hp = 100
                g.yaw = v.heading
                g.pitch = 0.13
                g.cam = Chase(yaw: v.heading, y: v.y)
                g.sinceMouse = 9
                g.camDist = 4.6 + sp * 0.045
                g.fov = 60 + clampf(sp * 0.52, 0, 22)
                g.scene.cut = true
                g.shake = 0
                clear()
                g.rng = RNG(7)
                g.scene.parts = []
                var t: Float = -Float(warm) * dt, n = 0,
                    table = "t,x,z,v,heading,yaw,lean,bars,pitch,height,front,rear,camyaw,campitch,fov\n"
                while n < k.at.count && t < 12 {
                    let (gas, u) = t < -1e-3 ? (sp > 0 ? hold(k.v0)(v) : 0, 0) : k.drive(t, v)
                    g.input.rt = max(0, gas)
                    g.input.lt = max(0, -gas)
                    g.input.lx = u
                    g.input.padA = gas < -1.5
                    if gas < -1.5 { g.input.lt = 0 }
                    g.tick(dt)
                    t += dt
                    let last = t > k.at[n] - dt * 0.5, D: Float = 57.2958, c = v.c
                    table +=
                        [
                            t, v.pos.x, v.pos.y, v.speed, v.heading * D, -c.yaw * D, -c.lean * D, c.bars * D, c.pitch * D, c.z, c.travel[0],
                            c.travel[1], wrapPi(g.yaw - v.heading) * D, g.pitch * D, g.fov
                        ].map { String(format: "%.3f", $0) }.joined(separator: ",") + "\n"
                    if turn != 0 {
                        let off = g.player.vehicle == nil, at = off ? v3(g.player.pos, g.player.y) : v.node.simdPosition,
                            w = (off ? k.h : v.heading) + turn / D, s = V2(-sin(w), -cos(w)) * k.far
                        var aim = at + V3(0, 0.84, 0)
                        if k.far < 2, let b = g.player.fig.scan, let i = b.rig.index("Bip01 Neck") {
                            var m = b.rig.globals[i].columns.3, q: Node? = b.node
                            while let z = q {
                                m = z.local * m
                                q = z.parent
                            }
                            aim = V3(m.x, m.y - 0.12, m.z)
                        }
                        g.camPos = V3(aim.x + s.x, aim.y + (k.high ?? (k.far < 2 ? 0.12 : 0.16)), aim.z + s.y)
                        g.scene.cam.pos = g.camPos
                        g.scene.cam.look = aim
                        g.scene.cam.fieldOfView = 30
                        g.scene.cam.roll = 0
                    }
                    frame(x, dt, wait: last)
                    if last {
                        guard !GPU.lost else {
                            check(false, "lost picture")
                            return
                        }
                        let s = Shot(x)
                        if turn == 0 {
                            write(s, 0, 0, W, H, "\(tag)\(k.name)_chase\(n)")
                        } else {
                            write(s, (W - H) / 2, 0, H, H, "\(tag)\(k.name)_side\(n)")
                        }
                        n += 1
                    }
                }
                g.input.rt = 0
                g.input.lt = 0
                g.input.lx = 0
                g.input.padA = false
                if g.player.vehicle == nil {
                    v.fallen = false
                    v.pos = Street.at(60, 2)
                    v.heading = H0
                    v.vel = .zero
                    v.yaw = 0
                    v.c.lean = 0
                    v.c.settle { g.city.under($0, 0) }
                    g.player.tumble = nil
                    g.player.downT = 0
                    g.player.hp = 100
                    sim(0.6)
                    g.player.pos = v.pos - perp(v.fwd) * (v.hw + 0.8)
                    g.input.hit("use")
                    sim(9, until: { g.player.vehicle === v && g.player.mount == nil })
                    if g.player.vehicle !== v {
                        check(false, "on the bike again after \(k.name)")
                        return
                    }
                }
                if turn == 0 { try? table.write(toFile: "\(out)/\(tag)\(k.name).csv", atomically: true, encoding: .utf8) }
                check(n == k.at.count, "filmed \(k.name) from \(cam)")
            }
        }
    }
}

/// What makes a bike a bike, in numbers and without a picture: the last part of `drive bench scooter`.
extension DriveTest {
    func riding() {
        func own(_ s: Seen) -> Float { s.roll * D }
        func up(_ v0: Float) -> (Seen) -> Float { DriveTest.hold(v0 / 3.6) }
        for (v0, wet) in [(Float(25), false), (50, false), (80, false), (50, true)] {
            rig.weather(wet)
            let hold = up(v0), n = "\(Int(v0))\(wet ? " in rain" : "")",
                s = go("ride\(Int(v0))\(wet ? "w" : "")", v0, 5) { t, q in (hold(q), t < 2 ? 1 : (t < 2.8 ? 0 : (t < 3.8 ? 1 : -1)), false)
                }
            let e = s.filter { $0.t > 1.5 && $0.t < 2 }, end = mean(e.map(own)), yaw = mean(e.map { -$0.yaw }),
                first = s.filter { $0.t < 2 }, t50 = when(s) { own($0) > end * 0.5 } ?? 9, y50 = when(s) { -$0.yaw > yaw * 0.5 } ?? 0,
                t90 = when(s) { own($0) > end * 0.9 }
            // the lean is what the bend asks for, atan(v2 / (r g)), and there is no more of it than the road holds
            row("bike \(n): lean, deg", end, wet ? 26...30 : 38...44)
            row(
                "  against v2 / (r g), deg", mean(e.map { abs(own($0) - atan(len($0.vel) * -$0.yaw / (9.81 * Chassis.bite($0.v))) * D) }),
                0...2, 2)
            // lean and nose come together, the nose a moment ahead: the rider moves before the machine, and whoever aims wants the road to answer
            row("  nose behind the lean, ms", (y50 - t50) * 1000, -90...250, 0)
            // a machine and a rider of 200 kg do not drop over in a blink, and fast wheels are slower to tip; in rain the way is shorter
            row("  nine tenths of the lean after, s", t90, wet ? 0.22...0.50 : v0 > 60 ? 0.45...0.85 : 0.28...0.60, 2)
            row("  past it by, deg", (first.map(own).max() ?? 0) - end, 0...2)
            row("  wobbles", Float(turns(first.map(own), 0.6)), 0...1, 0)
            // but the hands and the bike answer at once
            row("  first movement, ms", when(s) { abs($0.bars) > 0.3 / D || abs(own($0)) > 0.3 }.map { $0 * 1000 }, 0...50, 0)
            // pushed over by its bars: they turn against the bend first, and the wheels run out from under the rider
            let k0 = first.filter { $0.t < 0.6 }, right = perp(s[0].fwd)
            row("  bars the other way, deg", -(k0.map(\.bars).min() ?? 0) * D, 1.8...5.2)
            row(
                "  for, ms",
                {
                    let a = when(s) { $0.bars < -0.5 / D } ?? 0, b = when(s, from: a + 0.02) { $0.bars > -0.5 / D } ?? 9
                    return (b - a) * 1000
                }(), 45...200, 0)
            row("  wheels run out, cm", -(k0.map { simd_dot($0.pos - s[0].pos, right) }.min() ?? 0) * 100, (v0 < 40 ? -0.05 : 0.02)...3)
            // let go it stands up smartly, and does not fall to the other side
            row("  let go: nine tenths up after, s", when(s, from: 2) { own($0) < end * 0.1 }.map { $0 - 2 }, 0.22...0.62, 2)
            row("  past upright by, deg", max(0, -(s.filter { $0.t > 2 && $0.t < 2.8 }.map(own).min() ?? 0)), 0...2)
            // while the key is down the bike turns faster and faster and never slower again, and the nose stays where it points when the key comes up
            let rates = first.filter { $0.t > 0.12 }.map { -$0.yaw * D }
            var top: Float = 0, slack: Float = 0
            for x in rates {
                top = max(top, x)
                slack = max(slack, top - x)
            }
            row("  held: turns slower again by, deg/s", slack, 0...(v0 < 40 ? 6 : 1), 2)
            let after = s.filter { $0.t >= 2 && $0.t < 2.8 }.map { -wrapPi($0.heading - s[0].heading) * D }
            var far: Float = -999, back: Float = 0
            for x in after {
                far = max(far, x)
                back = max(back, far - x)
            }
            row("  let go: nose comes back by, deg", back, 0...0.5, 2)
            // fast, and steered against, it comes upright quickly: whoever crosses to the next lane has no time to wait
            if v0 == 80 {
                row(
                    "  steered against: upright after, s",
                    s.indices.first { s[$0].t >= 3.8 && own(s[$0]) < 0 }.map {
                        let a = s[$0 - 1], b = s[$0]
                        return mix(a.t, b.t, own(a) / (own(a) - own(b))) - 3.8
                    }, 0.15...0.35, 2)
            }
            // through the upright with speed: the springs let go of it for a moment
            let over = s.filter { $0.t > 3.8 }, mid = over.firstIndex { own($0) < 0 } ?? 0,
                rate = mid > 0 ? abs(own(over[mid]) - own(over[mid - 1])) / over[mid].dt : 0
            row("  side to side: deg/s when upright", rate, wet ? 45...220 : 70...260, 0)
            row(
                "  rises there, cm", mid > 0 ? ((over[0].fork + over[0].rear) - (over[mid].fork + over[mid].rear)) * 50 : 0,
                wet ? 0.2...5 : 0.8...6)
        }
        rig.weather(true)
        for km in [Float(50), 80] {
            let s = go("rainGas\(Int(km))", km, 5.5) { t, _ in (1, t < 5 ? 1 : 0, false) }
            let held = s.filter { $0.t < 5 }, last = held.filter { $0.t >= 4 }
            row("rain at \(Int(km)), full gas: slowest, km/h", held.map { $0.v * 3.6 }.min(), 23...30)
            row("  settled, km/h", mean(last.map { $0.v * 3.6 }), 23...30)
            row("  lean, deg", mean(last.map(own)), 26...30)
            row("  turn, deg/s", mean(last.map { -$0.yaw * D }), 55...80)
            row("  gain in first tenth after release, km/h", s.first { $0.t >= 5.1 }.map { ($0.v - held.last!.v) * 3.6 }, 0.3...4, 2)
        }
        rig.weather(false)
        // aiming: the road answers soon and never first the other way; a key held asks for a good lean at once and for all of it only after a while
        for (v0, most) in [(Float(50), Float(0.75)), (80, 0.82)] {
            let s = go("aim\(Int(v0))", v0, 1.6) { _, q in (up(v0)(q), 1, false) }, r = perp(s[0].fwd)
            row("aiming at \(Int(v0)): 1 m aside after, s", when(s) { simd_dot($0.pos - s[0].pos, r) > 1 }, 0.4...most, 2)
            row(
                "  nose the wrong way, deg", max(0, s.filter { $0.t < 1 }.map { wrapPi($0.heading - s[0].heading) * D }.max() ?? 0),
                0...0.5, 2)
            row("  lean after 0.4 s, deg", s.first { $0.t >= 0.4 }.map(own), v0 > 60 ? 25...35 : 30...41)
            row("  whole lean after, s", when(s) { own($0) > 38 }, v0 > 60 ? 0.45...0.95 : 0.32...0.70, 2)
        }
        // somebody with two keys who sees where the bike points a fifth of a second late and aims at the road 0.9 s ahead: 3 m to one side and back every 45 m
        for v0 in [Float(35), 50] {
            var seen: [(Float, Float)] = [], key: Float = 0, held: Float = 9, was: Float = 0, off: [Float] = [], o = V2(0, 0)
            let hold = up(v0)
            func line(_ s: Float) -> Float {
                let m = Int(max(s, 0) / 45), f = max(s, 0) - Float(m) * 45, k = smooth(22, 45, f) * 3
                return m % 2 == 0 ? k : 3 - k
            }
            _ = go("rider\(Int(v0))", v0, 270 / (v0 / 3.6)) { t, q in
                if off.isEmpty { o = q.pos }
                let r = perp(headingVec(0)), p = q.pos - o, s = simd_dot(p, headingVec(0)), x = simd_dot(p, r), far = max(6, q.v * 0.9),
                    e = -wrapPi(headingOf(r * (line(s + far) - x) + headingVec(0) * far) - q.heading) + 0.2 * q.yaw
                off.append(abs(x - line(s)))
                seen.append((t, e))
                while seen.count > 1 && seen[1].0 <= t - 0.2 { seen.removeFirst() }
                let a = seen[0].1
                held += t - was
                was = t
                var n = key
                if key == 0 { if abs(a) > 0.07 { n = a > 0 ? 1 : -1 } } else if a * key < 0.02 { n = 0 }
                if n != key && held > 0.06 {
                    key = n
                    held = 0
                }
                return (hold(q), key, false)
            }
            off.sort()
            row("a rider with two keys at \(Int(v0)): off the line, m", off[off.count / 2], 0...0.38, 2)
            row("  nine tenths of the way within, m", off[off.count * 9 / 10], 0...1, 2)
        }
        do {
            let s = go("tap", 50, 2) { t, q in (up(50)(q), t < 0.085 ? 1 : 0, false) }
            row("a tap at 50: turns, deg", abs(wrapPi(s.last!.heading - s[0].heading)) * D, 0.3...3)
        }
        // the fork dives and the rear comes out of its spring; the brake sets a leaning bike upright and the bend opens
        do {
            let s = go("dive", 60, 4) { _, q in (q.v > 0.35 ? -1 : 0, 0, false) }
            row("hard brake: fork goes in, cm", (s.map(\.fork).max() ?? 0) * 100, 3...8)
            row("  rear comes out, cm", -(s.map(\.rear).min() ?? 0) * 100, 2...8)
            let z = s.filter { $0.t > 3.4 }
            row("standing: leans on the foot, deg", -mean(z.map(own)), 3...6)
            row("  foot down", mean(z.map(\.foot)), 0.98...1, 2)
            row("  bars tremble, deg", ((z.map(\.bars).max() ?? 0) - (z.map(\.bars).min() ?? 0)) * D, 0...0.05, 2)
            row("  leans no more or less, deg", (z.map(own).max() ?? 0) - (z.map(own).min() ?? 0), 0...0.15, 2)
        }
        do {
            let s = go("away", 0, 3) { _, _ in (1, 0, false) }
            row("pulling away: foot up after, s", when(s) { $0.foot < 0.02 }, 0.15...0.8, 2)
            row("  upright after, s", since(s, from: 0) { abs(own($0)) < 1.2 }, 0.2...1.2, 2)
            row("  tail goes down, cm", (s.map(\.rear).max() ?? 0) * 100, 1.5...7)
        }
        do {
            let s = go("brakebend", 50, 2.4) { t, q in (t < 1.4 ? up(50)(q) : -1, 1, false) }, a = s.last { $0.t < 1.4 }!,
                b = s.first { $0.t > 1.8 }!
            row("brake at full lean: stands up by, deg", own(a) - own(b), 8...28)
            row("  bend wider, times", (len(b.vel) / max(abs(b.yaw), 0.01)) / (len(a.vel) / abs(a.yaw)), 0.95...2.5, 2)
        }
        // the engine takes a moment and holds back with the throttle closed
        do {
            let s = go("gas", 40, 4) { t, _ in (t > 0.5 && t < 2 ? 1 : 0, 0, false) }
            func a(_ t: Float) -> Float {
                let i = s.firstIndex { $0.t >= t }!
                return (s[i + 3].v - s[i - 3].v) / (s[i + 3].t - s[i - 3].t)
            }
            let most = a(1.0), z = s.first { $0.t > 0.5 && (a($0.t) - a(0.4)) > (most - a(0.4)) * 0.8 }?.t
            row("gas at 40: pull there after, ms", z.map { ($0 - 0.5) * 1000 }, 60...330, 0)
            row("  closed: slows by, m/s2", -a(2.6), 0.8...4, 2)
        }
        // the voice goes with the hand as well as with the speed
        row(
            "voice at 50: turns, full gas over steady", SoundScene.belt(13.9, 1) / SoundScene.belt(13.9, SoundScene.roll(13.9)), 1.25...1.8,
            2)
        row("  gas closed under steady", SoundScene.belt(13.9, 0) / SoundScene.belt(13.9, SoundScene.roll(13.9)), 0.6...0.88, 2)
        // the tail comes round on the hand brake little by little, comes back when let go, and only a long full slide at speed throws anybody off
        for (v0, wet, T, falls) in [
            (Float(45), false, Float(1.2), false), (45, true, 1.2, false), (70, false, 1.0, false), (70, false, 2.6, true),
            (70, true, 2.6, true)
        ] {
            rig.weather(wet)
            let s = go("slide\(Int(v0))\(wet ? "w" : "")", v0, T + 1.8) { t, _ in t < T ? (0, 1, true) : (0.3, 0, false) },
                n = "slide \(Int(v0))\(wet ? " in rain" : "")"
            if !falls {
                row("\(n): 20 deg after, s", when(s) { abs($0.beta) > 20 }, 0.25...0.95, 2)
                row("  at most, deg", abs(peak(s.map(\.beta))), 22...65)
                row("  caught after, s", since(s, from: T) { abs($0.beta) < 4 }, 0.1...0.9, 2)
            } else {
                row("\(n), held on: lies down after, s", when(s) { $0.down }, 0.9...2.6, 2)
            }
            row("  fell", s.contains { $0.down } ? 1 : 0, falls ? 1...1 : 0...0, 0)
        }
        rig.weather(false)
        // it does not drop: slowly first, then faster, half a second in all, once back up a little; the spin dies away with the speed
        do {
            let s = go("topple", 70, 6) { t, _ in t < 2.6 ? (0, 1, true) : (0, 0, false) }
            if let a = s.firstIndex(where: { $0.down }), let b = s[a...].firstIndex(where: { abs(own($0)) > 76 }) {
                let z = Array(s[a...]), l0 = abs(own(z[0]))
                row("falls: down after, s", s[b].t - s[a].t, 0.15...0.65, 2)
                row(
                    "  first tenth of a second, deg",
                    {
                        let i = z.firstIndex { $0.t > z[0].t + 0.1 }!, p = z[i - 1], q = z[i]
                        return mix(abs(own(p)), abs(own(q)), (z[0].t + 0.1 - p.t) / (q.t - p.t)) - l0
                    }(), 1...18)
                row("  bounces by, deg", 78 - (s[b...].filter { $0.t < s[b].t + 0.3 }.map { abs(own($0)) }.min() ?? 0), 0.5...9)
                row("  slides on, m", dist(s.last!.pos, z[0].pos), 2...30)
                row(
                    "  turns while it lies still, deg",
                    {
                        let still = z.filter { len($0.vel) < 0.15 }
                        return still.count < 2 ? 99 : abs(wrapPi(still.last!.heading - still[0].heading)) * D
                    }(), 0...4)
            } else {
                row("falls: down after, s", nil, 0.15...0.65, 2)
            }
        }
        // held on for good, at any speed: once round and it lies down or a foot catches it
        for v0 in [Float(30), 50] {
            let s = go("round\(Int(v0))", v0, 3.5) { t, _ in t < 3 ? (0, 1, true) : (0, 0, false) }, z = s.last { !$0.down && $0.t < 3 }!
            row(
                "hand brake for good at \(Int(v0)): turns, deg",
                abs(zip(s.dropFirst(), s).reduce(Float(0)) { $1.0.down ? $0 : $0 + wrapPi($1.0.heading - $1.1.heading) }) * D, 45...135, 0)
            row("  then lies or stands", s.contains { $0.down } || len(z.vel) < 1.2 ? 1 : 0, 1...1, 0)
        }
        // the kerb of 16 cm: it costs speed, shakes the bars, tips the bike; at a flat angle it cannot be climbed, fast and straight on it throws the rider
        do {
            let K = type(of: rig).kerb - P.x
            func kerb(_ v0: Float, _ a: Float, _ T: Float = 2) -> [Seen] {
                let h = a / D, d = headingVec(h), hold = up(v0)
                return go("stone\(Int(v0))_\(Int(a))", v0, T, at: V2(K, 0) - d * (v0 / 3.6 * 0.3 + 1.2), heading: h) { t, q in
                    (t < 1 ? hold(q) : 0.05, 0, false)
                }
            }
            func over(_ s: [Seen]) -> Float { s.last!.pos.x > P.x + K + 0.3 ? 1 : 0 }
            func least(_ s: [Seen]) -> Float { s.map { len($0.vel) }.min() ?? 0 }
            let a = kerb(20, 90), b = kerb(8, 90, 4), c = kerb(35, 45), f = kerb(35, 13), e = kerb(55, 90)
            row("kerb of 16 cm at 20, straight: keeps of its speed", least(a) / a[0].v, 0.35...0.85, 2)
            row("  over it", over(a), 1...1, 0)
            row("  thrown", a.contains { $0.down } ? 1 : 0, 0...0, 0)
            row("  at 8: over it", over(b), 1...1, 0)
            row("kerb at 35, 45 deg: bars knocked, deg", (c.map { abs($0.bars) }.max() ?? 0) * D, 2.5...18)
            row("  tips by, deg", abs(peak(c.map(own))), 3...20)
            row("  thrown", c.contains { $0.down } ? 1 : 0, 0...0, 0)
            row("kerb at 35, 13 deg: turned along it, deg", 13 - (90 - abs(wrapPi(f.last!.heading - .pi / 2)) * D) + 0, 8...30)
            row("  stays on the road", 1 - over(f), 1...1, 0)
            row("kerb at 55, straight: thrown", e.contains { $0.down } ? 1 : 0, 0...0, 0)
            row("  over it", over(e), 1...1, 0)
            row("kerb at 80, straight: thrown", kerb(80, 90).contains { $0.down } ? 1 : 0, 1...1, 0)
            // one rule at every speed: flat along it, steep up it, and the nose turns within a fifth of a second, not in one blow
            var wrong = 0, blow: Float = 0
            for (angles, up) in [([Float(10), 16, 20], Float(0)), ([28, 40, 65], 1)] {
                for a in angles {
                    for v0 in [Float(15), 35, 55, 80] {
                        let s = kerb(v0, a, 1.1)
                        if !s.contains(where: { $0.down }) && over(s) != up {
                            wrong += 1
                            SelfTest.log("   kerb at \(Int(v0)), \(Int(a)) deg: \(up == 1 ? "did not get up" : "got up")")
                        }
                        for (p, q) in zip(s, s.dropFirst()) where !q.down { blow = max(blow, abs(wrapPi(q.heading - p.heading)) * D) }
                    }
                }
            }
            row("kerbs: rides that broke the rule, of 24", Float(wrong), 0...0, 0)
            row("  nose turned in a picture, deg", blow, 0...3.4, 2)
        }
        if let (p, h) = type(of: rig).places["dropped"] {
            let hold = up(20), s = go("low", 20, 1.6, at: p - P, heading: h) { _, q in (hold(q), 0, false) }
            row("dropped kerb at 20: keeps of its speed", (s.map { len($0.vel) }.min() ?? 0) / s[0].v, 0.88...1.1, 2)
        }
        // walls: slowly the fork goes in and the rear wheel comes off the ground; at a slant and without speed it tips over; from 27 km/h over the bars
        do {
            let zw = P.y + 400
            func wall(_ v0: Float, _ a: Float) -> [Seen] {
                let h = a / D, d = headingVec(h)
                return go("front\(Int(v0))_\(Int(a))", v0, 2.5, at: V2(P.x - 60, zw) - d * (v0 / 3.6 * 0.35 + 1.2) - P, heading: h) {
                    t, q in (t < 0.4 ? up(v0)(q) : 0, 0, false)
                }
            }
            let s = wall(20, 0), t = wall(22, 25), u = wall(32, 0)
            row("wall at 20, straight: nose down, deg", -(s.map(\.pitch).min() ?? 0) * D, 5...22)
            row("  rear wheel off the ground, cm", (s.compactMap { $0.gaps.last }.max() ?? 0) * 100, 4...45)
            row("  fell", s.contains { $0.down } ? 1 : 0, 0...0, 0)
            row("  wheels down again", abs(s.last!.pitch) * D, 0...2)
            row("wall at 22, 25 deg aside: tips over", t.contains { $0.down } ? 1 : 0, 1...1, 0)
            row("wall at 32, straight: thrown", u.contains { $0.down } ? 1 : 0, 1...1, 0)
        }
        // the body of the rider: thrown forward by the brake, back against the arms, one nod at the stop; feet that walk along or push it back
        if let g = (rig as? GameRig)?.g {
            var fore: [(Float, Float)] = [], walk: Float = 0, miss: Float = 0
            let
                s = go("body", 60, 4) { t, q in
                    fore.append((t, g.astride?.fore ?? 0))
                    return (q.v > 0.35 ? -1 : 0, 0, false)
                }, stop = when(s) { $0.v < 0.4 } ?? 2
            let most = fore.map(\.1).max() ?? 0
            row("brake: rider thrown forward, of 1", most, 0.35...1.3, 2)
            row("  back again by the stop", fore.last { $0.0 < stop }!.1 / max(most, 0.01), -0.2...0.75, 2)
            row("  nods back at the stop", -(fore.filter { $0.0 > stop }.map(\.1).min() ?? 0), 0.05...0.7, 2)
            _ = go("steps", 3, 4) { t, q in
                if t > 1 {
                    walk = max(walk, g.astride?.walk ?? 0)
                    miss = max(miss, g.astride?.missed ?? 9)
                }
                return (up(3)(q), 0, false)
            }
            row("at 3 km/h: feet step", walk, 0.95...1, 2)
            row("  a foot misses its place by, cm", miss * 100, 0...3)
            miss = 0
            let
                r = go("push", 0, 4) { t, _ in
                    if t > 0.6 { miss = max(miss, g.astride?.missed ?? 9) }
                    return (-1, t > 2 ? 1 : 0, false)
                }, e = r.filter { $0.t > 1.5 }
            row("pushed back: km/h", -mean(e.map(\.v)) * 3.6, 2.6...4.2)
            row("  sways, deg", ((e.map(own).max() ?? 0) - (e.map(own).min() ?? 0)) / 2, 0.4...4)
            row("  a foot misses its place by, cm", miss * 100, 0...3)
        }
        // walking pace: small corrections of the bars, and they alone steer
        do {
            let s = go("walk", 5, 6) { _, q in (up(5)(q), 0, false) }, b = s.map { $0.bars * D }
            row("walking pace: bars move, deg", ((b.max() ?? 0) - (b.min() ?? 0)) / 2, 1...6)
            row("  leans, deg", abs(peak(s.map(own))), 0.2...2)
            row("  keeps its line, cm", abs(s.last!.pos.x - s[0].pos.x) * 100, 0...25)
            let c = go("walkturn", 5, 3) { _, q in (up(5)(q), 1, false) }.filter { $0.t > 2 }
            row("  full bars: lean, deg", mean(c.map(own)), -2...12)
        }
        // setts come through the bars as short knocks
        if let (q, h) = Self.setts {
            let hold = up(35), s = go("shake", 35, 1.4, at: q - P, heading: h) { _, x in (hold(x), 0, false) }, b = s.map { $0.bars * D }
            row("setts at 35: bars shake, deg", ((b.max() ?? 0) - (b.min() ?? 0)) / 2, 0.15...2.5, 2)
        }
        // the eye goes a fifth of the way with the lean, softly, and stays behind the bike when that is pushed back
        do {
            let s = go("eye", 50, 4) { t, q in (up(50)(q), t < 2 ? 1 : 0, false) }, e = s.filter { $0.t > 1.5 && $0.t < 2 }
            row("eye behind the bike: rolls, of the lean", mean(e.map { $0.camRoll * D }) / mean(e.map(own)), 0.15...0.24, 2)
            row("  roll at most, deg/s", zip(s.dropFirst(), s).map { abs($0.camRoll - $1.camRoll) * D / $0.dt }.max(), 0...30)
            row("  level again", abs(s.last!.camRoll) * D, 0...0.4, 2)
            let r = go("back", 0, 5) { _, _ in (-1, 0, false) }
            row("  pushed back: looks aside, deg", abs(peak(r.map { wrapPi($0.camYaw - $0.heading) * D })), 0...20)
        }
    }
    static var setts: (V2, Float)? { GameRig.places["setts"] }
}

/// `drive falls`: does whoever is thrown leave the saddle from where they sat, fly and slide with the speed they had, stay out of the ground and the wall, and get up again?
extension SelfTest {
    /// what one fall did, over all its pictures
    struct Fall {
        var swing: Float = 0, within: Float = 0, floats: Float = -9, stride: Float = 0, twist: Float = 0, sunk: Float = 9, whereStep = "",
            whereTurn = "", whereSwing = "", after = 0
        var leap: Float = 0, down: Float = 0, hang: Float = -9,
            dig = [[(Float, Float)]](repeating: [(Float, Float)](repeating: (9, 0), count: 5), count: 2), stood = 0, kick: Float = -9,
            under: Float = 9, beyond: Float = 9, far: Float = 0, turned: Float = 0, lasted: Float = 0, bare = false, up = false,
            lies = false, who = "", low = "", kicks = ""
    }
    /// the ground within a finger's breadth: a sole that leans against the face of a kerb is not in the ground
    private static func beside(_ q: V2) -> Float {
        [V2(0.04, 0), V2(-0.04, 0), V2(0, 0.04), V2(0, -0.04)].map { Floor.high(q + $0) }.min()!
    }
    private static func watch(
        _ body: Body, _ node: Node, _ skin: [Patch], wall: (V2, V2)?, walk: Bool = false, down: () -> Bool, tumbles: () -> Bool,
        helmet: () -> Bool
    ) -> Fall {
        var f = Fall(), last = body.shot, from = last.hip, v0 = V3(0, 0, 0)
        from.y = 0
        var trace = ""
        var t: Float = 0
        let dt: Float = 1 / 60
        let r = body.rig, L = body.limbs!, joints = L.arms.flatMap { [$0.fore, $0.hand] } + L.legs.flatMap { [$0.calf, $0.foot, $0.toe] }
        let exclude = Set(L.arms.map(\.upper) + L.legs.map(\.calf) + [body.headAt]), pelvis = r.index("Bip01 Pelvis")!
        let core = Patch(
            body.node.geometry!,
            Set(
                r.parent.indices.filter { i in
                    var j = i
                    while j >= 0 && !exclude.contains(j) {
                        if j == pelvis { return true }
                        j = r.parent[j]
                    }
                    return false
                }))
        defer { if walk { g.input.key(13, false) } }
        var frame = walk ? 0 : 1  // the traffic rider has already flown for one tick
        while !f.up && t < 9 || f.up && f.after < 120 {
            if walk && f.up && f.after >= 72 { g.input.key(13, true) }
            // Keep the traffic rider in close view for every picture of the first strides too.
            if !walk {
                Visage.eye = node.simdPosition + V3(3, 1.5, 2)
                g.scene.cam.look = node.simdPosition
            }
            let was = tumbles()
            g.tick(dt)
            t += dt
            frame += 1
            let now = body.shot, v = (now.hip - last.hip) / dt
            // Once she runs, a foot swings by at up to 27 cm a picture, as in any run without a fall before it.
            let runs = f.up && (f.after >= 72 || f.swing > 0 || simd_length(V2(v.x, v.z)) > 0.8)
            if runs {
                for i in now.joints.indices {
                    let far = simd_length((now.joints[i] - now.hip) - (last.joints[i] - last.hip))
                    if far > f.swing {
                        f.swing = far
                        f.whereSwing = String(
                            format: "%@ at %.2f s, %.2f s on her feet, %.1f m/s, hip %.0f cm", "joint \(i)", t, Float(f.after) / 60,
                            simd_length(V2(v.x, v.z)), simd_length(now.hip - last.hip) * 100)
                    }
                }
            }
            if frame > 6 && !runs {
                for i in now.joints.indices {
                    let d = simd_length((now.joints[i] - now.hip) - (last.joints[i] - last.hip))
                    if d > f.stride {
                        f.stride = d
                        f.whereStep = String(format: "%@ at %.2f s", r.bones[i].name, t)
                    }
                }
                for i in joints {
                    let j = r.parent[i], a = last.q[j].inverse * last.q[i], b = now.q[j].inverse * now.q[i]
                    let turn = 2 * acos(min(1, abs(simd_dot(a, b)))) * 57.29578
                    if turn > f.twist {
                        f.twist = turn
                        f.whereTurn = String(format: "%@ at %.2f s", r.bones[i].name, t)
                    }
                }
            }

            let at = V2(now.hip.x, now.hip.z),
                over = g.vehicles.contains {
                    let d = at - $0.pos, e = $0.shell.place * V4(0, 1, 0, 0),
                        side = simd_dot(V2(e.x, e.z), perp($0.fwd)) < 0 ? -perp($0.fwd) : perp($0.fwd), out = simd_dot(d, side)
                    return abs(simd_dot(d, $0.fwd)) < $0.hl + 0.25 && out > -0.35 && out < 1.25
                }
            // whoever has come to lie on the bike, which is 1.2 m high and lies on its side, is as high as its wheel
            if body.lays {
                let low = core.now(r, body.node.place).map { $0.y - Floor.high(V2($0.x, $0.z)) }.min() ?? 9
                f.sunk = min(f.sunk, low)
                if t > f.down + 0.15 && !over { f.floats = max(f.floats, low) }
            }
            if f.up {
                f.after += 1
                last = now
                continue
            }
            let most = max(simd_length(v), simd_length(v0)) + 7
            for i in now.joints.indices {
                let far = simd_distance(now.joints[i], last.joints[i]) - most * dt
                if far > f.leap {
                    f.leap = far
                    f.who = String(format: "%@ at %.2f s", body.rig.bones[i].name, t)
                }
            }
            v0 = v
            if !was {
                if !down() {
                    f.up = true
                    last = now
                    continue
                }
                if !f.lies {
                    f.lies = true
                    f.down = t
                }
                if body.lays && !over && t > f.down + 0.15 {
                    let low = [now.hip, now.joints[body.rig.chest], now.joints[body.headAt]].map {
                        $0.y - Floor.high(V2($0.x, $0.z)) - 0.11
                    }.min()!
                    f.hang = max(f.hang, low)
                }
                do {
                    let when = body.lays ? 0 : 1
                    for (k, q) in skin.enumerated() {
                        let low = q.now(body.rig, node.local * body.node.local).map { $0.y - Floor.high(V2($0.x, $0.z)) }.min()!
                        if low < f.dig[when][k].0 { f.dig[when][k] = (low, t) }
                    }
                }
                if !helmet() { f.bare = true }
                let kick = (now.feet.map(\.y).max() ?? 0) - now.hip.y
                if kick > f.kick {
                    f.kick = kick
                    f.kicks = String(
                        format: "%.2f s, hips %.2f m, %@", t, now.hip.y - Floor.high(V2(now.hip.x, now.hip.z)),
                        body.lays ? "lying down" : "getting up")
                }
                last = now
                continue
            }
            for (k, q) in skin.enumerated() {
                for p in q.now(body.rig, node.local * body.node.local) {
                    var up = p.y - Floor.high(V2(p.x, p.z))
                    if up < -0.035 { up = p.y - beside(V2(p.x, p.z)) }
                    if up < f.under {
                        f.under = up
                        f.low = String(format: "%@ at %.2f s", ["left hand", "right hand", "left foot", "right foot", "head"][k], t)
                    }
                }
            }
            if let (w, n) = wall { for p in now.joints { f.beyond = min(f.beyond, simd_dot(V2(p.x, p.z) - w, n)) } }
            for p in [now.hip, now.joints[r.index("Bip01 Spine2")!], now.joints[body.headAt]] {
                let q = V2(p.x, p.z)
                if let out = g.city.resolve(q, 0, y: p.y) { f.within = max(f.within, dist(out.0, q)) }
            }
            if g.city.raycast(V2(last.hip.x, last.hip.z), V2(now.hip.x, now.hip.z), y0: last.hip.y, y1: now.hip.y) < 0.999 { f.within = 9 }
            let h = now.joints[body.headAt], foot = now.feet.map(\.y).min() ?? 0, ground = Floor.high(V2(h.x, h.z))
            if t > 0.15 && h.y - ground > 1.40 && foot - ground < 0.16 {
                f.stood += 1
                let up = now.joints[body.headAt] - now.hip
                log(
                    String(
                        format: "      upright at %.2f s: head %.2f, hips %.2f, foot %.2f m high, trunk %.0f deg from upright", t,
                        h.y - ground, now.hip.y - ground, foot - ground, acos(up.y / simd_length(up)) * 57.3))
            }
            if !helmet() { f.bare = true }
            f.far = simd_distance(V3(now.hip.x, 0, now.hip.z), from)
            f.lasted = t
            last = now
            trace += String(format: " %.1f/%.2f", simd_length(v), now.hip.y - ground)
        }
        if f.leap > 0.04 || f.under < -0.035 || f.stood > 0 { log("      speed of the hips and their height:" + trace.prefix(420)) }
        check(
            f.after == 120 && f.stride <= 0.07 && f.twist <= 25 && f.swing < 0.27,
            String(
                format: "  until she runs: %.2f cm against hips (%@), %.1f deg against parent (%@); then a foot swings by %.0f cm (%@)",
                f.stride * 100, f.whereStep, f.twist, f.whereTurn, f.swing * 100, f.whereSwing))
        check(f.sunk >= -0.03 && f.sunk < 9, String(format: "  lowest trunk or thigh while lying: %.2f cm", f.sunk * 100))
        return f
    }
    /// Both tyres, including the shoulders of their tread, in the final drawn pose.
    private static func tyres(_ v: Vehicle) {
        var gaps: [Float] = []
        for w in v.wheels {
            var gap: Float = 9
            for n in w.children {
                guard let geo = n.geometry else { continue }
                let m = n.place
                for p in geo.corners where p.py * p.py + p.pz * p.pz > 0.16 * 0.16 {
                    let q = m * V4(p.px, p.py, p.pz, 1)
                    gap = min(gap, q.y - Floor.high(V2(q.x, q.z)))
                }
            }
            gaps.append(gap)
        }
        check(
            v.fallen && len(v.vel) < 0.15 && gaps.count == 2 && gaps.allSatisfy { abs($0) <= 0.02 },
            "  stopped, tyre gaps in cm (front, rear) " + gaps.map { String(format: "%.2f", $0 * 100) }.joined(separator: ", "))
    }
    /// the gap between the ground and what lies lowest of a bike on its side, and which part that is
    private static func gap(_ v: Vehicle) -> [Float] {
        var low: [Float] = []
        func look(_ n: Node) {
            if n.isHidden { return }
            if let g = n.geometry {
                let m = n.place
                low.append(
                    g.corners.map {
                        let w = m * V4($0.px, $0.py, $0.pz, 1)
                        return w.y - Floor.high(V2(w.x, w.z))
                    }.min() ?? 9)
            }
            for c in n.children { look(c) }
        }
        look(v.node)
        return low.sorted()
    }
    /// the skin of the hands, the feet and the head
    private static func ends(_ b: Body) -> [Patch]? {
        guard let geo = b.node.geometry else { return nil }
        let r = b.rig
        func kin(_ n: String) -> Set<Int> {
            let k = r.index("Bip01 " + n)!
            return Set(
                r.bones.indices.filter {
                    var q = $0
                    while q >= 0 {
                        if q == k { return true }
                        q = r.parent[q]
                    }
                    return false
                })
        }
        return ["L Hand", "R Hand", "L Foot", "R Foot", "Head"].map { Patch(geo, kin($0)) }
    }
    /// somebody else on a scooter is thrown off by the same code: a rider of the traffic, over the bars at 45
    private static func other(_ p: V2, _ h: Float) {
        let v = g.spawnCar(.scooter, 1, p, h)
        g.life.riders.mount(v, bike: -1)
        guard let b = v.rider?.fig.scan, let skin = ends(b) else {
            check(false, "a rider of the traffic")
            return
        }
        let sat = b.shot
        guard let q = g.life.riders.fall(v, v.fwd * 12.5, out: V2(0, 0) - v.fwd), q.roll != nil else {
            check(false, "a rider of the traffic is thrown off")
            return
        }
        g.tick(1 / 60)
        let away = zip(b.shot.joints, sat.joints).map { simd_distance($0, $1) }.max() ?? 9
        let f = watch(
            b, q.fig.node, skin, wall: nil, down: { q.state == .down || q.state == .air }, tumbles: { q.roll != nil },
            helmet: { b.top.children.first != nil })
        check(
            away < 0.33 && f.leap < 0.04 && f.stood == 0 && f.under > -0.035 && f.kick < 0.35,
            String(
                format:
                    "a rider of the traffic, thrown at 45: %.1f cm in the first picture, no joint leaps (%.1f cm%@), stands upright in %d pictures, nothing goes through the ground (%.1f cm, %@), no foot higher than %.0f cm above the hips",
                away * 100, max(0, f.leap) * 100, f.who.isEmpty ? "" : ", " + f.who, f.stood, f.under * 100, f.low, f.kick * 100))
        check(
            f.lies && f.up && !f.bare,
            String(format: "  %.1f m further it comes to rest after %.1f s, gets up, in the helmet", f.far, f.lasted))
    }
    static func falls() {
        begin()
        g.missions.clean()
        g.fixedRain = 0
        put(g.walkSpot(Street.at(60, 11)), 0)
        drop(.scooter, Street.at(60, 2))
        GameRig.ground(g)
        guard let v = g.player.vehicle, let b = g.player.fig.scan, let skin = ends(b) else {
            check(false, "on the scooter")
            return
        }
        let r = b.rig
        var cases: [(String, V2, Float, Float, (V2, V2)?, Float)] = [
            ("tips to the right at 20", Street.at(50, 0), headingOf(Street.d), 20, nil, 1),
            ("tips to the left at 20", Street.at(50, 0), headingOf(Street.d), 20, nil, -1),
            ("tips to the left at 35", Street.at(50, 0), headingOf(Street.d), 35, nil, -1)
        ]
        if let (q, n) = facade() {
            let h = headingOf(V2(0, 0) - n)
            for k in [Float(30), 40, 60] { cases.append(("wall at \(Int(k))", q + n * (1.6 + k / 3.6 * 0.15), h, k, (q - n * 0.5, n), 0)) }
            cases.append(("slant at 60", q + n * 3.6 + perp(n) * 1.2, h - 0.6, 60, (q - n * 0.5, n), 0))
            cases.append(("past the corner of the house at 60", q + n * 3.6 + perp(n) * 1.2, h + 0.6, 60, nil, 0))
        }
        if let (x, s, edge) = stone(clear: true) {
            let f = norm(Street.at(x, s) - Street.at(x, 0))
            cases.append(("kerb at 80", Street.at(x, s * edge) - f * 4.2, headingOf(f), 80, nil, 0))
        }
        let again = CommandLine.arguments.last.flatMap { Int($0) } ?? 1
        cases = (0..<max(1, again)).flatMap { _ in cases }
        var ways: [Float] = []
        for (n, p, h, kmh, wall, lean) in cases {
            if g.player.vehicle == nil {
                v.fallen = false
                v.pos = Street.at(60, 2)
                v.heading = headingOf(Street.d)
                v.vel = .zero
                v.yaw = 0
                v.c.lean = 0
                v.c.settle { g.city.under($0, 0) }
                sim(0.6)
                g.player.pos = v.pos - perp(v.fwd) * (v.hw + 0.8)
                g.input.hit("use")
                sim(9, until: { g.player.vehicle === v && g.player.mount == nil })
                sim(1.2)
            }
            guard g.player.vehicle === v else {
                check(false, "\(n): on the scooter again")
                return
            }
            g.popT = 1e6
            for o in g.vehicles where o !== v { o.node.removeFromParentNode() }
            g.vehicles = [v]
            for q in g.peds { g.removePed(q) }
            g.peds = []
            g.player.hp = 100
            let sp = kmh / 3.6
            v.pos = p
            v.heading = h
            v.vel = v.fwd * sp
            v.yaw = 0
            v.steer = 0
            v.c.lean = lean * -0.35
            v.c.settle { g.city.under($0, 0) }
            v.old = v.c
            v.hands = Hands()
            g.stepLeft = 0
            v.health = 100
            g.tick(1 / 60)
            g.tick(1 / 60)
            if lean != 0 { v.c.flung = 1 }
            var before = b.shot, k = 0
            while g.player.vehicle != nil && k < 60 {
                before = b.shot
                g.tick(1 / 60)
                k += 1
            }
            guard g.player.tumble != nil else {
                check(false, "\(n): not thrown")
                continue
            }
            let first = b.shot, steps = zip(first.joints, before.joints).map { simd_distance($0, $1) }, away = steps.max() ?? 9
            log(
                "   \(n): furthest in the first picture: \(r.bones[steps.firstIndex(of: away) ?? 0].name); "
                    + ["Pelvis", "Spine2", "Head", "L Hand", "R Hand", "L Finger2", "L Foot"].map {
                        let i = r.index("Bip01 " + $0)!, d = first.joints[i] - before.joints[i]
                        return String(format: "%@ %.0f %.0f %.0f", $0, d.x * 100, d.y * 100, d.z * 100)
                    }.joined(separator: ", "))
            let f = watch(
                b, g.player.fig.node, skin, wall: wall, walk: true, down: { g.player.downT > 0 }, tumbles: { g.player.tumble != nil },
                helmet: { b.helmeted })
            tyres(v)
            log(
                "   parts of the bike above the ground, cm: "
                    + gap(v).prefix(8).map { String(format: "%.1f", $0 * 100) }.joined(separator: " "))
            ways.append(f.far)
            check(
                away < sp / 60 + 0.12 && f.leap < 0.04 && f.stood <= (n.hasPrefix("slant") ? 3 : 0),
                String(
                    format:
                        "\(n): leaves the saddle from where she sat: %.1f cm in the first picture at %.1f a picture, no joint leaps (%.1f cm\(f.who.isEmpty ? "" : ", " + f.who)), stands upright in %d pictures",
                    away * 100, sp / 60 * 100, max(0, f.leap) * 100, f.stood))
            log(
                "   dips while lying down, then getting up: "
                    + f.dig.map { $0.map { String(format: "%.1f@%.2f", $0.0 * 100, $0.1) }.joined(separator: " ") }.joined(separator: " | ")
            )
            check(
                f.under > -0.035 && f.beyond > -0.02 && f.within < 0.02,
                String(
                    format:
                        "  nothing goes through the ground (%.1f cm, \(f.low)) or the wall (%.1f cm), hips, chest and head at most %.1f cm inside a house",
                    f.under * 100, f.beyond * 100, f.within * 100))
            check(
                f.lies && f.up && !f.bare && f.lasted < 5.5,
                String(
                    format: "  %.1f m further it comes to rest after %.1f s, gets up%@, helmet on until then%@", f.far, f.lasted,
                    f.up ? "" : ": no", f.bare ? ": no" : ""))
            /* an upper arm under her is 11 cm thick */ check(
                f.kick < 0.35 && (f.hang < 0.06 || f.floats < 0.04) && f.floats < 0.11,
                String(
                    format: "  lying down, the clothes of the trunk are at most " + (f.floats < -1 ? "(on the bike all the time) " : "")
                        + "%.1f cm above the ground (its bones %.1f cm more than when lying flat), hands and feet at most %.1f cm in it; getting up, no foot is higher than %.0f cm above the hips (%@)",
                    f.floats * 100, f.hang * 100, -(f.dig[0].prefix(4).map(\.0).min() ?? 0) * 100, f.kick * 100, f.kicks))
        }
        check(
            (ways.max() ?? 0) - (ways.min() ?? 0) > 2, "falls differ: " + ways.map { String(format: "%.1f m", $0) }.joined(separator: ", "))
        g.exitCar(force: true)
        g.player.pos = Street.at(44, 6)
        g.player.y = Floor.high(g.player.pos)
        sim(0.3)
        other(Street.at(50, 2), headingOf(Street.d))
    }
}

extension SelfTest {
    /// a rider of the traffic who is told to make five metres of room walks the scooter back a step or two and never rides backwards
    static func backing() {
        begin()
        sim(8, until: { !g.player.gone })
        g.missions.clean()
        g.missions.lines = []
        g.popT = 1e6
        let p = Street.at(60, 2), v = g.spawnCar(.scooter, 1, p, headingOf(Street.d))
        g.life.riders.mount(v, bike: -1)
        v.driver = Driver(.cruise, seed: 3)
        for o in g.vehicles where o !== v { o.node.removeFromParentNode() }
        g.vehicles = [v]
        guard let d = v.driver, let k = d.cruise ?? g.traffic.begin(d, v) else {
            check(false, "a rider of the traffic who backs")
            return
        }
        d.cruise = k
        k.shunt = Traffic.Shunt(way: -1, left: 5, aim: v.heading, t: 9)
        var far: Float = 0, fast: Float = 0, long: Float = 0
        for _ in 0..<(60 * 9) {
            g.tick(1 / 60)
            far = max(far, -simd_dot(v.pos - p, Street.d))
            fast = max(fast, -v.speed)
            if v.speed < -0.1 { long += 1 / 60 }
        }
        check(
            far > 0.3 && far < 1.6 && fast < 0.9,
            String(format: "a scooter of the traffic that makes room: %.1f m backwards, at most %.1f m/s, for %.1f s", far, fast, long))
    }
}

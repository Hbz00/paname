import AppKit
import Metal
import simd
import QuartzCore

// Films of real play: scripted turns, walks and drives, picture by picture
extension SelfTest {
    final class Pic2 {
        var px: [UInt8]
        let w: Int, h: Int
        init(_ t: MTLTexture) {
            w = t.width
            h = t.height
            px = [UInt8](repeating: 0, count: w * h * 4)
            t.getBytes(&px, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
        }
        /// mean brightness of squares of 8 points
        lazy var small: [Float] = {
            let W = w / 8, H = h / 8
            var o = [Float](repeating: 0, count: W * H)
            px.withUnsafeBufferPointer { p in
                for y in 0..<H {
                    for x in 0..<W {
                        var s = 0
                        for j in stride(from: 0, to: 8, by: 2) {
                            for i in stride(from: 0, to: 8, by: 2) {
                                let q = ((y * 8 + j) * w + x * 8 + i) * 4
                                s += Int(p[q]) * 18 + Int(p[q + 1]) * 183 + Int(p[q + 2]) * 54
                            }
                        }
                        o[y * W + x] = Float(s) / (16 * 255)
                    }
                }
            }
            return o
        }()
        func write(_ n: String) {
            let f = out + "/" + n + ".jpg"
            Pic2.q.async(group: Pic2.g) {
                autoreleasepool {
                    var p = self.px
                    let c = CGContext(
                        data: &p, width: self.w, height: self.h, bitsPerComponent: 8, bytesPerRow: self.w * 4,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
                    SelfTest.writeJPEG(c.makeImage()!, 0.95, f)
                }
            }
        }
        static let q = DispatchQueue(label: "write", attributes: .concurrent), g = DispatchGroup()
    }
    /// `name,x,z,yaw,hour,rain,car or -,segments;…` with segments `frames:orders/…`. Orders joined by +: W walk, R run, B back, T500 turn, P200 look down (P-200 up), F60 hold 60 km/h, L and D steer, X brake, E get in or out, C next camera, Z0.58 sharpness, J camera cut, H with the instruments, k3 keep the last three, j3 keep the first three, a keep all, e4 keep every fourth, q freeze the world
    static func film(_ a: String) {
        begin()
        g.player.hp = 1e6
        let W0 = big, H0 = big * 5 / 8
        func canvas() -> MTLTexture {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: W0, height: H0, mipmapped: false)
            d.usage = [.renderTarget, .shaderRead]
            d.storageMode = .shared
            return r.dev.makeTexture(descriptor: d)!
        }
        let x = canvas()
        g.hud.size = CGSize(width: 1280, height: 800)
        for q in a.split(separator: ";") {
            let f = q.split(separator: ",").map(String.init)
            let n = f[0], p = V2(Float(f[1])!, Float(f[2])!), yaw = Float(f[3])!
            g.sky.hour = Float(f[4])!
            g.fixedRain = Float(f[5])!
            g.sky.stale = true
            g.missions.lines = []
            g.missions.cooldown = 9999
            g.heat = 0
            g.input.clear()
            if g.player.vehicle != nil { g.exitCar(force: true) }
            g.player.velocity = .zero
            g.player.downT = 0
            put(p, yaw)
            g.autopilot = nil
            sim(1.0)
            if f[6] == "ped" {
                if let w = g.peds.filter({ $0.role == .civ && $0.state == .walk }).min(by: { dist($0.pos, p) < dist($1.pos, p) }) {
                    let d = headingVec(w.heading)
                    g.player.pos = w.pos - d * 1.5 + perp(d) * 0.5
                    g.yaw = w.heading
                    g.pitch = 0.05
                    g.camMode = 2
                } else {
                    stop("no pedestrian to film")
                }
            } else if f[6] != "-" {
                var p = p, yaw = yaw
                if f[6].hasPrefix("@") {
                    let e = g.city.roads.nearestEdge(p)!, E = g.city.roads.edges[e.0], a = g.city.roads.nodes[E.a].p,
                        b = g.city.roads.nodes[E.b].p, fw = simd_dot(norm(b - a), headingVec(yaw)) > 0, from = fw ? E.a : E.b,
                        d = norm(fw ? b - a : a - b)
                    p = Driver.lanePoint(g.city, e.0, from: from, simd_dot(p - (fw ? a : b), d), 1)
                    yaw = headingOf(d)
                }
                g.camMode = 0
                let nm = f[6].replacingOccurrences(of: "@", with: ""), k = Kind.allCases.first { "\($0)" == nm }!
                g.vehicles.removeAll { v in
                    if dist(v.pos, p) < 14 {
                        v.node.removeFromParentNode()
                        return true
                    }
                    return false
                }
                let v = g.spawnCar(k, 4, p, yaw)
                v.mission = true
                g.player.pos = p - perp(v.fwd) * (v.hw + 0.8)
                g.yaw = yaw
                g.input.hit("use")
                sim(7, until: { g.player.vehicle === v && g.player.mount == nil })
                guard g.player.vehicle === v else { stop("could not enter vehicle to film") }
                sim(0.3)
            } else {
                g.camMode = 0
                g.player.pos = p
                g.player.velocity = .zero
                g.yaw = yaw
                g.pitch = 0.12
            }
            r.resize(W0, H0, sharp)
            g.scene.cut = true
            r.blurOn = true
            for i in 0..<44 {
                if i > 14 { g.tick(1 / 60) }
                autoreleasepool { r.render(g.scene, time: g.time, dt: i < 14 ? 0.4 : 1 / 60, hud: nil, target: x, wait: false) }
            }
            var k = 0, seenV = Set(g.vehicles.map { ObjectIdentifier($0) }), seenP = Set(g.peds.map { ObjectIdentifier($0) }),
                seenK = Set(g.props.keys), hist: [Pic2] = [], hud = false, freeze = false, tops: [(Float, Int, Int, Int)] = [],
                log2: [String] = [], where0: [ObjectIdentifier: (V2, String)] = [:]
            func ang(_ q: V2) -> (Float, Float) {
                let c = V2(g.camPos.x, g.camPos.z), d = q - c, L = g.scene.cam.look - g.scene.cam.pos
                return (len(d), abs(wrapPi(headingOf(d) - headingOf(V2(L.x, L.z)))) * 180 / .pi)
            }
            for seg in (f.count > 7 ? f[7] : "1:a").split(separator: "/") {
                let s = seg.split(separator: ":").map(String.init), N = Int(s[0])!,
                    os = s.count > 1 ? s[1].split(separator: "+").map(String.init) : []
                var lo8: [UInt8] = [], hi8: [UInt8] = []
                var tx: Float = 0, ty: Float = 0, want: Float = -1, K = Set<Int>()
                g.input.clear()
                g.input.lx = 0
                freeze = false
                r.blurOn = true
                for o in os {
                    let v = Float(o.dropFirst()) ?? 0
                    switch o.first! {
                    case "W": g.input.key(13, true)
                    case "R":
                        g.input.key(13, true)
                        g.input.shift = true
                    case "B", "X": g.input.key(1, true)
                    case "T": tx = v
                    case "P": ty = v
                    case "F": want = v / 3.6
                    case "L": g.input.lx = -(v == 0 ? 1 : v)
                    case "D": g.input.lx = v == 0 ? 1 : v
                    case "E": g.input.hit("use")
                    case "C": g.input.hit("cam")
                    case "Z": r.resize(W0, H0, v)
                    case "J": g.scene.cut = true
                    case "H": hud = true
                    case "q": freeze = true
                    case "b": r.blurOn = false
                    case "g": g.camMode = Int(v)
                    case "N":
                        g.vehicles.forEach { if $0 !== g.player.vehicle { $0.node.removeFromParentNode() } }
                        g.vehicles.removeAll { $0 !== g.player.vehicle }
                    case "A":
                        if let c = g.player.vehicle {
                            let b = Driver(.race, seed: 3)
                            b.limit = v / 3.6
                            let t = c.pos + c.fwd * 320
                            b.follow(g.city.roads.route(c.pos, t) + [t])
                            g.autopilot = b
                            if len(c.vel) < b.limit * 0.5 { c.vel = c.fwd * b.limit }
                        }
                    case "k": for i in max(0, N - Int(v))..<N { K.insert(i) }
                    case "j": for i in 0..<min(N, Int(v)) { K.insert(i) }
                    case "a": for i in 0..<N { K.insert(i) }
                    case "e": for i in stride(from: 0, to: N, by: Int(v)) { K.insert(i) }
                    case "V": g.sky.hour = v
                    default: stop("unknown film order \(o)", unknown: true)
                    }
                }
                for i in 0..<N {
                    if tx != 0 || ty != 0 { g.input.mouse(tx * .pi / 180 / 60 / 0.0026, ty * .pi / 180 / 60 / 0.0026) }
                    if want >= 0, let v = g.player.vehicle {
                        if i == 0 && len(v.vel) < want * 0.5 { v.vel = v.fwd * want }
                        let s = len(v.vel)
                        g.input.rt = s < want ? 1 : 0
                        g.input.lt = s > want + 1 ? 0.4 : 0
                    } else {
                        g.input.rt = 0
                        g.input.lt = 0
                    }
                    if !freeze { g.tick(1 / 60) }
                    r.wet = g.wet
                    r.rain = g.rain
                    autoreleasepool { r.render(g.scene, time: g.time, dt: 1 / 60, hud: hud ? g.hud : nil, target: x, wait: true) }
                    let c = Pic2(x)
                    if K.contains(i) { c.write(String(format: "%@_%03d", n, k)) }
                    if freeze && i >= N - 16 {
                        if lo8.isEmpty {
                            lo8 = c.px
                            hi8 = c.px
                        } else {
                            c.px.withUnsafeBufferPointer { q in
                                for j in lo8.indices {
                                    let z = q[j]
                                    if z < lo8[j] { lo8[j] = z }
                                    if z > hi8[j] { hi8[j] = z }
                                }
                            }
                        }
                        if i == N - 1 {
                            let m = Pic2(x)
                            var sum = 0, big = 0
                            for j in lo8.indices {
                                let z = Int(hi8[j]) - Int(lo8[j])
                                if j % 4 == 1 {
                                    sum += z
                                    if z > 24 { big += 1 }
                                }
                                m.px[j] = UInt8(min(255, z * 4))
                            }
                            m.write(n + "_range")
                            log(
                                String(
                                    format: "   \(n) at rest: a point varies by %.2f over 16 pictures, %.2f %% of points by more than 24",
                                    Float(sum) / Float(W0 * H0), Float(big) / Float(W0 * H0) * 100))
                        }
                    }
                    // things that come and go in sight
                    let sv = Set(g.vehicles.map { ObjectIdentifier($0) }), sp = Set(g.peds.map { ObjectIdentifier($0) }),
                        sk = Set(g.props.keys)
                    var ev: [(Float, String)] = []
                    for v in g.vehicles {
                        let z = ang(v.pos)
                        if !seenV.contains(ObjectIdentifier(v)) && z.1 < 45 {
                            ev.append((z.0, "\(v.kind)\(v.slot != nil ? " parked" : "") appears"))
                        }
                        where0[ObjectIdentifier(v)] = (v.pos, "\(v.kind)\(v.slot != nil ? " parked" : "")")
                    }
                    for v in g.peds {
                        let z = ang(v.pos)
                        if !seenP.contains(ObjectIdentifier(v)) && z.1 < 45 {
                            ev.append((z.0, "person \(v.spot >= 0 ? "seated or standing" : "walking") appears"))
                        }
                        where0[ObjectIdentifier(v)] = (v.pos, "person")
                    }
                    for o in seenV.subtracting(sv).union(seenP.subtracting(sp)) {
                        if let w = where0[o] {
                            let z = ang(w.0)
                            if z.1 < 45 { ev.append((z.0, w.1 + " vanishes")) }
                        }
                    }
                    for o in sk.subtracting(seenK) where o >= 0 {
                        let z = ang(g.city.props[o].p)
                        if z.1 < 45 { ev.append((z.0, "prop \(g.city.props[o].kind) appears")) }
                    }
                    for o in seenK.subtracting(sk) where o >= 0 {
                        let z = ang(g.city.props[o].p)
                        if z.1 < 45 { ev.append((z.0, "prop \(g.city.props[o].kind) vanishes")) }
                    }
                    for e in ev { log2.append(String(format: "%d: %@ at %.0f m", k, e.1, e.0)) }
                    if let e = ev.min(by: { $0.0 < $1.0 }), e.0 < 75, let l = hist.last {
                        l.write(String(format: "%@_ev%03d_a", n, k))
                        c.write(String(format: "%@_ev%03d_b", n, k))
                    }
                    seenV = sv
                    seenP = sp
                    seenK = sk
                    // squares that are different in one picture only
                    hist.append(c)
                    if hist.count > 3 { hist.removeFirst() }
                    if hist.count == 3 {
                        let a = hist[0].small, b = hist[1].small, e = hist[2].small, W = W0 / 8
                        var m: Float = 0, at = 0, cnt = 0
                        for i in b.indices {
                            let lo = min(a[i], e[i]), hi = max(a[i], e[i]), d = max(b[i] - hi, lo - b[i])
                            if d > 6 { cnt += 1 }
                            if d > m {
                                m = d
                                at = i
                            }
                        }
                        tops.append((m, k - 1, cnt, at))
                        if m > 14 && tops.filter({ $0.0 > 14 }).count <= 5 {
                            for (j, h) in hist.enumerated() { h.write(String(format: "%@_fl%03d_%d", n, k - 1, j)) }
                        }
                        if os.contains("m") {
                            log2.append(
                                String(
                                    format: "%d: flash %.0f in %d squares, at %d,%d; speed %.1f", k - 1, m, cnt, at % W * 8, at / W * 8,
                                    len(g.player.velocity)))
                        }
                    }
                    k += 1
                }
            }
            let t = tops.sorted { $0.0 > $1.0 }.prefix(6).map {
                String(format: "%d:%.0f(%d sq, %d,%d)", $0.1, $0.0, $0.2, $0.3 % (W0 / 8) * 8, $0.3 / (W0 / 8) * 8)
            }.joined(separator: " ")
            log("== \(n): \(k) pictures; flashes " + t)
            for l in log2 { log("   " + l) }
            log(
                String(
                    format: "   end at %.1f,%.1f cam %.1f,%.1f,%.1f yaw %.2f v %.0f km/h", g.player.pos.x, g.player.pos.y, g.camPos.x,
                    g.camPos.y, g.camPos.z, g.yaw, len(g.player.velocity) * 3.6))
            r.blurOn = false
            for i in 0..<40 {
                autoreleasepool { r.render(g.scene, time: g.time, dt: 1 / 60, hud: hud ? g.hud : nil, target: x, wait: i == 39) }
            }
            Pic2(x).write(n + "_still")
            r.blurOn = true
        }
        Pic2.g.wait()
    }
}

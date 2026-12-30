import AppKit
import simd
import Metal

/// Plain pictures of people drawn by the processor alone: shape, seams and what comes through what, in a second and without the graphics chip. `Paname --test <out> fit "stances/show f17,m3;pockets;front+side/strip f14;start;6;8;1.3;side"`
struct Sketch {
    let w: Int, h: Int
    private var rgb: [V3], z: [Float]
    init(_ w: Int, _ h: Int) {
        self.w = w * 2
        self.h = h * 2
        rgb = Array(repeating: V3(0.62, 0.64, 0.67), count: w * h * 4)
        z = Array(repeating: 1e9, count: w * h * 4)
    }
    /// one body as it stands; `at` puts it into the world, `e`, `t`, `fov` are eye, target and the angle from top to bottom, `box` the part of the picture it goes into (left, top, width, height in shares)
    mutating func draw(_ n: Node, _ at: simd_float4x4, _ e: V3, _ t: V3, _ fov: Float, box: V4 = V4(0, 0, 1, 1), tint: V3? = nil) {
        guard let g = n.geometry else { return }
        var P: [V3] = [], N: [V3] = [], ix: [UInt32] = []
        if n.rig != nil, let s = Fitting.skin(n) {
            P = s.p
            N = s.n
            ix = s.idx
        } else {
            let v = (g.vb.contents() + g.vo).bindMemory(to: PV.self, capacity: g.vn)
            P = (0..<g.vn).map { V3(v[$0].px, v[$0].py, v[$0].pz) }
            N = (0..<g.vn).map { Geo.normal(v[$0].n) }
            ix = g.order(g.opaque)
        }
        let v = (g.vb.contents() + g.vo).bindMemory(to: PV.self, capacity: g.vn), who = Cast.shared?.person(n.who), dye = who?.dye ?? [],
            F = simd_normalize(t - e), R = simd_normalize(simd_cross(F, V3(0, 1, 0))), U = simd_cross(R, F), W = box.z * Float(w),
            H = box.w * Float(h), k = H * 0.5 / tan(fov * .pi / 360), ox = (box.x + box.z / 2) * Float(w),
            oy = (box.y + box.w / 2) * Float(h), sun = simd_normalize(V3(0.45, 0.75, 0.5)), x0 = Int(box.x * Float(w)),
            x1 = min(w, x0 + Int(W)) - 1, y0 = Int(box.y * Float(h)), y1 = min(h, y0 + Int(H)) - 1
        let
            q = P.map { p -> V3 in
                let c = at * V4(p, 1), d = V3(c.x, c.y, c.z) - e, m = simd_dot(d, F)
                return V3(ox + simd_dot(d, R) / m * k, oy - simd_dot(d, U) / m * k, m)
            },
            nw = N.map { p -> V3 in
                let c = at * V4(p, 0)
                return simd_normalize(V3(c.x, c.y, c.z))
            }
        func colour(_ i: Int) -> V3 {
            if let t = tint { return t }
            let a = v[i].aux >> 24, kind = a >> 4, sub = Int(a & 15),
                c = V3(Float(v[i].c & 255), Float(v[i].c >> 8 & 255), Float(v[i].c >> 16 & 255)) / 255,
                ao = Float(v[i].aux >> 16 & 255) / 255
            switch kind {
            case 0: return (sub < dye.count ? dye[sub] ?? dye[0] ?? V3(0.3, 0.3, 0.3) : V3(0.3, 0.3, 0.3)) * ao
            case 1, 8: return who?.skin ?? V3(0.5, 0.3, 0.2)
            case 3: return who?.hair ?? V3(0.05, 0.04, 0.03)
            case 2: return V3(0.7, 0.7, 0.7)
            default: return c * c * ao
            }
        }
        rgb.withUnsafeMutableBufferPointer { rgb in
            z.withUnsafeMutableBufferPointer { z in
                for t in stride(from: 0, to: ix.count, by: 3) {
                    let i = Int(ix[t]), j = Int(ix[t + 1]), l = Int(ix[t + 2]), a = q[i], b = q[j], c = q[l]
                    if min(a.z, b.z, c.z) < 0.05 { continue }
                    let D = (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
                    if abs(D) < 1e-6 { continue }
                    let u0 = max(x0, Int(min(a.x, b.x, c.x))), u1 = min(x1, Int(max(a.x, b.x, c.x)) + 1),
                        v0 = max(y0, Int(min(a.y, b.y, c.y))), v1 = min(y1, Int(max(a.y, b.y, c.y)) + 1)
                    if u0 > u1 || v0 > v1 { continue }
                    let ci = colour(i), cj = colour(j), cl = colour(l)
                    for y in v0...v1 {
                        for x in u0...u1 {
                            let px = Float(x) + 0.5, py = Float(y) + 0.5, wb = ((px - a.x) * (c.y - a.y) - (py - a.y) * (c.x - a.x)) / D,
                                wc = ((b.x - a.x) * (py - a.y) - (b.y - a.y) * (px - a.x)) / D, wa = 1 - wb - wc
                            if wa < 0 || wb < 0 || wc < 0 { continue }
                            let d = wa * a.z + wb * b.z + wc * c.z, o = y * w + x
                            if d >= z[o] { continue }
                            z[o] = d
                            var n = nw[i] * wa + nw[j] * wb + nw[l] * wc
                            let back = simd_dot(n, F) > 0
                            if back { n = -n }
                            n = simd_normalize(n)
                            let li = max(simd_dot(n, sun), 0) * 0.85 + 0.30 + 0.15 * n.y
                            rgb[o] = ((ci * wa + cj * wb + cl * wc) * 0.92 + 0.02) * li * 1.6
                        }
                    }
                }
            }
        }
    }
    func save(_ path: String) {
        let W = w / 2, H = h / 2
        var b = [UInt8](repeating: 255, count: W * H * 4)
        for y in 0..<H {
            for x in 0..<W {
                let c =
                    (rgb[2 * y * w + 2 * x] + rgb[2 * y * w + 2 * x + 1] + rgb[(2 * y + 1) * w + 2 * x] + rgb[(2 * y + 1) * w + 2 * x + 1])
                    / 4
                for k in 0..<3 { b[(y * W + x) * 4 + k] = UInt8(pow(clampf(c[k], 0, 1), 1 / 2.2) * 255) }
            }
        }
        b.withUnsafeMutableBytes { p in
            guard
                let c = CGContext(
                    data: p.baseAddress, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue),
                let i = c.makeImage()
            else { return SelfTest.check(false, "draw fitting picture") }
            guard let data = NSBitmapImageRep(cgImage: i).representation(using: .jpeg, properties: [.compressionFactor: 0.9]) else {
                return SelfTest.check(false, "encode fitting picture")
            }
            SelfTest.check((try? data.write(to: URL(fileURLWithPath: path))) != nil, "write fitting picture")
        }
    }

    // MARK: the scenario
    static func persons(_ s: String) -> [Persona] {
        let named: [String: Persona] = [
            "zelie": Crowd.zelie, "cop": Crowd.cop, "goon": Crowd.goon, "baron": Crowd.baron, "gustave": Crowd.gustave,
            "vesper": Crowd.vesper
        ]
        if s != "all" {
            SelfTest.requireNames(s.components(separatedBy: ","), Array(named.keys) + Crowd.everyone.map(\.name))
        }
        return s == "all"
            ? Crowd.everyone + Array(named.values)
            : s.split(separator: ",").compactMap { n in named[String(n)] ?? Crowd.everyone.first { $0.name == String(n) } }
    }
    static func run(_ out: String, _ a: String) {
        Closet.waits = true
        Scans.shared = Scans.open()
        guard Scans.shared != nil else { return SelfTest.check(false, "scans can be read") }
        func say(_ r: [(Bool, String)]) { for x in r { SelfTest.check(x.0, x.1) } }
        for (i, j) in a.split(separator: "/").enumerated() {
            let q = j.split(separator: " ", maxSplits: 1).map(String.init), arg = q.count > 1 ? q[1] : "",
                f = arg.split(separator: ";", omittingEmptySubsequences: false).map(String.init)
            func part(_ k: Int, _ d: String) -> String { f.count > k && !f[k].isEmpty ? f[k] : d }
            guard !q.isEmpty else { SelfTest.stop("empty fitting selection", unknown: true) }
            let before = SelfTest.checks
            defer { SelfTest.requireChecks(after: before, name: q[0]) }
            let t0 = Date()
            switch q[0] {
            case "stances":
                Cast.shared?.prepare(persons("all"))
                say(
                    Fitting.stances(
                        persons(part(0, "all")),
                        only: f.count > 1 ? f[1].split(separator: ",").map { $0.replacingOccurrences(of: "+", with: ", ") } : nil))
            case "fitting": say(Fitting.all(Crowd.everyone))
            case "skirts": SelfTest.alone()
            case "hangs":
                let ws = persons("all")
                Cast.shared?.prepare(ws)
                say(
                    Fitting.hangs(
                        part(0, "all") == "all" ? ws : persons(part(0, "f2")),
                        only: f.count > 1 ? f[1].split(separator: ",").map { $0.replacingOccurrences(of: "+", with: " ") } : []))
            case "show":
                let ws = persons(part(0, "f0")),
                    st = part(1, "loose").split(separator: ",").map { $0.replacingOccurrences(of: "+", with: ", ") },
                    views = part(2, "front").split(separator: "+").map(String.init)
                Cast.shared?.prepare(ws)
                let zoom = Float(part(3, "1")) ?? 1, mid = Float(part(4, "0.92")) ?? 0.92, n = ws.count, each = 1 / Float(n),
                    px = min(420, 1900 / n)
                var c = Sketch(px * n, Int(Float(px) * 1.9) * views.count)
                Visage.eye = V3(0, 1.5, 3)
                let top = Mesh()
                top.box(V3(0, 0.722, 0.62), V3(0.60, 0.030, 0.60), .wood, V3(0.4, 0.25, 0.12))
                top.box(V3(0, 0.437, -0.03), V3(0.40, 0.025, 0.40), .wood, V3(0.4, 0.25, 0.12))
                let table = Node(geometry: top.geo()!)
                for (k, w) in ws.enumerated() {
                    guard let b = Body(w) else { SelfTest.stop("missing body \(w.name)") }
                    let base = Node()
                    b.node.simdScale = V3(1, 1, 1) * w.tall
                    base.addChildNode(b.node)
                    let name = st[k % st.count], sat = name.hasPrefix("sit"),
                        scene = sat ? "sit" : (Stance.idle.contains { $0.name == name } ? nil : name)
                    Stand.only = scene == nil || sat ? name : nil
                    b.stand?.restart()
                    for z in 0..<150 {
                        b.apply(.idle(Float(z) / 60), .idle(Float(z) / 60), speed: 0, scene: scene, 1 / 60, 13, gaze: nil, at: base)
                    }
                    Stand.only = nil
                    if b.stance != name { print("\(w.name) does not stand like \(name): \(b.stance)") }
                    for (m, v) in views.enumerated() {
                        let turns: [String: Float] = [
                            "front": 0, "side": 1.45, "left": -1.45, "back": 3.1416, "quarter": 0.7, "right": -0.7
                        ]
                        let a: Float = turns[v] ?? 0, e = V3(sin(a) * 5, mid + 0.35, cos(a) * 5)
                        c.draw(
                            b.node, simd_float4x4(diagonal: V4(w.tall, w.tall, w.tall, 1)), e, V3(0, mid, 0), 23.5 / zoom,
                            box: V4(Float(k) * each, Float(m) / Float(views.count), each, 1 / Float(views.count)))
                        if sat {
                            c.draw(
                                table, matrix_identity_float4x4, e, V3(0, mid, 0), 23.5 / zoom,
                                box: V4(Float(k) * each, Float(m) / Float(views.count), each, 1 / Float(views.count)),
                                tint: V3(0.45, 0.25, 0.12))
                        }
                    }
                }
                c.save(out + "/\(i)_show.jpg")
            case "strip":
                let w = persons(part(0, "f14"))[0]
                Cast.shared?.prepare([w])
                let what = part(1, "walk"), nth = Int(part(2, "4")) ?? 4, n = Int(part(3, "8")) ?? 8, pace = Float(part(4, "1.3")) ?? 1.3,
                    a: Float = ["side": 1.45, "front": 0.15, "back": 2.9, "quarter": 0.6][part(5, "side")] ?? 1.45
                guard let b = Body(w) else { SelfTest.stop("missing body \(w.name)") }
                if let co = Fitting.courses.first(where: { $0.name == what.replacingOccurrences(of: "+", with: " ") }) {
                    let hi = Floor.high, lo = Floor.ground, base = Node(), views = part(5, "side").split(separator: "+").map(String.init),
                        from = Int(pace * 60)
                    Floor.high = co.high
                    Floor.ground = co.low
                    Swing.close = true
                    b.node.simdScale = V3(1, 1, 1) * w.tall
                    base.addChildNode(b.node)
                    b.settle()
                    // "f2;stairs+up;4;8;2.5;side+back": from the second given in place of the speed, one picture every fourth sixtieth
                    var c = Sketch(200 * n, 380 * views.count)
                    Fitting.tour(b, base, co) { k, _ in
                        if k < from || (k - from) % nth != 0 || (k - from) / nth >= n { return }
                        let m = (k - from) / nth
                        for (r, v) in views.enumerated() {
                            let a: Float = ["side": 1.45, "front": 0.15, "back": 2.9, "quarter": 0.6][v] ?? 1.45
                            c.draw(
                                b.node, simd_float4x4(diagonal: V4(w.tall, w.tall, w.tall, 1)), V3(sin(a) * 5, 1.17, cos(a) * 5),
                                V3(0, 0.82, 0), 21,
                                box: V4(Float(m) / Float(n), Float(r) / Float(views.count), 1 / Float(n), 1 / Float(views.count)))
                        }
                    }
                    Floor.high = hi
                    Floor.ground = lo
                    Swing.close = false
                    c.save(out + "/\(i)_\(w.name)_\(co.name.replacingOccurrences(of: " ", with: "-")).jpg")
                    continue
                }
                let base = Node()
                b.node.simdScale = V3(1, 1, 1) * w.tall
                base.addChildNode(b.node)
                var c = Sketch(230 * n, 460)
                Visage.eye = V3(0, 1.5, 3)
                if f.count > 6 { Stand.only = f[6] }
                for z in 0..<90 {
                    b.apply(.idle(Float(z) / 60), .idle(Float(z) / 60), speed: 0, scene: nil, 1 / 60, 13, gaze: nil, at: base)
                }
                Stand.only = nil
                let lead = what == "stop" ? 60 : (what == "walk" || what == "turn" ? 60 : 24)
                Fitting.walk(
                    b, base, Float(lead + nth * n) / 60,
                    { t in what == "stop" ? pace * smooth(1.35, 0.95, t) : (what == "start" ? pace * smooth(0.40, 0.80, t) : pace) },
                    turn: what == "turn" ? 1.6 : 0
                ) { k, _ in
                    if k < lead || (k - lead) % nth != 0 { return }
                    let m = (k - lead) / nth
                    c.draw(
                        b.node, simd_float4x4(diagonal: V4(w.tall, w.tall, w.tall, 1)), V3(sin(a) * 5, 1.27, cos(a) * 5), V3(0, 0.92, 0),
                        23.5, box: V4(Float(m) / Float(n), 0, 1 / Float(n), 1))
                }
                c.save(out + "/\(i)_strip.jpg")
            case "cabin":
                for k in [Kind.hatch, .sedan, .police, .sport, .van] {
                    let r = Headroom.measured(k)
                    print(k)
                    for z in 0..<Headroom.nz {
                        print(
                            String(format: "z %5.2f ", Headroom.z0 + Float(z) * Headroom.step)
                                + (0..<Headroom.nx).map {
                                    let y = r[z * Headroom.nx + $0]
                                    return y > 8 ? "  --  " : String(format: "%.3f ", y)
                                }.joined())
                    }
                }
            case "heads":
                Cast.shared?.prepare(persons("all"))
                say(Headroom.check())
            case "seams": say(Seams.check(persons(part(0, "all"))))
            case "closet": say(Closet.check())
            case "hems":
                Cast.shared?.prepare(persons("all"))
                say(Fitting.hems(persons(part(0, "all"))))
            case "balance":
                Cast.shared?.prepare(persons("all"))
                say(Fitting.balance(persons(part(0, "all"))))
            case "joints":
                for n in Cast.all {
                    let k = Cast.shared!.skel(n)
                    print(
                        n,
                        ["L UpperArm", "L Forearm", "L Hand", "L Thigh", "L Calf", "L Foot", "Spine2", "Neck"].map { j in
                            let p = k.pos[k.at(j)]
                            return String(format: "%@ %.3f %.3f %.3f", j, p.x, p.y, p.z)
                        }.joined(separator: " | "))
                }
            default: SelfTest.stop("unknown fit scenario \(q[0])", unknown: true)
            }
            SelfTest.log(String(format: "%@: %.1f s", q[0], Date().timeIntervalSince(t0)))
        }
    }
}

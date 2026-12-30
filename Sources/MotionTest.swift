import AppKit
import simd
private let I = simd_quatf(angle: 0, axis: V3(0, 1, 0))
import Foundation

/// Looks at movement without the game and without the graphics chip: one person on a floor of numbers, measured and drawn by the processor.
/// `--test <out> lab <what>[:names]`. What: `clips` prints the recordings, `numbers` measures, `strips` measures and draws film strips.
enum Lab {
    static var out = ""
    static func log(_ s: String) {
        print(s)
        fflush(stdout)
    }
    static func run(_ a: [String]) {
        out = a.first ?? "."
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        let t0 = CACurrentMediaTime()
        Scans.shared = Scans.open()
        guard Scans.shared != nil else {
            SelfTest.check(false, "no scans")
            return
        }
        let f = (a.count > 2 ? a[2] : "numbers").split(separator: ":").map(String.init),
            only = f.count > 1 ? f[1].split(separator: ",").map(String.init) : []
        switch f.first {
        case "clips": clips(only)
        case "contacts": contacts()
        case "numbers": takes(only, draw: [])
        case "strips": takes(only, draw: only)
        case "cost": cost()
        case "paces": for r in Paces.check(only) { SelfTest.check(r.0, r.1) }
        case "same":
            let r = Paces.same()
            SelfTest.check(r.0, r.1)
        case "pacefilm": Paces.film(only)
        case "crew": crew(only)
        case "styles": styles(only)
        case "cuts": cuts(only)
        case "fitting":
            let ws = Sketch.persons("all")
            Cast.shared?.prepare(ws)
            for r in Fitting.all(Crowd.everyone) + Fitting.stances(ws, only: only.isEmpty ? nil : only) + Fitting.balance(ws) {
                SelfTest.check(r.0, r.1)
            }
        case "joints": joints()
        case "door": for q in only.isEmpty ? ["hatch"] : only { door(q) }
        case "flank": flank(only.first ?? "police")
        case "kerbs":
            let c = City()
            c.build()
            c.curbs = Curbs(c)
            SelfTest.heights(c)
        default: SelfTest.stop("unknown lab scenario", unknown: true)
        }
        log(String(format: "lab done in %.1f s", CACurrentMediaTime() - t0))
    }

    static func bodyGeo(_ k: Kind, _ lod: Int = 0) -> Geo? { return CarModels.make(.body(k, lod)).geo() }
    /// one side of a body as a picture, 4 mm to a point, a line every 10 cm, and the line of its door
    static func flank(_ name: String) {
        guard let k = Kind.allCases.first(where: { "\($0)" == name }), CarDoor.has(k), let g = bodyGeo(k) else {
            return SelfTest.check(false, "no vehicle flank for \(name)")
        }
        let v = UnsafeBufferPointer(start: (g.vb.contents() + g.vo).assumingMemoryBound(to: PV.self), count: g.vn),
            idx = Geo.Indices(p: g.ib.contents() + g.io, short: g.short)
        let z0: Float = k == .bus ? 2.2 : -1.4, z1: Float = k == .bus ? 5.6 : 1.8, y1: Float = k == .bus ? 2.6 : 1.6,
            px: Float = k == .bus ? 300 : 400, W = Int((z1 - z0) * px), H = Int(y1 * px)
        var img = [UInt8](repeating: 255, count: W * H * 4), dep = [Float](repeating: -9, count: W * H)
        for r in [g.opaque, g.extra, g.cut, g.blend] {
            var i = r.lowerBound
            while i + 2 < r.upperBound {
                let q = (0..<3).map { v[Int(idx[i + $0])] }, P = q.map { V3(k == .bus ? -$0.px : $0.px, $0.py, $0.pz) }
                i += 3
                if max(P[0].x, P[1].x, P[2].x) < 0.2 { continue }
                let a = P.map { V2((z1 - $0.z) * px, (y1 - $0.y) * px) },
                    ar = (a[1].x - a[0].x) * (a[2].y - a[0].y) - (a[1].y - a[0].y) * (a[2].x - a[0].x)
                if abs(ar) < 1e-6 { continue }
                let n = simd_normalize(simd_cross(P[1] - P[0], P[2] - P[0])),
                    l = 0.35 + 0.65 * abs(simd_dot(n, simd_normalize(V3(0.7, 0.6, 0.4)))), c = q[0].c,
                    C = V3(Float(c & 255), Float(c >> 8 & 255), Float(c >> 16 & 255)) / 255 * l
                let X0 = max(0, Int(min(a[0].x, a[1].x, a[2].x))), X1 = min(W - 1, Int(max(a[0].x, a[1].x, a[2].x)) + 1),
                    Y0 = max(0, Int(min(a[0].y, a[1].y, a[2].y))), Y1 = min(H - 1, Int(max(a[0].y, a[1].y, a[2].y)) + 1)
                if X0 > X1 || Y0 > Y1 { continue }
                for y in Y0...Y1 {
                    for x in X0...X1 {
                        let X = Float(x) + 0.5, Y = Float(y) + 0.5, u = ((a[1].x - X) * (a[2].y - Y) - (a[1].y - Y) * (a[2].x - X)) / ar,
                            w = ((a[2].x - X) * (a[0].y - Y) - (a[2].y - Y) * (a[0].x - X)) / ar
                        if u < 0 || w < 0 || u + w > 1 { continue }
                        let d = P[0].x * u + P[1].x * w + P[2].x * (1 - u - w), o = y * W + x
                        if d > dep[o] {
                            dep[o] = d
                            for e in 0..<3 { img[o * 4 + e] = UInt8(clampf(C[e].squareRoot(), 0, 1) * 255) }
                        }
                    }
                }
            }
        }
        func dot(_ x: Int, _ y: Int, _ c: (UInt8, UInt8, UInt8)) {
            if x >= 0 && y >= 0 && x < W && y < H {
                let o = (y * W + x) * 4
                (img[o], img[o + 1], img[o + 2]) = c
            }
        }
        for i in 0...Int((z1 - z0) * 10 + 0.5) {
            let x = Int(Float(i) * 0.1 * px), hard = abs((z1 - Float(i) * 0.1).rounded() - (z1 - Float(i) * 0.1)) < 0.01
            for y in 0..<H where hard || y % 4 == 0 { dot(x, y, hard ? (255, 0, 0) : (255, 190, 0)) }
        }
        for i in 0...Int(y1 * 10) {
            let y = Int((y1 - Float(i) * 0.1) * px)
            for x in 0..<W where i % 10 == 0 || x % 4 == 0 { dot(x, y, i % 10 == 0 ? (255, 0, 0) : (255, 190, 0)) }
        }
        do {
            let s = CarDoor.shape(k)
            for i in s.line.p.indices {
                let a = s.line.p[i], b = s.line.p[(i + 1) % s.line.p.count]
                for q in 0...200 {
                    let p = mix2(a, b, Float(q) / 200)
                    for e in 0..<2 { dot(Int((z1 - p.x) * px) + e, Int((y1 - p.y) * px), (0, 90, 255)) }
                }
            }
        }
        for (z, y) in [(Float(0), Float(0.6)), (0.4, 0.6), (0, 0.8), (0, 1.0), (-0.3, 1.0), (0.3, 1.0), (0, 1.2)] {
            let o = Int((y1 - y) * px) * W + Int((z1 - z) * px)
            if o < W * H && o >= 0 { log(String(format: "surface at z %.2f y %.2f: x %.3f", z, y, dep[o])) }
        }
        img.withUnsafeMutableBytes { m in
            if let c = CGContext(
                data: m.baseAddress, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue), let i = c.makeImage(),
                let d = NSBitmapImageRep(cgImage: i).representation(using: .jpeg, properties: [.compressionFactor: 0.9])
            {
                try? d.write(to: URL(fileURLWithPath: out + "/flank_\(name).jpg"))
            }
        }
    }

    /// getting into a car and out of it, drawn on the processor: the car cut open, the door, and the body between the two
    static func door(_ name: String) {
        let f0 = name.split(separator: "-").map(String.init)
        guard let k = Kind.allCases.first(where: { "\($0)" == f0.first }) else { SelfTest.stop("unknown door \(name)", unknown: true) }
        let from = f0.count > 1 ? f0[1] : "side", inward = !f0.contains("out"), sd: Float = k == .bus || f0.contains("right") ? -1 : 1
        guard let p = Perch.of(k), let g = bodyGeo(k, f0.contains("coarse") ? 1 : 0) else {
            return SelfTest.check(false, "missing vehicle for door test")
        }
        let t0 = CACurrentMediaTime(), c = CarDoor.now(k, g, sd)
        log(
            String(
                format: "door of the %@ cut in %.2f s: %d triangles, %d stay", name, CACurrentMediaTime() - t0,
                (c.1.o.count + c.1.b.count) / 3, (c.0.o.count + c.0.b.count) / 3))
        Figure.prepare([Look.zelie])
        Visage.eye = V3(3, 1.6, 0)
        Floor.ground = { _ in 0 }
        Floor.high = { _ in 0 }
        let f = Figure(Look.zelie)
        guard let b = f.scan, b.limbs != nil else { return SelfTest.check(false, "no driver for door test") }
        let hw = Spec.all[k]!.W / 2, stand = V3(sd * (hw + 0.58), 0, min(p.hip.z + 0.05, c.2.z - 0.62)), long: Float = sd < 0 ? 1.55 : 0.95,
            slide: Float = sd < 0 ? -2 * p.hip.x : 0, crown = b.stand?.out.crown ?? [], dt: Float = 1 / 60, S = f.tall
        f.node.simdPosition = stand
        f.node.simdOrientation = simd_quatf(angle: (["side": -1.45, "front": 3.1, "behind": 0.1][from] ?? -0.6) * sd, axis: V3(0, 1, 0))
        b.settle()
        for _ in 0..<90 { f.apply(.idle(0), dt) }
        let shot0 = b.shot
        let W = 420, H = 380, px: Float = k == .bus ? 115 : 150, n = sd < 0 ? 14 : 9
        var img = [UInt8](repeating: 0, count: W * n * H * 2 * 4), dep = [Float](repeating: 1e9, count: W * n * H * 2)
        for i in stride(from: 0, to: img.count, by: 4) {
            img[i] = 205
            img[i + 1] = 212
            img[i + 2] = 220
            img[i + 3] = 255
        }
        func draw(_ col: Int, _ row: Int, _ P: [V3], _ idx: [UInt32], _ C: (Int) -> V3) {
            let ang: Float = (row == 0 ? 1.25 : 2.35) * sd, to = V3(sin(ang), 0.32, cos(ang)), look = simd_normalize(to),
                right = V3(cos(ang), 0, -sin(ang)), up = simd_cross(look, right),
                mid = V3(sd * (hw + 0.1), k == .bus ? 1.1 : 0.80, stand.z + 0.1), x0 = col * W, y0 = row * H,
                sun = simd_normalize(V3(0.5, 0.8, 0.25))
            func pr(_ q: V3) -> V3 {
                let d = q - mid
                return V3(Float(W) / 2 + simd_dot(d, right) * px, Float(H) / 2 - simd_dot(d, up) * px, -simd_dot(d, look))
            }
            var i = 0
            while i + 2 < idx.count {
                let ia = Int(idx[i]), A = P[ia], B = P[Int(idx[i + 1])], D = P[Int(idx[i + 2])]
                i += 3
                let a = pr(A), b = pr(B), c = pr(D), ar = (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
                if abs(ar) < 1e-6 { continue }
                let nn = simd_normalize(simd_cross(B - A, D - A)), lit = C(ia) * (0.45 + 0.55 * abs(simd_dot(nn, sun)))
                let x1 = max(0, Int(min(a.x, b.x, c.x))), x2 = min(W - 1, Int(max(a.x, b.x, c.x)) + 1),
                    y1 = max(0, Int(min(a.y, b.y, c.y))), y2 = min(H - 1, Int(max(a.y, b.y, c.y)) + 1)
                if x1 > x2 || y1 > y2 { continue }
                for y in y1...y2 {
                    for x in x1...x2 {
                        let X = Float(x) + 0.5, Y = Float(y) + 0.5, u = ((b.x - X) * (c.y - Y) - (b.y - Y) * (c.x - X)) / ar,
                            v = ((c.x - X) * (a.y - Y) - (c.y - Y) * (a.x - X)) / ar, w = 1 - u - v
                        if u < 0 || v < 0 || w < 0 { continue }
                        let z = a.z * u + b.z * v + c.z * w, o = (y0 + y) * W * n + x0 + x
                        if z < dep[o] {
                            dep[o] = z
                            for q in 0..<3 { img[o * 4 + q] = UInt8(clampf(lit[q].squareRoot(), 0, 1) * 255) }
                        }
                    }
                }
            }
        }
        func part(_ q: CarDoor.Part) -> ([V3], [V3]) {
            (
                q.v.map { V3($0.px, $0.py, $0.pz) },
                q.v.map { v in
                    v.aux & 256 != 0
                        ? V3(0.45, 0.10, 0.08)
                        : {
                            let c = V3(Float(v.c & 255), Float(v.c >> 8 & 255), Float(v.c >> 16 & 255)) / 255
                            return c * c + V3(0.02, 0.02, 0.02)
                        }()
                }
            )
        }
        let rest = part(c.0), dr = part(c.1)
        b.node.simdPosition = V3(p.hip.x, p.floor, p.hip.z)
        var q = Body.Saddle(), swing = Spring(), t: Float = -0.12, seat = shot0,
            ch = Change(
                from: shot0, dur: long, leg: sd > 0 ? 1 : 0, duck: 0.95, side: sd, slide: slide, sill: c.4, lid: Change.lid(k), crown: crown
            )
        let every: Float = 0.13
        var old: [simd_quatf]? = nil, oldH = V3(0, 0, 0), worst: (Float, String, Float) = (0, "", 0), jump: (Float, Float) = (0, 0),
            roof: (Float, Float) = (-9, 0)
        var next: Float = -0.12, col = 0
        if !inward {
            for _ in 0..<30 { b.ride(p, &q, steer: 0, speed: 0, near: true, dt) }
            seat = {
                let m = b.rig.shot(I, b.node.simdPosition, S)
                return m
            }()
            b.node.simdPosition = .zero
            f.node.simdPosition = stand
            f.node.simdOrientation = simd_quatf(angle: 0, axis: V3(0, 1, 0))
            b.settle()
            b.turnTo = Change(
                from: seat, dur: long, leg: sd > 0 ? 0 : 1, duck: 0.85, out: true, side: sd, slide: slide, sill: c.4, lid: Change.lid(k),
                crown: crown)
        }
        while col < n {
            t += dt
            swing.pull(t < (inward ? 0.68 : (sd < 0 ? 1.4 : 0.95)) && (inward || sd > 0 || t > 0.40) ? 1.05 : 0, 15, 0.85, dt)
            if inward {
                ch.t = max(t, 0)
                b.ride(p, &q, steer: 0, speed: 0, near: true, change: ch.over ? nil : ch, dt)
            } else {
                f.apply(.idle(0), dt)
            }
            let at0 = inward ? b.node.simdPosition : f.node.simdPosition, Q0 = inward ? I : f.node.simdOrientation,
                now = b.rig.shot(Q0, at0, S)
            if t > 0, let o = old {
                for i in now.q.indices {
                    let a = 2 * acos(min(1, abs(simd_dot(now.q[i].vector, o[i].vector)))) * 57.3
                    if a > worst.0 { worst = (a, b.rig.bones[i].name, t) }
                    if a > 40, ProcessInfo.processInfo.environment["WHY"] != nil {
                        log(String(format: "%.2f %@ %.0f", t, b.rig.bones[i].name, a))
                    }
                }
                let h = simd_distance(now.hip, oldH) * 100
                if h > jump.0 { jump = (h, t) }
                if ProcessInfo.processInfo.environment["HIP"] != nil {
                    log(String(format: "%.2f hip %.3f %.3f %.3f  step %.1f", t, now.hip.x, now.hip.y, now.hip.z, h))
                }
                if let R = Headroom.roof(k), let cr = b.stand?.out.crown {
                    for x in cr {
                        let w = at0 + Q0.act(b.rig.at(b.headBone, x) * S)
                        if abs(w.x) < hw - 0.22 {
                            let e = w.y - R(w)
                            if e > roof.0 { roof = (e, t) }
                        }
                    }
                }
            }
            old = now.q
            oldH = now.hip
            if t >= next {
                next += every
                let R = simd_quatf(angle: -swing.x * sd, axis: V3(0, 1, 0))
                for row in 0..<2 {
                    draw(col, row, rest.0, c.0.o, { rest.1[$0] })
                    draw(col, row, dr.0.map { c.2 + R.act($0) }, c.1.o, { dr.1[$0] })
                    if let s = Fitting.skin(b.node, lod: 1) {
                        let at = inward ? b.node.simdPosition : f.node.simdPosition, Q = inward ? I : f.node.simdOrientation
                        draw(
                            col, row, s.p.map { at + Q.act($0 * S) }, s.idx,
                            { j in s.kind[j] == 1 ? V3(0.7, 0.4, 0.3) : (s.p[j].y < 0 ? V3(0.1, 0.1, 0.1) : V3(0.12, 0.16, 0.30)) })
                    }
                }
                col += 1
            }
        }
        img.withUnsafeMutableBytes { m in
            if let c = CGContext(
                data: m.baseAddress, width: W * n, height: H * 2, bitsPerComponent: 8, bytesPerRow: W * n * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue), let i = c.makeImage(),
                let d = NSBitmapImageRep(cgImage: i).representation(using: .jpeg, properties: [.compressionFactor: 0.9])
            {
                try? d.write(to: URL(fileURLWithPath: out + "/door_\(name).jpg"))
            }
        }
        log(
            String(
                format:
                    "%-16@ fastest turn in one picture %.0f deg (%@ @%.2f) | hips %.1f cm in one picture @%.2f | head over the lining %.1f cm @%.2f",
                name, worst.0, worst.1, worst.2, jump.0, jump.1, roof.0 * 100, roof.1))
    }

    /// what sixty people near the camera cost: walking, standing, some running, on a kerb now and then
    static func cost() {
        Floor.ground = { _ in 0 }
        Floor.high = { p in p.x.truncatingRemainder(dividingBy: 9) > 6 ? 0.16 : 0 }
        Swing.gust = V3(0, 0, 0)
        Visage.eye = V3(0, 1.6, 0)
        let looks: [Look] = (0..<60).map { i in
            var l = Look.zelie
            l.who = Crowd.everyone[i % Crowd.everyone.count]
            l.person = l.who!.body
            return l
        }
        Figure.prepare(looks)
        let F = looks.map { Figure($0) }
        var pos = (0..<60).map { V2(Float($0 % 10) * 2.2 - 10, Float($0 / 10) * 2.2 - 6) }
        let dt: Float = 1 / 60
        func tick(_ i: Int, _ n: Int) {
            let f = F[i], v: Float = i % 5 == 0 ? 0 : (i % 11 == 0 ? 5 : 1.1 + Float(i % 7) * 0.08), h = Float(i) * 0.7
            pos[i] += headingVec(h) * v * dt
            if len(pos[i]) > 14 { pos[i] = -pos[i] * 0.95 }
            f.node.simdPosition = v3(pos[i], Floor.high(pos[i]))
            f.node.simdOrientation = simd_quatf(angle: h, axis: V3(0, 1, 0))
            f.speed = v
            f.phase += dt * Pose.cadence(v)
            f.apply(v > 0.2 ? .move(f.phase, Pose.runs(v), Pose.amp(v)) : .idle(Float(n) * dt + Float(i)), dt, rate: 13)
        }
        for n in 0..<120 { for i in 0..<60 { tick(i, n) } }
        let n = 600
        let t0 = CACurrentMediaTime()
        for k in 0..<n { for i in 0..<60 { tick(i, k) } }
        let serial = (CACurrentMediaTime() - t0) / Double(n) * 1000
        let t1 = CACurrentMediaTime()
        pos.withUnsafeMutableBufferPointer { _ in }
        for k in 0..<n {
            DispatchQueue.concurrentPerform(iterations: 10) { j in
                for i in (j * 6)..<(j * 6 + 6) {
                    let f = F[i], v = f.speed
                    f.phase += dt * Pose.cadence(v)
                    f.node.simdPosition += v3(headingVec(Float(i) * 0.7) * v * dt, 0) * (k / 60 % 2 == 0 ? 1 : 1)
                    f.apply(v > 0.2 ? .move(f.phase, Pose.runs(v), Pose.amp(v)) : .idle(Float(k) * dt + Float(i)), dt, rate: 13)
                }
            }
        }
        log(
            String(
                format: "60 people near: %.3f ms one after the other, %.3f ms side by side, %.1f us each", serial,
                (CACurrentMediaTime() - t1) / Double(n) * 1000, serial / 60 * 1000))
    }

    /// lowest points of both shoes in the resting body: heel, ball inside and outside, tip
    struct Sole { var v: V3, b: SIMD4<Int>, w: V4 }
    static func soles(_ n: Node) -> [[Sole]] {
        guard let g = n.geometry, let rig = n.rig, let sk = g.skin else { return [[], []] }
        let v = (g.vb.contents() + g.vo).assumingMemoryBound(to: PV.self),
            b = (sk.0.contents() + sk.1).bindMemory(to: UInt8.self, capacity: g.vn * 8)
        var out: [[Sole]] = []
        for side in ["L", "R"] {
            let f = Set(["Foot", "Toe0", "Toe0Nub"].compactMap { rig.index("Bip01 \(side) \($0)") })
            var c: [Sole] = []
            for i in 0..<g.vn {
                let j = SIMD4(Int(b[i * 8]), Int(b[i * 8 + 1]), Int(b[i * 8 + 2]), Int(b[i * 8 + 3])),
                    k = V4(Float(b[i * 8 + 4]), Float(b[i * 8 + 5]), Float(b[i * 8 + 6]), Float(b[i * 8 + 7])) / 255
                var top = 0
                for q in 1..<4 where k[q] > k[top] { top = q }
                if f.contains(j[top]) { c.append(Sole(v: V3(v[i].px, v[i].py, v[i].pz), b: j, w: k)) }
            }
            let low = c.map(\.v.y).min() ?? 0, l = c.filter { $0.v.y < low + 0.025 }
            guard let heel = l.min(by: { $0.v.z < $1.v.z }), let tip = l.max(by: { $0.v.z < $1.v.z }) else {
                out.append([])
                continue
            }
            let bz = rig.pivot[rig.index("Bip01 \(side) Toe0")!].z, ball = l.filter { abs($0.v.z - bz) < 0.03 }
            out.append([heel, ball.min { $0.v.x < $1.v.x } ?? tip, ball.max { $0.v.x < $1.v.x } ?? tip, tip])
        }
        return out
    }
    static func place(_ s: Sole, _ rig: Rig) -> V3 {
        var p = V4(0, 0, 0, 0)
        for q in 0..<4 { p += rig.palette[s.b[q]] * V4(s.v, 1) * s.w[q] }
        return V3(p.x, p.y, p.z)
    }

    /// what the feet do in every recorded walk
    static func clips(_ only: [String]) {
        let s = Scans.shared!
        for (who, p) in [(Crowd.zelie, "f_"), (Crowd.cop, "m_")] {
            guard let b = Body(who), let L = b.limbs else { continue }
            let g = b.rig, S = soles(b.node)
            for i in 0..<2 {
                let l = L.legs[i]
                log(
                    "\(who.name) foot \(i): ankle \(g.pivot[l.foot]) toe \(g.pivot[l.toe]) thigh \(g.pivot[l.thigh]) a \(l.a) b \(l.b) root \(g.t[0]) sole "
                        + S[i].map { String(format: "(%.3f %.3f %.3f)", $0.v.x, $0.v.y, $0.v.z) }.joined(separator: " "))
            }
            for n in [
                "walk_stroll_01", "walk_neutral", "walk_neutral_01", "walk_fast_01", "run_neutral", "walk_start", "walk_stop",
                "idle_neutral_01"
            ] where only.isEmpty || only.contains(n) {
                guard let c = s.clip(p + n) else { continue }
                let N = min(c.frames, 60)
                log("== \(p + n) length \(c.length) travel \(c.travel) root0 \(c.root[0])")
                for f in 0..<N {
                    g.layers = []
                    g.extra = [:]
                    g.face = []
                    g.add(c, time: Float(f) / c.fps, weight: 1, share: 1, rate: 1)
                    g.solve()
                    var o = String(format: "%2d %.3f hip %.3f", f, Float(f) / Float(c.frames - 1), g.spot(0).y)
                    let go = c.travel * (Float(f) / Float(c.frames - 1))
                    for i in 0..<2 {
                        let l = L.legs[i], A = g.spot(l.foot), q = g.turn(l.foot), fw = q.act(V3(0, 0, 1)), h = place(S[i][0], g),
                            t1 = place(S[i][1], g), t2 = place(S[i][2], g), tt = place(S[i][3], g)
                        o += String(
                            format: " | z %+.3f x %+.3f y %.3f th %+5.1f yaw %+5.1f heel %+.3f ball %+.3f tip %+.3f wz %+.3f", A.z, A.x,
                            A.y, asin(fw.y) * 57.3, atan2(fw.x, fw.z) * 57.3, h.y, (t1.y + t2.y) / 2, tt.y, A.z + go.z)
                    }
                    log(o)
                }
            }
        }
    }

    /// knees, hips and pelvis of every recorded walk, twelve moments of a stride from the left heel on
    static func joints() {
        let s = Scans.shared!
        for who in [Crowd.zelie, Crowd.cop] {
            guard let b = Body(who), let L = b.limbs else { continue }
            let g = b.rig
            for w in [1, 0].flatMap({ Gait(who, Outline(), { s.clip($0) }, $0)?.ways ?? [] }) {
                log("== \(w.clip.name) speed \(w.clip.speed)")
                var z: [[Float]] = [[], []], kn: [[Float]] = [[], []]
                for k in 0..<240 {
                    g.layers = []
                    g.extra = [:]
                    g.face = []
                    let u = w.at(Float(k) / 240)
                    g.add(w.clip, time: u * w.clip.length, weight: 1, share: 1, rate: 1)
                    g.solve()
                    for i in 0..<2 {
                        let l = L.legs[i], h = g.spot(l.thigh), n = g.spot(l.calf), a = g.spot(l.foot)
                        z[i].append(a.z - h.z)
                        kn[i].append(acos(simd_dot(simd_normalize(n - h), simd_normalize(a - n))) * 57.3)
                    }
                }
                log(
                    "down \(w.down) | "
                        + (0..<2).map { i in
                            let hi = z[i].indices.max { z[i][$0] < z[i][$1] }!, lo = z[i].indices.min { z[i][$0] < z[i][$1] }!,
                                bend = kn[i].indices.max { kn[i][$0] < kn[i][$1] }!
                            return String(
                                format: "%@ front %.3f at %.3f back %.3f at %.3f knee %.0f at %.3f", i == 0 ? "L" : "R", z[i][hi],
                                Float(hi) / 240, z[i][lo], Float(lo) / 240, kn[i][bend], Float(bend) / 240)
                        }.joined(separator: " | "))
                for k in 0..<12 {
                    g.layers = []
                    g.extra = [:]
                    g.face = []
                    let u = w.at(Float(k) / 12)
                    g.add(w.clip, time: u * w.clip.length, weight: 1, share: 1, rate: 1)
                    g.solve()
                    var o = String(format: "%.2f", Float(k) / 12)
                    let pf = g.turn(0).act(V3(0, 0, 1)), h = L.legs.map { g.spot($0.thigh) }
                    o += String(
                        format: " hip %.3f z %.3f yaw %5.1f tilt %5.1f", g.spot(0).y, g.spot(0).z, atan2(pf.x, pf.z) * 57.3,
                        atan2(h[0].y - h[1].y, h[0].x - h[1].x) * 57.3)
                    for l in L.legs {
                        let h = g.spot(l.thigh), n = g.spot(l.calf), a = g.spot(l.foot)
                        o += String(
                            format: " | knee %5.1f thigh %5.1f z %.3f y %.3f",
                            acos(simd_dot(simd_normalize(n - h), simd_normalize(a - n))) * 57.3, atan2(n.z - h.z, h.y - n.y) * 57.3,
                            a.z - h.z, a.y)
                    }
                    log(o)
                }
            }
        }
    }
    /// when each foot is on the ground in every recording, as fractions of its length
    static func contacts() {
        let s = Scans.shared!
        for (who, p) in [(Crowd.zelie, "f_"), (Crowd.cop, "m_")] {
            guard let b = Body(who), let L = b.limbs else { continue }
            let g = b.rig, S = soles(b.node)
            for n in ["walk_stroll_01", "walk_neutral", "walk_neutral_01", "walk_fast_01", "run_neutral"] {
                guard let c = s.clip(p + n) else { continue }
                let N = 240
                var P: [[[V3]]] = [[], []], hip: [Float] = []
                for f in 0..<N {
                    g.layers = []
                    g.extra = [:]
                    g.face = []
                    let u = Float(f) / Float(N)
                    g.add(c, time: u * c.length, weight: 1, share: 1, rate: 1)
                    g.solve()
                    hip.append(g.spot(0).y)
                    for i in 0..<2 { P[i].append(S[i].map { place($0, g) + c.travel * u } + [g.turn(L.legs[i].foot).act(V3(0, 0, 1))]) }
                }
                var o = "\(p + n) hip \(hip.min()!) \(hip.max()!) mean \(hip.reduce(0, +) / Float(N))"
                for i in 0..<2 {
                    let low = P[i].map { min($0[0].y, $0[1].y, $0[2].y, $0[3].y) }, m = low.min()!
                    var on = [Bool]()
                    for f in 0..<N {
                        let a = P[i][f], b = P[i][(f + 1) % N], k = a[4].y > 0.02 ? 0 : 1, w: V3 = f + 1 == N ? c.travel : .zero
                        let v = simd_length((b[k] + w - a[k]) * V3(1, 0, 1)) / (c.length / Float(N))
                        on.append(low[f] < m + 0.035 && v < c.speed * 0.45)
                    }
                    var best = (0, 0)
                    for f in 0..<N where on[f] && !on[(f + N - 1) % N] {
                        var n = 0
                        while n < N && (on[(f + n) % N] || on[(f + n + 1) % N] || on[(f + n + 2) % N]) { n += 1 }
                        if n > best.1 { best = (f, n) }
                    }
                    let mid = P[i][(best.0 + best.1 / 2) % N]
                    o += String(
                        format: " | %@ %.3f..%.3f (%.2f) low %.3f mid heel %.3f ball %.3f", i == 0 ? "L" : "R", Float(best.0) / Float(N),
                        Float(best.0 + best.1) / Float(N), Float(best.1) / Float(N), m, mid[0].y, (mid[1].y + mid[2].y) / 2)
                }
                log(o)
            }
        }
    }

    // MARK: takes
    enum Land {
        case flat, slope, cross, kerb, down, stairs
        func ground(_ p: V2) -> Float {
            switch self {
            case .slope: return max(0, p.y) * 0.16
            case .cross: return p.x * 0.14
            case .stairs: return max(0, min(p.y - 2, 12)) * 0.32
            default: return 0
            }
        }
        func look(_ p: V2) -> (y: Float, n: V3) {
            switch self {
            case .kerb: return (p.y > 1.9 ? 0.16 : 0, V3(0, 1, 0))
            case .down: return (p.y > 1.9 ? 0 : 0.16, V3(0, 1, 0))
            case .stairs:
                if p.y < 2 || p.y > 14 { return (ground(p), V3(0, 1, 0)) }
                return ((floor((p.y - 2) / 0.44) + 1) * 0.44 * 0.32, V3(0, 1, 0))
            default: return (ground(p), V3(0, 1, 0))
            }
        }
    }
    /// what somebody does with the keys: from when to when, which way, how strongly, running or not
    // aim: where the pistol points meanwhile, as a heading
    struct Key { var a: Float, b: Float, d: V2, m: Float = 1, run = false, aim: Float? = nil }
    /// what else happens in a take: the pose asked for `t` seconds after it began, and pushes
    struct Act { var a: Float, b: Float, go: V2 = V2(0, 0), pose: ((Float, Pose) -> Pose)? = nil, shove: V2? = nil }
    static let acts: [String: Act] = [
        "fallback": Act(a: 1, b: 2.5, go: V2(0, -3.5), pose: { t, _ in .fall(t, left: 1.5 - t, back: true) }),
        "fallfront": Act(a: 1, b: 2.5, go: V2(0, 4), pose: { t, _ in .fall(t, left: 1.5 - t, back: false) }),
        "fallkerb": Act(a: 1, b: 2.6, go: V2(0, 5), pose: { t, _ in .fall(t, left: 1.6 - t, back: false) }),
        "fallkerbB": Act(a: 1, b: 2.6, go: V2(0, 5), pose: { t, _ in .fall(t, left: 1.6 - t, back: true) }),
        "fallrun": Act(a: 1.5, b: 3.0, go: V2(0, 5), pose: { t, _ in .fall(t, left: 1.5 - t, back: false) }),
        "punch": Act(a: 1, b: 1.8, pose: { t, p in .blow(p, t * 2.7, left: false) }),
        "punches": Act(a: 1, b: 2.4, pose: { t, p in t < 0.45 ? .blow(p, t * 2.7, left: false) : .blow(p, (t - 0.45) * 2.7, left: true) }),
        "aim": Act(a: 1, b: 2.2, pose: { _, p in .sight(p, 0.05) }),
        "shovefront": Act(a: 1, b: 2, shove: V2(0, -1.5)), "shoveside": Act(a: 1, b: 2, shove: V2(1.2, 0)),
        "shoveback": Act(a: 1, b: 2, shove: V2(0, 1.5))
    ]
    static let jumps: [String: [Float]] = ["jump": [1.0], "jumprun": [1.8], "jumpsprint": [2.6]]
    struct Take {
        var name: String, secs: Float, land = Land.flat, keys: [Key], from: Float = 0, to: Float = 0, view: Float = 1.45, frames = 10,
            passer: Float? = nil
    }  // from..to: what the strip shows; view: where the camera is, as an angle from the front
    static let N = V2(0, 1), E = V2(1, 0), Zp = V2(0, -1)
    static let all: [Take] = calm + sharp
    static let calm: [Take] = [
        Take(name: "start", secs: 3, keys: [Key(a: 1, b: 3, d: N)], from: 0.95, to: 1.75, frames: 13),
        Take(name: "startwalk", secs: 4, keys: [Key(a: 1, b: 4, d: N, m: 0.36)], from: 0.95, to: 2.2, frames: 13),
        Take(name: "startside", secs: 3, keys: [Key(a: 1, b: 3, d: E)], from: 0.95, to: 1.75, view: 0.4, frames: 13),
        Take(name: "startback", secs: 3, keys: [Key(a: 1, b: 3, d: Zp)], from: 0.95, to: 1.95, view: 1.2, frames: 13),
        Take(name: "stop", secs: 4.5, keys: [Key(a: 0.8, b: 2.6, d: N)], from: 2.5, to: 3.6, frames: 13),
        Take(name: "stopwalk", secs: 5, keys: [Key(a: 0.8, b: 3, d: N, m: 0.36)], from: 2.9, to: 4.0, frames: 13),
        Take(name: "sprintstop", secs: 6, keys: [Key(a: 0.8, b: 3.6, d: N, run: true)], from: 3.5, to: 4.7, frames: 13),
        Take(
            name: "turn90", secs: 4, keys: [Key(a: 0.8, b: 2.4, d: N), Key(a: 2.4, b: 4, d: E)], from: 2.3, to: 3.3, view: 0.3, frames: 13),
        Take(name: "reverse", secs: 4.5, keys: [Key(a: 0.8, b: 2.4, d: N), Key(a: 2.4, b: 4.5, d: Zp)], from: 2.3, to: 3.4, frames: 13),
        Take(
            name: "sprintreverse", secs: 6, keys: [Key(a: 0.8, b: 3.6, d: N, run: true), Key(a: 3.6, b: 6, d: Zp, run: true)], from: 3.5,
            to: 5.0, frames: 13),
        Take(name: "walk", secs: 6, keys: [Key(a: 0.5, b: 6, d: N, m: 0.36)], from: 3, to: 4.1, frames: 12),
        Take(name: "jog", secs: 5, keys: [Key(a: 0.5, b: 5, d: N)], from: 3, to: 3.72, frames: 12),
        Take(name: "sprint", secs: 7, keys: [Key(a: 0.5, b: 7, d: N, run: true)], from: 5, to: 5.56, frames: 12),
        Take(
            name: "speeds", secs: 9,
            keys: (0..<16).map { i in Key(a: 0.5 + Float(i) * 0.5, b: 1 + Float(i) * 0.5, d: N, m: 0.15 + Float(i) / 15 * 0.85, run: i > 9)
            }, from: 1, to: 8.9, frames: 14),
        Take(name: "kerbup", secs: 4, land: .kerb, keys: [Key(a: 0.4, b: 4, d: N, m: 0.36)], from: 1.3, to: 2.6, frames: 13),
        Take(name: "kerbdown", secs: 4, land: .down, keys: [Key(a: 0.4, b: 4, d: N, m: 0.36)], from: 1.3, to: 2.6, frames: 13),
        Take(name: "kerbjog", secs: 3, land: .kerb, keys: [Key(a: 0.4, b: 3, d: N)], from: 0.7, to: 1.4, frames: 13),
        Take(name: "slope", secs: 5, land: .slope, keys: [Key(a: 0.4, b: 5, d: N, m: 0.36)], from: 3, to: 4.1, frames: 12),
        Take(name: "cross", secs: 5, land: .cross, keys: [Key(a: 0.4, b: 5, d: N, m: 0.36)], from: 3, to: 4.1, view: 0.2, frames: 12),
        Take(name: "stairs", secs: 9, land: .stairs, keys: [Key(a: 0.4, b: 9, d: N, m: 0.36)], from: 3, to: 4.4, frames: 13),
        Take(name: "stairsjog", secs: 5, land: .stairs, keys: [Key(a: 0.4, b: 5, d: N)], from: 1.4, to: 2.2, frames: 13),
        Take(name: "jump", secs: 3, keys: [], from: 0.95, to: 2.1, frames: 13),
        Take(name: "jumprun", secs: 4, keys: [Key(a: 0.5, b: 4, d: N)], from: 1.75, to: 2.75, frames: 13),
        Take(name: "jumpsprint", secs: 4.5, keys: [Key(a: 0.5, b: 4.5, d: N, run: true)], from: 2.55, to: 3.6, frames: 13),
        Take(name: "fallkerb", secs: 4, land: .kerb, keys: [], from: 1.6, to: 3.4, frames: 16),
        Take(name: "fallkerbB", secs: 4, land: .kerb, keys: [], from: 1.6, to: 3.4, frames: 16),
        Take(name: "fallback", secs: 4, keys: [], from: 0.95, to: 2.95, frames: 16),
        Take(name: "fallfront", secs: 4, keys: [], from: 0.95, to: 2.95, frames: 16),
        Take(name: "fallrun", secs: 5, keys: [Key(a: 0.5, b: 1.5, d: N)], from: 1.45, to: 3.45, frames: 16),
        Take(name: "punch", secs: 3, keys: [], from: 0.98, to: 2.0, view: 0.5, frames: 13),
        Take(name: "punches", secs: 3, keys: [], from: 0.98, to: 1.95, view: 0.5, frames: 13),
        Take(name: "aim", secs: 3.5, keys: [], from: 0.98, to: 2.5, view: 0.7, frames: 13),
        Take(name: "shovefront", secs: 3, keys: [], from: 0.98, to: 1.9, frames: 13),
        Take(name: "shoveside", secs: 3, keys: [], from: 0.98, to: 1.9, view: 0.1, frames: 13),
        Take(name: "shoveback", secs: 3, keys: [], from: 0.98, to: 1.9, frames: 13),
        Take(name: "tired", secs: 14, keys: [Key(a: 0.5, b: 10, d: N, run: true)], from: 9.8, to: 13.5, frames: 13),
        Take(name: "rain", secs: 5, keys: [Key(a: 0.5, b: 5, d: N, m: 0.36)], from: 3, to: 4.1, frames: 12),
        Take(
            name: "circle", secs: 5,
            keys: (0..<36).map { i in Key(a: 1 + Float(i) / 9, b: 1 + Float(i + 1) / 9, d: headingVec(Float(i) * 0.19)) }, from: 2.5,
            to: 3.3, view: 0.1, frames: 12),
        Take(
            name: "taps", secs: 5,
            keys: [Key(a: 1, b: 1.1, d: N), Key(a: 2, b: 2.15, d: E), Key(a: 3, b: 3.08, d: Zp), Key(a: 3.5, b: 3.7, d: N)], from: 0.95,
            to: 2.6, frames: 13)
    ]
    /// aiming while walking, and quick changes of mind
    static let sharp: [Take] = {
        func aimed(_ n: String, _ d: [(Float, V2)], _ to: Float, _ v: Float, _ f: Int = 13) -> Take {
            var k = [Key(a: 0.5, b: d[0].0, d: .zero, aim: 0)]
            for i in d.indices { k.append(Key(a: d[i].0, b: i + 1 < d.count ? d[i + 1].0 : to, d: d[i].1, aim: 0)) }
            return Take(name: n, secs: to + 1, keys: k, from: 0.95, to: min(to, 2.4), view: v, frames: f)
        }
        func swap(_ n: String, _ w: Float, _ a: V2, _ b: V2, _ aim: Float?) -> Take {
            var k: [Key] = []
            for i in 0..<Int(5.95 / w) {
                let x = Float(i)
                k.append(Key(a: x * w, b: (x + 1) * w, d: i % 2 == 0 ? a : b, aim: aim))
            }
            return Take(name: n, secs: 6, keys: k, from: 2, to: 3.2, view: 0.4, frames: 13)
        }
        func round(_ n: String, _ deg: Float, _ m: Float) -> Take {
            let w: Float = deg * .pi / 180 / 60
            var k: [Key] = []
            for i in 0..<360 {
                let x = Float(i)
                k.append(Key(a: x / 60, b: (x + 1) / 60, d: headingVec(x * w), m: m))
            }
            return Take(name: n, secs: 6, keys: k, from: 3, to: 4.2, view: 0.4, frames: 13)
        }
        let W = V2(0, 1), D = V2(1, 0), A = V2(-1, 0), Z = V2(0, 0), SD: V2 = norm(V2(1, -1)), WD: V2 = norm(V2(1, 1)),
            WA: V2 = norm(V2(-1, 1)), turns: [(Float, V2)] = [(0.6, W), (1.5, A), (2.7, Zp), (3.9, SD), (5, Z)]
        var all = aimed("aimall", turns, 6, 0.7, 14)
        all.to = 5.5
        var l: [Take] = [
            aimed("aimside", [(1, D), (3, Z)], 3.6, 0.4), aimed("aimleft", [(1, A), (3, Z)], 3.6, 0.4),
            aimed("aimback", [(1, Zp), (3, Z)], 3.6, 1.45), all
        ]
        l += [swap("aimsway", 0.35, D, A, 0), swap("adad", 0.35, D, A, nil), swap("zigzag", 0.25, WD, WA, nil)]
        let F = V2(0, 1)
        l.append(
            Take(
                name: "aimrun", secs: 7,
                keys: [
                    Key(a: 0.5, b: 0.8, d: F), Key(a: 0.8, b: 2, d: F, aim: 0), Key(a: 2, b: 3.2, d: A, aim: 0),
                    Key(a: 3.2, b: 4.4, d: -F, aim: 0), Key(a: 4.4, b: 5.5, d: V2(D.x, -1), aim: 0), Key(a: 5.5, b: 6.5, d: .zero, aim: 0)
                ], from: 0.75, to: 1.5, view: 1.45, frames: 13))
        l += [round("spot", 400, 0.2), round("circlewalk", 100, 0.36), nervous(77), nervous(154), nervous(231)]
        return l
    }()
    /// somebody who does not know where to go: up to two keys at once, changed three to twenty times a second
    static func nervous(_ seed: UInt64) -> Take {
        var r = RNG(seed), t: Float = 0, down: [Int] = [], k: [Key] = []
        while t < 14 {
            let q = r.i(4)
            if let i = down.firstIndex(of: q) { down.remove(at: i) } else { down.append(q) }
            if down.count > 2 { down.removeFirst() }
            let run = r.chance(0.3), n = t + r.r(0.05, 0.30),
                d = down.reduce(V2(0, 0)) { $0 + [V2(0, 1), V2(-1, 0), V2(0, -1), V2(1, 0)][$1] }
            k.append(Key(a: t, b: n, d: len(d) > 0.1 ? norm(d) : .zero, run: run))
            t = n
        }
        return Take(name: "nerves\(seed / 77)", secs: 14, keys: k, from: 6.4, to: 7.6, view: 0.4, frames: 13)
    }

    /// drives one person through a take and measures every sixtieth of a second
    static func takes(_ only: [String], draw: [String]) {
        let who = ProcessInfo.processInfo.environment["WHO"] ?? "zelie",
            look: Look =
                who == "zelie"
                ? .zelie
                : (who == "cop"
                    ? .cop
                    : {
                        var l = Look.zelie
                        l.who = Crowd.everyone[Int(who) ?? 0]
                        l.person = l.who!.body
                        return l
                    }())
        Figure.prepare([look])
        Swing.gust = V3(0, 0, 0)
        log("take            slip worst/mean cm | under  over cm | hip cm | jerk deg/s at bone | jerks | first move  turn | steps  top")
        for t in all where only.isEmpty || only.contains(t.name) || only.contains("all") { run(t, look, !draw.isEmpty) }
    }
    static func run(_ t: Take, _ look: Look, _ draw: Bool) {
        Floor.ground = { t.land.ground($0) }
        Floor.high = { t.land.look($0).y }
        let f = Figure(look)
        guard let b = f.scan, let L = b.limbs else { return SelfTest.check(false, "no body for the movement test") }
        let S = f.tall, dt: Float = 1 / 60, sole = soles(b.node)
        var D = Drive(), pos = V2(0, 0), y = t.land.look(.zero).y, shots: [(Fitting.Skin, V3, Float, Float)] = [], phase: Float = 0,
            vy: Float = 0, air = false
        f.node.simdPosition = v3(pos, y)
        b.settle()
        let watch = [
            "Pelvis", "Spine2", "Head", "L Thigh", "L Calf", "L Foot", "R Thigh", "R Calf", "R Foot", "L UpperArm", "L Forearm", "L Hand",
            "R UpperArm", "R Forearm", "R Hand"
        ].map { ($0, b.rig.index("Bip01 " + $0)!) }
        var oldR: [simd_quatf]? = nil, oldW: [V3]? = nil, jerk: (Float, String, Float) = (0, "", 0), jerks = 0, slips: [Float] = [],
            cur: [(V3, Float)?] = [nil, nil], under: Float = 0, over: Float = 0, hip: Float = 0, first: Float? = nil, before: [V3]? = nil,
            steps = 0, oldP: [[V3]]? = nil, top: Float = 0, turned: Float? = nil, trace = "", height: (Float, Float) = (9, -9),
            spread: Float = 0, cross = (9 as Float, 0, 0), flips = 0, oldH: [simd_quatf]? = nil
        let hands = ["L Forearm", "L Hand", "R Forearm", "R Hand"].map { b.rig.index("Bip01 " + $0)! }
        let trail = ProcessInfo.processInfo.environment["TRACE"] == t.name
        let every = t.frames > 1 ? (t.to - t.from) / Float(t.frames - 1) : 1
        var next = t.from
        for i in 0..<Int(t.secs * 60) {
            let T = Float(i) * dt, k = t.keys.first { T >= $0.a - 1e-4 && T < $0.b - 1e-4 }, d = k?.d ?? .zero, m = k?.m ?? 0
            if let a = acts[t.name], a.pose != nil, simd_length(a.go) > 0, T >= a.a, T < a.b {
                D.place(D.heading, a.go * exp(-3 * (T - a.a)))
                pos += D.v * dt
            } else {
                D.step(d * m, top: k?.aim != nil ? 1.7 : (k?.run == true ? 7.4 : 3.9), face: k?.aim, ground: !air, dt)
                pos += D.v * dt
            }
            Motion.rain = t.name == "rain" ? 1 : 0
            let sp = len(D.v), here = t.land.look(pos).y
            if jumps[t.name]?.contains(where: { abs($0 - T) < dt * 0.5 }) == true {
                vy = 5.4
                air = true
            }
            if air {
                vy -= 15 * dt
                y += vy * dt
                if y <= here {
                    y = here
                    air = false
                    vy = 0
                }
            } else {
                y = damp(y, here, 10, dt)
            }
            b.motion?.fly = air ? (vy, y - here) : nil
            phase += dt * Pose.cadence(sp)
            top = max(top, sp)
            f.node.simdPosition = v3(pos, y)
            f.node.simdOrientation = simd_quatf(angle: D.heading, axis: V3(0, 1, 0))
            Visage.eye = v3(pos, y + 1.5) + V3(3, 0, 0)
            f.speed = sp
            if let m = b.motion { m.told = D }
            let act = acts[t.name], on = act != nil && T >= act!.a - 1e-4 && T < act!.b,
                base: Pose = sp < 0.4 && D.wants == nil && !air ? .idle(T) : .move(phase, Pose.runs(sp), Pose.amp(sp))
            if on, let p = act?.shove, abs(T - act!.a) < dt * 0.5 { b.motion?.shove(p) }
            if on, act?.pose != nil, simd_length(act!.go) > 0 { f.speed = 0 }
            let play = k?.aim != nil ? .sight(base, 0.05) : (on && act?.pose != nil ? act!.pose!(T - act!.a, base) : base)
            f.apply(play, dt, rate: on && act?.pose != nil ? 40 : 15)
            if b.bed.away != .zero {
                pos += V2(b.bed.away.x, b.bed.away.z)
                b.bed.away = .zero
            }
            // measured on the shoes as they are drawn
            func world(_ p: V3) -> V3 { f.node.simdPosition + f.node.simdOrientation.act(p * S) }
            let P = sole.map { $0.map { world(place($0, b.rig)) } }
            var line = String(format: "%.3f v %.2f h %.2f hip %.3f", T, sp, D.heading, world(b.rig.spot(0)).y)
            for q in 0..<2 where P[q].count == 4 {
                let h = P[q].map { $0.y - t.land.look(V2($0.x, $0.z)).y }, low = h.indices.min { h[$0] < h[$1] }!
                line += String(format: " | z %.3f x %.3f low %.3f/%d heel %.3f tip %.3f", P[q][0].z, P[q][0].x, h[low], low, h[0], h[3])
                let edge = t.land == .kerb || t.land == .down || t.land == .stairs
                let down = b.motion?.s[q].way == .plant && !air
                if i > 30 && down {
                    if !edge { under = min(under, h[low]) }
                    over = max(over, edge ? 0 : h[low])
                }
                if down {
                    if let o = oldP, i > 2 {
                        let hits = (0..<4).filter { h[$0] < 0.02 && o[q][$0].y - t.land.look(V2(o[q][$0].x, o[q][$0].z)).y < 0.02 },
                            s =
                                hits.map { n -> Float in
                                    let m = o[q][n] - P[q][n]
                                    return simd_length(V2(m.x, m.z))
                                }.min() ?? 0
                        if ProcessInfo.processInfo.environment["SLIP"] == t.name, s > 0.002 {
                            log(
                                String(
                                    format: "%.3f foot %d %.1f cm  c %.2f up %.2f w %.2f yaw %.2f heading %.2f v %.2f", T, q, s * 100,
                                    b.motion!.s[q].c, b.motion!.s[q].up, b.motion!.s[q].w, b.motion!.s[q].yaw, D.heading, sp))
                        }
                        if cur[q] == nil { cur[q] = (P[q][low], 0) } else { cur[q]!.1 += s }
                    }
                } else if let c = cur[q] {
                    slips.append(c.1)
                    cur[q] = nil
                    steps += 1
                }
            }
            oldP = P
            let H = world(b.rig.spot(0))
            hip = max(hip, simd_length(V2(H.x, H.z) - pos))
            if i > 30 { height = (min(height.0, H.y - here), max(height.1, H.y - here)) }
            // how far a standing foot is from the hips, how close the shins come, and arms that turn over within one picture
            for q in 0..<2 where i > 30 && !air && b.motion?.s[q].way == .plant && f.speed > 0 {
                let a = world(b.rig.spot(L.legs[q].foot)) - H
                spread = max(spread, simd_length(V2(a.x, a.z)))
            }
            if i > 5 {
                let e = L.legs.map { (b.rig.spot($0.calf), b.rig.spot($0.foot)) }, c = min(Limbs.apart(e[0].0, e[0].1, e[1].0, e[1].1), 9)
                cross = (min(cross.0, c), cross.1 + (c < 0.06 ? 1 : 0), cross.2 + 1)
                if c < 0.06, ProcessInfo.processInfo.environment["SHIN"] == t.name {
                    let z = L.legs.map { b.rig.spot($0.foot) }, kn = L.legs.map { b.rig.spot($0.calf) }
                    log(
                        String(
                            format:
                                "C %.3f %.1f cm %@ %@ ankles %.2f %.2f / %.2f %.2f knees %.2f %.2f / %.2f %.2f rate %.1f v %.1f c %.2f %.2f",
                            T, c * 100, "\(b.motion!.s[0].way)", "\(b.motion!.s[1].way)", z[0].x, z[0].z, z[1].x, z[1].z, kn[0].x, kn[0].z,
                            kn[1].x, kn[1].z, D.rate, sp, b.motion!.s[0].c, b.motion!.s[1].c))
                }
            }
            if ProcessInfo.processInfo.environment["FALL"] == t.name, T >= 0.95 {
                func at(_ i: Int) -> String {
                    let w = world(b.rig.spot(i))
                    return String(format: "%.3f %.3f %.3f", w.x, w.y - Floor.high(V2(w.x, w.z)), w.z)
                }
                log(
                    String(format: "F %.3f hip %.3f %.3f y %.3f", T, H.y, H.z, y) + " | "
                        + (L.legs.map { at($0.calf) + " " + at($0.foot) + " " + at($0.toe) } + L.arms.map { at($0.hand) }).joined(
                            separator: " | ") + " | " + at(b.headBone))
            }
            let HQ = hands.map { b.rig.turn($0) }
            if let o = oldH, i > 5 {
                if ProcessInfo.processInfo.environment["FLIP"] == t.name {
                    for (n, (a, c)) in zip(HQ, o).enumerated() {
                        let d = 2 * acos(min(1, abs(simd_dot(a.vector, c.vector)))) * 57.3
                        if d > 35 {
                            let ar = L.arms[n / 2], e = b.rig.spot(ar.fore), u = b.rig.spot(ar.upper), h = b.rig.spot(ar.hand)
                            log(
                                String(
                                    format:
                                        "Q %.3f %@ %.0f deg  bend %.0f  upper(%.2f %.2f %.2f) fore(%.2f %.2f %.2f) on %.2f v %.1f %@ busy",
                                    T, ["LF", "LH", "RF", "RH"][n], d, acos(simd_dot(simd_normalize(e - u), simd_normalize(h - e))) * 57.3,
                                    e.x - u.x, e.y - u.y, e.z - u.z, h.x - e.x, h.y - e.y, h.z - e.z, b.stand!.on, sp, b.stance))
                        }
                    }
                }
                for (a, c) in zip(HQ, o) where 2 * acos(min(1, abs(simd_dot(a.vector, c.vector)))) > 1 { flips += 1 }
            }
            oldH = HQ
            let R = watch.map { b.rig.turn($0.1) }
            if let o = oldR {
                let W = zip(R, o).map { a, b -> V3 in
                    var q = a * b.inverse
                    if q.real < 0 { q = simd_quatf(vector: -q.vector) }
                    let s = simd_length(q.imag)
                    return s < 1e-6 ? .zero : q.imag / s * (2 * atan2(s, q.real) / dt * 57.3)
                }
                if let w = oldW, i > 40 {
                    for (n, x) in W.enumerated() {
                        let j = simd_length(x - w[n])
                        if j > 400 {
                            jerks += 1
                            if ProcessInfo.processInfo.environment["JERK"] == t.name {
                                log(String(format: "%.2f %@ %.0f  phase %.2f", T, watch[n].0, j, b.motion!.s[0].c))
                            }
                        }
                        if j > jerk.0 { jerk = (j, watch[n].0, T) }
                    }
                }
                oldW = W
                if ProcessInfo.processInfo.environment["LEG"] == t.name, let M = b.motion {
                    let l = M.limbs.legs[1], k = M.s[1], h = b.rig.spot(l.thigh), a = b.rig.spot(l.foot), n = b.rig.spot(l.calf),
                        kn = acos(simd_dot(simd_normalize(n - h), simd_normalize(a - n))) * 57.3, th = atan2(n.z - h.z, h.y - n.y) * 57.3
                    let l0 = M.limbs.legs[0], h0 = b.rig.spot(l0.thigh), hd = b.rig.turn(0).act(V3(0, 0, 1)),
                        sh = b.rig.turn(b.spine[2]).act(V3(0, 0, 1))
                    log(
                        String(
                            format: "hipzL %.3f hipxL %.3f hipxR %.3f pelvis %.1f chest %.1f footR %.3f footL %.3f", h0.z, h0.x, h.x,
                            atan2(hd.x, hd.z) * 57.3, atan2(sh.x, sh.z) * 57.3, a.z, b.rig.spot(l0.foot).z))
                    log(
                        String(
                            format: "%.3f c %.3f %@ u %.2f up %.2f  D/L %.4f knee %.1f thigh %.1f hipY %.3f hipz %.3f", T, k.c, "\(k.way)",
                            k.u, k.up, simd_distance(h, a) / (l.a + l.b), kn, th, h.y, h.z))
                }
            }
            oldR = R
            let J = watch.map { b.rig.spot($0.1) }
            if let k0 = t.keys.first?.a {
                if T < k0 - 1e-3 {
                    before = J
                } else if first == nil, let z = before, zip(J, z).contains(where: { simd_distance($0, $1) > 0.008 }) {
                    first = T - k0 + dt
                }
                if t.keys.count > 1, turned == nil, T >= t.keys[1].a, len(D.v) > 0.1,
                    abs(wrapPi(headingOf(D.v) - headingOf(t.keys[0].d))) > 0.05 || sp < 3.5
                {
                    turned = T - t.keys[1].a + dt
                }
            }
            if trail {
                trace +=
                    line
                    + String(
                        format: " | veer %.2f hips %.2f pelvis %.2f", b.motion!.veer, b.motion!.hips,
                        {
                            let z = b.rig.turn(0).act(V3(0, 0, 1))
                            return atan2(z.x, z.z)
                        }()) + " " + b.lockState + "\n"
            }
            if draw && T >= next - 1e-3 && T <= t.to + 0.01 {
                next += every
                if let s = Fitting.skin(b.node, lod: 1) { shots.append((s, v3(pos, y), D.heading, T)) }
            }
        }
        let sl = slips.dropFirst(0)
        log(
            t.name.padding(toLength: 14, withPad: " ", startingAt: 0)
                + String(
                    format:
                        "  %5.1f %5.1f        | %5.1f %5.1f    | %5.1f  | %5.0f %@ %.2f | %4d | %.3f %.3f | %d %.2f | hip %.3f..%.3f | slides >1 %d >3 %d | spread %.2f | shins %.1f cm, %.0f%% | flips %d",
                    (sl.max() ?? 0) * 100, sl.reduce(0, +) / Float(max(sl.count, 1)) * 100, under * 100, over * 100, hip * 100, jerk.0,
                    jerk.1, jerk.2, jerks, first ?? -1, turned ?? -1, steps, top, height.0, height.1, sl.filter { $0 > 0.01 }.count,
                    sl.filter { $0 > 0.03 }.count, spread, cross.0 * 100, 100 * Float(cross.1) / Float(max(cross.2, 1)), flips))
        if trail { try? trace.write(toFile: out + "/trace_\(t.name).txt", atomically: true, encoding: .utf8) }
        if draw && !shots.isEmpty { strip(t, shots, S, L) }
    }

    // MARK: pictures
    /// a film strip: the side (and the back) of a body at moments of a take, on a floor with a line every half metre
    static func strip(_ t: Take, _ shots: [(Fitting.Skin, V3, Float, Float)], _ S: Float, _ L: Limbs) {
        let W = 210, H = 430, px: Float = 205, n = shots.count
        var img = [UInt8](repeating: 0, count: W * n * H * 2 * 4), depth = [Float](repeating: 1e9, count: W * n * H * 2)
        let face0 =
            t.name == "turn90" || t.name == "startside" || t.name == "startback" || t.name == "circle" || t.view == 0.4
            ? 0 : (shots.first?.2 ?? 0)
        img.withUnsafeMutableBufferPointer { im in
            depth.withUnsafeMutableBufferPointer { zb in
                let I = UncheckedBox(im), Z = UncheckedBox(zb)
                DispatchQueue.concurrentPerform(iterations: n * 2) { job in
                    let k = job % n, row = job / n, (s, at, hd, _) = shots[k],
                        ang = face0 + (row == 0 ? t.view : (abs(t.view) < 0.6 ? 1.45 : .pi - 0.35)), to = V3(sin(ang), 0, cos(ang)),
                        right = V3(cos(ang), 0, -sin(ang)), x0 = k * W, y0 = row * H, img = I.v, depth = Z.v
                    let tilt: Float = 0.10, up = V3(-to.x * sin(tilt), cos(tilt), -to.z * sin(tilt)),
                        look = V3(to.x * cos(tilt), sin(tilt), to.z * cos(tilt)), base = V3(at.x, at.y, at.z)
                    func proj(_ p: V3) -> V3 {
                        let d = p - base
                        return V3(Float(W) / 2 + simd_dot(d, right) * px, Float(H) - 38 - simd_dot(d, up) * px, -simd_dot(d, look))
                    }
                    func dot(_ x: Int, _ y: Int, _ z: Float, _ c: V3) {
                        if x < 0 || x >= W || y < 0 || y >= H { return }
                        let i = (y0 + y) * W * n + x0 + x
                        if z < depth[i] {
                            depth[i] = z
                            img[i * 4] = UInt8(clampf(c.x, 0, 1) * 255)
                            img[i * 4 + 1] = UInt8(clampf(c.y, 0, 1) * 255)
                            img[i * 4 + 2] = UInt8(clampf(c.z, 0, 1) * 255)
                            img[i * 4 + 3] = 255
                        }
                    }
                    func tri(_ a: V3, _ b: V3, _ c: V3, _ col: (Float, Float, Float) -> V3) {
                        let x1 = max(0, Int(min(a.x, b.x, c.x))), x2 = min(W - 1, Int(max(a.x, b.x, c.x)) + 1),
                            y1 = max(0, Int(min(a.y, b.y, c.y))), y2 = min(H - 1, Int(max(a.y, b.y, c.y)) + 1),
                            A = (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
                        if x1 > x2 || y1 > y2 || abs(A) < 1e-6 { return }
                        for y in y1...y2 {
                            for x in x1...x2 {
                                let X = Float(x) + 0.5, Y = Float(y) + 0.5, u = ((b.x - X) * (c.y - Y) - (b.y - Y) * (c.x - X)) / A,
                                    v = ((c.x - X) * (a.y - Y) - (c.y - Y) * (a.x - X)) / A, w = 1 - u - v
                                if u < 0 || v < 0 || w < 0 { continue }
                                dot(x, y, a.z * u + b.z * v + c.z * w, col(u, v, w))
                            }
                        }
                    }
                    for y in 0..<H {
                        for x in 0..<W {
                            dot(
                                x, y, 1e8,
                                V3(0.80, 0.83, 0.86) - V3(0.1, 0.1, 0.1) * (Float(y) / Float(H)) - (x == 0 ? V3(0.2, 0.2, 0.2) : .zero))
                        }
                    }
                    let g = 24, cell: Float = 0.125
                    let cx = (at.x / cell).rounded(.down), cz = (at.z / cell).rounded(.down)
                    for i in -g...g {
                        for j in -g...g {
                            let x = (cx + Float(i)) * cell, z = (cz + Float(j)) * cell
                            func q(_ a: Float, _ b: Float) -> V3 {
                                let e: Float = 0.001
                                return proj(
                                    V3(
                                        x + a * cell, t.land.look(V2(x + (a > 0 ? cell - e : e), z + (b > 0 ? cell - e : e))).y,
                                        z + b * cell))
                            }
                            let odd = (Int((x / 0.5).rounded(.down)) + Int((z / 0.5).rounded(.down))) % 2 == 0,
                                c = odd ? V3(0.52, 0.51, 0.49) : V3(0.60, 0.59, 0.56)
                            let a = q(0, 0), b = q(1, 0), d = q(0, 1), e = q(1, 1)
                            tri(a, b, d) { _, _, _ in c }
                            tri(b, e, d) { _, _, _ in c }
                            if t.land == .kerb || t.land == .down || t.land == .stairs {
                                let ya = t.land.look(V2(x, z + cell - 0.001)).y, yb = t.land.look(V2(x, z + cell + 0.001)).y
                                if abs(ya - yb) > 0.02 {
                                    let p = proj(V3(x, ya, z + cell)), q = proj(V3(x + cell, ya, z + cell)), r = proj(V3(x, yb, z + cell)),
                                        s = proj(V3(x + cell, yb, z + cell))
                                    tri(p, q, r) { _, _, _ in V3(0.4, 0.39, 0.37) }
                                    tri(q, s, r) { _, _, _ in V3(0.4, 0.39, 0.37) }
                                }
                            }
                        }
                    }
                    let R = simd_quatf(angle: hd, axis: V3(0, 1, 0)), sun = simd_normalize(V3(0.4, 0.8, 0.3) + look * 0.5),
                        P = s.p.map { proj(at + R.act($0 * S)) }, N = s.n.map { R.act($0) },
                        C: [V3] = s.kind.indices.map { i in
                            switch s.kind[i] {
                            case 0:
                                return [
                                    V3(0.80, 0.60, 0.50), V3(0.62, 0.20, 0.16), V3(0.20, 0.24, 0.36), V3(0.13, 0.12, 0.12),
                                    V3(0.75, 0.73, 0.70), V3(0.2, 0.2, 0.2), V3(0.35, 0.25, 0.15), V3(0.5, 0.5, 0.5)
                                ][Int(s.sub[i]) % 8]
                            case 1: return V3(0.82, 0.62, 0.52)
                            case 2: return V3(0.22, 0.13, 0.08)
                            default: return V3(0.42, 0.33, 0.25)
                            }
                        }
                    var i = 0
                    while i + 2 < s.idx.count {
                        let a = Int(s.idx[i]), b = Int(s.idx[i + 1]), c = Int(s.idx[i + 2])
                        i += 3
                        tri(P[a], P[b], P[c]) { u, v, w in
                            let n = simd_normalize(N[a] * u + N[b] * v + N[c] * w)
                            return (C[a] * u + C[b] * v + C[c] * w)
                                * (0.35 + 0.75 * max(0, simd_dot(n, sun)) + 0.1 * max(0, simd_dot(n, look)))
                        }
                    }
                }
            }
        }
        let cs = CGColorSpaceCreateDeviceRGB()
        img.withUnsafeMutableBytes { p in
            guard
                let c = CGContext(
                    data: p.baseAddress, width: W * n, height: H * 2, bitsPerComponent: 8, bytesPerRow: W * n * 4, space: cs,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return }
            for k in 0..<n {
                let s = NSAttributedString(
                    string: String(format: "%.2f", shots[k].3),
                    attributes: [.font: NSFont.systemFont(ofSize: 15), .foregroundColor: NSColor.black])
                NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
                s.draw(at: NSPoint(x: k * W + 6, y: H * 2 - 22))
            }
            if let i = c.makeImage(),
                let d = NSBitmapImageRep(cgImage: i).representation(using: .jpeg, properties: [.compressionFactor: 0.88])
            {
                try? d.write(to: URL(fileURLWithPath: out + "/\(t.name).jpg"))
            }
        }
    }
}

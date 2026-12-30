import AppKit
import simd
import Foundation

/// Draw a group on the CPU to compare postures.
/// `crew:turn@2.4,0-5` somebody stands and turns half round at that many radians a second, `crew:halt@1.3,0-5` walks and stops; `crew:list@9,0-47` who walks how after nine seconds.
/// `lab crew:stand@6,0-11` everybody as they stand after 6 s (front, quarter, side, back); `crew:walk@1.3,0-11` the same while they walk; `crew:gait@1.3,f3,m7` one line of moments for each person, 12 a second; `crew:idle@20,zelie` one line of moments, 20 s of standing; `scene=talk` as one of the names sets what they do.
extension Lab {
    struct Cell { var s: Fitting.Skin, at: V3, turn: Float, size: Float, view: Float, name: String }
    static func cast(_ l: [String]) -> [Look] {
        l.flatMap { n -> [Look] in
            func one(_ w: Persona) -> Look {
                var q = Look.zelie
                q.who = w
                q.person = w.body
                return q
            }
            let r = n.split(separator: "-").compactMap { Int($0) }
            if r.count == 2 { return (r[0]...r[1]).map { one(Crowd.everyone[$0 % Crowd.everyone.count]) } }
            if let i = Int(n) { return [one(Crowd.everyone[i % Crowd.everyone.count])] }
            switch n {
            case "zelie": return [.zelie]
            case "cop": return [.cop]
            case "baron": return [.baron]
            default: return Crowd.everyone.first { $0.name == n }.map { [one($0)] } ?? []
            }
        }
    }
    static func crew(_ a: [String]) {
        guard let w = a.first else { return }
        let what = w.split(separator: "@").map(String.init),
            num: Float = what.count > 1 ? Float(what[1]) ?? 1.3 : (what[0] == "stand" ? 6 : 1.3)
        var scene: String? = nil
        let names = a.dropFirst().filter {
            if $0.hasPrefix("scene=") {
                scene = String($0.dropFirst(6))
                return false
            }
            return true
        }
        Manner.only = ProcessInfo.processInfo.environment["STYLE"]
        let looks = cast(Array(names))
        if looks.isEmpty { return }
        Floor.ground = { _ in 0 }
        Floor.high = { _ in 0 }
        Swing.gust = V3(0, 0, 0)
        Figure.prepare(looks)
        let F = looks.map { Figure($0) }, dt: Float = 1 / 60
        var pos = [V2](repeating: .zero, count: F.count), t: Float = 0, swung: Float = 0
        let env = ProcessInfo.processInfo.environment
        let lod = env["LOD"].flatMap { Int($0) } ?? 0
        Motion.rain = env["RAIN"].flatMap { Float($0) } ?? 0
        func tick(_ v: Float) {
            t += dt
            for (i, f) in F.enumerated() {
                pos[i].y += v * dt
                f.node.simdPosition = v3(pos[i], 0)
                if swung != 0 { f.node.simdOrientation = simd_quatf(angle: swung, axis: V3(0, 1, 0)) }
                f.scene = scene
                f.speed = v
                f.phase += dt * Pose.cadence(v)
                Visage.eye = v3(pos[i], 1.5) + V3(0, 0, 3)
                f.apply(v > 0.2 ? .move(f.phase, Pose.runs(v), Pose.amp(v)) : .idle(t + Float(i) * 3), dt, rate: 13)
            }
        }
        func cell(_ i: Int, _ view: Float, _ n: String) -> Cell? {
            guard let b = F[i].scan, let s = Fitting.skin(b.node, lod: lod) else { return nil }
            return Cell(s: s, at: v3(pos[i], 0), turn: -swung, size: F[i].tall, view: view, name: n)
        }
        func title(_ i: Int) -> String {
            var o = looks[i].who?.name ?? "zelie"
            guard let b = F[i].scan, let q = b.stand?.manner else { return o }
            o += " " + b.stance + " \(q.way)"
            for t in q.takes { o += " " + t.0.replacingOccurrences(of: "_walk", with: "") + " " + String(Int(t.1 * 100)) }
            if let h = b.stand?.grip { o += " + " + h.replacingOccurrences(of: "_walk", with: "") }
            return o
        }
        var out: [Cell] = []
        var per = F.count
        let views = (env["VIEWS"] ?? "0,0.75,1.5,2.8").split(separator: ",").compactMap { Float($0) }
        switch what[0] {
        case "turn", "halt":
            let spins = what[0] == "turn"
            while t < 3 { tick(spins ? 0 : num) }
            per = 13
            var rows = [[Cell]](repeating: [], count: F.count * views.count), ball = [[V3?]](repeating: [nil, nil], count: F.count),
                slid = [[Float]](repeating: [0, 0], count: F.count), worst = [Float](repeating: 0, count: F.count), n = 0
            func ground() {
                for (i, f) in F.enumerated() {
                    guard let b = f.scan, let m = b.motion, let L = b.limbs else { continue }
                    for k in 0..<2 {
                        let p = f.node.simdPosition + f.node.simdOrientation.act(b.rig.spot(L.legs[k].toe) * f.tall)
                        if m.s[k].way == .plant {
                            if let o = ball[i][k] { slid[i][k] += len(V2(p.x - o.x, p.z - o.z)) }
                            ball[i][k] = p
                            worst[i] = max(worst[i], slid[i][k])
                        } else {
                            ball[i][k] = nil
                            slid[i][k] = 0
                        }
                    }
                }
            }
            for _ in 0..<13 {
                for i in F.indices {
                    for (k, v) in views.enumerated() {
                        if let c = cell(i, v, k == 0 && rows[i * views.count].isEmpty ? title(i) : "") {
                            rows[i * views.count + k].append(c)
                        }
                    }
                }
                for _ in 0..<(spins ? 9 : 6) {
                    n += 1
                    if spins {
                        swung += n > 3 && swung < .pi ? num * dt : 0
                        tick(0)
                    } else {
                        tick(n > 12 ? max(0, num - 2.6 * Float(n - 12) * dt) : num)
                    }
                    ground()
                }
            }
            out = rows.flatMap { $0 }
            log(
                "the balls of the feet slid at most "
                    + zip(looks, worst).map { String(format: "%@ %.1f", $0.0.who?.name ?? "zelie", $0.1 * 100) }.joined(separator: ", ")
                    + " cm")
        case "list":
            if what.count > 1 { while t < num { tick(1.3) } }
            for i in F.indices {
                log(
                    title(i)
                        + (F[i].scan?.stand.map {
                            String(
                                format: "  age %.2f girth %.2f mood %.2f stoop %.2f", $0.who.age, $0.who.girth, $0.who.mood, $0.who.stoop)
                        } ?? ""))
            }
            if let q = Strides.shared?.unpacked { log(String(format: "%d movements unpacked, %.1f MB", q.0, q.1)) }
            return
        case "stand":
            while t < num { tick(0) }
            for v in views { for i in F.indices { if let c = cell(i, v, v == views[0] ? title(i) : "") { out.append(c) } } }
        case "walk", "run":
            while t < 3 { tick(num) }
            for v in views { for i in F.indices { if let c = cell(i, v, v == views[0] ? title(i) : "") { out.append(c) } } }
        case "gait":
            while t < 3 { tick(num) }
            per = 13
            var rows = [[Cell]](repeating: [], count: F.count * views.count)
            for _ in 0..<13 {
                for i in F.indices {
                    for (k, v) in views.enumerated() {
                        if let c = cell(i, v, rows[i * views.count + k].isEmpty ? title(i) : "") { rows[i * views.count + k].append(c) }
                    }
                }
                for _ in 0..<5 { tick(num) }
            }
            out = rows.flatMap { $0 }
        case "start":
            while t < 3 { tick(num) }
            per = 13
            var rows = [[Cell]](repeating: [], count: F.count * views.count)
            for i in F.indices { F[i].scan?.start(v3(pos[i], 1) + V3(5, 0, 2), 1) }
            for _ in 0..<13 {
                for i in F.indices {
                    for (k, v) in views.enumerated() {
                        if let c = cell(i, v, k == 0 ? title(i) : "") { rows[i * views.count + k].append(c) }
                    }
                }
                for _ in 0..<6 { tick(num) }
            }
            out = rows.flatMap { $0 }
        case "pair":
            func step() {
                tick(num)
                for i in stride(from: 0, to: F.count - 1, by: 2) {
                    pos[i + 1].x = pos[i].x - 0.47
                    F[i + 1].node.simdPosition = v3(pos[i + 1], 0)
                    F[i + 1].scan?.link(F[i].scan, side: -1, from: F[i + 1].node, to: F[i].node, true)
                }
            }
            while t < 8 { step() }
            per = 13
            var rows = [[Cell]](repeating: [], count: F.count / 2 * views.count)
            for _ in 0..<13 {
                for i in 0..<F.count / 2 {
                    for (k, v) in views.enumerated() {
                        if var c = cell(i * 2, v, k == 0 ? title(i * 2) : ""), let d = cell(i * 2 + 1, v, "") {
                            let n = UInt32(c.s.p.count), o = (d.at - c.at) / c.size, z = d.size / c.size
                            c.s.p += d.s.p.map { $0 * z + o }
                            c.s.n += d.s.n
                            c.s.kind += d.s.kind
                            c.s.sub += d.s.sub
                            c.s.idx += d.s.idx.map { $0 + n }
                            rows[i * views.count + k].append(c)
                        }
                    }
                }
                for _ in 0..<5 { step() }
            }
            out = rows.flatMap { $0 }
        case "idle":
            while t < 2 { tick(0) }
            per = 13
            var rows = [[Cell]](repeating: [], count: F.count * views.count)
            for _ in 0..<13 {
                for i in F.indices {
                    for (k, v) in views.enumerated() {
                        if let c = cell(i, v, k == 0 ? title(i) : "") { rows[i * views.count + k].append(c) }
                    }
                }
                for _ in 0..<Int(num / 13 * 60) { tick(0) }
            }
            out = rows.flatMap { $0 }
        default: return
        }
        if let q = Strides.shared?.unpacked { log(String(format: "%d movements unpacked, %.1f MB", q.0, q.1)) }
        let file = Lab.out + "/crew_\(what[0])_\(names.first ?? "")\(scene.map { "_" + $0 } ?? "").jpg"
        paint(out, per, file)
        log("\(file)")
    }

    static func paint(_ cells: [Cell], _ per: Int, _ file: String) {
        let W = Int(ProcessInfo.processInfo.environment["CELLW"] ?? "") ?? 230, px = Float(W) * 0.86, H = Int(px * 2.05), n = per,
            rows = (cells.count + per - 1) / per
        var img = [UInt8](repeating: 0, count: W * n * H * rows * 4), depth = [Float](repeating: 1e9, count: W * n * H * rows)
        img.withUnsafeMutableBufferPointer { im in
            depth.withUnsafeMutableBufferPointer { zb in
                let I = UncheckedBox(im), Z = UncheckedBox(zb)
                DispatchQueue.concurrentPerform(iterations: cells.count) { k in
                    let q = cells[k], s = q.s, ang = q.turn + q.view, to = V3(sin(ang), 0, cos(ang)), right = V3(cos(ang), 0, -sin(ang)),
                        x0 = (k % n) * W, y0 = (k / n) * H, img = I.v, depth = Z.v
                    let tilt: Float = 0.08, up = V3(-to.x * sin(tilt), cos(tilt), -to.z * sin(tilt)),
                        look = V3(to.x * cos(tilt), sin(tilt), to.z * cos(tilt))
                    func proj(_ p: V3) -> V3 {
                        let d = p - q.at
                        return V3(Float(W) / 2 + simd_dot(d, right) * px, Float(H) - 0.12 * px - simd_dot(d, up) * px, -simd_dot(d, look))
                    }
                    func dot(_ x: Int, _ y: Int, _ z: Float, _ c: V3) {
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
                    let cell: Float = 0.25, cx = (q.at.x / cell).rounded(.down), cz = (q.at.z / cell).rounded(.down)
                    for i in -6...6 {
                        for j in -6...6 {
                            let x = (cx + Float(i)) * cell, z = (cz + Float(j)) * cell
                            func g(_ a: Float, _ b: Float) -> V3 { proj(V3(x + a * cell, 0, z + b * cell)) }
                            let odd = (Int((x / cell).rounded(.down)) + Int((z / cell).rounded(.down))) % 2 == 0,
                                c = odd ? V3(0.52, 0.51, 0.49) : V3(0.60, 0.59, 0.56)
                            tri(g(0, 0), g(1, 0), g(0, 1)) { _, _, _ in c }
                            tri(g(1, 0), g(1, 1), g(0, 1)) { _, _, _ in c }
                        }
                    }
                    let R = simd_quatf(angle: q.turn, axis: V3(0, 1, 0)), sun = simd_normalize(V3(0.35, 0.8, 0) + right * 0.6 + look * 0.4),
                        P = s.p.map { proj(q.at + R.act($0 * q.size)) }, N = s.n.map { R.act($0) },
                        C: [V3] = s.kind.indices.map { i in
                            switch s.kind[i] {
                            case 0:
                                return [
                                    V3(0.80, 0.60, 0.50), V3(0.55, 0.30, 0.26), V3(0.24, 0.29, 0.42), V3(0.13, 0.12, 0.12),
                                    V3(0.75, 0.73, 0.70), V3(0.2, 0.2, 0.2), V3(0.35, 0.25, 0.15), V3(0.5, 0.5, 0.5)
                                ][Int(s.sub[i]) % 8]
                            case 1: return V3(0.82, 0.62, 0.52)
                            case 2: return V3(0.22, 0.13, 0.08)
                            default: return V3(0.50, 0.44, 0.38)
                            }
                        }
                    var i = 0
                    while i + 2 < s.idx.count {
                        let a = Int(s.idx[i]), b = Int(s.idx[i + 1]), c = Int(s.idx[i + 2])
                        i += 3
                        tri(P[a], P[b], P[c]) { u, v, w in
                            let n = simd_normalize(N[a] * u + N[b] * v + N[c] * w)
                            return (C[a] * u + C[b] * v + C[c] * w)
                                * (0.32 + 0.80 * max(0, simd_dot(n, sun)) + 0.12 * max(0, simd_dot(n, look)))
                        }
                    }
                }
            }
        }
        let cs = CGColorSpaceCreateDeviceRGB()
        img.withUnsafeMutableBytes { p in
            guard
                let c = CGContext(
                    data: p.baseAddress, width: W * n, height: H * rows, bitsPerComponent: 8, bytesPerRow: W * n * 4, space: cs,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return }
            NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
            for (k, q) in cells.enumerated() where !q.name.isEmpty {
                NSAttributedString(string: q.name, attributes: [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.black])
                    .draw(at: NSPoint(x: (k % n) * W + 5, y: (rows - k / n) * H - 18))
            }
            if let i = c.makeImage(),
                let d = NSBitmapImageRep(cgImage: i).representation(using: .jpeg, properties: [.compressionFactor: 0.88])
            {
                try? d.write(to: URL(fileURLWithPath: file))
            }
        }
    }
}

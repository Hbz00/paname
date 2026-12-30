import Foundation
import simd

private let stone = V3(0.74, 0.68, 0.57), pale = V3(0.82, 0.78, 0.70), dark = V3(0.02, 0.022, 0.03)
private let copper = V3(0.13, 0.32, 0.25), lead = V3(0.16, 0.185, 0.22), goldC = V3(0.95, 0.60, 0.20)

extension City {
    func openFace(_ f: Int, park: Int?, monument: Int?) {
        let poly = roads.pts(roads.faces[f]), cen = polyCentroid(poly), ch = chunk(cen), m = ch.base
        let plaza = monument != nil
        guard let fr = frame(f, m, ground: .asphalt) else { return }
        let curb = fr.curb.p
        let green = park != nil || [3, 4].contains(monument ?? -1)
        if !fr.facade.p.isEmpty {
            pavement(m, curb, fr.cut, ringQuads(curb, fr.facade), plaza ? .slabs : paving(f, fr.cls), gutter: true, water: 0, fine: false)
            let hilly = fr.facade.p.contains { g($0) > 0.01 }
            if hilly {  // tessellated cap
                var prev = fr.facade
                for k in 1...12 {
                    let nx = insetConvex(fr.facade.p, fr.facade.p.map { _ in Float(k) * 5 })
                    if nx.p.isEmpty { break }
                    let src = LPoly(p: prev.p, e: Array(0..<prev.p.count))
                    let step = insetConvex(src.p, src.p.map { _ in 5 })
                    if step.p.isEmpty { break }
                    strips(m, ringQuads(src.p, step), 0.16, green ? .grass : .pave, scale: 0.2)
                    prev = step
                }
                m.flatPoly(prev.p, { self.g($0) + 0.16 }, green ? .grass : .pave, scale: 0.2)
            } else {
                m.flatPoly(fr.facade.p, { _ in 0.16 }, park != nil ? .sand : .pave, scale: 0.2)
            }
        } else {
            pavement(m, curb, fr.cut, [], .foot, gutter: true, water: 0, fine: false)
        }
        furniture(curb, fr.cls, ch, trees: true, facadeShops: false)
        let lp = insetConvex(curb, fr.cls.map { Roads.walk[$0] * 0.6 }).p
        blocks.append(
            Block(face: f, curb: curb, facade: fr.facade.p, loop: lp.isEmpty ? curb : lp, center: cen, style: 0, kind: roads.faces[f].kind))
        if let k = park { parkDecor(k, fr.facade.p.isEmpty ? curb : fr.facade.p, ch) }
        if let k = monument { landmark(k, V2(cen.x, cen.y), ch) }
    }

    func parkDecor(_ k: Int, _ p: [V2], _ ch: Chunk) {
        let m = ch.base, c = polyCentroid(p)
        if k == 4 {
            stairsGarden(p, ch)
            return
        }
        // lawns: inset polygon cut by a cross of paths
        let lawn = insetConvex(p, p.map { _ in 7 })
        guard !lawn.p.isEmpty else { return }
        var li = 0, bestL: Float = 0
        for i in 0..<p.count {
            let l = dist(p[i], p[(i + 1) % p.count])
            if l > bestL {
                bestL = l
                li = i
            }
        }
        let ax = norm(p[(li + 1) % p.count] - p[li]), ay = perp(ax)
        for sx in [Float(-1), 1] {
            for sy in [Float(-1), 1] {
                let q = lawn.clip(ax * sx, simd_dot(ax * sx, c) + 3.5, 90).clip(ay * sy, simd_dot(ay * sy, c) + 3.5, 91)
                if q.p.isEmpty { continue }
                m.flatPoly(q.p, { self.g($0) + 0.24 }, .grass, V3(1, 1, 1), scale: 0.16)
                curbWall(m, q.p, 0.24)
                lawns.append(q.p)
                // flower border
                let inner = insetConvex(q.p, q.p.map { _ in 1.1 })
                if !inner.p.isEmpty {
                    for r in ringQuads(q.p, inner) {
                        let n = Int(dist(r.1, r.2) / 1.4)
                        if n > 1 {
                            for i in 0..<n where rng.chance(0.7) {
                                let b = mix2(mix2(r.1, r.2, Float(i) / Float(n)), mix2(r.4, r.3, Float(i) / Float(n)), 0.5)
                                ch.detail.lathe(
                                    v3(b, g(b) + 0.24), [V2(0.32, 0), V2(0.38, 0.22), V2(0.05, 0.42)], 5, .plain,
                                    rng.pick([
                                        V3(0.85, 0.2, 0.25), V3(0.95, 0.75, 0.2), V3(0.7, 0.35, 0.7), V3(0.95, 0.9, 0.88),
                                        V3(0.25, 0.42, 0.18)
                                    ]))
                            }
                        }
                    }
                }
            }
        }
        // tree rows round the edge
        let row = insetConvex(p, p.map { _ in 4.2 })
        for i in 0..<row.p.count {
            let a = row.p[i], b = row.p[(i + 1) % row.p.count], n = Int(dist(a, b) / 8.5)
            if n > 1 { for s in 0..<n { tree(mix2(a, b, (Float(s) + 0.5) / Float(n)), ch, scale: rng.r(0.95, 1.25)) } }
        }
        if k == 7 {  // wilder park
            for _ in 0..<150 {
                let q = V2(rng.r(-140, 140), rng.r(-140, 140)) + c
                if polyContains(lawn.p, q), abs(simd_dot(q - c, ax)) > 6, abs(simd_dot(q - c, ay)) > 6 {
                    tree(q, ch, scale: rng.r(0.9, 1.6))
                }
            }
        }
        if k != 0 { basin(c, 5.5, ch) }
        for s in [Float(-1), 1] {
            bench(c + ax * 12 * s + ay * 4.4, headingOf(ax), ch)
            lamp(c + ax * 15 * s + ay * 3.9, 0, ch, big: false)
        }
    }
    func basin(_ c: V2, _ r: Float, _ ch: Chunk) {
        let m = ch.base, y = g(c) + 0.16
        m.lathe(v3(c, y), [V2(r, 0), V2(r, 0.5), V2(r - 0.5, 0.5), V2(r - 0.5, 0.25)], 28, .plain, pale)
        m.lathe(v3(c, y + 0.3), [V2(r - 0.4, 0), V2(0, 0.001)], 28, .water, V3(1, 1, 1))
        m.lathe(
            v3(c, y), [V2(0.7, 0), V2(0.5, 1.4), V2(1.8, 1.8), V2(1.9, 2.0), V2(0.3, 1.9), V2(0.25, 3), V2(0.9, 3.2), V2(0.02, 3.4)], 14,
            .plain, stone)
        addCircle(c, r)
    }
    func stairsGarden(_ p: [V2], _ ch: Chunk) {
        let m = ch.base
        for x in [Float(-1), 1] { for k in 0..<5 { tree(V2(-125 + x * Float(26 + (k % 2) * 8), -900 + Float(k) * 12), ch, scale: 0.95) } }
        var steps: [Float] = []
        for k in 0..<34 {  // grand stair down the hill
            let z = -905 + Float(k) * 1.75, y = max(g(V2(-125, z)), g(V2(-125, z + 1.75)))
            m.box(V3(-125, y - 0.6, z + 0.87), V3(9, 1.7, 1.8), .plain, pale * (k % 2 == 0 ? 1 : 0.93))
            steps.append(y + 0.25)
        }
        flights.append(Flight(from: V2(-125, -905), down: V2(0, 1), half: 4.5, deep: 1.75, y: steps))
    }

    func columnRow(_ m: Mesh, _ a: V3, _ b: V3, _ n: Int, _ r: Float, _ h: Float, _ c: V3) {
        for i in 0..<n {
            let p = mix3(a, b, n == 1 ? 0.5 : Float(i) / Float(n - 1))
            shaft(m, p, r, h, 18, .plain, c, r2: r * 0.86)
        }
    }
    /// triangular prism gable. ridge along yaw's local z
    /// a plain box that vehicles stop at
    func pier(_ m: Mesh, _ c: V3, _ s: V3, _ mat: M, _ col: V3, yaw: Float) {
        stand(rect(V2(c.x, c.z), s.x, s.z, yaw), c.y - s.y / 2, c.y + s.y / 2)
        m.box(c, s, mat, col, yaw: yaw)
    }
    func gable(_ m: Mesh, _ c: V3, w: Float, l: Float, h: Float, yaw: Float, _ mat: M, _ col: V3, end: V3? = nil) {
        let f = headingVec(yaw), r = V2(f.y, -f.x), cc = V2(c.x, c.z)
        let rw: V2 = r * (w * 0.5), fl: V2 = f * (l * 0.5)
        let near: V2 = cc - fl, far: V2 = cc + fl
        let a = v3(near - rw, c.y), b = v3(near + rw, c.y), d = v3(far + rw, c.y), e = v3(far - rw, c.y)
        let t0 = v3(cc - f * l / 2, c.y + h), t1 = v3(cc + f * l / 2, c.y + h)
        let uv = (V2(0, h), V2(l, h), V2(l, 0), V2(0, 0))
        m.quad(d, b, t0, t1, mat, col, uv: uv)
        m.quad(a, e, t1, t0, mat, col, uv: uv)
        m.triangle(e, d, t1, .plain, end ?? col)
        m.triangle(b, a, t0, .plain, end ?? col)
    }
    func domeProfile(_ r: Float, _ h: Float, _ n: Int = 9, lantern: Float = 0.12) -> [V2] {
        (0...n).map {
            let a = Float($0) / Float(n) * .pi / 2
            return V2(max(cos(a) * r, r * lantern), sin(a) * h)
        }
    }
    func landmark(_ k: Int, _ c: V2, _ ch: Chunk) {
        let m = ch.base
        switch k {
        case 0: eiffel(V2(-995, -118), atan2(0.686, 0.727), ch)
        case 1: arc(c, ch)
        case 2: notreDame(ch)
        case 3: sacreCoeur(ch)
        case 4: pantheon(ch)
        case 5: invalides(ch)
        case 6: opera(ch)
        case 7: madeleine(ch)
        case 8:
            let y: Float = 0.16
            block(m, v3(c, y + 1.4), V3(5, 2.8, 5), .plain, pale)
            m.lathe(v3(c, y + 2.8), [V2(1.4, 0), V2(0.95, 21), V2(0.02, 23)], 4, .plain, V3(0.80, 0.62, 0.50))
            m.lathe(v3(c, y + 23.6), [V2(0.95, 0), V2(0.02, 2.4)], 4, .gold, goldC)
            addBox(c, 5, 5)
            for s in [Float(-1), 1] { basin(c + V2(0, 24 * s), 6, ch) }
            for i in 0..<8 {
                let a = Float(i) * .pi / 4 + 0.39
                let q = c + V2(cos(a), sin(a)) * 31
                block(m, v3(q, 2), V3(2.6, 4, 2.6), .plain, pale)
                statue(m, v3(q, 4), 3.4, .plain, stone * 0.9)
                addBox(q, 2.6, 2.6, top: 4)
            }
        // the dice of the longer wing it once had, so that the rest of the town stays as it is
        case 9:
            louvre(ch)
            for _ in 0..<48 { _ = look.f() }
        case 10:
            shaft(m, v3(c, 0.16), 9, 1.2, 24, .plain, pale)
            block(m, v3(c, 3.8), V3(7, 5, 7), .plain, pale)
            shaft(m, v3(c, 6), 2.1, 30, 18, .iron, copper * 0.8, r2: 1.8)
            shaft(m, v3(c, 36), 2.9, 1.2, 14, .iron, copper * 0.8)
            shaft(m, v3(c, 37), 1.2, 1.6, 10, .gold, goldC)
            statue(m, v3(c, 38.5), 4.6, .gold, goldC)
            m.beam(v3(c, 42), v3(c + V2(1.7, 0.4), 43.4), 0.35, .gold, goldC)
            m.beam(v3(c, 42), v3(c + V2(-1.7, 0.4), 43.4), 0.35, .gold, goldC)
            addCircle(c, 9)
        case 11:
            shaft(m, v3(c, 0.16), 8, 1, 24, .plain, pale)
            shaft(m, v3(c, 1.1), 4, 7.5, 16, .plain, stone, r2: 3.4)
            shaft(m, v3(c, 8.6), 3.9, 0.7, 16, .plain, pale)
            statue(m, v3(c, 9.2), 9, .iron, V3(0.24, 0.33, 0.28))
            for i in 0..<3 {
                let a = Float(i) * 2.094 + 0.5
                statue(m, v3(c + V2(cos(a), sin(a)) * 4.6, 1.2), 4.2, .plain, pale)
            }
            addCircle(c, 8)
        case 12:
            for s in [Float(-1), 1] {
                let q = c + V2(s * 13, 0)
                block(m, v3(q, 3), V3(5, 6, 5), .plain, pale)
                shaft(m, v3(q, 6), 1.5, 20, 14, .plain, pale, r2: 1.25)
                block(m, v3(q, 26.5), V3(3.4, 1, 3.4), .plain, pale)
                statue(m, v3(q, 27), 3.4, .iron, copper * 0.7)
                addBox(q, 5, 5)
            }
            basin(c, 7, ch)
        case 13: windmill(c, ch)
        case 14: gare(ch)
        case 15:
            basin(c, 9, ch)
            for i in 0..<9 {
                let a = Float(i) * 0.698
                tree(c + V2(cos(a), sin(a)) * 15, ch, scale: 1.1)
            }
        case 16:
            block(m, v3(c, 1.6), V3(4, 3, 8), .plain, pale)
            m.lathe(v3(c + V2(0, 0.3), 3.1), [V2(1.5, 0), V2(1.8, 1), V2(1.3, 2), V2(0.2, 2.3)], 10, .iron, copper * 0.55)
            block(m, v3(c + V2(0, 2.7), 4.8), V3(1.4, 1.5, 1.5), .iron, copper * 0.55)
            addBox(c, 4, 8)
        case 17: towerBlock(ch)
        default: break
        }
    }

    func eiffel(_ c: V2, _ yaw: Float, _ ch: Chunk) {
        let m = ch.base, iron = V3(0.115, 0.072, 0.042), H: Float = 205
        let f = headingVec(yaw), r = V2(f.y, -f.x)
        func P(_ x: Float, _ y: Float, _ z: Float) -> V3 { v3(c + r * x + f * z, y) }
        // outer half-width of the tower at normalised height
        let ks: [(Float, Float)] = [
            (0, 38), (0.09, 31.5), (0.175, 25), (0.26, 19.5), (0.35, 15), (0.45, 10.5), (0.55, 7.7), (0.7, 5.0), (0.84, 3.4), (0.92, 2.8)
        ]
        func hw(_ t: Float) -> Float {
            for i in 1..<ks.count where t <= ks[i].0 { return mix(ks[i - 1].1, ks[i].1, (t - ks[i - 1].0) / (ks[i].0 - ks[i - 1].0)) }
            return ks.last!.1
        }
        func lw(_ t: Float) -> Float { mix(15, 7.2, clampf(t / 0.35, 0, 1)) }
        let n1 = 13
        for sx in [Float(-1), 1] {
            for sz in [Float(-1), 1] {
                for i in 0..<n1 {
                    let t0 = 0.35 * Float(i) / Float(n1), t1 = 0.35 * Float(i + 1) / Float(n1)
                    func cs(_ t: Float) -> [V3] {
                        let o = hw(t), n = max(o - lw(t), 0.3), y = t * H
                        return [P(sx * o, y, sz * o), P(sx * n, y, sz * o), P(sx * n, y, sz * n), P(sx * o, y, sz * n)]
                    }
                    let a = cs(t0), b = cs(t1)
                    for k in 0..<4 {
                        let j = (k + 1) % 4
                        m.beam(a[k], b[k], 1.15, .iron, iron)
                        m.beam(a[k], b[j], 0.45, .iron, iron * 1.05)
                        m.beam(a[j], b[k], 0.45, .iron, iron * 1.05)
                        m.beam(b[k], b[j], 0.55, .iron, iron)
                        let am = (a[k] + a[j]) * 0.5, bm = (b[k] + b[j]) * 0.5
                        m.beam(am, bm, 0.35, .iron, iron * 0.95)
                    }
                }
                let q = P(sx * 30.5, 0, sz * 30.5)
                block(m, q + V3(0, 1.4, 0), V3(18, 2.8, 18), .plain, stone * 0.92, yaw: yaw)
                addBox(V2(q.x, q.z), 18, 18, yaw: yaw, top: 3)
            }
        }
        let n2 = 24
        for i in 0..<n2 {
            let t0 = 0.35 + 0.57 * Float(i) / Float(n2), t1 = 0.35 + 0.57 * Float(i + 1) / Float(n2)
            func cs(_ t: Float) -> [V3] {
                let o = hw(t), y = t * H
                return [P(o, y, o), P(-o, y, o), P(-o, y, -o), P(o, y, -o)]
            }
            let a = cs(t0), b = cs(t1)
            for k in 0..<4 {
                let j = (k + 1) % 4
                m.beam(a[k], b[k], 0.95, .iron, iron)
                m.beam(a[k], b[j], 0.4, .iron, iron)
                m.beam(a[j], b[k], 0.4, .iron, iron)
                m.beam(b[k], b[j], 0.45, .iron, iron)
                for s in [Float(0.3), 0.7] { m.beam(mix3(a[k], a[j], s), mix3(b[k], b[j], s), 0.4, .iron, iron) }
            }
        }
        func deck(_ t: Float, _ hh: Float, _ ext: Float) {
            let o = hw(t) + ext, y = t * H
            block(m, P(0, y, 0), V3(o * 2, hh, o * 2), .iron, iron * 1.12, yaw: yaw)
            block(m, P(0, y + hh * 0.5 + 1.3, 0), V3(o * 1.86, 2.4, o * 1.86), .glassWin, V3(0.2, 0.17, 0.14), yaw: yaw)
            block(m, P(0, y + hh * 0.5 + 2.9, 0), V3(o * 1.95, 0.7, o * 1.95), .iron, iron, yaw: yaw)
        }
        deck(0.175, 2.6, 1.6)
        deck(0.35, 2.2, 1.6)
        deck(0.92, 1.6, 1.8)
        shaft(m, P(0, 0.945 * H, 0), 2.6, 5, 10, .iron, iron, r2: 1.4)
        shaft(m, P(0, 0.968 * H, 0), 0.5, 14, 6, .iron, iron, r2: 0.12)
        // decorative arches under the first deck
        for k in 0..<4 {
            let a = Float(k) * .pi / 2, d = V2(cos(a), sin(a)), e = V2(-sin(a), cos(a))
            func A(_ s: Float, _ rr: Float) -> V3 {
                let an = Float.pi * s
                let x = cos(an) * rr, y = 9 + sin(an) * (rr * 0.98)
                let o = hw(clampf(y / H, 0, 0.175)) - 0.6
                let q = d * o + e * x
                return P(q.x, min(y, 0.172 * H), q.y)
            }
            for i in 0..<20 {
                let s0 = Float(i) / 20, s1 = Float(i + 1) / 20
                m.beam(A(s0, 23.5), A(s1, 23.5), 0.7, .iron, iron)
                m.beam(A(s0, 26), A(s1, 26), 0.7, .iron, iron)
                m.beam(A(s0, 23.5), A(s1, 26), 0.35, .iron, iron)
                m.beam(A(s0, 26), A(s1, 23.5), 0.35, .iron, iron)
            }
        }
        let bm = Mesh()
        bm.lathe(
            .zero,
            (0...6).map {
                let a = Float($0) / 6 * .pi - .pi / 2
                return V2(max(cos(a), 0.01) * 0.7, sin(a) * 0.7)
            }, 10, .signal, V3(1, 0.03, 0.015))
        let b = Node(geometry: bm.geo())
        b.castsShadow = false
        b.simdPosition = P(0, 0.968 * H + 14.5, 0)
        root.addChildNode(b)
        beacon = b
        for x in [Float(-1), 1] {
            for z in [Float(-1), 1] {
                let q = P(x * 14, 0, z * 14)
                lamp(V2(q.x, q.z), 0, ch, big: true)
            }
        }
    }

    func arc(_ c: V2, _ ch: Chunk) {
        let m = ch.base, yaw = headingOf(norm(V2(465, 186))), f = headingVec(yaw), r = V2(f.y, -f.x), W: Float = 36, D: Float = 18,
            H: Float = 40
        func P(_ x: Float, _ y: Float, _ z: Float) -> V3 { v3(c + r * x + f * z, y + 0.16) }
        let ow: Float = 11.5, od: Float = 6.5, pw = (W - ow) / 2, pd = (D - od) / 2
        for sx in [Float(-1), 1] {
            for sz in [Float(-1), 1] {
                let q = P(sx * (ow / 2 + pw / 2), 0, sz * (od / 2 + pd / 2))
                block(m, q + V3(0, 14, 0), V3(pw, 28, pd), .plain, stone, yaw: yaw)
                addBox(V2(q.x, q.z), pw, pd, yaw: yaw)
                let fy = headingOf(f * sz), cx = sx * (ow / 2 + pw / 2), s = P(cx, 4, sz * (D / 2 + 0.7))
                m.box(s, V3(7.2, 1.2, 2.2), .plain, pale, yaw: yaw)
                m.box(s - V3(0, 0.8, 0), V3(6.6, 0.4, 1.7), .plain, pale * 0.95, yaw: yaw)
                // high relief: a crowd rising to one winged figure
                for (dx, h, up, dz, po) in [
                    (0, 5.2, 3.6, 0.0, 0), (-1.7, 4.4, 0, 0.35, 3), (1.7, 4.4, 0, 0.35, 2), (-0.5, 4.2, 0, 0.75, 1), (0.8, 3.7, 0, 0.8, 0),
                    (-2.7, 3.4, 0, 0.5, 1), (2.7, 3.4, 0, 0.5, 3), (-1.1, 3.6, 2.5, 0.1, 2), (1.3, 3.6, 2.4, 0.1, 0)
                ] as [(Float, Float, Float, Float, Int)] {
                    statue(m, P(cx + dx, 4.5 + up, sz * (D / 2 + 0.35 + dz)), h, .plain, pale * 0.96, yaw: fy + dx * 0.25, pose: po)
                }
                for w in [Float(-1), 1] {
                    for q in 0..<5 {
                        let a = 0.5 + Float(q) * 0.2
                        m.beam(
                            P(cx + w * 0.4, 11.4, sz * (D / 2 + 0.3)),
                            P(cx + w * (0.4 + cos(a) * 2.6), 11.4 + sin(a) * 2.6, sz * (D / 2 + 0.2)), 0.42, .plain, pale)
                    }
                }
                m.box(P(cx, 21.5, sz * (D / 2 + 0.05)), V3(8.6, 4.4, 0.3), .plain, pale * 0.9, yaw: yaw)
                for k in 0..<9 {
                    statue(
                        m, P(cx - 3.6 + Float(k) * 0.9, 19.7 + Float(k % 3) * 0.25, sz * (D / 2 + 0.25)), 2.9 - Float(k % 2) * 0.3, .plain,
                        pale * 0.94, yaw: fy, pose: k % 4)
                }
            }
        }
        m.arch(P(-ow / 2, 16, D / 2), P(ow / 2, 16, D / 2), rise: 7, top: 12.1, dir: v3(-f * D, 0), .plain, stone)
        for sx in [Float(-1), 1] {
            let x0 = sx > 0 ? ow / 2 : -W / 2
            m.arch(
                P(x0 + 0.02, 10, od / 2), P(x0 + 0.02, 10, -od / 2), rise: 4.2, top: 18.1, dir: v3(r * (pw - 0.04), 0), .plain, stone * 0.97
            )
        }
        block(m, P(0, 29, 0), V3(W + 1.6, 1.2, D + 1.6), .plain, pale, yaw: yaw)
        block(m, P(0, 31.4, 0), V3(W, 3.8, D), .plain, stone * 0.92, yaw: yaw)
        block(m, P(0, 33.7, 0), V3(W + 2.2, 1.1, D + 2.2), .plain, pale, yaw: yaw)
        block(m, P(0, 37, 0), V3(W - 0.6, 5.6, D - 0.6), .plain, stone, yaw: yaw)
        block(m, P(0, H, 0), V3(W, 0.8, D), .plain, pale, yaw: yaw)
        for i in 0..<30 {
            for s in [Float(-1), 1] {
                statue(
                    m, P(-17 + Float(i) * 1.172, 29.9, s * (D / 2 + 0.12)), 2.75, .plain, pale * 0.96, yaw: headingOf(f * s),
                    pose: (i * 5 + 1) % 4)
            }
        }
        for i in 0..<14 {
            for s in [Float(-1), 1] {
                statue(
                    m, P(s * (W / 2 + 0.12), 29.9, -7.8 + Float(i) * 1.2), 2.75, .plain, pale * 0.96, yaw: headingOf(r * s),
                    pose: (i * 3 + 1) % 4)
            }
        }
        for i in 0..<12 {
            for s in [Float(-1), 1] {
                let q = P(-16.5 + Float(i) * 3, 37, s * (D / 2 - 0.12)), n = v3(f * s, 0)
                for k in 0..<3 {
                    let R: Float = [1.05, 0.8, 0.35][k]
                    m.beam(q, q + n * (0.16 + Float(k) * 0.07), R * 1.7, .plain, pale)
                }
            }
        }
        for i in 0..<11 {
            for s in [Float(-1), 1] {
                block(m, P(-15 + Float(i) * 3, 37, s * (D / 2 - 0.2)), V3(0.5, 3.6, 0.4), .plain, pale * 0.95, yaw: yaw)
            }
        }
        m.lathe(P(0, 0.05, 0), [V2(1.4, 0), V2(0.9, 0.3), V2(0.2, 0.35)], 12, .gold, goldC)
        addCircle(V2(P(0, 0, 0).x, P(0, 0, 0).z), 1.35)
        for i in 0..<16 {
            let a = Float(i) * 0.3927
            let q = c + V2(cos(a), sin(a)) * 33
            shaft(m, v3(q, 0.16), 0.3, 1, 8, .plain, pale)
            addCircle(q, 0.3)
        }
    }

    func notreDame(_ ch: Chunk) {
        // facade faces west along the island axis
        let ax = V2(0.83, 0.558), yaw = headingOf(ax), r = V2(ax.y, -ax.x), c = V2(-26, -21), m = ch.base
        func P(_ x: Float, _ y: Float, _ z: Float) -> V3 { v3(c + r * x + ax * z, y + 0.16) }
        let s = V3(0.70, 0.655, 0.57), pale = pale * 0.86, L: Float = 62, z0 = -L / 2
        for sx in [Float(-1), 1] {  // towers
            block(m, P(sx * 9, 13, z0 + 5), V3(9.4, 26, 10), .plain, s, yaw: yaw)
            for (dx, dz) in [(-1, -1), (1, -1), (-1, 1), (1, 1)] as [(Float, Float)] {
                block(m, P(sx * 9 + dx * 4, 32.5, z0 + 5 + dz * 4.3), V3(1.9, 14, 1.9), .plain, s, yaw: yaw)
            }
            block(m, P(sx * 9, 32, z0 + 5), V3(8.2, 13, 8.6), .plain, V3(0.24, 0.21, 0.19), yaw: yaw)
            block(m, P(sx * 9, 39.6, z0 + 5), V3(10.4, 1.5, 11), .plain, s * 1.05, yaw: yaw)
            block(m, P(sx * 9, 32.5, z0 + 5), V3(1.3, 13.4, 9.6), .plain, s, yaw: yaw)
            block(m, P(sx * 9, 32.5, z0 + 5), V3(9.2, 13.4, 1.3), .plain, s, yaw: yaw)
        }
        block(m, P(0, 13, z0 + 5.4), V3(9, 26, 9), .plain, s, yaw: yaw)
        for y in [Float(9.6), 11.8, 20.6, 26] { block(m, P(0, y, z0 + 4.9), V3(28.6, 0.7, 10.6), .plain, pale, yaw: yaw) }
        let out = -ax, face0 = headingOf(out)
        func F(_ x: Float, _ d: Float = 0) -> V2 { c + r * x + ax * (z0 - d) }
        // three deep portals under a common wall, each with stepped arches, saints and a carved field over the doors
        let wd: Float = 1.9, top: Float = 9.3
        for (x, w) in [(-9, 6.0), (0, 7.0), (9, 6.0)] as [(Float, Float)] {
            let sp: Float = 3.7, ri = w * 0.74
            for k in 0..<4 {
                let ww = w - Float(k) * 0.80, d = wd - Float(k) * 0.46, rr = ri - Float(k) * 0.44
                m.arch(
                    v3(F(x - ww / 2, d), sp + 0.16), v3(F(x + ww / 2, d), sp + 0.16), rise: rr, top: top - sp, dir: v3(ax * 0.47, 0),
                    .plain, k % 2 == 0 ? pale : s, pointed: true, seg: 18)
                if k > 0 {
                    let gap = (w - ww) / 2
                    for sx in [Float(-1), 1] {
                        pier(m, P(x + sx * (w / 2 - gap / 2), top / 2, z0 - d + 0.235), V3(gap, top, 0.47), .dressed, s, yaw: yaw)
                        shaft(m, P(x + sx * (ww / 2 + 0.40), 0.5, z0 - d - 0.12), 0.11, sp - 0.4, 10, .plain, pale)
                        if k < 4 {
                            statue(
                                m, P(x + sx * (ww / 2 + 0.36), 1.25, z0 - d - 0.22), 2.25, .plain, pale * 0.95, yaw: face0 - sx * 0.35,
                                pose: 1)
                        }
                    }
                }
            }
            let ww = w - 3.2
            m.box(P(x, top / 2, z0 + 0.1), V3(w, top, 0.12), .plain, s * 0.9, yaw: yaw)
            for h in 0..<2 {
                windowsRow(
                    m, F(x + (Float(h) - 1) * ww / 2, 0), F(x + Float(h) * ww / 2, 0), 0.16, ww / 2 - 0.3, sp - 0.6, 1, out: out,
                    col: V3(0.2, 0.1, 0.07), frame: pale)
            }
            m.box(P(x, sp - 0.05, z0 - 0.25), V3(ww, 0.35, 0.5), .plain, pale, yaw: yaw)
            for (row, cnt) in [(0, 7), (1, 4)] {
                for i in 0..<cnt {
                    let u = (Float(i) + 0.5) / Float(cnt) - 0.5
                    statue(
                        m, P(x + u * ww * (row == 0 ? 0.86 : 0.55), sp + 0.14 + Float(row) * 1.05, z0 - 0.16), row == 0 ? 0.98 : 0.92,
                        .plain, pale * 0.9, yaw: face0)
                }
            }
            for i in 0..<3 {
                statue(m, P(x + (Float(i) - 1) * 0.55, sp + 2.1, z0 - 0.18), i == 1 ? 1.0 : 0.7, .plain, pale * 0.92, yaw: face0, pose: 2)
            }
        }
        for (x, w) in [(-13.1, 2.4), (-4.75, 2.5), (4.75, 2.5), (13.1, 2.4)] as [(Float, Float)] {
            pier(m, P(x, top / 2, z0 - wd / 2), V3(w, top, wd), .dressed, s, yaw: yaw)
            pier(m, P(x, 14, z0 - wd * 0.35), V3(1.5, 28, wd * 0.7), .dressed, s, yaw: yaw)
            statue(m, P(x, 5.4, z0 - wd - 0.35), 2.5, .plain, pale, yaw: face0, pose: 1)
            pier(m, P(x, 5.15, z0 - wd - 0.3), V3(0.9, 0.5, 0.7), .plain, pale, yaw: yaw)
            m.lathe(P(x, 8.1, z0 - wd - 0.35), [V2(0.5, 0), V2(0.5, 0.35), V2(0.02, 1.7)], 4, .plain, pale)
        }
        // gallery of kings
        m.box(P(0, 9.42, z0 - wd * 0.5), V3(28.8, 0.36, wd + 0.5), .plain, pale, yaw: yaw)
        m.box(P(0, 12.1, z0 - wd * 0.5), V3(28.8, 0.40, wd + 0.5), .plain, pale, yaw: yaw)
        m.box(P(0, 10.8, z0 - 0.3), V3(27, 2.5, 0.7), .plain, s * 0.72, yaw: yaw)
        for i in 0..<28 {
            let x = -13.23 + Float(i) * 0.98
            statue(m, P(x, 9.6, z0 - 1.25), 2.0, .plain, pale * 0.94, yaw: face0, pose: 1)
            shaft(m, P(x + 0.49, 9.6, z0 - 1.55), 0.075, 1.75, 8, .plain, pale)
            m.arch(
                P(x - 0.49, 11.35, z0 - 1.65), P(x + 0.49, 11.35, z0 - 1.65), rise: 0.42, top: 0.56, dir: v3(ax * 0.2, 0), .plain, pale,
                seg: 8)
        }
        // balustrade, great rose and its neighbours
        for i in 0..<44 { shaft(m, P(-13.6 + Float(i) * 0.633, 12.3, z0 - 1.7), 0.07, 0.75, 8, .plain, pale) }
        m.box(P(0, 13.12, z0 - 1.7), V3(28.6, 0.16, 0.34), .plain, pale, yaw: yaw)
        for sx in [Float(-1), 1] {
            windowsRow(m, F(sx * 9 - 3.5), F(sx * 9 + 3.5), 13.4, 2.5, 3.5, 2, out: out, pointed: true, frame: pale)
        }
        rose(m, F(0), out, r, 16.6, 3.9, pale, petals: 12)
        statue(m, P(0, 13.2, z0 - 1.2), 2.6, .plain, pale, yaw: face0, pose: 1)
        // open arcade joining the towers
        for i in 0..<18 {
            let x = -13.6 + Float(i) * 1.6
            shaft(m, P(x, 20.95, z0 - 0.75), 0.13, 3.4, 10, .plain, pale)
            if i < 17 {
                m.arch(
                    P(x, 24.2, z0 - 0.92), P(x + 1.6, 24.2, z0 - 0.92), rise: 1.05, top: 1.45, dir: v3(ax * 0.35, 0), .plain, pale,
                    pointed: true, seg: 10)
            }
        }
        for sx in [Float(-1), 1] {
            for (n, e, w) in [(out, r, z0), (ax, r, z0 + 10), (r * sx, ax, sx * 13.7)] as [(V2, V2, Float)] {
                for o in [Float(-1.95), 1.95] {  // tall belfry openings
                    let q: V2 = n == r * sx ? c + r * w + ax * (z0 + 5 + o * 0.95) : c + r * (sx * 9 + o) + ax * w
                    windowsRow(m, q - e * 1.3 + n * 0.02, q + e * 1.3 + n * 0.02, 27.2, 1.9, 9.0, 1, out: n, pointed: true, frame: pale)
                    for k in 0..<11 {
                        let y = 27.6 + Float(k) * 0.82
                        m.beam(v3(q - e * 0.9 + n * 0.3, y), v3(q + e * 0.9 + n * 0.3, y), 0.16, .slate, V3(0.7, 0.72, 0.75))
                    }
                }
            }
        }
        for sx in [Float(-1), 1] {
            let o = r * sx, f = c + r * (sx * 14.5) + ax * 8
            rose(m, f, o, ax, 15.2, 3.7, pale)
            windowsRow(m, f - ax * 3.9, f + ax * 3.9, 7.0, 1.05, 2.2, 5, out: o, pointed: true, frame: pale)
            windowsRow(m, f - ax * 1.9, f + ax * 1.9, 0.16, 2.9, 3.6, 1, out: o, pointed: true, col: V3(0.24, 0.14, 0.09), frame: pale)
        }
        // nave, transept, apse
        block(m, P(0, 5, 6), V3(24, 10, L - 16), .plain, s, yaw: yaw)
        block(m, P(0, 10.5, 6), V3(11.5, 21, L - 14), .plain, s, yaw: yaw)
        gable(m, P(0, 21, 6), w: 12.5, l: L - 13, h: 8.5, yaw: yaw, .plain, lead)
        block(m, P(0, 10.5, 8), V3(29, 21, 10), .plain, s, yaw: yaw)
        gable(m, P(0, 21, 8), w: 10.6, l: 30, h: 8.5, yaw: yaw + .pi / 2, .plain, lead, end: s)
        m.lathe(P(0, 0, L / 2 - 1), [V2(11.8, 0), V2(11.8, 10), V2(5.8, 12), V2(5.8, 21), V2(0.1, 29.5)], 14, .plain, s)
        m.lathe(P(0, 27.5, 8), [V2(1.7, 0), V2(1.5, 5), V2(0.9, 7), V2(0.05, 26)], 8, .plain, lead)
        for i in 0..<9 {
            let z = -17 + Float(i) * 5.4
            if abs(z - 8) < 5.5 { continue }
            for sx in [Float(-1), 1] {
                block(m, P(sx * 12.8, 7.5, z), V3(2, 15, 1.1), .plain, s, yaw: yaw)
                m.lathe(P(sx * 12.8, 15, z), [V2(0.7, 0), V2(0.03, 3)], 4, .plain, pale)
                m.beam(P(sx * 12.6, 13, z), P(sx * 5.7, 18.5, z), 0.8, .plain, s)
                let q = c + ax * (z + 2.7)
                windowsRow(m, q + r * sx * 12 - ax * 1.6, q + r * sx * 12 + ax * 1.6, 2.6, 2.2, 4.2, 1, out: r * sx, pointed: true)
                windowsRow(m, q + r * sx * 5.75 - ax * 1.6, q + r * sx * 5.75 + ax * 1.6, 13, 2.2, 4.5, 1, out: r * sx, pointed: true)
            }
        }
        let ctr = P(0, 0, 0)
        addBox(V2(ctr.x, ctr.z), 28, L, yaw: yaw, top: 20)
        let ap = P(0, 0, L / 2)
        addCircle(V2(ap.x, ap.z), 11.8)
        for i in 0..<5 {
            let q = P(-16 + Float(i) * 8, 0, z0 - 12)
            lamp(V2(q.x, q.z), 0, ch, big: true)
        }
    }

    func sacreCoeur(_ ch: Chunk) {
        let c = V2(-125, -960), y = g(c) + 0.2, w = V3(0.97, 0.96, 0.92), m = ch.base
        func P(_ x: Float, _ h: Float, _ z: Float) -> V3 { V3(c.x + x, y + h, c.y + z) }
        block(m, P(0, 0.9, 2), V3(38, 2.4, 50), .plain, w * 0.93)
        for k in 0..<5 {
            block(m, P(0, 0.2 + 0.3 * Float(4 - k), 28 + Float(k) * 0.9), V3(16, 0.6 + 0.6 * Float(4 - k), 0.95), .plain, w * 0.95)
        }
        block(m, P(0, 10, -1), V3(27, 17, 34), .plain, w)
        block(m, P(0, 9, -1), V3(35, 15, 18), .plain, w)
        // portico
        for x in [Float(-1), 0, 1] {
            m.arch(P(x * 6 - 2.1, 8, 22), P(x * 6 + 2.1, 8, 22), rise: 2.3, top: 3.6, dir: V3(0, 0, -6), .plain, w)
            block(m, P(x * 6, 5.5, 15.6), V3(4.2, 7, 0.4), .plain, V3(0.2, 0.16, 0.14))
        }
        for x in [Float(-9), -3, 3, 9] { block(m, P(x, 5.6, 19), V3(1.8, 7.4, 6), .plain, w) }
        block(m, P(0, 12, 19), V3(20.6, 1.3, 7), .plain, w * 0.96)
        gable(m, P(0, 18.4, 14), w: 14, l: 6, h: 5, yaw: 0, .plain, w * 0.97)
        for x in [Float(-7.5), 7.5] {
            block(m, P(x, 13.6, 20), V3(1.6, 2, 3.4), .iron, copper * 0.8)
            statue(m, P(x, 14.4, 20.4), 4, .iron, copper * 0.8)
        }
        windowsRow(m, V2(c.x - 9, c.y + 16.02), V2(c.x + 9, c.y + 16.02), y + 14, 2, 2.6, 3, out: V2(0, 1), pointed: true)
        for sx in [Float(-1), 1] {
            windowsRow(m, V2(c.x + sx * 17.5, c.y - 8), V2(c.x + sx * 17.5, c.y + 6), y + 5, 1.8, 6, 4, out: V2(sx, 0), pointed: true)
        }
        // domes: tall ovoid
        func dome(_ x: Float, _ z: Float, _ h: Float, _ r: Float, _ dr: Float) {
            shaft(m, P(x, h, z), r * 1.12, dr, 20, .plain, w)
            shaft(m, P(x, h + dr, z), r * 1.2, 0.6, 20, .plain, w * 0.95)
            for i in 0..<12 {
                let a = Float(i) * 0.5236
                block(
                    m, P(x + cos(a) * r * 1.13, h + dr * 0.55, z + sin(a) * r * 1.13), V3(r * 0.2, dr * 0.6, r * 0.2), .plain, dark, yaw: -a
                )
            }
            var pr: [V2] = []
            for i in 0...12 {
                let t = Float(i) / 12
                pr.append(V2(max(r * pow(max(0, 1 - pow(t, 2.1)), 0.62), r * 0.13), t * r * 2.05))
            }
            m.lathe(P(x, h + dr + 0.6, z), pr, 24, .plain, w)
            shaft(m, P(x, h + dr + r * 2, z), r * 0.17, r * 0.5, 8, .plain, w)
            m.lathe(P(x, h + dr + r * 2.5, z), [V2(r * 0.22, 0), V2(0.02, r * 0.45)], 8, .plain, w)
        }
        dome(0, -2, 18.5, 8.2, 8.5)
        for (x, z) in [(-12.5, 7), (12.5, 7), (-12.5, -11), (12.5, -11)] as [(Float, Float)] { dome(x, z, 17, 3.3, 3.6) }
        block(m, P(0, 21, -23), V3(7.5, 40, 7.5), .plain, w)
        for k in 0..<4 {
            let a = Float(k) * .pi / 2
            windowsRow(
                m, V2(c.x + cos(a) * 3.76 - sin(a) * 2, c.y - 23 + sin(a) * 3.76 + cos(a) * 2),
                V2(c.x + cos(a) * 3.76 + sin(a) * 2, c.y - 23 + sin(a) * 3.76 - cos(a) * 2), y + 31, 1.4, 7, 2, out: V2(cos(a), sin(a)),
                pointed: true)
        }
        m.lathe(P(0, 41, -23), [V2(4.2, 0), V2(4.4, 0.8), V2(3.3, 3), V2(1.2, 6), V2(0.05, 9)], 12, .plain, w)
        addBox(V2(c.x, c.y - 2), 36, 52)
        for s in [Float(-1), 1] { lamp(V2(c.x + s * 12, c.y + 32), 0, ch, big: true) }
    }

    func pantheon(_ ch: Chunk) {
        let c = V2(-50, 250), m = ch.base, yaw = -Float.pi / 2 - 0.12, f = headingVec(yaw), r = V2(f.y, -f.x)  // portico faces west
        func P(_ x: Float, _ y: Float, _ z: Float) -> V3 { v3(c + r * x + f * z, y + 0.16) }
        block(m, P(0, 1, 0), V3(40, 2, 48), .plain, pale, yaw: yaw)
        block(m, P(0, 10, -3), V3(17, 18, 40), .plain, stone, yaw: yaw)
        block(m, P(0, 10, -5), V3(38, 18, 16), .plain, stone, yaw: yaw)
        block(m, P(0, 18.6, -3), V3(18.4, 1.2, 41), .plain, pale, yaw: yaw)
        block(m, P(0, 18.6, -5), V3(39.4, 1.2, 17.4), .plain, pale, yaw: yaw)
        for z in [Float(22), 18] {
            for i in 0..<6 {
                let q = P(-7.5 + Float(i) * 3, 2, z)
                shaft(m, q, 0.85, 13.6, 12, .plain, pale, r2: 0.72)
                block(m, q + V3(0, 14, 0), V3(1.9, 1, 1.9), .plain, pale, yaw: yaw)
            }
        }
        block(m, P(0, 17.4, 20), V3(18.4, 2, 8), .plain, stone, yaw: yaw)
        gable(m, P(0, 18.4, 20), w: 18.6, l: 8.4, h: 4.6, yaw: yaw, .plain, pale)
        shaft(m, P(0, 19, -5), 9, 4, 28, .plain, stone)
        shaft(m, P(0, 23, -5), 6.6, 11, 24, .plain, stone)
        for i in 0..<20 {
            let a = Float(i) / 20 * 2 * .pi
            shaft(m, P(cos(a) * 8.2, 23, -5 + sin(a) * 8.2), 0.45, 8.5, 8, .plain, pale)
        }
        shaft(m, P(0, 31.4, -5), 9, 1.1, 28, .plain, pale)
        shaft(m, P(0, 32, -5), 6.8, 3.4, 24, .plain, stone)
        m.lathe(P(0, 35.3, -5), domeProfile(6.8, 8.5), 28, .zinc, V3(0.8, 0.85, 0.9), uRep: 4)
        shaft(m, P(0, 43.4, -5), 1.3, 3.4, 10, .plain, pale)
        m.lathe(P(0, 46.8, -5), [V2(1.4, 0), V2(0.05, 2.8)], 10, .plain, lead)
        addBox(c, 40, 48, yaw: yaw)
    }

    func invalides(_ ch: Chunk) {
        let c = V2(-680, -40), m = ch.base
        func P(_ x: Float, _ y: Float, _ z: Float) -> V3 { V3(c.x + x, y + 0.16, c.y + z) }
        // long north front
        wing(V2(c.x - 48, c.y - 40), V2(c.x + 48, c.y - 40), 12, ch, floors: 3)
        block(m, P(0, 9, -47), V3(14, 18, 4), .plain, stone)
        m.lathe(P(0, 18, -44), [V2(7, 0), V2(6.4, 3), V2(3, 5.6), V2(0.2, 6.4)], 4, .plain, lead)
        m.arch(P(-3, 6, -49.2), P(3, 6, -49.2), rise: 3, top: 5, dir: V3(0, 0, 2), .plain, pale)
        block(m, P(0, 4, -49), V3(6, 8, 0.4), .plain, V3(0.15, 0.24, 0.22))
        // dome church
        block(m, P(0, 9, 18), V3(26, 18, 26), .plain, stone)
        block(m, P(0, 18.4, 18), V3(27.4, 1.2, 27.4), .plain, pale)
        block(m, P(0, 21, 18), V3(17, 5, 17), .plain, stone)
        columnRow(m, P(-7, 0, 32.4), P(7, 0, 32.4), 6, 0.8, 9, pale)
        block(m, P(0, 9.6, 32), V3(16.6, 1.3, 3), .plain, pale)
        gable(m, P(0, 18.9, 31), w: 12, l: 2, h: 4, yaw: 0, .plain, pale)
        shaft(m, P(0, 23, 18), 7.6, 9, 24, .plain, stone)
        for i in 0..<16 {
            let a = Float(i) / 16 * 2 * .pi
            shaft(m, P(cos(a) * 8.4, 23.4, 18 + sin(a) * 8.4), 0.6, 8, 8, .plain, pale)
        }
        shaft(m, P(0, 31.6, 18), 9.2, 1.1, 24, .plain, pale)
        shaft(m, P(0, 32.6, 18), 7.4, 4, 24, .plain, stone)
        m.lathe(P(0, 36.6, 18), domeProfile(7.6, 10.5, 10, lantern: 0.18), 24, .gold, goldC)
        for i in 0..<12 {
            let a = Float(i) / 12 * 2 * .pi
            for k in 0..<6 {
                let p0 = domeProfile(7.75, 10.6, 6, lantern: 0.18)[k], p1 = domeProfile(7.75, 10.6, 6, lantern: 0.18)[k + 1]
                m.beam(
                    P(cos(a) * p0.x, 36.6 + p0.y, 18 + sin(a) * p0.x), P(cos(a) * p1.x, 36.6 + p1.y, 18 + sin(a) * p1.x), 0.4, .iron,
                    lead * 0.8)
            }
        }
        shaft(m, P(0, 47, 18), 1.5, 4.4, 10, .gold, goldC)
        m.lathe(P(0, 51.4, 18), [V2(1.5, 0), V2(0.05, 7)], 8, .gold, goldC)
        addBox(V2(c.x, c.y + 18), 27, 31)
        addBox(V2(c.x, c.y - 48), 14, 5)
        for x in [Float(-30), 30] { for z in 0..<5 { tree(V2(c.x + x, c.y - 20 + Float(z) * 14), ch, scale: 1) } }
    }

    /// long palace wing with a mansard roof, using the regular facade materials
    func wing(_ a: V2, _ b: V2, _ depth: Float, _ ch: Chunk, floors: Int) {
        let d = norm(b - a), n = perp(d) * depth * 0.5, m = ch.base
        let q = [a - n, b - n, b + n, a + n], yT = 5 + Float(floors) * 4
        for i in 0..<4 {
            let p0: V2 = q[i], p1: V2 = q[(i + 1) % 4]
            let mp: V2 = (p0 + p1) * 0.5, mc: V2 = (a + b) * 0.5
            let out: V2 = norm(mp - mc), L = dist(p0, p1), bays = max(1, (L / 4).rounded())
            m.wall(p0, p1, 0.16, 0.16, 5, 5, out: out, .plain, stone)
            for k in 0..<Int(bays) {
                let s = (Float(k) + 0.5) / bays
                let c = mix2(p0, p1, s), t = norm(p1 - p0)
                windowsRow(m, c - t, c + t, 0.6, 1.9, 3.1, 1, out: out, pointed: false)
            }
            let sh = Shell(), wc = V3(0.86, 0.82, 0.74)
            sh.far.wall(p0, p1, 5, 5, yT, yT, out: out, .facadeH, wc, u0: 0, u1: bays / 4, v0: Float(floors) / 4, v1: 0)
            for f in 0..<floors {
                for k in 0..<Int(bays) {
                    put(
                        sh, f == 0 ? kit.noble : kit.bay[0][0], mix2(p0, p1, (Float(k) + 0.5) / bays), out, 5 + Float(f) * 4,
                        V3(L / bays / 2.75, 4 / 3.15, 1), wc)
                }
            }
            close(sh, ch, [p0, p1], 5, yT, solid: yT)
            m.wall(p0 + out * 0.5, p1 + out * 0.5, yT - 0.2, yT - 0.2, yT + 0.6, yT + 0.6, out: out, .plain, pale)
            m.quad(
                v3(p0 + out * 0.5, yT + 0.6), v3(p1 + out * 0.5, yT + 0.6), v3(p1 - out * 0.4, yT + 0.6), v3(p0 - out * 0.4, yT + 0.6),
                .plain, pale, n: V3(0, 1, 0))
            let al: V2 = (p1 - p0) / L * 2.2, ou: V2 = out * 2.2
            let i0: V2 = p0 - ou + al, i1: V2 = p1 - ou - al
            var nn = simd_cross(v3(p1 - p0, 0), v3(i0 - p0, 5))
            if simd_dot(nn, v3(out, 0)) < 0 { nn = -nn }
            m.wall(p0, p1, yT + 0.5, yT + 0.5, yT + 0.6, yT + 0.6, out: out, .plain, pale)
            let A = v3(p0, yT + 0.6), B = v3(p1, yT + 0.6), C = v3(i1, yT + 5.6), D = v3(i0, yT + 5.6), r = L
            if simd_dot(simd_cross(B - A, D - A), v3(out, 0)) > 0 {
                m.quad(A, B, C, D, .slate, uv: (V2(0, 5.4), V2(r, 5.4), V2(r, 0), V2(0, 0)))
            } else {
                m.quad(B, A, D, C, .slate, uv: (V2(r, 5.4), V2(0, 5.4), V2(0, 0), V2(r, 0)))
            }
        }
        let e = d * 2.2, k = perp(d) * (depth * 0.5 - 2.2)
        m.flatPoly([a + e - k, b - e - k, b - e + k, a + e + k], { _ in yT + 5.6 }, .zinc, scale: 1)
        addPoly(q, top: yT + 5)
    }
    func pavilion(_ c: V2, _ s: Float, _ ch: Chunk) {
        let m = ch.base
        wing(c - V2(s / 2, 0), c + V2(s / 2, 0), s, ch, floors: 4)
        m.lathe(
            v3(c, 26.4), [V2(s * 0.5 - 2, 0), V2(s * 0.5 - 2.8, 3.6), V2(s * 0.5 - 4.6, 6), V2(s * 0.5 - 5.2, 6.3), V2(0.01, 6.5)], 4,
            .plain, lead * 0.85)
        columnRow(m, v3(c + V2(-s * 0.3, s * 0.5 + 0.4), 0.16), v3(c + V2(s * 0.3, s * 0.5 + 0.4), 0.16), 4, 0.5, 9, pale)
    }
    func louvre(_ ch: Chunk) {
        // U opened to the west, between Rivoli and the quay; its south wing follows the quay, which runs at an angle
        wing(V2(-318, -308), V2(-196, -276), 13, ch, floors: 3)
        wing(V2(-266, -264.4), V2(-196, -240.8), 13, ch, floors: 3)
        wing(V2(-196, -270), V2(-196, -236), 14, ch, floors: 3)
        pavilion(V2(-196, -252), 18, ch)
        pavilion(V2(-258, -292), 17, ch)
        pavilion(V2(-266, -267.5), 15, ch)
        basin(V2(-236, -270.5), 5, ch)
        let m = ch.base
        block(m, V3(-296, 1.6, -281), V3(3, 3, 6), .plain, pale)
        block(m, V3(-296, 3.95, -281), V3(1.1, 1.7, 3.6), .iron, copper * 0.5)
        statue(m, V3(-296, 4.35, -281), 3.4, .iron, copper * 0.5)
        addBox(V2(-296, -281), 3, 6)
        for (x, z) in [(-306, -274), (-306, -292), (-223, -273.5), (-223, -260), (-282, -290), (-282, -271)] as [(Float, Float)] {
            lamp(V2(x, z), 0, ch, big: true)
        }
    }

    func opera(_ ch: Chunk) {
        let c = V2(-335, -555), m = ch.base
        func P(_ x: Float, _ y: Float, _ z: Float) -> V3 { V3(c.x + x, y + 0.16, c.y + z) }
        block(m, P(0, 1, 2), V3(54, 2, 66), .plain, pale)
        for k in 0..<4 {
            block(m, P(0, 0.25 + 0.25 * Float(3 - k), 35.4 + Float(k) * 0.6), V3(40, 0.5 + 0.5 * Float(3 - k), 0.62), .plain, pale)
        }
        block(m, P(0, 11, 0), V3(44, 19, 56), .plain, stone)
        block(m, P(0, 10, -4), V3(54, 17, 22), .plain, stone)
        for i in 0..<7 {
            let x = -15 + Float(i) * 5  // arcade + loggia
            m.arch(P(x - 1.7, 6, 32), P(x + 1.7, 6, 32), rise: 1.8, top: 3, dir: V3(0, 0, -4), .plain, pale)
            block(m, P(x, 5, 28.2), V3(3.4, 6.4, 0.2), .plain, V3(0.13, 0.11, 0.1))
            windowsRow(
                m, V2(c.x + x - 1.5, c.y + 28.05), V2(c.x + x + 1.5, c.y + 28.05), 10.5, 2.4, 6, 1, out: V2(0, 1), col: V3(0.2, 0.16, 0.13))
        }
        for i in 0..<8 {
            let x = -17.5 + Float(i) * 5
            block(m, P(x, 5.4, 30), V3(1.6, 7, 4), .plain, pale)
            for o in [Float(-0.55), 0.55] { shaft(m, P(x + o, 9.4, 31.2), 0.42, 8.2, 10, .plain, pale) }
        }
        block(m, P(0, 9.2, 30), V3(38, 0.7, 5), .plain, pale)
        block(m, P(0, 18.6, 29.6), V3(40, 2.4, 6), .plain, stone)
        block(m, P(0, 20.2, 29.6), V3(41, 0.8, 7), .plain, pale)
        for i in 0..<7 { m.lathe(P(-15 + Float(i) * 5, 18.6, 32.8), [V2(0.55, -0.5), V2(0.7, 0), V2(0.1, 0.7)], 8, .gold, goldC) }
        for s in [Float(-1), 1] {
            block(m, P(s * 17.5, 21.6, 30), V3(4, 2, 4), .plain, pale)
            statue(m, P(s * 17.5, 22.6, 30), 6, .gold, goldC)
            statue(m, P(s * 17.5 + 1.4, 22.6, 30), 4.6, .gold, goldC)
        }
        shaft(m, P(0, 20.5, 4), 14, 4.5, 32, .plain, stone)
        m.lathe(
            P(0, 25, 4), [V2(14.6, 0), V2(14, 2), V2(11.5, 5), V2(7.5, 7.4), V2(2.2, 8.6), V2(2.2, 11), V2(0.1, 13)], 32, .iron, copper)
        gable(m, P(0, 20.5, -16), w: 34, l: 22, h: 14, yaw: .pi / 2, .plain, copper * 0.9, end: stone)
        statue(m, P(0, 34, -6), 7, .gold, goldC)
        for s in [Float(-1), 1] { m.lathe(P(s * 26, 18.5, -4), domeProfile(6, 5), 16, .iron, copper) }
        addBox(V2(c.x, c.y + 1), 54, 68)
    }

    func madeleine(_ ch: Chunk) {
        let c = V2(-501, -531), m = ch.base, w: Float = 32, l: Float = 60, h: Float = 14
        func P(_ x: Float, _ y: Float, _ z: Float) -> V3 { V3(c.x + x, y + 0.16, c.y + z) }
        for k in 0..<4 { block(m, P(0, 0.4 + 0.75 * Float(k), 0), V3(w + 7 - Float(k) * 1.6, 0.8, l + 9 - Float(k) * 2), .plain, pale) }
        block(m, P(0, 3 + h / 2, 0), V3(w - 8, h, l - 9), .plain, stone)
        block(m, P(0, 7.5, l / 2 - 4.3), V3(5, 9, 0.3), .iron, V3(0.16, 0.2, 0.17))
        columnRow(m, P(-w / 2 + 1.4, 3, l / 2 - 1.4), P(w / 2 - 1.4, 3, l / 2 - 1.4), 8, 1.0, h, pale)
        columnRow(m, P(-w / 2 + 1.4, 3, -l / 2 + 1.4), P(w / 2 - 1.4, 3, -l / 2 + 1.4), 8, 1.0, h, pale)
        for s in [Float(-1), 1] {
            columnRow(m, P(s * (w / 2 - 1.4), 3, l / 2 - 5.4), P(s * (w / 2 - 1.4), 3, -l / 2 + 5.4), 13, 1.0, h, pale)
        }
        block(m, P(0, 4 + h, 0), V3(w + 0.6, 2.4, l + 0.6), .plain, stone)
        block(m, P(0, 5.4 + h, 0), V3(w + 1.8, 0.7, l + 1.8), .plain, pale)
        gable(m, P(0, 5.7 + h, 0), w: w + 1.6, l: l + 1.6, h: 6.4, yaw: 0, .plain, lead, end: pale)
        for i in 0..<9 {
            let x = Float(i - 4)
            statue(m, P(x * 2.6, 5.9 + h, l / 2 + 0.95), 4.6 - abs(x) * 0.75, .plain, stone)
        }
        addBox(c, w + 5, l + 6)
    }

    func windmill(_ c: V2, _ ch: Chunk) {
        let m = ch.base, y = g(c) + 0.16, wood = V3(0.30, 0.22, 0.17)
        shaft(m, v3(c, y), 6.2, 4.5, 12, .plain, V3(0.90, 0.83, 0.70))
        shaft(m, v3(c, y + 4.5), 6.8, 0.5, 12, .plain, wood)
        m.lathe(v3(c, y + 5), [V2(4.4, 0), V2(3.2, 9)], 8, .plain, wood)
        m.lathe(v3(c, y + 14), [V2(3.9, 0), V2(3.4, 1.6), V2(1.8, 3.4), V2(0.1, 4.4)], 8, .plain, V3(0.16, 0.30, 0.33))
        for k in 0..<6 {
            let a = Float(k) * 1.047
            block(m, v3(c + V2(cos(a), sin(a)) * 6.2, y + 2.4), V3(0.3, 2.2, 1.5), .lamp, V3(1, 0.8, 0.5), yaw: -a)
        }
        let sails = Mesh()
        for k in 0..<4 {
            let a = Float(k) * .pi / 2 + 0.4, d = V3(cos(a), sin(a), 0), e = V3(-sin(a), cos(a), 0)
            sails.beam(V3(0, 0, 0), d * 11, 0.3, .plain, wood * 1.4)
            for s in 2..<11 { sails.beam(d * Float(s), d * Float(s) + e * 2, 0.12, .plain, wood * 1.5) }
            sails.beam(d * 2 + e * 2, d * 10.8 + e * 2, 0.14, .plain, wood * 1.5)
            sails.quad(
                d * 2 + V3(0, 0, 0.1), d * 10.6 + V3(0, 0, 0.1), d * 10.6 + e * 1.9 + V3(0, 0, 0.1), d * 2 + e * 1.9 + V3(0, 0, 0.1),
                .plain, V3(0.93, 0.87, 0.72))
            sails.quad(d * 10.6, d * 2, d * 2 + e * 1.9, d * 10.6 + e * 1.9, .plain, V3(0.93, 0.87, 0.72))
        }
        let n = Node(geometry: sails.geo())
        n.simdPosition = v3(c + V2(0, 4.6), y + 14.5)
        root.addChildNode(n)
        spinners.append((n, 0.45))
        addCircle(c, 6.4)
    }

    func gare(_ ch: Chunk) {
        let c = V2(145, -800), m = ch.base  // clear of the boulevard that cuts the corner of its square
        func P(_ x: Float, _ y: Float, _ z: Float) -> V3 { V3(c.x + x, y + g(c) + 0.16, c.y + z) }
        block(m, P(0, 9, -10), V3(64, 18, 44), .plain, stone)
        block(m, P(0, 13, 10), V3(24, 26, 8), .plain, stone)
        gable(m, P(0, 26, 10), w: 26, l: 9, h: 6, yaw: 0, .plain, pale)
        gable(m, P(0, 18, -12), w: 52, l: 42, h: 9, yaw: 0, .zinc, V3(0.8, 0.85, 0.9))
        for (x, w, h) in [(0, 14, 13), (-22, 10, 8), (22, 10, 8)] as [(Float, Float, Float)] {
            let z: Float = x == 0 ? 14.1 : 12.1
            block(m, P(x, h / 2 + 1, z - 0.2), V3(w, h, 0.3), .glassWin, V3(0.18, 0.24, 0.28))
            m.arch(
                P(x - w / 2, h + 1, z - 0.3), P(x + w / 2, h + 1, z - 0.3), rise: w / 2, top: w / 2 + 1.5, dir: V3(0, 0, 0.6), .plain, pale)
            for k in 1..<5 { block(m, P(x - w / 2 + w * Float(k) / 5, h / 2 + 1, z), V3(0.25, h, 0.2), .iron, V3(0.1, 0.12, 0.12)) }
        }
        for x in [Float(-32), -11.5, 11.5, 32] {
            block(m, P(x, 11, 13), V3(2.4, 22, 3), .plain, pale)
            statue(m, P(x, 22, 13), 4.4, .plain, pale)
        }
        for x in [Float(-22), 22] { block(m, P(x, 9, 11.5), V3(21, 18, 0.8), .plain, stone * 0.98) }
        m.lathe(P(0, 21.5, 14.2), [V2(0.01, 0), V2(1.6, 0.01)], 20, .lamp, V3(1, 0.95, 0.8))
        addBox(V2(c.x, c.y - 9), 66, 48)
    }

    func towerBlock(_ ch: Chunk) {  // invented office tower
        let c = V2(-525, 335), m = ch.base
        for k in 0..<30 {
            let y = 8 + Float(k) * 3.6, tw = 1 - Float(max(0, k - 24)) * 0.05
            block(m, v3(c, y + 1.3), V3(24 * tw, 2.7, 38 * tw), .glassWin, V3(0.13, 0.16, 0.2), yaw: 0.25 + Float(k) * 0.006)
            block(m, v3(c, y + 3.15), V3(25 * tw, 0.9, 39 * tw), .plain, V3(0.36, 0.33, 0.30), yaw: 0.25 + Float(k) * 0.006)
        }
        block(m, v3(c, 4), V3(46, 7.6, 58), .plain, V3(0.75, 0.73, 0.68), yaw: 0.25)
        block(m, v3(c, 8), V3(48, 0.7, 60), .plain, pale, yaw: 0.25)
        for i in 0..<6 {
            block(
                m, v3(c + V2(6.0, 24) + V2(cos(-0.25), sin(-0.25)) * (Float(i) * 7 - 24), 3), V3(5.4, 4, 12.2), .glassWin,
                V3(0.2, 0.25, 0.28), yaw: 0.25)
        }
        shaft(m, v3(c, 114), 0.4, 14, 6, .iron, dark)
        addBox(c, 46, 58, yaw: 0.25)
    }
}

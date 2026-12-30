import Foundation
import simd

/// lights for people on foot, one at each end of a crossing
struct WalkLight { var p: V3, h: Float, node: Int, edge: Int }

/// The boulevard, arranged by hand. South pavement: n = 8.5 ... 14.1, north pavement the same with a minus sign; people walk along n = 11.9.
extension Street {
    static func dress(_ c: City) {
        let W = c.world, east = headingOf(d), south = headingOf(r)
        var g = RNG(6031)
        func add(_ m: Model) -> Int { W.add(m) }
        func lift(_ p: V2, _ n: Float) -> Float { c.g(p) + (abs(n) > 8.5 ? 0.16 - c.dip(p) : 0) }
        func put(_ m: Int, _ s: Float, _ n: Float, _ yaw: Float, y: Float = 0, tint: V3 = V3(1, 1, 1), scale: Float = 1) {
            let p = at(s, n), q = v3(p, lift(p, n) + y)
            c.placed.append(
                Placed(
                    model: m, inst: SInst.at(q, yaw: yaw, scale: V3(scale, scale, scale), tint: tint, seed: g.f()), p: q,
                    r: W.models[m].radius * scale))
        }
        func tilt(_ m: Int, _ s: Float, _ n: Float, _ z: V3, _ up: V3, y: Float = 0, tint: V3 = V3(1, 1, 1)) {
            let p = at(s, n), q = v3(p, lift(p, n) + y), Y = simd_normalize(up), X = simd_normalize(simd_cross(Y, z)), Z = simd_cross(X, Y)
            c.placed.append(Placed(model: m, inst: SInst.axes(X, Y, Z, q, tint: tint, seed: g.f()), p: q, r: W.models[m].radius))
        }
        func round(_ s: Float, _ n: Float, _ r: Float) { c.addCircle(at(s, n), r) }
        /// towards the houses and towards the road on the side where n lies
        func house(_ n: Float) -> Float { n > 0 ? south : south + .pi }
        func road(_ n: Float) -> Float { n > 0 ? south + .pi : south }
        let bol = c.mBollard,
            sign = [
                add(Craft.sign((0, 2), (6, 2))), add(Craft.sign((3, 2), (7, 2), round: true)), add(Craft.sign((2, 2), nil)),
                add(Craft.sign((4, 2), nil))
            ], meter = add(Craft.meter()), post = add(Craft.letters()), walk = add(Craft.walkLight()), hoop = add(Craft.hoopModel()),
            bikes = (0..<3).map { add(Craft.bicycle($0)) }
        let plates = (0..<3).map { add(Craft.plate($0)) }, drain = add(Craft.drain()), studs = add(Craft.studs()),
            boards = (0..<2).map { add(Craft.board($0)) }, barrier = add(Craft.barrier()), names = (0..<6).map { add(Craft.name($0)) }

        // MARK: crossings
        for z in zebras {
            for sg in [Float(-1), 1] {
                for k in 0..<5 {
                    let s = z + (Float(k) - 2) * 0.605, n = sg * 9.12
                    if owned(c, s, n) {
                        let p0 = at(s, sg * 8.93), p1 = at(s, sg * 9.31), h0 = 0.16 - c.dip(p0), h1 = 0.16 - c.dip(p1),
                            z3 = v3(r * sg, (h1 - h0) / 0.38)
                        tilt(studs, s, n, simd_normalize(z3), simd_cross(simd_normalize(z3), v3(d, 0) * sg), y: 0.0035)
                    }
                }
            }
        }
        for (s, n) in [
            (Float(18.9), Float(9.15)), (20.4, 9.0), (77.0, -8.95), (82.0, -8.95), (81.7, 8.95), (83.1, 8.95), (54.2, -8.95), (55.6, -8.95),
            (57.0, -8.95), (115.4, -8.95), (116.8, -8.95), (54.9, 8.95), (56.2, 8.95), (134.0, 8.95), (135.3, 8.95), (14.6, -8.95),
            (21.8, -8.95), (23.2, -8.95), (142.6, -9.0)
        ] {
            put(bol, s, n, 0)
            round(s, n, 0.07)
        }
        for (s, n, node, edge, h) in [
            (Float(19.6), Float(-9.3), 0, 0, road(-1)), (19.5, 9.35, 0, 0, road(1)), (137.4, 9.7, 1, 3, road(1)),
            (141.3, -9.35, 1, 3, road(-1))
        ] {
            let nd = [a, b].map { q in c.roads.nodes.indices.min { dist(c.roads.nodes[$0].p, q) < dist(c.roads.nodes[$1].p, q) }! }[node],
                eg = c.roads.nodes[nd].edges.first { owns(c, $0) } ?? 0
            _ = edge
            put(walk, s, n, h)
            round(s, n, 0.10)
            let p = at(s, n)
            c.walks.append(WalkLight(p: v3(p, lift(p, n)), h: h, node: nd, edge: eg))
        }

        // MARK: north pavement. Before the two rows of tables at s 51 ... 61 nothing stands far in from the kerb: people have to get past there
        for (s, k, o, l) in [
            (Float(70.2), 1, Float(1), Float(0.07)), (71.2, 0, -1, -0.06), (72.2, 2, 1, 0.08), (98.2, 0, 1, 0.07), (99.2, 1, -1, 0.05)
        ] { stand(s, -1, k, o, l) }
        if c.mCabinet >= 0 {
            put(c.mCabinet, 64.6, -9.15, house(-1))
            round(64.6, -9.15, 0.32)
            put(c.mCabinet, 41.6, 9.15, house(1))
            round(41.6, 9.15, 0.32)
            put(c.mCabinet, 127.4, 9.15, house(1))
            round(127.4, 9.15, 0.32)
        }
        put(post, 66.7, -9.05, house(-1))
        round(66.7, -9.05, 0.25)
        put(sign[0], 61.4, -8.95, east + 0.12)
        put(meter, 87.0, -9.15, house(-1))
        round(87.0, -9.15, 0.22)
        put(sign[0], 98.9 + 1.4, -8.95, east)
        put(sign[2], 81.1, -8.92, east)
        seat(88.6, -1)
        seat(90.7, -1)
        put(c.mMorris, 93.5, -10.05, 0.5)
        round(93.5, -10.05, 0.85)
        put(c.mKiosk, 104.6, -9.95, house(-1))
        c.addPoly(c.rect(at(104.6, -9.95), 3.3, 1.9, house(-1)), top: 3)
        for (s, n) in [(Float(76.1), Float(-9.2)), (108.9, -9.15), (56.3, -9.2)] { c.prop(2, at(s, n), house(-1)) }

        // MARK: south pavement
        for (s, k, o, l) in [
            (Float(31.6), 0, Float(-1), Float(0.06)), (32.6, 2, 1, -0.08), (33.6, 1, 1, 0.07), (103.4, 1, -1, 0.07), (104.4, 2, 1, 0.05),
            (105.4, 0, 1, -0.07), (106.4, -1, 1, 0)
        ] { stand(s, 1, k, o, l) }
        seat(38.4, 1)
        seat(40.0 + 3.6, 1)
        seat(96.6, 1)
        seat(121.6, 1)
        put(sign[0], 48.6, 8.95, headingOf(-d))
        put(sign[1], 113.6, 8.95, headingOf(-d))
        put(sign[3], 102.7, 8.95, headingOf(-d))
        put(meter, 50.4, 9.15, house(1))
        round(50.4, 9.15, 0.22)
        put(meter, 126.0, 9.15, house(1))
        round(126.0, 9.15, 0.22)
        put(post, 91.4, 9.05, house(1))
        round(91.4, 9.05, 0.25)
        put(c.mFountain, 111.6, 10.0, 0.3)
        round(111.6, 10.0, 0.5)
        for (s, n, y) in [(Float(57.0), Float(12.8), Float(-0.5)), (129.0, 12.8, -0.3)] {
            put(boards[s > 100 ? 0 : 1], s, n, east + y)
            round(s, n, 0.28)
        }
        for (s, n) in [(Float(21.8), Float(9.15)), (49.4, 9.2), (85.0, 9.15), (107.6, 9.15), (132.6, 9.15)] {
            c.prop(2, at(s, n), house(1))
        }
        // a delivery being unloaded
        for (k, s, n, y) in [
            (6, Float(116.2), Float(9.35), Float(0.2)), (6, 116.95, 9.45, -0.1), (7, 117.9, 9.40, 0.5), (6, 116.5, 9.95, 1.7),
            (7, 120.0, 9.2, 2.0)
        ] { c.prop(k, at(s, n), east + y) }
        put(add(Craft.trolley()), 115.35, 9.75, east + 0.5)
        round(115.35, 9.75, 0.2)
        // small works: a hole in the pavement, fenced off
        let wm = c.chunk(at(29, 0)).detail
        do {
            let s0: Float = 26.4, s1: Float = 29.6, n0: Float = 9.05, n1: Float = 10.95
            for (s, n, y) in [
                ((s0 + s1) / 2, n0 - 0.15, Float(0)), ((s0 + s1) / 2, n1 + 0.1, 0.03), (s0 - 0.1, (n0 + n1) / 2, .pi / 2),
                (s1 + 0.1, (n0 + n1) / 2, .pi / 2 + 0.05)
            ] {
                put(barrier, s, n, south + y)
                let e = headingVec(south + y + .pi / 2) * 1.1
                c.addSeg(at(s, n) - e, at(s, n) + e, 0.06)
            }
            flat(wm, 27.5, 10.0, 1.7, 1.25, 0.05, .soil, V3(0.8, 0.75, 0.7), 0.1615, V2(0, 0), V2(1.7, 1.25))
            for (o, l, w, y) in [
                (V2(27.5, 9.37), Float(1.78), Float(0.05), Float(0.05)), (V2(27.5, 10.63), 1.78, 0.05, 0.05),
                (V2(26.65, 10.0), 0.05, 1.28, 0.05), (V2(28.35, 10.0), 0.05, 1.28, 0.05)
            ] { flat(wm, o.x, o.y, l, w, y, .mark, V3(0.02, 0.02, 0.021), 0.163, V2(0, 0), V2(1, 1)) }
            let h = v3(at(28.88, 10.25), 0.16)
            let hp: [[V3]] = (0...9).map { i in
                let f = Float(i) / 9
                return (0..<28).map { j in
                    let a = Float(j) / 28 * 2 * .pi, x = cos(a), z = -sin(a)
                    let lump = 0.5 * sin(x * 3.1 + 1) * cos(z * 2.7) + 0.3 * sin(x * 7 + z * 5 + f * 6), R = 0.45 * (1 + 0.16 * lump),
                        t = 1 - f,
                        y =
                            0.27 * (f < 0.5 ? f * 1.05 : 0.525 + 0.475 * (1 - pow(2 * (1 - f), 1.7))) * (1 + 0.20 * lump * t) + 0.014
                            * sin(x * t * 21 + 2) * sin(z * t * 17) * min(t * 3, 1)
                    return h + V3(x * R * t + 0.05 * f, max(y, 0), z * R * t * 0.86)
                }
            }
            c.stand(
                (0..<12).map {
                    let a = Float($0) / 6 * .pi
                    return at(28.89 + cos(a) * 0.52, 10.25 + sin(a) * 0.46)
                }, 0, 0.5)
            c.stand([at(26.72, 9.22), at(27.78, 9.22), at(27.78, 9.38), at(26.72, 9.38)], 0, 0.6)
            wm.weave(hp, .sand, wrap: true, uv: { i, j in V2(hp[i][j % 28].x - h.x, hp[i][j % 28].z - h.z) }) { i, j in
                (V3(0.74, 0.69, 0.60) * (0.86 + 0.14 * Float(i) / 9), i == 0 ? 0.6 : 1)
            }
            for k in 0..<9 {
                let q = at(26.9 + Float(k % 3) * 0.34 + g.r(-0.02, 0.02), 9.28 + Float(k / 3) * 0.02)
                wm.soft(
                    v3(q, 0.215 + Float(k / 3) * 0.105), V3(0.155, 0.050, 0.10), 0.008, .dressed, V3(0.62, 0.60, 0.57) * g.r(0.8, 1.1),
                    yaw: east + g.r(-0.06, 0.06))
            }
        }
        for (s, n) in [(Float(26.0), Float(8.85)), (30.1, 8.9), (30.0, 11.1)] { c.prop(9, at(s, n), g.r(0, 6)) }

        // MARK: ironwork in the ground
        for (s, n) in [
            (Float(25.8), Float(4.6)), (50.1, 5.1), (65.7, -3.7), (88.7, 3.8), (103.3, -5.0), (44.2, -1.1), (121.5, 1.4), (9.2, -3.0),
            (145.4, 4.8)
        ] { put(c.mHole, s, n, g.r(0, 6), y: 0.003) }
        for (k, s, n) in [
            (0, Float(22.8), Float(12.4)), (2, 36.4, 11.2), (1, 39.9, 9.9), (0, 44.7, 13.0), (1, 45.6, 12.4), (2, 59.6, -12.9),
            (0, 67.8, -11.0), (1, 70.4, -10.1), (1, 78.4, -12.4), (0, 87.0, -12.7), (2, 95.0, -11.6), (1, 100.4, -12.9), (0, 113.6, -10.9),
            (0, 87.3, 12.0), (2, 93.2, 11.4), (1, 95.3, 9.9), (0, 106.6, 12.6), (1, 114.4, 11.0), (2, 123.3, 12.5), (0, 136.0, 12.0)
        ] { put(plates[k], s, n, east + g.r(-0.02, 0.02), y: 0.001) }
        for (s, n) in [(Float(24.0), Float(1)), (61.8, -1), (86.8, -1), (110.4, -1), (52.6, 1), (92.6, 1), (124.6, 1)] {
            let p = at(s, n * 8.5)
            let q = v3(p, c.g(p))
            c.placed.append(Placed(model: drain, inst: SInst.at(q, yaw: house(n), seed: g.f()), p: q, r: 1))
        }

        // MARK: names of the streets, on the corners of the houses
        for (f, blk) in c.blocks.enumerated() where block(c, blk.face) {
            _ = f
            let F = blk.facade
            for i in F.indices {
                let p = F[i], q = F[(i + 1) % F.count]
                if abs(abs(Street.n(p)) - 14.1) > 0.5 || abs(abs(Street.n(q)) - 14.1) > 0.5 || dist(p, q) < 8 { continue }
                let u = norm(q - p), o = -perp(u)
                for (e, t) in [(p, Float(1)), (q, -1)] where s(e) > 5 && s(e) < 146 {
                    let w = e + u * (t * 2.75) + o * 0.03
                    c.placed.append(
                        Placed(
                            model: names[0], inst: SInst.at(v3(w, c.g(w) + 5.30), yaw: headingOf(o), scale: V3(0.82, 0.82, 0.9), seed: 0),
                            p: v3(w, 5.3), r: 0.5))
                }
            }
        }
        marks(c)
        litter(c, &g)

        // MARK: dropped things, and notices taped to the lamp posts
        let scrap = (0..<4).map { add(Craft.scrap($0)) }
        func lie(_ k: Int, _ s: Float, _ n: Float, _ r: Float) {
            let a = g.r(0, 6.283)
            tilt(scrap[k], s, n, V3(0, 1, 0), V3(cos(a), 0.02, sin(a)), y: r)
        }
        for (k, s, n, r) in [
            (1, Float(75.3), Float(-8.25), Float(0.033)), (0, 109.6, -8.3, 0.036), (1, 50.2, 8.3, 0.033), (0, 26.0, 12.9, 0.036),
            (2, 134.4, 8.32, 0.038), (1, 98.1, 9.1, 0.033), (0, 61.0, -13.7, 0.036)
        ] { lie(k, s, n, r) }
        for (k, s, n) in [
            (0, Float(38.9), Float(10.35)), (2, 76.45, -9.5), (2, 76.56, -9.42), (0, 107.95, 9.4), (0, 121.0, 10.3), (3, 76.0, -9.75),
            (3, 49.7, 9.65), (3, 33.0, 8.35), (3, 90.2, -8.3), (3, 118.9, 13.6), (3, 101.1, 13.7)
        ] { put(scrap[k], s, n, g.r(0, 6)) }
        for (s, n, k, y, a) in [
            (Float(35.4), Float(9.2), 1, Float(1.52), Float(2.6)), (94, 9.2, 0, 1.45, -2.4), (68.6, -9.2, 0, 1.50, 1.0),
            (101.6, -9.2, 1, 1.55, 2.2), (124.1, 9.2, 1, 1.48, 0.7)
        ] {
            let p0 = at(s, n), near = c.lamps.map { V2($0.x, $0.z) }.min { dist($0, p0) < dist($1, p0) } ?? p0
            if dist(near, p0) > 2 { continue }
            let p = near, o = v3(p, lift(p, n)), m = c.chunk(p).detail, u = Craft.cut(k == 0 ? 1536 : 1792, 1216, 256, 320), N = 8,
                R: Float = 0.0805, a = house(n) + a * 0.14
            for i in 0..<N {
                let t0 = Float(i) / Float(N), t1 = Float(i + 1) / Float(N), a0 = a + (t0 - 0.5) * 2.5, a1 = a + (t1 - 0.5) * 2.5
                func P(_ q: Float, _ h: Float) -> V3 { o + V3(sin(q) * R, y + h, cos(q) * R) }
                let i0 = m.add(P(a0, -0.131), V3(sin(a0), 0, cos(a0)), V2(mix(u.0, u.2, t0), u.3), V3(0.9, 0.88, 0.82)),
                    i1 = m.add(P(a1, -0.131), V3(sin(a1), 0, cos(a1)), V2(mix(u.0, u.2, t1), u.3), V3(0.9, 0.88, 0.82)),
                    i2 = m.add(P(a1, 0.131), V3(sin(a1), 0, cos(a1)), V2(mix(u.0, u.2, t1), u.1), V3(0.9, 0.88, 0.82)),
                    i3 = m.add(P(a0, 0.131), V3(sin(a0), 0, cos(a0)), V2(mix(u.0, u.2, t0), u.1), V3(0.9, 0.88, 0.82))
                m.tri(i0, i1, i2, .print)
                m.tri(i0, i2, i3, .print)
            }
        }

        /// a hoop at right angles to the kerb with a bicycle leaning on it; k < 0: nobody parked here
        func stand(_ s: Float, _ sd: Float, _ k: Int, _ o: Float, _ lean: Float) {
            let n = sd * 9.55
            put(hoop, s, n, house(sd))
            c.addSeg(at(s, n - 0.4), at(s, n + 0.4), 0.10)
            if k < 0 { return }
            let f = v3(r * o, 0), side: Float = lean > 0 ? -1 : 1
            tilt(bikes[k], s + side * (0.13 + abs(lean) * 0.4), n + sd * g.r(-0.02, 0.10), f, V3(0, 1, 0) + v3(d, 0) * tan(lean) * 1.0)
        }
        func seat(_ s: Float, _ sd: Float) {
            let p = at(s, sd * 9.75)
            put(c.mBench, s, sd * 9.75, east)
            let e = d * 0.9
            c.addSeg(p - e, p + e, 0.4, top: City.seat)
        }
    }
    /// is this place on a pavement of one of the blocks along the street?
    static func owned(_ c: City, _ s: Float, _ n: Float) -> Bool {
        let p = at(s, n)
        return c.blocks.contains { block(c, $0.face) && polyContains($0.curb, p) }
    }
    /// a flat piece on the ground: l along the street, w across, turned by `turn`; uv goes from u0 to u1
    static func flat(
        _ m: Mesh, _ s: Float, _ n: Float, _ l: Float, _ w: Float, _ turn: Float, _ mat: M, _ col: V3, _ y: Float, _ u0: V2, _ u1: V2
    ) {
        let ct = cos(turn), sn = sin(turn),
            q = [V2(-l, -w), V2(l, -w), V2(l, w), V2(-l, w)].map { x -> V3 in
                v3(at(s + (x.x * ct - x.y * sn) * 0.5, n + (x.x * sn + x.y * ct) * 0.5), y)
            }
        m.quad(q[0], q[1], q[2], q[3], mat, col, uv: (V2(u0.x, u0.y), V2(u1.x, u0.y), V2(u1.x, u1.y), V2(u0.x, u1.y)), n: V3(0, 1, 0))
    }

    // MARK: paint
    static func marks(_ c: City) {
        let E = c.roads.edges.indices.filter { !c.roads.edges[$0].dead && owns(c, $0) }.map {
            ($0, s(c.roads.nodes[c.roads.edges[$0].a].p), s(c.roads.nodes[c.roads.edges[$0].b].p))
        }.sorted { $0.1 < $1.1 }
        var g = RNG(77)
        func line(_ s0: Float, _ s1: Float, _ n: Float, _ w: Float = 0.12, dash: Float = 0, gap: Float = 0, worn: Float = 0.3) {
            var x = s0
            while x < s1 - 0.05 {
                let e = dash > 0 ? min(x + dash, s1) : min(x + 4, s1), mid = (x + e) / 2
                if let k = E.first(where: { mid >= $0.1 && mid < $0.2 }) {
                    c.paint(c.chunk(at(mid, 0)).detail, k.0, mid - k.1, n, e - x, w, worn: worn + g.r(-0.08, 0.10))
                }
                x = e + gap
            }
        }
        // middle of the road, lanes, edge of the parked cars
        line(20.6, 30.0, 0, worn: 0.22)
        line(34, 63, 0, dash: 3, gap: 1.33, worn: 0.34)
        line(64, 76.6, 0, worn: 0.26)
        line(82.2, 118, 0, dash: 3, gap: 1.33, worn: 0.36)
        line(119, 135.3, 0, worn: 0.24)
        for n in [Float(3.7), -3.7] {
            line(20.6, 32, n, worn: 0.3)
            line(34, 76.5, n, dash: 1.5, gap: 5, worn: 0.42)
            line(82.4, 122, n, dash: 1.5, gap: 5, worn: 0.38)
            line(124, 135.3, n, worn: 0.3)
        }
        func bays(_ s0: Float, _ s1: Float, _ n: Float, _ at: [Float]) {
            let sg: Float = n > 0 ? 1 : -1
            line(s0, s1, n, 0.10, dash: 0.5, gap: 0.5, worn: 0.45)
            for x in at {
                if let k = E.first(where: { x >= $0.1 && x < $0.2 }) {
                    let m = c.chunk(Street.at(x, 0)).detail
                    c.paint(m, k.0, x - k.1, n + sg * 0.95, 0.10, 1.9, worn: 0.45)
                    c.paint(m, k.0, x - k.1, n, 0.9, 0.10, worn: 0.35)
                }
            }
        }
        bays(61.2, 74.0, -6.42, [61.2, 67.6, 74.0])
        bays(86.8, 112.4, -6.42, [86.8, 93.2, 99.6, 106.0, 112.4])
        bays(32.1, 51.3, 6.42, [32.1, 38.5, 44.9, 51.3])
        bays(84.8, 110.4, 6.42, [84.8, 91.2, 97.6, 104.0, 110.4])
        bays(123.1, 133.0, 6.42, [123.1, 129.5])
        // painted pictures. up: the way the top of the picture points along the street
        func pic(_ i: Int, _ s: Float, _ n: Float, _ l: Float, _ w: Float, _ up: Float, worn: Float = 0.3) {
            let m = c.chunk(at(s, 0)).detail, k = m.ao
            m.ao = 1 - worn
            defer { m.ao = k }
            let u = Float(i % 4) / 4, v = Float(i / 4) / 2, X = v3(r * up, 0) * (w / 2), Y = v3(d * up, 0) * (l / 2),
                o = v3(at(s, n), c.g(at(s, n)) + 0.006)
            m.quad(
                o - X - Y, o + X - Y, o + X + Y, o - X + Y, .stencil, City.white * 1.05,
                uv: (V2(u, v + 0.5), V2(u + 0.25, v + 0.5), V2(u + 0.25, v), V2(u, v)))
        }
        for (s, n, up) in [
            (Float(41), Float(5.35), Float(1)), (86.5, 5.35, 1), (112, 5.35, 1), (109, -5.35, -1), (70, -5.35, -1), (29.5, -5.35, -1)
        ] {
            pic(4, s, n, 1.7, 1.5, up, worn: 0.34)
            pic(5, s + up * 1.75, n, 1.5, 1.5, up, worn: 0.38)
        }
        for s in [Float(121), 130] {
            pic(0, s, 2.05, 4.2, 1.9, 1, worn: 0.30)
            pic(3, s, 5.3, 4.2, 1.9, 1, worn: 0.36)
        }
        for s in [Float(25.8), 38.5] {
            pic(0, s, -2.05, 4.2, 1.9, -1, worn: 0.34)
            pic(3, s, -5.3, 4.2, 1.9, -1, worn: 0.32)
        }
        // the delivery bay: broken yellow-white frame and lettering read from the road
        line(111.6, 122.2, 6.42, 0.14, worn: 0.25)
        for x in [Float(111.6), 122.2] {
            if let k = E.first(where: { x >= $0.1 && x < $0.2 }) {
                c.paint(c.chunk(at(x, 0)).detail, k.0, x - k.1, 7.4, 0.14, 1.95, worn: 0.3)
            }
        }
        if let k = E.first(where: { 117 >= $0.1 && 117 < $0.2 }) {
            let m = c.chunk(at(117, 0)).detail, L = (Float(10.4) * 10.4 + 1.8 * 1.8).squareRoot(), t = atan2(Float(1.8), Float(10.4))
            c.paint(m, k.0, 116.9 - k.1, 7.38, L, 0.10, worn: 0.42, turn: t)
            c.paint(m, k.0, 116.9 - k.1, 7.38, L, 0.10, worn: 0.42, turn: -t)
        }
        do {
            let m = c.chunk(at(117, 0)).detail, k = m.ao
            m.ao = 0.72
            let o = v3(at(116.9, 5.72), 0.006), X = v3(d, 0) * -2.3, Y = v3(r, 0) * 0.62
            _ = o
            let q = v3(at(116.9, 5.72), 0.006)
            m.quad(
                q - X - Y, q + X - Y, q + X + Y, q - X + Y, .stencil, City.white,
                uv: (V2(0.5, 0.5 + 0.345), V2(0.75, 0.5 + 0.345), V2(0.75, 0.5 + 0.19), V2(0.5, 0.5 + 0.19)))
            m.ao = k
        }

        // MARK: mended places
        func mend(_ s: Float, _ n: Float, _ l: Float, _ w: Float, _ tone: Float) {
            if let k = E.first(where: { s >= $0.1 && s < $0.2 }) { c.mend(c.chunk(at(s, 0)).detail, k.0, s - k.1, n, l, w, tone) }
        }
        mend(91.5, -4.75, 13, 0.75, 0.59)
        mend(108.2, -1.4, 0.85, 13.6, 0.64)
        mend(25.8, 4.6, 1.35, 1.3, 0.55)
        mend(50.1, 5.1, 1.4, 1.35, 0.60)
        mend(57.5, 1.9, 5.2, 1.7, 0.66)
        mend(73.2, 4.9, 2.2, 2.4, 1.32)
        mend(44.2, -1.1, 1.3, 1.3, 0.59)
        mend(98.6, 2.3, 6.4, 1.1, 0.62)
        mend(127.6, -4.2, 3.6, 2.6, 0.67)
        mend(37.0, 7.4, 1.9, 1.5, 0.62)
        mend(62.8, -7.3, 2.8, 1.6, 1.28)
        // sealed cracks: bands of poured tar that wander
        func seal(_ p: [V2], _ w: Float) {
            var g = RNG(UInt64(abs(p[0].x) * 100) &+ 9), q: [V2] = [p[0]]
            for i in 1..<p.count {
                let n = max(2, Int(dist(p[i], p[i - 1]) / 0.22))
                for k in 1...n { q.append(mix2(p[i - 1], p[i], Float(k) / Float(n)) + V2(g.r(-0.035, 0.035), g.r(-0.035, 0.035))) }
            }
            let e = q.indices.map { i -> V2 in
                perp(norm(q[min(i + 1, q.count - 1)] - q[max(i - 1, 0)])) * w * 0.5 * (i == 0 || i == q.count - 1 ? 0.3 : g.r(0.75, 1.25))
            }
            for i in 1..<q.count {
                let m = c.chunk(at(q[i].x, 0)).detail, k = [q[i - 1] - e[i - 1], q[i] - e[i], q[i] + e[i], q[i - 1] + e[i - 1]],
                    y: Float = 0.0045
                c.patch(
                    m, at(k[0].x, k[0].y), at(k[1].x, k[1].y), at(k[2].x, k[2].y), at(k[3].x, k[3].y), (y, y, y, y), .mark,
                    (V2(k[0].y, 1024 + k[0].x), V2(k[1].y, 1024 + k[1].x), V2(k[2].y, 1024 + k[2].x), V2(k[3].y, 1024 + k[3].x)), City.tar)
            }
        }
        seal([V2(20.5, 1.1), V2(26, 1.5), V2(31, 0.9), V2(37, 1.6)], 0.07)
        seal([V2(26, 1.5), V2(26.9, 3.4), V2(26.6, 5.8)], 0.06)
        seal([V2(43, -7.9), V2(44.6, -5.2), V2(44.1, -2.0)], 0.07)
        seal([V2(60.4, 3.2), V2(66, 3.0), V2(71.5, 3.45)], 0.08)
        seal([V2(66, 3.0), V2(66.8, 0.4), V2(65.9, -2.6)], 0.06)
        seal([V2(83.6, 0.8), V2(88, 0.5), V2(92.5, 1.0), V2(95, 0.8)], 0.07)
        seal([V2(101.5, 6.9), V2(103.8, 4.0), V2(103.2, 1.1), V2(104.9, -2.2)], 0.075)
        seal([V2(114, -2.7), V2(119, -2.3), V2(124.5, -2.9), V2(131, -2.4)], 0.08)
        seal([V2(6.0, 3.5), V2(9.5, 1.2), V2(13.6, 0.6)], 0.07)
        seal([V2(143, -1.5), V2(147.5, 0.4), V2(152, -0.6)], 0.07)
        // more cars at the kerb: this is a street where a free place is rare
        for (s, n) in [
            (Float(96.4), Float(-7.35)), (109.2, -7.3), (41.7, 7.32), (48.1, 7.28), (88.0, 7.3), (94.4, 7.34), (107.2, 7.3), (132.0, 7.3)
        ] { c.slots.append(Slot(p: at(s, n), h: headingOf(n > 0 ? d : -d) + g.r(-0.025, 0.025), id: c.slots.count)) }
    }

    // MARK: what people and trees leave behind
    static func litter(_ c: City, _ g: inout RNG) {
        let trees: [(Float, Float)] = [
            (24.2, 10.2), (46.7, 10.2), (88.9, 10.2), (99, 10.2), (109, 10.2), (119.1, 10.2), (129.1, 10.2), (62.6, -10.2), (73.9, -10.2),
            (85.1, -10.2), (96.3, -10.2), (107.5, -10.2), (149.8, -10.6)
        ]
        func cell(_ i: Int) -> (Float, Float) { (Float(i % 4) / 4, Float(i / 4) / 4) }
        func high(_ p: V2, _ n: Float) -> Float { c.g(p) + (abs(n) > 8.5 ? 0.16 - c.dip(p) : 0) }
        func free(_ s: Float, _ n: Float) -> Bool { abs(n) < 8.45 || owned(c, s, n) }
        /// a fallen leaf, folded along its middle rib, one edge a little off the ground
        func leaf(_ s: Float, _ n: Float, _ sz: Float) {
            if !free(s, n) { return }
            let p = at(s, n), m = c.chunk(p).detail, y = high(p, n) + 0.007, t = g.r(0, 6.283), a = V3(cos(t), 0, sin(t)) * sz * 0.5,
                b = V3(-sin(t), 0, cos(t)) * sz * 0.5, k = V3(1, 1, 1) * g.r(0.45, 1.0), u = cell(g.i(8)), e: Float = 0.25, o = v3(p, y),
                l = V3(0, sz * g.r(0.02, 0.24), 0), q = V3(0, sz * g.r(0.02, 0.24), 0), h = V3(0, sz * g.r(0, 0.10), 0)
            m.quad(
                o - a - b + l, o - b, o + b + h, o - a + b + l, .stain, k,
                uv: (V2(u.0, u.1 + e), V2(u.0 + e / 2, u.1 + e), V2(u.0 + e / 2, u.1), V2(u.0, u.1)),
                n: simd_normalize(simd_cross(b * 2, a) * (simd_cross(b, a).y > 0 ? 1 : -1) + a * (l.y / sz * 1.2)))
            m.quad(
                o - b, o + a - b + q, o + a + b + q, o + b + h, .stain, k,
                uv: (V2(u.0 + e / 2, u.1 + e), V2(u.0 + e, u.1 + e), V2(u.0 + e, u.1), V2(u.0 + e / 2, u.1)),
                n: simd_normalize(simd_cross(b * 2, a) * (simd_cross(b, a).y > 0 ? 1 : -1) - a * (q.y / sz * 1.2)))
        }
        func spot(_ i: Int, _ s: Float, _ n: Float, _ sz: Float, _ k: Float = 1, y: Float = 0.0035) {
            if !free(s, n) { return }
            let p = at(s, n), m = c.chunk(p).detail, u = cell(i)
            flat(m, s, n, sz, sz, g.r(0, 6.283), .stain, V3(1, 1, 1) * k, high(p, n) + y, V2(u.0, u.1), V2(u.0 + 0.25, u.1 + 0.25))
        }
        // the gutter gathers them in drifts, thickest under the trees
        for sd in [Float(-1), 1] {
            var s: Float = 4
            while s < 158 {
                let near = trees.filter { $0.1 * sd > 0 }.map { abs($0.0 - s) }.min() ?? 9, k = exp(-near * near / 7),
                    drift = 0.5 + 0.5 * sin(s * 0.9 + sd * 2) * sin(s * 0.37 + 1), n = Int(0.4 + 8 * k * drift + 1.6 * drift * g.f())
                for _ in 0..<n { leaf(s + g.r(-0.5, 0.5), sd * (8.44 - g.f() * g.f() * 0.62), g.r(0.07, 0.14)) }
                s += 0.5
            }
        }
        for t in trees {
            for _ in 0..<26 {
                let a = g.r(0, 6.283), q = 0.3 + 2.3 * g.f().squareRoot()
                leaf(t.0 + cos(a) * q * 1.3, t.1 + sin(a) * q, g.r(0.07, 0.13))
            }
        }
        for _ in 0..<170 {
            let sd: Float = g.chance(0.5) ? 1 : -1
            leaf(g.r(14, 140), sd * (g.chance(0.45) ? g.r(13.55, 13.95) : g.r(8.8, 13.6)), g.r(0.07, 0.12))
        }
        for _ in 0..<70 { leaf(g.r(6, 150), g.r(-8, 8), g.r(0.07, 0.12)) }
        // cigarette ends by the cafés, the bins and the crossings
        for (s, n, k, w) in [
            (Float(76), Float(-12.0), 26, Float(3.4)), (113.6, -12.0, 24, 3.4), (52, 12.0, 26, 3.4), (84, 12.0, 24, 3.4),
            (132.4, 12.0, 22, 3.4), (76.1, -9.0, 9, 0.7), (108.9, -9.0, 8, 0.7), (49.4, 9.1, 9, 0.7), (107.6, 9.0, 8, 0.7),
            (85, 9.0, 8, 0.7), (38.4, 9.6, 12, 1.2), (88.6, -9.6, 12, 1.4), (96.6, 9.6, 10, 1.2), (79.3, -9.3, 8, 1.6), (79.3, 9.3, 8, 1.6),
            (16.6, 9.3, 8, 1.6)
        ] { for _ in 0..<k { spot(8, s + g.r(-w, w), n + g.r(-0.9, 0.9), 0.066, g.r(0.6, 1)) } }
        for (s, n) in [
            (Float(84.1), Float(-9.6)), (71.0, -9.9), (50.9, 9.7), (126.7, 9.8), (105.9, -11.4), (34.6, 12.6), (92.0, 11.3), (110.9, 11.4)
        ] { spot(9, s, n, 0.15, 0.8) }
        for (s, n) in [(Float(20.0), Float(11.5)), (60.8, -12.3), (91.6, -11.2), (118.2, 13.2), (15.3, 10.4)] { spot(10, s, n, 0.066, 0.9) }
        // spills and stains
        for (i, s, n, z) in [
            (13, Float(76.0), Float(-9.6), Float(0.9)), (14, 108.7, -9.7, 0.8), (15, 49.5, 9.7, 0.9), (13, 107.6, 9.7, 0.8),
            (14, 85.1, 9.6, 0.7), (15, 118.4, 10.1, 1.2), (13, 75.2, -11.7, 0.7), (14, 51.6, 11.9, 0.8), (15, 25.0, 13.2, 1.0),
            (13, 100.4, 13.3, 1.1), (11, 114.8, -11.5, 0.6), (12, 83.2, 11.6, 0.6), (12, 91.2, -10.7, 0.5)
        ] { spot(i, s, n, z, 1, y: 0.003) }
        // weeds in the joints, at the foot of the walls and the kerb
        func tuft(_ s: Float, _ n: Float, _ h: Float, _ k: Int) {
            if !free(s, n) { return }
            let p = at(s, n), m = c.chunk(p).detail, y = high(p, n)
            for _ in 0..<k {
                let a = g.r(0, 6.283), b = v3(p + V2(g.r(-0.03, 0.03), g.r(-0.012, 0.012)), y), f = V3(cos(a), 0, sin(a)),
                    w = V3(-f.z, 0, f.x) * g.r(0.0016, 0.0034), q = h * g.r(0.5, 1.1), l = q * g.r(0.15, 0.7),
                    col = mix3(V3(0.050, 0.095, 0.018), V3(0.17, 0.16, 0.050), g.f() * g.f()),
                    nn = simd_normalize(V3(f.x * 0.4, 1, f.z * 0.4))
                let M0 = b + f * l * 0.35 + V3(0, q * 0.62, 0), T = b + f * l + V3(0, q, 0)
                let i = [
                    m.add(b - w, nn, V2(0, 0), col * 0.5), m.add(b + w, nn, V2(0, 0), col * 0.5), m.add(M0 + w * 0.8, nn, V2(0, 0), col),
                    m.add(M0 - w * 0.8, nn, V2(0, 0), col), m.add(T, nn, V2(0, 0), col * 1.15)
                ]
                for t in [(0, 1, 2), (0, 2, 3), (3, 2, 4)] {
                    m.tri(i[t.0], i[t.1], i[t.2], .cloth)
                    m.tri(i[t.0], i[t.2], i[t.1], .cloth)
                }
            }
        }
        for _ in 0..<120 {
            let sd: Float = g.chance(0.5) ? 1 : -1
            tuft(g.r(14, 140), sd * (g.chance(0.45) ? g.r(13.80, 13.98) : 8.485), g.r(0.025, 0.085), 5 + g.i(8))
        }
        for t in trees {
            for _ in 0..<7 {
                let a = g.r(0, 6.283), q = g.r(0.25, 0.42)
                tuft(t.0 + cos(a) * q, t.1 + sin(a) * q, g.r(0.05, 0.13), 8)
            }
        }
        for _ in 0..<260 {
            let sd: Float = g.chance(0.5) ? 1 : -1
            spot(8 + 3 + g.i(2), g.r(14, 140), sd * g.r(9.0, 13.7), g.r(0.03, 0.06), 1, y: 0.003)
        }
    }
}

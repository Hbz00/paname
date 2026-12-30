import simd

/// The skyline beyond the southern cut. IGN building outlines, simplified in plan metres.
/// Keep these small meshes with the town itself. A remote tile needn't have loaded yet
/// when an opening between two roofs first reveals the crown.
enum Montparnasse {
    private static let bronze = V3(0.055, 0.045, 0.042), metal = V3(0.26, 0.23, 0.20)
    private static let centre = V2(237.9, 1556.95)
    // One half, from the left jamb of the narrow north-east end around the bow.
    // The two broad windows flanking the jambs are particularly visible up rue de Rennes.
    private static let bow: [V2] = [
        V2(247.7, 1524.9), V2(253.2, 1535.4), V2(255.9, 1537.6), V2(267.4, 1541.3),
        V2(266.2, 1546.5), V2(264.5, 1551.5), V2(262, 1556.3), V2(259.1, 1560.8),
        V2(256.3, 1565.3), V2(253, 1569.5), V2(249.5, 1573.5), V2(245.7, 1577.3),
        V2(241.7, 1580.8), V2(237.6, 1584.2), V2(233, 1586.8)
    ]
    static let tower = bow + bow.map { centre * 2 - $0 }

    /// Clockwise looking down. On glass, -128 - v counts floors from the foot
    /// (64 onward for the slab), u counts the bays between successive ribs.
    private static func glazing(_ m: Mesh, _ a: V2, _ b: V2, _ y: Float, _ top: Float, _ u: Float, _ bays: Float, slab: Bool) {
        let start: Float = slab ? 64 : 0, floors: Float = slab ? 11 : 59
        m.wall(
            a, b, y, y, top, top, out: -perp(norm(b - a)), .glassWin, bronze, u0: u + bays, u1: u, v0: -128 - start,
            v1: -128 - start - floors)
    }

    static func shaft(_ m: Mesh) {
        let base: Float = 52, shoulder = base + 206, roof = base + 209
        for i in tower.indices {
            let a = tower[i], b = tower[(i + 1) % tower.count]
            // The splayed ends have eight narrow panes under a single span.
            let wide = i % bow.count == 0 || i % bow.count == 2, bay = Float(i)
            glazing(m, a, b, base, shoulder, wide ? -bay - 1 : bay, 1, slab: false)
        }
        m.flatPoly(tower, { _ in shoulder }, .flat, metal)
        // Keep the notches in the plant floor too. Bridging them would leave
        // a sliver of sky under the roof when looking up the end of the tower.
        let plant = tower.indices.filter { $0 % bow.count <= 3 || $0 % bow.count == 9 }.map { mix2(tower[$0], centre, 0.12) }
        block(m, plant, shoulder, roof, .flat, bronze)
    }

    private static func block(_ m: Mesh, _ ring: [V2], _ y: Float, _ top: Float, _ material: M, _ colour: V3, floors: Float = 0) {
        for i in ring.indices {
            let a = ring[i], b = ring[(i + 1) % ring.count], n = max(1, (dist(a, b) / 2.8).rounded())
            m.wall(a, b, y, y, top, top, out: -perp(norm(b - a)), material, colour, u1: n / 4, v0: floors > 0 ? floors / 4 : 1)
        }
        m.flatPoly(ring, { _ in top }, .flat, metal)
    }

    // Only the tips of three buildings made it through the survey cut. Keep their
    // rings as neighbouring walls for TownLay and TileGround. Otherwise each tip
    // gets a complete apartment house, including a roof and its own shops.
    static func fragment(_ id: Int) -> Bool {
        id == 12372226 || id == 12372233 || id == 12372234
    }

    // Reject the same repeated houses on both sides of every tile seam. Test their
    // boxes against the two oblique streets, not just the centre of the parent block.
    static func reserved(_ lo: V2, _ hi: V2) -> Bool {
        if hi.y < 1345 || lo.y > 1655 || lo.x > 430 || hi.x < 135 { return false }
        return hi.y > 1210 + 0.5 * lo.x && lo.y + 1.1 * lo.x < 1940
    }

    static func square(_ p: V2) -> Bool {
        p.x > 244 && p.x < 425 && p.y > 1350 && p.y < 1525
    }

    static func railing(_ m: Mesh, _ a: V2, _ b: V2, _ ya: Float, _ yb: Float, _ s: Float) {
        // The height grid beyond the cut can be below the surveyed kerb.
        let u = norm(b - a), n = perp(u), L = dist(a, b), iron = TownFloor.iron
        m.wall(a, b, ya - 1, yb - 1, ya + 0.11, yb + 0.11, out: n, .plain, TownFloor.stone)
        m.wall(b, a, yb - 1, ya - 1, yb + 0.11, ya + 0.11, out: -n, .plain, TownFloor.stone)
        for y: Float in [0.19, 1.04] { m.beam(v3(a, ya + y), v3(b, yb + y), 0.055, .iron, iron) }
        // Carry the pitch through all the triangles cutting one straight run.
        var x = ceil(s / 2) * 2 - s
        while x < L {
            let p = a + u * x, h = mix(ya, yb, x / L)
            m.box(v3(p, h + 0.49), V3(0.098, 1.25, 0.098), .iron, iron)
            x += 2
        }
    }

    static let slab = [V2(312, 1379.7), V2(339.8, 1402.2), V2(316.3, 1430.3), V2(288.4, 1406.6)]
    static let podium = [
        V2(312, 1379.7), V2(317, 1379.4), V2(323.8, 1382.8), V2(379, 1428.6), V2(380.4, 1432.2),
        V2(378.8, 1438.3), V2(281.5, 1556.5), V2(245.5, 1502.3), V2(288.4, 1406.6)
    ]

    static func offices(_ m: Mesh, near: Bool) {
        let sill: Float = 60.5, cornice: Float = 96, roof: Float = 100.7
        for i in slab.indices {
            let a = slab[i], b = slab[(i + 1) % 4]
            // Groups of wide lights alternating with close pairs of fins.
            let u = norm(b - a), o = -perp(u)
            for j in 0..<4 {
                let start = mix2(a, b, Float(j) / 4), mid = start + (b - a) * 0.17, end = mix2(a, b, Float(j + 1) / 4)
                let bay = Float(32 * i + 8 * j)
                glazing(m, start, mid, sill, cornice, bay, 5, slab: true)
                glazing(m, mid, end, sill, cornice, bay + 5, 3, slab: true)
                if near && (i == 0 || i == 1 || i == 3) {
                    for k in 0..<8 {
                        let p = k < 5 ? mix2(start, mid, Float(k) / 5) : mix2(mid, end, Float(k - 5) / 3)
                        let q = p + o * 0.22
                        m.wall(p, q, sill, sill, cornice, cornice, out: u, .flat, metal)
                        m.wall(q, p, sill, sill, cornice, cornice, out: -u, .flat, metal)
                        m.wall(q - u * 0.05, q + u * 0.05, sill, sill, cornice, cornice, out: o, .flat, V3(0.59, 0.55, 0.48))
                    }
                }
            }
        }
        let mid = (slab[0] + slab[2]) / 2
        block(m, slab, 60.15, sill, .flat, bronze * 0.48)
        block(m, slab, cornice, cornice + 0.32, .flat, metal)
        block(m, slab.map { mix2($0, mid, 0.16) }, cornice + 0.32, roof - 0.88, .flat, V3(0.106, 0.055, 0.038))
        block(m, slab, roof - 0.88, roof, .flat, metal)
        m.quad(
            v3(slab[0], roof - 0.88), v3(slab[1], roof - 0.88), v3(slab[2], roof - 0.88), v3(slab[3], roof - 0.88), .flat, bronze,
            n: V3(0, -1, 0))
    }

    static func arcade(_ m: Mesh, near: Bool) {
        let base: Float = 40, lintel: Float = 54.6, roof: Float = 60.15
        block(m, podium, lintel, roof, .flat, bronze * 0.7)
        let stone = V3(0.76, 0.69, 0.59)
        var street = podium
        street[0] = V2(308, 1390.5)
        street[1] = V2(313.3, 1384.1)
        street[2] = V2(315.2, 1383.7)
        street[3] = V2(376.5, 1433.35)
        for i in podium.indices {
            // At street level the shop windows sit behind the overhang, back on
            // the surveyed wall. Close the soffit over the recessed entrance.
            let a = street[i], b = street[(i + 1) % street.count], u = norm(b - a), o = -perp(u)
            let c = podium[i], d = podium[(i + 1) % podium.count]
            if a != c || b != d {
                // The two returns taper to a point.
                func soffit(_ p: V2, _ q: V2, _ r: V2) {
                    if p == q || q == r || r == p { return }
                    let flip = cross2(q - p, r - p) < 0
                    m.triangle(v3(p, lintel), v3(flip ? r : q, lintel), v3(flip ? q : r, lintel), .flat, metal)
                }
                soffit(a, b, d)
                soffit(a, d, c)
            }
            let front = i == 2 || i == 5 || i == 8
            let face: M = front ? .glassWin : .plain
            m.wall(a, b, base, base, lintel, lintel, out: o, face, front ? bronze : stone)
            if !front { continue }
            // Extend the sill into the clipped house ring. TownFloor omits the ground
            // inside it, while the surveyed stonework bends slightly at the doors.
            if i == 2 {
                let h0: Float = 48.96, h1: Float = 49.26
                m.wall(a + o * 0.75, b + o * 0.75, base, base, h0, h1, out: o, .plain, stone)
                m.wall(a - o * 1.8, a + o * 0.75, base, base, h0, h0, out: -u, .plain, stone)
                m.wall(b - o * 1.8, b + o * 0.75, base, base, h1, h1, out: u, .plain, stone)
                m.flat(a - o * 1.8, b - o * 1.8, b + o * 0.75, a + o * 0.75, (h0, h1, h1, h0), .plain, stone)
            }
            let count = max(1, Int((dist(a, b) / 6).rounded()))
            let v = o * 0.62
            m.wall(a + v, b + v, lintel, lintel, lintel + 0.38, lintel + 0.38, out: o, .flat, metal)
            m.quad(v3(a, lintel), v3(b, lintel), v3(b + v, lintel), v3(a + v, lintel), .flat, metal, n: V3(0, -1, 0))
            m.quad(
                v3(a, lintel + 0.38), v3(b, lintel + 0.38), v3(b + v, lintel + 0.38), v3(a + v, lintel + 0.38), .flat, metal, n: V3(0, 1, 0)
            )
            for j in 0..<count {
                let p = mix2(a, b, Float(j) / Float(count)), q = p + u * 0.58
                m.wall(p + v, q + v, base, base, lintel, lintel, out: o, .plain, stone)
                let end = mix2(a, b, Float(j + 1) / Float(count)), w = o * 0.06
                // The stone bays below the offices give way to glazing along the gallery.
                let solid = i == 8 || (i == 2 && j < 5)
                m.wall(q + w, end + w, 52.8, 52.8, lintel, lintel, out: o, .plain, stone * (solid ? 0.73 : 0.22))
                if near {
                    m.wall(p, p + v, base, base, lintel, lintel, out: -u, .plain, stone)
                    m.wall(q, q + v, base, base, lintel, lintel, out: u, .plain, stone)
                    let shade = solid ? stone * 0.78 : metal * 0.5
                    for edge in [q, end - u * 1.05] {
                        m.wall(edge + w, edge + w + u * 1.05, base, base, 52.8, 52.8, out: o, .plain, shade)
                    }
                    let trim = o * 0.085
                    m.wall(q + trim, end + trim, 51.94, 51.94, 52.08, 52.08, out: o, .flat, metal)
                    m.wall(q + trim, end + trim, 52.72, 52.72, 52.88, 52.88, out: o, .flat, bronze)
                    for k in 1...3 {
                        let x = mix2(q, end, Float(k) / 4) + w
                        m.wall(x, x + u * 0.08, base, base, 52.8, 52.8, out: o, .flat, metal)
                    }
                }
            }
            if near {
                let n = -perp(norm(d - c))
                for j in 1...21 {
                    let y = lintel + 0.45 + Float(j) * 0.23
                    m.wall(c + n * 0.04, d + n * 0.04, y, y, y + 0.054, y + 0.054, out: n, .flat, bronze * 1.65)
                }
            }
        }
    }

    static func neighbours(_ m: Mesh) {
        // The ground grid is extrapolated beyond the district and falls away towards
        // the station. Sink the bases through it, keeping the surveyed roof levels.
        block(m, tower.map { mix2(centre, $0, 1.09) }, 32, 52, .flat, bronze)
        block(
            m, [V2(212.2, 1499.1), V2(288.4, 1406.6), V2(305.8, 1429.3), V2(232.7, 1517.1)], 32, 71.6, .facadeM, V3(0.48, 0.43, 0.38),
            floors: 10)
        let light = V3(0.89, 0.84, 0.76)
        let east: [V2] = [V2(349, 1507), V2(378, 1475), V2(391, 1455), V2(407, 1453), V2(416, 1512), V2(386, 1526)]
        terraces(m, east, 49.4, 68.7)

        block(m, [V2(328, 1569), V2(365, 1520), V2(388, 1532), V2(356, 1589)], 38, 79.2, .facadeM, light, floors: 12)
        let west: [V2] = [V2(156, 1445), V2(230, 1372), V2(254, 1389), V2(190, 1483)]
        terraces(m, west, 46, 69.5)
    }

    // The two pale corners frame the darker buildings across the square.
    private static func terraces(_ m: Mesh, _ ring: [V2], _ street: Float, _ eaves: Float) {
        let shop = street + 4, mid = polyCentroid(ring)
        block(m, ring, 32, shop, .glassWin, bronze)
        block(m, ring, shop, eaves, .facadeH, V3(0.88, 0.82, 0.74), floors: 5)
        let roof = ring.map { mix2($0, mid, 0.13) }
        for i in ring.indices {
            let j = (i + 1) % ring.count, a = ring[i], b = ring[j], n = -perp(norm(b - a))
            m.quad(v3(a, eaves), v3(roof[i], eaves + 3.6), v3(roof[j], eaves + 3.6), v3(b, eaves), .slate, V3(0.54, 0.55, 0.57))
            for y in [shop, eaves - 3, eaves] {
                m.wall(a + n * 0.08, b + n * 0.08, y - 0.32, y - 0.32, y, y, out: n, .flat, metal)
            }
        }
        m.flatPoly(roof, { _ in eaves + 3.6 }, .flat, metal)
    }

    static func skyline(_ m: Mesh) {
        let grey = V3(0.73, 0.71, 0.68)
        let rows: [([V2], Float, Float)] = [
            ([V2(48.2, 1628.7), V2(175.3, 1733.1), V2(162.4, 1749.6), V2(35.6, 1644.9)], 116.5, 24),
            ([V2(167.6, 1882.9), V2(196.6, 1846.2), V2(215, 1860.7), V2(185.9, 1897.5)], 128.1, 26),
            ([V2(126.2, 1935.1), V2(156.6, 1895.1), V2(197.3, 1911.3), V2(202.1, 1928.1), V2(164, 1961.3)], 160.1, 37),
            ([V2(117.4, 1946.2), V2(126.2, 1935.1), V2(164, 1961.3), V2(174.8, 1961.8), V2(190.7, 2001.2), V2(181.1, 2007.2)], 160.1, 37),
            ([V2(-163.9, 1856.3), V2(-10.9, 1658.4), V2(7, 1671.8), V2(-148, 1868.5)], 116.9, 25),
            ([V2(-35.8, 1997.8), V2(145.1, 1779.2), V2(161.1, 1791.4), V2(-18.3, 2010.3)], 117.4, 25)
        ]
        for (ring, y, floors) in rows { block(m, ring, 30, y, .facadeM, grey, floors: floors) }
    }

    static func install(_ world: World) {
        func add(_ build: (Mesh) -> Void, casts: Int = 0, far: ((Mesh) -> Void)? = nil) {
            let m = Mesh()
            build(m)
            guard let g = m.geo() else { return }
            g.casts = casts
            // One visibility cell per building keeps tiny pieces of its curved front
            // together instead of splitting them across the usual 25 m grid.
            g.grid(2048)
            if let far {
                let distant = Mesh()
                far(distant)
                g.simple = distant.geo()
                g.simple?.grid(2048)
            }
            world.chunks.append(g)
        }
        add(shaft)
        add(
            {
                offices($0, near: true)
                arcade($0, near: true)
            },
            casts: 3,
            far: {
                offices($0, near: false)
                arcade($0, near: false)
            })
        add(neighbours)
        add(skyline)
    }
}

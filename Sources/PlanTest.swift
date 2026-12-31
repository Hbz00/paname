import Foundation
import CoreGraphics
import ImageIO

/// Dice for plans: the same numbers on every machine and every run.
struct Dice {
    var s: UInt64
    init(_ seed: UInt64) { s = seed &* 0x9E3779B97F4A7C15 &+ 0x2545F4914F6CDD1D }
    /// dice of a thing's own, so that nothing else can change what it looks like
    init(_ a: Int, _ b: Int, _ c: Int = 0) {
        s =
            UInt64(bitPattern: Int64(a)) &* 0x9E3779B97F4A7C15 ^ UInt64(bitPattern: Int64(b)) &* 0xC2B2AE3D27D4EB4F ^ UInt64(
                bitPattern: Int64(c)) &* 0x165667B19E3779F9
        _ = next()
    }
    mutating func next() -> UInt64 {
        s = s &+ 0x9E3779B97F4A7C15
        var z = s
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
    /// whole number from a to b, both included
    mutating func i(_ a: Int, _ b: Int) -> Int { b <= a ? a : a + Int(next() % UInt64(b - a + 1)) }
    mutating func f() -> Double { Double(next() >> 11) / Double(1 << 53) }
    mutating func r(_ a: Double, _ b: Double) -> Double { a + (b - a) * f() }
    mutating func chance(_ p: Double) -> Bool { f() < p }
}

/// Tests of everything that can be tested without the game.
enum PlanTest {
    static var checks = 0, bad = 0, shots = ProcessInfo.processInfo.environment["PICS"]  // PICS: folder for pictures
    static func check(_ ok: Bool, _ s: String) {
        checks += 1
        print((ok ? "PASS  " : "FAIL  ") + s)
        if !ok { bad += 1 }
    }
    static func ms(_ f: () -> Void) -> Double {
        let a = DispatchTime.now().uptimeNanoseconds
        f()
        return Double(DispatchTime.now().uptimeNanoseconds - a) / 1e6
    }
    static var tests: [(String, () -> Void)] = [
        ("flat", flat), ("random", random), ("shrink", shrink), ("town", town), ("house", house), ("ways", ways), ("loader", loader),
        ("edge", edge)
    ]
    static func run(_ a: [String]) {
        if let name = a.first(where: { !tests.map({ $0.0 }).contains($0) }) {
            print("Unknown plan test \(name)")
            exit(2)
        }
        for (n, f) in tests where a.isEmpty || a.contains(n) {
            let before = checks
            let t = ms(f)
            if before == checks { check(false, "\(n) ran no checks") }
            print(String(format: "%@: %.1f s", n, t / 1000))
        }
        print(bad == 0 ? "all plan tests passed" : "\(bad) FAILED")
        if bad > 0 { exit(1) }
    }

    /// metres to millimetres
    static func m(_ a: Double...) -> [MM] {
        stride(from: 0, to: a.count, by: 2).map { MM(Int((a[$0] * 1000).rounded()), Int((a[$0 + 1] * 1000).rounded())) }
    }
    static func good(_ p: [MM]) -> [MM] { area2(p) >= 0 ? p : p.reversed() }
    /// a street as an outline round its middle line
    static func street(_ p: [MM], _ w: Double) -> [[MM]] {
        (1..<p.count).map { i in
            let a = p[i - 1], b = p[i], dx = Double(b.x - a.x), dy = Double(b.y - a.y), l = (dx * dx + dy * dy).squareRoot(),
                n = MM(Int((-dy / l * w * 500).rounded()), Int((dx / l * w * 500).rounded()))
            return good([a - n, b - n, b + n, a + n])
        }
    }

    /// awkward places as they occur in an old town
    static var plans: [(String, [[[MM]]])] {
        var out: [(String, [[[MM]]])] = []
        let c = MM(30000, 30000)
        out.append(
            (
                "star junction, 7 arms",
                (0..<7).map { i in
                    let a = Double(i) * 2 * .pi / 7 + 0.1 * Double(i % 3)
                    return street([c, MM(c.x + Int(28000 * cos(a)), c.y + Int(28000 * sin(a)))], [12, 6, 9, 3.5, 17, 5, 8][i])
                }
            ))
        out.append(
            (
                "wedge of 15 degrees",
                [
                    [good(m(5, 5, 50, 5, 50 * cos(15 * .pi / 180) + 5 * (1 - cos(15 * .pi / 180)), 5 + 45 * sin(15 * .pi / 180)))],
                    street(m(5, 5, 55, 5), 6)
                ]
            ))
        out.append(
            (
                "L block",
                [
                    [good(m(5, 5, 50, 5, 50, 20, 22, 20, 22, 50, 5, 50))], [good(m(5, 5, 20, 5, 20, 19.996, 5, 20))],
                    [good(m(20, 5, 50, 5, 50, 20, 20, 20))]
                ]
            ))
        out.append(
            (
                "yard with a house in it",
                [
                    [good(m(5, 5, 55, 5, 55, 55, 5, 55)), Array(good(m(17, 17, 43, 17, 43, 43, 17, 43)).reversed())],
                    [good(m(26, 26, 34, 25.5, 34.4, 33, 26.2, 34))]
                ]
            ))
        out.append(
            (
                "lane of 1.5 m",
                [
                    [good(m(5, 5, 29.25, 5, 29.2, 55, 5, 55))], [good(m(30.75, 5, 55, 5, 55, 55, 30.7, 55))],
                    street(m(29.99, 0, 29.95, 60), 1.5)
                ]
            ))
        out.append(("dead end", [[good(m(2, 2, 58, 2, 58, 58, 33, 58, 33, 20, 27, 20, 27, 58, 2, 58))], street(m(30, 60, 30, 20), 6)]))
        out.append(
            ("street that widens in a step", [street(m(0, 30, 30, 30), 8), street(m(30, 30, 60, 30), 12.5), street(m(30, 30, 30, 0), 5)]))
        out.append(("two junctions 4 m apart", [street(m(0, 30, 60, 30), 7), street(m(28, 30, 28, 0), 6), street(m(32, 30, 34, 60), 6)]))
        out.append(("stairs beside a road", [street(m(0, 20, 60, 34), 7), street(m(0, 24.6, 60, 38.6), 2.2)]))
        out.append(("bridge over a quay road", [street(m(0, 30, 60, 30), 9), street(m(30, 0, 30, 60), 14), street(m(0, 38, 60, 38), 6)]))
        out.append(
            (
                "the same outline three times, a hair apart",
                [
                    [good(m(5, 5, 40, 5, 40, 30, 5, 30))], [good(m(5.003, 5, 40, 5.002, 40.001, 30, 5, 30.004))],
                    [good(m(4.998, 5.003, 40, 5, 40, 30.003, 5, 30))]
                ]
            ))
        return out
    }

    /// builds a plan and checks the promises; returns the share of the area lost or gained by drawing lines together
    static func prove(_ name: String, _ areas: [[[MM]]], _ lo: MM, _ hi: MM, quiet: Bool = false) -> (String?, Double, Flat) {
        let f = Flat(lo, hi)
        for (i, a) in areas.enumerated() { f.add(a, area: Int32(i)) }
        f.build()
        var why = f.fault(), sum = 0, off = 0
        if why == nil {
            var got = [Int](repeating: 0, count: areas.count)
            for t in 0..<f.count { for o in f.regions[Int(f.region[t])] { got[Int(o.area)] += f.size2(t) * Int(o.turn) } }
            for (i, a) in areas.enumerated() {
                let inside = a.allSatisfy { $0.allSatisfy { $0.x >= lo.x && $0.x <= hi.x && $0.y >= lo.y && $0.y <= hi.y } }
                if !inside { continue }
                let want = a.reduce(0) { $0 + area2($1) }, now = f.settled2(Int32(i))
                if now != got[i] {
                    why = "triangles of area \(i) add up to \(got[i] / 2), its outline to \(now / 2) mm2"
                    break
                }
                sum += abs(want)
                off += abs(want - got[i])
            }
        }
        lost += off
        total += sum
        if !quiet { print("   \(name): \(f.count) triangles, \(f.regions.count) pieces, \(f.slivers) splinters left") }
        return (why, sum == 0 ? 0 : Double(off) / Double(sum), f)
    }

    static func flat() {
        for (n, a) in plans {
            let (why, off, f) = prove(n, a, MM(0, 0), MM(60000, 60000))
            check(why == nil && off < 1e-4, "\(n)" + (why.map { ": " + $0 } ?? String(format: ", area to %.5f %%", off * 100)))
            if let d = shots {
                picture([(f, mixed(f))], f.lo, f.hi, to: d + "/flat_" + n.replacingOccurrences(of: " ", with: "_") + ".png", size: 500)
            }
        }
        // a whole tile full of houses: speed
        var d = Dice(5), areas: [[[MM]]] = []
        for i in 0..<14 {
            for j in 0..<14 {
                let x = Double(i) * 18.3, y = Double(j) * 18.3
                for k in 0..<4 {
                    let u = x + Double(k) * 4, w = d.r(3.6, 4)
                    areas.append([good(m(u, y, u + w, y + d.r(-0.2, 0.2), u + 4, y + 14, u, y + 14))])
                }
            }
        }
        var r: (String?, Double, Flat)! = nil
        let t = ms { r = prove("tile with \(areas.count) houses", areas, MM(0, 0), MM(256000, 256000)) }
        check(r.0 == nil, String(format: "a tile with %d houses in %.0f ms %@", areas.count, t, r.0 ?? ""))
    }

    /// untidy plans: long and short outlines, copies a few mm off, shared lines, corners on lines, lines through corners
    static func plan(_ d: inout Dice) -> [[[MM]]] {
        var out: [[[MM]]] = [], seen: [MM] = []
        let size = d.i(8, 60) * 1000
        for _ in 0..<d.i(2, 14) {
            var p: [MM]
            switch d.i(0, 5) {
            case 0:
                let a = MM(d.i(0, size), d.i(0, size)), l = d.r(2000, Double(size)), an = d.r(0, 6.283)
                p = street([a, MM(a.x + Int(l * cos(an)), a.y + Int(l * sin(an)))], d.r(0.3, 12))[0]
            case 1:
                let x = d.i(0, size - 2000), y = d.i(0, size - 2000), w = d.i(500, size / 2), h = d.i(500, size / 2)
                p = [MM(x, y), MM(x + w, y), MM(x + w, y + h), MM(x, y + h)]
            case 2 where !out.isEmpty: p = out[d.i(0, out.count - 1)][0].map { MM($0.x + d.i(-9, 9), $0.y + d.i(-9, 9)) }
            case 3 where seen.count > 4: p = (0..<3).map { _ in seen[d.i(0, seen.count - 1)] }
            case 4 where seen.count > 4:
                let a = seen[d.i(0, seen.count - 1)], b = seen[d.i(0, seen.count - 1)], t = d.f()
                let q = MM(a.x + Int(Double(b.x - a.x) * t), a.y + Int(Double(b.y - a.y) * t))
                p = [q, MM(q.x + d.i(200, 9000), q.y + d.i(-40, 40)), MM(q.x + d.i(-3000, 3000), q.y + d.i(200, 9000))]
            default:
                let c = MM(d.i(0, size), d.i(0, size)), n = d.i(3, 11), r = d.r(500, Double(size) / 2)
                p = (0..<n).map { i in
                    let a = Double(i) / Double(n) * 6.283, q = r * d.r(0.35, 1)
                    return MM(c.x + Int(q * cos(a)), c.y + Int(q * sin(a)))
                }
            }
            p = p.map { MM(min(max($0.x, 0), size), min(max($0.y, 0), size)) }
            if abs(area2(p)) < 2000 { continue }
            p = good(p)
            seen += p
            out.append([p])
        }
        return out
    }
    static func random() {
        var worst = 0.0, fails = 0, tris = 0
        lost = 0
        total = 0
        let N = Int(ProcessInfo.processInfo.environment["PLANS"] ?? "10000")!
        let only = ProcessInfo.processInfo.environment["ONLY"].flatMap { Int($0) }
        Flat.talk = only != nil
        for n in 0..<N {
            if only != nil && n != only { continue }
            var d = Dice(UInt64(n))
            let a = plan(&d)
            if a.isEmpty { continue }
            let (why, off, f) = prove("", a, MM(0, 0), MM(60000, 60000), quiet: true)
            if only != nil {
                if let d = shots { picture([(f, mixed(f))], f.lo, f.hi, to: d + "/one.png") }
                for e in f.eu.indices
                where f.live[e] && f.own[e].contains(where: { $0.area == Int32(ProcessInfo.processInfo.environment["AREA"] ?? "-1") }) {
                    print(e, f.eu[e], f.pts[Int(f.eu[e])], f.ev[e], f.pts[Int(f.ev[e])], f.own[e].map { "\($0.area):\($0.turn)" })
                }
                print(a.map { $0[0].map { "\($0.x),\($0.y)" }.joined(separator: " ") })
            }
            if let w = why {
                fails += 1
                if fails < 9 { print("   plan \(n): \(w)") }
            }
            worst = max(worst, off)
            tris += f.count
        }
        check(fails == 0, "\(N) random plans, \(fails) with a fault, \(tris / N) triangles each")
        check(
            Double(lost) / Double(total) < 1e-4,
            String(
                format:
                    "drawing close things together moved %.5f %% of all area, %.3f %% in the worst plan (outlines of half a metre, copied a few mm off)",
                Double(lost) / Double(total) * 100, worst * 100))
    }
    static var lost = 0, total = 0

    static func shrink() {
        let sq = good(m(0, 0, 20, 0, 20, 12, 0, 12))
        var a = Flat.shrink([sq], 1500).reduce(0) { $0 + area2($1) }
        check(abs(a - 2 * 17000 * 9000) < 100_000, "a block of 20 x 12 m drawn in by 1.5 m: \(a / 2_000_000) m2")
        let L = good(m(0, 0, 30, 0, 30, 10, 10, 10, 10, 30, 0, 30))
        a = Flat.shrink([L], 2000).reduce(0) { $0 + area2($1) }
        check(abs(a - 2 * (26000 * 6000 + 6000 * 20000)) < 200_000, "an L drawn in by 2 m: \(a / 2_000_000) m2")
        let two = Flat.shrink([good(m(0, 0, 10, 0, 10, 4, 14, 4, 14, 0, 24, 0, 24, 10, 14, 10, 14, 6, 10, 6, 10, 10, 0, 10))], 1500)
        check(two.count == 2, "a dumb-bell falls into \(two.count) parts")
        check(Flat.shrink([sq], 6100).isEmpty, "a block drawn in too far is gone")
        a = Flat.shrink([sq], -3000).reduce(0) { $0 + area2($1) }
        check(abs(a - 2 * 26000 * 18000) < 200_000, "spread out by 3 m: \(a / 2_000_000) m2")
        let ring = Flat.shrink([good(m(0, 0, 40, 0, 40, 40, 0, 40)), Array(good(m(10, 10, 30, 10, 30, 30, 10, 30)).reversed())], 2000)
        let ra: Int = ring.reduce(0) { $0 + area2($1) }, rw: Int = 1_440_000_000
        check(ring.count == 2 && abs(ra - rw) < 400_000, "a ring stays a ring: \(ra / 2_000_000) m2")
        var d = Dice(9), fails = 0
        for _ in 0..<2000 {
            let n = d.i(3, 12)
            let p = (0..<n).map { i -> MM in
                let a = Double(i) / Double(n) * 6.283, r = d.r(3000, 20000)
                return MM(Int(r * cos(a)), Int(r * sin(a)))
            }
            if area2(p) < 1_000_000 { continue }
            let k = d.i(200, 4000), q = Flat.shrink([p], k)
            for r in q {
                for (i, c) in r.enumerated() {
                    let e = r[(i + 1) % r.count], h = MM((c.x + e.x) / 2, (c.y + e.y) / 2)
                    if winds(p, h) == 0 {
                        fails += 1
                        break
                    }
                    let gap = p.indices.map { away(h, p[$0], p[($0 + 1) % n]) }.min()!
                    if gap < Double(k) * 0.98 - 15 {
                        fails += 1
                        break
                    }
                }
            }
        }
        check(fails == 0, "2,000 random outlines drawn in: \(fails) lines too close to the old outline")
    }
    static func away(_ p: MM, _ a: MM, _ b: MM) -> Double {
        let d = b - a, q = p - a, t = min(max(Double(q.x * d.x + q.y * d.y) / Double(max(d.sq, 1)), 0), 1),
            x = Double(q.x) - Double(d.x) * t, y = Double(q.y) - Double(d.y) * t
        return (x * x + y * y).squareRoot()
    }

    // MARK: the invented town and its file
    static let ink: [Ground: UInt32] = [
        .road: 0x8a8f96, .walk: 0xd8d2c4, .yard: 0xc9b99a, .lawn: 0x9cc27e, .sand: 0xe6d3a3, .setts: 0xa89f92, .stairs: 0xe08a4a,
        .water: 0x7fa9c9, .quay: 0xcfc6ae, .open: 0x7fa9c9, .house: 0xb0604a, .square: 0xe9e2d2
    ]
    static func town() {
        var a: (PlanFile, [PlanTile])! = nil
        let t = ms { a = TestTown.make() }
        let (f, tiles) = a!
        let km2 = Double(tiles.count) * 0.065536, homes = tiles.reduce(0) { $0 + $1.houses.filter(\.home).count }
        print(
            String(
                format:
                    "   made in %.1f s: %.0f km2, %d blocks, %d houses (%.0f a km2), %d street pieces, %d trees, %d lamps, %d parking places",
                t / 1000, km2, f.blocks.count, homes, Double(homes) / km2, f.edges.count,
                tiles.reduce(0) { $0 + $1.items.filter { $0.kind == .tree }.count },
                tiles.reduce(0) { $0 + $1.items.filter { $0.kind == .lamp }.count },
                tiles.reduce(0) { $0 + $1.items.filter { $0.kind == .slot }.count }))
        let b = f.bytes(tiles),
            c = { () -> [UInt8] in
                let g = TestTown.make()
                return g.0.bytes(g.1)
            }()
        check(b == c, String(format: "two runs give the same %d bytes (%.1f MB)", b.count, Double(b.count) / 1e6))
        let d = Data(b)
        guard let r = PlanFile.read(d) else {
            check(false, "file can be read")
            return
        }
        check(
            r.nodes == f.nodes && r.edges == f.edges && r.blocks == f.blocks && r.names == f.names && r.name == f.name
                && r.places.count == tiles.count, "streets, blocks and names come back as written")
        var wrong = 0, slow = 0.0
        for q in tiles {
            var g: PlanTile? = nil
            slow = max(slow, ms { g = r.tile(q.x, q.z) })
            if g != q { wrong += 1 }
        }
        check(wrong == 0, String(format: "%d tiles come back as written, slowest %.2f ms", tiles.count, slow))
        check(PlanFile.read(d.prefix(d.count / 3)) == nil && PlanFile.read(Data([1, 2, 3])) == nil, "a file cut short is refused")
        if let s = shots {
            let (x, z) = (9, 8)
            var part: [(Flat, (Int) -> UInt32?)] = []
            for j in 0..<3 {
                for i in 0..<3 {
                    let (g, k) = lay(tiles[(z + j) * 25 + x + i])
                    part.append((g, { ink[k[$0]] }))
                }
            }
            picture(part, tiles[z * 25 + x].lo, tiles[(z + 2) * 25 + x + 2].hi, to: s + "/town_768m.png", size: 1800, lines: false)
            let all = Many.map(tiles.count) { lay(tiles[$0]) }
            picture(
                all.map { g in (g.0, { ink[g.1[$0]] }) }, MM(0, 0), MM(6_400_000, 6_400_000), to: s + "/town_all.png", size: 2000,
                lines: false)
        }
        // every tile as a plan: faults, time, borders
        var faults = 0, worst = 0.0, total = 0.0, edge: [String: [[(Int, Ground)]]] = [:], tri = 0
        for q in tiles {
            var g: Flat! = nil, k: [Ground] = []
            let t = ms { (g, k) = lay(q) }
            worst = max(worst, t)
            total += t
            tri += g.count
            if let w = g.fault() {
                faults += 1
                if faults < 6 { print("   tile \(q.x),\(q.z): \(w)") }
            }
            var sides: [String: [(Int, Int, Ground)]] = [:]
            for t in 0..<g.count {
                let v = g.tri(t), n = [v.0, v.1, v.2]
                for i in 0..<3 where g.tn[t * 3 + i] < 0 {
                    let a = g.pts[n[i]], b = g.pts[n[(i + 1) % 3]]
                    let s = a.x == b.x ? "x\(a.x):\(q.z)" : "z\(a.y):\(q.x)",
                        l = a.x == b.x ? (min(a.y, b.y), max(a.y, b.y)) : (min(a.x, b.x), max(a.x, b.x))
                    sides[s, default: []].append((l.0, l.1, k[Int(g.region[t])]))
                }
            }
            for (s, l) in sides {
                var o: [(Int, Ground)] = []
                for (a, b, g) in l.sorted(by: { $0.0 < $1.0 }) where b - a > 12 { if o.last?.1 != g { o.append((a, g)) } }
                edge[s, default: []].append(o)
            }
        }
        check(
            faults == 0,
            String(
                format: "%d tiles laid out, %d triangles, %.1f ms on average, %.1f at worst, %d with a fault", tiles.count, tri,
                total / Double(tiles.count), worst, faults))
        // both sides of every border: the same kinds of ground in the same places. Where a kerb or wall runs along the border itself the two sides rightly differ: checked against the outlines 15 mm to either side
        func truth(_ q: PlanTile, _ p: MM) -> Ground {
            Ground.top(
                q.areas.filter { a in a.level == 0 && a.rings.reduce(0) { $0 + winds($1, p) } != 0 }.map(\.kind)
                    + (q.houses.contains { h in h.rings.reduce(0) { $0 + winds($1, p) } != 0 } ? [.house] : []))
        }
        var most = 0, sum = 0, pairs = 0, along = 0
        for (key, p) in edge.sorted(by: { $0.key < $1.key }) where p.count == 2 {
            pairs += 1
            var off = 0, cuts = Set((p[0] + p[1]).map(\.0)).sorted()
            cuts.append(cuts.last! + 1)
            func at(_ l: [(Int, Ground)], _ x: Int) -> Ground? { l.last { $0.0 <= x }?.1 }
            for i in 1..<cuts.count {
                let m = (cuts[i - 1] + cuts[i]) / 2, w = cuts[i] - cuts[i - 1]
                guard let a = at(p[0], m), let b = at(p[1], m), a != b else { continue }
                if w > 60 {
                    let k = key.dropFirst().split(separator: ":").map { Int($0)! }, up = key.first == "x", s = k[0] / PlanTile.size,
                        A = up ? k[1] * 25 + s - 1 : (s - 1) * 25 + k[1], B = up ? k[1] * 25 + s : s * 25 + k[1]
                    let g = truth(tiles[A], up ? MM(k[0] - 15, m) : MM(m, k[0] - 15)),
                        h = truth(tiles[B], up ? MM(k[0] + 15, m) : MM(m, k[0] + 15))
                    if g == h || (g == a && h == b) {
                        along += 1
                        continue
                    }
                    print("   \(key) at \(m), \(w) mm: \(a) | \(b), true \(g) | \(h)")
                }
                off += w
            }
            most = max(most, off)
            sum += off
        }
        check(
            most <= 60,
            "\(pairs) borders between tiles: the two sides differ on \(sum / pairs) mm of 256 m on average, \(most) mm at worst (\(along) times a kerb or wall runs along the border, less than 15 mm from it)"
        )
    }
    /// every house of the invented town: does the roof cover the outline, do the walls close, does a party wall leave a gap?
    static func house() {
        let (_, tiles) = TestTown.make()
        let all = tiles.flatMap { $0.houses.filter(\.home) }
        struct R { var off = 0.0, open = 0, gap = 0, tris = 0, note: String? = nil, ms = 0.0, party = 0 }
        let r = Many.map(all.count) { n -> R in
            let h = all[n]
            var o = R()
            var p: PlotHouse! = nil
            let low = h.rings.flatMap { $0 }.map(TestTown.height).min()!
            o.ms = ms { p = PlotHouse(h, floor: low) }
            let want = h.rings.reduce(0) { $0 + area2($1) }
            o.off = abs(Double(p.area2 - want)) / Double(want)
            o.tris = p.roof.count + p.walls.count * 2
            o.note = p.note
            // walls stand on every outer edge of the roof, end to end
            var ends: [MM: Int] = [:]
            for w in p.walls where !w.inner {
                if w.side == .party && max(w.y1a, w.y1b) - w.y0 < 1 { continue }
                ends[w.a, default: 0] += 1
                ends[w.b, default: 0] -= 1
            }
            let parties = h.sides.reduce(0) { $0 + $1.filter { $0.kind == .party }.count }
            if parties == 0 && ends.values.contains(where: { $0 != 0 }) { o.open = 1 }
            // the part of a party wall that shows above the lower house starts below that house's eaves
            for w in p.walls where w.side == .party && !w.inner {
                o.party += 1
                let q = h.sides[w.ring][w.i]
                if w.y0 > max(Double(q.to), low - 60) + 0.5 && w.y0 > min(w.y1a, w.y1b) + 0.5 { o.gap += 1 }
            }
            for (i, s) in h.sides.enumerated() {
                for (j, q) in s.enumerated() where q.kind != .party {
                    if !p.walls.contains(where: { $0.ring == i && $0.i == j && !$0.inner })
                        && Double((h.rings[i][j] - h.rings[i][(j + 1) % s.count]).sq).squareRoot() > 20
                    {
                        o.open = 1
                    }
                }
            }
            return o
        }
        var notes: [String: Int] = [:]
        for q in r { notes[q.note ?? "as planned", default: 0] += 1 }
        for (k, v) in notes.sorted(by: { $0.value > $1.value }) { print("   \(v) houses: \(k)") }
        let worst = r.map(\.off).max()!, w = r.indices.max { r[$0].off < r[$1].off }!
        check(worst < 0.005, String(format: "%d roofs cover their outline, worst %.3f %% off (house %d)", r.count, worst * 100, all[w].id))
        check(r.reduce(0) { $0 + $1.open } == 0, "walls close round every house: \(r.reduce(0) { $0 + $1.open }) open")
        check(
            r.reduce(0) { $0 + $1.gap } == 0,
            "\(r.reduce(0) { $0 + $1.party }) party wall pieces, \(r.reduce(0) { $0 + $1.gap }) with a gap")
        print(
            String(
                format: "   %.2f ms a house, %.1f at worst, %d triangles", r.reduce(0) { $0 + $1.ms } / Double(r.count), r.map(\.ms).max()!,
                r.reduce(0) { $0 + $1.tris } / r.count))
    }

    /// ways through the whole town: how long they take, whether they are the same twice, what they cost the thread that asks
    static func ways() {
        let (f, _) = TestTown.make()
        var g: TownGraph! = nil
        let t = ms { g = TownGraph(f) }
        let open = g.edges.filter(\.cars).count
        print(String(format: "   %d street pieces, %d open to cars, ready in %.0f ms", g.edges.count, open, t))
        check(
            open > g.edges.count * 7 / 10 && g.edges.allSatisfy { $0.len > 0.5 },
            "most streets are open to cars, none is shorter than half a metre")
        let a = TownGraph.Finder(g), b = TownGraph.Finder(g)
        var d = Dice(3), none = 0, same = 0, worst = 0.0, sum = 0.0, looked = 0, wrong = 0
        let N = 2000
        let at = Dictionary(g.p.enumerated().map { ("\($0.1)", $0.0) }, uniquingKeysWith: { x, _ in x })
        for _ in 0..<N {
            let p = TownGraph.P(Float(d.r(60, 6340)), Float(d.r(60, 6340))), q = TownGraph.P(Float(d.r(60, 6340)), Float(d.r(60, 6340)))
            var w: [TownGraph.P]? = nil
            let t = ms { w = a.way(p, q) }
            worst = max(worst, t)
            sum += t
            looked = max(looked, a.looked)
            guard let r = w else {
                none += 1
                continue
            }
            if b.way(p, q) == r { same += 1 }
            let n = r.compactMap { at["\($0)"] }
            for i in 1..<max(n.count, 1) {
                if !g.at(n[i - 1]).contains(where: {
                    let e = g.edges[Int($0)]
                    return g.far(Int($0), n[i - 1]) == n[i] && e.cars && (e.flags & 1 == 0 || Int(e.a) == n[i - 1])
                }) {
                    wrong += 1
                    if wrong < 4 { print("  ", n[i - 1], n[i], g.p[n[i - 1]], g.p[n[i]], i, n.count) }
                }
            }
        }
        check(
            none == 0 && same == N,
            String(
                format:
                    "%d ways of up to 9 km found, %d without one, %d the same twice; %.1f ms on average, %.1f at worst, %d junctions looked at",
                N, none, same, sum / Double(N), worst, looked))
        check(wrong == 0, "every way follows open streets in their direction (\(wrong) times not)")
        let guide = TownGraph.Guide(g)
        var ask = 0.0, late = 0
        for k in 0..<300 {
            let p = TownGraph.P(100 + Float(k) * 0.9, 200), q = TownGraph.P(6100, 6200 - Float(k / 100) * 900)
            ask = max(ask, ms { if guide.way(1, p, q) == nil { late += 1 } })
            usleep(2000)
        }
        check(
            ask < 1,
            String(
                format: "asking 300 pictures in a row costs %.3f ms at worst, %d pictures waited for a way, slowest search %.1f ms", ask,
                late, guide.slowest))
        var off = 0, near = 0.0
        for _ in 0..<3000 {
            let q = TownGraph.P(Float(d.r(60, 6340)), Float(d.r(60, 6340)))
            var r: (Int, TownGraph.P, Float)? = nil
            near += ms { r = g.nearest(q) }
            if let r = r {
                let best = g.near(q, r.2 + 1).map { TownGraph.len(TownGraph.onto(g.p[Int(g.edges[$0].a)], g.p[Int(g.edges[$0].b)], q) - q) }
                    .min()!
                if abs(best - r.2) > 0.01 { off += 1 }
            } else {
                off += 1
            }
        }
        check(off == 0, String(format: "nearest street right 3,000 times (%d wrong), %.4f ms each", off, near / 3000))
    }

    /// drives through the town on paper, sixty pictures a second, with makers that take four times as long as measured
    static func loader() {
        func drive(
            _ name: String, slow: Double, limit: Int = 1_000_000_000, bytes: [Double] = [3.2e6, 1.6e6, 0.3e6],
            cost: [Double] = [30, 65, 5], lag: Double = 1, repeated: Bool = false,
            _ path: (Double) -> (Double, Double, Double, Double), _ secs: Double
        ) -> (late: Int, first: Double, most: Int, again: Int, gaps: Int, step: Double, steps: [Double]) {
            var l = Loader.standard(limit: limit) { x, z, s in x >= 0 && z >= 0 && Double(x) * s < 6400 && Double(z) * s < 6400 }
            l.beyond = { i, x, z in
                let n = [2, 1, 11][i], m = i == 1 ? 50 : 25
                return (x < 0 || z < 0 || x >= m || z >= m) && x >= -n && z >= -n && x < m + n && z < m + n
            }
            var jobs: [(Double, Loader.Key, Double)] = [], t = 0.0, late = 0, first = -1.0, most = 0, d = Dice(1), step = 0.0,
                steps: [Double] = [],
                ready: [Loader.Key] = [], times: [Loader.Key: Int] = [:], gaps = 0
            while t < secs {
                let (x, z, vx, vz) = path(t)
                if first < 0 && l.ready(x, z) { first = t }
                // one piece shown a picture
                for j in jobs where j.0 <= t {
                    if l.finished(j.1, ms: j.2, bytes: Int(bytes[j.1.layer] * d.r(0.7, 1.3))) { ready.append(j.1) }
                }
                jobs.removeAll { $0.0 <= t }
                if let k = ready.first {
                    l.shown(k)
                    ready.removeFirst()
                }
                var r: (start: [Loader.Key], drop: [Loader.Key]) = ([], [])
                let c0 = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
                r = l.step(x, z, vx, vz, now: t, blind: first < 0)
                // its own time only: other programs on this Mac must not count
                steps.append(Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - c0) / 1e6)
                step = max(step, steps.last!)
                for k in r.start {
                    if first >= 0 { times[k, default: 0] += 1 }
                    let c = cost[k.layer] * slow * d.r(0.6, 1.8) * (k.layer == 2 && t > 20 ? lag : 1)
                    jobs.append((t + c / 1000, k, c))
                }
                ready.removeAll { r.drop.contains($0) }
                if first >= 0 { late += l.lateNow.filter { l.away($0, x, z) < 250 }.count }
                most = max(most, l.bytes)
                // a little inside of where the skyline is due, every square is there from close by or from afar
                if first >= 0 && Int(t * 60) % 6 == 0 {
                    let n = Int(l.layers[2].due / 256) + 1, i = Int(x / 256), j = Int(z / 256)
                    for q in (j - n)...(j + n) {
                        for p in (i - n)...(i + n) {
                            let near = Loader.Key(layer: 0, x: p, z: q), far = Loader.Key(layer: 2, x: p, z: q)
                            if l.there(2, p, q) && l.away(far, x, z) < l.layers[2].due - 50 && l.pieces[near]?.state != .shown
                                && l.pieces[far]?.state != .shown
                            {
                                gaps += 1
                            }
                        }
                    }
                }
                t += 1.0 / 60
            }
            let again = times.values.filter { $0 > 1 }.count
            print(
                String(
                    format:
                        "   %@: all there after %.1f s, %d pieces made, %d of them again, %d let go, at most %.0f MB, %.2f ms a step at worst, %d late, %d gaps",
                    name, first, l.made, again, l.dropped, Double(most) / 1e6, step, late, gaps))
            // The same drive decides the same things. A rented machine is interrupted in every one, but at another step each time: so the better time of each step counts
            if step >= 3 && !repeated {
                let other = drive(
                    name + ", once more", slow: slow, limit: limit, bytes: bytes, cost: cost, lag: lag, repeated: true, path, secs
                ).steps
                step = zip(steps, other).reduce(0) { max($0, min($1.0, $1.1)) }
            }
            return (late, first, most, again, gaps, step, steps)
        }
        func line(_ v: Double) -> (Double) -> (Double, Double, Double, Double) {
            { t in
                let g = max(0, t - 8)
                return (300 + g * v, 3000 + g * v * 0.12, t > 8 ? v : 0, t > 8 ? v * 0.12 : 0)
            }
        }
        let a = drive("200 km/h, makers 4 times slower", slow: 4, line(55.6), 105)
        check(a.late == 0 && a.first > 0, "nothing missing within 250 m at 200 km/h (modelled fronts are shown from 150 m)")
        let b = drive(
            "200 km/h, right-angled bends every 400 m", slow: 4,
            { t in
                let g = max(0, t - 8) * 55.6, n = Int(g / 400), r = g - Double(n) * 400, s = Double(n / 2) * 400
                return n % 2 == 0 ? (400 + s + r, 400 + s, t > 8 ? 55.6 : 0, 0) : (800 + s, 400 + s + r, 0, t > 8 ? 55.6 : 0)
            }, 90)
        check(b.late == 0, "nothing missing on a zigzag")
        let c = drive(
            "there and back over the same border", slow: 4,
            { t in
                let u = sin(t * 0.8) * 30
                return (2560 + u, 2560 + u, 24 * cos(t * 0.8), 24 * cos(t * 0.8))
            }, 120)
        check(c.late == 0 && c.again == 0, "nothing made twice at a border")
        // beyond the wall there are far squares with no near one that could ever hide them
        let corner = drive("arriving in a corner of the town", slow: 1, { _ in (20, 20, 0, 0) }, 6)
        check(corner.first > 0 && corner.gaps == 0, "everything gets there at the edge of the town as well")
        let e = drive("heavy pieces, 600 MB allowed", slow: 2, limit: 600_000_000, bytes: [7e6, 5e6, 0.3e6], line(55.6), 105)
        check(e.most < 620_000_000 && e.late == 0, "stays inside its memory: \(e.most / 1_000_000) MB of 600, \(e.late) late")
        // from the twentieth second on, what lies behind a square takes half a second to come back, as on a Mac that is busy
        let tight = drive(
            "there and back, 400 MB allowed, slow skyline", slow: 4, limit: 400_000_000, lag: 25,
            { t in
                let g = max(0, t - 8) * 0.037
                return (3200 + sin(g) * 1500, 3200, t > 8 ? 55.5 * cos(g) : 0, 0)
            }, 188)
        check(
            [a, b, c, e, tight].allSatisfy { $0.gaps == 0 }, "no gap in the skyline: \([a, b, c, e, tight].map(\.gaps))")
        check(tight.most < 420_000_000 && tight.late == 0, "nor anything late when memory is short: \(tight.most / 1_000_000) MB of 400")
        // pushed along without a speed, so nothing looks ahead; memory so short that every distance is down to what is due
        let pushed = drive(
            "pushed at 100 km/h, 300 MB allowed", slow: 1, limit: 300_000_000, { t in (300 + max(0, t - 8) * 28, 3000, 0, 0) }, 100)
        check(pushed.late == 0, "a piece is asked for before it is due, however short memory is: \(pushed.late) late")
        let slowest = max(a.step, b.step, c.step, e.step, tight.step, pushed.step)
        check(slowest < 3, String(format: "deciding is quick: %.2f ms at worst", slowest))
    }

    /// the scenery beyond the wall: every square there comes from the town, lies on ground that goes on from the border, and is laid out without faults; nobody gets out
    static func edge() {
        let (f0, tiles) = TestTown.make(), f = PlanFile.read(Data(f0.bytes(tiles)))!, e = TownEdge(f)
        func ground(_ i: Int, _ j: Int) -> Int { TestTown.spot(min(max(i, 0), 400), min(max(j, 0), 400)) }
        var near = 0, wrong = 0, faults = 0, float = 0.0, worst = 0.0
        for (k, r) in e.out where r <= 2 {
            let x = k >> 13 - 4096, z = k & 8191 - 4096, q = e.source(x, z), t = TownEdge.moved(f.tile(q.0, q.1)!, x, z, ground)
            near += 1
            for j in 0...16 {
                for i in 0...16 {
                    let gx = x * 16 + i, gz = z * 16 + j
                    if gx >= 0 && gx <= 400 && gz >= 0 && gz <= 400 && t.heights[j * 17 + i] != TestTown.spot(gx, gz) { wrong += 1 }
                }
            }
            for h in t.houses where h.home {
                let c = h.rings[0].reduce(MM(0, 0), +),
                    g = PlanTile.height(t.heights, t.lo, MM(c.x / h.rings[0].count, c.y / h.rings[0].count))
                float = max(float, abs(Double(h.base) - g))
            }
            if near % 6 == 0 {
                var g: Flat! = nil
                worst = max(worst, ms { g = lay(t).0 })
                if g.fault() != nil { faults += 1 }
            }
        }
        check(near == 27 * 4 + 25 * 4 - 8 + 0 || near == 29 * 29 - 625, "\(near) squares stand in two rows round the town")
        check(
            wrong == 0 && faults == 0,
            String(
                format:
                    "their ground goes on from the border (%d points wrong), %d with a fault, houses at most %.0f cm above or below the ground at their middle",
                wrong, faults, float))
        var d = Dice(4), out = 0
        for _ in 0..<20000 {
            let p = SIMD2<Float>(Float(d.r(-900, 7300)), Float(d.r(-900, 7300))), r = Float(d.r(0.2, 1.2)), q = e.back(p, r) ?? p
            let m = TownEdge.thick + r - 0.001
            if q.x < 0 || q.y < 0 || q.x > 6400 || q.y > 6400 || (q != p && (q.x < m || q.y < m || q.x > 6400 - m || q.y > 6400 - m)) {
                out += 1
            }
        }
        check(out == 0, "20,000 places outside are brought back inside the wall (\(out) not)")
        // a town with a bay and a hole in it
        var g = f
        for z in 0..<9 { for x in 0..<7 { g.index[PlanFile.key(x, z)] = nil } }
        g.index[PlanFile.key(12, 12)] = nil
        let u = TownEdge(g)
        check(
            u.sides(7, 3) == .west && u.sides(3, 9) == .north && u.sides(11, 12) == .east && u.has(u.source(3, 3).0, u.source(3, 3).1)
                && u.scenery(0, 6, 8) && !u.scenery(0, 3, 3) && u.scenery(2, 3, 3),
            "a town with a bay and a hole has its walls in the right places")
        let b = u.back(SIMD2(1700, 700), 0.5)!, c = u.back(SIMD2(3200, 3200), 0.5)!
        check(b.x > 1792.9 && b.y == 700 && !(c.x > 3072 && c.x < 3328 && c.y > 3072 && c.y < 3328), "and nobody stays in them")
    }

    /// ground of one tile on street level, and what each piece is
    static func lay(_ t: PlanTile) -> (Flat, [Ground]) {
        let g = Flat(t.lo, t.hi)
        var kind: [Ground] = []
        for a in t.areas where a.level == 0 {
            g.add(a.rings, area: Int32(kind.count))
            kind.append(a.kind)
        }
        for h in t.houses {
            g.add(h.rings, area: Int32(kind.count))
            kind.append(.house)
        }
        g.build()
        return (g, g.regions.map { r in Ground.top(r.filter { $0.turn != 0 }.map { kind[Int($0.area)] }) })
    }

    /// a picture of a plan from above: every piece in its own colour, or in the one that is asked for
    static func picture(
        _ fs: [(Flat, (Int) -> UInt32?)], _ lo: MM, _ hi: MM, to path: String, size: Int = 1400, lines: Bool = true,
        extra: ((CGContext, (MM) -> CGPoint) -> Void)? = nil
    ) {
        let k = Double(size) / Double(max(hi.x - lo.x, hi.y - lo.y)), W = Int(Double(hi.x - lo.x) * k), H = Int(Double(hi.y - lo.y) * k),
            c = CGContext(
                data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        c.setFillColor(CGColor(gray: 1, alpha: 1))
        c.fill(CGRect(x: 0, y: 0, width: W, height: H))
        func at(_ p: MM) -> CGPoint { CGPoint(x: Double(p.x - lo.x) * k, y: Double(H) - Double(p.y - lo.y) * k) }
        for (f, colour) in fs {
            for t in 0..<f.count {
                guard let u = colour(Int(f.region[t])) else { continue }
                let v = f.tri(t)
                c.beginPath()
                c.move(to: at(f.pts[v.0]))
                c.addLine(to: at(f.pts[v.1]))
                c.addLine(to: at(f.pts[v.2]))
                c.closePath()
                let col = CGColor(
                    red: CGFloat(u >> 16 & 255) / 255, green: CGFloat(u >> 8 & 255) / 255, blue: CGFloat(u & 255) / 255, alpha: 1)
                c.setFillColor(col)
                c.setStrokeColor(lines ? CGColor(gray: 0, alpha: 0.35) : col)
                c.setLineWidth(lines ? 0.5 : 0.7)
                c.drawPath(using: .fillStroke)
            }
        }
        extra?(c, at)
        let d = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(d, c.makeImage()!, nil)
        CGImageDestinationFinalize(d)
    }
    static func mixed(_ f: Flat) -> (Int) -> UInt32? {
        { r in
            if f.regions[r].isEmpty { return nil }
            var h = UInt32(truncatingIfNeeded: r) &* 2654435761
            h ^= h >> 13
            return 0x707070 + (h & 0x7f7f7f)
        }
    }
}

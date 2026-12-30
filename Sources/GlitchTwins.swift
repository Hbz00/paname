import simd
import Foundation
import QuartzCore

/// Two surfaces in the very same place flicker: which of them is drawn changes from picture to picture. This looks for them by calculation, without drawing.
extension SelfTest {
    struct Tile { var a: V3, b: V3, c: V3, n: V3, ua: V2, ub: V2, uc: V2, col: UInt32, mat: Int, ao: Int, src = -1 }
    static func tiles(_ q: Geo, _ r: Range<Int>, _ t: SInst? = nil) -> [Tile] {
        let v = (q.vb.contents() + q.vo).assumingMemoryBound(to: PV.self), ix = q.order(0..<r.upperBound)
        var o: [Tile] = []
        o.reserveCapacity(r.count / 3)
        func P(_ p: PV) -> V3 {
            let k = V4(p.px, p.py, p.pz, 1)
            if let t = t { return V3(simd_dot(t.r0, k), simd_dot(t.r1, k), simd_dot(t.r2, k)) }
            return V3(p.px, p.py, p.pz)
        }
        var i = r.lowerBound
        while i + 2 < r.upperBound {
            let x = v[Int(ix[i])], y = v[Int(ix[i + 1])], z = v[Int(ix[i + 2])]
            i += 3
            let a = P(x), b = P(y), c = P(z), n = simd_cross(b - a, c - a), l = simd_length(n)
            if !(l >= 1e-7) {
                if l.isNaN || !a.x.isFinite { print("NOT A NUMBER in geometry \(q.gid) at \(P(x)) \(t.map { "\($0)" } ?? "")") }
                continue
            }
            let tint = x.aux & 256 != 0 && t != nil ? Geo.packed(V3(t!.tint.x, t!.tint.y, t!.tint.z)) : 0
            o.append(
                Tile(
                    a: a, b: b, c: c, n: n / l, ua: V2(x.u, x.v), ub: V2(y.u, y.v), uc: V2(z.u, z.v), col: x.c ^ tint,
                    mat: Int(x.aux & 255), ao: Int(x.aux >> 16 & 255)))
        }
        return o
    }
    /// how two surfaces in one place differ at a point: 3 material or colour, 2 light, 1 only the place on the picture, 0 not at all
    static func differ(_ s: Tile, _ t: Tile, _ p: V3) -> Int {
        if s.mat != t.mat || s.col != t.col { return 3 }
        if abs(s.ao - t.ao) > 10 { return 2 }
        func uv(_ q: Tile) -> V2 {
            let e = q.b - q.a, f = q.c - q.a, d = p - q.a, A = simd_dot(e, e), B = simd_dot(e, f), C = simd_dot(f, f), D = simd_dot(d, e),
                E = simd_dot(d, f), k = A * C - B * B
            if k < 1e-12 { return q.ua }
            let u = (C * D - B * E) / k, w = (A * E - B * D) / k
            return q.ua + (q.ub - q.ua) * u + (q.uc - q.ua) * w
        }
        return simd_distance(uv(s), uv(t)) > 0.02 ? 1 : 0
    }
    /// pairs that lie in one plane, look the same way and overlap: (place, square metres, how they differ, materials)
    static func twins(_ l: [Tile], _ eps: Float = 0.0006) -> [(V3, Float, Int, Int, Int, Int, Int)] {
        struct K: Hashable { var x: Int, y: Int, z: Int, d: Int }
        var g: [K: [Int]] = [:]
        var out: [(V3, Float, Int, Int, Int, Int, Int)] = []
        for (i, t) in l.enumerated() {
            let q = t.n * 40
            g[
                K(x: Int(q.x.rounded()), y: Int(q.y.rounded()), z: Int(q.z.rounded()), d: Int((simd_dot(t.n, t.a) / 0.004).rounded(.down))),
                default: []
            ].append(i)
        }
        for (k, v) in g {
            var w = v
            let own = v.count
            if let u = g[K(x: k.x, y: k.y, z: k.z, d: k.d + 1)] { w += u }
            if w.count < 2 { continue }
            let n = l[v[0]].n, ax = simd_normalize(abs(n.y) < 0.9 ? simd_cross(V3(0, 1, 0), n) : simd_cross(V3(0, 0, 1), n)),
                ay = simd_cross(n, ax)
            struct F { var i: Int, own: Bool, p: (V2, V2, V2), lo: V2, hi: V2 }
            var f = w.enumerated().map { (j, i) -> F in
                let t = l[i]
                func P(_ p: V3) -> V2 { V2(simd_dot(p, ax), simd_dot(p, ay)) }
                let a = P(t.a), b = P(t.b), c = P(t.c)
                return F(i: i, own: j < own, p: (a, b, c), lo: simd_min(a, simd_min(b, c)), hi: simd_max(a, simd_max(b, c)))
            }
            f.sort { $0.lo.x < $1.lo.x }
            for i in f.indices {
                var j = i + 1
                while j < f.count && f[j].lo.x < f[i].hi.x - 1e-4 {
                    defer { j += 1 }
                    let s = f[i], t = f[j]
                    if !s.own && !t.own || s.lo.y > t.hi.y - 1e-4 || t.lo.y > s.hi.y - 1e-4 { continue }
                    let S = l[s.i], T = l[t.i]
                    if simd_dot(S.n, T.n) < 0.9995 { continue }
                    if abs(simd_dot(S.n, T.a - S.a)) > eps { continue }
                    var p = [s.p.0, s.p.1, s.p.2]
                    let q = [t.p.0, t.p.1, t.p.2], sg: Float = cross2(q[1] - q[0], q[2] - q[0]) > 0 ? 1 : -1
                    for e in 0..<3 where !p.isEmpty {
                        let a = q[e], d = q[(e + 1) % 3] - a
                        var o: [V2] = []
                        for m in p.indices {
                            let u = p[m], w = p[(m + 1) % p.count], x = cross2(d, u - a) * sg, y = cross2(d, w - a) * sg
                            if x >= 0 { o.append(u) }
                            if (x > 0) != (y > 0), abs(x - y) > 1e-12 { o.append(u + (w - u) * (x / (x - y))) }
                        }
                        p = o
                    }
                    if p.count < 3 { continue }
                    var A: Float = 0
                    for m in 1..<(p.count - 1) { A += cross2(p[m] - p[0], p[m + 1] - p[0]) }
                    A = abs(A) * 0.5
                    if A < 2e-5 || S.n.y < -0.9 && S.src >= 0 && S.mat != T.mat && abs(S.a.y - City.ground(V2(S.a.x, S.a.z)) - 0.16) < 0.1 {
                        continue
                    }
                    let c = p.reduce(V2(0, 0), +) / Float(p.count), P = ax * c.x + ay * c.y + n * simd_dot(n, S.a), k = differ(S, T, P)
                    if k > 0 { out.append((P, A, k, S.mat, T.mat, S.src, T.src)) }
                }
            }
        }
        return out
    }
    static func name(_ m: Int) -> String { M(rawValue: m).map { "\($0)" } ?? "\(m)" }

    /// models (every distance version), houses with all their parts, then the ground of the whole town
    static func twinHunt(_ what: String) {
        let t0 = CACurrentMediaTime(), c: City = g.city, w = c.world
        func sum(_ r: [(V3, Float, Int, Int, Int, Int, Int)]) -> String {
            var d: [String: (Float, V3, Float)] = [:]
            for q in r {
                let k =
                    "\(name(min(q.3, q.4)))/\(name(max(q.3, q.4))) kind \(q.2)"
                    + (q.5 >= 0 ? " models \(min(q.5, q.6)) \(max(q.5, q.6))" : "")
                var e = d[k] ?? (0, q.0, 0)
                e.0 += q.1
                if q.1 > e.2 {
                    e.1 = q.0
                    e.2 = q.1
                }
                d[k] = e
            }
            return d.sorted { $0.value.0 > $1.value.0 }.prefix(what.count == 1 ? 40 : 8).map {
                String(format: "%@ %.0f cm2 at %.2f,%.2f,%.2f", $0.key, $0.value.0 * 10000, $0.value.1.x, $0.value.1.y, $0.value.1.z)
            }.joined(separator: "; ")
        }
        if what.contains("m") {
            var bad = 0
            for (i, m) in w.models.enumerated() {
                for (j, q) in m.lods.enumerated() {
                    let r = twins(tiles(q, q.opaque) + tiles(q, q.cut)).filter { $0.2 >= 2 }, A = r.reduce(0) { $0 + $1.1 }
                    if A > 0.0004 {
                        bad += 1
                        log(String(format: "model %d version %d: %.0f cm2 double: ", i, j, A * 10000) + sum(r))
                    }
                }
            }
            log("models: \(w.models.count) looked at, \(bad) versions with double surfaces")
        }
        if what.contains("h") {
            let step = 23, pick = Array(stride(from: 0, to: w.blds.count, by: step))
            var res = [[(V3, Float, Int, Int, Int, Int, Int)]](repeating: [], count: pick.count)
            let lock = NSLock()
            DispatchQueue.concurrentPerform(iterations: pick.count) { k in
                let b = w.blds[pick[k]]
                var l: [Tile] = []
                for r in b.runs {
                    let q = w.models[r.model].lods[0]
                    for i in 0..<r.count {
                        let n0 = l.count
                        l += tiles(q, q.opaque, w.insts[r.first + i])
                        for z in n0..<l.count { l[z].src = r.model }
                    }
                }
                let r = twins(l).filter { $0.2 >= 2 }
                lock.lock()
                res[k] = r
                lock.unlock()
            }
            let all = res.flatMap { $0 }
            log(
                String(
                    format: "houses: %d looked at, %.1f m2 double between their parts, in %d houses: ", pick.count,
                    all.reduce(0) { $0 + $1.1 }, res.filter { $0.reduce(0) { $0 + $1.1 } > 0.01 }.count) + sum(all))
        }
        if what.contains("g") { ground() }
        if what.contains("a") {
            r.resize(320, 200, 0.667)
            audit(0, paper())
        }
        if what.contains("p"), let l = ProcessInfo.processInfo.environment["PROBE"] {
            for q in l.split(separator: ";") {
                let v = q.split(separator: ",").map { Float($0)! }
                probe(V2(v[0], v[1]))
            }
        }
        if what.contains("z") {
            floating()
            astray()
        }
        log(String(format: "looked for double surfaces in %.1f s", CACurrentMediaTime() - t0))
    }
    /// every surface above and below one point of the ground, highest first
    static func heap(_ p: V2, _ l: [Tile]) -> [(Float, Tile)] {
        var o: [(Float, Tile)] = []
        for t in l where abs(t.n.y) > 0.3 {
            let a = V2(t.a.x, t.a.z), b = V2(t.b.x, t.b.z), c = V2(t.c.x, t.c.z), den = cross2(b - a, c - a)
            if abs(den) < 1e-7 { continue }
            let u = cross2(p - a, c - a) / den, v = cross2(b - a, p - a) / den
            if u < 0 || v < 0 || u + v > 1 { continue }
            o.append((t.a.y + (t.b.y - t.a.y) * u + (t.c.y - t.a.y) * v, t))
        }
        return o.sorted { $0.0 > $1.0 }
    }
    static func near(_ p: V2) -> [Tile] {
        (g.city.world.chunks + g.city.world.details).flatMap { q -> [Tile] in
            abs(q.center.x - p.x) > q.radius + 5 || abs(q.center.z - p.y) > q.radius + 5 ? [] : tiles(q, q.opaque)
        }.filter {
            min($0.a.x, $0.b.x, $0.c.x) < p.x + 0.1 && max($0.a.x, $0.b.x, $0.c.x) > p.x - 0.1 && min($0.a.z, $0.b.z, $0.c.z) < p.y + 0.1
                && max($0.a.z, $0.b.z, $0.c.z) > p.y - 0.1
        }
    }
    static func probe(_ p: V2) {
        let h = City.ground(p)
        log(
            String(format: "at %.2f,%.2f the round ground is at %.3f; ", p.x, p.y, h)
                + heap(p, near(p)).filter { abs($0.0 - h) < 1.5 }.map {
                    String(format: "%@%@ %+.3f", name($0.1.mat), $0.1.n.y < 0 ? " (looks down)" : "", $0.0 - h)
                }.joined(separator: ", "))
        for q in g.city.signals where dist(q.p, p) < 4 {
            let c: City = g.city, F = c.roads.faces.indices.filter { polyContains(c.roads.pts(c.roads.faces[$0]), q.p) }
            log(
                "  light at \(q.p) node \(q.node) edge \(q.edge), on a street \(c.roads.onRoad(q.p)), in \(F.map { "\($0) \(c.roads.faces[$0].kind) block \(c.blocks.contains { b in F.contains(b.face) })" }), inside a kerb line \(c.rims.contains { polyContains($0, q.p) }) of \(c.rims.count)"
            )
        }
    }
    /// things that belong on the pavement but have the carriageway under their foot, by the surfaces as built
    static func astray() {
        let c: City = g.city,
            nm: [Int: String] = [
                c.mLamp[0]: "lamp", c.mLamp[1]: "big lamp", c.mBench: "bench", c.mMorris: "column", c.mFountain: "fountain",
                c.mKiosk: "kiosk", c.mMetro: "metro", c.mBikes: "bikes", c.mSignal: "traffic light", c.mBollard: "bollard",
                c.mCabinet: "cabinet"
            ]
        let road = [M.road, .sett, .mark].map(\.rawValue)
        var bad: [String: [V2]] = [:], all: [String: Int] = [:], G: [SIMD2<Int32>: [Tile]] = [:]
        func key(_ x: Float, _ y: Float) -> SIMD2<Int32> { SIMD2(Int32(floor(x / 8)), Int32(floor(y / 8))) }
        for q in c.world.chunks {
            for t in tiles(q, q.opaque) where t.n.y > 0.3 {
                let u = key(min(t.a.x, t.b.x, t.c.x), min(t.a.z, t.b.z, t.c.z)), v = key(max(t.a.x, t.b.x, t.c.x), max(t.a.z, t.b.z, t.c.z))
                for x in u.x...v.x { for y in u.y...v.y { G[SIMD2(x, y), default: []].append(t) } }
            }
        }
        // the carriageway against the round ground that wheels and feet go by
        var off: [(Float, V2)] = [], seen = 0
        for e in c.roads.edges where !e.dead {
            let a = c.roads.nodes[e.a].p, b = c.roads.nodes[e.b].p, L = dist(a, b), d = (b - a) / max(L, 0.01)
            var s: Float = 0
            while s < L {
                for o in [Float(-0.4), -0.2, 0, 0.2, 0.4] {
                    let p = a + d * s + perp(d) * (o * e.w), h = City.ground(p)
                    if h > 0.0001, let t = heap(p, G[key(p.x, p.y)] ?? []).first(where: { abs($0.0 - h) < 0.7 }),
                        road.contains(t.1.mat) || t.1.mat == M.pave.rawValue
                    {
                        seen += 1
                        off.append((t.0 - h, p))
                    }
                }
                s += 1.5
            }
        }
        off.sort { abs($0.0) > abs($1.0) }
        log(
            "carriageway on the hill at \(seen) points: off by more than 3 cm at \(off.filter { abs($0.0) > 0.03 }.count), 6 cm \(off.filter { abs($0.0) > 0.06 }.count), 10 cm \(off.filter { abs($0.0) > 0.1 }.count): "
                + off.prefix(16).map { String(format: "%+.3f at %.1f,%.1f", $0.0, $0.1.x, $0.1.y) }.joined(separator: "; "))
        var walk: [(Float, V2)] = []
        seen = 0
        for o in c.rims {
            let r = City.Rim(o)
            for i in o.indices {
                let j = (i + 1) % o.count, L = dist(o[i], o[j])
                var s: Float = 0
                while s < L {
                    let p = mix2(o[i], o[j], s / L) + (r.n[i]) * Float(0.7), h = City.ground(p)
                    s += 1.5
                    if h > 0.0001, c.dip(p, back: 0) == 0,
                        let t = heap(p, G[key(p.x, p.y)] ?? []).first(where: {
                            abs($0.0 - h) < 0.9 && [M.foot, .slabs, .kerb, .grass, .sand].map(\.rawValue).contains($0.1.mat)
                        })
                    {
                        seen += 1
                        walk.append((t.0 - h - 0.16, p))
                    }
                }
            }
        }
        walk.sort { abs($0.0) > abs($1.0) }
        log(
            "pavement on the hill at \(seen) points: off by more than 3 cm at \(walk.filter { abs($0.0) > 0.03 }.count), 6 cm \(walk.filter { abs($0.0) > 0.06 }.count), 10 cm \(walk.filter { abs($0.0) > 0.1 }.count): "
                + walk.prefix(16).map { String(format: "%+.3f at %.1f,%.1f", $0.0, $0.1.x, $0.1.y) }.joined(separator: "; "))
        for (_, _, l) in c.world.cells {
            for q in l {
                guard let n = nm[q.model] else { continue }
                let p = V2(q.p.x, q.p.z), h = City.ground(p)
                all[n, default: 0] += 1
                if let top = heap(p, G[key(p.x, p.y)] ?? []).first(where: { $0.0 < h + 0.6 && $0.0 > h - 0.6 }),
                    road.contains(top.1.mat) || (top.1.mat == M.pave.rawValue && top.0 < h + 0.08)
                {
                    bad[n, default: []].append(p)
                }
            }
        }
        for (n, k) in all.sorted(by: { $0.key < $1.key }) {
            let b = bad[n] ?? []
            log(
                "\(n): \(k), with the road under it \(b.count): "
                    + b.prefix(12).map { String(format: "%.1f,%.1f", $0.x, $0.y) }.joined(separator: " "))
        }
    }
    /// paint on the road, wherever it hangs above what is under it or is covered by it
    static func floating() {
        let w = g.city.world
        var n = 0, hang = 0, under = 0, worst: (Float, V2) = (0, .zero), over: [String: Int] = [:], deep: [(Float, V2)] = []
        let lock = NSLock()
        let all = (w.chunks + w.details).map { tiles($0, $0.opaque.count > 0 ? $0.opaque : $0.blend).filter { $0.n.y > 0.3 } }
        struct C: Hashable { var x: Int, y: Int }
        var grid: [C: [Tile]] = [:]
        for l in all {
            for t in l
            where t.mat != M.mark.rawValue
                && City.ground(V2(t.a.x, t.a.z)) + City.ground(V2(t.b.x, t.b.z)) + City.ground(V2(t.c.x, t.c.z)) > 0.02
            {
                for x in Int(floor(min(t.a.x, t.b.x, t.c.x) / 8))...Int(floor(max(t.a.x, t.b.x, t.c.x) / 8)) {
                    for y in Int(floor(min(t.a.z, t.b.z, t.c.z) / 8))...Int(floor(max(t.a.z, t.b.z, t.c.z) / 8)) {
                        grid[C(x: x, y: y), default: []].append(t)
                    }
                }
            }
        }
        DispatchQueue.concurrentPerform(iterations: all.count) { k in
            for t in all[k] where t.mat == M.mark.rawValue {
                let m = (t.a + t.b + t.c) / 3, p = V2(m.x, m.z)
                if City.ground(p) < 0.02 { continue }
                let under1 = heap(p, grid[C(x: Int(floor(p.x / 8)), y: Int(floor(p.y / 8)))] ?? []).filter { abs($0.0 - m.y) < 0.6 }.first
                guard let u = under1 else { continue }
                let d = m.y - u.0
                lock.lock()
                n += 1
                if d > 0.02 {
                    hang += 1
                    if d > worst.0 { worst = (d, p) }
                } else if d < 0 {
                    under += 1
                    over[
                        "\(name(u.1.mat)) \(d < -0.02 ? "over 2 cm" : d < -0.01 ? "1 to 2 cm" : d < -0.003 ? "3 to 10 mm" : "under 3 mm")",
                        default: 0] += 1
                    if d < -0.01 { deep.append((d, p)) }
                }
                lock.unlock()
            }
        }
        log(
            String(
                format:
                    "paint on the hill: %d pieces, %d hang more than 2 cm above what is under them (most %.3f m at %.1f,%.1f), %d are covered: ",
                n, hang, worst.0, worst.1.x, worst.1.y, under) + "\(over) "
                + deep.sorted { $0.0 < $1.0 }.prefix(14).map { String(format: "%.3f at %.1f,%.1f", $0.0, $0.1.x, $0.1.y) }.joined(
                    separator: "; "))
    }
    /// the two uppermost surfaces of the ground, every 12 cm: closer together than 0.15 mm and different to look at, they flicker
    static func ground() {
        let w = g.city.world, h: Float = 0.12
        var res = [[(V2, Int, String)]](repeating: [], count: w.chunks.count)
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: w.chunks.count) { k in
            let q = w.chunks[k]
            let l = tiles(q, q.opaque).filter {
                $0.n.y > 0.8 && abs(($0.a.y + $0.b.y + $0.c.y) / 3 - City.ground(V2($0.a.x, $0.a.z))) < 1.2
            }
            if l.isEmpty { return }
            var lo = V2(1e9, 1e9), hi = -lo
            for t in l {
                for p in [t.a, t.b, t.c] {
                    lo = simd_min(lo, V2(p.x, p.z))
                    hi = simd_max(hi, V2(p.x, p.z))
                }
            }
            let W = Int((hi.x - lo.x) / h) + 2, H = Int((hi.y - lo.y) / h) + 2
            if W * H > 40_000_000 { return }
            var top = [(Float, Int32)](repeating: (-1e9, -1), count: W * H), two = top, out: [(V2, Int, String)] = []
            for (i, t) in l.enumerated() {
                let a = V2(t.a.x, t.a.z), b = V2(t.b.x, t.b.z), c = V2(t.c.x, t.c.z), den = cross2(b - a, c - a)
                if abs(den) < 1e-7 { continue }
                let i0 = max(0, Int((min(a.x, b.x, c.x) - lo.x) / h - 0.5)), i1 = min(W - 1, Int((max(a.x, b.x, c.x) - lo.x) / h + 0.5)),
                    j0 = max(0, Int((min(a.y, b.y, c.y) - lo.y) / h - 0.5)), j1 = min(H - 1, Int((max(a.y, b.y, c.y) - lo.y) / h + 0.5))
                if i0 > i1 || j0 > j1 { continue }
                for j in j0...j1 {
                    for x in i0...i1 {
                        let p = lo + V2(Float(x) + 0.5, Float(j) + 0.5) * h, u = cross2(p - a, c - a) / den, v = cross2(b - a, p - a) / den
                        if u < 1e-3 || v < 1e-3 || u + v > 0.999 { continue }
                        let y = t.a.y + (t.b.y - t.a.y) * u + (t.c.y - t.a.y) * v, s = j * W + x
                        if y > top[s].0 {
                            two[s] = top[s]
                            top[s] = (y, Int32(i))
                        } else if y > two[s].0 {
                            two[s] = (y, Int32(i))
                        }
                    }
                }
            }
            for s in top.indices where two[s].1 >= 0 && top[s].0 - two[s].0 < 0.00015 {
                let p = lo + V2(Float(s % W) + 0.5, Float(s / W) + 0.5) * h, A = l[Int(top[s].1)], B = l[Int(two[s].1)],
                    d = differ(A, B, V3(p.x, top[s].0, p.y))
                if d > 0 {
                    if ProcessInfo.processInfo.environment["AT"].map({ q in
                        let v = q.split(separator: ",").map { Float($0)! }
                        return dist(p, V2(v[0], v[1])) < 1.0
                    }) == true {
                        print(
                            "TWO \(p) \(A.a) \(A.b) \(A.c) uv \(A.ua) \(A.ub) \(A.uc) ao \(A.ao) | \(B.a) \(B.b) \(B.c) uv \(B.ua) \(B.ub) \(B.uc) ao \(B.ao)"
                        )
                    }
                    out.append((p, d, "\(name(min(A.mat, B.mat)))/\(name(max(A.mat, B.mat))) kind \(d)"))
                }
            }
            lock.lock()
            res[k] = out
            lock.unlock()
        }
        let all = res.flatMap { $0 }
        var kinds: [String: Int] = [:], cells: [SIMD2<Int32>: (Int, V2, [String: Int])] = [:]
        for q in all {
            kinds[q.2, default: 0] += 1
            let k = SIMD2<Int32>(Int32((q.0.x / 12).rounded()), Int32((q.0.y / 12).rounded()))
            var e = cells[k] ?? (0, q.0, [:])
            e.0 += 1
            e.2[q.2, default: 0] += 1
            cells[k] = e
        }
        log(
            String(format: "ground: %.1f m2 double in %d places; ", Float(all.count) * h * h, cells.count)
                + kinds.sorted { $0.value > $1.value }.prefix(8).map { String(format: "%@ %.1f m2", $0.key, Float($0.value) * h * h) }
                .joined(separator: ", "))
        for e in cells.values.sorted(by: { $0.0 > $1.0 }).prefix(25) {
            log(
                String(format: "  %.2f m2 near %.1f,%.1f  ", Float(e.0) * h * h, e.1.x, e.1.y)
                    + e.2.sorted { $0.value > $1.value }.prefix(3).map { "\($0.key) \($0.value)" }.joined(separator: ", "))
        }
    }
}

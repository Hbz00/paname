import Foundation
import simd

extension Chassis {
    /// The shape of a vehicle seen from above, between the height of its bumpers and that of its bonnet: corners to the right and forward of the middle, counter-clockwise, never smaller than the real body. Made from the models at launch, so a new body brings its own.
    struct Outline {
        // corners; for each side from one corner to the next the direction out and how far out it lies; circle round everything; how far it reaches to the side and ahead
        let p: [V2], m: [V2], d: [Float], R: Float, half: V2
        static var all: [Kind: Outline] = [:]
        static func of(_ k: Kind) -> Outline { all[k] ?? box(Spec.all[k]!) }
        static func box(_ s: Spec) -> Outline {
            let w = s.W / 2, l = s.L / 2
            return Outline([V2(-w, -l), V2(w, -l), V2(w, l), V2(-w, l)])
        }
        /// `most` corners at most: sides are left out by lengthening their neighbours until they meet, those first where that adds least
        init(_ cloud: [V2], most: Int = 14) {
            var h = Outline.hull(cloud)
            while h.count > most {
                var best = -1, add = Float.infinity, at = V2(0, 0)
                for i in h.indices {
                    let n = h.count, a = h[(i + n - 1) % n], b = h[i], c = h[(i + 1) % n], e = h[(i + 2) % n], u = norm(b - a),
                        v = norm(c - e), k = cross2(u, v)
                    if abs(k) < 1e-4 { continue }
                    let t = cross2(c - b, v) / k, s = cross2(c - b, u) / k
                    if t < 0 || s < 0 { continue }
                    let q = b + u * t, g = dist(closestOnSeg(b, c, q).0, q)
                    if g < add {
                        add = g
                        best = i
                        at = q
                    }
                }
                if best < 0 { break }
                h[best] = at
                h.remove(at: (best + 1) % h.count)
            }
            // the direction of a side of a tenth of a millimetre is mostly rounding, and over the length of a car it would cut off a corner
            while h.count > 3, let i = h.indices.first(where: { dist(h[$0], h[($0 + 1) % h.count]) < 0.004 }) {
                let j = (i + 1) % h.count
                h[i] = (h[i] + h[j]) / 2
                h.remove(at: j)
            }
            p = h
            m = h.indices.map { -perp(norm(h[($0 + 1) % h.count] - h[$0])) }
            let mm = m
            d = h.indices.map { simd_dot(h[$0], mm[$0]) }
            R = h.map { len($0) }.max() ?? 0
            half = h.reduce(V2(0, 0)) { simd_max($0, simd_abs($1)) }
        }
        /// the same to the left and to the right: a car that meets a wall head-on must not be turned by a corner left out on one side only
        var even: Outline { Outline(p + p.map { V2(-$0.x, $0.y) }, most: 40) }
        /// the corners of the smallest convex shape round all points
        static func hull(_ a: [V2]) -> [V2] {
            let q = a.sorted { $0.x < $1.x || ($0.x == $1.x && $0.y < $1.y) }
            if q.count < 3 { return q }
            var h: [V2] = []
            for run in [q, q.reversed()] {
                let s = h.count
                for c in run {
                    while h.count >= s + 2, cross2(h[h.count - 1] - h[h.count - 2], c - h[h.count - 1]) <= 1e-7 { h.removeLast() }
                    h.append(c)
                }
                h.removeLast()
            }
            return h
        }
        /// swept from `l.x` to `l.y` to the right and from `l.z` to `l.w` ahead
        func wider(_ l: V4) -> Outline {
            var q: [V2] = []
            q.reserveCapacity(p.count * 4)
            for a in p { for b in [V2(l.x, l.z), V2(l.y, l.z), V2(l.x, l.w), V2(l.y, l.w)] { q.append(a + b) } }
            return Outline(q, most: 20)
        }
        /// how far inside (+) or outside (-) a point is
        func inside(_ q: V2) -> Float {
            var s = -Float.infinity
            for i in p.indices { s = max(s, simd_dot(q, m[i]) - d[i]) }
            if s <= 0 { return -s }
            var b = Float.infinity
            for i in p.indices { b = min(b, dist(closestOnSeg(p[i], p[(i + 1) % p.count], q).0, q)) }
            return -b
        }
    }

}

/// What a vehicle remembers from one step to the next, so that it does not have to look or measure again: the shapes around it, good for the next two metres, and its own outline
final class Nearby {
    #if !BENCH
        var blow: Blow?
    #endif
    var pieces: [(Solids, Int)] = []
    var at = V2(1e9, 0), known = -1, list: [Int32] = [], above = V2(1e9, 0), tall = -1, high: [Int32] = [], outline: Chassis.Outline?,
        pose = SIMD8<Float>(repeating: 99)
}

#if !BENCH
    extension Geo {
        var corners: UnsafeBufferPointer<PV> {
            UnsafeBufferPointer(start: (vb.contents() + vo).assumingMemoryBound(to: PV.self), count: vn)
        }
        /// calls `f` with every triangle, far building faces left out
        @inline(__always) func triangles(_ f: (V3, V3, V3, UInt8) -> Void) {
            let v = corners, ix = Indices(p: ib.contents() + io, short: short)
            func at(_ i: Int) -> V3 {
                let q = v[Int(ix[i])]
                return V3(q.px, q.py, q.pz)
            }
            for r in [opaque, cut, blend] {
                var k = r.lowerBound
                while k + 2 < r.upperBound {
                    f(at(k), at(k + 1), at(k + 2), UInt8(v[Int(ix[k])].aux & 255))
                    k += 3
                }
            }
        }
    }

    /// Everything solid a vehicle can run into, packed for quick looks: the shapes people know (City.cols) and, for vehicles alone, whatever else stands between the height of a bumper and a bonnet without a shape of its own.
    final class Solids {
        // circle round it; rounding; corners in `pts`: one for a post, two for a wall, more for a solid block
        struct Shape { var c: V2, R: Float, r: Float, at: Int, n: Int }
        static let s: Float = 8
        var known = 0  // so many of the shapes for people are in here
        private(set) var shapes: [Shape] = [], pts: [V2] = [], out: [V2] = []  // out: direction out of the side that starts at each corner
        private var cells: [Int: [Int32]] = [:], seen: [UInt32] = [], look: UInt32 = 0
        private var room = UnsafeMutablePointer<V2>.allocate(capacity: 4096)
        deinit { room.deallocate() }
        @inline(__always) private static func key(_ x: Int, _ y: Int) -> Int { (x + 5000) * 20000 + y + 5000 }
        func add(_ q: [V2], _ r: Float) {
            if q.isEmpty { return }
            let q = q.count > 2 && polyArea(q) < 0 ? q.reversed() : q, n = q.count
            var lo = q[0], hi = q[0]
            for p in q {
                lo = simd_min(lo, p)
                hi = simd_max(hi, p)
            }
            let c = (lo + hi) / 2, i = Int32(shapes.count)
            shapes.append(Shape(c: c, R: q.map { dist($0, c) }.max()!, r: r, at: pts.count, n: n))
            seen.append(0)
            pts += q
            out += q.indices.map { n < 2 ? V2(0, 0) : -perp(norm(q[($0 + 1) % n] - q[$0])) }
            lo -= r + 0.1
            hi += r + 0.1
            for x in Int(floor(lo.x / Solids.s))...Int(floor(hi.x / Solids.s)) {
                for y in Int(floor(lo.y / Solids.s))...Int(floor(hi.y / Solids.s)) { cells[Solids.key(x, y), default: []].append(i) }
            }
        }
        func add(_ c: Collider, _ polys: [[V2]]) {
            switch c.kind {
            case 0: add(polys[c.poly], c.r)
            case 1: add([c.a], c.r)
            default: add([c.a, c.b], c.r)
            }
        }
        /// nothing more will be added
        func pack() {
            shapes.trim()
            pts.trim()
            out.trim()
            seen.trim()
            span.trim()
            cells = cells.mapValues {
                var l = $0
                l.trim()
                return l
            }
        }
        /// calls `f` with every shape within R of p, each once
        @inline(__always) func near(_ p: V2, _ R: Float, _ f: (Int, Shape) -> Void) {
            look &+= 1
            let lo = (p - R) / Solids.s, hi = (p + R) / Solids.s
            for x in Int(floor(lo.x))...Int(floor(hi.x)) {
                for y in Int(floor(lo.y))...Int(floor(hi.y)) {
                    guard let l = cells[Solids.key(x, y)] else { continue }
                    for i in l {
                        let k = Int(i)
                        if seen[k] == look { continue }
                        seen[k] = look
                        let q = shapes[k], g = R + q.R + q.r
                        if simd_distance_squared(q.c, p) < g * g { f(k, q) }
                    }
                }
            }
        }
        /// shapes added since the last look
        @inline(__always) func follow(_ c: City) {
            if known < c.cols.count {
                for q in c.cols[known...] { add(q, c.polys) }
                known = c.cols.count
            }
        }
        /// reads off the models what else stands in the way: everything placed in the town and what sticks out of the ground floors, between a bumper and a bonnet
        func learn(_ c: City) {
            let W = c.world
            follow(c)
            let lo: Float = 0.34, hi: Float = 1.15
            struct Key: Hashable { var m: Int, a: Int, b: Int }
            var things: [Key: [[V2]]] = [:], fronts: [Key: [V4]] = [:]
            /// corners of the part of a model between two heights
            func band(_ m: Int, _ y0: Float, _ y1: Float, _ placed: SInst? = nil, _ f: ([V2]) -> Void) {
                let l = W.models[m].lods
                l[min(1, l.count - 1)].triangles { a, b, c, _ in
                    var (a, b, c) = (a, b, c)
                    if let i = placed {
                        func at(_ p: V3) -> V3 {
                            let x = V4(p, 1)
                            return V3(simd_dot(i.r0, x), simd_dot(i.r1, x), simd_dot(i.r2, x))
                        }
                        (a, b, c) = (at(a), at(b), at(c))
                    }
                    let low = min(a.y, b.y, c.y), high = max(a.y, b.y, c.y)
                    if high <= y0 || low >= y1 { return }
                    if low > y0 && high <= y1 {
                        f([V2(a.x, a.z), V2(b.x, b.z), V2(c.x, c.z)])
                        return
                    }
                    let p = [a, b, c]
                    var o: [V2] = []
                    for k in 0..<3 {
                        let u = p[k], v = p[(k + 1) % 3]
                        if u.y >= y0 && u.y <= y1 { o.append(V2(u.x, u.z)) }
                        for y in [y0, y1] where (u.y > y) != (v.y > y) {
                            let t = (y - u.y) / (v.y - u.y)
                            o.append(V2(u.x + (v.x - u.x) * t, u.z + (v.z - u.z) * t))
                        }
                    }
                    if !o.isEmpty { f(o) }
                }
            }
            /// between which heights of the model a vehicle meets it, in steps of 5 cm; on a slope the ground is not the same at both ends of a front
            func key(_ m: Int, _ i: SInst, _ half: Float, _ slack: Float = 0) -> (Key, Float, Float)? {
                let at = V2(i.pos.x, i.pos.z), y = i.pos.y, s = simd_length(V3(i.r0.y, i.r1.y, i.r2.y)), e = V2(i.r0.x, i.r2.x) * half,
                    g = [City.ground(at - e), City.ground(at), City.ground(at + e)], a = lo - slack + g.min()!, b = hi + g.max()!
                if y > b || y < a - 4 || s < 0.01 { return nil }
                let k = Key(m: m, a: Int(((a - y) / s * 20).rounded(.down)), b: Int(((b - y) / s * 20).rounded(.up)))
                return (k, Float(k.a) / 20, Float(k.b) / 20)
            }
            func world(_ i: SInst, _ q: V2) -> V2 { V2(i.r0.x * q.x + i.r0.z * q.y + i.r0.w, i.r2.x * q.x + i.r2.z * q.y + i.r2.w) }
            // what leans is cut where it stands
            for q in W.cells.flatMap({ $0.2 }) {
                let i = q.inst, tilted = abs(i.r1.x) + abs(i.r1.z) > 0.01 * abs(i.r1.y), y = City.ground(V2(i.pos.x, i.pos.z))
                guard
                    let (k, y0, y1) = tilted
                        ? (abs(i.pos.y - y) < 3 ? (Key(m: -1, a: 0, b: 0), y + lo, y + hi) : nil) : key(q.model, i, 0, 0.04)
                else { continue }
                // what is less than half a metre apart is one piece
                let l =
                    (tilted ? nil : things[k])
                    ?? {
                        var at: [Int: [V2]] = [:]
                        band(q.model, y0, y1, tilted ? i : nil) { o in
                            for (n, p) in o.enumerated() {
                                let q = o[(n + 1) % o.count], m = max(1, Int(dist(p, q) / 0.35 + 0.99))
                                for t in 0..<m {
                                    let e = mix2(p, q, Float(t) / Float(m))
                                    at[City.key(e, 0.4), default: []].append(e)
                                }
                            }
                        }
                        var r: [[V2]] = [], left = Set(at.keys)
                        while let f = left.popFirst() {
                            var st = [f], c: [V2] = []
                            while let x = st.popLast() {
                                c += at[x]!
                                for a in -1...1 {
                                    for b in -1...1 where left.remove(x + a * 20000 + b) != nil { st.append(x + a * 20000 + b) }
                                }
                            }
                            let h = Chassis.Outline(c, most: 10).p
                            if h.count > 2 { r.append(h) }
                        }
                        things[k] = r
                        return r
                    }()
                for h in l {
                    let w = tilted ? h : h.map { world(i, $0) }
                    var inside = false
                    near(w[0], 0.1) { i, _ in if !inside && w.allSatisfy({ gap(i, $0) < 0.004 }) { inside = true } }
                    if !inside { add(w, 0) }
                }
            }
            // fronts: how far each part of a house reaches out, in strips along the wall
            for b in W.blds {
                for r in b.runs {
                    for n in r.first..<(r.first + r.count) {
                        let i = W.insts[n]
                        guard let (k, y0, y1) = key(r.model, i, 2.7) else { continue }
                        let l =
                            fronts[k]
                            ?? {
                                var x0 = Float.infinity, x1 = -x0
                                band(r.model, y0, y1) {
                                    for p in $0 {
                                        x0 = min(x0, p.x)
                                        x1 = max(x1, p.x)
                                    }
                                }
                                if x0 >= x1 {
                                    fronts[k] = []
                                    return []
                                }
                                let N = max(1, min(12, Int((x1 - x0) / 0.12))), d = (x1 - x0) / Float(N)
                                var z = [V2](repeating: V2(0, 0), count: N)
                                band(r.model, y0, y1) { o in
                                    let a = o.map(\.x).min()!, e = o.map(\.x).max()!, top = o.map(\.y).max()!, low = o.map(\.y).min()!
                                    for j in max(0, Int((a - x0) / d - 0.01))...max(0, min(N - 1, Int((e - x0) / d - 0.01))) {
                                        z[j] = V2(max(z[j].x, top), min(z[j].y, low))
                                    }
                                }
                                var o: [V4] = []
                                for j in 0..<N {
                                    if var q = o.last, abs(q.z - z[j].x) < 0.04 {
                                        q.y = x0 + d * Float(j + 1)
                                        q.z = max(q.z, z[j].x)
                                        q.w = min(q.w, z[j].y)
                                        o[o.count - 1] = q
                                    } else {
                                        o.append(V4(x0 + d * Float(j), x0 + d * Float(j + 1), z[j].x, z[j].y))
                                    }
                                }
                                fronts[k] = o
                                return o
                            }()
                        // a window set back into the wall comes out on the other side of a house that ends in a sharp corner: from the front to the back of it
                        for q in l {
                            let c = [V2(q.x, min(q.w, -0.05)), V2(q.y, min(q.w, -0.05)), V2(q.y, q.z), V2(q.x, q.z)].map { world(i, $0) }
                            var inside = false
                            near((c[0] + c[2]) / 2, 0.1) { i, _ in if !inside && c.allSatisfy({ gap(i, $0) < 0.02 }) { inside = true } }
                            if inside { continue }
                            let deep = [V2(q.x, -0.6), V2(q.y, -0.6)].map { world(i, $0) }
                            add((deep.allSatisfy { depth($0, 0.1).0 < 0 } ? deep : [c[0], c[1]]) + [c[2], c[3]], 0)
                        }
                    }
                }
            }
        }

        /// what stands out above the bonnets: awnings, signs, ledges, trunks and the thick of branches, storey by storey, in one piece where it goes straight up. Leaves give way. Only what is tall enough can run into it
        static let floors: [Float] = [1.15, 1.5, 1.9, 2.3, 2.7, 3.15]
        private(set) var span: [V2] = []  // from which height to which each of these shapes goes, in the world
        func add(_ q: [V2], _ lo: Float, _ hi: Float) {
            if q.count < 2 { return }
            add(q, 0)
            span.append(V2(lo, hi))
        }
        /// everything it needs of the town is copied before, so that it can be made while the game runs
        static func rise(_ W: World, ground: TileGround? = nil, front: FrontPiece? = nil) -> () -> Solids {
            let insts = front?.insts ?? W.insts, runs = front?.runs.flatMap { $0.1 } ?? W.blds.flatMap(\.runs), models = W.models,
                cells = front == nil ? W.cells : [], offset = V2(W.origin.x, W.origin.z),
                soft: Set<Int> = Set(
                    [M.leaf, .foliage, .blade, .grass, .glowCard, .beam, .marker, .stain, .stencil, .mark, .print].map(\.rawValue))
            return {
                struct Key: Hashable { var m: Int, a: Int, d: Int, s: Int }
                typealias Part = (q: [V2], lo: Float, hi: Float)
                let S = Solids(), F = ground == nil ? Solids.floors : [0.34] + Solids.floors, n = F.count - 1
                var things: [Key: [Part]] = [:], fronts: [Key: [Part]] = [:]
                /// corners of what lies between two heights, storey by storey
                func storeys(_ m: Int, _ y: [(Float, Float)], _ f: (Int, [V3]) -> Void) {
                    let l = models[m].lods, y0 = y[0].0, y1 = y[y.count - 1].1
                    l[min(1, l.count - 1)].triangles { a, b, c, mat in
                        let lo = min(a.y, b.y, c.y), hi = max(a.y, b.y, c.y)
                        if hi <= y0 || lo >= y1 || soft.contains(Int(mat)) { return }
                        let p = [a, b, c]
                        for (t, h) in y.enumerated() where hi > h.0 && lo < h.1 {
                            if lo > h.0 && hi <= h.1 {
                                f(t, p)
                                continue
                            }
                            var o: [V3] = []
                            for k in 0..<3 {
                                let u = p[k], v = p[(k + 1) % 3]
                                if u.y >= h.0 && u.y <= h.1 { o.append(u) }
                                for z in [h.0, h.1] where (u.y > z) != (v.y > z) { o.append(u + (v - u) * ((z - u.y) / (v.y - u.y))) }
                            }
                            if !o.isEmpty { f(t, o) }
                        }
                    }
                }
                /// at which heights of the model the storeys lie, in steps of 5 cm; on a slope the ground is not the same at both ends of a front
                func road(_ p: V2, _ y: Float) -> Float { ground?.lay.stand(p, y)?.0 ?? City.ground(p + offset) }
                func key(_ m: Int, _ i: SInst, _ half: Float) -> (Key, [(Float, Float)], Float)? {
                    let at = V2(i.pos.x, i.pos.z), y = i.pos.y, s = simd_length(V3(i.r0.y, i.r1.y, i.r2.y)), e = V2(i.r0.x, i.r2.x) * half,
                        g = road(at, y), u = half == 0 ? g : road(at - e, y), v = half == 0 ? g : road(at + e, y), a = min(u, g, v),
                        d = max(u, g, v) - a
                    if s < 0.01 || y > a + d + F[n] || y < a - 14 { return nil }
                    let k = Key(m: m, a: Int(((a - y) / s * 20).rounded(.down)), d: Int((d / s * 20).rounded(.up)), s: Int(s * 50))
                    return (k, (0..<n).map { ((Float(k.a) / 20 + F[$0] / s), Float(k.a + k.d) / 20 + F[$0 + 1] / s) }, s)
                }
                func world(_ i: SInst, _ q: V2) -> V2 {
                    V2(i.r0.x * q.x + i.r0.z * q.y + i.r0.w, i.r2.x * q.x + i.r2.z * q.y + i.r2.w) + offset
                }
                /// pieces that stand on top of each other and look the same from above are one
                func pile(_ l: [[Part]]) -> [Part] {
                    var o: [Part] = [], last: [Int] = []
                    for f in l {
                        var now: [Int] = []
                        for p in f {
                            if let k = last.first(where: { k in
                                let q = o[k]
                                return q.hi > p.lo - 0.06 && q.q.allSatisfy { a in p.q.contains { dist($0, a) < 0.06 } }
                                    && p.q.allSatisfy { a in q.q.contains { dist($0, a) < 0.06 } }
                            }) {
                                o[k].hi = p.hi
                                now.append(k)
                            } else {
                                now.append(o.count)
                                o.append(p)
                            }
                        }
                        last = now
                    }
                    return o
                }
                for q in cells.flatMap({ $0.2 }) {
                    let i = q.inst
                    if abs(i.r1.x) + abs(i.r1.z) > 0.05 * abs(i.r1.y) { continue }
                    guard let (k, y, s) = key(q.model, i, 0) else { continue }
                    let l =
                        things[k]
                        ?? {
                            var at = [[Int: [V3]]](repeating: [:], count: n)
                            storeys(q.model, y) { f, o in
                                for (n, p) in o.enumerated() {
                                    let q = o[(n + 1) % o.count], m = max(1, Int(simd_distance(p, q) / 0.25 + 0.99))
                                    for t in 0..<m {
                                        let e = p + (q - p) * (Float(t) / Float(m))
                                        at[f][City.key(V2(e.x, e.z), 0.3), default: []].append(e)
                                    }
                                }
                            }
                            // A hanging valance seen from above is just a line.
                            let r = pile(
                                at.map { at in
                                    var r: [Part] = [], left = Set(at.keys)
                                    for g in at.keys.sorted() where left.remove(g) != nil {
                                        var st = [g], c: [V3] = []
                                        while let x = st.popLast() {
                                            c += at[x]!
                                            for a in -1...1 {
                                                for b in -1...1 where left.remove(x + a * 20000 + b) != nil { st.append(x + a * 20000 + b) }
                                            }
                                        }
                                        let h = Chassis.Outline(c.map { V2($0.x, $0.z) }, most: 8).p
                                        if h.count > 2 || h.count == 2 && dist(h[0], h[1]) > 0.004 {
                                            r.append((h, c.map(\.y).min()!, c.map(\.y).max()!))
                                        }
                                    }
                                    return r
                                })
                            things[k] = r
                            return r
                        }()
                    for h in l { S.add(h.q.map { world(i, $0) }, i.pos.y + h.lo * s, i.pos.y + h.hi * s) }
                }
                // the fronts of the houses in strips, as far as they stand out from the wall
                let out: Float = 0.04
                for r in runs {
                    for t in r.first..<(r.first + r.count) {
                        let i = insts[t]
                        guard let (k, y, s) = key(r.model, i, 2.7) else { continue }
                        let l =
                            fronts[k]
                            ?? {
                                var tri = [[[V3]]](repeating: [], count: n)
                                storeys(r.model, y) { if $1.contains(where: { $0.z > out }) { tri[$0].append($1) } }
                                let r = pile(
                                    tri.map { tri in
                                        var x0 = Float.infinity, x1 = -x0
                                        for o in tri {
                                            for p in o {
                                                x0 = min(x0, p.x)
                                                x1 = max(x1, p.x)
                                            }
                                        }
                                        if x0 >= x1 { return [] }
                                        let N = max(1, min(16, Int((x1 - x0) / 0.12))), d = (x1 - x0) / Float(N)
                                        var z = [V3](repeating: V3(0, 99, -99), count: N)
                                        for o in tri {
                                            var lo = o[0], hi = lo
                                            for p in o {
                                                lo = simd_min(lo, p)
                                                hi = simd_max(hi, p)
                                            }
                                            let top = hi.z, a = lo.x, e = hi.x, u = lo.y, v = hi.y
                                            for j in max(0, Int((a - x0) / d - 0.01))...max(0, min(N - 1, Int((e - x0) / d - 0.01))) {
                                                z[j] = V3(max(z[j].x, top), min(z[j].y, u), max(z[j].z, v))
                                            }
                                        }
                                        var q: [Part] = [], j = 0
                                        while j < N {
                                            if z[j].x <= out {
                                                j += 1
                                                continue
                                            }
                                            var e = j + 1, m = z[j]
                                            while e < N && z[e].x > out && abs(z[e].x - m.x) < 0.05 {
                                                m = V3(max(m.x, z[e].x), min(m.y, z[e].y), max(m.z, z[e].z))
                                                e += 1
                                            }
                                            let a = x0 + d * Float(j), b = x0 + d * Float(e)
                                            q.append(([V2(a, -0.05), V2(b, -0.05), V2(b, m.x), V2(a, m.x)], m.y, m.z))
                                            j = e
                                        }
                                        return q
                                    })
                                fronts[k] = r
                                return r
                            }()
                        for h in l { S.add(h.q.map { world(i, $0) }, i.pos.y + h.lo * s, i.pos.y + h.hi * s) }
                    }
                }
                if let g = ground, front == nil {
                    for w in g.walls where dist(w.a, w.b) > 0.001 {
                        S.add([w.a + offset, w.b + offset], 0)
                        S.span.append(V2(w.lo, w.top))
                    }
                    for p in g.posts {
                        let h = g.lay.at(p.p, p.low ? -1 : 0) ?? City.ground(p.p + offset)
                        S.add([p.p + offset], p.r)
                        S.span.append(V2(h - 0.2, h + 1.15))
                    }
                }
                S.pack()
                return S
            }
        }

        func push(_ i: Int, _ p: inout V2, _ r: Float, _ n: inout V2) -> Bool {
            let q = shapes[i]
            if q.n < 3 { return false }
            var d = -Float.infinity, m = V2.zero
            for k in q.at..<(q.at + q.n) {
                let h = simd_dot(out[k], p - pts[k])
                if h >= r { return false }
                if h > d {
                    d = h
                    m = out[k]
                }
            }
            p += m * (r - d)
            n += m
            return true
        }
        func ray(_ i: Int, _ a: V2, _ d: V2, _ y: Float, _ dy: Float, _ best: inout Float) {
            let q = shapes[i], h = span[i]
            var l: Float = 0, u = best
            if abs(dy) < 1e-6 {
                if y < h.x || y > h.y { return }
            } else {
                let v = (h - y) / dy
                l = max(l, min(v.x, v.y))
                u = min(u, max(v.x, v.y))
            }
            if l > u { return }
            if q.n == 1 {
                let p = a - q.c, b = simd_dot(p, d), e = simd_length_squared(d), f = b * b - e * (simd_length_squared(p) - q.r * q.r)
                if f < 0 || e < 1e-8 { return }
                let r = sqrt(f)
                l = max(l, (-b - r) / e)
                u = min(u, (-b + r) / e)
            } else if q.n == 2 {
                let e = pts[q.at + 1] - pts[q.at], b = cross2(d, e)
                if abs(b) < 1e-6 { return }
                let t = cross2(pts[q.at] - a, d) / b
                if t < 0 || t > 1 { return }
                let f = cross2(pts[q.at] - a, e) / b
                if f < l { return }
                l = f
            } else {
                for k in q.at..<(q.at + q.n) {
                    let b = simd_dot(d, out[k]), c = simd_dot(pts[k] - a, out[k])
                    if abs(b) < 1e-6 { if c < 0 { return } } else if b > 0 { u = min(u, c / b) } else { l = max(l, c / b) }
                    if l > u { return }
                }
            }
            if l <= u { best = l }
        }

        /// distance from a point to the nearest shape, negative inside
        func depth(_ p: V2, _ R: Float = 1) -> (Float, Int) {
            var b: (Float, Int) = (99, -1)
            near(p, R) { i, q in
                let d = gap(i, p)
                if d < b.0 { b = (d, i) }
            }
            return b
        }
        func gap(_ i: Int, _ p: V2) -> Float {
            let q = shapes[i]
            if q.n > 2 {
                var m = -Float.infinity
                for k in q.at..<(q.at + q.n) { m = max(m, simd_dot(out[k], p - pts[k])) }
                if m <= 0 { return m - q.r }
            }
            if q.n == 1 { return dist(p, pts[q.at]) - q.r }
            var b = Float.infinity
            for k in 0..<(q.n == 2 ? 1 : q.n) { b = min(b, dist(closestOnSeg(pts[q.at + k], pts[q.at + (k + 1) % q.n], p).0, p)) }
            return b - q.r
        }

        /// a quick look: true when a shape certainly does not reach into a box round a vehicle, `e` to the sides and ahead
        @inline(__always) func clear(_ i: Int, _ p: V2, _ R: Float, _ r: V2, _ f: V2, _ e: V2) -> Bool {
            let q = shapes[i], g = R + q.R + q.r
            if simd_distance_squared(q.c, p) > g * g { return true }
            var lo = V2(9e9, 9e9), hi = -lo
            for k in q.at..<(q.at + q.n) {
                let d = pts[k] - p, x = V2(simd_dot(d, r), simd_dot(d, f))
                lo = simd_min(lo, x)
                hi = simd_max(hi, x)
            }
            let a = e + q.r + City.skin
            return lo.x > a.x || lo.y > a.y || hi.x < -a.x || hi.y < -a.y
        }
        /// where an outline standing at `pos` touches one shape: the direction out of the shape, how deep, and one or two places
        func touch(_ o: Chassis.Outline, _ pos: V2, _ f: V2, _ i: Int, _ move: V2, _ hits: inout [Chassis.Hit], keepSide: Bool = false) {
            let q = shapes[i], r = perp(f), n = q.n
            if n > 2 { for k in q.at..<(q.at + n) where simd_dot(out[k], pos - pts[k]) > o.R + q.r + City.skin { return } }
            let b = room, u = room + 2048
            for k in 0..<n {
                let e = pts[q.at + k] - pos, w = out[q.at + k]
                b[k] = V2(simd_dot(e, r), simd_dot(e, f))
                u[k] = V2(simd_dot(w, r), simd_dot(w, f))
            }
            meet(o, b, u, n, q.r + City.skin, pos, r, f, move, &hits, keepSide: keepSide && n > 1)
        }
        /// two outlines against each other; hits point out of the second
        func touch(
            _ o: Chassis.Outline, _ pos: V2, _ f: V2, _ o2: Chassis.Outline, _ pos2: V2, _ f2: V2, _ skin: Float, _ move: V2,
            _ hits: inout [Chassis.Hit]
        ) {
            let r = perp(f), r2 = perp(f2), b = room, u = room + 2048
            for k in o2.p.indices {
                let e = pos2 + r2 * o2.p[k].x + f2 * o2.p[k].y - pos, w = r2 * o2.m[k].x + f2 * o2.m[k].y
                b[k] = V2(simd_dot(e, r), simd_dot(e, f))
                u[k] = V2(simd_dot(w, r), simd_dot(w, f))
            }
            meet(o, b, u, o2.p.count, skin, pos, r, f, move, &hits)
        }
        /// `b`: corners of the other thing as the vehicle sees them, `u`: directions out of its sides, `move`: how far the vehicle came in the last step
        private func meet(
            _ o: Chassis.Outline, _ b: UnsafeMutablePointer<V2>, _ u: UnsafeMutablePointer<V2>, _ n: Int, _ skin: Float, _ pos: V2, _ r: V2,
            _ f: V2, _ move: V2, _ hits: inout [Chassis.Hit], keepSide: Bool = false
        ) {
            // the side on which they met last on the way here; if they were together before, the direction in which they overlap least
            let h = o.p, hn = h.count, w = V2(simd_dot(move, r), simd_dot(move, f))
            var s = -Float.infinity, m = V2(0, 0), t0: Float = -1
            // Most of a fallen scooter lies on one side of its middle. When it already
            // overlaps a wall, the shortest exit can lead straight through the wall.
            // Keep axes that put the previous middle outside, even if the narrow side
            // of the scooter has cleared the far face in this step.
            var outside = false
            @inline(__always) func take(_ x: Float, _ e: V2, _ middle: Float) -> Bool {
                let travel = simd_dot(w, e), was = x - travel
                if keepSide {
                    let same = middle - travel >= 0
                    if same && !outside {
                        outside = true
                        s = -.infinity
                        t0 = -1
                    }
                    if !same && (outside || x > skin) { return true }
                }
                if x > skin { return false }
                let t = was > skin && was > x ? (was - skin) / (was - x) : -1
                if t > t0 || (t == t0 && x > s) {
                    t0 = t
                    s = x
                    m = e
                }
                return true
            }
            for i in 0..<hn {
                let e = o.m[i]
                var lo = Float.infinity
                for k in 0..<n { lo = min(lo, simd_dot(b[k], e)) }
                if !take(lo - o.d[i], -e, lo) { return }
            }
            if n > 1 {
                for k in 0..<n {
                    let e = n == 2 && k == 1 ? -u[0] : u[k]
                    var lo = Float.infinity
                    for q in h { lo = min(lo, simd_dot(q - b[k], e)) }
                    if !take(lo, e, -simd_dot(b[k], e)) { return }
                }
            }
            // apart, but closer than the rounding: the line between the two nearest points counts
            if s > 0 {
                var d = Float.infinity, v = V2(0, 0)
                for k in 0..<n {
                    for i in 0..<hn {
                        let c = closestOnSeg(h[i], h[i + 1 < hn ? i + 1 : 0], b[k]).0, l = simd_distance_squared(c, b[k])
                        if l < d {
                            d = l
                            v = c - b[k]
                        }
                    }
                }
                if n > 1 {
                    for q in h {
                        for k in 0..<(n == 2 ? 1 : n) {
                            let c = closestOnSeg(b[k], b[k + 1 < n ? k + 1 : 0], q).0, l = simd_distance_squared(c, q)
                            if l < d {
                                d = l
                                v = q - c
                            }
                        }
                    }
                }
                d = d.squareRoot()
                if d >= skin { return }
                if d > 1e-4 { m = v / d }
                s = d
            }
            // the sides that face each other touch along a stretch: its two ends, or one place if it is short. A side at more than 15 degrees counts with its nearest corner alone
            let t = V2(-m.y, m.x)
            var top = Float.infinity, low = -top, ia = 0, ib = 0
            for i in 0..<hn {
                let x = simd_dot(h[i], m)
                if x < top {
                    top = x
                    ia = i
                }
            }
            for k in 0..<n {
                let x = simd_dot(b[k], m)
                if x > low {
                    low = x
                    ib = k
                }
            }
            var a0 = simd_dot(h[ia], t), a1 = a0, ha = (top, top), best: Float = 0.966
            for i in [ia, (ia + hn - 1) % hn] where -simd_dot(o.m[i], m) > best {
                best = -simd_dot(o.m[i], m)
                let p = h[i], q = h[(i + 1) % hn]
                a0 = simd_dot(p, t)
                a1 = simd_dot(q, t)
                ha = (simd_dot(p, m), simd_dot(q, m))
                if a0 > a1 {
                    (a0, a1) = (a1, a0)
                    ha = (ha.1, ha.0)
                }
            }
            // a nose that is a hair short of flat touches with all of it, or a wall met head-on would turn the car
            if n > 1 {
                for p in h {
                    let x = simd_dot(p, m), y = simd_dot(p, t)
                    if x > top + 0.005 { continue }
                    if y < a0 {
                        a0 = y
                        ha.0 = x
                    }
                    if y > a1 {
                        a1 = y
                        ha.1 = x
                    }
                }
            }
            var b0 = simd_dot(b[ib], t), b1 = b0, hb = (low, low)
            best = 0.966
            if n > 1 {
                for k in n == 2 ? [0, 0] : [ib, (ib + n - 1) % n] {
                    let c = n == 2 ? abs(simd_dot(u[0], m)) : simd_dot(u[k], m)
                    if c <= best { continue }
                    best = c
                    let p = b[k], q = b[(k + 1) % n]
                    b0 = simd_dot(p, t)
                    b1 = simd_dot(q, t)
                    hb = (simd_dot(p, m), simd_dot(q, m))
                    if b0 > b1 {
                        (b0, b1) = (b1, b0)
                        hb = (hb.1, hb.0)
                    }
                }
            }
            var lo = max(a0, b0), hi = min(a1, b1)
            if lo > hi {
                let c = clampf((lo + hi) / 2, a0, a1)
                lo = c
                hi = c
            }
            func put(_ y: Float) {
                let x = a1 - a0 > 1e-3 ? mix(ha.0, ha.1, clampf((y - a0) / (a1 - a0), 0, 1)) : ha.0,
                    w = b1 - b0 > 1e-3 ? mix(hb.0, hb.1, clampf((y - b0) / (b1 - b0), 0, 1)) : hb.0
                let deep = skin - max(x - w, s)
                if deep > 0 {
                    let q = m * x + t * y
                    hits.append(.init(at: pos + r * q.x + f * q.y, n: r * m.x + f * m.y, deep: deep))
                }
            }
            if hi - lo > 0.05 {
                put(lo)
                put(hi)
            } else {
                put((lo + hi) / 2)
            }
        }
    }

    extension Chassis.Outline {
        /// what a vehicle is made of, layer by layer (right, up, forward): body, what turns with the front wheels, and the rider. Leaning or tilted, it reaches further to the side
        struct Parts {
            var body: [V3] = [], fork: [V3] = [], rider: [V3] = [], axle: Float = 0, reach: Float = 0,
                tall: [(lo: Float, hi: Float, o: Chassis.Outline)] = [] /* above the bonnet, storey by storey: vans and buses */
        }
        static var parts: [Kind: Parts] = [:]
        /// the outermost points of a heap, layer by layer
        static func rind(_ q: [V3], _ step: Float = 0.15) -> [V3] {
            var o: [V3] = [], y: Float = 0
            while y < 1.3 {
                let l = q.filter { $0.y >= y && $0.y < y + step }
                if !l.isEmpty {
                    let a = l.map(\.y).min()!, b = l.map(\.y).max()!
                    for h in Chassis.Outline(l.map { V2($0.x, $0.z) }, most: 12).p {
                        o.append(V3(h.x, a, h.y))
                        if b - a > 0.02 { o.append(V3(h.x, b, h.y)) }
                    }
                }
                y += step
            }
            return o
        }
        /// reads the shapes off the bodies as they are drawn: everything between 12 cm and the height of a bonnet, of a scooter up to its mirrors; the mirrors of the others give way
        static func learn(_ m: CarModels) {
            func right(_ g: Geo, _ at: V3 = V3(0, 0, 0)) -> [V3] { g.corners.map { V3(-$0.px - at.x, $0.py + at.y, $0.pz + at.z) } }
            for k in Kind.allCases {
                let q = m.skin(k, (1...8).map { Float($0) * 0.15 - 0.001 }).map { V3(-$0.x, $0.y, $0.z) }, at = CarModels.wheelPos(k),
                    R = at[0].y, two = k == .scooter
                let w = m.wheel(k, 0).geometry!.corners.map { V3($0.px, $0.py, $0.pz) }, x0 = w.map(\.x).min()!, x1 = w.map(\.x).max()!
                /// the tyre as it stands: its flanks as the model has them, turned round on the other side
                func rim(_ c: V3) -> [V3] {
                    [x0, x1].flatMap { x in
                        (0..<16).map { i in
                            let a = Float(i) / 8 * .pi
                            return V3(-c.x - (c.x < 0 ? -x : x), c.y + sin(a) * R, c.z + cos(a) * R)
                        }
                    }
                }
                var l = q + at.flatMap(rim), p = Parts()
                if two {
                    let boxes = m.boxes.prefix(2).flatMap { right($0.lods[1]) },
                        f = right(m.forks.lods[1], at[0]) + right(m.legs.lods[1], at[0]) + rim(at[0])
                    l += boxes + f
                    p.axle = at[0].z
                    p.body = rind(q + boxes + rim(at[1]))
                    p.fork = rind(f)
                    p.rider = [Float(-1), 1].flatMap { s in
                        [V3(s * 0.27, 1.05, 0.12), V3(s * 0.25, 1.40, -0.22), V3(s * 0.13, 1.72, -0.12), V3(s * 0.24, 0.72, 0.16)]
                    }
                    // rests on the tyres; lying down, on whatever is lowest
                    let tyre = w.map { V2(abs($0.x), len(V2($0.y, $0.z))) }.filter { $0.y > R * 0.8 }, all = p.body + p.fork
                    Chassis.Frame.all[k]!.crown = (0...29).map {
                        let a = Float($0) * 0.05, l = tyre.map { $0.y * cos(a) + $0.x * sin(a) }.max()! - R * cos(a)
                        return a < 0.85 ? l : max(l, all.map { abs($0.x) * sin(a) - $0.y * cos(a) }.max()!)
                    }
                } else {
                    Chassis.Frame.all[k]!.flank = w.filter { len(V2($0.y, $0.z)) > R * 0.6 }.map { abs($0.x) }.max()!
                    p.body = rind(q + rim(at[2]) + rim(at[3]), 0.25)
                    p.fork = rim(at[0]) + rim(at[1])
                    let top = Spec.all[k]!.H
                    if top > 1.7 {
                        let F = Solids.floors, s = m.skin(k, F.map { $0 - 0.001 } + F.map { $0 + 0.001 })
                        for i in 0..<(F.count - 1) {
                            let l = s.filter { $0.y >= F[i] && $0.y <= F[i + 1] }
                            if l.count > 2 {
                                p.tall.append((F[i], min(F[i + 1], l.map(\.y).max()!), Chassis.Outline(l.map { V2(-$0.x, $0.z) })))
                            }
                        }
                    }
                }
                p.reach = (p.body + p.fork + p.rider).map { len(V2(len(V2($0.x, two ? $0.y : 0)), $0.z)) }.max()! + (two ? 0.05 : 0.25)
                parts[k] = p
                let o = Chassis.Outline(l.filter { $0.y > 0.12 && $0.y < (two ? 1.33 : 1.12) }.map { V2($0.x, $0.z) })
                all[k] = two ? o : o.even
            }
        }
        /// the shape a vehicle has at this moment: a bike leans, a car with two wheels on the pavement tilts, front wheels turned far look out of their arches
        static func now(_ c: Chassis) -> Chassis.Outline {
            let o = c.of.shape, two = c.of.n == 2, still = abs(c.bars) < 0.03
            let gp = c.lieP, gr = two ? 0 : c.lieR
            // what is too little to matter begins softly, or the shape would jump
            func ease(_ x: Float, _ e: Float) -> Float { abs(x) > 2 * e ? x : (abs(x) < e ? 0 : (abs(x) - e) * 2 * (x < 0 ? -1 : 1)) }
            // against the upright, and against the ground: what counts for bumpers is how high they are above it
            let roll = ease(c.roll, 0.006), pitch = ease(c.pitch, 0.015), tr = ease(c.roll - gr, 0.006), tp = ease(c.pitch - gp, 0.015)
            // finer when it hardly moves: there a jump of a few millimetres would be seen
            if still && abs(c.lean) < 0.015 && roll == 0 && pitch == 0 && tr == 0 && tp == 0 { return o }
            let pose = SIMD8<Float>(c.bars, c.lean, roll, pitch, tp, tr, c.fallen ? 1 : 0, 0), N = c.near
            if let l = N.outline, simd_reduce_max(simd_abs(pose - N.pose)) < (len(c.vel) < 1.5 ? 0.0007 : 0.003) { return l }
            guard let w = c.of.cycle ?? parts[c.of.kind] else { return o }
            let k = cos(c.lean), s = sin(c.lean), a = cos(c.bars), b = sin(c.bars), up = c.of.lift(c.lean), hi: Float = two ? 1.35 : 1.14
            var q: [V2] = []
            q.reserveCapacity(200)
            @inline(__always) func put(_ p: V3, _ top: Float) {
                let x = p.x * k - p.y * s, y = p.y * k + p.x * s + up, h = y - x * tr + p.z * tp
                if h > 0.11 && h < top { q.append(V2(x + y * roll, p.z - y * pitch)) }
            }
            for p in w.body { put(p, hi) }
            if two {
                let T = simd_float3x3(simd_quatf(angle: c.bars, axis: Scooter.head)), at = V3(0, Scooter.R, w.axle)
                for p in w.fork { put(T * (p - at) + at, hi) }
            } else if still {
                for p in w.fork { put(p, hi) }
            } else {
                for (i, p) in w.fork.enumerated() {
                    let m = c.of.wheels[i < w.fork.count / 2 ? 0 : 1], x = p.x - m.x, z = p.z - m.y
                    put(V3(m.x + x * a + z * b, p.y, m.y + z * a - x * b), hi)
                }
            }
            if two && !c.fallen && abs(c.lean) > 0.015 { for p in w.rider { put(p, 9) } }
            var l = q.count < 3 ? o : Chassis.Outline(q, most: 20)
            if !two && still && roll == 0 && tr == 0 { l = l.even }
            N.outline = l
            N.pose = pose
            return l
        }
        /// half a width and half a length no part of it can stick out of, for a first quick look
        static func room(_ c: Chassis) -> V2 {
            let o = c.of.shape, two = c.of.n == 2
            return V2(
                o.half.x + 0.03 + (two ? abs(sin(c.lean)) * 1.8 + 0.1 : abs(c.roll) * 1.2 + (abs(c.bars) < 0.03 ? 0 : 0.2)),
                o.half.y + 0.03 + abs(c.pitch) * 1.2 + (two ? 0.05 : 0))
        }
        static func reach(_ c: Chassis) -> Float { max(c.of.shape.R + 0.1, c.of.cycle?.reach ?? parts[c.of.kind]?.reach ?? 0) }
    }

    extension Chassis {
        /// how the ground under the wheels lies: up ahead, down to the right. What counts for bumpers and bonnets is their height above it
        var lieP: Float {
            let m = of.n / 2
            return ((ground[0] + ground[m - 1]) - (ground[m] + ground[of.n - 1])) / 2 / of.L
        }
        /// the body stays as it is, the wheels go up and down in their arches to where the ground is. False when an arch cannot take that
        mutating func hang() -> Bool {
            for i in 0..<of.n {
                let s = ground[i] - (z + (of.wheels[i].y - of.e) * pitch - of.wheels[i].x * roll)
                if s > 0.155 { return false }
                travel[i] = clampf(s, -0.11, 0.15)
            }
            return true
        }
        /// a roof that touches a ledge from below is pressed down on its springs, as far as they give. False when that does not help
        mutating func duck(_ city: City) -> Bool {
            let old = (z, vz, travel)
            for _ in 0..<3 {
                near.outline = nil
                let q = city.hits(self, capped: false).filter { $0.deep > City.skin }
                if q.isEmpty {
                    near.outline = nil
                    vz = min(vz, 0)
                    return true
                }
                let d = q.map(\.under).max()!
                if d > 0.12 { break }
                z -= d + 0.002
                if old.0 - z > 0.2 || !hang() { break }
            }
            (z, vz, travel) = old
            near.outline = nil
            return false
        }
        var lieR: Float { of.n == 4 ? ((ground[0] + ground[2]) - (ground[1] + ground[3])) / (4 * of.wheels[1].x) : 0 }
        var looseScooter: Bool { of.n == 2 && of.cycle == nil && (fallen || !crew) }
        // One allowance for the whole 120 Hz step, shared by every pair and wall. Undoing the travel into a wall is always possible.
        func withinStep(_ p: V2) -> Bool {
            let half = vel * (Chassis.h * 0.5), r = len(half) + 0.05
            return simd_length_squared(p - pos - half) <= r * r
        }
        func roomToPush(_ p: V2, _ n: V2, _ d: Float) -> Float {
            let half = vel * (Chassis.h * 0.5), r = len(half) + 0.05, q = p - pos - half
            if simd_length_squared(q + n * d) <= r * r { return d }
            let side = cross2(q, n)
            return min(d, max(0, max(0, r * r - side * side).squareRoot() - simd_dot(q, n)))
        }
        /// out of everything it touches and the speed into it gone. `was`: a step ago. Where there is no way out nearby, as in a gap that gets narrower, it stays where it was. Returns how hard it was
        mutating func meet(_ city: City, _ was: Chassis) -> Float {
            var q = city.hits(self, pos - was.pos)
            if of.n == 4 && air == 0 && q.contains(where: { $0.under < 0.12 }) && duck(city) { q = city.hits(self, pos - was.pos) }
            if q.isEmpty {
                flow = len(vel)
                return 0
            }
            let first = q, came = pos, far = dist(pos, was.pos)
            // Leave an upright bike alone unless its middle would cross the face.
            func crossed(_ h: Hit, _ p: V2) -> Bool { simd_dot(p - h.at, h.n) < h.deep - City.skin }
            if looseScooter && (fallen || first.contains(where: { crossed($0, came) })) {
                let move = came - was.pos
                // In a tight corner sliding along one wall can carry the bike through
                // the other. Stop if neither direction along the walls is open.
                func slide(_ v: V2, travelling: Bool = false) -> V2 {
                    // On the way in, keep the distance travelled before contact.
                    func into(_ d: V2, _ h: Hit) -> Float {
                        let gap = travelling ? max(0, -simd_dot(move, h.n) - h.deep) : 0
                        return simd_dot(d, h.n) + gap
                    }
                    var d = v
                    for h in first { d -= h.n * min(0, into(d, h)) }
                    return first.contains { into(d, $0) < -0.0001 } ? .zero : d
                }
                // Ease out any older overlap by at most 2.5 cm per step (10 cm at 30 fps).
                let start = was.pos + slide(move, travelling: true)
                for _ in 0..<4 {
                    if !push(q) { break }
                    let d = pos - start
                    if len(d) > 0.025 { pos = start + slide(norm(d) * 0.025) }
                    q = city.hits(self, pos - was.pos)
                }
                // A blow at the bars can stop the bars but leave the middle moving in.
                let along = slide(vel), hard = strike(first, came)
                vel = slide(vel)
                if len(vel) > len(along) { vel = along }
                for h in q { vel -= h.n * min(0, simd_dot(vel, h.n)) }
                // The push itself may have met a second wall. Never let it take
                // the middle through that face while the rest is still wedged.
                if q.contains(where: { crossed($0, pos) }) {
                    pos = was.pos
                    vel = .zero
                }
                flow = len(vel)
                return hard
            }
            for _ in 0..<4 {
                if !push(q) { break }
                let deep = q.contains { $0.deep > 0.008 }
                q = city.hits(self, pos - was.pos)
                if !deep && !q.contains(where: { $0.deep > 0.008 }) { break }
            }
            // a ledge may sink onto a roof on a hill, a turn may squeeze a car between a post and a wall: it slides out of there, it does not leap. The same when a front wheel turns out of its arch against a wall. Only what really sits inside something comes out at once
            if dist(pos, came) > far + 0.025 {
                let most = of.spec.H > 1.7 ? far + 0.04 : far + 0.025
                if of.spec.H > 1.7 || (city.hits(was).map(\.deep).max() ?? 0) < 0.12 {
                    pos = came + norm(pos - came) * min(dist(pos, came), most)
                }
            }
            // where it gets no tighter it slips through as it came
            if q.contains(where: { $0.deep > 0.006 }) || dist(pos, came) > far + 0.02 || !was.withinStep(pos) {
                var c = was
                c.steer = steer
                c.bars = bars
                let w = city.hits(c).map(\.deep).max() ?? 0, d = q.map(\.deep).max() ?? 0
                if !was.withinStep(pos) || d > max(w, 0.014) + 0.0002 || dist(pos, came) > far + 0.02 && (w < 0.010 || w <= d) {
                    pos = came
                    heading = was.heading
                    if !was.withinStep(pos) || (city.hits(self).map(\.deep).max() ?? 0) > (w < 0.018 ? max(w, 0.014) + 0.0004 : w + 0.0001)
                    {
                        pos = was.pos
                    }
                }
                // A wheel on a kerb can tilt the body into a wall even back at the old spot. Test both tilts without sharing the cached outline.
                if of.n == 4 && air == 0 && (d > 0.016 || pos == was.pos) {
                    near.outline = nil
                    if city.hits(self, capped: false).contains(where: { $0.deep > City.skin }) && !duck(city) {
                        near.outline = nil
                        for p in [came, was.pos] where was.withinStep(p) {
                            c.pos = p
                            if p == was.pos {
                                c.ground = was.ground
                                c.travel = was.travel
                            } else {
                                c.ground = ground
                                if !c.hang() { continue }
                            }
                            if city.hits(c, capped: false).contains(where: { $0.deep > City.skin }) && !c.duck(city) { continue }
                            pos = p
                            heading = was.heading
                            pitch = was.pitch
                            roll = was.roll
                            vp = 0
                            vr = 0
                            sway = was.sway
                            z = c.z
                            vz = 0
                            ground = c.ground
                            travel = c.travel
                            break
                        }
                    }
                }
            }
            // squeezed: a leaning bike is pushed upright
            if of.n == 2 && !fallen && q.contains(where: { $0.deep > 0.006 }) {
                lean *= 0.8
                vl = 0
            }
            // wedged: a speed it does not move with is none, or it would shoot off as soon as it comes free
            let hard = strike(first, came), have = len(vel)
            flow += (dist(pos, was.pos) / Chassis.h - flow) * Chassis.h * 20
            if have > flow * 1.2 + (flow < 0.1 ? 0.1 : 0.5) {
                vel *= flow / have
                yaw *= 0.7
            }
            // A blow that stops a climb stops its rise too, or the car keeps going uphill on the spot.
            if hard > 1 && vz > 0 && air == 0 {
                let hill = fwd * slope.y + perp(fwd) * slope.x, up = simd_dot(was.vel, hill)
                if up > 0.5 { vz *= clampf(simd_dot(vel, hill) / up, 0, 1) }
            }
            return hard
        }
        /// walls alone, without a change of speed, and only what is too much: the step itself does the rest gently. True if one was in the way
        mutating func free(_ city: City, _ old: Chassis, _ start: V2) -> Bool {
            var any = false
            for _ in 0..<4 {
                let q = city.hits(self, looseScooter ? pos - old.pos : .zero), was = pos
                for h in q {
                    if h.deep > 0.0025 { any = true }
                    let left = h.deep - 0.012 - simd_dot(pos - was, h.n)
                    if left > 0 { pos += h.n * left }
                }
                if pos == was { break }
            }
            if any && !old.withinStep(pos) { pos = start }
            return any
        }
    }

    extension City {
        /// something solid built into the town, from one height to another: only vehicles need to know
        func stand(_ q: [V2], _ lo: Float, _ hi: Float) {
            let y = g(q.reduce(V2(0, 0), +) / Float(q.count))
            if lo < y + 1.12 && hi > y + 0.34 { solids.add(q, 0) }
            if hi > y + 1.15 { high.append((q, max(lo, y + 1.15), hi)) }
        }
        /// the shapes above the bonnets are made while the game already runs: until they are there, nothing up there is in the way
        func rise(_ game: Game) {
            let make = Solids.rise(world), more = high
            rising.enter()
            DispatchQueue.global(qos: .utility).async { [self] in
                let S = make()
                for q in more { S.add(q.0, q.1, q.2) }
                game.later { self.roofs = S }
                made = S
                rising.leave()
            }
        }
        /// waits for them, for tests and pictures
        func settle() {
            guard rising.wait(timeout: .now() + 120) == .success else { GPU.stop("upper street shapes timed out") }
            if let S = made { roofs = S }
        }
        static let skin: Float = 0.022  // two fingers' breadth of air stays between paint and stone
        /// everything solid that touches a vehicle
        func hits(_ c: Chassis, _ move: V2 = V2(0, 0), capped: Bool = true) -> [Chassis.Hit] {
            let S = solids, N = c.near
            S.follow(self)
            let R = Chassis.Outline.reach(c)
            if let t = City.town {
                if N.known != -2 - t.revision || simd_distance_squared(N.at, c.pos) > 4 {
                    N.at = c.pos
                    N.known = -2 - t.revision
                    N.pieces.removeAll(keepingCapacity: true)
                    t.near(c.pos, R + 2.1) { N.pieces.append(($0, $1)) }
                }
            } else if N.known != S.shapes.count || simd_distance_squared(N.at, c.pos) > 4 {
                N.at = c.pos
                N.known = S.shapes.count
                N.list.removeAll(keepingCapacity: true)
                S.near(c.pos, R + 2.1) { i, _ in N.list.append(Int32(i)) }
            }
            let L = Chassis.Outline.parts[c.of.kind]?.tall ?? []
            if N.list.isEmpty && N.pieces.isEmpty && L.isEmpty { return [] }
            var out: [Chassis.Hit] = [], o: Chassis.Outline? = nil
            let f = c.fwd, r = perp(f), e = Chassis.Outline.room(c)
            let keep = c.looseScooter
            for i in N.list {
                if S.clear(Int(i), c.pos, R, r, f, e) { continue }
                if o == nil { o = Chassis.Outline.now(c) }
                S.touch(o!, c.pos, f, Int(i), move, &out, keepSide: keep)
            }
            for (T, i) in N.pieces {
                let h = T.span[i]
                if h.y <= c.mid + 0.3 || h.x >= c.mid + 1.15 || T.clear(i, c.pos, R, r, f, e) { continue }
                if o == nil { o = Chassis.Outline.now(c) }
                T.touch(o!, c.pos, f, i, move, &out, keepSide: keep)
            }
            // the storeys above: each where the tilt takes it, against what is as high up as it is there
            if !L.isEmpty {
                let T = roofs
                if N.tall != T.shapes.count || simd_distance_squared(N.above, c.pos) > 4 {
                    N.above = c.pos
                    N.tall = T.shapes.count
                    N.high.removeAll(keepingCapacity: true)
                    T.near(c.pos, R + 2.1) { i, _ in N.high.append(Int32(i)) }
                }
                let e = e + V2(abs(c.roll), abs(c.pitch)) * 2.2, w = c.sway, level = simd_reduce_max(simd_abs(w)) < 0.004
                // a roof that a kerb has lifted into a ledge slides out from under it, it does not leap
                func upper(_ T: Solids, _ i: Int) {
                    if T.clear(i, c.pos, R + 0.4, r, f, e) { return }
                    let s = T.span[Int(i)], y = c.mid + c.pitch * clampf(simd_dot(T.shapes[Int(i)].c - c.pos, f), -e.y, e.y)
                    for b in L where s.x < y + b.hi && s.y > y + b.lo {
                        let lo = max(b.lo, s.x - y), hi = min(b.hi, s.y - y), n = out.count, most = len(move) + 0.02
                        defer {
                            for k in n..<out.count {
                                out[k].under = y + b.hi - s.x
                                if capped { out[k].deep = min(out[k].deep, most) }
                            }
                        }
                        if level {
                            T.touch(b.o, c.pos, f, Int(i), move, &out)
                            continue
                        }
                        // at both ends of the piece and of the nod: whatever stands out furthest there counts
                        var l = V4(9, -9, 9, -9)
                        for h in [lo, hi] { l = V4(min(l.x, h * w.z), max(l.y, h * w.w), min(l.z, -h * w.y), max(l.w, -h * w.x)) }
                        T.touch(b.o.wider(l), c.pos, f, Int(i), move, &out)
                    }
                }
                for i in N.high { upper(T, Int(i)) }
                for (t, i) in N.pieces { upper(t, i) }
            }
            return out
        }
    }

    extension Vehicle {
        /// two vehicles meet, outline against outline: they part by weight, whoever has a wall at its back stays where it is, and the blow turns them. Returns how fast they came together
        static func collide(_ a: Vehicle, _ b: Vehicle, _ city: City) -> Float {
            let la = Chassis.Outline.reach(a.c), lb = Chassis.Outline.reach(b.c)
            if simd_distance_squared(a.pos, b.pos) > (la + lb) * (la + lb) || abs(a.y - b.y) > 2 { return 0 }
            // boxes round them first: that is all it takes for cars side by side in a street
            do {
                let e = Chassis.Outline.room(a.c), q = Chassis.Outline.room(b.c), d = b.pos - a.pos, f = a.fwd, f2 = b.fwd, r = perp(f),
                    r2 = perp(f2), c = abs(simd_dot(f, f2)), s = abs(simd_dot(f, r2))
                if abs(simd_dot(d, f)) > e.y + q.y * c + q.x * s + 0.02 || abs(simd_dot(d, r)) > e.x + q.y * s + q.x * c + 0.02
                    || abs(simd_dot(d, f2)) > q.y + e.y * c + e.x * s + 0.02 || abs(simd_dot(d, r2)) > q.x + e.y * s + e.x * c + 0.02
                {
                    return 0
                }
            }
            // directions out of b
            let oa = Chassis.Outline.now(a.c), ob = Chassis.Outline.now(b.c), skin: Float = 0.02
            let move = (a.pos - a.old.pos) - (b.pos - b.old.pos)
            func look() -> [Chassis.Hit] {
                var q: [Chassis.Hit] = []
                city.solids.touch(oa, a.pos, a.fwd, ob, b.pos, b.fwd, skin, move, &q)
                return q
            }
            let first = look(), startA = a.pos, startB = b.pos
            if first.isEmpty { return 0 }
            a.wake()
            b.wake()
            for v in [a, b] where v.driver == nil && !v.manned { v.c.shoved = 0.3 }
            let ma = 1 / a.spec.mass, mb = 1 / b.spec.mass
            var part = ma / (ma + mb), q = first
            // known beforehand, or both would shiver between the wall and the push
            if let w = first.max(by: { $0.deep < $1.deep }) {
                let ha = city.hits(a.c).contains { simd_dot($0.n, w.n) < -0.5 }, hb = city.hits(b.c).contains { simd_dot($0.n, w.n) > 0.5 }
                if ha != hb { part = ha ? 0 : 1 }
            }
            // two centimetres of air to part in: gently in there, at once beyond the half of it
            for i in 0..<4 {
                guard let w = q.max(by: { $0.deep < $1.deep }) else { break }
                let d = max(w.deep - 0.011, i == 0 ? (w.deep - 0.002) * 0.4 : 0)
                if d < 0.0002 { break }
                let p = a.pos, r = b.pos, x = a.old.roomToPush(p, w.n, d), y = b.old.roomToPush(r, -w.n, d)
                let da = min(x, max(d * part, d - y)), db = min(y, d - da)
                a.pos += w.n * da
                b.pos -= w.n * db
                let ha = a.c.free(city, a.old, p), hb = b.c.free(city, b.old, r)
                if ha != hb { part = ha ? 0 : 1 }
                if w.deep < 0.011 { break }
                q = look()
            }
            let ka = a.c.of.k2, kb = b.c.of.k2
            func gap(_ q: Chassis.Hit, _ m: V2) -> Float {
                let ra = q.at - a.pos, rb = q.at - b.pos
                return simd_dot(a.vel + V2(ra.y, -ra.x) * a.yaw - b.vel - V2(rb.y, -rb.x) * b.yaw, m)
            }
            func turn(_ r: V2, _ m: V2) -> Float { r.y * m.x - r.x * m.y }
            func give(_ q: Chassis.Hit, _ m: V2, _ j: Float) {
                a.vel += m * j * ma
                b.vel -= m * j * mb
                a.yaw += turn(q.at - a.pos, m) * j * ma / ka
                b.yaw -= turn(q.at - b.pos, m) * j * mb / kb
            }
            func soft(_ q: Chassis.Hit, _ m: V2) -> Float {
                let x = turn(q.at - a.pos, m), y = turn(q.at - b.pos, m)
                return ma + mb + x * x * ma / ka + y * y * mb / kb
            }
            let worst = first.map { gap($0, $0.n) }.min()!
            if worst >= 0 { return 0 }
            if -worst >= Blow.threshold {
                let h = Blow.face(first) { gap($0, $0.n) }, slip = gap(h, perp(h.n))
                a.c.near.blow = Blow(h.at, h.n, -worst, slip, startA, a.fwd)
                b.c.near.blow = Blow(h.at, -h.n, -worst, slip, startB, b.fwd)
            }
            let back: Float = worst < -1.5 ? 0.2 : 0
            var sum = [Float](repeating: 0, count: first.count)
            for _ in 0..<5 {
                for (i, q) in first.enumerated() {
                    let j = max(0, sum[i] + (-gap(q, q.n) - back * worst) / soft(q, q.n)), d = j - sum[i]
                    sum[i] = j
                    give(q, q.n, d)
                }
            }
            for (i, q) in first.enumerated() {
                let t = perp(q.n)
                give(q, t, clampf(-gap(q, t) / soft(q, t), -0.3 * sum[i], 0.3 * sum[i]))
            }
            a.yaw = clampf(a.yaw, -4, 4)
            b.yaw = clampf(b.yaw, -4, 4)
            if worst < -0.15 {
                a.wasHit = 1.2
                b.wasHit = 1.2
            }
            return -worst
        }
    }
#endif

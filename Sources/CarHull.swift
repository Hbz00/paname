import Foundation
import simd

/// A smooth curve through a few points, read from a table so that it costs next to nothing. Even its bend changes smoothly: lacquer shows every kink in a reflection.
struct Curve {
    private let t: [Float], a: Float, k: Float, n: Float
    init(_ p: [(Float, Float)], _ c: Int = 1200) {
        a = p[0].0
        let b = p[p.count - 1].0
        n = Float(c)
        k = Float(c) / (b - a)
        let a0 = a
        var r = (0...c).map { CarShape.curve(p, a0 + (b - a0) * Float($0) / Float(c)) }
        // the points are joined in a way that bends in steps: a light blur, a sixth of the way to the next point, takes them out and moves the line by a millimetre at most
        let w = max(1, c / (p.count - 1) / 6)
        func at(_ q: [Float], _ i: Int) -> Float { i < 0 ? 2 * q[0] - q[-i] : (i > c ? 2 * q[c] - q[2 * c - i] : q[i]) }
        for _ in 0..<3 {
            var s: Float = 0
            for i in -w...w { s += at(r, i) }
            var o = r
            for i in 0...c {
                o[i] = s / Float(2 * w + 1)
                s += at(r, i + w + 1) - at(r, i - w)
            }
            o[0] = r[0]
            o[c] = r[c]
            r = o
        }
        t = [2 * r[0] - r[1]] + r + [2 * r[c] - r[c - 1]]
    }
    @inline(__always) func callAsFunction(_ x: Float) -> Float {
        let f = clampf((x - a) * k, 0, n - 0.002), i = Int(f), u = f - Float(i), p = t[i], q = t[i + 1], r = t[i + 2], s = t[i + 3]
        return q + u * 0.5 * (r - p + u * (2 * p - 5 * q + 4 * r - s + u * (3 * (q - r) + s - p)))
    }
}

/// The skin of a body: a continuous field (negative inside, x is never negative), looked up along rays from a line in the middle of the car.
struct Hull {
    typealias P = CarForm.P
    typealias Tri = CarForm.Tri
    var y0: Float, zf: Float, zb: Float, reach: Float = 1.75, low: Float = -0.98
    let field: (V3) -> Float
    func at(_ q: V3) -> Float { field(V3(abs(q.x), q.y, q.z)) }
    func grad(_ q: V3) -> V3 {
        let e: Float = 0.0018
        let g = V3(
            at(q + V3(e, 0, 0)) - at(q - V3(e, 0, 0)), at(q + V3(0, e, 0)) - at(q - V3(0, e, 0)), at(q + V3(0, 0, e)) - at(q - V3(0, 0, e)))
        let l = simd_length(g)
        return l > 1e-9 ? g / l : V3(0, 1, 0)
    }
    /// outermost point of the body along a ray
    func hit(_ o: V3, _ d: V3, _ far: Float? = nil) -> V3 {
        var t = far ?? reach, s: Float = 0.05
        while t > 0.05 {
            let f = at(o + d * t)
            if f < 0 { break }
            s = clampf(f * 0.75, 0.004, 0.25)
            t -= s
        }
        var a = t, b = t + s
        for _ in 0..<13 {
            let m = (a + b) / 2
            if at(o + d * m) < 0 { a = m } else { b = m }
        }
        return o + d * ((a + b) / 2)
    }
    func point(_ p: V3) -> P { P(p: p, n: grad(p)) }
    /// a point of the surface seen from the side, the front, the back or above
    func side(_ z: Float, _ y: Float) -> P { point(hit(V3(0, y, z), V3(1, 0, 0))) }
    func front(_ x: Float, _ y: Float) -> P { point(hit(V3(x, y, -0.05), V3(0, 0, 1), 2.8)) }
    func back(_ x: Float, _ y: Float) -> P { point(hit(V3(x, y, -0.45), V3(0, 0, -1), 2.5)) }
    func top(_ x: Float, _ z: Float) -> P { point(hit(V3(x, y0, z), V3(0, 1, 0))) }
    /// moves a point onto the surface
    func snap(_ q: V3) -> P {
        var p = q
        for _ in 0..<2 {
            let g = grad(p), f = at(p)
            if abs(f) > 0.03 { return P(p: q, n: g) }
            p -= g * f
        }
        if abs(q.x) < 1e-6 { p.x = 0 }
        return P(p: p, n: grad(p))
    }

    /// half the body as a smooth net, denser where it bends. cols: round the front, along the side, round the back
    func shell(_ cols: (Int, Int, Int), _ rows: Int, sides zs: [Float] = []) -> [Tri] {
        // origin, outward direction
        var st: [(V3, V3)] = []
        let hull = self
        for i in 0..<cols.0 {
            let a = Float(i) / Float(cols.0) * .pi / 2
            st.append((V3(0, y0, zf), V3(sin(a), 0, cos(a))))
        }
        let z = zs.isEmpty ? (0...cols.1).map { mix(zf, zb, Float($0) / Float(cols.1)) } : zs
        for q in z { st.append((V3(0, y0, q), V3(1, 0, 0))) }
        for i in 1...cols.2 {
            let a = Float(i) / Float(cols.2) * .pi / 2
            st.append((V3(0, y0, zb), V3(cos(a), 0, -sin(a))))
        }
        var net = [[P]](repeating: [], count: st.count)
        let lock = NSLock(), fineN = rows * 5
        DispatchQueue.concurrentPerform(iterations: st.count) { i in
            let (o, h) = st[i]
            var f: [P] = []
            f.reserveCapacity(fineN + 1)
            for j in 0...fineN {
                let a = mix(hull.low, .pi / 2, Float(j) / Float(fineN))
                var p = hull.hit(o, h * cos(a) + V3(0, sin(a), 0))
                if h.x < 1e-4 || j == fineN { p.x = 0 }
                f.append(hull.point(p))
            }
            var w: [Float] = [0]
            for j in 1...fineN {
                let s = simd_distance(f[j].p, f[j - 1].p), b = acos(clampf(simd_dot(f[j].n, f[j - 1].n), -1, 1))
                w.append(w[j - 1] + s + 0.085 * b)
            }
            var r: [P] = [], k = 1
            for j in 0...rows {
                let t = w[fineN] * Float(j) / Float(rows)
                while k < fineN && w[k] < t { k += 1 }
                let u = clampf((t - w[k - 1]) / max(w[k] - w[k - 1], 1e-7), 0, 1), q = mix3(f[k - 1].p, f[k].p, u)
                r.append(P(p: q, n: simd_normalize(mix3(f[k - 1].n, f[k].n, u))))
            }
            lock.lock()
            net[i] = r
            lock.unlock()
        }
        return Hull.stitch(net, wrap: false)
    }
    static func stitch(_ net: [[P]], wrap: Bool) -> [Tri] {
        var o: [Tri] = []
        func add(_ a: P, _ b: P, _ c: P) {
            let g = simd_cross(b.p - a.p, c.p - a.p)
            if simd_length(g) < 1e-9 { return }
            if simd_dot(g, a.n + b.n + c.n) > 0 { o.append(Tri(a: a, b: b, c: c, k: 0)) } else { o.append(Tri(a: a, b: c, c: b, k: 0)) }
        }
        for i in 0..<(wrap ? net.count : net.count - 1) {
            let l = net[i], r = net[(i + 1) % net.count]
            for j in 0..<(l.count - 1) {
                let a = l[j], b = r[j], c = r[j + 1], d = l[j + 1]
                if simd_distance(a.p, c.p) < simd_distance(b.p, d.p) {
                    add(a, b, c)
                    add(a, c, d)
                } else {
                    add(a, b, d)
                    add(b, c, d)
                }
            }
        }
        return o
    }
}

/// Small solids given by a field: mirrors, seats, dashboards. Rays leave a line a-b; `n` = steps over each end cap, along, and around
enum Solid {
    typealias P = CarForm.P
    static func box(_ q: V3, _ h: V3, _ r: Float) -> Float {
        let d = simd_abs(q) - h + r
        return simd_length(simd_max(d, V3(0, 0, 0))) + min(max(d.x, d.y, d.z), 0) - r
    }
    static func rod(_ q: V3, _ a: V3, _ b: V3, _ r: Float) -> Float {
        let e = b - a, w = q - a, t = clampf(simd_dot(w, e) / max(simd_dot(e, e), 1e-9), 0, 1)
        return simd_length(w - e * t) - r
    }
    static func egg(_ q: V3, _ h: V3, _ e: Float = 2) -> Float {
        let k = simd_abs(q) / h, s = pow(pow(k.x, e) + pow(k.y, e) + pow(k.z, e), 1 / e)
        return (s - 1) * min(h.x, h.y, h.z)
    }
    static func pod(_ a: V3, _ b: V3, _ n: (Int, Int, Int), reach: Float, _ f: (V3) -> Float) -> [CarForm.Tri] {
        let T = simd_normalize(b - a), S = simd_normalize(simd_cross(abs(T.y) < 0.8 ? V3(0, 1, 0) : V3(0, 0, 1), T)), U = simd_cross(T, S)
        func grad(_ q: V3) -> V3 {
            let e: Float = 0.0012
            let g = V3(
                f(q + V3(e, 0, 0)) - f(q - V3(e, 0, 0)), f(q + V3(0, e, 0)) - f(q - V3(0, e, 0)), f(q + V3(0, 0, e)) - f(q - V3(0, 0, e)))
            let l = simd_length(g)
            return l > 1e-9 ? g / l : T
        }
        func hit(_ o: V3, _ d: V3) -> P {
            var t = reach, s: Float = 0.02
            while t > 0.002 {
                let v = f(o + d * t)
                if v < 0 { break }
                s = clampf(v * 0.8, 0.002, 0.10)
                t -= s
            }
            var x = max(t, 0), y = max(t, 0) + s
            for _ in 0..<11 {
                let m = (x + y) / 2
                if f(o + d * m) < 0 { x = m } else { y = m }
            }
            let p = o + d * ((x + y) / 2)
            return P(p: p, n: grad(p))
        }
        var rows: [(V3, Float)] = []
        for i in 0...n.0 { rows.append((a, mix(-.pi / 2, 0, Float(i) / Float(n.0)))) }
        for i in 1..<max(n.1, 1) { rows.append((mix3(a, b, Float(i) / Float(n.1)), 0)) }
        for i in 0...n.0 { rows.append((b, mix(0, .pi / 2, Float(i) / Float(n.0)))) }
        let net = (0..<n.2).map { j -> [P] in
            let g = Float(j) / Float(n.2) * 2 * .pi, r = S * cos(g) + U * sin(g)
            return rows.enumerated().map { (i, q) in
                i == 0 ? hit(q.0, -T) : (i == rows.count - 1 ? hit(q.0, T) : hit(q.0, r * cos(q.1) + T * sin(q.1)))
            }
        }
        return Hull.stitch(net, wrap: true)
    }
}

extension CarForm {
    /// a closed line through points (x, y, corner radius); a radius of 0 lets the line sweep through the point without a corner
    static func loop(_ p: [V3], _ step: Float = 0.014) -> [V2] {
        let n = p.count
        func q(_ i: Int) -> V2 { V2(p[(i + n) % n].x, p[(i + n) % n].y) }
        func hard(_ i: Int) -> Bool { p[(i + n) % n].z > 0 }
        var o: [V2] = []
        guard let s0 = p.indices.first(where: { p[$0].z > 0 }) else {
            for i in 0..<n { o += arc(q(i - 1), q(i), q(i + 1), q(i + 2), step) }
            return o
        }
        // each stretch between two corners is one smooth curve; the corners are then rounded off
        var runs: [[V2]] = [], rad: [Float] = [], i = s0
        repeat {
            var c = [q(i)]
            rad.append(p[i % n].z)
            var j = i
            repeat {
                let a = hard(j) ? q(j) * 2 - q(j + 1) : q(j - 1), d = hard(j + 1) ? q(j + 1) * 2 - q(j) : q(j + 2)
                c += arc(a, q(j), q(j + 1), d, step).dropFirst()
                c.append(q(j + 1))
                j += 1
            } while !hard(j)
            runs.append(c)
            i = j
        } while i % n != s0
        func trim(_ c: [V2], _ r: Float) -> (V2, [V2]) {
            var l = r, k = 0
            while k + 1 < c.count {
                let d = dist(c[k], c[k + 1])
                if d > l {
                    let m = mix2(c[k], c[k + 1], l / d)
                    return (m, [m] + c[(k + 1)...])
                }
                l -= d
                k += 1
            }
            return (c[c.count - 1], [c[c.count - 1]])
        }
        func length(_ c: [V2]) -> Float { zip(c, c.dropFirst()).reduce(0) { $0 + dist($1.0, $1.1) } }
        for k in runs.indices {
            let r0 = min(rad[k], length(runs[k]) * 0.48)
            runs[k] = trim(runs[k], r0).1
            let r1 = min(rad[(k + 1) % runs.count], length(runs[k]) * 0.6)
            runs[k] = trim(runs[k].reversed(), r1).1.reversed()
        }
        for k in runs.indices {
            o += runs[k]
            let a = runs[k].last!, c = runs[(k + 1) % runs.count].first!, b = q(corner(p, s0, k + 1)),
                m = max(4, Int(rad[(k + 1) % runs.count] / 0.006))
            for t in 1..<m {
                let u = Float(t) / Float(m)
                let e = mix2(mix2(a, b, u), mix2(b, c, u), u)
                o.append(e)
            }
        }
        return o
    }
    private static func corner(_ p: [V3], _ s0: Int, _ k: Int) -> Int {
        let h = (0..<p.count).map { ($0 + s0) % p.count }.filter { p[$0].z > 0 }
        return h[k % h.count]
    }
    private static func arc(_ a: V2, _ b: V2, _ c: V2, _ d: V2, _ step: Float) -> [V2] {
        let n = max(1, Int(dist(b, c) / step))
        return (0..<n).map { i in
            let t = Float(i) / Float(n), t2 = t * t, t3 = t2 * t
            let u: V2 = b * 2 + (c - a) * t, v: V2 = (a * 2 - b * 5 + c * 4 - d) * t2, w: V2 = (b * 3 - a - c * 3 + d) * t3
            return (u + v + w) * 0.5
        }
    }
    /// the same line moved outward (or inward, negative)
    static func grown(_ o: [V2], _ d: Float) -> [V2] {
        let s: Float = polyArea(o) > 0 ? -1 : 1
        return o.indices.map { i in
            let a = o[(i + o.count - 1) % o.count], b = o[(i + 1) % o.count]
            return o[i] + perp(norm(b - a)) * s * d
        }
    }
}

/// An outline with a quick test for how far away a point is: exact near the line, a safe guess elsewhere
struct Line {
    let p: [V2], lo: V2, hi: V2
    private let cells: [[Int32]], n: Int, s: V2, near: Float = 0.10
    init(_ o: [V2]) {
        p = o
        var a = o[0], b = o[0]
        for q in o {
            a = simd_min(a, q)
            b = simd_max(b, q)
        }
        lo = a - 0.11
        hi = b + 0.11
        n = 24
        s = (hi - lo) / Float(24)
        var c = [[Int32]](repeating: [], count: 24 * 24)
        for y in 0..<24 {
            for x in 0..<24 {
                let m = lo + (V2(Float(x), Float(y)) + 0.5) * s, r = simd_length(s) * 0.5 + 0.10
                for i in o.indices {
                    let (q, _) = closestOnSeg(o[i], o[(i + 1) % o.count], m)
                    if dist(q, m) < r { c[y * 24 + x].append(Int32(i)) }
                }
            }
        }
        cells = c
    }
    /// negative inside. Right to the last digit within 10 cm of the line
    func callAsFunction(_ q: V2) -> Float {
        let g = (q - lo) / s
        let ins = polyIn(q)
        if g.x < 0 || g.y < 0 || g.x >= Float(n) || g.y >= Float(n) { return 0.1 }
        var m: Float = near * near
        for i in cells[Int(g.y) * n + Int(g.x)] {
            let a = p[Int(i)], e = p[(Int(i) + 1) % p.count] - a, w = q - a, t = clampf(simd_dot(w, e) / max(simd_dot(e, e), 1e-12), 0, 1),
                d = w - e * t
            m = min(m, simd_dot(d, d))
        }
        return ins ? -m.squareRoot() : m.squareRoot()
    }
    private func polyIn(_ q: V2) -> Bool {
        if q.x < lo.x || q.y < lo.y || q.x > hi.x || q.y > hi.y { return false }
        return polyContains(p, q)
    }
}

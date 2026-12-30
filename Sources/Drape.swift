import simd
import Foundation

/// The body with its arms hanging, the way people mostly stand: clothes are sewn round it and fall there, and only then go back to the pose the skeleton rests in.
struct Hang {
    var m: [simd_float4x4], fit: Wardrobe.Fit
    init(_ p: [V3], _ b: Cast.Base, _ k: Cast.Skel) {
        m = Array(repeating: matrix_identity_float4x4, count: k.pos.count)
        var q = k
        func under(_ i: Int, _ a: Int) -> Bool {
            var x = i
            while x >= 0 {
                if x == a { return true }
                x = k.parent[x]
            }
            return false
        }
        func about(_ r: simd_quatf, _ c: V3, to d: V3) -> simd_float4x4 {
            var t = simd_float4x4(r)
            t.columns.3 = V4(d - r.act(c), 1)
            return t
        }
        for (s, g) in [("L", Float(1)), ("R", -1)] {
            let u = k.at("\(s) UpperArm"), e = k.at("\(s) Forearm"), h = k.at("\(s) Hand")
            let a = simd_quatf(from: simd_normalize(k.pos[e] - k.pos[u]), to: simd_normalize(V3(g * 0.27, -0.96, 0.02))),
                M = about(a, k.pos[u], to: k.pos[u]), e1 = a.act(k.pos[e] - k.pos[u]) + k.pos[u],
                c = simd_quatf(from: a.act(simd_normalize(k.pos[h] - k.pos[e])), to: simd_normalize(V3(g * 0.10, -0.95, 0.28))),
                N = about(c * a, k.pos[e], to: e1)
            for i in m.indices { if under(i, e) { m[i] = N } else if under(i, u) { m[i] = M } }
        }
        for i in q.pos.indices {
            let v = m[i] * V4(k.pos[i], 1)
            q.pos[i] = V3(v.x, v.y, v.z)
        }
        let M = m
        fit = Wardrobe.Fit(
            p.indices.map { i in
                if b.role[i] != 0 { return p[i] }
                var o = V4(0, 0, 0, 0)
                for (j, w) in b.bones(i) { o += M[j] * V4(p[i], 1) * w }
                return V3(o.x, o.y, o.z)
            }, b, q)
    }
    /// from hanging back to rest, by the same bones that will carry it
    func back(_ p: V3, _ s: (UInt32, UInt32)) -> V3 {
        var a = simd_float4x4(0)
        for j in 0..<4 {
            let x = Float(s.1 >> (8 * UInt32(j)) & 255) / 255
            if x > 0 { a += x * m[Int(s.0 >> (8 * UInt32(j)) & 255)] }
        }
        let v = simd_inverse(a) * V4(p, 1)
        return V3(v.x, v.y, v.z)
    }
}

/// how far every place round a body is from it, below 0 inside
struct Around {
    let lo = V3(-0.51, 0.20, -0.27), h: Float = 0.015, nx = 69, ny: Int, nz = 37
    var d: [Float]
    init(top: Float, _ f: (V3) -> Float) {
        ny = Int((top - 0.20) / 0.015) + 2
        d = [Float](repeating: 0, count: nx * ny * nz)
        d.withUnsafeMutableBufferPointer { b in
            for z in 0..<nz {
                for y in 0..<ny {
                    for x in 0..<nx {
                        b[(z * ny + y) * nx + x] = f(V3(-0.51 + Float(x) * 0.015, 0.20 + Float(y) * 0.015, -0.27 + Float(z) * 0.015))
                    }
                }
            }
        }
    }
    /// distance and the way out
    @inline(__always) func at(_ p: V3) -> (Float, V3) {
        let q = simd_clamp((p - lo) / h, V3(0, 0, 0), V3(Float(nx) - 1.01, Float(ny) - 1.01, Float(nz) - 1.01)), x = Int(q.x), y = Int(q.y),
            z = Int(q.z), f = q - V3(Float(x), Float(y), Float(z)), i = (z * ny + y) * nx + x, a = nx, b = nx * ny
        return d.withUnsafeBufferPointer { d in
            let c0 = d[i], c1 = d[i + 1], c2 = d[i + a], c3 = d[i + a + 1], c4 = d[i + b], c5 = d[i + b + 1], c6 = d[i + a + b],
                c7 = d[i + a + b + 1]
            let x0 = c0 + (c1 - c0) * f.x, x1 = c2 + (c3 - c2) * f.x, x2 = c4 + (c5 - c4) * f.x, x3 = c6 + (c7 - c6) * f.x,
                y0 = x0 + (x1 - x0) * f.y, y1 = x2 + (x3 - x2) * f.y
            let gx0 = (c1 - c0) + ((c3 - c2) - (c1 - c0)) * f.y, gx1 = (c5 - c4) + ((c7 - c6) - (c5 - c4)) * f.y
            let g = V3(gx0 + (gx1 - gx0) * f.z, (x1 - x0) + ((x3 - x2) - (x1 - x0)) * f.z, y1 - y0), l = simd_length(g)
            return (y0 + (y1 - y0) * f.z, l > 1e-6 ? g / l : V3(0, 1, 0))
        }
    }
}

/// A piece of cloth that goes on moving while a person walks: a few rows of points with bones of their own, bound to the body along the first row.
struct Flap {
    enum Kind { case coat, skirt, scarf }
    // size: how far the hips reach in front, behind and to the side, and how thick a thigh is; leg: knee, shin and ankle with the trousers on; slim: how far the knee reaches outwards, where a leg is narrower than from front to back
    var kind = Kind.coat, rows = 0, cols = 0, loop = false, closed = false, first = 0, p: [V3] = [], sk: [(UInt32, UInt32)] = [],
        size = V4(0.12, 0.13, 0.17, 0.085), leg = V3(0.065, 0.055, 0.045), slim: Float = 1
    mutating func fit(_ f: Wardrobe.Fit) {
        let y = f.hipY
        size = V4(
            f.out(y, 0), f.out(y, .pi), f.out(y, .pi / 2), clampf(f.out(y - 0.24, .pi / 2) - abs(f.k.pos[f.k.at("L Thigh")].x), 0.06, 0.12))
        func thick(_ a: V3, _ b: V3, _ t: Float) -> Float {
            let c = a + (b - a) * t, d = simd_normalize(b - a)
            var q: [Float] = []
            for (i, p) in f.pts.enumerated() where f.side[i] == 1 && (p.x > 0) == (a.x > 0) {
                let v = p - c, s = simd_dot(v, d)
                if abs(s) < 0.035 { q.append(simd_length(v - d * s)) }
            }
            q.sort()
            return q.count < 4 ? 0.055 : clampf(q[q.count * 95 / 100], 0.040, 0.105)
        }
        // a dress under the coat is wider than the knee
        let h = f.k.pos[f.k.at("L Thigh")], n = f.k.pos[f.k.at("L Calf")], o = f.k.pos[f.k.at("L Foot")]
        size.w = clampf(thick(h, n, 0.45), 0.06, 0.125)
        var knee: Float = thick(h, n, 0.97)
        let along: [Float] = [0.62, 0.74, 0.84, 0.92]
        for t in along {
            let need: Float = (thick(h, n, t) - size.w * (1 - t)) / t
            knee = max(knee, min(need, 0.115))
        }
        leg = V3(knee, max(thick(n, o, 0.18), thick(n, o, 0.35)), max(thick(n, o, 0.62), thick(n, o, 0.80)))
        var side: Float = 0
        for (i, p) in f.pts.enumerated()
        where f.side[i] == 1 && (p.x > 0) == (h.x > 0) && p.y < mix(h.y, n.y, 0.72) && p.y > mix(n.y, o.y, 0.40) {
            let c = p.y > n.y ? mix(h.x, n.x, (h.y - p.y) / (h.y - n.y)) : mix(n.x, o.x, (n.y - p.y) / (n.y - o.y))
            side = max(side, (p.x - c) * (h.x > 0 ? 1 : -1))
        }
        slim = max(side, 0.045) + 0.004
    }
}

/// One finished garment: a grid of points round the body from the neck to the hem, and rings along each sleeve that share their first ring with an armhole of the grid.
final class Garment {
    // cap and pit: the rows where the armholes begin and end
    let o: Wear, cols = 64, rows: Int, wrap: Bool, along: Int, cap: Int, pit: Int
    var holes: [(from: Int, to: Int, side: Int)] = [], loops: [[Int]] = []
    var p: [V3] = [], n: [V3] = [], uv: [V2] = [], ao: [Float] = [], sk: [(UInt32, UInt32)] = [], far: [(UInt32, UInt32)] = [], flap: Flap?,
        waist = 0, hung: (p: [V3], n: [V3], by: Hang)?  // hung: how it lay round the hanging arms, for what is put on over it
    static let ring = 40
    var width: Int { wrap ? cols : cols + 1 }
    var body: Int { (rows + 1) * width }
    init(_ o: Wear, rows: Int, wrap: Bool, along: Int, cap: Int, pit: Int) {
        self.o = o
        self.rows = rows
        self.wrap = wrap
        self.along = along
        self.cap = cap
        self.pit = pit
    }
    @inline(__always) func at(_ i: Int, _ j: Int) -> Int { i * width + (wrap ? (j + cols * 2) % cols : min(max(j, 0), cols)) }
    @inline(__always) func arm(_ s: Int, _ k: Int, _ m: Int) -> Int {
        let q = (m + Garment.ring) % Garment.ring
        return k == 0 ? loops[s][q] : body + (s * along + k - 1) * Garment.ring + q
    }
    func gone(_ i: Int, _ j: Int) -> Bool { i >= cap && i < pit && holes.contains { j >= $0.from && j < $0.to } }
    /// a place between the points of the grid: row and column may be broken numbers
    func spot(_ i: Float, _ j: Float) -> (p: V3, n: V3, k: Int) {
        let a = min(Int(i), rows - 1), u = i - Float(a), jj = wrap ? j : clampf(j, 0, Float(cols) - 0.001), b = Int(floor(jj)),
            v = jj - Float(b)
        func q(_ x: [V3]) -> V3 { mix3(mix3(x[at(a, b)], x[at(a, b + 1)], v), mix3(x[at(a + 1, b)], x[at(a + 1, b + 1)], v), u) }
        return (q(p), simd_normalize(q(n)), at(u > 0.5 ? a + 1 : a, v > 0.5 ? b + 1 : b))
    }
    /// which column looks in direction `a` at a row, 0 in front, growing to the left; beyond the opening of a coat it says how far across
    func column(_ i: Int, _ a: Float) -> (j: Float, gap: Float?) {
        var a = a
        a -= floor(a / (2 * .pi)) * 2 * .pi
        if wrap { return ((a - .pi) / (2 * .pi) * Float(cols), nil) }
        func dir(_ j: Int) -> Float {
            let x = p[at(i, j)]
            var b = atan2(x.x, x.z - zc[i])
            if b < 0 { b += 2 * .pi }
            return b
        }
        var lo = 0, hi = cols
        let a0 = dir(0), a1 = dir(cols)
        if a0 > .pi || a < a0 || a > a1 {
            let g0 = a0 > .pi ? 0 : a0, w = g0 + (2 * .pi - a1)
            let t = a <= g0 ? (g0 - a) / max(w, 1e-4) : (g0 + 2 * .pi - a) / max(w, 1e-4)
            if a0 <= .pi { return (0, clampf(t, 0, 1)) }
        }
        while hi - lo > 1 {
            let m = (lo + hi) / 2
            if dir(m) <= a { lo = m } else { hi = m }
        }
        let x = dir(lo), y = dir(hi)
        return (Float(lo) + clampf((a - x) / max(y - x, 1e-4), 0, 1), nil)
    }
    /// a place given by a broken row and a direction
    func place(_ i: Float, _ a: Float) -> (p: V3, n: V3, k: Int) {
        let c = column(min(max(Int(i.rounded()), 0), rows), a)
        if let g = c.gap {
            let x = spot(clampf(i, 0, Float(rows)), 0), y = spot(clampf(i, 0, Float(rows)), Float(cols))
            return (mix3(x.p, y.p, g), simd_normalize(mix3(x.n, y.n, g) + V3(0, 0, 0.5)), g < 0.5 ? x.k : y.k)
        }
        return spot(clampf(i, 0, Float(rows)), c.j)
    }
    /// a place given by its height and a direction
    func turn(_ y: Float, _ a: Float) -> (p: V3, n: V3, k: Int) {
        let c = column(min(pit + 4, rows), a)
        return place(row(y, Int(clampf(c.j + (wrap && c.j < 0 ? Float(cols) : 0), 0, Float(cols)))), a)
    }
    var zc: [Float] = []
    func row(_ y: Float, _ j: Int) -> Float {
        for i in 1...rows {
            let a = p[at(i - 1, j)].y, b = p[at(i, j)].y
            if b <= y { return Float(i - 1) + clampf((a - y) / max(a - b, 1e-5), 0, 1) }
        }
        return Float(rows)
    }
}

/// threads between points, and the fall
final class Loom {
    struct Link { var a: Int32, b: Int32, l: Float, k: Float, rein = false }  // a rein only holds back: it never pushes
    var p: [V3], w: [Float], links: [Link] = [], goal: [(Int, V3, Float)] = []
    init(_ p: [V3]) {
        self.p = p
        w = [Float](repeating: 1, count: p.count)
    }
    func tie(_ a: Int, _ b: Int, _ s: Float, _ k: Float, _ l: Float? = nil) {
        if a != b { links.append(Link(a: Int32(a), b: Int32(b), l: l ?? simd_distance(p[a], p[b]) * s, k: k)) }
    }
    func rein(_ a: Int, _ b: Int, _ l: Float) { if a != b { links.append(Link(a: Int32(a), b: Int32(b), l: l, k: 0.9, rein: true)) } }
    /// lets everything fall for so many sixtieths of a second. `out` pushes a point out of what it lies on: distance still missing, and the way out
    func fall(_ steps: Int, _ rounds: Int, damp: Float, rub: Float, _ out: (Int, V3) -> (Float, V3)) {
        var old = p
        // light, so that few rounds are enough and nothing stretches: folds come from the length of the cloth, not from its weight
        let n = p.count, g = V3(0, -0.00055, 0)
        let L = links

        for s in 0..<steps {
            for i in 0..<n where w[i] > 0 {
                let v = (p[i] - old[i]) * damp
                old[i] = p[i]
                p[i] += v + g
            }
            p.withUnsafeMutableBufferPointer { p in
                w.withUnsafeBufferPointer { w in
                    L.withUnsafeBufferPointer { L in
                        for r in 0..<rounds {
                            let m = L.count
                            for x in 0..<m {
                                let c = L[(s + r) & 1 == 0 ? x : m - 1 - x], a = Int(c.a), b = Int(c.b), wa = w[a], wb = w[b],
                                    d = p[b] - p[a], l = simd_length(d)
                                if l < 1e-7 || wa + wb == 0 || (c.rein && l < c.l) { continue }
                                if wa == 1 && wb == 1 {
                                    let e = d * ((l - c.l) / l * c.k * 0.5)
                                    p[a] += e
                                    p[b] -= e
                                } else {
                                    let e = d * ((l - c.l) / l * c.k / (wa + wb))
                                    p[a] += e * wa
                                    p[b] -= e * wb
                                }
                            }
                            for i in 0..<n where w[i] > 0 {
                                let (e, q) = out(i, p[i])
                                if e > 0 {
                                    p[i] += q * e
                                    let m = p[i] - old[i]
                                    p[i] -= (m - q * simd_dot(m, q)) * rub
                                }
                            }
                        }
                    }
                }
            }
            for (i, t, k) in goal { p[i] += (t - p[i]) * k }
        }
    }
}

extension Wardrobe {
    /// cuts and sews a coat, jacket or jumper and lets it hang
    static func sew(_ o: Wear, _ w: Persona, _ k: Cast.Skel, _ f: Fit, _ h: Hang, _ ph: Float) -> Garment {
        let F = h.fit, hip = F.hipY, neck = F.neckY, y0 = hem(o, hip), puff = o.kind == .puffer, knit = o.kind == .knit,
            coat = o.kind == .coat, open = o.open > 0, rib = knit || (o.kind == .jacket && o.weave != 5 && o.weave != 1),
            rim: Float = knit ? 0.012 : 0.008, ease: Float = coat ? 0.014 : (puff ? 0.018 : (knit ? 0.007 : 0.011))
        let yp = F.limb[0].s.y - (coat || puff ? 0.112 : (knit ? 0.096 : 0.104)),
            low = max(2, Int(((yp - y0) / (coat ? 0.0172 : 0.0148) / 4).rounded(.up))) * 4, L = F.limb[0].la + F.limb[0].lb
        let g = Garment(o, rows: 20 + low, wrap: knit && !open, along: Int((L / 0.0145 / 4).rounded()) * 4, cap: 8, pit: 20), C = g.cols,
            R = Garment.ring
        let skirted = w.outfit.contains { $0.kind == .skirt }
        // what the cloth lies on: trunk and legs as one, and the arms
        let trunk = Around(top: neck + 0.09) { p in
            let z = F.zc(p.y), a = atan2(p.x, p.z - z), m = simd_length(V2(p.x, p.z - z)), r = F.out(p.y, a),
                s = (F.out(p.y + 0.012, a) - F.out(p.y - 0.012, a)) / 0.024
            return (m - r) / sqrt(1 + min(s * s, 40))
        }
        let arms = Around(top: neck + 0.09) { p in
            let s = p.x > 0 ? 0 : 1, l = F.limb[s], whole: Float = l.la + l.lb
            let up: V3 = simd_normalize(l.e - l.s), lo: V3 = simd_normalize(l.h - l.e), d1: Float = simd_dot(p - l.s, up)
            let t: Float = d1 <= l.la ? d1 / whole : (l.la + simd_dot(p - l.e, lo)) / whole
            let q = clampf(t, 0, 1), c = l.at(q), (x, y) = Fit.frame(l.dir(q))
            let v: V3 = p - c, u = V2(simd_dot(v, x), simd_dot(v, y)), m = simd_length(u), r = F.sleeve(s, q, atan2(u.x, u.y))
            let past: Float = max(-t, t - 1) * whole
            if past <= 0 { return m - r }
            let side: Float = max(m - r, 0)
            return sqrt(past * past + side * side) - 0.004
        }
        func angle(_ y: Float, _ j: Int) -> Float {
            if g.wrap { return Float(j) / Float(C) * 2 * .pi + .pi }
            let q = gap(o, y, neck, hip)
            return mix(q, 2 * .pi - q, Float(j) / Float(C)) - (open || q > 0.05 ? 0 : 0.10)
        }
        // 1. the shape: every column runs from the neck over the shoulder and down
        g.p = Array(repeating: V3(0, 0, 0), count: g.body + 2 * g.along * R)
        for j in 0..<g.width {
            let a0 = angle(neck, j), top = F.seam(a0, rim + (knit ? 0 : 0.004))
            var line: [V2] = [V2(F.neckR(a0) + rim, top + ease * 0.7)], y = top - 0.008
            while y > yp {
                let r = F.out(y, angle(y, j)) + ease * 0.55
                if r > line.last!.x - 0.004 { line.append(V2(max(r, line.last!.x), y + ease * 0.5 * smooth(yp, neck, y))) }
                y -= 0.010
            }
            line.append(V2(max(F.out(yp, angle(yp, j)) + ease * 0.8, line.last!.x - 0.03), yp))
            var len: [Float] = [0]
            for q in 1..<line.count { len.append(len[q - 1] + simd_distance(line[q], line[q - 1])) }
            var hang: Float = 0
            for i in 0...g.rows {
                var r: Float, y: Float
                if i <= g.pit {
                    let want = len.last! * Float(i) / Float(g.pit)
                    var q = 1
                    while q < line.count - 1 && len[q] < want { q += 1 }
                    let e = line[q - 1] + (line[q] - line[q - 1]) * clampf((want - len[q - 1]) / max(len[q] - len[q - 1], 1e-5), 0, 1)
                    r = e.x
                    y = e.y
                } else {
                    y = mix(yp, y0, Float(i - g.pit) / Float(low))
                    r = F.out(y, angle(y, j)) + ease
                    r = max(r, hang - (knit ? 0.007 : 0.003))
                }
                hang = r
                let a = angle(y, j)
                g.p[g.at(i, j)] = V3(sin(a) * r, y, F.zc(y) + cos(a) * r)
            }
        }
        // 2. the armholes, and sleeves that start from them
        for (a, b, s) in [(12, 20, g.wrap ? 1 : 0), (44, 52, g.wrap ? 0 : 1)] { g.holes.append((a, b, s)) }
        g.holes.sort { $0.side < $1.side }
        for q in g.holes {
            var l: [Int] = []
            for j in q.from..<q.to { l.append(g.at(g.cap, j)) }
            for i in g.cap..<g.pit { l.append(g.at(i, q.to)) }
            for j in stride(from: q.to, to: q.from, by: -1) { l.append(g.at(g.pit, j)) }
            for i in stride(from: g.pit, to: g.cap, by: -1) { l.append(g.at(i, q.from)) }
            g.loops.append(l)
            let J = F.limb[q.side].s, sg: Float = q.side == 0 ? 1 : -1, c = J + V3(0, -0.028, 0)
            func reach(_ d: V3, _ most: Float) -> Float {
                var t: Float = 0.03
                while t < most {
                    let x = c + d * t
                    if min(trunk.at(x).0, arms.at(x).0) > ease * 0.7 { break }
                    t += 0.004
                }
                return t
            }
            let up = reach(V3(0, 1, 0), 0.105), front = reach(V3(0, 0, 1), 0.082), rear = reach(V3(0, 0, -1), 0.094)
            for m in 0..<R {
                let f = (Float(m) - 4) / Float(R) * 2 * .pi * 1, zz = -sg * sin(f), yy = cos(f), t = (1 - yy) / 2
                var x = V3(
                    sg * (abs(J.x) + 0.012 - 0.034 * t * t), c.y + (yy > 0 ? yy * up : yy * (c.y - yp)),
                    c.z + (zz > 0 ? zz * front : zz * rear))
                let e = trunk.at(x)
                if e.0 < ease * 0.8 { x += e.1 * (ease * 0.8 - e.0) }
                g.p[l[m]] = x
            }
        }
        var set = [Bool](repeating: false, count: g.p.count)
        for l in g.loops { for i in l { set[i] = true } }
        for j in 0..<g.width { set[g.at(0, j)] = true }
        if !g.wrap {
            for i in 0...g.rows {
                set[g.at(i, 0)] = true
                set[g.at(i, C)] = true
            }
        }
        for i in (g.cap + 1)..<g.pit { for q in g.holes { for j in (q.from + 1)..<q.to { set[g.at(i, j)] = true } } }
        for _ in 0..<90 {
            let q = g.p
            for i in 1..<min(g.pit + 12, g.rows) {
                for j in 0..<g.width {
                    let x = g.at(i, j)
                    if set[x] { continue }
                    var v = (q[g.at(i - 1, j)] + q[g.at(i + 1, j)] + q[g.at(i, j - 1)] + q[g.at(i, j + 1)]) / 4
                    let e = trunk.at(v), off = ease * mix(0.6, 1, smooth(0, Float(g.pit), Float(i)))
                    v += e.1 * (off - e.0) * (i > g.pit ? (e.0 < off ? 1 : 0) : 1)
                    g.p[x] = v
                }
            }
        }
        let se = ease * 0.85 + (coat ? 0.003 : 0), end: Float = knit ? 0.985 : 0.965
        for s in 0..<2 {
            let a = F.limb[s], (x0, y1) = Fit.frame(a.dir(0.10)), c0 = a.at(0.05)
            var turn: Float = 0, last: Float = 0, sum: Float = 0
            var bl: [Float] = []
            for m in 0..<R {
                let v = g.p[g.loops[s][m]] - c0
                var b = atan2(simd_dot(v, x0), simd_dot(v, y1))
                if m > 0 {
                    while b - last > .pi { b -= 2 * .pi }
                    while b - last < -.pi { b += 2 * .pi }
                }
                last = b
                bl.append(b)
            }
            turn = bl[R - 1] > bl[0] ? 1 : -1
            for m in 0..<R { sum += bl[m] - turn * Float(m) / Float(R) * 2 * .pi }
            let b0 = sum / Float(R)
            for k in 1...g.along {
                let q = end * Float(k) / Float(g.along), c = a.at(q), d = a.dir(q), (x, y) = Fit.frame(d), t = smooth(0.02, 0.24, q)
                for m in 0..<R {
                    let b = mix(bl[m], b0 + turn * Float(m) / Float(R) * 2 * .pi, smooth(0, 0.3, q))
                    var r = F.sleeve(s, q, b) + se
                    r = mix(r, (w.female ? 0.037 : 0.044) + se, 0.30 * smooth(0.35, 0.95, q))
                    g.p[g.arm(s, k, m)] = mix3(g.p[g.loops[s][m]] + a.dir(0) * (q * L), c + (x * sin(b) + y * cos(b)) * r, t)
                }
            }
            for _ in 0..<24 {
                let q = g.p
                for k in 1..<12 {
                    for m in 0..<R {
                        var v = (q[g.arm(s, k - 1, m)] + q[g.arm(s, k + 1, m)] + q[g.arm(s, k, m - 1)] + q[g.arm(s, k, m + 1)]) / 4
                        let e = arms.at(v)
                        if e.0 < se { v += e.1 * (se - e.0) }
                        g.p[g.arm(s, k, m)] = v
                    }
                }
            }
        }
        // the weave runs level: along by the mean length of the threads, across by the width at the chest
        var across: Float = 0
        for j in 0..<C { across += simd_distance(g.p[g.at(g.pit + 2, j)], g.p[g.at(g.pit + 2, j + 1)]) }
        g.uv = Array(repeating: V2(0, 0), count: g.p.count)
        var v: Float = y0
        for i in stride(from: g.rows, through: 0, by: -1) {
            if i < g.rows {
                var t: Float = 0, c: Float = 0
                for j in 0..<g.width where !(i >= g.cap && i < g.pit && g.holes.contains { j >= $0.from && j <= $0.to }) {
                    t += simd_distance(g.p[g.at(i, j)], g.p[g.at(i + 1, j)])
                    c += 1
                }
                v += t / c
            }
            for j in 0..<g.width { g.uv[g.at(i, j)] = V2((Float(j) / Float(C) - 0.5) * across, v) }
        }
        for s in 0..<2 {
            for k in 1...g.along {
                for m in 0..<R {
                    g.uv[g.arm(s, k, m)] = V2(Float(m) / Float(R) * 0.40 + Float(s) * 0.7, 1.3 - L * end * Float(k) / Float(g.along))
                }
            }
        }
        // 3. threads: a little longer than the way they have to go, and shorter where a rib or a band holds
        let m = Loom(g.p),
            bend: Float = knit ? 0.05 : (puff ? 0.10 : [0: 0.12, 1: 0.18, 5: 0.24, 4: 0.09, 8: 0.12, 9: 0.12][o.weave] ?? 0.10),
            shear: Float = knit ? 0.12 : 0.30, band = o.kind == .jacket && o.weave == 1 ? 3 : (rib ? 4 : 0)
        for i in 0...g.rows {
            let y = g.p[g.at(i, 0)].y, t = smooth(hip + 0.12, y0, y)
            var ew: Float = coat ? 1.025 + 0.085 * t : (knit ? 1.03 : 1.03),
                ev: Float = coat ? 1.008 : (puff ? 1.0 : (knit ? 1.055 : 1.040))
            if i < 6 {
                ew = 1.0
                ev = 1.0
            }
            if band > 0 && i > g.rows - band {
                ew = knit ? 0.86 : (rib ? 0.88 : 0.95)
                ev = 1
            }
            if skirted && band > 0 && i > g.rows - band { ew = 0.95 }
            for j in 0..<C {
                let a = g.at(i, j), inner = i > g.cap && i < g.pit && g.holes.contains { j >= $0.from && j < $0.to }
                if !inner { m.tie(a, g.at(i, j + 1), ew, 0.9) }
                if i < g.rows && !g.gone(i, j) {
                    let b = g.at(i + 1, j + 1), c = g.at(i + 1, j), d = g.at(i, j + 1), sd = sqrt((ew * ew + ev * ev) / 2)
                    m.tie(a, b, sd, shear)
                    m.tie(c, d, sd, shear)
                }
                if j + 2 <= (g.wrap ? C + 1 : C) && !inner
                    && !(i > g.cap && i < g.pit && g.holes.contains { j + 1 >= $0.from && j + 1 < $0.to })
                {
                    m.tie(a, g.at(i, j + 2), ew, bend)
                }
            }
            if i < g.rows {
                for j in 0..<g.width {
                    func hole(_ i: Int) -> Bool { i >= g.cap && i < g.pit && g.holes.contains { j > $0.from && j < $0.to } }
                    if hole(i) { continue }
                    m.tie(g.at(i, j), g.at(i + 1, j), ev, 0.95)
                    if i + 2 <= g.rows && !hole(i + 1) { m.tie(g.at(i, j), g.at(i + 2, j), ev, bend) }
                }
            }
        }
        for s in 0..<2 {
            for k in 0...g.along {
                let q = Float(k) / Float(g.along), el = q - F.limb[s].la / L
                var ew: Float = 1.03, ev: Float = (coat ? 1.030 : (puff ? 1.015 : (knit ? 1.055 : 1.045))) + 0.06 * exp(-el * el * 60)
                if k < 3 { ev = 1.0 }
                if band > 0 && k > g.along - (o.weave == 1 ? 3 : 4) {
                    ew = rib ? 0.80 : 0.92
                    ev = 1
                }
                if k > g.along - 6 { ev = 1 }
                for x in 0..<R {
                    let a = g.arm(s, k, x)
                    if k > 0 {
                        m.tie(a, g.arm(s, k, x + 1), ew, 0.9)
                        m.tie(a, g.arm(s, k, x + 2), ew, bend)
                    }
                    if k < g.along {
                        m.tie(a, g.arm(s, k + 1, x), ev, 0.95)
                        m.tie(a, g.arm(s, k + 1, x + 1), sqrt((ew * ew + ev * ev) / 2), shear)
                        m.tie(g.arm(s, k + 1, x), g.arm(s, k, x + 1), sqrt((ew * ew + ev * ev) / 2), shear)
                    }
                    if k + 2 <= g.along { m.tie(a, g.arm(s, k + 2, x), ev, bend) }
                }
            }
        }
        // long threads that keep the whole length: down every column, and down the sleeves
        var ll = Array(repeating: [Float](repeating: 0, count: g.rows + 1), count: g.width)
        for j in 0..<g.width {
            for i in 1...g.rows {
                let y = g.p[g.at(i, 0)].y, t = smooth(hip + 0.12, y0, y)
                _ = t
                let ev: Float = i < 6 ? 1 : (coat ? 1.008 : (puff ? 1 : (knit ? 1.055 : 1.040)))
                ll[j][i] = ll[j][i - 1] + simd_distance(g.p[g.at(i, j)], g.p[g.at(i - 1, j)]) * ev
            }
        }
        for st in [4, 12, 24] {
            for j in 0..<g.width {
                for i in stride(from: 0, through: g.rows - st, by: st / 4) {
                    if (i..<(i + st + 1)).contains(where: { q in q > g.cap && q < g.pit && g.holes.contains { j > $0.from && j < $0.to } })
                    {
                        continue
                    }
                    m.rein(g.at(i, j), g.at(i + st, j), ll[j][i + st] - ll[j][i])
                }
            }
        }
        for s in 0..<2 {
            for x in 0..<R {
                var a: [Float] = [0]
                for k in 1...g.along {
                    let q = Float(k) / Float(g.along), el = q - F.limb[s].la / L
                    let ev: Float =
                        k < 3 || k > g.along - 6 ? 1 : (coat ? 1.030 : (puff ? 1.015 : (knit ? 1.055 : 1.045))) + 0.06 * exp(-el * el * 60)
                    a.append(a[k - 1] + simd_distance(g.p[g.arm(s, k, x)], g.p[g.arm(s, k - 1, x)]) * ev)
                }
                for st in [4, 12] {
                    for k in stride(from: 0, through: g.along - st, by: st / 4) {
                        m.rein(g.arm(s, k, x), g.arm(s, k + st, x), a[k + st] - a[k])
                    }
                }
            }
        }
        for j in 0..<g.width {
            m.w[g.at(0, j)] = 0
            m.w[g.at(1, j)] = 0.15
        }
        for i in (g.cap + 1)..<g.pit { for q in g.holes { for j in (q.from + 1)..<q.to { m.w[g.at(i, j)] = 0 } } }
        if !g.wrap {
            for i in 1...g.rows {
                let shut = !open && gap(o, g.p[g.at(i, 0)].y, neck, hip) < 0.05
                if shut {
                    m.tie(g.at(i, 0), g.at(i, C), 0, 0.9, 0.001)
                } else {
                    for j in [0, C] { m.goal.append((g.at(i, j), g.p[g.at(i, j)], i < 14 ? 0.12 : 0.03)) }
                }
            }
        }
        for s in 0..<2 {
            for x in 0..<R {
                for k in 4...g.along {
                    m.goal.append(
                        (
                            g.arm(s, k, x), g.p[g.arm(s, k, x)],
                            0.028 * smooth(2, 12, Float(k)) + 0.22 * smooth(Float(g.along) - 7, Float(g.along) - 3, Float(k))
                        ))
                }
            }
        }  // the end of a sleeve stays a clean tube: what is too long gathers above it
        var rnd = RNG(UInt64(abs(Int(ph * 1000))) &+ 77)
        for i in m.p.indices where m.w[i] == 1 { m.p[i] += V3(rnd.r(-1, 1), rnd.r(-1, 1), rnd.r(-1, 1)) * 0.0012 }
        let gb = g.body, lay = ease * 0.55, slay = se * 0.50, tight = band
        m.fall(130, 3, damp: 0.965, rub: 0.30) { i, p in
            if i < gb {
                let e = trunk.at(p)
                return ((i / g.width > g.rows - max(tight, 4) ? 0.0125 : lay) - e.0, e.1)
            }
            let e = arms.at(p)
            if e.0 < slay { return (slay - e.0, e.1) }
            let t = trunk.at(p)
            return (ease * 1.2 + 0.004 - t.0, t.1)
        }
        m.fall(24, 4, damp: 0.60, rub: 0.5) { i, p in
            if i < gb {
                let e = trunk.at(p)
                return ((i / g.width > g.rows - max(tight, 4) ? 0.0125 : lay) - e.0, e.1)
            }
            let e = arms.at(p)
            if e.0 < slay { return (slay - e.0, e.1) }
            let t = trunk.at(p)
            return (ease * 1.2 + 0.004 - t.0, t.1)
        }
        g.p = m.p
        // what hangs free falls in long upright folds: the small dents that the threads leave across them are ironed out, and a sleeve keeps only its larger rings
        if !puff {
            for _ in 0..<(coat ? 14 : (knit ? 2 : 4)) {
                let q = g.p
                for i in (g.pit + 3)..<(g.rows - max(band, 1)) {
                    let k = 0.5 * smooth(Float(g.pit) + 2, Float(g.pit) + 9, Float(i))
                    for j in 0..<g.width {
                        let x = g.at(i, j)
                        var v = mix3(q[x], (q[g.at(i - 1, j)] + q[g.at(i + 1, j)]) / 2, k)
                        let e = trunk.at(v)
                        if e.0 < lay { v += e.1 * (lay - e.0) }
                        g.p[x] = v
                    }
                }
            }
            for _ in 0..<(knit ? 1 : 2) {
                let q = g.p
                for s in 0..<2 {
                    for k in 2..<(g.along - 3) {
                        for x in 0..<R {
                            let i = g.arm(s, k, x),
                                t =
                                    (q[g.arm(s, k - 1, x)] + q[g.arm(s, k + 1, x)]) * 0.17 + (q[g.arm(s, k, x - 1)] + q[g.arm(s, k, x + 1)])
                                    * 0.33
                            var v = mix3(q[i], t, 0.5)
                            let e = arms.at(v)
                            if e.0 < slay { v += e.1 * (slay - e.0) }
                            g.p[i] = v
                        }
                    }
                }
            }
        }
        settle(g, 0.30)
        if puff {
            let q: Float = 0.058
            for i in 1..<g.rows {
                for j in 0..<g.width {
                    let x = g.at(i, j), t = (g.uv[x].y - y0) / q, e = abs(sin(t * .pi))
                    g.p[x] += g.n[x] * (0.013 * pow(e, 0.55) - 0.004 + 0.0034 * wave(Float(j) * 0.9 + floor(t) * 2.3 + ph, 0) * e)
                }
            }
            for s in 0..<2 {
                for k in 1..<g.along {
                    for m in 0..<R {
                        let x = g.arm(s, k, m), t = L * end * Float(k) / Float(g.along) / q, e = abs(sin(t * .pi))
                        g.p[x] += g.n[x] * (0.012 * pow(e, 0.55) - 0.003 + 0.003 * wave(Float(m) * 1.1 + floor(t) * 1.7 + ph, 1) * e)
                    }
                }
            }
            settle(g, 0)
        }
        bones(g, h, f, y0, trunk)
        return g
    }

    /// rounds off what the threads left, and finds the normals and the shade in the folds
    static func settle(_ g: Garment, _ soft: Float) {
        if soft > 0 {
            let q = g.p
            for i in 1..<g.rows {
                for j in (g.wrap ? 0 : 1)..<(g.wrap ? g.cols : g.cols) {
                    if i >= g.cap && i <= g.pit && g.holes.contains(where: { j >= $0.from && j <= $0.to }) { continue }
                    let x = g.at(i, j)
                    g.p[x] = mix3(q[x], (q[g.at(i - 1, j)] + q[g.at(i + 1, j)] + q[g.at(i, j - 1)] + q[g.at(i, j + 1)]) / 4, soft)
                }
            }
            for s in 0..<g.loops.count {
                for k in 1..<g.along {
                    for m in 0..<Garment.ring {
                        let x = g.arm(s, k, m)
                        g.p[x] = mix3(
                            q[x], (q[g.arm(s, k - 1, m)] + q[g.arm(s, k + 1, m)] + q[g.arm(s, k, m - 1)] + q[g.arm(s, k, m + 1)]) / 4, soft)
                    }
                }
            }
        }
        normals(g)
        var sum = Array(repeating: V3(0, 0, 0), count: g.p.count), c = [Float](repeating: 0, count: g.p.count)
        func add(_ a: Int, _ b: Int) {
            sum[a] += g.p[b]
            sum[b] += g.p[a]
            c[a] += 1
            c[b] += 1
        }
        for i in 0...g.rows {
            for j in 0..<g.width {
                if j + 1 < g.width || g.wrap { add(g.at(i, j), g.at(i, j + 1)) }
                if i < g.rows { add(g.at(i, j), g.at(i + 1, j)) }
            }
        }
        for s in 0..<g.loops.count {
            for k in 1...g.along {
                for m in 0..<Garment.ring {
                    add(g.arm(s, k, m), g.arm(s, k, m + 1))
                    add(g.arm(s, k - 1, m), g.arm(s, k, m))
                }
            }
        }
        g.ao = g.p.indices.map { i in c[i] < 3 ? 1 : clampf(1 - 90 * max(simd_dot(sum[i] / c[i] - g.p[i], g.n[i]), 0), 0.60, 1) }
    }
    static func normals(_ g: Garment) {
        g.n = Array(repeating: V3(0, 0, 0), count: g.p.count)
        func quad(_ a: Int, _ b: Int, _ c: Int, _ d: Int) {
            let n = simd_cross(g.p[d] - g.p[a], g.p[b] - g.p[c])
            g.n[a] += n
            g.n[b] += n
            g.n[c] += n
            g.n[d] += n
        }
        for i in 0..<g.rows {
            for j in 0..<g.cols where !g.gone(i, j) { quad(g.at(i, j), g.at(i, j + 1), g.at(i + 1, j), g.at(i + 1, j + 1)) }
        }
        for s in 0..<g.loops.count {
            for k in 0..<g.along {
                for m in 0..<Garment.ring { quad(g.arm(s, k, m), g.arm(s, k, m + 1), g.arm(s, k + 1, m), g.arm(s, k + 1, m + 1)) }
            }
        }
        for i in g.n.indices {
            let l = simd_length(g.n[i])
            g.n[i] = l > 1e-12 ? g.n[i] / l : V3(0, 1, 0)
        }
    }

    /// arms mostly hang: where they do, sleeve and trunk keep the light off each other. Counted as so many small discs of cloth, at two thirds of their strength, since an arm also swings
    private static func beside(_ g: Garment, _ hip: Float) {
        if g.along < 4 { return }
        struct Disc { var p: V3, n: V3, a: Float }
        var arm: [Disc] = [], trunk: [Disc] = []
        for s in 0..<g.loops.count {
            for k in stride(from: 5, to: g.along, by: 3) {
                for m in stride(from: 0, to: Garment.ring, by: 5) {
                    let x = g.arm(s, k, m)
                    arm.append(Disc(p: g.p[x], n: g.n[x], a: 0.0011))
                }
            }
        }
        for i in stride(from: g.pit, to: g.rows, by: 3) {
            for j in stride(from: 0, to: g.cols, by: 3) {
                let x = g.at(i, j)
                trunk.append(Disc(p: g.p[x], n: g.n[x], a: 0.0016))
            }
        }
        func light(_ x: Int, _ by: [Disc]) -> Float {
            let p = g.p[x], n = g.n[x]
            var o: Float = 0
            for d in by {
                let v = d.p - p, q = simd_length_squared(v)
                if q > 0.05 { continue }
                let l = q.squareRoot(), c = simd_dot(v, n) / max(l, 1e-4), e = -simd_dot(v, d.n) / max(l, 1e-4)
                if c > 0 && e > 0 { o += c * e * d.a / (.pi * q + d.a) }
            }
            return 1 - 0.66 * min(o, 1)
        }
        for i in g.pit..<(g.rows + 1) {
            for j in 0..<g.width {
                let x = g.at(i, j)
                g.ao[x] *= light(x, arm)
            }
        }
        for s in 0..<g.loops.count {
            for k in 3...g.along {
                for m in 0..<Garment.ring {
                    let x = g.arm(s, k, m)
                    g.ao[x] *= light(x, trunk)
                }
            }
        }
    }

    /// gives every point the bones of the flesh below it, evened out along the cloth, takes the garment back to the resting pose and hands what hangs below the waist to bones of its own
    private static func bones(_ g: Garment, _ h: Hang, _ f: Fit, _ y0: Float, _ trunk: Around) {
        let F = h.fit, hip = F.hipY
        var raw: [(UInt32, UInt32)] = g.p.indices.map { x in
            if x < g.body {
                let i = x / g.width, j = x % g.width
                return F.bind(g.p[x], i > g.pit + 1 ? 1 : (i > g.cap && g.holes.contains { abs(j - ($0.from + $0.to) / 2) < 6 } ? 0 : 1))
            }
            return F.bind(g.p[x], ((x - g.body) / Garment.ring) % g.along > 5 ? 2 : 0)
        }
        var used: [UInt32: Int] = [:]
        for r in raw {
            for j in 0..<4 where r.1 >> (8 * UInt32(j)) & 255 > 0 {
                let b = r.0 >> (8 * UInt32(j)) & 255
                if used[b] == nil { used[b] = used.count }
            }
        }
        let B = used.count, ids = used.sorted { $0.value < $1.value }.map(\.key)
        var W = [Float](repeating: 0, count: raw.count * B)
        for (i, r) in raw.enumerated() {
            for j in 0..<4 {
                let x = r.1 >> (8 * UInt32(j)) & 255
                if x > 0 { W[i * B + used[r.0 >> (8 * UInt32(j)) & 255]!] += Float(x) / 255 }
            }
        }
        var near = Array(repeating: [Int](), count: raw.count)
        func add(_ a: Int, _ b: Int) {
            if a != b {
                near[a].append(b)
                near[b].append(a)
            }
        }
        for i in 0...g.rows {
            for j in 0..<g.width {
                if j + 1 < g.width || g.wrap { add(g.at(i, j), g.at(i, j + 1)) }
                if i < g.rows { add(g.at(i, j), g.at(i + 1, j)) }
            }
        }
        for s in 0..<g.loops.count {
            for k in 1...g.along {
                for m in 0..<Garment.ring {
                    add(g.arm(s, k, m), g.arm(s, k, m + 1))
                    add(g.arm(s, k - 1, m), g.arm(s, k, m))
                }
            }
        }
        for q in g.holes { for i in (g.cap + 1)..<g.pit { for j in (q.from + 1)..<q.to { near[g.at(i, j)] = [] } } }
        for _ in 0..<5 {
            let q = W
            W.withUnsafeMutableBufferPointer { W in
                q.withUnsafeBufferPointer { q in
                    for i in raw.indices where near[i].count > 1 {
                        let c = 0.6 / Float(near[i].count)
                        for b in 0..<B {
                            var t: Float = 0
                            for n in near[i] { t += q[n * B + b] }
                            W[i * B + b] = q[i * B + b] * 0.4 + t * c
                        }
                    }
                }
            }
        }
        // under the arm the change from sleeve to trunk takes a hand's width, or a raised arm folds it into a corner
        var
            ring = Set(
                g.loops.flatMap { l in
                    let m = l.map { g.p[$0].y }.min()!
                    return l.filter { g.p[$0].y < m + 0.05 }
                }), pits = ring
        for _ in 0..<4 {
            ring = Set(ring.flatMap { near[$0] }).subtracting(pits)
            pits.formUnion(ring)
        }
        let soft = pits.filter { near[$0].count > 1 }.sorted()
        for _ in 0..<14 {
            let q = W
            W.withUnsafeMutableBufferPointer { W in
                q.withUnsafeBufferPointer { q in
                    for i in soft {
                        let c = 0.7 / Float(near[i].count)
                        for b in 0..<B {
                            var t: Float = 0
                            for n in near[i] { t += q[n * B + b] }
                            W[i * B + b] = q[i * B + b] * 0.3 + t * c
                        }
                    }
                }
            }
        }
        // a sleeve is sewn to the back: beside the armhole the cloth behind the arm and below it follows an arm only in part. Wholly, elbows held out or back puffed the shoulders up like cushions. Knitted things stretch along with the arm
        if g.o.kind == .jacket || g.o.kind == .coat, let chest = used[UInt32(f.k.at("Spine2"))] {
            for (s, name) in ["L UpperArm", "R UpperArm"].enumerated() {
                guard let u = used[UInt32(f.k.at(name))] else { continue }
                for l in g.loops {
                    let c = l.map { g.p[$0] }.reduce(V3(0, 0, 0), +) / Float(l.count)
                    if (c.x > 0) != (s == 0) { continue }
                    let top = l.map { g.p[$0].y }.max()!, low = l.map { g.p[$0].y }.min()!
                    for i in raw.indices where W[i * B + u] > 0.004 {
                        let p = g.p[i], behind = smooth(0.030, -0.030, p.z - c.z), high = smooth(top - 0.005, mix(top, low, 0.45), p.y),
                            inner = smooth(0.030, -0.020, (p.x - c.x) * (s == 0 ? 1 : -1)), down = smooth(low - 0.13, low - 0.01, p.y),
                            k =
                                max(
                                    behind * 0.7 * smooth(0.030, -0.005, (p.x - c.x) * (s == 0 ? 1 : -1)),
                                    inner * smooth(top - 0.02, mix(top, low, 0.5), p.y)) * high * down * 0.52, w = W[i * B + u] * k
                        W[i * B + u] -= w
                        W[i * B + chest] += w
                    }
                }
            }
        }
        for i in raw.indices {
            var d: [UInt32: Float] = [:]
            for b in 0..<B where W[i * B + b] > 0.004 { d[ids[b]] = W[i * B + b] }
            if !d.isEmpty { raw[i] = Fit.pack(d) }
        }
        // cloth over the hips follows the pelvis, not the thighs: legs move under it
        let short = y0 >= hip - 0.13  // a hem that lies on the thighs goes half with them, or they would come through
        for i in 0..<g.body where g.p[i].y < hip + 0.10 {
            let t = f.tail(g.p[i]), u = smooth(hip + 0.10, hip + 0.02, g.p[i].y),
                on: Float = short ? 0.9 * smooth(hip + 0.06, hip - 0.04, g.p[i].y) : 0
            var d: [UInt32: Float] = [:]
            for (s, k) in [(raw[i], 1 - u), (t, u * (1 - on)), (on > 0 ? f.bind(g.p[i], 3) : t, u * on)] {
                for j in 0..<4 {
                    let x = Float(s.1 >> (8 * UInt32(j)) & 255)
                    if x > 0 { d[s.0 >> (8 * UInt32(j)) & 255, default: 0] += x * k }
                }
            }
            raw[i] = Fit.pack(d)
        }
        normals(g)
        beside(g, hip)
        g.hung = (g.p, g.n, h)
        g.p = g.p.indices.map { h.back(g.p[$0], raw[$0]) }
        g.sk = raw
        g.far = raw
        normals(g)
        if y0 < hip - 0.13 {
            hangs(g, .coat, hip + 0.015, 4)
            g.flap!.fit(f)
        }
    }
    /// cloth below `y` gets a grid of its own bones, a few columns and rows, between which the points are carried
    static func hangs(_ g: Garment, _ kind: Flap.Kind, _ y: Float, _ every: Int, rows R: Int = 5) {
        var w = g.rows - 4
        for i in 0..<(g.rows - 4) where g.p[g.at(i, g.cols / 2)].y <= y {
            w = i
            break
        }
        g.waist = w
        let K = g.cols / every + (g.wrap ? 0 : 1)
        var q = Flap(kind: kind, rows: R, cols: K, loop: g.wrap, closed: !g.wrap && g.o.open == 0)
        func row(_ r: Int) -> Int { w + Int((Float(r) / Float(R - 1) * Float(g.rows - w)).rounded()) }
        for r in 0..<R {
            for c in 0..<K {
                let x = g.at(row(r), c * every)
                q.p.append(g.p[x])
                q.sk.append(g.sk[x])
            }
        }
        g.flap = q
    }
    /// writes the numbers of a flap's bones into the garment, once it is known where they start
    static func number(_ g: Garment, _ first: Int, _ every: Int) {
        guard var q = g.flap else { return }
        q.first = first
        g.flap = q
        let R = q.rows
        func row(_ r: Int) -> Int { g.waist + Int((Float(r) / Float(R - 1) * Float(g.rows - g.waist)).rounded()) }
        for i in g.waist...g.rows {
            var r = 0
            while r < R - 2 && row(r + 1) <= i { r += 1 }
            let u = clampf(Float(i - row(r)) / Float(row(r + 1) - row(r)), 0, 1)
            for j in 0..<g.width {
                let c = j / every, v = Float(j % every) / Float(every)
                func b(_ r: Int, _ c: Int) -> UInt32 { UInt32(first + r * q.cols + (q.loop ? c % q.cols : min(c, q.cols - 1))) }
                var d: [UInt32: Float] = [:]
                for (k, x) in [
                    (b(r, c), (1 - u) * (1 - v)), (b(r, c + 1), (1 - u) * v), (b(r + 1, c), u * (1 - v)), (b(r + 1, c + 1), u * v)
                ] where x > 0 { d[k, default: 0] += x }
                g.sk[g.at(i, j)] = Fit.pack(d)
            }
        }
    }
}

extension Wardrobe {
    /// everything sewn for one person, before it is drawn at three distances
    struct Dressed {
        // under: what a strap lies on
        var top: Garment?, skirt: Garment?, apron: Garment?, fit: Fit, flaps: [Flap] = [], under: Garment?
        let sewn = Sewn()
        init(_ w: Persona, _ k: Cast.Skel, _ f: Fit, _ p: [V3], _ b: Cast.Base) {
            fit = f
            var r = RNG(Hair.seed(w.name) &+ 991)
            let ph = r.f() * 100, over = w.outfit.first { $0.over }
            if let o = over {
                let g = sew(o, w, k, f, Hang(p, b, k), ph)
                let cut = Folds.cut(o), who = Folds.side(w)
                for i in g.p.indices { g.p[i] += g.n[i] * (0.0036 + Folds.stand(g.p[i], leg: false, male: !w.female, cut: cut, who: who)) }
                top = g
                fit = Fit(f, over: g)
                sewn.pockets = pockets(g, f.hipY, pouch: w.outfit.contains { $0.kind == .hood })
            }
            if let o = w.outfit.first(where: { $0.kind == .skirt }) { skirt = gored(o, over, f, ph) }
            if let o = w.outfit.first(where: { $0.kind == .apron }) { apron = tied(o, w, fit, ph) }
            under = top
            if top == nil && w.outfit.contains(where: { [.pack, .tote, .cross].contains($0.kind) }) {
                under = sew(Wear(kind: .knit, weave: 10, len: 0.3), w, k, f, Hang(p, b, k), ph)
            }
            for g in [top, skirt, under, apron] { if let g = g { g.zc = (0...g.rows).map { i in f.zc(g.p[g.at(i, 0)].y) } } }
            var next = k.pos.count
            for g in [top, skirt, apron] {
                if let g = g, g.flap != nil {
                    number(g, next, g.cols / 16 * (g.o.kind == .skirt ? 1 : 1))
                    next += g.flap!.p.count
                    flaps.append(g.flap!)
                }
            }
        }
    }
    /// a skirt of eight gores: narrow at the waist, wider towards the hem, hung up by its waistband
    static func gored(_ o: Wear, _ over: Wear?, _ f: Fit, _ ph: Float) -> Garment {
        let y1 = f.hipY + 0.105, y0 = mix(f.hipY - 0.28, 0.22, o.len), rows = max(3, Int(((y1 - y0) / 0.019 / 4).rounded(.up))) * 4,
            g = Garment(o, rows: rows, wrap: true, along: 0, cap: 0, pit: 0), C = g.cols,
            flare: Float = 0.018 + 0.115 * o.open + 0.03 * o.len
        g.p = Array(repeating: V3(0, 0, 0), count: g.body)
        g.uv = Array(repeating: V2(0, 0), count: g.body)
        var hang = [Float](repeating: 0, count: C)
        for i in 0...rows {
            let t = Float(i) / Float(rows), y = mix(y1, y0, t)
            for j in 0..<C {
                let a = Float(j) / Float(C) * 2 * .pi + .pi
                var R = f.out(y, a) + 0.006
                if t > 0.1 { R = max(R, hang[j] - (o.open == 0 ? 0.0017 : 0)) }
                hang[j] = R
                let wide: Float = flare * pow(max(t - 0.08, 0), 1.15), wavy: Float = o.open * 0.010 * t * sin(a * 9 + ph)
                R += wide + wavy
                g.p[g.at(i, j)] = V3(sin(a) * R, y, f.zc(y) + cos(a) * R)
            }
        }
        // every gore has its own straight grain: the pattern keeps its size, and meets the next one at a seam
        for i in 0...rows {
            var c: Float = 0
            for j in 0..<C { c += simd_distance(g.p[g.at(i, j)], g.p[g.at(i, j + 1)]) }
            for j in 0..<C {
                let q = Float(j / 8), e: Float = (Float(j % 8) - 4) / Float(C) * c, y: Float = mix(y1, y0, Float(i) / Float(rows))
                g.uv[g.at(i, j)] = V2(q * 0.61 + e, y)
            }
        }
        let trunk = Around(top: f.neckY) { p in
            let z = f.zc(p.y), a = atan2(p.x, p.z - z), m = simd_length(V2(p.x, p.z - z)), r = f.out(p.y, a),
                s = (f.out(p.y + 0.012, a) - f.out(p.y - 0.012, a)) / 0.024
            return (m - r) / sqrt(1 + min(s * s, 40))
        }
        let m = Loom(g.p)
        for i in 0...rows {
            for j in 0..<C {
                let a = g.at(i, j)
                m.tie(a, g.at(i, j + 1), i < 3 ? 1 : 1.02, 0.9)
                m.tie(a, g.at(i, j + 2), 1.02, 0.10)
                if i < rows {
                    m.tie(a, g.at(i + 1, j), 1, 0.95)
                    m.tie(a, g.at(i + 1, j + 1), 1.01, 0.2)
                    m.tie(g.at(i + 1, j), g.at(i, j + 1), 1.01, 0.2)
                }
                if i + 2 <= rows { m.tie(a, g.at(i + 2, j), 1, 0.10) }
            }
        }
        for j in 0..<C {
            m.w[j] = 0
            m.w[C + j] = 0
        }
        var rnd = RNG(UInt64(abs(Int(ph * 900))) &+ 5)
        for i in m.p.indices where m.w[i] > 0 { m.p[i] += V3(rnd.r(-1, 1), 0, rnd.r(-1, 1)) * 0.002 }
        for (n, d, r) in [(150, Float(0.97), Float(0.15)), (24, 0.6, 0.4)] {
            m.fall(n, 3, damp: d, rub: r) { _, p in
                let e = trunk.at(p)
                return (0.006 - e.0, e.1)
            }
        }
        g.p = m.p
        settle(g, 0.25)
        g.far = g.p.map { f.tail($0) }
        for i in 0..<g.width * 3 { g.far[i] = f.bind(g.p[i], 1) }
        g.sk = g.far
        hangs(g, .skirt, f.hipY + 0.035, 4)
        g.flap!.fit(f)
        return g
    }

    /// draws a sewn garment at one distance: the cloth, its turned edges, its inside, and what is sewn onto it
    static func show(_ g: Garment, _ w: Persona, _ l: Int, _ s: inout Cast.Soup, _ f: Fit, _ on: Fit, _ ph: Float) {
        s.trace?.mark(s.v.count, "show")
        s.cut = Folds.cut(g.o)
        defer { s.cut = 0 }
        let o = g.o, st = 1 << l, C = g.cols, knit = o.kind == .knit, coat = o.kind == .coat, skirt = o.kind == .skirt,
            open = o.open > 0 && !skirt, rib = knit || (o.kind == .jacket && o.weave != 5 && o.weave != 1),
            denim = o.kind == .jacket && o.weave == 1, band = rib ? 4 : 0, sk = l == 2 ? g.far : g.sk,
            dark: V3 = o.col * 0.45 + V3(0.012, 0.012, 0.012)
        if let trace = s.trace, open {
            trace.edges = [C, 0].map { j in
                stride(from: 0, through: g.rows, by: st).map { g.p[g.at($0, j)] }
            }
        }
        var id: [Int: UInt32] = [:]
        func put(_ i: Int, _ u: V2, _ group: Int, _ key: Int) -> UInt32 {
            let k = key << 2 | group
            if let x = id[k] { return x }
            let x = s.add(
                g.p[i], g.n[i], u, col: group == 1 ? o.col * 0.92 : o.col, ao: g.ao[i], mat: M.cloth.rawValue, kind: .made,
                sub: group == 1 ? 2 : o.weave, sk: sk[i])
            id[k] = x
            return x
        }
        func quad(_ a: UInt32, _ b: UInt32, _ c: UInt32, _ d: UInt32) { s.o += [a, c, b, b, c, d] }
        let du: Float = skirt ? 0 : g.uv[g.at(g.rows, 1)].x - g.uv[g.at(g.rows, 0)].x
        for i in stride(from: 0, to: g.rows, by: st) {
            let grp = band > 0 && i >= g.rows - band ? 1 : 0
            for j in stride(from: 0, to: C, by: st) where !g.gone(i, j) {
                var v: [UInt32] = []
                for (a, b) in [(i, j), (i, j + st), (i + st, j), (i + st, j + st)] {
                    let x = g.at(a, b), last = (g.wrap && b >= C) || (skirt && b % 8 == 0 && b > j)
                    var u = g.uv[x]
                    if last {
                        if skirt {
                            let gore = Float(j / 8) * 0.61, x0 = g.uv[g.at(a, j / 8 * 8)].x
                            u = V2(2 * gore - x0, u.y)
                        } else {
                            u.x = g.uv[g.at(a, C - 1)].x + du
                        }
                    }
                    v.append(put(x, u, grp, last ? x + g.p.count : x))
                }
                quad(v[0], v[1], v[2], v[3])
            }
        }
        for e in 0..<g.loops.count {
            for k in stride(from: 0, to: g.along, by: st) {
                let grp = rib && k >= g.along - 4 ? 1 : 0
                for m in stride(from: 0, to: Garment.ring, by: st) {
                    var v: [UInt32] = []
                    for (a, b) in [(k, m), (k, m + st), (k + st, m), (k + st, m + st)] {
                        let x = g.arm(e, a, b), last = b >= Garment.ring
                        let u = V2(Float(b) / Float(Garment.ring) * 0.40 + Float(e) * 0.7, 1.3 - Float(a) * 0.0143)
                        v.append(put(x, u, grp, (last ? x + g.p.count : x) + (a == 0 ? g.p.count * 2 : 0)))
                    }
                    quad(v[0], v[1], v[2], v[3])
                }
            }
        }
        // edges are turned in: a rounded rim a few millimetres thick and a strip of the inside
        if l < 2 {
            let th: Float = o.kind == .puffer ? 0.010 : (knit ? 0.0055 : (coat ? 0.0055 : 0.0042))
            func turned(_ e: [Int], _ inn: [Int], _ flip: Bool, loop: Bool) {
                var t = Sheet(rows: 5, cols: e.count, loop: loop), like: [V3] = []
                for r in 0..<5 {
                    for (c, x) in e.enumerated() {
                        let n = g.n[x], d = simd_normalize(g.p[x] - g.p[inn[c]])
                        let a: V3 = g.p[x], y = inn[c], over: V3 = a + d * (th * 0.42)
                        var q: V3 = a
                        if r == 1 {
                            q = over - n * (th * 0.25)
                        } else if r == 2 {
                            q = over - n * (th * 0.75)
                        } else if r == 3 {
                            q = a - n * th
                        } else if r == 4 {
                            q = g.p[y] - g.n[y] * (th + 0.0015)
                        }
                        t.p.append(q)
                        t.uv.append(V2(Float(c) * 0.0157, Float(r) * 0.003))
                        t.ao.append(r == 0 ? g.ao[x] : [Float(1), 0.95, 0.8, 0.55, 0.30][r])
                        t.sk.append(sk[r == 4 ? inn[c] : x])
                        like.append(r < 2 ? n : (r > 2 ? -n : V3(0, 0, 0)))
                    }
                }
                emit(t, l, &s, col: r5(o), weave: rib && loop ? 2 : o.weave, like: like)
            }
            func r5(_ o: Wear) -> V3 { o.col * 0.92 }
            let hemRow = (0..<g.width).map { g.at(g.rows, $0) }, hemIn = (0..<g.width).map { g.at(g.rows - 2, $0) }
            turned(hemRow, hemIn, false, loop: g.wrap)
            for e in 0..<g.loops.count {
                turned(
                    (0..<Garment.ring).map { g.arm(e, g.along, $0) }, (0..<Garment.ring).map { g.arm(e, g.along - 2, $0) }, false,
                    loop: true)
            }
            if !g.wrap {
                let r = Array(0...g.rows)
                if open || coat || o.kind == .puffer || o.kind == .jacket {
                    turned(r.map { g.at($0, 0) }, r.map { g.at($0, 2) }, false, loop: false)
                    turned(r.map { g.at($0, C) }, r.map { g.at($0, C - 2) }, true, loop: false)
                }
            }
        }
        // the lining, seen where the front stands open
        // a closed one is lined inside the neck only: a turned head shows the inside of the collar
        let whole = open || (coat && l < 2)
        if whole || (l < 2 && !skirt) {
            let q = max(2, st), R = whole ? g.rows : min((g.cap + 4) / q * q, g.rows)
            var t = Sheet(rows: R / q + 1, cols: C / q + 1, loop: false)
            // it lies deeper over the shoulder blades, where the cloth folds as an arm comes forward
            func deep(_ i: Int, _ j: Int) -> V3 {
                let x = g.at(i, j), a = g.p[x]
                if i == 0 {
                    let m = simd_normalize(V3(g.n[x].x, 0, g.n[x].z) + V3(a.x, 0, a.z - f.zc(f.neckY)) * 4)
                    return m * (rib || o.kind == .puffer ? 0.008 : 0.003) - V3(0, 0.005, 0)
                } /* it begins inside the collar */
                if a.z > 0 || i > g.pit + 14 { return g.n[x] * 0.0095 }
                var c: Float = 0
                for h in g.holes {
                    let a = Float(h.from - j), b = Float(j - h.to)
                    c = max(c, 1 - smooth(9, 17, max(a, b)))
                }
                c *= smooth(Float(g.cap) - 7, Float(g.cap) - 3, Float(i)) * smooth(0, 0.03, -a.z)
                return mix3(g.n[x], simd_normalize(V3(a.x * 0.5, 0, -0.12)), c) * (0.0095 + 0.0135 * c)
            }
            for i in stride(from: 0, through: R, by: q) {
                for j in stride(from: 0, through: C, by: q) {
                    let x = g.at(i, j)
                    t.p.append(g.p[x] - deep(i, j))
                    t.uv.append(g.uv[x])
                    t.ao.append(0.42)
                    t.sk.append(sk[x])
                }
            }
            s.trace?.mark(s.v.count, "lined")
            lined(t, g, q, &s, dark)
        }
        if skirt { return }
        let ring: [[V3]] = (0...g.rows).map { i in (0..<g.width).map { g.p[g.at(i, $0)] } }, neck = f.neckY, hip = f.hipY
        if coat || (o.kind == .jacket && o.open > 0 && o.weave == 5) {
            lapel(o, l, &s, on, ring, g.rows + 1, C, neck - (coat ? 0.24 : 0.20))
        }
        if !w.outfit.contains(where: { $0.kind == .scarf }) { collar(g, l, &s, f) }
        if l > 0 { return }
        // MARK: what is sewn on
        /// a line of stitches along points of the grid
        let broad: Float = denim ? 0.0055 : 0.0017
        func seam(_ c: [(Float, Float)], _ width: Float? = nil, lift: Float = 0.0007, shade: Float = 1) {
            if c.count < 2 { return }
            let wide = width ?? broad
            var t = Sheet(rows: c.count, cols: 3, loop: false)
            let q = c.map { g.spot($0.0, $0.1) }
            var L: Float = 0, like: [V3] = []
            for i in q.indices {
                let d = simd_normalize(q[min(i + 1, q.count - 1)].p - q[max(i - 1, 0)].p), x = simd_normalize(simd_cross(d, q[i].n))
                if i > 0 { L += simd_distance(q[i].p, q[i - 1].p) }
                for m in 0..<3 {
                    let v = Float(m) - 1
                    t.p.append(q[i].p + x * (v * wide) + q[i].n * (lift + 0.0004 * (1 - abs(v))))
                    t.uv.append(V2(v * wide, L))
                    t.ao.append(g.ao[q[i].k])
                    t.sk.append(g.sk[q[i].k])
                    like.append(q[i].n)
                }
            }
            emit(t, 0, &s, col: o.col * shade, weave: o.weave == 8 ? 15 : 14, like: like)
        }
        func down(_ j: Float, _ a: Float, _ b: Float) -> [(Float, Float)] { stride(from: a, through: b, by: 1).map { ($0, j) } }
        func across(_ i: Float, _ a: Float, _ b: Float) -> [(Float, Float)] { stride(from: a, through: b, by: 1).map { (i, $0) } }
        /// a piece of the same cloth laid on: a pocket, a flap, a tab. `sag` lets the lower edge stand off
        func patch(
            _ i0: Float, _ i1: Float, _ j0: Float, _ j1: Float, _ thick: Float, shade: Float = 1, sag: Float = 0, point: Float = 0,
            stitch: Bool = true
        ) {
            let R = 9, K = 8
            var t = Sheet(rows: R, cols: K, loop: false), like: [V3] = []
            for r in 0..<R {
                for c in 0..<K {
                    let u = Float(r) / Float(R - 1), v = Float(c) / Float(K - 1), rim = r == 0 || c == 0 || r == R - 1 || c == K - 1,
                        ui = r == 0 ? 0 : (r == 1 ? 0.03 : (r == R - 2 ? 0.97 : (r == R - 1 ? 1 : u))),
                        vi = c == 0 ? 0 : (c == 1 ? 0.04 : (c == K - 2 ? 0.96 : (c == K - 1 ? 1 : v)))
                    let q = g.spot(mix(i0, i1 + point * (1 - abs(vi * 2 - 1)), ui), mix(j0, j1, vi))
                    t.p.append(q.p + q.n * (rim ? 0.0002 : thick + sag * ui * ui))
                    t.uv.append(V2(vi * (j1 - j0) * 0.0157, -ui * (i1 - i0) * 0.0148) + V2(0.31, 0.77))
                    t.ao.append(rim ? 0.55 : 1)
                    t.sk.append(g.sk[q.k])
                    like.append(q.n)
                }
            }
            emit(t, 0, &s, col: o.col * shade, weave: o.weave, like: like)
            if stitch {
                var c: [(Float, Float)] = []
                let a = i0 + 0.35, b = i1 - 0.35, x = j0 + 0.35, y = j1 - 0.35
                for q in 0...5 { c.append((mix(a, b, Float(q) / 5), x)) }
                for q in 1...4 { c.append((b, mix(x, y, Float(q) / 4))) }
                for q in 1...5 { c.append((mix(b, a, Float(q) / 5), y)) }
                seam(c, 0.0035, lift: thick + sag * 0.6 + 0.0007, shade: shade)
            }
        }
        func button(_ i: Float, _ j: Float, _ r: Float, _ c: V3, metal: Bool, lift: Float = 0.003) {
            let q = g.spot(i, j)
            emit(
                blob(q.p + q.n * lift, V3(r, r, r * 0.30), n: 2.2, seg: 12, rot: simd_quatf(from: V3(0, 0, 1), to: q.n), sk: g.sk[q.k]), 0,
                &s, col: c, weave: metal ? 1 : 0, kind: .hard)
        }
        let R = Float(g.rows), P = Float(g.pit), E = Float(C)
        let front = open ? Float(0) : 0
        if !knit {
            for e in 0..<2 {
                let l0 = g.loops[e]
                var t = Sheet(rows: Garment.ring + 1, cols: 3, loop: false), like: [V3] = []
                var L: Float = 0
                for q in 0...Garment.ring {
                    let a = l0[q % Garment.ring], b = g.arm(e, 1, q), c = l0[(q + 1) % Garment.ring], d = simd_normalize(g.p[c] - g.p[a]),
                        x = simd_normalize(simd_cross(d, g.n[a]))
                    _ = b
                    for m in 0..<3 {
                        let v = Float(m) - 1
                        t.p.append(g.p[a] + x * (v * broad) + g.n[a] * 0.0009)
                        t.uv.append(V2(v * broad, L))
                        t.ao.append(g.ao[a])
                        t.sk.append(g.sk[a])
                        like.append(g.n[a])
                    }
                    L += simd_distance(g.p[a], g.p[c])
                }
                emit(t, 0, &s, col: o.col, weave: o.weave == 8 ? 15 : 14, like: like)
                // the seam along the arm, inside
                var u = Sheet(rows: g.along + 1, cols: 3, loop: false)
                L = 0
                like = []
                for k in 0...g.along {
                    let a = g.arm(e, k, 24), n = g.n[a],
                        d = simd_normalize(g.p[g.arm(e, min(k + 1, g.along), 24)] - g.p[g.arm(e, max(k - 1, 0), 24)]),
                        x = simd_normalize(simd_cross(d, n))
                    if k > 0 { L += simd_distance(g.p[a], g.p[g.arm(e, k - 1, 24)]) }
                    for m in 0..<3 {
                        let v = Float(m) - 1
                        u.p.append(g.p[a] + x * (v * broad) + n * 0.0009)
                        u.uv.append(V2(v * broad, L))
                        u.ao.append(g.ao[a])
                        u.sk.append(g.sk[a])
                        like.append(n)
                    }
                }
                emit(u, 0, &s, col: o.col, weave: o.weave == 8 ? 15 : 14, like: like)
            }
            for j in [Float(16), 48] {
                seam(down(j, 0, 8))
                if o.kind != .puffer { seam(down(j, P, R)) }
            }
        }
        switch o.kind {
        case .coat:
            seam(down(32, 0, R))
            seam(across(R - 2, front, E), shade: 0.98)
            for (a, b) in [(Float(8.5), Float(13.5)), (50.5, 55.5)] {
                let i = g.row(hip + 0.030, Int(a))
                patch(i, i + 10, a, b, 0.0034)
                patch(i - 0.6, i + 2.9, a - 0.25, b + 0.25, 0.0068, sag: 0.004, stitch: true)
            }
            seam(down(1.6, 14, R - 1), 0.0035)
            seam(down(E - 1.6, 14, R - 1), 0.0035)
        case .jacket where denim:
            let y = Float(g.cap) + 4.5
            seam(across(y, 1, 11.6))
            seam(across(y, 52.4, E - 1))
            seam(across(y - 1, 20.4, 43.6))
            for j in [Float(4.6), 9.8, E - 9.8, E - 4.6] { seam(down(j, y, R - 3)) }
            for j in [Float(26), 38] { seam(down(j, y - 1, R - 3)) }
            seam(across(R - 3, 0, E))
            seam(across(R - 0.6, 0, E), 0.0035)
            for (a, b) in [(Float(4.7), Float(9.7)), (E - 9.7, E - 4.7)] {
                patch(y + 0.3, y + 3.0, a, b, 0.0034, sag: 0.0015, point: 0.9)
                button(y + 3.1, (a + b) / 2, 0.0075, V3(0.35, 0.22, 0.10), metal: true, lift: 0.0065)
            }
            for j in [Float(2.2), E - 2.2] { seam(down(j, 3, R - 1), 0.0035) }
            for e in 0..<2 { cuff(e) }
            welts(0.0060)
        case .jacket:
            if o.weave == 5 {
                for c in openings(g, hip, pouch: false) { zipper(c) }
                seam(across(Float(g.cap) + 3, 20.4, 43.6))
                seam(down(32, Float(g.cap) + 3, R))
            } else {
                welts(0.0065)
            }
            seam(across(R - Float(band), 0, E))
        case .knit:
            if w.outfit.contains(where: { $0.kind == .hood }) {
                let i = g.row(hip + 0.150, 32)
                patch(i, min(i + 9.5, R - 4.2), 24.5, 39.5, 0.0028, stitch: true)
            } else {
                seam(across(R - 4, 0, E), 0.003, shade: 0.9)
            }
        default: for c in openings(g, hip, pouch: false) { zipper(c) }
        }
        func welts(_ wide: Float) { for c in openings(g, hip, pouch: false) { seam(c, wide, lift: 0.0022, shade: 0.75) } }
        /// a zip along a line of the grid: tape and teeth
        func zipper(_ c: [(Float, Float)]) {
            seam(c, 0.007, lift: 0.0014, shade: 0.6)
            var t: [V3] = [], n: [V3] = [], k = 0
            for q in c {
                let x = g.spot(q.0, q.1)
                t.append(x.p + x.n * 0.0030)
                n.append(x.n)
                k = x.k
            }
            emit(
                tube(t, n, { _ in 0.0022 }, { _ in 0.0014 }, 6, sk: { _ in g.sk[k] }), 0, &s, col: V3(0.42, 0.42, 0.43), weave: 1,
                kind: .hard)
        }
        func cuff(_ e: Int) {
            var t = Sheet(rows: Garment.ring + 1, cols: 3, loop: false), like: [V3] = []
            for q in 0...Garment.ring {
                let a = g.arm(e, g.along - 3, q), b = g.arm(e, g.along - 2, q), d = simd_normalize(g.p[b] - g.p[a])
                for m in 0..<3 {
                    let v = Float(m) - 1
                    t.p.append(g.p[a] + d * (v * 0.0045) + g.n[a] * 0.0010)
                    t.uv.append(V2(v * 0.0045, Float(q) * 0.006))
                    t.ao.append(1)
                    t.sk.append(g.sk[a])
                    like.append(g.n[a])
                }
            }
            emit(t, 0, &s, col: o.col, weave: o.weave == 8 ? 15 : 14, like: like)
        }
        // closing: a zip down the middle, or buttons on a strip
        if !g.wrap {
            if o.kind == .puffer || (o.kind == .jacket && o.weave != 1) {
                if !open {
                    zipper(down(E - 0.45, 5, R))
                } else {
                    for j in [Float(0.25), E - 0.25] { seam(down(j, 4, R), 0.004, lift: 0.0018, shade: 0.55) }
                }
            } else {
                let step: Float = coat ? 0.115 : 0.085
                var y = neck - (coat ? 0.25 : 0.10)
                let col = denim ? V3(0.35, 0.22, 0.10) : o.col * 0.35 + V3(0.01, 0.01, 0.01)
                while y > max(g.p[g.at(g.rows, 0)].y + 0.05, hip - 0.12) {
                    button(g.row(y, 1), open ? 1.1 : E - 1.3, coat ? 0.0105 : 0.0085, col, metal: denim)
                    y -= step
                }
            }
        }
    }
    /// the inside of a garment, facing the body
    private static func lined(_ t: Sheet, _ g: Garment, _ q: Int, _ s: inout Cast.Soup, _ col: V3) {
        var id: [UInt32] = []
        for i in t.p.indices {
            let x = g.at(i / t.cols * q, i % t.cols * q)
            id.append(s.add(t.p[i], -g.n[x], t.uv[i], col: col, ao: t.ao[i], mat: M.cloth.rawValue, kind: .made, sub: 10, sk: t.sk[i]))
        }
        // none on the shoulders and under the arms: cloth folds there, nobody can look in, and the lining would come out through the folds
        func pit(_ i: Int, _ j: Int) -> Bool { i > 3 && i < g.pit + 14 && g.holes.contains { j + q > $0.from - 4 && j < $0.to + 4 } }
        for i in 0..<(t.rows - 1) {
            for j in 0..<(t.cols - 1) where !g.gone(i * q, j * q) && !pit(i * q, j * q) {
                let a = id[i * t.cols + j], b = id[i * t.cols + j + 1], c = id[(i + 1) * t.cols + j], d = id[(i + 1) * t.cols + j + 1]
                s.o += [a, b, c, b, d, c]
            }
        }
    }
}

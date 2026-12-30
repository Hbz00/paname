import simd
import Foundation

/// Where the neck of the head meets the neck of the body. Both come from different people, so one stood out from under the other with a torn edge across the throat.
extension Cast {
    /// one skin as seen from the axis of the neck: radius, normal and bones for every height and direction
    private struct Bark {
        static let A = 72, dy: Float = 0.004, rows = 72
        var r = [Float](repeating: 0, count: A * rows), n = [V3](repeating: .zero, count: A * rows),
            i = [Int32](repeating: -1, count: A * rows)
        func at(_ y: Float, _ a: Float) -> (r: Float, n: V3, i: Int32)? {
            let k = Int(y / Bark.dy)
            if k < 0 || k >= Bark.rows { return nil }
            let g = (Int((a / (2 * .pi) + 0.5) * Float(Bark.A)) + Bark.A) % Bark.A
            var best: (Float, Int)?
            for dk in -1...1 {
                for dg in -1...1 {
                    let q = k + dk
                    if q < 0 || q >= Bark.rows { continue }
                    let x = q * Bark.A + (g + dg + Bark.A) % Bark.A
                    if r[x] > 0 {
                        let e = Float(abs(dk) + abs(dg))
                        if best == nil || e < best!.0 { best = (e, x) }
                    }
                }
            }
            guard let b = best else { return nil }
            var s: Float = 0, w: Float = 0, m = V3.zero
            for dk in -1...1 {
                for dg in -1...1 {
                    let q = k + dk
                    if q < 0 || q >= Bark.rows { continue }
                    let x = q * Bark.A + (g + dg + Bark.A) % Bark.A
                    if r[x] > 0 {
                        let f: Float = dk == 0 && dg == 0 ? 2 : 1
                        s += r[x] * f
                        w += f
                        m += n[x] * f
                    }
                }
            }
            return (s / w, simd_normalize(m + V3(0, 1e-6, 0)), i[b.1])
        }
    }
    /// near the lower edge of the head's skin both skins become one: the head's follows the body's and dives under it, the body's stays under the head's above that line. Bones too, or they part when the head turns
    static func meet(_ o: inout Soup, _ neck: V3, _ round: Bool = false) {
        let low = neck.y - 0.17, head = Kind.face.rawValue << 4, body = Kind.hand.rawValue << 4 | 2, A = Bark.A
        var H = Bark(), B = Bark()
        if !o.v.contains(where: { $0.aux >> 24 == body }) { return }
        func at(_ i: UInt32) -> V3 {
            let v = o.v[Int(i)]
            return V3(v.px, v.py, v.pz)
        }
        for t in stride(from: 0, to: o.o.count, by: 3) {
            let q = [o.o[t], o.o[t + 1], o.o[t + 2]], kind = o.v[Int(q[0])].aux >> 24
            if kind != head && kind != body { continue }
            let p = q.map(at)
            if min(p[0].y, p[1].y, p[2].y) > neck.y + 0.10 || max(p[0].y, p[1].y, p[2].y) < low { continue }
            let nn = q.map { Geo.normal(o.v[Int($0)].n) },
                n = min(Int(max(simd_distance(p[0], p[1]), simd_distance(p[1], p[2]), simd_distance(p[2], p[0])) / 0.0025) + 1, 30)
            for i in 0...n {
                for j in 0...(n - i) {
                    let u = Float(i) / Float(n), v = Float(j) / Float(n), x = p[0] * (1 - u - v) + p[1] * u + p[2] * v,
                        k = Int((x.y - low) / Bark.dy), m = simd_length(V2(x.x, x.z - neck.z))
                    if k < 0 || k >= Bark.rows || m > 0.17 { continue }
                    let g = Int((atan2(x.x, x.z - neck.z) / (2 * .pi) + 0.5) * Float(A)) % A, e = k * A + g,
                        near = Int32(q[u > 0.5 ? 1 : (v > 0.5 ? 2 : 0)])
                    if kind == head {
                        if m > H.r[e] {
                            H.r[e] = m
                            H.n[e] = nn[0] * (1 - u - v) + nn[1] * u + nn[2] * v
                            H.i[e] = near
                        }
                    } else if m > B.r[e] {
                        B.r[e] = m
                        B.n[e] = nn[0] * (1 - u - v) + nn[1] * u + nn[2] * v
                        B.i[e] = near
                    }
                }
            }
        }
        // for every direction the height at which one takes over from the other: a little above the end of the head's skin, below the end of the body's
        var line = [Float](repeating: -1, count: A)
        for g in 0..<A {
            let h = (0..<Bark.rows).first { H.r[$0 * A + g] > 0 }, b = (0..<Bark.rows).last { B.r[$0 * A + g] > 0 }
            if let h, let b, b > h + 1 { line[g] = min(Float(h) * Bark.dy + 0.014, Float(b) * Bark.dy - 0.005) }
        }
        if line.allSatisfy({ $0 < 0 }) { return }
        let has = line.map { $0 >= 0 ? Float(1) : 0 }
        for g in 0..<A where line[g] < 0 {
            let near = (1..<A).lazy.flatMap { [(g + $0) % A, (g + A - $0) % A] }.first { has[$0] > 0 }!
            line[g] = line[near]
        }
        for _ in 0..<4 {
            let l = line
            for g in 0..<A { line[g] = (l[(g + A - 1) % A] + l[g] * 2 + l[(g + 1) % A]) / 4 }
        }
        func mid(_ a: Float) -> Float {
            let g = (a / (2 * .pi) + 0.5) * Float(A) - 0.5 + Float(A), i = Int(g)
            return mix(line[i % A], line[(i + 1) % A], g - Float(i))
        }
        let v0 = o.v, s0 = o.sk
        func bones(_ i: Int, _ j: Int32, _ f: Float) {
            if f < 0.01 || j < 0 { return }
            var w: [UInt32: Float] = [:]
            for (x, g) in [(i, 1 - f), (Int(j), f)] {
                for c in 0..<4 {
                    let q = Float(s0[x * 8 + 4 + c]) / 255
                    if q > 0 { w[UInt32(s0[x * 8 + c]), default: 0] += q * g }
                }
            }
            let r = Wardrobe.Fit.pack(w)
            for c in 0..<4 {
                o.sk[i * 8 + c] = UInt8(r.0 >> (8 * UInt32(c)) & 255)
                o.sk[i * 8 + 4 + c] = UInt8(r.1 >> (8 * UInt32(c)) & 255)
            }
        }
        for i in v0.indices {
            let v = v0[i], kind = v.aux >> 24
            if kind != head && kind != body || v.py < low || v.py > neck.y + 0.10 { continue }
            let z = v.pz - neck.z, m = simd_length(V2(v.px, z))
            if m > 0.16 || m < 0.01 { continue }
            let a = atan2(v.px, z), y = v.py - low, c = mid(a), fade = smooth(0.16, 0.13, m)
            var r = m, n = Geo.normal(v.n)
            if kind == head {
                let t = smooth(c + 0.045, c + 0.004, y) * fade
                if t <= 0 { continue }
                guard let b = B.at(min(y, c), a), let h = H.at(min(y, c), a) else { continue }
                r =
                    m + clampf(b.r - 0.0012 - h.r, -0.02, 0.02) * t - 0.004 * smooth(c, c - 0.010, y) * fade
                    * (round ? smooth(-0.045, -0.015, z) : 1) /* `round`: under a coat there is nothing of the body behind to dive under */
                n = simd_normalize(mix3(n, b.n, t))
                bones(i, b.i, t)
            } else {
                guard let h = H.at(y, a) else { continue }
                var on = h.r
                if let b = B.at(min(y, c), a), let h0 = H.at(min(y, c), a) {
                    on += clampf(b.r - h0.r, -0.02, 0.02) * smooth(c + 0.045, c + 0.004, y)
                }
                let t = smooth(c - 0.030, c, y) * fade
                if y > c { r = min(m, on - 0.0045 * smooth(c, c + 0.010, y)) }
                r = mix(m, r, fade)
                bones(i, h.i, t * 0.5 + 0.5 * smooth(c, c + 0.010, y) * fade)
            }
            o.v[i].px = v.px * r / m
            o.v[i].pz = neck.z + z * r / m
            o.v[i].n = Geo.packed(n)
        }
        // what of the body lies wholly under the head's skin is taken away: its big triangles came through where a slim neck widens into the shoulders
        func under(_ i: UInt32) -> Bool {
            let v = v0[Int(i)], z = v.pz - neck.z, m = simd_length(V2(v.px, z)), a = atan2(v.px, z), y = v.py - low
            if m < 0.01 || m > 0.13 || y < mid(a) + 0.012 { return false }
            guard let h = H.at(y, a) else { return false }
            return m < h.r + 0.022
        }
        var keep: [UInt32] = []
        keep.reserveCapacity(o.o.count)
        for t in stride(from: 0, to: o.o.count, by: 3) {
            let q = [o.o[t], o.o[t + 1], o.o[t + 2]]
            if v0[Int(q[0])].aux >> 24 == body, under(q[0]), under(q[1]), under(q[2]) { continue }
            keep += q
        }
        if keep.count < o.o.count { o.o = keep }
    }
    /// one of the women was scanned with long hair down her back, and where it lay her shirt has a square hole: whoever wears her shirt without a coat could be looked through. A piece of the same cloth closes it, from edge to edge and up to the neckline
    static func mend(_ o: inout Soup, _ neck: V3) {
        let cloth = Kind.cloth.rawValue << 4
        typealias End = (p: V3, n: V3, i: Int)
        func at(_ i: UInt32) -> V3 {
            let v = o.v[Int(i)]
            return V3(v.px, v.py, v.pz)
        }
        var tris: [(a: UInt32, b: UInt32, c: UInt32)] = []
        for t in stride(from: 0, to: o.o.count, by: 3) where o.v[Int(o.o[t])].aux >> 24 == cloth {
            let i = o.o[t], j = o.o[t + 1], k = o.o[t + 2]
            var m: V3 = at(i)
            m += at(j)
            m += at(k)
            m /= 3
            let n: V3 = Geo.normal(o.v[Int(i)].n)
            if m.z < neck.z, abs(m.x) < 0.24, m.y > neck.y - 0.50, n.z < 0.3 { tris.append((i, j, k)) }
        }
        var rows: [(l: End, r: End)] = [], y = neck.y - 0.26
        while y < neck.y + 0.06 {
            var l: End?, r: End?, shut = false
            for t in tris {
                let q = [t.a, t.b, t.c]
                var x0: Float = 9, x1: Float = -9
                defer { shut = shut || (x0 < 0 && x1 > 0) }
                for e in 0..<3 {
                    let i = q[e], j = q[(e + 1) % 3], a = at(i), b = at(j)
                    if (a.y > y) == (b.y > y) { continue }
                    let f = (y - a.y) / (b.y - a.y), p = a + (b - a) * f,
                        x: End = (p, simd_normalize(mix3(Geo.normal(o.v[Int(i)].n), Geo.normal(o.v[Int(j)].n), f)), Int(f < 0.5 ? i : j))
                    x0 = min(x0, p.x)
                    x1 = max(x1, p.x)
                    if p.x < 0 { if l == nil || p.x > l!.p.x { l = x } } else if r == nil || p.x < r!.p.x { r = x }
                }
            }
            if !shut, let l, let r, r.p.x - l.p.x > 0.035, r.p.x < 0.14, l.p.x > -0.14 {
                rows.append((l, r))
            } else if !rows.isEmpty {
                break
            }
            y += 0.004
        }
        if rows.count < 6 { return }
        let R = min(11, rows.count), C = 13
        var p: [V3] = [], from: [End] = [], sk: [(UInt32, UInt32)] = [], uv: [V2] = []
        func bones(_ i: Int) -> [(UInt32, Float)] { (0..<4).map { (UInt32(o.sk[i * 8 + $0]), Float(o.sk[i * 8 + 4 + $0])) } }
        for i in 0..<R {
            let along: Float = Float(i) / Float(R - 1) * Float(rows.count - 1), l: End = rows[Int(along + 0.5)].l,
                r: End = rows[Int(along + 0.5)].r, sky = V3(0, 1, 0), tl: V3 = simd_normalize(simd_cross(l.n, sky)),
                tr: V3 = simd_normalize(simd_cross(r.n, sky)), w: Float = simd_distance(l.p, r.p),
                d: Float = i == 0 ? 0.008 : i == R - 1 ? -0.004 : 0, down = V3(0, d, 0)
            var a: V3 = l.p - tl * 0.007
            a -= l.n * 0.0032
            a -= down
            var b: V3 = r.p + tr * 0.007
            b -= r.n * 0.0032
            b -= down
            for c in 0..<C {
                let s = Float(c) / Float(C - 1), s2 = s * s, s3 = s2 * s
                let h1: Float = 3 * s2 - 2 * s3, h2: Float = w * (s3 - 2 * s2 + s), h3: Float = w * (s3 - s2)
                var q: V3 = a * (1 - h1)
                q += tl * h2
                q += b * h1
                q += tr * h3
                let sag: Float = 0.003 * sin(s * .pi) * smooth(0.6, 1, Float(i) / Float(R - 1))
                q.y -= sag
                p.append(q)
                from.append(s < 0.5 ? l : r)
                var m: [UInt32: Float] = [:]
                for (b, x) in bones(l.i) where x > 0 { m[b, default: 0] += x * (1 - s) }
                for (b, x) in bones(r.i) where x > 0 { m[b, default: 0] += x * s }
                sk.append(Wardrobe.Fit.pack(m))
                // its picture is that of the shirt a hand lower
                let z = V2(q.x, q.y - 0.15)
                var best = V2(o.v[l.i].u, o.v[l.i].v), far: Float = 9
                for t in tris {
                    let a: V3 = at(t.a), b: V3 = at(t.b), c: V3 = at(t.c), A = V2(a.x, a.y)
                    let u: V2 = V2(b.x, b.y) - A, v: V2 = V2(c.x, c.y) - A, e: V2 = z - A
                    let det: Float = u.x * v.y - u.y * v.x
                    if abs(det) < 1e-9 { continue }
                    let f: Float = (e.x * v.y - e.y * v.x) / det, g: Float = (u.x * e.y - u.y * e.x) / det
                    let out: Float = max(max(-f, -g), max(f + g - 1, 0))
                    if out < far {
                        far = out
                        let x = o.v[Int(t.a)], y = o.v[Int(t.b)], w = o.v[Int(t.c)]
                        let h: Float = 1 - f - g
                        best = V2(x.u, x.v) * h
                        best += V2(y.u, y.v) * f
                        best += V2(w.u, w.v) * g
                        if out == 0 { break }
                    }
                }
                uv.append(best)
            }
        }
        // not into the neck
        let head: UInt32 = Kind.face.rawValue << 4, body: UInt32 = Kind.hand.rawValue << 4 | 2
        for v in o.v {
            let kind = v.aux >> 24
            if kind == head || kind == body {
                let q = V3(v.px, v.py, v.pz)
                if q.z > neck.z || q.y < neck.y - 0.2 || q.y > neck.y + 0.06 || abs(q.x) > 0.12 { continue }
                for x in p.indices where abs(p[x].x - q.x) < 0.016 && abs(p[x].y - q.y) < 0.016 && p[x].z > q.z - 0.004 {
                    p[x].z = q.z - 0.004
                }
            }
        }
        // nor the shade of the hair that lay there when she was scanned
        for i in Set(tris.flatMap { [$0.a, $0.b, $0.c] }) {
            let q = at(i), w = smooth(0.16, 0.10, abs(q.x)) * smooth(neck.y - 0.34, neck.y - 0.24, q.y),
                a = Float(o.v[Int(i)].aux >> 16 & 255)
            o.v[Int(i)].aux = o.v[Int(i)].aux & 0xFF00FFFF | UInt32(a + (max(a, 240) - a) * w) << 16
        }
        let first = UInt32(o.v.count)
        for i in 0..<R {
            for c in 0..<C {
                let k = i * C + c, dx = p[i * C + min(c + 1, C - 1)] - p[i * C + max(c - 1, 0)],
                    dy = p[min(i + 1, R - 1) * C + c] - p[max(i - 1, 0) * C + c]
                var n = simd_cross(dy, dx)
                n = simd_length(n) > 1e-9 ? simd_normalize(n) : from[k].n
                if n.z > 0 { n = -n }
                let edge = smooth(0.25, 0, min(Float(c), Float(C - 1 - c)) / Float(C - 1))
                n = simd_normalize(mix3(n, from[k].n, edge))
                var v = o.v[from[k].i]
                (v.px, v.py, v.pz) = (p[k].x, p[k].y, p[k].z)
                v.n = Geo.packed(n)
                (v.u, v.v) = (uv[k].x, uv[k].y)
                v.aux = v.aux & 0xFF00FFFF | 255 << 16
                o.v.append(v)
                withUnsafeBytes(of: sk[k].0) { o.sk.append(contentsOf: $0) }
                withUnsafeBytes(of: sk[k].1) { o.sk.append(contentsOf: $0) }
            }
        }
        for i in 0..<(R - 1) {
            for c in 0..<(C - 1) {
                let a = first + UInt32(i * C + c), b = a + 1, d = a + UInt32(C), e = d + 1
                let k = i * C + c, n = simd_cross(p[k + C + 1] - p[k], p[k + 1] - p[k + C])
                o.o += n.z < 0 ? [a, d, b, b, d, e] : [a, b, d, b, e, d]
            }
        }
    }
}

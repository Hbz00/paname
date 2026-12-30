import Foundation
import simd

/// A car made the way a body shop would: one continuous surface, then doors, glass, lamps and arches cut out of it.
struct CarForm {
    struct P { var p: V3, n: V3 }
    struct Tri { var a: P, b: P, c: P, k: Int }
    typealias Cut = (P, P)
    static func smax(_ a: Float, _ b: Float, _ k: Float) -> Float {
        let h = max(k - abs(a - b), 0) / k
        return max(a, b) + h * h * k * 0.25
    }
    static func smin(_ a: Float, _ b: Float, _ k: Float) -> Float { -smax(-a, -b, k) }
    static func plus(_ x: Float, _ w: Float) -> Float { x > w * 6 ? x : (x < -w * 6 ? 0 : w * log(1 + exp(x / w))) }  // soft ramp
    /// what each piece of a cut-up body is
    enum K {
        static let paint = 0, drop = 1, seal = 2, glass = 3, gloss = 4, screen = 5, frit = 6, back = 7, lamp = 8, gap = 9, tail = 10,
            grille = 11, intake = 12, vent = 13, plastic = 14, strip = 15, reflector = 19, cowl = 20, bright = 21, cup = 22
    }

    // ---- cutting
    /// closed outline with rounded corners, and the signed distance to it
    static func outline(_ p: [V2], _ r: Float, _ n: Int = 5) -> [V2] {
        var o: [V2] = []
        for i in p.indices {
            let a = p[(i + p.count - 1) % p.count], b = p[i], c = p[(i + 1) % p.count],
                u = b + (a - b) * min(0.46, r / max(dist(a, b), 1e-5)), v = b + (c - b) * min(0.46, r / max(dist(c, b), 1e-5))
            for q in 0...n {
                let t = Float(q) / Float(n)
                o.append(mix2(mix2(u, b, t), mix2(b, v, t), t))
            }
        }
        return o
    }
    static func sd(_ o: [V2], _ q: V2) -> Float {
        var m: Float = 1e9, ins = false, j = o.count - 1
        for i in o.indices {
            let a = o[j], b = o[i], e = b - a, w = q - a, t = clampf(simd_dot(w, e) / max(simd_dot(e, e), 1e-12), 0, 1), d = w - e * t
            m = min(m, simd_dot(d, d))
            if (a.y > q.y) != (b.y > q.y) && q.x < (b.x - a.x) * (q.y - a.y) / (b.y - a.y) + a.x { ins.toggle() }
            j = i
        }
        return ins ? -m.squareRoot() : m.squareRoot()
    }
    /// splits every triangle of kind `from` along g = 0; the part inside becomes kind `to`. Returns the cut line
    @discardableResult static func split(
        _ s: inout [Tri], _ from: Set<Int>, _ to: Int?, near ok: (V3) -> Bool = { _ in true }, _ g: (V3) -> Float
    ) -> [Cut] {
        // in place: a body has half a million triangles, and a cut touches a few hundred
        var line: [Cut] = [], gone = false
        let mask = from.reduce(UInt64(0)) { $0 | 1 << UInt64($1) }
        for i in 0..<s.count {
            let t = s[i]
            guard t.k >= 0, mask >> UInt64(t.k) & 1 == 1, ok((t.a.p + t.b.p + t.c.p) / 3) else { continue }
            func v(_ q: P) -> Float {
                let f = g(q.p)
                return abs(f) < 6e-5 ? 0 : f
            }
            let x = v(t.a), y = v(t.b), z = v(t.c)
            if x >= 0 && y >= 0 && z >= 0 { continue }
            if x <= 0 && y <= 0 && z <= 0 {
                if let k = to { s[i].k = k }
                if x == 0 && y == 0 {
                    line.append((t.b, t.a))
                } else if y == 0 && z == 0 {
                    line.append((t.c, t.b))
                } else if z == 0 && x == 0 {
                    line.append((t.a, t.c))
                }
                continue
            }
            func cut(_ a: P, _ b: P, _ fa: Float, _ fb: Float) -> P {
                let u = fa / (fa - fb)
                return P(p: mix3(a.p, b.p, u), n: simd_normalize(mix3(a.n, b.n, u)))
            }
            // rotate so that a is alone on its side
            var (a, b, c, fa, fb, fc) = (t.a, t.b, t.c, x, y, z)
            for _ in 0..<2 {
                let sa = fa < 0, sb = fb < 0, sc = fc < 0
                if sa != sb && sa != sc && fa != 0 { break }
                (a, b, c, fa, fb, fc) = (b, c, a, fb, fc, fa)
            }
            let ina = fa < 0, kI = to ?? t.k, ab = cut(a, b, fa, fb), ac = cut(a, c, fa, fc)
            var used = false
            func put(_ a: P, _ b: P, _ c: P, _ inside: Bool) {
                if simd_length(simd_cross(b.p - a.p, c.p - a.p)) > 1e-10 {
                    let q = Tri(a: a, b: b, c: c, k: inside ? kI : t.k)
                    if used {
                        s.append(q)
                    } else {
                        s[i] = q
                        used = true
                    }
                }
            }
            // the cut line keeps the inside on its right, seen from outside
            put(a, ab, ac, ina)
            put(ab, b, c, !ina)
            put(ab, c, ac, !ina)
            if !used {
                s[i].k = -1
                gone = true
            }
            line.append(ina ? (ac, ab) : (ab, ac))
        }
        if gone { s.removeAll { $0.k < 0 } }
        return line
    }
}

extension Mesh {
    /// adds cut pieces on both sides of the car
    func pour(
        _ t: [CarForm.Tri], _ m: M, _ col: V3, sink: Float = 0, flip: Bool = false, uv: Float = 1, sides: [Float] = [1, -1],
        shade: ((V3) -> V3)? = nil
    ) {
        struct Key: Hashable { var a: SIMD3<Int32>, b: SIMD3<Int32> }
        for s in sides {
            var ids: [Key: UInt32] = [:]
            func id(_ q: CarForm.P) -> UInt32 {
                let p = q.p - q.n * sink
                let k = Key(a: SIMD3<Int32>(p * 20000, rounding: .toNearestOrEven), b: SIMD3<Int32>(q.n * 60, rounding: .toNearestOrEven))
                if let i = ids[k] { return i }
                let n = flip ? -q.n : q.n, i = add(V3(p.x * s, p.y, p.z), V3(n.x * s, n.y, n.z), V2(p.z, p.y) * uv, shade?(p) ?? col)
                ids[k] = i
                return i
            }
            for q in t {
                let a = id(q.a), b = id(q.b), c = id(q.c)
                if a == b || b == c || a == c { continue }
                if (s > 0) != flip { tri(a, b, c, m) } else { tri(a, c, b, m) }
            }
        }
    }
    /// walls standing on a cut line, going in by `d(point)`
    func wall(_ l: [CarForm.Cut], _ m: M, _ col: V3, from: Float = 0, sides: [Float] = [1, -1], _ d: (CarForm.P) -> V3) {
        for s in sides {
            for (a, b) in l {
                let da = d(a), db = d(b)
                func X(_ v: V3) -> V3 { V3(v.x * s, v.y, v.z) }
                let p = X(a.p + da * from), q = X(b.p + db * from), r = X(b.p + db), t = X(a.p + da)
                if simd_distance(p, q) < 1e-5 { continue }
                if s > 0 { quad(q, p, t, r, m, col) } else { quad(p, q, r, t, m, col) }
            }
        }
    }
}

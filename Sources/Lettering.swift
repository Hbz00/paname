import CoreText
import Foundation
import simd

/// Words cut out of sheet metal, carved or painted: real outlines instead of pictures, sharp from any distance.
enum Letters {
    /// outlines of a line of text, 1 = height of a capital, starting at x = 0 on the base line
    static func outline(_ s: String, _ font: String, spacing: Float, fine: Int) -> (glyphs: [[[V2]]], width: Float) {
        let f = CTFontCreateWithName(font as CFString, 100, nil), cap = Float(CTFontGetCapHeight(f))
        var glyphs: [[[V2]]] = []
        let line = CTLineCreateWithAttributedString(
            NSAttributedString(string: s, attributes: [kCTFontAttributeName as NSAttributedString.Key: f]))
        var extra: Float = 0, end: Float = 0
        for run in CTLineGetGlyphRuns(line) as! [CTRun] {
            let n = CTRunGetGlyphCount(run), rf = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName] as! CTFont
            var g = [CGGlyph](repeating: 0, count: n), p = [CGPoint](repeating: .zero, count: n), a = [CGSize](repeating: .zero, count: n)
            CTRunGetGlyphs(run, CFRange(), &g)
            CTRunGetPositions(run, CFRange(), &p)
            CTRunGetAdvances(run, CFRange(), &a)
            for i in 0..<n {
                let o = V2(Float(p[i].x) / cap + extra, Float(p[i].y) / cap)
                end = o.x + Float(a[i].width) / cap
                extra += spacing
                guard let path = CTFontCreatePathForGlyph(rf, g[i], nil) else { continue }
                var cur: [V2] = [], loops: [[V2]] = []
                func P(_ q: CGPoint) -> V2 { V2(Float(q.x), Float(q.y)) / cap + o }
                func close() {
                    if cur.count > 2 {
                        if dist(cur[0], cur.last!) < 1e-4 { cur.removeLast() }
                        loops.append(cur)
                    }
                    cur = []
                }
                path.applyWithBlock { e in
                    let q = e.pointee.points
                    switch e.pointee.type {
                    case .moveToPoint:
                        close()
                        cur = [P(q[0])]
                    case .addLineToPoint: cur.append(P(q[0]))
                    case .addQuadCurveToPoint:
                        let a = cur.last!, b = P(q[0]), c = P(q[1])
                        for k in 1...fine {
                            let t = Float(k) / Float(fine), u = 1 - t
                            cur.append(a * (u * u) + b * (2 * u * t) + c * (t * t))
                        }
                    case .addCurveToPoint:
                        let a = cur.last!, b = P(q[0]), c = P(q[1]), d = P(q[2])
                        for k in 1...fine {
                            let t = Float(k) / Float(fine), u = 1 - t
                            let e0 = a * (u * u * u) + b * (3 * u * u * t), e1 = c * (3 * u * t * t) + d * (t * t * t)
                            cur.append(e0 + e1)
                        }
                    default: close()
                    }
                }
                close()
                glyphs.append(loops)
            }
        }
        return (glyphs, end)
    }
    /// the inside of one letter as flat strips; a strip runs on as long as the same two edges bound it
    static func strips(_ loops: [[V2]]) -> [(V2, V2, V2, V2)] {
        var es: [(a: V2, b: V2, w: Int)] = [], out: [(V2, V2, V2, V2)] = []
        for l in loops {
            for i in l.indices {
                let a = l[i], b = l[(i + 1) % l.count]
                if abs(a.y - b.y) > 1e-5 { es.append(a.y < b.y ? (a, b, 1) : (b, a, -1)) }
            }
        }
        let ys = Array(Set(es.flatMap { [$0.a.y, $0.b.y] })).sorted()
        if ys.count < 2 { return [] }
        var open: [Int: Float] = [:], top = ys[0]
        func X(_ i: Int, _ y: Float) -> Float {
            let e = es[i]
            return e.a.x + (e.b.x - e.a.x) * (y - e.a.y) / (e.b.y - e.a.y)
        }
        func shut(_ k: Int, _ y0: Float, _ y1: Float) {
            let i = k / es.count, j = k % es.count
            out.append((V2(X(i, y0), y0), V2(X(j, y0), y0), V2(X(j, y1), y1), V2(X(i, y1), y1)))
        }
        for k in 0..<(ys.count - 1) {
            let y0 = ys[k], y1 = ys[k + 1]
            if y1 - y0 < 1e-5 { continue }
            let ym = (y0 + y1) / 2
            let c = es.indices.filter { es[$0].a.y < ym && es[$0].b.y > ym }.sorted { X($0, ym) < X($1, ym) }
            var w = 0, now: [Int: Float] = [:]
            for i in c.indices {
                let was = w
                w += es[c[i]].w
                if was != 0 && i > 0 {
                    let id = c[i - 1] * es.count + c[i]
                    now[id] = open[id] ?? y0
                }
            }
            for (id, from) in open where now[id] == nil { shut(id, from, top) }
            open = now
            top = y1
        }
        for (id, from) in open { shut(id, from, top) }
        return out
    }
}
extension Mesh {
    /// a line of text, centred on `c` (middle of the capitals), facing +z; `depth` lifts it off the board. Gives back its width
    @discardableResult func text(
        _ s: String, _ font: String, _ c: V3, cap: Float, maxW: Float = 99, depth: Float = 0, spacing: Float = 0, _ m: M, _ col: V3,
        side: V3? = nil, l: Int = 0, align: Float = 0.5
    ) -> Float {
        let o = Letters.outline(s, font, spacing: spacing, fine: [5, 2, 1][l]), k = min(cap, maxW / max(o.width, 0.01)),
            at = V3(c.x - o.width * k * align, c.y - k / 2, c.z)
        for g in o.glyphs {
            for q in Letters.strips(g) {
                func P(_ p: V2) -> V3 { V3(at.x + p.x * k, at.y + p.y * k, at.z + depth) }
                quad(P(q.0), P(q.1), P(q.2), P(q.3), m, col, n: V3(0, 0, 1))
            }
        }
        if depth > 0.002 && l < 2 {
            let loops = o.glyphs.flatMap { $0 },
                turn: Float =
                    loops.reduce(0) { a, q in
                        a
                            + q.indices.reduce(0) {
                                let u = q[$1], v = q[($1 + 1) % q.count]
                                return $0 + u.x * v.y - u.y * v.x
                            }
                    } > 0 ? -1 : 1  // fonts differ in which way round they draw
            for q in loops {
                for i in q.indices {
                    let a = q[i], b = q[(i + 1) % q.count]
                    func P(_ p: V2, _ z: Float) -> V3 { V3(at.x + p.x * k, at.y + p.y * k, at.z + z) }
                    let e = b - a, n = simd_length(e) > 1e-6 ? simd_normalize(V3(-e.y, e.x, 0)) * turn : V3(0, 1, 0)
                    quad(P(b, 0), P(a, 0), P(a, depth), P(b, depth), m, side ?? col * 0.8, n: n)
                }
            }
        }
        return o.width * k
    }
}

/// Lettering cut from vinyl: the outlines of real letters turned into triangles, laid on any curved surface without a picture behind them.
enum Lettering {
    struct Sheet { var t: [(V2, V2, V2)], w: Float }
    /// one line of text, capitals 1 high, starting at x 0. bend: pieces per curve, cell: longest piece across
    static func cut(_ s: String, _ font: String = "AvenirNext-Bold", track: Float = 0.05, bend: Int = 7, cell: Float = 0.30) -> Sheet {
        let f = CTFontCreateWithName(font as CFString, 1000, nil), k = 1 / Float(CTFontGetCapHeight(f))
        var o = Sheet(t: [], w: 0), x: Float = 0
        for u in s.utf16 {
            var c = u, g = CGGlyph(0), adv = CGSize.zero
            CTFontGetGlyphsForCharacters(f, &c, &g, 1)
            CTFontGetAdvancesForGlyphs(f, .horizontal, &g, &adv, 1)
            if let p = CTFontCreatePathForGlyph(f, g, nil) {
                o.t += fill(lines(p, bend).map { $0.map { V2($0.x * k + x, $0.y * k) } }, cell)
            }
            x += Float(adv.width) * k + track
        }
        o.w = max(x - track, 0)
        return o
    }
    private static func lines(_ p: CGPath, _ n: Int) -> [[V2]] {
        var o: [[V2]] = [], c: [V2] = []
        func v(_ q: CGPoint) -> V2 { V2(Float(q.x), Float(q.y)) }
        p.applyWithBlock { e in
            let q = e.pointee.points
            switch e.pointee.type {
            case .moveToPoint:
                if c.count > 2 { o.append(c) }
                c = [v(q[0])]
            case .addLineToPoint: c.append(v(q[0]))
            case .addQuadCurveToPoint:
                let a = c.last!, b = v(q[0]), d = v(q[1])
                for i in 1...n {
                    let t = Float(i) / Float(n)
                    c.append(mix2(mix2(a, b, t), mix2(b, d, t), t))
                }
            case .addCurveToPoint:
                let a = c.last!, b = v(q[0]), d = v(q[1]), h = v(q[2])
                for i in 1...n {
                    let t = Float(i) / Float(n), ab = mix2(a, b, t), bd = mix2(b, d, t), dh = mix2(d, h, t)
                    c.append(mix2(mix2(ab, bd, t), mix2(bd, dh, t), t))
                }
            default:
                if c.count > 2 { o.append(c) }
                c = []
            }
        }
        if c.count > 2 { o.append(c) }
        return o
    }
    /// fills outlines with flat strips between the heights of their corners
    private static func fill(_ o: [[V2]], _ cell: Float) -> [(V2, V2, V2)] {
        var ys = o.flatMap { $0.map { $0.y } }.sorted(), t: [(V2, V2, V2)] = []
        var u: [Float] = []
        for y in ys where u.isEmpty || y - u.last! > 0.0015 { u.append(y) }
        ys = []
        for i in u.indices {
            if i > 0 {
                let n = Int(ceil((u[i] - u[i - 1]) / cell))
                for k in 1..<max(n, 1) { ys.append(mix(u[i - 1], u[i], Float(k) / Float(n))) }
            }
            ys.append(u[i])
        }
        for (a, b) in zip(ys, ys.dropFirst()) {
            let m = (a + b) / 2
            var x: [(Float, Float, Float, Int)] = []
            for l in o {
                for i in l.indices {
                    let p = l[i], q = l[(i + 1) % l.count]
                    if (p.y > m) == (q.y > m) { continue }
                    func at(_ y: Float) -> Float { p.x + (q.x - p.x) * clampf((y - p.y) / (q.y - p.y), 0, 1) }
                    x.append((at(m), at(a), at(b), q.y > p.y ? 1 : -1))
                }
            }
            x.sort { $0.0 < $1.0 }
            var w = 0
            for i in 0..<max(x.count - 1, 0) {
                w += x[i].3
                if w == 0 { continue }
                let l = x[i], r = x[i + 1], n = max(1, Int(ceil((r.0 - l.0) / cell)))
                for k in 0..<n {
                    let s = Float(k) / Float(n), e = Float(k + 1) / Float(n), p = V2(mix(l.1, r.1, s), a), q = V2(mix(l.1, r.1, e), a),
                        c = V2(mix(l.2, r.2, e), b), d = V2(mix(l.2, r.2, s), b)
                    t.append((p, q, c))
                    t.append((p, c, d))
                }
            }
        }
        return t
    }
}

extension Mesh {
    /// lays cut letters on a surface. at: the surface under a point of the text (x to the right for the reader, y up); size: height of the capitals
    func vinyl(_ s: Lettering.Sheet, size: Float, _ m: M, _ col: V3, lift: Float = 0.0008, _ at: (V2) -> CarForm.P) {
        for (a, b, c) in s.t {
            let p = [a, b, c].map { at(($0 - V2(s.w / 2, 0)) * size) }, i = p.map { add($0.p + $0.n * lift, $0.n, V2(0, 0), col) }
            if simd_dot(simd_cross(p[1].p - p[0].p, p[2].p - p[0].p), p[0].n) > 0 {
                tri(i[0], i[1], i[2], m)
            } else {
                tri(i[0], i[2], i[1], m)
            }
        }
    }
}

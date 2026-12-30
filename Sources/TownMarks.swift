import simd

/// Letters and signs painted on the road with a stencil: a coloured field in which the letters stay open.
/// Sizes are in letter heights; x runs along the word, y up.
enum Stencil {
    typealias Outline = [V2]
    private static func p(_ v: Float...) -> Outline { stride(from: 0, to: v.count, by: 2).map { V2(v[$0], v[$0 + 1]) } }
    private static let eye = p(0.2, 0.58, 0.2, 0.82, 0.36, 0.82, 0.41, 0.77, 0.41, 0.63, 0.36, 0.58)
    /// width and outlines of a letter; an outline inside another one is a hole. They never cross.
    private static let letters: [Character: (Float, [Outline])] = [
        "L": (0.6, [p(0, 0, 0.6, 0, 0.6, 0.2, 0.2, 0.2, 0.2, 1, 0, 1)]),
        "I": (0.2, [p(0, 0, 0.2, 0, 0.2, 1, 0, 1)]),
        "V": (0.7, [p(0, 1, 0.2, 1, 0.35, 0.35, 0.5, 1, 0.7, 1, 0.45, 0, 0.25, 0)]),
        "R": (
            0.62,
            [
                p(
                    0, 0, 0, 1, 0.42, 1, 0.6, 0.85, 0.6, 0.55, 0.47, 0.43, 0.62, 0, 0.41, 0, 0.28, 0.4, 0.2, 0.4, 0.2, 0),
                eye
            ]
        ),
        "P": (0.6, [p(0, 0, 0, 1, 0.44, 1, 0.6, 0.86, 0.6, 0.54, 0.44, 0.4, 0.2, 0.4, 0.2, 0), eye]),
        "A": (
            0.68, [p(0, 0, 0.24, 1, 0.44, 1, 0.68, 0, 0.48, 0, 0.43, 0.22, 0.25, 0.22, 0.2, 0), p(0.29, 0.4, 0.39, 0.4, 0.34, 0.66)]
        ),
        "S": (
            0.6,
            [
                p(
                    0.6, 0.73, 0.6, 0.86, 0.46, 1, 0.14, 1, 0, 0.86, 0, 0.55, 0.14, 0.42, 0.4, 0.42, 0.4, 0.18, 0.2, 0.18, 0.2, 0.27, 0,
                    0.27, 0, 0.14, 0.14, 0, 0.46, 0, 0.6, 0.14, 0.6, 0.46, 0.46, 0.59, 0.2, 0.59, 0.2, 0.82, 0.4, 0.82, 0.4, 0.73)
            ]
        ),
        "O": (
            0.6,
            [
                p(0.14, 0, 0.46, 0, 0.6, 0.14, 0.6, 0.86, 0.46, 1, 0.14, 1, 0, 0.86, 0, 0.14),
                p(0.2, 0.18, 0.4, 0.18, 0.4, 0.82, 0.2, 0.82)
            ]
        ),
        "N": (0.62, [p(0, 0, 0, 1, 0.19, 1, 0.43, 0.42, 0.43, 1, 0.62, 1, 0.62, 0, 0.43, 0, 0.19, 0.58, 0.19, 0)]),
        "Y": (0.68, [p(0, 1, 0.21, 1, 0.34, 0.66, 0.47, 1, 0.68, 1, 0.44, 0.44, 0.44, 0, 0.24, 0, 0.24, 0.44)]),
        "T": (0.6, [p(0, 1, 0.6, 1, 0.6, 0.82, 0.4, 0.82, 0.4, 0, 0.2, 0, 0.2, 0.82, 0, 0.82)])
    ]
    static let delivery = field("LIVRAISON"), paid = field("PAYANT")

    /// The field round a word without its letters, cut into flat pieces, with its middle at 0, 0.
    static func field(_ word: String) -> [[V2]] {
        let rim: Float = 0.16
        var x = rim, r: [[V2]] = []
        for c in word {
            guard let (w, shapes) = letters[c] else { continue }
            r += around(shapes, -rim, w + rim).map { $0.map { $0 + V2(x, 0) } }
            x += w + rim * 2
        }
        let end = x - rim
        r += [(-rim, 0), (1, 1 + rim)].map { [V2(0, $0.0), V2(end, $0.0), V2(end, $0.1), V2(0, $0.1)] }
        return r.map { $0.map { $0 - V2(end / 2, 0.5) } }
    }
    /// What is left open between x0 and x1 at the height of the letter: between two corners all edges are straight.
    private static func around(_ shapes: [Outline], _ x0: Float, _ x1: Float) -> [[V2]] {
        let ys = Set(shapes.flatMap { $0.map(\.y) }).sorted()
        var r: [[V2]] = []
        for (a, b) in zip(ys, ys.dropFirst()) {
            var cuts: [(Float, Float)] = []
            for s in shapes {
                for (u, v) in zip(s, s.dropFirst() + [s[0]]) where min(u.y, v.y) <= a && max(u.y, v.y) >= b {
                    func at(_ y: Float) -> Float { u.x + (v.x - u.x) * (y - u.y) / (v.y - u.y) }
                    cuts.append((at(a), at(b)))
                }
            }
            cuts = [(x0, x0)] + cuts.sorted { $0.0 + $0.1 < $1.0 + $1.1 } + [(x1, x1)]
            for k in stride(from: 0, to: cuts.count - 1, by: 2) {
                let l = cuts[k], h = cuts[k + 1]
                if h.0 - l.0 + h.1 - l.1 > 0.01 { r.append([V2(l.0, a), V2(h.0, a), V2(h.1, b), V2(l.1, b)]) }
            }
        }
        return r
    }

    /// A bicycle of broad strokes, 1.5 wide and 0.95 high, standing on y = 0.
    static let bicycle: [[V2]] = {
        var r: [[V2]] = []
        func bar(_ a: V2, _ b: V2, _ w: Float = 0.09) {
            let n = perp(norm(b - a)) * w / 2
            r.append([a - n, b - n, b + n, a + n])
        }
        for x in [Float(-0.45), 0.45] {
            for k in 0..<12 {
                let a = Float(k) / 12 * 2 * .pi, b = Float(k + 1) / 12 * 2 * .pi, c = V2(x, 0.31)
                r.append([
                    V2(cos(a), sin(a)) * 0.31 + c, V2(cos(b), sin(b)) * 0.31 + c, V2(cos(b), sin(b)) * 0.22 + c,
                    V2(cos(a), sin(a)) * 0.22 + c
                ])
            }
        }
        let hub = V2(-0.45, 0.31), pedal = V2(-0.05, 0.31), seat = V2(-0.18, 0.74), head = V2(0.30, 0.74), front = V2(0.45, 0.31)
        for (a, b) in [(hub, pedal), (hub, seat), (pedal, seat), (pedal, head), (seat, head), (head, front)] { bar(a, b, 0.07) }
        bar(V2(-0.30, 0.80), V2(-0.08, 0.80))
        bar(head, V2(0.26, 0.92), 0.07)
        bar(V2(0.22, 0.92), V2(0.42, 0.92), 0.07)
        return r
    }()
}

/// The painted edge of a parking place, in metres of the town. `foot`: the middle of its kerb; `out`: towards that kerb; `way`: as the cars beside it go.
struct TownBay {
    /// kind of the place where a bus halts: nobody parks on its yellow zigzag
    static let halt = 9
    var id: Int, kind: Int, foot: V2, way: V2, out: V2, wide: Float, half: Float
    /// the map squares that hold a part of it
    var squares: Set<Int> {
        let far = foot - out * (wide + 0.6)
        var r = Set<Int>()
        for q in [foot, far] {
            for s in [-half, half] {
                let p = (q + way * s) / 256
                r.insert(PlanFile.key(Int(p.x.rounded(.down)), Int(p.y.rounded(.down))))
            }
        }
        return r
    }
}

/// What is painted along the kerb of Paris: delivery bays in yellow, the edge of the paid places in white, bicycles in one-way streets.
extension TownFloor {
    static let yellow = V3(0.60, 0.40, 0.06)

    private func spray(_ q: [V2], _ c: V3) {
        // painted side up, whichever way round the corners were given
        var turn: Float = 0
        for k in 1..<(q.count - 1) { turn += cross2(q[k] - q[0], q[k + 1] - q[0]) }
        coat(turn > 0 ? q : q.reversed(), on: [.road], .mark, 0.008, c) { p in lanes.first { $0.holds(p) }?.uv(p) ?? V2(0, 512 + 4) }
    }
    /// from a to b, `wide` across; with `dash` in strokes of that length and gaps as long
    private func streak(_ a: V2, _ b: V2, _ wide: Float, _ c: V3, dash: Float? = nil) {
        let L = dist(a, b)
        if L < 0.05 { return }
        let u = (b - a) / L, r = perp(u) * wide / 2, n = dash.map { max(1, Int((L / $0 + 1) / 2)) } ?? 1,
            on = dash == nil ? L : L / Float(n * 2 - 1)
        for k in 0..<n {
            let q = a + u * on * Float(k * 2), e = q + u * on
            spray([q - r, e - r, e + r, q + r], c)
        }
    }
    func bays(_ list: [TownBay]) {
        var words: [V2] = []
        for b in list {
            var g = RNG(UInt64(b.id) &* 7 &+ 3)
            let foot = b.foot - o, way = b.way, out = b.out, half = b.half, near = foot - out * b.wide,
                far = foot - out * (City.gutterW + 0.18)
            paint.ao = 1 - g.r(0.08, 0.55)
            defer { paint.ao = 1 }
            func word(_ w: [[V2]], _ c: V3) {
                let m = near - out * 0.34, up = perp(way)
                words.append(m)
                for q in w { spray(q.map { m - way * $0.x * 0.50 + up * $0.y * 0.34 }, c) }
            }
            if b.kind == TownBay.halt {
                let n = Int(half), step = half / Float(n)
                func corner(_ k: Int) -> V2 { near + out * (k % 2 == 0 ? b.wide - 0.4 : 0) + way * step * Float(k * 2 - n) }
                for k in 0..<n { streak(corner(k), corner(k + 1), 0.12, TownFloor.yellow) }
            } else if b.kind == 1 {
                let c = TownFloor.yellow, always = b.id % 8 < 3
                streak(near - way * half, near + way * half, 0.12, c, dash: always ? nil : 0.5)
                if always {
                    streak(near - way * half + out * 0.24, near + way * half + out * 0.24, 0.12, c)
                    streak(far + way * half, near + out * 0.24 - way * half, 0.12, c)
                }
                for s in [-half, half] { streak(near + way * s, far + way * s, 0.12, c, dash: always ? nil : 0.4) }
                word(Stencil.delivery, c)
            } else {
                streak(near - way * half, near + way * half, 0.10, City.white, dash: 0.5)
                if b.kind == 0 && b.id % 5 == 0 { word(Stencil.paid, City.white) }
            }
        }
        for l in lanes where l.one && l.cls <= 1 && !l.inner && l.free > 1.35 && l.s1 - l.s0 > 24 {
            // bicycles may go against the traffic: the sign faces them, with an arrow ahead of it
            var g = RNG(UInt64(l.id) &* 31 &+ 5)
            var s = l.s1 - 6
            while s > l.s0 + 8 {
                let m = l.a + l.d * s + perp(l.d) * (l.mid - l.half * 0.45), size: Float = 0.9
                // not across a word
                if words.contains(where: { abs(simd_dot($0 - m + l.d, l.d)) < 4 && abs(cross2($0 - m, l.d)) < 1.1 }) {
                    s -= 1.5
                    continue
                }
                paint.ao = 1 - g.r(0.15, 0.65)
                for q in Stencil.bicycle { spray(q.map { m - perp(l.d) * $0.x * size - l.d * $0.y * size * 1.5 }, City.white) }
                let tip = m - l.d * 2.9
                spray([tip, tip + l.d * 0.8 + perp(l.d) * 0.35, tip + l.d * 0.8 - perp(l.d) * 0.35], City.white)
                paint.ao = 1
                s -= g.r(38, 52)
            }
        }
    }
}

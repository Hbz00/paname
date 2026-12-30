import Foundation
import simd

/// Puts a cut-up body together: skins for every kind of piece, wheel wells, lining, lamp housings. The same for all cars.
enum Assembly {
    typealias K = CarForm.K
    typealias P = CarForm.P
    typealias Tri = CarForm.Tri
    typealias Cut = CarForm.Cut
    static let slot = V3(0.0028, 0.0028, 0.0028), clearTint = V3(0.60, 0.66, 0.66), farGlass = V3(0.012, 0.014, 0.016)
    /// smoother than `smooth`: no visible break where it starts
    static func ease(_ a: Float, _ b: Float, _ x: Float) -> Float {
        let t = clampf((x - a) / (b - a), 0, 1)
        return t * t * t * (t * (t * 6 - 15) + 10)
    }

    /// spray: a fan behind each wheel, a band along the sill, a grey tail, the lower corners in front
    static func spray(_ wheels: [Float], _ wr: Float, _ R: Float, top: Float) -> (V3, V3) -> Float {
        { p, n in
            var g: Float = 0.30 * smooth(0.40, 0.20, p.y) * smooth(0.4, 0.7, abs(n.x))
            if p.x > 0.5 {
                for w in wheels {
                    let d = w - p.z, r = len(V2(d, p.y - wr)) - R
                    if d > 0 && r > -0.02 { g = max(g, 0.62 * exp(-r / 0.24) * smooth(0.0, 0.16, d) * smooth(0.95, 0.35, p.y)) }
                }
            }
            g = max(g, smooth(-0.35, -0.80, n.z) * (0.14 + 0.36 * smooth(top, 0.35, p.y)))
            return max(g, smooth(0.35, 0.80, n.z) * 0.26 * smooth(0.70, 0.25, p.y))
        }
    }
    /// everything you see of the outer surface, except lamps
    static func skins(_ m: Mesh, _ c: CarCut, trace: Bool) {
        let far = trace || c.lod == 3, g: M = far ? .glassWin : .glass, gc = far ? farGlass : clearTint
        m.tint = 1
        m.lay(c.of(K.paint), .paint, CarParts.one)
        m.tint = 0
        m.grime = nil
        m.lay(c.of(K.gap), .flat, slot)
        m.lay(c.of(K.seal), .trim, CarParts.black * 0.8)
        m.lay(c.of(K.gloss, K.frit), .lens, CarParts.gloss)
        m.lay(c.of(K.plastic), .trim, CarParts.black)
        m.lay(c.of(K.cowl), .flat, V3(0.0125, 0.0125, 0.013))
        m.lay(c.of(K.bright), .chrome, V3(0.55, 0.55, 0.57))
        m.lay(c.of(K.glass, K.screen, K.back), g, gc)
        m.lay(c.of(K.reflector), .lens, V3(0.26, 0.008, 0.006))
    }

    /// dark wells around the wheels
    static func wells(_ m: Mesh, _ cuts: [Cut], _ zs: [Float], _ wr: Float, _ R: Float, inner: Float, _ lod: Int) {
        let c = V3(0.011, 0.011, 0.0115)
        m.ao = 0.5
        m.wall(cuts, .trim, c) { q in V3(-(q.p.x - inner), 0, 0) }
        m.ao = 0.25
        let n = lod < 2 ? 18 : 6
        for z in zs {
            for s in [Float(1), -1] {
                let o = V3(s * inner, wr, z)
                for i in 0..<n {
                    let a = mix(-0.30, .pi + 0.30, Float(i) / Float(n)), b = mix(-0.30, .pi + 0.30, Float(i + 1) / Float(n)), r = R + 0.004
                    m.quad(o, o + V3(0, sin(a) * r, cos(a) * r), o + V3(0, sin(b) * r, cos(b) * r), o, .trim, c, n: V3(s, 0, 0))
                }
            }
        }
        m.ao = 1
    }

    /// what is behind the outer skin: roof lining and pillars above the belt, door cards below it, a ledge between. away: negative where a printed border already hides it; rim: the body whose border gets a dark back
    static func lining(
        _ m: Mesh, _ c: CarCut, belt: @escaping (Float) -> Float, doors: ClosedRange<Float>, roof: Float, floor: Float,
        tone: V3 = V3(0.024, 0.024, 0.025), sky: V3 = V3(0.27, 0.26, 0.24), rearCut: Float = -9, away: ((V3) -> Float)? = nil,
        rim: CarCut? = nil
    ) {
        let all: Set<Int> = [K.paint, K.seal, K.gloss, K.frit, K.gap, K.cowl, K.bright]
        var t = c.s.filter {
            all.contains($0.k) && max($0.a.p.y, $0.b.p.y, $0.c.p.y) > floor && max($0.a.p.z, $0.b.p.z, $0.c.p.z) > rearCut
        }
        for i in t.indices { t[i].k = 0 }
        // the printed border has a back of its own, and the lining ends behind it
        let zm = doors.upperBound + 0.02
        CarForm.split(&t, [0], 9) { q in q.y - floor }
        CarForm.split(&t, [0], 9) { q in q.z - rearCut }
        if let f = away { CarForm.split(&t, [0], 9, f) }
        if let r = rim { m.lay(r.of(K.frit), .flat, V3(0.010, 0.010, 0.0105), sink: 0.0025, flip: true) }
        CarForm.split(&t, [0], 9) { q in max(zm - q.z, q.y - belt(min(q.z, zm)) - 0.05) }
        CarForm.split(&t, [0], 9) { q in zm + 1 - q.z }
        let g: (V3) -> Float = { q in q.y - belt(q.z) }
        let edge = CarForm.split(&t, [0], 1, g).filter { doors.contains($0.0.p.z) && doors.contains($0.1.p.z) && $0.0.p.x > 0.4 }
        m.lay(t.filter { $0.k == 0 }, .leather, tone, sink: 0.024, flip: true, uv: 1.6) { p, n in
            let up = smooth(roof - 0.20, roof - 0.16, p.y)
            return (mix3(tone, sky, up), 0.85)
        }
        CarForm.split(&t, [1], 9) { $0.z - doors.lowerBound }
        CarForm.split(&t, [1], 9) { doors.upperBound - $0.z }
        let cards = t.filter { $0.k == 1 && $0.a.p.x > 0.4 }
        m.lay(cards, .trim, tone, sink: 0.058, flip: true) { p, _ in
            let u = belt(p.z) - p.y, cloth = smooth(0.150, 0.156, u) * smooth(0.33, 0.324, u)
            return (mix3(tone * 0.9, tone * 1.7, cloth), mix(0.9, 0.5, smooth(0.1, 0.5, u)))
        }
        m.wall(edge, .trim, tone, from: 0.3) { q in V3(-0.062, 0.002, 0) }
    }

    /// the inside of the body for traced light, which only meets surfaces from in front: without it the cabin lies open to the whole sky. Light comes in through the windows and nowhere else
    static func shell(_ m: Mesh, _ c: CarCut, belt: @escaping (Float) -> Float, floor: Float, _ z: ClosedRange<Float>, half: Float) {
        let glass: Set<Int> = [K.glass, K.screen, K.back], low = V3(0.085, 0.082, 0.078), high = V3(0.36, 0.35, 0.33)
        m.ao = 1
        m.lay(c.s.filter { !glass.contains($0.k) && max($0.a.p.y, $0.b.p.y, $0.c.p.y) > floor - 0.05 }, .flat, low, sink: 0.010, flip: true)
        { p, _ in (mix3(low, high, smooth(0.0, 0.10, p.y - belt(p.z))), 1) }
        m.quad(
            V3(-half, floor, z.upperBound), V3(half, floor, z.upperBound), V3(half, floor, z.lowerBound), V3(-half, floor, z.lowerBound),
            .flat, low, n: V3(0, 1, 0))
    }

    /// a lamp opening: the clear cover, the box behind it and its rim
    static func lampBox(
        _ m: Mesh, _ t: [Tri], _ rim: [Cut], depth d: Float, _ lod: Int, box: V3, edge: V3, _ hollow: ((V3) -> Float)? = nil
    ) {
        if lod == 0 {
            m.dirt = Panels.cover
            m.lay(t, .glass, clearTint)
            m.dirt = 0
        }
        if let f = hollow, lod == 0 {
            var s = t
            for i in s.indices {
                func go(_ q: inout P) { q.p -= q.n * f(q.p) }
                go(&s[i].a)
                go(&s[i].b)
                go(&s[i].c)
            }
            m.ao = 0.7
            m.lay(s, .lens, box)
        } else {
            m.ao = 0.7
            m.lay(t, .lens, box, sink: lod < 2 ? d : 0)
        }
        m.ao = 0.8
        if lod < 2 { m.wall(rim, .lens, edge) { q in q.n * -d } }
        m.ao = 1
    }
    /// the moulded inside of a tail lamp: rows of small ribs that catch the light, coloured chamber by chamber. on: point of the skin for u, v; l: outline, negative inside
    static func ribs(
        _ m: Mesh, _ on: (Float, Float) -> P, _ l: (V3) -> Float, u: ClosedRange<Float>, v: ClosedRange<Float>, _ n: Int, sink: Float,
        _ lod: Int, _ col: (Float, Float) -> V3
    ) {
        let n = lod == 0 ? n : n * 2 / 5, du = (u.upperBound - u.lowerBound) / Float(n), k = lod == 0 ? 48 : 24
        for i in 0..<n {
            let a = u.lowerBound + (Float(i) + 0.5) * du
            var run: [P] = [], c = V3.zero
            func end() {
                if run.count > 2 {
                    let mid = run.count / 2, w = simd_distance(on(a, v.lowerBound).p, on(a + du, v.lowerBound).p) * 0.46
                    CarParts.guide(m, [run[0], run[mid], run[run.count - 1]], sink: sink, V2(w, 0.0035), .lens, c, lod, round: 2)
                }
                run = []
            }
            for j in 0...k {
                let b = mix(v.lowerBound, v.upperBound, Float(j) / Float(k)), q = on(a, b)
                if l(q.p) > -0.0125 {
                    end()
                    continue
                }
                let d = col(a, b)
                if d != c {
                    end()
                    c = d
                }
                run.append(q)
            }
            end()
        }
    }
    /// a parking sensor, flush in the bumper
    static func sensor(_ m: Mesh, _ q: P) {
        m.tint = 1
        button(m, q, [V2(0.0098, -0.002), V2(0.0098, 0.0004), V2(0.0088, 0.0011), V2(0.0004, 0.0014)], 20, .paint, CarParts.one * 0.8)
        m.tint = 0
        button(m, q, [V2(0.0118, -0.002), V2(0.0118, 0.0003), V2(0.0098, 0.0003)], 20, .flat, slot)
    }
    /// the maker's sign: a plain six-sided ring round a six-sided stud, of no real make
    static func emblem(_ m: Mesh, _ q: P, _ r: Float, _ lod: Int) {
        let first = m.v.count
        let ch = V3(0.60, 0.605, 0.62)
        button(m, q, [V2(r, -0.001), V2(r, 0.0030), V2(r * 0.93, 0.0046), V2(r * 0.80, 0.0040), V2(r * 0.76, 0.0010)], 6, .chrome, ch)
        button(m, q, [V2(r * 0.80, 0.0014), V2(0.0004, 0.0014)], 6, .trim, V3(0.16, 0.162, 0.17))
        if lod == 0 {
            button(m, q, [V2(r * 0.40, 0.0010), V2(r * 0.40, 0.0030), V2(r * 0.30, 0.0044), V2(0.0004, 0.0050)], 6, .chrome, ch)
        }
        if q.p.z > 0 {
            for i in first..<m.v.count { m.v[i].dirt = Panels.badge }
        }
    }
    /// the round lid over the towing eye, on the right side only
    static func towing(_ m: Mesh, _ q: P) {
        let b = Mesh()
        b.turned(.zero, [V2(0.0272, -0.002), V2(0.0272, 0.0004), V2(0.0256, 0.0004)], 40, .flat, slot)
        var t = simd_float4x4(simd_quatf(from: V3(0, 1, 0), to: simd_normalize(CarParts.X(q.n, -1))))
        t.columns.3 = V4(CarParts.X(q.p, -1), 1)
        m.append(b, t)
    }
    private static func button(_ m: Mesh, _ q: P, _ f: [V2], _ n: Int, _ mt: M, _ c: V3) {
        for s in q.p.x < 0.02 ? [Float(1)] : [1, -1] {
            let b = Mesh()
            b.tint = m.tint
            b.turned(.zero, f, n, mt, c)
            var t = simd_float4x4(simd_quatf(from: V3(0, 1, 0), to: simd_normalize(CarParts.X(q.n, s))))
            t.columns.3 = V4(CarParts.X(q.p, s), 1)
            m.append(b, t)
        }
    }
    /// bars across a mouth, following its curve. at: point of the skin for x, y
    static func bar(
        _ m: Mesh, _ at: (Float, Float) -> P, _ y: (Float) -> Float, _ x: Float, sink: Float, _ w: V2, _ mt: M, _ c: V3, _ lod: Int,
        from x0: Float? = nil, n: Int? = nil
    ) {
        let k = n ?? [22, 10, 5][min(lod, 2)]
        let old = m.dirt
        if x0 == nil { m.dirt = 5 / 255 }
        defer { m.dirt = old }
        for s in x0 == nil ? [Float(1)] : [1, -1] {
            m.bar(
                (0...k).map { i in
                    let u = mix(x0 ?? -x, x, Float(i) / Float(k)), q = at(abs(u), y(abs(u)))
                    return V3(u * s, q.p.y, q.p.z) - V3(0, 0, (q.n.z < 0 ? -1 : 1) * sink)
                }, mt, c, e: 3.4, seg: [10, 6, 4][min(lod, 2)], side: V3(0, 1, 0)
            ) { _ in w }
        }
    }
    /// how far a slat may reach inside a mouth at a given height
    static func reach(_ l: Line, _ y: Float, _ from: Float, _ to: Float, gap: Float = 0.007) -> (Float, Float) {
        var a: Float? = nil, b: Float = from
        for i in 0...160 {
            let x = mix(from, to, Float(i) / 160)
            if l(V2(x, y)) < -gap {
                if a == nil { a = x }
                b = x
            }
        }
        return (a ?? from, b)
    }
    /// a thin dark line drawn on one side only, for the fuel flap
    static func flap(_ m: Mesh, _ h: Hull, z: Float, y: Float, _ r: V2, s: Float) {
        let n = 56
        m.bar(
            (0...n).map {
                let a = Float($0) / Float(n) * 2 * .pi, e: Float = 2 / 4.0
                func sp(_ v: Float) -> Float { (v < 0 ? -1 : 1) * pow(abs(v), e) }
                let q = h.side(z + sp(cos(a)) * r.x, y + sp(sin(a)) * r.y)
                return CarParts.X(q.p - q.n * 0.0004, s)
            }, .flat, slot, e: 2, seg: 4, side: V3(0, 1, 0)
        ) { _ in V2(0.0017, 0.0012) }
    }
    static func fin(_ m: Mesh, _ h: Hull, _ z: Float, _ y0: Float) {
        let ry = h.hit(V3(0, y0, z), V3(0, 1, 0))
        m.tint = 1
        m.bar(
            [V3(0, 0.0, 0.085), V3(0, 0.014, 0.040), V3(0, 0.036, -0.022), V3(0, 0.050, -0.058), V3(0, 0.050, -0.070)].map { $0 + ry },
            .paint, CarParts.one, e: 2.2, seg: 14, side: V3(1, 0, 0)
        ) { t in V2(0.021 - 0.013 * t, 0.018 - 0.010 * t) }
        m.tint = 0
    }
    static func exhaust(_ m: Mesh, _ c: V3, _ r: Float) {
        let ex = Mesh()
        ex.turned(
            .zero,
            [V2(r - 0.004, 0), V2(r - 0.004, 0.09), V2(r - 0.001, 0.0985), V2(r + 0.002, 0.097), V2(r + 0.002, 0.0)].map { V2($0.x, $0.y) }
                .reversed(), 24, .chrome, V3(0.38, 0.37, 0.36))
        ex.turned(.zero, [V2(r - 0.004, 0.02), V2(0.0004, 0.02)], 18, .flat, slot)
        var t = simd_float4x4(simd_quatf(angle: -.pi / 2, axis: V3(1, 0, 0)))
        t.columns.3 = V4(c, 1)
        m.append(ex, t)
    }
    /// glare round a lamp at night, a card that turns to the eye (see `vsDyn` and `fsForward`). `c` lies a hand in front of the lamp, `r` only says how large the lamp is
    static func glow(_ m: Mesh, _ c: V3, _ n: V3, _ r: V2, _ col: V3) {
        let warm = col.x > col.y * 2, white = !warm && col.x > col.z, was = m.wind
        m.wind = white ? 0.55 : warm ? 0.30 : 0.50
        let i = [V2(0, 0), V2(1, 0), V2(1, 1), V2(0, 1)].map { m.add(c - n * 0.09, n, $0, col * (white ? 0.75 : warm ? 0.022 : 0.35)) }
        m.wind = was
        m.tri(i[0], i[1], i[2], .glowCard)
        m.tri(i[0], i[2], i[3], .glowCard)
    }
}

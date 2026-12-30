import Foundation
import simd

/// How one shop looks from the street.
struct Front {
    enum Kind { case timber, bakery, arch, steel, cafe, primeur, shut }
    var kind: Kind = .timber, paint = V3(0.02, 0.05, 0.035), trim = V3(0.75, 0.58, 0.30), H: Float = 3.7, stall: Float = 0.55,
        top: Float = 2.75, over: Float = 0  // over: height of the small panes above the transom
    var door: Float? = 0, doorW: Float = 0.95, recess: Float = 0, bars: [Float] = []  // middle of the door; x of the upright glazing bars
    var name = "", font = "Didot-Bold", cap: Float = 0.24, gap: Float = 0.06, letter: M = .gold, ink = V3(0.80, 0.60, 0.28),
        relief: Float = 0.012, line2 = "", font2 = "Baskerville-SemiBold"
    var awning: V3? = nil, stripe: V3? = nil, reach: Float = 1.3, valance = "", blade = "", lamps = 0, open = false
    // the opening hours on the door, and when people are inside
    var sheet: (Print, Int) = (.paper, 0), times: (from: Float, to: Float) = (9.5, 19.5)
}

extension Mesh {
    /// joiner's work: a rectangle that steps in and out from its edge to its middle. `p`: (how far in, how high) one after the other; the middle is closed
    func nest(_ x0: Float, _ x1: Float, _ y0: Float, _ y1: Float, _ z: Float, _ p: [V2], _ m: M, _ c: V3) {
        func at(_ q: V2) -> [V3] {
            [
                V3(x0 + q.x, y0 + q.x, z + q.y), V3(x1 - q.x, y0 + q.x, z + q.y), V3(x1 - q.x, y1 - q.x, z + q.y),
                V3(x0 + q.x, y1 - q.x, z + q.y)
            ]
        }
        let r = p.filter { $0.x * 2 < min(x1 - x0, y1 - y0) - 0.01 }
        guard let e = r.last else { return }
        let was = ao
        for (a, b) in zip(r, r.dropFirst()) {
            let A = at(a), B = at(b), h = max(simd_distance(a, b), 1e-4)
            ao = was * (min(a.y, b.y) < 0.006 && b.x - a.x < 0.03 ? 0.72 : 1)
            for k in 0..<4 {
                let j = (k + 1) % 4, L = simd_distance(A[k], A[j]), v = k % 2 == 0
                quad(
                    A[k], A[j], B[j], B[k], m, c,
                    uv: v
                        ? (V2(A[k].x, h), V2(A[j].x, h), V2(B[j].x, 0), V2(B[k].x, 0))
                        : (V2(0, -A[k].y), V2(0, -A[j].y), V2(h, -B[j].y), V2(h, -B[k].y)))
                _ = L
            }
        }
        ao = was
        let E = at(e)
        quad(E[0], E[1], E[2], E[3], m, c, uv: (V2(E[0].x, -E[0].y), V2(E[1].x, -E[1].y), V2(E[2].x, -E[2].y), V2(E[3].x, -E[3].y)))
    }
}

extension Fit {
    static let iron = V3(0.030, 0.031, 0.034), brass = V3(0.78, 0.56, 0.26)
    /// a frame of four bars around an opening, with glass in it
    func pane(
        _ m: [Mesh], _ x0: Float, _ x1: Float, _ y0: Float, _ y1: Float, z: Float = 0, bar b: Float = 0, _ mat: M = .wood, _ c: V3 = .zero,
        deep: Float = 0.06
    ) {
        let tilt = V3(r.r(0.2, 0.8), r.r(0.2, 0.8), 0.5)
        for (l, q) in m.enumerated() {
            q.quad(
                V3(x0, y0, z), V3(x1, y0, z), V3(x1, y1, z), V3(x0, y1, z), .pane, tilt,
                uv: (V2(x0, y1), V2(x1, y1), V2(x1, y0), V2(x0, y0)))
            if b > 0 {
                let zf = z + deep * 0.6, zb = z - deep * 0.4
                if l < 2 {
                    q.bx(x0 - b, x1 + b, y0 - b, y0, zb, zf, mat, c)
                    q.bx(x0 - b, x1 + b, y1, y1 + b, zb, zf, mat, c)
                    q.bx(x0 - b, x0, y0, y1, zb, zf, mat, c)
                    q.bx(x1, x1 + b, y0, y1, zb, zf, mat, c)
                } else {
                    q.face(x0 - b, x1 + b, y0 - b, y0, zf, mat, c)
                    q.face(x0 - b, x1 + b, y1, y1 + b, zf, mat, c)
                    q.face(x0 - b, x0, y0, y1, zf, mat, c)
                    q.face(x1, x1 + b, y0, y1, zf, mat, c)
                }
            }
        }
    }
    /// raised and fielded panel
    func panel(_ m: Mesh, _ l: Int, _ x0: Float, _ x1: Float, _ y0: Float, _ y1: Float, _ z: Float, _ mat: M, _ c: V3) {
        if x1 - x0 < 0.08 || y1 - y0 < 0.08 || l > 1 { return }
        m.nest(
            x0, x1, y0, y1, z,
            l == 0
                ? [
                    V2(0, 0), V2(0.003, 0.014), V2(0.012, 0.017), V2(0.024, 0.005), V2(0.028, 0.001), V2(0.052, 0.001), V2(0.056, 0.004),
                    V2(0.088, 0.013)
                ] : [V2(0, 0), V2(0.004, 0.015), V2(0.026, 0.002), V2(0.052, 0.002), V2(0.088, 0.013)], mat, c)
    }
    /// swept profile along x: (outward, height)
    func run(_ m: Mesh, _ x0: Float, _ x1: Float, _ y: Float, _ p: [V2], _ mat: M, _ c: V3) {
        m.mould(x0, x1, p.map { V2($0.x, $0.y + y) }, mat, c)
    }
    static func cornice(_ k: Float) -> [V2] {
        [
            V2(0, 0), V2(0.02, 0.01), V2(0.03, 0.045), V2(0.065, 0.055), V2(0.085, 0.10), V2(0.15, 0.115), V2(0.16, 0.15), V2(0.185, 0.165),
            V2(0.19, 0.195), V2(0, 0.225)
        ].map { $0 * k }
    }
    /// door leaf hinged at x0 (or x1 when flipped); `ajar` in radians swings it into the shop
    func leaf(
        _ m: [Mesh], _ x0: Float, _ x1: Float, _ y0: Float, _ y1: Float, z: Float, _ mat: M, _ c: V3, kick: Float = 0.62,
        stile s: Float = 0.10, ajar: Float = 0, flip: Bool = false, handle: V3 = Fit.brass, hours: (Print, Int)? = nil
    ) {
        let w = x1 - x0
        for (l, q) in m.enumerated() {
            let t = Mesh()
            if l < 2 {
                t.bx(0, s, 0, y1 - y0, -0.045, 0, mat, c, back: true)
                t.bx(w - s, w, 0, y1 - y0, -0.045, 0, mat, c, back: true)
                t.bx(s, w - s, y1 - y0 - s, y1 - y0, -0.045, 0, mat, c, back: true)
                t.bx(s, w - s, 0, kick, -0.045, 0, mat, c, back: true)
                if kick > 0.3 { panel(t, l, s + 0.04, w - s - 0.04, 0.16, kick - 0.05, 0, mat, c) }
            } else {
                t.face(0, s, 0, y1 - y0, 0, mat, c)
                t.face(w - s, w, 0, y1 - y0, 0, mat, c)
                t.face(s, w - s, 0, kick, 0, mat, c)
                t.face(s, w - s, y1 - y0 - s, y1 - y0, 0, mat, c)
            }
            t.quad(
                V3(s, kick, -0.02), V3(w - s, kick, -0.02), V3(w - s, y1 - y0 - s, -0.02), V3(s, y1 - y0 - s, -0.02), .pane,
                V3(0.35, 0.6, 0.5))
            if l < 2 {
                let hx = flip ? s * 0.5 : w - s * 0.5
                if !fixedFront {
                    t.bx(hx - 0.012, hx + 0.012, 0.88, 1.22, -0.094, -0.074, .gold, handle, back: true)
                    for y in [Float(0.89), 1.19] {
                        t.bx(hx - 0.01, hx + 0.01, y, y + 0.02, -0.08, -0.04, .gold, handle, back: true)
                    }
                    let pin = flip ? w : 0
                    for y in [Float(0.20), 1.72] { t.cyl(V3(pin, y, -0.04), 0.014, 0.10, 7, .gold, handle) }
                }
                if l == 0 {
                    t.bar(
                        Craft.curve(
                            [V3(hx, 0.86, 0.0), V3(hx, 0.88, 0.055), V3(hx, 1.05, 0.062), V3(hx, 1.22, 0.055), V3(hx, 1.24, 0)], 12), .gold,
                        handle, e: 2, seg: 8
                    ) { _ in V2(0.010, 0.010) }
                    t.bx(hx - 0.02, hx + 0.02, 0.96, 1.10, 0, 0.004, .gold, handle * 0.8)
                    t.bx(s + 0.02, w - s - 0.02, 0.02, 0.12, 0, 0.003, .gold, handle * 0.8)
                } else {
                    t.bx(hx - 0.012, hx + 0.012, 0.88, 1.22, 0.04, 0.062, .gold, handle)
                }
            }
            if let h = hours, fixedFront {
                t.card(V3(s + 0.05, kick + 0.42, -0.016), V3(0.20, 0, 0), V3(0, 0.20, 0), h.0, h.1)
                t.card(V3(w - s - 0.17, kick + 0.60, -0.016), V3(0.11, 0.004, 0), V3(-0.004, 0.11, 0), .paper, 1)
            } else if let h = hours {
                t.card(V3(w / 2 - 0.15, 1.02, -0.016), V3(0.30, 0, 0), V3(0, 0.30, 0), h.0, h.1)
                t.bx(w / 2 - 0.15, w / 2 + 0.15, 1.02, 1.32, -0.025, -0.017, .felt, V3(0.79, 0.75, 0.65), back: true)
            }
            // The moving leaf also supplies the distant pane and its shadow.
            if hangs && ajar == 0 && l == 2 && !fixedFront { continue }
            if hangs && ajar == 0 && l < 2 {
                if l == 0 { hung.append(([Mesh(), Mesh()], V3(flip ? x1 : x0, y0, z), flip)) }
                hung[hung.count - 1].m[l].append(
                    t, simd_float4x4(translationQuat: V3(flip ? -w : 0, 0, 0), simd_quatf(angle: 0, axis: V3(0, 1, 0))))
                continue
            }
            var M4 = simd_float4x4(translationQuat: V3(flip ? x1 : x0, y0, z), simd_quatf(angle: flip ? -ajar : ajar, axis: V3(0, 1, 0)))
            if flip { M4 = M4 * simd_float4x4(translationQuat: V3(-w, 0, 0), simd_quatf(angle: 0, axis: V3(0, 1, 0))) }
            q.append(t, M4)
        }
    }
    /// canvas awning with a lettered valance, on folding arms
    func awning(
        _ m: [Mesh], _ W: Float, y: Float, reach R: Float, _ c: V3, _ c2: V3?, _ words: String, _ font: String, drop: Float = 0.62,
        ink: V3 = V3(0.86, 0.83, 0.74)
    ) {
        for (l, q) in m.enumerated() {
            let n = c2 == nil ? [12, 4, 1][l] : max(4, Int(W / 0.16)), k = [7, 3, 1][l], v: Float = 0.24
            func P(_ x: Float, _ t: Float) -> V3 { V3(x, y - drop * t - sin(t * .pi) * 0.035, 0.14 + R * t) }
            for i in 0..<n {
                let a = -W / 2 + W * Float(i) / Float(n), b = -W / 2 + W * Float(i + 1) / Float(n), cc = c2 != nil && i % 2 == 1 ? c2! : c
                for j in 0..<k {
                    let s = Float(j) / Float(k), t = Float(j + 1) / Float(k)
                    q.quad(P(a, t), P(b, t), P(b, s), P(a, s), .canvas, cc, uv: (V2(a, t * R), V2(b, t * R), V2(b, s * R), V2(a, s * R)))
                    q.ao = 0.6
                    q.quad(P(b, t), P(a, t), P(a, s), P(b, s), .canvas, cc * 0.75)
                    q.ao = 1
                }
                let e = P(a, 1), f = P(b, 1), sc = l == 0 && c2 != nil ? 4 : 1
                for h in 0..<sc {
                    let u0 = Float(h) / Float(sc), u1 = Float(h + 1) / Float(sc), d0 = c2 != nil ? v - 0.05 * (1 - sin(u0 * .pi)) : v,
                        d1 = c2 != nil ? v - 0.05 * (1 - sin(u1 * .pi)) : v, A = mix3(e, f, u0), B = mix3(e, f, u1)
                    q.quad(A - V3(0, d0, 0), B - V3(0, d1, 0), B, A, .canvas, cc)
                    q.quad(B - V3(0, d1, 0), A - V3(0, d0, 0), A, B, .canvas, cc * 0.7)
                }
            }
            if l < 2 {
                q.bx(-W / 2 - 0.01, W / 2 + 0.01, y - drop - 0.02, y - drop + 0.02, 0.13 + R, 0.165 + R, .iron, V3(0.5, 0.5, 0.5))
                q.bx(-W / 2 - 0.03, W / 2 + 0.03, y - 0.02, y + 0.11, 0.05, 0.19, .paint, c * 0.7)
                for s in [Float(-1), 1] {
                    let x = s * (W / 2 - 0.35), e = V3(x + s * -0.25, y - drop * 0.55 - 0.10, 0.14 + R * 0.55)
                    q.beam(V3(x, y - 0.10, 0.16), e, 0.032, .iron, V3(0.55, 0.55, 0.55))
                    q.beam(e, V3(x, y - drop, 0.12 + R), 0.026, .iron, V3(0.55, 0.55, 0.55))
                }
            }
            if !words.isEmpty && c2 == nil {
                q.text(
                    words, font, V3(0, y - drop - v * 0.52, 0.145 + R + 0.004), cap: 0.115, maxW: W - 0.5, spacing: 0.22, .felt, ink, l: l)
            }
        }
    }
    /// wrought bracket with a sign hanging over the pavement; `f` draws the board in x-y, 0.6 m wide, and is used for both faces
    func blade(_ m: [Mesh], x: Float, y: Float, w: Float = 0.56, _ f: (Mesh, Int) -> Void) {
        for (l, q) in m.enumerated() {
            let i = Fit.iron
            q.beam(V3(x, y, 0.02), V3(x, y, w + 0.22), 0.022, .iron, i)
            if l == 0 {
                q.bar(Craft.spiral(V3(x, y - 0.12, 0.15), V3(0, 0, 1), V3(0, 1, 0), 0.115, 0.018, 1.6, 9.5, 34), .iron, i, seg: 6) { _ in
                    V2(0.007, 0.006)
                }
                q.bx(x - 0.03, x + 0.03, y - 0.28, y + 0.10, 0.0, 0.02, .iron, i)
            }
            for s in [Float(-1), 1] {
                let t = Mesh()
                f(t, l)
                q.append(
                    t,
                    simd_float4x4(
                        translationQuat: V3(x + s * 0.022, y - 0.05, 0.18 + w / 2), simd_quatf(angle: s * .pi / 2, axis: V3(0, 1, 0))))
            }
        }
    }

    /// builds the shop front in the three versions, not yet lit by the shop's lamps
    func front(_ F: Front, _ W: Float) -> [Mesh] {
        let ms = [Mesh(), Mesh(), Mesh()], a = -W / 2, b = W / 2, c = F.paint, c2 = c * 1.06, H = F.H, base: Float = 0.0
        for m in ms.prefix(fixedFront ? 0 : 1) { m.joinery = true }
        let dx = F.door ?? 99, d0 = dx - F.doorW / 2, d1 = dx + F.doorW / 2, hasDoor = F.door != nil,
            wood: M = F.kind == .steel ? .paint : .wood
        switch F.kind {
        case .timber, .bakery, .cafe, .primeur:
            let pw: Float = F.kind == .cafe ? 0.20 : 0.26, in0 = a + pw, in1 = b - pw, ft = F.top + 0.10
            for (l, m) in ms.enumerated() {
                m.dirt = 0
                for s in [Float(-1), 1] {
                    let x0 = s < 0 ? a : b - pw, x1 = x0 + pw
                    m.ao = 0.9
                    m.bx(x0, x1, base, ft, 0, 0.13, wood, c)
                    m.ao = 1
                    m.bx(x0 - 0.012, x1 + 0.012, base, 0.30, 0, 0.155, wood, c * 0.92)
                    if l < 2 {
                        panel(m, l, x0 + 0.05, x1 - 0.05, 0.40, ft - 0.22, 0.13, wood, c2)
                        run(
                            m, x0 - 0.01, x1 + 0.01, ft - 0.12,
                            [V2(0.13, 0), V2(0.155, 0.02), V2(0.16, 0.05), V2(0.185, 0.07), V2(0.185, 0.10), V2(0.13, 0.12)], wood, c2)
                        if l == 0 {
                            m.lathe(
                                V3((x0 + x1) / 2, ft - 0.22 + 0.02, 0.135), [V2(0.05, -0.05), V2(0.045, 0), V2(0.02, 0.03)], 10, wood, c2)
                        }
                    }
                }
                let fy0 = F.top + 0.10, fy1 = H - 0.22
                m.bx(a, b, fy0, fy1, 0, 0.10, wood, c)
                if l < 2 {
                    run(m, a, b, fy0 - 0.06, [V2(0, 0), V2(0.12, 0.0), V2(0.135, 0.03), V2(0.10, 0.07)], wood, c2)
                    let e: Float = 0.03
                    if fy1 - fy0 > 0.3 {
                        for (u, v, p, q) in [
                            (a + 0.10, b - 0.10, fy0 + e, fy0 + e + 0.022), (a + 0.10, b - 0.10, fy1 - e - 0.022, fy1 - e),
                            (a + 0.10, a + 0.122, fy0 + e, fy1 - e), (b - 0.122, b - 0.10, fy0 + e, fy1 - e)
                        ] { m.bx(u, v, p, q, 0.10, 0.114, F.kind == .bakery ? .gold : wood, F.kind == .bakery ? F.trim : c2) }
                    }
                }
                run(m, a - 0.03, b + 0.03, H - 0.24, Fit.cornice(1.08).map { V2($0.x + 0.09, $0.y) }, wood, c2)
                m.quad(
                    V3(a - 0.03, H - 0.01, 0.10), V3(b + 0.03, H - 0.01, 0.10), V3(b + 0.03, H + 0.03, 0), V3(a - 0.03, H + 0.03, 0), .zinc,
                    V3(0.6, 0.6, 0.6), n: V3(0, 1, 0))
                if l < 2 {
                    m.bx(a, in0, 0, F.top + 0.1, -0.30, 0, wood, c * 0.7)
                    m.bx(in1, b, 0, F.top + 0.1, -0.30, 0, wood, c * 0.7)
                }
            }
            var x = in0
            var bays: [(Float, Float)] = []
            for q in (F.bars + (hasDoor ? [d0, d1] : []) + [in1]).sorted() {
                if q - x > 0.05 { bays.append((x, q)) }
                x = q
            }
            let tr = F.top - F.over, fr: Float = 0.045
            for (u, v) in bays {
                let isDoor = hasDoor && u > d0 - 0.01 && v < d1 + 0.01, x0 = u + (u == in0 ? 0.03 : fr / 2),
                    x1 = v - (v == in1 ? 0.03 : fr / 2)
                if isDoor {
                    if fixedFront && F.kind == .primeur && F.open { continue }
                    // The produce stall was always open and had no hinge draw.
                    let flip = F.kind == .primeur ? false : r.chance(0.5)
                    leaf(
                        ms, u + 0.03, v - 0.03, y0, tr - 0.03, z: -0.02 - F.recess, wood, c2, kick: F.kind == .cafe ? 0.45 : 0.70,
                        ajar: fixedFront && F.open ? 1.15 : 0, flip: flip, hours: F.sheet)
                    if F.over > 0.05 { pane(ms, u + 0.05, v - 0.05, tr + 0.03, F.top - 0.03, z: -0.01, bar: 0.03, wood, c2) }
                    for (l, m) in ms.enumerated() {
                        m.bx(u, v, tr - 0.035, tr + 0.02, -0.05, 0.05, wood, c2)
                        m.bx(u, v, 0, y0 + 0.006, -0.35 - F.recess, 0.10, .plain, V3(0.52, 0.50, 0.46))
                        let lip: Float = l == 0 && !fixedFront ? 0.03 : 0.036
                        for (p, q) in [(u, u + lip), (v - lip, v)] { m.bx(p, q, y0, tr, -0.09 - F.recess, 0.03, wood, c2) }
                        if l == 0 && F.recess == 0 { m.bx(u + 0.10, v - 0.10, y0, y0 + 0.012, -0.9, -0.2, .felt, V3(0.10, 0.075, 0.05)) }
                    }
                    continue
                }
                if F.kind != .primeur {
                    for (l, m) in ms.enumerated() {
                        m.ao = 0.94
                        m.bx(u, v, 0, F.stall, -0.06, 0.05, wood, c)
                        m.ao = 1
                        m.bx(u, v, 0, 0.14, 0, 0.075, .plain, V3(0.30, 0.29, 0.28))
                        m.bx(u, v, F.stall - 0.035, F.stall + 0.01, -0.08, 0.105, wood, c2)
                        let k = max(1, Int(((v - u) / 0.9).rounded()))
                        for i in 0..<k {
                            let w = (v - u) / Float(k)
                            panel(m, l, u + w * Float(i) + 0.06, u + w * Float(i + 1) - 0.06, 0.20, F.stall - 0.09, 0.05, wood, c2)
                        }
                    }
                }
                if F.kind == .primeur && F.open {
                    if !fixedFront {
                        let m = ms[0]
                        m.bx(u, v, 1.08, 1.13, -0.06, 0.025, wood, c2, back: true)
                        m.quad(V3(u, 1.13, 0), V3(v, 1.13, 0), V3(v, tr, 0), V3(u, tr, 0), .pane, V3(0.4, 0.6, 0.5))
                    }
                    continue
                }
                let n = max(1, Int(((x1 - x0) / (F.kind == .cafe ? 0.95 : 1.55)).rounded()))
                for i in 0..<n {
                    let w = (x1 - x0) / Float(n), p = x0 + w * Float(i) + 0.022, q = x0 + w * Float(i + 1) - 0.022
                    pane(ms, p, q, F.stall + 0.04, tr - 0.03, bar: 0.022, wood, c2, deep: 0.07)
                }
                if F.over > 0.05 {
                    for m in ms { m.bx(u, v, tr - 0.03, tr + 0.03, -0.03, 0.06, wood, c2) }
                    let k = max(1, Int(((x1 - x0) / 0.46).rounded()))
                    for i in 0..<k {
                        let w = (x1 - x0) / Float(k), p = x0 + w * Float(i) + 0.012, q = x0 + w * Float(i + 1) - 0.012
                        pane(ms, p, q, tr + 0.045, F.top - 0.02, bar: 0.012, wood, c2, deep: 0.05)
                    }
                }
            }
            for q in F.bars + (hasDoor ? [d0, d1] : []) {
                for m in ms { m.bx(q - fr / 2, q + fr / 2, F.kind == .primeur ? 0 : F.stall, F.top + 0.02, -0.05, 0.065, wood, c2) }
            }
            for m in ms { m.bx(in0, in1, F.top - 0.02, F.top + 0.06, -0.06, 0.06, wood, c2) }
        case .steel:  // thin metal frames from floor to lintel, a flat metal band above
            for (l, m) in ms.enumerated() {
                m.bx(a, b, F.top, H, 0, 0.055, .paint, c)
                m.bx(a - 0.02, b + 0.02, H, H + 0.03, 0, 0.09, .zinc, V3(0.5, 0.5, 0.5))
                m.bx(a, a + 0.09, 0, F.top, -0.06, 0.055, .paint, c)
                m.bx(b - 0.09, b, 0, F.top, -0.06, 0.055, .paint, c)
                if l < 2 {
                    for k in 1..<4 {
                        let x = a + W * Float(k) / 4
                        m.bx(x - 0.002, x + 0.002, F.top + 0.01, H - 0.01, 0.055, 0.0555, .flat, c * 0.4)
                    }
                }
            }
            var x = a + 0.09
            for q in (F.bars + (hasDoor ? [d0, d1] : []) + [b - 0.09]).sorted() {
                let u = x, v = q
                x = q
                if v - u < 0.05 { continue }
                if hasDoor && u > d0 - 0.01 && v < d1 + 0.01 {
                    leaf(
                        ms, u + 0.02, v - 0.02, y0, F.top - 0.42, z: -0.02 - F.recess, .paint, c, kick: 0.10, stile: 0.05,
                        ajar: F.open ? 1.2 : 0, handle: V3(0.75, 0.75, 0.76), hours: F.sheet)
                    pane(ms, u + 0.03, v - 0.03, F.top - 0.38, F.top - 0.02, bar: 0.02, .paint, c)
                    for m in ms { m.bx(u, v, 0, y0 + 0.006, -0.35 - F.recess, 0.06, .plain, V3(0.45, 0.44, 0.42)) }
                    continue
                }
                pane(ms, u + 0.03, v - 0.03, F.stall + 0.03, F.top - 0.03, bar: 0.03, .paint, c)
                for m in ms { m.bx(u, v, 0, F.stall, -0.05, 0.03, .plain, V3(0.40, 0.39, 0.37)) }
            }
        case .arch:  // stone openings, each with a round-headed iron window; the wall itself belongs to the shop
            let stone = V3(0.80, 0.78, 0.73), n = max(1, F.bars.count), top = F.top
            for (l, m) in ms.enumerated() {
                m.tint = 0
                let seg = [22, 12, 6][l]
                var xs: [Float] = [a]
                for q in F.bars { xs += [q - 0.92, q + 0.92] }
                xs.append(b)
                for i in 0...n {
                    let u = xs[i * 2], v = xs[i * 2 + 1]
                    if v - u > 0.01 {
                        let kk = l == 0 ? Int(top / 0.41) : 1
                        for j in 0..<kk {
                            let y = top * Float(j) / Float(kk), y2 = top * Float(j + 1) / Float(kk)
                            m.dirt = j == 0 ? 0.55 : 0.18
                            m.bx(
                                u, v, y + (l == 0 ? 0.012 : 0), y2 - (l == 0 ? 0.012 : 0), -0.25, 0.03, .ashlar,
                                stone * (l == 0 ? r.r(0.94, 1.05) : 1))
                        }
                        // Recess the mortar on both sides so it cannot fight the stones for depth.
                        if l == 0 { m.bx(u + (i == 0 ? 0 : 0.012), v - (i == n ? 0 : 0.012), 0, top, -0.238, 0.012, .plain, stone * 0.62) }
                    }
                }
                m.dirt = 0.22
                let R: Float = 0.92, spr = top - 0.02
                for q in F.bars {
                    for k in 0..<seg {
                        let t0 = Float.pi * Float(k) / Float(seg), t1 = Float.pi * Float(k + 1) / Float(seg),
                            p0 = V2(q + cos(t0) * R, spr + sin(t0) * R * 0.62), p1 = V2(q + cos(t1) * R, spr + sin(t1) * R * 0.62)
                        m.quad(
                            V3(p1.x, p1.y, 0.03), V3(p0.x, p0.y, 0.03), V3(p0.x, H, 0.03), V3(p1.x, H, 0.03), .ashlar, stone,
                            uv: (V2(p1.x, -p1.y), V2(p0.x, -p0.y), V2(p0.x, -H), V2(p1.x, -H)), n: V3(0, 0, 1))
                        if l == 0 && !fixedFront {
                            m.quad(
                                V3(p0.x, p0.y, -0.25), V3(p1.x, p1.y, -0.25), V3(p1.x, H, -0.25), V3(p0.x, H, -0.25),
                                .ashlar, stone, n: V3(0, 0, -1))
                        }
                        m.ao = 0.7
                        m.quad(
                            V3(p0.x, p0.y, 0.03), V3(p0.x, p0.y, -0.25), V3(p1.x, p1.y, -0.25), V3(p1.x, p1.y, 0.03), .ashlar, stone,
                            n: V3(-cos((t0 + t1) / 2), -sin((t0 + t1) / 2), 0))
                        m.ao = 1
                    }
                    if l < 2 {
                        m.bx(q - 0.11, q + 0.11, spr + R * 0.60, H - 0.10, 0.03, 0.075, .ashlar, stone * 1.03)
                        m.band(V2(q, spr), 0.001, 0.001, 0, 0.1, 0, 1, .plain, stone)
                    }
                }
                for i in 0...n {
                    let u = xs[i * 2], v = xs[i * 2 + 1]
                    m.face(u, v, top - 0.02, H, 0.03, .ashlar, stone)
                    if l == 0 && !fixedFront && v > u {
                        m.bx(u, v, top, H, -0.25, 0.02, .ashlar, stone, back: true)
                    }
                    for (e0, e1, on) in [(a - 0.035, a + 0.02, i == 0), (b - 0.02, b + 0.035, i == n)] where on {
                        m.bx(e0, e1, 0, H, -0.25, 0.029, .plain, stone * 0.9)
                    }
                    if l < 2 {
                        m.bx(u - (i == 0 ? 0 : 0.03), v + (i == n ? 0 : 0.03), top - 0.10, top - 0.01, 0.03, 0.065, .plain, stone * 1.02)
                    }
                }
                m.dirt = 0
            }
            for q in F.bars {
                let u = q - 0.88, v = q + 0.88, isDoor = hasDoor && abs(q - dx) < 0.3, z: Float = -0.16, ir = c
                if isDoor {
                    leaf(ms, u + 0.02, q, y0, F.top - 0.08, z: z, .paint, ir, kick: 0.55, stile: 0.06, hours: F.sheet)
                    leaf(ms, q, v - 0.02, y0, F.top - 0.08, z: z, .paint, ir, kick: 0.55, stile: 0.06, ajar: F.open ? 1.1 : 0, flip: true)
                    for m in ms { m.bx(q - 0.918, q + 0.918, 0, y0 + 0.006, -0.5, 0.02, .plain, stone * 0.8) }
                } else {
                    for (l, m) in ms.enumerated() {
                        m.bx(u, v, 0, y0 + 0.02, -0.26, 0.02, .plain, stone * 0.8)
                        m.bx(u, v, 0, F.stall, -0.22, -0.10, .paint, ir)
                        panel(m, l, u + 0.08, q - 0.04, 0.14, F.stall - 0.08, -0.10, .paint, ir)
                        panel(m, l, q + 0.04, v - 0.08, 0.14, F.stall - 0.08, -0.10, .paint, ir)
                    }
                    pane(ms, u + 0.04, q - 0.02, F.stall + 0.04, F.top - 0.08, z: z, bar: 0.028, .paint, ir)
                    pane(ms, q + 0.02, v - 0.04, F.stall + 0.04, F.top - 0.08, z: z, bar: 0.028, .paint, ir)
                }
                for (l, m) in ms.enumerated() {
                    for (e0, e1) in [(q - 0.93, u + 0.03), (v - 0.03, q + 0.93)] {
                        m.bx(e0, e1, y0, F.top - 0.08, z - 0.10, z + 0.045, .paint, ir)
                    }
                    m.bx(u - 0.05, v + 0.05, F.top - 0.08, F.top, z - 0.04, z + 0.05, .paint, ir)
                    let seg = [16, 8, 4][l]
                    for k in 0..<seg {
                        let t0 = Float.pi * Float(k) / Float(seg), t1 = Float.pi * Float(k + 1) / Float(seg)
                        m.triangle(
                            V3(q, F.top, z), V3(q + cos(t0) * 0.92, F.top + sin(t0) * 0.57, z),
                            V3(q + cos(t1) * 0.92, F.top + sin(t1) * 0.57, z), .pane, V3(0.5, 0.6, 0.5))
                    }
                    if l < 2 {
                        for k in 1..<4 {
                            let t = Float.pi * Float(k) / 4
                            m.beam(
                                V3(q + cos(t) * 0.22, F.top + sin(t) * 0.14, z), V3(q + cos(t) * 0.92, F.top + sin(t) * 0.57, z), 0.026,
                                .paint, ir)
                        }
                    }
                }
            }
        case .shut:  // roller shutter down, with what gets stuck on it
            for (l, m) in ms.enumerated() {
                m.bx(a, a + 0.16, 0, H, 0, 0.06, .wood, c)
                m.bx(b - 0.16, b, 0, H, 0, 0.06, .wood, c)
                m.bx(a, b, F.top, H, 0, 0.10, .wood, c)
                run(m, a, b, H - 0.14, Fit.cornice(0.6).map { V2($0.x + 0.09, $0.y) }, .wood, c)
                m.bx(a + 0.16, b - 0.16, F.top - 0.24, F.top, -0.04, 0.09, .zinc, V3(0.62, 0.62, 0.60))
                m.bx(a + 0.16, b - 0.16, 0, 0.10, -0.03, 0.02, .iron, V3(0.30, 0.30, 0.30))
                let n = l == 0 ? 34 : (l == 1 ? 17 : 1), h = (F.top - 0.34) / Float(n)
                for i in 0..<n {
                    let y = 0.10 + h * Float(i)
                    m.dirt = i < n / 6 ? 0.5 : 0.12
                    if l == 2 {
                        m.face(a + 0.16, b - 0.16, y, y + h, -0.01, .zinc, V3(0.66, 0.67, 0.66))
                    } else {
                        m.quad(
                            V3(a + 0.16, y, -0.022), V3(b - 0.16, y, -0.022), V3(b - 0.16, y + h * 0.62, 0.004),
                            V3(a + 0.16, y + h * 0.62, 0.004), .zinc, V3(0.66, 0.67, 0.66))
                        m.quad(
                            V3(a + 0.16, y + h * 0.62, 0.004), V3(b - 0.16, y + h * 0.62, 0.004), V3(b - 0.16, y + h, -0.022),
                            V3(a + 0.16, y + h, -0.022), .zinc, V3(0.60, 0.61, 0.60))
                    }
                }
                m.dirt = 0
                m.card(V3(-0.62, 1.36, 0.008), V3(0.42, 0.012, 0), V3(-0.010, 0.42, 0), .paper, 3)
                m.card(V3(0.42, 1.46, 0.008), V3(0.30, -0.008, 0), V3(0.008, 0.38, 0), .paper, 2)
                m.card(V3(-1.10, 1.10, 0.008), V3(0.44, 0.02, 0), V3(-0.02, 0.44, 0), .poster, 3)
                m.card(V3(-1.12, 1.56, 0.0082), V3(0.44, -0.01, 0), V3(0.01, 0.44, 0), .poster, 1, V3(0.8, 0.78, 0.74))
                if l < 2 {
                    m.text("NOUB", "Phosphate-Solid", V3(0.5, 0.82, 0.007), cap: 0.40, .flat, V3(0.05, 0.10, 0.30), l: 1)
                    m.text("bzz", "BradleyHandITCTT-Bold", V3(-0.8, 0.66, 0.0072), cap: 0.18, .flat, V3(0.40, 0.03, 0.05), l: 1)
                }
            }
        }
        // the name
        // on a stone front the letters stand on pins, clear of the keystones
        let
            y =
                F.kind == .steel
                ? (F.top + H) / 2 : (F.kind == .arch ? F.top + 0.76 : (F.top + 0.10 + H - 0.22) / 2 + (F.awning == nil ? 0 : 0.04)),
            z: Float = F.kind == .steel ? 0.056 : (F.kind == .arch ? 0.082 : 0.101)
        let two = !F.line2.isEmpty,
            room: Float = F.kind == .steel ? F.H - F.top - 0.08 : (F.kind == .arch ? 0.5 : F.H - F.top - 0.32 - 0.13),
            cap = min(F.cap, room / (two ? 1.74 : 1.1))  // letters stay clear of the frame round the board
        for (l, m) in ms.enumerated() {
            if !F.name.isEmpty {
                m.text(
                    F.name, F.font, V3(0, y + (two ? cap * 0.36 : 0), z), cap: cap, maxW: W - 0.7, depth: F.relief, spacing: F.gap,
                    F.letter, F.ink, l: l)
            }
            if two {
                m.text(
                    F.line2, F.font2, V3(0, y - cap * 0.70, z), cap: cap * 0.34, maxW: W - 0.9, spacing: 0.16,
                    F.letter == .gold ? .gold : .flat, F.ink, l: l)
            }
        }
        for i in 0..<F.lamps {
            let x = W * ((Float(i) + 0.5) / Float(F.lamps) - 0.5), y = H - 0.02, k = Fit.iron
            for (l, m) in ms.enumerated() {
                if l == 2 {
                    m.beam(V3(x, y, 0.02), V3(x, y - 0.01, 0.50), 0.018, .iron, k)
                    m.lathe(V3(x, y - 0.13, 0.50), [V2(0.085, 0), V2(0.012, 0.12)], 4, .iron, k)
                } else {
                    m.bar(
                        Craft.curve(
                            [V3(x, y, 0.12), V3(x, y + 0.14, 0.26), V3(x, y + 0.10, 0.46), V3(x, y - 0.02, 0.50)], l == 0 ? 10 : 4), .iron,
                        k, e: 2, seg: l == 0 ? 7 : 4
                    ) { _ in V2(0.009, 0.009) }
                    m.lathe(
                        V3(x, y - 0.13, 0.50), [V2(0.085, 0), V2(0.075, 0.05), V2(0.03, 0.09), V2(0.012, 0.12)], l == 0 ? 16 : 8, .iron, k)
                }
                m.lathe(V3(x, y - 0.125, 0.50), [V2(0.001, 0), V2(0.06, 0.002)], l == 0 ? 12 : 6, .lamp, V3(1, 0.8, 0.5))
            }
        }
        for m in ms.prefix(fixedFront ? 0 : 1) {
            m.joinery = false
            if hasDoor {
                let z: Float = F.kind == .arch ? -0.29 : -0.08
                m.bx(a, b, F.kind == .arch ? 3.18 : F.top - 0.01, h + 0.04, z, -0.002, wood, c, back: true)
                for (u, v) in [(a, a + 0.16), (b - 0.16, b)] {
                    m.bx(u, v, 0, h, z, -0.001, wood, c, back: true)
                }
            }
        }
        if let k = F.awning { awning(ms, W - 0.24, y: F.top + 0.16, reach: F.reach, k, F.stripe, F.valance, F.font) }
        return ms
    }
}

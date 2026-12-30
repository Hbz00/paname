import simd
import Foundation

/// What sets a public building apart from the houses beside it: a base course, a ground floor of dressed blocks with open joints, flat pilasters or crowned windows above, a gable over the middle of a long front, tall dormers and chimneys in rows.
/// It lies on the wall that TownFront builds, and its plain version is part of the front as it is seen from afar.
extension TownFront {
    var grand: Bool { v.family == .civic && plan.observed?.hasNewWindows != true && !v.floors.isEmpty && W > 5 }
    /// has it pilasters? Only where the wall between two windows is wide enough for them
    var ordered: Bool { grand && seed >> 6 % 5 < 3 && zip(plan.axes, plan.axes.dropFirst()).allSatisfy { $1 - $0 > plan.wide + 1.25 } }
    /// middles of its pilasters: one between every two windows, one at each end
    var piers: [Float] {
        if !ordered || plan.axes.count < 2 { return [] }
        var o: [Float] = zip(plan.axes, plan.axes.dropFirst()).map { ($0 + $1) / 2 }
        let a = plan.axes[0] - plan.wide / 2, b = W - plan.axes.last! - plan.wide / 2
        if a > 1.0 { o.insert(min(0.36, a / 2), at: 0) }
        if b > 1.0 { o.append(W - min(0.36, b / 2)) }
        return o.filter { !plan.broken($0, 0.7) }
    }
    /// the gable over the middle of a long front: its middle and half its width
    var gable: (s: Float, half: Float)? {
        if !grand || !first || W < 34 || steep == 0 || plan.axes.count < 9 { return nil }
        let n = plan.axes.count, k = n / 2, wide = n > 16 ? 2 : 1, a = plan.axes[k - wide], b = plan.axes[k + wide],
            half = (b - a) / 2 + 1.7, s = (a + b) / 2
        if s - half < 1 || s + half > W - 1 || run.piece(s - half) != run.piece(s + half) || half > 9 { return nil }
        return (s, half)
    }

    /// four corners in any order round, turned so that it faces n
    private func face(_ m: Mesh, _ a: V3, _ b: V3, _ c: V3, _ d: V3, _ n: V3, _ mat: M, _ k: V3) {
        if simd_dot(simd_cross(b - a, c - a), n) >= 0 { m.quad(a, b, c, d, mat, k, n: n) } else { m.quad(d, c, b, a, mat, k, n: n) }
    }
    /// a flat piece of stone that stands z out of the wall: face, ends, top and underside. It follows the bends of the front. edge: where the narrow sides of a thin piece go, which nobody sees from afar
    func slab(
        _ m: Mesh, _ a: Float, _ b: Float, _ y0: Float, _ y1: Float, _ z: Float, _ c: V3, _ mat: M = .plain, ends: Bool = true,
        under: Bool = true, edge: Mesh? = nil, splash: Bool = false
    ) {
        let e0 = edge ?? m
        let a = max(a, 0), b = min(b, W)
        if b - a < 0.02 || y1 - y0 < 0.01 { return }
        var x = a
        let up = V3(0, 1, 0)
        for q in run.s.dropFirst() where q > a + 0.01 {
            let e = q > b - 0.01 ? b : q
            if e <= x { break }
            let k = run.piece((x + e) / 2), o = v3(-perp(run.dir(k)), 0)
            if splash {
                let l = min(y1 - 0.001, pavement(x) + 0.25), r = min(y1 - 0.001, pavement(e) + 0.25)
                m.quad(P(e, y0, z), P(x, y0, z), P(x, l, z), P(e, r, z), mat, splashed(c), n: o, col2: c)
                face(m, P(e, r, z), P(x, l, z), P(x, y1, z), P(e, y1, z), o, mat, c)
            } else {
                face(m, P(e, y0, z), P(x, y0, z), P(x, y1, z), P(e, y1, z), o, mat, c)
            }
            face(e0, P(x, y1, 0), P(e, y1, 0), P(e, y1, z), P(x, y1, z), up, mat, c * 0.92)
            if under { face(e0, P(x, y0, 0), P(e, y0, 0), P(e, y0, z), P(x, y0, z), -up, mat, c * 0.62) }
            x = e
            if e >= b { break }
        }
        if ends {
            let l = v3(run.dir(run.piece(a + 0.01)), 0), r = v3(run.dir(run.piece(b - 0.01)), 0)
            face(e0, P(a, y0, 0), P(a, y1, 0), P(a, y1, z), P(a, y0, z), -l, mat, c * 0.86)
            face(e0, P(b, y0, 0), P(b, y1, 0), P(b, y1, z), P(b, y0, z), r, mat, c * 0.86)
        }
    }
    /// a small roof of stone: a triangle that stands z out of the wall over [a, b], h high
    private func peak(_ m: Mesh, _ a: Float, _ b: Float, _ y: Float, _ h: Float, _ z: Float, _ c: V3) {
        let s = (a + b) / 2, o = v3(-perp(run.dir(run.piece(s))), 0), d = v3(run.dir(run.piece(s)), 0), t: Float = 0.11, L = (b - a) / 2,
            n = simd_normalize(V3(0, L, 0) + d * h), q = simd_normalize(V3(0, L, 0) - d * h)
        let A = P(a, y, z * 0.4), B = P(b, y, z * 0.4), T = P(s, y + h, z * 0.4)
        face(m, A, B, T, T, o, .plain, c * 0.96)
        for (e, k, up) in [(a, Float(1), q), (b, -1, n)] {
            _ = k
            let p0 = P(e, y, 0), p1 = P(e, y, z), t0 = P(s, y + h, 0), t1 = P(s, y + h, z), D = V3(0, t, 0)
            face(m, p0 + D, p1 + D, t1 + D, t0 + D, up, .plain, c * 0.92)
            face(m, p1, p1 + D, t1 + D, t1, o, .plain, c)
            face(m, p0, p1, t1, t0, -up, .plain, c * 0.6)
        }
    }

    /// parts of the front between y0 and y1 that no opening touches; clear: how far to stay away from its sides and its top
    func solid(_ holes: [(Float, Float, Float, Float)], _ y0: Float, _ y1: Float, _ clear: Float, over: Float = 0.24) -> [(
        Float, Float
    )] {
        var x: Float = 0, o: [(Float, Float)] = []
        for h in holes.filter({ $0.2 - 0.14 < y1 && $0.3 + over > y0 }).sorted(by: { $0.0 < $1.0 }) {
            if h.0 - clear > x + 0.16 { o.append((x, h.0 - clear)) }
            x = max(x, h.1 + clear)
        }
        if W > x + 0.16 { o.append((x, W)) }
        return o
    }

    /// the gable with its two slopes, the wall in it and the moulding along its edges
    func crown(_ m: Mesh, near: Bool) {
        guard let g = gable else { return }
        let c = look.stone, h = g.half * 0.44, y = v.eaves + 0.03, z = brim * 0.55, s = g.s, k = run.piece(s), d = v3(run.dir(k), 0),
            o = v3(-perp(run.dir(k)), 0), back: Float = -(h / 0.72 + 0.5), over: Float = 0.30
        let A = P(s - g.half, y, z), B = P(s + g.half, y, z), T = P(s, y + h, z)
        face(m, A, B, T, T, o, .ashlar, look.tone)
        let n0 = simd_normalize(V3(0, g.half, 0) - d * h), n1 = simd_normalize(V3(0, g.half, 0) + d * h)
        for (e, n) in [(s - g.half - 0.25, n0), (s + g.half + 0.25, n1)] {
            let y0 = y - 0.25 * h / g.half, lift = V3(0, 0.30, 0)
            func Q(_ x: Float, _ yy: Float, _ zz: Float) -> V3 { P(x, yy, zz) + lift }
            face(
                m, Q(e, y0, z + over), Q(s, y + h, z + over), Q(s, y + h, back), Q(e, y0, back), n, look.flat == .zinc ? .zinc : .slate,
                look.rc)
            face(m, P(e, y0, z + over), P(s, y + h, z + over), Q(s, y + h, z + over), Q(e, y0, z + over), o, .plain, c)
            face(m, P(e, y0, z), P(s, y + h, z), P(s, y + h, z + over), P(e, y0, z + over), -n, .plain, c * 0.62)
        }
        if near {  // a round window in a ring of stone, and the lower edge of the gable
            let r = min(0.62, h * 0.27), q = P(s, y + h * 0.40, z + 0.02), N = 20
            for i in 0..<N {
                let a = Float(i) / Float(N) * 2 * .pi, b = Float(i + 1) / Float(N) * 2 * .pi
                func R(_ t: Float, _ r: Float, _ out: Float) -> V3 { q + d * (cos(t) * r) + V3(0, sin(t) * r, 0) + o * out }
                face(m, R(a, r, 0.05), R(b, r, 0.05), R(b, r * 1.32, 0.05), R(a, r * 1.32, 0.05), o, .plain, c)
                face(
                    m, R(a, r * 1.32, 0), R(b, r * 1.32, 0), R(b, r * 1.32, 0.05), R(a, r * 1.32, 0.05),
                    d * cos((a + b) / 2) + V3(0, sin((a + b) / 2), 0), .plain, c * 0.85)
                face(m, R(0, 0, 0), R(a, r, 0), R(b, r, 0), R(b, r, 0), o, .glassWin, V3(0.05, 0.05, 0.055))
            }
        }
    }

    /// the plain version, for the distance: pilasters and the gable
    func grandFar(_ m: Mesh) {
        if !grand { return }
        for x in piers { slab(m, x - 0.27, x + 0.27, v.y1, v.top, 0.09, look.stone, ends: false, under: false) }
        crown(m, near: false)
    }

    /// a rendered house stands on a skirting of stone or of darker, harder render, where the rain splashes up
    func skirting(_ m: Mesh, _ edge: Mesh, _ foot: Float, splash: Bool) {
        if grand || look.foot == .ashlar || look.family == .modern { return }
        let k = Float(seed >> 23 & 15) / 15, y = foot + 0.30 + 0.34 * k, dressed = seed >> 29 & 1 == 0,
            c: V3 = dressed ? look.stone * 0.80 : look.tone * V3(0.62, 0.61, 0.60)
        m.dirt = 0.30 * look.wear + 0.08
        edge.dirt = m.dirt
        for (a, b) in solid(plan.items.map(hole), low, y, 0.05) {
            slab(m, a, b, low - 0.4, y, 0.032, c, dressed ? .ashlar : look.foot, under: false, edge: edge, splash: splash)
        }
        m.dirt = 0
        edge.dirt = 0
    }

    // The open joints between courses cannot carry a number plate.
    func courses(_ foot: Float) -> (bottom: Float, count: Int, height: Float) {
        let y0 = foot + 0.66, y1 = v.y1 - 0.32, n = max(1, Int(((y1 - y0) / 0.46).rounded()))
        return (y0, n, (y1 - y0) / Float(n))
    }

    /// the whole of it
    func grandNear(_ m: Mesh, _ edge: Mesh, _ foot: Float, splash: Bool) {
        if !grand { return }
        let c = look.stone, holes = plan.items.map(hole), worn = look.wear
        m.dirt = 0.22 * worn
        // base course, and the ground floor in courses of dressed blocks with open joints between them
        for (a, b) in solid(holes, low, foot + 0.60, 0.27) {
            slab(m, a, b, low - 0.4, foot + 0.52, 0.085, c * 0.86, .ashlar, under: false, splash: splash)
            slab(m, a, b, foot + 0.52, foot + 0.60, 0.115, c * 0.94)
        }
        let (y0, n, h) = courses(foot)
        m.dirt = 0.12 * worn
        edge.dirt = m.dirt
        for k in 0..<n {
            let a = y0 + h * Float(k)
            for (p, q) in solid(holes, a, a + h, 0.27) {
                slab(m, p, q, a + 0.018, a + h - 0.018, 0.038, c * (k % 2 == 0 ? 0.97 : 1.0), .ashlar, edge: edge)
            }
        }
        edge.dirt = 0
        // pilasters through all upper floors, each with a foot and a head
        let b0 = v.y1 + 0.14, b1 = v.top - 0.32
        for x in piers {
            slab(m, x - 0.36, x + 0.36, b0, b0 + 0.42, 0.15, c)
            slab(m, x - 0.32, x + 0.32, b0 + 0.42, b0 + 0.52, 0.125, c)
            slab(m, x - 0.27, x + 0.27, b0 + 0.52, b1 - 0.46, 0.10, c, under: false)
            slab(m, x - 0.30, x + 0.30, b1 - 0.46, b1 - 0.40, 0.13, c)
            slab(m, x - 0.27, x + 0.27, b1 - 0.40, b1 - 0.20, 0.105, c, under: false)
            slab(m, x - 0.31, x + 0.31, b1 - 0.20, b1 - 0.10, 0.14, c)
            slab(m, x - 0.36, x + 0.36, b1 - 0.10, b1, 0.18, c)
        }
        // windows: a panel below, a head on two brackets above; on the first floor small gables, on the one under the roof only a flat head
        let room = zip(plan.axes, plan.axes.dropFirst()).map { $1 - $0 }.min() ?? 9,
            side = min(0.30, (room - plan.wide) / 2 - (ordered ? 0.42 : 0.12))
        if side < 0.12 {
            m.dirt = 0
            return
        }
        for (f, q) in v.floors.enumerated() {
            let sill = q.y + q.sill, head = sill + q.tall, space = q.y + q.h - head, last = f == v.floors.count - 1 && f > 0
            for x in plan.axes where x > plan.wide / 2 + 0.3 && W - x > plan.wide / 2 + 0.3 {
                let w = plan.wide / 2
                if q.sill > 0.42 { slab(m, x - w, x + w, q.y + 0.16, sill - 0.15, 0.035, c * 0.97, under: false, edge: edge) }
                if last || space < 0.62 { continue }
                let y = head + 0.24
                slab(m, x - w - side, x + w + side, y, y + 0.16, 0.05, c, under: false)
                for e in [x - w - side + 0.02, x + w + side - 0.16] { slab(m, e, e + 0.14, head - 0.06, y + 0.16, 0.13, c) }
                slab(m, x - w - side - 0.05, x + w + side + 0.05, y + 0.16, y + 0.26, 0.24, c)
                if f == 0 && space > 0.98 { peak(m, x - w - side - 0.05, x + w + side + 0.05, y + 0.26, min(0.46, space - 0.62), 0.22, c) }
            }
        }
        m.dirt = 0
        crown(m, near: true)
    }
}

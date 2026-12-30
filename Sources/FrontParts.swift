import Foundation
import simd

// The same dies are used for the whole district. X runs to the viewer's right,
// +Z out into the street. Window and bay models have a one metre opening.
enum FrontPart: Hashable {
    case leaf(Int), guardrail(FrontSurvey.Pattern), hood(FrontSurvey.Hood), cap(FrontSurvey.Crown), carving(FrontSurvey.Relief)
    case sash(Int), jamb(FrontSurvey.Frame), oriel(FrontSurvey.Bay.Metal)
    case fold, canopy, pilaster, balcony, bracket, grille
    case wing(Int, Bool), knob, post
    case shaft(Bool), plinth, glazing, capital(FrontSurvey.Order)
    static var all: [Self] {
        var list: [Self] = [
            .fold, .leaf(1), .leaf(2), .leaf(3), .canopy, .pilaster, .balcony, .bracket, .grille, .oriel(.stone), .oriel(.iron)
        ]
        list += FrontSurvey.Pattern.allCases.map(Self.guardrail)
        list += FrontSurvey.Hood.allCases.dropFirst().map(Self.hood)
        list += FrontSurvey.Crown.allCases.map(Self.cap)
        list += FrontSurvey.Relief.allCases.map(Self.carving)
        list += (0...4).map(Self.sash)
        list += (0...4).flatMap { [.wing($0, false), .wing($0, true)] } + [.wing(5, false), .wing(6, false), .knob, .post]
        list += [.shaft(false), .shaft(true), .plinth, .glazing] + FrontSurvey.Order.allCases.map(Self.capital)
        list += [.jamb(.none), .jamb(.flat), .jamb(.moulded), .jamb(.stone)]
        return list
    }
    static let white = V3(repeating: Float(1)), iron = Town.HouseKit.iron
    func draw(_ m: Mesh, _ level: Int) {
        let c = Self.white, black = Self.iron, close = level == 0, far = level >= 2
        m.tint = 1
        switch self {
        case .guardrail(let kind): fence(m, kind, level)
        case .shaft, .plinth, .capital, .glazing: column(m, level)
        case .wing(let style, let wide): wing(m, style, wide, level)
        case .knob: knob(m)
        case .post:
            m.bx(-0.17, 0.17, 0, 0.93, -0.17, 0.17, .plain, c)
            if !far {
                m.bx(-0.20, 0.20, 0, 0.14, -0.20, 0.20, .plain, c)
                m.bx(-0.21, 0.21, 0.93, 1.03, -0.21, 0.21, .plain, c)
            }
        case .carving(let kind): carve(m, kind, level)
        case .hood(let kind): hood(m, kind, level)
        case .cap(let kind): roof(m, kind, level)
        case .oriel(let kind): bay(m, kind, level)
        case .sash(let style):
            // Narrow fixed lights at the sides of studio frames. Ribbon units
            // repeat end to end, so the meeting stile is half the width.
            m.tint = 0
            m.ao = 0.87
            m.quad(
                V3(-0.5, 0, -0.18), V3(0.5, 0, -0.18), V3(0.5, 1, -0.18), V3(-0.5, 1, -0.18), .window, c,
                uv: (V2(0.32, 0.14), V2(0.68, 0.14), V2(0.68, 0.88), V2(0.32, 0.88)))
            m.tint = 1
            m.ao = 1
            let columns = [2, 4, 1, 5, 2][style], rows = [3, 6, 1, 5, 1][style]
            let t: Float = style == 2 || style == 3 ? 0.016 : 0.046
            func wood(_ a: Float, _ b: Float, _ y: Float, _ z: Float, _ front: Float) {
                if close {
                    m.bx(a, b, y, z, -0.18, front, .wood, c, top: false, bottom: false)
                } else {
                    m.face(a, b, y, z, front, .wood, c)
                }
            }
            for x: Float in [-0.5, 0.5 - t] { wood(x, x + t, 0, 1, -0.129) }
            for y: Float in [0, 0.969] { wood(-0.5 + t, 0.5 - t, y, y + 0.031, -0.132) }
            for i in 1..<columns {
                let centre = i * 2 == columns, x = Float(i) / Float(columns) - 0.5
                if far && !centre { continue }
                let a: Float = centre ? 0.031 : 0.009
                wood(x - a, x + a, 0.031, 0.969, centre ? -0.121 : -0.153)
            }
            if !far {
                for i in 1..<rows {
                    let y = Float(i) / Float(rows)
                    m.face(-0.5 + t, 0.5 - t, y - 0.006, y + 0.006, -0.157, .wood, c)
                }
                if close && columns > 1 {
                    m.tint = 0
                    m.bx(-0.009, 0.014, 0.42, 0.48, -0.121, -0.095, .iron, black)
                }
            }
        case .jamb(let frame):
            m.ao = 0.74
            for sign: Float in [-1, 1] {
                let x = sign * 0.5
                m.quad(V3(x, 0, 0), V3(x, 1, 0), V3(x, 1, -0.18), V3(x, 0, -0.18), .plain, c, n: V3(-sign, 0, 0))
            }
            for y: Float in [0, 1] {
                m.quad(V3(-0.5, y, 0), V3(0.5, y, 0), V3(0.5, y, -0.18), V3(-0.5, y, -0.18), .plain, c, n: V3(0, 1 - 2 * y, 0))
            }
            m.ao = 1
            let wide: Float = frame == .none ? 0 : frame == .stone ? 0.146 : 0.10
            if frame != .none {
                let depth: Float = frame == .stone ? 0.084 : 0.039
                for x: Float in [-0.5 - wide, 0.5] {
                    if far {
                        m.face(x, x + wide, 0, 1, 0.023, .plain, c)
                    } else {
                        m.bx(x, x + wide, 0, 1, 0, depth, .plain, c, top: false, bottom: false)
                        if close && frame == .moulded {
                            m.bx(x + 0.022, x + 0.049, 0, 1, depth, depth + 0.03, .plain, c)
                        }
                        if close && frame == .stone {
                            for y: Float in [0, 0.88] { m.bx(x - 0.01, x + wide + 0.01, y, y + 0.12, 0, 0.106, .plain, c) }
                        }
                    }
                }
                if far {
                    m.face(-0.5 - wide, 0.5 + wide, 1, 1.052, 0.023, .plain, c)
                } else {
                    m.bx(-0.5 - wide, 0.5 + wide, 1, 1.052, 0, depth, .plain, c)
                }
            }
            let e = 0.54 + wide
            if close {
                m.mould(-e, e, [V2(0, -0.047), V2(0.055, -0.047), V2(0.074, -0.026), V2(0.122, -0.021), V2(0.122, 0), .zero], .plain, c)
            } else {
                m.face(-e, e, -0.04, 0, 0.048, .plain, c)
            }
        case .fold:
            for sign: Float in [-1, 1] {
                let x = sign * 0.447
                if far {
                    m.face(x - 0.05, x + 0.05, 0, 1, -0.01, .wood, c)
                    continue
                }
                for j in 0..<3 {
                    let z = Float(j) * 0.043 - 0.12
                    m.bx(x - 0.05, x + 0.05, 0, 1, z, z + 0.026, .wood, c)
                }
                if close {
                    for i in 0..<23 {
                        let y = Float(i) / 23
                        m.quad(
                            V3(x - 0.036, y, 0.009), V3(x + 0.036, y, 0.009), V3(x + 0.036, y + 0.038, -0.007),
                            V3(x - 0.036, y + 0.038, -0.007), .wood, c * 0.79)
                    }
                }
            }
        case .leaf(let layers):
            // One shutter leaf flat on the wall, one unit wide. Short of room it is folded, two or three layers thick.
            let front = Float(layers) * 0.030
            if far {
                m.face(-0.5, 0.5, 0, 1, front, .wood, c)
                break
            }
            for k in 0..<layers {
                let z = 0.006 + Float(k) * 0.030
                m.bx(-0.5, 0.5, 0.004, 0.996, z, z + 0.024, .wood, c)
            }
            if close {
                for i in 0..<23 {
                    let y = 0.012 + Float(i) / 23 * 0.98
                    m.quad(
                        V3(-0.39, y, front + 0.008), V3(0.39, y, front + 0.008), V3(0.39, y + 0.037, front - 0.004),
                        V3(-0.39, y + 0.037, front - 0.004), .wood, c * 0.79)
                }
            }
        case .grille:
            m.tint = 0
            let n = far ? 4 : 8
            for j in 1..<n {
                let x = Float(j) / Float(n) - 0.5
                if close {
                    m.bx(x - 0.009, x + 0.009, 0, 1, -0.055, -0.031, .iron, black, back: true)
                } else {
                    m.face(x - 0.013, x + 0.013, 0, 1, -0.03, .iron, black)
                }
            }
            for y: Float in [0.15, 0.75] { m.face(-0.5, 0.5, y, y + 0.016, -0.026, .iron, black) }
        case .balcony:
            if close {
                m.mould(
                    -0.5, 0.5,
                    [
                        V2(-0.02, -0.215), V2(0.53, -0.215), V2(0.57, -0.17), V2(0.615, -0.16), V2(0.63, -0.085),
                        V2(0.66, -0.075), V2(0.66, 0), V2(-0.02, 0)
                    ], .plain, c)
            } else {
                m.bx(-0.5, 0.5, -0.17, 0, -0.01, 0.66, .plain, c)
            }
        case .bracket:
            m.mould(
                -0.095, 0.095,
                close
                    ? [
                        V2(0, -0.52), V2(0.13, -0.52), V2(0.16, -0.46), V2(0.15, -0.38), V2(0.26, -0.22),
                        V2(0.39, -0.16), V2(0.46, -0.13), V2(0.46, 0), .zero
                    ] : [V2(0, -0.46), V2(0.41, 0), .zero], .plain, c)
        case .pilaster:
            if far {
                m.face(-0.5, 0.5, 0, 1, 0.11, .plain, c)
                return
            }
            m.bx(-0.39, 0.39, 0, 1, 0, 0.116, .plain, c)
            for y: Float in [0, 0.95] {
                m.bx(-0.46, 0.46, y, y + 0.05, 0, 0.16, .plain, c)
                m.bx(-0.5, 0.5, y + 0.017, y + 0.034, 0.16, 0.21, .plain, c)
            }
            if close {
                for k in -2...2 {
                    let x = Float(k) * 0.14
                    m.bx(x - 0.038, x + 0.038, 0.05, 0.95, 0.116, 0.139, .plain, c)
                }
            }
        case .canopy:
            m.tint = 0
            m.quad(V3(-0.5, -0.2, 1.14), V3(0.5, -0.2, 1.14), V3(0.5, 0, 0), V3(-0.5, 0, 0), .pane, V3(0.36, 0.56, 0.53))
            m.bx(-0.5, 0.5, -0.25, -0.19, 1.12, 1.16, .iron, black, back: true)
            for x: Float in [-0.49, 0, 0.49] {
                m.beam(V3(x, -0.024, 0), V3(x, -0.224, 1.14), 0.038, .iron, black)
                if close && x != 0 { m.beam(V3(x, 0.48, 0), V3(x, -0.16, 0.99), 0.025, .iron, black) }
            }
        }
    }
}

extension FrontPart {
    // A ribbon of forged iron, or the high edge of a carving. Use a thin
    // face for the filigree and leave thickness to the posts and handrail.
    private func stroke(_ m: Mesh, _ a: V2, _ b: V2, _ t: Float, _ z: Float, _ mat: M, _ colour: V3) {
        let n = perp(norm(b - a)) * t * 0.5
        m.quad(V3(a - n, z), V3(b - n, z), V3(b + n, z), V3(a + n, z), mat, colour, n: V3(0, 0, 1))
    }
    /// A forged bar with an edge towards the street: seen along the front it is as wide as from before it. A flat strip would vanish there.
    private func forged(_ m: Mesh, _ a: V2, _ b: V2, _ t: Float, _ close: Bool) {
        let n = perp(norm(b - a)) * t * 0.5, z = V3(0, 0, t * 0.5), c = Self.iron
        let l = (V3(a - n, 0) - z, V3(b - n, 0) - z), r = (V3(a + n, 0) - z, V3(b + n, 0) - z), top = (V3(a, 0) + z, V3(b, 0) + z)
        m.quad(l.0, l.1, top.1, top.0, .iron, c)
        m.quad(top.0, top.1, r.1, r.0, .iron, c)
        if close { m.quad(r.0, r.1, l.1, l.0, .iron, c) }
    }
    private func fence(_ m: Mesh, _ kind: FrontSurvey.Pattern, _ l: Int) {
        let stone = kind == .stone, c = stone ? Self.white : Self.iron, mat: M = stone ? .plain : .iron
        m.tint = stone ? 1 : 0
        let t: Float = stone ? 0.125 : 0.037
        if l == 2 {
            m.face(-0.5, 0.5, 1 - t, 1, 0, mat, c)
            if stone {
                for i in -2...2 {
                    let x = Float(i) * 0.2
                    m.face(x - 0.052, x + 0.052, 0, 1 - t, 0, mat, c)
                }
            } else {
                m.quad(
                    V3(-0.5, 0, 0), V3(0.5, 0, 0), V3(0.5, 1 - t, 0), V3(-0.5, 1 - t, 0), .rail, c,
                    uv: (V2(0, 1), V2(1, 1), V2(1, 0), V2(0, 0)))
            }
            return
        }
        let depth: Float = stone ? 0.092 : 0.024
        for y: Float in [0, 1 - t] { m.bx(-0.5, 0.5, y, y + t, -depth, depth, mat, c, back: true) }
        if stone {
            let shape: [V2] = [
                V2(0.079, t), V2(0.079, 0.21), V2(0.055, 0.24), V2(0.088, 0.34), V2(0.084, 0.42), V2(0.035, 0.68),
                V2(0.054, 0.73), V2(0.043, 0.78), V2(0.08, 0.81), V2(0.08, 1 - t)
            ]
            for i in -2...2 {
                let p = V3(Float(i) * 0.2, 0, 0)
                m.lathe(p, l == 0 ? shape : [shape[0], shape[3], shape[5], shape[9]], l == 0 ? 6 : 4, mat, c)
            }
            return
        }
        let close = l == 0, coarse = l == 3
        func line(_ a: V2, _ b: V2, _ w: Float = 0.021) { forged(m, a, b, w, close) }
        func path(_ n: Int, _ w: Float = 0.021, _ p: (Float) -> V2) {
            for j in 0..<n { line(p(Float(j) / Float(n)), p(Float(j + 1) / Float(n)), w) }
        }
        let n = kind == .bars ? 9 : kind == .modern ? 2 : 4, step = 1 / Float(n), low: Float = 0.155, high: Float = 0.845
        for i in 0...n {
            let x = (Float(i) / Float(n) - 0.5) * 0.98
            line(V2(x, t), V2(x, 1 - t), 0.019)
            if i == n || kind == .bars || kind == .modern { continue }
            let mid = x + step * 0.49
            if coarse {
                // one leaning face to a stroke, every other one to the other side: of those, half are seen from along the street
                var turn: Float = 1
                func leaf(_ a: V2, _ b: V2) {
                    let n = perp(norm(b - a)) * 0.0125, z = V3(0, 0, 0.010 * turn)
                    m.quad(V3(a - n, 0) - z, V3(b - n, 0) - z, V3(b + n, 0) + z, V3(a + n, 0) + z, .iron, c)
                    turn = -turn
                }
                for y in [t, high] {
                    leaf(V2(x, y), V2(x + step, y + 0.118))
                    leaf(V2(x, y + 0.118), V2(x + step, y))
                }
                for sign: Float in [-1, 1] {
                    if kind == .geometric {
                        for side: Float in [-1, 1] { leaf(V2(mid, 0.5 + sign * 0.33), V2(mid + side * 0.112, 0.5)) }
                        continue
                    }
                    let ring = kind == .rings, n = ring ? 6 : 5
                    let p = (0...n).map { j -> V2 in
                        let k = Float(j) / Float(n), a = k * (ring ? 2 : 2.3) * .pi, r = ring ? 1 : 1 - 0.6 * k
                        return V2(mid + sign * sin(a) * 0.112 * r, 0.5 + sign * (0.172 - cos(a) * 0.168 * r))
                    }
                    for j in 0..<n { leaf(p[j], p[j + 1]) }
                }
                continue
            }
            // a narrow border below and above, filled with flat loops
            for y in [(t + low) / 2, (high + 1 - t) / 2] {
                path(close ? 8 : 4, 0.017) { V2(mid + sin($0 * 2 * .pi) * 0.098, y - cos($0 * 2 * .pi) * 0.046) }
            }
            for sign: Float in [-1, 1] {
                switch kind {
                case .geometric:
                    let y = 0.5 + sign * 0.3
                    for side: Float in [-1, 1] {
                        line(V2(mid, y), V2(mid + side * 0.112, 0.5))
                        line(V2(mid, 0.5 + sign * 0.15), V2(mid + side * 0.056, 0.5), 0.017)
                    }
                    line(V2(x, y), V2(mid, 0.5 + sign * 0.345), 0.017)
                    line(V2(mid, 0.5 + sign * 0.345), V2(x + step, y), 0.017)
                case .rings:
                    path(close ? 12 : 8) { V2(mid + sin($0 * 2 * .pi) * 0.106, 0.5 + sign * (0.171 - cos($0 * 2 * .pi) * 0.155)) }
                    if close { path(8, 0.017) { V2(mid + sin($0 * 2 * .pi) * 0.052, 0.5 + sign * (0.171 - cos($0 * 2 * .pi) * 0.082)) } }
                default:
                    // two scrolls that roll in from the middle, one to each side
                    path(close ? 14 : 9) {
                        let a = $0 * 2.7 * .pi, r = 1 - 0.74 * $0
                        return V2(mid + sign * sin(a) * 0.112 * r, 0.5 + sign * (0.172 - cos(a) * 0.168 * r))
                    }
                }
            }
        }
        if kind == .bars || kind == .modern {
            if kind == .modern { for j in 1...4 { line(V2(-0.5, Float(j) * 0.19), V2(0.5, Float(j) * 0.19), 0.016) } }
            return
        }
        for y in [low, high] { line(V2(-0.5, y), V2(0.5, y), 0.024) }
    }

    private func hood(_ m: Mesh, _ kind: FrontSurvey.Hood, _ l: Int) {
        let c = Self.white
        if kind == .key {
            m.quad(V3(-0.085, 0, 0.15), V3(0.085, 0, 0.15), V3(0.13, 0.27, 0.15), V3(-0.13, 0.27, 0.15), .plain, c)
            if l < 2 {
                for s: Float in [-1, 1] {
                    m.quad(
                        V3(s * 0.085, 0, 0), V3(s * 0.085, 0, 0.15), V3(s * 0.13, 0.27, 0.15), V3(s * 0.13, 0.27, 0), .plain, c,
                        n: V3(s, 0, 0))
                }
                m.bx(-0.145, 0.145, 0.27, 0.316, 0, 0.17, .plain, c)
                m.bx(-0.085, 0.085, -0.024, 0, 0, 0.15, .plain, c)
            }
            return
        }
        if l == 0 {
            m.mould(
                -0.68, 0.68, [.zero, V2(0.105, 0), V2(0.12, 0.04), V2(0.18, 0.08), V2(0.21, 0.082), V2(0.21, 0.135), V2(0, 0.135)], .plain,
                c)
        } else {
            m.face(-0.68, 0.68, 0, 0.13, 0.15, .plain, c)
        }
        if kind == .flat { return }
        let n = kind == .triangle ? 2 : l == 0 ? 16 : 6
        func point(_ k: Int) -> V3 {
            let u = Float(k) * 2 / Float(n) - 1
            return V3(u * 0.66, 0.13 + 0.29 * (1 - u * u), 0.10)
        }
        for k in 0..<n {
            let a = point(k), b = point(k + 1), d = V3(0, 0.083, 0), z = V3(0, 0, 0.108)
            let p = V3(0, 0.13, 0.10)
            m.triangle(p, b, a, .plain, c * 0.88)
            m.quad(a + z, b + z, b + z + d, a + z + d, .plain, c)
            if l < 2 {
                m.quad(a, b, b + z, a + z, .plain, c)
                m.quad(a + d + z, b + d + z, b + d - z, a + d - z, .plain, c)
            }
        }
    }
    private func roof(_ m: Mesh, _ kind: FrontSurvey.Crown, _ l: Int) {
        let c = Self.white
        if kind == .gable || kind == .pediment {
            let h: Float = kind == .gable ? 0.52 : 0.24
            let a = V3(-0.5, 0, 0.16), b = V3(0.5, 0, 0.16), top = V3(0, h, 0.16), back = V3(0, 0, -0.74)
            m.triangle(a, b, top, .plain, c)
            m.triangle(b + back, a + back, top + back, .plain, c)
            m.quad(a, a + back, b + back, b, .plain, c)
            for (p, q) in [(a, top), (top, b)] {
                m.quad(p, q, q + back, p + back, .zinc, c, n: simd_normalize(V3(p.x + q.x, 0.5, 0)))
                if l < 2 { m.beam(p, q, 0.045, .plain, c) }
            }
            if l == 0 { m.bx(-0.53, 0.53, -0.025, 0.04, 0, 0.21, .plain, c) }
            return
        }
        let dome = kind == .dome, h: Float = dome ? 0.65 : 1.08
        let profile: [V2] =
            dome
            ? [
                V2(0.48, 0), V2(0.5, 0.09), V2(0.46, 0.13), V2(0.455, 0.28), V2(0.413, 0.4),
                V2(0.32, 0.51), V2(0.19, 0.59), V2(0.049, h)
            ] : [V2(0.45, 0), V2(0.50, 0.068), V2(0.418, 0.14), V2(0.048, h)]
        let o = V3(0, 0, -0.25), n = l == 0 ? 20 : 10
        m.tint = 0
        let metal = V3(0.48, 0.52, 0.58)
        m.lathe(o, profile, n, .zinc, metal, flatShade: !dome)
        m.cyl(o + V3(0, h + 0.055, 0), 0.05, 0.11, 8, .zinc, metal, r2: 0.015)
        m.cyl(o, 0.48, 0.03, n, .zinc, metal)
        if l == 0 {
            for i in 0..<10 {
                let a = Float(i) * Float.pi / 5, d = V3(cos(a), 0, sin(a))
                func at(_ p: V2) -> V3 { o + d * p.x + V3(0, p.y, 0) }
                for (p, q) in zip(profile, profile.dropFirst()) { m.beam(at(p), at(q), 0.009, .zinc, metal * 1.18) }
            }
        }
    }

    private func bay(_ m: Mesh, _ kind: FrontSurvey.Bay.Metal, _ l: Int) {
        let c = Self.white, metal = kind == .iron, mat: M = metal ? .iron : .plain
        let path: [V2] = [V2(-0.5, -0.01), V2(-0.37, 1), V2(0.37, 1), V2(0.5, -0.01)]
        for (k, p) in path.dropLast().enumerated() {
            let q = path[k + 1], d = q - p, o = norm(perp(d))
            func at(_ x: Float, _ y: Float, _ z: Float) -> V3 { v3(p + d * x + o * z, y) }
            func face(_ a: Float, _ b: Float, _ y: Float, _ h: Float, _ z: Float, _ material: M, _ col: V3) {
                m.quad(at(a, y, z), at(b, y, z), at(b, h, z), at(a, h, z), material, col, n: v3(o, 0))
            }
            let s: Float = metal ? 0.036 : 0.091, bottom: Float = metal ? 0.11 : 0.23
            face(0, 1, 0, bottom, 0, mat, c)
            face(0, 1, 0.91, 1, 0, mat, c)
            for x: Float in [0, 1 - s] { face(x, x + s, bottom, 0.91, 0, mat, c) }
            m.tint = 0
            let z: Float = l == 2 ? 0 : -0.038
            face(s, 1 - s, bottom, 0.91, z, .glassWin, V3(0.066, 0.092, 0.11))
            m.tint = 1
            if l == 2 { continue }
            for x: Float in [s, 1 - s] {
                m.quad(at(x, bottom, 0), at(x, 0.91, 0), at(x, 0.91, z), at(x, bottom, z), mat, c, n: v3(norm(d) * (x == s ? 1 : -1), 0))
            }
            for y: Float in [bottom, 0.91] {
                m.quad(at(s, y, 0), at(1 - s, y, 0), at(1 - s, y, z), at(s, y, z), mat, c, n: V3(0, y == bottom ? 1 : -1, 0))
            }
            let n = k == 1 ? 4 : 2
            for i in 1..<n {
                let x = Float(i) / Float(n)
                face(x - 0.012, x + 0.012, bottom, 0.91, -0.022, mat, c)
            }
            face(s, 1 - s, 0.766, 0.782, -0.027, mat, c)
            if l == 0 {
                face(0, 1, 0.92, 0.96, 0.022, mat, c * 0.9)
                face(0.08, 0.92, 0.037, bottom - 0.033, 0.013, mat, c * 0.75)
                face(0.10, 0.90, 0.046, bottom - 0.042, 0.02, mat, c)
            }
        }
        for y: Float in [0, 1] {
            m.quad(v3(path[0], y), v3(path[1], y), v3(path[2], y), v3(path[3], y), mat, c, n: V3(0, 2 * y - 1, 0))
        }
    }

    private func carve(_ m: Mesh, _ kind: FrontSurvey.Relief, _ l: Int) {
        let h = kind.aspect, c = Self.white
        if l == 2 && (kind == .console || kind == .frieze) {
            m.face(-0.5, 0.5, 0, h, kind == .console ? 0.86 : 0.12, .plain, c * 0.81)
            return
        }
        if kind == .console {
            if l == 1 {
                m.mould(-0.5, 0.5, [.zero, V2(0.37, 0), V2(1.03, 1.2), V2(1.03, h), V2(0, h)], .plain, c)
                return
            }
            m.mould(
                -0.5, 0.5,
                [
                    .zero, V2(0.40, 0), V2(0.52, 0.17), V2(0.44, 0.35), V2(0.56, 0.72),
                    V2(1, 1.1), V2(1, 1.36), V2(1.08, 1.4), V2(1.08, h), V2(0, h)
                ], .plain, c)
            return
        }
        // Convex oval with a rolled rim. Successive rings also form the cheeks,
        // eyebrows and foliage, with the lit edges standing proud of the field.
        func boss(_ x: Float, _ y: Float, _ a: Float, _ b: Float, _ z: Float, _ d: Float) {
            let n = l == 0 ? 12 : 6
            func point(_ i: Int, _ r: Float, _ depth: Float) -> V3 {
                let t = Float(i) * 2 * Float.pi / Float(n)
                return V3(x + cos(t) * a * r, y + sin(t) * b * r, z + depth)
            }
            for i in 0..<n {
                let p = point(i, 0.76, d * 0.78), q = point(i + 1, 0.76, d * 0.78)
                m.quad(point(i, 1, 0), point(i + 1, 1, 0), q, p, .plain, c)
                m.triangle(p, q, V3(x, y, z + d), .plain, c)
            }
        }
        if kind == .frieze {
            m.bx(-0.5, 0.5, 0, h, 0, 0.05, .plain, c * 0.83)
            if l < 2 {
                for i in -2...2 {
                    let x = Float(i) * 0.20
                    m.bx(x - 0.06, x + 0.06, 0.035, 0.214, 0.05, 0.126, .plain, c)
                }
            }
            return
        }
        if kind == .garland {
            let n = l == 0 ? 14 : 6
            func p(_ k: Int) -> V2 {
                let x = Float(k) / Float(n) - 0.5
                return V2(0.92 * x, 0.08 + x * x)
            }
            for i in 0..<n {
                stroke(m, p(i), p(i + 1), 0.081, 0.079, .plain, c)
                if l == 0 {
                    let t = p(i)
                    boss(t.x, t.y, 0.042, 0.065, 0.04, 0.092)
                }
            }
            return
        }
        let mask = kind == .mask
        boss(0, h / 2, 0.49, h * 0.49, 0, 0.145)
        if l == 2 { return }
        boss(0, h / 2, mask ? 0.33 : 0.38, h * 0.41, 0.125, 0.10)
        for sign: Float in [-1, 1] {
            if mask {
                boss(sign * 0.15, 0.678, 0.14, 0.054, 0.20, 0.08)
                boss(sign * 0.16, 0.44, 0.118, 0.11, 0.179, 0.078)
                boss(sign * 0.284, 0.81, 0.127, 0.18, 0.104, 0.143)
            } else {
                boss(sign * 0.39, 0.5, 0.104, 0.10, 0.064, 0.13)
                boss(sign * 0.32, 0.187, 0.10, 0.12, 0.064, 0.122)
            }
        }
        if mask {
            boss(0, 0.52, 0.074, 0.182, 0.21, 0.142)
            boss(0, 0.294, 0.127, 0.045, 0.207, 0.062)
        }
    }
}

extension Town.HouseKit {
    func surveyParts() {
        for shape in FrontPart.all {
            let reach: Float = shape == .bracket ? 68 : 178
            var steps = [Float(24), 64, reach], levels = [0, 1, 2]
            if case .guardrail(let kind) = shape, kind != .stone {
                // whole rows of rails are in sight along a street: from 27 m on with a third of the strokes' faces
                steps = [20, 27, 64, reach]
                levels = [0, 1, 3, 2]
            }
            surveyed[shape] = part(steps) { mesh, l in shape.draw(mesh, levels[l]) }
        }
    }
}

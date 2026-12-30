import Foundation
import simd

extension Mesh {
    /// box given by its extents, without a back face; uv in metres
    func bx(
        _ x0: Float, _ x1: Float, _ y0: Float, _ y1: Float, _ z0: Float, _ z1: Float, _ m: M, _ c: V3, back: Bool = false, top: Bool = true,
        bottom: Bool = true
    ) {
        let w = x1 - x0, h = y1 - y0, d = z1 - z0
        func u(_ a: Float, _ b: Float) -> (V2, V2, V2, V2) { (V2(x0, b), V2(x0 + a, b), V2(x0 + a, 0), V2(x0, 0)) }
        quad(V3(x0, y0, z1), V3(x1, y0, z1), V3(x1, y1, z1), V3(x0, y1, z1), m, c, uv: u(w, h))
        quad(V3(x1, y0, z1), V3(x1, y0, z0), V3(x1, y1, z0), V3(x1, y1, z1), m, c, uv: u(d, h))
        quad(V3(x0, y0, z0), V3(x0, y0, z1), V3(x0, y1, z1), V3(x0, y1, z0), m, c, uv: u(d, h))
        if top { quad(V3(x0, y1, z1), V3(x1, y1, z1), V3(x1, y1, z0), V3(x0, y1, z0), m, c, uv: u(w, d)) }
        if bottom { quad(V3(x0, y0, z0), V3(x1, y0, z0), V3(x1, y0, z1), V3(x0, y0, z1), m, c, uv: u(w, d)) }
        if back || joinery { quad(V3(x1, y0, z0), V3(x0, y0, z0), V3(x0, y1, z0), V3(x1, y1, z0), m, c, uv: u(w, h)) }
    }
    func face(_ x0: Float, _ x1: Float, _ y0: Float, _ y1: Float, _ z: Float, _ m: M, _ c: V3) {
        if x1 - x0 > 1e-4 && y1 - y0 > 1e-4 {
            quad(
                V3(x0, y0, z), V3(x1, y0, z), V3(x1, y1, z), V3(x0, y1, z), m, c,
                uv: (V2(x0, y1 - y0), V2(x1, y1 - y0), V2(x1, 0), V2(x0, 0)))
        }
    }
    /// a moulding: profile points (outward, height) swept along x
    func mould(_ x0: Float, _ x1: Float, _ p: [V2], _ m: M, _ c: V3, ends: Bool = true) {
        for i in 0..<(p.count - 1) {
            let a = p[i], b = p[i + 1]
            if simd_distance(a, b) < 1e-5 { continue }
            quad(
                V3(x0, a.y, a.x), V3(x1, a.y, a.x), V3(x1, b.y, b.x), V3(x0, b.y, b.x), m, c,
                uv: (V2(x0, 1), V2(x1, 1), V2(x1, 0), V2(x0, 0)))
        }
        if ends {
            for (x, s) in [(x0, Float(-1)), (x1, Float(1))] {
                let ce = V3(x, p.map(\.y).reduce(0, +) / Float(p.count), 0)
                for i in 0..<(p.count - 1) {
                    let a = V3(x, p[i].y, p[i].x), b = V3(x, p[i + 1].y, p[i + 1].x)
                    if s < 0 { triangle(ce, a, b, m, c) } else { triangle(ce, b, a, m, c) }
                }
            }
        }
    }
    /// flat ring segment facing +z: archivolts, round frames
    func band(_ c: V2, _ r0: Float, _ r1: Float, _ a0: Float, _ a1: Float, _ z: Float, _ n: Int, _ m: M, _ col: V3, depth: Float = 0) {
        for i in 0..<n {
            let s = a0 + (a1 - a0) * Float(i) / Float(n), e = a0 + (a1 - a0) * Float(i + 1) / Float(n)
            func P(_ r: Float, _ a: Float, _ zz: Float) -> V3 { V3(c.x + cos(a) * r, c.y + sin(a) * r, zz) }
            quad(P(r0, s, z), P(r1, s, z), P(r1, e, z), P(r0, e, z), m, col, n: V3(0, 0, 1))
            if depth > 0 {
                let am = (s + e) / 2
                quad(P(r1, s, z), P(r1, s, z - depth), P(r1, e, z - depth), P(r1, e, z), m, col, n: V3(cos(am), sin(am), 0))
                if r0 > 0.01 {
                    quad(P(r0, e, z), P(r0, e, z - depth), P(r0, s, z - depth), P(r0, s, z), m, col, n: V3(-cos(am), -sin(am), 0))
                }
            }
        }
    }
}

/// Everything repeated along the streets. Facade parts face +z, are centred on x and start at y = 0.
final class Kit {
    struct Style { var fh: Float, ow: Float, oh: Float, sill: Float, wall: M }
    static let style = [
        Style(fh: 3.15, ow: 1.16, oh: 2.12, sill: 0.46, wall: .ashlar), Style(fh: 2.95, ow: 1.06, oh: 1.78, sill: 0.68, wall: .plaster),
        Style(fh: 2.95, ow: 1.02, oh: 1.62, sill: 0.80, wall: .plaster)
    ]
    static let shutter = [V3(0.36, 0.40, 0.42), V3(0.62, 0.60, 0.55), V3(0.20, 0.30, 0.27), V3(0.16, 0.24, 0.33)]
    static let white = V3(1, 1, 1), iron = V3(0.022, 0.023, 0.025), frame = V3(0.60, 0.58, 0.53)
    let world: World
    var bay: [[Int]] = [[], [], []], balcony = 0, balEnd = 0, balconyDoor = 0, noble = 0, quoin = [0, 0], modillion = 0, pipeFoot = -1,
        pier = [0, 0], shop: [Int] = [], sign: [Int] = [], door: [[Int]] = [[], []], awning = [0, 0], dormer = 0, dormer2 = 0, flowers = 0,
        lantern = 0, plaque = 0, pipe = 0, skylight = 0, pots = 0
    init(_ w: World) {
        world = w
        build()
    }
    private func model(_ l: [(Mesh, Float)], shadow: Float = 170) -> Int {
        world.add(Model(lods: l.map { $0.0.geo()! }, dist: l.map { $0.1 }, shadow: shadow))
    }
    private func two(_ near: Float, _ far: Float = 175, shadow: Float = 170, _ f: (Mesh, Bool) -> Void) -> Int {
        let a = Mesh(), b = Mesh()
        f(a, true)
        f(b, false)
        return model([(a, near), (b, far)], shadow: shadow)
    }

    /// casement window in an opening, glass set back into the wall
    private func casement(_ m: Mesh, _ s: Style, _ y0: Float, _ y1: Float, _ hi: Bool, _ c: V3, bars: Int = 2, z: Float = -0.20) {
        let w = s.ow / 2, W: Float = 1.375, f: Float = 0.055
        m.tint = 0
        m.ao = 0.85
        m.quad(
            V3(-w, y0, z - 0.03), V3(w, y0, z - 0.03), V3(w, y1, z - 0.03), V3(-w, y1, z - 0.03), .window, Kit.white,
            uv: (
                V2((-w + W) / 2 / W, y0 / s.fh), V2((w + W) / 2 / W, y0 / s.fh), V2((w + W) / 2 / W, y1 / s.fh),
                V2((-w + W) / 2 / W, y1 / s.fh)
            ))
        if hi {
            m.bx(-w, -w + f, y0, y1, z - 0.03, z + 0.03, .wood, c)
            m.bx(w - f, w, y0, y1, z - 0.03, z + 0.03, .wood, c)
            m.bx(-w + f, w - f, y1 - f, y1, z - 0.03, z + 0.03, .wood, c, top: false)
            m.bx(-w + f, w - f, y0, y0 + 0.085, z - 0.03, z + 0.035, .wood, c, bottom: false)
            m.bx(-0.048, 0.048, y0 + 0.085, y1 - f, z - 0.03, z + 0.022, .wood, c, top: false, bottom: false)
            m.bx(-0.016, 0.016, y0 + 0.085, y1 - f, z, z + 0.036, .wood, c, top: false, bottom: false)
            for sx in [Float(-1), 1] {
                m.bx(
                    min(sx * (w - f), sx * (w - f - 0.05)), max(sx * (w - f), sx * (w - f - 0.05)), y0 + 0.085, y1 - f, z - 0.03, z + 0.014,
                    .wood, c, top: false, bottom: false)
            }
            for k in 1...bars {
                let y = y0 + (y1 - y0) * Float(k) / Float(bars + 1)
                m.bx(-w + f, w - f, y - 0.013, y + 0.013, z - 0.03, z + 0.008, .wood, c)
            }
            m.bx(-0.012, 0.03, y0 + 0.9, y0 + 1.03, z + 0.02, z + 0.06, .gold, V3(0.7, 0.55, 0.3))
        } else {
            m.face(-w, -w + f + 0.04, y0, y1, z, .wood, c)
            m.face(w - f - 0.04, w, y0, y1, z, .wood, c)
            m.face(-w + 0.09, w - 0.09, y1 - f, y1, z, .wood, c)
            m.face(-w + 0.09, w - 0.09, y0, y0 + 0.085, z, .wood, c)
            m.face(-0.048, 0.048, y0 + 0.085, y1 - f, z, .wood, c)
            for k in 1...bars {
                let y = y0 + (y1 - y0) * Float(k) / Float(bars + 1)
                m.face(-w + 0.09, w - 0.09, y - 0.014, y + 0.014, z - 0.005, .wood, c)
            }
        }
        m.ao = 1
    }
    private func wall(_ m: Mesh, _ s: Style, _ y0: Float, _ y1: Float, W: Float = 1.375, z: Float = -0.23) {
        let w = s.ow / 2
        m.tint = 1
        m.face(-W, -w, 0, s.fh, 0, s.wall, Kit.white)
        m.face(w, W, 0, s.fh, 0, s.wall, Kit.white)
        m.face(-w, w, y1, s.fh, 0, s.wall, Kit.white)
        m.face(-w, w, 0, y0, 0, s.wall, Kit.white)
        m.ao = 0.72
        m.quad(V3(-w, y0, 0), V3(-w, y0, z), V3(-w, y1, z), V3(-w, y1, 0), s.wall, Kit.white)
        m.quad(V3(w, y0, z), V3(w, y0, 0), V3(w, y1, 0), V3(w, y1, z), s.wall, Kit.white)
        m.quad(V3(-w, y1, 0), V3(-w, y1, z), V3(w, y1, z), V3(w, y1, 0), s.wall, Kit.white * 0.9)
        m.quad(V3(-w, y0, z), V3(-w, y0, 0), V3(w, y0, 0), V3(w, y0, z), .plain, Kit.white)
        m.ao = 1
    }
    private func surround(_ m: Mesh, _ s: Style, _ y0: Float, _ y1: Float, _ hi: Bool, sill: Bool) {
        let w = s.ow / 2, c = V3(1, 1, 1)
        m.tint = 1
        for sx in [Float(-1), 1] {
            let a = sx * w, b = sx * (w + 0.17)
            m.bx(min(a, b), max(a, b), y0, y1 + 0.02, 0, 0.045, .plain, c, top: false)
            if hi {
                let p = sx * (w + 0.135), q = sx * (w + 0.17)
                m.bx(min(p, q), max(p, q), y0, y1 + 0.17, 0.045, 0.075, .plain, c)
                m.bx(sx > 0 ? w : -w - 0.025, sx > 0 ? w + 0.025 : -w, y0, y1, 0.045, 0.062, .plain, c)
            }
        }
        m.bx(-w - 0.17, w + 0.17, y1 + 0.02, y1 + 0.19, 0, 0.045, .plain, c)
        if hi {
            m.mould(
                -w - 0.25, w + 0.25,
                [
                    V2(0.03, y1 + 0.25), V2(0.07, y1 + 0.27), V2(0.09, y1 + 0.31), V2(0.16, y1 + 0.335), V2(0.17, y1 + 0.375),
                    V2(0.02, y1 + 0.40)
                ], .plain, c)
            m.mould(-0.13, 0.13, [V2(0.05, y1 - 0.05), V2(0.10, y1 - 0.02), V2(0.13, y1 + 0.14), V2(0.11, y1 + 0.26)], .plain, c)
        } else {
            m.bx(-w - 0.25, w + 0.25, y1 + 0.28, y1 + 0.39, 0, 0.16, .plain, c)
        }
        if sill {
            if hi {
                m.mould(
                    -w - 0.21, w + 0.21, [V2(0.02, y0 - 0.14), V2(0.05, y0 - 0.11), V2(0.10, y0 - 0.07), V2(0.11, y0 - 0.005), V2(0, y0)],
                    .plain, c)
            } else {
                m.bx(-w - 0.21, w + 0.21, y0 - 0.12, y0, 0, 0.11, .plain, c)
            }
        }
    }
    private func guardRail(_ m: Mesh, _ w: Float, _ y: Float, _ h: Float, _ z: Float, _ hi: Bool) {
        m.tint = 0
        m.quad(
            V3(-w, y, z), V3(w, y, z), V3(w, y + h, z), V3(-w, y + h, z), .rail, Kit.iron * 1.6,
            uv: (V2(-w / 2 + 0.5, 0.97), V2(w / 2 + 0.5, 0.97), V2(w / 2 + 0.5, 0.97 - h), V2(-w / 2 + 0.5, 0.97 - h)))
        if hi { m.bx(-w - 0.02, w + 0.02, y + h - 0.01, y + h + 0.035, z - 0.028, z + 0.028, .iron, Kit.iron, back: true) }
    }
    private func shutters(_ m: Mesh, _ s: Style, _ y0: Float, _ y1: Float, _ hi: Bool, _ c: V3) {
        let w = s.ow / 2, sw = w * 0.98
        m.tint = 0
        for sx in [Float(-1), 1] {
            let a = sx > 0 ? w + 0.03 : -w - 0.03 - sw, b = a + sw
            if hi {
                m.bx(a, a + 0.06, y0, y1, 0.025, 0.062, .wood, c, back: true)
                m.bx(b - 0.06, b, y0, y1, 0.025, 0.062, .wood, c, back: true)
                for y in [y0, (y0 + y1) / 2 - 0.04, y1 - 0.08] { m.bx(a + 0.06, b - 0.06, y, y + 0.08, 0.025, 0.062, .wood, c) }
                let n = 22
                for k in 0..<n {
                    let y = y0 + 0.08 + (y1 - y0 - 0.16) * (Float(k) + 0.5) / Float(n), d = (y1 - y0) / Float(n) * 0.52
                    m.quad(
                        V3(a + 0.06, y - d, 0.058), V3(b - 0.06, y - d, 0.058), V3(b - 0.06, y + d, 0.030), V3(a + 0.06, y + d, 0.030),
                        .wood, c * 0.94)
                }
            } else {
                m.bx(a, b, y0, y1, 0.0, 0.05, .wood, c * 0.86)
            }
        }
    }

    private func build() {
        let S = Kit.style, wht = Kit.white, white = V3(0.70, 0.69, 0.66), grey = V3(0.42, 0.43, 0.42)
        // Haussmann bays
        let H = S[0], y0 = H.sill, y1 = H.sill + H.oh
        func course(_ m: Mesh, _ s: Style, _ hi: Bool) {
            m.tint = 1
            if hi {
                m.mould(-1.375, 1.375, [V2(0, -0.02), V2(0.05, 0), V2(0.05, 0.08), V2(0.02, 0.13), V2(0, 0.14)], .plain, wht, ends: false)
            } else {
                m.bx(-1.375, 1.375, 0, 0.12, 0, 0.045, .plain, wht)
            }
        }
        bay[0].append(
            two(42) { m, hi in
                wall(m, H, y0, y1)
                casement(m, H, y0, y1, hi, white)
                surround(m, H, y0, y1, hi, sill: true)
                guardRail(m, H.ow / 2 + 0.02, y0 + 0.03, 0.62, 0.03, hi)
                course(m, H, hi)
            })
        bay[0].append(
            two(42) { m, hi in
                wall(m, H, y0, y1)
                casement(m, H, y0, y1, hi, white, bars: 1)
                m.tint = 1
                m.bx(-H.ow / 2 - 0.12, H.ow / 2 + 0.12, y0 - 0.12, y0, 0, 0.10, .plain, wht)
                for sx in [Float(-1), 1] {
                    let a = sx * H.ow / 2, b = sx * (H.ow / 2 + 0.12)
                    m.bx(min(a, b), max(a, b), y0, y1 + 0.12, 0, 0.035, .plain, wht)
                }
                m.bx(-H.ow / 2, H.ow / 2, y1, y1 + 0.12, 0, 0.035, .plain, wht, bottom: false)
                m.mould(-0.10, 0.10, [V2(0.035, y1 - 0.03), V2(0.09, y1 + 0.02), V2(0.07, y1 + 0.24), V2(0, y1 + 0.26)], .plain, wht)
                guardRail(m, H.ow / 2 + 0.02, y0 + 0.03, 0.62, 0.03, hi)
                course(m, H, hi)
            })
        balconyDoor = two(42) { m, hi in
            let b0: Float = 0.06, b1: Float = 2.62
            wall(m, H, b0, b1)
            casement(m, H, b0, b1, hi, white, bars: 3)
            surround(m, H, b0, b1, hi, sill: false)
        }
        noble = two(42) { m, hi in
            let b0: Float = 0.06, b1: Float = 2.38, w = H.ow / 2
            wall(m, H, b0, b1)
            casement(m, H, b0, b1, hi, white, bars: 3)
            surround(m, H, b0, b1, false, sill: false)
            for sx in [Float(-1), 1] {
                m.mould(
                    sx * (w + 0.13) - 0.07, sx * (w + 0.13) + 0.07,
                    [V2(0.04, b1 - 0.10), V2(0.09, b1 - 0.02), V2(0.10, b1 + 0.10), V2(0.17, b1 + 0.22), V2(0.18, b1 + 0.29)], .plain, wht)
            }
            let py = b1 + 0.39
            m.bx(-w - 0.32, w + 0.32, py - 0.08, py, 0, 0.22, .plain, wht)
            m.quad(
                V3(-w - 0.32, py, 0.06), V3(w + 0.32, py, 0.06), V3(0.001, py + 0.36, 0.06), V3(-0.001, py + 0.36, 0.06), .plain, wht,
                n: V3(0, 0, 1))
            for sx in [Float(-1), 1] {
                let p = V3(sx * (w + 0.34), py, 0), q = V3(0, py + 0.40, 0), z = V3(0, 0, 0.21), t = V3(0, 0.07, 0)
                if sx < 0 {
                    m.quad(p + z, q + z, q + z + t, p + z + t, .plain, wht)
                    m.quad(p + z + t, q + z + t, q + t, p + t, .plain, wht, n: simd_normalize(V3(-0.4, 1, 0)))
                    m.quad(p, q, q + z, p + z, .plain, wht * 0.8, n: V3(0.3, -1, 0))
                } else {
                    m.quad(q + z, p + z, p + z + t, q + z + t, .plain, wht)
                    m.quad(q + z + t, p + z + t, p + t, q + t, .plain, wht, n: simd_normalize(V3(0.4, 1, 0)))
                    m.quad(q, p, p + z, q + z, .plain, wht * 0.8, n: V3(-0.3, -1, 0))
                }
            }
        }
        // plastered faubourg and Montmartre bays with shutters
        for st in 1...2 {
            let s = S[st], a = s.sill, b = s.sill + s.oh
            for k in 0..<4 {
                bay[st].append(
                    two(38) { m, hi in
                        wall(m, s, a, b)
                        casement(m, s, a, b, hi, k == 1 ? grey * 1.3 : white)
                        m.tint = 1
                        m.bx(-s.ow / 2 - 0.08, s.ow / 2 + 0.08, a - 0.09, a, 0, 0.09, .plain, wht)
                        if st == 1 && k == 3 {
                            for sx in [Float(-1), 1] {
                                let p = sx * s.ow / 2, q = sx * (s.ow / 2 + 0.13)
                                m.bx(min(p, q), max(p, q), a, b + 0.13, 0, 0.03, .plain, wht)
                            }
                            m.bx(-s.ow / 2, s.ow / 2, b, b + 0.13, 0, 0.03, .plain, wht)
                        } else {
                            shutters(m, s, a - 0.02, b + 0.02, hi, Kit.shutter[k])
                        }
                        guardRail(m, s.ow / 2, a + 0.02, 0.46, 0.035, hi)
                        if st == 1 {
                            m.tint = 1
                            m.bx(-1.375, 1.375, 0, 0.09, 0, 0.028, .plain, wht)
                        }
                    })
            }
        }
        // balconies
        balcony = two(55) { m, hi in
            m.tint = 1
            if hi {
                m.mould(
                    -1.375, 1.375,
                    [
                        V2(0, -0.20), V2(0.55, -0.20), V2(0.62, -0.16), V2(0.70, -0.12), V2(0.76, -0.10), V2(0.76, -0.02), V2(0.73, 0.02),
                        V2(0, 0.02)
                    ], .plain, wht, ends: false)
                for x in [Float(-0.92), 0.92] {
                    m.mould(
                        x - 0.10, x + 0.10,
                        [
                            V2(0.02, -0.78), V2(0.10, -0.76), V2(0.13, -0.66), V2(0.12, -0.52), V2(0.20, -0.42), V2(0.36, -0.36),
                            V2(0.50, -0.30), V2(0.52, -0.20)
                        ], .plain, wht)
                }
            } else {
                m.bx(-1.375, 1.375, -0.20, 0.02, 0, 0.75, .plain, wht)
                for x in [Float(-0.92), 0.92] { m.bx(x - 0.1, x + 0.1, -0.62, -0.2, 0, 0.28, .plain, wht) }
            }
            guardRail(m, 1.375, 0.05, 0.94, 0.70, true)
            m.bx(-1.375, 1.375, 0.05, 0.08, 0.685, 0.715, .iron, Kit.iron)
        }
        balEnd = two(55) { m, hi in
            m.tint = 0
            m.quad(
                V3(0, 0.05, 0), V3(0, 0.05, 0.7), V3(0, 0.99, 0.7), V3(0, 0.99, 0), .rail, Kit.iron * 1.6,
                uv: (V2(0, 0.97), V2(0.35, 0.97), V2(0.35, 0.03), V2(0, 0.03)), n: V3(-1, 0, 0))
            m.bx(-0.028, 0.028, 0.98, 1.025, 0, 0.7, .iron, Kit.iron, back: true)
            m.tint = 1
            m.bx(-0.02, 0.02, -0.2, 0.02, 0, 0.75, .plain, wht)
        }
        for (i, w) in [M.ashlar, .plaster].enumerated() {
            quoin[i] = two(60) { m, hi in
                m.tint = 1
                for k in 0..<8 {
                    let a = Float(k) * 3.15 / 8
                    m.bx(
                        k % 2 == 0 ? -0.34 : -0.22, k % 2 == 0 ? 0.34 : 0.22, a + 0.012, a + 3.15 / 8 - 0.012, 0, 0.05, i == 0 ? .plain : w,
                        wht, top: hi, bottom: hi)
                }
            }
        }
        modillion = two(45) { m, hi in
            m.tint = 1
            for k in 0..<5 {
                let x = -1.1 + Float(k) * 0.55
                if hi {
                    m.mould(
                        x - 0.075, x + 0.075,
                        [V2(0.04, -0.30), V2(0.10, -0.27), V2(0.13, -0.18), V2(0.24, -0.10), V2(0.36, -0.06), V2(0.36, 0.0)], .plain, wht)
                } else {
                    m.bx(x - 0.075, x + 0.075, -0.24, 0, 0, 0.28, .plain, wht)
                }
            }
            m.bx(-1.375, 1.375, -0.40, -0.32, 0, 0.06, .plain, wht)
        }
        // ground floors
        for (i, w) in [M.ashlar, .plaster].enumerated() {
            pier[i] = two(60) { m, hi in
                m.tint = 1
                m.bx(-0.26, 0.26, 0, 4.1, -0.30, 0.0, w, wht)
                m.bx(-0.30, 0.30, 0, 0.55, -0.1, 0.05, .plain, wht * 0.86)
                m.bx(-0.29, 0.29, 3.62, 3.80, -0.1, 0.06, .plain, wht)
            }
        }
        for v in 0..<3 { shop.append(two(48) { m, hi in shopfront(m, v, hi) }) }
        for k in 0..<16 {
            sign.append(
                model(
                    [
                        (
                            {
                                let m = Mesh()
                                let x = Float(k % 4) / 4, y = Float(k / 4) / 4, w: Float = 1.55, h: Float = 0.27
                                m.quad(
                                    V3(-w, 3.29 - h, 0.135), V3(w, 3.29 - h, 0.135), V3(w, 3.29 + h, 0.135), V3(-w, 3.29 + h, 0.135), .sign,
                                    wht,
                                    uv: (V2(x + 0.01, y + 0.235), V2(x + 0.24, y + 0.235), V2(x + 0.24, y + 0.04), V2(x + 0.01, y + 0.04)))
                                return m
                            }(), 175
                        )
                    ], shadow: 0))
        }
        for (i, w) in [M.ashlar, .plaster].enumerated() {
            for c in [V3(0.035, 0.085, 0.060), V3(0.12, 0.025, 0.022), V3(0.028, 0.045, 0.095), V3(0.115, 0.062, 0.030)] {
                door[i].append(two(48) { m, hi in carriageDoor(m, w, c, hi) })
            }
        }
        for st in 0..<2 {
            awning[st] = two(60) { m, hi in
                let n = 14, W: Float = 2.45, cream = V3(0.72, 0.68, 0.58)
                for k in 0..<n {
                    let a = -W + 2 * W * Float(k) / Float(n), b = -W + 2 * W * Float(k + 1) / Float(n), alt = st == 1 && k % 2 == 1
                    m.tint = alt ? 0 : 1
                    let c = alt ? cream : wht
                    let prof = hi ? [V2(0.16, 2.98), V2(0.55, 2.86), V2(1.0, 2.66), V2(1.42, 2.42)] : [V2(0.16, 2.98), V2(1.42, 2.42)]
                    for q in 0..<(prof.count - 1) {
                        let s = prof[q], e = prof[q + 1]
                        m.quad(
                            V3(a, e.y, e.x), V3(b, e.y, e.x), V3(b, s.y, s.x), V3(a, s.y, s.x), .canvas, c,
                            uv: (V2(a, e.x), V2(b, e.x), V2(b, s.x), V2(a, s.x)))
                        m.quad(
                            V3(b, e.y - 0.006, e.x), V3(a, e.y - 0.006, e.x), V3(a, s.y - 0.006, s.x), V3(b, s.y - 0.006, s.x), .canvas,
                            c * 0.75, uv: (V2(a, e.x), V2(b, e.x), V2(b, s.x), V2(a, s.x)))
                    }
                    let mid = (a + b) / 2, d: Float = 0.05
                    m.quad(V3(a, 2.24, 1.43), V3(mid, 2.24 - d, 1.43), V3(mid, 2.42, 1.42), V3(a, 2.42, 1.42), .canvas, c)
                    m.quad(V3(mid, 2.24 - d, 1.43), V3(b, 2.24, 1.43), V3(b, 2.42, 1.42), V3(mid, 2.42, 1.42), .canvas, c)
                    m.quad(V3(b, 2.24, 1.425), V3(a, 2.24, 1.425), V3(a, 2.42, 1.415), V3(b, 2.42, 1.415), .canvas, c * 0.75)
                }
                m.tint = 0
                m.bx(-W, W, 2.40, 2.43, 1.40, 1.43, .iron, V3(0.3, 0.3, 0.3))
                for x in [-W + 0.1, W - 0.1] { m.beam(V3(x, 2.42, 0.12), V3(x, 2.42, 1.40), 0.03, .iron, V3(0.3, 0.3, 0.3)) }
            }
        }
        // roofs
        dormer = two(70, 420, shadow: 200) { m, hi in
            let w: Float = 0.62, h: Float = 1.62, c = V3(0.58, 0.54, 0.46),
                d = Style(fh: 2.75, ow: 0.96, oh: 1.45, sill: 0.45, wall: .plain)
            m.tint = 1
            for sx in [Float(-1), 1] {
                let a = sx * 0.48, b = sx * (w + 0.06)
                m.bx(min(a, b), max(a, b), 0.18, h + 0.12, -0.3, 0.02, .plain, wht)
                m.quad(
                    V3(sx * w, 0.2, sx > 0 ? 0 : -1.5), V3(sx * w, 0.2, sx > 0 ? -1.5 : 0), V3(sx * w, h + 0.3, sx > 0 ? -1.5 : 0),
                    V3(sx * w, h + 0.3, sx > 0 ? 0 : -1.5), .zinc, V3(0.8, 0.8, 0.8))
            }
            m.bx(-w - 0.10, w + 0.10, 0.10, 0.24, -0.3, 0.10, .plain, wht)
            casement(m, d, 0.24, h, hi, white, bars: 2, z: -0.10)
            m.tint = 1
            let n = hi ? 10 : 5
            m.band(V2(0, h), 0.001, w, 0, .pi, 0.02, n, .plain, wht)
            m.band(V2(0, h), w - 0.04, w + 0.10, 0, .pi, 0.10, n, .plain, wht, depth: 0.12)
            m.tint = 0
            for k in 0..<n {
                let a = Float(k) / Float(n) * .pi, b = Float(k + 1) / Float(n) * .pi, r = w + 0.08
                m.quad(
                    V3(cos(a) * r, h + sin(a) * r, 0.06), V3(cos(a) * r, h + sin(a) * r, -1.7), V3(cos(b) * r, h + sin(b) * r, -1.7),
                    V3(cos(b) * r, h + sin(b) * r, 0.06), .zinc, V3(0.85, 0.85, 0.85), n: V3(cos((a + b) / 2), sin((a + b) / 2), 0))
            }
            _ = c
        }
        dormer2 = two(70, 420, shadow: 200) { m, hi in
            let w: Float = 0.60, h: Float = 1.72, d = Style(fh: 2.75, ow: 0.96, oh: 1.45, sill: 0.45, wall: .plain)
            m.tint = 0
            for sx in [Float(-1), 1] {
                let a = sx * 0.48, b = sx * w
                m.bx(min(a, b), max(a, b), 0.18, h, -0.3, 0.02, .wood, white)
                m.quad(
                    V3(sx * w, 0.2, sx > 0 ? -0.3 : -1.5), V3(sx * w, 0.2, sx > 0 ? -1.5 : -0.3), V3(sx * w, h, sx > 0 ? -1.5 : -0.3),
                    V3(sx * w, h, sx > 0 ? -0.3 : -1.5), .zinc, V3(0.8, 0.8, 0.8))
            }
            casement(m, d, 0.24, h, hi, white, bars: 2, z: -0.10)
            m.tint = 0
            m.bx(-w - 0.12, w + 0.12, 0.12, 0.24, -0.3, 0.08, .zinc, V3(0.7, 0.7, 0.7))
            m.bx(-w - 0.14, w + 0.14, h, h + 0.12, -1.6, 0.12, .zinc, V3(0.85, 0.85, 0.85))
        }
        flowers = two(30, 60, shadow: 25, Tree.geraniums)
        world.models[flowers].lods.forEach { $0.leafy = true }
        lantern = two(30, 80, shadow: 20) { m, _ in
            m.tint = 0
            m.beam(V3(0, 0, 0), V3(0, 0.05, 0.42), 0.03, .iron, Kit.iron)
            m.lathe(V3(0, -0.36, 0.42), [V2(0.05, 0), V2(0.10, 0.28)], 6, .lamp, V3(1, 0.78, 0.5))
            m.lathe(V3(0, -0.08, 0.42), [V2(0.13, 0), V2(0.03, 0.14)], 6, .iron, Kit.iron)
        }
        pipe = two(40, 90, shadow: 0) { m, _ in
            m.tint = 0
            m.cyl(V3(0, 0, 0.09), 0.055, 3.16, 8, .zinc, V3(0.75, 0.75, 0.75))
            m.bx(-0.09, 0.09, 1.5, 1.55, 0, 0.16, .iron, V3(0.35, 0.35, 0.35))
        }
        skylight = two(50, 160) { m, _ in
            m.tint = 0
            m.bx(-0.45, 0.45, 0, 0.10, -0.6, 0.6, .zinc, V3(0.6, 0.6, 0.6), back: true)
            m.box(V3(0, 0.11, 0), V3(0.76, 0.02, 1.04), .glassWin, V3(0.05, 0.06, 0.07))
        }
        pots = two(80, 380, shadow: 200) { m, hi in
            m.tint = 0
            var r = RNG(3)
            for k in 0..<6 {
                let z = -1.2 + Float(k) * 0.48, h = r.r(0.42, 0.72), c = V3(0.42, 0.17, 0.085) * r.r(0.75, 1.15)
                m.lathe(
                    V3(0, 0, z),
                    hi
                        ? [
                            V2(0.15, 0), V2(0.13, 0.08), V2(0.115, h - 0.1), V2(0.14, h - 0.06), V2(0.13, h), V2(0.08, h),
                            V2(0.08, h - 0.2)
                        ] : [V2(0.15, 0), V2(0.12, h), V2(0.0, h)], hi ? 12 : 6, .flat, c)
            }
        }
    }

    private func shopfront(_ m: Mesh, _ v: Int, _ hi: Bool) {  // 5.28 m between the piers, timber front painted in the shop's colour
        let W: Float = 2.64, c = Kit.white, top: Float = 2.86
        m.tint = 1
        let dx: Float = [-1.70, 0, 1.70][v], dw: Float = 0.52
        m.bx(-W, W, 2.92, 3.66, -0.25, 0.10, .wood, c)
        if hi {
            m.mould(-W, W, [V2(0.10, 3.60), V2(0.14, 3.64), V2(0.17, 3.70), V2(0.27, 3.76), V2(0.28, 3.82), V2(0, 3.86)], .wood, c)
            m.mould(-W, W, [V2(0.10, 2.90), V2(0.15, 2.92), V2(0.15, 2.97), V2(0.10, 2.99)], .wood, c, ends: false)
        } else {
            m.bx(-W, W, 3.66, 3.84, -0.1, 0.26, .wood, c)
        }
        m.quad(V3(-W, 3.8, -0.02), V3(W, 3.8, -0.02), V3(W, 4.1, -0.02), V3(-W, 4.1, -0.02), .plaster, V3(0.55, 0.53, 0.5))
        var xs: [Float] = [-W, dx - dw - 0.09, dx + dw + 0.09, W]
        if v == 0 {
            xs = [-W, dx - dw - 0.09, dx + dw + 0.09, 0.75, W]
        } else if v == 2 {
            xs = [-W, -0.75, dx - dw - 0.09, dx + dw + 0.09, W]
        }
        for x in xs {
            let a = max(x - 0.09, -W), b = min(x + 0.09, W)
            m.bx(a, b, 0, 2.92, -0.2, 0.09, .wood, c)
            if hi {
                m.bx(a - 0.015, b + 0.015, 0, 0.22, -0.1, 0.115, .wood, c)
                m.bx(a - 0.015, b + 0.015, 2.70, 2.80, -0.1, 0.115, .wood, c)
                m.face(a + 0.045, b - 0.045, 0.75, 2.6, 0.0915, .wood, c * 0.72)
            }
        }
        func glass(_ a: Float, _ b: Float, _ y0: Float, _ y1: Float, _ z: Float) {
            m.tint = 0
            m.quad(
                V3(a, y0, z), V3(b, y0, z), V3(b, y1, z), V3(a, y1, z), .shopWin, Kit.white,
                uv: (
                    V2((a + W) / 2 / W, y0 / 3.3), V2((b + W) / 2 / W, y0 / 3.3), V2((b + W) / 2 / W, y1 / 3.3),
                    V2((a + W) / 2 / W, y1 / 3.3)
                ))
            m.tint = 1
        }
        for i in 0..<(xs.count - 1) {
            let a = xs[i] + 0.09, b = xs[i + 1] - 0.09
            if b - a < 0.25 {
                if b > a { m.bx(a, b, 0, 2.92, -0.2, 0.04, .wood, c) }
                continue
            }
            let isDoor = abs((a + b) / 2 - dx) < 0.02 + (v == 1 ? 0.01 : 0.02)
            if isDoor {
                let z: Float = -0.45
                m.bx(a, b, -0.02, 0.10, -0.6, 0.02, .plain, V3(0.45, 0.44, 0.42))
                m.face(a, b, 0.10, 0.62, z, .wood, c)
                if hi { m.bx(a + 0.14, b - 0.14, 0.24, 0.52, z, z + 0.02, .wood, c) }
                for (p, q) in [(a, a + 0.10), (b - 0.10, b)] { m.bx(p, q, 0.10, 2.20, z - 0.03, z + 0.02, .wood, c) }
                m.bx(a, b, 2.16, 2.30, z - 0.03, z + 0.03, .wood, c)
                glass(a + 0.1, b - 0.1, 0.62, 2.16, z)
                glass(a, b, 2.30, 2.92, z)  // up to the ceiling of the recess: no slit through which one sees the sky
                // sides and ceiling begin where the piers and the sign box end: in one place with them they flicker
                let n0 = m.v.count, e: Float = -0.2, h: Float = -0.25
                m.quad(V3(a, 0.1, e), V3(a, 0.1, z), V3(a, 2.92, z), V3(a, 2.92, e), .wood, c)
                m.quad(V3(b, 0.1, z), V3(b, 0.1, e), V3(b, 2.92, e), V3(b, 2.92, z), .wood, c)
                m.quad(V3(a, 2.92, h), V3(a, 2.92, z), V3(b, 2.92, z), V3(b, 2.92, h), .wood, c)
                for i in n0..<m.v.count { m.v[i].a = m.v[i].pz < h - 0.01 ? 0.5 : 0.85 }
                m.tint = 0
                m.bx(b - 0.075, b - 0.045, 0.95, 1.30, z + 0.02, z + 0.07, .gold, V3(0.8, 0.6, 0.3))
                m.tint = 1
            } else {
                let z: Float = -0.06
                m.bx(a, b, 0, 0.62, -0.2, 0.04, .wood, c)
                if hi {
                    let n = max(1, Int((b - a) / 0.8))
                    for k in 0..<n {
                        let p = a + (b - a) * Float(k) / Float(n) + 0.07, q = a + (b - a) * Float(k + 1) / Float(n) - 0.07
                        m.bx(p, q, 0.15, 0.50, 0.04, 0.058, .wood, c)
                    }
                    m.bx(a, b, 0.62, 0.68, -0.2, 0.085, .wood, c)
                }
                glass(a, b, 0.66, top + 0.06, z)
                m.bx(a, b, 2.24, 2.29, z - 0.02, z + 0.035, .wood, c)
                let n = max(1, Int((b - a) / 1.15 + 0.4))
                if n > 1 {
                    for k in 1..<n {
                        let x = a + (b - a) * Float(k) / Float(n)
                        m.bx(x - 0.022, x + 0.022, 0.66, 2.92, z - 0.02, z + 0.035, .wood, c, top: false, bottom: false)
                    }
                }
            }
        }
        m.tint = 0
    }
    // 5.28 x 4.1 stone bay with an arched double door and barred windows
    private func carriageDoor(_ m: Mesh, _ w: M, _ c: V3, _ hi: Bool) {
        let W: Float = 2.64, r: Float = 1.28, sp: Float = 2.05, n = hi ? 14 : 8, z: Float = -0.42, wh = Kit.white
        m.tint = 1
        for i in 0..<n {
            let a = Float(i) / Float(n) * .pi, b = Float(i + 1) / Float(n) * .pi, p = V2(cos(a) * r, sp + sin(a) * r),
                q = V2(cos(b) * r, sp + sin(b) * r)
            m.quad(V3(q.x, q.y, 0), V3(p.x, p.y, 0), V3(p.x, 4.1, 0), V3(q.x, 4.1, 0), w, wh, n: V3(0, 0, 1))
            m.ao = 0.6
            m.quad(
                V3(p.x, p.y, 0), V3(q.x, q.y, 0), V3(q.x, q.y, z), V3(p.x, p.y, z), .plain, wh,
                n: V3(-cos((a + b) / 2), -sin((a + b) / 2), 0))
            m.ao = 1
        }
        for sx in [Float(-1), 1] {
            let i = sx * r, wx0 = sx * 1.72, wx1 = sx * 2.34, lo = min(wx0, wx1), h1 = max(wx0, wx1), y0: Float = 1.25, y1: Float = 2.75
            let a = min(i, sx * W), b = max(i, sx * W)
            m.face(a, lo, 0, 4.1, 0, w, wh)
            m.face(h1, b, 0, 4.1, 0, w, wh)
            m.face(lo, h1, 0, y0, 0, w, wh)
            m.face(lo, h1, y1, 4.1, 0, w, wh)
            m.ao = 0.6
            m.quad(V3(lo, y0, 0), V3(lo, y0, -0.2), V3(lo, y1, -0.2), V3(lo, y1, 0), w, wh)
            m.quad(V3(h1, y0, -0.2), V3(h1, y0, 0), V3(h1, y1, 0), V3(h1, y1, -0.2), w, wh)
            m.quad(V3(lo, y1, 0), V3(lo, y1, -0.2), V3(h1, y1, -0.2), V3(h1, y1, 0), w, wh)
            m.quad(
                V3(sx * r, 0, sx > 0 ? z : 0), V3(sx * r, 0, sx > 0 ? 0 : z), V3(sx * r, sp, sx > 0 ? 0 : z),
                V3(sx * r, sp, sx > 0 ? z : 0), .plain, wh, n: V3(-sx, 0, 0))
            m.ao = 1
            m.bx(lo - 0.08, h1 + 0.08, y0 - 0.10, y0, 0, 0.08, .plain, wh)
            m.tint = 0
            m.quad(
                V3(lo, y0, -0.18), V3(h1, y0, -0.18), V3(h1, y1, -0.18), V3(lo, y1, -0.18), .window, wh,
                uv: (V2(0.3, 0.3), V2(0.6, 0.3), V2(0.6, 0.85), V2(0.3, 0.85)))
            m.bx((lo + h1) / 2 - 0.03, (lo + h1) / 2 + 0.03, y0, y1, -0.18, -0.14, .wood, V3(0.7, 0.69, 0.66))
            for k in 0..<5 {
                let x = lo + (h1 - lo) * (Float(k) + 0.5) / 5
                m.beam(V3(x, y0, -0.03), V3(x, y1, -0.03), 0.022, .iron, Kit.iron)
            }
            m.tint = 1
        }
        m.band(V2(0, sp), r, r + 0.24, 0, .pi, 0.06, n, .plain, wh, depth: 0.06)
        for sx in [Float(-1), 1] {
            let a = sx * r, b = sx * (r + 0.24)
            m.bx(min(a, b), max(a, b), 0, sp, 0, 0.06, .plain, wh)
        }
        m.mould(
            -0.17, 0.17, [V2(0.06, sp + r - 0.06), V2(0.16, sp + r + 0.02), V2(0.18, sp + r + 0.26), V2(0.05, sp + r + 0.36)], .plain, wh)
        m.bx(-W, W, 3.84, 3.98, 0, 0.08, .plain, wh)
        m.tint = 0  // door leaves
        m.ao = 0.8
        m.face(-r, r, 0.02, sp, z, .wood, c)
        m.band(V2(0, sp), 0.001, r, 0, .pi, z, n, .wood, c)
        m.bx(-r, r, sp - 0.09, sp + 0.07, z, z + 0.07, .wood, c * 1.1)
        m.bx(-0.05, 0.05, 0, sp, z, z + 0.06, .wood, c * 1.1)
        if hi {
            for sx in [Float(-1), 1] {
                let a = min(sx * 0.18, sx * (r - 0.13)), b = max(sx * 0.18, sx * (r - 0.13))
                for (p, q) in [(Float(0.18), Float(0.72)), (0.86, 1.28), (1.42, 1.90)] {
                    m.bx(a, b, p, q, z, z + 0.03, .wood, c)
                    m.bx(a + 0.07, b - 0.07, p + 0.07, q - 0.07, z + 0.03, z + 0.055, .wood, c * 1.08)
                }
                m.lathe(V3(sx * 0.14, 1.02, z + 0.07), [V2(0.035, 0), V2(0.035, 0.05), V2(0.0, 0.06)], 8, .gold, V3(0.8, 0.6, 0.3))
            }
            for k in 1..<8 {
                let a = Float(k) / 8 * .pi
                m.beam(
                    V3(cos(a) * 0.34, sp + sin(a) * 0.34, z + 0.03), V3(cos(a) * (r - 0.06), sp + sin(a) * (r - 0.06), z + 0.03), 0.035,
                    .iron, Kit.iron)
            }
            m.band(V2(0, sp), 0.30, 0.36, 0, .pi, z + 0.05, 8, .iron, Kit.iron)
        }
        m.ao = 1
    }
}

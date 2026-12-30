import Metal
import simd
import Foundation

/// How much of the sky a place in the town sees, reckoned once from the heights of its houses and the crowns of its trees: a number every 4 m for four heights above the ground. A lane is darker than a square, and the haze in it hangs in the same shade as its walls: bounced light, reflections and distance go by this map instead of one number for every street.
enum TownSky {
    // 2 km across, then it begins again; the shaders know the heights too (skyShare)
    static let n = 512, cell: Float = 4, tall: [Float] = [1.5, 8, 16, 28]
    private static var pages: [(texture: MTLTexture, slot: Float)] = []
    private(set) static var tex: MTLTexture?, slot: Float = 0
    private static let bytes = n * n * 4
    private static var middle = V2.zero

    // The shader repeats every 2048 m. Select the overlapping window nearest
    // the camera, so opposite ends of the town never darken one another.
    private static func page(_ p: V2) -> Int {
        known.count > bytes ? (p.x < middle.x ? 0 : 1) + (p.y < middle.y ? 0 : 2) : 0
    }

    static func select(_ p: V2) -> Float {
        if pages.count < 4 { return slot }
        let q = pages[page(p)]
        tex = q.texture
        return q.slot
    }
    /// its place in the table of textures, half open until the map is known. The town may be surveyed before or after the renderer is made: what is known already stays
    static func install(_ m: Materials) {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: n, height: n, mipmapped: false)
        d.usage = .shaderRead
        let count = Town.source?.wholeSixth == true && m.tex.count <= 508 ? 4 : 1
        gate.lock()
        pages = (0..<count).map { _ in
            let t = GPU.need(GPU.dev.makeTexture(descriptor: d))
            t.label = "sky of the town"
            return (t, Float(m.add(t)))
        }
        tex = pages[0].texture
        slot = pages[0].slot
        show()
        gate.unlock()
    }
    private static var known: [UInt8] = [], gate = NSLock()
    /// what the eye itself sees of the sky; w: a place in the world, h: metres above the ground
    static func share(_ w: V2, _ h: Float) -> Float {
        gate.lock()
        defer { gate.unlock() }
        if known.isEmpty { return 0.5 }
        let offset = page(w) * bytes
        let u = w / cell - 0.5, f = V2(u.x.rounded(.down), u.y.rounded(.down)), t = u - f
        func at(_ i: Int, _ j: Int, _ l: Int) -> Float {
            Float(known[offset + (((Int(f.y) + j) % n + n) % n * n + ((Int(f.x) + i) % n + n) % n) * 4 + l]) / 255
        }
        func layer(_ l: Int) -> Float { mix(mix(at(0, 0, l), at(1, 0, l), t.x), mix(at(0, 1, l), at(1, 1, l), t.x), t.y) }
        return h < 8
            ? mix(layer(0), layer(1), clampf((h - 1.5) / 6.5, 0, 1))
            : (h < 16
                ? mix(layer(1), layer(2), (h - 8) / 8)
                : mix(mix(layer(2), layer(3), clampf((h - 16) / 12, 0, 1)), 1, clampf((h - 30) / 14, 0, 1)))
    }
    static func fill(_ b: [UInt8], center: V2 = .zero) {
        gate.lock()
        middle = center
        known = b
        show()
        gate.unlock()
    }
    private static func show() {
        (known.isEmpty ? [UInt8](repeating: 128, count: n * n * 4) : known).withUnsafeBytes {
            for (i, p) in pages.enumerated() {
                let offset = known.count > bytes ? i * bytes : 0
                p.texture.replace(
                    region: MTLRegionMake2D(0, 0, n, n), mipmapLevel: 0, withBytes: $0.baseAddress! + offset, bytesPerRow: n * 4)
            }
        }
    }
    /// for tests: how many numbers of the picture the chip reads are not those of the map, and how many different ones there are
    static var shown: (wrong: Int, kinds: Int) {
        gate.lock()
        defer { gate.unlock() }
        guard !pages.isEmpty, !known.isEmpty else { return (bytes, 0) }
        var b = [UInt8](repeating: 0, count: bytes * pages.count)
        b.withUnsafeMutableBytes { p in
            for (i, q) in pages.enumerated() {
                q.texture.getBytes(p.baseAddress! + i * bytes, bytesPerRow: n * 4, from: MTLRegionMake2D(0, 0, n, n), mipmapLevel: 0)
            }
        }
        return (zip(b, known).lazy.filter { $0 != $1 }.count, Set(b).count)
    }

    static func map(_ tiles: [PlanTile], wide: Bool, ground: @escaping (V2) -> Float) -> [UInt8] {
        func m(_ p: MM) -> V2 { V2(Float(Double(p.x) / 1000), Float(Double(p.y) / 1000)) }
        let size = wide ? 2 * n : n
        func at(_ i: Int, _ j: Int) -> Int { (j & (size - 1)) * size + (i & (size - 1)) }
        func c(_ v: Float) -> Int { Int((v / cell).rounded(.down)) }
        guard let t0 = tiles.first else { return [UInt8](repeating: 128, count: n * n * 4) }
        var x0 = t0.x, x1 = t0.x, z0 = t0.z, z1 = t0.z
        for t in tiles {
            x0 = min(x0, t.x)
            x1 = max(x1, t.x)
            z0 = min(z0, t.z)
            z1 = max(z1, t.z)
        }
        let k = Int(256 / cell)
        var top = [Float](repeating: -1000, count: size * size), crown = top, leafy = [Float](repeating: 0, count: size * size)
        for t in tiles {
            for h in t.houses where h.home {
                let r = h.rings.map { $0.map(m) }
                guard let f = r.first, f.count > 2 else { continue }
                let lo = f.reduce(f[0]) { simd_min($0, $1) }, hi = f.reduce(f[0]) { simd_max($0, $1) },
                    eaves = Float(h.base + h.tall) / 100, peak = max(eaves, Float(h.base + (h.more?.top ?? 0)) / 100),
                    y = eaves + min(peak - eaves, 12) * 0.5
                for j in c(lo.y)...c(hi.y) {
                    for i in c(lo.x)...c(hi.x) {
                        let p = V2(Float(i) + 0.5, Float(j) + 0.5) * cell
                        if polyContains(f, p) && !r.dropFirst().contains(where: { polyContains($0, p) }) {
                            let q = at(i, j)
                            top[q] = max(top[q], y)
                        }
                    }
                }
            }
            for i in t.items where i.kind == .tree && i.level >= 0 {
                let p = m(i.p), H = Float(i.size) / 100, R = clampf(H * 0.28, 1.2, 6), y = ground(p) + H
                for j in c(p.y - R)...c(p.y + R) {
                    for i in c(p.x - R)...c(p.x + R) {
                        let d = dist(V2(Float(i) + 0.5, Float(j) + 0.5) * cell, p), a = clampf((R + 2 - d) / 4, 0, 1)
                        if a > 0 {
                            let q = at(i, j)
                            crown[q] = max(crown[q], y)
                            leafy[q] = min(1, leafy[q] + a)
                        }
                    }
                }
            }
        }
        // Shadows are local. The offices still reduce the patch of sky over the square.
        if wide {
            for (ring, height) in [(Montparnasse.podium, Float(60.15)), (Montparnasse.slab, 100.7), (Montparnasse.tower, 261)] {
                let lo = ring.reduce(ring[0], simd_min), hi = ring.reduce(ring[0], simd_max)
                for j in c(lo.y)...c(hi.y) {
                    for i in c(lo.x)...c(hi.x) where polyContains(ring, V2(Float(i) + 0.5, Float(j) + 0.5) * cell) {
                        let q = at(i, j)
                        top[q] = max(top[q], height)
                    }
                }
            }
        }
        // sixteen ways to look, twelve steps each: what rises highest there covers the sky below it, a crown lets a third of it through
        let far: [Float] = [4, 8, 12, 16, 20, 28, 36, 48, 64, 84, 110, 150]
        var look: [[(Int, Int, Float)]] = []
        for a in 0..<16 {
            let v = Float(a) / 16 * 2 * .pi
            look.append(far.map { (Int((cos(v) * $0 / cell).rounded()), Int((sin(v) * $0 / cell).rounded()), 1 / max($0 - 1.5, 2)) })
        }
        let I = x0 * k..<(x1 + 1) * k, J = z0 * k..<(z1 + 1) * k, T = top, C = crown, L = leafy, see = look
        let rows = Many.map(J.count) { jj -> [V4] in
            let j = J.lowerBound + jj
            return I.map { i in
                let q = at(i, j), g = ground(V2(Float(i) + 0.5, Float(j) + 0.5) * cell)
                var s = V4(0, 0, 0, 0)
                if T[q] > -999 && T[q] < g { return V4(1, 1, 1, 1) * 0.5 }
                let y = V4(tall[0], tall[1], tall[2], tall[3]) + g
                for d in see {
                    var h = V4(0, 0, 0, 0), w = h
                    for (a, b, r) in d {
                        let k = at(i + a, j + b)
                        if T[k] > -999 { h = simd_max(h, (T[k] - y) * r) }
                        if L[k] > 0 { w = simd_max(w, (C[k] - y) * r * min(1, L[k] * 1.5)) }
                    }
                    let v = 1 / (1 + h * h), u = simd_max(h, w), e = 1 / (1 + u * u)
                    s += v * 0.35 + e * 0.65
                }
                s /= Float(see.count)
                if L[q] > 0 {
                    let H = C[q] - g,
                        over = simd_clamp(
                            (V4(repeating: H * 0.9) - V4(tall[0], tall[1], tall[2], tall[3])) / max(H * 0.5, 1), V4(repeating: 0),
                            V4(repeating: 1))
                    s *= 1 - over * (0.62 * L[q])
                }
                return s
            }
        }
        // inside a house the number of the street before it goes on, so that a wall is not darkened by what lies behind it
        let W = I.count, count = wide ? 4 : 1
        var o = [UInt8](repeating: 128, count: bytes * count)
        for (jj, j) in J.enumerated() {
            for (ii, i) in I.enumerated() {
                let q = at(i, j)
                var s = rows[jj][ii]
                if T[q] > -999 {
                    let g = ground(V2(Float(i) + 0.5, Float(j) + 0.5) * cell)
                    for l in 0..<4 where tall[l] + g < T[q] {
                        var a: Float = 0, w: Float = 0
                        for r in 1...2 where w == 0 {
                            for y in -r...r {
                                for x in -r...r {
                                    let u = jj + y, v = ii + x
                                    if u < 0 || v < 0 || u >= rows.count || v >= W || T[at(i + x, j + y)] > -999 { continue }
                                    a += rows[u][v][l]
                                    w += 1
                                }
                            }
                        }
                        s[l] = w > 0 ? a / w : 0.25
                    }
                }
                let pixel = ((j & (n - 1)) * n + (i & (n - 1))) * 4
                for page in 0..<count {
                    if page & 1 == 0 ? ii >= n : ii < W - n { continue }
                    if page & 2 == 0 ? jj >= n : jj < J.count - n { continue }
                    for l in 0..<4 { o[page * bytes + pixel + l] = UInt8(clampf(s[l] * 255 + 0.5, 0, 255)) }
                }
            }
        }
        return o
    }
}

import Metal
import simd
import Foundation

/// What skin has beyond the scans: where blood, oil, shade and stubble lie on a face, the relief of pores that is too fine for the photographs, and how much light reaches every point of a head and a hand past nose, brow, chin, hair, hat and collar.
enum Complexion {
    /// numbers of the two pictures in the material table
    private(set) static var zones: UInt32 = 0, grain: UInt32 = 0, lines: UInt32 = 0
    /// both pictures packed beside the numbers that say which half of a scan was in the shade. Must match skinMaps in 35_people
    static func packed(_ sides: UInt32) -> UInt32 { sides | zones << 8 | grain << 20 }

    static func naris(_ q: V2) -> Float {
        let x = q.x - 0.0138
        return simd_length(V2(x / 0.0085, (q.y - 0.354 - x * 0.31) / 0.0056))
    }

    // Narrow ridges would alias on the mesh. Keep them on the painted edges.
    static func rimHeight(_ q: V2) -> Float {
        let a = q.x, v = q.y
        func bell(_ d: Float, _ width: Float) -> Float {
            let x = d / width
            return exp(-x * x)
        }
        if a < 0.055 && (0.38...0.44).contains(v) {
            let x = a / 0.049
            let bow = 0.391 - 0.003 * bell(a - 0.012, 0.008) + 0.015 * x * x
            let low = 0.427 - 0.020 * x * x
            let border = 0.50 * bell(v - bow, 0.0026) + 0.43 * bell(v - low, 0.0028)
            return border * smooth(0.049, 0.035, a) + 0.47 * bell(a, 0.009) * bell(v - 0.401, 0.005)
        }
        if a < 0.055 && (0.31...0.38).contains(v) {
            let x = (v - 0.348) / 0.018
            let groove = bell(a - 0.035 + 0.009 * x * x, 0.0036) * smooth(1.15, 0.48, abs(x))
            return 0.44 * bell(naris(q) - 1.28, 0.46) * smooth(0.005, 0.011, a) - 0.70 * groove
        }
        if (0.21...0.31).contains(a) && (0.28...0.43).contains(v) {
            let arc = simd_length((q - V2(0.257, 0.352)) / V2(0.025, 0.051))
            return 0.72 * bell(arc - 0.94, 0.18) * smooth(0.405, 0.357, v)
        }
        return 0
    }

    // MARK: pictures
    /// all heads share one layout, so one picture serves everybody. Red: blood close under the skin. Green: oil. Blue: how open a place is, for creases finer than the mesh. Alpha: above the cheeks the dark ring under the eye, below them where a shaved beard shows
    static func zone(_ u: V2) -> V4 {
        let a = abs(u.x - 0.5), v = u.y, q = V2(a, v)
        func e(_ c: V2, _ r: V2) -> Float {
            let d = (q - c) / r
            return exp(-simd_dot(d, d))
        }
        func line(_ p: V2, _ o: V2, _ w: Float) -> Float {
            let d = o - p, t = clampf(simd_dot(q - p, d) / simd_dot(d, d), 0, 1), x = simd_length((q - p - d * t) * V2(1, 1.24)) / w
            return exp(-x * x)
        }
        var blood = 0.114 * e(V2(0.092, 0.344), V2(0.074, 0.050))
        blood +=
            0.19 * e(V2(0, 0.346), V2(0.028, 0.022)) + 0.095 * e(V2(0.027, 0.347), V2(0.012, 0.012)) + 0.065
            * e(V2(0.268, 0.350), V2(0.032, 0.062))
        blood +=
            0.14 * e(V2(0, 0.448), V2(0.030, 0.018)) + 0.12 * e(V2(0.068, 0.273), V2(0.030, 0.012)) + 0.22
            * e(V2(0.046, 0.292), V2(0.010, 0.010)) + 0.09 * e(V2(0.070, 0.300), V2(0.032, 0.007)) + 0.09
            * e(V2(0, 0.245), V2(0.030, 0.020)) + 0.025 * smooth(0.47, 0.54, v)
        var oil = 0.75 * e(V2(0, 0.195), V2(0.095, 0.045))
        oil +=
            0.85 * e(V2(0, 0.315), V2(0.017, 0.045)) + 0.55 * e(V2(0, 0.350), V2(0.030, 0.016)) + 0.50
            * e(V2(0.108, 0.312), V2(0.038, 0.020)) + 0.40 * e(V2(0, 0.449), V2(0.026, 0.016)) + 0.35
            * e(V2(0.068, 0.268), V2(0.032, 0.012)) + 0.30 * e(V2(0, 0.378), V2(0.034, 0.010))
        var shut = 0.38 * line(V2(0.024, 0.335), V2(0.034, 0.354), 0.0050)
        shut = max(shut, 0.89 * smooth(1.30, 0.52, naris(q)), 0.40 * e(V2(0, 0.3590), V2(0.020, 0.0050)))
        shut = max(shut, 0.55 * e(V2(0.047, 0.407), V2(0.0060, 0.0055)), 0.34 * line(V2(0, 0.4065), V2(0.044, 0.4070), 0.0030))
        shut = max(shut, 0.28 * e(V2(0, 0.432), V2(0.026, 0.0065)))
        shut = max(shut, 0.40 * e(V2(0.043, 0.290), V2(0.0065, 0.0070)), 0.30 * line(V2(0.050, 0.268), V2(0.092, 0.272), 0.0038))
        shut = max(shut, 0.45 * e(V2(0.262, 0.352), V2(0.012, 0.022)), 0.18 * e(V2(0, 0.268), V2(0.020, 0.008)))
        let ring = 0.9 * max(line(V2(0.050, 0.303), V2(0.082, 0.306), 0.0085), 0.7 * e(V2(0.046, 0.296), V2(0.010, 0.012))),
            s = v + a * 0.28
        var beard = smooth(0.362, 0.400, s) * (1 - smooth(0.185, 0.235, a)) * smooth(0.560, 0.475, v + a * 0.30)
        beard = max(beard, 0.95 * smooth(1.15, 0.65, simd_length((q - V2(0, 0.379)) / V2(0.052, 0.013))))
        let lip = simd_length((q - V2(0, 0.4075)) / V2(0.049, 0.0215))
        beard *= smooth(0.95, 1.12, lip)
        return V4(clampf(blood, 0, 1), clampf(oil, 0, 1), 1 - shut, clampf(v < 0.335 ? ring : beard, 0, 1))
    }
    /// A repeating 16 mm patch. Red and green hold slope, blue holds openness and alpha holds stubble roots.
    private static func relief(_ N: Int) -> [UInt8] {
        var r = RNG(4711)
        // Keep the old pore centres and every stubble root in place.
        for _ in 0..<(21 * 21 * 2) { _ = r.next() }
        let pores = (0..<88).map { _ in V4(r.f(), r.f(), r.r(0.10, 0.20) / 16, r.r(0.4, 1)) },
            hairs = (0..<230).map { _ in V4(r.f(), r.f(), r.r(-0.5, 0.5), r.r(0.6, 1)) }
        var h = [Float](repeating: 0, count: N * N), open = h, root = h
        func stamp(_ c: V2, _ reach: Float, _ f: (V2, Int) -> Void) {
            let n = Int(reach * Float(N)) + 1, X = Int(c.x * Float(N)), Y = Int(c.y * Float(N))
            for y in (Y - n)...(Y + n) {
                for x in (X - n)...(X + n) {
                    let p = V2(Float(x) + 0.5, Float(y) + 0.5) / Float(N)
                    f(p - c, ((y % N + N) % N) * N + (x % N + N) % N)
                }
            }
        }
        // Short, tapered furrows cross without enclosing a flat patch of skin.
        var lines = RNG(8143)
        for _ in 0..<1250 {
            let angle = (lines.chance(0.5) ? Float(0.55) : -0.85) + lines.r(-0.55, 0.55), axis = V2(cos(angle), sin(angle)),
                length = lines.r(0.35, 0.80) / 16, width = lines.r(0.085, 0.16) / 16, depth = lines.r(0.04, 0.11)
            stamp(V2(lines.f(), lines.f()), length * 1.9) { d, i in
                let x = simd_dot(d, axis) / length, y = cross2(d, axis) / width
                h[i] -= depth * exp(-x * x - y * y)
            }
        }
        for q in pores {
            stamp(V2(q.x, q.y), q.z * 2.2) { d, i in
                let k = simd_length_squared(d) / (q.z * q.z), e = exp(-k) * q.w
                h[i] -= e * 0.27
                open[i] = max(open[i], e)
            }
        }
        for q in hairs {
            stamp(V2(q.x, q.y), 0.030) { d, i in
                let t = V2(d.x - d.y * q.z, d.y), k = pow(t.x / (0.115 / 16), 2) + pow(t.y / (0.30 / 16), 2)
                root[i] = max(root[i], smooth(1.4, 0.5, k) * q.w)
            }
        }
        var o = [UInt8](repeating: 0, count: N * N * 4)
        func u(_ f: Float) -> UInt8 { UInt8(clampf(f, 0, 1) * 255 + 0.5) }
        for y in 0..<N {
            for x in 0..<N {
                let i = y * N + x, sx = h[y * N + (x + 1) % N] - h[y * N + (x + N - 1) % N],
                    sy = h[((y + 1) % N) * N + x] - h[((y + N - 1) % N) * N + x]
                o[i * 4] = u(0.502 - sx * 1.1)
                o[i * 4 + 1] = u(0.502 - sy * 1.1)
                o[i * 4 + 2] = u(1 - open[i])
                o[i * 4 + 3] = u(root[i])
            }
        }
        return o
    }
    /// what life writes into a face, laid out like the pictures of the heads. Red and green: the slope of furrows on the forehead, crow's feet, folds beside nose and mouth, the fine lines of lips and lids, rings of the neck, and between them the slight unevenness that every skin has. Blue: how open. Alpha: uneven colour, little veins and paler spots between two and ten millimetres
    private static func age(_ N: Int) -> [UInt8] {
        var grid = [Float](repeating: 0, count: 4096), r = RNG(977)
        for i in 0..<4096 { grid[i] = r.f() }
        let cells = grid, size = HeadMaps.metric
        func noise(_ x: Float, _ y: Float) -> Float {
            let i = Int(x.rounded(.down)), j = Int(y.rounded(.down)), a = x - Float(i), b = y - Float(j), u = a * a * (3 - 2 * a),
                v = b * b * (3 - 2 * b)
            func c(_ i: Int, _ j: Int) -> Float { cells[((j & 63) << 6) + (i & 63)] }
            return mix(mix(c(i, j), c(i + 1, j), u), mix(c(i, j + 1), c(i + 1, j + 1), u), v)
        }
        /// a furrow along a line, in millimetres deep: narrow at the bottom, with a soft roll on both sides; it fades towards its ends
        func furrow(_ q: V2, _ p: V2, _ o: V2, _ w: Float, _ bend: Float = 0) -> Float {
            let a = p * size * 1000, b = o * size * 1000, c = q * size * 1000, d = b - a, L = simd_length(d),
                t = simd_dot(c - a, d) / (L * L)
            if t < -0.05 || t > 1.05 { return 0 }
            let n = V2(-d.y, d.x) / L, x = (simd_dot(c - a, n) - bend * 4 * t * (1 - t)) / w
            if abs(x) > 4 { return 0 }
            return (exp(-x * x) - 0.07 * exp(-(abs(x) - 1.9) * (abs(x) - 1.9))) * smooth(-0.02, 0.22, t) * smooth(1.02, 0.75, t)
        }
        var h = [Float](repeating: 0, count: N * N), dark = h, tint = h
        h.withUnsafeMutableBufferPointer { h in
            dark.withUnsafeMutableBufferPointer { dark in
                tint.withUnsafeMutableBufferPointer { tint in
                    let H = UncheckedBox(h), D = UncheckedBox(dark), T = UncheckedBox(tint)
                    DispatchQueue.concurrentPerform(iterations: N) { y in
                        for x in 0..<N {
                            let u = (Float(x) + 0.5) / Float(N), v = (Float(y) + 0.5) / Float(N), a = abs(u - 0.5), q = V2(a, v),
                                side: Float = u > 0.5 ? 31 : 0, mx = u * 420, my = v * 520
                            // The lower right is clear of both head and hand UVs. Keep the permanent slopes here.
                            if v > 0.82 && u > 0.27 {
                                H.v[y * N + x] = rimHeight(V2(abs(u - 0.625), v - 0.546875))
                                continue
                            }
                            var deep: Float = 0
                            if v < 0.235, v > 0.11, a < 0.15 {
                                let arch = (a - 0.062) * (a - 0.062)
                                for i in 0..<5 {
                                    let k = Float(i)
                                    let wave = 1.8 * noise(u * 23, k) + 0.56 * noise(u * 61, k + 9)
                                    let c = 78 + k * 8.35 + wave + 3 * cells[i + 40] + (260 + 112 * k) * arch
                                    let d = (my - c) / (0.44 + 0.31 * noise(mx * 0.065, k + 7))
                                    let end = 0.086 + 0.05 * cells[i + 50 + Int(side)]
                                    let on = smooth(0.20, 0.64, noise(u * 39 + k * 7.7, k * 3.1)) * smooth(end, end - 0.036, a)
                                    deep += exp(-d * d) * on * (0.15 + 0.07 * cells[i + 60])
                                }
                            }
                            // The frown changes the normal only. Do not paint a stripe into the albedo.
                            let frown =
                                0.22 * furrow(q, V2(0.013, 0.264), V2(0.017, 0.233), 0.79, -0.55)
                                * (0.54 + 0.46 * noise(my * 0.18, side))
                            if a > 0.093 && a < 0.165 && abs(v - 0.287) < 0.045 {
                                let start = V2(0.101, 0.287)
                                for i in 0..<4 {
                                    let k = i + Int(side)
                                    let angle = (Float(i) - 1.35) * 0.40 + 0.14 * (cells[k] - 0.5)
                                    let length = 0.031 + 0.023 * cells[k + 9]
                                    let end = start + V2(cos(angle), sin(angle) * 0.81) * length
                                    let on = smooth(0.14, 0.57, noise(mx * 0.19, Float(k) + 21))
                                    deep += (0.13 + 0.056 * cells[k + 15]) * on * furrow(q, start, end, 0.43, angle * 0.65)
                                }
                            }
                            deep += 0.45 * furrow(q, V2(-0.03, 0.4305), V2(0.034, 0.4325), 1.6, -1)
                            if v > 0.378, v < 0.401, a < 0.050 {
                                let bend = noise(mx * 0.21, my * 0.18)
                                let c = max(0, sin(mx * 1.55 + 2.2 * noise(mx * 0.3, 4) + 0.8 * bend)),
                                    on =
                                        smooth(0.45, 0.75, noise(mx * 0.55 + side, 7)) * smooth(0.378, 0.388, v) * smooth(0.4010, 0.3960, v)
                                        * smooth(0.050, 0.036, a)
                                deep += 0.10 * c * c * c * c * on * smooth(0.002, 0.008, a) * (0.85 + 0.15 * bend)
                            }
                            // the lips themselves
                            if v > 0.392, v < 0.428, a < 0.052 {
                                let c = sin(mx * 3.6 + 3 * noise(mx * 0.5, my * 0.25))
                                deep += 0.10 * c * smooth(1.05, 0.75, simd_length((q - V2(0, 0.4075)) / V2(0.049, 0.0205)))
                            }
                            for (c, k) in [(Float(0.512), Float(0.5)), (0.538, 0.6)] {
                                let d = (v + 0.010 * noise(u * 9, c * 90) + a * a * 0.35 - c) * 520 / 1.5
                                deep += k * exp(-d * d) * smooth(0.21, 0.10, a) * (0.5 + 0.5 * noise(u * 20, c * 40))
                            }
                            // what every skin has: shallow dents and swellings of two to five millimetres, on cheeks and chin more than on the forehead
                            let rough: Float =
                                (noise(mx * 0.42, my * 0.42) - 0.5) * 0.26 + (noise(mx * 0.95 + 7, my * 0.95) - 0.5) * 0.17
                                + (noise(mx * 1.9, my * 1.9 + 3) - 0.5) * 0.10
                            H.v[y * N + x] = rough * (v > 0.30 ? 1.25 : 0.85) - deep - frown
                            D.v[y * N + x] = max(deep, 0)
                            let t1 = noise(mx * 0.10 + 3, my * 0.10), t2 = noise(mx * 0.24, my * 0.24 + 11),
                                t3 = noise(mx * 0.62 + 5, my * 0.62)
                            T.v[y * N + x] = 0.5 + (t1 - 0.5) * 0.45 + (t2 - 0.5) * 0.50 + (t3 - 0.5) * 0.40
                        }
                    }
                }
            }
        }
        // the lower left corner, which no face uses: veins on the back of a hand, a piece of six by twelve centimetres that joins on to itself; the slopes per millimetre of height, and where the veins are
        let S = N / 4, y0 = N - S
        func loop(_ x: Float, _ y: Float, _ nx: Int, _ ny: Int, _ s: Int) -> Float {
            let i = Int(x.rounded(.down)), j = Int(y.rounded(.down)), a = x - Float(i), b = y - Float(j), u = a * a * (3 - 2 * a),
                v = b * b * (3 - 2 * b)
            func c(_ i: Int, _ j: Int) -> Float { cells[(((j % ny + ny) % ny) * 61 + (i % nx + nx) % nx + s) & 4095] }
            return mix(mix(c(i, j), c(i + 1, j), u), mix(c(i, j + 1), c(i + 1, j + 1), u), v)
        }
        func vein(_ x: Int, _ y: Int) -> Float {
            let u = Float(x) / Float(S), v = Float(y) / Float(S), w = loop(u * 4, v * 8, 4, 8, 7) * 0.7
            return 1 - smooth(0, 0.13, abs(loop(u * 6 + w, v * 4, 6, 4, 900) - 0.5))
        }
        var o = [UInt8](repeating: 0, count: N * N * 4)
        func c8(_ f: Float) -> UInt8 { UInt8(clampf(f, 0, 1) * 255 + 0.5) }
        let px = size.x * 1000 / Float(N) * 2, py = size.y * 1000 / Float(N) * 2
        for y in 0..<N {
            for x in 0..<N {
                let i = y * N + x, sx = (h[y * N + min(x + 1, N - 1)] - h[y * N + max(x - 1, 0)]) / px,
                    sy = (h[min(y + 1, N - 1) * N + x] - h[max(y - 1, 0) * N + x]) / py
                o[i * 4] = c8(0.502 - sx * 0.5)
                o[i * 4 + 1] = c8(0.502 - sy * 0.5)
                o[i * 4 + 2] = c8(1 - dark[i] * 0.8)
                o[i * 4 + 3] = c8(tint[i])
            }
        }
        for y in 0..<S {
            for x in 0..<S {
                let i = (y0 + y) * N + x, sx: Float = (vein(x + 1, y) - vein(x - 1, y)) / (120 / Float(S)),
                    sy: Float = (vein(x, y + 1) - vein(x, y - 1)) / (240 / Float(S))
                o[i * 4] = c8(0.502 + sx * 0.5)
                o[i * 4 + 1] = c8(0.502 + sy * 0.5)
                o[i * 4 + 2] = c8(vein(x, y))
                o[i * 4 + 3] = 128
            }
        }
        return o
    }
    static func install(_ m: Materials) {
        func add(_ n: Int, _ b: [UInt8], _ name: String) -> UInt32 {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: n, height: n, mipmapped: true)
            d.usage = .shaderRead
            d.storageMode = .shared
            let t = GPU.need(GPU.dev.makeTexture(descriptor: d))
            t.label = name
            t.replace(region: MTLRegionMake2D(0, 0, n, n), mipmapLevel: 0, withBytes: b, bytesPerRow: n * 4)
            GPU.once {
                let e = GPU.need($0.makeBlitCommandEncoder())
                e.generateMipmaps(for: t)
                e.endEncoding()
            }
            return m.add(t)
        }
        let n = 256
        var z = [UInt8](repeating: 0, count: n * n * 4)
        z.withUnsafeMutableBufferPointer { p in
            let q = UncheckedBox(p)
            DispatchQueue.concurrentPerform(iterations: n) { y in
                for x in 0..<n {
                    let c = zone(V2(Float(x) + 0.5, Float(y) + 0.5) / Float(n))
                    for k in 0..<4 { q.v[(y * n + x) * 4 + k] = UInt8(clampf(c[k], 0, 1) * 255 + 0.5) }
                }
            }
        }
        zones = add(n, z, "skin zones")
        let tile = relief(n), wrinkles = age(1024)
        if CommandLine.arguments.contains("--test") && (CommandLine.arguments.contains("faces") || CommandLine.arguments.contains("heads"))
        {
            checkSkin(tile)
            FaceCheck.relief(wrinkles, tile)
        }
        grain = add(n, tile, "skin grain")
        lines = add(1024, wrinkles, "skin lines")
    }

    private static func checkSkin(_ tile: [UInt8]) {
        var sum = 0, pits = 0, roots = 0
        for i in stride(from: 0, to: tile.count, by: 4) {
            let x = Int(tile[i]) - 128, y = Int(tile[i + 1]) - 128
            sum += x * x + y * y
            if tile[i + 2] < 192 { pits += 1 }
            if tile[i + 3] > 127 { roots += 1 }
        }
        // Before, RMS slope at .45 strength was .312, with 4628 dark texels and 5311 stubble texels.
        let slope = sqrt(Double(sum) / Double(tile.count / 4)) * 0.90 / 255
        SelfTest.check((0.04...0.10).contains(slope), String(format: "skin RMS slope %.3f", slope))
        SelfTest.check((1000...2500).contains(pits) && roots == 5311, "skin texels in pits \(pits), in stubble \(roots)")
        // Before, .301 at the ear and .073 under the jaw.
        let ear = zone(V2(0.768, 0.350)).x, jaw = zone(V2(0.5, 0.510)).x
        SelfTest.check(ear < 0.08 && jaw < 0.02, String(format: "blood at ear %.3f and under jaw %.3f", ear, jaw))
    }

    // Search only the neighbouring cells. Loose single hairs must not leave spots on the skin.
    struct HairShade {
        private var cells: [SIMD3<Int32>: [V3]] = [:]
        private func cell(_ p: V3) -> SIMD3<Int32> { SIMD3<Int32>((p / 0.026).rounded(.down)) }

        init(_ hair: HairGeo?, _ style: Hair.Style) {
            guard let hair, style != .bald && style != .buzz && style != .sides else { return }
            hair.points { p in
                let i = cell(p)
                cells[i, default: []].append(p)
            }
        }

        func shade(_ v: PV) -> Float {
            guard !cells.isEmpty, v.aux >> 24 == Cast.Kind.face.rawValue << 4 else { return 0 }
            let mask = max(smooth(0.267, 0.210, v.v), smooth(0.12, 0.18, abs(v.u - 0.5)), smooth(0.46, 0.54, v.v))
            guard mask > 0 else { return 0 }
            let p = V3(v.px, v.py, v.pz), i = cell(p)
            var d: Float = 0.026 * 0.026
            for z: Int32 in -1...1 {
                for y: Int32 in -1...1 {
                    for x: Int32 in -1...1 {
                        guard let points = cells[i &+ SIMD3(x, y, z)] else { continue }
                        for q in points { d = min(d, simd_distance_squared(p, q)) }
                    }
                }
            }
            return 0.22 * mask * smooth(0.026, 0.002, sqrt(d))
        }
    }

    // MARK: how open every point is
    /// directions spread evenly, and how much light usually comes from there in a street: most from above, some from the houses, little from the ground
    private static let ways: [(d: V3, l: Float)] = (0..<44).map { i in
        let y = 1 - (Float(i) + 0.5) / 22, r = (1 - y * y).squareRoot(), a = Float(i) * 2.3999632
        return (V3(cos(a) * r, y, sin(a) * r), 0.30 + 0.70 * smooth(-0.25, 0.55, y))
    }
    /// writes into every point of the skin how much of the light around it gets there. `hands` are the middles of both hands in the resting body
    static func shade(_ l: inout [Cast.Soup], _ hair: HairGeo?, _ style: Hair.Style, _ eyes: V3, _ hands: [V3]) {
        part(&l, hair, eyes + V3(0, -0.055, -0.045), 0.24, 224)
        for h in hands { part(&l, nil, h, 0.135, 128) }
        let shadow = HairShade(hair, style)
        for level in l.indices {
            for i in l[level].v.indices {
                let v = l[level].v[i], f = shadow.shade(v)
                if f == 0 { continue }
                let ao = Float(v.aux >> 16 & 255) * (1 - f)
                l[level].v[i].aux = v.aux & 0xff00ffff | UInt32(ao.rounded()) << 16
            }
        }
    }
    private static func part(_ l: inout [Cast.Soup], _ hair: HairGeo?, _ c: V3, _ half: Float, _ G: Int) {
        func skin(_ aux: UInt32) -> Bool {
            let k = aux >> 28
            return k == Cast.Kind.face.rawValue && aux >> 24 & 15 == 0 || k == Cast.Kind.hand.rawValue || k == Cast.Kind.eye.rawValue
        }
        // what stands in the way: everything solid close by, but not lashes, glasses or the loose lid; and the strips of hair, which let some light through
        var tri: [V3] = []
        do {
            let s = l[0]
            for t in stride(from: 0, to: s.o.count, by: 3) {
                let a = s.v[Int(s.o[t])], k = a.aux >> 28
                if k == Cast.Kind.lash.rawValue || k == Cast.Kind.hard.rawValue || k == Cast.Kind.mouth.rawValue
                    || k == Cast.Kind.face.rawValue && a.aux >> 24 & 15 == 2
                {
                    continue
                }
                let q = (0..<3).map { j -> V3 in
                    let v = s.v[Int(s.o[t + j])]
                    return V3(v.px, v.py, v.pz) - c
                }
                if q.contains(where: { max(abs($0.x), abs($0.y), abs($0.z)) < half * 1.1 }) { tri += q }
            }
        }
        var strand: [V4] = []
        if let h = hair {
            for b in h.batches where b.kind != .beard {
                let r = (b.row.0.contents() + b.row.1).assumingMemoryBound(to: HairGeo.Row.self)
                let n = b.rows * b.cards, each = max(1, n / 5000) | 1
                for i in stride(from: 0, to: n, by: each) {
                    let q = r[i], p = V3(Float(q.x), Float(q.y), Float(q.z)) + h.c - c
                    if max(abs(p.x), abs(p.y), abs(p.z)) < half { strand.append(V4(p, Float(q.w) * 1e-4 * Float(each))) }
                }
            }
        }
        var at: [(Int, Int, V3, V3)] = []
        for (k, s) in l.enumerated() {
            for (i, v) in s.v.enumerated() where skin(v.aux) {
                let p = V3(v.px, v.py, v.pz) - c
                if simd_length(p) < half * 0.98 { at.append((k, i, p, Geo.normal(v.n))) }
            }
        }
        if at.isEmpty { return }
        var got = [Float](repeating: 0, count: at.count), all = got, z = [Float](repeating: 0, count: G * G), hz = z, thick = z
        let g = Float(G) / (2 * half)
        for w in ways {
            let d = w.d, x = simd_normalize(simd_cross(abs(d.y) < 0.9 ? V3(0, 1, 0) : V3(1, 0, 0), d)), y = simd_cross(d, x)
            z.withUnsafeMutableBufferPointer { z in
                hz.withUnsafeMutableBufferPointer { hz in
                    thick.withUnsafeMutableBufferPointer { thick in
                        tri.withUnsafeBufferPointer { tri in
                            for i in 0..<(G * G) {
                                z[i] = -9
                                hz[i] = -9
                                thick[i] = 0
                            }
                            for t in stride(from: 0, to: tri.count, by: 3) {
                                func q(_ p: V3) -> V3 {
                                    V3(simd_dot(p, x) * g + Float(G) / 2, simd_dot(p, y) * g + Float(G) / 2, simd_dot(p, d))
                                }
                                let a = q(tri[t]), b = q(tri[t + 1]), e = q(tri[t + 2]),
                                    D = (b.x - a.x) * (e.y - a.y) - (b.y - a.y) * (e.x - a.x)
                                if abs(D) < 1e-5 { continue }
                                let x0 = max(0, Int(max(min(a.x, b.x, e.x), 0))), x1 = min(G - 1, Int(min(max(a.x, b.x, e.x), Float(G)))),
                                    y0 = max(0, Int(max(min(a.y, b.y, e.y), 0))), y1 = min(G - 1, Int(min(max(a.y, b.y, e.y), Float(G))))
                                if x0 > x1 || y0 > y1 { continue }
                                let k = 1 / D
                                for j in y0...y1 {
                                    for i in x0...x1 {
                                        let px = Float(i) + 0.5, py = Float(j) + 0.5,
                                            u = ((px - a.x) * (e.y - a.y) - (py - a.y) * (e.x - a.x)) * k,
                                            v = ((b.x - a.x) * (py - a.y) - (b.y - a.y) * (px - a.x)) * k
                                        if u < -0.001 || v < -0.001 || u + v > 1.002 { continue }
                                        let f = a.z + u * (b.z - a.z) + v * (e.z - a.z)
                                        if f > z[j * G + i] { z[j * G + i] = f }
                                    }
                                }
                            }
                            for s in strand {
                                let p = V3(s.x, s.y, s.z), i = Int(simd_dot(p, x) * g + Float(G) / 2),
                                    j = Int(simd_dot(p, y) * g + Float(G) / 2), n = 2
                                if i < n || j < n || i >= G - n || j >= G - n { continue }
                                let f = simd_dot(p, d), k = s.w * 14
                                for b in -n...n {
                                    for a in -n...n {
                                        let o = (j + b) * G + i + a
                                        hz[o] = max(hz[o], f)
                                        thick[o] += k
                                    }
                                }
                            }
                            for (k, q) in at.enumerated() {
                                let nl = simd_dot(q.3, d)
                                if nl < 0.04 { continue }
                                let m = nl * w.l, p = q.2 + q.3 * 0.0034 + d * 0.0010, fx = simd_dot(p, x) * g + Float(G) / 2 - 0.5,
                                    fy = simd_dot(p, y) * g + Float(G) / 2 - 0.5, i = Int(max(fx, 0)), j = Int(max(fy, 0)),
                                    f = simd_dot(p, d) + 0.0016
                                all[k] += m
                                if i >= G - 1 || j >= G - 1 {
                                    got[k] += m
                                    continue
                                }
                                let a = fx - Float(i), b = fy - Float(j), o = j * G + i
                                func s(_ o: Int) -> Float { z[o] > f ? 0 : (hz[o] > f + 0.003 ? 0.34 + 0.66 * exp(-thick[o]) : 1) }
                                let top = s(o) * (1 - a) + s(o + 1) * a, low = s(o + G) * (1 - a) + s(o + G + 1) * a
                                got[k] += m * (top * (1 - b) + low * b)
                            }
                        }
                    }
                }
            }
        }
        for (k, q) in at.enumerated() where all[k] > 0 {
            let edge = smooth(half * 0.98, half * 0.80, simd_length(q.2)), a = mix(1, got[k] / all[k], edge), o = l[q.0].v[q.1].aux
            l[q.0].v[q.1].aux = o & 0xff00ffff | UInt32(clampf(a, 0, 1) * 255 + 0.5) << 16
        }
    }
}

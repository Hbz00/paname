import Metal
import simd
import Foundation

/// Pictures worked out from the scanned heads when the game starts: the skin as it would look without its hair, and how far every point of the scalp lies inside the hairline.
enum HeadMaps {
    static let n = 256
    /// ids of the skin picture of each head, and of each hairline: "f" women, a scan's own name, "m" the mean of the men, "crown" what is left on a bald crown
    static var skin: [String: UInt32] = [:], turned: [String: UInt32] = [:], line: [String: UInt32] = [:], inside: [String: [Float]] = [:]
    /// metres that one step across and down the picture is worth on the face
    static let metric = V2(0.42, 0.52)
    /// the share of hair in a picture of a head. All heads share one layout, so ears, beard and face are known places
    static func hairy(_ px: [V3], _ ref: V3) -> [Float] {
        let N = n, L0 = simd_dot(ref, V3(0.2126, 0.7152, 0.0722))
        var h = Array(repeating: Float(0), count: N * N)
        for y in 0..<N {
            for x in 0..<N {
                let u = V2((Float(x) + 0.5) / Float(N), (Float(y) + 0.5) / Float(N)), a = abs(u.x - 0.5), v = u.y, c = px[y * N + x],
                    L = simd_dot(c, V3(0.2126, 0.7152, 0.0722)) / L0, warm = (c.x - c.y) / max(c.x + c.y, 1e-4),
                    w0 = (ref.x - ref.y) / (ref.x + ref.y)
                var k = max(smooth(0.52, 0.30, L), smooth(0.80, 0.62, L) * smooth(0.62, 0.42, warm / w0))
                if L < 0.002 { k = 1 }
                // the face with its brows, and the beard
                if v > 0.47 { k = 0 }
                if simd_length(V2(a, v - 0.335) / V2(0.158, 0.205)) < 1 { k = 0 }
                if a < 0.236 && v > 0.352 { k = 0 }
                // the ear and the shade behind it
                if simd_length(V2(a - 0.262, v - 0.360) / V2(0.046, 0.066)) < 1 { k = 0 }
                if a > 0.19 && a < 0.30 && v > 0.40 { k = 0 }
                if a < 0.10 && v < 0.02 { k = 1 }
                h[y * N + x] = k
            }
        }
        return h
    }
    /// some heads were photographed with a lock of hair, or its shade, over one half of the forehead: 1 when that is the right half of the picture, 2 the left half
    static func shaded(_ px: [V3]) -> UInt32 {
        let N = n
        func mean(_ l: Float, _ r: Float) -> Float {
            var s: Float = 0, c: Float = 0
            for y in Int(0.165 * Float(N))..<Int(0.232 * Float(N)) {
                for x in Int(l * Float(N))..<Int(r * Float(N)) {
                    s += simd_dot(px[y * N + x], V3(0.2126, 0.7152, 0.0722))
                    c += 1
                }
            }
            return s / c
        }
        let a = mean(0.36, 0.45), b = mean(0.55, 0.64)
        return b < a * 0.90 ? 1 : (a < b * 0.90 ? 2 : 0)
    }
    /// how much of a place is taken from the other half of the face instead. The same as `turned` in 35_people.metal
    static func turn(_ u: V2, _ k: UInt32) -> Float {
        if k == 0 { return 0 }
        let s = k == 1 ? u.x - 0.5 : 0.5 - u.x
        return smooth(0, 0.035, s) * (1 - smooth(0.256, 0.278, u.y - max(s - 0.10, 0) * 0.9))
    }
    static func blur(_ a: [Float], _ r: Int, _ times: Int = 2) -> [Float] {
        let N = n
        var a = a, b = a
        for _ in 0..<times {
            for y in 0..<N {
                for x in 0..<N {
                    var s: Float = 0, c: Float = 0
                    for d in -r...r where x + d >= 0 && x + d < N {
                        s += a[y * N + x + d]
                        c += 1
                    }
                    b[y * N + x] = s / c
                }
            }
            for y in 0..<N {
                for x in 0..<N {
                    var s: Float = 0, c: Float = 0
                    for d in -r...r where y + d >= 0 && y + d < N {
                        s += b[(y + d) * N + x]
                        c += 1
                    }
                    a[y * N + x] = s / c
                }
            }
        }
        return a
    }
    /// metres to the edge of a mask, positive inside
    static func distance(_ m: [Bool]) -> [Float] {
        let N = n, sx = metric.x / Float(N), sy = metric.y / Float(N)
        func far(_ on: Bool) -> [Float] {
            var g = Array(repeating: V2(1e4, 1e4), count: N * N)
            for i in 0..<(N * N) where m[i] == on { g[i] = V2(0, 0) }
            func d(_ q: V2) -> Float { simd_length(q * V2(sx, sy)) }
            func pull(_ i: Int, _ j: Int, _ o: V2) {
                let q = g[j] + o
                if d(q) < d(g[i]) { g[i] = q }
            }
            for y in 0..<N {
                for x in 0..<N {
                    let i = y * N + x
                    if x > 0 { pull(i, i - 1, V2(1, 0)) }
                    if y > 0 {
                        pull(i, i - N, V2(0, 1))
                        if x > 0 { pull(i, i - N - 1, V2(1, 1)) }
                        if x < N - 1 { pull(i, i - N + 1, V2(-1, 1)) }
                    }
                }
                for x in (0..<(N - 1)).reversed() { pull(y * N + x, y * N + x + 1, V2(-1, 0)) }
            }
            for y in (0..<N).reversed() {
                for x in (0..<N).reversed() {
                    let i = y * N + x
                    if x < N - 1 { pull(i, i + 1, V2(-1, 0)) }
                    if y < N - 1 {
                        pull(i, i + N, V2(0, -1))
                        if x > 0 { pull(i, i + N - 1, V2(1, -1)) }
                        if x < N - 1 { pull(i, i + N + 1, V2(-1, -1)) }
                    }
                }
                for x in 1..<N { pull(y * N + x, y * N + x - 1, V2(1, 0)) }
            }
            return g.map(d)
        }
        let o = far(false), i = far(true)
        return (0..<(N * N)).map { m[$0] ? o[$0] - sx * 0.5 : -(i[$0] - sx * 0.5) }
    }
    /// the hairline of one scan: holes and stray hairs smoothed away, both halves of the head made alike
    static func hairline(_ h: [Float], _ man: Bool) -> [Float] {
        let N = n
        var s = blur(h, 2)
        s = (0..<(N * N)).map { i in
            let x = i % N, y = i / N
            return (s[i] + s[y * N + N - 1 - x]) / 2
        }
        // only what hangs together with the crown
        var m = s.map { $0 > 0.5 }
        if man {
            for y in 0..<N {
                for x in 0..<N {
                    let a = abs((Float(x) + 0.5) / Float(N) - 0.5), v = (Float(y) + 0.5) / Float(N)
                    if a > 0.176 + max(v - 0.32, 0) * 0.20 && a < 0.215 && v > 0.22 && v < 0.352 { m[y * N + x] = true }
                }
            }
        }
        var seen = Array(repeating: false, count: N * N), q: [Int] = []
        for x in 0..<N {
            for y in 0..<6 where m[y * N + x] {
                q.append(y * N + x)
                seen[y * N + x] = true
            }
        }
        while let i = q.popLast() {
            let x = i % N, y = i / N
            for (a, b) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                let X = x + a, Y = y + b
                if X < 0 || Y < 0 || X >= N || Y >= N { continue }
                let j = Y * N + X
                if m[j] && !seen[j] {
                    seen[j] = true
                    q.append(j)
                }
            }
        }
        m = seen
        // and no islands of skin inside
        var out = Array(repeating: false, count: N * N)
        q = []
        let mid = Int(0.32 * Float(N)) * N + N / 2
        out[mid] = true
        q.append(mid)
        while let i = q.popLast() {
            let x = i % N, y = i / N
            for (a, b) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                let X = x + a, Y = y + b
                if X < 0 || Y < 0 || X >= N || Y >= N { continue }
                let j = Y * N + X
                if !m[j] && !out[j] {
                    out[j] = true
                    q.append(j)
                }
            }
        }
        return blur(distance(out.map { !$0 }), 1)
    }
    // Keep these wisps out of both the photograph and the skin used to fill the gap.
    static func repair(_ name: String, _ u: V2) -> Float {
        guard name == "f11" || name == "f08" else { return 0 }
        let hook = smooth(1.1, 0.43, simd_length((u - V2(0.451, 0.410)) / V2(0.008, 0.008)))
        guard name == "f11" else { return hook }
        let side = u.x > 0.5
        let start = side ? V2(0.705, 0.342) : V2(0.288, 0.34)
        let d = (side ? V2(0.742, 0.446) : V2(0.270, 0.421)) - start
        let t = clampf(simd_dot(u - start, d) / simd_length_squared(d), 0, 1)
        let width = mix(0.023, 0.011, t)
        return max(hook, smooth(width, width * 0.58, simd_distance(u, start + d * t)))
    }

    /// the skin without hair: what is hidden is filled from the skin around it, coarse to fine. Alpha says where the photograph must not be used
    static func bare(_ name: String, _ px: [V3], _ ref: V3, _ hair: [Float], _ line: [Float]) -> [V4] {
        let N = n, L0 = simd_dot(ref, V3(0.2126, 0.7152, 0.0722))
        func L(_ c: V3) -> Float { simd_dot(c, V3(0.2126, 0.7152, 0.0722)) / L0 }
        let near = blur(hair, 3, 1)
        var hide = Array(repeating: Float(0), count: N * N), lvl: [(Int, [V4])] = []
        var g = Array(repeating: V4(0, 0, 0, 0), count: N * N)
        for y in 0..<N {
            for x in 0..<N {
                let i = y * N + x, u = V2((Float(x) + 0.5) / Float(N), (Float(y) + 0.5) / Float(N)), a = abs(u.x - 0.5), v = u.y
                var k = max(smooth(-0.016, -0.005, line[i]), smooth(0.10, 0.45, near[i]))
                let me = L(px[i])
                if a > 0.150 && a < 0.240 && v > 0.27 && v < 0.385 {
                    k = max(k, smooth(0.94, 0.78, blurAt(px, x, y, L)) * smooth(0.150, 0.165, a))
                }  // whiskers in front of the ear
                if v > 0.40 && v < 0.56 && a > 0.205 { k = max(k, smooth(0.80, 0.62, blurAt(px, x, y, L))) }  // down on the nape
                if px[i].x + px[i].y < 0.004 { k = 1 }
                k = max(k, repair(name, u))
                hide[i] = k
                var w = (1 - k) * smooth(0.42, 0.66, me)
                if simd_length(V2(a - 0.075, v - 0.283) / V2(0.044, 0.030)) < 1
                    || simd_length(V2(a - 0.075, v - 0.250) / V2(0.062, 0.018)) < 1 || simd_length(V2(a, v - 0.406) / V2(0.054, 0.026)) < 1
                    || v > 0.72 || (a > 0.36 && v > 0.585)
                {
                    w = 0
                }
                if simd_length(V2(a - 0.262, v - 0.360) / V2(0.046, 0.066)) < 1 { w *= 0.25 }
                g[i] = V4(px[i] / ref * w, w)
            }
        }
        var s = N
        lvl.append((s, g))
        while s > 2 {
            let p = lvl.last!.1, h = s / 2
            var q = Array(repeating: V4(0, 0, 0, 0), count: h * h)
            for y in 0..<h {
                for x in 0..<h {
                    q[y * h + x] =
                        (p[y * 2 * s + x * 2] + p[y * 2 * s + x * 2 + 1] + p[(y * 2 + 1) * s + x * 2] + p[(y * 2 + 1) * s + x * 2 + 1])
                        * 0.25
                }
            }
            s = h
            lvl.append((s, q))
        }
        var up = lvl.last!.1.map { $0.w > 1e-5 ? V3($0.x, $0.y, $0.z) / $0.w : V3(1, 1, 1) }, us = lvl.last!.0
        for (sz, p) in lvl.reversed().dropFirst() {
            var o = Array(repeating: V3(0, 0, 0), count: sz * sz)
            for y in 0..<sz {
                for x in 0..<sz {
                    let fx = (Float(x) + 0.5) / 2 - 0.5, fy = (Float(y) + 0.5) / 2 - 0.5, x0 = Int(fx.rounded(.down)),
                        y0 = Int(fy.rounded(.down)), tx = fx - Float(x0), ty = fy - Float(y0)
                    func at(_ a: Int, _ b: Int) -> V3 { up[min(max(b, 0), us - 1) * us + min(max(a, 0), us - 1)] }
                    let c = mix3(mix3(at(x0, y0), at(x0 + 1, y0), tx), mix3(at(x0, y0 + 1), at(x0 + 1, y0 + 1), tx), ty), q = p[y * sz + x],
                        k = clampf(q.w * (sz >= N / 2 ? 0.55 : 1.4), 0, 1)
                    o[y * sz + x] = q.w > 1e-4 ? mix3(c, V3(q.x, q.y, q.z) / q.w, k) : c
                }
            }
            up = o
            us = sz
        }
        return (0..<(N * N)).map { V4(up[$0], hide[$0]) }
    }
    private static func blurAt(_ px: [V3], _ x: Int, _ y: Int, _ f: (V3) -> Float) -> Float {
        var s: Float = 0, c: Float = 0
        for j in -1...1 {
            for i in -1...1 {
                let X = x + i, Y = y + j
                if X < 0 || Y < 0 || X >= n || Y >= n { continue }
                s += f(px[Y * n + X])
                c += 1
            }
        }
        return s / c
    }

    /// reads the eight pictures back at low resolution, works everything out on all cores and hands the results to the material table
    static func install(_ s: Scans, _ m: Materials, _ mean: [String: V3]) {
        let N = n, names = mean.keys.sorted(), size = N * N * 16,
            buf = GPU.need(GPU.dev.makeBuffer(length: size * names.count, options: .storageModeShared)),
            from = names.compactMap { h in s.person(h, 0).map { m.tex[Int(m.table[$0.mats[1]].alb)] } }
        Complexion.install(m)
        if from.count < names.count { return }
        GPU.settle()
        GPU.once { cb in
            let e = GPU.need(cb.makeComputeCommandEncoder())
            e.setComputePipelineState(m.compute("headRead"))
            for (i, t) in from.enumerated() {
                e.setTexture(t, index: 0)
                e.setBuffer(buf, offset: size * i, index: 0)
                e.dispatchThreads(MTLSize(width: N, height: N, depth: 1), threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 1))
            }
            e.endEncoding()
        }
        GPU.settle()
        var lines = Array(repeating: [Float](), count: names.count), bares = Array(repeating: [V4](), count: names.count),
            sides = Array(repeating: UInt32(0), count: names.count)
        let ps = UnsafeMutableBufferPointer<UInt32>.allocate(capacity: names.count), qt = UncheckedBox(ps)
        lines.withUnsafeMutableBufferPointer { a in
            bares.withUnsafeMutableBufferPointer { b in
                let qa = UncheckedBox(a), qb = UncheckedBox(b)
                DispatchQueue.concurrentPerform(iterations: names.count) { i in
                    let p = (buf.contents() + size * i).assumingMemoryBound(to: V4.self),
                        raw = (0..<(N * N)).map { V3(p[$0].x, p[$0].y, p[$0].z) }, side = shaded(raw),
                        px = (0..<(N * N)).map { i in
                            let x = i % N, y = i / N
                            return mix3(
                                raw[i], raw[y * N + N - 1 - x], turn(V2((Float(x) + 0.5) / Float(N), (Float(y) + 0.5) / Float(N)), side))
                        }, ref = mean[names[i]]!, h = hairy(px, ref)
                    qt.v[i] = side
                    let l = hairline(h, !names[i].hasPrefix("f"))
                    qa.v[i] = l
                    qb.v[i] = bare(names[i], px, ref, h, l)
                }
            }
        }
        for i in names.indices { sides[i] = ps[i] }
        ps.deallocate()
        func code(_ f: Float) -> UInt8 {
            let c = clampf(f, 0, 1)
            return UInt8((c < 0.0031308 ? c * 12.92 : 1.055 * pow(c, 1 / 2.4) - 0.055) * 255 + 0.5)
        }
        for (i, h) in names.enumerated() {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm_srgb, width: N, height: N, mipmapped: true)
            d.usage = .shaderRead
            d.storageMode = .shared
            let t = GPU.need(GPU.dev.makeTexture(descriptor: d))
            t.label = "skin " + h
            var b = [UInt8]()
            b.reserveCapacity(N * N * 4)
            for q in bares[i] { b += [code(q.x / 2), code(q.y / 2), code(q.z / 2), UInt8(clampf(q.w, 0, 1) * 255 + 0.5)] }
            t.replace(region: MTLRegionMake2D(0, 0, N, N), mipmapLevel: 0, withBytes: b, bytesPerRow: N * 4)
            GPU.once {
                let bl = GPU.need($0.makeBlitCommandEncoder())
                bl.generateMipmaps(for: t)
                bl.endEncoding()
            }
            skin[h] = m.add(t)
            turned[h] = sides[i]
        }
        // the scanned forehead is a high one
        func at(_ h: String) -> [Float] { lines[names.firstIndex(of: h)!] }
        inside = ["f": at("f11"), "m05": at("m05"), "m08": at("m08"), "b03": at("b03"), "crown": at("m14")]
        let a = at("m05"), b = at("m08"), c = at("b03")
        inside["f"] = inside["f"]!.enumerated().map {
            let u = (Float($0.offset % N) + 0.5) / Float(N), v = (Float($0.offset / N) + 0.5) / Float(N)
            return $0.element + 0.0055 * smooth(0.27, 0.21, v) * smooth(0.20, 0.13, abs(u - 0.5))
        }
        inside["m"] = a.indices.map { (a[$0] + b[$0] + c[$0]) / 3 }
        for (k, f) in inside {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r16Float, width: N, height: N, mipmapped: false)
            d.usage = .shaderRead
            d.storageMode = .shared
            let t = GPU.need(GPU.dev.makeTexture(descriptor: d))
            t.label = "hairline " + k
            let h = f.map { Float16($0) }
            h.withUnsafeBytes {
                t.replace(region: MTLRegionMake2D(0, 0, N, N), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: N * 2)
            }
            line[k] = m.add(t)
        }
    }
    /// metres inside the hairline at a place in the picture
    static func depth(_ k: String, _ u: V2) -> Float {
        guard let f = inside[k] else { return -1 }
        let x = clampf(u.x * Float(n) - 0.5, 0, Float(n) - 1.01), y = clampf(u.y * Float(n) - 0.5, 0, Float(n) - 1.01), i = Int(x),
            j = Int(y), a = x - Float(i), b = y - Float(j)
        return mix(mix(f[j * n + i], f[j * n + i + 1], a), mix(f[(j + 1) * n + i], f[(j + 1) * n + i + 1], a), b)
    }
}

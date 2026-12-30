import Foundation
import AppleTextureEncoder
import simd

/// Mends packed pictures that carry the metal map in their fourth channel. The packing tool told Apple's encoder that this channel is opacity, so wherever there was no metal (0)
/// it kept any colour it liked, often black: hard squares of four points on the street cabinets, planters, café chairs and tables. (The tool is right now and says so in the pack; packs made before are mended here, at the start.)
/// Every smaller level was packed by itself, so it holds the same place a second time: where two neighbouring levels agree the colour is right, where they do not the one that fits its surroundings wins.
enum ScanMend {
    struct Level { var w: Int, h: Int, blocks: [UInt8], px: [UInt8] = [], bad = Set<Int>() }
    private static let coder: at_encoder_t? = at_encoder_create(
        at_texel_format_rgba8_unorm, at_alpha_not_premultiplied, at_block_format_astc_4x4_ldr, at_alpha_not_premultiplied, nil)
    static let floor: UInt8 = 4  // this much metal everywhere (nobody sees it) keeps the encoder honest about colour
    /// blocks of 4 x 4 points to points, and back
    static func open(_ b: [UInt8], _ w: Int, _ h: Int) -> [UInt8] {
        var b = b, o = [UInt8](repeating: 0, count: w * h * 4)
        guard let c = coder else { return o }
        b.withUnsafeMutableBytes { p in
            o.withUnsafeMutableBytes { q in
                var s = at_block_buffer_t(blocks: p.baseAddress!, rowBytes: w * 4, sliceBytes: 0),
                    e = at_texel_region_t(
                        texels: q.baseAddress!, validSize: at_size_t(x: UInt32(w), y: UInt32(h), z: 1), rowBytes: w * 4, sliceBytes: 0)
                _ = at_encoder_decompress_texels(c, &s, &e, at_flags_default)
            }
        }
        return o
    }
    static func close(_ p: [UInt8], _ w: Int, _ h: Int) -> [UInt8] {
        var p = p, o = [UInt8](repeating: 0, count: w * h)
        guard let c = coder else { return o }
        p.withUnsafeMutableBytes { q in
            o.withUnsafeMutableBytes { b in
                var
                    s = at_texel_region_t(
                        texels: q.baseAddress!, validSize: at_size_t(x: UInt32(w), y: UInt32(h), z: 1), rowBytes: w * 4, sliceBytes: 0),
                    d = at_block_buffer_t(blocks: b.baseAddress!, rowBytes: w * 4, sliceBytes: 0)
                _ = at_encoder_compress_texels(c, &s, &d, 1 / 4096, at_flags_default)
            }
        }
        return o
    }
    private static let lin: [Float] = (0..<256).map {
        let x = Float($0) / 255
        return x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4)
    }
    private static func code(_ x: Float) -> Float { (x <= 0.0031308 ? x * 12.92 : 1.055 * pow(max(x, 0), 1 / 2.4) - 0.055) * 255 }
    /// gives back every level with its broken blocks packed anew, and how many there were
    static func mend(_ levels: [[UInt8]], _ w: Int, _ h: Int) -> ([[UInt8]], Int) {
        var L: [Level] = []
        for (i, b) in levels.enumerated() {
            let a = w >> i, c = h >> i
            if a < 4 || c < 4 || b.count != a * c { break }
            L.append(Level(w: a, h: c, blocks: b, px: open(b, a, c)))
        }
        if L.count < 3 { return (levels, 0) }
        func at(_ l: Int, _ x: Int, _ y: Int) -> V3 {
            let k = (y * L[l].w + x) * 4
            return V3(Float(L[l].px[k]), Float(L[l].px[k + 1]), Float(L[l].px[k + 2]))
        }
        func off(_ a: V3, _ b: V3) -> Float {
            let d = simd_abs(a - b)
            return max(d.x, d.y, d.z)
        }
        func light(_ v: V3) -> V3 {
            V3(lin[Int(clampf(v.x + 0.5, 0, 255))], lin[Int(clampf(v.y + 0.5, 0, 255))], lin[Int(clampf(v.z + 0.5, 0, 255))])
        }
        /// the mean of four points as the smaller levels were made from the larger: in light
        func mean(_ a: V3, _ b: V3, _ c: V3, _ d: V3) -> V3 {
            let s = (light(a) + light(b) + light(c) + light(d)) / 4
            return V3(code(s.x), code(s.y), code(s.z))
        }
        let near: Float = 14
        var n = 0, tw = L[1].w, th = L[1].h, truth = [V3](repeating: .zero, count: tw * th), sure = [Float](repeating: 0, count: tw * th)
        // the second level against the first: where they agree the colour is right
        for y in 0..<th {
            for x in 0..<tw {
                let q = at(1, x, y),
                    f = mean(at(0, x * 2, y * 2), at(0, x * 2 + 1, y * 2), at(0, x * 2, y * 2 + 1), at(0, x * 2 + 1, y * 2 + 1))
                if off(q, f) < near {
                    truth[y * tw + x] = q
                    sure[y * tw + x] = 1
                }
            }
        }
        // both can be black by the same mistake: a few dark points alone among bright ones are not to be trusted, a dark part is
        let dark = (0..<(tw * th)).map { sure[$0] > 0 && max(truth[$0].x, truth[$0].y, truth[$0].z) < 40 && L[1].px[$0 * 4 + 3] <= 6 }
        for y in 0..<th {
            for x in 0..<tw where dark[y * tw + x] {
                var k = 0
                for j in max(0, y - 3)...min(th - 1, y + 3) {
                    for i in max(0, x - 3)...min(tw - 1, x + 3) where dark[j * tw + i] { k += 1 }
                }
                if k <= 20 { sure[y * tw + x] = 0 }
            }
        }
        // where not, the one nearer to its sure neighbours wins; if neither is near, a blend of those neighbours
        var sum: [[V4]] = [zip(truth, sure).map { V4($0 * $1, $1) }], a = tw, c = th
        while a > 1 && c > 1 {
            let l = sum.last!, A = a / 2, C = c / 2
            sum.append(
                (0..<(A * C)).map {
                    let x = $0 % A * 2, y = $0 / A * 2
                    return l[y * a + x] + l[y * a + x + 1] + l[(y + 1) * a + x] + l[(y + 1) * a + x + 1]
                })
            (a, c) = (A, C)
        }
        func blend(_ x: Int, _ y: Int) -> V3 {
            var s = V4(0, 0, 0, 0)
            for l in 1..<sum.count {
                let A = tw >> l, C = th >> l, X = x >> l, Y = y >> l
                for j in -1...1 {
                    for i in -1...1 where X + i >= 0 && Y + j >= 0 && X + i < A && Y + j < C { s += sum[l][(Y + j) * A + X + i] }
                }
                if s.w > 2 { break }
            }
            return s.w > 0 ? V3(s.x, s.y, s.z) / s.w : V3(128, 128, 128)
        }
        for y in 0..<th {
            for x in 0..<tw where sure[y * tw + x] == 0 {
                let q = at(1, x, y),
                    f = mean(at(0, x * 2, y * 2), at(0, x * 2 + 1, y * 2), at(0, x * 2, y * 2 + 1), at(0, x * 2 + 1, y * 2 + 1)),
                    s = blend(x, y), dq = off(q, s), df = off(f, s)
                truth[y * tw + x] = min(dq, df) > 50 ? s : (dq < df ? q : f)
            }
        }
        func soft(_ x: Float, _ y: Float) -> V3 {
            let x0 = Int(Foundation.floor(x)), y0 = Int(Foundation.floor(y)), u = x - Float(x0), v = y - Float(y0)
            func t(_ a: Int, _ b: Int) -> V3 { truth[min(max(b, 0), th - 1) * tw + min(max(a, 0), tw - 1)] }
            return mix3(mix3(t(x0, y0), t(x0 + 1, y0), u), mix3(t(x0, y0 + 1), t(x0 + 1, y0 + 1), u), v)
        }
        // the first level: four points share one true colour, so a broken place takes a smooth blend
        for y in 0..<th {
            for x in 0..<tw
            where off(
                mean(at(0, x * 2, y * 2), at(0, x * 2 + 1, y * 2), at(0, x * 2, y * 2 + 1), at(0, x * 2 + 1, y * 2 + 1)), truth[y * tw + x])
                > near
            {
                for (i, j) in [(0, 0), (1, 0), (0, 1), (1, 1)] {
                    set(0, x * 2 + i, y * 2 + j, soft(Float(x) + Float(i) * 0.5 - 0.25, Float(y) + Float(j) * 0.5 - 0.25))
                }
            }
        }
        // single black points
        for y in 0..<L[0].h {
            for x in 0..<L[0].w {
                let q = at(0, x, y)
                if max(q.x, q.y, q.z) < 30 {
                    let s = soft((Float(x) - 0.5) / 2, (Float(y) - 0.5) / 2)
                    if min(s.x, s.y, s.z) > 45 { set(0, x, y, s) }
                }
            }
        }
        for l in 1..<L.count {
            if l > 1 {
                let A = L[l].w, C = L[l].h
                truth = (0..<(A * C)).map {
                    let x = $0 % A * 2, y = $0 / A * 2
                    return mean(truth[y * tw + x], truth[y * tw + x + 1], truth[(y + 1) * tw + x], truth[(y + 1) * tw + x + 1])
                }
                (tw, th) = (A, C)
            }
            for y in 0..<th { for x in 0..<tw where off(at(l, x, y), truth[y * tw + x]) > near { set(l, x, y, truth[y * tw + x]) } }
        }
        func set(_ l: Int, _ x: Int, _ y: Int, _ v: V3) {
            let k = (y * L[l].w + x) * 4
            if L[l].px[k + 3] > 6 { return }
            for c in 0..<3 { L[l].px[k + c] = UInt8(clampf(v[c] + 0.5, 0, 255)) }
            L[l].bad.insert((y / 4) * (L[l].w / 4) + x / 4)
        }
        var out = levels
        for l in L.indices where !L[l].bad.isEmpty {
            let ids = L[l].bad.sorted(), W = L[l].w
            n += ids.count
            var strip = [UInt8](repeating: 0, count: ids.count * 64)  // one block under the other
            for (i, b) in ids.enumerated() {
                let x = b % (W / 4) * 4, y = b / (W / 4) * 4
                for j in 0..<4 {
                    for c in 0..<16 {
                        let v = L[l].px[((y + j) * W + x) * 4 + c]
                        strip[i * 64 + j * 16 + c] = c % 4 == 3 ? max(v, floor) : v
                    }
                }
            }
            let made = close(strip, 4, ids.count * 4)
            for (i, b) in ids.enumerated() { for k in 0..<16 { out[l][b * 16 + k] = made[i * 16 + k] } }
        }
        return (out, n)
    }
}

import Foundation
import ImageIO
import CoreGraphics
import simd
import AppleTextureEncoder

/// Pictures: decoding, resizing, channel packing, mip levels and ASTC compression.
struct Pix { var w: Int, h: Int, v: [UInt8]       // rgba
    /// reads the stored numbers as they are, without colour conversion
    static func load(_ p: Pic, _ size: Int) throws -> Pix {
        let o = [kCGImageSourceShouldCache: false] as CFDictionary; guard let s = p.data.map({ CGImageSourceCreateWithData($0 as CFData, o) }) ?? p.url.map({ CGImageSourceCreateWithURL($0 as CFURL, o) }), let s = s, let i = CGImageSourceCreateImageAtIndex(s, 0, o) else { throw Fail("cannot read picture \(p.url?.lastPathComponent ?? "")") }
        guard i.width <= 16384, i.height <= 16384 else { throw Fail("picture too large") }
        func p2(_ x: Int) -> Int { var k = 4; while k * 2 <= min(x, size) { k *= 2 }; return k }; let w = p2(i.width), h = p2(i.height), gray = i.colorSpace?.model == .monochrome
        let cs = gray ? i.colorSpace! : (i.colorSpace?.model == .rgb ? i.colorSpace! : CGColorSpaceCreateDeviceRGB()), al = !gray && ![.none, .noneSkipLast, .noneSkipFirst].contains(i.alphaInfo)
        guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: cs, bitmapInfo: gray ? CGImageAlphaInfo.none.rawValue : (al ? CGImageAlphaInfo.premultipliedLast : .noneSkipLast).rawValue) else { throw Fail("cannot decode") }
        c.interpolationQuality = .high; c.setBlendMode(.copy); c.draw(i, in: CGRect(x: 0, y: 0, width: w, height: h)); let src = c.data!.assumingMemoryBound(to: UInt8.self), row = c.bytesPerRow; var o2 = [UInt8](repeating: 255, count: w * h * 4)
        for y in 0..<h { for x in 0..<w { let k = (y * w + x) * 4; if gray { let g = src[y * row + x]; o2[k] = g; o2[k + 1] = g; o2[k + 2] = g } else { let q = src + y * row + x * 4, a = al ? Int(q[3]) : 255; for j in 0..<3 { o2[k + j] = a == 0 ? 0 : UInt8(min(255, Int(q[j]) * 255 / a)) }; o2[k + 3] = UInt8(a) } } }
        return Pix(w: w, h: h, v: o2) }
    static func flat(_ r: UInt8, _ g: UInt8, _ b: UInt8, _ a: UInt8) -> Pix { Pix(w: 4, h: 4, v: (0..<16).flatMap { _ in [r, g, b, a] }) }
    func fit(_ W: Int, _ H: Int) -> Pix { if w == W && h == H { return self }; var o = [UInt8](repeating: 0, count: W * H * 4); for y in 0..<H { let fy = (Float(y) + 0.5) * Float(h) / Float(H) - 0.5, y0 = Int(floor(fy)), ty = fy - Float(y0); for x in 0..<W { let fx = (Float(x) + 0.5) * Float(w) / Float(W) - 0.5, x0 = Int(floor(fx)), tx = fx - Float(x0)
        func at(_ a: Int, _ b: Int, _ c: Int) -> Float { Float(v[(((b % h) + h) % h * w + ((a % w) + w) % w) * 4 + c]) }; for c in 0..<4 { let a = at(x0, y0, c) * (1 - tx) + at(x0 + 1, y0, c) * tx, b = at(x0, y0 + 1, c) * (1 - tx) + at(x0 + 1, y0 + 1, c) * tx; o[(y * W + x) * 4 + c] = UInt8(clampf(a * (1 - ty) + b * ty + 0.5, 0, 255)) } } }; return Pix(w: W, h: H, v: o) }
}
let toLin: [Float] = (0..<256).map { let x = Float($0) / 255; return x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
func toS(_ x: Float) -> UInt8 { UInt8(clampf((x <= 0.0031308 ? x * 12.92 : 1.055 * pow(x, 1 / 2.4) - 0.055) * 255 + 0.5, 0, 255)) }

enum Kind { case color, normal }
final class Packer {
    var h = ScanPack(honest: true), blob = Data(), stats: [String] = []; private var texCache: [String: Int] = [:]
    private let enc: at_encoder_t = at_encoder_create(at_texel_format_rgba8_unorm, at_alpha_not_premultiplied, at_block_format_astc_4x4_ldr, at_alpha_not_premultiplied, nil)!
    func put(_ d: UnsafeRawBufferPointer) -> Int { let pad = (16 - blob.count % 16) % 16; blob.append(Data(count: pad)); let o = blob.count; blob.append(contentsOf: d); return o }
    private func block(_ p: Pix, equal: Bool) -> [UInt8] {
        let bw = (p.w + 3) / 4, bh = (p.h + 3) / 4; let m = UnsafeMutableRawPointer.allocate(byteCount: bw * bh * 16, alignment: 16); defer { m.deallocate() }; var v = p.v
        let e = v.withUnsafeMutableBytes { b -> Float in var s = at_texel_region_t(texels: b.baseAddress!, validSize: at_size_t(x: UInt32(p.w), y: UInt32(p.h), z: 1), rowBytes: p.w * 4, sliceBytes: 0), d = at_block_buffer_t(blocks: m, rowBytes: bw * 16, sliceBytes: 0); return at_encoder_compress_texels(enc, &s, &d, 1 / 4096, equal ? at_flags_weight_channels_equally : at_flags_default) }
        precondition(e >= 0, "texture compression failed: \(e)"); return Array(UnsafeRawBufferPointer(start: m, count: bw * bh * 16)) }
    /// colour (a: height, opacity or metal) or normal (xy, roughness, occlusion), with every smaller level
    func texture(_ name: String, _ p: Pix, _ kind: Kind, cutout: Bool = false) -> Int {
        if let i = texCache[name] { return i }; var t = ScanPack.Tex(name: name, w: p.w, h: p.h, srgb: kind == .color, off: [], len: [], mean: [0, 0, 0]); var cur = p, lin = [V4](repeating: .zero, count: p.w * p.h), var0 = [Float](repeating: 0, count: kind == .normal ? p.w * p.h : 0)
        for i in lin.indices { let r = p.v[i * 4], g = p.v[i * 4 + 1], b = p.v[i * 4 + 2], a = p.v[i * 4 + 3]; if kind == .color { lin[i] = V4(toLin[Int(r)], toLin[Int(g)], toLin[Int(b)], Float(a) / 255) } else { let n = V2(Float(r), Float(g)) / 127.5 - 1; lin[i] = V4(n.x, n.y, Float(b) / 255, Float(a) / 255) } }
        if cutout {      // see-through pixels take the colour of their nearest solid neighbours, so that edges get no dark outline
            var lv: [(Int, Int, [V4])] = [(p.w, p.h, lin.map { V4($0.x * $0.w, $0.y * $0.w, $0.z * $0.w, $0.w) })]
            while let (w, h, a) = lv.last, w > 1 || h > 1 { let W = max(w / 2, 1), H = max(h / 2, 1); var b = [V4](repeating: .zero, count: W * H); for y in 0..<H { for x in 0..<W { for (i, j) in [(0, 0), (1, 0), (0, 1), (1, 1)] { b[y * W + x] += a[min(y * 2 + j, h - 1) * w + min(x * 2 + i, w - 1)] / 4 } } }; lv.append((W, H, b)) }
            for l in stride(from: lv.count - 2, through: 0, by: -1) { let (w, h, _) = lv[l], (W, H, b) = lv[l + 1]; for y in 0..<h { for x in 0..<w { let q = lv[l].2[y * w + x]; if q.w < 0.02 { let c = b[min(y / 2, H - 1) * W + min(x / 2, W - 1)]; if c.w > 0 { lv[l].2[y * w + x] = c / c.w * 0.02 } } } } }
            for i in lin.indices { let q = lv[0].2[i]; if q.w > 0, lin[i].w < 0.02 { lin[i].x = q.x / q.w; lin[i].y = q.y / q.w; lin[i].z = q.z / q.w; cur.v[i * 4] = toS(lin[i].x); cur.v[i * 4 + 1] = toS(lin[i].y); cur.v[i * 4 + 2] = toS(lin[i].z) } } }
        func cover(_ l: [V4], _ k: Float) -> Float { var c: Float = 0; for q in l where q.w * k > 0.42 { c += 1 }; return c / Float(l.count) }
        let want = cutout ? cover(lin, 1) : 0; var s = V3(0, 0, 0), sw: Float = 0; for q in lin { let w = cutout ? q.w : 1; s += V3(q.x, q.y, q.z) * w; sw += w }; t.mean = [s.x / max(sw, 1e-6), s.y / max(sw, 1e-6), s.z / max(sw, 1e-6)]
        var w = p.w, hh = p.h
        while true { if kind == .color && !cutout { for i in stride(from: 3, to: cur.v.count, by: 4) { cur.v[i] = max(cur.v[i], ScanMend.floor) } }       // height or metal, not opacity: at 0 the encoder would take any colour for right
            let bytes = block(cur, equal: kind == .normal); let o = bytes.withUnsafeBytes { put($0) }; t.off.append(o); t.len.append(bytes.count); if w <= 4 && hh <= 4 { break }
            let W = max(w / 2, 1), H = max(hh / 2, 1); var nl = [V4](repeating: .zero, count: W * H), nv = [Float](repeating: 0, count: var0.isEmpty ? 0 : W * H)
            for y in 0..<H { for x in 0..<W { var a = V4.zero, wt: Float = 0, av = V4.zero, vv: Float = 0, nn = V3(0, 0, 0); for (i, j) in [(0, 0), (1, 0), (0, 1), (1, 1)] { let k = min(y * 2 + j, hh - 1) * w + min(x * 2 + i, w - 1), q = lin[k]; av += q; let ww = cutout ? q.w + 1e-3 : 1; a += q * ww; wt += ww; if kind == .normal { nn += V3(q.x, q.y, max(1 - q.x * q.x - q.y * q.y, 0).squareRoot()); vv += var0[k] } }
                var q = a / wt; q.w = av.w / 4; if kind == .normal { nn /= 4; let l = max(simd_length(nn), 1e-4); q.x = nn.x / l; q.y = nn.y / l; nv[y * W + x] = vv / 4 + max(0, (1 - l) / l) }; nl[y * W + x] = q } }       // lost bumps come back as roughness
            lin = nl; var0 = nv; w = W; hh = H; var gain: Float = 1; if cutout, want > 0.001 { var lo: Float = 0.3, hi: Float = 6; for _ in 0..<12 { gain = (lo + hi) / 2; if cover(lin, gain) < want { lo = gain } else { hi = gain } } }
            cur = Pix(w: w, h: hh, v: [UInt8](repeating: 0, count: w * hh * 4)); for i in lin.indices { let q = lin[i]; func u(_ f: Float) -> UInt8 { UInt8(clampf(f * 255 + 0.5, 0, 255)) }; if kind == .color { cur.v[i * 4] = toS(q.x); cur.v[i * 4 + 1] = toS(q.y); cur.v[i * 4 + 2] = toS(q.z); cur.v[i * 4 + 3] = u(q.w * gain) } else { let a2 = pow(q.z, 4), r = pow(min(a2 + min(var0[i], 0.36) , 1), 0.25); cur.v[i * 4] = u(q.x * 0.5 + 0.5); cur.v[i * 4 + 1] = u(q.y * 0.5 + 0.5); cur.v[i * 4 + 2] = u(r); cur.v[i * 4 + 3] = u(q.w) } } }
        h.textures.append(t); texCache[name] = h.textures.count - 1; return h.textures.count - 1 }
    func write(_ u: URL) throws { let e = JSONEncoder(); e.outputFormatting = .sortedKeys; let j = try e.encode(h); var d = ScanPack.magic; var n = UInt64(j.count); d.append(Data(bytes: &n, count: 8)); d.append(j); d.append(Data(count: (ScanPack.page - d.count % ScanPack.page) % ScanPack.page)); d.append(blob); try d.write(to: u) }
}

import Metal
import Foundation

/// The folds as pictures for the shader.
extension Folds {
    /// number of the first of them in the table of all pictures
    private(set) static var first: UInt32 = 0
    static let uploading = DispatchGroup()
    /// how far the cloth stands off, half as fine, for the points of the clothes themselves: 1 is 16 mm
    static let heights: MTLTexture = {
        let d = MTLTextureDescriptor()
        d.textureType = .type2DArray
        d.pixelFormat = .r8Snorm
        d.width = W / 2
        d.height = H / 2
        d.arrayLength = list.count
        d.usage = .shaderRead
        d.storageMode = .shared
        let t = GPU.need(GPU.dev.makeTexture(descriptor: d))
        t.label = "fold heights"
        let n = [Int8](repeating: 0, count: W * H / 4)
        for i in list.indices {
            t.replace(
                region: MTLRegionMake2D(0, 0, W / 2, H / 2), mipmapLevel: 0, slice: i, withBytes: n, bytesPerRow: W / 2,
                bytesPerImage: W * H / 4)
        }
        return t
    }()
    /// room for them at once, what is on them as soon as it is worked out, beside the rest of the loading
    static func install(_ m: Materials) {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: W, height: H, mipmapped: true)
        d.usage = .shaderRead
        d.storageMode = .shared
        let levels = d.mipmapLevelCount
        let ts = list.indices.map { i -> MTLTexture in
            let t = GPU.need(GPU.dev.makeTexture(descriptor: d))
            t.label = "folds \(list[i].0)"
            return t
        }
        first = m.add(ts[0])
        for t in ts.dropFirst() { _ = m.add(t) }
        DispatchQueue.global(qos: .userInitiated).async(group: uploading) {
            let s = kept()
            DispatchQueue.concurrentPerform(iterations: ts.count) { i in
                var p = s[i], w = W, h = H
                do {
                    var z = [Int8](repeating: 0, count: W * H / 4)
                    for y in 0..<(H / 2) {
                        for x in 0..<(W / 2) {
                            let a = (y * 2 * W + x * 2) * 4 + 3, b = a + W * 4
                            z[y * W / 2 + x] = Int8(
                                clampf((Float(Int(p[a]) + Int(p[a + 4]) + Int(p[b]) + Int(p[b + 4])) / 1020 - 0.5) * 2 * 127, -127, 127))
                        }
                    }
                    heights.replace(
                        region: MTLRegionMake2D(0, 0, W / 2, H / 2), mipmapLevel: 0, slice: i, withBytes: z, bytesPerRow: W / 2,
                        bytesPerImage: W * H / 4)
                }
                for l in 0..<levels {
                    ts[i].replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: l, withBytes: p, bytesPerRow: w * 4)
                    let W2 = max(1, w / 2), H2 = max(1, h / 2)
                    var q = [UInt8](repeating: 0, count: W2 * H2 * 4)
                    for y in 0..<H2 {
                        for x in 0..<W2 {
                            for c in 0..<4 {
                                let x1 = min(x * 2 + 1, w - 1), y1 = min(y * 2 + 1, h - 1),
                                    a = Int(p[(y * 2 % h * w + x * 2 % w) * 4 + c]) + Int(p[(y * 2 % h * w + x1) * 4 + c]),
                                    b = Int(p[(y1 * w + x * 2 % w) * 4 + c]) + Int(p[(y1 * w + x1) * 4 + c])
                                q[(y * W2 + x) * 4 + c] = UInt8((a + b + 2) / 4)
                            }
                        }
                    }
                    p = q
                    w = W2
                    h = H2
                }
            }
            malloc_zone_pressure_relief(nil, 0)
        }
    }
    /// the finished pictures lie beside the finished people, so that they are worked out once for every version of the program and not at every start
    private static func kept() -> [[UInt8]] {
        let one = W * H * 4,
            head = Array(Closet.mark.utf8.prefix(256)) + [UInt8](repeating: 32, count: max(0, 256 - Closet.mark.utf8.count)),
            u = Closet.file?.deletingLastPathComponent().appendingPathComponent("folds.maps")
        if let u = u, let d = try? Data(contentsOf: u, options: .mappedIfSafe), d.count == 256 + one * list.count,
            d.prefix(256).elementsEqual(head)
        {
            return list.indices.map { [UInt8](d[(256 + one * $0)..<(256 + one * ($0 + 1))]) }
        }
        let s = fetch()
        if let u = u, s.allSatisfy({ $0.count == one }) {
            var d = Data(head)
            for p in s { d.append(contentsOf: p) }
            try? FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? d.write(to: u, options: .atomic)
        }
        return s
    }
}
